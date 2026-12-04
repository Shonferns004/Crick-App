import { Router } from 'express';
import { many, newId, now, one, pool, q } from './db.js';
import { requireAdmin } from './auth.js';

export const packageApi = Router();

const slugify = (value) =>
  String(value || 'package')
    .toLowerCase()
    .trim()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 60) || 'package';

const safePath = (path) =>
  typeof path === 'string' &&
  path.length > 0 &&
  !path.startsWith('/') &&
  !path.includes('..') &&
  !path.includes('\\');

const expose = (row) => ({
  id: row.id,
  name: row.name,
  slug: row.slug,
  version: row.version,
  description: row.description,
  status: row.status,
  manifest: row.manifest || {},
  createdAt: row.created_at,
  updatedAt: row.updated_at,
});

const filesOf = (packageId) =>
  many('SELECT path, kind, content, updated_at FROM package_files WHERE package_id = $1 ORDER BY path', [packageId]);

const assetsOf = (packageId) =>
  many('SELECT id, path, name, mime, data_url, size, created_at FROM package_assets WHERE package_id = $1 ORDER BY path', [packageId]);

export const packageBySlug = (slug) =>
  one('SELECT * FROM graphics_packages WHERE slug = $1', [slug]);

export const packageFile = (packageId, path) =>
  one('SELECT * FROM package_files WHERE package_id = $1 AND path = $2', [packageId, path]);

export const packageAsset = (packageId, path) =>
  one('SELECT * FROM package_assets WHERE package_id = $1 AND path = $2', [packageId, path]);

export const contentTypeFor = (path) => {
  const ext = path.split('.').pop()?.toLowerCase();
  return {
    html: 'text/html; charset=utf-8',
    htm: 'text/html; charset=utf-8',
    css: 'text/css; charset=utf-8',
    js: 'application/javascript; charset=utf-8',
    mjs: 'application/javascript; charset=utf-8',
    json: 'application/json; charset=utf-8',
    svg: 'image/svg+xml',
    png: 'image/png',
    jpg: 'image/jpeg',
    jpeg: 'image/jpeg',
    webp: 'image/webp',
    gif: 'image/gif',
    woff: 'font/woff',
    woff2: 'font/woff2',
    ttf: 'font/ttf',
    otf: 'font/otf',
  }[ext] || 'text/plain; charset=utf-8';
};

const STARTER_SCOREBOARD = `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <link rel="stylesheet" href="style.css">
</head>
<body>
  <div class="scoreboard">
    <div class="team">
      <span class="badge" id="bat-short">MI</span>
      <span id="team-name">Mumbai Indians</span>
    </div>
    <div class="score">
      <span id="runs">185</span><span class="slash">/</span><span id="wickets">4</span>
      <span class="overs">(<span id="overs">18.3</span>)</span>
    </div>
    <div class="meta">
      <span id="crr">CRR 10.00</span>
      <span id="target-line"></span>
    </div>
  </div>
  <script src="script.js"></script>
</body>
</html>`;

const STARTER_SCOREBOARD_CSS = `html, body { margin: 0; width: 100%; height: 100%; background: transparent; overflow: hidden; font-family: 'Segoe UI', Inter, system-ui, sans-serif; }
body { display: flex; align-items: flex-start; justify-content: center; padding-top: 46px; box-sizing: border-box; }
.scoreboard {
  display: flex; align-items: center; gap: 28px;
  min-width: 1180px; padding: 16px 32px;
  color: #fff;
  background: linear-gradient(110deg, #06152f 0%, #0b2a5b 55%, #0c3f7a 100%);
  border: 1px solid rgba(34, 211, 238, .4);
  border-radius: 14px;
  box-shadow: 0 24px 60px rgba(0,0,0,.5);
  transform: translateY(-30px); opacity: 0;
  transition: transform .45s cubic-bezier(.22,1,.36,1), opacity .45s ease;
}
body.enter .scoreboard, body.ready .scoreboard { transform: translateY(0); opacity: 1; }
.team { display: flex; align-items: center; gap: 12px; min-width: 250px; }
.badge { width: 52px; height: 52px; border-radius: 12px; display: grid; place-items: center; background: linear-gradient(145deg,#22d3ee,#3b82f6); color: #03101e; font-weight: 900; font-size: 17px; }
#team-name { font-size: 22px; font-weight: 800; }
.score { display: flex; align-items: baseline; gap: 4px; font-size: 56px; font-weight: 900; letter-spacing: -.04em; }
.score .slash { font-size: 32px; color: #9fb3d1; }
.score .overs { font-size: 17px; color: #9fb3d1; margin-left: 8px; letter-spacing: 0; }
.meta { display: flex; flex-direction: column; gap: 4px; margin-left: auto; text-align: right; font-size: 13px; color: #9fb3d1; }
#target-line { color: #22d3ee; font-weight: 800; }
`;

