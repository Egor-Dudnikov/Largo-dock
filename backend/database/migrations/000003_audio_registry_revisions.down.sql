-- Откат не удаляет новые музыкальные документы молча: сначала нужен экспорт/перенос данных.
BEGIN;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM tab_revisions)
       OR EXISTS (SELECT 1 FROM job_artifacts WHERE ref IS NOT NULL)
       OR EXISTS (SELECT 1 FROM tabs WHERE content IS NULL OR schema_version = 2) THEN
        RAISE EXCEPTION 'Export and migrate v2 data before rollback of 000003';
    END IF;
END $$;
ALTER TABLE training_sessions DROP COLUMN revision_id;
ALTER TABLE tabs DROP CONSTRAINT fk_tabs_current_revision;
ALTER TABLE tabs DROP CONSTRAINT chk_tabs_content_or_revision;
ALTER TABLE tabs DROP COLUMN current_revision_id;
ALTER TABLE tabs ALTER COLUMN content SET NOT NULL;
ALTER TABLE tabs ALTER COLUMN schema_version DROP DEFAULT;
COMMENT ON COLUMN tabs.schema_version IS 'Legacy Tab content schema version; matches content.schema_version.';
COMMENT ON COLUMN tabs.content IS 'Tab Content v1; Go validates schema and semantic constraints.';
DROP TABLE tab_revisions;
ALTER TABLE job_artifacts DROP COLUMN ref;
COMMIT;
