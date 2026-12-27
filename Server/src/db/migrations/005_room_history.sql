-- 005_room_history.sql
-- Persists per-room playback history so played songs are retained instead of lost when advancing queue,
-- and can be replayed or exported as a playlist when leaving/closing a Listen Together room.

CREATE TABLE IF NOT EXISTS room_history (
  id BIGSERIAL PRIMARY KEY,
  room_id BIGINT NOT NULL REFERENCES rooms(id) ON DELETE CASCADE,
  track JSONB NOT NULL,
  played_by BIGINT REFERENCES users(id) ON DELETE SET NULL,
  played_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_room_history_room ON room_history (room_id, id DESC);
