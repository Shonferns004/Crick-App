-- CrikApp broadcast theme system (Supabase/Postgres)
-- Safe, additive migration. Does not touch the legacy `graphics` table.

CREATE TABLE IF NOT EXISTS broadcast_themes (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  category TEXT NOT NULL DEFAULT 'custom',
  thumbnail_url TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'published', 'archived')),
  canvas_width INTEGER NOT NULL DEFAULT 1920,
  canvas_height INTEGER NOT NULL DEFAULT 1080,
  background TEXT NOT NULL DEFAULT 'transparent',
  global_tokens JSONB NOT NULL DEFAULT '{}'::jsonb,
  config JSONB NOT NULL DEFAULT '{}'::jsonb,
  published_version_id TEXT,
  version INTEGER NOT NULL DEFAULT 1,
  created_by TEXT,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS theme_components (
  id TEXT PRIMARY KEY,
  theme_id TEXT NOT NULL REFERENCES broadcast_themes(id) ON DELETE CASCADE,
  component_key TEXT NOT NULL,
  name TEXT NOT NULL,
  type TEXT NOT NULL,
  config JSONB NOT NULL DEFAULT '{}'::jsonb,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL,
  UNIQUE (theme_id, component_key)
);

CREATE TABLE IF NOT EXISTS theme_versions (
  id TEXT PRIMARY KEY,
  theme_id TEXT NOT NULL REFERENCES broadcast_themes(id) ON DELETE CASCADE,
  version INTEGER NOT NULL,
  snapshot JSONB NOT NULL,
  status TEXT NOT NULL DEFAULT 'published',
  created_by TEXT,
  created_at BIGINT NOT NULL,
  UNIQUE (theme_id, version)
);

CREATE TABLE IF NOT EXISTS match_theme_assignments (
  id TEXT PRIMARY KEY,
  match_id TEXT NOT NULL,
  theme_id TEXT NOT NULL REFERENCES broadcast_themes(id) ON DELETE CASCADE,
  theme_version_id TEXT NOT NULL REFERENCES theme_versions(id) ON DELETE RESTRICT,
  active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL
);

-- Authoritative broadcast control state (preview/program).
CREATE TABLE IF NOT EXISTS broadcast_state (
  match_id TEXT PRIMARY KEY,
  theme_id TEXT,
  program_key TEXT,
  preview_key TEXT,
  sequence BIGINT NOT NULL DEFAULT 0,
  updated_at BIGINT NOT NULL
);

-- Standalone HTML/CSS/JS graphics packages (the broadcast runtime format).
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
  mime TEXT NOT NULL DEFAULT 'image/png',
  data_url TEXT NOT NULL,
  size INTEGER NOT NULL DEFAULT 0,
  created_at BIGINT NOT NULL,
  UNIQUE (package_id, path)
);

CREATE INDEX IF NOT EXISTS idx_package_files_pkg ON package_files(package_id);
CREATE INDEX IF NOT EXISTS idx_package_assets_pkg ON package_assets(package_id);

CREATE UNIQUE INDEX IF NOT EXISTS uq_match_theme_active
  ON match_theme_assignments(match_id)
  WHERE active = TRUE;

CREATE INDEX IF NOT EXISTS idx_theme_components_theme
  ON theme_components(theme_id, sort_order);

CREATE INDEX IF NOT EXISTS idx_theme_versions_theme
  ON theme_versions(theme_id, version DESC);

CREATE INDEX IF NOT EXISTS idx_broadcast_themes_status
  ON broadcast_themes(status, updated_at DESC);

CREATE TABLE IF NOT EXISTS theme_assets (
  id TEXT PRIMARY KEY,
  theme_id TEXT NOT NULL REFERENCES broadcast_themes(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  mime TEXT NOT NULL DEFAULT 'image/png',
  size INTEGER NOT NULL DEFAULT 0,
  data_url TEXT NOT NULL,
  created_at BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_theme_assets_theme
  ON theme_assets(theme_id, created_at DESC);

-- Match squads used by Playing XI / Player Detail graphics.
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

-- RLS: only the backend/service role mutates themes. Published reads are allowed.
ALTER TABLE broadcast_themes ENABLE ROW LEVEL SECURITY;
ALTER TABLE theme_components ENABLE ROW LEVEL SECURITY;
ALTER TABLE theme_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE match_theme_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE theme_assets ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'broadcast_themes' AND policyname = 'public read published themes') THEN
    CREATE POLICY "public read published themes" ON broadcast_themes
      FOR SELECT USING (status = 'published');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'theme_components' AND policyname = 'public read published components') THEN
    CREATE POLICY "public read published components" ON theme_components
      FOR SELECT USING (
        EXISTS (
          SELECT 1 FROM broadcast_themes t
          WHERE t.id = theme_components.theme_id AND t.status = 'published'
        )
      );
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'theme_versions' AND policyname = 'public read published versions') THEN
    CREATE POLICY "public read published versions" ON theme_versions
      FOR SELECT USING (status = 'published');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'match_theme_assignments' AND policyname = 'public read match assignments') THEN
    CREATE POLICY "public read match assignments" ON match_theme_assignments
      FOR SELECT USING (active = TRUE);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'theme_assets' AND policyname = 'public read published assets') THEN
    CREATE POLICY "public read published assets" ON theme_assets
      FOR SELECT USING (
        EXISTS (
          SELECT 1 FROM broadcast_themes t
          WHERE t.id = theme_assets.theme_id AND t.status = 'published'
        )
      );
  END IF;
END $$;
