# ActiScore — System Design

> **Living document.** It describes the system as built in this repository and the
> target direction. Edit it freely, then hand it back (or tell the agent which
> section changed) and the code will be updated to match.

| Field | Value |
|---|---|
| Product | ActiScore (cricket scoring + broadcast graphics + community) |
| Document version | 1.0 |
| Last reviewed | 2026-12-15 |
| Code baseline | `master` @ `9c1738e` plus uncommitted working-tree changes (see §21.3) |
| Status | As-built reference + editable design |
| Owner | _you_ |
| Related docs | `PROJECT_BRIEF.md` (older brief, partially superseded), `docs/REPLAY_ENGINE.md` (replay/bridge detail), `PLAN.md` (archived self-host plan), `backend/deploy/DEPLOY.md` (VPS path) |

---

## How to edit this document

1. **Keep the headings.** Agents navigate by section number and title
   (e.g. “§14 Realtime”). Renaming a heading is fine if you also update the
   table of contents.
2. **Editable blocks** look like this:

   ```text
   [DECISION: short-name]
   Current:  ...
   Target:   ...
   Notes:    ...
   ```

   Change `Target` / `Notes` to what you want. Leave `Current` alone unless the
   system itself has changed.
3. **Tables** marked with a `Your call` column are decision tables. Put
   `A`, `B`, or a short sentence in that column.
4. Use `TODO:` or `TBD:` anywhere you want the next agent to stop and ask.
5. Anything in `§25 Change log & notes` is yours. Add dated notes there before
   sending the doc back.
6. If you only want part of this implemented, reference the section numbers:
   e.g. “Implement §15.2 (device pairing) and §23 decisions 1, 5”.

### Table of contents

