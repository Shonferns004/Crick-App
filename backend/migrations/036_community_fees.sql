-- What people in the Community lists ask for, in rupees; empty when they did not say.
ALTER TABLE community_profiles ADD COLUMN IF NOT EXISTS rate_match INTEGER CHECK (rate_match BETWEEN 1 AND 1000000);
ALTER TABLE community_profiles ADD COLUMN IF NOT EXISTS rate_day INTEGER CHECK (rate_day BETWEEN 1 AND 1000000);
-- An academy's fee for a month, box cricket and nets for an hour.
ALTER TABLE community_places ADD COLUMN IF NOT EXISTS price INTEGER CHECK (price BETWEEN 1 AND 1000000);
