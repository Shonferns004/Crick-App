# ActiScore V2 — Task Tracker

> **Owner decision (2026-12-15): Flutter offline scoring / SQLite outbox is descoped. The app remains online-only; do not schedule offline outbox work unless the owner asks again.**

Last updated: 2026-12-15
Source of truth for the detailed spec: `ActiScore_V2/` (`AGENTS.md`, `PLAN.md`, `docs/SYSTEM_DESIGN.md`, `docs/ONBOARDING.md`, `docs/WHATSAPP.md`, `docs/DATA_API.md`).

**Overall status: NOT everything is done.** Phases 0, 1, 2 (backend + admin UI) are done; Phases 3 (core onboarding), 4 (core), 5 (core + public web registration + Flutter tournament screen), 6 (core fixtures/standings backend), 7 (core authoritative scoring backend), 8 (core stats/officials/notifications backend) 9 (core broadcast backend) and 10 (core community/store/watch backend) are implemented and verified locally. Phase 11 release hardening and UI/offline follow-ups remain.

> Live provider tests (real Baileys QR session, real Meta Cloud API send) and production deployment/secret rotation were **not** performed — no credentials/infrastructure access was used.

---

## Status at a glance

| Phase | Status | Done | Remaining |
|---|---|---|---|
| 0 Audit | ✅ Done | Repo/route/schema/screen inventory, gap analysis, issue register, migration/backup plan, baseline tests | — |
| 1 Foundation | ✅ Done | `/api/v1`, migration ledger/lock/checksums, session model, policies, safe projections, idempotency, audit, config guards | Secret rotation on Render (owner) |
| 2 WhatsApp + auth | ✅ Done (live provider verification pending) | Provider adapters, OTP auth, encryption, durable queue, admin accounts + TOTP MFA/step-up, admin APIs, Meta webhook, **admin React provider console (login, accounts/QR, routing, OTP policy, templates/mappings, queue, audit, step-up modal)** | Live Baileys QR/Meta Cloud tests with real credentials, encrypt legacy `whatsapp_auth` rows |
| 3 Onboarding | 🟡 Core done | Welcome/Phone/OTP/Profile/Cricket setup/Finish, guest browse, secure storage, v1 client, App Links + pending route, public tournament screen | Player claim candidates, personalise follows, settings (change number/recovery/deletion), assetlinks fingerprint |
| 4 Teams | 🟡 Core done | Migration 013 memberships + invitations; owner auto-member; staff roles owner/captain/manager; hashed single-use expiring/revocable invitations + accept; `/me/teams` roles; member role/remove; add-player endpoint; tests | Player claims review UI/API, ownership transfer, Flutter team management screens |
| 5 Tournaments | 🟡 Core done | Draft→publish, registration open/close, public hides drafts + slotsLeft, registrations with roster validation, organiser approve/reject/waitlist/fee/note, transactional capacity (row lock, race test), withdraw frees slot, public web page `/t/:id` (OTP login → create team → add players → register), **Flutter public tournament screen updated: Info/Fixtures/Standings tabs + in-app registration (create team, add players, submit, error states)**, tests | Flutter organiser review workspace + tournament creation wizard UI, admin tournaments review tab, optional fee evidence upload |
| 6 Fixtures | 🟡 Core done | Migration 014 stages/fixtures/rules/standings snapshots; round robin/double/knockout generation (byes, placeholders); preview; publish; team/venue schedule conflict detection; fixture patch; fixture→match linking; manual results; versioned rules; standings points/NRR/abandonment/tie-break + snapshot; tests + PG smoke | Flutter fixtures/standings UI, auto knockout advancement from completed matches, head-to-head tie-break, schedule revision notifications, export/archive |
| 7 Scoring | 🟡 Core backend done | Migration 015 (`matches.revision`, `ball_events.voided_at/by`, `scorer_leases`, `match_commands`, `match_score_events`); lease acquire/renew/release + fencing epoch; DELIVERY/UNDO/CORRECTION commands (dedupe before revision checks, revision CAS, atomic tx + row locks, compensating void flags, latest-only replacement, extras/wicket normalization, innings auto-break/completion, undo win restores live); committed scorecard; revisioned SSE (event ids, schemaVersion, committedAt, Last-Event-ID replay/gap snapshot); tests + PG smoke | Switch app writes from legacy snapshot push to online v1 commands (owner descoped Flutter offline/SQLite outbox; app stays online-only), handover endpoints DELIVERED (18th pass: GET lease + POST handover with epoch bump), legacy snapshot write retirement, v1 overlay fan-out DELIVERED (fifteenth pass: committed v1 commands refresh legacy OBS SSE via broadcastLiveMatch; duplicate replays excluded), Phase 8 recalc |
| 8 Stats / officials | Core backend done | Migration 016; assignment lifecycle (assign/conflict/replacement/accept/decline/revoke, public no-phone projection); in-app notifications + preferences; transactional outbox (dedupe, SKIP LOCKED claim, lease recovery, retries, preference-aware delivery, match.completed event); revision-aware match stats snapshots + undo recompute + career aggregate; tests + PG smoke | legacy MVP/badge recalculation on correction DELIVERED (24th pass: v1 committed events call awardMatch; voided deliveries ignored), fixture time-conflict checks, WhatsApp dispatch of outbox events DELIVERED (24th pass), Flutter UI for assignments/inbox/stats |
| 9 Broadcast | Core backend done | Migration 017: read-only revocable stable output tokens (`/output/match/<token>`) resolving current theme per load; theme assignment (published package validation) + append-only history + rollback; device pairing (6-digit one-time 10-min codes, match-scoped JWT device token, rotating refresh, list/revoke, audit); replay bridge WS accepts paired device tokens. Tests + PG smoke | Admin/Flutter UI for themes/outputs/devices, package version snapshots/editor + sandbox origin/CSP, device-scoped replay command enforcement DELIVERED (22nd pass), legacy static bridge token retirement |
| 10 Community / store / watch | Core backend + admin UI partial | Migration 018; server posts/comments/likes/author delete, reports + admin moderation; demo orders (server totals, no auto entitlement), admin entitlement grant, /me/orders + /me/entitlements; configured streams (http/https, write-only ingest key) + public live projection; **admin Moderation + Streams tabs (`CommunityOps.jsx`, individual admin login/step-up, resolve/hide/dismiss, create/go-live/end/delete streams)**; tests + PG smoke | Flutter SocialStore is now server-backed for posts/likes (with offline cache + test-mode local seed); store_screen now loads server products + demo checkout via POST /orders (offline fallback catalogue); remaining comments/report UI polish, admin entitlements + tournaments review tabs DELIVERED (eleventh pass), payments approval, stream health checks |
| 11 Release | Partial | CI workflow (backend/admin/bridge/flutter), backup/restore runbook, load-smoke script, release checklist with blocker status | CI green on push, actual backup/restore rehearsal, staging load test, monitoring/alerts, security review, production Meta/worker, owner sign-offs |

