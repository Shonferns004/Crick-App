-- Search acceleration for discovery. Safe to run on every start.
CREATE EXTENSION IF NOT EXISTS pg_trgm;

CREATE INDEX IF NOT EXISTS idx_users_name_trgm
  ON users USING gin (name gin_trgm_ops);
CREATE INDEX IF NOT EXISTS idx_users_username_trgm
  ON users USING gin (username gin_trgm_ops);
CREATE INDEX IF NOT EXISTS idx_users_city_trgm
  ON users USING gin (city gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_cricket_profiles_role_trgm
  ON cricket_profiles USING gin (playing_role gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_teams_name_trgm
  ON teams USING gin (name gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_cricket_interests_trgm
  ON user_cricket_interests USING gin (interest gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_tournament_interests_trgm
  ON user_tournament_interests USING gin (tournament gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_cricket_groups_name_trgm
  ON cricket_groups USING gin (name gin_trgm_ops);
CREATE INDEX IF NOT EXISTS idx_cricket_groups_city_trgm
  ON cricket_groups USING gin (city gin_trgm_ops);
