import './env.js';
import express from 'express';
import cors from 'cors';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { api, startRealtime } from './routes.js';
import { startStreaming } from './streaming.js';
import { initDb, pool } from './db.js';

const __dirname = dirname(fileURLToPath(import.meta.url));
const app = express();

app.use(cors());
app.use(express.json({ limit: '1mb' }));

app.use('/api', api);

// React admin (Vite build output). Run `npm run build` in admin/ first.
app.use('/admin', express.static(join(__dirname, '..', '..', 'admin', 'dist')));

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
} catch (err) {
  console.error('Database init failed:', err.message);
  console.error('Check DATABASE_URL in backend/.env (Supabase connection string).');
  process.exit(1);
}

app.listen(port, () => {
  console.log(`API      http://localhost:${port}/api`);
  console.log(`Admin    http://localhost:${port}/admin`);
  console.log(`Overlay  http://localhost:${port}/overlay/`);
  startRealtime();
  startStreaming(console.log);
});