1. [Product overview](#1-product-overview)
2. [Architecture at a glance](#2-architecture-at-a-glance)
3. [Repository map](#3-repository-map)
4. [Runtime & request topology](#4-runtime--request-topology)
5. [Data model](#5-data-model)
6. [Scoring domain model](#6-scoring-domain-model)
7. [Core data flows](#7-core-data-flows)
8. [Realtime / eventing design](#8-realtime--eventing-design)
9. [API surface](#9-api-surface)
10. [Auth, roles & security](#10-auth-roles--security)
11. [Flutter app architecture](#11-flutter-app-architecture)
12. [Admin panel](#12-admin-panel)
13. [Overlay & graphics-package system](#13-overlay--graphics-package-system)
14. [Video replay engine & local bridge](#14-video-replay-engine--local-bridge)
15. [Live video streaming](#15-live-video-streaming)
16. [Social discovery](#16-social-discovery)
17. [Tournaments, MVP & badges](#17-tournaments-mvp--badges)
18. [Officials & WhatsApp notifications](#18-officials--whatsapp-notifications)
19. [Infrastructure & deployment](#19-infrastructure--deployment)
20. [Configuration reference](#20-configuration-reference)
21. [Non-functional behavior, testing, known issues](#21-non-functional-behavior-testing-known-issues)
22. [Glossary](#22-glossary)
23. [Open decisions (your call)](#23-open-decisions-your-call)
24. [Target roadmap (editable)](#24-target-roadmap-editable)
25. [Change log & notes](#25-change-log--notes)

---

## 1. Product overview

ActiScore lets a scorer run a cricket match ball-by-ball from an Android phone while
the live score is pushed to OBS browser-source graphics, an admin web panel, and
(optionally) a local video-replay system and live stream.

### 1.1 Product surfaces

| Surface | Location | Who uses it | What it does |
|---|---|---|---|
| Flutter Android app | `sports/` | Scorer, OBS operator, player/community user | Login, teams/players, match setup, ball-by-ball scoring, scorecards, stats, tournaments, social discovery, freeze-frame broadcast controls, replay controls, watch/store |
| Admin panel (React + Vite) | `admin/` → served at `/admin` | Admin / broadcaster | Overview, posts, tickers, overlay ZIP import, manual server-side scoring, officials, WhatsApp, discovery analytics, badges/MVP, matches, users, orders |
| Built-in OBS overlay | `backend/public/overlay/` | OBS Browser Source | Transparent scorebar + ticker + team intro; legacy renderer for built-in look |
| Imported graphics packages | DB tables + `/package-files/...` | OBS via controller page | ZIP-imported HTML/CSS/JS graphics (including Cricket Motion Studio exports), driven by the same SSE feed |
| Local replay bridge | `bridge/` | Broadcast PC (OBS / vMix / HTTP playout) | Connects outbound to backend, drives replay hardware/software, reports playback end |
| Cloudflare keepalive Worker | `cloudflare/keepalive/` | Infrastructure | Pings Render origin every 5 min so the free instance does not sleep |
| MediaMTX streaming | `backend/src/streaming.js`, `backend/bin/`, `sports/server/` | Optional, local/VPS only | RTMP ingest, HLS/WebRTC playback, WHIP phone ingest |

### 1.2 Goals (current + target)

- Scoring must feel instant on the phone even on a weak network.
- Overlay scorebar must update in well under 1 s after a click (optimistic SSE fast path).
- The phone is the source of truth while scoring; the server derives everything from
  the ball log.
- Free-tier hosted operation (Render free + Supabase free) with an always-on keepalive.
- Single scorer per match today; multi-user/team ownership is a target (§23).

### 1.3 Non-goals for now

- Offline scoring (no local DB; if the network is down, writes fail visibly).
- Hosted live video (Render cannot expose RTMP/HLS ports; `STREAMING=0`).
- Payments / Play Billing (store checkout is a demo).

---

## 2. Architecture at a glance

```text
                          ┌──────────────────────────────────────────────┐
                          │              Flutter Android app             │
                          │  sports/  (scorer + OBS operator + viewer)   │
                          │  ScoringEngine (pure) → MatchController      │
                          │  MatchApi.push() = full match snapshot       │
                          └───────────────┬──────────────────────────────┘
                                          │ HTTPS/JSON  (+ x-sync-key / JWT)
                                          ▼
  ┌──────────────────┐        ┌────────────────────────────────────────────┐
  │ Admin panel      │ HTTPS  │  Node 22 + Express API   backend/          │
  │ admin/ (React)   ├───────▶│  Render web service: actiscore             │
  │ served at /admin │        │  (rootDir backend, free plan)              │
  └──────────────────┘        │                                            │
                              │  /api/*        routes + modules            │
  ┌──────────────────┐  SSE   │  /overlay/*    built-in OBS overlay        │
  │ OBS Browser      │◀───────┤  /package-files, /output/*  imported pkgs  │
  │ Source overlay   │        │  /admin/*      React build                 │
  │ (& controller)   │        │  WS /api/replay/bridge  ◀── replay bridge  │
  └──────────────────┘        └───────┬────────────────────┬───────────────┘
                                      │ pg (pool, max 5)    │ Supabase JS
                                      ▼                     ▼ (Realtime + storage)
                              ┌──────────────────┐   ┌──────────────────────┐
                              │ Supabase Postgres│   │ Supabase Realtime    │
                              │ ap-southeast-2   │   │ postgres_changes     │
                              │ (transaction     │   │ matches, ball_events │
                              │  pooler :6543)   │   └──────────┬───────────┘
                              └──────────────────┘              │ bridge → SSE
                                                                ▼
  ┌──────────────────────────────┐        outbound WSS   ┌──────────────────────┐
  │ Cloudflare DNS + proxy       │◀──── keepalive cron ──┤ Local replay bridge  │
  │ ticker.acticossportsandevents│      (Worker */5)     │ bridge/ on venue PC  │
  │ .com → Render origin         │                       │ OBS / vMix / HTTP /  │
  └──────────────────────────────┘                       │ manual / simulator   │
                                                         └──────────────────────┘

  Optional video plane (not on Render; local/VPS only):
  Phone (WHIP) or OBS (RTMP) ──▶ MediaMTX ──▶ HLS/WebRTC ──▶ Flutter watch player
```

### 2.1 Component responsibilities

| Component | Owns | Does not own |
|---|---|---|
| Flutter `ScoringEngine` | All cricket rules, replay from ball events | Persistence, network |
| Flutter `CricketRepository` | In-memory snapshot of `/api/state`; optimistic writes + catalog push | Local SQLite (removed) |
| Flutter `MatchController` | Current match state, strike/bowler rotation, sync scheduling | Broadcast/replay state |
| Backend `routes.js` | Match snapshots, live views, SSE fan-out, manual scoring, admin, officials, WhatsApp routes, replay routes | Replay hardware control, discovery logic |
| Backend modules | Packages, discovery, tournaments, badges/MVP, overlay stats, match notes, WhatsApp, replay engine, bridge socket | UI |
| Supabase Realtime bridge | Re-emits DB changes made outside the API (admin, SQL editor) to SSE | The primary write path |
| Local bridge | Talks to OBS/vMix/HTTP playout, executes replay commands | Session state, timeouts, idempotency (backend does) |
| Overlay / controller | Renders scorebar, ticker, graphics; relays exact replay cut points | Score calculation |

---

## 3. Repository map

```text
cricket_app/
├── backend/                     Node 22 + Express 4 API, overlay, admin host
│   ├── src/
│   │   ├── index.js             Express bootstrap, static files, package runtime, URL redirects
│   │   ├── routes.js            Main API router (≈2.4k lines), liveView, snapshotView, SSE, Realtime
│   │   ├── db.js                pg Pool, base schema DDL, runs migrations on boot
│   │   ├── auth.js              JWT user auth, admin key, device-token helpers (uncommitted)
│   │   ├── score.js             computeInnings (server-side innings totals)
│   │   ├── overlaystats.js      batters / bowler / this-over / partnership for the overlay
│   │   ├── mvp.js               MVP points + match/tournament aggregation
│   │   ├── mvp_config.js        Loads tunable weights from mvp_config table
│   │   ├── badges.js            Badge rules, awards, admin API (badgeApi)
│   │   ├── discovery.js         1.8k-line social router (discoveryApi)
│   │   ├── discovery/
│   │   │   ├── scorer.js        Pure candidate scoring (weighted Jaccard, reasons)
│   │   │   └── scoring_weights.js  Default weights + env override
│   │   ├── tournaments.js       Tournaments router (tournamentApi)
│   │   ├── packages.js          ZIP overlay importer, package serving API (packageApi)
│   │   ├── whatsapp.js          Baileys socket, queue, templates, status
│   │   ├── match_notes.js       Deterministic match notes + optional AI enrichment
│   │   ├── streaming.js         Spawns MediaMTX child process (STREAMING env)
│   │   ├── replay/
│   │   │   ├── engine.js        Replay state machine, sessions, timeouts, auto-highlight
│   │   │   └── bridgeServer.js  WebSocket endpoint /api/replay/bridge
│   │   ├── seed.js              Idempotent demo seed (runs before server start)
│   │   └── env.js               Minimal .env loader
│   ├── migrations/              001…010 idempotent SQL migrations (run every boot)
│   ├── public/
│   │   ├── overlay/             index.html, overlay.js/.css, controller.html/.js, setup.html
│   │   ├── package-runtime.js   Injected runtime that bridges package graphics to data
│   │   └── share.html           Share-link landing page (/invite, /p, /t)
│   ├── deploy/                  VPS path: Caddyfile, systemd units, install.sh, mediamtx.yml, DEPLOY.md
│   ├── bin/                     mediamtx(.exe) + config for local streaming
│   ├── test/                    node:test unit tests
│   └── render.yaml → ../render.yaml
├── admin/                       React + Vite admin panel (built to admin/dist, served at /admin)
│   └── src/                     App.jsx, Scoring.jsx, Overlays.jsx, Officials.jsx, WhatsApp.jsx,
│                                Badges.jsx, DiscoveryAnalytics.jsx, api.js, styles.css, icons.jsx
├── sports/                      Flutter Android app (package com.actiscore.acticos)
│   ├── lib/
│   │   ├── main.dart            Bootstrap: repository.refresh() → offline retry screen
│   │   ├── app.dart             MaterialApp, theme, AuthGate
│   │   ├── data/                models, repository, api, api_client, match_api, discovery_api,
│   │   │                        tournament_api, tournament_stats, cricket_career, mvp_api,
│   │   │                        badge_api, replay_api, match_notes_api, live_settings,
│   │   │                        social_store, match_ids
│   │   ├── domain/              scoring_engine, live_score, highlights
│   │   ├── state/               app_state (session/prefs), match_controller, whip_publisher
│   │   └── ui/                  ~55 screens/widgets (see §11.5)
│   ├── test/                    Flutter unit/widget tests
│   └── server/                  MediaMTX docker-compose + notes for LAN streaming
├── bridge/                      Local replay bridge (Node, outbound WebSocket)
│   ├── src/                     index.js, config.js, backendLink.js, util.js
│   │   └── drivers/             base, auto index, obs, vmix, http, manual, simulator
│   └── test/                    fake OBS / fake vMix tests
├── cloudflare/keepalive/        Worker: cron */5 → GET actiscore.onrender.com/api/ping
├── docs/                        SYSTEM_DESIGN.md (this), REPLAY_ENGINE.md, MVP docx, images
├── render.yaml                  Render blueprint (service actiscore, rootDir backend)
├── PROJECT_BRIEF.md             Older brief (pre-dates auth, discovery, replay, etc.)
├── PLAN.md                      Archived self-host/tunnel plan
└── .github/                     GitHub config
```

---

## 4. Runtime & request topology

### 4.1 Backend process lifecycle (`backend/src/index.js`)

1. Load env (`env.js`).
2. Middleware: `trust proxy 1`, CORS (`*`), compression **disabled for `/stream` and `text/event-stream`**, JSON body limit **40 MB** (ZIP imports arrive as base64 data URLs).
3. Mount `/api` router.
4. Static: `/admin` → `admin/dist`; `/overlay` → `backend/public/overlay` with `Cache-Control: no-store`.
5. Dynamic routes (outside `/api`):
   - `GET /package-runtime.js`
   - `GET /package-files/:slug/*` → serves package files from DB, injects runtime `<script>` into HTML
   - `GET /output/package/:slug/:graphic` and `/output/package/:slug` → 302 to package file with query (`match`, `graphic`, `output`, playback options)
   - `GET /output/:mode/:matchId` (`obs` | `live`) → 302 `/overlay/?match=<id>&output=<mode>`
   - `GET /invite/:id`, `/p/:handle`, `/t/:id` → `public/share.html`
   - `GET /:slug/:matchId` → short OBS link: `builtin`/`live` → `/overlay/?match=<id>`; published package → `/overlay/controller.html?slug=<slug>&match=<id>`
   - `GET /` → service JSON
6. `npm start` = `node src/seed.js && node src/index.js`.
7. Startup: `initDb()` (base DDL + migrations 001–010 in order) → `replayEngine.init()` → `createServer(app)` → `startReplayBridge(server)` → `server.listen(PORT)` → `startRealtime()` (Supabase channel) → `startStreaming()` (MediaMTX if `STREAMING != 0`) → `startWhatsApp()`.
8. Global error handler returns `500 { error: 'internal error' }`; async route handlers are wrapped by `h()` to forward rejections.

**Port note:** `index.js` defaults `PORT` to `4000`, `backend/.env` sets `5000`, and `admin/vite.config.js` proxies `/api` to `http://localhost:4000`. The admin dev proxy only works if the backend runs on 4000 (or the proxy target is changed).

### 4.2 Inbound ports & protocols

| Port / path | Service | Exposed publicly? |
|---|---|---|
| 443 (`/api`, `/admin`, `/overlay`, `/output`, `/package-files`) | Express via Cloudflare → Render | Yes |
| 443 (`wss://…/api/replay/bridge`) | Same HTTP server, WebSocket upgrade | Yes (token auth) |
| 80/443 `/live/*` on VPS path | MediaMTX HLS/WebRTC via Caddy | Only on VPS deploy |
| 1935/tcp | MediaMTX RTMP ingest | Local/VPS only |
| 8888, 8889, 8890, 9997 | MediaMTX HLS, WebRTC, SRT, control API | Local/VPS only |
| Render origin `actiscore.onrender.com` | Render | Yes (keepalive targets it directly) |

### 4.3 URL map (hosted defaults)

| What | URL |
|---|---|
| API base | `https://ticker.acticossportsandevents.com/api` |
| Health / wake | `/api/health`, `/api/ping` |
| Admin | `https://ticker.acticossportsandevents.com/admin/` |
| Overlay setup page | `/overlay/setup.html` |
| Built-in overlay (auto-follow latest live) | `/overlay/` |
| Built-in overlay pinned to a match | `/overlay/?match=<id>` |
| Imported package controller | `/overlay/controller.html?slug=<pkg-slug>&match=<id>` |
| Short OBS link | `/<slug-or-builtin>/<matchId>` |
| Share links | `/invite/<x>`, `/p/<handle>`, `/t/<id>` |

---

## 5. Data model

### 5.1 Conventions

- **IDs:** `TEXT` with prefixes (`u_` user, `t_` team, `pl_` player, `p_` post, `pr_` product, `tk_` ticker, `of_` official, `e_` ball event, `rep_` replay session/clip, `bridge_` bridge socket). Matches use a **7-digit numeric ID** (`newMatchId()`) so OBS links stay short (`/<slug>/<matchId>`). Innings IDs are deterministic: `<matchId>_i1`, `<matchId>_i2`.
- **Timestamps:** `BIGINT` epoch milliseconds (`now()` helper), not `timestamptz`.
- **Naming:** DB `snake_case`; API payloads mostly `camelCase`. Some endpoints return raw rows (`/api/state`, `/api/matches/:id`, admin lists) — see §21 debt.
- **Base tables** are created by `initDb()` in `db.js`; everything else lives in `migrations/001…010_*.sql` and is re-run on every boot (all statements are `IF NOT EXISTS` / idempotent).
- **Pool:** `pg.Pool`, max 5 connections (`PG_POOL`), SSL on unless `PGSSL=0`, against the Supabase transaction pooler on port 6543.

### 5.2 Table catalog

#### Core cricket

| Table | Key columns | Notes |
|---|---|---|
| `users` | `id` PK, `name`, `email` UNIQUE, `password_hash`, `role` (default `player`), `created_at`; added in 002: `username` (unique lower index), `avatar_url`, `bio`, `city`, `account_type` (`player`), `is_private`, `suspended_at`, `deleted_at` | Auth identity; role is used for client gating (`obs`/admin/scorer behavior) |
| `teams` | `id`, `name`, `short_name`, `color` BIGINT (32-bit ARGB), `created_at` | No owner column |
| `players` | `id`, `name`, `team_id`, `role` (`batter`), `created_at` | No batting/bowling style columns (Flutter models carry defaults) |
| `matches` | `id`, `team_a_id`, `team_b_id`, `overs`, `venue`, `tournament` (default `ActiScore League`), `overlay_slug`, `overlay_name`, `status` (`setup`/`live`/`completed`/`abandoned`), `result_text`, `created_at`, `updated_at`; 001: `toss_winner_id`, `toss_decision`, `completed_at`; 006: `ticker_text` | `tournament` links to tournaments **by name**, not FK. In `supabase_realtime` publication, REPLICA IDENTITY FULL |
| `innings` | `id`, `match_id`, `number`, `batting_team_id`, `bowling_team_id`, `target` | 1st innings target null; 2nd = first innings runs + 1 |
| `ball_events` | `id`, `innings_id`, `seq`, `batter_id`, `non_striker_id`, `bowler_id`, `runs_bat`, `extra_runs`, `extra_type`, `is_wicket`, `wicket_type`, `created_at`; 001: `dismissed_player_id`, `fielder_id` | Append-only ball log; `idx_events_innings(innings_id, seq)`; no unique constraint on `(innings_id, seq)`; in realtime publication, REPLICA IDENTITY FULL |
| `match_players` | `(match_id, player_id)` PK, `team_id`, `batting_order` | Squad + batting order snapshot for a match |

#### Overlay packages

| Table | Key columns |
|---|---|
| `graphics_packages` | `id`, `name`, `slug` UNIQUE, `version`, `description`, `status` (`draft`/`published`/`archived`), `manifest` JSONB, `created_at`, `updated_at` |
| `package_files` | `(package_id, path)` PK, `kind`, `content`, `updated_at` — text files (HTML/CSS/JS/JSON/SVG) |
| `package_assets` | `id`, `package_id`, `path`, `name`, `mime`, `data_url`, `size`, `created_at` — binary assets as data URLs |

#### Community, store, tickers

| Table | Key columns |
|---|---|
| `posts` | `id`, `kind` (`community`/`looking`), `author`, `title`, `body`, `tag`, `likes`, `hidden`, `created_at` |
| `products` | `id`, `name`, `category`, `price` (integer, rupees), `icon` |
| `orders` | `id`, `user_id`, `total`, `items_json`, `created_at` |
| `tickers` | `id`, `text`, `kind` (`news`/`score`/`promo`), `active`, `sort_order`, `created_at` |

#### Social discovery (migration 002, indexes in 003 with `pg_trgm`)

| Table | Purpose |
|---|---|
| `cricket_profiles` | 1:1 with user: `player_id` (unique when set), `team_id`, `playing_role`, `batting_style`, `bowling_style`, `updated_at` |
| `user_favourite_teams`, `user_favourite_players` | Favourites / follows of players |
| `user_cricket_interests`, `user_tournament_interests` | Free-text interests |
| `cricket_groups`, `group_members` | Community groups + membership/role |
| `follows` | Follow graph `(follower_id, following_id)` unique, no self-follow |
| `user_blocks`, `user_mutes`, `dismissed_suggestions` | Safety and suggestion suppression |
| `user_discovery_settings` | `discoverable`, `location_discovery`, `dismissed_cooldown_days`, `updated_at` |
| `recommendation_events`, `recommendation_impressions` | Analytics: impression, profile_opened, follow_clicked, follow_completed, dismissed, unfollow |
| `notifications` | `user_id`, `actor_id`, `type`, `entity_id`, `is_read`, `created_at` |

#### Tournaments (004)

`tournaments`: `id`, `name`, `city`, `ground`, organiser fields, `start_date`, `end_date`, `category`, `ball_type`, `pitch_type`, `match_types` JSONB, `banner_url`, `logo_url`, `team_target`, `needs_officials`, `rounds` JSONB, `groups` JSONB, `heroes` JSONB, `sponsors` JSONB, `created_by`, `created_at`.

#### MVP & badges (005)

| Table | Purpose |
|---|---|
| `mvp_config` | Tunable weights (`key`, `value`, `updated_at`), seeded with batting/bowling/fielding/pressure values |
| `match_awards` | `(match_id, award)` PK, `player_id`, `points`, `created_at` |
| `badges` | Rule-driven definitions: `rule_json {metric, op, value, scope: match|career}`, `icon`, `color`, `active` |
| `badge_awards` | `(badge_id, player_id, match_id)` unique, `earned_at`, `context_json` |

#### Officials & WhatsApp (007)

| Table | Purpose |
|---|---|
| `officials` | Directory: name, phone, role (`scorer`/`umpire`/`referee`/`commentator`/`stream_operator`), active, notes |
| `match_officials` | Assignment per match + delivery status (`queued`/…), unique `(match_id, phone, role)` |
| `whatsapp_auth` | Baileys auth credential store (`session_id`, `auth_key`, `value` JSONB) |
| `whatsapp_templates` | Editable bodies with `{{placeholders}}`: `officials_assignment`, `match_reminder`, `match_result`, `custom` |
| `whatsapp_messages` | Outbound log/queue: status, `wa_message_id`, error, timestamps |

#### Replay (009)

| Table | Purpose |
|---|---|
| `replay_clips` | Saved highlight metadata: `match_id`, `ball_event_id`, `event_type`, `camera`, `speed`, `path`, `duration_ms`, `engine`, `created_at` |
| `replay_settings` | Single row `id='default'` with JSONB settings |

#### Broadcast devices (010 — **uncommitted, schema only**)

`broadcast_devices` (device identity, match binding, refresh hash, status/capabilities JSONB, connected flags), `broadcast_pairing_codes` (short code, match, expiry, single use), `broadcast_audit` (event log). Helper functions exist in `auth.js` (`signDeviceToken`, `verifyDeviceToken`, `newRefreshToken`, `hashToken`) but **no routes or app code use them yet**.

### 5.3 ER sketch (core)

```text
users ─┬─< cricket_profiles >─ teams/players
       ├─< follows / blocks / mutes / interests / notifications
       └─< orders

teams ──< players
  │
  └─< matches >─ teams (A/B)
        │
        ├─< innings ──< ball_events
        ├─< match_players >── players
        ├─< match_officials >── officials
        ├─< match_awards
        ├─< replay_clips
        └─< replay_settings (global singleton)

tournaments (linked by matches.tournament name)
graphics_packages ──< package_files / package_assets
```

### 5.4 Schema gaps / debt

- No foreign keys on core cricket tables; deletes are manual cascades (`DELETE /api/match/:id`).
- No ownership columns (`teams.owner_user_id`, `matches.created_by`) and no RLS.
- `matches.tournament` is a string, not `tournament_id`.
- Missing Flutter-model fields: player `batting_style`/`bowling_style` columns; match venue/city split.
- `ball_events` has no `(innings_id, seq)` uniqueness or optimistic-concurrency version; concurrent scorers on one match would interleave.
- `users.role` semantics are loose (`player` default; admin uses `ADMIN_KEY`, not roles).
- Public `SELECT` grants on all tables to `anon`/`authenticated`/`service_role` are required for Realtime today, which means the Supabase project must never be exposed directly with those keys.

---

## 6. Scoring domain model

### 6.1 Where the rules live

| Layer | File | Role |
|---|---|---|
| Flutter (authoritative while scoring from the app) | `sports/lib/domain/scoring_engine.dart` | Pure `ScoringEngine.compute(innings, battingOrder, events, oversLimit, target)` → `InningsState` (batters, bowlers, strike, extras, FOW, partnerships, etc.). Undo = delete last event + recompute. |
| Backend (authoritative for admin/manual scoring and validation) | `backend/src/score.js` | `computeInnings(events, overs, target)` → runs, wickets, legalBalls, overs text, runRate, complete |
| Backend overlay shaping | `backend/src/overlaystats.js` | Current batters, striker, bowler figures, this-over labels, partnership, sixes |
| Backend rich payload | `routes.js` (`liveView`, `snapshotView`, `extraMatchData`) | Score cards HTML, FOW, wagon wheel (synthetic angles), run-rate series, comparison, powerplay, toss, squads, last six |

### 6.2 Implemented rules (both engines agree on the core)

- Legal delivery = anything except `wide` and `noBall`.
- Wide: adds `1 + extra_runs` to team and extras; no ball faced; not a legal ball.
- No-ball: adds `runs_bat + extra_runs` (with `runs_bat` credited to batter); not a legal ball.
- Byes / leg byes / penalty: team extras only; not charged to bowler; byes/leg-byes count against balls faced for the batter in the app model as implemented (`!isWide`).
- Strike changes on odd runs and at end of an over.
- Wicket types: bowled, caught, lbw, run out, stumped, hit wicket, retired hurt, obstructing, timed out, etc. Bowler credited except `runOut`, `retiredHurt`, `obstructing`, `timedOut`. Run-out allows choosing the dismissed batter.
- Innings ends on overs limit, all out (n−1 for n batters), or target reached.
- Result text: “won by N wickets”, “won by N runs”, “Match tied”.
- `ExtraType`: none, wide, noBall, bye, legBye, penalty.
- `MatchStatus`: setup, live, completed, abandoned. `TossDecision`: bat, bowl.

### 6.3 Match lifecycle

```text
setup ──(first ball / innings created)──▶ live ──(innings 2 result)──▶ completed
                                                  └─(admin)──▶ abandoned
```

- Innings 1: `upsertMatch(status=live)` + `Innings(<id>_i1)` created by `MatchController._createFirstInnings()` from the toss.
- Innings break: `MatchController.startSecondInnings()` (app) or `POST /api/broadcast/:id/end-innings` (admin) creates `_i2` with `target = firstRuns + 1`.
- Completion: `finishMatch()` (app) or server auto-complete in `manualScore`/`POST /matches/:id/balls`; server calls `awardMatch(matchId)` for MVP/badges when its own path completes the match.

---

## 7. Core data flows

### 7.1 Primary scoring path (Flutter app → SSE overlay)

```text
Scorer taps ball
  │
  ▼
MatchController.recordBall() / undo() / chooseIncomingBatter() / finishMatch()
  │  mutates in-memory repository (CricketRepository) + recomputes ScoringEngine
  ▼
_scheduleSync() (Timer.zero → coalesced, one in-flight push)
  │
  ▼
MatchApi.push(matchId)  →  POST /api/match   header: x-sync-key
  │  body: { match, teams, players, innings, events, matchPlayers }
  ▼
Server (routes.js)
  1. validate sync key + snapshot shape
  2. snapshotView(snapshot) → broadcast(matchId, quickView, 'ball')   ← optimistic, before DB I/O
  3. read priorEventIds for auto-highlight dedupe
  4. BEGIN transaction
       - first push only: upsert teams + players
       - upsert matches (toss, status, overlay, timestamps…)
       - insert missing innings
       - bulk upsert ball_events (jsonb_to_recordset), delete rows absent from snapshot (handles undo)
       - replace match_players for the match
     COMMIT
  5. liveView(match) → broadcast(matchId, view, 'ball')               ← authoritative refresh
  6. detect newest new event: four / six / wicket → replayEngine.noteDelivery(...)
  ▼
SSE clients (EventSource /api/matches/:id/stream) get event "ball" and repaint
```

Retry policy in `MatchApi.push()`: one in-flight push at a time; if another ball arrives
while pushing, it re-pushes after (`_again`); on failure it retries up to 2 times with a
10 s wait (covers Render cold start). `ApiClient._post()` also retries each base twice with
a 60 s timeout. Total failure is logged but local scoring continues in memory; the next
ball’s snapshot contains the whole history, so it self-heals.

`MatchApi.bootstrap()` runs once after `CricketRepository.refresh()`: pushes the full
catalog (`POST /api/catalog`), then pushes every non-completed match from `/api/state`.

### 7.2 Admin/manual server scoring path

```text
Admin Scoring tab ──▶ POST /api/broadcast/:id/score   (x-admin-key)
                       POST /api/broadcast/:id/undo
                       POST /api/broadcast/:id/end-innings
  ▼
manualScore(): appends one ball_events row (infers striker/non-striker/bowler from last ball),
computes score, auto-creates innings 2 / completes match, liveView → broadcast SSE,
noteDelivery for auto-highlight.
```

`POST /api/matches/:id/balls` (JWT via `requireAuth`) is the other single-ball ingest path
with explicit batter/bowler input.

> **Design note:** the same match can be scored from the app (snapshot path) or the
> admin (incremental path). Today nothing prevents both at once; the last writer wins.
> Single-scorer ownership / concurrency control is an open decision (§23).

### 7.3 App bootstrap & auth flow

```text
main() → AppState.load() (SharedPreferences) → runApp(Bootstrap)
Bootstrap._connect(): repository.refresh() → GET /api/state (full tables)
  ├─ fail → "Cannot reach ActiScore" + Retry
  └─ ok   → MatchApi.bootstrap()
            → AuthGate
                ├─ not logged in → LoginScreen
                │     ├─ scorer: POST /api/auth/login → JWT saved in prefs → HomeShell
                │     └─ OBS operator: local session (no server call) → ObsDashboardScreen
                ├─ OBS operator → ObsDashboardScreen
                └─ scorer → HomeShell (tabs: Home · Cricket · Watch · Community · Store)
```

### 7.4 Overlay update paths (scorebar events)

1. API write → `broadcast(matchId, view, 'ball')` (fast path, happens in-process).
2. Supabase Realtime `postgres_changes` on `matches` INSERT/UPDATE and `ball_events` INSERT
   → `startRealtime()` rebuilds `liveView` and broadcasts `'ball'` (covers SQL/admin writes;
   also fires redundantly after API writes).
3. Overlay also polls `/api/live` (or `/api/live/:id` when `?match=` pinned) as a fallback,
   plus `/api/tickers?match=` for the ticker line every 5 s.
4. Control events (`team-intro`, `team-intro-hide`, `graphic-control`, `replay-status`,
   `replay-control`) are pushed only through SSE.

---

## 8. Realtime / eventing design

### 8.1 SSE endpoint

`GET /api/matches/:id/stream`

- Sets `text/event-stream`, `no-cache, no-transform`, `X-Accel-Buffering: no`.
- Immediately writes `event: hello` with the current `liveView`.
- Registers `res` in in-memory `streams: Map<matchId, Set<res>>` (single-process only).
- Heartbeat comment `: ping` every 20 s; cleans up on `req.close`.
- Overlay `EventSource` auto-reconnects; polling is the fallback.

### 8.2 SSE event catalog

| Event | Payload | Emitted by |
|---|---|---|
| `hello` | `liveView` | stream open |
| `ball` | overlay `liveView` (optimistic or full) | snapshot, manual score, undo, end innings, Realtime bridge |
| `team-intro` | `{ matchId, side, duration, team }` | `POST /api/matches/:id/intro` |
| `team-intro-hide` | `{ matchId }` | same, `{hide:true}` |
| `graphic-control` | `{ matchId, key, transient, hold, duration }` or `{ hide:true, key }` | `POST /api/matches/:id/graphic` |
| `replay-status` | replay session status (phase, requestId, …) | `replayEngine` via `broadcast` |
| `replay-control` | `{ phase: in|overlay|out|live, graphic, requestId, rendererToken }` | `replayEngine` |

### 8.3 `liveView` payload (what overlay/admin/app live views consume)

Top level: `matchId, status, overs, venue, overlaySlug, overlayName, teamA, teamB,
battingTeamId, inningsNumber, target, score {runs, wickets, legalBalls, overs, runRate, …},
batters [striker, non-striker], rowBatters, bowler, thisOver, partnership, sixes`, plus
`extraMatchData`: `extras, oversRuns, wagon, battingCardHtml, bowlingCardHtml,
fallOfWicketsHtml, squadA/B(+Html), toss, tossWinner, tossDecisionText, resultText,
matchDate, tournament {name, short}, inningsLabel, lastSix(+Html), lastWicket,
partnerships, powerplay, boundaries, bestBatter, bestBowler, playerOfMatch, projected,
wicketsLeft, runRateSeries, battingStats, bowlingStats, comparison {first, second}`.

`snapshotView()` builds a subset of the same shape directly from the app snapshot so the
overlay can repaint before Postgres finishes.

### 8.4 Limits of the current realtime design

- SSE fan-out is process-local: it works only while Render runs **one** instance.
- Postgres Realtime is used only server-side (service role key stays on the backend);
  clients never talk to Supabase directly.
- Ticker is polled (5 s) rather than pushed.
- If the Realtime channel drops, DB-outside-API writes won’t reach SSE until reconnect
  (API writes still do).

---

## 9. API surface

All routes are under `/api`. Auth column: `public` = none, `JWT` = `Authorization: Bearer
<user token>`, `sync` = `x-sync-key` (default `cricket`), `admin` = `x-admin-key` or
`?key=`/`?adminKey=`, `scorer/admin` = sync or admin, `token` = custom token.

### 9.1 Health, auth, state

| Method | Path | Auth | Purpose |
|---|---|---|---|
| GET | `/health` | public | DB check (`SELECT 1`) |
| GET | `/ping` | public | DB-free wake endpoint (keepalive Worker) |
| POST | `/auth/register` | public | Create user (bcrypt), returns JWT + user; assigns username |
| POST | `/auth/login` | public | Email + password → `{ token, user }` (JWT 30 d) |
| GET | `/me` | JWT | Current user |
| GET | `/state` | public | Whole DB snapshot: teams, players, matches, innings, events, matchPlayers |
| POST | `/teams` | JWT | Create a team |

### 9.2 Teams, matches, live

| Method | Path | Auth | Purpose |
|---|---|---|---|
| GET | `/teams` | public | Teams with nested players |
| GET | `/matches` | public | All matches as live views |
| GET | `/match-options` | public | Lightweight match picker (admin/app OBS screens) |
| GET | `/live` | public | Live matches, most recently scored first |
| GET | `/live/:id` | public | One live view (pinned overlay); 409 if no innings |
| GET | `/matches/:id` | public | Match + innings + events + per-innings score |
| POST | `/matches` | JWT | Create match + innings 1 (status `live`), returns live view |
| GET | `/matches/:id/stream` | public | SSE stream (§8) |
| POST | `/matches/:id/balls` | JWT | Append one delivery; rolls innings/match; broadcasts |
| POST | `/match` | sync | Full snapshot upsert from the app (§7.1) |
| POST | `/catalog` | sync | Upsert teams/players + delete removed IDs |
| DELETE | `/match/:id` | sync | Delete match + innings + events + squad |
| PUT | `/matches/:id/ticker` | sync | Set per-match ticker line (`ticker_text`) |

### 9.3 Broadcast / overlay control

| Method | Path | Auth | Purpose |
|---|---|---|---|
| POST | `/matches/:id/intro` | sync | Show/hide team intro graphic (`side`, `duration`, `hide`) |
| POST | `/matches/:id/graphic` | scorer/admin | Show/hide any package graphic (`graphic`, `transient`, `hold`, `duration`, `hide`) |
| POST | `/broadcast/:id/score` | scorer/admin | Manual ball (admin scoring) |
| POST | `/broadcast/:id/undo` | scorer/admin | Undo last ball (and undo empty innings 2 if needed) |
| POST | `/broadcast/:id/end-innings` | scorer/admin | End first innings, create chase target |

### 9.4 Replay

| Method | Path | Auth | Purpose |
|---|---|---|---|
| GET | `/replay/status?matchId=` | scorer/admin | Engine, phase, clip, error |
| GET | `/replay/settings` | scorer/admin | Settings + bridge status |
| PATCH | `/replay/settings` | scorer/admin | Update buffer/auto-highlight/timings |
| POST | `/replay/start` | scorer/admin | Start replay (`matchId`, `eventType`, `ballId`, `speed`, `camera`, `idempotencyKey`, `saveHighlight`) → 202 |
| POST | `/replay/cancel` | scorer/admin | Cancel active replay and return live |
| POST | `/replay/return-live` | scorer/admin | Emergency return live |
| POST | `/replay/renderer` | renderer token / sync / admin | Exact cut ack (`cms:replay-switch`, `cms:live-switch`) |
| GET | `/replay/clips?matchId=` | scorer/admin | Saved highlight metadata (100 latest) |
| WS | `/api/replay/bridge` (not REST) | `x-bridge-token` header or `?token=` | Local bridge outbound socket |

### 9.5 Overlay packages (`packages.js`)

| Method | Path | Auth | Purpose |
|---|---|---|---|
| GET | `/packages` | public | Published packages (id, name, slug, version, manifest.graphics) |
| GET | `/packages/:slug` | public | One published package |
| GET | `/admin/overlays` | admin | Overlay summary list (with OBS URLs) |
| GET | `/admin/overlays/:id` | admin | Full package incl. files/assets |
| POST | `/admin/overlays/import` | admin | Import ZIP (base64 data URL, filename) |
| DELETE | `/admin/overlays/:id` | admin | Delete package |
| GET | `/admin/packages` / `/admin/packages/:id` / DELETE `/admin/packages/:id` | admin | Package management alias |

### 9.6 Social discovery (`discovery.js`)

Guard: paths under `/discovery/*`, `/users/*`, `/groups*`, `/notifications*`, `/me/cricket-profile` require JWT + rate limiter (180 req/min).

| Method | Path | Purpose |
|---|---|---|
| GET | `/discovery/suggestions?category=&limit=&cursor=` | Paginated suggestions (`for-you`, `people-you-may-know`, `cricket-fans`, `players`, `creators`, `communities`, `groups`, `trending`, `match-interest`) |
| GET | `/discovery/people-you-may-know`, `/cricket-fans`, `/players`, `/creators`, `/groups`, `/trending` | Category shortcuts |
| GET | `/discovery/search?q=` | User search |
| GET | `/discovery/following` | Following list |
| GET | `/discovery/options` | Filter/option metadata |
| GET | `/discovery/blocked`, `/muted` | Blocked/muted lists |
| GET/PATCH | `/discovery/settings` | `discoverable`, `location_discovery`, cooldown |
| POST | `/discovery/dismiss/:userId` | Dismiss suggestion |
| POST | `/discovery/refresh` | Invalidate suggestion cache |
| POST | `/discovery/events` | Record impressions/follow events |
| GET | `/users/:userId` | Profile card |
| GET | `/users/:userId/follow-status`, `/followers`, `/following`, `/mutual-followers` | Follow graph |
| POST/DELETE | `/users/:userId/follow` | Follow/unfollow (creates notification) |
| POST/DELETE | `/users/:userId/block` | Block/unblock |
| POST/DELETE | `/users/:userId/mute` | Mute/unmute |
| GET/POST | `/groups` | List / create group |
| GET | `/groups/:groupId` | Group detail |
| POST/DELETE | `/groups/:groupId/join` | Join / leave |
| GET | `/notifications` | Current user notifications |
| POST | `/notifications/read` | Mark read |
| GET/PATCH | `/me/cricket-profile` | Player profile (role, styles, team) |
| GET | `/admin/discovery/analytics` | Admin analytics (admin-protected) |

### 9.7 Tournaments, MVP, badges

| Method | Path | Auth | Purpose |
|---|---|---|---|
| GET | `/tournaments?limit=` | JWT | List (with match counts) |
| POST | `/tournaments` | JWT | Create (`created_by = req.user.sub`) |
| GET | `/tournaments/:id` | public | Detail |
| PATCH | `/tournaments/:id` | JWT | Update setup, rounds, groups, heroes, sponsors; 403 if `created_by` is set and differs from caller |
| DELETE | `/tournaments/:id` | JWT | Delete; same organiser check as PATCH |
| GET | `/tournaments/:id/mvp` | public | Aggregated tournament MVP (matches joined by `lower(tournament name)`) |
| GET | `/matches/:id/mvp` | public | Match MVP breakdown |
| GET | `/matches/:id/notes` | public | Deterministic notes (+ optional AI enrichment via env) |
| GET | `/me/badges` | JWT | Current user badges |
| GET | `/matches/:id/badges` | public | Badges earned in match |
| GET | `/matches/:id/awards` | public | Stored match awards |
| GET/POST | `/admin/badges` | admin | List / create badge |
| PATCH/DELETE | `/admin/badges/:id` | admin | Edit / delete |
| POST | `/admin/badges/preview` | admin | Rule preview |
| GET/PUT | `/admin/mvp/weights` | admin | Read / update `mvp_config` |
| POST | `/admin/mvp/recalculate` | admin | Recompute awards |

### 9.8 Officials & WhatsApp

| Method | Path | Auth | Purpose |
|---|---|---|---|
| GET | `/officials` | sync | Active officials directory |
| POST | `/officials` | sync or admin | Create/update official |
| GET | `/matches/:id/officials` | public | Assignments for match |
| POST | `/matches/:id/officials` | sync | Assign + queue WhatsApp notifications |
| GET/POST | `/admin/officials`; PATCH/DELETE `/admin/officials/:id` | admin | Directory admin |
| GET | `/admin/whatsapp/status` | admin | Connection/QR state |
| POST | `/admin/whatsapp/connect`, `/logout`, `/restart`, `/send-test` | admin | Session control |
| GET | `/admin/whatsapp/templates`; PUT/DELETE `/admin/whatsapp/templates/:key` | admin | Templates |
| GET | `/admin/whatsapp/messages`; POST `/admin/whatsapp/messages/:id/retry` | admin | Message log + retry |

### 9.9 Community, store, admin

| Method | Path | Auth | Purpose |
|---|---|---|---|
| GET | `/posts?kind=` | public | Non-hidden posts |
| POST | `/posts` | JWT | Create post |
| POST | `/posts/:id/like` | public | Increment likes |
| GET | `/tickers?match=` | public | Active admin tickers + live score line (merged) |
| GET | `/products` | public | Store catalogue |
| POST | `/orders` | JWT | Place order |
| POST | `/admin/login` | public (`{key}`) | Validates admin key |
| GET | `/admin/overview` | admin | Dashboard stats + recent matches |
| GET | `/admin/users` | admin | Users |
| GET | `/admin/posts`; PATCH/DELETE `/admin/posts/:id` | admin | Moderate posts (hide/delete) |
| GET/POST `/admin/tickers`; PATCH/DELETE `/admin/tickers/:id` | admin | Ticker CRUD |
| GET `/admin/matches`; PATCH `/admin/matches/:id` | admin | Match catalogue + status |
| GET | `/admin/orders` | admin | Orders |

### 9.10 Response & error conventions

- Errors: `{ "error": "<message>" }` with 4xx/5xx; replay errors add `code` and `requestId`.
- Replay conflict: `409 { code: 'REPLAY_BUSY' }`; engine offline: `REPLAY_ENGINE_OFFLINE`.
- No API version prefix; camelCase intended for new endpoints, raw DB rows leak in `/state`,
  `/matches/:id`, `/admin/*`, `/replay/clips`.
- No OpenAPI/schema validation layer yet; validation is hand-written per route.

---

## 10. Auth, roles & security

### 10.1 Current auth mechanisms

| Mechanism | Where issued | Where checked | Lifetime / storage |
|---|---|---|---|
| User JWT (`{sub, name, role}`) | `POST /api/auth/login` (register also returns one) | `requireAuth` (`Authorization: Bearer`) | 30 days; stored in Flutter `SharedPreferences` (`auth_token`) |
| Admin key | Shared secret `ADMIN_KEY` (env; default `admin123` in code!) | `requireAdmin` (`x-admin-key` header or `?key`/`?adminKey`) | Stored in admin `localStorage` (`crikapp_admin_key`) |
| Sync key | Shared secret `SYNC_KEY` (env; default `cricket`, baked into APK as `kSyncKey`) | `syncKeyOk` / route checks | Static forever |
| Replay bridge token | `REPLAY_BRIDGE_TOKEN` env (default `cricket-bridge`) | WS upgrade `x-bridge-token` header or `?token=` | Static per bridge |
| Replay renderer token | Generated per replay session by engine | `POST /api/replay/renderer` or sync/admin | Session-scoped |
| Broadcast device token (WIP) | Helpers in `auth.js` (`signDeviceToken`, typ `broadcast-device`, TTL 2 h) | `verifyDeviceToken` — not wired yet | Uncommitted |
| OBS operator app session | Client-only in Flutter (`signInObs`, hardcoded token `obs-secret-session`) | None on server | Local prefs |

### 10.2 Effective authorization today

- **Anyone** can read `/api/state`, `/api/live`, `/api/matches`, `/api/matches/:id`, `/api/teams`,
  `/api/officials` is sync-keyed, packages, tickers, posts, products, share pages.
- **Any registered user (JWT)** can create teams, matches, posts, orders, tournaments, and
  append balls to *any* match (`POST /matches/:id/balls`) — there is no ownership check.
- **Anyone with the embedded sync key** (extractable from the APK) can upsert any match
  snapshot, overwrite the catalog, delete any match, change tickers, control graphics/intro,
  and drive replay. This is the current single-tenant “scorer” trust model.
- **Admin key** can do everything admin-related, including manual scoring, overlays, WhatsApp.
- CORS is open (`cors()`), no CSRF concern for token-header auth.
- Rate limiting exists only on discovery social routes (180/min); no limit on login/register/etc.

### 10.3 Security model & gaps

| Area | Current state | Risk | Target |
|---|---|---|---|
| RLS | Disabled; broad `SELECT` grants to `anon`/`authenticated` for Realtime | Anyone with Supabase URL/anon key could read everything | Keep Supabase keys server-side only, or enable RLS with server-only access |
| Default secrets | Code fallbacks for `JWT_SECRET`, `ADMIN_KEY`, `SYNC_KEY`, bridge token | Deploy without env = trivially forgeable | Fail fast if unset in production |
| Token storage (app) | `SharedPreferences` plain text | Token theft on rooted device | `flutter_secure_storage` |
| Ownership | None on teams/matches/tournaments | Any user mutates any data | `created_by`/`owner_user_id` + checks |
| Pairing | Migration 010 + helpers only | n/a | Pairing code + device tokens for the desktop bridge / broadcast connect (§23 #8) |
| WhatsApp session | Credential keys stored in Postgres (`whatsapp_auth`) | Account takeover if DB leaks | Encrypt at rest or accept risk; admin-only QR connect |
| Secret files | `backend/.env`, `*.jks`, `key.properties`, `auto.key` exist locally but are **not** git-tracked (verified) | Accidental commit | Keep ignoring; rotate if ever committed |
| Input limits | 40 MB JSON body | DoS via large ZIP import | Admin-only + tighter limit for non-admin routes |
| Replay bridge | Shared static token; connects outbound | Token leak → drive venue replays | Device pairing tokens / per-bridge credentials |

### 10.4 Security decisions to make

```text
[DECISION: auth-model]
Current:  Shared sync key + optional user JWT; admin key; single-tenant trust.
Target:   (choose) A) keep sync key for one trusted scorer device
          B) JWT everywhere with per-user/team ownership + RLS
          C) device pairing codes bound to user + match (WIP migration 010)
Notes:
```

---

## 11. Flutter app architecture

### 11.1 Boot & shell

- `main.dart`: installs an on-screen `ErrorWidget`, creates `CricketRepository` + `AppState`, `state.load()`, runs `Bootstrap`.
- `Bootstrap`: calls `repository.refresh()` (`GET /api/state`). On failure shows connection error + Retry (no offline mode). On success runs `MatchApi(repository).bootstrap()` and renders `AppScope → CricketApp → AuthGate`.
- `app.dart`: `MaterialApp`, single dark-first theme (`ui/theme.dart`), `AuthGate`.
- `AuthGate`: not logged in → `LoginScreen`; OBS role → `ObsDashboardScreen`; scorer → `HomeShell`.
- `HomeShell`: `IndexedStack` + `FloatingTabBar` with 5 tabs: **Home · Cricket · Watch · Community · Store** (non-visible tabs have tickers paused).

### 11.2 Data layer (`lib/data/`)

| File | Responsibility |
|---|---|
| `models.dart` | Pure models: `Player`, `Team`, `Match`, `Innings`, `MatchPlayer`, `BallEvent`; enums `PlayerRole`, `BattingStyle`, `BowlingStyle`, `MatchStatus`, `TossDecision`, `ExtraType`, `WicketType`, `MatchOfficialRole`; `toMap`/`fromMap` |
| `repository.dart` | `CricketRepository`: in-memory maps for teams, players, matches, innings, events, matchPlayers; `refresh()` from `/api/state`; CRUD helpers; `leaderboard()` aggregation; `_pushCatalog()` calls `POST /api/catalog` (throws on failure when required). The old SQLite DB is gone. |
| `api.dart` | Compile-time config: `kApiBaseUrl` (`API_BASE`, default `https://ticker.acticossportsandevents.com`), `kPublicBaseUrl` (`PUBLIC_BASE`), candidate list, `ApiPaths`, streaming host/ports/`kStreamKey`/`kSyncKey` |
| `api_client.dart` | `ApiClient`: base URL probe via `/api/health` (75 s timeout for https, 2 s LAN, 10 s failure cooldown), 30 s default request timeout, 60 s snapshot timeout; methods: `live()`, `state()`, `tickers()`, `matchOptions()`, `overlayPackages()`, `login()`, `officials()`, `createOfficial()`, `assignMatchOfficials()`, `setMatchTicker()`, `triggerTeamIntro()`, `hideTeamIntro()`, `showOverlayGraphic()`, `hideOverlay()`, `saveMatch()`, `saveCatalog()`, `deleteMatch()` |
| `match_api.dart` | `MatchApi.push()` serialized/coalesced snapshot upload with 2 retries ×10 s; `pushCatalog()`; `bootstrap()` |
| `discovery_api.dart` | Social endpoints client (suggestions, search, follow, block, mute, groups, settings, events, profile) |
| `tournament_api.dart`, `tournament_stats.dart` | Tournament CRUD + points table / stats helpers |
| `mvp_api.dart`, `badge_api.dart` | MVP breakdown, awards, badges |
| `replay_api.dart` | Replay status/settings/start/cancel/return-live client |
| `match_notes_api.dart` | Match notes |
| `cricket_career.dart` | Career innings/stats derived from repository events + `ScoringEngine` |
| `social_store.dart` | **Local-only** SharedPreferences storage for demo community posts, Looking-For board, store cart and hardcoded product list — currently used by `community_screen`, `looking_screen`, `home_screen`, `store_screen` even though server `/api/posts` and `/api/products` exist |
| `live_settings.dart` | Streaming URLs: RTMP `rtmp://host:1935/live`, HLS `http(s)://host:8888/live/<key>/index.m3u8`, WHEP hint, generated stream key |

### 11.3 State layer (`lib/state/`)

- `app_state.dart` (`AppState`, `AppScope`): session (scorer or OBS), `isPro` + `pro_until`, name/phone/followers, `backendRevision`, SharedPreferences persistence. Roles: `AuthRole.scorer`, `AuthRole.obsOperator`.
- `match_controller.dart` (`ChangeNotifier`): loads match/teams/players/innings; creates innings 1 from toss; computes `InningsState` + first-innings state via `ScoringEngine`; exposes `needsOpeningSelection`, `needsNewBowler`; methods `recordBall`, `undo`, `chooseIncomingBatter`, `startSecondInnings`, `finishMatch`, `buildResultText`; `_scheduleSync` → `MatchApi.push`.
- `whip_publisher.dart`: WebRTC WHIP publisher for phone-camera live (getUserMedia, RTCPeerConnection, POST SDP offer to MediaMTX WHIP URL).

### 11.4 Domain layer (`lib/domain/`)

- `scoring_engine.dart`: pure `ScoringEngine`, `InningsState`, `BatterStat`, `BowlerStat`, `FallOfWicket`.
- `live_score.dart`: display model for live score.
- `highlights.dart`: on-device highlight ranking rules (sixes, boundaries, wickets, milestones, collapses, surges).

### 11.5 UI map (`lib/ui/` — main screens)

| Area | Files |
|---|---|
| Auth / shell | `login_screen.dart`, `auth_gate.dart`, `home_shell.dart`, `floating_tab_bar.dart`, `theme.dart`, `widgets.dart`, `skeletons.dart`, `staggered.dart` |
| Home / discovery feed | `home_screen.dart`, `search_screen.dart`, `discover_screen.dart`, `discovery_settings_screen.dart`, `notifications_screen.dart`, `recent_results_row.dart`, `live_strip.dart`, `ticker_strip.dart`, `ticker_editor.dart` |
| Cricket hub | `cricket_screen.dart`, `matches_screen.dart`, `stats_screen.dart`, `match_center_screen.dart`, `match_details_screen.dart`, `scorecard_screen.dart`, `player_performance_screen.dart`, `mvp_breakdown_sheet.dart`, `achievement_badge.dart` |
| Match setup & scoring | `match_setup_screen.dart`, `start_match_shared.dart`, `select_squad_screen.dart`, `captain_keeper_screen.dart`, `captain_roles_screen.dart`, `teams_screen.dart`, `team_picker_screen.dart`, `add_players_screen.dart`, `squad_sheet.dart`, `scoring_screen.dart`, `match_teams_screen.dart` |
| Tournaments | `tournaments_screen.dart`, `tournament_detail_screen.dart`, `tournament_form_screen.dart`, `tournament_groups_screen.dart` |
| Community / groups / store | `community_screen.dart`, `looking_screen.dart`, `groups_screen.dart`, `connections_screen.dart`, `blocked_accounts_screen.dart`, `store_screen.dart` |
| Profile | `profile_screen.dart`, `cricket_profile_screen.dart`, `city_picker_screen.dart` |
| Broadcast / go live | `go_live_chooser.dart`, `go_live_screen.dart`, `phone_go_live_screen.dart`, `obs_dashboard_screen.dart`, `obs_overlay_screen.dart`, `obs_tournament_screen.dart`, `obs_shared.dart`, `overlay_event_map.dart` |
| Watch | `watch_screen.dart`, `stream_player_screen.dart` |

### 11.6 App-side live video & broadcast

- **Go Live chooser**: “Go live with phone” (pick match → `phone_go_live_screen.dart`, phone camera preview with overlay link/recording via WHIP) or “Go live with OBS” (`ObsDashboardScreen(embedded: true)`).
- **OBS dashboard**: groups matches by tournament, lists overlay packages, lets the operator build/copy overlay URLs (`/output/package/<slug>/<graphic>?match=...`, `/overlay/?match=...`), edit tickers, trigger graphic controls (intro, scorebar, etc.), and drive replay.
- **Watch**: plays HLS via `video_player` (`stream_player_screen.dart`); phone-camera publishing via `WhipPublisher`.
- Because the hosted backend runs `STREAMING=0`, these video URLs only resolve when a MediaMTX host is supplied at build time (`LIVE_HOST`, `LIVE_HLS_PORT`, `LIVE_SECURE`, `STREAM_KEY`).

---

## 12. Admin panel

- React + Vite in `admin/`, `base: '/admin/'`, built to `admin/dist`, served by Express static. Dev server on `:5173` proxies `/api` to `http://localhost:4000`.
- `api.js`: default base `https://ticker.acticossportsandevents.com` (`localStorage crikapp_admin_base`); `adminLogin(base, key)` calls `/api/admin/login`; `api(base, path, options)` adds `X-Admin-Key` from `localStorage crikapp_admin_key`; 401 triggers sign-out.
- Tabs (`App.jsx`): **Overview, Posts, Tickers, Overlays, Scoring, WhatsApp, Officials, Discovery, Badges, Matches, Users, Orders**.
  - **Overlays** (`Overlays.jsx`): upload ZIP, analyze/import via `POST /api/admin/overlays/import`, list packages and copy per-graphic OBS URLs / `/output/package/...`.
  - **Scoring** (`Scoring.jsx`): pick match, ball-by-ball scoring (runs, extras, wicket), undo, end innings, plus replay engine controls (start last ball/four/wicket, cancel, return live, settings for buffer/auto-highlight/timings).
  - **WhatsApp** (`WhatsApp.jsx`): QR connect/logout/restart, template editing, message log/retry, test send.
  - **Officials** (`Officials.jsx`): directory CRUD.
  - **Badges** (`Badges.jsx`): badge CRUD/preview, MVP weights, recalculate.
  - **Discovery** (`DiscoveryAnalytics.jsx`): impressions/conversion analytics.
- Styling: single `styles.css` (dark admin theme), icons in `icons.jsx`.

---

## 13. Overlay & graphics-package system

### 13.1 Built-in overlay (`backend/public/overlay/`)

- `index.html` + `overlay.js` + `overlay.css`: transparent OBS page with scorebar and ticker.
- URL parameters: `match=<id>` (pin match; otherwise `/api/live` most recent), `preview=1`, `speed`, `scale`, `theme` (`dark`/`light`), `barPos` (`top`/`bottom`), `tickerPos` (`above`/`top`), `bar=0`/`bug=0`, `ticker=0`, `accent=<hex>`, plus replay playback params (`loop`, `play`, `v`).
- Consumes SSE `/api/matches/:id/stream` (events `hello`, `ball`, `team-intro`, `team-intro-hide`); reconnect is automatic; polls `/api/live[/:id]` and `/api/tickers?match=` every 5 s as fallback and for the ticker.
- `setup.html`: builds overlay URL from `window.location.origin` (must be opened on the hosted domain to produce a hosted OBS URL).
- `controller.html` + `controller.js`: OBS controller for imported packages. Reads `slug` + `match` (or `graphic`/`output`), loads `/api/packages/:slug` manifest, creates two stacked iframes (persistent underlying graphic + active graphic) with `package-runtime.js`, listens to SSE (`graphic-control`, `replay-control`, `ball`…), maps phases to graphics, and posts cut-point messages back (`POST /api/replay/renderer`). Also handles legacy packages without replay graphics.
- Built-in overlay is served `no-store`; append `?v=N` to force OBS to reload.

### 13.2 Imported package pipeline (`packages.js`)

```text
ZIP (base64 dataUrl + filename) ──▶ POST /api/admin/overlays/import (admin)
  │  adm-zip extracts files; safePath blocks traversal; binary ext detection
  │  recognizes generic HTML/CSS/JS bundles, "Cricket Motion Studio" exports
  │  (cms manifest), and Neon-style ticker themes (importedManifest)
  ▼
graphics_packages (manifest JSONB: name, graphics[{key, name, file, behavior, duration}], theme…)
  + package_files (text) / package_assets (binary data URLs)
  ▼
served:
  GET /package-files/:slug/*        (HTML gets <script src="/package-runtime.js"> injected)
  GET /output/package/:slug[/:graphic]  → 302 to graphic file with query
  GET /:slug/:matchId               → 302 /overlay/controller.html?slug=&match=
```

### 13.3 `package-runtime.js` (bridge contract)

Injected into every package HTML page. It runs inside the OBS iframe and:

- receives the parent controller’s postMessage cues (`crikapp:graphic`, `crikapp:replay`) and drives the package’s exposed API (show/hide animations, replay IN/OUT, scoreboard data);
- exposes the active graphic key so live score updates target the visible graphic;
- forwards lifecycle/cut messages from the package renderer to the controller, which relays
  `cms:replay-switch` / `cms:live-switch` to `POST /api/replay/renderer`.

### 13.4 URL cheat sheet

| Want | URL |
|---|---|
| Built-in overlay auto | `https://<host>/overlay/` |
| Built-in overlay pinned | `https://<host>/overlay/?match=<id>` |
| Built-in short link | `https://<host>/builtin/<id>` |
| Package controller (OBS) | `https://<host>/overlay/controller.html?slug=<slug>&match=<id>` |
| Package short link | `https://<host>/<slug>/<id>` |
| Package single graphic | `https://<host>/output/package/<slug>/<graphic>?match=<id>` |
| Mode redirect | `https://<host>/output/obs/<id>` or `/output/live/<id>` |
| Overlay setup helper | `https://<host>/overlay/setup.html` |

---

## 14. Video replay engine & local bridge

> Deep operator setup (OBS scene checklist, vMix functions, generic HTTP contract) lives in
> `docs/REPLAY_ENGINE.md`. This section is the architecture summary.

### 14.1 Split of responsibilities

| Concern | Owner |
|---|---|
| Session state, phases, request IDs, idempotency, timeouts, watchdog | Backend `backend/src/replay/engine.js` |
| WebSocket transport + auth + heartbeat | `backend/src/replay/bridgeServer.js` |
| Actual replay clip load/play/switch commands | Venue bridge `bridge/src/drivers/*` |
| Replay IN/overlay/OUT graphics | Overlay package + controller |
| Exact cut point ack | Renderer emits `cms:replay-switch` / `cms:live-switch` → controller → `POST /api/replay/renderer` |
| Actual playback end + restore live scoreboard | Bridge reports end → engine → SSE `replay-status`/`replay-control` → controller shows scoreboard |

### 14.2 State machine (per match, one active session)

```text
idle ──start──▶ preparing ──prepared──▶ replay-in ──switch──▶ switching ──playing──▶ playing
                                                                                   │
                          ┌──────────────────── replay-out ◀── end/cancel ─────────┘
                          ▼
                      returning ──▶ live  (session archived; phase live)
   any phase ──error/timeout/bridge lost──▶ error or returning ──▶ live (emergency)
```

Phases list (`REPLAY_PHASES`): preparing, replay-in, switching, playing, replay-out,
returning, live, cancelled, error.

- One active replay per match; duplicate start → `409 REPLAY_BUSY`; `idempotencyKey` makes
  scorer retries safe.
- Engine offline (`REPLAY_REQUIRE_BRIDGE=1` and no bridge) → `REPLAY_ENGINE_OFFLINE` (503).
- Timeouts: prepare 15 s, play 12 s, hold 2.5 s, max replay 180 s; timings
  `switchInMs 1400`, `switchOutMs 800`, `overlayDelayMs 3200`, `outCompleteDelayMs 2600`.
- Bridge disconnect mid-replay → emergency live.
- Auto-highlight: scoring write path calls `replayEngine.noteDelivery(matchId, {eventType, ballId, seq})` for four/six/wicket only; dedupe by `ballId`; `autoHighlight` = `broadcast` (wait `autoDelayMs` 4500 then replay), `prepare` (save clip only), `off`. Clip metadata persisted to `replay_clips`; settings in `replay_settings` (single row `default`).
- SSE emissions: `replay-status` (phase/status/message/requestId/clip) and `replay-control`
  (`{phase: in|overlay|out|live, graphic, requestId, rendererToken}`).

### 14.3 Bridge protocol

- Endpoint: `wss://<api-host>/api/replay/bridge`, token via `x-bridge-token` header (preferred) or `?token=`.
- Server → bridge: `welcome {bridgeId, serverTime, settings, heartbeatMs}`, `ping`, and replay command messages (`prepare`, `switch-replay`, `play`, `switch-live`, `stop`, `save-highlight`, `cancel`, `return-live`).
- Bridge → server: `status {info: {engine, label, capabilities, host, version}, status {recording, bufferSeconds, phase, requestId, details}}`, `prepared`, `switched-replay`, `playing`, `switched-live`, `stopped`, `highlight-saved`, `pong`.
- Heartbeat: server pings every 15 s; a bridge with `lastSeenAt` older than 50 s is terminated.
- Bridge side (`bridge/src/`):
  - `BackendLink`: outbound WS, reconnect loop, heartbeat/pong.
  - `config.js`: env for backend URL, token, driver selection, buffer/pre/post-roll, clips dir, OBS/vMix/HTTP settings.
  - Drivers (`REPLAY_DRIVER`): `auto` tries OBS → vMix → HTTP → manual; explicit `obs`, `vmix`, `http`, `manual`, `sim`.
  - vMix end-of-playback can be signalled by calling the bridge’s local HTTP endpoint (`POST http://127.0.0.1:<BRIDGE_HTTP_PORT>/event/ended`) or falls back to duration.
  - Manual driver prints operator instructions (`MANUAL: …`) and acks after `MANUAL_ACK_MS`.

---

## 15. Live video streaming

### 15.1 Current state

- **Hosted backend has no video plane.** Render only exposes HTTP(S); `STREAMING=0` in
  `render.yaml`; the app ships with a fallback LAN host (`kServerHost = 192.168.1.170`).
- Local/VPS: `backend/src/streaming.js` spawns MediaMTX (`backend/bin/mediamtx(.exe)`) with
  `backend/streaming/mediamtx.yml` when `STREAMING != 0`.
- Endpoints (MediaMTX defaults): RTMP ingest `rtmp://<host>:1935/live` key `<streamKey>`;
  HLS `http(s)://<host>:8888/live/<key>/index.m3u8`; WebRTC/WHEP `http(s)://<host>:8889/live/<key>`;
  SRT 8890; control API 9997; WHIP ingest is used by the app’s phone-camera publisher.
- Flutter: `LiveSettings` builds the URLs; `stream_player_screen.dart` plays HLS via `video_player`; `whip_publisher.dart` publishes the phone camera over WHIP.
- VPS deployment kit in `backend/deploy/` (Caddy TLS, systemd units, `install.sh`, mediamtx config): single HTTPS origin with `/live/*` → 8888 and everything else → 5000, RTMP 1935 open.

```text
[DECISION: streaming-host]
Current:  No hosted video (Render STREAMING=0); local MediaMTX only.
Target:   (choose) A) stay LAN/venue-only
          B) own VPS with MediaMTX + Caddy (backend/deploy)
          C) managed provider (Mux / Cloudflare Stream / LiveKit) with app playback
Notes:
```

---

## 16. Social discovery

- **Model:** follow-only social layer (no friend requests). Users have a `cricket_profile`
  linking to a player/team, plus favourite teams, favourite players, interests, tournament
  interests, and group memberships.
- **Suggestion engine** (`discovery/scorer.js`, pure, unit-tested):
  - Signals: shared teams, mutual follows, shared interests, shared groups, shared
    favourite players, shared tournaments, same playing role, same city (only when
    `location_discovery` is on).
  - Each signal is a Jaccard similarity (mutual normalized as `min(mutual/10, 1)`).
  - Score = weighted average over **available** signals only (unavailable signals are
    excluded from the denominator).
  - Default weights (`scoring_weights.js`, override with env `DISCOVERY_WEIGHTS` JSON):
    `teams 20, mutual 20, interests 15, groups 15, players 10, tournaments 10, role 5, city 5`.
  - Outputs `similarity` (0–100), `similarityReliable`, and up to 3 human-readable `reasons`.
- **Serving** (`discovery.js`):
  - Categories: `for-you`, `people-you-may-know`, `cricket-fans`, `players`, `creators`,
    `communities`, `groups`, `trending`, `match-interest`.
  - Cursor pagination (base64url JSON cursor); 60 s in-process cache keyed by viewer +
    category + limit + cursor (max 400 entries, cleared on mutations/refresh).
  - Filters out self, blocked, muted, already-following, dismissed (with cooldown).
  - Privacy settings per user: `discoverable`, `location_discovery`, `dismissed_cooldown_days`.
  - Events/impressions recorded via `POST /discovery/events` for admin analytics
    (`GET /admin/discovery/analytics`).
  - Rate limit: 180 requests/min on social routes; all require JWT.
- **Profiles:** `GET/PATCH /me/cricket-profile`; `ensureUsername` generates usernames on
  register; public profile card `GET /users/:userId`; share page `/p/<handle>` is a static
  landing page (`share.html`).
- **Notifications:** created on follow etc.; `GET /notifications`, `POST /notifications/read`.

---

## 17. Tournaments, MVP & badges

### 17.1 Tournaments

- `tournaments` row captures setup: name, city, ground, organiser contact, dates, category,
  ball type, pitch type, match types, banner/logo URLs, team target, needs officials,
  rounds, groups (`{round, name, teams[]}`), heroes, sponsors.
- Routes: list/create/detail/patch/delete + `/tournaments/:id/mvp` (aggregated MVP across the
  tournament's matches).
- Matches join a tournament by **name string** (`matches.tournament`), which keeps legacy
  matches working but is a referential-integrity debt.
- App: `tournaments_screen`, `tournament_detail_screen` (standings/points table via
  `tournament_stats.dart`), `tournament_form_screen`, `tournament_groups_screen`.

### 17.2 MVP

- `mvp_config` stores tunable weights (seeded: batting run 1.0, four 0.5, six 1.0, SR pct
  0.08 capped 0.10, not-out 2.0; bowling wicket 20, dot 0.5, maiden 5, economy cap 10, 3W 5,
  5W 10, 10W 15; fielding catch 8, run-out 10, stumping 8; pressure weight 0.15).
- `mvp.js` computes per-player points from ball events and aggregates match/tournament MVP.
- `match_awards` stores computed awards; admin can read/update weights
  (`GET/PUT /admin/mvp/weights`) and recalculate (`POST /admin/mvp/recalculate`).
- Endpoints: `GET /matches/:id/mvp`, `GET /tournaments/:id/mvp`, `GET /matches/:id/awards`.
- App shows breakdown in `mvp_breakdown_sheet.dart`.

### 17.3 Badges

- Rule-driven: `rule_json = {metric, op, value, scope: "match"|"career"}` evaluated against
  per-match or career aggregates (e.g., runs ≥ 50 in a match, wickets ≥ 3, MVP ≥ 20,
  career runs ≥ 500).
- Awarded server-side by `awardMatch(matchId)` when a match completes on a server path.
- Endpoints: `GET /me/badges`, `GET /matches/:id/badges`, admin CRUD + preview.
- App: `badge_api.dart`, `achievement_badge.dart`.

---

## 18. Officials & WhatsApp notifications

- **Officials directory**: `officials` (name, normalized phone with country code, role,
  active, notes). Roles: scorer, umpire, referee, commentator, stream operator.
- **Assignment**: `POST /api/matches/:id/officials` takes a list of officials + template key
  + assigner; stores `match_officials` rows and queues WhatsApp messages with rendered
  template placeholders (`{{officialName}}, {{role}}, {{teamA}}, {{teamB}}, {{tournament}},
  {{matchId}}, {{date}}, {{venue}}, {{customMessage}}`).
- **WhatsApp transport**: unofficial WhatsApp Web multi-device via Baileys
  (`@whiskeysockets/baileys`). Credentials persisted in `whatsapp_auth` (survives restarts),
  QR generated by `POST /admin/whatsapp/connect` and displayed in the admin panel.
  Rate-limited queue (`WHATSAPP_SEND_DELAY_MS` default 1800 ms, daily limit default 200),
  status tracked in `whatsapp_messages`, retry endpoint available.
- Default templates seeded in migration 007 and rebranded by 008.
- Timezone for formatting defaults to `Asia/Kolkata`.

```text
[DECISION: whatsapp]
Current:  Baileys linked-number session managed from admin.
Target:   (choose) A) keep Baileys, accept ToS/ban risk
          B) WhatsApp Business Cloud API (official, needs template approval)
          C) drop WhatsApp, use SMS/email/push
Notes:
```

---

## 19. Infrastructure & deployment

### 19.1 Hosted environment (current)

| Piece | Detail |
|---|---|
| API host | Render free web service `actiscore`, `rootDir backend`, build `npm install`, start `npm start` (seed + server), health `/api/health`, Node 22 |
| Domain | `ticker.acticossportsandevents.com` — Cloudflare CNAME (proxy on, SSL/TLS Full strict) → Render |
| Keepalive | Cloudflare Worker `crikapp-keepalive`, cron `*/5 * * * *`, calls `https://actiscore.onrender.com/api/ping` directly (not the proxied domain) |
| Database | Supabase Postgres project `cikgutmxtqlnofyybkoh` (ap-southeast-2), transaction pooler :6543, SSL required; schema auto-initialized and migrated on every boot |
| Realtime | Supabase Realtime (`postgres_changes` on `matches`, `ball_events`); channel `crikapp-overlay`; REPLICA IDENTITY FULL |
| Admin | Static build `admin/dist` served from Express at `/admin` |
| Video | None hosted (`STREAMING=0`) |
| Replay bridge | Runs on the venue broadcast PC, connects outbound WSS to the API |

Notes:
- `render.yaml` comment says “Neon Postgres connection string” while `db.js`/`.env.example` say Supabase. The actual `DATABASE_URL` in `backend/.env` points at `aws-1-ap-southeast-2.pooler.supabase.com`. Treat the env value as the source of truth; update the stale comment when touching `render.yaml`.
- Free Render spins down after ~15 min idle; the keepalive Worker prevents that, but costs ~730 instance-hours/month against the 750-hour free cap — keep exactly one free web service in the workspace.
- Free Render CPU (0.1) is the main latency constraint; SSE stream is a long-lived connection through Cloudflare (works because compression is disabled and `X-Accel-Buffering: no`).

### 19.2 Local development

```powershell
# Backend (PORT from backend/.env, currently 5000; code default is 4000)
cd backend; npm install; npm run dev      # or npm start (runs seed first)
cd backend; npm test                      # node:test unit tests

# Admin
cd admin; npm install; npm run dev        # http://localhost:5173/admin/ (proxies /api → :4000)
cd admin; npm run build                   # outputs admin/dist served by backend

# Flutter
cd sports; flutter run
cd sports; flutter test
cd sports; flutter build apk --release --dart-define=API_BASE=https://ticker.acticossportsandevents.com

# Bridge (on broadcast PC)
cd bridge; npm install; copy .env.example .env; npm start; npm test
```

Local DB/Realtime creds come from `backend/.env` (not in git). For local MediaMTX set
`STREAMING=1`; for Render-like behavior set `STREAMING=0`, `WHATSAPP_ENABLED=0`.

### 19.3 VPS alternative (with video)

`backend/deploy/` contains a one-shot Ubuntu installer (`install.sh`), `Caddyfile` (`/live/*`
→ 8888, else → 5000), hardened `mediamtx.yml` (RTMP public :1935, HLS on 127.0.0.1:8888),
and systemd units for backend + MediaMTX. Requires DNS-only record (Cloudflare proxy cannot
carry RTMP) and open ports 80/443/1935 (+ WebRTC ports if used). See `backend/deploy/DEPLOY.md`.

### 19.4 Release / rollback model

- Backend deploys from GitHub `master` via Render auto-deploy. Migrations are additive and
  re-run on boot, so rollback is a Render redeploy of a previous commit.
- Admin `dist` is committed in the repo and served by the backend — rebuild before merging
  admin changes.
- Flutter APK is built and installed/distributed manually (Android package
  `com.actiscore.acticos`, version `1.0.0+4`); API base is compile-time.

---

## 20. Configuration reference

> Never put real secrets in this document. Mark which env vars are set in Render.

### 20.1 Backend (`backend/.env` / Render env)

| Variable | Default in code | Purpose |
|---|---|---|
| `DATABASE_URL` | required (exits if missing) | Postgres connection string (Supabase pooler :6543) |
| `PGSSL` / `PG_POOL` | `1` / `5` | SSL toggle / pool size |
| `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` | — | Realtime bridge auth (if missing, Realtime disabled with log) |
| `PORT` | `4000` (`.env` sets `5000`) | HTTP port |
| `JWT_SECRET` | `dev-secret-change-me` | User JWT signing (change in prod) |
| `ADMIN_KEY` | `admin123` | Admin key (change in prod) |
| `SYNC_KEY` | `cricket` | Shared scorer key used by the app (also baked into APK) |
| `STREAMING` | `1` (Render sets `0`) | Spawn MediaMTX child |
| `WHATSAPP_ENABLED`, `WHATSAPP_COUNTRY_CODE`, `WHATSAPP_SEND_DELAY_MS`, `WHATSAPP_DAILY_LIMIT`, `WHATSAPP_TIMEZONE`, `WHATSAPP_SESSION`, `WHATSAPP_LOG_LEVEL` | `1`, `91`, `1800`, `200`, `Asia/Kolkata`, `crikapp`, `silent` | Baileys behaviour |
| `REPLAY_BRIDGE_TOKEN` | `cricket-bridge` | Bridge WS auth (change in prod) |
| `REPLAY_REQUIRE_BRIDGE` | `1` | Live broadcast requires a connected bridge; `0` = graphics-only simulator |
| `REPLAY_BUFFER_SECONDS`, `REPLAY_PRE_ROLL_SECONDS`, `REPLAY_POST_ROLL_SECONDS`, `REPLAY_DEFAULT_SPEED`, `REPLAY_DEFAULT_CAMERA` | `30`, `6`, `2`, `1`, `auto` | Replay window/speed defaults |
| `REPLAY_AUTO_HIGHLIGHT`, `REPLAY_AUTO_DELAY_MS` | `broadcast`, `4500` | Auto replay on four/six/wicket |
| `REPLAY_SWITCH_IN_MS`, `REPLAY_SWITCH_OUT_MS`, `REPLAY_OVERLAY_DELAY_MS`, `REPLAY_OUT_DELAY_MS`, `REPLAY_HOLD_TIMEOUT_MS`, `REPLAY_PREPARE_TIMEOUT_MS`, `REPLAY_PLAY_TIMEOUT_MS`, `REPLAY_MAX_MS` | `1400`, `800`, `3200`, `2600`, `2500`, `15000`, `12000`, `180000` | Engine timings/watchdogs |
| `REPLAY_RESTORE_GRAPHIC` | `scoreboard` | Graphic restored after replay |
| `DISCOVERY_WEIGHTS` | built-in weights | JSON override of suggestion weights |
| `REPLAY_DEVICE_TOKEN_TTL` (WIP) | `2h` | Device token lifetime (uncommitted helper) |
| AI notes env | — | Optional enrichment in `match_notes.js` (see file) |

### 20.2 Bridge (`bridge/.env`)

`BACKEND_URL`, `REPLAY_BRIDGE_TOKEN`, `BRIDGE_NAME`, `REPLAY_DRIVER` (`auto|obs|vmix|http|manual|sim`),
`REPLAY_BUFFER_SECONDS`, `REPLAY_PRE_ROLL_SECONDS`, `REPLAY_POST_ROLL_SECONDS`,
`REPLAY_DEFAULT_SPEED`, `REPLAY_CLIPS_DIR`, `BRIDGE_HTTP_PORT`, `MANUAL_ACK_MS`,
`OBS_WS_URL`, `OBS_WS_PASSWORD`, `OBS_LIVE_SCENE`, `OBS_REPLAY_SCENE`,
`OBS_REPLAY_END_SCENE`, `OBS_REPLAY_SOURCE`, `OBS_CAMERA_SOURCE`, `OBS_GFX_SCENE`,
`OBS_GFX_URL`, `OBS_AUTO_SETUP`, OBS hotkey names and delays, `VMIX_API_URL`,
`VMIX_REPLAY_CHANNEL`, `VMIX_GFX_INPUT`, `VMIX_GFX_OVERLAY`, `VMIX_*_FUNCTION`,
`VMIX_STATUS_POLL_MS`, `VMIX_END_FALLBACK`, `HTTP_*_URL`, `HTTP_HEADERS_JSON`,
`HTTP_STATUS_POLL_MS`. Full list with defaults in `bridge/src/config.js` and `docs/REPLAY_ENGINE.md`.

### 20.3 Cloudflare Worker (`cloudflare/keepalive/wrangler.toml`)

| Key | Value |
|---|---|
| `name` | `crikapp-keepalive` |
| cron | `*/5 * * * *` |
| `BACKEND_URL` | `https://actiscore.onrender.com` |

### 20.4 Flutter build defines (`--dart-define`)

| Define | Default | Purpose |
|---|---|---|
| `API_BASE` | `https://ticker.acticossportsandevents.com` | API origin |
| `PUBLIC_BASE` | same as API base | Share/invite link origin |
| `SYNC_KEY` | `cricket` | Shared scorer key sent as `x-sync-key` |
| `LIVE_HOST`, `LIVE_RTMP_PORT`, `LIVE_HLS_PORT`, `LIVE_WEBRTC_PORT`, `LIVE_SECURE`, `STREAM_KEY` | `192.168.1.170`, `1935`, `8888`, `8889`, `false`, `cricket` | Optional LAN/VPS video |

---

## 21. Non-functional behavior, testing, known issues

### 21.1 Performance & reliability characteristics

- **Single instance only:** SSE client registry, discovery cache, replay sessions, WhatsApp socket, and replay bridge sockets are all in-memory. Scaling Render beyond one instance would split SSE clients from writers and break replay/bridge routing.
- **DB:** small pool (5) against Supabase transaction pooler; every `liveView` runs several sequential queries (`inningsOf`, `eventsOf`, `playerNames`, `teamById`, …) plus a full `players` scan in `playerNames()` — fine at current scale, a hot spot at larger scale.
- **Hot path:** `/api/match` per ball does: quick view + broadcast, prior-event query, transaction with team/player upserts (first push), match upsert, innings insert, bulk event upsert, delete-missing, `match_players` replace, full `liveView`, broadcast, replay hook. It is intentionally “whole snapshot in, delta write out”.
- **Cold start:** Render free spin-down avoided by Worker; client still has 75 s health probe and 60 s snapshot timeout, plus 2×10 s push retries.
- **24 MB** per ZIP import encoded inside a 40 mb JSON body; package files stored in Postgres as text/data URLs (simple, but heavy on DB storage).
- **No structured logging/metrics/alerting** (console logs only), no request IDs except replay.

### 21.2 Test coverage

| Suite | Location | Command | Covers |
|---|---|---|---|
| Backend unit | `backend/test/` | `cd backend && npm test` | discovery scorer, MVP, overlay stats, replay engine |
| Bridge unit | `bridge/test/` | `cd bridge && npm test` | OBS WS request sequences (fake OBS), vMix HTTP calls (fake vMix) |
| Flutter | `sports/test/` | `cd sports && flutter test` | scoring engine, login, home/cricket/discover/tournament/profile/performance screens, OBS overlay/ticker, replay + MVP widgets, flows |

Missing: API integration tests against Postgres, SSE end-to-end test, RLS/security tests, admin UI tests, real-device OBS acceptance script is manual (`docs/REPLAY_ENGINE.md` §Testing).

### 21.3 Uncommitted working-tree changes at time of writing

| File | Change |
|---|---|
| `backend/migrations/010_broadcast_devices.sql` | New tables: `broadcast_devices`, `broadcast_pairing_codes`, `broadcast_audit` |
| `backend/src/db.js` | Runs `010_broadcast_devices.sql` at boot |
| `backend/src/auth.js` | Adds `DEVICE_TOKEN_TTL`, `signDeviceToken`, `verifyDeviceToken`, `newRefreshToken`, `hashToken` |
| `backend/src/replay/engine.js` | Minor edit (1 line) — review before relying on it |

This is the beginning of the **broadcast device pairing** feature (desktop “ActiScore Broadcast Connect” pairs with a 6-digit code from the scorer and receives a short-lived match-scoped device token). No routes or UI are wired yet.

### 21.4 Known issues & technical debt

| # | Issue | Severity | Suggested resolution |
|---|---|---|---|
| 1 | Sync key is embedded in APK and grants write access to any match/catalog | High | Replace with per-user/device auth (§10.4, §23 #1) |
| 2 | Default secrets in code (`JWT_SECRET`, `ADMIN_KEY`, `SYNC_KEY`, bridge token) | High | Fail boot in production if defaults are in use |
| 3 | RLS off + broad grants; Supabase anon key would expose data | High | Keep keys server-side / enable RLS |
| 4 | No ownership/concurrency on matches; app snapshot can overwrite admin scoring | High | Single-scorer authority token / version column / device binding |
| 5 | `sports` app community/store/looking screens use local `SocialStore` instead of `/api/posts`, `/api/products`, `/api/orders` | Medium | Migrate screens to API clients |
| 6 | Ticker updates only by 5 s polling in overlay | Medium | Push `ticker` event over SSE or add to `ball` payload |
| 7 | Discovery/SSE/replay state is single-instance only | Medium | Sticky sessions or move fan-out to Postgres LISTEN/NOTIFY / Realtime |
| 8 | `matches.tournament` is a name string | Medium | Add `tournament_id` and backfill |
| 9 | No FK constraints on core tables; manual cascades | Medium | Add FKs with `ON DELETE` rules |
| 10 | Tournament PATCH/DELETE allow any JWT user when `created_by` is NULL (older rows); no admin override path | Medium | Backfill `created_by`, treat NULL as admin-only, add tests |
| 11 | Port mismatch: code default 4000, `.env` 5000, admin dev proxy 4000 | Low | Pick one and align |
| 12 | Stale docs: `PROJECT_BRIEF.md`/`PLAN.md`/`sports/README.md` describe SQLite/local-first and no auth | Low | Keep them marked historical or update |
| 13 | `render.yaml` comment says Neon, code says Supabase | Low | Fix comment |
| 14 | Vite dev proxy port, admin key in localStorage, app JWT in SharedPreferences | Low–Med | Secure storage / env-configurable |
| 15 | `/state` returns entire DB on every app launch | Medium (scale) | Incremental/versioned sync endpoint |
| 16 | Match notes may call external AI depending on env | Low | Verify provider config/limits |
| 17 | Route packages iterate `datetime`-ish raw rows with mixed snake/camel casing | Low | Normalise response shapes over time |
| 18 | WhatsApp via Baileys is unofficial | Medium | Decide official API vs risk (§23 #7) |
| 19 | No streaming on hosted deploy; app falls back to LAN IP | Medium | Decide video host (§23 #5) |
| 20 | Replay clips are metadata only (no stored video) | Low | Accept or add FFmpeg clip path |

---

## 22. Glossary

| Term | Meaning |
|---|---|
| Snapshot | Full JSON document of one match (match, teams, players, innings, events, matchPlayers) posted by the app after each ball |
| Live view | Server-built payload (`liveView`) consumed by overlays, live strips and admin |
| Quick view | `snapshotView` built straight from the snapshot for the optimistic SSE push |
| Package | ZIP-imported overlay graphic bundle stored in Postgres |
| Controller | `/overlay/controller.html` page that hosts package iframes and reacts to SSE control events |
| Bridge | Local Node process at the venue that executes replay commands for OBS/vMix/HTTP/manual |
| Session | One replay request tracked by the backend engine, with requestId and rendererToken |
| Sync key | Shared secret (`x-sync-key`) used by the Flutter scorer for writes |
| Device token (WIP) | Short-lived JWT bound to a paired broadcast device + match |
| Keepalive | Cloudflare Worker cron that pings the Render origin so it does not spin down |
| Circle/community | Group entity (`cricket_groups`) in discovery |

---

## 23. Open decisions (your call)

Fill the **Your call** column (A/B/C or a short instruction). Anything marked `TODO`
should be answered before implementation starts.

| # | Decision | Current | Options | Your call / notes |
|---|---|---|---|---|
| 1 | **Write auth model** | Sync key + optional JWT | A) keep sync key, B) JWT + ownership + RLS everywhere, C) device pairing codes (§21.3) | TODO |
| 2 | **Match write protocol** | Full snapshot `POST /api/match` | A) keep snapshot, B) incremental `balls` + server-side engine, C) snapshot + per-match authority token/version | TODO |
| 3 | **Concurrency** | Last writer wins (app and admin can both score) | A) single scorer token per match, B) optimistic version/409, C) real-time collaborative | TODO |
| 4 | **Realtime transport** | Backend SSE + Supabase Realtime server bridge | A) keep, B) direct Supabase Realtime in app/overlay, C) WebSocket gateway | TODO |
| 5 | **Streaming host** | None hosted (LAN only) | A) LAN only, B) own VPS (MediaMTX + Caddy), C) managed provider | TODO |
| 6 | **Offline behavior** | None; scoring fails if API unreachable | A) strict online, B) in-memory queue + retry, C) offline store + sync | TODO |
| 7 | **WhatsApp** | Baileys linked session | A) keep, B) official Cloud API, C) replace with SMS/email/push | TODO |
| 8 | **Broadcast device pairing** | Migration 010 + token helpers only (WIP) | A) finish pairing API + desktop bridge auth, B) drop tables/helpers, C) defer | TODO |
| 9 | **Community/store backend** | App uses local `SocialStore`; server has `/api/posts`, `/api/products`, `/api/orders` | A) switch app to server APIs, B) delete server tables/routes, C) leave | TODO |
| 10 | **Tournament↔match link** | String name | A) add `tournament_id` FK, B) keep string | TODO |
| 11 | **Discovery feed** | Weighted Jaccard over available signals | A) keep, B) add recency/activity decay, C) learn from events | TODO |
| 12 | **Data cleanup** | No FKs, mixed casing, no OpenAPI | A) normalise API + FKs + OpenAPI, B) leave | TODO |

