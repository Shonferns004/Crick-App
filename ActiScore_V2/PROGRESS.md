# Implementation progress

Status: **in progress** — Phases 0–2 done (incl. admin UI); Phase 3 core onboarding done; Phase 4/5 core + public web registration + Flutter tournament screen done; Phase 6 core fixtures/standings backend done; Phase 7 core authoritative scoring backend done; Phase 8 core stats/officials/outbox backend done; Phase 9 core broadcast backend done; Phase 10 core community/store/watch backend done. Phase 11 release hardening, Flutter UI migrations/offline outbox remain.
Last updated: 2026-12-15

| Phase | Status | Evidence / blockers |
|---|---|---|
| 0 Audit | ✅ Done | `docs/AUDIT.md` — route/schema/screen inventory, gap analysis, issue register, migration/backup plan; baseline tests recorded below |
| 1 Foundation | ✅ Done (code + tests + local Postgres verification) | `/api/v1` router, migration ledger/lock/checksums, session model, resource policies, safe projections, idempotency, audit, config guards; 44 backend tests pass; real Postgres smoke passed. See §Phase 1 |
| 2 WhatsApp + auth | ✅ Done (live provider tests pending) | Provider adapters, encrypted credentials, OTP auth, durable queue, admin MFA/step-up, admin APIs, Meta webhook, migration 012, **admin React provider console (`WhatsAppV2.jsx`) with individual admin login, step-up TOTP modal, accounts/QR/status/actions, routing, OTP policy, templates/mappings, queue with masked recipients + retry, audit**. 18 new backend tests + real Postgres smoke. Remaining: live Baileys/Meta verification with real credentials; legacy `whatsapp_auth` rows still unencrypted |
| 3 Onboarding | 🟡 Core done | Flutter Welcome/Phone/OTP/Profile/Cricket setup/Finish, guest browse, AuthGate guards, secure session storage with test fallback, refresh rotation, Android App Links intent filter + `/.well-known/assetlinks.json` route, validated pending deep links, public tournament screen from `/t/<id>`. 10 new Flutter tests (112 total). Remaining: player-claim candidates, personalise follows step, server-backed settings (change number/recovery/deletion), release fingerprint/assetlinks env |
| 4 Teams | 🟡 Core done | Migration 013 `team_memberships` + `team_invitations`; owner membership on team creation; staff roles (owner/captain/manager); invitations with hashed single-use tokens + expiry/revocation; accept endpoint; `/me/teams` memberships; member role/remove; add-player endpoint; 3 new HTTP tests. Remaining: player claims review, ownership transfer, Flutter team management UI |
| 5 Tournaments | 🟡 Core done | Migration 013 tournament state/registration columns + `tournament_registrations` + `registration_roster`; draft → publish → registration open/close; public hidden drafts + slotsLeft/approvedCount; register with roster validation; organiser approve/reject/waitlist/note/fee; transactional capacity (row lock) with concurrent-approval test; withdraw frees slot; public responsive web page `/t/:id` with OTP login, team creation, add players and registration submission; audit events. Remaining: full organiser workspace UI, Flutter tournament wizard fields/registration UI, edit/delete round-trip checks |
| 6 Fixtures | 🟡 Core done | Migration 014 (`tournament_stages`, `fixtures`, `tournament_rules`, `standings_snapshots`); round robin/double/knockout generation with byes + placeholder rounds; preview; publish into new stage; team/venue schedule conflict detection (409 SCHEDULE_CONFLICT); fixture patch; link/create match (7-digit id); manual result/abandon/cancel; rules snapshot + versioning; standings with points/NRR/no-result/abandonment + tie-break order + persisted snapshot; public hide drafts. 6 new tests (71 backend total) + real Postgres smoke (14 migrations, 70 tables). Remaining: Flutter fixtures/standings UI, automatic knockout advancement from match completion, head-to-head tie-break computation, schedule revision notifications, export/archive |
| 7 Scoring | Core backend done | Migration 015 (`matches.revision`, `ball_events.voided_at/by`, `scorer_leases`, `match_commands`, `match_score_events`); lease acquire/renew/release with fencing epoch; DELIVERY/UNDO/CORRECTION commands (dedupe before revision checks, revision CAS, atomic tx + row locks, compensating void flags keep history, latest-only replacement, extras/wicket normalization, innings auto-break/completion, undo win restores live); committed scorecard; revisioned SSE with snapshot, event ids, Last-Event-ID replay/gap snapshot. 4 new tests (75 backend total) + real PG smoke (15 migrations, 73 tables, concurrent command race 201/409). Remaining: Flutter SQLite outbox/offline reconciliation, client switch to v1 commands, finalise/handover endpoints, legacy snapshot retirement, overlay fan-out, Phase 8 recalc |
| 8 Stats/officials | Core backend done | Migration 016 (`match_officials.status/user_id/responded_at/is_replacement_of`, `user_notification_preferences`, outbox dedupe/lease columns, `match_stats_snapshots`); assignment lifecycle (assign with role conflict + replacement, accept/decline by linked official, revoke); in-app notifications + preferences (outbox respects inApp + category at delivery); transactional outbox dedupe + SKIP LOCKED drain + retries/lease recovery, match.completed event; revision-aware match stats snapshot + player career aggregate from active deliveries. 5 new tests (80 backend total) + real PG smoke (16 migrations, 75 tables). Remaining: legacy MVP/badge recalculation on correction, assignment conflict across same-time fixtures, Flutter UI for assignments/notifications/stats, WhatsApp delivery of outbox events |
| 9 Broadcast | Core backend done | Migration 017 (`overlay_outputs`, `match_theme_assignments`, `match_theme_history`); read-only revocable stable output links `/output/match/<token>` resolving current assigned theme on every load; theme assignment (validates published package) + append-only history + rollback; pairing codes (6-digit, 10 min, single use), device pairing with match-scoped JWT (typ broadcast-device) + rotating refresh hash, device list/revoke, broadcast audit rows; replay bridge WS accepts device tokens (revoked devices rejected). 2 new tests (82 backend total) + real PG smoke (17 migrations, 78 tables). Remaining: admin/Flutter UI for themes/outputs/devices, package version snapshots/editor + sandbox origin/CSP, replay command scoping from device token, legacy static bridge token retirement |
| 10 Community / store / watch | Core backend done | Migration 018 (`post_comments`, `post_reactions`, `content_reports`, `order_items`, `entitlements`, `live_streams`, posts/orders extensions); server posts (create/list/detail/author-delete), comments, like toggle, reports + admin moderation (resolve/dismiss/hide content); server-computed demo orders + order items (demo labelled, no paid entitlement auto-granted), admin-granted entitlements, `/me/orders` + `/me/entitlements`; admin CRUD configured streams with http(s) URL validation, public live streams safe projection (no ingest keys). 2 new tests (84 backend total) + real PG smoke (18 migrations). Remaining: move Flutter Community/Looking/Store screens off local SocialStore onto these APIs, admin UI pages for moderation/streams/entitlements, legal/payments approval |
| 11 Release | Partial (tooling/docs) | CI workflow `.github/workflows/v2-ci.yml` (backend tests+syntax, admin build, bridge tests, Flutter tests); backup/restore runbook `docs/BACKUP_RESTORE.md`; load smoke script `backend/scripts/load-smoke.mjs`; release checklist `docs/RELEASE_CHECKLIST.md` with honest blocker status. Remaining: CI green run on push, actual backup restore rehearsal, load test on staging, monitoring/alerts, security checks, production Meta, owner sign-offs |

Live Meta credentials and production infrastructure are **not** verified. No production database, production secrets or hosted environment were touched.

---

## Phase 0 — Audit (2026-12-15)

Deliverable: `docs/AUDIT.md`.

- Git baseline: `9c1738e` + pre-existing uncommitted changes (`backend/src/auth.js`, `backend/src/db.js`, `backend/src/replay/engine.js`, untracked `010_broadcast_devices.sql`, `ActiScore_V2/`, `docs/SYSTEM_DESIGN.md`). All preserved.
- Toolchain: Node v24.11.1, npm 11.8.0, Flutter 3.47.5 / Dart 3.13.4, Docker CLI present (daemon not running; local PostgreSQL 18 binaries used instead).
- Inventory: 44 legacy tables, 100+ legacy `/api` route definitions across `routes.js`, `packages.js`, `discovery.js`, `tournaments.js`, `badges.js`, `replay/bridgeServer.js`; 60 Flutter UI files, 16 data files, 3 domain/state clusters; 12 admin tabs.
- Baseline tests (recorded before any code change):
  - `cd backend && npm test` → 18 pass / 0 fail
  - `cd bridge && npm test` → 3 pass / 0 fail
  - `cd sports && flutter test` → 102 pass / 0 fail (19 files)
  - `cd admin && npm run build` → success (vite build)
