-- People who follow a tournament (the Follow button on tournament cards and
-- the tournament page). One row per person per tournament.
CREATE TABLE IF NOT EXISTS tournament_follows (
  tournament_id TEXT NOT NULL REFERENCES tournaments(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at BIGINT NOT NULL,
  PRIMARY KEY (tournament_id, user_id)
);
CREATE INDEX IF NOT EXISTS tournament_follows_user_idx ON tournament_follows (user_id, created_at DESC);
