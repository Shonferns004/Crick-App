# Live streaming server (OBS → app)

The app does not encode video for OBS; OBS **pushes** RTMP to a media server, and
the app **plays** the HLS that server produces. This folder is that server.

```
OBS  --RTMP-->  MediaMTX :1935  --HLS-->  app  (http://host:8888/live/<key>/index.m3u8)
```

## Run it

Docker (recommended):

```powershell
cd server
docker compose up -d
```

Without Docker, grab the single MediaMTX binary from
https://github.com/bluenviron/mediamtx/releases and run:

```powershell
mediamtx.exe mediamtx.yml
```

Ports: **1935/tcp** (RTMP), **8888/tcp** (HLS), **8889/tcp** (WebRTC), **8890/udp** (SRT).

## Point OBS at it

1. OBS → Settings → Stream → Service: **Custom…**
2. Server: `rtmp://<your-host>:1935/live`
3. Stream Key: the key shown in the app (Go Live → Stream credentials)
4. Output → set encoder (x264 or NVENC), 2500–6000 kbps for 720p/1080p
5. Add a Video Capture Device (DSLR through a capture card works fine)
6. Start Streaming

Playback URL: `http://<your-host>:8888/live/<key>/index.m3u8`

## Hosts

| Situation | `host` in the app |
| --- | --- |
| Phone and PC on the same Wi-Fi | the PC's LAN IP, e.g. `192.168.1.20` |
| Emulator on the same PC | `10.0.2.2` |
| Streaming over mobile data | a VPS public IP or domain |

Open the firewall for 1935 and 8888 (and 8890/udp if you use SRT).

## Production notes

- **TLS**: put Caddy or nginx in front, terminate HTTPS on 443, and switch the
  app's "HTTPS / TLS" toggle on. Then use `live.example.com` as the host and set
  the HLS port to 443.
- **Latency**: HLS is 3–10s. MediaMTX also exposes WebRTC at `:8889`; wiring WHEP
  in the app cuts that to well under a second.
- **Access control**: the stream key is the only secret. Rotate it per event
  (Go Live → Rotate). For real auth, issue per-user keys from your backend.
- **Scale**: one MediaMTX instance handles a small league comfortably. For large
  audiences, push RTMP into a CDN provider (Mux, AWS IVS, Cloudflare Stream) and
  only change the host/URLs in the app.

## Why not stream from the phone camera directly?

That needs a native RTMP/SRT encoder inside the app (Larix SDK, RootEncoder, or
FFmpeg), plus camera/mic permissions and thermal handling. It is a separate
integration; the OBS path is the professional one and already works.