const STARTER_SCOREBOARD_JS = `window.BroadcastGraphics = window.BroadcastGraphics || {};
window.BroadcastGraphics.update = function (data) {
  const score = data.score || {};
  const team = data.battingTeam || data.teamA || {};
  const set = (id, value) => {
    const el = document.getElementById(id);
    if (el) el.textContent = value == null ? '' : String(value);
  };
  set('bat-short', team.shortName || team.name || '—');
  set('team-name', team.name || '—');
  set('runs', score.runs ?? 0);
  set('wickets', score.wickets ?? 0);
  set('overs', score.overs ?? '0.0');
  set('crr', 'CRR ' + Number(score.runRate || 0).toFixed(2));
  set('target-line', data.target ? 'NEED ' + data.need + ' OFF ' + data.ballsLeft : '');
  document.body.classList.add('ready');
};
window.BroadcastGraphics.enter = function () {
  document.body.classList.add('enter');
};
window.BroadcastGraphics.exit = function () {
  document.body.classList.remove('enter');
};
`;

const STARTER_LOWER_THIRD = `<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><link rel="stylesheet" href="style.css"></head>
<body>
  <div class="lower-third">
    <div class="photo" id="initials">AM</div>
    <div>
      <div class="kicker">PLAYER PROFILE</div>
      <div class="name" id="name">Arjun Mehta</div>
      <div class="role" id="role">Riverside XI · Batter</div>
    </div>
    <div class="stat"><b id="runs">42</b><span>RUNS</span></div>
    <div class="stat"><b id="balls">24</b><span>BALLS</span></div>
    <div class="stat"><b id="sr">175.0</b><span>SR</span></div>
  </div>
  <script src="script.js"></script>
</body>
</html>`;

const STARTER_LOWER_THIRD_CSS = `html, body { margin: 0; width: 100%; height: 100%; background: transparent; overflow: hidden; font-family: 'Segoe UI', Inter, system-ui, sans-serif; }
body { display: flex; align-items: flex-end; padding: 0 0 120px 80px; box-sizing: border-box; }
.lower-third { display: flex; align-items: center; gap: 24px; padding: 22px 34px; color: #fff; background: linear-gradient(110deg,#06152f,#0b2a5b); border-left: 5px solid #22d3ee; border-radius: 0 14px 14px 0; box-shadow: 0 24px 60px rgba(0,0,0,.5); transform: translateX(-40px); opacity: 0; transition: all .45s cubic-bezier(.22,1,.36,1); }
body.enter .lower-third, body.ready .lower-third { transform: translateX(0); opacity: 1; }
.photo { width: 86px; height: 86px; border-radius: 50%; display: grid; place-items: center; background: linear-gradient(145deg,#22d3ee,#3b82f6); color: #03101e; font-size: 28px; font-weight: 900; }
.kicker { font-size: 11px; letter-spacing: .2em; color: #9fb3d1; font-weight: 800; }
.name { font-size: 30px; font-weight: 900; margin-top: 4px; }
.role { font-size: 13px; color: #9fb3d1; margin-top: 4px; }
.stat { text-align: center; padding-left: 18px; border-left: 1px solid rgba(159,179,209,.25); }
.stat b { display: block; font-size: 26px; font-weight: 900; }
.stat span { font-size: 9px; letter-spacing: .14em; color: #9fb3d1; }
`;

