import { Router } from 'express';
import bcrypt from 'bcryptjs';
import { many, newId, newMatchId, now, one, pool, q } from './db.js';
import { sideDb } from './sideDb.js';
import { requireAdmin, requireAuth, signUser, ADMIN_KEY, verifyDeviceToken, verifyUserToken } from './auth.js';
import {
  batRunsOf, bowlerRunsOf, byesOf, computeInnings, countsAsWicket, isBowlersWicket, isDelivery, isFaced, isFour, isLegalBall, isSix,
  outWords, oversOfInnings, rulesOf, teamRunsOf, wicketsForAllOut,
} from './score.js';
import { buildInningsCard, buildOverlayStats, scoreRevision } from './overlaystats.js';
import { endInnings, scoreBall, undoBall } from './manual_scoring.js';
import { packageApi } from './packages.js';
import { discoveryApi, ensureUsername } from './discovery.js';
import { tournamentApi } from './tournaments.js';
import { badgeApi, awardMatch } from './badges.js';
import { createDemoData } from './v1/demoData.js';
import { loadMvpConfig } from './mvp_config.js';
import { buildMatchNotes, enrichWithAi } from './match_notes.js';
import { aggregateMvp, computeMatchMvp } from './mvp.js';
import { replayEngine } from './replay/engine.js';
import { currentScorer, matchAccess } from './v1/matchAccess.js';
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

/** For scoring from the admin panel: a refusal carries a code the panel acts on. */
const manual = (fn) => h(async (req, res) => {
  try {
    await fn(req, res);
  } catch (err) {
    if (!err.status) throw err;
    res.status(err.status).json({ error: err.message, code: err.code });
  }
});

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

const adminKeyOk = (req) =>
  (req.headers['x-admin-key'] || req.query.adminKey || req.query.key) === ADMIN_KEY;

const bearerToken = (req) => {
  const header = String(req.headers.authorization || '');
  return header.startsWith('Bearer ') ? header.slice(7).trim() : '';
};

/** The signed-in person behind this request, or null. */
const signedInUser = (req) => {
  try {
    return verifyUserToken(bearerToken(req));
  } catch {
    return null;
  }
};

const SIGN_IN = { error: 'Please sign in again to continue.', code: 'SIGN_IN_REQUIRED' };
const NOT_ALLOWED = {
  error: 'Only the organiser and their scorers can do this.',
  code: 'NOT_ALLOWED',
};

/** Without a save for this long, another scorer may start. */
const LEASE_MS = 5 * 60_000;
const isOver = (status) => status === 'completed' || status === 'abandoned';
const ACCESS_CACHE_MS = 60_000;
const accessCache = new Map();

/** Match permissions; a yes is remembered for a minute so scoring stays quick. */
async function accessTo(matchId, user, known = undefined) {
  const key = `${matchId}|${user.sub}`;
  const cached = accessCache.get(key);
  if (cached && now() - cached.at < ACCESS_CACHE_MS) return cached.access;
  const match = known ?? (await one('SELECT * FROM matches WHERE id = $1', [String(matchId)]));
  const access = await matchAccess({ store: matchHooks.store, user, match });
  if (access.canScore) {
    if (accessCache.size > 2000) accessCache.clear();
    accessCache.set(key, { access, at: now() });
  }
  return access;
}

/**
 * Overlay, replay and score controls of one match: its organiser or scorer
 * (signed in), the admin panel, or a paired broadcast device. Paired device
 * tokens are match-scoped: the device's match id must equal the requested one.
 */
