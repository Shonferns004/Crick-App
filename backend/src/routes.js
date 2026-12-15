import { Router } from 'express';
import bcrypt from 'bcryptjs';
import { createClient } from '@supabase/supabase-js';
import { many, newId, newMatchId, now, one, pool, q } from './db.js';
import { requireAdmin, requireAuth, signUser, ADMIN_KEY, verifyDeviceToken } from './auth.js';
import { computeInnings } from './score.js';
import { buildOverlayStats } from './overlaystats.js';
import { packageApi } from './packages.js';
import { discoveryApi, ensureUsername } from './discovery.js';
import { tournamentApi } from './tournaments.js';
import { badgeApi, awardMatch } from './badges.js';
import { loadMvpConfig } from './mvp_config.js';
import { buildMatchNotes, enrichWithAi } from './match_notes.js';
import { aggregateMvp, computeMatchMvp } from './mvp.js';
import { replayEngine } from './replay/engine.js';
import {
  getWhatsAppStatus,
  logoutWhatsApp,
  normalizePhone,
  processQueue,
  queueMessage,
  renderTemplate,
  restartWhatsApp,
  sendTestMessage,
  startWhatsApp,
} from './whatsapp.js';

export const api = Router();

// Replay engine persistence + transport. `broadcast` is hoisted, so the engine
// can fan replay status/control events through the existing SSE stream.
replayEngine.configure({
  broadcast: (matchId, payload, event) => broadcast(matchId, payload, event),
  persistClip: async (clip) => {
    try {
      await q(
        `INSERT INTO replay_clips
           (id, match_id, ball_event_id, event_type, camera, speed, path, duration_ms, engine, created_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`,
        [
          clip.id,
          clip.matchId,
          clip.ballEventId || null,
          clip.eventType || '',
          clip.camera || '',
          Number(clip.speed || 1),
          clip.path || '',
          Number(clip.durationMs || 0),
          clip.engine || '',
          clip.createdAt || now(),
        ],
      );
    } catch (err) {
      console.error('[replay] clip persist failed:', err.message);
    }
  },
  loadSettings: async () => {
    const row = await one('SELECT settings FROM replay_settings WHERE id = $1', ['default']);
    return row?.settings || null;
  },
  saveSettings: async (settings) => {
    await q(
      `INSERT INTO replay_settings (id, settings, updated_at)
       VALUES ('default', $1::jsonb, $2)
       ON CONFLICT (id) DO UPDATE SET settings = EXCLUDED.settings, updated_at = EXCLUDED.updated_at`,
      [JSON.stringify(settings || {}), now()],
    );
  },
});

// Imported OBS overlay packages (HTML/CSS/JS, or Cricket Motion Studio exports).
api.use(packageApi);

// Follow-only social discovery: suggestions, follows, profiles and settings.
api.use(discoveryApi);

// Tournament setup: create, edit, rounds/groups, sponsors and heroes.
api.use(tournamentApi);

// MVP awards, achievement badges and their admin tooling.
api.use(badgeApi);

/** Express 4 does not forward async rejections; wrap every handler. */
const h = (fn) => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);

const syncKeyOk = (req) =>
  (req.headers['x-sync-key'] || req.query.key) === (process.env.SYNC_KEY || 'cricket');

const canWriteOfficials = (req) =>
  syncKeyOk(req) ||
  (req.headers['x-admin-key'] || req.query.key) === ADMIN_KEY;

const OFFICIAL_ROLES = {
  scorer: 'Scorer',
  umpire: 'Umpire',
  referee: 'Referee',
  commentator: 'Commentator',
  stream_operator: 'Stream operator',
};

const normalizeOfficialRole = (value) => {
  const role = String(value || '').trim().toLowerCase().replace(/\s+/g, '_');
  return OFFICIAL_ROLES[role] ? role : 'umpire';
};

const officialRoleLabel = (value) =>
  OFFICIAL_ROLES[String(value || '')] || 'Official';

const DEFAULT_OFFICIALS_TEMPLATE = `Hi {{officialName}}, you are assigned as {{role}} for {{teamA}} vs {{teamB}} ({{tournament}}).

Match ID: {{matchId}}
Date: {{date}}
Venue: {{venue}}

— ActiScore`;

const formatOfficialDate = (value) => {
  const date = new Date(Number(value) || Date.now());
  return date.toLocaleString('en-IN', {
    day: 'numeric',
    month: 'short',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
    timeZone: process.env.WHATSAPP_TIMEZONE || 'Asia/Kolkata',
  });
};

async function saveOfficialRecord({
  id = null,
  name,
  phone,
  role,
  notes = '',
  active = 1,
}) {
  const cleanName = String(name || '').trim();
  const cleanPhone = normalizePhone(phone);
  const cleanRole = normalizeOfficialRole(role);
  if (!cleanName) throw new Error('Official name is required');
  if (!cleanPhone) throw new Error('Valid phone number is required');

  const existingById = id
    ? await one('SELECT * FROM officials WHERE id = $1', [id])
    : null;
  const existingByPhone = await one(
    'SELECT * FROM officials WHERE phone = $1 AND role = $2',
    [cleanPhone, cleanRole],
  );
  const existing = existingById || existingByPhone;
  const timestamp = now();

  if (existing) {
    const row = await one(
      `UPDATE officials
       SET name = $2, phone = $3, role = $4, notes = $5, active = $6,
           updated_at = $7
       WHERE id = $1
       RETURNING *`,
      [
        existing.id,
        cleanName,
        cleanPhone,
        cleanRole,
        String(notes || ''),
        active ? 1 : 0,
        timestamp,
      ],
    );
    return row;
  }

  return one(
    `INSERT INTO officials
       (id, name, phone, role, active, notes, created_at, updated_at)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$7)
     RETURNING *`,
    [
      newId('of_'),
      cleanName,
      cleanPhone,
      cleanRole,
      active ? 1 : 0,
      String(notes || ''),
      timestamp,
    ],
  );
}

/**
 * Scorer (Flutter sync key), admin, or a paired broadcast device may use the
 * legacy replay/system controls. Paired device tokens are match-scoped: the
 * device's match id must equal the match id in the request body/query.
 */
const requireScorerOrAdmin = (req, res, next) => {
  const admin = req.headers['x-admin-key'] || req.query.adminKey;
  if (admin === ADMIN_KEY || syncKeyOk(req)) return next();
  const authHeader = String(req.headers.authorization || '');
  const deviceToken = String(
    req.headers['x-device-token'] ||
      (authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : ''),
  );
  if (!deviceToken) return res.status(401).json({ error: 'invalid key' });
  (async () => {
    try {
      const payload = verifyDeviceToken(deviceToken);
      const device = await one(
        'SELECT id, match_id, revoked_at FROM broadcast_devices WHERE id = $1',
        [payload.sub],
      );
      if (!device || device.revoked_at) {
        return res.status(401).json({ error: 'device revoked' });
      }
      const matchId = String(
        req.body?.matchId || req.query.matchId || req.params.matchId || req.params.id || '',
      );
      if (matchId && device.match_id && String(device.match_id) !== matchId) {
        return res.status(403).json({ error: 'device is not paired for this match' });
      }
      req.broadcastDevice = { id: device.id, matchId: device.match_id || null };
      return next();
    } catch {
      return res.status(401).json({ error: 'invalid device token' });
    }
  })();
};

/* ----------------------------------------------------------------- replay */

api.get('/replay/status', requireScorerOrAdmin, h(async (req, res) => {
  await replayEngine.init();
  res.json(replayEngine.status(req.query.matchId));
}));

api.get('/replay/settings', requireScorerOrAdmin, h(async (_req, res) => {
  await replayEngine.init();
  res.json({ settings: replayEngine.settings, engine: replayEngine.bridgeStatus() });
}));

api.patch('/replay/settings', requireScorerOrAdmin, h(async (req, res) => {
  await replayEngine.init();
  const settings = await replayEngine.updateSettings(req.body || {});
  res.json({ ok: true, settings, engine: replayEngine.bridgeStatus() });
}));

api.post('/replay/start', requireScorerOrAdmin, h(async (req, res) => {
  const body = req.body || {};
  const matchId = String(body.matchId || req.query.matchId || '').trim();
  if (!matchId) return res.status(400).json({ error: 'matchId is required', code: 'REPLAY_MATCH_REQUIRED' });
  try {
    const status = await replayEngine.start(matchId, body);
    res.status(202).json(status);
  } catch (err) {
    res.status(err.status || 500).json({
      error: err.message,
      code: err.code || 'REPLAY_START_FAILED',
      requestId: err.requestId || null,
    });
  }
}));

api.post('/replay/cancel', requireScorerOrAdmin, h(async (req, res) => {
  const body = req.body || {};
  const status = await replayEngine.cancel(body.matchId || req.query.matchId, body.requestId || req.query.requestId);
  res.json(status);
}));

api.post('/replay/return-live', requireScorerOrAdmin, h(async (req, res) => {
  const body = req.body || {};
  const status = await replayEngine.returnLive(body.matchId || req.query.matchId, body.requestId || req.query.requestId);
  res.json(status);
}));

/**
 * Exact cut acknowledgement from the graphics renderer. OBS browser sources do
 * not have an operator session, so each replay session carries a short-lived
 * renderer token that the controller posts back.
 */
api.post('/replay/renderer', h(async (req, res) => {
  const body = req.body || {};
  const requestId = String(body.requestId || '').trim();
  const session = requestId
    ? replayEngine.sessions.get(requestId)
    : replayEngine.activeSession(String(body.matchId || ''));
  const admin = (req.headers['x-admin-key'] || req.query.adminKey) === ADMIN_KEY;
  const tokenOk = Boolean(session && body.token && body.token === session.rendererToken);
  if (!admin && !syncKeyOk(req) && !tokenOk) {
    return res.status(401).json({ error: 'invalid renderer token' });
  }
  res.json(replayEngine.rendererEvent(body.matchId || session?.matchId, {
    event: body.event,
    requestId,
    at: body.at,
  }));
}));

api.get('/replay/clips', requireScorerOrAdmin, h(async (req, res) => {
  const matchId = String(req.query.matchId || '').trim();
  const rows = matchId
    ? await many('SELECT * FROM replay_clips WHERE match_id = $1 ORDER BY created_at DESC LIMIT 100', [matchId])
    : await many('SELECT * FROM replay_clips ORDER BY created_at DESC LIMIT 100');
  res.json(rows);
}));

/* ------------------------------------------------------------------ helpers */

const teamById = (id) =>
  one('SELECT id, name, short_name AS "shortName", color FROM teams WHERE id = $1', [id]);

const inningsOf = (matchId) =>
  many('SELECT * FROM innings WHERE match_id = $1 ORDER BY number', [matchId]);

const eventsOf = (inningsId) =>
  many('SELECT * FROM ball_events WHERE innings_id = $1 AND voided_at IS NULL ORDER BY seq', [inningsId]);

const matchRow = (id) => one('SELECT * FROM matches WHERE id = $1', [id]);

const playerNames = async () => {
  const rows = await many('SELECT id, name FROM players');
  return new Map(rows.map((p) => [p.id, p.name]));
};

