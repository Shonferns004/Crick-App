-- ActiScore V2 Phase 7 follow-up: explicit match finalisation audit columns.

ALTER TABLE matches ADD COLUMN IF NOT EXISTS finalised_at BIGINT;
ALTER TABLE matches ADD COLUMN IF NOT EXISTS finalised_by TEXT REFERENCES users(id) ON DELETE SET NULL;
