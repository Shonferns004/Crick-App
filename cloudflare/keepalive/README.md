# CrikApp keepalive Worker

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
https://crikapp-api.onrender.com/api/ping
```

`/api/ping` is intentionally database-free, so it only wakes the Render
instance without doing Supabase work.

## If you move the backend

Update `BACKEND_URL` in `wrangler.toml` to the new host, then run
`wrangler deploy` again.

## Important

- Keep this worker on its `workers.dev` address. Do **not** route
  `api.yourdomain.com` to it, or the worker's fetch would loop back into
  itself.
- Cloudflare Cron Triggers are best-effort; the 5-minute interval gives a
  large buffer before Render's ~15-minute idle shutdown.
- This stops cold starts. It does not make Render's 0.1 CPU faster.
