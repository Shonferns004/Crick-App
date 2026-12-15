-- ActiScore V2 Phase 6: stages, fixtures, rules snapshot and standings snapshots.
-- Additive only.

CREATE TABLE IF NOT EXISTS tournament_stages (
  id TEXT PRIMARY KEY,
  tournament_id TEXT NOT NULL REFERENCES tournaments(id) ON DELETE CASCADE,
  seq INTEGER NOT NULL DEFAULT 1,
  name TEXT NOT NULL,
  format TEXT NOT NULL CHECK (format IN ('round_robin', 'double_round_robin', 'knockout', 'manual')),
  round_name TEXT NOT NULL DEFAULT '',
  published INTEGER NOT NULL DEFAULT 0,
  config JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_stages_tournament ON tournament_stages (tournament_id, seq);

CREATE TABLE IF NOT EXISTS fixtures (
  id TEXT PRIMARY KEY,
  tournament_id TEXT NOT NULL REFERENCES tournaments(id) ON DELETE CASCADE,
  stage_id TEXT NOT NULL REFERENCES tournament_stages(id) ON DELETE CASCADE,
  round TEXT NOT NULL DEFAULT '',
  slot INTEGER NOT NULL DEFAULT 0,
  match_id TEXT REFERENCES matches(id) ON DELETE SET NULL,
  team_a_id TEXT REFERENCES teams(id) ON DELETE SET NULL,
  team_b_id TEXT REFERENCES teams(id) ON DELETE SET NULL,
  scheduled_at BIGINT,
  venue TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft', 'scheduled', 'live', 'completed', 'abandoned', 'cancelled')),
  depends_on_fixture_id TEXT REFERENCES fixtures(id) ON DELETE SET NULL,
  winner_team_id TEXT REFERENCES teams(id) ON DELETE SET NULL,
  result_text TEXT NOT NULL DEFAULT '',
  placeholder TEXT NOT NULL DEFAULT '',
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_fixtures_tournament ON fixtures (tournament_id, scheduled_at, slot);
CREATE INDEX IF NOT EXISTS idx_fixtures_stage ON fixtures (stage_id, slot);
CREATE UNIQUE INDEX IF NOT EXISTS uq_fixtures_match
  ON fixtures (match_id) WHERE match_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS tournament_rules (
  tournament_id TEXT PRIMARY KEY REFERENCES tournaments(id) ON DELETE CASCADE,
  points_win INTEGER NOT NULL DEFAULT 2,
  points_tie INTEGER NOT NULL DEFAULT 1,
  points_no_result INTEGER NOT NULL DEFAULT 1,
  points_loss INTEGER NOT NULL DEFAULT 0,
  tie_break_order JSONB NOT NULL DEFAULT '["points","nrr","wins","head_to_head","name"]'::jsonb,
  version INTEGER NOT NULL DEFAULT 1,
  updated_at BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS standings_snapshots (
  tournament_id TEXT PRIMARY KEY REFERENCES tournaments(id) ON DELETE CASCADE,
  computed_at BIGINT NOT NULL,
  rows JSONB NOT NULL DEFAULT '[]'::jsonb
);
