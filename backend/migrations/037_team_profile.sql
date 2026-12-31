-- "Create your team": city, logo and captain, and pictures people upload.
ALTER TABLE teams ADD COLUMN IF NOT EXISTS city TEXT NOT NULL DEFAULT '';
ALTER TABLE teams ADD COLUMN IF NOT EXISTS logo_url TEXT NOT NULL DEFAULT '';
ALTER TABLE teams ADD COLUMN IF NOT EXISTS captain_player_id TEXT REFERENCES players(id) ON DELETE SET NULL;

-- A team made for a tournament: players who join the team later are in its
-- tournament squad too, until somebody sets that squad by hand.
ALTER TABLE tournament_registrations ADD COLUMN IF NOT EXISTS follows_team BOOLEAN NOT NULL DEFAULT FALSE;

-- Banners and logos sent from a phone. The files are in Supabase Storage.
CREATE TABLE IF NOT EXISTS pictures (
  id TEXT PRIMARY KEY,
  -- The picture stays in use when the account that sent it is deleted.
  owner_user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  kind TEXT NOT NULL CHECK (kind IN ('banner', 'logo', 'avatar')),
  path TEXT NOT NULL,
  mime TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'ready')),
  created_at BIGINT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_pictures_owner ON pictures (owner_user_id, created_at);
CREATE INDEX IF NOT EXISTS idx_pictures_pending ON pictures (created_at) WHERE status = 'pending';

-- Player pages are counted like tournament and match pages.
ALTER TABLE page_views DROP CONSTRAINT IF EXISTS page_views_kind_check;
ALTER TABLE page_views ADD CONSTRAINT page_views_kind_check CHECK (kind IN ('tournament', 'match', 'player'));

-- Private: only the backend (owner of the tables) reads this.
ALTER TABLE pictures ENABLE ROW LEVEL SECURITY;
