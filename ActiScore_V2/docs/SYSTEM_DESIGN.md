# ActiScore V2 — System design

**Version:** 2.0 | **Date:** 2026-12-15 | **Status:** target specification; Phases 0, 1, 2 (backend + admin provider console) and 3 (core onboarding) are implemented, plus Phase 4/5 core (memberships/invitations, tournament publish/registration, public web registration, Flutter tournament registration/fixtures/standings), Phase 6 core (fixtures/stages/schedule conflicts/rules/standings) and Phase 7 core backend (scorer lease/fencing, idempotent commands, compensating undo/corrections, committed revisioned SSE). Verified locally — see [AUDIT](AUDIT.md), [API v1 contract](openapi-v1.yaml), [Phase 2/3](openapi-v1-phase2.yaml), [Phase 4/5](openapi-v1-phase45.yaml), [Phase 6](openapi-v1-phase6.yaml), [Phase 7](openapi-v1-phase7.yaml), [PROGRESS](../PROGRESS.md). Phases 8–11 and remaining UI/offline work stay target.

Baseline: supplied V1 design, master `9c1738e` plus uncommitted changes. Preserve its numbered sections and historical details in `SYSTEM_DESIGN_V1.md`. This document supersedes conflicting target decisions. Audit actual code before implementation; do not overwrite working changes. Companion documents: [Onboarding](ONBOARDING.md), [WhatsApp](WHATSAPP.md), [Data and API](DATA_API.md), [Plan](../PLAN.md).

## 1. Product overview
One cricket platform for players, captains, organisers, scorers, officials, broadcasters and spectators. Preserve Home, Cricket, Watch, Community and Store tabs. Public scorecards, profiles and tournament pages work without login; mutations require verified accounts. One account can hold many contextual roles. No friend requests: follow/unfollow only. Preserve existing match history, packages, MVP, badges and replay features.

## 2. Architecture
```mermaid
flowchart TD
  F[Flutter app] --> A[Express API v1]
  W[Public responsive web] --> A
  R[React admin] --> A
  A --> P[(PostgreSQL)]
  P --> O[Transactional outbox and workers]
  O --> M[WhatsApp provider manager]
  M --> B[Baileys development]
  M --> C[Meta Cloud API production]
  O --> N[Push and in-app notifications]
  O --> S[SSE committed projections]
  S --> F
  S --> G[OBS or browser graphics]
  A <-->|Scoped WSS| L[Local replay bridge]
  L --> V[OBS / vMix / HTTP playout]
```
Modular monolith first; Node 22, Express 4, JavaScript, React/Vite, Flutter, Supabase PostgreSQL, Cloudflare and existing Render deployment. Separate media plane from control plane. No mandatory Redis or paid service. Server is authoritative; local optimistic scoring is explicitly provisional. PostgreSQL jobs and outbox survive restart. Use object storage for media and package assets, signed uploads and quotas.

## 3. Repository map
Keep `backend/`, `admin/`, `sports/`, `bridge/`, `cloudflare/`, `docs/`. Gradually split `backend/src/routes.js` into modules auth, users, teams, tournaments, fixtures, matches, scoring, stats, broadcast, replay, officials, whatsapp, notifications, community, store and admin. Each module has routes, validation, service, repository, policy and tests. Preserve `score.js`, `overlaystats.js`, `mvp.js`, `badges.js`, `discovery.js`, `packages.js`, `whatsapp.js` and replay engine through adapters until migration is complete. Flutter feature folders share API client, secure session store, SQLite cache/outbox, design tokens and navigation. Do not replace working state management without reason.

## 4. Runtime and request topology
HTTPS via existing domain `ticker.acticossportsandevents.com`; `/admin` admin, `/api/v1` API, `/t/:id`, `/p/:handle`, `/invite/:token`, `/m/:id` public pages, `/output/match/:token` stable graphics output. Explicit routes before catch-all legacy slugs. Boot validates config, checks migrations, starts HTTP, workers and realtime; readiness reflects database, provider health separate. Do not block public viewing on WhatsApp outage. Bound payloads per endpoint; stream uploads. Separate liveness and readiness. Existing clients use compatibility adapters until upgraded; unsafe shared-key writes must be retired before public launch.

