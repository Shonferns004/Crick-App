-- Rebrand existing data from CrikApp to ActiScore.
-- Migration 001-007 already seeded the old brand into live rows, so re-run the
-- brand strings here once. Safe to run more than once.

ALTER TABLE matches
  ALTER COLUMN tournament SET DEFAULT 'ActiScore League';

UPDATE matches
   SET tournament = 'ActiScore League'
 WHERE tournament = 'CrikApp League';

UPDATE whatsapp_templates
   SET body = replace(body, 'CrikApp', 'ActiScore'),
       updated_at = (EXTRACT(EPOCH FROM NOW()) * 1000)::bigint
 WHERE body LIKE '%CrikApp%';
