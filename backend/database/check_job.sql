-- Run after 000001–000005 on a disposable database. All fixtures roll back.
BEGIN;
DO $$
DECLARE
    owner_id uuid := gen_random_uuid();
    original uuid := gen_random_uuid();
    retry_id uuid := gen_random_uuid();
    other_job uuid := gen_random_uuid();
    first_tab uuid := gen_random_uuid();
    second_tab uuid := gen_random_uuid();
    rev uuid := gen_random_uuid();
BEGIN
    INSERT INTO users (id, email, password_hash)
    VALUES (owner_id, owner_id::text || '@example.test', 'fixture');

    INSERT INTO jobs (id, user_id, status, audio_object_key, audio_format, audio_size_bytes, parameters)
    VALUES (original, owner_id, 'failed', 'shared.mp3', 'mp3', 10, '{}'),
           (other_job, owner_id, 'completed', 'other.mp3', 'mp3', 10, '{}');
    INSERT INTO jobs (id, user_id, parent_job_id, status, audio_object_key, audio_format, audio_size_bytes, parameters)
    SELECT retry_id, user_id, id, 'queued', audio_object_key, audio_format, audio_size_bytes, parameters
    FROM jobs WHERE id = original AND status = 'failed';

    -- Guard expected of the Go consumer for a late completion.
    UPDATE jobs SET status = 'completed' WHERE id = original AND status IN ('queued', 'processing');
    IF FOUND OR NOT EXISTS (SELECT 1 FROM jobs WHERE id = retry_id
        AND status = 'queued' AND audio_object_key = 'shared.mp3' AND parent_job_id = original) THEN
        RAISE EXCEPTION 'Retry changed the wrong Job';
    END IF;

    INSERT INTO tabs (id, job_id, current_revision_id) VALUES (first_tab, retry_id, rev);
    INSERT INTO tab_revisions (revision_id, tab_id, content, validation_ref)
    VALUES (rev, first_tab, jsonb_build_object('contract_type', 'TabRevision', 'schema_version', '1.0',
        'data', jsonb_build_object('revision_id', rev, 'validation_ref', '{}'::jsonb)), '{}');
    UPDATE jobs SET status = 'completed', progress = 100 WHERE id = retry_id;
    INSERT INTO tabs (id, job_id, schema_version, content) VALUES (second_tab, other_job, 1, '{}');
    IF EXISTS (SELECT 1 FROM visible_tabs_v2 WHERE id = second_tab) THEN
        RAISE EXCEPTION 'Legacy Tab exposed as v2';
    END IF;
    SET CONSTRAINTS ALL IMMEDIATE;
    BEGIN
        INSERT INTO tabs (job_id, schema_version, content) VALUES (retry_id, 1, '{}');
        RAISE EXCEPTION 'Duplicate Tab accepted';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    INSERT INTO training_sessions (user_id, tab_id, revision_id, accuracy, duration_sec, note_results)
    VALUES (owner_id, first_tab, rev, 90, 10, '[]');
    BEGIN
        UPDATE training_sessions SET tab_id = second_tab WHERE revision_id = rev;
        RAISE EXCEPTION 'Revision from another Tab accepted';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
END $$;
ROLLBACK;
