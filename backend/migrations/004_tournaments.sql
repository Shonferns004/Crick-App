-- Tournaments: the setup record behind "Add a tournament / series".
-- Matches stay linked by their tournament name, so existing scoring data keeps
-- working without a migration of old rows.

CREATE TABLE IF NOT EXISTS tournaments (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  city TEXT NOT NULL DEFAULT '',
  ground TEXT NOT NULL DEFAULT '',
  organiser_name TEXT NOT NULL DEFAULT '',
  organiser_number TEXT NOT NULL DEFAULT '',
  organiser_email TEXT NOT NULL DEFAULT '',
  start_date BIGINT,
  end_date BIGINT,
  category TEXT NOT NULL DEFAULT 'OPEN',
  ball_type TEXT NOT NULL DEFAULT 'Tennis',
  pitch_type TEXT NOT NULL DEFAULT 'Turf',
  match_types JSONB NOT NULL DEFAULT '[]'::jsonb,
  banner_url TEXT NOT NULL DEFAULT '',
  logo_url TEXT NOT NULL DEFAULT '',
  team_target INTEGER NOT NULL DEFAULT 0,
  needs_officials BOOLEAN NOT NULL DEFAULT FALSE,
  rounds JSONB NOT NULL DEFAULT '[]'::jsonb,
  groups JSONB NOT NULL DEFAULT '[]'::jsonb,
  heroes JSONB NOT NULL DEFAULT '{}'::jsonb,
  sponsors JSONB NOT NULL DEFAULT '[]'::jsonb,
  created_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_tournaments_created
  ON tournaments (created_at DESC);
