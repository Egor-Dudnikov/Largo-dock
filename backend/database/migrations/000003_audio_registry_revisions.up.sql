-- Итоговые файлы принадлежат Job. Для старых записей полного ArtifactRef нет.
BEGIN;
ALTER TABLE job_artifacts ADD COLUMN ref JSONB,
    ADD CONSTRAINT chk_job_artifact_ref CHECK (ref IS NULL OR (
        jsonb_typeof(ref) = 'object'
        AND ref->>'artifact_id' = id::text
        AND ref->>'artifact_type' = artifact_type
        AND ref->>'content_type' = content_type
        AND ref->>'size_bytes' = size_bytes::text
        AND ref#>>'{storage,object_key}' = object_key
        AND ref#>>'{storage,space}' = 'artifacts'
        AND ref#>>'{storage,backend}' = 'minio'
        AND ref->>'sha256' ~ '^[0-9a-fA-F]{64}$'
    ) IS TRUE);

CREATE TABLE tab_revisions (
    revision_id UUID PRIMARY KEY,
    tab_id UUID NOT NULL REFERENCES tabs(id) ON DELETE CASCADE,
    parent_revision_id UUID,
    content JSONB NOT NULL CHECK (jsonb_typeof(content) = 'object'),
    validation_ref JSONB NOT NULL CHECK (jsonb_typeof(validation_ref) = 'object'),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (tab_id, revision_id),
    FOREIGN KEY (tab_id, parent_revision_id) REFERENCES tab_revisions(tab_id, revision_id),
    CHECK (parent_revision_id IS DISTINCT FROM revision_id),
    CHECK ((content->>'contract_type' = 'TabRevision' AND content->>'schema_version' = '1.0') IS TRUE),
    CHECK ((content#>>'{data,revision_id}' = revision_id::text) IS TRUE),
    CHECK ((content#>'{data,validation_ref}' = validation_ref) IS TRUE)
);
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
ALTER TABLE training_sessions ADD COLUMN revision_id UUID,
    ADD CONSTRAINT fk_training_revision FOREIGN KEY (tab_id, revision_id)
        REFERENCES tab_revisions(tab_id, revision_id) ON DELETE RESTRICT;

COMMIT;