/** Build the overlay payload straight from the app's snapshot, before DB I/O. */
function snapshotView({ match, teams = [], players = [], innings = [], events = [], matchPlayers = [] }) {
  const current = innings.at(-1);
  if (!current) return null;
  const names = new Map(players.map((p) => [p.id, p.name]));
  const rows = events
    .filter((e) => e.inningsId === current.id)
    .sort((a, b) => Number(a.seq) - Number(b.seq))
    .map((e) => ({
      ...e,
      runs_bat: Number(e.runsBat ?? 0),
      extra_runs: Number(e.extraRuns ?? 0),
      extra_type: e.extraType ?? 'none',
      is_wicket: e.isWicket ? 1 : 0,
      batter_id: e.batterId,
      non_striker_id: e.nonStrikerId,
      bowler_id: e.bowlerId,
    }));
  const score = computeInnings(rows, Number(match.overs ?? 20), current.target ?? null);
  const battingOrder = matchPlayers
    .filter((p) => p.teamId === current.battingTeamId)
    .sort((a, b) => Number(a.battingOrder ?? 0) - Number(b.battingOrder ?? 0))
    .map((p) => p.playerId);
  const bar = buildOverlayStats(
    rows,
    (id) => names.get(id) ?? 'Player',
    battingOrder,
  );
  const a = teams.find((t) => t.id === match.teamAId) ?? {};
  const b = teams.find((t) => t.id === match.teamBId) ?? {};
  const teamRows = [
    { id: a.id, name: a.name, short_name: a.shortName, color: a.color },
    { id: b.id, name: b.name, short_name: b.shortName, color: b.color },
  ];
  const extra = extraMatchData(
    {
      ...match,
      team_a_id: match.teamAId,
      team_b_id: match.teamBId,
      toss_winner_id: match.tossWinnerId,
      toss_decision: match.tossDecision,
      result_text: match.resultText,
      tournament: match.tournament,
    },
    rows,
    current,
    teamRows,
    names,
    matchPlayers.map((p) => ({ team_id: p.teamId, player_id: p.playerId })),
    players.map((p) => ({ id: p.id, name: p.name, team_id: p.teamId })),
  );
  return {
    matchId: match.id,
    status: match.status,
    overs: Number(match.overs ?? 20),
    venue: match.venue ?? '',
    overlaySlug: match.overlaySlug ?? '',
    overlayName: match.overlayName ?? '',
    teamA: { id: a.id, name: a.name, shortName: a.shortName, color: a.color },
    teamB: { id: b.id, name: b.name, shortName: b.shortName, color: b.color },
    battingTeamId: current.battingTeamId,
    inningsNumber: current.number,
    target: current.target ?? null,
    score: { ...score, ...bar.score },
    batters: bar.batters,
    rowBatters: bar.rowBatters,
    bowler: bar.bowler,
    thisOver: bar.thisOver,
    partnership: bar.partnership,
    sixes: bar.sixes,
    ...extra,
  };
}

