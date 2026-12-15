# ActiScore V2 — Phase 0 repository audit

Date: 2026-12-15
Baseline commit: `9c1738e` (`master`) + untracked/modified working tree (below)
Auditor: agent (read-only audit; no production database was queried or modified)

## 1. Git / working tree state

```text
 M backend/src/auth.js          (uncommitted device-token helpers)
 M backend/src/db.js            (uncommitted: runs 010 migration)
 M backend/src/replay/engine.js (uncommitted 1-line change)
?? ActiScore_V2/                (this specification package)
?? backend/migrations/010_broadcast_devices.sql
?? docs/SYSTEM_DESIGN.md        (V1 as-built design produced earlier)
```

All pre-existing changes are preserved. Nothing was reverted, committed or deleted.

## 2. Toolchain baseline

| Tool | Version | Status |
|---|---|---|
| Node / npm | v24.11.1 / 11.8.0 | available |
| Flutter / Dart | 3.47.5 / 3.13.4 | available (`C:\Flutter\flutter`) |
| Docker | 29.9.3 | available (not used in Phase 0) |
| PostgreSQL | hosted Supabase (`aws-1-ap-southeast-2.pooler.supabase.com`) | **not touched by tests** |

## 3. Existing test baseline

| Suite | Command | Result |
|---|---|---|
| Backend unit | `cd backend && npm test` | 18 pass / 0 fail (`discovery_scorer`, `mvp`, `overlaystats`, `replay-engine`) |
| Bridge unit | `cd bridge && npm test` | 3 pass / 0 fail (OBS driver, vMix driver) |
| Admin build | `cd admin && npm run build` | success (vite 6.4.6, `dist/` rebuilt identically) |
| Flutter | `cd sports && flutter test` | 102 pass / 0 fail (19 test files, ~22 s) |

### 3.1 Flutter test result

`00:22 +102: All tests passed!` — 19 test files including scoring engine, auth/login, home/cricket/discover/tournament/profile/performance screens, OBS overlay/ticker, replay and MVP widgets, start-match flow.

**No API integration tests, no database tests, no auth/authorization tests existed before V2.**

## 4. Runtime inventory (as built)

### 4.1 Backend entry & lifecycle

- `backend/src/index.js` — Express 4, JSON limit 40 MB, CORS open, compression disabled for SSE, mounts `/api` legacy router, `/admin` static, `/overlay` static (no-store), package runtime/files, `/output/*`, short links, `/invite|/p|/t` share page.
- Startup: `seed.js` (idempotent demo seed) → `initDb()` → `replayEngine.init()` → `startReplayBridge(httpServer)` → listen → `startRealtime()` (Supabase `postgres_changes`) → `startStreaming()` (MediaMTX when `STREAMING != 0`) → `startWhatsApp()` (Baileys).
- `backend/src/db.js` — `pg.Pool` max 5, Supabase pooler :6543; base DDL for 11 tables; re-runs hardcoded migrations `001`–`010` on **every** boot, no ledger/checksum/lock.

### 4.2 Database schema (44 tables discovered from DDL/migrations)

| Group | Tables |
|---|---|
| Core | `users`, `teams`, `players`, `matches`, `innings`, `ball_events`, `match_players` |
| Content/store | `posts`, `products`, `orders`, `tickers` |
| Overlays | `graphics_packages`, `package_files`, `package_assets` |
| Discovery | `cricket_profiles`, `user_favourite_teams`, `user_favourite_players`, `user_cricket_interests`, `user_tournament_interests`, `cricket_groups`, `group_members`, `follows`, `user_blocks`, `user_mutes`, `dismissed_suggestions`, `user_discovery_settings`, `recommendation_events`, `recommendation_impressions`, `notifications` |
| Tournaments | `tournaments` |
| MVP/badges | `mvp_config`, `match_awards`, `badges`, `badge_awards` |
| Officials/WhatsApp | `officials`, `match_officials`, `whatsapp_auth`, `whatsapp_templates`, `whatsapp_messages` |
| Replay | `replay_clips`, `replay_settings` |
| Broadcast devices (uncommitted) | `broadcast_devices`, `broadcast_pairing_codes`, `broadcast_audit` |

