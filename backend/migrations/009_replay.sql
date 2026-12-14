-- Replay clips, settings and engine state for ActiScore.
-- The graphics packages stay untouched; this only stores video-engine metadata.

CREATE TABLE IF NOT EXISTS replay_clips (
  id TEXT PRIMARY KEY,
  match_id TEXT NOT NULL,
  ball_event_id TEXT,
  event_type TEXT NOT NULL DEFAULT '',
  camera TEXT NOT NULL DEFAULT '',
  speed NUMERIC NOT NULL DEFAULT 1,
  path TEXT NOT NULL DEFAULT '',
  duration_ms BIGINT NOT NULL DEFAULT 0,
  engine TEXT NOT NULL DEFAULT '',
  created_at BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_replay_clips_match ON replay_clips(match_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_replay_clips_event ON replay_clips(ball_event_id);

CREATE TABLE IF NOT EXISTS replay_settings (
  id TEXT PRIMARY KEY,
  settings JSONB NOT NULL DEFAULT '{}'::jsonb,
  updated_at BIGINT NOT NULL
);
