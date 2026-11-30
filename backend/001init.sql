
-- ============================================================
-- LARGO MVP
-- Migration: 001_init.sql
-- Database: PostgreSQL
-- ============================================================

-- ============================================================
-- 1. ENUM TYPES
-- ============================================================

CREATE TYPE user_status AS ENUM (
    'pending_verification',
    'active',
    'deletion_pending'
);

CREATE TYPE job_status AS ENUM (
    'pending',
    'queued',
    'processing',
    'completed',
    'failed'
);


-- ============================================================
-- 2. COMMON updated_at TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;


-- ============================================================
-- 3. USERS
-- ============================================================

CREATE TABLE users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    email VARCHAR(320) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL,

    status user_status NOT NULL
        DEFAULT 'pending_verification',

    email_verified_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT chk_users_email_normalized
        CHECK (
            email = LOWER(BTRIM(email))
            AND LENGTH(email) > 0
        )
);

CREATE TRIGGER trg_users_updated_at
BEFORE UPDATE ON users
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();


-- ============================================================
-- 4. PROFILES
-- ============================================================

CREATE TABLE profiles (
    user_id UUID PRIMARY KEY,

    display_name VARCHAR(100) NOT NULL,
    avatar_object_key TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_profiles_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,

    CONSTRAINT chk_profiles_display_name
        CHECK (LENGTH(BTRIM(display_name)) > 0)
);

CREATE TRIGGER trg_profiles_updated_at
BEFORE UPDATE ON profiles
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();


-- ============================================================
-- 5. REFRESH SESSIONS
-- ============================================================

CREATE TABLE refresh_sessions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    user_id UUID NOT NULL,
    token_hash BYTEA NOT NULL UNIQUE,
    device_info VARCHAR(255),

    expires_at TIMESTAMPTZ NOT NULL,
    last_used_at TIMESTAMPTZ,
    revoked_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_refresh_sessions_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,

    CONSTRAINT chk_refresh_sessions_expiry
        CHECK (expires_at > created_at),

    CONSTRAINT chk_refresh_sessions_token_hash_length
        CHECK (octet_length(token_hash) = 32)
);

COMMENT ON COLUMN refresh_sessions.user_id IS
    'Owner of the refresh session; references users(id) with ON DELETE CASCADE.';

COMMENT ON COLUMN refresh_sessions.revoked_at IS
    'NULL while the session is not revoked; Go sets the revocation timestamp on logout or password change.';

COMMENT ON COLUMN refresh_sessions.created_at IS
    'Creation timestamp assigned by PostgreSQL through DEFAULT NOW(); Go normally omits this column on insert.';

CREATE INDEX idx_refresh_sessions_user
    ON refresh_sessions(user_id);

CREATE INDEX idx_refresh_sessions_expires
    ON refresh_sessions(expires_at);

CREATE INDEX idx_refresh_sessions_active
    ON refresh_sessions(user_id, expires_at)
    WHERE revoked_at IS NULL;


-- ============================================================
-- 6. EMAIL VERIFICATION TOKENS
-- ============================================================

CREATE TABLE email_verification_tokens (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    user_id UUID NOT NULL,
    token_hash VARCHAR(255) NOT NULL UNIQUE,

    expires_at TIMESTAMPTZ NOT NULL,
    used_at TIMESTAMPTZ,
    revoked_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_email_verification_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,

    CONSTRAINT chk_email_verification_expiry
        CHECK (expires_at > created_at)
);

CREATE INDEX idx_email_verification_user
    ON email_verification_tokens(user_id);

CREATE UNIQUE INDEX uq_email_verification_active
    ON email_verification_tokens(user_id)
    WHERE used_at IS NULL AND revoked_at IS NULL;


-- ============================================================
-- 7. EMAIL CHANGE TOKENS
-- ============================================================

CREATE TABLE email_change_tokens (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    user_id UUID NOT NULL,
    new_email VARCHAR(320) NOT NULL,
    token_hash VARCHAR(255) NOT NULL UNIQUE,

    expires_at TIMESTAMPTZ NOT NULL,
    used_at TIMESTAMPTZ,
    revoked_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_email_change_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,

    CONSTRAINT chk_email_change_expiry
        CHECK (expires_at > created_at),

    CONSTRAINT chk_email_change_normalized
        CHECK (
            new_email = LOWER(BTRIM(new_email))
            AND LENGTH(new_email) > 0
        )
);