- Gap analysis + issue register: see `docs/AUDIT.md` §5–§6 (A-01 … A-15).

---

## Phase 1 — Foundation (2026-12-15)

### What was built

**Migration runner + ledger** (`backend/src/db.js`)
- New `schema_migrations(filename, checksum, applied_at)` ledger.
- Discovers every `backend/migrations/NNN_*.sql` in sorted order (no more hardcoded list).
- Each migration runs in its own transaction under `pg_advisory_xact_lock(74319021)`; checksum of an already-applied file mismatch fails fast.
- Fixed a latent fresh-install bug in `001_overlays.sql`: the `DELETE FROM graphics_packages` ran before the table existed — now guarded with `to_regclass`.

**Migration `011_v2_foundation.sql`** (additive only)
- `users`: `phone_e164` (+ partial unique index), `onboarding_completed_at`, `terms_version`, `terms_accepted_at`.
- `teams.owner_user_id` (+ index), `matches.created_by` (+ index) — nullable on legacy rows (policies treat NULL as admin-only).
- New tables: `auth_sessions`, `idempotency_records`, `audit_logs`, `notification_outbox`, `job_leases` (with status/expiry indexes). `notification_outbox`/`job_leases` are ready for Phase 2 workers; nothing writes them yet.

**Configuration guards** (`backend/src/config.js`, `backend/src/index.js`, `.env.example`)
- `detectWeakSecrets` reports missing/default/short `JWT_SECRET`, `ADMIN_KEY`, `SYNC_KEY`, `REPLAY_BRIDGE_TOKEN` (names only, never values).
- `validateStartupConfig`: `STRICT_CONFIG=1` fails boot; otherwise production logs `[config]` error and development warns. Chosen deliberately so deploying this code does not take the live Render service offline before the owner rotates env secrets.
- Optional `ALLOWED_ORIGINS` allowlist; empty keeps existing open CORS for legacy clients.

**V2 API foundation** (`backend/src/v1/`, mounted at `/api/v1` before legacy `/api`)
- `http.js`: `ApiError`, error envelope `{error:{code,message,requestId,details}}`, request IDs, allowlisted validation helpers, `asyncRoute`, rate-limit-friendly error handler.
- `sessions.js`: 15-minute access JWT (`typ=access`, bound to `sid`; legacy 30-day tokens are rejected on `/api/v1`), opaque 32-byte rotating refresh token (only SHA-256 stored), reuse detection revokes the whole session family, expiry, suspension handling, device/session listing + revocation, `logout`, `logout-all`.
- `policy.js`: server-side checks `canManageTeam`, `canManageTournament`, `canManageMatch` (+ admin role override; legacy NULL owner = admin-only).
- `projections.js`: allowlisted `publicUser`, `selfUser`, `publicPlayer`, `publicTeam`/`managerTeam`, `publicTournament`/`managerTournament` (public hides organiser name/phone/email), `publicMatch`, `publicSession`.
- `store.js`: parameterized PostgreSQL store (users, players, teams, tournaments, matches, sessions with atomic rotate, idempotency, audit).
- `router.js` endpoints implemented:
  - `GET /health`, `GET /ready`
  - `POST /auth/login` (legacy email/password adapter), `POST /auth/refresh`, `POST /auth/logout`, `POST /auth/logout-all`, `GET /auth/sessions`, `DELETE /auth/sessions/:id`
  - `GET /me`, `PATCH /me`, `GET /me/teams`
  - `GET /players/:id`
  - `GET /teams`, `POST /teams` (Idempotency-Key supported), `GET /teams/:id`, `PATCH /teams/:id`, `DELETE /teams/:id`
  - `GET /tournaments`, `GET /tournaments/:id`, `PATCH /tournaments/:id`, `DELETE /tournaments/:id`
  - `GET /matches/:id`
- Idempotency: `Idempotency-Key` scoped to route + user, 24 h retention, request-body hash mismatch returns `409 IDEMPOTENCY_MISMATCH`, response header `Idempotency-Replayed`.
- Audit: every v1 mutation writes `audit_logs` (actor, action, entity, changed field names, hashed IP).
- Auth endpoints rate-limited (60/min/IP); v1 JSON body limit 256 KB.
- OpenAPI contract for the implemented subset: `docs/openapi-v1.yaml`.

### Files changed / added

| File | Change |
|---|---|
| `backend/src/db.js` | ledger + checksum + advisory-lock migration runner (`runMigrations`) |
| `backend/migrations/001_overlays.sql` | guard `DELETE FROM graphics_packages` for fresh DBs |
| `backend/migrations/011_v2_foundation.sql` | new foundation schema |
| `backend/src/config.js` | new secret/CORS config guards |
| `backend/src/index.js` | mount `/api/v1`, optional CORS allowlist, boot config validation |
| `backend/src/v1/{http,policy,projections,sessions,store,router}.js` | new v1 foundation modules |
| `backend/test/v1/{config,policy,sessions,router}.test.js` + `helpers/*` | new tests (26) |
| `backend/package.json` | test glob `test/**/*.test.js` |
| `backend/.env.example` | documents `APP_ENV`, `STRICT_CONFIG`, `ALLOWED_ORIGINS`, `AUTH_*` |
| `ActiScore_V2/docs/AUDIT.md`, `docs/openapi-v1.yaml`, `PROGRESS.md`, `docs/SYSTEM_DESIGN.md` | audit, contract, progress, as-built status |

Legacy `/api` routes, Flutter app, admin panel, bridge and overlay were not modified and remain compatible. Uncommitted pre-existing work (device-token helpers in `auth.js`, migration 010, replay engine line) is untouched.

### Tests run & results (after Phase 1)

| Command | Result |
|---|---|
| `cd backend && npm test` | **44 pass / 0 fail** (18 existing + 26 new v1 tests) |
| `cd backend && node --check src/db.js src/index.js src/v1/*.js` | syntax OK |
| Real PostgreSQL 18 temp cluster (`initdb` trust, port 55432) — `initDb()` then `runMigrations()` again | all 11 migrations applied once, ledger lists `001…011`, 2nd run no-op, 50 public tables |
| Real PostgreSQL smoke through `/api/v1` router with PG store | login, refresh rotation + reuse revocation, team create + idempotent replay, cross-account PATCH 403, owner PATCH 200, public projection hides owner, `/me` username conflict 409, audit + session rows persisted; temp database/cluster removed afterwards |
| Bridge `npm test` | 3 pass / 0 fail (unchanged; bridge not touched) |
| Flutter `flutter test` | 102 pass / 0 fail (unchanged; app not touched) |

New test coverage highlights: session hashing/rotation/reuse/expiry/scope, policy matrix (owner/other/admin/NULL-owner), projection allowlists (no email/phone/hash/organiser contact leakage), HTTP auth/refresh/session flows, idempotency replay/mismatch/cross-user, cross-account team/tournament 403s, audit writes, 404/error envelope with requestId.

### Owner actions / blockers before production hardening

1. **Rotate legacy secrets** (`JWT_SECRET`, `ADMIN_KEY`, `SYNC_KEY`, `REPLAY_BRIDGE_TOKEN`) in Render and keep `SYNC_KEY` in sync with the shipped APK until the app is migrated (Phase 3/7) — rotating `SYNC_KEY` now breaks existing APKs. Then set `STRICT_CONFIG=1`.
2. Confirm whether `ALLOWED_ORIGINS` should be set (admin domain + web app origin once public web ships).
3. Approval for the production database backup/restore rehearsal before any destructive cleanup (Phase 11).
4. Phase 2 owner inputs: Meta Cloud API credentials/templates (can remain pending), initial individual admin account bootstrap approach, and whether Baileys remains enabled on the hosted instance (Render free sleep interrupts sockets).

### Known limitations after Phase 1