## 5. Data model
See DATA_API.md for relational entities, constraints, migration and API contracts. Permanent player identity separate from account and team membership; historical match roster snapshots remain immutable. Tournament FK, fixture FK, owner and membership FKs replace name joins. Never infer ownership from names. Preserve unresolved legacy records read-only pending review.

## 6. Scoring domain
Match states: draft → scheduled → toss → live → innings break → live → provisional result → final; alternatives postponed, abandoned, cancelled. Support configurable limited-overs and existing supported formats; explicitly gate unsupported rules. Store rules version, legal ball count, batting/bowling roster, toss, innings, delivery events, extras, dismissals, substitutions, retirements, penalties and result revisions. Wides/no-balls, byes/leg-byes, strike rotation, run-outs, free hits, bowler limits and innings termination must be tested against applicable rules. Overs display uses quotient/remainder, never decimal arithmetic. Tie, super over, walkover and no-result handled explicitly; DLS only with validated method, otherwise authorised manual revised target with audit. Server reducer canonical; Flutter reducer predicts with shared golden fixtures. Undo/correction appends compensating events, never silently deletes history.

## 7. Core flows
### Teams and players
Create team with name, city, logo, visibility; creator becomes owner. Invite captain/manager/player using scoped expiring link. Existing player selects identity or creates guest profile with minimum data; consent-aware claim requires verification and review when conflicting. Membership states invited/requested/active/left/removed. Captain selects squad from active members; transfer ownership requires acceptance. No permanent single-team restriction. Merge duplicates only with audited approval and preserve aliases/statistics.
### Tournament creation and sharing
Wizard: identity/banner → venue/dates/timezone → format and rules → team capacity/eligibility/squad limits → registration window/fee policy → officials and broadcast defaults → review/publish. Autosave drafts, validate each step, allow preview. Separate lifecycle draft/published/in_progress/completed/cancelled from registration closed/open/paused. Public share URL includes stable ID; slug cosmetic. Native WhatsApp share works independently of messaging provider. Android App Links with verified assetlinks and responsive web fallback; preserve pending route across OTP and onboarding. Public page shows dates, rules, slots, organiser contact only if consented, teams and fixtures. Captain signs in, selects authorised team or creates one, selects roster, submits registration, receives status. Organiser reviews, approves, rejects, waitlists or requests changes. Transactional capacity check, unique active registration per team/tournament, roster eligibility and duplicate-player policy. Optional manual fee status with private evidence; no automatic payments assumed. Withdrawal, promotion from waitlist and roster lock audited. Close registration before seeding unless explicit exception.
### Fixtures and tournament operations
Stages support round robin, double round robin, groups + playoffs, knockout, best-of and manual fixtures. Preview before publish; seed approved teams, handle odd-team byes, dependencies, home/away where relevant, venue and team scheduling conflicts. Published schedule revisions notify affected users. Do not regenerate completed matches. Each fixture creates or links one match; advancement depends on final results. Rules snapshot defines points, tie-break order, NRR, qualification and abandonment. NRR uses eligible aggregate runs and overs, all-out allocation and revised-target rules as applicable; exclude no-results according to rules. Recompute standings, MVP and advancement after correction; freeze conflicting downstream fixtures for organiser review. Provide export and archive.
### Match creation and scoring
Standalone or fixture-linked match; select teams, playing XI, format, venue, officials, toss, batting order, overlay package. Scorer accepts assignment and obtains exclusive server lease with fencing epoch. Command includes UUID, expected revision and epoch; server checks policy, rules and idempotency, commits event + projection + outbox atomically. Client shows pending sync; SQLite queue persists across restart. Offline scoring permitted for already authorised match; no guarantee lease remains valid offline. On reconnect replay in order, stop on conflict, show review UI; never overwrite another scorer. Handover flushes pending commands and increments epoch. Finalisation requires no pending commands, authorised approval and result validation.

