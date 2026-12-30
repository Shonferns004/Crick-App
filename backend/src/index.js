import './env.js';
import express from 'express';
import cors from 'cors';
import compression from 'compression';
import { createServer } from 'node:http';
import { createHash } from 'node:crypto';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import jwt from 'jsonwebtoken';
import { api, broadcastLiveMatch, broadcastPointsChanged, matchHooks, startRealtime } from './routes.js';
import { packageBySlug, packageFile, packageAsset, contentTypeFor } from './packages.js';
import { startStreaming } from './streaming.js';
import { initDb, one, pool } from './db.js';
import { sideDb } from './sideDb.js';
import * as legacyWhatsApp from './whatsapp.js';
import { replayEngine } from './replay/engine.js';
import { startReplayBridge } from './replay/bridgeServer.js';
import { allowedOrigins, validateStartupConfig } from './config.js';
import { createV1Router } from './v1/router.js';
import { testLoginCode } from './v1/otp.js';
import { createPgStore } from './v1/store.js';
import { resolveOutputRedirect } from './v1/broadcastRoutes.js';
import { packageSecurityHeaders } from './security/headers.js';
import { createSharePages } from './sharePages.js';

const __dirname = dirname(fileURLToPath(import.meta.url));
const app = express();
app.set('trust proxy', 1);

// Bind the port immediately on boot so hosting platforms (Render) detect the
// service at once; API routes return 503 until migrations finish (usually ms).
let appReady = false;
app.use((req, res, next) => {
  if (appReady) return next();
  if (req.path === '/api/health') {
    return res.status(200).json({ ok: true, status: 'starting' });
  }
  return res.status(503).json({ error: 'Server is starting', code: 'STARTING' });
});

const origins = allowedOrigins();
app.use(
  cors(
    origins
      ? {
          origin(origin, callback) {
            if (!origin || origins.includes(origin)) return callback(null, true);
            return callback(null, false);
          },
        }
      : undefined,
  ),
);
app.use(
  compression({
    filter: (req, res) => {
      // Never buffer the live SSE streams.
      if (req.path.includes('/stream')) return false;
      const type = String(res.getHeader('Content-Type') || '');
      if (type.includes('text/event-stream')) return false;
      return compression.filter(req, res);
    },
  }),
);
app.use(
  express.json({
    limit: '40mb',
    verify: (req, _res, buf) => {
      // Needed for Meta webhook signature verification on /api/v1.
      req.rawBody = buf;
    },
  }),
);

// V2 API (versioned, policy-enforced, safe projections). Legacy /api stays
// mounted below as a compatibility adapter until clients migrate.
const v1Store = createPgStore();
// For pages people only look at: it has its own connections (sideDb.js), so
// scoring and registration never wait for spectators.
const watchStore = createPgStore(sideDb);
// Names slow requests in the log. Ids and link tokens are left out.
app.use('/api', (req, res, next) => {
  const started = Date.now();
  res.on('finish', () => {
    const seconds = (Date.now() - started) / 1000;
    if (seconds < 3 || String(res.getHeader('content-type') || '').includes('event-stream')) return;
    const path = req.originalUrl.split('?')[0].replace(/[A-Za-z0-9_-]{12,}/g, (part) => (/\d/.test(part) ? ':id' : part));
    console.warn(`[slow] ${req.method} ${path} took ${seconds.toFixed(1)}s`);
  });
  next();
});
/** True when a scoring event can change which matches count in a points table. */
function endsOrReopens(scoreEvent) {
  const type = scoreEvent?.event_type;
  if (type === 'match.final' || type === 'score.undo' || type === 'score.correction') return true;
  if (type !== 'score.delivery') return false;
  try {
    const payload = typeof scoreEvent.payload === 'string' ? JSON.parse(scoreEvent.payload) : scoreEvent.payload || {};
    return payload?.result?.matchStatus === 'completed';
  } catch {
    return false;
  }
}

