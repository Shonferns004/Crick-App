# ActiScore local replay bridge

Runs on the OBS / vMix / playout PC. Connects outbound to ActiScore, controls
the video engine, and reports real playback end.

```bash
npm install
copy .env.example .env
npm start
```

Drivers:

| `REPLAY_DRIVER` | Engine |
|---|---|
| `auto` | OBS → vMix → HTTP → manual |
| `obs` | OBS 28+ + Exeldro Replay Source plugin |
| `vmix` | vMix 4K/Pro Replay |
| `http` | CasparCG, Wirecast, mimoLive, custom |
| `manual` | hardware switcher, operator-assisted |
| `sim` | no video, tests/editor |

Full setup, OBS scene checklist, vMix functions, generic HTTP contract and the
acceptance test are in [`../docs/REPLAY_ENGINE.md`](../docs/REPLAY_ENGINE.md).

```bash
npm test
```

Tests use a fake OBS WebSocket and a fake vMix HTTP API, so the OBS/vMix request
names and sequence are checked without the real software.
