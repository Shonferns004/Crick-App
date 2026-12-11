-- ActiScore officials + WhatsApp (Baileys) notifications.

CREATE TABLE IF NOT EXISTS officials (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  phone TEXT NOT NULL,
  role TEXT NOT NULL DEFAULT 'umpire',
  active INTEGER NOT NULL DEFAULT 1,
  notes TEXT NOT NULL DEFAULT '',
  created_at BIGINT NOT NULL,
  updated_at BIGINT
);

CREATE INDEX IF NOT EXISTS idx_officials_role ON officials(role, active);
CREATE INDEX IF NOT EXISTS idx_officials_phone ON officials(phone);

CREATE TABLE IF NOT EXISTS match_officials (
  id TEXT PRIMARY KEY,
  match_id TEXT NOT NULL,
  official_id TEXT,
  role TEXT NOT NULL,
  name TEXT NOT NULL,
  phone TEXT NOT NULL,
  template_key TEXT NOT NULL DEFAULT 'officials_assignment',
  message_status TEXT NOT NULL DEFAULT 'queued',
  wa_message_id TEXT,
  error TEXT,
  assigned_at BIGINT NOT NULL,
  sent_at BIGINT
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_match_officials_unique
  ON match_officials(match_id, phone, role);
CREATE INDEX IF NOT EXISTS idx_match_officials_match
  ON match_officials(match_id, assigned_at);

CREATE TABLE IF NOT EXISTS whatsapp_auth (
  session_id TEXT NOT NULL,
  auth_key TEXT NOT NULL,
  value JSONB NOT NULL,
  updated_at BIGINT NOT NULL,
  PRIMARY KEY(session_id, auth_key)
);

CREATE TABLE IF NOT EXISTS whatsapp_templates (
  template_key TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  body TEXT NOT NULL,
  enabled INTEGER NOT NULL DEFAULT 1,
  updated_at BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS whatsapp_messages (
  id TEXT PRIMARY KEY,
  match_id TEXT,
  official_id TEXT,
  phone TEXT NOT NULL,
  template_key TEXT,
  body TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'queued',
  wa_message_id TEXT,
  error TEXT,
  created_at BIGINT NOT NULL,
  sent_at BIGINT
);

CREATE INDEX IF NOT EXISTS idx_whatsapp_messages_status
  ON whatsapp_messages(status, created_at);
CREATE INDEX IF NOT EXISTS idx_whatsapp_messages_match
  ON whatsapp_messages(match_id, created_at);

INSERT INTO whatsapp_templates (template_key, name, body, enabled, updated_at)
VALUES
  (
    'officials_assignment',
    'Officials assignment',
    'Hi {{officialName}}, you are assigned as {{role}} for {{teamA}} vs {{teamB}} ({{tournament}}).

Match ID: {{matchId}}
Date: {{date}}
Venue: {{venue}}

— ActiScore',
    1,
    (EXTRACT(EPOCH FROM NOW()) * 1000)::bigint
  ),
  (
    'match_reminder',
    'Match reminder',
    'Hi {{officialName}}, reminder: you are the {{role}} for {{teamA}} vs {{teamB}}.

Match ID: {{matchId}}
Date: {{date}}
Venue: {{venue}}

— ActiScore',
    1,
    (EXTRACT(EPOCH FROM NOW()) * 1000)::bigint
  ),
  (
    'match_result',
    'Match result',
    '{{teamA}} vs {{teamB}} result:

{{resultText}}

Match ID: {{matchId}}
Venue: {{venue}}

— ActiScore',
    1,
    (EXTRACT(EPOCH FROM NOW()) * 1000)::bigint
  ),
  (
    'custom',
    'Custom message',
    'Hi {{officialName}},

{{customMessage}}

Match ID: {{matchId}}
— ActiScore',
    1,
    (EXTRACT(EPOCH FROM NOW()) * 1000)::bigint
  )
ON CONFLICT (template_key) DO NOTHING;