---

## What is done (with evidence)

### Phase 0 — Audit ✅
- `ActiScore_V2/docs/AUDIT.md`: git state, toolchain, route/schema/screen inventory (44 legacy tables, 100+ legacy routes, 60 Flutter UI files, 12 admin tabs), Phase-by-phase gap analysis, issue register A-01…A-15, migration/backup plan.
- Baseline tests recorded before code changes: backend 18 pass, bridge 3 pass, Flutter 102 pass, admin build OK.

### Phase 1 — Foundation ✅
**Backend code**
- `backend/src/db.js`: `schema_migrations` ledger, checksum drift detection, `pg_advisory_xact_lock` transaction lock, auto-discovery of `migrations/*.sql`.
- `backend/migrations/001_overlays.sql`: guarded fresh-install bug (DELETE before table exists).
- `backend/migrations/011_v2_foundation.sql`: onboarding/phone columns, `teams.owner_user_id`, `matches.created_by`, `auth_sessions`, `idempotency_records`, `audit_logs`, `notification_outbox`, `job_leases`.
- `backend/src/config.js`: weak/default secret detection (`JWT_SECRET`, `ADMIN_KEY`, `SYNC_KEY`, `REPLAY_BRIDGE_TOKEN`), `STRICT_CONFIG=1` boot guard, optional `ALLOWED_ORIGINS`.
- `backend/src/v1/http.js`: `ApiError`, consistent error envelope `{error:{code,message,requestId,details}}`, request IDs, validation helpers.
- `backend/src/v1/sessions.js`: 15-min access JWT (`typ=access`, `sid`), rotating 30-day refresh tokens (hash-only storage), reuse detection revokes session family, session list/revoke, logout/logout-all.
- `backend/src/v1/policy.js`: team/tournament/match ownership policies (legacy NULL owner = admin-only).
- `backend/src/v1/projections.js`: allowlisted public/self/team/player/tournament/match/session projections (no password hash, phone/email leaks, organiser contact hidden publicly).
- `backend/src/v1/store.js`: parameterized PostgreSQL store.
- `backend/src/v1/router.js` (mounted at `/api/v1`): health/ready, auth login/refresh/logout/sessions, me/me teams, players, teams CRUD, tournaments read/update/delete, public match, idempotency keys, audit writes.
- `ActiScore_V2/docs/openapi-v1.yaml`.

