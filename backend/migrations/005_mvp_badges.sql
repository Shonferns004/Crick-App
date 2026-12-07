-- Our own MVP + achievement badge system.
--
-- mvp_config holds the tunable weights, so the admin can adjust scoring
-- without an app release. Badges are rule-driven, and awards are stored so the
-- app can show real medals instead of derived placeholders.

CREATE TABLE IF NOT EXISTS mvp_config (
  key TEXT PRIMARY KEY,
  value DOUBLE PRECISION NOT NULL,
  updated_at BIGINT NOT NULL DEFAULT 0
);

INSERT INTO mvp_config (key, value) VALUES
  ('batting_run', 1.0),
  ('batting_four', 0.5),
  ('batting_six', 1.0),
  ('batting_sr_pct', 0.08),
  ('batting_sr_cap', 0.10),
  ('batting_not_out', 2.0),
  ('bowling_wicket', 20),
  ('bowling_dot', 0.5),
  ('bowling_maiden', 5),
  ('bowling_economy_cap', 10),
  ('bowling_w3', 5),
  ('bowling_w5', 10),
  ('bowling_w10', 15),
  ('fielding_catch', 8),
  ('fielding_runout', 10),
  ('fielding_stumping', 8),
  ('pressure_weight', 0.15)
ON CONFLICT (key) DO NOTHING;

CREATE TABLE IF NOT EXISTS match_awards (
  match_id TEXT NOT NULL,
  award TEXT NOT NULL,
  player_id TEXT NOT NULL,
  points DOUBLE PRECISION NOT NULL DEFAULT 0,
  created_at BIGINT NOT NULL,
  PRIMARY KEY (match_id, award)
);

CREATE TABLE IF NOT EXISTS badges (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  icon TEXT NOT NULL DEFAULT '🏅',
  image_url TEXT NOT NULL DEFAULT '',
  color TEXT NOT NULL DEFAULT '#E8A317',
  rule_json JSONB NOT NULL DEFAULT '{}'::jsonb,
  active BOOLEAN NOT NULL DEFAULT TRUE,
  created_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS badge_awards (
  id TEXT PRIMARY KEY,
  badge_id TEXT NOT NULL REFERENCES badges(id) ON DELETE CASCADE,
  player_id TEXT NOT NULL,
  match_id TEXT NOT NULL DEFAULT '',
  earned_at BIGINT NOT NULL,
  context_json JSONB NOT NULL DEFAULT '{}'::jsonb,
  UNIQUE (badge_id, player_id, match_id)
);

CREATE INDEX IF NOT EXISTS idx_badge_awards_player
  ON badge_awards (player_id, earned_at DESC);

-- A few starter badges so the admin screen is not empty.
INSERT INTO badges (id, name, description, icon, color, rule_json, active, created_at)
VALUES
  ('bdg_fifty', 'Fifty Up', 'Score 50 or more in an innings', '🏏', '#E8A317',
   '{"metric":"runs","op":">=","value":50,"scope":"match"}'::jsonb, TRUE, 0),
  ('bdg_three_for', 'Three-for', 'Take 3 wickets in a match', '🎯', '#1DB37E',
   '{"metric":"wickets","op":">=","value":3,"scope":"match"}'::jsonb, TRUE, 0),
  ('bdg_mvp_20', 'Match Winner', 'Earn 20 MVP points in a match', '🏆', '#C8FF1F',
   '{"metric":"mvp","op":">=","value":20,"scope":"match"}'::jsonb, TRUE, 0),
  ('bdg_500_runs', '500 Club', 'Score 500 career runs', '🥇', '#E0A32E',
   '{"metric":"runs","op":">=","value":500,"scope":"career"}'::jsonb, TRUE, 0)
ON CONFLICT (id) DO NOTHING;
