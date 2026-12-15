# Backup & restore runbook (Phase 11)

The database is Supabase PostgreSQL (session/transaction pooler). Never run destructive
operations on production without owner approval and a fresh backup.

## 1. Backup (before any release that ships migrations)

Use the **direct/session** connection string (port 5432 or `sslmode=require` URI) — not the
transaction pooler — for `pg_dump`:

```powershell
$env:PGPASSWORD = "<db-password>"
pg_dump "postgresql://postgres.<ref>@aws-1-ap-southeast-2.pooler.supabase.com:5432/postgres?sslmode=require" `
  --format=custom --no-owner --no-privileges `
  --file="backups/actiscore-$(Get-Date -Format yyyyMMdd-HHmm).dump"
```

Also export: `backend/.env` (secret store, not git), `schema_migrations` ledger
(`psql -c "SELECT filename, checksum FROM schema_migrations ORDER BY filename"`), and any
non-DB state (Render env vars, Cloudflare Worker config, admin TOTP bootstrap records are
held by operators only).

## 2. Restore rehearsal (scratch database, never production first)

```powershell
createdb actiscore_restore
pg_restore --no-owner --no-privileges --clean --if-exists `
  --dbname="postgresql://postgres@localhost:5432/actiscore_restore" backups/actiscore-YYYYMMDD-HHmm.dump
psql "postgresql://postgres@localhost:5432/actiscore_restore" -c "SELECT count(*) FROM schema_migrations; SELECT filename FROM schema_migrations ORDER BY filename DESC LIMIT 3;"
```

Then run the migration runner against the restored DB (with `DATABASE_URL` pointed at the
scratch database):

```powershell
cd backend
$env:DATABASE_URL = "postgresql://postgres@localhost:5432/actiscore_restore"
$env:PGSSL = "0"
node --no-warnings -e "import('./src/db.js').then(async (m) => { await m.initDb(); await m.pool.end(); })"
```

Expected: no new migrations applied (ledger matches checksums), exit code 0. If a migration
was edited after being applied the runner fails fast with a checksum error — add a new
migration instead.

## 3. Verification checklist after restore

- [ ] `GET /api/health` → `ok: true`; `GET /api/v1/health` and `/api/v1/ready` → ok
- [ ] Row counts: `schema_migrations`, `users`, `matches`, `ball_events`, `posts`, `orders`,
      `graphics_packages`, `notification_outbox`
- [ ] Sample read endpoints: `/api/v1/tournaments`, `/api/v1/matches/:id/scorecard`,
      `/api/v1/streams`
- [ ] Recompute a standings snapshot / match stats on a test match
- [ ] Confirm `schema_migrations` checksums match the backup ledger

## 4. Rollback policy

- Migrations are additive; roll back application code via Render redeploy of the previous
  commit. Database rollback is a forward fix (never drop columns in production without
  owner approval).
- Keep at least the last two backups before starting a multi-migration rollout.

## 5. Automated pre-deploy gate

`backend/scripts/load-smoke.mjs` can be pointed at a staging URL to sanity-check latency
and concurrency of key read endpoints before release. `STRICT_CONFIG=1` should be set in
CI and in production once all secrets are rotated.