- `/api/v1` does not yet include OTP/onboarding, team memberships/invitations, tournament publish/registration, fixtures, scoring commands/leases, SSE changes, package/broadcast/replay changes, social or store endpoints — those are Phases 2–10.
- Legacy `/api` still has its old auth model and `/api/state` dump; it stays mounted as a compatibility adapter until clients migrate.
- `notification_outbox` / `job_leases` tables exist but no worker uses them yet.
- Rate limiting on `/api/v1` covers auth endpoints only; a general limiter will come with Phase 2 admin/OTP work.
- RLS remains off; Phase 1 only stops new writes going through unsafe v1 paths.

---

## Phase 2 — WhatsApp provider layer + OTP auth + admin MFA (2026-12-15)

### What was built (backend)

**Migration `012_whatsapp_auth.sql`** (additive): `users.phone_verified_at`; template version/category/description; `otp_challenges`, `app_settings`, `admin_users`, `admin_sessions`, `whatsapp_accounts`, `whatsapp_routing_rules`, `whatsapp_template_mappings`, `whatsapp_jobs` (+ partial indexes), `whatsapp_message_attempts`, `whatsapp_delivery_events` (dedupe unique index), `whatsapp_consents`.

**Security (`backend/src/security/crypto.js`)**: AES-256-GCM `encryptJson/decryptJson` with AAD binding, key derived from `CREDENTIAL_ENCRYPTION_KEY` (required in production, dev fallback in non-production), `maskPhone`, `credentialSecret`.

**Provider layer (`backend/src/whatsapp/providers/`)**:
- `base.js` contract + `ProviderError` (retry classification) + capabilities.
- `mock.js` (in-memory sink, dev/test only), `meta.js` (Graph API text/template/OTP, error classification, webhook signature verify + status parsing), `baileys.js` (adapter over legacy `whatsapp.js` socket/QR), `manager.js` (category routing, decrypt account config, dev-only mock fallback, production blocks mock and Baileys by default).
- Templates/mappings resolved per routed provider.

**OTP service (`backend/src/v1/otp.js`)**: CSPRNG 6-digit code; HMAC-SHA256 digest bound to challenge id; plaintext only in encrypted job payload (cleared after send); 5-min TTL, 60 s resend, 5 attempts, per-phone 5/h and per-IP 15/h limits (admin-tunable within bounds); supersede on resend; atomic attempt increment + consume; generic invalid responses; creates verified phone account on first verify; 503 fail-closed when provider unavailable.

**Durable queue (`backend/src/v1/queue.js`)**: encrypted job rows, `FOR UPDATE SKIP LOCKED` claim with lease, expired-lease recovery, backoff retries for non-OTP, dead-letter after max attempts, OTP jobs never retried (failed/unknown → fresh code required), payloads cleared after submission, provider pinned on the job, attempt log.

**Individual admin accounts + MFA (`backend/src/v1/admin.js`, `totp.js`, `admin_bootstrap.js`)**:
- TOTP RFC 6238 (pure JS), admin login = password + TOTP, 30 min admin access token backed by revocable `admin_sessions`, `npm run admin:create -- <username> <password> [role]` bootstrap CLI (prints otpauth URI once), step-up header `x-admin-totp` for sensitive mutations.
- Admin v1 routes under `/api/v1/admin`: `auth/login|me|logout`, `whatsapp/overview`, accounts CRUD + status + connect/restart/disconnect/test (secrets write-only, masked output), dev `mock-outbox` (404 in production), routing GET/PATCH (version bump), otp-settings GET/PATCH, templates CRUD + provider mappings, messages list (masked recipients) + retry (409 OTP_NO_RETRY for OTP), analytics, audit-logs.

**OTP/auth routes (`/api/v1`)**: `POST /auth/otp/send`, `/auth/otp/resend`, `/auth/otp/verify`, `POST /auth/onboarding`; `GET/POST /webhooks/whatsapp/meta` (verify token + raw-body HMAC signature + dedupe + job status update). `index.js` captures raw body for signature verification. `createV1Router` wires providers/queue/otp/admin; `otpRandomInt` injectable for tests.

### Files changed / added (Phase 2)

- `backend/migrations/012_whatsapp_auth.sql`
- `backend/src/security/crypto.js`
- `backend/src/whatsapp/providers/{base,mock,meta,baileys,manager}.js`
- `backend/src/v1/{otp,queue,totp,admin,admin_bootstrap}.js`
- `backend/src/v1/store.js` (+~60 PostgreSQL methods: OTP, settings, jobs/claim, accounts, routing, mappings, templates, delivery events, admin)
- `backend/src/v1/router.js` (OTP/onboarding/webhook/admin mount), `backend/src/index.js` (raw body capture, assetlinks route), `backend/package.json` (`admin:create`, test glob), `backend/.env.example`
- `backend/test/v1/{phase2_units,otp,admin_whatsapp}.test.js`, updated helpers (`memoryStore`, `testApp`)

### Verification (Phase 2)

| Check | Result |
|---|---|
| `cd backend && npm test` | **62 pass / 0 fail** (18 legacy + 26 Phase 1 + 18 Phase 2/3) |
| Real PostgreSQL 18 temp cluster: full `initDb()` | 12 migrations applied once, ledger `001…012`, 61 public tables |
| Real PostgreSQL smoke (admin login/TOTP, mock account + routing, OTP send → accepted job with cleared payload, OTP verify + onboarding, templates/mapping, `FOR UPDATE SKIP LOCKED` exclusive claim, non-OTP retry, Meta account masked secrets, webhook verify + signed `delivered` receipt + dedupe) | **PG PHASE2 SMOKE OK** (temp cluster removed afterwards) |

### Not done / pending in Phase 2

- Admin React screens for the new WhatsApp architecture (Accounts/Routing/OTP policy/Templates/Queue/Audit) — `admin/src/WhatsApp.jsx` still uses legacy `/api/admin/whatsapp/*`.
- Live Baileys QR/restart and live Meta Cloud API sends are **not** verified (no test credentials); covered by contract + mock HTTP tests only.
- Baileys credentials in legacy `whatsapp_auth` table remain unencrypted JSONB until the legacy module is migrated to the encrypted store.
- `notification_outbox` remains unused by business events (Phase 8).

---

## Phase 3 — Flutter onboarding, auth startup, deep links (2026-12-15, core done)

### What was built

- **`lib/data/v1_api.dart`**: typed V1 client (`sendOtp`, `resendOtp`, `verifyOtp`, `completeOnboarding`, `refresh`, `logout`, `fetchPublicTournament`) with structured `V1ApiException` (`code`, `retryAfterSeconds`) and network/timeout mapping.
- **`lib/data/session_store.dart`**: token storage using `flutter_secure_storage` (Android Keystore-backed encrypted prefs) with SharedPreferences fallback when the plugin is unavailable (flutter_tester detection via `FLUTTER_TEST` env / `flutter_tester` executable).
- **`lib/state/app_state.dart`**: V1 session (`accessToken`, `refreshToken`, `v1User`), restore on boot, `signInWithV1`, `completeV1Onboarding`, `refreshV1Session`, logout revoking the refresh token, guest mode, validated pending deep-link route (`/t/`, `/p/`, `/invite/`, `/m/` allowlist only), `needsOnboarding` guard.
- **Screens**:
  - `WelcomeScreen` — Continue with WhatsApp, email login (legacy kept), Browse as guest, Terms/Privacy dialogs.
  - `PhoneScreen` — country picker (India +91 default), E.164 validation, consent notice, sends OTP, handles cooldown/errors.
  - `OtpScreen` — 6-digit input, auto-verify, resend countdown, change number, generic invalid errors, routes new users to profile setup and returning users home.
  - `ProfileSetupScreen` — full name, suggested unique username (auto-updates until edited), required terms checkbox, `USERNAME_TAKEN` handling.
  - `CricketSetupScreen` — optional role/batting/bowling/city with Skip (local prefs only).
  - `FinishScreen` — contextual next step (pending shared link vs home).
  - `GuestBrowseScreen` — read-only live scores + Sign in.
  - `PublicTournamentScreen` — public `/t/<id>` view from v1 safe projection.
- **`AuthGate`**: guest → Welcome → OBS dashboard or required Profile setup → HomeShell.
- **Deep links**: `CricketApp` is now a `WidgetsBindingObserver` handling cold/warm `RouteInformation` → validated pending route; `HomeShell` opens `/t/<id>` after login/onboarding. AndroidManifest adds verified App Links intent filter for `ticker.acticossportsandevents.com` (`/t`, `/p`, `/invite`, `/m`); backend serves `/.well-known/assetlinks.json` when `ANDROID_ASSETLINKS_SHA256` is set.
- **Legacy login screen**: added "New? Continue with WhatsApp" link; existing email/OBS login preserved for compatibility.

