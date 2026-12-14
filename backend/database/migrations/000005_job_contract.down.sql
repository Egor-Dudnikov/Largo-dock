BEGIN;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM jobs WHERE idempotency_key IS NOT NULL OR stage IS NOT NULL) THEN
        RAISE EXCEPTION 'Preserve live idempotency keys and stage values before rollback';
    END IF;
END $$;
DROP TRIGGER trg_guard_job_transition ON jobs;
DROP FUNCTION guard_job_transition();
DROP VIEW visible_tabs_v2;
DROP INDEX uq_jobs_idempotency;
ALTER TABLE jobs DROP CONSTRAINT chk_job_request, DROP CONSTRAINT chk_job_stage,
    DROP COLUMN request_operation, DROP COLUMN idempotency_key, DROP COLUMN request_hash, DROP COLUMN stage;
COMMIT;