const STARTER_LOWER_THIRD_JS = `window.BroadcastGraphics = window.BroadcastGraphics || {};
window.BroadcastGraphics.update = function (data) {
  const b = (data.batters && data.batters[0]) || {};
  const team = data.battingTeam || {};
  const set = (id, value) => { const el = document.getElementById(id); if (el) el.textContent = value == null ? '' : String(value); };
  set('initials', String(b.name || 'P').split(/\\s+/).map((p) => p[0]).slice(0, 2).join('').toUpperCase());
  set('name', b.name || 'Player');
  set('role', (team.name || '') + ' · Batter');
  set('runs', b.runs ?? 0);
  set('balls', b.balls ?? 0);
  set('sr', b.strikeRate ?? '0.0');
  document.body.classList.add('ready');
};
window.BroadcastGraphics.enter = function () { document.body.classList.add('enter'); };
window.BroadcastGraphics.exit = function () { document.body.classList.remove('enter'); };
`;

const starterFiles = () => [
  { path: 'scoreboard/index.html', kind: 'html', content: STARTER_SCOREBOARD },
  { path: 'scoreboard/style.css', kind: 'css', content: STARTER_SCOREBOARD_CSS },
  { path: 'scoreboard/script.js', kind: 'js', content: STARTER_SCOREBOARD_JS },
  { path: 'lower-third/index.html', kind: 'html', content: STARTER_LOWER_THIRD },
  { path: 'lower-third/style.css', kind: 'css', content: STARTER_LOWER_THIRD_CSS },
  { path: 'lower-third/script.js', kind: 'js', content: STARTER_LOWER_THIRD_JS },
];

const defaultManifest = (name) => ({
  name,
  version: '1.0.0',
  canvas: { width: 1920, height: 1080 },
  graphics: [
    { key: 'scoreboard', name: 'Live Scoreboard', file: 'scoreboard/index.html', width: 1920, height: 1080 },
    { key: 'lower-third', name: 'Player Lower Third', file: 'lower-third/index.html', width: 1920, height: 1080 },
  ],
});

async function createPackage({ name, slug, description = '', version = '1.0.0', manifest, files, status = 'draft' }) {
  const id = newId('pkg_');
  const finalSlug = slugify(slug || name);
  const existing = await one('SELECT id FROM graphics_packages WHERE slug = $1', [finalSlug]);
  const uniqueSlug = existing ? `${finalSlug}-${Date.now().toString(36).slice(-4)}` : finalSlug;
  const createdAt = now();
  const finalManifest = manifest && typeof manifest === 'object' ? manifest : defaultManifest(name);
  await q(
    `INSERT INTO graphics_packages (id, name, slug, version, description, status, manifest, created_at, updated_at)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$8)`,
    [id, name, uniqueSlug, version, description, status, JSON.stringify(finalManifest), createdAt],
  );
  const seed = Array.isArray(files) && files.length ? files : starterFiles();
  for (const file of seed) {
    if (!safePath(file.path)) continue;
    await q(
      `INSERT INTO package_files (package_id, path, kind, content, updated_at)
       VALUES ($1,$2,$3,$4,$5)`,
      [id, file.path, file.kind || 'text', String(file.content || ''), now()],
    );
  }
  return one('SELECT * FROM graphics_packages WHERE id = $1', [id]);
}

export async function seedStarterPackage() {
  if (await one('SELECT id FROM graphics_packages LIMIT 1')) return;
  const pkg = await createPackage({
    name: 'Premium Cricket Starter',
    slug: 'premium-cricket-starter',
    description: 'Pure HTML/CSS/JS scoreboard and player lower third.',
    status: 'published',
  });
  console.log('package ', pkg.slug);
}

// ------------------------------------------------------------------ public
packageApi.get('/packages', async (_req, res) => {
  const rows = await many(
    "SELECT * FROM graphics_packages WHERE status = 'published' ORDER BY name",
  );
  res.json(rows.map(expose));
});

packageApi.get('/packages/:slug', async (req, res) => {
  const row = await packageBySlug(req.params.slug);
  if (!row || row.status !== 'published') return res.status(404).json({ error: 'package not found' });
  res.json(expose(row));
});

// ------------------------------------------------------------------- admin
packageApi.get('/admin/packages', requireAdmin, async (_req, res) => {
  const rows = await many(
    `SELECT p.*,
       (SELECT COUNT(*) FROM package_files f WHERE f.package_id = p.id) AS file_count
     FROM graphics_packages p ORDER BY p.updated_at DESC`,
  );
  res.json(rows.map((row) => ({ ...expose(row), fileCount: Number(row.file_count ?? 0) })));
});

