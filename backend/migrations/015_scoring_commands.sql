-- ActiScore V2 Phase 7: authoritative scoring commands, scorer leases,
-- compensating corrections and revisioned committed score events.
-- Additive only.

ALTER TABLE matches ADD COLUMN IF NOT EXISTS revision INTEGER NOT NULL DEFAULT 0;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS rules_version INTEGER NOT NULL DEFAULT 1;

ALTER TABLE ball_events ADD COLUMN IF NOT EXISTS voided_at BIGINT;
ALTER TABLE ball_events ADD COLUMN IF NOT EXISTS voided_by TEXT;

CREATE TABLE IF NOT EXISTS scorer_leases (
  match_id TEXT PRIMARY KEY REFERENCES matches(id) ON DELETE CASCADE,
  scorer_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  epoch INTEGER NOT NULL DEFAULT 1,
  lease_expires_at BIGINT NOT NULL,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS match_commands (
  id TEXT PRIMARY KEY,
  match_id TEXT NOT NULL REFERENCES matches(id) ON DELETE CASCADE,
  revision INTEGER NOT NULL,
  lease_epoch INTEGER NOT NULL,
  actor_user_id TEXT,
  type TEXT NOT NULL,
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  result JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at BIGINT NOT NULL,
  UNIQUE (match_id, revision)
);

CREATE INDEX IF NOT EXISTS idx_match_commands_match ON match_commands (match_id, revision);

CREATE TABLE IF NOT EXISTS match_score_events (
  id TEXT PRIMARY KEY,
  match_id TEXT NOT NULL REFERENCES matches(id) ON DELETE CASCADE,
  revision INTEGER NOT NULL,
  event_type TEXT NOT NULL,
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  committed_at BIGINT NOT NULL,
  UNIQUE (match_id, revision)
);

CREATE INDEX IF NOT EXISTS idx_match_score_events_match ON match_score_events (match_id, revision);
