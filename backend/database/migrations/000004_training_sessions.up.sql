BEGIN;
-- Retain historical v1 rows. Browser-assigned id is the public session_id.
ALTER TABLE training_sessions
    ALTER COLUMN accuracy DROP NOT NULL,
    ALTER COLUMN duration_sec DROP NOT NULL,
    ALTER COLUMN note_results DROP NOT NULL,
    ADD COLUMN registration JSONB,
    ADD COLUMN final_snapshot JSONB,
    ADD COLUMN final_sequence_number BIGINT,
    ADD CONSTRAINT chk_training_storage CHECK ((
        (schema_version = 1 AND registration IS NULL AND accuracy IS NOT NULL
            AND duration_sec IS NOT NULL AND note_results IS NOT NULL)
        OR (schema_version = 2 AND revision_id IS NOT NULL
            AND accuracy IS NULL AND duration_sec IS NULL AND note_results IS NULL AND segment_results IS NULL
            AND registration->>'contract_type' = 'TrainingSession'
            AND registration#>>'{data,session_id}' = id::text
            AND registration#>>'{data,revision_id}' = revision_id::text
            AND registration#>>'{data,tab_id}' = tab_id::text
            AND registration#>'{data,finished_at}' = 'null'::jsonb)
    ) IS TRUE),
    ADD CONSTRAINT chk_training_final CHECK ((
        (final_snapshot IS NULL AND final_sequence_number IS NULL)
        OR (schema_version = 2 AND final_sequence_number >= 0
            AND final_snapshot->>'contract_type' = 'TrainingSession'
            AND final_snapshot#>>'{data,session_id}' = id::text
            AND final_snapshot#>>'{data,tab_id}' = tab_id::text
            AND final_snapshot#>>'{data,revision_id}' = revision_id::text
            AND final_snapshot#>>'{data,finished_at}' IS NOT NULL)
    ) IS TRUE),
    ADD CONSTRAINT uq_training_version UNIQUE (id, schema_version),
    ADD CONSTRAINT uq_training_final UNIQUE (id, final_sequence_number);

CREATE TABLE training_event_batches (
    session_id UUID NOT NULL,
    schema_version INTEGER NOT NULL DEFAULT 2 CHECK (schema_version = 2),
    batch_id UUID NOT NULL,
    sequence_start BIGINT NOT NULL CHECK (sequence_start >= 1),
    sequence_end BIGINT NOT NULL CHECK (sequence_end >= sequence_start),
    payload JSONB NOT NULL,
    PRIMARY KEY (session_id, batch_id),
    UNIQUE (session_id, sequence_start),
    FOREIGN KEY (session_id, schema_version) REFERENCES training_sessions(id, schema_version) ON DELETE CASCADE,
    CHECK ((payload->>'batch_id' = batch_id::text
        AND payload->>'sequence_start' = sequence_start::text
        AND payload->>'sequence_end' = sequence_end::text
        AND jsonb_array_length(payload->'events') = sequence_end - sequence_start + 1) IS TRUE)
);

CREATE TABLE training_reports (
    report_id UUID PRIMARY KEY,
    session_id UUID NOT NULL UNIQUE,
    final_sequence_number BIGINT NOT NULL,
    content JSONB NOT NULL,
    FOREIGN KEY (session_id, final_sequence_number)
        REFERENCES training_sessions(id, final_sequence_number) ON DELETE CASCADE,
    CHECK ((content->>'contract_type' = 'TrainingReport'
        AND content#>>'{data,report_id}' = report_id::text
        AND content#>>'{data,session_id}' = session_id::text) IS TRUE)
);
COMMENT ON COLUMN training_sessions.registration IS 'Immutable v2 PUT body for idempotent replay. NULL on historical v1.';
COMMENT ON COLUMN training_sessions.final_snapshot IS 'Set once, atomically with the report. Lock session before checking batches.';
COMMIT;