CREATE INDEX idx_email_change_user
    ON email_change_tokens(user_id);

CREATE UNIQUE INDEX uq_email_change_active
    ON email_change_tokens(user_id)
    WHERE used_at IS NULL AND revoked_at IS NULL;


-- ============================================================
-- 8. PASSWORD RESET TOKENS
-- ============================================================

CREATE TABLE password_reset_tokens (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    user_id UUID NOT NULL,
    token_hash VARCHAR(255) NOT NULL UNIQUE,

    expires_at TIMESTAMPTZ NOT NULL,
    used_at TIMESTAMPTZ,
    revoked_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_password_reset_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,

    CONSTRAINT chk_password_reset_expiry
        CHECK (expires_at > created_at)
);

CREATE INDEX idx_password_reset_user
    ON password_reset_tokens(user_id);

CREATE UNIQUE INDEX uq_password_reset_active
    ON password_reset_tokens(user_id)
    WHERE used_at IS NULL AND revoked_at IS NULL;


-- ============================================================
-- 9. JOBS
-- ============================================================

CREATE TABLE jobs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    user_id UUID NOT NULL,
    parent_job_id UUID,

    status job_status NOT NULL DEFAULT 'pending',
    progress SMALLINT,

    audio_object_key TEXT NOT NULL,
    audio_format VARCHAR(10) NOT NULL,
    audio_size_bytes BIGINT NOT NULL,
    duration_sec INTEGER,

    parameters JSONB NOT NULL,

    error_code VARCHAR(50),
    error_message TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,

    CONSTRAINT fk_jobs_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_jobs_parent
        FOREIGN KEY (parent_job_id)
        REFERENCES jobs(id)
        ON DELETE SET NULL,

    CONSTRAINT chk_jobs_progress
        CHECK (
            progress IS NULL
            OR progress BETWEEN 0 AND 100
        ),

    CONSTRAINT chk_jobs_audio_format
        CHECK (audio_format IN ('mp3', 'wav')),

    CONSTRAINT chk_jobs_audio_size
        CHECK (audio_size_bytes > 0),

    CONSTRAINT chk_jobs_duration
        CHECK (duration_sec IS NULL OR duration_sec > 0),

    CONSTRAINT chk_jobs_parameters_object
        CHECK (JSONB_TYPEOF(parameters) = 'object'),

    CONSTRAINT chk_jobs_parent_not_self
        CHECK (parent_job_id IS NULL OR parent_job_id <> id)
);

CREATE INDEX idx_jobs_user_created
    ON jobs(user_id, created_at DESC);

CREATE INDEX idx_jobs_status
    ON jobs(status);

CREATE INDEX idx_jobs_parent
    ON jobs(parent_job_id);

CREATE TRIGGER trg_jobs_updated_at
BEFORE UPDATE ON jobs
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();


-- ============================================================
-- 10. OUTBOX EVENTS
-- ============================================================

CREATE TABLE outbox_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    aggregate_type VARCHAR(50) NOT NULL,
    aggregate_id UUID NOT NULL,

    event_type VARCHAR(100) NOT NULL,
    payload JSONB NOT NULL,

    attempts INTEGER NOT NULL DEFAULT 0,
    next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    locked_by VARCHAR(100),
    locked_until TIMESTAMPTZ,

    last_error TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    published_at TIMESTAMPTZ,

    CONSTRAINT chk_outbox_attempts
        CHECK (attempts >= 0),

    CONSTRAINT chk_outbox_payload_object
        CHECK (JSONB_TYPEOF(payload) = 'object'),

    CONSTRAINT chk_outbox_lock_pair
        CHECK (
            (locked_by IS NULL AND locked_until IS NULL)
            OR
            (locked_by IS NOT NULL AND locked_until IS NOT NULL)
        )
);

CREATE INDEX idx_outbox_aggregate
    ON outbox_events(aggregate_type, aggregate_id);

CREATE INDEX idx_outbox_pending
    ON outbox_events(next_attempt_at, created_at)
    WHERE published_at IS NULL;


-- ============================================================
-- 11. INBOX EVENTS
-- ============================================================