/** Extra aggregates used by the app and imported overlays (scorecard, charts, squads). */
function extraMatchData(match, events, current, teams, names, matchPlayers = [], allPlayers = []) {
  const he = (value) =>
    String(value ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const batting = new Map();
  const bowling = new Map();
  const order = [];
  const fow = [];
  const overs = [];
  const wagon = [];
  const extras = { wides: 0, noBalls: 0, byes: 0, legByes: 0, penalty: 0, total: 0 };
  let runs = 0;
  let wickets = 0;
  let legal = 0;

  const batter = (id) => {
    if (!batting.has(id)) {
      batting.set(id, { id, name: names.get(id) ?? 'Player', runs: 0, balls: 0, fours: 0, sixes: 0, out: 'not out' });
      order.push(id);
    }
    return batting.get(id);
  };
  const bowler = (id) => {
    if (!bowling.has(id)) bowling.set(id, { id, name: names.get(id) ?? 'Player', balls: 0, runs: 0, wickets: 0 });
    return bowling.get(id);
  };

  for (const e of events) {
    const isWide = e.extra_type === 'wide';
    const isNoBall = e.extra_type === 'noBall';
    const batRuns = e.extra_type === 'none' || isNoBall ? Number(e.runs_bat || 0) : 0;
    const total = batRuns + Number(e.extra_runs || 0);
    if (e.extra_type === 'wide') { extras.wides += 1 + Number(e.extra_runs || 0); extras.total += 1 + Number(e.extra_runs || 0); }
    else if (isNoBall) { extras.noBalls += 1; extras.total += total; }
    else if (e.extra_type === 'bye') { extras.byes += Number(e.extra_runs || 0); extras.total += total; }
    else if (e.extra_type === 'legBye') { extras.legByes += Number(e.extra_runs || 0); extras.total += total; }
    else if (e.extra_type === 'penalty') { extras.penalty += Number(e.extra_runs || 0); extras.total += total; }
    else extras.total += total;

    if (e.extra_type !== 'penalty') runs += total;
    if (!isWide && !isNoBall) legal += 1;

    const bat = batter(e.batter_id);
    bat.runs += batRuns;
    if (!isWide) bat.balls += 1;
    if (batRuns === 4) bat.fours += 1;
    if (batRuns === 6) bat.sixes += 1;
    if (batRuns >= 4 && wagon.length < 40) {
      wagon.push({ angle: (wagon.length * 47) % 360, runs: batRuns });
    }

    const bowl = bowler(e.bowler_id);
    if (!isWide && !isNoBall) bowl.balls += 1;
    if (!['bye', 'legBye', 'penalty'].includes(e.extra_type)) bowl.runs += total;

    const overIndex = Math.floor(Math.max(0, legal - (isWide || isNoBall ? 0 : 1)) / 6);
    if (!overs[overIndex]) overs[overIndex] = { over: overIndex + 1, runs: 0, wickets: 0 };
    overs[overIndex].runs += total;

    if (e.is_wicket) {
      wickets += 1;
      overs[overIndex].wickets += 1;
      const outId = e.dismissed_player_id || e.batter_id;
      const outBat = batter(outId);
      outBat.out = String(e.wicket_type || 'out').replace(/([A-Z])/g, ' $1').toLowerCase();
      if (!['runOut', 'retiredHurt', 'obstructing', 'timedOut'].includes(e.wicket_type)) bowl.wickets += 1;
      fow.push({
        wicket: wickets,
        score: runs,
        over: `${Math.floor(legal / 6)}.${legal % 6}`,
        batter: names.get(outId) ?? 'Player',
      });
    }
  }

  const battingRows = order.map((id) => batting.get(id));
  const bowlingRows = [...bowling.values()];
  const sr = (b) => (b.balls ? ((b.runs / b.balls) * 100).toFixed(1) : '0.0');
  const oversOf = (balls) => `${Math.floor(balls / 6)}.${balls % 6}`;
  const eco = (b) => (b.balls ? (b.runs / (b.balls / 6)).toFixed(2) : '0.00');

  const battingCardHtml = `<table class="tr-table"><thead><tr><th>Batter</th><th>R</th><th>B</th><th>4s</th><th>6s</th><th>SR</th></tr></thead><tbody>${battingRows
    .map((b) => `<tr><td><b>${he(b.name)}</b><div class="tr-muted" style="font-size:12px">${he(b.out)}</div></td><td>${b.runs}</td><td>${b.balls}</td><td>${b.fours}</td><td>${b.sixes}</td><td>${sr(b)}</td></tr>`)
    .join('')}</tbody></table>`;

  const bowlingCardHtml = `<table class="tr-table"><thead><tr><th>Bowler</th><th>O</th><th>R</th><th>W</th><th>Econ</th></tr></thead><tbody>${bowlingRows
    .map((b) => `<tr><td><b>${he(b.name)}</b></td><td>${oversOf(b.balls)}</td><td>${b.runs}</td><td>${b.wickets}</td><td>${eco(b)}</td></tr>`)
    .join('')}</tbody></table>`;

  const fallOfWicketsHtml = fow.length
    ? fow.map((f) => `<span style="display:inline-block;margin-right:18px"><b>${f.score}-${f.wicket}</b> ${he(f.batter)} (${f.over})</span>`).join('')
    : '<span class="tr-muted">No wickets yet</span>';

  const squadFor = (teamId) => {
    const fromMatch = matchPlayers.filter((p) => p.team_id === teamId).map((p) => names.get(p.player_id) ?? 'Player');
    if (fromMatch.length) return fromMatch;
    return allPlayers.filter((p) => p.team_id === teamId).map((p) => p.name);
  };
  const squadA = squadFor(match.team_a_id);
  const squadB = squadFor(match.team_b_id);
  const squadAHtml = squadA.map((n) => `<div><span>${he(n)}</span></div>`).join('');
  const squadBHtml = squadB.map((n) => `<div><span>${he(n)}</span></div>`).join('');

  const tossWinner = teams.find((t) => t.id === match.toss_winner_id);
  const toss = tossWinner
    ? `${tossWinner.name} won the toss and chose to ${match.toss_decision === 'bowl' ? 'bowl' : 'bat'}`
    : '';

  const ballDisplay = (e) => {
    let label = 'â€¢';
    let kind = 'dot';
    if (e.extra_type === 'wide') {
      label = Number(e.extra_runs) > 1 ? `${e.extra_runs}wd` : 'wd';
      kind = 'extra';
    } else if (e.extra_type === 'noBall') {
      label = Number(e.runs_bat) ? `${e.runs_bat}nb` : 'nb';
      kind = 'extra';
    } else if (e.extra_type === 'bye') {
      label = `${e.extra_runs}b`;
      kind = 'extra';
    } else if (e.extra_type === 'legBye') {
      label = `${e.extra_runs}lb`;
      kind = 'extra';
    } else if (Number(e.runs_bat) > 0) {
      label = String(e.runs_bat);
      kind = Number(e.runs_bat) >= 6 ? 'six' : Number(e.runs_bat) >= 4 ? 'four' : 'run';
    }
    if (e.is_wicket) {
      label = 'W';
      kind = 'wicket';
    }
    return { label, kind };
  };
  const lastSix = events.slice(-6).map(ballDisplay);
  const lastSixHtml = lastSix
    .map((b) => `<span class="tr-ball ${b.kind}">${he(b.label)}</span>`)
    .join('');

  const partnerships = [];
  let pRuns = 0;
  let pBalls = 0;
  for (const e of events) {
    const batRuns = e.extra_type === 'none' || e.extra_type === 'noBall' ? Number(e.runs_bat || 0) : 0;
    const total = batRuns + Number(e.extra_runs || 0);
    pRuns += total;
    if (e.extra_type !== 'wide' && e.extra_type !== 'noBall') pBalls += 1;
    if (e.is_wicket) {
      partnerships.push({ runs: pRuns, balls: pBalls });
      pRuns = 0;
      pBalls = 0;
    }
  }
  if (pRuns || pBalls) partnerships.push({ runs: pRuns, balls: pBalls });

  const powerplayOvers = overs.filter(Boolean).filter((o) => o.over <= 6);
  const powerplay = powerplayOvers.reduce(
    (acc, o) => ({ runs: acc.runs + o.runs, wickets: acc.wickets + o.wickets }),
    { runs: 0, wickets: 0 },
  );
  powerplay.overs = Math.min(6, powerplayOvers.length);
  powerplay.runRate = powerplay.overs ? Number((powerplay.runs / powerplay.overs).toFixed(2)) : 0;

  const boundaries = battingRows.reduce((n, b) => n + b.fours + b.sixes, 0);
  const bestBatter = [...battingRows].sort((a, b) => b.runs - a.runs)[0] ?? null;
  const bestBowler = [...bowlingRows].sort((a, b) => b.wickets - a.wickets || a.runs - b.runs)[0] ?? null;
  const projected = legal ? Math.round((runs / (legal / 6)) * Number(match.overs || 20)) : 0;
  const matchDate = new Date(Number(match.created_at || Date.now()))
    .toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' })
    .toUpperCase();
  extras.detail =
    [
      extras.wides ? `${extras.wides} wides` : '',
      extras.noBalls ? `${extras.noBalls} no-balls` : '',
      extras.byes ? `${extras.byes} byes` : '',
      extras.legByes ? `${extras.legByes} leg-byes` : '',
      extras.penalty ? `${extras.penalty} penalty` : '',
    ]
      .filter(Boolean)
      .join(', ') || '0 extras';

  let cumulative = 0;
  const runRateSeries = overs.filter(Boolean).map((o) => {
    cumulative += o.runs;
    return { over: o.over, runs: cumulative, rate: Number((cumulative / o.over).toFixed(2)) };
  });

  return {
    extras,
    oversRuns: overs.filter(Boolean),
    wagon,
    battingCardHtml,
    bowlingCardHtml,
    fallOfWicketsHtml,
    squadA,
    squadB,
    squadAHtml,
    squadBHtml,
    toss,
    tossWinner: tossWinner?.name ?? '',
    tossDecisionText: match.toss_decision === 'bowl' ? 'BOWL FIRST' : 'BAT FIRST',
    resultText: match.result_text || '',
    matchDate,
    matchNumber: '',
    tournament: {
      name: String(match.tournament || 'ActiScore League'),
      short: String(match.tournament || 'ActiScore League').toUpperCase().slice(0, 18),
    },
    inningsLabel: `${current.number === 1 ? '1ST' : '2ND'} INNINGS`,
    lastSix,
    lastSixHtml,
    lastWicket: fow.length ? fow[fow.length - 1] : { batter: 'â€”', score: 0, wicket: 0, over: '0.0' },
    partnerships,
    powerplay,
    boundaries,
    bestBatter,
    bestBowler,
    playerOfMatch: bestBatter,
    projected,
    wicketsLeft: Math.max(0, 10 - wickets),
    runRateSeries,
    battingStats: battingRows,
    bowlingStats: bowlingRows,
    comparison: {
      first: null,
      second: {
        runs,
        wickets,
        overs: legal ? `${Math.floor(legal / 6)}.${legal % 6}` : '0.0',
        runRate: legal ? Number((runs / (legal / 6)).toFixed(2)) : 0,
        boundaries,
        extras: extras.total,
      },
    },
  };
}

/** Shape a match + current innings into what the app and overlay need. */
async function liveView(match) {
  const innings = await inningsOf(match.id);
  const current = innings.at(-1);
  if (!current) return null;

  const events = await eventsOf(current.id);
  const score = computeInnings(events, match.overs, current.target);
  const names = await playerNames();
  const [teamA, teamB, matchPlayers, allPlayers] = await Promise.all([
    teamById(match.team_a_id),
    teamById(match.team_b_id),
    many('SELECT * FROM match_players WHERE match_id = $1 ORDER BY batting_order', [match.id]),
    many('SELECT id, name, team_id FROM players WHERE team_id = ANY($1::text[])', [
      [match.team_a_id, match.team_b_id],
    ]),
  ]);
  const battingOrder = matchPlayers
    .filter((p) => p.team_id === current.batting_team_id)
    .sort((a, b) => Number(a.batting_order ?? 0) - Number(b.batting_order ?? 0))
    .map((p) => p.player_id);
  const bar = buildOverlayStats(
    events,
    (id) => names.get(id) ?? 'Player',
    battingOrder,
  );
  const extra = extraMatchData(match, events, current, [teamA, teamB], names, matchPlayers, allPlayers);

  if (innings.length > 1) {
    const first = innings[0];
    const firstEvents = await eventsOf(first.id);
    const firstScore = computeInnings(firstEvents, match.overs, first.target);
    let boundaries = 0;
    let extrasTotal = 0;
    for (const e of firstEvents) {
      const bat = e.extra_type === 'none' || e.extra_type === 'noBall' ? Number(e.runs_bat || 0) : 0;
      if (bat === 4 || bat === 6) boundaries += 1;
      if (e.extra_type === 'wide') extrasTotal += 1 + Number(e.extra_runs || 0);
      else extrasTotal += Number(e.extra_runs || 0);
    }
    extra.comparison.first = {
      ...firstScore,
      boundaries,
      extras: extrasTotal,
      teamName: (await teamById(first.batting_team_id))?.name ?? '',
    };
    extra.comparison.second.teamName = (await teamById(current.batting_team_id))?.name ?? '';
  } else {
    extra.comparison.second.teamName = (await teamById(current.batting_team_id))?.name ?? '';
  }

  return {
    matchId: match.id,
    status: match.status,
    overs: match.overs,
    venue: match.venue,
    overlaySlug: match.overlay_slug || '',
    overlayName: match.overlay_name || '',
    teamA,
    teamB,
    battingTeamId: current.batting_team_id,
    inningsNumber: current.number,
    target: current.target,
    score: { ...score, ...bar.score },
    batters: bar.batters,
    rowBatters: bar.rowBatters,
    bowler: bar.bowler,
    thisOver: bar.thisOver,
    partnership: bar.partnership,
    sixes: bar.sixes,
    ...extra,
  };
}

/* -------------------------------------------------------------------- health */

api.get('/health', h(async (_req, res) => {
  const db = await one('SELECT 1 AS ok');
  res.json({ ok: db?.ok === 1, service: 'crikapp-backend', db: 'postgres', time: now() });
}));

/** Lightweight keep-alive endpoint. Does not touch the database. */
api.get('/ping', (_req, res) => {
  res.set('Cache-Control', 'no-store');
  res.json({ ok: true, service: 'crikapp-backend', time: now() });
});

/* --------------------------------------------------------------- officials */

api.get('/officials', h(async (req, res) => {
  if (!syncKeyOk(req)) return res.status(401).json({ error: 'invalid sync key' });
  const rows = await many(
    `SELECT id, name, phone, role, active, notes, created_at
     FROM officials
     WHERE active = 1
     ORDER BY role, name`,
  );
  res.json(rows);
}));

api.post('/officials', h(async (req, res) => {
  if (!canWriteOfficials(req)) {
    return res.status(401).json({ error: 'invalid key' });
  }
  try {
    const row = await saveOfficialRecord({
      name: req.body?.name,
      phone: req.body?.phone,
      role: req.body?.role,
      notes: req.body?.notes,
      active: req.body?.active ?? 1,
    });
    res.status(201).json(row);
  } catch (error) {
    res.status(400).json({ error: error.message });
  }
}));

api.get('/admin/officials', requireAdmin, h(async (_req, res) => {
  const rows = await many(
    `SELECT id, name, phone, role, active, notes, created_at, updated_at
     FROM officials
     ORDER BY active DESC, role, name`,
  );
  res.json(rows);
}));

api.post('/admin/officials', requireAdmin, h(async (req, res) => {
  try {
    const row = await saveOfficialRecord({
      name: req.body?.name,
      phone: req.body?.phone,
      role: req.body?.role,
      notes: req.body?.notes,
      active: req.body?.active ?? 1,
    });
    res.status(201).json(row);
  } catch (error) {
    res.status(400).json({ error: error.message });
  }
}));

api.patch('/admin/officials/:id', requireAdmin, h(async (req, res) => {
  const existing = await one('SELECT * FROM officials WHERE id = $1', [
    req.params.id,
  ]);
  if (!existing) return res.status(404).json({ error: 'official not found' });
  try {
    const row = await saveOfficialRecord({
      id: existing.id,
      name: req.body?.name ?? existing.name,
      phone: req.body?.phone ?? existing.phone,
      role: req.body?.role ?? existing.role,
      notes: req.body?.notes ?? existing.notes,
      active:
        req.body?.active === undefined
          ? existing.active
          : req.body.active
            ? 1
            : 0,
    });
    res.json(row);
  } catch (error) {
    res.status(400).json({ error: error.message });
  }
}));

api.delete('/admin/officials/:id', requireAdmin, h(async (req, res) => {
  const deleted = await one(
    'DELETE FROM officials WHERE id = $1 RETURNING id',
    [req.params.id],
  );
  if (!deleted) return res.status(404).json({ error: 'official not found' });
  res.json({ deleted: true });
}));

/** Officials currently assigned to one match. */
api.get('/matches/:id/officials', h(async (req, res) => {
  if (!canWriteOfficials(req)) {
    return res.status(401).json({ error: 'invalid key' });
  }
  const rows = await many(
    `SELECT id, match_id, official_id, role, name, phone, template_key,
            message_status, wa_message_id, error, assigned_at, sent_at
     FROM match_officials
     WHERE match_id = $1
     ORDER BY assigned_at`,
    [req.params.id],
  );
  res.json(rows);
}));

/**
 * Assign officials to a match and queue the WhatsApp notification.
 * Used by match creation in the app and by the admin console.
 */
api.post('/matches/:id/officials', h(async (req, res) => {
  if (!canWriteOfficials(req)) {
    return res.status(401).json({ error: 'invalid key' });
  }
  const match = await matchRow(req.params.id);
  if (!match) return res.status(404).json({ error: 'match not found' });
  const [teamA, teamB] = await Promise.all([
    teamById(match.team_a_id),
    teamById(match.team_b_id),
  ]);
  const templateKey = String(
    req.body?.templateKey || 'officials_assignment',
  ).trim();
  const template = await one(
    'SELECT * FROM whatsapp_templates WHERE template_key = $1 AND enabled = 1',
    [templateKey],
  );
  const templateBody = template?.body || DEFAULT_OFFICIALS_TEMPLATE;
  const customMessage = String(req.body?.customMessage || '').trim();
  const assigner = String(req.body?.assigner || 'ActiScore').trim();
  const selections = Array.isArray(req.body?.officials)
    ? req.body.officials
    : [];
  if (!selections.length) {
    return res.status(400).json({ error: 'officials are required' });
  }

  const results = [];
  const seen = new Set();
  for (const item of selections) {
    try {
      let official = null;
      if (item.officialId) {
        official = await one('SELECT * FROM officials WHERE id = $1', [
          item.officialId,
        ]);
      }
      if (!official && item.name && item.phone) {
        official = await saveOfficialRecord({
          name: item.name,
          phone: item.phone,
          role: item.role,
          notes: item.notes,
          active: 1,
        });
      }
      if (!official) {
        results.push({ error: 'official not found' });
        continue;
      }

      const role = normalizeOfficialRole(item.role || official.role);
      const phone = normalizePhone(official.phone);
      if (!phone) {
        results.push({ error: 'invalid official phone', officialId: official.id });
        continue;
      }
      const dedupeKey = `${phone}:${role}`;
      if (seen.has(dedupeKey)) continue;
      seen.add(dedupeKey);

      const values = {
        officialName: official.name,
        role: officialRoleLabel(role),
        matchId: match.id,
        teamA: teamA?.name || 'Team A',
        teamB: teamB?.name || 'Team B',
        tournament: match.tournament || 'ActiScore League',
        venue: match.venue || '',
        date: formatOfficialDate(match.created_at),
        assigner,
        customMessage,
        resultText: match.result_text || '',
      };
      const text = renderTemplate(templateBody, values).trim();
      const timestamp = now();
      const assignment = await one(
        `INSERT INTO match_officials
           (id, match_id, official_id, role, name, phone, template_key,
            message_status, assigned_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,'queued',$8)
         ON CONFLICT (match_id, phone, role)
         DO UPDATE SET
           official_id = EXCLUDED.official_id,
           name = EXCLUDED.name,
           template_key = EXCLUDED.template_key,
           message_status = 'queued',
           wa_message_id = NULL,
           error = NULL,
           assigned_at = EXCLUDED.assigned_at,
           sent_at = NULL
         RETURNING *`,
        [
          newId('mo_'),
          match.id,
          official.id,
          role,
          official.name,
          phone,
          templateKey,
          timestamp,
        ],
      );
      const queued = await queueMessage({
        matchId: match.id,
        officialId: official.id,
        phone,
        templateKey,
        body: text,
      });
      results.push({
        ok: true,
        assignmentId: assignment.id,
        officialId: official.id,
        name: official.name,
        role,
        roleLabel: officialRoleLabel(role),
        phone,
        messageId: queued.id,
        messageStatus: 'queued',
      });
    } catch (error) {
      results.push({ error: error.message });
    }
  }

  res.json({ ok: true, matchId: match.id, officials: results });
}));

/* ---------------------------------------------------------------- whatsapp */

api.get('/admin/whatsapp/status', requireAdmin, (_req, res) => {
  res.set('Cache-Control', 'no-store');
  res.json(getWhatsAppStatus());
});

api.post('/admin/whatsapp/connect', requireAdmin, h(async (req, res) => {
  const current = getWhatsAppStatus();
  const reset = Boolean(req.body?.reset) || current.state === 'logged_out';
  await startWhatsApp({ reset });
  res.json(getWhatsAppStatus());
}));

api.post('/admin/whatsapp/logout', requireAdmin, h(async (_req, res) => {
  await logoutWhatsApp();
  res.json(getWhatsAppStatus());
}));

api.post('/admin/whatsapp/restart', requireAdmin, h(async (_req, res) => {
  await restartWhatsApp();
  res.json(getWhatsAppStatus());
}));

api.post('/admin/whatsapp/send-test', requireAdmin, h(async (req, res) => {
  try {
    const result = await sendTestMessage({
      phone: req.body?.phone,
      text: req.body?.text,
    });
    res.json(result);
  } catch (error) {
    res.status(400).json({ error: error.message });
  }
}));

api.get('/admin/whatsapp/templates', requireAdmin, h(async (_req, res) => {
  const rows = await many(
    `SELECT template_key, name, body, enabled, updated_at
     FROM whatsapp_templates
     ORDER BY template_key`,
  );
  res.json(rows);
}));

api.put('/admin/whatsapp/templates/:key', requireAdmin, h(async (req, res) => {
  const key = String(req.params.key || '')
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9_]+/g, '_');
  if (!key) return res.status(400).json({ error: 'template key required' });
  const name = String(req.body?.name || key).trim();
  const body = String(req.body?.body || '').trim();
  if (!body) return res.status(400).json({ error: 'template body required' });
  const enabled = req.body?.enabled === false ? 0 : 1;
  const row = await one(
    `INSERT INTO whatsapp_templates
       (template_key, name, body, enabled, updated_at)
     VALUES ($1,$2,$3,$4,$5)
     ON CONFLICT (template_key)
     DO UPDATE SET name = EXCLUDED.name, body = EXCLUDED.body,
       enabled = EXCLUDED.enabled, updated_at = EXCLUDED.updated_at
     RETURNING *`,
    [key, name, body, enabled, now()],
  );
  res.json(row);
}));

