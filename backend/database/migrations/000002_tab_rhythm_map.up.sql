-- Переменная карта времени заменяет одиночный BPM.
-- Выполняет deploy step; приложение проверяет ArtifactRef и RhythmAnalysis.
BEGIN;

ALTER TABLE tabs
    ADD COLUMN rhythm_ref JSONB,
    ADD CONSTRAINT chk_tabs_rhythm_ref_object
        CHECK (rhythm_ref IS NULL OR JSONB_TYPEOF(rhythm_ref) = 'object');

ALTER TABLE tabs
    DROP CONSTRAINT chk_tabs_bpm,
    DROP COLUMN bpm;

COMMENT ON COLUMN tabs.rhythm_ref IS
    'ArtifactRef to an immutable RhythmAnalysis document in MinIO; Go validates the reference and selected time-map hypothesis. NULL for legacy rows until analysis supplies a verified map.';

COMMIT;
