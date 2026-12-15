-- ActiScore OBS overlay packages (Supabase/Postgres).
-- The old theme/graphics studio tables are removed on purpose.

DROP TABLE IF EXISTS match_theme_assignments CASCADE;
DROP TABLE IF EXISTS theme_versions CASCADE;
DROP TABLE IF EXISTS theme_components CASCADE;
DROP TABLE IF EXISTS theme_assets CASCADE;
DROP TABLE IF EXISTS broadcast_themes CASCADE;
DROP TABLE IF EXISTS broadcast_state CASCADE;
DROP TABLE IF EXISTS graphics CASCADE;

-- Remove the old built-in starter package; overlays now come from ZIP imports.
-- Guarded so a fresh database (where graphics_packages does not exist yet) can run this migration.
DO $$
BEGIN
  IF to_regclass('public.graphics_packages') IS NOT NULL THEN
    DELETE FROM graphics_packages WHERE slug = 'premium-cricket-starter';
  END IF;
END $$;

-- Imported ZIP overlays (HTML/CSS/JS, or Cricket Motion Studio exports).
CREATE TABLE IF NOT EXISTS graphics_packages (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  version TEXT NOT NULL DEFAULT '1.0.0',
  description TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'published', 'archived')),
  manifest JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS package_files (
  package_id TEXT NOT NULL REFERENCES graphics_packages(id) ON DELETE CASCADE,
  path TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT 'text',
  content TEXT NOT NULL DEFAULT '',
  updated_at BIGINT NOT NULL,
  PRIMARY KEY (package_id, path)
);

CREATE TABLE IF NOT EXISTS package_assets (
  id TEXT PRIMARY KEY,
  package_id TEXT NOT NULL REFERENCES graphics_packages(id) ON DELETE CASCADE,
  path TEXT NOT NULL,
  name TEXT NOT NULL,
  mime TEXT NOT NULL DEFAULT 'application/octet-stream',
  data_url TEXT NOT NULL,
  size INTEGER NOT NULL DEFAULT 0,
  created_at BIGINT NOT NULL,
  UNIQUE (package_id, path)
);

CREATE INDEX IF NOT EXISTS idx_package_files_pkg ON package_files(package_id);
CREATE INDEX IF NOT EXISTS idx_package_assets_pkg ON package_assets(package_id);
CREATE INDEX IF NOT EXISTS idx_graphics_packages_status ON graphics_packages(status, updated_at DESC);

-- Match squads used by scoring and the imported graphics.
CREATE TABLE IF NOT EXISTS match_players (
  match_id TEXT NOT NULL,
  team_id TEXT NOT NULL,
  player_id TEXT NOT NULL,
  batting_order INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (match_id, player_id)
);

-- Fields the Flutter models already use.
ALTER TABLE matches ADD COLUMN IF NOT EXISTS toss_winner_id TEXT;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS toss_decision TEXT NOT NULL DEFAULT 'bat';
ALTER TABLE matches ADD COLUMN IF NOT EXISTS completed_at BIGINT;
ALTER TABLE ball_events ADD COLUMN IF NOT EXISTS dismissed_player_id TEXT;
ALTER TABLE ball_events ADD COLUMN IF NOT EXISTS fielder_id TEXT;
