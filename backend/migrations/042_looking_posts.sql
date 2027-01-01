-- "Looking for" posts say what, when and where in fields of their own, so that
-- they can be filtered by city and go away when their day is over.
ALTER TABLE posts ADD COLUMN IF NOT EXISTS details JSONB NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE posts ADD COLUMN IF NOT EXISTS city TEXT NOT NULL DEFAULT '';
ALTER TABLE posts ADD COLUMN IF NOT EXISTS city_key TEXT NOT NULL DEFAULT '';
-- 'message': a request in the app. 'whatsapp': the author agreed that signed-in
-- people who tap Contact may see their WhatsApp number.
ALTER TABLE posts ADD COLUMN IF NOT EXISTS contact TEXT NOT NULL DEFAULT 'message';
ALTER TABLE posts ADD COLUMN IF NOT EXISTS open_until BIGINT;
CREATE INDEX IF NOT EXISTS idx_posts_list ON posts (kind, created_at DESC) WHERE hidden = 0;
