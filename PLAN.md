# ActiScore — Deployment Plan (Windows server + your domain)

> **SUPERSEDED.** Live deployments no longer use this PC, a Cloudflare Tunnel or
> MediaMTX. The current setup is:
>
> - **API + admin + overlay:** Render free service `actiscore`, served at
>   `https://ticker.acticossportsandevents.com` (Cloudflare CNAME, proxy on,
>   SSL/TLS **Full (strict)**).
> - **Always-on:** Cloudflare Cron Trigger `cloudflare/keepalive` pings
>   `https://actiscore.onrender.com/api/ping` every 5 minutes.
> - **Live video:** intentionally not offered (`STREAMING=0`).
>
> Keep this file only as a reference for the abandoned self-host path.

Goal (archived): make the whole stack reachable at **`api.yourdomain.com`** from anywhere,
using this Windows PC as the server, with no VPS.

```
OBS PC ──RTMP / LAN──► Windows PC (MediaMTX :1935)
                            │  HLS :8888
                            │  Node  :5000  (API · admin · overlay)
                            ▼
                     cloudflared tunnel
                            ▼
        https://api.yourdomain.com  (HTTPS, public)
                            │
        ┌───────────────────┼────────────────────┐
     app (sync/watch)   admin panel          OBS overlay
```

---

## Current state (already done)

- [x] Backend runs on `localhost:5000` (Neon Postgres)
- [x] MediaMTX runs as a child of the backend: RTMP 1935, HLS 8888, WebRTC 8889, SRT 8890
- [x] Admin panel (React) at `/admin`, overlay at `/overlay/`
- [x] Live score sync: app → `POST /api/sync/match` → overlay
- [x] `cloudflared` installed at `C:\Program Files (x86)\cloudflared\cloudflared.exe`
- [x] APK builds with Render API baked in

## What is missing

- [ ] Domain added to Cloudflare (nameservers changed)
- [ ] Tunnel created and routed to `api.yourdomain.com`
- [ ] Tunnel + backend running as Windows services (survive reboot)
- [ ] App rebuilt against the domain
- [ ] OBS pointed at the LAN RTMP and the public overlay

---

## Phase 0 — Prerequisites

- Domain with registrar access (to change nameservers)
- Cloudflare account (free)
- This PC set to **never sleep** (Settings → Power → Screen and sleep → Never)
- Stable LAN IP for this PC (DHCP reservation in the router is recommended)

Check the LAN IP now:

```powershell
Get-NetIPAddress -AddressFamily IPv4 |
  Where-Object { $_.IPAddress -notlike '127.*' } |
  Select-Object IPAddress, InterfaceAlias
```

Expected: `192.168.1.170` on Ethernet.

---

## Phase 1 — Put the domain on Cloudflare

1. cloudflare.com → **Add a site** → your domain → Free plan.
2. Cloudflare gives two nameservers.
3. At your registrar, replace the nameservers with Cloudflare's.
4. Wait for **Active** in the Cloudflare dashboard (minutes to a few hours).

Why: Cloudflare Tunnel and automatic TLS require the domain to be managed by Cloudflare.

---

## Phase 2 — Create the tunnel

```powershell
cloudflared tunnel login
```

Browser opens → pick the domain → Authorise.

```powershell
cloudflared tunnel create crikapp
```

Output gives a **UUID** and writes:

```
C:\Users\Shon\.cloudflared\<UUID>.json
```

Route DNS:

```powershell
cloudflared tunnel route dns crikapp api.yourdomain.com
```

This creates the CNAME `api → <UUID>.cfargotunnel.com`. No A record, no port forwarding.

---

## Phase 3 — Tunnel config

Create `C:\Users\Shon\.cloudflared\config.yml`:

```yaml
tunnel: crikapp
credentials-file: C:\Users\Shon\.cloudflared\<UUID>.json

ingress:
  # HLS + MediaMTX player pages
  - hostname: api.yourdomain.com
    path: ^/live/.*
    service: http://localhost:8888

  # API, admin, overlay
  - hostname: api.yourdomain.com
    service: http://localhost:5000

  - service: http_status:404
```

Test in the foreground:

```powershell
cloudflared tunnel run crikapp
```

In another window:

```powershell
Invoke-RestMethod https://api.yourdomain.com/api/health
(Invoke-WebRequest https://api.yourdomain.com/admin/ -UseBasicParsing).StatusCode
(Invoke-WebRequest https://api.yourdomain.com/overlay/ -UseBasicParsing).StatusCode
```

All working? Stop with Ctrl+C and install as a service:

```powershell
cloudflared service install
Get-Service cloudflared
```

---

## Phase 4 — Backend at boot

**Option A — Task Scheduler**

- Trigger: At startup
- Action: `C:\Windows\System32\cmd.exe`
- Arguments: `/c cd /d C:\Users\Shon\Desktop\pro\cricket_app\backend && npm start`
- Tick “Run whether user is logged on or not”

**Option B — NSSM**

```powershell
winget install nssm
nssm install ActiScore "C:\Program Files\nodejs\npm.cmd" start
nssm set ActiScore AppDirectory "C:\Users\Shon\Desktop\pro\cricket_app\backend"
nssm start ActiScore
```

Reboot the PC once and confirm after login that `/api/health` is up and 1935/8888 are listening.

---

