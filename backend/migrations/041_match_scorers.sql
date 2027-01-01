-- People who were asked to score one match, besides its organiser. They may
-- take the scoring over on their own phone.
CREATE TABLE IF NOT EXISTS match_scorers (
  match_id TEXT NOT NULL REFERENCES matches(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  added_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at BIGINT NOT NULL,
  PRIMARY KEY (match_id, user_id)
);
CREATE INDEX IF NOT EXISTS idx_match_scorers_user ON match_scorers (user_id);

-- Private: only the backend (owner of the tables) reads this.
ALTER TABLE match_scorers ENABLE ROW LEVEL SECURITY;
