# ActiScore V2 — Release readiness checklist (Phase 11)

Status as of 2026-12-15. Tick only with real evidence.

## Automated gates (local evidence)

- [x] Backend unit/HTTP tests: `cd backend && npm test` → 93 pass / 0 fail
- [x] Bridge tests: `cd bridge && npm test` → 3 pass / 0 fail
- [x] Flutter tests: `cd sports && flutter test` → 118 pass / 0 fail
- [x] Admin build: `cd admin && npm run build`
- [x] Migrations 001–018 applied on fresh PostgreSQL with ledger/checksum runner + per-phase PG smoke (incl. concurrent capacity race, concurrent scoring command race)
- [x] CI workflow added: `.github/workflows/v2-ci.yml` (backend/admin/bridge/flutter)
- [ ] CI run green on GitHub (needs push)
- [ ] Backup + restore rehearsal executed on scratch DB (`docs/BACKUP_RESTORE.md`) — runbook ready, **not yet executed**
- [ ] Load smoke run against staging (`node backend/scripts/load-smoke.mjs <url>`) — script ready, **not yet executed**

## Security / launch blockers

- [ ] Rotate `JWT_SECRET`, `ADMIN_KEY`, `REPLAY_BRIDGE_TOKEN` in Render; rotate `SYNC_KEY` only after app switches off legacy snapshot writes
- [ ] Set `CREDENTIAL_ENCRYPTION_KEY`, `OTP_HMAC_KEY` (required in production for encrypted credentials + OTP), `STRICT_CONFIG=1`
- [ ] Individual admin account created (`npm run admin:create`), TOTP enrolled
- [ ] RLS/grants review for Supabase (legacy public grants still present)
- [ ] Legacy `/api` shared-key write paths retired once Flutter writes move to `/api/v1` commands (Phase 7 client work)
- [ ] Untrusted overlay package JS sandboxing (separate origin) — **not done**; header-level CSP/nosniff/referrer hardening applied to `/package-files/*` (seventeenth pass, `security/headers.js`)
- [ ] Meta Cloud API app/templates/webhook verified live (or explicit Baileys-risk sign-off) — **no credentials used**
- [ ] `ANDROID_ASSETLINKS_SHA256` set to release fingerprint
- [ ] Legal/privacy/age/retention policy and consent copy approved by owner

## UI / client work remaining before public launch

- Flutter: switch scoring writes to online v1 commands (**offline SQLite outbox descoped by owner — app stays online-only**); organiser/tournament/team management screens; officials/notifications/stats screens; broadcast theme/output/device screens; Community/Looking/Store now server-backed via SocialStore/v1 API (comments/report UI polish pending)
- Admin: moderation, streams, entitlements, tournaments/registrations review screens (APIs exist)
- Overlay/bridge: v1 committed score events fan-out to OBS overlay; device-scoped replay command enforcement

## Monitoring & operations

- [ ] Structured logs/request IDs are emitted by `/api/v1`; add provider + queue dashboards/alerts
- [ ] Uptime/health checks on `/api/v1/ready`; Cloudflare keepalive Worker confirmed active
- [ ] Reliable worker host decided (Render free sleep interrupts Baileys sockets/jobs) — owner cost decision
