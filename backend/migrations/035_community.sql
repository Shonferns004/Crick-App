-- Community: scorers, umpires, commentators and streamers who list themselves,
-- and academies, box cricket grounds and nets added by their owners.
CREATE TABLE IF NOT EXISTS community_profiles (
  user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  roles TEXT[] NOT NULL
    CHECK (cardinality(roles) > 0 AND roles <@ ARRAY['scorer', 'umpire', 'commentator', 'streamer']),
  city TEXT NOT NULL,
  city_key TEXT NOT NULL,
  -- 1 Monday to 7 Sunday; empty when the person did not say.
  days INTEGER[] NOT NULL DEFAULT '{}',
  times TEXT[] NOT NULL DEFAULT '{}' CHECK (times <@ ARRAY['morning', 'afternoon', 'evening']),
  -- As the person says; matches in the app are counted in community_role_stats.
  experience_years INTEGER CHECK (experience_years BETWEEN 0 AND 70),
  about TEXT NOT NULL DEFAULT '',
  visible BOOLEAN NOT NULL DEFAULT TRUE,
  status TEXT NOT NULL DEFAULT 'listed' CHECK (status IN ('listed', 'suspended')),
  verified_at BIGINT,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_community_profiles_roles ON community_profiles USING GIN (roles);

-- Finished matches per person and role. Written again once a day.
CREATE TABLE IF NOT EXISTS community_role_stats (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role TEXT NOT NULL,
  matches INTEGER NOT NULL DEFAULT 0,
  last_active BIGINT,
  PRIMARY KEY (user_id, role)
);
CREATE INDEX IF NOT EXISTS idx_scorer_leases_user ON scorer_leases (scorer_user_id);

-- Shown to others once an admin has approved it.
CREATE TABLE IF NOT EXISTS community_places (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL CHECK (kind IN ('academy', 'box_cricket')),
  name TEXT NOT NULL,
  city TEXT NOT NULL,
  city_key TEXT NOT NULL,
  address TEXT NOT NULL DEFAULT '',
  -- A business number the owner wants everyone to see; may be empty.
  phone TEXT NOT NULL DEFAULT '',
  about TEXT NOT NULL DEFAULT '',
  owner_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
  reviewed_at BIGINT,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_community_places_list ON community_places (kind, status, city_key);
CREATE INDEX IF NOT EXISTS idx_community_places_owner ON community_places (owner_user_id);

-- A chat can start from a community listing too: 'person', or 'place:<id>'.
ALTER TABLE conversations ADD COLUMN IF NOT EXISTS about_key TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS uq_conversations_about
  ON conversations (about_key, requester_id, organiser_id) WHERE about_key IS NOT NULL;

-- Private: only the backend (owner of the tables) reads these.
ALTER TABLE community_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE community_role_stats ENABLE ROW LEVEL SECURITY;
ALTER TABLE community_places ENABLE ROW LEVEL SECURITY;
