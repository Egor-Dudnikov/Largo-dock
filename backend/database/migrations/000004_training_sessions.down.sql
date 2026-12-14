BEGIN;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM training_sessions WHERE schema_version = 2) THEN
        RAISE EXCEPTION 'Export and migrate v2 training data before rollback';
    END IF;
END $$;
DROP TABLE training_reports, training_event_batches;
ALTER TABLE training_sessions
    DROP CONSTRAINT uq_training_final, DROP CONSTRAINT uq_training_version,
    DROP CONSTRAINT chk_training_final, DROP CONSTRAINT chk_training_storage,
    DROP COLUMN registration, DROP COLUMN final_snapshot, DROP COLUMN final_sequence_number,
    ALTER COLUMN accuracy SET NOT NULL,
    ALTER COLUMN duration_sec SET NOT NULL,
    ALTER COLUMN note_results SET NOT NULL;
COMMIT;