### Verification (Phase 3)

| Check | Result |
|---|---|
| `cd sports && flutter test` | **112 pass / 0 fail** (102 existing + 10 new onboarding/v1 client tests) |
| `flutter analyze` on changed files | 1 unused import fixed; clean |
| `flutter pub get` | succeeded (`flutter_secure_storage` added) |

### Not done / pending in Phase 3

- Existing-player claim candidates (`GET/POST /players/claims`) and "personalise" follow step.
- Settings screen server-backed: change number, recovery, account deletion, consent management, device/session list.
- `assetlinks.json` requires the release signing SHA-256 fingerprint set in `ANDROID_ASSETLINKS_SHA256` on Render (owner action) before Android verifies App Links; web fallback for `/t/:id` is still the static share page (Phase 5 registration web page pending).
- Refresh-token auto-rotation on API 401 in the app is implemented as a method (`refreshV1Session`) but not yet auto-wired into every screen's legacy calls.
- Guest browse uses repo live endpoint; full public web fallback / SEO pages come with Phase 5.

---

---

## Phase 2 admin UI + Phase 4/5 core (2026-12-15, second pass)

### Admin React provider console (completed Phase 2 UI)
- `admin/src/api.js`: `adminV1Login`, `adminV1Api` (Bearer admin token + `x-admin-totp` step-up, structured error codes, token persisted separately from the legacy admin key).
- `admin/src/WhatsAppV2.jsx`: individual admin login (username/password/TOTP), provider console sections Overview / Accounts / Routing / OTP policy / Templates (+ provider mappings) / Queue / Audit, step-up TOTP modal for every sensitive action, secret-write-only account form (Meta/Baileys/Mock), account status with masked phone + ephemeral Baileys QR, routing save with version bump, queue retry hidden for OTP jobs, signed-out state.
- `admin/src/App.jsx`: WhatsApp tab now shows the V2 console with the legacy officials desk kept in a collapsible `<details>` so nothing regresses.
- Backend tweaks: Baileys provider status returns `qrDataUrl`; admin account status endpoint strips QR for non-Baileys providers and masks phone.
- `cd admin && npm run build` → success (36 modules, `dist/` rebuilt).

### Phase 4 — Teams core
- Migration `013_teams_tournaments.sql`: `team_memberships` (roles owner/captain/manager/player, states, unique active member index), `team_invitations` (hashed token, role, expiry, accepted/revoked), `player_claims` table (endpoints pending).
- `backend/src/v1/teamRoutes.js` + `router.js`: owner membership created with team; staff = admin/owner/active owner|captain|manager; `POST /teams/:id/players`; `GET /teams/:id/members`; invitation create (token returned once + `inviteUrl`) / list (no token) / revoke / accept (single-use, expiry, 409/410 errors); `PATCH /teams/:id/members/:membershipId` (role change, remove, owner immutable); `/me/teams` returns memberships with `membershipRole`; team PATCH/DELETE now allow staff roles.
- Store methods in `backend/src/v1/store.js` + memory test store.

### Phase 5 — Tournament publishing & registration core
- Migration 013 additions: `tournaments.owner_user_id`, `state`, `registration_state`, `capacity`, `rules_version`; legacy rows grandfathered as `published` and owner backfilled from `created_by`; `matches.tournament_id`, `fixture_id`; `tournament_registrations` (active-unique index), `registration_roster`.
- Routes: `POST /tournaments` (draft), `GET /me/tournaments`, `POST /tournaments/:id/publish`, `/registration/open`, `/registration/close`; public list/detail hide drafts and expose `state`, `registrationState`, `registrationOpen`, `approvedCount`, `slotsLeft`; `POST /tournaments/:id/registrations` (team staff only, roster defaults to team players, min 2/max 30, all players must belong to team, duplicate 409); `GET /tournaments/:id/registrations`; `PATCH /tournaments/:id/registrations/:registrationId` (approve with transactional capacity check + row lock `FOR UPDATE`, reject, waitlist, fee status, note); `POST /registrations/:id/withdraw`.
- Public responsive web page `backend/public/tournament.html` served at `/t/:id`: tournament view, WhatsApp OTP login/resend, onboarding form, team select/create, add players, submit registration; bearer tokens in localStorage with refresh-on-401.
- OpenAPI: `ActiScore_V2/docs/openapi-v1-phase45.yaml`.

### Verification (second pass)
| Check | Result |
|---|---|
| `cd backend && npm test` | **65 pass / 0 fail** (3 new HTTP suites: invitations/memberships, tournament lifecycle/capacity, concurrent approvals) |
| Real PostgreSQL 18 temp cluster: full migrations | 13 migrations applied once, ledger `001…013`, 66 public tables |
| Real PostgreSQL smoke (team + 2 players via API, invitation → captain accept, second invitation allowed, tournament draft hidden → publish → open, two registrations, `Promise.all` approvals with capacity 1 → `[200, 409]`, exactly one approved row, roster listing, public projection safe) | **PG PHASE45 SMOKE OK** (temp cluster removed) |
| `cd admin && npm run build` | success |

### Remaining after second pass (next tasks)
1. Phase 5 UI: Flutter tournament creation wizard fields + registration screens (captain submits, organiser reviews) and registration UI on Flutter `PublicTournamentScreen`; admin panel optional tournaments/registrations review tab.
2. Phase 4 extras: player claims review endpoints/UI, ownership transfer, Flutter team members/invitations screens.
3. Phase 6 fixtures/stages/fixtures generation and standings.
4. Phases 7–11 as listed in `task.md`.

---

## Phase 6 — Fixtures & standings core (2026-12-15, third pass)

- Migration `014_fixtures_standings.sql`: `tournament_stages`, `fixtures` (unique linked match, round/slot/teams/schedule/venue/status/winner/placeholder), `tournament_rules` (points + tie-break order + version), `standings_snapshots`.
- `backend/src/v1/fixtures.js` (pure): `generateRoundRobin` (circle method, odd-team byes, double round robin), `generateKnockout` (seeded bracket, byes, placeholder later rounds, round names), `findScheduleConflict` (same-time team or venue clash, ignores cancelled/abandoned/self), `computeStandings` (points, W/L/T/NR, runs/balls for-against with all-out full-quota NRR, abandonment points, linked-match completion override, configurable tie-break order).
- `backend/src/v1/fixtureRoutes.js`: `GET/PATCH /tournaments/:id/rules`, `GET/POST /tournaments/:id/stages`, `GET /tournaments/:id/fixtures`, `POST /fixtures/preview` (approved teams only when registrations exist, returns conflicts/warnings/byes), `POST /fixtures/publish` (round_robin/double/knockout/manual, appends new published stage, never touches completed fixtures, conflict 409), `PATCH /fixtures/:fixtureId` (teams/schedule/venue with conflict check), `POST /fixtures/:fixtureId/match` (creates 7-digit match, idempotent link), `POST /fixtures/:fixtureId/result` (completed/abandoned/cancelled, winner validation), `GET /tournaments/:id/standings` (computes and stores snapshot).
- Store methods (pg + memory) for rules, stages, fixtures, matches from fixtures, innings/events lookup, snapshots; OpenAPI `ActiScore_V2/docs/openapi-v1-phase6.yaml`.
- Tests (`backend/test/v1/fixtures.test.js`): generation even/odd/double/knockout byes, conflict detection, standings math incl. NRR/abandonment/custom points/linked-match override, HTTP preview/publish/conflicts/link/result/rules/standings/abandon, knockout placeholder validation, draft hiding.

### Verification (third pass)
| Check | Result |
|---|---|
| `cd backend && npm test` | **71 pass / 0 fail** (6 new fixture tests) |
| Real PostgreSQL 18 temp cluster (migrations 001–014) | 14 migrations applied once, 70 public tables |
| Real PostgreSQL smoke: registrations → preview → publish round robin → link match → manual result → rules v1 → standings rows + snapshot row → same-time manual publish 409 SCHEDULE_CONFLICT | **PG PHASE6 SMOKE OK** (cluster removed) |

