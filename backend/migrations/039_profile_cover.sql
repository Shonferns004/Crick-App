-- The wide picture behind a person's profile picture. Empty shows one that
-- goes with the profile picture.
ALTER TABLE users ADD COLUMN IF NOT EXISTS cover_url TEXT NOT NULL DEFAULT '';

-- A cover a person uploads is theirs: it goes when the account is deleted.
ALTER TABLE pictures DROP CONSTRAINT IF EXISTS pictures_kind_check;
ALTER TABLE pictures ADD CONSTRAINT pictures_kind_check CHECK (kind IN ('banner', 'logo', 'avatar', 'cover'));