## 8. Realtime
SSE scoped to match/public projection or authenticated user/admin. Event ID, aggregate revision, event type, schema version, committed timestamp. Snapshot then resume with Last-Event-ID; gap triggers fresh snapshot. Heartbeats, reconnect jitter, bounded buffers and connection quotas. Deduplicate outbox/Supabase signals; do not publish precommit state. Multi-instance fanout uses durable event cursor, not in-memory only. Public projection excludes phone, credentials and private roster fields. Target p95 committed score to overlay under 1 second on healthy warm infrastructure; measure, do not promise free-tier SLA.

## 9. API
See DATA_API.md. OpenAPI 3.1 contract, cursor pagination, structured errors, idempotency for writes, request IDs. Public endpoints separate from scoped mutations. Retire `/api/state` full dump and bootstrap catalog/match pushes; incremental screen-specific reads and commands instead.

## 10. Auth and security
WhatsApp OTP first, one account per verified E.164 number, optional email. See ONBOARDING and WHATSAPP. Individual admin accounts with MFA/step-up; resource policies for team, tournament, match and broadcast. Remove baked sync key, default admin key and local-only OBS login. JWT short-lived access + rotating hashed refresh sessions, secure storage, web HttpOnly cookies and CSRF. Rate limits, audit, secret rotation, restricted DB grants/RLS, TLS, input validation, upload isolation, privacy and deletion workflow. Device credentials scoped to one match and capability; read-only overlay tokens separate from control tokens. Never log OTP, tokens or full phone numbers.

## 11. Flutter application
See ONBOARDING for startup and route guards. Home: live/followed matches, upcoming fixtures, resume scoring, contextual shortcuts. Cricket: matches, teams, tournaments, player search and creation. Watch: live streams, scorecards, highlights. Community: feed, following, discovery, notifications. Store: catalog, orders, entitlements; demo checkout explicitly labelled until real payments approved. Profile: stats, memberships, privacy, devices, support and deletion. Organiser workspace and scorer/broadcast tools accessible contextually, not separate global login. Each screen handles loading, empty, error, offline, permission denied and retry. Minimal light/dark design, accessible contrast, reduced motion, smooth transitions, no excessive shadows. Cache public data and user-specific data separately; clear private cache on logout.

## 12. Admin panel
Existing React admin remains platform operations, not required for ordinary tournament creation. Sections: overview, users/claims, teams, tournaments, matches/scoring audit, officials, WhatsApp, notifications, overlays/package editor, replay/devices, streaming health, community moderation, discovery analytics, MVP/badges, store/orders/entitlements, settings and audit. Scope permissions by function; mask PII; step-up for provider, credential and destructive operations. Real metrics and pagination, no dummy production data. Organisers manage their own resources via Flutter/public web workspace.

## 13. Graphics packages
Preserve existing ZIP HTML/CSS/JS import and package runtime. Manifest, versioned theme document, assets, component/layer trees, keyframe tracks, sample data, preview and renderer. Editor supports shapes, radius per corner, paths, layers, bindings, keyframes, easing, timeline, preview and export. Validate manifest/schema, zip traversal, decompression limits, asset MIME, licenses and resource quotas. Isolate untrusted HTML/JS on separate origin/sandbox, no admin cookies, restricted network/CSP and validated postMessage. Immutable published versions; draft preview, publish, rollback. Tournament default theme and match override. Stable per-match browser source resolves assigned theme and graphic state; transparent 1920x1080 reference canvas scales to output. Graphics include scorebar, compact score, opening, XI, batting/bowling summaries, player intro, milestones, four/six/wicket, replay IN/OUT, result and sponsor. Server events trigger once by revision; reconnect restores state without replaying old animations. Read-only output token revocable; never expose controls.

