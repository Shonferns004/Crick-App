-- ActiScore V2 Phase 4/5: team memberships + invitations and tournament
-- publishing/registration. Additive only; legacy rows are grandfathered.

-- ----------------------------------------------------------------- Phase 4
CREATE TABLE IF NOT EXISTS team_memberships (
  id TEXT PRIMARY KEY,
  team_id TEXT NOT NULL REFERENCES teams(id) ON DELETE CASCADE,
  user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
  player_id TEXT REFERENCES players(id) ON DELETE SET NULL,
  role TEXT NOT NULL DEFAULT 'player' CHECK (role IN ('owner', 'captain', 'manager', 'player')),
  state TEXT NOT NULL DEFAULT 'active' CHECK (state IN ('invited', 'requested', 'active', 'left', 'removed')),
  invited_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL,
  left_at BIGINT
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_team_active_member
  ON team_memberships (team_id, user_id) WHERE state = 'active' AND user_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_team_memberships_team ON team_memberships (team_id, state);
CREATE INDEX IF NOT EXISTS idx_team_memberships_user ON team_memberships (user_id, state);

CREATE TABLE IF NOT EXISTS team_invitations (
  id TEXT PRIMARY KEY,
  team_id TEXT NOT NULL REFERENCES teams(id) ON DELETE CASCADE,
  phone_e164 TEXT,
  role TEXT NOT NULL DEFAULT 'player' CHECK (role IN ('captain', 'manager', 'player')),
  token_hash TEXT NOT NULL UNIQUE,
  invited_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  expires_at BIGINT NOT NULL,
  accepted_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  accepted_at BIGINT,
  revoked_at BIGINT,
  created_at BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_team_invitations_team ON team_invitations (team_id, created_at DESC);

CREATE TABLE IF NOT EXISTS player_claims (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  player_id TEXT NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  state TEXT NOT NULL DEFAULT 'pending' CHECK (state IN ('pending', 'approved', 'rejected')),
  note TEXT NOT NULL DEFAULT '',
  reviewed_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  reviewed_at BIGINT,
  created_at BIGINT NOT NULL,
  UNIQUE (user_id, player_id)
);

-- ----------------------------------------------------------------- Phase 5
ALTER TABLE tournaments ADD COLUMN IF NOT EXISTS owner_user_id TEXT REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE tournaments ADD COLUMN IF NOT EXISTS state TEXT NOT NULL DEFAULT 'draft'
  CHECK (state IN ('draft', 'published', 'in_progress', 'completed', 'cancelled'));
ALTER TABLE tournaments ADD COLUMN IF NOT EXISTS registration_state TEXT NOT NULL DEFAULT 'closed'
  CHECK (registration_state IN ('closed', 'open', 'paused'));
ALTER TABLE tournaments ADD COLUMN IF NOT EXISTS capacity INTEGER NOT NULL DEFAULT 0;
ALTER TABLE tournaments ADD COLUMN IF NOT EXISTS rules_version INTEGER NOT NULL DEFAULT 1;

-- Grandfather existing tournaments as published/owned by their creator.
UPDATE tournaments SET state = 'published' WHERE state = 'draft';
UPDATE tournaments SET owner_user_id = created_by WHERE owner_user_id IS NULL AND created_by IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_tournaments_state ON tournaments (state, start_date);

ALTER TABLE matches ADD COLUMN IF NOT EXISTS tournament_id TEXT REFERENCES tournaments(id) ON DELETE SET NULL;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS fixture_id TEXT;
CREATE INDEX IF NOT EXISTS idx_matches_tournament_id ON matches (tournament_id);

CREATE TABLE IF NOT EXISTS tournament_registrations (
  id TEXT PRIMARY KEY,
  tournament_id TEXT NOT NULL REFERENCES tournaments(id) ON DELETE CASCADE,
  team_id TEXT NOT NULL REFERENCES teams(id) ON DELETE CASCADE,
  submitted_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  status TEXT NOT NULL DEFAULT 'submitted'
    CHECK (status IN ('submitted', 'approved', 'rejected', 'waitlisted', 'withdrawn')),
  fee_status TEXT NOT NULL DEFAULT 'unpaid'
    CHECK (fee_status IN ('unpaid', 'paid', 'waived', 'not_required')),
  note TEXT NOT NULL DEFAULT '',
  reviewed_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  reviewed_at BIGINT,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_tournament_active_registration
  ON tournament_registrations (tournament_id, team_id)
  WHERE status IN ('submitted', 'approved', 'waitlisted');
CREATE INDEX IF NOT EXISTS idx_tournament_registrations_tournament
  ON tournament_registrations (tournament_id, status, created_at);

CREATE TABLE IF NOT EXISTS registration_roster (
  registration_id TEXT NOT NULL REFERENCES tournament_registrations(id) ON DELETE CASCADE,
  player_id TEXT NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  batting_order INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (registration_id, player_id)
);

CREATE INDEX IF NOT EXISTS idx_registration_roster_player ON registration_roster (player_id);