### Fourth pass (2026-12-15): Flutter public tournament screen
- `sports/lib/data/v1_api.dart`: added `listMyTeams`, `fetchTeam`, `createTeam`, `addTeamPlayer`, `submitTournamentRegistration`, `fetchFixtures`, `fetchStandings`.
- `sports/lib/ui/public_tournament_screen.dart`: rewritten with Info / Fixtures / Standings tabs; Info shows details, registration pill, slots/approved count, and registration panel for signed-in v1 users (team dropdown from `/me/teams`, create team, squad list, add player with role, min-2 gate, submit → status, clear errors for `ALREADY_REGISTERED` / `REGISTRATION_CLOSED`); guests see sign-in hint; fixtures list shows rounds/teams/placeholders/venue/time/status; standings table shows position/P/W/L/Pts/NRR.
- Tests: `sports/test/public_tournament_screen_test.dart` (3 widget tests: guest details/fixtures/standings; captain adds player + registers; already-registered error). **Flutter suite: 115 pass / 0 fail.**

### Remaining after fourth pass
1. Flutter organiser workspace UI (approve/reject/waitlist registrations, publish fixtures preview/publish) and tournament creation wizard fields; Flutter fixtures management screens.
2. Automatic knockout advancement when a linked match completes; head-to-head tie-break; fixture result sync from live match scoring; schedule revision notifications (Phase 8 outbox).
3. Phases 7–11 as listed in `task.md`.

---

## Phase 7 — Authoritative scoring core (2026-12-15, fifth pass)

- Migration `015_scoring_commands.sql`: `matches.revision`, `ball_events.voided_at/voided_by`, `scorer_leases`, `match_commands` (unique match+revision), `match_score_events` (unique match+revision).
- `backend/src/v1/scoring.js`: `normalizeDelivery` (extras/aliases, wide/no-ball rules, dismissal fields, validation), `createScoringService` with per-match serialization, lease acquire/renew/release (renew same epoch; takeover/release bumps epoch), `applyCommand` inside `store.withScoringTransaction` (row locks on match + lease in PG): dedupe command before revision/lease checks, `LEASE_REQUIRED / LEASE_EXPIRED / EPOCH_STALE / REVISION_CONFLICT / COMMAND_ID_REUSED`, DELIVERY appends event + computes score + auto-creates second innings / completes match with result text, UNDO voids latest active event (compensating, history kept) and restores live if match was completed / removes empty second innings, CORRECTION voids target and optionally replaces latest active delivery; writes `match_commands` + `match_score_events` atomically; callbacks only after commit.
- `backend/src/v1/scoringRoutes.js`: `POST/DELETE /matches/:id/lease`, `POST /matches/:id/commands`, `GET /matches/:id/scorecard`, `GET /matches/:id/stream` (SSE `id: revision`, `event: snapshot|score.delivery|score.undo|score.correction`, `schemaVersion`, `committedAt`, Last-Event-ID contiguous replay or snapshot on gap, 20s heartbeat).
- Legacy `eventsOf` in `routes.js` now ignores voided rows (`voided_at IS NULL`).
- Store methods (pg + memory): scoring transaction adapter, lease ops, score event log; OpenAPI `ActiScore_V2/docs/openapi-v1-phase7.yaml`.
- Tests (`backend/test/v1/scoring.test.js`): normalization rules; lease/fencing/idempotency/revision/EXPIRED/EPOCH_STALE/release; wide/no-ball/bye/wicket score math; UNDO + CORRECTION void/replace rules; innings break, empty-innings undo, chase completion, undo win restores live; SSE snapshot + committed event + Last-Event-ID replay + current-revision no-op + future revision snapshot.

### Verification (fifth pass)
| Check | Result |
|---|---|
| `cd backend && npm test` | **75 pass / 0 fail** (4 new scoring tests) |
| Real PostgreSQL 18 temp cluster: migrations 001–015 | 15 migrations applied once, 73 public tables |
| Real PostgreSQL smoke: lease acquire + held 409, DELIVERY, duplicate replay, stale revision 409, two concurrent commands at same revision → `[201, 409]`, UNDO, CORRECTION void, 4 commands / 4 committed score events / match revision 4, voided rows kept, scorecard | **PG PHASE7 SMOKE OK** (cluster removed) |

### Remaining after fifth pass
1. Flutter scorer offline outbox (SQLite), switch app scoring push from legacy snapshot to v1 commands, conflict/reconciliation UI.
2. Finalise/handover endpoints + lease approval; legacy snapshot write path retirement after app migration; legacy overlay fan-out of v1 committed events (Phase 9).
3. Phases 8–11 as listed in `task.md`.

---

## Phase 8 — Stats, officials & transactional outbox core (2026-12-15, sixth pass)

- Migration `016_stats_officials_notifications.sql`: `match_officials.status/user_id/responded_at/is_replacement_of/updated_at`; `user_notification_preferences`; `notification_outbox.dedupe_key/lease_until` + unique dedupe index; `match_stats_snapshots`.
- `backend/src/v1/stats.js`: `computePlayerStats` (batting/bowling/fielding from active deliveries; voided ignored; wide/no-ball/bye rules; bowler wicket exclusions; catches/stumpings/run-outs) and `computeCareerStats` (per-match aggregation).
- `backend/src/v1/outbox.js`: `createOutboxService` — dedupe-keyed enqueue, `drain` claiming via `FOR UPDATE SKIP LOCKED` with lease expiry recovery, retries with backoff → failed after 5 attempts; delivery resolves `user_notification_preferences` (in_app + category toggle) and creates at most one in-app notification per event; no recipient/prefs-off → skipped & processed.
- `backend/src/v1/officialsRoutes.js`: `GET/POST /officials` (masked phone), `GET/POST /matches/:id/officials` (public no-phone projection; organiser-only assign; `OFFICIAL_ALREADY_ASSIGNED`, `ROLE_TAKEN`, `replace:true` revokes + links replacement; auto-links user by verified phone; enqueues `official.assigned`), `POST /assignments/:id/accept|decline` (owner check by user link/phone; idempotent; notifies match creator), `POST /assignments/:id/revoke`, `GET /me/notifications` + `POST /me/notifications/read`, `GET/PATCH /me/notification-preferences`, `GET /matches/:id/stats` (revision-cached snapshot, recomputes after correction/undo), `GET /players/:id/career`.
- Scoring hooks: match completion in `scoringRoutes.js` enqueues a deduped `match.completed` outbox event for the match creator.
- Store methods (pg + memory) for all of the above; OpenAPI `ActiScore_V2/docs/openapi-v1-phase8.yaml`.
- Tests (`backend/test/v1/phase8.test.js`): stats rules + career; outbox dedupe/preferences/idempotent drain; HTTP officials lifecycle with notifications/preferences/read; revision-aware stats cached then recomputed after undo + career; match.completed exactly-once notification.
- Verification: `cd backend && npm test` → **80 pass / 0 fail**; real PostgreSQL 18 smoke (16 migrations, 75 tables; outbox processed, notifications, stats snapshot revision=3 after undo, career) → **PG PHASE8 SMOKE OK**.

### Remaining after sixth pass
1. Flutter UI for officials assignments, notification inbox/preferences, match stats/career; Flutter offline outbox.
2. Legacy MVP/badge recalculation on correction (versioned rules), assignment time-conflict against fixture schedule, WhatsApp dispatch of outbox events.
3. Phases 9–11 as listed in `task.md`.

---

## Phase 9 — Broadcast core (2026-12-15, seventh pass)

- Migration `017_broadcast_outputs_themes.sql`: `overlay_outputs` (token hash, prefix, created_by, revoked_at, last_accessed_at), `match_theme_assignments` (slug, package_id, updated_by), `match_theme_history` (append-only).
- `backend/src/v1/broadcastRoutes.js` + `index.js`:
  - `GET/PUT /matches/:id/theme` (published-package validation; empty slug = built-in), `POST /matches/:id/theme/rollback` (previous distinct theme from history, 409 `NO_THEME_HISTORY`).
  - `GET/POST /matches/:id/outputs`, `DELETE /outputs/:id`; token shown once (hash stored); stable route `GET /output/match/:token` → 302 to `/overlay/controller.html?slug=<assigned>&match=<id>&output=obs` (or built-in overlay), re-resolved on every load/theme switch; revoked/unknown → 404; tracks last_accessed_at.
  - `POST /matches/:id/pairing` (6-digit, 10 min, single use, collision retry), `POST /broadcast/pair` (creates `broadcast_devices` row, match-scoped JWT via `signDeviceToken`, hashed rotating refresh token), `POST /broadcast/device/refresh`, `GET /matches/:id/devices`, `DELETE /devices/:id`; `broadcast_audit` rows.
  - Replay bridge WS (`/api/replay/bridge`) now accepts paired-device JWTs (`x-device-token`/`Authorization: Bearer`) after checking device not revoked, in addition to legacy static bridge token.