api.delete('/admin/whatsapp/templates/:key', requireAdmin, h(async (req, res) => {
  const deleted = await one(
    'DELETE FROM whatsapp_templates WHERE template_key = $1 RETURNING template_key',
    [String(req.params.key || '')],
  );
  if (!deleted) return res.status(404).json({ error: 'template not found' });
  res.json({ deleted: true });
}));

api.get('/admin/whatsapp/messages', requireAdmin, h(async (req, res) => {
  const limit = Math.max(1, Math.min(200, Number(req.query.limit) || 60));
  const rows = await many(
    `SELECT id, match_id, official_id, phone, template_key, body, status,
            wa_message_id, error, created_at, sent_at
     FROM whatsapp_messages
     ORDER BY created_at DESC
     LIMIT $1`,
    [limit],
  );
  res.json(rows);
}));

api.post('/admin/whatsapp/messages/:id/retry', requireAdmin, h(async (req, res) => {
  const row = await one('SELECT * FROM whatsapp_messages WHERE id = $1', [
    req.params.id,
  ]);
  if (!row) return res.status(404).json({ error: 'message not found' });
  await q(
    `UPDATE whatsapp_messages
     SET status = 'queued', error = NULL, sent_at = NULL
     WHERE id = $1`,
    [row.id],
  );
  await q(
    `UPDATE match_officials
     SET message_status = 'queued', error = NULL, sent_at = NULL
     WHERE match_id = $1 AND phone = $2`,
    [row.match_id, row.phone],
  );
  processQueue().catch(() => {});
  res.json({ ok: true, id: row.id, status: 'queued' });
}));

/* ---------------------------------------------------------------------- auth */

api.post('/auth/register', h(async (req, res) => {
  const { name, email, password } = req.body || {};
  if (!name || !email || !password) return res.status(400).json({ error: 'name, email and password required' });
  if (String(password).length < 6) return res.status(400).json({ error: 'password must be at least 6 characters' });

  const exists = await one('SELECT id FROM users WHERE email = $1', [String(email).toLowerCase()]);
  if (exists) return res.status(409).json({ error: 'email already registered' });

  const user = {
    id: newId('u_'),
    name: String(name),
    email: String(email).toLowerCase(),
    password_hash: bcrypt.hashSync(String(password), 10),
    role: 'player',
    created_at: now(),
  };

  await q(
    `INSERT INTO users (id, name, email, password_hash, role, created_at)
     VALUES ($1, $2, $3, $4, $5, $6)`,
    [user.id, user.name, user.email, user.password_hash, user.role, user.created_at],
  );
  const username = await ensureUsername(user);

  return res.status(201).json({
    token: signUser(user),
    user: {
      id: user.id,
      name: user.name,
      email: user.email,
      username,
      role: user.role,
    },
  });
}));

api.post('/auth/login', h(async (req, res) => {
  const { email, password } = req.body || {};
  const user = await one('SELECT * FROM users WHERE email = $1', [String(email || '').toLowerCase()]);
  if (!user || !bcrypt.compareSync(String(password || ''), user.password_hash)) {
    return res.status(401).json({ error: 'wrong email or password' });
  }
  const username = await ensureUsername(user);
  return res.json({
    token: signUser(user),
    user: {
      id: user.id,
      name: user.name,
      email: user.email,
      username,
      role: user.role,
    },
  });
}));

api.get('/me', requireAuth, h(async (req, res) => {
  const user = await one(
    `SELECT id, name, email, username, avatar_url, bio, city, account_type, role
     FROM users WHERE id = $1`,
    [req.user.sub],
  );
  if (!user) return res.status(404).json({ error: 'user not found' });
  if (!user.username) user.username = await ensureUsername({ ...user, email: user.email });
  return res.json({
    id: user.id,
    name: user.name,
    email: user.email,
    username: user.username,
    avatarUrl: user.avatar_url || '',
    bio: user.bio || '',
    city: user.city || '',
    accountType: user.account_type || 'player',
    role: user.role,
  });
}));

/* ----------------------------------------------------------------------- state */

/** Match MVP (Player of the Match, Fighter, per-player points). */
api.get('/matches/:id/mvp', h(async (req, res) => {
  const match = await one('SELECT * FROM matches WHERE id = $1', [req.params.id]);
  if (!match) return res.status(404).json({ error: 'match not found' });

  const innings = await many(
    'SELECT * FROM innings WHERE match_id = $1 ORDER BY number',
    [match.id],
  );
  const inningsIds = innings.map((inn) => inn.id);
  const events = inningsIds.length
    ? await many(
        'SELECT * FROM ball_events WHERE innings_id = ANY($1::text[]) ORDER BY innings_id, seq',
        [inningsIds],
      )
    : [];
  const matchPlayers = await many(
    'SELECT player_id, team_id, batting_order FROM match_players WHERE match_id = $1',
    [match.id],
  );
  const playerIds = [
    ...new Set([
      ...matchPlayers.map((entry) => entry.player_id),
      ...events.flatMap((event) => [
        event.batter_id,
        event.bowler_id,
        event.non_striker_id,
        event.fielder_id,
        event.dismissed_player_id,
      ]),
    ]),
  ].filter(Boolean);
  const players = playerIds.length
    ? await many('SELECT id, name FROM players WHERE id = ANY($1::text[])', [playerIds])
    : [];

  const eventsByInnings = {};
  for (const event of events) {
    (eventsByInnings[event.innings_id] ||= []).push(event);
  }

  res.json(
    computeMatchMvp({
      match,
      innings,
      eventsByInnings,
      players,
      matchPlayers,
      config: await loadMvpConfig(),
    }),
  );
}));

/** Story-style match notes generated from the ball log. */
api.get('/matches/:id/notes', h(async (req, res) => {
  const match = await one('SELECT * FROM matches WHERE id = $1', [req.params.id]);
  if (!match) return res.status(404).json({ error: 'match not found' });

  const innings = await many(
    'SELECT * FROM innings WHERE match_id = $1 ORDER BY number',
    [match.id],
  );
  const ids = innings.map((inn) => inn.id);
  const events = ids.length
    ? await many(
        'SELECT * FROM ball_events WHERE innings_id = ANY($1::text[]) ORDER BY innings_id, seq',
        [ids],
      )
    : [];
  const playerIds = [
    ...new Set(
      events.flatMap((event) => [
        event.batter_id,
        event.bowler_id,
        event.non_striker_id,
        event.dismissed_player_id,
      ]),
    ),
  ].filter(Boolean);
  const players = playerIds.length
    ? await many('SELECT id, name FROM players WHERE id = ANY($1::text[])', [playerIds])
    : [];
  const teams = await many('SELECT id, name, short_name FROM teams');
  const eventsByInnings = {};
  for (const event of events) {
    (eventsByInnings[event.innings_id] ||= []).push(event);
  }

  const notes = buildMatchNotes({
    match: { ...match, teams },
    innings,
    eventsByInnings,
    players,
  });
  res.json(await enrichWithAi(notes));
}));

/** Full snapshot for the online-only Flutter repository. */
api.get('/state', h(async (_req, res) => {  const [teams, players, matches, innings, events, matchPlayers] = await Promise.all([
    many('SELECT * FROM teams ORDER BY created_at DESC'),
    many('SELECT * FROM players ORDER BY name'),
    many('SELECT * FROM matches ORDER BY created_at DESC'),
    many('SELECT * FROM innings ORDER BY number'),
    many('SELECT * FROM ball_events ORDER BY seq'),
    many('SELECT * FROM match_players ORDER BY batting_order'),
  ]);
  res.json({ teams, players, matches, innings, events, matchPlayers });
}));

/* ----------------------------------------------------------------------- teams */

api.get('/teams', h(async (_req, res) => {
  const teams = await many('SELECT id, name, short_name AS "shortName", color FROM teams ORDER BY name');
  const players = await many('SELECT id, name, role, team_id FROM players');
  res.json(
    teams.map((t) => ({
      ...t,
      players: players.filter((p) => p.team_id === t.id).map(({ id, name, role }) => ({ id, name, role })),
    })),
  );
}));

