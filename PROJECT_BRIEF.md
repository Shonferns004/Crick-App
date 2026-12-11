# ActiScore — Project Brief & Architecture

> Give this document to an LLM/architect to produce an implementation plan.
> It describes the current working prototype and the target state.

---

## 1. Product summary

ActiScore is a cricket scoring and streaming product with three clients:

1. **Flutter Android app** (`sports/`) — teams, players, match setup, ball-by-ball scoring, scorecards, stats, community, store, watch/live streaming.
2. **Admin panel** (`admin/`, React + Vite) — users, matches, posts, tickers, store orders, ZIP overlay importer and match scoring.
3. **OBS overlays** (`backend/public/overlay/` + imported packages) — transparent scorebar, ticker and imported Neon Strike graphics.

A Node/Express API (`backend/`) owns auth, data, scoring snapshots, live scores, the overlay, and streaming integration.

**Current backend URL:** `https://ticker.acticossportsandevents.com`  
**Current overlay URL:** `https://ticker.acticossportsandevents.com/overlay/`  
**Overlay setup page:** `https://ticker.acticossportsandevents.com/overlay/setup.html`

---

## 2. Target architecture

```
┌──────────────────────┐        HTTPS/JSON        ┌─────────────────────────┐
│ Flutter Android app  │ ───────────────────────▶ │  Node/Express API       │
│ sports/              │ ◀─────────────────────── │  Render: actiscore      │
│                      │                          │                         │
│ scoring engine       │                          │  /api/match   (write)   │
│ match controller     │                          │  /api/catalog (write)   │
│ auth/session (TBD)   │                          │  /api/live    (read)    │
└──────────┬───────────┘                          │  /api/teams   (read)    │
           │                                      │  /api/matches (read)    │
           │ Supabase JS/HTTP (target)            │  /api/tickers, etc.     │
           ▼                                      └───────┬─────────┬───────┘
┌──────────────────────┐                                  │         │
│ Supabase             │ ◀─────────── pg / SQL ───────────┘         │
│ Postgres + Realtime  │                                            │
│ ap-southeast-2       │                                            │
└──────────┬───────────┘                                            │
           │ Realtime (postgres_changes)                            │
           ▼                                                        │
┌──────────────────────┐        SSE /api/matches/:id/stream         │
│ Node Realtime bridge │ ───────────────────────────────────────────┘
│ (in same API)        │
└──────────┬───────────┘
           │ Server-Sent Events
           ▼
┌──────────────────────┐
│ OBS Browser Source   │
│ /overlay/            │
└──────────────────────┘

Streaming (current):
OBS ──RTMP──▶ MediaMTX (local/LAN) ──HLS/WebRTC──▶ Flutter watch player
Render cannot host RTMP/HLS today.
```

### Current realtime path (working)

1. Flutter taps a ball → local scoring engine updates → `MatchApi.push()` sends a full match snapshot to `POST /api/match`.
2. API immediately builds an optimistic overlay payload from the snapshot and broadcasts it over SSE (`/api/matches/:id/stream`).
3. API persists the snapshot to Supabase with batched writes.
4. Supabase Realtime emits `matches` / `ball_events` changes; the Node bridge forwards them to the same SSE stream (covers writes from admin/SQL).
5. Overlay receives SSE and repaints the scorebar instantly.

---

## 3. Repository layout

```
cricket_app/
├── backend/                 Node 22 + Express 4 API, Supabase/Postgres, overlay, seed
│   ├── src/
│   │   ├── index.js         Express bootstrap, static admin/overlay, Realtime start
│   │   ├── routes.js        All API routes, liveView, snapshotView, Realtime bridge
│   │   ├── db.js            pg Pool, schema/init, publication + grants
│   │   ├── auth.js          JWT auth, admin key
│   │   ├── score.js         Innings replay (runs, wickets, overs, target)
│   │   ├── overlaystats.js  Batters/bowlers/this-over/partnership
│   │   ├── streaming.js     MediaMTX process management
│   │   ├── seed.js          Demo user/teams/match/posts/products/tickers
│   │   └── env.js           Minimal .env loader
│   ├── public/overlay/      index.html, overlay.css, overlay.js, setup.html
│   ├── deploy/              Caddy, systemd, deployment notes
│   └── bin/                 MediaMTX binary/config
├── admin/                   React + Vite admin panel (served at /admin)
│   ├── src/App.jsx
│   ├── src/Overlays.jsx     ZIP overlay importer + OBS URLs
│   ├── src/Scoring.jsx      Manual match scoring
│   └── src/api.js
├── sports/                  Flutter Android app
│   ├── lib/
│   │   ├── data/            models, repository, SQLite, API client, match API
│   │   ├── domain/          scoring engine, live score, highlights
│   │   ├── state/           app state, match controller, WHIP publisher
│   │   └── ui/              screens, theme, widgets, skeletons, animations
│   ├── android/
│   └── server/              MediaMTX docker/readme
├── render.yaml              Render web service blueprint
└── PLAN.md                  Deployment plan (Cloudflare tunnel, Windows server)
```