**Verified**
- Backend tests: 26 new Phase 1 tests (44 total at that phase).
- Real local PostgreSQL 18 temp cluster: all migrations applied once via ledger, second run no-op, PG store + router smoke passed.

### Phase 2 — WhatsApp + OTP auth + admin MFA (backend) 🟡
**Done**
- `backend/migrations/012_whatsapp_auth.sql`: `otp_challenges`, `app_settings`, `admin_users`, `admin_sessions`, `whatsapp_accounts`, `whatsapp_routing_rules`, `whatsapp_template_mappings`, `whatsapp_jobs`, `whatsapp_message_attempts`, `whatsapp_delivery_events` (dedupe unique key), `whatsapp_consents`, `users.phone_verified_at`, template version/category columns.
- `backend/src/security/crypto.js`: AES-256-GCM `encryptJson`/`decryptJson` with AAD, `credentialSecret`, `maskPhone`.
- `backend/src/whatsapp/providers/`:
  - `base.js` provider contract + `ProviderError` retry classification;
  - `mock.js` dev/test provider with in-memory outbox;
  - `meta.js` official Cloud API adapter (text/template/OTP, retryable vs non-retryable errors, webhook signature verify + status parser);
  - `baileys.js` adapter over legacy Baileys socket/QR module;
  - `manager.js` category routing, encrypted config decrypt, dev mock fallback, production blocks mock and Baileys by default.
- `backend/src/v1/otp.js`: CSPRNG 6-digit code, HMAC-SHA256 digest bound to challenge id, 5-min TTL, 60 s resend, 5 attempts, per-phone/per-IP hourly limits, supersede/resend, atomic verify/consume, account creation on first verify, generic errors, fail-closed 503 when provider unavailable.
- `backend/src/v1/queue.js`: encrypted payloads cleared after send; `FOR UPDATE SKIP LOCKED` claim; leases + expiry recovery; backoff retries + dead-letter for non-OTP; OTP never retried; provider pinned per job; attempt log.
- `backend/src/v1/totp.js`: RFC 6238 TOTP (tested with RFC vector).
- `backend/src/v1/admin.js` + `admin_bootstrap.js` + `npm run admin:create`: individual admin accounts, password + TOTP login, revocable admin sessions, `x-admin-totp` step-up for sensitive actions, admin APIs:
  - `/admin/auth/login|me|logout`
  - `/admin/whatsapp/overview`, `/admin/whatsapp/accounts` CRUD + status + connect/restart/disconnect/test (secrets write-only), dev `mock-outbox` (404 in production)
  - `/admin/whatsapp/routing` GET + PATCH (version bump), `/admin/whatsapp/otp-settings` GET/PATCH
  - `/admin/whatsapp/templates` CRUD + provider mappings, `/admin/whatsapp/messages` (masked recipients) + retry (409 `OTP_NO_RETRY` for OTP), analytics, `/admin/audit-logs`
