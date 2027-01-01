-- Stories: a photo, or somebody's innings of the year, for 24 hours. The
-- people who follow them see it on Home.
ALTER TABLE pictures DROP CONSTRAINT IF EXISTS pictures_kind_check;
ALTER TABLE pictures ADD CONSTRAINT pictures_kind_check CHECK (kind IN ('banner', 'logo', 'avatar', 'cover', 'story'));

CREATE TABLE IF NOT EXISTS stories (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN ('photo', 'innings')),
  picture_id TEXT UNIQUE REFERENCES pictures(id) ON DELETE CASCADE,
  caption TEXT NOT NULL DEFAULT '',
  -- The numbers as they were when it was shared, counted by the server.
  year INTEGER,
  cards JSONB,
  created_at BIGINT NOT NULL,
  expires_at BIGINT NOT NULL,
  CHECK ((kind = 'photo') = (picture_id IS NOT NULL)),
  CHECK ((kind = 'innings') = (cards IS NOT NULL AND year IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS idx_stories_user ON stories (user_id, expires_at);
CREATE INDEX IF NOT EXISTS idx_stories_expiry ON stories (expires_at);

CREATE TABLE IF NOT EXISTS story_marks (
  story_id TEXT NOT NULL REFERENCES stories(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  seen_at BIGINT NOT NULL,
  liked_at BIGINT,
  PRIMARY KEY (story_id, user_id)
);
CREATE INDEX IF NOT EXISTS idx_story_marks_user ON story_marks (user_id);

ALTER TABLE content_reports DROP CONSTRAINT IF EXISTS content_reports_entity_type_check;
ALTER TABLE content_reports ADD CONSTRAINT content_reports_entity_type_check
  CHECK (entity_type IN ('post', 'comment', 'user', 'conversation', 'media', 'review', 'story'));

-- Private: only the backend (owner of the tables) reads these.
ALTER TABLE stories ENABLE ROW LEVEL SECURITY;
ALTER TABLE story_marks ENABLE ROW LEVEL SECURITY;