packageApi.post('/admin/packages', requireAdmin, async (req, res) => {
  const name = String(req.body?.name || '').trim();
  if (!name) return res.status(400).json({ error: 'name required' });
  const pkg = await createPackage({
    name,
    slug: req.body?.slug,
    description: req.body?.description,
    version: req.body?.version,
    manifest: req.body?.manifest,
    files: req.body?.files,
    status: req.body?.status === 'published' ? 'published' : 'draft',
  });
  res.status(201).json({ ...expose(pkg), files: await filesOf(pkg.id) });
});

packageApi.get('/admin/packages/:id', requireAdmin, async (req, res) => {
  const pkg = await one('SELECT * FROM graphics_packages WHERE id = $1', [req.params.id]);
  if (!pkg) return res.status(404).json({ error: 'package not found' });
  res.json({ ...expose(pkg), files: await filesOf(pkg.id), assets: await assetsOf(pkg.id) });
});

packageApi.patch('/admin/packages/:id', requireAdmin, async (req, res) => {
  const pkg = await one('SELECT * FROM graphics_packages WHERE id = $1', [req.params.id]);
  if (!pkg) return res.status(404).json({ error: 'package not found' });
  const body = req.body || {};
  const status = ['draft', 'published', 'archived'].includes(body.status) ? body.status : pkg.status;
  await q(
    `UPDATE graphics_packages SET name=$1, slug=$2, version=$3, description=$4, status=$5, manifest=$6, updated_at=$7 WHERE id=$8`,
    [
      String(body.name ?? pkg.name).trim() || pkg.name,
      slugify(body.slug ?? pkg.slug),
      String(body.version ?? pkg.version),
      String(body.description ?? pkg.description),
      status,
      JSON.stringify(body.manifest ?? pkg.manifest ?? {}),
      now(),
      pkg.id,
    ],
  );
  res.json({ ...expose(await one('SELECT * FROM graphics_packages WHERE id = $1', [pkg.id])), files: await filesOf(pkg.id), assets: await assetsOf(pkg.id) });
});

packageApi.delete('/admin/packages/:id', requireAdmin, async (req, res) => {
  await q('DELETE FROM graphics_packages WHERE id = $1', [req.params.id]);
  res.json({ ok: true });
});

