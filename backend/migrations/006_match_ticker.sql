-- Per-match ticker line, editable from the app for PRO operators.
ALTER TABLE matches ADD COLUMN IF NOT EXISTS ticker_text TEXT;
