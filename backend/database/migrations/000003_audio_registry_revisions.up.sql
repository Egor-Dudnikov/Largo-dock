-- Реестр вычислительных запусков, попыток, файлов и неизменяемых ревизий.
-- Только расширение схемы: прежние Tab v1 не преобразуются автоматически.
BEGIN;

CREATE TABLE artifacts (
    id UUID PRIMARY KEY,
    owner_user_id UUID REFERENCES users(id) ON DELETE RESTRICT,
    storage_space TEXT NOT NULL CHECK (storage_space IN ('audio', 'artifacts')),
    object_key TEXT NOT NULL,
    ref JSONB,
    retention_class TEXT NOT NULL CHECK (retention_class IN ('source', 'result', 'intermediate', 'diagnostic', 'model', 'legacy')),
    lifecycle_state TEXT NOT NULL DEFAULT 'active' CHECK (lifecycle_state IN ('active', 'deleting')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (storage_space, object_key),
    CHECK (ref IS NULL OR (jsonb_typeof(ref) = 'object' AND ref->>'artifact_id' = id::text)),
    CHECK (retention_class = 'legacy' OR ref IS NOT NULL)
);

-- Для старых файлов неизвестны SHA-256 и document_id: они не выдумываются.
INSERT INTO artifacts (id, owner_user_id, storage_space, object_key, retention_class, created_at)
SELECT ja.id, j.user_id, 'artifacts', ja.object_key, 'legacy', ja.created_at
FROM job_artifacts ja JOIN jobs j ON j.id = ja.job_id;

CREATE UNIQUE INDEX uq_artifacts_document_id
    ON artifacts ((ref->>'document_id')) WHERE ref->>'document_id' IS NOT NULL;

CREATE TABLE artifact_links (
    artifact_id UUID NOT NULL REFERENCES artifacts(id) ON DELETE RESTRICT,
    owner_type TEXT NOT NULL CHECK (owner_type IN ('job', 'run', 'attempt', 'revision', 'session', 'report', 'experiment', 'model_bundle')),
    owner_id UUID NOT NULL,
    PRIMARY KEY (artifact_id, owner_type, owner_id)
);
CREATE INDEX idx_artifact_links_owner ON artifact_links (owner_type, owner_id);
INSERT INTO artifact_links SELECT id, 'job', job_id FROM job_artifacts;

CREATE TABLE analysis_runs (
    run_id UUID PRIMARY KEY,
    job_id UUID NOT NULL REFERENCES jobs(id) ON DELETE RESTRICT,
    asset_id UUID NOT NULL,
    request_ref JSONB NOT NULL CHECK (jsonb_typeof(request_ref) = 'object'),
    config_ref JSONB NOT NULL CHECK (jsonb_typeof(config_ref) = 'object'),
    graph_version TEXT NOT NULL,
    state TEXT NOT NULL CHECK (state IN ('pending', 'running', 'completed', 'failed')),
    result_manifest_ref JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CHECK (result_manifest_ref IS NULL OR jsonb_typeof(result_manifest_ref) = 'object')
);
CREATE INDEX idx_analysis_runs_job ON analysis_runs (job_id);

CREATE TABLE analysis_stages (
    run_id UUID NOT NULL REFERENCES analysis_runs(run_id) ON DELETE CASCADE,
    stage_name TEXT NOT NULL,
    current_attempt_id UUID,
    PRIMARY KEY (run_id, stage_name)
);
CREATE TABLE analysis_attempts (
    attempt_id UUID PRIMARY KEY,
    run_id UUID NOT NULL,
    stage_name TEXT NOT NULL,
    input_fingerprint TEXT NOT NULL CHECK (input_fingerprint ~ '^[0-9a-fA-F]{64}$'),
    state TEXT NOT NULL CHECK (state IN ('pending', 'running', 'proposed', 'accepted', 'rejected', 'failed')),
    result_ref JSONB,
    manifest_ref JSONB,
    decision TEXT CHECK (decision IN ('accepted', 'rejected')),
    reason_code TEXT,
    accepted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (run_id, stage_name, attempt_id),
    FOREIGN KEY (run_id, stage_name) REFERENCES analysis_stages(run_id, stage_name) ON DELETE CASCADE,
    CHECK (result_ref IS NULL OR jsonb_typeof(result_ref) = 'object'),
    CHECK (manifest_ref IS NULL OR jsonb_typeof(manifest_ref) = 'object'),
    CHECK (decision IS DISTINCT FROM 'accepted' OR (state = 'accepted' AND manifest_ref IS NOT NULL AND accepted_at IS NOT NULL))
);
ALTER TABLE analysis_stages ADD CONSTRAINT fk_stage_current_attempt
    FOREIGN KEY (run_id, stage_name, current_attempt_id)
    REFERENCES analysis_attempts(run_id, stage_name, attempt_id) DEFERRABLE INITIALLY DEFERRED;

CREATE TABLE tab_revisions (
    revision_id UUID PRIMARY KEY,
    tab_id UUID NOT NULL REFERENCES tabs(id) ON DELETE CASCADE,
    parent_revision_id UUID REFERENCES tab_revisions(revision_id) ON DELETE RESTRICT,
    analysis_run_id UUID NOT NULL REFERENCES analysis_runs(run_id) ON DELETE RESTRICT,
    content JSONB NOT NULL CHECK (jsonb_typeof(content) = 'object'),
    validation_ref JSONB NOT NULL CHECK (jsonb_typeof(validation_ref) = 'object'),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (tab_id, revision_id),
    CHECK (content->>'contract_type' = 'TabRevision' AND content->>'schema_version' = '1.0'),
    CHECK (content->'data'->>'revision_id' = revision_id::text)
);
CREATE INDEX idx_tab_revisions_run ON tab_revisions (analysis_run_id);
ALTER TABLE tabs ADD COLUMN current_revision_id UUID;
ALTER TABLE tabs ADD CONSTRAINT fk_tabs_current_revision
    FOREIGN KEY (id, current_revision_id) REFERENCES tab_revisions(tab_id, revision_id)
    DEFERRABLE INITIALLY DEFERRED;
-- Старое content/tuning остаётся только для чтения v1; новые Tab используют ревизии.
ALTER TABLE tabs ALTER COLUMN content DROP NOT NULL;
ALTER TABLE tabs ALTER COLUMN schema_version SET DEFAULT 2;
ALTER TABLE tabs ADD CONSTRAINT chk_tabs_content_or_revision
    CHECK (content IS NOT NULL OR current_revision_id IS NOT NULL);
COMMENT ON COLUMN tabs.schema_version IS 'Backend storage generation: 1 legacy content, 2 revision storage; not Document.schema_version.';
COMMENT ON COLUMN tabs.content IS 'Legacy v1 only; new documents are immutable tab_revisions.content.';

-- Точный эталон новых тренировок; остальные поля сессий меняются отдельной миграцией.
ALTER TABLE training_sessions ADD COLUMN revision_id UUID REFERENCES tab_revisions(revision_id) ON DELETE RESTRICT;

COMMIT;