No migration ledger, no checksums, no ownership columns on teams/matches, no FKs on core cricket tables, RLS off with public `SELECT` grants to `anon`/`authenticated`/`service_role`.

### 4.3 API inventory (legacy `/api`, 100+ route definitions)

| Domain | Count | Locations |
|---|---|---|
| Health/auth/me/state | 6 | `routes.js` (`/health`, `/ping`, `/auth/register`, `/auth/login`, `/me`, `/state`) |
| Teams/matches/live/SSE | 12 | `routes.js` (`/teams`, `/matches`, `/matches/:id`, `/live`, `/match-options`, `/matches/:id/stream`, `/matches/:id/balls`, `/matches`, `/match`, `/catalog`, `/match/:id`, `/matches/:id/ticker`) |
| Match extras | 6 | `/matches/:id/mvp`, `/matches/:id/notes`, `/matches/:id/intro`, `/matches/:id/graphic`, `/broadcast/:id/{score,undo,end-innings}` |
| Replay | 8 | `routes.js` + WS `/api/replay/bridge` in `bridgeServer.js` |
| Overlays/packages | 9 | `packages.js` |
| Tournaments | 6 | `tournaments.js` |
| Badges/MVP admin | 12 | `badges.js` (badgeApi) |
| Officials | 8 | `routes.js` |
| WhatsApp admin | 11 | `routes.js` |
| Discovery/social | 37 | `discovery.js` (suggestions, search, categories, profile, follow, block, mute, groups, notifications, settings, events, admin analytics) |
| Community/store/tickers | 7 | `routes.js` |
| Admin | 11 | `routes.js` (login, overview, users, posts, tickers, matches, orders) |

Auth on legacy routes: shared sync key (`x-sync-key`, default `cricket`), optional user JWT (30 d), shared admin key (`x-admin-key`, default `admin123` in code), static replay bridge token, per-session renderer token. No resource-ownership policies on matches/teams; tournaments check `created_by` when set; everything else open to any authenticated user.

### 4.4 Flutter inventory (`sports/lib`)

| Layer | Files | Notes |
|---|---|---|
| Entry/state | `main.dart`, `app.dart`, `state/{app_state,match_controller,whip_publisher}.dart` | Online-only bootstrap (`GET /api/state`), auth gate with scorer login or client-only OBS session, in-memory repository, snapshot push |
| Data | 16 files (`repository`, `api_client`, `match_api`, `discovery_api`, `tournament_api`, `tournament_stats`, `cricket_career`, `mvp_api`, `badge_api`, `replay_api`, `match_notes_api`, `live_settings`, `social_store`, `models`, `api`, `match_ids`) | `social_store.dart` still local SharedPreferences for community/looking/store |
| Domain | `scoring_engine.dart`, `live_score.dart`, `highlights.dart` | Pure replay engine; no SQLite outbox/cache |
| UI | 60 files (~55 screens/widgets) | Home, Cricket, Watch, Community, Store tabs; auth; scoring/scorecard; tournaments; profiles; OBS dashboard/overlay; go-live; discovery settings; etc. |
| Tests | 19 test files | widget/unit tests (see §3.1) |

### 4.5 Other clients/components

- `admin/` React+Vite: 12 tabs (Overview, Posts, Tickers, Overlays, Scoring, WhatsApp, Officials, Discovery, Badges, Matches, Users, Orders). Single shared admin key in `localStorage`; no individual admin accounts/MFA.
- `bridge/` Node replay bridge: outbound WSS, drivers OBS/vMix/HTTP/manual/sim/auto, heartbeat, fakes for tests.
- `cloudflare/keepalive/` Worker cron `*/5 * * * *` → `https://actiscore.onrender.com/api/ping`.
- `backend/public/overlay/` + `package-runtime.js`: built-in overlay/controller and package runtime.

