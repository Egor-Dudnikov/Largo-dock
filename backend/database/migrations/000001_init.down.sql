-- ============================================================
-- LARGO MVP
-- Migration: 000001_init.down.sql
-- Reverts the initial schema in dependency-safe order.
-- ============================================================

DROP TABLE IF EXISTS training_sessions;
DROP TABLE IF EXISTS folder_tabs;
DROP TABLE IF EXISTS folders;
DROP TABLE IF EXISTS job_artifacts;
DROP TABLE IF EXISTS tabs;
DROP TABLE IF EXISTS inbox_events;
DROP TABLE IF EXISTS outbox_events;
DROP TABLE IF EXISTS jobs;
DROP TABLE IF EXISTS password_reset_tokens;
DROP TABLE IF EXISTS email_change_tokens;
DROP TABLE IF EXISTS email_verification_tokens;
DROP TABLE IF EXISTS refresh_sessions;
DROP TABLE IF EXISTS profiles;
DROP TABLE IF EXISTS users;

DROP FUNCTION IF EXISTS set_updated_at();

DROP TYPE IF EXISTS job_status;
DROP TYPE IF EXISTS user_status;
