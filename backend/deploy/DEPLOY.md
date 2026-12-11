# Deploy ActiScore on a VPS (acticosinfotech.com)

Everything runs on one Ubuntu VPS behind one HTTPS origin:

```
OBS / phone ──RTMP :1935──► MediaMTX ──HLS :8888──► Caddy :443 ──► app / browser
                                   │
Node backend :5000 ──/api /admin /overlay──► Caddy :443
                                   │
                              Neon Postgres (external)
```

| Feature | URL |
| --- | --- |
| API | `https://api.acticosinfotech.com/api` |
| Admin panel | `https://api.acticosinfotech.com/admin` |
| OBS overlay | `https://api.acticosinfotech.com/overlay/` |
| RTMP ingest | `rtmp://api.acticosinfotech.com:1935/live` |
| HLS playback | `https://api.acticosinfotech.com/live/<key>/index.m3u8` |
| WebRTC (optional) | `http://api.acticosinfotech.com:8889/live/<key>` |

The default subdomain is **api.acticosinfotech.com**. Any subdomain works —
pass it to `install.sh` and use the same name in the app build.

---

## 1. DNS (important)

At your DNS provider / Cloudflare create:

| Type | Name | Value | Proxy |
| --- | --- | --- | --- |
| `A` | `api` | `<VPS public IPv4>` | **DNS only (grey cloud)** |
| `AAAA` | `api` | `<VPS public IPv6>` | **DNS only** (optional) |

Why DNS-only: Cloudflare's orange-cloud proxy only forwards HTTP/HTTPS ports.
OBS connects to **port 1935**, which would resolve to a Cloudflare IP and fail.
Caddy still issues a real Let's Encrypt certificate on the VPS, so HTTPS works
without the orange cloud.

Wait for DNS: `dig +short api.acticosinfotech.com` should return the VPS IP.

## 2. VPS prerequisites

- Ubuntu 22.04 or 24.04 (fresh is fine)
- Public IPv4, root/sudo over SSH
- Open ports in the **provider firewall** (Hetzner/DO/AWS security group):
  **22/tcp, 80/tcp, 443/tcp, 1935/tcp, 8889/tcp, 8189/udp**
- Neon Postgres connection string (the backend does not run a local database)

The script enables `ufw` with the same ports. If SSH is not on 22, run it with
`sudo SSH_PORT=2222 bash backend/deploy/install.sh ...` (or edit the ufw lines
first) so you do not lock yourself out.

## 3. Copy the code and install

From your machine (replace user/IP):

```bash
rsync -av --exclude node_modules --exclude .git --exclude 'sports/build' \
  ./ root@203.0.113.10:/tmp/crikapp/
```

On the VPS:

```bash
cd /tmp/crikapp
sudo bash backend/deploy/install.sh api.acticosinfotech.com
```

The installer:

1. installs **Node 22**, **Caddy**, **MediaMTX** (latest release)
2. creates the `crikapp` service user and `/opt/crikapp`
3. runs `npm ci --omit=dev` for the backend
4. writes `/opt/crikapp/backend/.env` (prints a generated `ADMIN_KEY`)
5. installs `crikapp-backend`, `crikapp-mediamtx`, and the Caddyfile
6. opens the firewall and starts the services

Re-running is safe and is also the update command. It never overwrites
`backend/.env`.

## 4. Configure the database

```bash
sudo nano /opt/crikapp/backend/.env
```

Set the pooled Neon URL:

```dotenv
DATABASE_URL=postgresql://user:password@ep-xxx-pooler.region.aws.neon.tech/neondb?sslmode=require
PORT=5000
JWT_SECRET=<generated>
ADMIN_KEY=<generated>
STREAMING=0
```

Then:

```bash
sudo systemctl restart crikapp-backend
sudo systemctl status crikapp-backend --no-pager
curl -fsS https://api.acticosinfotech.com/api/health
```

Expected: `{"ok":true,"db":"postgres",...}`.

## 5. Publish with OBS

- Service: **Custom**
- Server: `rtmp://api.acticosinfotech.com:1935/live`
- Stream key: `cricket` (or any key)
- Output: 1080p / 4500–6000 kbps for a stable public stream

Test the whole chain without OBS:

