-- ActiScore V2 Phase 1 foundation.
-- Additive only: new columns, tables and indexes. Legacy rows stay readable and
-- unresolved ownership is left NULL (managed later by explicit backfill/admin).

-- Identity additions (OTP/onboarding columns are filled by Phase 2/3).
ALTER TABLE users ADD COLUMN IF NOT EXISTS phone_e164 TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS onboarding_completed_at BIGINT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS terms_version TEXT;
ALTER TABLE users ADD COLUMN IF NOT EXISTS terms_accepted_at BIGINT;

CREATE UNIQUE INDEX IF NOT EXISTS uq_users_phone_e164
  ON users (phone_e164) WHERE phone_e164 IS NOT NULL;

-- Resource ownership (nullable on legacy rows; policies treat NULL as admin-only).
ALTER TABLE teams ADD COLUMN IF NOT EXISTS owner_user_id TEXT REFERENCES users(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS idx_teams_owner ON teams (owner_user_id);

ALTER TABLE matches ADD COLUMN IF NOT EXISTS created_by TEXT REFERENCES users(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS idx_matches_created_by ON matches (created_by);

-- Rotating refresh-token sessions. Only SHA-256 hashes of refresh tokens are stored.
CREATE TABLE IF NOT EXISTS auth_sessions (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  family_id TEXT NOT NULL,
  refresh_hash TEXT NOT NULL UNIQUE,
  user_agent TEXT NOT NULL DEFAULT '',
  ip_hash TEXT NOT NULL DEFAULT '',
  created_at BIGINT NOT NULL,
  last_used_at BIGINT,
  expires_at BIGINT NOT NULL,
  revoked_at BIGINT,
  revoked_reason TEXT,
  replaced_by TEXT
);

CREATE INDEX IF NOT EXISTS idx_auth_sessions_user ON auth_sessions (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_auth_sessions_family ON auth_sessions (family_id);

-- Idempotent write replay support (Idempotency-Key header on /api/v1 writes).
CREATE TABLE IF NOT EXISTS idempotency_records (
  scope TEXT NOT NULL,
  key TEXT NOT NULL,
  user_id TEXT NOT NULL DEFAULT '',
  request_hash TEXT NOT NULL,
  status_code INTEGER NOT NULL,
  response_json JSONB NOT NULL,
  created_at BIGINT NOT NULL,
  expires_at BIGINT NOT NULL,
  PRIMARY KEY (scope, key)
);

CREATE INDEX IF NOT EXISTS idx_idempotency_expires ON idempotency_records (expires_at);

-- Append-only audit trail for v1 mutations.
CREATE TABLE IF NOT EXISTS audit_logs (
  id TEXT PRIMARY KEY,
  actor_user_id TEXT,
  action TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  detail JSONB NOT NULL DEFAULT '{}'::jsonb,
  ip_hash TEXT NOT NULL DEFAULT '',
  created_at BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_audit_entity ON audit_logs (entity_type, entity_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_audit_actor ON audit_logs (actor_user_id, created_at DESC);

-- Transactional outbox (used from Phase 2 onwards for notifications/WhatsApp jobs).
CREATE TABLE IF NOT EXISTS notification_outbox (
  id TEXT PRIMARY KEY,
  event_type TEXT NOT NULL,
  aggregate_type TEXT NOT NULL,
  aggregate_id TEXT NOT NULL,
  recipient_user_id TEXT,
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'claimed', 'processed', 'failed', 'cancelled')),
  attempts INTEGER NOT NULL DEFAULT 0,
  available_at BIGINT NOT NULL,
  locked_by TEXT,
  locked_at BIGINT,
  processed_at BIGINT,
  last_error TEXT,
  created_at BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_outbox_pending ON notification_outbox (status, available_at);
CREATE INDEX IF NOT EXISTS idx_outbox_aggregate ON notification_outbox (aggregate_type, aggregate_id);

-- Fenced worker leases (provider sockets, queue workers, replay workers).
CREATE TABLE IF NOT EXISTS job_leases (
  name TEXT PRIMARY KEY,
  owner TEXT NOT NULL,
  lease_until BIGINT NOT NULL,
  fencing_epoch BIGINT NOT NULL DEFAULT 0,
  updated_at BIGINT NOT NULL
);