- User routes: `/api/v1/auth/otp/send|resend|verify`, `/api/v1/auth/onboarding`.
- Webhook: `GET/POST /api/v1/webhooks/whatsapp/meta` (verify token, raw-body HMAC signature, dedupe receipts, update job status).
- `ActiScore_V2/docs/openapi-v1-phase2.yaml`.

**Verified**
- Backend tests: 18 new Phase 2 tests (62 total).
- Real PostgreSQL 18 temp cluster smoke: 12 migrations applied, 61 tables; admin login/TOTP → mock account + routing → OTP send (accepted job, payload cleared) → OTP verify + onboarding → templates/mapping → `SKIP LOCKED` exclusive claim → non-OTP retry → Meta account masked secrets → signed webhook `delivered` + dedupe. Cleaned up afterwards.

**Remaining**
- ~~Admin panel React UI screens~~ ✅ **Done (second pass):** `admin/src/WhatsAppV2.jsx` (individual admin login + TOTP, step-up modal, Overview, Accounts with status/QR/actions, Routing, OTP policy, Templates + mappings, Queue with masked recipients + retry, Audit, mock outbox not exposed); wired into `App.jsx` with the legacy officials desk kept collapsible. `admin/src/api.js` gained `adminV1Login`/`adminV1Api`. Build passes.
- Live Baileys QR/restart and live Meta Cloud API verification (needs credentials).
- Encrypt/migrate legacy `whatsapp_auth` credential rows.
- Wire business events (team/tournament/match notifications) to the outbox/queue (Phase 8).

### Phase 4 — Teams (core) 🟡 — added second pass
**Done**
- `backend/migrations/013_teams_tournaments.sql`: `team_memberships`, `team_invitations`, `player_claims` (table only).
- `backend/src/v1/teamRoutes.js`: owner membership on team creation; staff = admin/owner/active captain/manager; `POST /teams/:id/players`; `GET /teams/:id/members`; invitations create (token once + `inviteUrl`), list (masked, no token), revoke, accept (single-use, expiry 410, used/revoked 409); `PATCH /teams/:id/members/:membershipId` (role change, remove, owner immutable 409); `/me/teams` returns memberships with `membershipRole`; team PATCH/DELETE allowed for staff roles.
- Tests: `backend/test/v1/teams_tournaments.test.js` invitation/membership suite.

**Remaining**
- Player claims review endpoints/UI (`player_claims` unused yet), ownership transfer flow, team Flutter management screens, invite deep-link acceptance on `/invite/<token>` (share page still static).