## 14. Replay and bridge
Preserve `backend/src/replay/`, `bridge/` and existing REPLAY_ENGINE.md. One active replay session per match; idle → prepare → ready → transition in → play → transition out → restore → idle; failed/cancelled paths always restore live. Commands and acknowledgements carry session ID, sequence, deadline; duplicate-safe. Bridge pairs using short-lived one-time code approved by match broadcaster, outbound WSS, scoped renewable device token; revoke and heartbeat. OBS/vMix/HTTP/manual/simulator drivers report capabilities. Replay clips recorded locally; scorer requests replay only if ready, operator can approve/abort. Theme supplies matching transitions and replay graphic. A single browser-source URL renders graphics; it cannot capture or switch external video by itself. Local bridge or operator integration required for automated footage; graphics-only mode clearly labelled. No auto replay for uncommitted delivery; highlight events deduplicated, timeout restores live.

## 15. Streaming
Keep optional MediaMTX local/VPS, STREAMING=0 on Render. Phone WHIP or OBS RTMP ingest, HLS/WebRTC playback where configured. Per-stream ingest credentials, playback access, bandwidth limits, health and moderation. Do not promise hosted video or arbitrary streaming-app integration without supported browser source/driver. Watch tab supports configured external stream URLs with validation and offline status.

## 16. Social discovery
Preserve follow-only graph, existing weighted Jaccard signals and reason labels. Server persists posts, comments, likes, follows, blocks, mutes, favourites, groups, notifications. Filter self, blocked, muted, already-followed, dismissed and non-discoverable accounts; city only opt-in. Candidate generation bounded, recency and shared cricket activity ranking, cursor pagination, cache invalidation on privacy change. No exposure of private phone or precise location. Reporting, moderation, spam controls and user deletion. Preserve existing analytics and version weights.

## 17. Tournaments, MVP and badges
Use §7 workflow and relational fixtures. Server calculates standings and career stats from committed/final events. Preserve existing configurable MVP weights and badge rules; version rules at competition/match start, record calculation revision, award idempotently. Correction recalculates affected stats/awards and audits revocations. Leaderboards by season/tournament/format, clear provisional labels.

## 18. Officials and WhatsApp
Officials directory and scoped assignments: scorer, umpire, referee, commentator, stream operator. Invitation/accept/decline, conflict check, revocation and replacement. Do not grant rights merely by entering phone. Central WhatsApp module supports Baileys development and official Cloud API production; admin connection, routing, templates, queue, delivery and audit. See WHATSAPP.md. In-app notification inbox and optional FCM; consent-aware reminders. Manual share independent of provider.

## 19. Infrastructure
Existing Render/Supabase/Cloudflare for development; free tier may sleep, interrupt sockets and delay OTP/jobs. Do not rely on keepalive as SLA. Separate dev/staging/prod credentials and databases, backups with restore drill, migration ledger and single migration runner, CI builds and tests. Reliable production worker/host required before public OTP launch; discuss cost first. No secrets in APK or git. Use feature flags, backward-compatible API, canary and rollback; schema rollback via compatible forward fix, not destructive reversal.

## 20. Configuration
Server secrets: DATABASE_URL, JWT signing keys, OTP_HMAC_KEY, CREDENTIAL_ENCRYPTION_KEY, allowed origins, APP_ENV, provider policy, push credentials. Admin-managed encrypted Meta credentials and Baileys state; master keys outside DB. Public Flutter defines only API_BASE/PUBLIC_BASE and non-secret flags. Bridge uses pairing credentials and local driver config. Validate startup and redact logs. Keep `.env.example` placeholders only.

## 21. Non-functional and tests
Measure OTP submission/delivery/verification separately, queue age, scoring commit latency, SSE lag, errors, database saturation, replay timeouts. Structured logs with request IDs, no secrets. Test auth abuse, provider contracts, ownership matrix, tournament capacity races, fixtures, scoring parity, offline restart/conflicts, replay failure, package sandbox, deep links, accessibility, backup restore and migration. Load test realistic concurrent matches and viewers; set release capacity from measurements. Known V1 issues: broad grants, snapshot overwrite, global sync, local social, incomplete device pairing and legacy name joins; all launch blockers where relevant.

## 22. Glossary
Account = authenticated identity; player = cricket identity; membership = contextual team relationship; fixture = scheduled competition slot; match = scored contest; projection = derived read model; outbox = durable committed event; bridge = local video controller.

