-- Откат не восстанавливает удалённые значения BPM.
-- До применения сохранить rhythm_ref: этот откат удаляет ссылки из tabs.
BEGIN;

ALTER TABLE tabs
    ADD COLUMN bpm NUMERIC(6,2),
    ADD CONSTRAINT chk_tabs_bpm CHECK (bpm IS NULL OR bpm > 0);

ALTER TABLE tabs
    DROP CONSTRAINT chk_tabs_rhythm_ref_object,
    DROP COLUMN rhythm_ref;

COMMIT;
