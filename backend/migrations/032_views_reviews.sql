-- Views of tournament and match pages: one per person per day.
CREATE TABLE IF NOT EXISTS page_views (
  kind TEXT NOT NULL CHECK (kind IN ('tournament', 'match')),
  entity_id TEXT NOT NULL,
  day INTEGER NOT NULL,
  -- Hash of the account or the phone, never the id itself. Rows of past days
  -- are deleted; only the totals below stay.
  viewer_key TEXT NOT NULL,
  PRIMARY KEY (kind, entity_id, day, viewer_key)
);
CREATE INDEX IF NOT EXISTS idx_page_views_day ON page_views (day);

CREATE TABLE IF NOT EXISTS page_view_days (
  kind TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  day INTEGER NOT NULL,
  views INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (kind, entity_id, day)
);

CREATE INDEX IF NOT EXISTS idx_tournament_follows_recent ON tournament_follows (tournament_id, created_at);
CREATE INDEX IF NOT EXISTS idx_tournaments_created_by ON tournaments (created_by);
CREATE INDEX IF NOT EXISTS idx_tournaments_owner ON tournaments (owner_user_id);

-- One review per person per organiser; it can be changed later.
CREATE TABLE IF NOT EXISTS organiser_reviews (
  id TEXT PRIMARY KEY,
  organiser_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  reviewer_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  rating INTEGER NOT NULL CHECK (rating BETWEEN 1 AND 5),
  body TEXT NOT NULL DEFAULT '',
  hidden_at BIGINT,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL,
  UNIQUE (organiser_user_id, reviewer_user_id),
  CHECK (organiser_user_id <> reviewer_user_id)
);
CREATE INDEX IF NOT EXISTS idx_organiser_reviews_list
  ON organiser_reviews (organiser_user_id, updated_at DESC, id DESC) WHERE hidden_at IS NULL;

ALTER TABLE page_views ENABLE ROW LEVEL SECURITY;
ALTER TABLE page_view_days ENABLE ROW LEVEL SECURITY;
ALTER TABLE organiser_reviews ENABLE ROW LEVEL SECURITY;
