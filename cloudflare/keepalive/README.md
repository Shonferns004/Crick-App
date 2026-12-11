# ActiScore keepalive Worker

Cloudflare Cron Trigger that pings the Render backend every 5 minutes so the
free instance does not spin down.

## Deploy

```bash
cd cloudflare/keepalive
npx wrangler login
npx wrangler deploy
```

`wrangler deploy` registers the `*/5 * * * *` cron trigger and starts pinging
`/api/ping` automatically.

## Backend endpoint

The worker calls:

```text
https://actiscore.onrender.com/api/ping
```

It deliberately targets the Render origin, not `ticker.acticossportsandevents.com`,
so a DNS or proxy problem can never hide a sleeping backend. `/api/ping` is
database-free, so it only wakes the instance without doing Postgres work.

Public URLs:

| What | URL |
| --- | --- |
| API | `https://ticker.acticossportsandevents.com/api` |
| Admin | `https://ticker.acticossportsandevents.com/admin/` |
| Overlay | `https://ticker.acticossportsandevents.com/overlay/` |

## If you move the backend

Update `BACKEND_URL` in `wrangler.toml` to the new host, then run
`wrangler deploy` again.

## Important

- Keep this worker on its `workers.dev` address. Do **not** route
  `ticker.acticossportsandevents.com` to it, or the worker's fetch would loop
  back into itself.
- Cloudflare Cron Triggers are best-effort; the 5-minute interval gives a
  large buffer before Render's ~15-minute idle shutdown.
- Left running 24/7 this costs ~730 instance-hours/month against Render's free
  750-hour cap, so keep exactly **one** free web service in the workspace.
- This stops cold starts. It does not make Render's 0.1 CPU faster.