api.post('/teams', requireAuth, h(async (req, res) => {
  const { name, shortName, color } = req.body || {};
  if (!name) return res.status(400).json({ error: 'name required' });

  const team = {
    id: newId('t_'),
    name: String(name),
    short_name: String(shortName || name.slice(0, 3)).toUpperCase(),
    color: Number(color ?? 0x0b6b3a),
    created_at: now(),
  };
  await q(
    'INSERT INTO teams (id, name, short_name, color, created_at) VALUES ($1, $2, $3, $4, $5)',
    [team.id, team.name, team.short_name, team.color, team.created_at],
  );
  res.status(201).json(await teamById(team.id));
}));

/* --------------------------------------------------------------------- matches */

api.get('/matches', h(async (_req, res) => {
  const rows = await many('SELECT * FROM matches ORDER BY created_at DESC');
  const views = [];
  for (const m of rows) {
    views.push((await liveView(m)) ?? {
      matchId: m.id,
      status: m.status,
      venue: m.venue,
      overs: m.overs,
      tournament: m.tournament || 'ActiScore League',
      overlaySlug: m.overlay_slug || '',
      overlayName: m.overlay_name || '',
      teamA: await teamById(m.team_a_id),
      teamB: await teamById(m.team_b_id),
    });
  }
  res.json(views);
}));

/** Lightweight match picker for the admin overlay/scoring tabs. */
api.get('/match-options', h(async (_req, res) => {
  const rows = await many(
    `SELECT m.id, m.status, m.venue, m.overs, m.tournament,
            m.overlay_slug, m.overlay_name, m.created_at,
            a.id AS a_id, a.name AS a_name, a.short_name AS a_short,
            b.id AS b_id, b.name AS b_name, b.short_name AS b_short
     FROM matches m
     LEFT JOIN teams a ON a.id = m.team_a_id
     LEFT JOIN teams b ON b.id = m.team_b_id
     ORDER BY COALESCE(m.updated_at, m.created_at) DESC`,
  );
  res.json(
    rows.map((row) => ({
      matchId: row.id,
      status: row.status,
      venue: row.venue,
      overs: row.overs,
      tournament: row.tournament || 'ActiScore League',
      overlaySlug: row.overlay_slug || '',
      overlayName: row.overlay_name || '',
      createdAt: row.created_at,
      teamA: { id: row.a_id, name: row.a_name, shortName: row.a_short },
      teamB: { id: row.b_id, name: row.b_name, shortName: row.b_short },
    })),
  );
}));

api.get('/live', h(async (_req, res) => {
  // Most recently scored match first, so the overlay follows the game in play
  // instead of whichever match happened to be created last.
  const rows = await many(
    "SELECT * FROM matches WHERE status = 'live' ORDER BY COALESCE(updated_at, created_at) DESC",
  );
  const views = [];
  for (const m of rows) {
    const view = await liveView(m);
    if (view) views.push(view);
  }
  res.json(views);
}));

/** One specific match, for an overlay pinned with ?match=<id>. */
api.get('/live/:id', h(async (req, res) => {
  const match = await matchRow(req.params.id);
  if (!match) return res.status(404).json({ error: 'match not found' });
  const view = await liveView(match);
  if (!view) return res.status(409).json({ error: 'match has no innings yet' });
  res.json(view);
}));

api.get('/matches/:id', h(async (req, res) => {
  const match = await matchRow(req.params.id);
  if (!match) return res.status(404).json({ error: 'match not found' });

  const innings = await inningsOf(match.id);
  const detail = [];
  for (const i of innings) {
    const events = await eventsOf(i.id);
    detail.push({
      ...i,
      events,
      score: computeInnings(events, match.overs, i.target),
      battingTeam: await teamById(i.batting_team_id),
      bowlingTeam: await teamById(i.bowling_team_id),
    });
  }
  res.json({ match, innings: detail });
}));

api.post('/matches', requireAuth, h(async (req, res) => {
  const { teamAId, teamBId, overs, venue, tournament, overlaySlug, overlayName } = req.body || {};
  if (!teamAId || !teamBId || teamAId === teamBId) {
    return res.status(400).json({ error: 'two different teams required' });
  }

  let matchId = newMatchId();
  while (await one('SELECT 1 FROM matches WHERE id = $1', [matchId])) {
    matchId = newMatchId();
  }

  const match = {
    id: matchId,
    team_a_id: teamAId,
    team_b_id: teamBId,
    overs: Number(overs ?? 20),
    venue: String(venue || ''),
    tournament: String(tournament || 'ActiScore League'),
    overlay_slug: String(overlaySlug || ''),
    overlay_name: String(overlayName || ''),
    status: 'live',
    result_text: '',
    created_at: now(),
    updated_at: now(),
  };

  await q(
    `INSERT INTO matches
       (id, team_a_id, team_b_id, overs, venue, tournament, overlay_slug, overlay_name,
        status, result_text, created_at, updated_at)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)`,
    [
      match.id, match.team_a_id, match.team_b_id, match.overs, match.venue,
      match.tournament, match.overlay_slug, match.overlay_name,
      match.status, match.result_text, match.created_at, match.updated_at,
    ],
  );
  await q(
    `INSERT INTO innings (id, match_id, number, batting_team_id, bowling_team_id, target)
     VALUES ($1, $2, 1, $3, $4, NULL)`,
    [`${match.id}_i1`, match.id, teamAId, teamBId],
  );

  res.status(201).json(await liveView(await matchRow(match.id)));
}));

/* Server-sent events: the live strip can subscribe instead of polling. */
const streams = new Map();

api.get('/matches/:id/stream', h(async (req, res) => {
  const match = await matchRow(req.params.id);
  if (!match) return res.status(404).end();

  res.set({
    'Content-Type': 'text/event-stream',
    'Cache-Control': 'no-cache, no-transform',
    Connection: 'keep-alive',
    // Prevent Cloudflare/nginx from buffering the overlay SSE stream.
    'X-Accel-Buffering': 'no',
  });
  res.flushHeaders?.();
  res.write(`event: hello\ndata: ${JSON.stringify(await liveView(match))}\n\n`);

  const set = streams.get(match.id) ?? new Set();
  set.add(res);
  streams.set(match.id, set);

  const timer = setInterval(() => res.write(': ping\n\n'), 20000);
  req.on('close', () => {
    clearInterval(timer);
    set.delete(res);
  });
}));

function broadcast(matchId, payload, event = 'ball') {
  const set = streams.get(matchId);
  if (!set) return;
  const body = payload == null ? 'null' : JSON.stringify(payload);
  for (const res of set) res.write(`event: ${event}\ndata: ${body}\n\n`);
}

/**
 * Fan out a committed v1 scoring command to the legacy OBS overlay SSE stream
 * (/api/matches/:id/stream). Rebuilds the live view from committed DB state so
 * the overlay never shows speculative scores.
 */
export async function broadcastLiveMatch(matchId) {
  try {
    const match = await matchRow(String(matchId));
    if (!match) return;
    const view = await liveView(match);
    if (view) broadcast(match.id, view, 'ball');
  } catch (err) {
    console.error('[realtime] v1 score fan-out failed:', err.message);
  }
}

/** OBS operator control: show a team intro on the overlay attached to this match. */
api.post('/matches/:id/intro', h(async (req, res) => {
  const key = req.headers['x-sync-key'] || req.query.key;
  if (key !== (process.env.SYNC_KEY || 'cricket')) {
    return res.status(401).json({ error: 'invalid sync key' });
  }
  const match = await matchRow(req.params.id);
  if (!match) return res.status(404).json({ error: 'match not found' });

  if (req.body?.hide) {
    broadcast(match.id, { matchId: match.id }, 'team-intro-hide');
    return res.json({ ok: true, hidden: true });
  }

  const side = String(req.body?.side || 'A').toUpperCase() === 'B' ? 'B' : 'A';
  const team = await teamById(side === 'B' ? match.team_b_id : match.team_a_id);
  if (!team) return res.status(404).json({ error: 'team not found' });

  broadcast(match.id, { matchId: match.id, unhide: true }, 'graphic-control');
  broadcast(
    match.id,
    {
      matchId: match.id,
      side,
      duration: Math.max(2000, Math.min(15000, Number(req.body?.duration) || 6500)),
      team,
    },
    'team-intro',
  );
  res.json({ ok: true, side, team });
}));

/** OBS operator control: switch the single controller link to another graphic. */
api.post('/matches/:id/graphic', requireScorerOrAdmin, h(async (req, res) => {
  const match = await matchRow(req.params.id);
  if (!match) return res.status(404).json({ error: 'match not found' });

  if (req.body?.hide) {
    const hideKey = String(req.body?.graphic || req.body?.key || '').trim();
    broadcast(
      match.id,
      { matchId: match.id, hide: true, key: hideKey },
      'graphic-control',
    );
    return res.json({ ok: true, hidden: true, key: hideKey });
  }

  const graphicKey = String(req.body?.graphic || req.body?.key || '').trim();
  if (!graphicKey || graphicKey.length > 120) {
    return res.status(400).json({ error: 'graphic key required' });
  }
  const transient = Boolean(req.body?.transient);
  const hold = Boolean(req.body?.hold);
  const duration = Math.max(1000, Math.min(20000, Number(req.body?.duration) || 6500));

  broadcast(
    match.id,
    { matchId: match.id, key: graphicKey, transient, hold, duration },
    'graphic-control',
  );
  res.json({ ok: true, key: graphicKey, transient, hold, duration });
}));

/**
 * Supabase Realtime â†’ overlay. The app writes through this backend, so the
 * direct broadcast above is already fast; this also catches writes made
 * elsewhere (admin panel, SQL editor) and forwards them to the OBS overlay.
 */
export function startRealtime() {
  const url = process.env.SUPABASE_URL;
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!url || !key) {
    console.log('Realtime disabled (SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY missing)');
    return null;
  }

  const supabase = createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const emit = async (matchId) => {
    if (!matchId) return;
    const match = await matchRow(matchId);
    if (!match) return;
    broadcast(matchId, await liveView(match));
  };

  const channel = supabase
    .channel('crikapp-overlay')
    .on(
      'postgres_changes',
      { event: 'UPDATE', schema: 'public', table: 'matches' },
      (payload) => emit(payload.new?.id),
    )
    .on(
      'postgres_changes',
      { event: 'INSERT', schema: 'public', table: 'matches' },
      (payload) => emit(payload.new?.id),
    )
    .on(
      'postgres_changes',
      { event: 'INSERT', schema: 'public', table: 'ball_events' },
      async (payload) => {
        const row = await one('SELECT match_id FROM innings WHERE id = $1', [
          payload.new?.innings_id,
        ]);
        emit(row?.match_id);
      },
    )
    .subscribe((status) => console.log('Realtime', status));

  return channel;
}

