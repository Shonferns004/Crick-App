-- What the scorer sets for a match besides teams and overs: match type, ball,
-- pitch, wide and no-ball rules, powerplays, captains and keepers, the break
-- being taken, notes and how the match ended. NULL for older matches.
ALTER TABLE matches ADD COLUMN IF NOT EXISTS details JSONB;

-- What one ball needs besides its runs: where it was hit, a four or six that
-- was run, a wide or no-ball that counts as a ball, how somebody left.
ALTER TABLE ball_events ADD COLUMN IF NOT EXISTS details JSONB;
