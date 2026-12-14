# ActiScore automatic video replay engine

One scorer click must produce this on air:

```text
Replay IN  →  recorded clip + Replay overlay  →  Replay OUT  →  live camera + latest scoreboard
```

The graphics sequence was already implemented in the theme package. This engine
adds the missing video half and a backend-agnostic bridge.

## Architecture

```text
Flutter scorer / web admin
        │  POST /api/replay/start
        ▼
ActiScore backend  ── SSE replay-status / replay-control ──►  OBS browser overlay
        │  WebSocket (outbound from venue)
        ▼
Local media bridge (OBS PC / vMix PC / playout PC)
        │
        ├── OBS 28+ + Replay Source plugin
        ├── vMix 4K/Pro Replay
        ├── Generic HTTP controller (CasparCG, Wirecast, mimoLive, custom)
        ├── Manual-assisted hardware switcher
        └── Simulator (tests / editor)
```

The bridge connects **out** to ActiScore, so the venue needs no inbound port,
tunnel or port-forward.

### What owns what

| Concern | Owner |
|---|---|
| Replay session state, request IDs, timeouts, idempotency | ActiScore backend (`src/replay/engine.js`) |
| OBS / vMix / playout commands | Local bridge (`bridge/src/drivers/*`) |
| Replay IN / overlay / OUT graphics | Existing theme package + overlay controller |
| Exact cut point | Renderer emits `cms:replay-switch` / `cms:live-switch`; controller relays to backend |
| Actual playback end | Replay Source `Next scene`, vMix status/webhook, or generic status |
| Latest score after replay | Existing match state + `scoreboard` graphic |

## Quick start

### 1. Backend

```bash
cd cricket_app/backend
npm install
```

Add to `backend/.env`:

```env
REPLAY_BRIDGE_TOKEN=change-this-to-a-long-random-string
REPLAY_REQUIRE_BRIDGE=1
REPLAY_BUFFER_SECONDS=30
REPLAY_AUTO_HIGHLIGHT=broadcast      # broadcast | prepare | off
REPLAY_AUTO_DELAY_MS=4500
REPLAY_SWITCH_IN_MS=1400
REPLAY_SWITCH_OUT_MS=800
REPLAY_OVERLAY_DELAY_MS=3200
REPLAY_OUT_DELAY_MS=2600
```

The bridge endpoint is:

```text
wss://<your-api>/api/replay/bridge
```

The bridge sends `REPLAY_BRIDGE_TOKEN` in the `x-bridge-token` header, so the
secret does not appear in the URL or proxy logs. The server still accepts
`?token=` for manual `wscat` testing.

### 2. Local bridge

```bash
cd cricket_app/bridge
npm install
copy .env.example .env
npm start
```

`REPLAY_DRIVER=auto` tries OBS, then vMix, then a configured HTTP controller,
then manual-assisted mode.

### 3. Scorer

Open the match in the Flutter scorer. The **Automatic replay** card shows the
engine, status and buttons:

- Replay last ball
- Boundary
- Wicket
- Normal / Slow motion
- Cancel

The web admin **Scoring** page has the same controls plus buffer, auto-highlight,
delay and cut-point settings.

## OBS setup (recommended)

Requirements:

- OBS Studio 28+
- Tools → WebSocket Server Settings → Enable, port `4455`
- [Exeldro Replay Source plugin](https://github.com/exeldro/obs-replay-source)

### Sources and scenes

1. Add the clean camera source (capture card / NDI / RTSP).
2. Add an **Async Replay Filter** to the camera source.
   - Filter name **must match** the replay source name, e.g. `Replay Source`.
   - Duration: 15/30/60/120 seconds.
3. Add a **Replay Source** input.
   - Video source: the clean camera.
   - Duration: same as the filter.
   - End action: **Pause** (or Hide).
   - **Next scene: `Replay End`** — this is the real end-of-video signal.
   - Visibility action: Restart or None.
4. Create scenes:
   - `Live` — camera + graphics
   - `Replay` — Replay Source + graphics
   - `Replay End` — black or last frame + graphics (used while Replay OUT runs)
5. Put the ActiScore browser overlay in a `ActiScore GFX` scene, then add that
   scene as a nested source to `Live`, `Replay` and `Replay End`. This is how the
   stinger and overlay stay visible across scene changes.
6. Bind Replay Source hotkeys in Settings → Hotkeys:
   - Load replay
   - Save replay
   - Restart
   - Normal speed
   - Half speed

### Bridge `.env`

```env
REPLAY_DRIVER=obs
OBS_WS_URL=ws://127.0.0.1:4455
OBS_WS_PASSWORD=your-obs-websocket-password
OBS_LIVE_SCENE=Live
OBS_REPLAY_SCENE=Replay
OBS_REPLAY_END_SCENE=Replay End
OBS_REPLAY_SOURCE=Replay Source
OBS_CAMERA_SOURCE=Camera
OBS_GFX_SCENE=ActiScore GFX
OBS_GFX_URL=https://your-domain/overlay/controller.html?slug=YOUR_PACKAGE&match=YOUR_MATCH
OBS_AUTO_SETUP=0
```

Set `OBS_AUTO_SETUP=1` only on a fresh scene collection; it can create the GFX
scene, add the browser source, nest it into the three scenes, add the replay
filter and set the replay source Next scene. On an existing production setup,
keep it `0` and use the checklist above.

If the bridge logs that it cannot find a hotkey, set it explicitly:

```env
OBS_LOAD_HOTKEY=Replay Source Load replay
OBS_SAVE_HOTKEY=Replay Source Save replay
OBS_RESTART_HOTKEY=Replay Source Restart
OBS_NORMAL_HOTKEY=Replay Source Normal speed
OBS_HALF_HOTKEY=Replay Source Half speed
```

## vMix setup

Requirements: vMix 4K or Pro with the **Replay** module and the Web API enabled
(Settings → Web Controller, default port `8088`).

1. Configure the replay cameras/inputs in the vMix Replay module.
2. Add the ActiScore browser overlay as a vMix input named
   `ActiScore Graphics` and put it on **Overlay 1** (transparent).
3. Bridge `.env`:

```env
REPLAY_DRIVER=vmix
VMIX_API_URL=http://127.0.0.1:8088/api/
VMIX_REPLAY_CHANNEL=A
VMIX_GFX_INPUT=ActiScore Graphics
VMIX_GFX_OVERLAY=1
VMIX_MARK_FUNCTION=ReplayMarkInOutLive
VMIX_PLAY_FUNCTION=ReplayPlayLastEventToOutput
VMIX_LIVE_FUNCTION=ReplayLive
```

The driver uses these vMix shortcut functions:

- `ReplayMarkInOutLive` — mark the last N seconds as an event
- `ReplayPlayLastEventToOutput` — play the last event to programme
- `ReplayChangeSpeed` — normal / slow motion
- `ReplayLive` — return to live

vMix does not always expose a reliable playback-ended event. The bridge polls
the status XML, and a fallback timer guarantees the show returns. For exact end
detection, configure a vMix shortcut or script to call:

```http
POST http://127.0.0.1:3199/event/ended
```

(set `BRIDGE_HTTP_PORT=3199` in `.env`).

## Generic HTTP controller

Use this for CasparCG, Wirecast, mimoLive, a hardware playout controller or a
custom player. Configure one URL per action. Every request is POST JSON:

```json
{
  "action": "prepare | play | stop | switch-replay | switch-live | save-highlight",
  "requestId": "rep_...",
  "matchId": "9934080",
  "eventType": "four",
  "ballId": "e_...",
  "speed": 1,
  "camera": "auto",
  "bufferSeconds": 30,
  "preRollSeconds": 6,
  "postRollSeconds": 2,
  "clipsDir": "C:\\path\\clips"
}
```

Response may include:

```json
{ "ready": true, "durationMs": 8200, "path": "C:\\clips\\clip.mkv", "playing": true, "ended": false }
```

`HTTP_STATUS_URL` is polled for `{ "ended": true }`. The bridge also has a duration
fallback.

```env
REPLAY_DRIVER=http
HTTP_PREPARE_URL=http://127.0.0.1:9000/replay/prepare
HTTP_PLAY_URL=http://127.0.0.1:9000/replay/play
HTTP_STOP_URL=http://127.0.0.1:9000/replay/stop
HTTP_SWITCH_REPLAY_URL=http://127.0.0.1:9000/replay/switch
HTTP_SWITCH_LIVE_URL=http://127.0.0.1:9000/replay/live
HTTP_SAVE_URL=http://127.0.0.1:9000/replay/save
HTTP_STATUS_URL=http://127.0.0.1:9000/replay/status
```

## Manual-assisted mode

For a hardware switcher with no API, use `REPLAY_DRIVER=manual`. The bridge runs
the graphics sequence and prints explicit instructions in the terminal:

```text
MANUAL: load/cue the replay clip now
MANUAL: switch the programme to the replay video NOW
MANUAL: start replay playback at 1x
MANUAL: return the programme to the live camera NOW
```

The bridge acknowledges after `MANUAL_ACK_MS` so the show never hangs on a
transition. This is the safe fallback for “other software”.

## API

All replay endpoints require `x-sync-key` (scorer) or `x-admin-key` (admin),
except `/replay/renderer`, which uses the short-lived renderer token.

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/api/replay/status?matchId=` | engine, stage, clip, error |
| `GET` | `/api/replay/settings` | buffer, auto mode, cut timings |
| `PATCH` | `/api/replay/settings` | update settings |
| `POST` | `/api/replay/start` | one-click replay |
| `POST` | `/api/replay/cancel` | cancel + return live |
| `POST` | `/api/replay/return-live` | emergency return live |
| `POST` | `/api/replay/renderer` | renderer cut-point relay |
| `GET` | `/api/replay/clips?matchId=` | saved highlight metadata |

Start body:

```json
{
  "matchId": "9934080",
  "eventType": "four",
  "ballId": "e_...",
  "speed": 1,
  "camera": "auto",
  "bufferSeconds": 30,
  "idempotencyKey": "optional",
  "saveHighlight": true
}
```

## Events

The backend reuses the existing overlay SSE stream and emits:

```text
replay-status   preparing → replay-in → switching → playing → replay-out → returning → live
replay-control  { phase: "in" | "overlay" | "out" | "live", graphic, requestId, rendererToken }
```

The renderer emits the exact cut points:

```text
cms:replay-switch
cms:live-switch
```

The overlay controller relays them to:

```text
POST /api/replay/renderer { matchId, requestId, event, token }
```

The backend also schedules the cut as a safety fallback, so a browser message
failure cannot leave the programme on a transition.

## Safety and recovery

- One active replay per match; duplicate requests return `409 REPLAY_BUSY`.
- `idempotencyKey` makes scorer retries safe.
- Prepare/play/switch timeouts return to live automatically.
- A maximum replay watchdog forces Replay OUT.
- If the bridge disconnects mid-replay, the backend emergency-returns to live.
- The bridge always tries `switch-live` after a failed `switch-replay` or `play`.
- Replay OUT restores the latest scoreboard, not an old event animation.
- Continuous camera recording is handled by OBS Replay Source / vMix Replay;
  it keeps recording while the replay plays.

## Automatic highlights

The backend watches the scoring write path. On FOUR, SIX or WICKET it calls
`replayEngine.noteDelivery` with the ball id. Depending on
`autoHighlight`:

- `broadcast` — waits `autoDelayMs` (default 4.5s), then runs the full replay.
- `prepare` — saves/associates the clip without broadcasting.
- `off` — manual only.

Duplicate deliveries are ignored by ball id. The clip metadata is stored in
`replay_clips` (migration `009_replay.sql`).

## Testing

### Simulator (no OBS/vMix)

```bash
cd cricket_app/backend
REPLAY_REQUIRE_BRIDGE=1 REPLAY_BRIDGE_TOKEN=test node src/index.js

cd cricket_app/bridge
REPLAY_DRIVER=sim REPLAY_BUFFER_SECONDS=3 BACKEND_URL=http://127.0.0.1:4000 REPLAY_BRIDGE_TOKEN=test npm start

curl -X POST http://127.0.0.1:4000/api/replay/start \
  -H "Content-Type: application/json" -H "x-sync-key: cricket" \
  -d '{"matchId":"YOUR_MATCH","eventType":"four","bufferSeconds":3}'
```

Expected phases: `preparing → replay-in → playing → replay-out → live`.

### Unit tests

```bash
cd cricket_app/backend && npm test
cd cricket_app/bridge && npm test
```

The bridge tests use a fake OBS WebSocket and a fake vMix HTTP API, so they catch
OBS/vMix request-name and sequence mistakes without the real software.

### Real acceptance test

On the broadcast PC:

1. Start OBS/vMix and the bridge.
2. Confirm the bridge log says the replay source and hotkeys were found.
3. Start the scorer, score a FOUR, and let auto-highlight run.
4. Confirm: Replay IN → actual clip + overlay → Replay OUT at clip end → live.
5. Press **Cancel** during a replay and confirm it returns to live.
6. Unplug/close OBS during a replay and confirm the backend emergency-returns to
   live and reports the error.

This real test must be run on the venue PC; the development environment does not
have OBS or vMix installed.

## Known limits

- The Replay Source plugin loads the last N seconds, not an exact ball-bounded
  clip. Pre/post-roll is approximated by the buffer duration. Exact ball windows
  need the FFmpeg segment/indexer path.
- vMix playback-end detection depends on the status XML or the end webhook; the
  duration fallback is a safety net, not a substitute for the real end signal.
- The generic HTTP driver expects a small adapter for the specific playout
  software. It is the integration point for CasparCG/Wirecast/mimoLive/custom.
- `REPLAY_REQUIRE_BRIDGE=0` allows the graphics-only simulator for editor demos;
  it must stay `1` for live broadcast.