api.post('/matches/:id/balls', requireAuth, h(async (req, res) => {
  const match = await matchRow(req.params.id);
  if (!match) return res.status(404).json({ error: 'match not found' });

  const innings = (await inningsOf(match.id)).at(-1);
  if (!innings) return res.status(409).json({ error: 'match has no innings' });

  const {
    batterId, nonStrikerId, bowlerId,
    runsBat = 0, extraRuns = 0, extraType = 'none',
    isWicket = false, wicketType = null,
  } = req.body || {};
  if (!batterId || !bowlerId) return res.status(400).json({ error: 'batterId and bowlerId required' });

  const last = await one('SELECT COALESCE(MAX(seq), 0) AS s FROM ball_events WHERE innings_id = $1', [innings.id]);
  const seq = Number(last.s ?? 0) + 1;

  await q(
    `INSERT INTO ball_events
      (id, innings_id, seq, batter_id, non_striker_id, bowler_id, runs_bat, extra_runs, extra_type, is_wicket, wicket_type, created_at)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)`,
    [
      newId('e_'), innings.id, seq, batterId, nonStrikerId ?? null, bowlerId,
      Number(runsBat), Number(extraRuns), String(extraType), isWicket ? 1 : 0, wicketType, now(),
    ],
  );

  // Roll the match forward when the innings finishes.
  await q('UPDATE matches SET updated_at = $1 WHERE id = $2', [now(), match.id]);
  const score = computeInnings(await eventsOf(innings.id), match.overs, innings.target);
  if (score.complete) {
    if (innings.number === 1) {
      await q(
        `INSERT INTO innings (id, match_id, number, batting_team_id, bowling_team_id, target)
         VALUES ($1, $2, 2, $3, $4, $5)`,
        [`${match.id}_i2`, match.id, innings.bowling_team_id, innings.batting_team_id, score.runs + 1],
      );
    } else {
      const first = (await inningsOf(match.id))[0];
      const firstScore = computeInnings(await eventsOf(first.id), match.overs, first.target);
      const result = score.runs >= (score.target ?? 0)
        ? `${(await teamById(innings.batting_team_id))?.shortName ?? 'Chasing side'} won`
        : `${(await teamById(first.batting_team_id))?.shortName ?? 'Batting side'} won by ${(score.target ?? 1) - 1 - score.runs} runs`;
      await q("UPDATE matches SET status = 'completed', result_text = $1 WHERE id = $2", [result, match.id]);
      void awardMatch(match.id).catch(() => {});
    }
  }

  const view = await liveView(await matchRow(match.id));
  broadcast(match.id, view);
  res.status(201).json(view);
}));

/* ------------------------------------------------------------- match (app) */

/**
 * The app scores locally and sends a snapshot here after each ball.
 * Auth is a shared key (SYNC_KEY) because scoring is device-local.
 */
api.post('/match', h(async (req, res) => {
  const key = req.headers['x-sync-key'] || req.query.key;
  if (key !== (process.env.SYNC_KEY || 'cricket')) {
    return res.status(401).json({ error: 'invalid sync key' });
  }
  // Retirement switch: after the Flutter app moves to /api/v1 scoring commands,
  // set RETIRE_LEGACY_SNAPSHOT=1 to stop accepting full-snapshot overwrites.
  if (String(process.env.RETIRE_LEGACY_SNAPSHOT || '') === '1') {
    return res.status(410).json({
      error: 'Legacy snapshot scoring is retired; use /api/v1/matches/:id/commands',
      code: 'LEGACY_SNAPSHOT_RETIRED',
    });
  }

  const {
    match,
    teams = [],
    players = [],
    innings = [],
    events = [],
    matchPlayers = [],
  } = req.body || {};
  if (!match?.id || !match.teamAId || !match.teamBId) {
    return res.status(400).json({ error: 'match snapshot required' });
  }

  // Fire the overlay update immediately from the snapshot; the DB write below
  // is only for persistence and can finish a moment later.
  const quickView = snapshotView({ match, teams, players, innings, events, matchPlayers });
  if (quickView) broadcast(match.id, quickView);

  // Which deliveries are new? Used to auto-prepare/broadcast a highlight once.
  const priorEvents = new Set(
    (await many(
      'SELECT id FROM ball_events WHERE innings_id IN (SELECT id FROM innings WHERE match_id = $1)',
      [match.id],
    )).map((row) => row.id),
  );

  const client = await pool.connect();
  try {
    await client.query('BEGIN');

    // The first push creates the match and its catalogue. Later pushes only
    // write the score delta, so a ball never re-inserts the whole match.
    const existing = await client.query('SELECT 1 FROM matches WHERE id = $1', [match.id]);
    const isNew = existing.rowCount === 0;

    if (isNew && teams.length) {
      const rows = teams.map((t) => ({
        id: t.id,
        name: t.name,
        short_name: t.shortName ?? t.name?.slice(0, 3) ?? 'â€”',
        color: Number(t.color ?? 0x0b6b3a),
        created_at: now(),
      }));
      await client.query(
        `INSERT INTO teams (id, name, short_name, color, created_at)
         SELECT id, name, short_name, color, created_at
         FROM jsonb_to_recordset($1::jsonb)
           AS x(id text, name text, short_name text, color bigint, created_at bigint)
         ON CONFLICT (id) DO UPDATE SET
           name = EXCLUDED.name, short_name = EXCLUDED.short_name, color = EXCLUDED.color`,
        [JSON.stringify(rows)],
      );
    }

    if (isNew && players.length) {
      const rows = players.map((p) => ({
        id: p.id,
        name: p.name,
        team_id: p.teamId ?? null,
        role: p.role ?? 'batter',
        created_at: now(),
      }));
      await client.query(
        `INSERT INTO players (id, name, team_id, role, created_at)
         SELECT id, name, team_id, role, created_at
         FROM jsonb_to_recordset($1::jsonb)
           AS x(id text, name text, team_id text, role text, created_at bigint)
         ON CONFLICT (id) DO UPDATE SET
           name = EXCLUDED.name, team_id = EXCLUDED.team_id, role = EXCLUDED.role`,
        [JSON.stringify(rows)],
      );
    }

    await client.query(
      `INSERT INTO matches
         (id, team_a_id, team_b_id, overs, venue, tournament, overlay_slug, overlay_name,
          status, result_text, toss_winner_id, toss_decision, created_at, completed_at, updated_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15)
       ON CONFLICT (id) DO UPDATE SET
         team_a_id = EXCLUDED.team_a_id, team_b_id = EXCLUDED.team_b_id,
         overs = EXCLUDED.overs, venue = EXCLUDED.venue,
         tournament = EXCLUDED.tournament,
         overlay_slug = EXCLUDED.overlay_slug,
         overlay_name = EXCLUDED.overlay_name,
         status = EXCLUDED.status, result_text = EXCLUDED.result_text,
         toss_winner_id = EXCLUDED.toss_winner_id,
         toss_decision = EXCLUDED.toss_decision,
         completed_at = EXCLUDED.completed_at,
         updated_at = EXCLUDED.updated_at`,
      [
        match.id, match.teamAId, match.teamBId, Number(match.overs ?? 20),
        String(match.venue ?? ''),
        String(match.tournament ?? 'ActiScore League'),
        String(match.overlaySlug ?? ''),
        String(match.overlayName ?? ''),
        String(match.status ?? 'live'),
        String(match.resultText ?? ''),
        match.tossWinnerId ?? null,
        String(match.tossDecision ?? 'bat'),
        Number(match.createdAt ?? now()),
        match.completedAt == null ? null : Number(match.completedAt),
        now(),
      ],
    );

    if (innings.length) {
      const known = await client.query('SELECT id FROM innings WHERE match_id = $1', [match.id]);
      const knownIds = new Set(known.rows.map((r) => r.id));
      for (const i of innings) {
        if (knownIds.has(i.id)) continue;
        await client.query(
          `INSERT INTO innings (id, match_id, number, batting_team_id, bowling_team_id, target)
           VALUES ($1,$2,$3,$4,$5,$6)
           ON CONFLICT (id) DO NOTHING`,
          [i.id, match.id, Number(i.number ?? 1), i.battingTeamId, i.bowlingTeamId, i.target ?? null],
        );
      }
    }

    // One round-trip upsert instead of one INSERT per delivery. Undo still works
    // because rows no longer in the snapshot are removed afterwards.
    const eventRows = events.map((e) => ({
      id: e.id,
      innings_id: e.inningsId,
      seq: Number(e.seq ?? 0),
      batter_id: e.batterId,
      non_striker_id: e.nonStrikerId ?? null,
      bowler_id: e.bowlerId,
      runs_bat: Number(e.runsBat ?? 0),
      extra_runs: Number(e.extraRuns ?? 0),
      extra_type: String(e.extraType ?? 'none'),
      is_wicket: e.isWicket ? 1 : 0,
      wicket_type: e.wicketType ?? null,
      dismissed_player_id: e.dismissedPlayerId ?? null,
      fielder_id: e.fielderId ?? null,
      created_at: now(),
    }));
    await client.query(
      `INSERT INTO ball_events
         (id, innings_id, seq, batter_id, non_striker_id, bowler_id, runs_bat, extra_runs, extra_type, is_wicket, wicket_type, dismissed_player_id, fielder_id, created_at)
       SELECT id, innings_id, seq, batter_id, non_striker_id, bowler_id, runs_bat, extra_runs, extra_type, is_wicket, wicket_type, dismissed_player_id, fielder_id, created_at
       FROM jsonb_to_recordset($1::jsonb)
         AS x(id text, innings_id text, seq int, batter_id text, non_striker_id text, bowler_id text,
              runs_bat int, extra_runs int, extra_type text, is_wicket int, wicket_type text,
              dismissed_player_id text, fielder_id text, created_at bigint)
       ON CONFLICT (id) DO UPDATE SET
         seq = EXCLUDED.seq, batter_id = EXCLUDED.batter_id, non_striker_id = EXCLUDED.non_striker_id,
         bowler_id = EXCLUDED.bowler_id, runs_bat = EXCLUDED.runs_bat, extra_runs = EXCLUDED.extra_runs,
         extra_type = EXCLUDED.extra_type, is_wicket = EXCLUDED.is_wicket, wicket_type = EXCLUDED.wicket_type,
         dismissed_player_id = EXCLUDED.dismissed_player_id, fielder_id = EXCLUDED.fielder_id`,
      [JSON.stringify(eventRows)],
    );
    await client.query(
      `DELETE FROM ball_events
       WHERE innings_id IN (SELECT id FROM innings WHERE match_id = $1)
         AND NOT (id = ANY($2::text[]))`,
      [match.id, eventRows.map((e) => e.id)],
    );

    // Match squad used by scoring.
    await client.query('DELETE FROM match_players WHERE match_id = $1', [match.id]);
    if (matchPlayers.length) {
      const rows = matchPlayers.map((p) => ({
        match_id: match.id,
        team_id: p.teamId,
        player_id: p.playerId,
        batting_order: Number(p.battingOrder ?? 0),
      }));
      await client.query(
        `INSERT INTO match_players (match_id, team_id, player_id, batting_order)
         SELECT match_id, team_id, player_id, batting_order
         FROM jsonb_to_recordset($1::jsonb)
           AS x(match_id text, team_id text, player_id text, batting_order int)
         ON CONFLICT (match_id, player_id) DO UPDATE SET
           team_id = EXCLUDED.team_id, batting_order = EXCLUDED.batting_order`,
        [JSON.stringify(rows)],
      );
    }

    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }

  const view = await liveView(await matchRow(match.id));
  broadcast(match.id, view);

  // Auto-highlight: only the newest boundary/wicket in the snapshot, and only
  // once. The replay engine dedupes by ball id.
  const fresh = events
    .filter((event) => !priorEvents.has(event.id))
    .sort((a, b) => Number(a.seq ?? 0) - Number(b.seq ?? 0));
  const latest = fresh.at(-1);
  if (latest) {
    const eventType = latest.isWicket
      ? 'wicket'
      : Number(latest.runsBat) === 6
        ? 'six'
        : Number(latest.runsBat) === 4
          ? 'four'
          : '';
    if (eventType) {
      replayEngine.noteDelivery(match.id, {
        eventType,
        ballId: latest.id,
        seq: latest.seq,
      });
    }
  }
  res.json(view);
}));