CREATE TABLE inbox_events (
    consumer_name VARCHAR(100) NOT NULL,
    event_id UUID NOT NULL,

    aggregate_id UUID NOT NULL,
    event_type VARCHAR(100) NOT NULL,

    processed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT pk_inbox_events
        PRIMARY KEY (consumer_name, event_id)
);

CREATE INDEX idx_inbox_aggregate
    ON inbox_events(aggregate_id);

CREATE INDEX idx_inbox_processed_at
    ON inbox_events(processed_at);


-- ============================================================
-- 12. TABS
-- ============================================================

CREATE TABLE tabs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    job_id UUID NOT NULL UNIQUE,

    title VARCHAR(255),
    bpm NUMERIC(6,2),

    tuning JSONB,
    content JSONB NOT NULL,

    schema_version INTEGER NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_tabs_job
        FOREIGN KEY (job_id)
        REFERENCES jobs(id)
        ON DELETE CASCADE,

    CONSTRAINT chk_tabs_bpm
        CHECK (bpm IS NULL OR bpm > 0),

    CONSTRAINT chk_tabs_schema_version
        CHECK (schema_version > 0),

    CONSTRAINT chk_tabs_content_object
        CHECK (JSONB_TYPEOF(content) = 'object')
);

CREATE TRIGGER trg_tabs_updated_at
BEFORE UPDATE ON tabs
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();


-- ============================================================
-- 13. FOLDERS
-- ============================================================

CREATE TABLE folders (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    user_id UUID NOT NULL,
    name VARCHAR(100) NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_folders_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,

    CONSTRAINT uq_folders_user_name
        UNIQUE (user_id, name),

    CONSTRAINT chk_folders_name
        CHECK (LENGTH(BTRIM(name)) > 0)
);

CREATE TRIGGER trg_folders_updated_at
BEFORE UPDATE ON folders
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();


-- ============================================================
-- 14. FOLDER TABS
-- ============================================================

CREATE TABLE folder_tabs (
    folder_id UUID NOT NULL,
    tab_id UUID NOT NULL,

    added_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT pk_folder_tabs
        PRIMARY KEY (folder_id, tab_id),

    CONSTRAINT fk_folder_tabs_folder
        FOREIGN KEY (folder_id)
        REFERENCES folders(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_folder_tabs_tab
        FOREIGN KEY (tab_id)
        REFERENCES tabs(id)
        ON DELETE CASCADE
);

CREATE INDEX idx_folder_tabs_tab
    ON folder_tabs(tab_id);


-- ============================================================
-- 15. TRAINING SESSIONS
-- ============================================================

CREATE TABLE training_sessions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    user_id UUID NOT NULL,
    tab_id UUID NOT NULL,

    accuracy NUMERIC(5,2) NOT NULL,
    duration_sec INTEGER NOT NULL,

    note_results JSONB NOT NULL,
    segment_results JSONB,

    schema_version INTEGER NOT NULL DEFAULT 1,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_training_sessions_user
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_training_sessions_tab
        FOREIGN KEY (tab_id)
        REFERENCES tabs(id)
        ON DELETE CASCADE,

    CONSTRAINT chk_training_accuracy
        CHECK (accuracy BETWEEN 0 AND 100),

    CONSTRAINT chk_training_duration
        CHECK (duration_sec > 0),

    CONSTRAINT chk_training_schema_version
        CHECK (schema_version > 0),

    CONSTRAINT chk_training_note_results_array
        CHECK (JSONB_TYPEOF(note_results) = 'array'),

    CONSTRAINT chk_training_segment_results_array
        CHECK (
            segment_results IS NULL
            OR JSONB_TYPEOF(segment_results) = 'array'
        )
);

CREATE INDEX idx_training_user_created
    ON training_sessions(user_id, created_at DESC);

CREATE INDEX idx_training_tab
    ON training_sessions(tab_id);


CREATE TABLE job_artifacts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    job_id UUID NOT NULL
        REFERENCES jobs(id) ON DELETE CASCADE,

    artifact_type VARCHAR(50) NOT NULL,
    object_key TEXT NOT NULL UNIQUE,
    content_type VARCHAR(100) NOT NULL,
    size_bytes BIGINT NOT NULL CHECK (size_bytes > 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_job_artifacts_job_id
    ON job_artifacts(job_id);

CREATE INDEX idx_job_artifacts_job_created
    ON job_artifacts(job_id, created_at);

-- ============================================================
-- END OF MIGRATION
-- ============================================================
