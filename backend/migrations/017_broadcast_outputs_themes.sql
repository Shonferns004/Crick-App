-- ActiScore V2 Phase 9: stable per-match graphics output tokens, theme
-- assignment/rollback history. Device pairing tables already exist (010).

CREATE TABLE IF NOT EXISTS overlay_outputs (
  id TEXT PRIMARY KEY,
  match_id TEXT NOT NULL REFERENCES matches(id) ON DELETE CASCADE,
  label TEXT NOT NULL DEFAULT '',
  kind TEXT NOT NULL DEFAULT 'graphics' CHECK (kind IN ('graphics')),
  token_hash TEXT NOT NULL UNIQUE,
  token_prefix TEXT NOT NULL DEFAULT '',
  created_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at BIGINT NOT NULL,
  revoked_at BIGINT,
  last_accessed_at BIGINT
);

CREATE INDEX IF NOT EXISTS idx_overlay_outputs_match ON overlay_outputs (match_id, created_at DESC);

CREATE TABLE IF NOT EXISTS match_theme_assignments (
  match_id TEXT PRIMARY KEY REFERENCES matches(id) ON DELETE CASCADE,
  slug TEXT NOT NULL DEFAULT '',
  package_id TEXT REFERENCES graphics_packages(id) ON DELETE SET NULL,
  updated_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  updated_at BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS match_theme_history (
  id TEXT PRIMARY KEY,
  match_id TEXT NOT NULL REFERENCES matches(id) ON DELETE CASCADE,
  slug TEXT NOT NULL DEFAULT '',
  package_id TEXT REFERENCES graphics_packages(id) ON DELETE SET NULL,
  changed_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  changed_at BIGINT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_match_theme_history_match
  ON match_theme_history (match_id, changed_at DESC);
