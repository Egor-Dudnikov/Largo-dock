BEGIN;
ALTER TABLE jobs
    ADD COLUMN stage VARCHAR(64),
    ADD COLUMN request_operation TEXT,
    ADD COLUMN idempotency_key VARCHAR(128),
    ADD COLUMN request_hash TEXT,
    ADD CONSTRAINT chk_job_stage CHECK (stage IS NULL OR (status = 'processing' AND length(stage) > 0)),
    ADD CONSTRAINT chk_job_request CHECK ((
        (idempotency_key IS NULL AND request_operation IS NULL AND request_hash IS NULL)
        OR (length(idempotency_key) > 0 AND request_operation IN ('upload', 'retry')
            AND request_hash ~ '^[0-9a-f]{64}$')
    ) IS TRUE);
CREATE UNIQUE INDEX uq_jobs_idempotency ON jobs(user_id, request_operation, idempotency_key)
    WHERE idempotency_key IS NOT NULL;
COMMENT ON COLUMN jobs.parameters IS 'Public title/difficulty plus internal config snapshot for generation and retry.';
-- Keep v1 rows intact. Use this view for reads, lists, folders and the Job.tab_id join.
CREATE VIEW visible_tabs_v2 AS
    SELECT t.* FROM tabs t JOIN tab_revisions r
      ON (t.id, t.current_revision_id) = (r.tab_id, r.revision_id)
    WHERE t.schema_version = 2 AND t.rhythm_ref IS NOT NULL
      AND t.rhythm_ref = r.content#>'{data,rhythm_ref}';
CREATE FUNCTION guard_job_transition() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.status IN ('completed','failed') THEN
        IF (NEW.status,NEW.stage,NEW.progress) IS DISTINCT FROM (OLD.status,OLD.stage,OLD.progress) THEN
            RAISE EXCEPTION 'Terminal job cannot change state' USING ERRCODE = '23514';
        END IF;
        RETURN NEW;
    END IF;
    IF (OLD.status = 'pending' AND NEW.status NOT IN ('pending','queued','failed'))
        OR (OLD.status = 'queued' AND NEW.status = 'pending')
        OR (OLD.status = 'processing' AND NEW.status IN ('pending','queued')) THEN
        RAISE EXCEPTION 'Invalid job transition % -> %', OLD.status, NEW.status USING ERRCODE = '23514';
    END IF;
    IF OLD.progress IS NOT NULL AND (NEW.progress IS NULL OR NEW.progress < OLD.progress) THEN
        RAISE EXCEPTION 'Job progress cannot decrease' USING ERRCODE = '23514';
    END IF;
    IF (NEW.status IN ('pending','queued') AND NEW.progress IS NOT NULL)
        OR (NEW.status = 'completed' AND NEW.progress IS DISTINCT FROM 100)
        OR (NEW.status = 'processing' AND (NEW.progress IS NULL OR NEW.progress > 99))
        OR (NEW.status = 'failed' AND NEW.progress IS DISTINCT FROM OLD.progress) THEN
        RAISE EXCEPTION 'Invalid progress for %', NEW.status USING ERRCODE = '23514';
    END IF;
    IF NEW.status = 'processing' AND OLD.status <> 'processing' THEN
        NEW.started_at := COALESCE(NEW.started_at, now());
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER trg_guard_job_transition BEFORE UPDATE OF status, progress, stage ON jobs
    FOR EACH ROW EXECUTE FUNCTION guard_job_transition();
COMMIT;