### Phase 5 — Tournament publishing, registration & public web page (core) 🟡 — added second pass
**Done**
- Migration 013: `tournaments.owner_user_id/state/registration_state/capacity/rules_version` (legacy rows grandfathered as `published`, owner backfilled), `matches.tournament_id/fixture_id`, `tournament_registrations` (unique active registration), `registration_roster`.
- API: `POST /tournaments` (draft), `GET /me/tournaments`, `POST /tournaments/:id/publish`, `/registration/open`, `/registration/close`; public list/detail hide drafts and expose `state`, `registrationState`, `registrationOpen`, `approvedCount`, `slotsLeft`; `POST /tournaments/:id/registrations` (team staff only, roster min 2 / max 30, players must belong to team, duplicate 409 `ALREADY_REGISTERED`); `GET /tournaments/:id/registrations`; `PATCH /tournaments/:id/registrations/:registrationId` (approve with transactional `SELECT … FOR UPDATE` capacity check → 409 `CAPACITY_FULL`, reject, waitlist, feeStatus, note); `POST /registrations/:id/withdraw` frees slot.
- Public responsive web page `backend/public/tournament.html` served at `/t/:id`: tournament details, WhatsApp OTP login/resend, required onboarding, team select/create, add players, submit registration (works in browser without the app).
- OpenAPI: `ActiScore_V2/docs/openapi-v1-phase45.yaml`.
- Tests: lifecycle/capacity/withdrawal suite + concurrent approval race suite (two parallel approvals with capacity 1 → one 200, one 409).

**Remaining**
- Flutter UI for tournament creation wizard fields and organiser review workspace (APIs are ready). ✅ Flutter `PublicTournamentScreen` now supports Info/Fixtures/Standings tabs and captain registration (team dropdown, add players, submit, error messages) with 3 new widget tests.
- Optional admin panel tournament/registrations review tab.
- Fee evidence upload and registration notification jobs (outbox) — later phase.

### Phase 3 — Flutter onboarding (core) 🟡
**Done**
- `sports/lib/data/v1_api.dart`: OTP send/resend/verify, onboarding, refresh, logout, public tournament fetch; structured errors (`code`, `retryAfterSeconds`).
- `sports/lib/data/session_store.dart`: `flutter_secure_storage` with SharedPreferences fallback (safe under `flutter_tester`; prevents plugin hangs in tests).
- `sports/lib/state/app_state.dart`: v1 session state, boot restore, sign-in, onboarding completion, refresh, revoke on logout, guest mode, allowlisted pending deep-link route, `needsOnboarding`.
- Screens (`sports/lib/ui/onboarding_screens.dart` + `guest_browse_screen.dart` + `public_tournament_screen.dart`):
  - Welcome (WhatsApp primary, email legacy, browse as guest, Terms/Privacy)
  - Phone (country picker +91 default, E.164 validation, consent, real API call)
  - OTP (6-digit, auto-verify, resend countdown, change number, generic invalid error)
  - Profile setup (name, suggested username, required terms, `USERNAME_TAKEN`)
  - Cricket setup (optional role/styles/city, Skip)
  - Finish (pending-link aware)
  - Guest live browse (read-only), public tournament page for `/t/<id>`
- `AuthGate`: guest → Welcome → OBS/required profile → HomeShell.
- Deep links: `CricketApp` observer handles cold/warm route info; `HomeShell` opens pending `/t/<id>` after login; AndroidManifest App Links intent filter for `ticker.acticossportsandevents.com` (`/t`, `/p`, `/invite`, `/m`); backend `/.well-known/assetlinks.json` served when `ANDROID_ASSETLINKS_SHA256` is set.
- `login_screen.dart` keeps legacy email/OBS login and adds a link to WhatsApp onboarding.
- `sports/pubspec.yaml`: added `flutter_secure_storage: ^9.2.4`.

**Verified**
- Flutter: 10 new tests (`sports/test/onboarding_test.dart`) → **112 pass / 0 fail** total.
- `flutter analyze` on changed files clean after removing 1 unused import.

**Remaining**
- Existing-player claim candidates (`GET/POST /players/claims`) and Personalise (follow teams/players, notification prefs).
- Server-backed Settings: change number, recovery, account deletion, consent preferences, session/device list.
- Auto refresh-token retry wired into existing API calls (method exists: `refreshV1Session`).
- `ANDROID_ASSETLINKS_SHA256` value for release keystore (owner action); responsive public web fallback pages for `/t/:id`, `/p/:handle` (current share page is static).

---

## Remaining backlog (Phase 4/5 extras and Phases 6–11)