- Store methods (pg + memory) + OpenAPI `ActiScore_V2/docs/openapi-v1-phase9.yaml`.
- Tests (`backend/test/v1/broadcast.test.js`): theme validation/assignment/rollback/no-history, output create/list-hidden-token/resolve/theme-switch-same-URL/revoke/404, pairing permission/code/expiry/single-use, scoped JWT claims, device list no secrets, refresh rotation/old-token rejection, revoke → DEVICE_REVOKED, audit rows.
- Verification: backend **82 pass / 0 fail**; real PostgreSQL 18 smoke (17 migrations, 78 tables; theme → output redirect → built-in switch → rollback → revoke; pairing → pair → refresh → revoke; broadcast audit) → **PG PHASE9 SMOKE OK**.

### Remaining after seventh pass
1. Admin/Flutter UI for output links, theme selection, paired devices; package version snapshots/editor UI + sandbox origin/CSP for untrusted package JS.
2. Device-token scoping on replay command endpoints (`/api/replay/start` etc.) and legacy static bridge token retirement.
3. Phases 10–11 (server community/store, release hardening) + Flutter offline outbox.

---

## Phase 10 — Community, store & watch core (2026-12-15, eighth pass)

- Migration `018_community_store_watch.sql`: `post_comments`, `post_reactions`, `content_reports`; `order_items`, `entitlements`; `live_streams`; posts moderation columns + orders `status`/`payment_mode`.
- `backend/src/v1/communityRoutes.js`: `GET/POST /posts` (pagination limit, kind filter, author from verified user), `GET/DELETE /posts/:id` (author/admin soft-hide, comment count), `POST /posts/:id/like` (toggle reaction with atomic likes count), `GET/POST /posts/:id/comments`, `DELETE /comments/:id`, `POST /reports` (entity existence + duplicate open report 409), `GET /products`, `POST /orders` (server-computed totals, merged quantities, ignores client total, demo checkout labelled, no paid entitlement auto-grant), `GET /me/orders`, `GET /me/entitlements`, `GET /streams` (live only, safe projection without ingest keys), `GET /streams/:id`.
- `admin.js` additions: `GET /admin/moderation/reports`, `PATCH /admin/moderation/reports/:id` (resolve/dismiss + optional hideContent), `POST /admin/entitlements/grant` (step-up), `GET/POST/PATCH/DELETE /admin/streams` (step-up, http(s) URL validation, provider/status enums, secret ingest key write-only).
- Store methods (pg + memory) for posts/comments/reactions/reports, products/orders/order_items/entitlements, streams; tests `backend/test/v1/phase10.test.js` (2 suites).
- Verification: backend **84 pass / 0 fail**; real PostgreSQL 18 smoke (18 migrations; post/comment/like/report, demo order with order_items total 2500, entitlement grant, stream live public projection, report resolved) → **PG PHASE10 SMOKE OK**.

### Tenth pass (2026-12-15): Admin Moderation + Streams tabs
- `admin/src/CommunityOps.jsx`: shared individual-admin login/TOTP + step-up prompt shell; **Moderation** tab (reports filter by status, Resolve / Resolve & hide content / Dismiss); **Streams** tab (list with status, create form with http(s) URL/provider/status/optional match + write-only ingest key, Go live / Mark ended / Delete with step-up).
- `admin/src/App.jsx`: added `Moderation` and `Streams` tabs using the new components; `dist` rebuilt (build OK).

### Remaining after eighth pass (updated tenth pass)
1. Migrate Flutter `community_screen`, `looking_screen`, `home_screen` feed, `store_screen` off local `SocialStore` to these APIs. ✅ Admin Moderation/Streams tabs delivered; admin entitlements grant UI + tournaments review tab still pending.
2. Flutter offline outbox + v1 scoring switch; admin/Flutter UI for earlier phases; Phase 11 release hardening (backup/restore rehearsal, CI, monitoring, security/load/a11y, production Meta).

---

## Phase 11 — Release hardening tooling (2026-12-15, ninth pass — partial)

- `.github/workflows/v2-ci.yml`: CI jobs for backend (`npm ci`, `npm test`, syntax check), admin build, bridge tests, Flutter tests.
- `ActiScore_V2/docs/BACKUP_RESTORE.md`: pg_dump/pg_restore commands, scratch-DB restore rehearsal, migration-ledger verification checklist, rollback policy.
- `backend/scripts/load-smoke.mjs`: read-only concurrent latency smoke for `/api/v1` endpoints (prints throughput, p50/p95/p99, non-zero exit on >2% failures).
- `ActiScore_V2/docs/RELEASE_CHECKLIST.md`: honest launch-blocker tracker (what is verified vs pending).
- **Not executed:** CI on GitHub (not pushed), real backup/restore rehearsal against a production copy, staging load test, monitoring/alerts, security audit of legacy grants, production Meta/live provider tests, owner sign-offs. Phase 11 remains partial by design until those are done with the owner.

### Next task

**Remaining work before public launch** (see `docs/RELEASE_CHECKLIST.md` and `task.md`):
1. Flutter offline outbox + switch scoring writes to v1 commands; migrate Community/Looking/Store screens to server APIs.
2. UI follow-ups: admin moderation/streams/entitlements/tournaments tabs; Flutter organiser/team/officials/notifications/stats/broadcast screens.
3. Execute backup/restore rehearsal + staging load smoke + CI on push; rotate production secrets and create first admin; live provider verification.

Historical note:

**Phase 10 — community/store/watch** (server posts/comments/reactions/reports, migrate app off `SocialStore`, entitlements, configured streams) then Phase 11 release hardening. Historical note:

**Phase 9 — broadcast** (stable per-match output token URL, theme versions/sandbox, scoped device pairing, replay integration) or Flutter offline outbox + Phase 10. Historical note:

**Phase 8 — stats/officials/notifications** (revision-aware stats recompute on correction, assignment accept/decline, outbox notifications) or Flutter offline outbox. Historical note:

**Phase 7 — authoritative scoring** (server reducer/commands, leases, SQLite outbox, revisioned SSE) or Flutter fixtures/registration UI. Historical next-task note from first pass:

**Phase 2 UI + Phase 4/5**:
1. Admin React screens for the new WhatsApp architecture (Accounts, Routing, OTP policy, Templates/mappings, Queue with masked recipients + retry, Audit) using individual admin login + step-up TOTP; keep legacy endpoints until replaced.
2. Phase 4 — team memberships, invitations, player claims (`team_memberships`, `team_invitations`, `/api/v1/teams/:id/invitations|join`, `/invitations/:token/accept`, memberships/roster).
3. Phase 5 — tournament wizard fields/lifecycle, public share web page with registration, tournament registrations + roster + transactional capacity checks + organiser approval workspace.

### Eleventh pass (2026-12-15): Admin Tournaments review + Entitlements tabs
- Backend dmin.js: GET /api/v1/admin/tournaments, GET /api/v1/admin/tournaments/:id/registrations, PATCH /api/v1/admin/tournaments/:id/registrations/:registrationId (approve with transactional capacity check -> 409 CAPACITY_FULL, reject, waitlist; audit dmin.registration_*).
- Admin UI CommunityOps.jsx: TournamentsTab (select tournament, view roster, Approve / Waitlist / Reject) and EntitlementsTab (grant entitlement with TOTP step-up, recent grants table); wired into App.jsx rail + skip list.
- Verified: dmin build OK (37 -> 39 modules), backend tests still 84 pass.

### Twelfth pass (2026-12-15): Flutter server API client for community/store/watch
- sports/lib/data/v1_api.dart: added typed client methods etchPosts, createPost, etchPost, deletePost, 	ogglePostLike, etchComments, ddComment, deleteComment, eportContent, etchProducts, createOrder, etchMyOrders, etchMyEntitlements, etchLiveStreams.
- Test sports/test/v1_social_api_test.dart (MockClient) covers payload parsing, auth headers, order body, demo checkout note, stream projection and ALREADY_REPORTED error mapping. Flutter suite: 116 tests (run recorded below).
- Next: switch community_screen.dart, looking_screen.dart, home_screen.dart feed and store_screen.dart from local SocialStore to these methods (UI migration pending).