/**
 * Save teams + players only. Lets the app upload its local catalogue as soon as
 * it starts, without waiting for a match to be scored.
 */
api.post('/catalog', h(async (req, res) => {
  const key = req.headers['x-sync-key'] || req.query.key;
  if (key !== (process.env.SYNC_KEY || 'cricket')) {
    return res.status(401).json({ error: 'invalid sync key' });
  }

  const {
    teams = [],
    players = [],
    removedTeamIds = [],
    removedPlayerIds = [],
  } = req.body || {};
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    if (removedPlayerIds.length) {
      await client.query('DELETE FROM players WHERE id = ANY($1::text[])', [removedPlayerIds]);
    }
    if (removedTeamIds.length) {
      await client.query('UPDATE players SET team_id = NULL WHERE team_id = ANY($1::text[])', [
        removedTeamIds,
      ]);
      await client.query('DELETE FROM teams WHERE id = ANY($1::text[])', [removedTeamIds]);
    }
    for (const t of teams) {
      if (!t?.id || !t?.name) continue;
      await client.query(
        `INSERT INTO teams (id, name, short_name, color, created_at)
         VALUES ($1,$2,$3,$4,$5)
         ON CONFLICT (id) DO UPDATE SET
           name = EXCLUDED.name,
           short_name = EXCLUDED.short_name,
           color = EXCLUDED.color`,
        [t.id, t.name, t.shortName ?? t.name.slice(0, 3), Number(t.color ?? 0x0b6b3a), now()],
      );
    }
    for (const p of players) {
      if (!p?.id || !p?.name) continue;
      await client.query(
        `INSERT INTO players (id, name, team_id, role, created_at)
         VALUES ($1,$2,$3,$4,$5)
         ON CONFLICT (id) DO UPDATE SET
           name = EXCLUDED.name,
           team_id = EXCLUDED.team_id,
           role = EXCLUDED.role`,
        [p.id, p.name, p.teamId ?? null, p.role ?? 'batter', now()],
      );
    }
    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }

  res.json({ ok: true, teams: teams.length, players: players.length });
}));

/** Delete a match and everything under it. Used when the app deletes a match. */
api.delete('/match/:id', h(async (req, res) => {
  const key = req.headers['x-sync-key'] || req.query.key;
  if (key !== (process.env.SYNC_KEY || 'cricket')) {
    return res.status(401).json({ error: 'invalid sync key' });
  }
  const matchId = req.params.id;
  await q('DELETE FROM ball_events WHERE innings_id IN (SELECT id FROM innings WHERE match_id = $1)', [matchId]);
  await q('DELETE FROM match_players WHERE match_id = $1', [matchId]);
  await q('DELETE FROM innings WHERE match_id = $1', [matchId]);
  await q('DELETE FROM matches WHERE id = $1', [matchId]);
  res.json({ ok: true });
}));

/* ---------------------------------------------------- manual match scoring */

const fail = (message, status = 400) => Object.assign(new Error(message), { status });

const battingSquad = async (matchId, teamId) => {
  const rows = await many(
    'SELECT player_id FROM match_players WHERE match_id = $1 AND team_id = $2 ORDER BY batting_order',
    [matchId, teamId],
  );
  if (rows.length) return rows.map((r) => r.player_id);
  const players = await many('SELECT id FROM players WHERE team_id = $1 ORDER BY name', [teamId]);
  return players.map((r) => r.id);
};

async function manualScore(matchId, body = {}) {
  const match = await matchRow(matchId);
  if (!match) throw fail('match not found', 404);
  const inningsList = await inningsOf(match.id);
  const innings = inningsList.at(-1);
  if (!innings) throw fail('match has no innings', 409);

  const events = await eventsOf(innings.id);
  const score = computeInnings(events, match.overs, innings.target);
  const last = events.at(-1);
  const squad = await battingSquad(match.id, innings.batting_team_id);
  const bowlingSquad = await battingSquad(match.id, innings.bowling_team_id);
  const dismissed = new Set(events.filter((e) => e.is_wicket).map((e) => e.dismissed_player_id || e.batter_id));

  let strikerId = body.batterId ? String(body.batterId) : null;
  let nonStrikerId = body.nonStrikerId ? String(body.nonStrikerId) : null;
  let bowlerId = body.bowlerId ? String(body.bowlerId) : last?.bowler_id ?? bowlingSquad[0] ?? null;

  if (!strikerId) {
    if (!last) {
      strikerId = squad[0] ?? null;
      nonStrikerId = nonStrikerId ?? squad[1] ?? null;
    } else if (last.is_wicket) {
      nonStrikerId = last.non_striker_id;
      strikerId = squad.find((id) => id !== nonStrikerId && !dismissed.has(id)) ?? nonStrikerId;
    } else {
      const total = Number(last.runs_bat || 0) + Number(last.extra_runs || 0);
      const overEnd = score.legalBalls > 0 && score.legalBalls % 6 === 0;
      if (overEnd || total % 2 === 1) {
        strikerId = last.non_striker_id;
        nonStrikerId = last.batter_id;
      } else {
        strikerId = last.batter_id;
        nonStrikerId = last.non_striker_id;
      }
    }
  }
  if (!strikerId) throw fail('no striker available', 409);
  if (!bowlerId) throw fail('no bowler available', 409);

  const extraType = String(body.extraType || 'none');
  const isWicket = Boolean(body.isWicket);
  const runsBat = Math.max(0, Number(body.runsBat ?? body.runs ?? 0));
  const extraRuns = Math.max(
    0,
    Number(body.extraRuns ?? (extraType === 'wide' || extraType === 'noBall' || extraType === 'bye' || extraType === 'legBye' ? 1 : 0)),
  );
  const wicketType = isWicket ? String(body.wicketType || 'bowled') : null;
  const seq = Number(last?.seq ?? 0) + 1;
  const eventId = newId('e_');

  await q(
    `INSERT INTO ball_events
       (id, innings_id, seq, batter_id, non_striker_id, bowler_id, runs_bat, extra_runs, extra_type,
        is_wicket, wicket_type, dismissed_player_id, fielder_id, created_at)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,NULL,$13)`,
    [
      eventId, innings.id, seq, strikerId, nonStrikerId ?? null, bowlerId,
      runsBat, extraRuns, extraType, isWicket ? 1 : 0, wicketType,
      isWicket ? strikerId : null, now(),
    ],
  );
  await q('UPDATE matches SET updated_at = $1 WHERE id = $2', [now(), match.id]);

  const nextScore = computeInnings(await eventsOf(innings.id), match.overs, innings.target);
  if (nextScore.complete) {
    if (innings.number === 1) {
      await q(
        `INSERT INTO innings (id, match_id, number, batting_team_id, bowling_team_id, target)
         VALUES ($1, $2, 2, $3, $4, $5)`,
        [`${match.id}_i2`, match.id, innings.bowling_team_id, innings.batting_team_id, nextScore.runs + 1],
      );
    } else {
      const first = (await inningsOf(match.id))[0];
      const firstScore = computeInnings(await eventsOf(first.id), match.overs, first.target);
      const result =
        nextScore.runs >= (nextScore.target ?? 0)
          ? `${(await teamById(innings.batting_team_id))?.shortName ?? 'Chasing side'} won`
          : `${(await teamById(first.batting_team_id))?.shortName ?? 'Batting side'} won by ${(nextScore.target ?? 1) - 1 - nextScore.runs} runs`;
      await q("UPDATE matches SET status = 'completed', result_text = $1 WHERE id = $2", [result, match.id]);
      void awardMatch(match.id).catch(() => {});
    }
  }

  const view = await liveView(await matchRow(match.id));
  broadcast(match.id, view);
  const replayType = isWicket ? 'wicket' : runsBat === 6 ? 'six' : runsBat === 4 ? 'four' : '';
  if (replayType) {
    replayEngine.noteDelivery(match.id, { eventType: replayType, ballId: eventId, seq });
  }
  return view;
}

async function undoManualBall(matchId) {
  const match = await matchRow(matchId);
  if (!match) throw fail('match not found', 404);
  let inningsList = await inningsOf(match.id);
  let innings = inningsList.at(-1);
  if (!innings) throw fail('match has no innings', 409);

  let events = await eventsOf(innings.id);
  if (!events.length && innings.number === 2) {
    await q('DELETE FROM innings WHERE id = $1', [innings.id]);
    inningsList = await inningsOf(match.id);
    innings = inningsList.at(-1);
    if (!innings) throw fail('nothing to undo', 409);
  }
  const last = await one(
    'SELECT id FROM ball_events WHERE innings_id = $1 ORDER BY seq DESC LIMIT 1',
    [innings.id],
  );
  if (!last) throw fail('nothing to undo', 409);
  await q('DELETE FROM ball_events WHERE id = $1', [last.id]);
  await q("UPDATE matches SET status = 'live', result_text = '', updated_at = $1 WHERE id = $2", [
    now(),
    match.id,
  ]);
  const view = await liveView(await matchRow(match.id));
  broadcast(match.id, view);
  return view;
}

async function endFirstInnings(matchId) {
  const match = await matchRow(matchId);
  if (!match) throw fail('match not found', 404);
  const inningsList = await inningsOf(match.id);
  const innings = inningsList.at(-1);
  if (!innings) throw fail('match has no innings', 409);
  if (innings.number !== 1) throw fail('the second innings has already started', 409);
  const score = computeInnings(await eventsOf(innings.id), match.overs, innings.target);
  if (score.legalBalls === 0) throw fail('the first innings has not started yet', 409);
  if (inningsList.some((entry) => Number(entry.number) === 2)) {
    throw fail('the second innings has already started', 409);
  }

  await q(
    `INSERT INTO innings (id, match_id, number, batting_team_id, bowling_team_id, target)
     VALUES ($1, $2, 2, $3, $4, $5)`,
    [`${match.id}_i2`, match.id, innings.bowling_team_id, innings.batting_team_id, score.runs + 1],
  );
  await q('UPDATE matches SET updated_at = $1 WHERE id = $2', [now(), match.id]);

  const view = await liveView(await matchRow(match.id));
  broadcast(match.id, view);
  return view;
}

api.post('/broadcast/:id/end-innings', requireScorerOrAdmin, h(async (req, res) => {
  try {
    res.json(await endFirstInnings(req.params.id));
  } catch (err) {
    res.status(err.status || 500).json({ error: err.message });
  }
}));

api.post('/broadcast/:id/score', requireScorerOrAdmin, h(async (req, res) => {
  try {
    res.json(await manualScore(req.params.id, req.body || {}));
  } catch (err) {
    res.status(err.status || 500).json({ error: err.message });
  }
}));

api.post('/broadcast/:id/undo', requireScorerOrAdmin, h(async (req, res) => {
  try {
    res.json(await undoManualBall(req.params.id));
  } catch (err) {
    res.status(err.status || 500).json({ error: err.message });
  }
}));

