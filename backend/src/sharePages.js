import express from 'express';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createSharedCache } from './v1/sharedCache.js';

const PUBLIC = join(dirname(fileURLToPath(import.meta.url)), '..', 'public');
const PLAY_STORE = 'https://play.google.com/store/apps/details?id=com.actiscore.acticos';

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
 * Web pages behind shared links: / (get the app), /t/<tournament> and
 * /m/<match>. Each carries its own title and picture, which WhatsApp and others
 * show under the link.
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

  const page = (kind, letter, preview) => async (req, res) => {
    const id = String(req.params.id);
    const path = `/${letter}/${encodeURIComponent(id)}`;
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
  // "Invite friends" sends this link. An Android phone goes straight to Google
  // Play; the services that draw the preview under the link get the page.
  router.get('/', (req, res) => {
    const agent = String(req.get('user-agent') || '');
    res.vary('User-Agent').set('Cache-Control', 'no-store');
    if (/android/i.test(agent) && !/whatsapp|bot\b/i.test(agent)) return res.redirect(302, PLAY_STORE);
    return res.type('html').send(appPage);
  });
  const known = (req, _res, next) => (/^[A-Za-z0-9_-]{1,64}$/.test(req.params.id) ? next() : next('route'));
  router.get('/t/:id', known, page('tournament', 't', tournamentPreview));
  router.get('/m/:id', known, page('match', 'm', matchPreview));
  router.get('/share-logo.png', (_req, res) => {
    res.set('Cache-Control', 'public, max-age=86400').sendFile(join(PUBLIC, 'share-logo.png'));
  });
  return router;
}