## 5. Gap analysis vs V2 target (mapped to PLAN phases)

| Phase | Target | Current gap | Severity | Blocking? |
|---|---|---|---|---|
| 1 Foundation | `/api/v1`, migration ledger/locks/checksums, resource policies, session model (short access + rotating refresh), safe public projections, no default secrets, cross-account tests | None of these exist; `/api` has no versioning; migrations re-run without ledger; JWT is 30 d stateless with no revocation; broad grants; default secrets in code; public `/api/state` full dump | Critical | Yes |
| 2 WhatsApp + auth | Provider contract (Baileys dev + Meta Cloud prod + mock), OTP send/verify/resend, encrypted state, durable PostgreSQL queue with SKIP LOCKED, admin accounts/routing/templates, OTP/session APIs | Single Baileys module inline; QR/queue in-memory timer; no OTP; no Meta adapter/webhook; admin uses shared key; templates simple table | Critical | Yes |
| 3 Onboarding | Splash/welcome/phone/OTP/profile/cricket setup/player claim/personalise/finish; secure storage; App Links; pending route | Login is email+password; OBS client-only; no onboarding or deep-link handling | High | Yes |
| 4 Teams | Ownership, memberships, invitations, player claims, roster | teams have no owner/members; players belong to one team via `players.team_id`; catalog is full-dump push from app | High | Yes |
| 5 Tournaments | Wizard with publish/registration lifecycle, public share page with registration, capacity & transactional approval, organiser workspace | `tournaments` is setup-only JSON; no registration/stages; matches link by name; no web registration | High | Yes |
| 6 Fixtures | Stages, generation, dependencies, venue/team conflict checks, standings rules | None | High | Yes |
| 7 Scoring | Server canonical reducer, command log, lease/fencing epoch, SQLite outbox, compensating corrections, committed SSE with event IDs/revisions, no snapshot overwrite | App snapshot upsert + server manual scoring; last-writer-wins; no lease; no SQLite cache; SSE in-memory only; undo deletes rows | Critical | Yes |
| 8 Stats/officials | Assignment accept/decline, revision-aware stats/awards recalc, outbox notifications | Officials are direct rows + WhatsApp queue; awards computed on server completion only; no recalculation on correction | Medium | No |
| 9 Broadcast | Stable per-match output URL, theme versions/validation, sandboxed packages, scoped device pairing, replay integration | URL contains slug; packages stored/served from same origin as admin; device pairing is schema-only (uncommitted 010); replay engine works but session IDs/ack are partial | High | Yes |
| 10 Community/store/watch | Server posts/comments/likes, reports, entitlements, configured streams; app uses server | App screens use local `SocialStore`; server posts have no comments/reports; no entitlements; stream config is compile-time LAN defaults | Medium | No |
| 11 Release | Security/load/a11y tests, backup restore drill, CI, monitoring, production Meta setup | No CI tests beyond 18+3 unit tests; no backup/restore tooling; no monitoring | High | Yes |

## 6. Issue register (legacy findings carried forward)

