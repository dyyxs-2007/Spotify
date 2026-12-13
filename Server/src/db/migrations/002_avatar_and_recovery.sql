-- 002_avatar_and_recovery.sql
-- Adds binary custom avatar storage and hashed recovery codes for self-hosted password reset.

ALTER TABLE users ADD COLUMN IF NOT EXISTS avatar_bytes BYTEA;
ALTER TABLE users ADD COLUMN IF NOT EXISTS avatar_mime TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS recovery_code_hash TEXT;