/* ----------------------------------------------------------------------- posts */

api.get('/posts', h(async (req, res) => {
  const kind = req.query.kind;
  const rows = kind
    ? await many('SELECT * FROM posts WHERE hidden = 0 AND kind = $1 ORDER BY created_at DESC', [String(kind)])
    : await many('SELECT * FROM posts WHERE hidden = 0 ORDER BY created_at DESC');
  res.json(rows);
}));

api.post('/posts', requireAuth, h(async (req, res) => {
  const { kind = 'community', title, body, tag = null } = req.body || {};
  if (!title || !body) return res.status(400).json({ error: 'title and body required' });

  const post = {
    id: newId('p_'),
    kind: String(kind),
    author: req.user.name,
    title: String(title),
    body: String(body),
    tag,
    created_at: now(),
  };
  await q(
    `INSERT INTO posts (id, kind, author, title, body, tag, likes, hidden, created_at)
     VALUES ($1,$2,$3,$4,$5,$6,0,0,$7)`,
    [post.id, post.kind, post.author, post.title, post.body, post.tag, post.created_at],
  );
  res.status(201).json(await one('SELECT * FROM posts WHERE id = $1', [post.id]));
}));

api.post('/posts/:id/like', h(async (req, res) => {
  const post = await one('UPDATE posts SET likes = likes + 1 WHERE id = $1 RETURNING *', [req.params.id]);
  if (!post) return res.status(404).json({ error: 'post not found' });
  res.json(post);
}));

/* --------------------------------------------------------------------- tickers */

api.get('/tickers', h(async (req, res) => {
  const matchId = String(req.query.match || '').trim();
  const rows = await many(
    'SELECT id, text, kind, sort_order AS "sortOrder" FROM tickers WHERE active = 1 ORDER BY sort_order, created_at',
  );

  // A per-match ticker line set from the app (PRO) comes first.
  const customItems = [];
  if (matchId) {
    const custom = await one(
      'SELECT ticker_text FROM matches WHERE id = $1',
      [matchId],
    );
    const text = String(custom?.ticker_text || '').trim();
    if (text) {
      customItems.push({
        id: `custom:${matchId}`,
        text,
        kind: 'news',
        sortOrder: -2000,
      });
    }
  }

  // Put the match being scored right now at the front of the ticker, so the
  // overlay and the app show the live score even when no admin ticker exists.
  const liveRows = await many(
    "SELECT * FROM matches WHERE status = 'live' ORDER BY COALESCE(updated_at, created_at) DESC LIMIT 3",
  );
  const liveItems = [];
  for (const match of liveRows) {
    const view = await liveView(match);
    if (!view) continue;
    const a = view.teamA || {};
    const b = view.teamB || {};
    const batting = view.battingTeamId === a.id ? a : b;
    const bowling = view.battingTeamId === a.id ? b : a;
    const score = view.score || {};
    const short = (team) => String(team.shortName || team.name || 'â€”').toUpperCase();
    let text =
      `${short(batting)} ${score.runs ?? 0}/${score.wickets ?? 0} ` +
      `(${score.overs ?? '0.0'}) vs ${short(bowling)}`;
    if (view.target) {
      const ballsLeft = Math.max(
        0,
        Number(match.overs || 0) * 6 - Number(score.legalBalls || 0),
      );
      const need = Math.max(0, Number(view.target) - Number(score.runs || 0));
      if (ballsLeft > 0) text += ` Â· need ${need} off ${ballsLeft}`;
    }
    liveItems.push({
      id: `live:${view.matchId}`,
      text,
      kind: 'score',
      sortOrder: -1000,
    });
  }

  const customText = customItems.length ? customItems[0].text : '';
  res.json([
    ...customItems,
    ...liveItems.filter((item) => item.text !== customText),
    ...rows.filter((row) => row.text !== customText),
  ]);
}));

/** PRO operator: set the ticker line the overlay shows for this match. */
api.put('/matches/:id/ticker', h(async (req, res) => {
  const matchId = String(req.params.id || '').trim();
  if (!matchId) return res.status(400).json({ error: 'match id required' });
  const text = String(req.body?.text ?? '').trim().slice(0, 160);

  const match = await one('SELECT id FROM matches WHERE id = $1', [matchId]);
  if (!match) return res.status(404).json({ error: 'match not found' });

  await q('UPDATE matches SET ticker_text = $2, updated_at = $3 WHERE id = $1', [
    matchId,
    text || null,
    now(),
  ]);
  res.json({ ok: true, text });
}));

/* ----------------------------------------------------------------------- store */

api.get('/products', h(async (_req, res) => {
  res.json(await many('SELECT * FROM products ORDER BY category, name'));
}));

api.post('/orders', requireAuth, h(async (req, res) => {
  const { items } = req.body || {};
  if (!Array.isArray(items) || items.length === 0) return res.status(400).json({ error: 'items required' });

  let total = 0;
  for (const item of items) {
    const product = await one('SELECT price FROM products WHERE id = $1', [item.productId]);
    if (!product) return res.status(400).json({ error: `unknown product ${item.productId}` });
    total += product.price * Number(item.quantity ?? 1);
  }

  const order = {
    id: newId('o_'),
    user_id: req.user.sub,
    total,
    items_json: JSON.stringify(items),
    created_at: now(),
  };
  await q(
    'INSERT INTO orders (id, user_id, total, items_json, created_at) VALUES ($1,$2,$3,$4,$5)',
    [order.id, order.user_id, order.total, order.items_json, order.created_at],
  );
  res.status(201).json({ id: order.id, total, status: 'placed' });
}));

/* ----------------------------------------------------------------------- admin */

api.post('/admin/login', (req, res) => {
  if ((req.body || {}).key !== ADMIN_KEY) return res.status(401).json({ error: 'invalid admin key' });
  res.json({ ok: true });
});

api.get('/admin/overview', requireAdmin, h(async (_req, res) => {
  const counts = await one(`
    SELECT
      (SELECT COUNT(*) FROM users) AS users,
      (SELECT COUNT(*) FROM teams) AS teams,
      (SELECT COUNT(*) FROM matches) AS matches,
      (SELECT COUNT(*) FROM matches WHERE status = 'live') AS "liveMatches",
      (SELECT COUNT(*) FROM posts) AS posts,
      (SELECT COUNT(*) FROM posts WHERE hidden = 1) AS "hiddenPosts",
      (SELECT COUNT(*) FROM tickers) AS tickers,
      (SELECT COUNT(*) FROM tickers WHERE active = 1) AS "activeTickers",
      (SELECT COUNT(*) FROM orders) AS orders,
      (SELECT COALESCE(SUM(total), 0) FROM orders) AS revenue
  `);
  const recentMatches = await many('SELECT id, status, created_at FROM matches ORDER BY created_at DESC LIMIT 5');
  res.json({ ...counts, recentMatches });
}));

api.get('/admin/users', requireAdmin, h(async (_req, res) => {
  res.json(await many('SELECT id, name, email, role, created_at FROM users ORDER BY created_at DESC'));
}));

api.get('/admin/posts', requireAdmin, h(async (_req, res) => {
  res.json(await many('SELECT * FROM posts ORDER BY created_at DESC'));
}));

api.patch('/admin/posts/:id', requireAdmin, h(async (req, res) => {
  const post = await one('UPDATE posts SET hidden = $1 WHERE id = $2 RETURNING *', [
    req.body?.hidden ? 1 : 0,
    req.params.id,
  ]);
  if (!post) return res.status(404).json({ error: 'post not found' });
  res.json(post);
}));

api.delete('/admin/posts/:id', requireAdmin, h(async (req, res) => {
  const deleted = await one('DELETE FROM posts WHERE id = $1 RETURNING id', [req.params.id]);
  if (!deleted) return res.status(404).json({ error: 'post not found' });
  res.json({ deleted: true });
}));

api.get('/admin/tickers', requireAdmin, h(async (_req, res) => {
  res.json(await many('SELECT * FROM tickers ORDER BY sort_order, created_at DESC'));
}));

api.post('/admin/tickers', requireAdmin, h(async (req, res) => {
  const { text, kind = 'news', sortOrder = 0, active = true } = req.body || {};
  if (!text || !String(text).trim()) return res.status(400).json({ error: 'text required' });

  const ticker = {
    id: newId('tk_'),
    text: String(text).trim(),
    kind: String(kind),
    active: active ? 1 : 0,
    sort_order: Number(sortOrder) || 0,
    created_at: now(),
  };
  await q(
    'INSERT INTO tickers (id, text, kind, active, sort_order, created_at) VALUES ($1,$2,$3,$4,$5,$6)',
    [ticker.id, ticker.text, ticker.kind, ticker.active, ticker.sort_order, ticker.created_at],
  );
  res.status(201).json(await one('SELECT * FROM tickers WHERE id = $1', [ticker.id]));
}));

api.patch('/admin/tickers/:id', requireAdmin, h(async (req, res) => {
  const existing = await one('SELECT * FROM tickers WHERE id = $1', [req.params.id]);
  if (!existing) return res.status(404).json({ error: 'ticker not found' });

  const body = req.body || {};
  const next = {
    text: body.text !== undefined ? String(body.text).trim() : existing.text,
    kind: body.kind !== undefined ? String(body.kind) : existing.kind,
    active: body.active !== undefined ? (body.active ? 1 : 0) : existing.active,
    sort_order: body.sortOrder !== undefined ? Number(body.sortOrder) || 0 : existing.sort_order,
  };
  if (!next.text) return res.status(400).json({ error: 'text cannot be empty' });

  const updated = await one(
    'UPDATE tickers SET text = $1, kind = $2, active = $3, sort_order = $4 WHERE id = $5 RETURNING *',
    [next.text, next.kind, next.active, next.sort_order, req.params.id],
  );
  res.json(updated);
}));

api.delete('/admin/tickers/:id', requireAdmin, h(async (req, res) => {
  const deleted = await one('DELETE FROM tickers WHERE id = $1 RETURNING id', [req.params.id]);
  if (!deleted) return res.status(404).json({ error: 'ticker not found' });
  res.json({ deleted: true });
}));

api.get('/admin/matches', requireAdmin, h(async (_req, res) => {
  const rows = await many('SELECT * FROM matches ORDER BY created_at DESC');
  const views = [];
  for (const m of rows) {
    views.push((await liveView(m)) ?? {
      matchId: m.id,
      status: m.status,
      venue: m.venue,
      overs: m.overs,
      tournament: m.tournament || 'ActiScore League',
      overlaySlug: m.overlay_slug || '',
      overlayName: m.overlay_name || '',
      teamA: await teamById(m.team_a_id),
      teamB: await teamById(m.team_b_id),
    });
  }
  res.json(views);
}));

api.patch('/admin/matches/:id', requireAdmin, h(async (req, res) => {
  const { status } = req.body || {};
  if (!['setup', 'live', 'completed', 'abandoned'].includes(status)) {
    return res.status(400).json({ error: 'invalid status' });
  }
  const updated = await one(
    'UPDATE matches SET status = $1, updated_at = $2 WHERE id = $3 RETURNING id',
    [status, now(), req.params.id],
  );
  if (!updated) return res.status(404).json({ error: 'match not found' });
  res.json({ ok: true });
}));

api.get('/admin/orders', requireAdmin, h(async (_req, res) => {
  res.json(await many('SELECT * FROM orders ORDER BY created_at DESC'));
}));