> Phase 4/5 **core** is implemented (see above). Still wanted from those phases: player-claims review, ownership transfer, Flutter team/tournament/registration screens, admin tournaments review tab, `/invite/<token>` web acceptance. Then:

### Phase 6 — Fixtures (core done third pass 🟡)
**Done**
- Migration `014_fixtures_standings.sql`: `tournament_stages`, `fixtures`, `tournament_rules`, `standings_snapshots`.
- `backend/src/v1/fixtures.js` + `fixtureRoutes.js`: round robin / double round robin / knockout (byes + placeholder rounds) generation; `POST /fixtures/preview`; `POST /fixtures/publish` (appends new stage, never regenerates completed fixtures; 409 `SCHEDULE_CONFLICT` on same-time team/venue clash); `PATCH /fixtures/:fixtureId`; `POST /fixtures/:fixtureId/match` (creates 7-digit match, idempotent); `POST /fixtures/:fixtureId/result` (completed/abandoned/cancelled); `GET/PATCH /tournaments/:id/rules` (versioned points + tie-break); `GET /tournaments/:id/stages|fixtures|standings` (standings NRR/points/abandonment, persisted snapshot, drafts hidden).
- Tests: 6 new (`backend/test/v1/fixtures.test.js`) → backend **71 pass**; real PostgreSQL smoke (14 migrations, 70 tables, full publish → link → result → standings → conflict check) passed. OpenAPI: `ActiScore_V2/docs/openapi-v1-phase6.yaml`.

**Remaining**
- Flutter fixtures/standings screens; automatic knockout advancement when linked match completes; head-to-head tie-break; fixture results auto-synced from live match completion; schedule revision notifications; groups + playoffs; export/archive.

### Phase 7 — Authoritative scoring (core backend done fifth pass 🟡)
**Done**
- Migration `015_scoring_commands.sql`: `matches.revision`, `ball_events.voided_at/voided_by`, `scorer_leases`, `match_commands` (unique match+revision), `match_score_events` (unique match+revision).
- `backend/src/v1/scoring.js` + `scoringRoutes.js`: `POST/DELETE /matches/:id/lease`; `POST /matches/:id/commands` for `DELIVERY` / `UNDO` / `CORRECTION` (dedupe command before revision/lease checks, `LEASE_REQUIRED | LEASE_EXPIRED | EPOCH_STALE | REVISION_CONFLICT | COMMAND_ID_REUSED`, atomic transaction + row locks in Postgres, compensating void flags never delete history, replacement only for latest active delivery, wide/no-ball/bye/wicket normalization, innings auto-break + chase completion result text, undo of empty second innings, undo of winning ball restores `live`); `GET /matches/:id/scorecard`; `GET /matches/:id/stream` revisioned SSE (`id: revision`, snapshot/delivery/undo/correction events, Last-Event-ID contiguous replay or snapshot on gap). Legacy `eventsOf` filters voided deliveries.
- Tests: 4 new (`backend/test/v1/scoring.test.js`) → backend **75 pass**; real PostgreSQL smoke (15 migrations, 73 tables, lease/held/dedupe/revision/concurrent command race 201+409/undo/correction/voided kept/scorecard) passed. OpenAPI: `ActiScore_V2/docs/openapi-v1-phase7.yaml`.

**Remaining**
- Switching app writes from legacy snapshot (`POST /api/match`) to online v1 commands (owner descoped offline/SQLite outbox; scoring stays online-only); finalise endpoint (handover delivered 18th pass) + approval; legacy snapshot write path retirement; v1 committed events fan-out to OBS overlay; golden parity fixtures shared with Flutter reducer; correction-driven stat recompute (Phase 8).