const v1Router = createV1Router({
  onPointsChanged: (matchIds) => broadcastPointsChanged(matchIds),
  store: v1Store,
  watchStore,
  // Baileys accounts in the v1 provider console use the legacy WhatsApp
  // socket/QR session (same whatsapp_auth table).
  legacyBaileys: legacyWhatsApp,
  // Committed v1 scoring commands also refresh the legacy OBS overlay stream
  // and recompute MVP/badge awards from active (non-voided) deliveries.
  onScoreCommitted: async (scoreEvent) => {
    await broadcastLiveMatch(scoreEvent.match_id);
    // A finished, reopened or corrected match can move the points table.
    if (endsOrReopens(scoreEvent)) await v1Router.fixtureHooks?.pointsChanged?.(scoreEvent.match_id);
    if (['score.delivery', 'score.correction', 'score.undo', 'match.final'].includes(scoreEvent.event_type)) {
      try {
        const { awardMatch } = await import('./badges.js');
        await awardMatch(scoreEvent.match_id);
      } catch (err) {
        console.error('[awards] recompute failed:', err.message);
      }
    }
  },
});
Object.assign(matchHooks, v1Router.fixtureHooks, { store: v1Store });
app.use('/api/v1', v1Router);

// Legacy /api/admin/* endpoints accept either the shared admin key or a valid
// individual admin access token (verified against a live admin session).
app.use('/api/admin', async (req, _res, next) => {
  if (req.headers['x-admin-key'] || req.query.key) return next();
  const header = String(req.headers.authorization || '');
  const token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
  if (!token) return next();
  try {
    const payload = jwt.verify(token, process.env.JWT_SECRET || 'dev-secret-change-me');
    if (payload?.typ === 'admin_access' && payload.sub && payload.sid) {
      const hash = createHash('sha256').update(token).digest('hex');
      const session = await one(
        'SELECT id, revoked_at, expires_at FROM admin_sessions WHERE token_hash = $1',
        [hash],
      );
      if (session && !session.revoked_at && Number(session.expires_at) > Date.now()) {
        req.headers['x-admin-key'] = process.env.ADMIN_KEY || 'admin123';
        req.admin = { id: payload.sub, username: payload.username, role: payload.role, sid: payload.sid };
      }
    }
  } catch {
    // fall through: legacy middleware will reject the request
  }
  return next();
});

app.use('/api', api);

// React admin (Vite build output). Run `npm run build` in admin/ first.
app.use('/admin', express.static(join(__dirname, '..', '..', 'admin', 'dist')));

// Runtime for standalone HTML/CSS/JS packages.
app.get('/package-runtime.js', (_req, res) => {
  res.set('Cache-Control', 'no-store');
  res.sendFile(join(__dirname, '..', 'public', 'package-runtime.js'));
});

// Serve package files and binary assets from the database.
app.get('/package-files/:slug/*', async (req, res, next) => {
  try {
    const pkg = await packageBySlug(req.params.slug);
    if (!pkg) return res.status(404).send('package not found');
    const path = req.params[0];
    res.set('Cache-Control', 'no-store');
    for (const [name, value] of Object.entries(packageSecurityHeaders())) res.set(name, value);

    const file = await packageFile(pkg.id, path);
    if (file) {
      if (path.toLowerCase().endsWith('.html') || path.toLowerCase().endsWith('.htm')) {
        let html = file.content;
        const runtime = '<script src="/package-runtime.js"></script>';
        if (!html.includes('/package-runtime.js')) {
          if (/<\/head>/i.test(html)) html = html.replace(/<\/head>/i, `${runtime}</head>`);
          else if (/<head[^>]*>/i.test(html)) html = html.replace(/<head[^>]*>/i, (m) => `${m}${runtime}`);
          else html = `${runtime}${html}`;
        }
        res.type('html').send(html);
        return;
      }
      res.type(contentTypeFor(path)).send(file.content);
      return;
    }

    const asset = await packageAsset(pkg.id, path);
    if (asset) {
      const comma = asset.data_url.indexOf(',');
      const meta = asset.data_url.slice(0, comma);
      const payload = asset.data_url.slice(comma + 1);
      const buffer = /;base64/i.test(meta)
        ? Buffer.from(payload, 'base64')
        : Buffer.from(decodeURIComponent(payload), 'utf8');
      res.type(asset.mime).send(buffer);
      return;
    }

    return res.status(404).send('file not found');
  } catch (err) {
    next(err);
  }
});