| ID | Finding | Impact | Handling |
|---|---|---|---|
| A-01 | Shared `SYNC_KEY` (default `cricket`) embedded in APK grants snapshot/catalog/delete/graphics/replay access | Any APK holder can mutate any match | Retire only after app migration (Phase 7/3); Phase 1 adds strict config check + keeps legacy adapter for compatibility |
| A-02 | Default secrets in code (`JWT_SECRET`, `ADMIN_KEY`, bridge token) | Forgeable tokens if env missing | Phase 1: config validation (`STRICT_CONFIG=1` fails boot; production check reports) + rotation runbook |
| A-03 | Public `/api/state` full table dump (includes user emails, password hashes in `users`? — no users included, but includes all teams/players/matches/events) | Data exposure / payload size | Phase 1 adds v1 safe projections; legacy `/state` flagged and kept until Flutter migrates (Phase 3/7) |
| A-04 | Legacy routes accept any authenticated user for any match/ball write; no ownership on teams/matches | Cross-account tampering | Phase 1 enforces policies on `/api/v1`; legacy routes frozen until clients move |
| A-05 | Snapshot overwrite (`POST /api/match` deletes events absent from snapshot) can erase admin-scored balls | Data loss between scorers | Phase 7 replaces with command log; documented as known risk |
| A-06 | Migrations re-run on every boot without ledger/lock | Slow boot, drift undetected, concurrent boot races | Phase 1 migration ledger + advisory xact lock + checksums |
| A-07 | No admin accounts/MFA; shared `ADMIN_KEY` in localStorage | No audit trail, hard rotation | Phase 2 (admin accounts/MFA) |
| A-08 | Baileys session credentials plaintext JSONB in DB | Credential exposure on DB leak | Phase 2 encryption at rest (`CREDENTIAL_ENCRYPTION_KEY` AES-256-GCM) |
| A-09 | Packages execute HTML/JS on the main origin | XSS against admin/API origin if a package contains malicious script | Phase 9 sandbox origin/CSP; flagged as launch blocker |
| A-10 | In-memory SSE registry, discovery cache, replay sessions | Single-instance only; lost on restart | Phase 7 durable event cursor; Phase 1 documents |
| A-11 | Tournament matches joined by name; no registration/fixtures | Cannot run real tournaments | Phase 5/6 |
| A-12 | `social_store.dart` local-only | Data not shared across devices | Phase 10 |
| A-13 | Port mismatch (code 4000 / `.env` 5000 / Vite proxy 4000) | Dev confusion | Fix in Phase 1 docs; not breaking prod |
| A-14 | `render.yaml` comment says Neon; actual DB is Supabase | Documentation drift | Note only |
| A-15 | `/api/matches/:id/officials` public returns phone numbers; public projections leak PII | Privacy | v1 projections exclude phone; legacy endpoint flagged for Phase 2/8 |

## 7. Migration & backup plan

1. **Before any production schema change**: take a Supabase database backup / `pg_dump` snapshot. Verify restore into a scratch database (rehearsal required before Phase 11).
2. **Migration runner (Phase 1)**: add `schema_migrations(filename, checksum, applied_at)` and run each `.sql` in `backend/migrations/` exactly once inside a transaction holding `pg_advisory_xact_lock(hashtext('actiscore_schema_migrations'))`. Existing 001–010 are idempotent and will be recorded on first V2 boot. Checksum drift fails fast with an explicit message.
3. **All V2 migrations are additive first** (nullable columns, new tables, indexes). No destructive change, no data rewrite, no column drop without owner approval.
4. **Compatibility**: legacy `/api` routes and tables remain functional while `/api/v1` is introduced. Clients move phase by phase (Flutter Phase 3/7, admin Phase 2/9).
5. **Unresolved legacy rows** (teams/matches/tournaments without owners) remain readable/writable only where policy allows (see Phase 1 policy: null owner → platform admin only for management, public read remains).
6. **Rollback**: forward-compatible fixes / feature flags; schema rollback only by additive compensation. Pre-deploy backups retained per release during V2 rollout.
7. **Owner approvals required before**: production secret rotation (`STRICT_CONFIG=1` / rotating `SYNC_KEY`, `ADMIN_KEY`, `JWT_SECRET`), enabling RLS/revoking grants, dropping legacy columns/routes, Meta Cloud API credentials/templates, paid worker/hosting.

## 8. Phase 0 exit check

- [x] Routes/schema/screen inventory recorded
- [x] Git status and uncommitted changes recorded and preserved
- [x] Existing tests executed and recorded (§3; Flutter in PROGRESS.md)
- [x] Gap analysis and issue register written
- [x] Migration/backup plan written
- [x] No production data mutated; no secrets printed
- Next: Phase 1 implementation.