### Phase 8 — Stats, officials, notifications (core backend done sixth pass 🟡)
**Done**
- Migration `016_stats_officials_notifications.sql`: assignment status/user link/replacement columns, `user_notification_preferences`, outbox `dedupe_key`/`lease_until` + unique dedupe index, `match_stats_snapshots`.
- `backend/src/v1/{stats,outbox,officialsRoutes}.js`: `GET/POST /officials`, `GET/POST /matches/:id/officials` (organiser-only, `OFFICIAL_ALREADY_ASSIGNED`/`ROLE_TAKEN`, `replace:true` revokes + replacement link, auto-link user by phone, outbox notification), `POST /assignments/:id/{accept,decline,revoke}` (ownership, idempotent responses, notifies match creator), `GET /me/notifications` + `POST /me/notifications/read`, `GET/PATCH /me/notification-preferences`; outbox service dedupe + SKIP LOCKED claim + lease recovery + retries + preference-aware in-app notification creation; `match.completed` event on scoring completion; `GET /matches/:id/stats` revision-cached + recompute after undo/correction; `GET /players/:id/career`.
- Tests: 5 new (`backend/test/v1/phase8.test.js`) → backend **80 pass**; real PostgreSQL smoke (16 migrations, 75 tables) passed. OpenAPI: `ActiScore_V2/docs/openapi-v1-phase8.yaml`.

**Remaining**
- legacy MVP/badge recalculation on correction DELIVERED (24th pass: v1 committed events call awardMatch; voided deliveries ignored) with versioned rules; assignment conflict against fixture times; registration outbox events DELIVERED (20th pass); fixture publish events DELIVERED (21st pass); match reminder events DELIVERED (23rd pass); WhatsApp transport of outbox notifications; Flutter assignments/inbox/stats UI; Flutter offline outbox.

### Phase 9 — Broadcast
- Stable per-match output URL `/output/match/:token` (revocable read-only token) resolving assigned theme and graphic state; never exposes controls.
- Package/theme versions (draft/publish/rollback), manifest validation, quotas, SVG/CSP validation, dedicated sandbox origin for untrusted HTML/JS.
- Theme editor/versioned theme document; tournament default theme + match override.
- Finish broadcast device pairing (migration 010 + `auth.js` helpers): pairing codes, scoped short-lived device tokens, revoke/heartbeat, bridge auth migration; replay commands carry session id/seq/deadline, duplicate-safe, restore live on failures.
- Tests: sandbox isolation, revoked output token, theme switch without URL change, disconnected bridge restore.

### Phase 10 — Community, store, watch
- Server posts/comments/reactions/reports/moderation; migrate Flutter `community_screen`, `looking_screen`, `home_screen`, `store_screen` off local `SocialStore`.
- Discovery privacy: exclude private/blocked/muted/non-discoverable, activity recency ranking, cache invalidation on privacy change; reporting.
- Store: products/orders/order_items/entitlements (demo checkout clearly labelled until payments approved).
- Watch: configured external stream URLs with validation and offline status; per-stream ingest credentials/health on VPS path.

### Phase 11 — Release
- Backup + restore rehearsal on staging copy; migration ledger checks; rollback plan.
- CI running backend/bridge/Flutter tests + admin build; load test (concurrent matches/viewers); accessibility audit; security review (secrets, RLS/grants, headers, rate limits).
- Monitoring/metrics (OTP submit→deliver→verify, queue age, scoring commit latency, SSE lag, errors); production Meta app/templates/webhook; owner sign-off on costs/policy/live provider tests.

---

## Owner actions needed

1. **Rotate legacy secrets in Render** (`JWT_SECRET`, `ADMIN_KEY`, `REPLAY_BRIDGE_TOKEN`, and `SYNC_KEY` only after the app is migrated off the baked sync key), then set `STRICT_CONFIG=1`.
2. **Add new backend env vars in Render** when deploying V2:
   - `CREDENTIAL_ENCRYPTION_KEY` (32+ random chars — required in production for encrypted credentials/queue)
   - `OTP_HMAC_KEY` (32+ random chars — required in production for OTP)
   - optional `ADMIN_ACCESS_TTL_SECONDS` (default 1800), `WHATSAPP_ALLOW_BAILEYS_IN_PRODUCTION=0`, `META_WEBHOOK_VERIFY_TOKEN`, `ANDROID_ASSETLINKS_SHA256`.