// OBS / browser output for a package graphic.
const packageOutput = async (req, res, next) => {
  try {
    const pkg = await packageBySlug(req.params.slug);
    if (!pkg) return res.status(404).send('package not found');
    const manifest = pkg.manifest || {};
    const graphics = Array.isArray(manifest.graphics) ? manifest.graphics : [];
    const defaultGraphic =
      graphics.find((g) => g.key === 'scoreboard') ||
      graphics.find((g) => /scoreboard/i.test(`${g.key} ${g.name || ''}`)) ||
      graphics.find((g) => g.behavior === 'persistent') ||
      graphics[0];
    const graphic = req.params.graphic
      ? graphics.find((g) => g.key === req.params.graphic)
      : defaultGraphic;
    if (!graphic) return res.status(404).send('graphic not found');
    const query = new URLSearchParams();
    if (req.query.match) query.set('match', String(req.query.match));
    query.set('graphic', graphic.key);
    query.set('output', String(req.query.output || 'obs'));
    // Preserve playback options so the controller can replay event graphics.
    for (const name of ['loop', 'play', 'v', 'tickerPos', 'theme', 'speed', 'scale', 'accent']) {
      if (req.query[name] !== undefined) query.set(name, String(req.query[name]));
    }
    res.redirect(302, `/package-files/${encodeURIComponent(pkg.slug)}/${graphic.file}?${query.toString()}`);
  } catch (err) {
    next(err);
  }
};

app.get('/output/package/:slug/:graphic', packageOutput);
app.get('/output/package/:slug', packageOutput);

// OBS browser-source overlay: transparent score bug + animated ticker.
// no-store so a stale overlay.js never blanks a custom graphic after a deploy.
app.use(
  '/overlay',
  express.static(join(__dirname, '..', 'public', 'overlay'), {
    extensions: ['html'],
    setHeaders: (res) => res.setHeader('Cache-Control', 'no-store'),
  }),
);

// Stable read-only per-match graphics output link (/output/match/<token>).
// Resolves the match's currently assigned theme on every load so the URL never
// changes when the broadcaster switches themes. Revocable, never exposes controls.
app.get('/output/match/:token', async (req, res, next) => {
  try {
    const target = await resolveOutputRedirect(v1Store, String(req.params.token));
    if (!target) return res.status(404).type('text/plain').send('Output link not found or revoked');
    return res.redirect(302, target);
  } catch (err) {
    return next(err);
  }
});

// Dedicated broadcast outputs. Both use the same renderer and broadcast state.
app.get('/output/:mode/:matchId', (req, res, next) => {
  const { mode, matchId } = req.params;
  if (mode !== 'obs' && mode !== 'live') return next();
  const query = new URLSearchParams({ match: matchId, output: mode }).toString();
  res.redirect(302, `/overlay/?${query}`);
});

// Android App Links verification (set ANDROID_ASSETLINKS_SHA256 to one or more
// comma-separated release signing certificate fingerprints).
app.get('/.well-known/assetlinks.json', (_req, res) => {
  const fingerprints = String(process.env.ANDROID_ASSETLINKS_SHA256 || '')
    .split(',')
    .map((value) => value.trim())
    .filter(Boolean);
  if (!fingerprints.length) return res.status(404).end();
  res.type('application/json').send(
    JSON.stringify(
      fingerprints.map((fingerprint) => ({
        relation: ['delegate_permission/common.handle_all_urls'],
        target: {
          namespace: 'android_app',
          package_name: 'com.actiscore.acticos',
          sha256_cert_fingerprints: [fingerprint],
        },
      })),
      null,
      2,
    ),
  );
});

// Shared links: the tournament page with web registration (/t/<id>) and the
// match page (/m/<id>), each with its own title and picture for WhatsApp.
app.use(
  createSharePages({
    store: watchStore,
    publicBase: String(process.env.PUBLIC_BASE_URL || 'https://ticker.acticossportsandevents.com').replace(/\/+$/, ''),
  }),
);

// Other share links copied from the app: /invite/<x>, /p/<handle>.
// The app owns the data, so these just explain how to open it.
app.get(['/invite/team/:token', '/invite/tournament/:token', '/invite/:id', '/p/:handle'], (_req, res) => {
  res.sendFile(join(__dirname, '..', 'public', 'share.html'));
});