---

## 4. Tech stack

| Layer | Technology |
|---|---|
| Mobile | Flutter (Dart), Android package `com.actiscore.acticos` |
| Mobile persistence (current) | `sqflite` local SQLite (`cricket_app.db`) |
| API | Node 22, Express 4, `pg`, `@supabase/supabase-js`, `bcryptjs`, `jsonwebtoken`, `cors` |
| Database | Supabase Postgres, project `cikgutmxtqlnofyybkoh`, region `ap-southeast-2` |
| Realtime | Supabase Realtime `postgres_changes` + Node SSE bridge |
| Admin | React + Vite, served from `admin/dist` at `/admin` |
| Overlay | Vanilla HTML/CSS/JS, OBS Browser Source, SSE |
| Streaming | MediaMTX (RTMP 1935, HLS 8888, WebRTC 8889) |
| Hosting | Render web service `actiscore` (auto-deploy from GitHub `master`), custom domain `ticker.acticossportsandevents.com` |

---

## 5. Database schema (Supabase)

```
users(id text pk, name, email unique, password_hash, role, created_at)
teams(id text pk, name, short_name, color bigint, created_at)
players(id text pk, name, team_id, role, created_at)
matches(id text pk, team_a_id, team_b_id, overs, venue, status,
        result_text, created_at, updated_at)
innings(id text pk, match_id, number, batting_team_id, bowling_team_id, target)
ball_events(id text pk, innings_id, seq, batter_id, non_striker_id, bowler_id,
            runs_bat, extra_runs, extra_type, is_wicket, wicket_type, created_at)
posts(id text pk, kind, author, title, body, tag, likes, hidden, created_at)
products(id text pk, name, category, price, icon)
orders(id text pk, user_id, total, items_json, created_at)
tickers(id text pk, text, kind, active, sort_order, created_at)
graphics_packages(id text pk, name, slug, version, description, status, manifest, created_at, updated_at)
package_files(package_id, path, kind, content, updated_at)
package_assets(id text pk, package_id, path, name, mime, data_url, size, created_at)
```

### Realtime configuration (already applied)

- `matches` and `ball_events` are in the `supabase_realtime` publication.
- `REPLICA IDENTITY FULL` on both.
- `SELECT` granted to `anon`, `authenticated`, `service_role`.
- Backend uses `SUPABASE_URL` + `SUPABASE_SERVICE_ROLE_KEY` to subscribe and forward to SSE.

### Schema gaps for a truly online app

The Flutter models/tables have fields the server does not yet store:

- `matches.toss_winner_id`, `matches.toss_decision`, `matches.completed_at`
- `ball_events.dismissed_player_id`, `ball_events.fielder_id`
- `match_players` table: `match_id`, `team_id`, `player_id`, `batting_order`
- Players: `batting_style`, `bowling_style` (currently defaulted in Dart)
- Optional: `teams.owner_user_id`, `matches.created_by`, RLS policies

---

## 6. API surface (current)

### Public / app

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/health` | DB health |
| POST | `/api/auth/register` | Register |
| POST | `/api/auth/login` | Login (returns JWT) |
| GET | `/api/me` | Current user (JWT) |
| GET | `/api/teams` | Teams + players |
| POST | `/api/teams` | Create team (JWT) |
| GET | `/api/matches` | All matches as live views |
| GET | `/api/live` | Live matches (overlay/strip) |
| GET | `/api/live/:id` | One live match |
| GET | `/api/matches/:id` | Match + innings + events + scores |
| POST | `/api/matches` | Create match (JWT) |
| GET | `/api/matches/:id/stream` | SSE live updates |
| POST | `/api/matches/:id/balls` | Append delivery (JWT) |
| POST | `/api/match` | Full snapshot upsert used by app (`x-sync-key`) |
| POST | `/api/catalog` | Teams/players upsert (`x-sync-key`) |
| GET | `/api/posts` | Community posts |
| POST | `/api/posts` | Create post (JWT) |
| POST | `/api/posts/:id/like` | Like post |
| GET | `/api/tickers` | Admin tickers + live-match score line |
| GET | `/api/packages` | Published imported overlays |
| GET | `/api/products` | Store products |
| POST | `/api/orders` | Place order (JWT) |

### Admin (JWT admin / `x-admin-key`)

`/api/admin/login`, `/overview`, `/users`, `/posts`, `/tickers`, `/matches`, `/orders`, `/overlays` (GET/import/DELETE).

### Auth model

- Users: JWT (`Authorization: Bearer …`).
- App writes: shared `x-sync-key` (`SYNC_KEY`, default `cricket`).
- Admin: `ADMIN_KEY` / admin JWT.
- **The Flutter app currently has no login and no JWT**; it uses the shared sync key.

---

## 7. Flutter app architecture (current)

```
lib/
├── main.dart                 AppState + CricketRepository + MatchApi.bootstrap()
├── app.dart                  MaterialApp, single theme, system UI
├── data/
│   ├── api.dart              Render-only API base, paths, streaming constants
│   ├── api_client.dart       HTTP: live(), tickers(), saveMatch(), saveCatalog()
│   ├── database.dart         sqflite schema (LOCAL)
│   ├── repository.dart       CricketRepository (LOCAL SQLite CRUD)
│   ├── models.dart           Team, Player, Match, Innings, BallEvent, MatchPlayer
│   ├── match_api.dart        MatchApi: push snapshot/catalog, retries, bootstrap
│   ├── live_settings.dart    MediaMTX host/ports
│   └── social_store.dart     Local social/profile helpers
├── domain/
│   ├── scoring_engine.dart   Pure ball-by-ball innings replay
│   ├── live_score.dart       Score display model
│   └── highlights.dart       Highlight derivation
├── state/
│   ├── app_state.dart        Profile, Pro flag, backend revision
│   ├── match_controller.dart Scoring controller; schedules MatchApi push per ball
│   └── whip_publisher.dart   WebRTC WHIP publishing
└── ui/
    ├── home_shell.dart       Floating icon nav: Home, Watch, Cricket, Community, Store
    ├── home_screen.dart      Home, ticker, search, cards, profile/plus modals
    ├── watch_screen.dart     Streaming feed; stream_player_screen.dart (HLS)
    ├── cricket_screen.dart   Live / matches / board
    ├── community_screen.dart Feed / Looking / Groups
    ├── teams_screen.dart     Teams + players (local writes, catalog push)
    ├── match_setup_screen.dart New match; requires 2 players per team
    ├── scoring_screen.dart   Ball-by-ball scoring UI
    ├── scorecard_screen.dart Scorecard
    ├── matches_screen.dart   Match list + filters
    ├── stats_screen.dart, search_screen.dart, store_screen.dart
    ├── tournaments_screen.dart, looking_screen.dart, go_live_screen.dart
    ├── live_strip.dart       Remote live strip (`/api/live`)
    ├── ticker_strip.dart     Ticker (`/api/tickers` + live merge)
    ├── skeletons.dart        Content-shaped skeleton loaders
    ├── staggered.dart        Viewport fade-in-up entrance
    ├── theme.dart            Single dark theme (charcoal/graphite/grey cards, lime)
    └── widgets.dart          MatchCard, LiveMatchCard, TeamBadge, Pill, PulseDot
```

### Current app data flow

- Teams/players/matches/innings/events are written to **local SQLite** first.
- `MatchApi.push()` sends a full snapshot to `/api/match` after every ball.
- `MatchApi.pushCatalog()` sends teams/players to `/api/catalog` on startup and after team/player saves.
- Reads (home, matches, teams, stats, scoring) come from **local SQLite**.
- This means the app works offline, but the local DB is still the source of truth — the target is to remove it.

---

## 8. Overlay behavior

- `overlay.js` reads:
  - `?match=<id>` → pin a match
  - otherwise `/api/live` → most recently scored live match
- Scorebar and ticker are separate:
  - Scorebar updates over **SSE** (instant).
  - Ticker items come from `/api/tickers` (polled every 5 s; server prepends the live score line).
- `setup.html` builds the overlay URL from `window.location.origin`; opening it on `localhost:5000` produces a localhost overlay URL.
- Overlay is served with `Cache-Control: no-store`; use `?v=2` to force OBS to reload.

---

## 9. Current state / known issues

1. **App is local-first.** SQLite (`cricket_app.db`) still stores everything; Supabase is updated by snapshots. User wants online-only, no local DB.
2. **No app authentication.** App writes use a shared sync key; no per-user ownership/RLS.
3. **Match setup gate.** A match cannot start until both teams have ≥2 players. Teams `Itna` / `Mumbai` were created with 0 players, so no match row was created until players were added.
4. **Streaming host is LAN-only.** `kServerHost` defaults to a local IP; Render cannot host RTMP/HLS (`STREAMING=0`). Hosted video needs a separate media server/domain.
5. **Supabase pooling.** Transaction pooler on port 6543 is used; session pooler (5432) hit the 15-client limit.
6. **Schema gaps** listed in §5; server does not yet store toss, match squad, dismissed/fielder, player styles.
7. **RLS is off.** Public read grants are used for Realtime. Target design should add RLS/auth.
8. **Ticker latency** (5 s) is separate from scorebar latency (SSE).
9. **Render cold starts** on the free tier can be ~30–60 s; API client timeouts/retries were raised, but startup calls can still be slow.
10. **Overlay setup confusion:** must open the hosted setup page to get a hosted overlay URL.

---

## 10. Target requirements for the plan

- **Online-only app:** no local SQLite persistence; teams, players, matches, squads, ball events, and scorecards read/write through the API to Supabase.
- **Supabase Realtime** must be part of the live-update design (already enabled).
- **Instant overlay:** scorebar should update in well under 1 second after a ball; preserve the current optimistic SSE fast path.
- **No offline creation:** if the API is unreachable, creating teams/matches/scoring should show a clear error, not silently store locally.
- **Auth:** decide between (a) JWT login in the app with user-owned data, or (b) device/sync-key model for a single scorer. Plan RLS if JWT.
- **Keep:** Flutter Android app, React admin, OBS overlay, MediaMTX streaming.
- **Budget:** free tiers (Render free web service, Supabase free).
- **Do not break:** existing live match `Itna vs Mumbai`, overlay SSE, admin panel.

---

## 11. What the planner should produce

A phased, concrete implementation plan covering:

1. **Data model migration** — add `match_players`, toss/completed fields, dismissed/fielder columns, player styles; write Supabase migrations and backfill.
2. **API redesign** — CRUD endpoints for teams/players/matches/squads/balls, consistent camelCase responses, validation, auth, idempotency, optimistic concurrency.
3. **Flutter refactor** — replace `CricketRepository` SQLite implementation with an online repository (or hybrid cache), update `MatchController`, remove `sqflite`, handle loading/errors/retries, keep scoring responsive.
4. **Realtime design** — Supabase Realtime subscriptions in app/overlay or backend bridge; SSE fallback; reconnect/backoff; ticker updates.
5. **Auth/security** — JWT or device identity, RLS policies, secrets management, rate limits, sync-key removal.
6. **Streaming plan** — hosted RTMP/HLS/WebRTC options (own VPS, Cloudflare, Mux, etc.) and app URL config.
7. **Deployment** — Render/Supabase envs, migrations, seed, health checks, rollback, free-tier constraints.
8. **Testing** — unit tests for scoring/engine/API, integration tests for snapshot/realtime, manual OBS/Android test script.
9. **Migration path** — how to move existing local teams/matches to Supabase once, then delete local DB.
10. **Risks/trade-offs** — latency, offline behavior, data ownership, costs, RLS, pooler limits.

---

## 12. Environment variables (no secrets in this doc)

Backend / Render:

```
DATABASE_URL=postgresql://...@aws-1-ap-southeast-2.pooler.supabase.com:6543/postgres
SUPABASE_URL=https://<project-ref>.supabase.co
SUPABASE_SERVICE_ROLE_KEY=<secret>
JWT_SECRET=<secret>
ADMIN_KEY=<secret>
SYNC_KEY=<shared key>
PORT=5000
STREAMING=0   # Render cannot host MediaMTX
```

Flutter build:

```
API_BASE overrides the default; kApiCandidates = [https://ticker.acticossportsandevents.com]
LIVE_HOST is unused: the app has no live video (STREAMING=0 on Render).
```

---

## 13. Key decisions the planner must make

1. **Auth model:** JWT login vs single-scorer sync key. This determines RLS and schema ownership.
2. **Online-only vs offline cache:** the user wants no local DB; confirm scoring behavior when the network drops mid-match.
3. **Realtime path:** Supabase Realtime → backend SSE bridge (current) vs direct Supabase Realtime in app/overlay. Current bridge keeps keys server-side.
4. **Ball write API:** full snapshot (`/api/match`) vs incremental ball endpoint (`/api/matches/:id/balls`). Snapshot is simple but sends history; incremental is cleaner for online-only.
5. **Streaming host:** where RTMP/HLS/WebRTC will run and how the app discovers it.
6. **Multi-tenancy:** one global scorer vs many users/teams; affects RLS and admin.
```
