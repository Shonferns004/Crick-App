-- Community: clubs and associations next to academies and box cricket, and a
-- photo for every place and ground.
ALTER TABLE community_places DROP CONSTRAINT IF EXISTS community_places_kind_check;
ALTER TABLE community_places ADD CONSTRAINT community_places_kind_check
  CHECK (kind IN ('academy', 'box_cricket', 'club', 'association'));
ALTER TABLE community_places ADD COLUMN IF NOT EXISTS photo_url TEXT NOT NULL DEFAULT '';
ALTER TABLE grounds ADD COLUMN IF NOT EXISTS photo_url TEXT NOT NULL DEFAULT '';
