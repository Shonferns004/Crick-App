import './env.js';
import express from 'express';
import cors from 'cors';
import compression from 'compression';
import { createServer } from 'node:http';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { api, startRealtime } from './routes.js';
import { packageBySlug, packageFile, packageAsset, contentTypeFor } from './packages.js';
import { startStreaming } from './streaming.js';
import { initDb, pool } from './db.js';
import { startWhatsApp } from './whatsapp.js';
import { replayEngine } from './replay/engine.js';
import { startReplayBridge } from './replay/bridgeServer.js';

const __dirname = dirname(fileURLToPath(import.meta.url));
const app = express();
app.set('trust proxy', 1);

app.use(cors());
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
app.use(express.json({ limit: '40mb' }));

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

// Dedicated broadcast outputs. Both use the same renderer and broadcast state.
app.get('/output/:mode/:matchId', (req, res, next) => {
  const { mode, matchId } = req.params;
  if (mode !== 'obs' && mode !== 'live') return next();
  const query = new URLSearchParams({ match: matchId, output: mode }).toString();
  res.redirect(302, `/overlay/?${query}`);
});

// Share links copied from the app: /invite/<x>, /p/<handle>, /t/<id>.
// The app owns the data, so these just explain how to open it.
app.get(['/invite/:id', '/p/:handle', '/t/:id'], (_req, res) => {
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
  console.error(err);
  res.status(500).json({ error: 'internal error' });
});

const port = Number(process.env.PORT || 4000);

try {
  await initDb();
  await replayEngine.init();
} catch (err) {
  console.error('Database init failed:', err.message);
  console.error('Check DATABASE_URL in backend/.env (Supabase connection string).');
  process.exit(1);
}

const server = createServer(app);
startReplayBridge(server);

server.listen(port, () => {
  console.log(`API      http://localhost:${port}/api`);
  console.log(`Admin    http://localhost:${port}/admin`);
  console.log(`Overlay  http://localhost:${port}/overlay/`);
  startRealtime();
  startStreaming(console.log);
  startWhatsApp().catch((error) => {
    console.error('WhatsApp start failed:', error.message);
  });
});
