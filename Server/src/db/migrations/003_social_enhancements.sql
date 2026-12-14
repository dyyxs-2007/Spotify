-- 003_social_enhancements.sql
-- Adds custom profile banner storage, status visibility toggle, security question password reset, and cloud library sync.

ALTER TABLE users ADD COLUMN IF NOT EXISTS banner_bytes BYTEA;
ALTER TABLE users ADD COLUMN IF NOT EXISTS banner_mime TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS banner_url TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS status_hidden BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE users ADD COLUMN IF NOT EXISTS security_question TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS security_answer_hash TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS library_snapshot JSONB;
ALTER TABLE users ADD COLUMN IF NOT EXISTS library_updated_at TIMESTAMPTZ;
