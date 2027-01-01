import express from 'express';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createSharedCache } from './v1/sharedCache.js';

const PUBLIC = join(dirname(fileURLToPath(import.meta.url)), '..', 'public');
const APP = 'com.actiscore.acticos';
const PLAY_STORE = `https://play.google.com/store/apps/details?id=${APP}`;

const isAndroid = (agent) => /android/i.test(agent) && !/whatsapp|bot\b/i.test(agent);
/** Chrome and its relatives open an installed app from an intent: address; browsers inside other apps do not. */
const opensApps = (agent) => isAndroid(agent) && /chrome\/\d/i.test(agent) && !/; wv\)|FBA[NV]|Instagram|Line\//i.test(agent);

const escapeHtml = (value) =>
  String(value ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const isWebAddress = (value) => /^https?:\/\/[^\s"'<>]+$/i.test(String(value || ''));

function dates(row) {
  const text = (ms) =>
    new Date(Number(ms)).toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'Asia/Kolkata' });
  if (row.start_date == null) return '';
  return row.end_date != null && Number(row.end_date) !== Number(row.start_date)
    ? `${text(row.start_date)} – ${text(row.end_date)}`
    : text(row.start_date);
}

/**
 * Web pages behind shared links: / (get the app), /t/<tournament>, /m/<match>,
 * /invite/<x> and /p/<handle>. A phone that has the app opens it instead.
 * Tournaments and matches carry their own title and picture, which WhatsApp and
 * others show under the link.
 */
export function createSharePages({ store, publicBase, now = () => Date.now(), logger = console }) {
  const templates = {
    tournament: readFileSync(join(PUBLIC, 'tournament.html'), 'utf8'),
    match: readFileSync(join(PUBLIC, 'match.html'), 'utf8'),
  };
  const pages = createSharedCache({ ttlMs: 60_000, now });
  const logo = `${publicBase}/share-logo.png`;

  const withPreview = (template, { title, description, image, path }) => {
    const tags = [
      `<title>${escapeHtml(title)}</title>`,
      `<meta name="description" content="${escapeHtml(description)}" />`,
      '<meta property="og:type" content="website" />',
      '<meta property="og:site_name" content="ActiScore" />',
      `<meta property="og:title" content="${escapeHtml(title)}" />`,
      `<meta property="og:description" content="${escapeHtml(description)}" />`,
      `<meta property="og:url" content="${escapeHtml(publicBase + path)}" />`,
      `<meta property="og:image" content="${escapeHtml(image)}" />`,
      `<meta name="twitter:card" content="${image === logo ? 'summary' : 'summary_large_image'}" />`,
    ].join('\n');
    return template
      .replace(/<title>[\s\S]*?<\/title>/, () => tags)
      .replace(/\n<meta name="description" content="(?:View tournament|Match on)[^>]*>/, '');
  };

  const tournamentPreview = async (id) => {
    const row = await store.getTournament(id);
    if (!row || (row.state || 'published') === 'draft') {
      return { title: 'Tournament — ActiScore', description: 'Fixtures, points table and live scores on ActiScore.', image: logo };
    }
    return {
      title: `${row.name} — ActiScore`,
      description: [row.city, dates(row), 'Fixtures, points table and live scores'].filter(Boolean).join(' · '),
      image: [row.banner_url, row.logo_url].find(isWebAddress) || logo,
    };
  };
  const matchPreview = async (id) => {
    const match = await store.getMatch(id);
    if (!match) return { title: 'Match — ActiScore', description: 'Live scores and scorecards on ActiScore.', image: logo };
    const [teamA, teamB] = await Promise.all([store.getTeam(match.team_a_id), store.getTeam(match.team_b_id)]);
    return {
      title: `${teamA?.name || 'Team A'} vs ${teamB?.name || 'Team B'} — ActiScore`,
      description: [
        match.tournament,
        match.result_text || (match.status === 'live' ? 'Live now' : ''),
        'Scorecard and live score',
      ].filter(Boolean).join(' · '),
      image: logo,
    };
  };

  const host = new URL(publicBase).host;
  /**
   * Opens `path` in the app when the phone has it, and `fallback` when not.
   * False when this browser cannot do that. ?web=1 always means the web page.
   */
  const openApp = (req, res, path, fallback) => {
    res.vary('User-Agent');
    if (req.query.web !== undefined || !opensApps(String(req.get('user-agent') || ''))) return false;
    res
      .set('Cache-Control', 'no-store')
      .redirect(302, `intent://${host}${path}#Intent;scheme=https;package=${APP};S.browser_fallback_url=${encodeURIComponent(fallback)};end`);
    return true;
  };

  const page = (kind, letter, preview) => async (req, res) => {
    const id = String(req.params.id);
    const path = `/${letter}/${encodeURIComponent(id)}`;
    // The QR code of a scorer: the app needs its code to take the match over.
    const code = String(req.query.scorer ?? '');
    const scorer = /^[A-Za-z0-9._-]{1,64}$/.test(code) ? `?scorer=${code}` : '';
    // Without the app the page still shows everything, registration included.
    if (openApp(req, res, path + scorer, `${publicBase}${path}?web=1`)) return;
    let html;
    try {
      html = await pages.get(`${kind} ${id}`, async () => withPreview(templates[kind], { ...(await preview(id)), path }));
    } catch (err) {
      // The page itself still works; only the preview is missing.
      logger.warn?.(`[share] no preview: ${err.message}`);
      html = templates[kind];
    }
    res.set('Cache-Control', 'public, max-age=60').type('html').send(html);
  };

  const appPage = withPreview(readFileSync(join(PUBLIC, 'app.html'), 'utf8'), {
    title: 'ActiScore: live cricket scores',
    description: 'Get the app for live cricket scores, tournaments and stats.',
    image: logo,
    path: '/',
  });

  const router = express.Router();
  // "Invite friends" sends this link: the app when it is there, else Google
  // Play. The services that draw the preview under the link get the page.
  router.get('/', (req, res) => {
    // Every version of the app takes /p/ links; this one just opens Home.
    if (openApp(req, res, '/p/actiscore', PLAY_STORE)) return undefined;
    res.set('Cache-Control', 'no-store');
    if (req.query.web === undefined && isAndroid(String(req.get('user-agent') || ''))) return res.redirect(302, PLAY_STORE);
    return res.type('html').send(appPage);
  });
  // These only work in the app, so the page explains how to get and open it.
  router.get(['/invite/team/:token', '/invite/tournament/:token', '/invite/:id', '/p/:handle'], (req, res) => {
    if (openApp(req, res, req.path, PLAY_STORE)) return;
    res.sendFile(join(PUBLIC, 'share.html'));
  });
  const known = (req, _res, next) => (/^[A-Za-z0-9_-]{1,64}$/.test(req.params.id) ? next() : next('route'));
  router.get('/t/:id', known, page('tournament', 't', tournamentPreview));
  router.get('/m/:id', known, page('match', 'm', matchPreview));
  router.get('/share-logo.png', (_req, res) => {
    res.set('Cache-Control', 'public, max-age=86400').sendFile(join(PUBLIC, 'share-logo.png'));
  });
  return router;
}
