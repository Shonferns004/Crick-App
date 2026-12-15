-- Client-facing broadcast device pairing and match-scoped device access.
-- The desktop app (ActiScore Broadcast Connect) pairs with a scorer-generated
-- six-digit code and receives short-lived device tokens.

CREATE TABLE IF NOT EXISTS broadcast_devices (
  id TEXT PRIMARY KEY,
  user_id TEXT,
  name TEXT NOT NULL DEFAULT 'ActiScore Broadcast Connect',
  platform TEXT NOT NULL DEFAULT '',
  app_version TEXT NOT NULL DEFAULT '',
  match_id TEXT,
  engine TEXT NOT NULL DEFAULT '',
  capabilities JSONB NOT NULL DEFAULT '{}'::jsonb,
  status JSONB NOT NULL DEFAULT '{}'::jsonb,
  refresh_hash TEXT NOT NULL DEFAULT '',
  revoked_at BIGINT,
  connected INTEGER NOT NULL DEFAULT 0,
  connected_at BIGINT,
  last_seen_at BIGINT,
  created_at BIGINT NOT NULL,
  updated_at BIGINT
);

CREATE INDEX IF NOT EXISTS idx_broadcast_devices_match ON broadcast_devices(match_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_broadcast_devices_active ON broadcast_devices(revoked_at, connected);

CREATE TABLE IF NOT EXISTS broadcast_pairing_codes (
  code TEXT PRIMARY KEY,
  match_id TEXT NOT NULL,
  created_by TEXT,
  expires_at BIGINT NOT NULL,
  used_at BIGINT,
  device_id TEXT,
  created_at BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_broadcast_pairing_match ON broadcast_pairing_codes(match_id, expires_at DESC);

CREATE TABLE IF NOT EXISTS broadcast_audit (
  id TEXT PRIMARY KEY,
  match_id TEXT,
  device_id TEXT,
  event TEXT NOT NULL,
  detail JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_broadcast_audit_match ON broadcast_audit(match_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_broadcast_audit_device ON broadcast_audit(device_id, created_at DESC);
