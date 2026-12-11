-- ActiScore social discovery (follow-only, no friend requests).
-- Safe to run on every start.

ALTER TABLE users ADD COLUMN IF NOT EXISTS username TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS avatar_url TEXT NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN IF NOT EXISTS bio TEXT NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN IF NOT EXISTS city TEXT NOT NULL DEFAULT '';
ALTER TABLE users ADD COLUMN IF NOT EXISTS account_type TEXT NOT NULL DEFAULT 'player';
ALTER TABLE users ADD COLUMN IF NOT EXISTS is_private INTEGER NOT NULL DEFAULT 0;
ALTER TABLE users ADD COLUMN IF NOT EXISTS suspended_at BIGINT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS deleted_at BIGINT;

UPDATE users
SET username = 'user_' || lower(id)
WHERE username IS NULL OR username = '';

CREATE UNIQUE INDEX IF NOT EXISTS uq_users_username_lower
  ON users (lower(username)) WHERE username IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_users_discovery
  ON users (account_type, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_users_city
  ON users (lower(city));

CREATE TABLE IF NOT EXISTS cricket_profiles (
  user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  player_id TEXT REFERENCES players(id) ON DELETE SET NULL,
  team_id TEXT REFERENCES teams(id) ON DELETE SET NULL,
  playing_role TEXT NOT NULL DEFAULT '',
  batting_style TEXT NOT NULL DEFAULT '',
  bowling_style TEXT NOT NULL DEFAULT '',
  updated_at BIGINT NOT NULL DEFAULT 0
);

ALTER TABLE cricket_profiles ADD COLUMN IF NOT EXISTS team_id TEXT REFERENCES teams(id) ON DELETE SET NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_cricket_profiles_player
  ON cricket_profiles (player_id)
  WHERE player_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS user_favourite_teams (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  team_id TEXT NOT NULL REFERENCES teams(id) ON DELETE CASCADE,
  created_at BIGINT NOT NULL,
  PRIMARY KEY (user_id, team_id)
);

CREATE INDEX IF NOT EXISTS idx_fav_teams_team
  ON user_favourite_teams (team_id, user_id);

CREATE TABLE IF NOT EXISTS user_favourite_players (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  player_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at BIGINT NOT NULL,
  PRIMARY KEY (user_id, player_user_id),
  CHECK (user_id <> player_user_id)
);

CREATE INDEX IF NOT EXISTS idx_fav_players_player
  ON user_favourite_players (player_user_id, user_id);

CREATE TABLE IF NOT EXISTS user_cricket_interests (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  interest TEXT NOT NULL,
  created_at BIGINT NOT NULL,
  PRIMARY KEY (user_id, interest)
);

CREATE INDEX IF NOT EXISTS idx_cricket_interests_interest
  ON user_cricket_interests (lower(interest), user_id);

CREATE TABLE IF NOT EXISTS user_tournament_interests (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  tournament TEXT NOT NULL,
  created_at BIGINT NOT NULL,
  PRIMARY KEY (user_id, tournament)
);

CREATE INDEX IF NOT EXISTS idx_tournament_interests_tournament
  ON user_tournament_interests (lower(tournament), user_id);

CREATE TABLE IF NOT EXISTS cricket_groups (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  description TEXT NOT NULL DEFAULT '',
  city TEXT NOT NULL DEFAULT '',
  created_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS group_members (
  group_id TEXT NOT NULL REFERENCES cricket_groups(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role TEXT NOT NULL DEFAULT 'member',
  joined_at BIGINT NOT NULL,
  PRIMARY KEY (group_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_group_members_user
  ON group_members (user_id, group_id);

CREATE TABLE IF NOT EXISTS follows (
  id TEXT PRIMARY KEY,
  follower_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  following_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at BIGINT NOT NULL,
  CONSTRAINT uq_follows_pair UNIQUE (follower_id, following_id),
  CONSTRAINT chk_follows_self CHECK (follower_id <> following_id)
);

CREATE INDEX IF NOT EXISTS idx_follows_follower
  ON follows (follower_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_follows_following
  ON follows (following_id, created_at DESC);

CREATE TABLE IF NOT EXISTS user_blocks (
  blocker_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  blocked_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at BIGINT NOT NULL,
  PRIMARY KEY (blocker_id, blocked_id),
  CHECK (blocker_id <> blocked_id)
);

CREATE INDEX IF NOT EXISTS idx_user_blocks_blocked
  ON user_blocks (blocked_id, blocker_id);

CREATE TABLE IF NOT EXISTS user_mutes (
  muter_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  muted_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at BIGINT NOT NULL,
  PRIMARY KEY (muter_id, muted_id),
  CHECK (muter_id <> muted_id)
);

CREATE TABLE IF NOT EXISTS dismissed_suggestions (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  dismissed_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at BIGINT NOT NULL,
  PRIMARY KEY (user_id, dismissed_user_id)
);

CREATE INDEX IF NOT EXISTS idx_dismissed_suggestions_user
  ON dismissed_suggestions (user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS user_discovery_settings (
  user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  discoverable INTEGER NOT NULL DEFAULT 1,
  location_discovery INTEGER NOT NULL DEFAULT 0,
  dismissed_cooldown_days INTEGER NOT NULL DEFAULT 30,
  updated_at BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS recommendation_events (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  target_user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
  event TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT '',
  created_at BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_recommendation_events_user
  ON recommendation_events (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_recommendation_events_target
  ON recommendation_events (target_user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS recommendation_impressions (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  target_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  category TEXT NOT NULL DEFAULT '',
  created_at BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_recommendation_impressions_user
  ON recommendation_impressions (user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS notifications (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  actor_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  type TEXT NOT NULL,
  entity_id TEXT,
  is_read INTEGER NOT NULL DEFAULT 0,
  created_at BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_notifications_user
  ON notifications (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_notifications_unread
  ON notifications (user_id, is_read);