// Short OBS link: /<slug>/<match-id>
// New matches use a 7-digit id, so the whole URL stays tiny in OBS.
app.get('/:slug/:matchId', async (req, res, next) => {
  try {
    const { slug, matchId } = req.params;
    if (!/^[A-Za-z0-9_-]{1,40}$/.test(matchId)) return next();
    if (slug === 'builtin' || slug === 'live') {
      return res.redirect(302, `/overlay/?match=${encodeURIComponent(matchId)}`);
    }
    const pkg = await packageBySlug(slug);
    if (!pkg || pkg.status !== 'published') return next();
    const query = new URLSearchParams({ slug, match: matchId }).toString();
    return res.redirect(302, `/overlay/controller.html?${query}`);
  } catch (err) {
    next(err);
  }
});

app.get('/', (_req, res) => {
  res.json({
    service: 'crikapp-backend',
    health: '/api/health',
    admin: '/admin',
    docs: 'README.md',
  });
});

app.use((err, _req, res, _next) => {
  // Turned away because too much is going on; see sideDb.js.
  if (err?.quiet) return res.status(503).json({ error: err.message });
  console.error(err);
  return res.status(500).json({ error: 'internal error' });
});

const port = Number(process.env.PORT || 4000);

try {
  validateStartupConfig(process.env, console);
} catch (err) {
  console.error('[config] startup validation failed:', err.message);
  process.exit(1);
}

const server = createServer(app);
startReplayBridge(server);

// Listen first, then migrate/connect. Render's port scan succeeds right away
// and any database problem is logged with an explicit '[boot]' step.
server.listen(port, () => {
  console.log(`API      http://localhost:${port}/api`);
  console.log(`Admin    http://localhost:${port}/admin`);
  console.log(`Overlay  http://localhost:${port}/overlay/`);
});

try {
  console.log('[boot] connecting to database and running migrations...');
  await initDb();
  const pinged = Date.now();
  await pool.query('SELECT 1');
  console.log(`[boot] database ready, each query takes about ${Date.now() - pinged} ms`);
  await replayEngine.init();
  appReady = true;
  console.log('[boot] server ready');
  if (testLoginCode()) {
    console.log('[otp] TEST LOGIN IS ON: numbers 10000 00001 to 10000 00999 use TEST_LOGIN_CODE');
    if (String(process.env.APP_ENV || process.env.NODE_ENV || '').toLowerCase().startsWith('prod')) {
      console.warn('[otp] WARNING: test numbers are allowed on this production server. Remove TEST_LOGIN_IN_PRODUCTION and TEST_LOGIN_CODE after the test.');
    }
  }
  startRealtime();
  // Waiting list: last date, 24 hour reminder and any missed check.
  let sweeping = false;
  setInterval(async () => {
    if (sweeping) return;
    sweeping = true;
    try {
      await v1Router.waitlist.sweep();
    } catch (error) {
      console.error('[waitlist] check failed:', error.message);
    } finally {
      sweeping = false;
    }
  }, 60_000).unref();
  // Notifications left by a restart, page views, deleted photos.
  setInterval(() => v1Router.background.sweep(), 60_000).unref();
  startStreaming(console.log);
  // Auto-connect the stored WhatsApp session on hosted (Linux/Render)
  // instances. A Windows dev backend shares the same DATABASE_URL and would
  // open a second socket with the same creds ("Stream Errored (conflict)"), so
  // it is off locally unless WHATSAPP_AUTO_START=1 is explicitly set.
  const autoStartWhatsApp =
    String(process.env.WHATSAPP_AUTO_START ?? (process.platform === 'win32' ? '0' : '1')) === '1';
  if (autoStartWhatsApp) {
    console.log('[whatsapp] auto-connecting stored WhatsApp session...');
    legacyWhatsApp.startWhatsApp().catch((error) => {
      console.error('WhatsApp start failed:', error.message);
    });
  } else {
    console.log(
      '[whatsapp] auto-connect off on this local host to avoid session conflict; use admin Connect or set WHATSAPP_AUTO_START=1',
    );
  }
} catch (err) {
  console.error('[boot] startup failed:', err.message);
  console.error(err.stack);
  console.error('Check DATABASE_URL in the hosting environment (and migration output above).');
  process.exit(1);
}
