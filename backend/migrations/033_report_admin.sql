-- 033: reports are answered by admins, who are not rows in users. With this
-- link every "resolve" or "dismiss" in the admin panel failed.

ALTER TABLE content_reports DROP CONSTRAINT IF EXISTS content_reports_resolved_by_fkey;
