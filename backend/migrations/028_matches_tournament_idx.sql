-- Tournament lists count each tournament's matches by name. Without this
-- index every count reads the whole matches table.
CREATE INDEX IF NOT EXISTS matches_tournament_lower_idx ON matches (lower(tournament));
