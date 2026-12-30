-- Messages between a person and a tournament's organiser. The first message is
-- a request; both can write once the organiser has accepted it.
CREATE TABLE IF NOT EXISTS conversations (
  id TEXT PRIMARY KEY,
  tournament_id TEXT REFERENCES tournaments(id) ON DELETE SET NULL,
  -- Kept so the chat still says what it is about when the tournament is gone.
  tournament_name TEXT NOT NULL DEFAULT '',
  requester_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  organiser_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted', 'rejected')),
  -- Number of the last message, and the last one each side has read.
  message_seq INTEGER NOT NULL DEFAULT 0,
  requester_read INTEGER NOT NULL DEFAULT 0,
  organiser_read INTEGER NOT NULL DEFAULT 0,
  -- When each side agreed to show their WhatsApp number; NULL while they have not.
  requester_whatsapp_at BIGINT,
  organiser_whatsapp_at BIGINT,
  last_message TEXT NOT NULL DEFAULT '',
  last_sender_id TEXT,
  last_message_at BIGINT NOT NULL,
  requested_at BIGINT NOT NULL,
  responded_at BIGINT,
  created_at BIGINT NOT NULL,
  CHECK (requester_id <> organiser_id)
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_conversations_request
  ON conversations (tournament_id, requester_id, organiser_id) WHERE tournament_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_conversations_organiser ON conversations (organiser_id, last_message_at DESC);
CREATE INDEX IF NOT EXISTS idx_conversations_requester ON conversations (requester_id, last_message_at DESC);

CREATE TABLE IF NOT EXISTS messages (
  id TEXT PRIMARY KEY,
  conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  seq INTEGER NOT NULL,
  sender_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  -- text, or whatsapp when the sender shared their number.
  kind TEXT NOT NULL DEFAULT 'text' CHECK (kind IN ('text', 'whatsapp')),
  body TEXT NOT NULL DEFAULT '',
  -- Made by the phone: a message sent again after a lost answer is saved once.
  client_id TEXT NOT NULL,
  created_at BIGINT NOT NULL,
  UNIQUE (conversation_id, seq),
  UNIQUE (conversation_id, client_id)
);

-- Requests are counted per person per day.
CREATE TABLE IF NOT EXISTS message_request_log (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at BIGINT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_message_request_log ON message_request_log (user_id, created_at);

-- Chats, gallery photos and reviews can be reported like posts. The context
-- holds what the reporter saw, so an admin does not need access to the chat.
ALTER TABLE content_reports DROP CONSTRAINT IF EXISTS content_reports_entity_type_check;
ALTER TABLE content_reports ADD CONSTRAINT content_reports_entity_type_check
  CHECK (entity_type IN ('post', 'comment', 'user', 'conversation', 'media', 'review'));
ALTER TABLE content_reports ADD COLUMN IF NOT EXISTS context JSONB;

-- Private: only the backend (owner of the tables) reads these. Supabase's anon
-- and authenticated roles have SELECT on every table, so rows are closed here.
ALTER TABLE conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE message_request_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE content_reports ENABLE ROW LEVEL SECURITY;
