-- Tournament gallery. The files are in Supabase Storage; the phone sends them
-- there with a signed link, so photos never pass through this server.
CREATE TABLE IF NOT EXISTS tournament_media (
  id TEXT PRIMARY KEY,
  -- No reference: when a tournament is deleted its files still have to be removed.
  tournament_id TEXT NOT NULL,
  -- pending: link given, not checked yet. ready: shown. deleting: files go next.
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'ready', 'deleting')),
  path TEXT NOT NULL,
  thumb_path TEXT NOT NULL,
  mime TEXT NOT NULL,
  width INTEGER NOT NULL,
  height INTEGER NOT NULL,
  bytes INTEGER NOT NULL DEFAULT 0,
  caption TEXT NOT NULL DEFAULT '',
  added_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  client_id TEXT NOT NULL,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL,
  UNIQUE (tournament_id, client_id)
);
CREATE INDEX IF NOT EXISTS idx_tournament_media_ready
  ON tournament_media (tournament_id, created_at DESC, id DESC) WHERE status = 'ready';
CREATE INDEX IF NOT EXISTS idx_tournament_media_cleanup
  ON tournament_media (updated_at) WHERE status <> 'ready';
CREATE INDEX IF NOT EXISTS idx_tournament_media_user ON tournament_media (added_by, created_at);
ALTER TABLE tournament_media ENABLE ROW LEVEL SECURITY;