## 23. Decisions
Confirmed: WhatsApp OTP, Baileys dev, official Cloud API compatible, existing admin, full onboarding, full tournament sharing/registration, JS stack, follow-only, single graphics URL. Proposed defaults: server-authoritative scoring, one active scorer, PostgreSQL queue, manual fee verification, local video, optional push, public web registration. Owner approval required for paid infrastructure, payments, destructive migration, unsupported cricket rules, legal/privacy retention and production provider credentials.

## 24. Roadmap
See PLAN.md for dependencies, deliverables, acceptance gates and rollout.

## 25. Change log
2026-12-15: V2 target consolidated from supplied V1 and user requirements. No repository code or production database inspected or modified; original V1 retained separately. All new schemas/routes are proposed until audited.

2026-12-15 (Phase 0): Repository audited — see `docs/AUDIT.md`. Baseline tests: backend 18 pass, bridge 3 pass, Flutter 102 pass, admin build OK. Toolchain Node 24.11.1, Flutter 3.47.5.

2026-12-15 (ninth pass, Phase 11 partial): Added CI workflow (`.github/workflows/v2-ci.yml`), backup/restore runbook (`docs/BACKUP_RESTORE.md`), load-smoke script (`backend/scripts/load-smoke.mjs`) and release checklist (`docs/RELEASE_CHECKLIST.md`). No production rehearsal, live provider test or owner sign-off performed yet.

2026-12-15 (eighth pass): Phase 10 core backend — migration `018_community_store_watch.sql`; server posts/comments/like toggle/reports, author-only deletes, admin moderation (resolve/dismiss/hide content); demo orders with server-computed totals + order items and explicit demo labelling, admin-granted entitlements, `/me/orders` + `/me/entitlements`; admin configured streams (http/https validation, write-only ingest keys) and public live-streams projection. 2 new tests (backend 84 pass); real PostgreSQL 18 smoke (18 migrations) passed.

2026-12-15 (seventh pass): Phase 9 core backend — migration `017_broadcast_outputs_themes.sql`; read-only revocable stable output tokens (`/output/match/<token>`) resolving assigned theme per load; theme assignment (published package validation) + append-only history + rollback; one-time 6-digit pairing codes (10 min), match-scoped device JWTs + rotating refresh tokens, device list/revoke and broadcast audit; replay bridge WS accepts paired device tokens. 2 new tests (backend 82 pass); real PostgreSQL 18 smoke (17 migrations, 78 tables) passed.

2026-12-15 (sixth pass): Phase 8 core backend — migration `016_stats_officials_notifications.sql`; officials assignment lifecycle (role conflicts, replacement, accept/decline/revoke, phone-linked user, public no-phone projection); in-app notifications + preferences; transactional outbox with dedupe, `FOR UPDATE SKIP LOCKED` claims, lease recovery, retries and preference-aware delivery; revision-aware match stats snapshots recomputed after undo/correction and player career aggregation; match.completed outbox event. 5 new tests (backend 80 pass); real PostgreSQL 18 smoke (16 migrations, 75 tables) passed.

2026-12-15 (fifth pass): Phase 7 core backend — migration `015_scoring_commands.sql`; scorer lease with fencing epoch; `POST /matches/:id/commands` (DELIVERY/UNDO/CORRECTION, command idempotency before revision checks, revision CAS, atomic transaction + row locks, compensating void flags, latest-only replacement, innings break/completion, undo of empty second innings, match completion/undo restore); committed scorecard; revisioned SSE with event ids, schemaVersion, committedAt and Last-Event-ID replay/snapshot. 4 new tests (backend 75 pass); real PostgreSQL 18 smoke (15 migrations, 73 tables, concurrent command race 201/409) passed.

2026-12-15 (fourth pass): Flutter `PublicTournamentScreen` now has Info / Fixtures / Standings tabs and full in-app registration (team selection, create team, add players, submit, error states) via new `V1Api` methods for teams/players/registration/fixtures/standings. 3 new widget tests (Flutter 115 pass).