3. **Create the first admin account** after deploy: `cd backend && npm run admin:create -- <username> <password> [role]` and store the printed TOTP secret in an authenticator app.
4. **Decide WhatsApp production provider**: Meta Cloud API credentials + approved templates (or explicitly set `WHATSAPP_ALLOW_BAILEYS_IN_PRODUCTION=1` accepting the risk). Render free-tier sleep makes production OTP reliability uncertain — a reliable worker/host is needed before public OTP launch.
5. **Android App Links**: set `ANDROID_ASSETLINKS_SHA256` to the release signing cert fingerprint (comma-separated if multiple) so `/.well-known/assetlinks.json` verifies; otherwise links open in the browser only.
6. **Decisions still open** from `SYSTEM_DESIGN.md §23`: team membership rules, tournament formats/rules, privacy/age/retention policy, payment scope, hosting budget, Meta credentials, destructive migration approval.

---

## Verification commands

```powershell
# Backend (94 tests)
cd backend; npm test

# Bridge (3 tests — unchanged)
cd bridge; npm test

# Flutter (115 tests)
cd sports; flutter test

# Admin build
cd admin; npm run build

# Create admin account (against configured DATABASE_URL)
cd backend; npm run admin:create -- admin "your-strong-password" admin
```

## Key new/changed files (V2 work so far)

**Backend**
- `backend/migrations/001_overlays.sql` (fresh-install guard), `010_broadcast_devices.sql` (pre-existing uncommitted), `011_v2_foundation.sql`, `012_whatsapp_auth.sql`, `013_teams_tournaments.sql`, `014_fixtures_standings.sql`, `015_scoring_commands.sql`, `016_stats_officials_notifications.sql`, `017_broadcast_outputs_themes.sql`, `018_community_store_watch.sql`, `019_match_finalisation.sql`
- `backend/src/config.js`, `backend/src/db.js`, `backend/src/index.js` (assetlinks route, `/t/:id` public tournament page)
- `backend/src/security/crypto.js`
- `backend/src/whatsapp/providers/{base,mock,meta,baileys,manager}.js`
- `backend/src/v1/{http,policy,projections,sessions,store,router,otp,queue,totp,admin,admin_bootstrap,teamRoutes,fixtures,fixtureRoutes,scoring,scoringRoutes,stats,outbox,officialsRoutes,broadcastRoutes,communityRoutes}.js`
- `backend/public/tournament.html` (public web registration page)
- `backend/test/v1/*` + helpers; `backend/package.json`; `backend/.env.example`

**Admin**
- `admin/src/api.js` (V1 admin login + step-up client), `admin/src/WhatsAppV2.jsx`, `admin/src/App.jsx`, `admin/dist/*` (rebuilt)
- Pre-existing uncommitted `backend/src/auth.js`, `backend/src/replay/engine.js` left untouched as found

**Flutter**
- `sports/lib/data/{v1_api,session_store}.dart` (`v1_api.dart` now also covers teams/players/registration/fixtures/standings)
- `sports/lib/state/app_state.dart`
- `sports/lib/ui/{onboarding_screens,guest_browse_screen,public_tournament_screen,auth_gate,home_shell,login_screen}.dart`, `sports/lib/app.dart`
- `sports/android/app/src/main/AndroidManifest.xml`, `sports/pubspec.yaml`, `sports/pubspec.lock`
- `sports/test/onboarding_test.dart`

**Docs**
- `task.md` (this file)
- `ActiScore_V2/docs/AUDIT.md`, `openapi-v1.yaml`, `openapi-v1-phase2.yaml`, `SYSTEM_DESIGN.md` (status + changelog), `ActiScore_V2/PROGRESS.md`