packageApi.post('/admin/packages/:id/duplicate', requireAdmin, async (req, res) => {
  const pkg = await one('SELECT * FROM graphics_packages WHERE id = $1', [req.params.id]);
  if (!pkg) return res.status(404).json({ error: 'package not found' });
  const files = (await filesOf(pkg.id)).map((f) => ({ path: f.path, kind: f.kind, content: f.content }));
  const copy = await createPackage({
    name: `${pkg.name} Copy`,
    slug: `${pkg.slug}-copy`,
    description: pkg.description,
    version: pkg.version,
    manifest: pkg.manifest,
    files,
    status: 'draft',
  });
  const assets = await assetsOf(pkg.id);
  for (const asset of assets) {
    await q(
      `INSERT INTO package_assets (id, package_id, path, name, mime, data_url, size, created_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
      [newId('pa_'), copy.id, asset.path, asset.name, asset.mime, asset.data_url, asset.size, now()],
    );
  }
  res.status(201).json({ ...expose(copy), files: await filesOf(copy.id), assets: await assetsOf(copy.id) });
});

packageApi.get('/admin/packages/:id/export', requireAdmin, async (req, res) => {
  const pkg = await one('SELECT * FROM graphics_packages WHERE id = $1', [req.params.id]);
  if (!pkg) return res.status(404).json({ error: 'package not found' });
  res.json({
    format: 'crikapp-package-v1',
    package: expose(pkg),
    files: (await filesOf(pkg.id)).map(({ path, kind, content }) => ({ path, kind, content })),
    assets: (await assetsOf(pkg.id)).map(({ path, name, mime, data_url, size }) => ({ path, name, mime, dataUrl: data_url, size })),
  });
});

packageApi.post('/admin/packages/import', requireAdmin, async (req, res) => {
  const body = req.body || {};
  const source = body.package || body;
  const name = String(source.name || 'Imported package');
  const files = (body.files || source.files || []).map((f) => ({ path: f.path, kind: f.kind, content: f.content }));
  if (!files.length) return res.status(400).json({ error: 'package contains no files' });
  const pkg = await createPackage({
    name,
    slug: source.slug || name,
    description: source.description || '',
    version: source.version || '1.0.0',
    manifest: source.manifest,
    files,
    status: 'draft',
  });
  for (const asset of body.assets || []) {
    if (!safePath(asset.path) || !String(asset.dataUrl || '').startsWith('data:')) continue;
    await q(
      `INSERT INTO package_assets (id, package_id, path, name, mime, data_url, size, created_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
      [newId('pa_'), pkg.id, asset.path, asset.name || asset.path, asset.mime || 'image/png', asset.dataUrl, Number(asset.size || 0), now()],
    );
  }
  res.status(201).json({ ...expose(pkg), files: await filesOf(pkg.id), assets: await assetsOf(pkg.id) });
});

packageApi.put('/admin/packages/:id/files', requireAdmin, async (req, res) => {
  const pkg = await one('SELECT * FROM graphics_packages WHERE id = $1', [req.params.id]);
  if (!pkg) return res.status(404).json({ error: 'package not found' });
  const files = Array.isArray(req.body?.files) ? req.body.files : [];
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query('DELETE FROM package_files WHERE package_id = $1', [pkg.id]);
    for (const file of files) {
      if (!safePath(file.path)) continue;
      await client.query(
        `INSERT INTO package_files (package_id, path, kind, content, updated_at)
         VALUES ($1,$2,$3,$4,$5)`,
        [pkg.id, file.path, file.kind || 'text', String(file.content || ''), now()],
      );
    }
    await client.query('UPDATE graphics_packages SET updated_at=$1 WHERE id=$2', [now(), pkg.id]);
    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
  res.json({ ...expose(await one('SELECT * FROM graphics_packages WHERE id = $1', [pkg.id])), files: await filesOf(pkg.id), assets: await assetsOf(pkg.id) });
});

packageApi.post('/admin/packages/:id/files', requireAdmin, async (req, res) => {
  const pkg = await one('SELECT * FROM graphics_packages WHERE id = $1', [req.params.id]);
  if (!pkg) return res.status(404).json({ error: 'package not found' });
  const file = req.body || {};
  if (!safePath(file.path)) return res.status(400).json({ error: 'invalid path' });
  await q(
    `INSERT INTO package_files (package_id, path, kind, content, updated_at)
     VALUES ($1,$2,$3,$4,$5)
     ON CONFLICT (package_id, path) DO UPDATE SET kind=EXCLUDED.kind, content=EXCLUDED.content, updated_at=EXCLUDED.updated_at`,
    [pkg.id, file.path, file.kind || 'text', String(file.content || ''), now()],
  );
  await q('UPDATE graphics_packages SET updated_at=$1 WHERE id=$2', [now(), pkg.id]);
  res.json({ ...expose(await one('SELECT * FROM graphics_packages WHERE id = $1', [pkg.id])), files: await filesOf(pkg.id), assets: await assetsOf(pkg.id) });
});

packageApi.delete('/admin/packages/:id/files', requireAdmin, async (req, res) => {
  const path = String(req.query.path || '');
  if (!safePath(path)) return res.status(400).json({ error: 'invalid path' });
  await q('DELETE FROM package_files WHERE package_id = $1 AND path = $2', [req.params.id, path]);
  res.json({ ok: true });
});

packageApi.post('/admin/packages/:id/assets', requireAdmin, async (req, res) => {
  const pkg = await one('SELECT * FROM graphics_packages WHERE id = $1', [req.params.id]);
  if (!pkg) return res.status(404).json({ error: 'package not found' });
  const path = String(req.body?.path || '').trim();
  const dataUrl = String(req.body?.dataUrl || '');
  if (!safePath(path)) return res.status(400).json({ error: 'invalid asset path' });
  if (!dataUrl.startsWith('data:')) return res.status(400).json({ error: 'dataUrl required' });
  if (dataUrl.length > 3_000_000) return res.status(413).json({ error: 'asset too large (max ~2 MB)' });
  const mime = dataUrl.slice(5, dataUrl.indexOf(';')) || 'image/png';
  await q(
    `INSERT INTO package_assets (id, package_id, path, name, mime, data_url, size, created_at)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
     ON CONFLICT (package_id, path) DO UPDATE SET mime=EXCLUDED.mime, data_url=EXCLUDED.data_url, size=EXCLUDED.size`,
    [newId('pa_'), pkg.id, path, String(req.body?.name || path), mime, dataUrl, Number(req.body?.size || dataUrl.length), now()],
  );
  res.status(201).json({ ok: true, path });
});

packageApi.delete('/admin/packages/:id/assets/:assetId', requireAdmin, async (req, res) => {
  await q('DELETE FROM package_assets WHERE id = $1 AND package_id = $2', [req.params.assetId, req.params.id]);
  res.json({ ok: true });
});

// Create a package from an existing HTML theme (bridges the visual theme editor).
packageApi.post('/admin/packages/from-theme', requireAdmin, async (req, res) => {
  const themeId = String(req.body?.themeId || '');
  const theme = await one('SELECT * FROM broadcast_themes WHERE id = $1', [themeId]);
  if (!theme) return res.status(404).json({ error: 'theme not found' });
  const components = await many('SELECT * FROM theme_components WHERE theme_id = $1 ORDER BY sort_order', [themeId]);
  if (!components.length) return res.status(400).json({ error: 'theme has no components' });
  const tokens = theme.global_tokens || {};
  const rootVars = Object.entries({
    '--tr-primary': tokens.primary,
    '--tr-secondary': tokens.secondary,
    '--tr-accent': tokens.accent,
    '--tr-text': tokens.text,
    '--tr-muted': tokens.muted,
    '--tr-panel': tokens.panel,
    '--tr-border': tokens.border,
    '--tr-radius': tokens.radius != null ? `${tokens.radius}px` : null,
    '--tr-shadow': tokens.shadow,
    '--tr-font': tokens.font,
  }).filter(([, v]) => v != null).map(([k, v]) => `${k}:${v};`).join('');
  const files = [];
  const graphics = [];
  for (const component of components) {
    const config = component.config || {};
    const folder = component.component_key;
    const html = `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><style>:root{${rootVars}}</style><link rel="stylesheet" href="style.css"></head>
<body><div id="graphic">${config.html || '<div class="missing">No HTML in this component.</div>'}</div><script src="script.js"></script></body></html>`;
    const css = `html,body{margin:0;width:100%;height:100%;background:transparent;overflow:hidden}\n${config.css || ''}`;
    const js = `window.BroadcastGraphics = window.BroadcastGraphics || {};
function tvGet(obj, path) { return String(path).split('.').reduce(function (o, k) { return o == null ? undefined : o[k]; }, obj); }
function tvValue(value) { if (value == null) return ''; if (Array.isArray(value)) return value.join(', '); if (typeof value === 'object') return ''; return String(value); }
function tvReplace(text, data) { return String(text).replace(/\\{\\{(\\w+(?:\\.\\w+)*)\\}\\}/g, function (_, path) { return tvValue(tvGet(data, path)); }); }
function tvWalk(root, data) {
  var walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
  var node;
  while ((node = walker.nextNode())) { if (node.nodeValue.indexOf('{{') >= 0) node.nodeValue = tvReplace(node.nodeValue, data); }
  root.querySelectorAll('*').forEach(function (el) { ['src','href'].forEach(function (attr) { var v = el.getAttribute(attr); if (v && v.indexOf('{{') >= 0) el.setAttribute(attr, tvReplace(v, data)); }); });
}
window.BroadcastGraphics.update = function (data) { tvWalk(document.getElementById('graphic') || document.body, data || {}); document.body.classList.add('ready'); };
window.BroadcastGraphics.enter = function () { document.body.classList.add('enter'); };
window.BroadcastGraphics.exit = function () { document.body.classList.remove('enter'); };`;
    files.push({ path: `${folder}/index.html`, kind: 'html', content: html });
    files.push({ path: `${folder}/style.css`, kind: 'css', content: css });
    files.push({ path: `${folder}/script.js`, kind: 'js', content: js });
    graphics.push({ key: folder, name: component.name, file: `${folder}/index.html`, width: config.w || 1920, height: config.h || 1080 });
  }
  const pkg = await createPackage({
    name: String(req.body?.name || `${theme.name} Package`),
    slug: theme.name,
    description: `Generated from theme ${theme.name}`,
    manifest: { name: theme.name, version: theme.version, canvas: { width: theme.canvas_width, height: theme.canvas_height }, graphics },
    files,
    status: 'draft',
  });
  res.status(201).json({ ...expose(pkg), files: await filesOf(pkg.id), assets: await assetsOf(pkg.id) });
});
