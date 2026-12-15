-- ActiScore V2 Phase 2: OTP auth, individual admin accounts, WhatsApp provider layer,
-- encrypted credentials, templates/routing and a durable PostgreSQL job queue.
-- Additive only.

ALTER TABLE users ADD COLUMN IF NOT EXISTS phone_verified_at BIGINT;

ALTER TABLE whatsapp_templates ADD COLUMN IF NOT EXISTS category TEXT NOT NULL DEFAULT 'CUSTOM';
ALTER TABLE whatsapp_templates ADD COLUMN IF NOT EXISTS description TEXT NOT NULL DEFAULT '';
ALTER TABLE whatsapp_templates ADD COLUMN IF NOT EXISTS version INTEGER NOT NULL DEFAULT 1;

CREATE TABLE IF NOT EXISTS otp_challenges (
  id TEXT PRIMARY KEY,
  phone_e164 TEXT NOT NULL,
  purpose TEXT NOT NULL DEFAULT 'login',
  digest TEXT NOT NULL,
  provider_account_id TEXT,
  expires_at BIGINT NOT NULL,
  resend_available_at BIGINT NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  max_attempts INTEGER NOT NULL DEFAULT 5,
  consumed_at BIGINT,
  superseded_at BIGINT,
  created_at BIGINT NOT NULL,
  request_ip_hash TEXT NOT NULL DEFAULT '',
  delivery_status TEXT NOT NULL DEFAULT 'pending'
);

CREATE INDEX IF NOT EXISTS idx_otp_phone_created ON otp_challenges (phone_e164, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_otp_ip_created ON otp_challenges (request_ip_hash, created_at DESC);

CREATE TABLE IF NOT EXISTS app_settings (
  key TEXT PRIMARY KEY,
  value JSONB NOT NULL DEFAULT '{}'::jsonb,
  updated_at BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS admin_users (
  id TEXT PRIMARY KEY,
  username TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  role TEXT NOT NULL DEFAULT 'admin',
  totp_secret_enc TEXT NOT NULL DEFAULT '',
  mfa_enabled INTEGER NOT NULL DEFAULT 1,
  created_at BIGINT NOT NULL,
  disabled_at BIGINT,
  last_login_at BIGINT
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_admin_users_username ON admin_users (lower(username));

CREATE TABLE IF NOT EXISTS admin_sessions (
  id TEXT PRIMARY KEY,
  admin_user_id TEXT NOT NULL REFERENCES admin_users(id) ON DELETE CASCADE,
  token_hash TEXT NOT NULL UNIQUE,
  created_at BIGINT NOT NULL,
  expires_at BIGINT NOT NULL,
  revoked_at BIGINT
);

CREATE INDEX IF NOT EXISTS idx_admin_sessions_admin ON admin_sessions (admin_user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS whatsapp_accounts (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  provider TEXT NOT NULL CHECK (provider IN ('baileys', 'meta', 'mock')),
  status TEXT NOT NULL DEFAULT 'active',
  config_enc TEXT NOT NULL DEFAULT '',
  capabilities JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL,
  last_health_at BIGINT,
  last_error TEXT
);

CREATE TABLE IF NOT EXISTS whatsapp_routing_rules (
  category TEXT PRIMARY KEY,
  provider_account_id TEXT REFERENCES whatsapp_accounts(id) ON DELETE SET NULL,
  template_key TEXT NOT NULL DEFAULT '',
  enabled INTEGER NOT NULL DEFAULT 1,
  version INTEGER NOT NULL DEFAULT 1,
  updated_at BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS whatsapp_template_mappings (
  id TEXT PRIMARY KEY,
  template_key TEXT NOT NULL,
  provider TEXT NOT NULL,
  provider_template_name TEXT NOT NULL DEFAULT '',
  language TEXT NOT NULL DEFAULT 'en',
  components JSONB NOT NULL DEFAULT '[]'::jsonb,
  status TEXT NOT NULL DEFAULT 'draft',
  updated_at BIGINT NOT NULL,
  UNIQUE (template_key, provider)
);

CREATE TABLE IF NOT EXISTS whatsapp_jobs (
  id TEXT PRIMARY KEY,
  category TEXT NOT NULL,
  recipient TEXT NOT NULL,
  template_key TEXT NOT NULL DEFAULT '',
  payload_enc TEXT,
  status TEXT NOT NULL DEFAULT 'queued'
    CHECK (status IN ('queued', 'claimed', 'accepted', 'delivered', 'read', 'failed', 'expired', 'cancelled', 'unknown', 'dead_letter')),
  priority INTEGER NOT NULL DEFAULT 5,
  attempts INTEGER NOT NULL DEFAULT 0,
  max_attempts INTEGER NOT NULL DEFAULT 3,
  provider_account_id TEXT,
  provider_message_id TEXT,
  idempotency_key TEXT UNIQUE,
  available_at BIGINT NOT NULL,
  locked_by TEXT,
  locked_at BIGINT,
  lease_until BIGINT,
  error TEXT,
  challenge_id TEXT,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL,
  accepted_at BIGINT,
  delivered_at BIGINT
);

CREATE INDEX IF NOT EXISTS idx_whatsapp_jobs_due ON whatsapp_jobs (status, priority, available_at);
CREATE INDEX IF NOT EXISTS idx_whatsapp_jobs_challenge ON whatsapp_jobs (challenge_id);

CREATE TABLE IF NOT EXISTS whatsapp_message_attempts (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL,
  provider_account_id TEXT,
  status TEXT NOT NULL,
  error TEXT,
  started_at BIGINT NOT NULL,
  finished_at BIGINT
);

CREATE INDEX IF NOT EXISTS idx_wa_attempts_job ON whatsapp_message_attempts (job_id, started_at DESC);

CREATE TABLE IF NOT EXISTS whatsapp_delivery_events (
  id TEXT PRIMARY KEY,
  provider TEXT NOT NULL,
  provider_message_id TEXT NOT NULL,
  event TEXT NOT NULL,
  occurred_at BIGINT NOT NULL,
  raw JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at BIGINT NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_wa_delivery_event
  ON whatsapp_delivery_events (provider, provider_message_id, event, occurred_at);

CREATE TABLE IF NOT EXISTS whatsapp_consents (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  category TEXT NOT NULL,
  channel TEXT NOT NULL DEFAULT 'whatsapp',
  granted INTEGER NOT NULL DEFAULT 1,
  updated_at BIGINT NOT NULL,
  PRIMARY KEY (user_id, category, channel)
);