const requireMatchControl = (req, res, next) => {
  if (adminKeyOk(req)) return next();
  const wanted = String(
    req.body?.matchId || req.query.matchId || req.params.matchId || req.params.id || '',
  );
  const user = signedInUser(req);
  if (user) {
    if (!wanted) return req.method === 'GET' ? next() : res.status(403).json(NOT_ALLOWED);
    return accessTo(wanted, user)
      .then((access) => (access.canScore ? next() : res.status(403).json(NOT_ALLOWED)))
      .catch(next);
  }
  const deviceToken = String(req.headers['x-device-token'] || bearerToken(req));
  if (!deviceToken) return res.status(401).json(SIGN_IN);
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
      if (wanted && device.match_id && String(device.match_id) !== wanted) {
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

api.get('/replay/status', requireMatchControl, h(async (req, res) => {
  await replayEngine.init();
  res.json(replayEngine.status(req.query.matchId));
}));

api.get('/replay/settings', requireMatchControl, h(async (_req, res) => {
  await replayEngine.init();
  res.json({ settings: replayEngine.settings, engine: replayEngine.bridgeStatus() });
}));

api.patch('/replay/settings', requireMatchControl, h(async (req, res) => {
  await replayEngine.init();
  const settings = await replayEngine.updateSettings(req.body || {});
  res.json({ ok: true, settings, engine: replayEngine.bridgeStatus() });
}));

api.post('/replay/start', requireMatchControl, h(async (req, res) => {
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

api.post('/replay/cancel', requireMatchControl, h(async (req, res) => {
  const body = req.body || {};
  const status = await replayEngine.cancel(body.matchId || req.query.matchId, body.requestId || req.query.requestId);
  res.json(status);
}));

api.post('/replay/return-live', requireMatchControl, h(async (req, res) => {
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
  const admin = adminKeyOk(req);
  const tokenOk = Boolean(session && body.token && body.token === session.rendererToken);
  if (!admin && !tokenOk) {
    return res.status(401).json({ error: 'invalid renderer token' });
  }
  res.json(replayEngine.rendererEvent(body.matchId || session?.matchId, {
    event: body.event,
    requestId,
    at: body.at,
  }));
}));

api.get('/replay/clips', requireMatchControl, h(async (req, res) => {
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

/** What the details of a match or a ball may take up at most. */
const DETAILS_MAX = 20_000;

/** A plain object from the phone, or null: nothing sent or far too big. */
const cleanDetails = (value) => {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  return JSON.stringify(value).length > DETAILS_MAX ? null : value;
};

/** What is worth a replay: a wicket, a six or a four; otherwise empty. */
const ballMoment = (ball) => {
  if (countsAsWicket(ball)) return 'wicket';
  if (isSix(ball)) return 'six';
  return isFour(ball) ? 'four' : '';
};

/** A whole number of overs between [min] and [max], or null when not sent. */
const limitOvers = (value, min, max) => {
  if (value === undefined || value === null || value === '') return null;
  const n = Math.trunc(Number(value));
  if (!Number.isFinite(n)) return null;
  return Math.min(Math.max(n, min), Math.max(min, max));
};

/** Both teams' players and anybody else who was picked for, or played in, these matches. */
const matchPeople = (matches, db) =>
  db.many(
    `SELECT id, name, team_id FROM players
      WHERE team_id = ANY($2::text[])
         OR id = ANY(ARRAY(
              SELECT player_id FROM match_players WHERE match_id = ANY($1::text[])
              UNION
              SELECT person FROM innings i
                JOIN ball_events e ON e.innings_id = i.id
                CROSS JOIN LATERAL unnest(ARRAY[e.batter_id, e.non_striker_id, e.bowler_id, e.fielder_id, e.dismissed_player_id]) AS person
               WHERE i.match_id = ANY($1::text[]) AND person IS NOT NULL))`,
    [matches.map((m) => m.id), teamsOfMatches(matches)],
  );

const teamsOfMatches = (matches) => [...new Set(matches.flatMap((m) => [m.team_a_id, m.team_b_id]))];

/**
 * Team logos for the overlays, by team id. The phone does not send them with
 * a score, and the score must not wait for the database, so they are kept here.
 */
const teamLogos = new Map();
const logoOf = (id) => (teamLogos.has(id) ? { logo: teamLogos.get(id) } : {});

async function learnLogos(ids) {
  const unknown = ids.filter((id) => id && !teamLogos.has(id));
  if (!unknown.length) return;
  if (teamLogos.size > 2000) teamLogos.clear();
  for (const row of await sideDb.many('SELECT id, logo_url FROM teams WHERE id = ANY($1::text[])', [unknown])) {
    teamLogos.set(row.id, row.logo_url || '');
  }
}

/** Build the overlay payload straight from the app's snapshot, before DB I/O. */
function snapshotView({ match, teams = [], players = [], innings = [], events = [], matchPlayers = [] }) {
  const current = innings.at(-1);
  if (!current) return null;
  const names = new Map(players.map((p) => [p.id, p.name]));
  const ballsOf = (one) => events
    .filter((e) => e.inningsId === one.id)
    .sort((a, b) => Number(a.seq) - Number(b.seq))
    .map((e) => ({
      ...e,
      runs_bat: Number(e.runsBat ?? 0),
      extra_runs: Number(e.extraRuns ?? 0),
      extra_type: e.extraType ?? 'none',
      is_wicket: e.isWicket ? 1 : 0,
      wicket_type: e.wicketType ?? null,
      dismissed_player_id: e.dismissedPlayerId ?? null,
      fielder_id: e.fielderId ?? null,
      batter_id: e.batterId,
      non_striker_id: e.nonStrikerId,
      bowler_id: e.bowlerId,
    }));
  const rows = ballsOf(current);
  const first = innings.length > 1 ? innings[0] : null;
  const firstRows = first ? ballsOf(first) : [];
  const battingOrder = matchPlayers
    .filter((p) => p.teamId === current.battingTeamId)
    .sort((a, b) => Number(a.battingOrder ?? 0) - Number(b.battingOrder ?? 0))
    .map((p) => p.playerId);
  const squadSize = battingOrder.length || players.filter((p) => p.teamId === current.battingTeamId).length;
  const score = computeInnings(rows, oversOfInnings(match, current.number), current.target ?? null, squadSize, rulesOf(match));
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
  if (firstRows.length) extra.comparison.first = firstComparison(firstRows, oversOfInnings(match, 1), first.target, teamNameIn(teamRows, first.battingTeamId));
  extra.comparison.second.teamName = teamNameIn(teamRows, current.battingTeamId);
  return withCards({
    matchId: match.id,
    status: match.status,
    overs: oversOfInnings(match, current.number),
    venue: match.venue ?? '',
    breakStatus: breakOf(match),
    overlaySlug: match.overlaySlug ?? '',
    overlayName: match.overlayName ?? '',
    teamA: { id: a.id, name: a.name, shortName: a.shortName, color: a.color, ...logoOf(a.id) },
    teamB: { id: b.id, name: b.name, shortName: b.shortName, color: b.color, ...logoOf(b.id) },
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
    lastBall: bar.lastBall,
    ...extra,
  }, names, [[first, firstRows], [current, rows]]);
}

/** What the scorer set when play stopped: "Drinks", "Rain" ...; empty while playing. */
const breakOf = (match) => (match.status === 'live' ? String(match.details?.break ?? '') : '');

const teamNameIn = (teams, id) => teams.find((team) => team?.id === id)?.name ?? '';

/** The first innings, next to the one being played now. */
function firstComparison(events, overs, target, teamName) {
  const card = buildInningsCard(events, () => '');
  return {
    ...computeInnings(events, Number(overs ?? 20), target ?? null),
    boundaries: card ? card.fours + card.sixes : 0,
    extras: card?.extras ?? 0,
    teamName,
  };
}

/** Adds both innings as scorecards, and the name of this exact score. */
function withCards(view, names, innings) {
  const cards = innings
    .filter(([one]) => one)
    .map(([one, events]) => buildInningsCard(events, (id) => names.get(id) ?? 'Player', one))
    .filter(Boolean);
  return { ...view, cards, revision: scoreRevision(view) };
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
  const cameBack = (id) => {
    const row = batting.get(id);
    if (row?.retired) Object.assign(row, { out: 'not out', retired: false });
  };
  const bowler = (id) => {
    if (!bowling.has(id)) bowling.set(id, { id, name: names.get(id) ?? 'Player', balls: 0, runs: 0, wickets: 0 });
    return bowling.get(id);
  };

  for (const e of events) {
    const isWide = e.extra_type === 'wide';
    const isNoBall = e.extra_type === 'noBall';
    const legalBall = isLegalBall(e);
    const batRuns = batRunsOf(e);
    const total = teamRunsOf(e);
    // A wide or a no-ball is saved with its one-run penalty in extra_runs.
    // Runs off the bat are never extras.
    const extraRuns = Number(e.extra_runs || 0);
    const byes = byesOf(e);
    if (isWide) extras.wides += extraRuns;
    else if (isNoBall) {
      extras.noBalls += extraRuns - byes;
      if (e.details?.via === 'bye') extras.byes += byes;
      else extras.legByes += byes;
    }
    else if (e.extra_type === 'bye') extras.byes += extraRuns;
    else if (e.extra_type === 'legBye') extras.legByes += extraRuns;
    else if (e.extra_type === 'penalty') extras.penalty += extraRuns;
    extras.total += extraRuns;

    runs += total;
    if (legalBall) legal += 1;

    const bat = batter(e.batter_id);
    cameBack(e.batter_id);
    cameBack(e.non_striker_id);
    bat.runs += batRuns;
    if (isFaced(e)) bat.balls += 1;
    if (isFour(e)) bat.fours += 1;
    if (isSix(e)) bat.sixes += 1;

    const bowl = bowler(e.bowler_id);
    if (legalBall) bowl.balls += 1;
    bowl.runs += bowlerRunsOf(e);

    const overIndex = Math.floor(Math.max(0, legal - (legalBall ? 1 : 0)) / 6);
    if (!overs[overIndex]) overs[overIndex] = { over: overIndex + 1, runs: 0, wickets: 0 };
    overs[overIndex].runs += total;

    const outId = e.dismissed_player_id || e.batter_id;
    if (e.is_wicket) {
      const outBat = batter(outId);
      outBat.out = outWords(e);
      outBat.retired = !countsAsWicket(e);
      if (isBowlersWicket(e)) bowl.wickets += 1;
    }
    if (countsAsWicket(e)) {
      wickets += 1;
      overs[overIndex].wickets += 1;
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
  const squadSize = squadFor(current.batting_team_id ?? current.battingTeamId).length;
  const squadA = squadFor(match.team_a_id);
  const squadB = squadFor(match.team_b_id);
  const squadAHtml = squadA.map((n) => `<div><span>${he(n)}</span></div>`).join('');
  const squadBHtml = squadB.map((n) => `<div><span>${he(n)}</span></div>`).join('');

  const tossWinner = match.details?.tossOpen ? null : teams.find((t) => t.id === match.toss_winner_id);
  const toss = tossWinner
    ? `${tossWinner.name} won the toss and chose to ${match.toss_decision === 'bowl' ? 'bowl' : 'bat'}`
    : '';

  const ballDisplay = (e) => {
    let label = '•';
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
    } else if (!isDelivery(e)) {
      label = `P${e.extra_runs}`;
      kind = 'extra';
    } else if (Number(e.runs_bat) > 0) {
      label = String(e.runs_bat);
      kind = isSix(e) ? 'six' : isFour(e) ? 'four' : 'run';
    }
    if (countsAsWicket(e)) {
      label = 'W';
      kind = 'wicket';
    }
    return { label, kind };
  };
  const lastSix = events.filter((e) => teamRunsOf(e) || isDelivery(e) || countsAsWicket(e)).slice(-6).map(ballDisplay);
  const lastSixHtml = lastSix
    .map((b) => `<span class="tr-ball ${b.kind}">${he(b.label)}</span>`)
    .join('');

  const partnerships = [];
  let pRuns = 0;
  let pBalls = 0;
  for (const e of events) {
    pRuns += teamRunsOf(e);
    if (isLegalBall(e)) pBalls += 1;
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
  // Only when the scorer set a powerplay for this match.
  const powerplayLimit = Number(match.power_play ?? match.powerPlay ?? 0) || 0;
  // The scorer may choose single overs for up to three powerplays.
  const chosen = Array.isArray(match.details?.powerPlays) ? match.details.powerPlays : null;
  const thisOverNo = Math.floor(legal / 6) + 1;
  powerplay.number = chosen ? chosen.findIndex((list) => Array.isArray(list) && list.includes(thisOverNo)) + 1 : 0;
  powerplay.active = chosen ? powerplay.number > 0 : powerplayLimit > 0 && legal < powerplayLimit * 6;

  const boundaries = battingRows.reduce((n, b) => n + b.fours + b.sixes, 0);
  const bestBatter = [...battingRows].sort((a, b) => b.runs - a.runs)[0] ?? null;
  const bestBowler = [...bowlingRows].sort((a, b) => b.wickets - a.wickets || a.runs - b.runs)[0] ?? null;
  const projected = legal ? Math.round((runs / (legal / 6)) * oversOfInnings(match, current.number)) : 0;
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
    lastWicket: fow.length ? fow[fow.length - 1] : { batter: '—', score: 0, wicket: 0, over: '0.0' },
    partnerships,
    powerplay,
    boundaries,
    bestBatter,
    bestBowler,
    playerOfMatch: bestBatter,
    projected,
    wicketsLeft: Math.max(0, wicketsForAllOut(squadSize, rulesOf(match).lastBatter) - wickets),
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
/**
 * Every phone asks for the live matches every few seconds, so one answer is
 * shared for a moment. A new ball clears it at once (see broadcast).
 */
const LIVE_CACHE_MS = 5000;
let liveCache = null;
/** Shown for up to a minute while the database does not answer. */
let lastLive = { at: 0, views: [] };
function liveViews() {
  if (liveCache && now() < liveCache.until) return liveCache.views;
  const loading = loadLiveViews();
  const entry = {
    until: Infinity,
    views: loading.catch((err) => {
      if (now() - lastLive.at > 60_000) throw err;
      return lastLive.views;
    }),
  };
  liveCache = entry;
  loading.then((views) => {
    lastLive = { at: now(), views };
  }, () => {});
  entry.views.then(
    () => {
      entry.until = now() + LIVE_CACHE_MS;
    },
    () => {
      if (liveCache === entry) liveCache = null;
    },
  );
  return entry.views;
}

/**
 * The score that was last sent out for a match. Saving a ball takes a moment,
 * and until then the database still has the old score: without this, a viewer
 * who asks in between would see the score jump back.
 */
const LIVE_NOW_MS = 15_000;
const liveNow = new Map();
const newestView = (matchId) => {
  const known = liveNow.get(String(matchId));
  return known && now() - known.at < LIVE_NOW_MS ? known.view : null;
};

/** What a viewer may see now: the newest score, otherwise the saved one. */
/**
 * Every open overlay and phone asks for the score every few seconds. When the
 * database is far away each read takes seconds, so one read of a match is
 * shared for a moment instead of every viewer starting its own. A ball clears
 * it at once (see broadcast).
 */
const SAVED_VIEW_MS = 15_000;
/** Nothing is scored in these any more; a change of the match itself still shows at once. */
const OVER_VIEW_MS = 60_000;
const savedViews = new Map();
function keptView(match) {
  const hit = savedViews.get(String(match.id));
  const keep = ['completed', 'abandoned'].includes(match.status) ? OVER_VIEW_MS : SAVED_VIEW_MS;
  return hit && hit.version === match.updated_at && now() - hit.at < keep ? hit.view : null;
}

function keepView(match, view) {
  const key = String(match.id);
  if (savedViews.size > 2000) savedViews.clear();
  savedViews.set(key, { at: now(), version: match.updated_at, view });
  view.catch(() => {
    if (savedViews.get(key)?.view === view) savedViews.delete(key);
  });
  return view;
}

const savedView = (match) => keptView(match) ?? keepView(match, liveView(match, sideDb));

/** So many matches are read from the database in one go. */
const MATCHES_AT_ONCE = 50;

/**
 * A whole list of matches. Each match on its own takes several questions to
 * the database, one after another; here the same few questions fetch them all.
 * A save changes updated_at, so a match that was scored since is read again.
 */
async function listViews(rows) {
  const missing = rows.filter((m) => !keptView(m));
  for (let at = 0; at < missing.length; at += MATCHES_AT_ONCE) {
    const some = missing.slice(at, at + MATCHES_AT_ONCE);
    const reading = readMatches(some, sideDb);
    for (const m of some) {
      keepView(m, reading.then((found) => (found.has(m.id) ? viewOf(m, found.get(m.id)) : null)));
    }
  }
  const views = await Promise.all(rows.map(savedView));

  const noInnings = rows.filter((_, i) => !views[i]);
  const teams = noInnings.length
    ? await sideDb.many('SELECT id, name, short_name AS "shortName", color FROM teams WHERE id = ANY($1::text[])', [
        teamsOfMatches(noInnings),
      ])
    : [];
  const team = (id) => teams.find((t) => t.id === id) ?? null;
  return rows.map((m, i) => views[i] ?? {
    matchId: m.id,
    status: m.status,
    venue: m.venue,
    overs: m.overs,
    tournament: m.tournament || 'ActiScore League',
    overlaySlug: m.overlay_slug || '',
    overlayName: m.overlay_name || '',
    teamA: team(m.team_a_id),
    teamB: team(m.team_b_id),
  });
}

async function viewerView(match) {
  const view = newestView(match.id) ?? (await savedView(match));
  // A ball may have come in while the database was read.
  return newestView(match.id) ?? view;
}

// Most recently scored match first, so the overlay follows the game in play
// instead of whichever match happened to be created last.
async function loadLiveViews() {
  const rows = await sideDb.many(
    "SELECT * FROM matches WHERE status = 'live' ORDER BY COALESCE(updated_at, created_at) DESC",
  );
  return (await Promise.all(rows.map(viewerView))).filter(Boolean);
}

/** Tournament fixtures follow the matches scored in the app; set by index.js. */
export const matchHooks = { changed: null, removed: null, removePictures: null, store: null };

/** [db]: sideDb for viewers, so that they never hold up a ball that is being saved. */
async function liveView(match, db = { many }) {
  const found = (await readMatches([match], db)).get(match.id);
  return found ? viewOf(match, found) : null;
}

/** What [viewOf] needs of each match, by match id; matches without an innings are left out. */
async function readMatches(matches, db) {
  const inningsOfMatch = Map.groupBy(
    await db.many('SELECT * FROM innings WHERE match_id = ANY($1::text[]) ORDER BY number', [matches.map((m) => m.id)]),
    (i) => i.match_id,
  );
  const started = matches.filter((m) => inningsOfMatch.has(m.id));
  if (!started.length) return new Map();
  const shown = started.map((match) => {
    const innings = inningsOfMatch.get(match.id);
    return { match, current: innings.at(-1), first: innings.length > 1 ? innings[0] : null };
  });

  // Everything below is independent, so it is read in one go.
  const [balls, people, teams, matchPlayers] = await Promise.all([
    db.many('SELECT * FROM ball_events WHERE innings_id = ANY($1::text[]) AND voided_at IS NULL ORDER BY seq', [
      shown.flatMap(({ current, first }) => [current.id, ...(first ? [first.id] : [])]),
    ]),
    matchPeople(started, db),
    db.many('SELECT id, name, short_name AS "shortName", color, logo_url AS logo FROM teams WHERE id = ANY($1::text[])', [
      teamsOfMatches(started),
    ]),
    db.many('SELECT * FROM match_players WHERE match_id = ANY($1::text[]) ORDER BY batting_order', [started.map((m) => m.id)]),
  ]);
  const ballsOf = Map.groupBy(balls, (e) => e.innings_id);
  const playersOf = Map.groupBy(matchPlayers, (p) => p.match_id);
  return new Map(
    shown.map(({ match, current, first }) => [
      match.id,
      {
        current,
        first,
        events: ballsOf.get(current.id) ?? [],
        firstEvents: (first && ballsOf.get(first.id)) ?? [],
        people,
        teams: teams.filter((t) => t.id === match.team_a_id || t.id === match.team_b_id),
        matchPlayers: playersOf.get(match.id) ?? [],
      },
    ]),
  );
}

function viewOf(match, { current, first, events, firstEvents, people, teams, matchPlayers }) {
  const [teamA, teamB] = [match.team_a_id, match.team_b_id].map((id) => teams.find((t) => t.id === id) ?? null);
  for (const team of teams) teamLogos.set(team.id, team.logo || '');
  const names = new Map(people.map((p) => [p.id, p.name]));
  const allPlayers = people.filter((p) => p.team_id === match.team_a_id || p.team_id === match.team_b_id);
  const teamName = (id) => [teamA, teamB].find((team) => team?.id === id)?.name ?? '';
  const battingOrder = matchPlayers
    .filter((p) => p.team_id === current.batting_team_id)
    .sort((a, b) => Number(a.batting_order ?? 0) - Number(b.batting_order ?? 0))
    .map((p) => p.player_id);
  const squadSize = battingOrder.length || allPlayers.filter((p) => p.team_id === current.batting_team_id).length;
  const score = computeInnings(events, oversOfInnings(match, current.number), current.target, squadSize, rulesOf(match));
  const bar = buildOverlayStats(
    events,
    (id) => names.get(id) ?? 'Player',
    battingOrder,
  );
  const extra = extraMatchData(match, events, current, [teamA, teamB], names, matchPlayers, allPlayers);

  if (first) extra.comparison.first = firstComparison(firstEvents, oversOfInnings(match, 1), first.target, teamName(first.batting_team_id));
  extra.comparison.second.teamName = teamName(current.batting_team_id);

  return withCards({
    matchId: match.id,
    status: match.status,
    overs: oversOfInnings(match, current.number),
    venue: match.venue,
    breakStatus: breakOf(match),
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
    lastBall: bar.lastBall,
    ...extra,
  }, names, [[first, firstEvents], [current, events]]);
}

/* -------------------------------------------------------------------- health */

api.get('/health', h(async (_req, res) => {
  const db = await one('SELECT 1 AS ok');
  res.json({
    ok: db?.ok === 1,
    service: 'crikapp-backend',
    db: 'postgres',
    // Only the state: login codes need 'connected'.
    whatsapp: getWhatsAppStatus().state,
    time: now(),
  });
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
api.post('/matches/:id/officials', requireMatchControl, h(async (req, res) => {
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
  res.json(await listViews(await sideDb.many('SELECT * FROM matches ORDER BY created_at DESC')));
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
  res.json(await liveViews());
}));

/** One specific match, for an overlay pinned with ?match=<id>. */
api.get('/live/:id', h(async (req, res) => {
  // The score that was just sent out needs no database read at all.
  const sent = newestView(req.params.id);
  if (sent) return res.json(sent);
  const match = await matchRow(req.params.id);
  if (!match) return res.status(404).json({ error: 'match not found' });
  const view = await viewerView(match);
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
      score: computeInnings(events, oversOfInnings(match, i.number), i.target, 0, rulesOf(match)),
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
        status, result_text, created_at, updated_at, created_by)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)`,
    [
      match.id, match.team_a_id, match.team_b_id, match.overs, match.venue,
      match.tournament, match.overlay_slug, match.overlay_name,
      match.status, match.result_text, match.created_at, match.updated_at, req.user.sub,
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
const BEAT_MS = 5000;
/** The newest score sent to the open streams of a match (see scoreRevision). */
const newestRevision = new Map();

api.get('/matches/:id/stream', h(async (req, res) => {
  // A match that just had a ball needs no database read to be known.
  const id = String(req.params.id);
  const known = newestView(id);
  const match = known ? { id } : await matchRow(id);
  if (!match) return res.status(404).end();

  res.set({
    'Content-Type': 'text/event-stream',
    'Cache-Control': 'no-cache, no-transform',
    Connection: 'keep-alive',
    // Prevent Cloudflare/nginx from buffering the overlay SSE stream.
    'X-Accel-Buffering': 'no',
  });
  res.flushHeaders?.();
  // A dropped stream is opened again after one second.
  res.write('retry: 1000\n\n');

  // Listen for balls first, then read the score: a ball scored while the
  // score is being read is not missed.
  const set = streams.get(match.id) ?? new Set();
  set.add(res);
  streams.set(match.id, set);

  // Says every few seconds that the stream is alive and which score is the
  // newest: an overlay that hears nothing opens a new stream, and one that
  // missed a ball asks for the score.
  const timer = setInterval(() => {
    res.write(`event: beat\ndata: ${JSON.stringify({ revision: newestRevision.get(match.id) ?? null })}\n\n`);
  }, BEAT_MS);
  req.on('close', () => {
    clearInterval(timer);
    set.delete(res);
    if (!set.size && streams.get(match.id) === set) {
      streams.delete(match.id);
      newestRevision.delete(match.id);
    }
  });

  try {
    const hello = known ?? (await viewerView(match));
    // Ready for the next ball; the score itself does not wait for a picture.
    learnLogos([hello?.teamA?.id, hello?.teamB?.id]).catch((err) => console.warn('[logos]', err.message));
    if (hello?.revision && !newestRevision.has(match.id) && set.size) newestRevision.set(match.id, hello.revision);
    if (!res.writableEnded) res.write(`event: hello\ndata: ${JSON.stringify(hello)}\n\n`);
  } catch (err) {
    // The stream is open already; the next ball brings the score.
    console.error('[live] could not read the score for a new viewer:', err.message);
  }
}));

function broadcast(matchId, payload, event = 'ball') {
  liveCache = null;
  savedViews.delete(String(matchId));
  if (event === 'ball') {
    if (liveNow.size > 500) liveNow.clear();
    if (payload) {
      liveNow.set(String(matchId), { view: payload, at: now() });
      // It stays right until the next ball, so it also stands in for the saved
      // one for a while after that.
      savedViews.set(String(matchId), { view: Promise.resolve(payload), at: now() + LIVE_NOW_MS });
    } else liveNow.delete(String(matchId));
  }
  const set = streams.get(matchId);
  if (!set) return;
  if (event === 'ball' && payload?.revision) newestRevision.set(String(matchId), payload.revision);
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
    const view = await liveView(match, sideDb);
    if (view) broadcast(match.id, view, 'ball');
  } catch (err) {
    console.error('[realtime] v1 score fan-out failed:', err.message);
  }
}

/**
 * The points table of these matches' tournament changed (a result, a rule or a
 * fixture edit). Open overlays fetch the table again; nothing is sent when no
 * overlay is open.
 */
export function broadcastPointsChanged(matchIds) {
  for (const id of matchIds || []) {
    const set = streams.get(String(id));
    if (!set || !set.size) continue;
    const body = JSON.stringify({ matchId: String(id), at: now() });
    for (const res of set) {
      try {
        res.write(`event: points\ndata: ${body}\n\n`);
      } catch {
        // a closed stream is removed by its own close handler
      }
    }
  }
}

/** OBS operator control: show a team intro on the overlay attached to this match. */
api.post('/matches/:id/intro', requireMatchControl, h(async (req, res) => {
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
api.post('/matches/:id/graphic', requireMatchControl, h(async (req, res) => {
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
 * Realtime fan-out. Crick-App uses direct PostgreSQL (no Supabase Realtime):
 * every write goes through this backend, so the inline broadcast() calls in
 * the routes below already push each change to the OBS overlay SSE streams.
 * Kept as a named export so the boot sequence stays the same.
 */
export function startRealtime() {
  console.log('Realtime: direct SSE broadcast (PostgreSQL, no Supabase)');
  return null;
}

api.post('/matches/:id/balls', requireMatchControl, manual(async (req, res) => {
  const { batterId, bowlerId } = req.body || {};
  if (!batterId || !bowlerId) return res.status(400).json({ error: 'batterId and bowlerId required' });
  res.status(201).json(await showManual(req.params.id, await scoreBall(req.params.id, req.body)));
}));

/* ------------------------------------------------------------- match (app) */

/** Newest snapshot taken per match: { holder, sentAt }. */
const snapshotOrder = new Map();

/** A score that could not be saved is not shown any longer. */
function forgetView(matchId) {
  liveNow.delete(String(matchId));
  savedViews.delete(String(matchId));
}

/** Saves of one match one after another, so that each sees what the last one wrote. */
const saving = new Map();
async function inTurn(matchId, save) {
  const key = String(matchId);
  const last = saving.get(key);
  const turn = (async () => {
    await last?.catch(() => {});
    return save();
  })();
  saving.set(key, turn);
  try {
    return await turn;
  } finally {
    if (saving.get(key) === turn) saving.delete(key);
  }
}

/**
 * Writes the balls of a snapshot ($1 the balls, $2 the match, $3 the ids of
 * the balls) and removes the ones that were undone. Balls that are saved
 * already and did not change are left alone. [only] is a condition for both.
 */
const saveBallsSql = (only = 'TRUE') => `undone AS (
     DELETE FROM ball_events
      WHERE innings_id IN (SELECT id FROM innings WHERE match_id = $2)
        AND NOT (id = ANY($3::text[])) AND ${only}
   ), balls AS (
     INSERT INTO ball_events
       (id, innings_id, seq, batter_id, non_striker_id, bowler_id, runs_bat, extra_runs, extra_type, is_wicket, wicket_type, dismissed_player_id, fielder_id, created_at, details)
     SELECT id, innings_id, seq, batter_id, non_striker_id, bowler_id, runs_bat, extra_runs, extra_type, is_wicket, wicket_type, dismissed_player_id, fielder_id, created_at, details
     FROM jsonb_to_recordset($1::jsonb)
       AS x(id text, innings_id text, seq int, batter_id text, non_striker_id text, bowler_id text,
            runs_bat int, extra_runs int, extra_type text, is_wicket int, wicket_type text,
            dismissed_player_id text, fielder_id text, created_at bigint, details jsonb)
     WHERE ${only}
     ON CONFLICT (id) DO UPDATE SET
       seq = EXCLUDED.seq, batter_id = EXCLUDED.batter_id, non_striker_id = EXCLUDED.non_striker_id,
       bowler_id = EXCLUDED.bowler_id, runs_bat = EXCLUDED.runs_bat, extra_runs = EXCLUDED.extra_runs,
       extra_type = EXCLUDED.extra_type, is_wicket = EXCLUDED.is_wicket, wicket_type = EXCLUDED.wicket_type,
       dismissed_player_id = EXCLUDED.dismissed_player_id, fielder_id = EXCLUDED.fielder_id,
       details = EXCLUDED.details
     WHERE (ball_events.seq, ball_events.batter_id, ball_events.non_striker_id, ball_events.bowler_id,
            ball_events.runs_bat, ball_events.extra_runs, ball_events.extra_type, ball_events.is_wicket,
            ball_events.wicket_type, ball_events.dismissed_player_id, ball_events.fielder_id, ball_events.details)
       IS DISTINCT FROM
           (EXCLUDED.seq, EXCLUDED.batter_id, EXCLUDED.non_striker_id, EXCLUDED.bowler_id,
            EXCLUDED.runs_bat, EXCLUDED.extra_runs, EXCLUDED.extra_type, EXCLUDED.is_wicket,
            EXCLUDED.wicket_type, EXCLUDED.dismissed_player_id, EXCLUDED.fielder_id, EXCLUDED.details)
   )`;

/**
 * An ordinary ball in one trip to the database, which may be far away: the
 * phone's hold on the match is checked and made longer, and only then are the
 * match and its balls written. Nothing is written when the hold is gone.
 */
const SAVE_BALL = `
  WITH held AS (
    UPDATE scorer_leases SET lease_expires_at = $7, updated_at = $8
     WHERE match_id = $2 AND scorer_user_id = $4 AND device_id = $5 AND epoch = $6
    RETURNING 1
  ), saved AS (
    UPDATE matches SET
      team_a_id = $9, team_b_id = $10, overs = $11, venue = $12, tournament = $13,
      overlay_slug = $14, overlay_name = $15, status = $16, result_text = $17,
      toss_winner_id = $18, toss_decision = $19, completed_at = $20, updated_at = $8,
      overs_per_bowler = COALESCE($21::int, overs_per_bowler), power_play = COALESCE($22::int, power_play),
      details = COALESCE($23::jsonb, details)
     WHERE id = $2 AND EXISTS (SELECT 1 FROM held)
  ), ${saveBallsSql('EXISTS (SELECT 1 FROM held)')}
  SELECT EXISTS (SELECT 1 FROM held) AS held`;

/**
 * The app scores locally and sends a snapshot here after each ball.
 * Only the match's own scorers may send one, and once play has started only
 * the phone that holds the match (scoring: { deviceId, epoch } from the lease).
 */
api.post('/match', h(async (req, res) => {
  const startedAt = Date.now();
  const admin = adminKeyOk(req);
  const user = admin ? null : signedInUser(req);
  if (!admin && !user) return res.status(401).json(SIGN_IN);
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

  const deviceId = String(req.body?.scoring?.deviceId || '');
  const epoch = Number(req.body?.scoring?.epoch) || 0;
  const holder = `${user?.sub}|${deviceId}|${epoch}`;

  // On a slow network an older save can arrive after a newer one. It must not
  // put the old score back on the overlay or in the database. The phone says
  // when it made each snapshot; this check runs before any await, so two
  // saves can never both pass it.
  // Older apps do not send the details of the match; the saved ones are kept.
  const details = cleanDetails(match.details);
  match.details = details;

  const sentAt = Number(req.body?.scoring?.sentAt) || 0;
  if (sentAt) {
    const key = String(match.id);
    const last = snapshotOrder.get(key);
    // A save more than five minutes "older" means the phone's clock was
    // changed, not a late delivery, so it is taken as the new order.
    const late = last && last.holder === holder && sentAt <= last.sentAt && last.sentAt - sentAt < 5 * 60 * 1e6;
    if (late) {
      console.warn(`[match] ${match.id}: an older save arrived late and was skipped`);
      return res.status(200).json({ ok: true, stale: true });
    }
    if (snapshotOrder.size > 2000) snapshotOrder.clear();
    snapshotOrder.set(key, { holder, sentAt });
  }

  // Fire the overlay update immediately from the snapshot; the DB write below
  // is only for persistence and can finish a moment later.
  const quickView = snapshotView({ match, teams, players, innings, events, matchPlayers });
  // A newer snapshot (often a preview) may arrive while this one is being
  // written; then this older score must not go out to viewers any more.
  const stillNewest = () => !sentAt || snapshotOrder.get(String(match.id))?.sentAt === sentAt;
  let shown = false;
  const show = () => {
    if (quickView && !shown && stillNewest()) {
      const last = newestView(match.id);
      if (last?.comparison?.first && last.inningsNumber === quickView.inningsNumber) {
        quickView.comparison.first ??= last.comparison.first;
      }
      broadcast(match.id, quickView);
    }
    shown = true;
  };
  // The phone scoring right now (or the admin key) is shown before the
  // database is touched.
  if (admin || (user && currentScorer.is(match.id, holder))) show();

  // A preview only puts this ball on the overlay at once: the phone sends it
  // while its last save is still being written, so viewers never wait for the
  // database. The full save of the same score follows, so nothing is written
  // here. Only the phone that is scoring this match right now may send one.
  if (req.body?.scoring?.preview === true) {
    return res.status(202).json({ ok: true, preview: shown });
  }

  // All in one trip. Which deliveries are new is used to prepare a highlight once.
  const before = await one(
    `SELECT m.*,
            ARRAY(SELECT e.id FROM ball_events e JOIN innings i ON i.id = e.innings_id WHERE i.match_id = m.id) AS saved_balls,
            (SELECT COALESCE(jsonb_object_agg(id, target), '{}') FROM innings WHERE match_id = m.id) AS saved_innings,
            (SELECT COALESCE(jsonb_agg(jsonb_build_object('team_id', team_id, 'player_id', player_id, 'batting_order', batting_order)), '[]')
               FROM match_players WHERE match_id = m.id) AS saved_squad
       FROM matches m WHERE m.id = $1`,
    [match.id],
  );
  const priorEvents = new Set(before?.saved_balls);
  /** Innings id to its target, as saved. */
  const knownInnings = before?.saved_innings ?? {};
  const isNew = !before;
  const status = String(match.status ?? 'live');

  /** Puts the saved score back on the overlay when this phone was refused. */
  const refuse = async (code, body) => {
    currentScorer.clear(match.id);
    forgetView(match.id);
    if (shown && before) broadcast(match.id, await liveView(await matchRow(match.id)));
    return res.status(code).json(body);
  };

  if (before && user && !(await accessTo(match.id, user, before)).canScore) {
    return refuse(403, NOT_ALLOWED);
  }
  // Scoring had started, so it was deleted since; a late ball must not bring it back.
  if (!before && user && epoch) {
    return refuse(409, { error: 'This match was deleted.', code: 'MATCH_REMOVED' });
  }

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
    details: cleanDetails(e.details),
  }));
  const balls = [JSON.stringify(eventRows), match.id, eventRows.map((e) => e.id)];
  // Match squad used by scoring. It rarely changes, so most balls skip it.
  const squadRows = matchPlayers.map((p) => ({
    match_id: match.id,
    team_id: p.teamId,
    player_id: p.playerId,
    batting_order: Number(p.battingOrder ?? 0),
  }));
  const squadKey = (list) =>
    list.map((p) => `${p.team_id}|${p.player_id}|${Number(p.batting_order)}`).sort().join();
  const sameSquad = squadKey(squadRows) === squadKey(before?.saved_squad ?? []);
  const movedAway = () =>
    refuse(409, epoch
      ? { error: 'Scoring was moved to another phone or the admin panel.', code: 'SCORING_MOVED' }
      : { error: 'Open the match again to continue scoring.', code: 'LEASE_REQUIRED' });

  let savedAt = 0;
  const readAt = Date.now();
  const heldByPhone = before && user && !(before.status === 'setup' && status === 'setup');

  const sameTarget = (i) => i.id in knownInnings && (knownInnings[i.id] ?? null) === (i.target ?? null);
  const undoneInnings = innings.length
    ? Object.keys(knownInnings).filter((id) => !innings.some((i) => i.id === id))
    : [];

  /** Returns false when this phone does not hold the match any more. */
  const saveBall = async () => {
    const timestamp = now();
    const saved = await one(SAVE_BALL, [
      ...balls, user.sub, deviceId, epoch,
      isOver(status) ? 0 : timestamp + LEASE_MS, timestamp,
      match.teamAId, match.teamBId, Number(match.overs ?? 20),
      String(match.venue ?? ''),
      String(match.tournament ?? 'ActiScore League'),
      String(match.overlaySlug ?? ''),
      String(match.overlayName ?? ''),
      status,
      String(match.resultText ?? ''),
      match.tossWinnerId ?? null,
      String(match.tossDecision ?? 'bat'),
      match.completedAt == null ? null : Number(match.completedAt),
      limitOvers(match.oversPerBowler, 1, Number(match.overs ?? 20)),
      limitOvers(match.powerPlay, 0, Number(match.overs ?? 20)),
      details ? JSON.stringify(details) : null,
    ]);
    if (!saved.held) return false;
    currentScorer.set(match.id, holder, timestamp);
    show();
    return true;
  };

  /** A new match, a new innings or a changed squad. Returns false as above. */
  const saveEverything = async () => {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');

      // Holding this row also makes a take-over wait until this ball is saved.
      if (heldByPhone) {
        const timestamp = now();
        const held = await client.query(
          `UPDATE scorer_leases SET lease_expires_at = $5, updated_at = $6
            WHERE match_id = $1 AND scorer_user_id = $2 AND device_id = $3 AND epoch = $4`,
          [
            match.id, user.sub, deviceId, epoch,
            isOver(status) ? 0 : timestamp + LEASE_MS, timestamp,
          ],
        );
        if (!held.rowCount) {
          await client.query('ROLLBACK');
          return false;
        }
        currentScorer.set(match.id, holder, timestamp);
      }
      show();

      // The first push creates the match and its catalogue. Later pushes only
      // write the score delta, so a ball never re-inserts the whole match.
      // Teams that exist already are changed only by their own staff.
      const newTeams = new Set();
      if (isNew && teams.length) {
        const rows = teams.map((t) => ({
          id: t.id,
          name: t.name,
          short_name: t.shortName ?? t.name?.slice(0, 3) ?? '—',
          color: Number(t.color ?? 0x0b6b3a),
          created_at: now(),
        }));
        const added = await client.query(
          `INSERT INTO teams (id, name, short_name, color, created_at)
           SELECT id, name, short_name, color, created_at
           FROM jsonb_to_recordset($1::jsonb)
             AS x(id text, name text, short_name text, color bigint, created_at bigint)
           ON CONFLICT (id) DO NOTHING RETURNING id`,
          [JSON.stringify(rows)],
        );
        for (const row of added.rows) newTeams.add(row.id);
      }

      if (isNew && newTeams.size && players.length) {
        const rows = players.filter((p) => newTeams.has(p.teamId)).map((p) => ({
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
           ON CONFLICT (id) DO NOTHING`,
          [JSON.stringify(rows)],
        );
      }

      await client.query(
        `INSERT INTO matches
           (id, team_a_id, team_b_id, overs, venue, tournament, overlay_slug, overlay_name,
            status, result_text, toss_winner_id, toss_decision, created_at, completed_at, updated_at,
            created_by, overs_per_bowler, power_play, details)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19)
         ON CONFLICT (id) DO UPDATE SET
           overs_per_bowler = COALESCE(EXCLUDED.overs_per_bowler, matches.overs_per_bowler),
           power_play = COALESCE(EXCLUDED.power_play, matches.power_play),
           details = COALESCE(EXCLUDED.details, matches.details),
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
          status,
          String(match.resultText ?? ''),
          match.tossWinnerId ?? null,
          String(match.tossDecision ?? 'bat'),
          Number(match.createdAt ?? now()),
          match.completedAt == null ? null : Number(match.completedAt),
          now(),
          user?.sub ?? null,
          // Older app versions send neither; the saved values are then kept.
          limitOvers(match.oversPerBowler, 1, Number(match.overs ?? 20)),
          limitOvers(match.powerPlay, 0, Number(match.overs ?? 20)),
          details ? JSON.stringify(details) : null,
        ],
      );

      for (const i of innings) {
        if (sameTarget(i)) continue;
        // The target of an innings changes when the scorer revises it.
        await client.query(
          `INSERT INTO innings (id, match_id, number, batting_team_id, bowling_team_id, target)
           VALUES ($1,$2,$3,$4,$5,$6)
           ON CONFLICT (id) DO UPDATE SET target = EXCLUDED.target
            WHERE innings.match_id = EXCLUDED.match_id`,
          [i.id, match.id, Number(i.number ?? 1), i.battingTeamId, i.bowlingTeamId, i.target ?? null],
        );
      }

      // One round-trip upsert instead of one INSERT per delivery. Undo still works
      // because rows no longer in the snapshot are removed afterwards.
      await client.query(`WITH ${saveBallsSql()} SELECT 1`, balls);
      // The scorer went back to the first innings before a ball of the chase.
      if (undoneInnings.length) {
        await client.query(
          `DELETE FROM innings WHERE match_id = $1 AND id = ANY($2::text[]) AND number > 1
             AND NOT EXISTS (SELECT 1 FROM ball_events e WHERE e.innings_id = innings.id)`,
          [match.id, undoneInnings],
        );
      }

      if (!sameSquad) await client.query('DELETE FROM match_players WHERE match_id = $1', [match.id]);
      if (!sameSquad && squadRows.length) {
        await client.query(
          `INSERT INTO match_players (match_id, team_id, player_id, batting_order)
           SELECT match_id, team_id, player_id, batting_order
           FROM jsonb_to_recordset($1::jsonb)
             AS x(match_id text, team_id text, player_id text, batting_order int)
           ON CONFLICT (match_id, player_id) DO UPDATE SET
             team_id = EXCLUDED.team_id, batting_order = EXCLUDED.batting_order`,
          [JSON.stringify(squadRows)],
        );
      }

      await client.query('COMMIT');
      return true;
    } catch (err) {
      await client.query('ROLLBACK').catch(() => {});
      throw err;
    } finally {
      client.release();
    }
  };

  const ordinary = heldByPhone && sameSquad && !undoneInnings.length && innings.every(sameTarget);
  try {
    if (!(await inTurn(match.id, ordinary ? saveBall : saveEverything))) return await movedAway();
    savedAt = Date.now();
  } catch (err) {
    forgetView(match.id);
    throw err;
  }

  if (quickView && stillNewest()) broadcast(match.id, quickView);
  if (before?.fixture_id && before.status !== status) {
    await matchHooks.changed?.(match.id);
  }

  // Auto-highlight: only the newest boundary/wicket in the snapshot, and only
  // once. The replay engine dedupes by ball id.
  const fresh = events
    .filter((event) => !priorEvents.has(event.id))
    .sort((a, b) => Number(a.seq ?? 0) - Number(b.seq ?? 0));
  const latest = fresh.at(-1);
  if (latest) {
    const eventType = ballMoment({
      is_wicket: latest.isWicket,
      wicket_type: latest.wicketType,
      runs_bat: latest.runsBat,
      extra_type: latest.extraType,
      details: latest.details,
    });
    if (eventType) {
      replayEngine.noteDelivery(match.id, {
        eventType,
        ballId: latest.id,
        seq: latest.seq,
      });
    }
  }
  // The phone may send its next ball now; the saved view follows for viewers.
  res.json(quickView ?? { ok: true });
  // The phone sends its next ball only after this answer, so a slow save
  // makes the overlay fall behind. Say where the time went.
  const took = Date.now() - startedAt;
  if (took > 1200) {
    console.warn(
      `[match] ${match.id}: saving a ball took ${took} ms ` +
        `(checks ${readAt - startedAt} ms, database write ${savedAt ? savedAt - readAt : '?'} ms)`,
    );
  }
  try {
    // Another ball is on its way already: that one brings the newer view.
    if (newestView(match.id) !== quickView) return;
    const view = await liveView(await sideDb.one('SELECT * FROM matches WHERE id = $1', [match.id]), sideDb);
    if (newestView(match.id) === quickView) broadcast(match.id, view);
  } catch (err) {
    console.error('[live] could not read the saved score:', err.message);
  }
}));

/**
 * Older app versions saved every team here with a shared key, so anyone could
 * change any team. Teams are now saved one by one under /api/v1/teams.
 */
api.post('/catalog', (_req, res) => {
  res.status(410).json({ error: 'Please update the app to change teams.', code: 'APP_UPDATE_REQUIRED' });
});

/** Delete a match and everything under it: its creator, the organiser or an admin. */
api.delete('/match/:id', h(async (req, res) => {
  const matchId = req.params.id;
  if (!adminKeyOk(req)) {
    const user = signedInUser(req);
    if (!user) return res.status(401).json(SIGN_IN);
    if (!(await accessTo(matchId, user)).canManage) {
      return res.status(403).json({ error: 'Only the organiser can delete this match.', code: 'NOT_ALLOWED' });
    }
  }
  await matchHooks.removed?.(matchId);
  // All of it or nothing: a match must not stay behind without its balls.
  await sideDb.transaction(async (run) => {
    await run('DELETE FROM ball_events WHERE innings_id IN (SELECT id FROM innings WHERE match_id = $1)', [matchId]);
    await run('DELETE FROM match_players WHERE match_id = $1', [matchId]);
    await run('DELETE FROM innings WHERE match_id = $1', [matchId]);
    // These hold people's phone numbers.
    await run('DELETE FROM match_officials WHERE match_id = $1', [matchId]);
    // The medals of this match; career badges have no match and stay.
    await run('DELETE FROM match_awards WHERE match_id = $1', [matchId]);
    await run("DELETE FROM badge_awards WHERE match_id = $1 AND match_id <> ''", [matchId]);
    await run('DELETE FROM matches WHERE id = $1', [matchId]);
  });
  forgetView(matchId);
  liveCache = null;
  res.json({ ok: true });
}));

/* ---------------------------------------------------- manual match scoring */

/** Tells everyone about a change made in the admin panel; returns the new view. */
async function showManual(matchId, change) {
  currentScorer.clear(matchId);
  if (change.fixtureId && change.before !== change.status) await matchHooks.changed?.(matchId);
  if (change.status === 'completed') void awardMatch(matchId).catch(() => {});

  const view = await liveView(await matchRow(matchId));
  broadcast(matchId, view);
  const ball = change.ball;
  const eventType = ball ? ballMoment(ball) : '';
  if (eventType) replayEngine.noteDelivery(matchId, { eventType, ballId: ball.id, seq: ball.seq });
  return view;
}

api.post('/broadcast/:id/end-innings', requireMatchControl, manual(async (req, res) => {
  res.json(await showManual(req.params.id, await endInnings(req.params.id, req.body)));
}));

api.post('/broadcast/:id/score', requireMatchControl, manual(async (req, res) => {
  res.json(await showManual(req.params.id, await scoreBall(req.params.id, req.body)));
}));

api.post('/broadcast/:id/undo', requireMatchControl, manual(async (req, res) => {
  res.json(await showManual(req.params.id, await undoBall(req.params.id, req.body)));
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
  const [rows, custom, live] = await Promise.all([
    many(
      'SELECT id, text, kind, sort_order AS "sortOrder" FROM tickers WHERE active = 1 ORDER BY sort_order, created_at',
    ),
    matchId ? one('SELECT ticker_text FROM matches WHERE id = $1', [matchId]) : null,
    liveViews(),
  ]);

  // A per-match ticker line set from the app (PRO) comes first.
  const customItems = [];
  if (matchId) {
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
  const liveItems = [];
  for (const view of live.slice(0, 3)) {
    const a = view.teamA || {};
    const b = view.teamB || {};
    const batting = view.battingTeamId === a.id ? a : b;
    const bowling = view.battingTeamId === a.id ? b : a;
    const score = view.score || {};
    const short = (team) => String(team.shortName || team.name || '—').toUpperCase();
    let text =
      `${short(batting)} ${score.runs ?? 0}/${score.wickets ?? 0} ` +
      `(${score.overs ?? '0.0'}) vs ${short(bowling)}`;
    if (view.target) {
      const ballsLeft = Math.max(
        0,
        Number(view.overs || 0) * 6 - Number(score.legalBalls || 0),
      );
      const need = Math.max(0, Number(view.target) - Number(score.runs || 0));
      if (ballsLeft > 0) text += ` · need ${need} off ${ballsLeft}`;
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
api.put('/matches/:id/ticker', requireMatchControl, h(async (req, res) => {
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

/* Made-up people, teams and matches, to see every page of the app filled. */
const demoData = createDemoData({
  db: sideDb,
  publicBase: String(process.env.PUBLIC_BASE_URL || 'https://ticker.acticossportsandevents.com').replace(/\/+$/, ''),
  removePictures: (paths) => matchHooks.removePictures?.(paths),
});
let demoWork = null;

/** One at a time: two people may press the button together. */
const demoRoute = (work) => h(async (_req, res) => {
  if (demoWork) return res.status(409).json({ error: 'The demo data is being changed already. Please wait a moment.', code: 'BUSY' });
  demoWork = work();
  try {
    const matches = await demoWork;
    matches.forEach(forgetView);
    liveCache = null;
    res.json(await demoData.status());
  } finally {
    demoWork = null;
  }
});

api.get('/admin/demo-data', requireAdmin, h(async (_req, res) => res.json(await demoData.status())));

api.post('/admin/demo-data', requireAdmin, demoRoute(async () => {
  const { matches, finished } = await demoData.add();
  // The medals and the "matches scored" of the people, as after a real match.
  for (const id of finished) await awardMatch(id);
  await matchHooks.store?.refreshCommunityStats?.();
  return matches;
}));

api.delete('/admin/demo-data', requireAdmin, demoRoute(async () => (await demoData.remove()).matches));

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
  res.json(await listViews(await sideDb.many('SELECT * FROM matches ORDER BY created_at DESC')));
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
  forgetView(req.params.id);
  liveCache = null;
  res.json({ ok: true });
}));

api.get('/admin/orders', requireAdmin, h(async (_req, res) => {
  res.json(await many('SELECT * FROM orders ORDER BY created_at DESC'));
}));
