import { Router } from 'express';
import AdmZip from 'adm-zip';
import { many, newId, now, one, pool, q } from './db.js';
import { requireAdmin } from './auth.js';

export const packageApi = Router();

const slugify = (value) =>
  String(value || 'overlay')
    .toLowerCase()
    .trim()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 60) || 'overlay';

const safePath = (path) => {
  const value = String(path || '').replace(/\\/g, '/').replace(/^\.\//, '');
  return (
    value.length > 0 &&
    !value.startsWith('/') &&
    !value.includes('../') &&
    value !== '..' &&
    !value.includes('\0')
  );
};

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

const BINARY_EXT = new Set([
  'png', 'jpg', 'jpeg', 'webp', 'gif', 'ico', 'woff', 'woff2', 'ttf', 'otf',
  'mp3', 'wav', 'm4a', 'mp4', 'webm', 'mov', 'pdf',
]);

const MIME = {
  png: 'image/png',
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  webp: 'image/webp',
  gif: 'image/gif',
  ico: 'image/x-icon',
  woff: 'font/woff',
  woff2: 'font/woff2',
  ttf: 'font/ttf',
  otf: 'font/otf',
  mp3: 'audio/mpeg',
  wav: 'audio/wav',
  m4a: 'audio/mp4',
  mp4: 'video/mp4',
  webm: 'video/webm',
  mov: 'video/quicktime',
  pdf: 'application/pdf',
};

const extensionOf = (path) => path.split('.').pop()?.toLowerCase() || '';
const isBinary = (path) => BINARY_EXT.has(extensionOf(path));

function normalizeEntry(name) {
  return String(name || '')
    .replace(/\\/g, '/')
    .replace(/^\.\//, '')
    .replace(/\/+/g, '/');
}

function readZipFiles(buffer) {
  const zip = new AdmZip(buffer);
  const entries = zip.getEntries().filter((entry) => {
    const name = normalizeEntry(entry.entryName);
    return !entry.isDirectory && name && !name.startsWith('__MACOSX/') && !/\/?\.DS_Store$/.test(name);
  });
  if (!entries.length) throw new Error('ZIP is empty');

  const names = entries.map((entry) => normalizeEntry(entry.entryName));
  const firstParts = new Set(
    names.map((name) => (name.includes('/') ? name.split('/')[0] : '')),
  );
  const stripRoot = firstParts.size === 1 && !firstParts.has('') ? `${[...firstParts][0]}/` : '';

  const files = [];
  for (let i = 0; i < entries.length; i += 1) {
    let path = names[i];
    if (stripRoot && path.startsWith(stripRoot)) path = path.slice(stripRoot.length);
    if (!safePath(path)) continue;
    const data = entries[i].getData();
    if (data.length > 12_000_000) throw new Error(`${path} is too large (max 12 MB per file)`);
    files.push({ path, data });
  }
  if (!files.length) throw new Error('ZIP contains no usable files');
  return files;
}

function decodeDataUrl(value) {
  const text = String(value || '');
  const comma = text.indexOf(',');
  if (!text.startsWith('data:') || comma < 0) throw new Error('ZIP upload is missing');
  const meta = text.slice(0, comma);
  const payload = text.slice(comma + 1);
  const buffer = /;base64/i.test(meta)
    ? Buffer.from(payload, 'base64')
    : Buffer.from(decodeURIComponent(payload), 'binary');
  if (!buffer.length) throw new Error('ZIP upload is empty');
  if (buffer.length > 30_000_000) throw new Error('ZIP is too large (max 30 MB)');
  return buffer;
}

function parseJson(text) {
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

const findFile = (files, matcher) => files.find((file) => matcher(file.path));

/* ------------------------------------------------------------- ticker builder */

function neonTickerFiles(theme = {}) {
  const palette = theme.palette || {};
  const bg = palette.bg || '#050c11';
  const bgAlt = palette.bgAlt || '#081a24';
  const ink = palette.ink || '#eafcff';
  const muted = palette.muted || '#8fb8c6';
  const accent = palette.accent || '#00e5ff';
  const accent2 = palette.accent2 || '#ff7a1a';
  const display = theme.fonts?.display || 'Chakra Petch';
  const body = theme.fonts?.body || 'Barlow';
  const rgba = (hex, alpha) => {
    const value = String(hex).replace('#', '');
    const full = value.length === 3 ? value.split('').map((c) => c + c).join('') : value;
    const n = parseInt(full, 16);
    return `rgba(${(n >> 16) & 255},${(n >> 8) & 255},${n & 255},${alpha})`;
  };

  const html = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1"/>
<title>Neon Strike Ticker</title>
<link rel="preconnect" href="https://fonts.googleapis.com"/>
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin/>
<link href="https://fonts.googleapis.com/css2?family=Barlow:wght@500;600;700&family=Chakra+Petch:wght@500;600;700&display=swap" rel="stylesheet"/>
<link rel="stylesheet" href="style.css"/>
</head>
<body>
  <div class="neon-ticker">
    <div class="tk-label"><b>LIVE</b><i></i></div>
    <div class="tk-viewport"><div class="tk-track" id="track"></div></div>
    <div class="tk-edge"><span></span><span></span></div>
  </div>
  <script src="script.js"></script>
</body>
</html>`;

  const css = `:root{--bg:${bg};--bg2:${bgAlt};--ink:${ink};--muted:${muted};--accent:${accent};--accent2:${accent2};}
html,body{margin:0;width:100%;height:100%;background:transparent;overflow:hidden;font-family:'${body}',sans-serif;}
body{display:flex;align-items:flex-end;justify-content:center;padding:0 42px 34px;box-sizing:border-box;}
.neon-ticker{position:relative;display:flex;align-items:stretch;width:100%;max-width:1836px;height:66px;
  background:linear-gradient(100deg,var(--bg) 0%,var(--bg2) 72%,var(--bg) 100%);
  border-top:2px solid var(--accent);
  box-shadow:0 0 26px ${rgba(accent, 0.35)},0 18px 40px rgba(0,0,0,.45);
  transform:translateY(24px);opacity:0;transition:transform .5s cubic-bezier(.22,1,.36,1),opacity .5s ease;}
body.ready .neon-ticker,body.enter .neon-ticker{transform:translateY(0);opacity:1;}
.tk-label{position:relative;display:flex;align-items:center;justify-content:center;width:150px;flex:0 0 150px;
  background:${accent};color:var(--bg);
  clip-path:polygon(0 0,100% 0,86% 100%,0 100%);z-index:2;}
.tk-label b{font-family:'${display}',sans-serif;font-size:22px;font-weight:700;letter-spacing:.14em;transform:translateX(-7px);}
.tk-label i{position:absolute;right:16px;top:50%;width:8px;height:8px;border-radius:50%;background:var(--bg);
  transform:translateY(-50%);box-shadow:0 0 0 4px ${rgba(bg, 0.25)};animation:tk-pulse 1.4s ease-in-out infinite;}
.tk-viewport{position:relative;flex:1;overflow:hidden;display:flex;align-items:center;
  mask-image:linear-gradient(90deg,transparent,#000 28px,#000 calc(100% - 28px),transparent);}
.tk-track{display:flex;align-items:center;gap:0;white-space:nowrap;will-change:transform;padding-left:26px;}
.tk-item{display:inline-flex;align-items:center;gap:16px;padding:0 26px;font-size:21px;font-weight:600;color:var(--ink);
  letter-spacing:.015em;text-transform:uppercase;line-height:1;}
.tk-kind{font-family:'${display}',sans-serif;font-size:11px;font-weight:700;letter-spacing:.16em;color:var(--bg);
  background:var(--accent);padding:5px 9px 4px;clip-path:polygon(0 0,100% 0,88% 100%,0 100%);}
.tk-item.score .tk-kind{background:var(--accent2);}
.tk-item.promo .tk-kind{background:var(--ink);}
.tk-sep{width:8px;height:8px;background:var(--accent);transform:rotate(45deg);opacity:.8;}
.tk-edge{position:absolute;right:0;top:0;bottom:0;width:190px;pointer-events:none;
  background:linear-gradient(270deg,var(--bg) 18%,transparent);}
.tk-edge span{position:absolute;right:0;height:100%;width:16px;background:var(--accent2);transform:skewX(-18deg);}
.tk-edge span:first-child{right:38px;width:6px;background:var(--accent);opacity:.75;}
@keyframes neon-marquee{from{transform:translateX(0)}to{transform:translateX(-50%)}}
@keyframes tk-pulse{0%,100%{opacity:.35}50%{opacity:1}}
body.enter .neon-ticker{animation:tk-in .6s cubic-bezier(.22,1,.36,1) both;}
@keyframes tk-in{from{transform:translateY(40px);opacity:0}to{transform:translateY(0);opacity:1}}`;

  const js = `(function () {
  var track = document.getElementById('track');
  var signature = '';
  var LABEL = { score: 'SCORE', news: 'NEWS', promo: 'OFFER' };
  function esc(value) {
    return String(value == null ? '' : value).replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  }
  function render(items) {
    if (!Array.isArray(items) || !items.length) {
      track.innerHTML = '<span class="tk-item"><span class="tk-kind">LIVE</span>WAITING FOR TICKER CONTENT</span>';
      document.body.classList.add('ready');
      return;
    }
    var next = JSON.stringify(items.map(function (item) { return [item.id, item.text, item.kind]; }));
    if (next === signature) return;
    signature = next;
    var one = items.map(function (item) {
      var kind = String(item.kind || 'news').toLowerCase();
      return '<span class="tk-item ' + kind + '"><span class="tk-kind">' + (LABEL[kind] || 'NEWS') + '</span>' +
        esc(item.text) + '<span class="tk-sep"></span></span>';
    }).join('');
    track.innerHTML = one + one;
    track.style.animation = 'none';
    void track.offsetWidth;
    requestAnimationFrame(function () {
      var half = track.scrollWidth / 2;
      var duration = Math.max(18, half / 108);
      track.style.animation = 'neon-marquee ' + duration + 's linear infinite';
      document.body.classList.add('ready');
    });
  }
  async function load() {
    try {
      var res = await fetch('/api/tickers', { cache: 'no-store' });
      render(res.ok ? await res.json() : []);
    } catch (err) {
      render([]);
    }
  }
  window.BroadcastGraphics = window.BroadcastGraphics || {};
  window.BroadcastGraphics.init = function () { load(); };
  window.BroadcastGraphics.update = function () { load(); };
  window.BroadcastGraphics.enter = function () { document.body.classList.add('enter'); load(); };
  window.BroadcastGraphics.exit = function () { document.body.classList.remove('enter'); };
  load();
  setInterval(load, 5000);
})();`;

  return [
    { path: 'ticker/index.html', kind: 'html', content: html },
    { path: 'ticker/style.css', kind: 'css', content: css },
    { path: 'ticker/script.js', kind: 'js', content: js },
  ];
}

/* ------------------------------------------------------------- zip conversion */

function importedManifest({ name, version, description, theme, cmsManifest, files }) {
  const graphics = [];
  const seen = new Set();

  const themeGraphics = Array.isArray(theme?.graphics) ? theme.graphics : [];
  for (const graphic of themeGraphics) {
    const key = String(graphic.key || graphic.id || graphic.name || '').replace(/^graphic-theme-[a-z0-9-]+-/, '').trim();
    if (!key || seen.has(key)) continue;
    seen.add(key);
    graphics.push({
      key,
      name: String(graphic.name || key),
      file: 'renderer/index.html',
      width: Number(graphic.width || theme?.dimensions?.width || cmsManifest?.dimensions?.width || 1920),
      height: Number(graphic.height || theme?.dimensions?.height || cmsManifest?.dimensions?.height || 1080),
    });
  }

  const sourceGraphics = Array.isArray(cmsManifest?.graphics) ? cmsManifest.graphics : [];
  for (const graphic of sourceGraphics) {
    if (typeof graphic === 'string') {
      const key = slugify(graphic);
      if (seen.has(key)) continue;
      seen.add(key);
      const file = findFile(files, (path) => path === `${graphic}/index.html`)
        || findFile(files, (path) => path.endsWith(`${graphic}.html`))
        || 'index.html';
      graphics.push({ key, name: graphic, file, width: 1920, height: 1080 });
      continue;
    }
    const key = String(graphic?.key || graphic?.id || '').trim();
    const file = String(graphic?.file || graphic?.path || '').trim();
    if (!key || !file || seen.has(key)) continue;
    seen.add(key);
    graphics.push({
      key,
      name: String(graphic.name || key),
      file,
      width: Number(graphic.width || 1920),
      height: Number(graphic.height || 1080),
    });
  }

  if (!graphics.length) {
    for (const file of files) {
      if (!/\.html?$/i.test(file.path)) continue;
      if (/(^|\/)index\.html?$/i.test(file.path) === false && file.path.split('/').length > 2) continue;
      const key = slugify(file.path.replace(/\.html?$/i, '').replace(/\/index$/i, '') || 'graphic');
      if (seen.has(key)) continue;
      seen.add(key);
      graphics.push({ key, name: key, file: file.path, width: 1920, height: 1080 });
    }
  }

  if (theme && graphics.length) {
    const tickerKey = 'ticker';
    if (!seen.has(tickerKey)) {
      graphics.push({ key: tickerKey, name: 'Neon Ticker', file: 'ticker/index.html', width: 1920, height: 1080 });
    }
  }

  return {
    name,
    version,
    description,
    source: theme ? 'cricket-motion-studio' : 'zip',
    canvas: {
      width: Number(theme?.dimensions?.width || cmsManifest?.dimensions?.width || cmsManifest?.canvas?.width || 1920),
      height: Number(theme?.dimensions?.height || cmsManifest?.dimensions?.height || cmsManifest?.canvas?.height || 1080),
    },
    palette: theme?.palette || null,
    fonts: theme?.fonts || null,
    graphics,
  };
}

async function createPackage({ name, slug, description = '', version = '1.0.0', manifest, files = [], assets = [], status = 'draft', replace = false }) {
  const finalSlug = slugify(slug || name);
  const existing = await one('SELECT id FROM graphics_packages WHERE slug = $1', [finalSlug]);
  const resolvedSlug = existing && !replace ? `${finalSlug}-${Date.now().toString(36).slice(-4)}` : finalSlug;
  if (existing && replace) await q('DELETE FROM graphics_packages WHERE id = $1', [existing.id]);

  const id = newId('pkg_');
  const createdAt = now();
  const finalManifest = manifest && typeof manifest === 'object' ? manifest : { name, version, graphics: [] };
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query(
      `INSERT INTO graphics_packages (id, name, slug, version, description, status, manifest, created_at, updated_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$8)`,
      [id, name, resolvedSlug, version, description, status, JSON.stringify(finalManifest), createdAt],
    );
    for (const file of files) {
      if (!safePath(file.path)) continue;
      await client.query(
        `INSERT INTO package_files (package_id, path, kind, content, updated_at)
         VALUES ($1,$2,$3,$4,$5)
         ON CONFLICT (package_id, path) DO UPDATE SET kind=EXCLUDED.kind, content=EXCLUDED.content, updated_at=EXCLUDED.updated_at`,
        [id, file.path, file.kind || 'text', String(file.content || ''), now()],
      );
    }
    for (const asset of assets) {
      if (!safePath(asset.path) || !String(asset.dataUrl || '').startsWith('data:')) continue;
      await client.query(
        `INSERT INTO package_assets (id, package_id, path, name, mime, data_url, size, created_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
         ON CONFLICT (package_id, path) DO UPDATE SET mime=EXCLUDED.mime, data_url=EXCLUDED.data_url, size=EXCLUDED.size`,
        [newId('pa_'), id, asset.path, asset.name || asset.path, asset.mime || 'application/octet-stream', asset.dataUrl, Number(asset.size || 0), now()],
      );
    }
    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
  return one('SELECT * FROM graphics_packages WHERE id = $1', [id]);
}

export async function importOverlayZip({ filename, dataUrl }) {
  const buffer = decodeDataUrl(dataUrl);
  const raw = readZipFiles(buffer);

  const files = [];
  const assets = [];
  const textMap = new Map();
  for (const file of raw) {
    if (isBinary(file.path)) {
      const ext = extensionOf(file.path);
      assets.push({
        path: file.path,
        name: file.path.split('/').pop(),
        mime: MIME[ext] || 'application/octet-stream',
        dataUrl: `data:${MIME[ext] || 'application/octet-stream'};base64,${file.data.toString('base64')}`,
        size: file.data.length,
      });
    } else {
      const content = file.data.toString('utf8');
      const kind = extensionOf(file.path) || 'text';
      files.push({ path: file.path, kind, content });
      textMap.set(file.path, content);
    }
  }

  const cmsManifest = parseJson(textMap.get('manifest.json') || '');
  const theme = parseJson(textMap.get('theme.json') || '');
  const hasRenderer = Boolean(findFile(files, (path) => path === 'renderer/index.html'));

  const zipBase = String(filename || 'Imported Overlay')
    .replace(/\.zip$/i, '')
    .replace(/[-_]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();

  const themeName = theme?.name || cmsManifest?.name || zipBase || 'Imported Overlay';
  const name = String(themeName);
  const slug = theme?.slug || cmsManifest?.id || zipBase;
  const version = String(theme?.version || cmsManifest?.version || '1.0.0');
  const description = String(theme?.description || cmsManifest?.description || 'Imported OBS overlay package.');

  if (theme && hasRenderer && !textMap.has('ticker/index.html')) {
    files.push(...neonTickerFiles(theme));
  }

  const manifest = importedManifest({
    name,
    version,
    description,
    theme: theme && hasRenderer ? theme : null,
    cmsManifest,
    files,
  });

  if (!manifest.graphics.length) throw new Error('ZIP contains no HTML graphics');

  const pkg = await createPackage({
    name,
    slug,
    description,
    version,
    manifest,
    files,
    assets,
    status: 'published',
    replace: true,
  });

  return pkg;
}

/* ------------------------------------------------------------------ public */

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

/* ------------------------------------------------------------------ admin */

const overlaySummary = async (row) => ({
  ...expose(row),
  fileCount: Number(
    (await one('SELECT COUNT(*) AS n FROM package_files WHERE package_id = $1', [row.id]))?.n ?? 0,
  ),
});

packageApi.get('/admin/overlays', requireAdmin, async (_req, res) => {
  const rows = await many(
    `SELECT p.*,
       (SELECT COUNT(*) FROM package_files f WHERE f.package_id = p.id) AS file_count
     FROM graphics_packages p ORDER BY p.updated_at DESC`,
  );
  res.json(rows.map((row) => ({ ...expose(row), fileCount: Number(row.file_count ?? 0) })));
});

packageApi.get('/admin/overlays/:id', requireAdmin, async (req, res) => {
  const pkg = await one('SELECT * FROM graphics_packages WHERE id = $1', [req.params.id]);
  if (!pkg) return res.status(404).json({ error: 'overlay not found' });
  res.json({ ...expose(pkg), files: await filesOf(pkg.id), assets: await assetsOf(pkg.id) });
});

packageApi.post('/admin/overlays/import', requireAdmin, async (req, res) => {
  try {
    const pkg = await importOverlayZip({
      filename: req.body?.filename,
      dataUrl: req.body?.dataUrl,
    });
    res.status(201).json(await overlaySummary(pkg));
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

packageApi.delete('/admin/overlays/:id', requireAdmin, async (req, res) => {
  await q('DELETE FROM graphics_packages WHERE id = $1', [req.params.id]);
  res.json({ ok: true });
});

// Backwards-compatible aliases for the old Packages tab.
packageApi.get('/admin/packages', requireAdmin, async (_req, res) => {
  const rows = await many(
    `SELECT p.*,
       (SELECT COUNT(*) FROM package_files f WHERE f.package_id = p.id) AS file_count
     FROM graphics_packages p ORDER BY p.updated_at DESC`,
  );
  res.json(rows.map((row) => ({ ...expose(row), fileCount: Number(row.file_count ?? 0) })));
});

packageApi.get('/admin/packages/:id', requireAdmin, async (req, res) => {
  const pkg = await one('SELECT * FROM graphics_packages WHERE id = $1', [req.params.id]);
  if (!pkg) return res.status(404).json({ error: 'package not found' });
  res.json({ ...expose(pkg), files: await filesOf(pkg.id), assets: await assetsOf(pkg.id) });
});

packageApi.delete('/admin/packages/:id', requireAdmin, async (req, res) => {
  await q('DELETE FROM graphics_packages WHERE id = $1', [req.params.id]);
  res.json({ ok: true });
});
