-- Every score reads a match's innings and both teams' players. Without these
-- indexes each of those reads goes through the whole table.
CREATE INDEX IF NOT EXISTS idx_innings_match ON innings (match_id, number);
CREATE INDEX IF NOT EXISTS idx_players_team ON players (team_id);