### Thirteenth pass (2026-12-15): SocialStore server-backed
- sports/lib/data/social_store.dart: posts/likes now persist via /api/v1 when a v1 session token exists (posts() maps server rows, caches last result to prefs for offline reads; dd()/like() use server first with local fallback on failure/no token; createOnServer, eport, checkoutDemo added; legacy local seed behaviour preserved under flutter_tester so existing widget tests stay offline).
- Tests: sports/test/social_store_test.dart (server mapping, POST/like/order calls, offline cache fallback, test-mode local seed). Flutter suite now 118 tests passing.
- Remaining: store_screen.dart still shows local product catalogue/cart (needs etchProducts/checkoutDemo wiring + server product IDs); comments/report UI in community screens; Flutter offline outbox.

### Fourteenth pass (2026-12-15): Store screen wired to server products + demo checkout
- sports/lib/ui/store_screen.dart: loads products from /api/v1/products when not under flutter_tester (falls back to bundled catalogue offline), prunes stale cart IDs, computes totals via safe product lookup, and Place order submits SocialStore.checkoutDemo() (POST /api/v1/orders) showing server-computed total with explicit demo-checkout message (no payment taken). Cart remains local in SharedPreferences.
- Verified: flutter analyze clean; full Flutter suite 118 tests passing.
- Remaining community/looking UI polish: comments/report actions UI, server refresh after posting (SocialStore.add/like already call the server), Flutter offline outbox + v1 scoring switch.

### Fifteenth pass (2026-12-15): v1 committed scoring events fan out to the OBS overlay
- ackend/src/routes.js: exported roadcastLiveMatch(matchId) — rebuilds the authoritative live view from committed DB state and broadcasts it as SSE all on /api/matches/:id/stream (same stream the built-in overlay and imported package controllers consume).
- ackend/src/v1/scoringRoutes.js + outer.js: egisterScoringRoutes accepts onScoreCommitted and invokes it after commit (and after SSE publish), never for duplicate/idempotent replays; errors are swallowed so a fan-out failure cannot fail the committed command.
- ackend/src/index.js: mounts /api/v1 with onScoreCommitted: (scoreEvent) => broadcastLiveMatch(scoreEvent.match_id).
- Test added: committed v1 DELIVERY invokes the hook once with match id/type/revision; duplicate command replay does not trigger it again. **Backend suite: 85 pass / 0 fail.**

### Sixteenth pass (2026-12-15): Admin tournaments review tests
- Added ackend/test/v1/admin_review.test.js: verifies admin token required (user token 401), admin tournament list fields, registrations with team + roster, invalid status 422, approve with transactional capacity -> 409 CAPACITY_FULL, waitlist/reject flows, NOT_REVIEWABLE conflicts, and audit actions. Backend suite: 86 pass / 0 fail.