2026-12-15 (third pass): Phase 6 core — migration `014_fixtures_standings.sql` (`tournament_stages`, `fixtures`, `tournament_rules`, `standings_snapshots`); pure generators (`generateRoundRobin`, `generateKnockout`) with byes/placeholders; preview/publish endpoints with schedule conflict detection (team/venue, 409 `SCHEDULE_CONFLICT`); fixture patch; idempotent fixture→match linking (7-digit match id); manual result/abandon/cancel; versioned rules; standings with points/NRR/no-result/abandonment + configurable tie-break + persisted snapshot. 6 new tests (backend 71 pass); real PostgreSQL 18 smoke (14 migrations, 70 tables) passed.

2026-12-15 (second pass): Admin React provider console shipped (`admin/src/WhatsAppV2.jsx` — individual admin login/TOTP step-up, accounts/QR/routing/OTP policy/templates/mappings/queue/audit; legacy desk kept collapsible). Migration `013_teams_tournaments.sql` + `backend/src/v1/teamRoutes.js`: team memberships (owner/captain/manager/player), single-use hashed invitations with expiry/revocation, accept/revoke/member role/remove, add player endpoint; tournament draft→publish→registration open/close, registrations with roster validation, organiser approve/reject/waitlist/fee/note, transactional capacity with row lock (concurrent approval test 200/409), withdraw frees slot; public responsive web registration page at `/t/:id` with WhatsApp OTP + onboarding + team/player creation. 3 new HTTP suites (backend 65 tests pass); real PostgreSQL 18 smoke (13 migrations, 66 tables, concurrent capacity race) passed; admin build OK.

2026-12-15 (Phase 2 backend): OTP auth + WhatsApp provider layer + admin MFA shipped. Migration `012_whatsapp_auth.sql` (OTP challenges, app_settings, admin_users/sessions, whatsapp_accounts/routing_rules/template_mappings/jobs/message_attempts/delivery_events/consents). AES-256-GCM credential/payload encryption; provider adapters (Baileys dev, Meta Cloud production, mock dev-only) with manager routing, production policy blocks mock/Baileys; durable PostgreSQL queue with SKIP LOCKED claims, leases, encrypted payloads cleared after send, no OTP retry; OTP send/resend/verify + onboarding; individual admin accounts with TOTP MFA, step-up and revocable sessions; admin WhatsApp APIs + signed Meta webhook with receipt dedupe. 18 new tests (62 backend total) and real PostgreSQL smoke passed. Admin React UI for the new APIs still pending.

2026-12-15 (Phase 3 core): Flutter onboarding — Welcome/Phone/OTP/Profile/Cricket setup/Finish, guest browse, AuthGate guards, secure session storage (`flutter_secure_storage` + test fallback), v1 API client, validated pending deep links + Android App Links intent filter + `/.well-known/assetlinks.json` route, public tournament screen. 10 new Flutter tests (112 total). Existing-player claims, personalise/settings screens pending.

2026-12-15 (Phase 1): Foundation implemented. `schema_migrations` ledger + advisory-lock/checksum runner; migration `011_v2_foundation.sql` (identity/onboarding cols, `auth_sessions`, `idempotency_records`, `audit_logs`, `notification_outbox`, `job_leases`, ownership columns); `/api/v1` mounted with request IDs, structured error envelope, 15-min access JWT + rotating refresh sessions (reuse detection revokes family), resource policies for teams/tournaments/matches, allowlisted public projections, idempotency keys and audit logging; optional `ALLOWED_ORIGINS`; `STRICT_CONFIG=1` boot guard. OpenAPI subset at `docs/openapi-v1.yaml`. Verified with 26 new unit/HTTP tests (44 backend total) and a real local PostgreSQL 18 run of all 11 migrations + PG store smoke. Legacy `/api`, Flutter, admin and bridge untouched. Phase 2 next.

2026-12-15 (owner decision): Flutter offline SQLite outbox / offline scoring is descoped at the owner's request; the app remains online-only and the v1 scoring migration is online-only.
