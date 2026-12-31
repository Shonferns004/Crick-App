-- "Starts at" and "Ends at" can be chosen while scoring, before the place in
-- the video is known: how long before the ball the clip starts, and how long
-- it is. NULL is the usual clip.
ALTER TABLE highlights ADD COLUMN IF NOT EXISTS lead_seconds INTEGER;
ALTER TABLE highlights ADD COLUMN IF NOT EXISTS clip_seconds INTEGER;