### Seventeenth pass (2026-12-15): Overlay package response hardening
- ackend/src/security/headers.js: packageSecurityHeaders() + PACKAGE_CSP (frame-ancestors * for OBS/controller embedding, object-src 'none', base-uri 'self', inline scripts/styles + https assets allowed so existing ZIP packages keep working, connect-src limited to self/https, no-referrer, nosniff).
- ackend/src/index.js: serves /package-files/:slug/* with these headers (no-store preserved).
- Test ackend/test/v1/security_headers.test.js. Backend suite: 87 pass / 0 fail.
- Note: full origin-isolated sandbox for package JS remains pending; this pass is header-level hardening only.

### Owner decision (2026-12-15): Flutter offline outbox descoped
- The owner explicitly declined Flutter offline scoring / SQLite outbox work ("flutter offline i dont want to it").
- Consequence: the Flutter app stays **online-only** for scoring and all writes; when the server is unreachable the app shows errors/retries (existing behaviour) instead of queueing commands locally.
- Phase 7 remaining work is therefore reduced to switching app scoring writes from the legacy snapshot endpoint (POST /api/match) to the online /api/v1/matches/:id/commands flow (no local outbox / no offline reconciliation UI). Server-side lease, revision, corrections and idempotency already support this.
- Phase 7 authoritative scoring, offline restart/outbox tests and release-checklist offline items are marked descoped accordingly; no offline feature should be scheduled again without a new owner instruction.

### Eighteenth pass (2026-12-15): Scoring lease inspection + explicit handover
- ackend/src/v1/scoring.js: handoverLease({matchId, user, toUserId, ttlSeconds}) — current holder (or admin) releases the lease and re-acquires it for the target user (validated), bumping the fencing epoch so the previous holder's commands fail EPOCH_STALE.
- scoringRoutes.js: GET /api/v1/matches/:id/lease (current lease + revision for UI) and POST /api/v1/matches/:id/handover (audited match.lease_handover).
- Test appended in scoring.test.js (inspection, non-holder 409, unknown target 404, handover epoch 1→2, old holder fenced, new holder scores, audit). Backend suite: 88 pass / 0 fail.

### Nineteenth pass (2026-12-15): Match finalisation endpoint
- Migration  19_match_finalisation.sql: matches.finalised_at, matches.finalised_by.
- scoring.js: inaliseMatch({matchId, user}) — requires active scorer lease (not expired) or platform admin; only status=completed matches (else 409 MATCH_NOT_COMPLETE); idempotent once finalised; bumps revision, writes match.final committed score event (published to SSE + legacy overlay fan-out), stores finalised_by/at via scoring transaction.
- scoringRoutes.js: POST /api/v1/matches/:id/finalise (JWT), audited match.finalised.
- Test appended to scoring.test.js (non-holder 409 LEASE_REQUIRED, incomplete 409 MATCH_NOT_COMPLETE, completed match finalises with revision bump + match.final event, row flags, idempotent repeat). Backend suite: **89 pass / 0 fail**.
- Note: migration 019 applied in memory tests; fresh-PostgreSQL smoke for 019 still pending (simple additive ALTERs).

### Twentieth pass (2026-12-15): Registration outbox notifications
- outer.js/	eamRoutes.js: outbox created before tournament routes and passed in; registration submitted → 	ournament.registration_submitted to tournament owner; organiser review (approved/rejected/waitlisted) → 	ournament.registration_<status> to submitting captain; dedupe keys per registration+status, drained immediately, failures never block the request.
- Test ackend/test/v1/tournament_notifications.test.js (organiser notified on submit, captain notified on approve/waitlist, dedupe). Backend suite: 90 pass / 0 fail.

### Twenty-first pass (2026-12-15): Fixture publish outbox notifications
- outer.js/ixtureRoutes.js: outbox passed to fixture routes; publishing fixtures enqueues 	ournament.fixtures_published for every approved registration's submitting captain (dedupe key per stage + registration, payload includes fixtureCount), drained immediately; failures never block publish.
- Test appended to 	ournament_notifications.test.js (approved captains notified once per published stage). Backend suite: 91 pass / 0 fail.

### Twenty-second pass (2026-12-15): Device-scoped replay command enforcement (legacy routes)
- ackend/src/routes.js: equireScorerOrAdmin (used by replay start/cancel/settings/status/clips and broadcast score/undo/end-innings/graphic controls) now also accepts paired broadcast-device tokens via x-device-token or Authorization: Bearer (verified with erifyDeviceToken), checks the device exists and is not revoked, and rejects with 403 if the device's paired match does not match the request's matchId.
- Static sync/admin keys keep working for legacy clients/bridge; no API shape changes.
- Backend suite: 91 pass / 0 fail (legacy routes.js paths are covered by syntax check + existing tests; live HTTP replay control suites require PostgreSQL).

### Twenty-third pass (2026-12-15): Fixture reminder outbox event
- ixtureRoutes.js: POST /api/v1/tournaments/:id/fixtures/:fixtureId/remind (organiser) enqueues a deduped match.reminder_due outbox event for the submitting captains of both approved fixture teams (payload includes scheduledAt/venue/matchId), drains immediately, audits 	ournament.fixture_reminder_sent, returns {ok, fixtureId, notified}.
- Test appended to 	ournament_notifications.test.js (403 non-organiser, 2 notifications, second call deduped notified=0). Backend suite: 92 pass / 0 fail.

### Twenty-fourth pass (2026-12-15): Remaining backend hardening batch
- Outbox WhatsApp dispatch: outbox.js now accepts whatsappQueue (wired in outer.js with the durable jobs queue). When a recipient has whatsapp enabled + category allowed + a verified phone on file, each processed outbox event enqueues one idempotency-keyed job (outbox:<eventId>, category mapped matches/officials/tournaments → routing category, text fallback + variables, payload cleared after send) and drains it; in-app notification still created independently. Provider failures never fail outbox processing. Test added in phase8.test.js (mock provider dispatch, preference-off skips WhatsApp, queue idempotency).
- Retirement switches (default off to keep current APK/bridge working): RETIRE_LEGACY_SNAPSHOT=1 makes POST /api/match return 410 LEGACY_SNAPSHOT_RETIRED; RETIRE_STATIC_BRIDGE_TOKEN=1 makes the replay bridge WS reject the shared static token (paired device tokens still accepted).
- MVP/badge recalculation on corrections: v1 committed score events (score.delivery, score.correction, score.undo, match.final) now trigger legacy wardMatch(matchId) from index.js (failures logged, never block the response); adges.js event queries now ignore voided deliveries (oided_at IS NULL).
- Individual-admin auth on legacy admin endpoints: /api/admin/* middleware accepts Authorization: Bearer <admin_access token> after verifying signature + live, unrevoked dmin_sessions row, bridging to the existing admin-key check; shared admin key still works for legacy panel login.
- Backend suite: **93 pass / 0 fail**; syntax checks pass. Not done: full origin-isolated package sandbox (separate hostname), live-PostgreSQL verification of awards recalculation.

### Twenty-fifth pass (2026-12-15): Admin v2 tabs open directly with the control-room admin key (owner request)
- Owner asked to remove the extra admin security for now and show every admin feature directly.
- Backend 1/admin.js: equireAdminAuth accepts the shared control-room X-Admin-Key (or ?key=) and synthesises { id: 'admin_key', username: 'admin', role: 'superadmin', via: 'admin_key' }; equireStepUp auto-passes for dmin_key sessions; individual-admin Bearer tokens + TOTP step-up remain supported for later hardening. Logout handles key sessions without a sid.
- Admin UI pi.js: dminV1Api always sends the saved control-room admin key (no individual token/TOTP). CommunityOps.jsx shared shell and WhatsAppV2.jsx no longer render the individual-admin login card or authenticator step-up modals; tabs load and act immediately after outer admin-key sign-in.
- Test ackend/test/v1/admin_key_access.test.js (wrong/missing key 401, admin key gives /auth/me superadmin and opens WhatsApp accounts/tournaments/moderation, entitlement grant succeeds without TOTP). Backend suite: 94 pass / 0 fail; admin dist rebuilt.

### Twenty-sixth pass (2026-12-15): Render port-scan timeout fix (fast boot, listen-first, migration visibility)
- Render reported 'Port scan timeout reached, no open ports detected' for 15 min. Root causes addressed: 
pm start ran seed.js (full migration pass + demo seed) before index.js, so the port only opened after two complete migration runs; the migration runner also opened a transaction/lock/query round-trip for every already-applied file on high-latency hosted Postgres; and there was no visibility into which migration was running.
- ackend/package.json: start now runs src/index.js only (seed stays available via 
pm run seed for a fresh demo DB).
- ackend/src/db.js: migration runner reads the ledger once, skips applied files with checksum verification in memory, only opens transactions for pending migrations; logs [db] applying migration <file> / [db] applied migration <file>; sets lock_timeout=30s / statement_timeout=120s per migration and reports which migration failed.
- ackend/src/index.js: validates config, binds server.listen(PORT) immediately, then runs initDb() + replay init; while starting, /api/health returns 200 {status:'starting'} and other routes return 503 STARTING; logs [boot] steps and full error/stack on failure. Local smoke: bound immediately, ready in ~7.5s, /api/v1/health 200. Backend tests: 94 pass / 0 fail.

### Twenty-seventh pass (2026-12-15): Legacy migration checksum repair + Render start-command note
- Render logs showed Migration 001_overlays.sql changed after it was applied (checksum mismatch) — a pre-ledger deploy had recorded an older checksum for the idempotent legacy file, blocking boot.
- ackend/src/db.js: already-applied legacy migrations  01– 10 now adopt the current file checksum with a warning ([db] updating recorded checksum for legacy migration ...) instead of bricking boot; V2 migrations  11+ still fail strictly on mismatch.
- Also observed Render logs Failed running 'src/index.js'. Waiting for file changes before restarting... = 
ode --watch (npm run dev) is configured as the Render start command; that keeps the process alive on crash so Render only sees a port-scan timeout. Render Start Command must be 
pm start (
ode --no-warnings src/index.js).
- Backend suite: 94 pass / 0 fail; syntax clean.

### Twenty-eighth pass (2026-12-15): WhatsApp OTP delivery + Baileys conflict fixes
- Root cause 1 (OTP 'Could not send verification code'): ackend/src/index.js built createV1Router without legacyBaileys, so the v1 Baileys adapter always threw BAILEYS_UNAVAILABLE even when the legacy WhatsApp desk was connected. Now passes the whole whatsapp.js module namespace (legacyBaileys: legacyWhatsApp).
- Root cause 2 ('Stream Errored (conflict)'): every instance sharing DATABASE_URL auto-started the same stored WhatsApp session on boot (e.g. local backend + Render), so Baileys replaced both sockets. Auto-connect on boot is now enabled only on hosted instances (RENDER env) or when WHATSAPP_AUTO_START=1; locally the admin Connect button still works. Log line explains when auto-connect is off.
- Baileys provider disconnect no longer calls logoutWhatsApp() (which unlinked the device and cleared auth); added stopWhatsApp() and use it so disconnect/restart only ends the socket. Explicit legacy logout still unlinks.
- Backend suite: 95 pass / 0 fail.

### Twenty-ninth pass (2026-12-15): Scan-QR Baileys made zero-config + sent_at SQL fix
- ackend/src/whatsapp/providers/manager.js: Baileys is allowed in production without any env flag; production fallback uses the scanned legacy Baileys session (legacy-baileys) when no routing rule/account exists, so OTP/messages work right after scanning QR. Mock stays blocked in production; Meta routing still works.
- dmin/src/App.jsx + rebuilt dmin/dist: QR scan WhatsApp desk shown first on the WhatsApp tab; advanced provider console (routing/Meta/queue) moved into a collapsed section.
- ackend/src/whatsapp.js: fixed markMatchOfficial SQL (column "sent_at" is of type bigint but expression is of type text) by binding a bigint-cast parameter instead of a CASE mixing parameter text/null.
- Tests updated for Baileys production policy + fallback. Backend: 95 pass / 0 fail; admin build OK.

### Thirtieth pass (2026-12-15): Hosted WhatsApp auto-connect no longer env-dependent; conflict-proof local session
- ackend/src/index.js: auto-connect default is now platform-based: on Linux/Render always auto-connect the stored WhatsApp session (WHATSAPP_AUTO_START=0 to opt out); on Windows local dev it is off unless WHATSAPP_AUTO_START=1. Logs [whatsapp] auto-connecting... on boot.
- ackend/src/whatsapp.js: Windows local dev uses a separate local-dev WhatsApp session id so it can never clash/conflict with production's crikapp session; added [whatsapp] connected and connection-closed/reconnect logs with status code.
- ackend/src/v1/queue.js: OTP send failures now log [queue] OTP job <id> failed: <reason> for hosting logs.
- Backend tests: 96 pass / 0 fail.

### Thirty-first pass (2026-12-15): Single-owner WhatsApp session lease + OTP send limits temporarily off
- Root cause of persistent 'Stream Errored (conflict)' (code 440): more than one process owned the same crikapp WhatsApp creds and reconnected every 5s. ackend/src/whatsapp.js now uses a DB lease in job_leases (whatsapp_session:<session> row): only one instance owns the session, lease renews every 10s, expires after 30s if the process dies, and waiting instances retry every 5s with a clear status/log instead of connecting. Works through Supabase/PgBouncer (advisory session locks were unreliable there). Logs include pid + Render instance id.
- ackend/src/v1/otp.js: owner request — temporarily removed OTP resend cooldown and per-phone/per-IP hourly caps so the same number can be sent multiple codes during testing; esend_available_at is immediate; challenge TTL (5 min) and wrong-code attempt limit (5) remain. Tests updated.
- Backend suite: 95 pass / 0 fail; lease SQL verified against Postgres (second owner rejected while held, allowed after expiry).