---

## 24. Target roadmap (editable)

Ordered suggestion; reorder or rewrite freely.

### Phase 0 — Decisions & guardrails
- [ ] Answer §23 decisions 1–4, 8.
- [ ] Remove default-secret fallbacks in production boot; align ports; fix stale docs/comments.
- [ ] Add API integration tests (health, snapshot, SSE, manual scoring) and a CI script.

### Phase 1 — Auth & ownership
- [ ] Decide auth model; add ownership columns (`teams.owner_user_id`, `matches.created_by`) and enforce on writes.
- [ ] Secure token storage in the app; rate-limit login/register.
- [ ] Enable RLS (or lock Supabase anon access fully) — keep service role server-side only.

### Phase 2 — Scoring integrity
- [ ] Single-scorer authority per match (token/device binding or version column); reject stale snapshots with 409.
- [ ] Finish or remove broadcast device pairing (migration 010, `auth.js` helpers, desktop bridge).
- [ ] Push ticker lines over SSE; make overlay fully event-driven with polling fallback only.
- [ ] Complete server-side parity for scoring rules (initials/retired hurt edge cases, run-out fielder).

### Phase 3 — Client & admin polish
- [ ] Move Community/Looking/Store from `SocialStore` to server APIs (if §23 #9 = A).
- [ ] Incremental state sync (`/api/state?since=`) instead of full DB download.
- [ ] Replace `matches.tournament` string with `tournament_id` (if §23 #10 = A).

### Phase 4 — Broadcast & video
- [ ] Finish replay acceptance on venue PC; add clip storage if needed.
- [ ] If §23 #5 = VPS/managed: deploy MediaMTX via `backend/deploy/`, wire `LIVE_*` defines, secure stream keys.
- [ ] Add highlight gallery (replay clips → app).

### Phase 5 — Growth features
- [ ] Discovery analytics dashboards; recommendation tuning.
- [ ] Notifications push (FCM) for follows/match events.
- [ ] MVP/badge real-time updates and richer career stats.

---

## 25. Change log & notes

> Put dated notes here before handing the document back. Example:
> `2026-12-20 — Decided §23 #1 = B; target RLS for phase 1; keep sync key only for legacy APK until v1.2.`

| Date | Author | Section(s) | Note |
|---|---|---|---|
| 2026-12-15 | agent | all | Initial system design written from the repository at `9c1738e` + uncommitted changes. |

### My notes / TODO

- TODO:
