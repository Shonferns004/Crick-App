# Cricket Scorer

An original, offline-first cricket scoring app built with Flutter. No account, no
backend, no ads. Every match lives in a local SQLite database and the scorecard is
derived by replaying the ball log — the same architecture the reference app uses,
written from scratch.

## What works today

| Area | Status |
| --- | --- |
| Five-tab shell: Home · Looking · Cricket · Community · Store | Working |
| Teams, squads, player roles/styles | Working |
| Match setup: teams, overs, venue, toss | Working |
| Ball-by-ball scoring (0-6, wide, no-ball, byes, leg byes) | Working |
| Wicket types incl. run-out dismissed batter choice | Working |
| Strike rotation, over tracking, new-bowler flow | Working |
| Undo last ball | Working |
| Full scorecard: batting, bowling, extras, FOW | Working |
| Commentary feed | Working |
| Insights: runs-per-over chart, CRR/RRR, boundaries | Working |
| Local leaderboard (runs, wickets, sixes) | Working |
| Innings break, target, result margin in words | Working |
| Community feed + groups, post/like | Working (local) |
| Looking For board with player/team/umpire/scorer/ground tags | Working (local) |
| Store: catalogue, cart, checkout | Working (demo checkout) |
| Go Live: OBS/RTMP ingest, credentials, HLS preview, watch URL | Working |
| Five themes: Classic, Retro, Heritage, Classic Dot, Blue Edge | Working |
| Animated live score + pulsing live indicators | Working |
| Highlights: ranked boundaries/wickets/milestones/collapses | Working (on-device rules) |
| Sync, real payments, phone-camera RTMP encoder | Not started — deliberately |

## Architecture
```
lib/
  main.dart                 bootstrap
  app.dart                  MaterialApp + theme mode
  data/
    models.dart             pure domain models, toMap/fromMap
    database.dart           SQLite schema (6 tables)
    repository.dart         all persistence + leaderboard aggregation
  domain/
    scoring_engine.dart     pure, deterministic match engine
  state/
    app_state.dart          theme, profile, Pro flag (SharedPreferences)
    match_controller.dart   live match orchestration
  ui/                       screens + shared widgets
test/
  scoring_engine_test.dart  7 engine tests
```

Two decisions shape everything:

1. **The engine is pure.** `ScoringEngine.compute(innings, order, events, overs)`
   returns the entire scorecard. No state is mutated in place, so undo is
   `delete last event + recompute`, and every stat is unit testable.
2. **Derived, never stored.** Runs, wickets, strike rate, economy, FOW and
   partnerships are all computed from `ball_events`. There is no way for the
   scoreboard to disagree with the ball log.

### Data model

`teams` → `players` → `matches` → `innings` → `ball_events`, plus a
`match_players` table that pins each match's squad and batting order. That also
means a player's career stats survive team edits.

### Engine rules implemented

- Legal delivery = anything except wide and no-ball.
- Wide/no-ball add extras and do not count as a ball faced (wide) or legal ball.
- Byes, leg byes and penalty runs are not charged to the bowler.
- Strike swaps on an odd number of runs, again at the end of an over.
- Wicket: incoming batter takes the dismissed batter's end; only wicket types
  that credit the bowler increment the bowler's tally.
- Innings ends on overs, all out (n-1), or target reached.
- Result margin expressed the way a scorecard would ("won by 4 wickets",
  "won by 12 runs", "Match tied").

## Run it

```powershell
cd C:\Users\Shon\Desktop\pro\cricket_app
flutter run                 # emulator is Medium_Phone_API_36.1
flutter test                # engine tests
flutter build apk --release # build\app\outputs\flutter-apk\app-release.apk
```

## Roadmap

Ordered by value per week of work:

1. **Batting order editor** — drag to reorder the XI instead of list order.
2. **Partnership and Manhattan detail** — already computed, needs charts.
3. **Match export/import** — JSON file, so a match can move between phones.
4. **Sync layer** — REST + auth, server-authoritative scoring token like the
   reference app's `GenerateScoringToken`. The local DB is already the source of
   truth, so sync is additive.
5. **Multiple scorers on one match** — WebSocket/MQTT fan-out of `BallEvent`.
6. **Tournaments** — leagues, points table, NRR (NRR needs only innings totals).
7. **Live stream / highlight purchase** — needs a provider integration; the
   plumbing is intentionally absent.
8. **Payments** — Play Billing; the Pro toggle is local today.

## Legal

Original code and design. Not affiliated with CricHeroes or any scoring app.
Reference-app behaviour was studied for interoperability and learning only; no
code, assets, strings or endpoints were copied.

## Themes

Five skins, persisted and applied app-wide (Profile -> Themes):

| Theme | Look |
| --- | --- |
| Classic | Red #E21C28, white cards, teal accents |
| Retro | Warm paper, burnt orange, serif type |
| Heritage | Deep green, gold, serif type |
| Classic Dot | Monochrome, tight corners, quiet |
| Blue Edge | Navy + electric blue |

## Live streaming (OBS)

Go Live is Pro-gated. In OBS mode it hands you the RTMP server, stream key and
HLS watch URL, and plays the stream back inside the app. The app never encodes
for OBS; OBS pushes to a media server and the app plays HLS.

```
server/           docker-compose + MediaMTX config
                  RTMP :1935  ->  HLS :8888  ->  app
```

See server/README.md for the one-command setup.

## Highlights

Scorecard -> Highlights ranks the moments worth clipping: sixes, boundaries,
wickets, fifties/hundreds, collapses and late surges. It runs on-device over the
ball log (no network, no model call); the interface is ready for an LLM or a
video-clip service later.

## Backend (baked in)

No server URL screen. The addresses live in lib/data/api.dart:

`dart
const List<String> kApiCandidates = [
  'http://192.168.1.170:5000', // PC Ethernet
  'http://192.168.0.123:5000', // PC Wi-Fi
  'http://127.0.0.1:5000',     // adb reverse over USB
];
`

On first use the client probes /api/health on each address (2s each) and
caches the one that answers. Live scores and the ticker strip then load
automatically; if nothing answers the app simply stays offline, with no error
dialogs. Change the list after moving the backend.