```bash
sudo apt-get install -y ffmpeg
ffmpeg -re -f lavfi -i testsrc=size=1280x720:rate=30 \
  -f lavfi -i sine=frequency=1000 \
  -c:v libx264 -preset veryfast -tune zerolatency -b:v 2500k \
  -c:a aac -f flv rtmp://api.acticosinfotech.com:1935/live/cricket
```

In another terminal (2–5 seconds after publishing starts):

```bash
curl -I https://api.acticosinfotech.com/live/cricket/index.m3u8
```

`200 OK` means RTMP ingest → HLS → Caddy all work.

## 6. Add the overlay in OBS

- Sources → **+** → **Browser**
- URL: `https://api.acticosinfotech.com/overlay/`
- Width 1920, Height 1080
- “Refresh when scene becomes active”: on
- “Shutdown source when not visible”: off
- Put it above the camera source

If more than one match is live, open
`https://api.acticosinfotech.com/overlay/setup` first, choose your match in the
**Match** dropdown, and copy the generated `?match=<id>` URL into OBS. Leaving
it on **Auto** follows whichever match was scored most recently.

## 7. Build the app against the domain

```bash
cd sports
flutter build apk --release \
  --dart-define=API_BASE=https://api.acticosinfotech.com \
  --dart-define=LIVE_HOST=api.acticosinfotech.com \
  --dart-define=LIVE_SECURE=true \
  --dart-define=LIVE_HLS_PORT=443 \
  --dart-define=LIVE_RTMP_PORT=1935 \
  --dart-define=STREAM_KEY=cricket
```

`LIVE_HLS_PORT=443` + `LIVE_SECURE=true` is what produces
`https://api.acticosinfotech.com/live/cricket/index.m3u8` instead of
`http://host:8888/...`, so Android does not block it as mixed content.

The in-app “Go live from camera” button uses WHIP on port **8889** (plain HTTP).
That needs 8889/tcp and 8189/udp open; if the VPS only has a private IP, add
`webrtcAdditionalHosts: [<public-ip>]` to the MediaMTX config. OBS + RTMP is
the recommended production path.

## 8. Operations

```bash
# status
systemctl status crikapp-backend crikapp-mediamtx caddy --no-pager

# logs
journalctl -u crikapp-backend -f
journalctl -u crikapp-mediamtx -f
journalctl -u caddy -f

# what is currently publishing (local API)
curl -s http://127.0.0.1:9997/v3/paths/list | head -c 500

# restart after a code change
sudo bash /opt/crikapp/backend/deploy/install.sh
```

Update code later:

```bash
rsync -av --exclude node_modules --exclude .git ./ root@<ip>:/tmp/crikapp/
ssh root@<ip> 'bash /tmp/crikapp/backend/deploy/install.sh'
```

## 9. Troubleshooting

| Symptom | Fix |
| --- | --- |
| `502` on the domain | `systemctl status crikapp-backend`; usually a bad `DATABASE_URL` |
| Certificate error / Caddy loops | DNS not pointing here yet, port 80 blocked, or the record is orange-cloud proxied |
| OBS cannot connect to `:1935` | DNS record is proxied (must be grey cloud), provider firewall, or `ufw status` |
| HLS returns 404 | Nothing is publishing. Check `curl 127.0.0.1:9997/v3/paths/list`; confirm OBS is streaming to the RTMP server, not YouTube |
| HLS plays on Wi-Fi but not mobile | App built with `LIVE_SECURE=true` and `LIVE_HLS_PORT=443` |
| Admin shows 404 | `admin/dist` missing; run `cd /opt/crikapp/admin && npm ci && npm run build`, then restart backend |
| `EADDRINUSE` | Another process owns 5000/8888/1935: `ss -ltnp \| grep -E '5000\|8888\|1935'` |
| Overlay blank | Open the URL in a browser, check `/api/health`, restart the OBS browser source |
| WebRTC “Go live from camera” fails | Open 8889/tcp + 8189/udp and set `webrtcAdditionalHosts` to the public IP |

## Security notes

- `ADMIN_KEY=admin123` must not stay public; the installer generates a random
  one, or set your own in `.env`.
- Change `STREAM_KEY` from `cricket` if the URL should not be guessable. OBS and
  the app build must use the same key.
- Only 22, 80, 443, 1935 (and 8889/8189 if using WebRTC) need to be public.
- Keep Neon credentials only in `/opt/crikapp/backend/.env` (mode `600`).