## Phase 5 — OBS

**Stream**

- Service: Custom
- Server: `rtmp://192.168.1.170:1935/live`
- Key: `cricket`

RTMP cannot go through the tunnel. If the OBS PC is not on this LAN, use Tailscale (`rtmp://100.115.52.31:1935/live`) or move OBS onto this machine.

**Overlay**

- Sources → + → Browser
- URL `https://api.yourdomain.com/overlay/` (or open `/overlay/setup` to pick a
  specific match and copy a `?match=<id>` URL when several matches are live)
- 1920 × 1080
- Refresh when scene becomes active: on
- Shutdown when not visible: off
- Place above the camera source

---

## Phase 6 — App build

```powershell
cd C:\Users\Shon\Desktop\pro\cricket_app\sports
flutter build apk --release `
  --dart-define=API_BASE=https://api.yourdomain.com `
  --dart-define=LIVE_HOST=api.yourdomain.com `
  --dart-define=LIVE_SECURE=true `
  --dart-define=LIVE_HLS_PORT=443

adb install -r build\app\outputs\flutter-apk\app-release.apk
```

Result:

| Feature | URL |
| --- | --- |
| scoring sync | `https://api.yourdomain.com/api/sync/match` |
| app live strip | `https://api.yourdomain.com/api/live` |
| Go Live → Watch | `https://api.yourdomain.com/live/cricket/index.m3u8` |
| viewers | `https://api.yourdomain.com/live/cricket/` |

---

## Phase 7 — End-to-end check

- [ ] `https://api.yourdomain.com/api/health` → `ok: true`, `db: postgres`
- [ ] `/admin` opens, key accepted
- [ ] `/overlay/` shows bar + ticker
- [ ] Start a match in the app → `/api/live` shows `0/0`
- [ ] Score a ball → number moves within ~3 s
- [ ] OBS shows the bar
- [ ] OBS Start Streaming → `curl -I https://api.yourdomain.com/live/cricket/index.m3u8` → 200
- [ ] Phone on mobile data (not Wi-Fi) can watch
- [ ] Reboot the PC → everything comes back automatically

---

## Alternative A — port forwarding (only with a real public IP)

```powershell
Invoke-RestMethod https://api.ipify.org
```

Compare with the router's WAN IP.

- Same → forward **80, 443, 1935** to `192.168.1.170`, point an `A` record at the public IP, run **Caddy for Windows** for TLS.
- Different → CGNAT; forwarding cannot work. Use the tunnel (this plan) or a VPS.

---

## Alternative B — VPS (when you want public RTMP and 24/7)

Ready-to-run files live in **`backend/deploy/`** (see `backend/deploy/DEPLOY.md`):

- `install.sh` — one-shot Ubuntu 22.04/24.04 installer
- `Caddyfile` — one HTTPS origin: `/live/*` → 8888, everything else → 5000
- `mediamtx.yml` — RTMP `:1935` public, HLS bound to `127.0.0.1:8888`
- `crikapp-backend.service` + `crikapp-mediamtx.service`

Summary:

- KVM 2 (2 vCPU / 8 GB), Ubuntu 24.04, Mumbai
- `A api → VPS IP`, **DNS only** (Cloudflare's proxy cannot carry RTMP `:1935`)
- Open 80, 443, 1935 (and 8889/8189 for WebRTC)
- `sudo bash backend/deploy/install.sh api.acticosinfotech.com`
- OBS: `rtmp://api.acticosinfotech.com:1935/live`
- App: same defines as Phase 6

This removes the dependency on your PC being on.

---

## Known limits

1. **Uptime = this PC.** Sleep, reboot or a power cut stops the stream.
2. **Home upload** caps stream quality. 4–5 Mbps for 1080p; more viewers don't add upload, but a weak upstream causes stutter.
3. **Cloudflare free plan is not a video CDN.** Small club audiences through a tunnel are fine; sustained public video should move to a VPS.
4. **RTMP is not tunnelled.** OBS must be on the LAN or on Tailscale.
5. **Dynamic LAN IP** — reserve `192.168.1.170` in the router, or the OBS/app host changes.

---

## Troubleshooting

| Symptom | Check |
| --- | --- |
| 502 from the domain | `Get-Service cloudflared`, backend running on 5000 |
| Cloudflare 1033 (tunnel down) | `cloudflared tunnel run crikapp` in foreground for logs |
| Certificate error | domain not Active on Cloudflare yet |
| `EADDRINUSE` | port taken: `Get-NetTCPConnection -State Listen -LocalPort 5000,1935,8888` |
| Overlay blank | open the URL directly; hard-refresh; check `/api/health` |
| App offline | phone cannot reach the domain; test in the phone browser |
| HLS 404 | nothing publishing: `Invoke-RestMethod http://127.0.0.1:9997/v3/paths/list` |
| Watch says “no signal” | OBS is streaming to YouTube instead of local RTMP |

---

## Security

- `backend\.env` holds `DATABASE_URL`, `JWT_SECRET`, `ADMIN_KEY`, `SYNC_KEY` — never commit it (already in `.gitignore`).
- Change `ADMIN_KEY` from `admin123` before going public.
- Cloudflare hides the origin; do not also open 5000/8888 on the router.
- Keep Windows updated; only 22 (if used), 80/443 and 1935 need to exist locally.
