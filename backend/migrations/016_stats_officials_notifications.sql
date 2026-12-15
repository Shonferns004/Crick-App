-- ActiScore V2 Phase 8: assignment lifecycle, notification preferences,
-- transactional outbox hardening and revision-aware match stats snapshots.

ALTER TABLE match_officials ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'assigned';
ALTER TABLE match_officials ADD COLUMN IF NOT EXISTS user_id TEXT;
ALTER TABLE match_officials ADD COLUMN IF NOT EXISTS responded_at BIGINT;
ALTER TABLE match_officials ADD COLUMN IF NOT EXISTS is_replacement_of TEXT;
ALTER TABLE match_officials ADD COLUMN IF NOT EXISTS updated_at BIGINT;

CREATE INDEX IF NOT EXISTS idx_match_officials_user ON match_officials (user_id, status);

CREATE TABLE IF NOT EXISTS user_notification_preferences (
  user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  in_app INTEGER NOT NULL DEFAULT 1,
  whatsapp INTEGER NOT NULL DEFAULT 1,
  push INTEGER NOT NULL DEFAULT 0,
  categories JSONB NOT NULL DEFAULT '{}'::jsonb,
  updated_at BIGINT NOT NULL
);

ALTER TABLE notification_outbox ADD COLUMN IF NOT EXISTS dedupe_key TEXT;
ALTER TABLE notification_outbox ADD COLUMN IF NOT EXISTS lease_until BIGINT;

CREATE UNIQUE INDEX IF NOT EXISTS uq_outbox_dedupe
  ON notification_outbox (dedupe_key) WHERE dedupe_key IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_outbox_due ON notification_outbox (status, available_at);

CREATE TABLE IF NOT EXISTS match_stats_snapshots (
  match_id TEXT PRIMARY KEY REFERENCES matches(id) ON DELETE CASCADE,
  revision INTEGER NOT NULL,
  computed_at BIGINT NOT NULL,
  payload JSONB NOT NULL DEFAULT '{}'::jsonb
);
