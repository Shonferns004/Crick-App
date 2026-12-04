import { Router } from 'express';
import bcrypt from 'bcryptjs';
import { createClient } from '@supabase/supabase-js';
import { many, newId, now, one, pool, q } from './db.js';
import { requireAdmin, requireAuth, signUser, ADMIN_KEY } from './auth.js';
import { computeInnings } from './score.js';
import { buildOverlayStats } from './overlaystats.js';
import { packageApi } from './packages.js';
import {
  componentsOf,
  createTheme,
  duplicateTheme,
  exposeComponent,
  exposeTheme,
  publishTheme,
  themeBundle,
  themeRow,
} from './theme_service.js';

export const api = Router();

// Standalone HTML/CSS/JS graphics packages (independent from the theme overlays).
api.use(packageApi);

/** Express 4 does not forward async rejections; wrap every handler. */
const h = (fn) => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);

const syncKeyOk = (req) =>
  (req.headers['x-sync-key'] || req.query.key) === (process.env.SYNC_KEY || 'cricket');

/** Scorer (Flutter) or admin may change the theme of a match. */
const requireScorerOrAdmin = (req, res, next) => {
  const admin = req.headers['x-admin-key'] || req.query.adminKey;
  if (admin === ADMIN_KEY || syncKeyOk(req)) return next();
  return res.status(401).json({ error: 'invalid key' });
};

/* ------------------------------------------------------------------ helpers */

const teamById = (id) =>
  one('SELECT id, name, short_name AS "shortName", color FROM teams WHERE id = $1', [id]);

const inningsOf = (matchId) =>
  many('SELECT * FROM innings WHERE match_id = $1 ORDER BY number', [matchId]);

const eventsOf = (inningsId) =>
  many('SELECT * FROM ball_events WHERE innings_id = $1 ORDER BY seq', [inningsId]);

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
  const bar = buildOverlayStats(rows, (id) => names.get(id) ?? 'Player');
  const a = teams.find((t) => t.id === match.teamAId) ?? {};
  const b = teams.find((t) => t.id === match.teamBId) ?? {};
  const teamRows = [
    { id: a.id, name: a.name, short_name: a.shortName, color: a.color },
    { id: b.id, name: b.name, short_name: b.shortName, color: b.color },
  ];
  const extra = themeData(
    {
      ...match,
      team_a_id: match.teamAId,
      team_b_id: match.teamBId,
      toss_winner_id: match.tossWinnerId,
      toss_decision: match.tossDecision,
      result_text: match.resultText,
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
    teamA: { id: a.id, name: a.name, shortName: a.shortName, color: a.color },
    teamB: { id: b.id, name: b.name, shortName: b.shortName, color: b.color },
    battingTeamId: current.battingTeamId,
    inningsNumber: current.number,
    target: current.target ?? null,
    score: { ...score, ...bar.score },
    batters: bar.batters,
    bowler: bar.bowler,
    thisOver: bar.thisOver,
    partnership: bar.partnership,
    sixes: bar.sixes,
    ...extra,
  };
}

/** Extra aggregates the theme components need (scorecard, charts, squads). */
function themeData(match, events, current, teams, names, matchPlayers = [], allPlayers = []) {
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
    tournament: { name: 'T20 WORLD CUP', short: 'T20 WC' },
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
  const bar = buildOverlayStats(events, (id) => names.get(id) ?? 'Player');
  const [teamA, teamB, matchPlayers, allPlayers] = await Promise.all([
    teamById(match.team_a_id),
    teamById(match.team_b_id),
    many('SELECT * FROM match_players WHERE match_id = $1 ORDER BY batting_order', [match.id]),
    many('SELECT id, name, team_id FROM players WHERE team_id = ANY($1::text[])', [
      [match.team_a_id, match.team_b_id],
    ]),
  ]);
  const extra = themeData(match, events, current, [teamA, teamB], names, matchPlayers, allPlayers);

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
    teamA,
    teamB,
    battingTeamId: current.batting_team_id,
    inningsNumber: current.number,
    target: current.target,
    score: { ...score, ...bar.score },
    batters: bar.batters,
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

  return res.status(201).json({
    token: signUser(user),
    user: { id: user.id, name: user.name, email: user.email, role: user.role },
  });
}));

api.post('/auth/login', h(async (req, res) => {
  const { email, password } = req.body || {};
  const user = await one('SELECT * FROM users WHERE email = $1', [String(email || '').toLowerCase()]);
  if (!user || !bcrypt.compareSync(String(password || ''), user.password_hash)) {
    return res.status(401).json({ error: 'wrong email or password' });
  }
  return res.json({
    token: signUser(user),
    user: { id: user.id, name: user.name, email: user.email, role: user.role },
  });
}));

api.get('/me', requireAuth, h(async (req, res) => {
  const user = await one('SELECT id, name, email, role FROM users WHERE id = $1', [req.user.sub]);
  if (!user) return res.status(404).json({ error: 'user not found' });
  return res.json(user);
}));

/* ----------------------------------------------------------------------- state */

/** Full snapshot for the online-only Flutter repository. */
api.get('/state', h(async (_req, res) => {
  const [teams, players, matches, innings, events, matchPlayers] = await Promise.all([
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
      teamA: await teamById(m.team_a_id),
      teamB: await teamById(m.team_b_id),
    });
  }
  res.json(views);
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
  const { teamAId, teamBId, overs, venue } = req.body || {};
  if (!teamAId || !teamBId || teamAId === teamBId) {
    return res.status(400).json({ error: 'two different teams required' });
  }

  const match = {
    id: newId('m_'),
    team_a_id: teamAId,
    team_b_id: teamBId,
    overs: Number(overs ?? 20),
    venue: String(venue || ''),
    status: 'live',
    result_text: '',
    created_at: now(),
    updated_at: now(),
  };

  await q(
    `INSERT INTO matches (id, team_a_id, team_b_id, overs, venue, status, result_text, created_at, updated_at)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
    [
      match.id, match.team_a_id, match.team_b_id, match.overs, match.venue,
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
    'Cache-Control': 'no-cache',
    Connection: 'keep-alive',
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
 * Supabase Realtime → overlay. The app writes through this backend, so the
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
        short_name: t.shortName ?? t.name?.slice(0, 3) ?? '—',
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
         (id, team_a_id, team_b_id, overs, venue, status, result_text,
          toss_winner_id, toss_decision, created_at, completed_at, updated_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)
       ON CONFLICT (id) DO UPDATE SET
         team_a_id = EXCLUDED.team_a_id, team_b_id = EXCLUDED.team_b_id,
         overs = EXCLUDED.overs, venue = EXCLUDED.venue,
         status = EXCLUDED.status, result_text = EXCLUDED.result_text,
         toss_winner_id = EXCLUDED.toss_winner_id,
         toss_decision = EXCLUDED.toss_decision,
         completed_at = EXCLUDED.completed_at,
         updated_at = EXCLUDED.updated_at`,
      [
        match.id, match.teamAId, match.teamBId, Number(match.overs ?? 20),
        String(match.venue ?? ''), String(match.status ?? 'live'),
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

    // Match squad (Playing XI / Player Detail graphics).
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
  await q('DELETE FROM match_theme_assignments WHERE match_id = $1', [matchId]);
  await q('DELETE FROM matches WHERE id = $1', [matchId]);
  res.json({ ok: true });
}));

/* ---------------------------------------------------------------- themes */

const assignmentFor = (matchId) =>
  one(
    `SELECT a.match_id, a.theme_id, a.theme_version_id, a.created_at, a.updated_at,
            v.version, v.snapshot, t.name AS theme_name, t.status AS theme_status
     FROM match_theme_assignments a
     JOIN theme_versions v ON v.id = a.theme_version_id
     JOIN broadcast_themes t ON t.id = a.theme_id
     WHERE a.match_id = $1 AND a.active = TRUE`,
    [matchId],
  );

const THEME_TYPES = new Set([
  'scorebar', 'ticker', 'team_page', 'player_detail', 'team_detail', 'playing_xi',
  'scorecard', 'batting_stats', 'bowling_stats', 'partnership', 'fall_of_wickets',
  'match_summary', 'toss', 'match_result', 'wagon_wheel', 'manhattan', 'worm', 'custom',
]);

function validateComponent(component) {
  if (!component?.key || !String(component.key).trim()) throw Object.assign(new Error('component key required'), { status: 400 });
  if (!component?.name || !String(component.name).trim()) throw Object.assign(new Error('component name required'), { status: 400 });
  const type = String(component.type || 'custom');
  if (!THEME_TYPES.has(type)) throw Object.assign(new Error(`unknown component type ${type}`), { status: 400 });
  const config = component.config && typeof component.config === 'object' ? component.config : {};
  for (const key of ['x', 'y', 'w', 'h']) {
    if (config[key] != null && !Number.isFinite(Number(config[key]))) {
      throw Object.assign(new Error(`${key} must be a number`), { status: 400 });
    }
  }
  return { ...component, type, config };
}

api.get('/themes/available', h(async (_req, res) => {
  const rows = await many(
    "SELECT * FROM broadcast_themes WHERE status = 'published' ORDER BY name",
  );
  res.json(rows.map(exposeTheme));
}));

api.get('/matches/:id/theme', h(async (req, res) => {
  const row = await assignmentFor(req.params.id);
  if (!row) return res.json({ matchId: req.params.id, theme: null });
  res.json({
    matchId: row.match_id,
    themeId: row.theme_id,
    themeName: row.theme_name,
    versionId: row.theme_version_id,
    version: row.version,
    snapshot: row.snapshot,
  });
}));

api.put('/matches/:id/theme', requireScorerOrAdmin, h(async (req, res) => {
  const match = await matchRow(req.params.id);
  if (!match) return res.status(404).json({ error: 'match not found' });
  const theme = await themeRow(String(req.body?.themeId || ''));
  if (!theme) return res.status(404).json({ error: 'theme not found' });
  if (theme.status !== 'published' || !theme.published_version_id) {
    return res.status(400).json({ error: 'theme is not published' });
  }
  const versionId = String(req.body?.versionId || theme.published_version_id);
  const version = await one(
    'SELECT * FROM theme_versions WHERE id = $1 AND theme_id = $2',
    [versionId, theme.id],
  );
  if (!version) return res.status(404).json({ error: 'theme version not found' });

  await q('UPDATE match_theme_assignments SET active = FALSE, updated_at = $1 WHERE match_id = $2 AND active = TRUE', [now(), match.id]);
  const assignmentId = newId('mta_');
  await q(
    `INSERT INTO match_theme_assignments
       (id, match_id, theme_id, theme_version_id, active, created_at, updated_at)
     VALUES ($1,$2,$3,$4,TRUE,$5,$5)`,
    [assignmentId, match.id, theme.id, version.id, now()],
  );
  const payload = {
    matchId: match.id,
    themeId: theme.id,
    themeName: theme.name,
    versionId: version.id,
    version: version.version,
    snapshot: version.snapshot,
  };
  broadcast(match.id, payload, 'theme');
  res.json(payload);
}));

api.delete('/matches/:id/theme', requireScorerOrAdmin, h(async (req, res) => {
  await q('UPDATE match_theme_assignments SET active = FALSE, updated_at = $1 WHERE match_id = $2 AND active = TRUE', [now(), req.params.id]);
  broadcast(req.params.id, { matchId: req.params.id, theme: null }, 'theme');
  res.json({ ok: true });
}));

api.post('/matches/:id/theme/refresh', requireScorerOrAdmin, h(async (req, res) => {
  const assignment = await assignmentFor(req.params.id);
  if (!assignment) return res.status(404).json({ error: 'match has no theme' });
  const theme = await themeRow(assignment.theme_id);
  if (!theme?.published_version_id) return res.status(400).json({ error: 'theme has no published version' });
  if (theme.published_version_id === assignment.theme_version_id) {
    return res.json({ ok: true, versionId: assignment.theme_version_id, version: assignment.version });
  }
  const version = await one('SELECT * FROM theme_versions WHERE id = $1', [theme.published_version_id]);
  await q(
    'UPDATE match_theme_assignments SET theme_version_id = $1, updated_at = $2 WHERE match_id = $3 AND active = TRUE',
    [version.id, now(), req.params.id],
  );
  const payload = {
    matchId: req.params.id,
    themeId: theme.id,
    themeName: theme.name,
    versionId: version.id,
    version: version.version,
    snapshot: version.snapshot,
  };
  broadcast(req.params.id, payload, 'theme-refresh');
  res.json(payload);
}));

const GRAPHIC_EVENTS = {
  show: 'graphic-show',
  hide: 'graphic-hide',
  trigger: 'graphic-trigger',
  dismiss: 'graphic-dismiss',
};

api.post('/matches/:id/graphics/:key/:action', requireScorerOrAdmin, h(async (req, res) => {
  const { id, key, action } = req.params;
  if (!GRAPHIC_EVENTS[action]) return res.status(400).json({ error: 'unknown action' });
  const assignment = await assignmentFor(id);
  if (!assignment) return res.status(404).json({ error: 'match has no theme' });
  const components = assignment.snapshot?.components || [];
  const component = components.find((c) => c.key === key);
  if (!component) return res.status(404).json({ error: 'component not in theme' });
  const payload = {
    matchId: id,
    key,
    action,
    at: now(),
    duration: Number(component.config?.duration ?? 5000),
  };
  broadcast(id, payload, GRAPHIC_EVENTS[action]);
  res.json({ ok: true, event: GRAPHIC_EVENTS[action] });
}));

/* -------------------------------------------------------- broadcast control */

const broadcastState = (matchId) =>
  one('SELECT * FROM broadcast_state WHERE match_id = $1', [matchId]);

const broadcastView = (matchId, row) => ({
  matchId,
  themeId: row?.theme_id ?? null,
  programKey: row?.program_key ?? null,
  previewKey: row?.preview_key ?? null,
  sequence: Number(row?.sequence ?? 0),
  updatedAt: Number(row?.updated_at ?? 0),
});

const saveBroadcastState = async (matchId, themeId, patch) => {
  const current = await broadcastState(matchId);
  const next = {
    themeId: themeId ?? current?.theme_id ?? null,
    programKey: patch.programKey !== undefined ? patch.programKey : current?.program_key ?? null,
    previewKey: patch.previewKey !== undefined ? patch.previewKey : current?.preview_key ?? null,
    sequence: Number(current?.sequence ?? 0) + 1,
    updatedAt: now(),
  };
  await q(
    `INSERT INTO broadcast_state (match_id, theme_id, program_key, preview_key, sequence, updated_at)
     VALUES ($1,$2,$3,$4,$5,$6)
     ON CONFLICT (match_id) DO UPDATE SET
       theme_id = EXCLUDED.theme_id,
       program_key = EXCLUDED.program_key,
       preview_key = EXCLUDED.preview_key,
       sequence = EXCLUDED.sequence,
       updated_at = EXCLUDED.updated_at`,
    [matchId, next.themeId, next.programKey, next.previewKey, next.sequence, next.updatedAt],
  );
  return broadcastState(matchId);
};

const componentForBroadcast = async (matchId, key) => {
  const assignment = await assignmentFor(matchId);
  if (!assignment) return { assignment: null, component: null };
  const component = (assignment.snapshot?.components || []).find((c) => c.key === key) ?? null;
  return { assignment, component };
};

api.get('/broadcast/:id/state', h(async (req, res) => {
  res.json(broadcastView(req.params.id, await broadcastState(req.params.id)));
}));

api.post('/broadcast/:id/preview', requireScorerOrAdmin, h(async (req, res) => {
  const key = String(req.body?.key || '');
  const { assignment, component } = await componentForBroadcast(req.params.id, key);
  if (!assignment) return res.status(404).json({ error: 'match has no theme' });
  if (!component) return res.status(404).json({ error: 'component not in theme' });
  const state = await saveBroadcastState(req.params.id, assignment.theme_id, { previewKey: key });
  res.json(broadcastView(req.params.id, state));
}));

api.post('/broadcast/:id/take', requireScorerOrAdmin, h(async (req, res) => {
  const key = String(req.body?.key || '');
  const { assignment, component } = await componentForBroadcast(req.params.id, key);
  if (!assignment) return res.status(404).json({ error: 'match has no theme' });
  if (!component) return res.status(404).json({ error: 'component not in theme' });
  const state = await saveBroadcastState(req.params.id, assignment.theme_id, { programKey: key });
  const payload = {
    ...broadcastView(req.params.id, state),
    key,
    duration: Number(component.config?.duration ?? 0),
  };
  broadcast(req.params.id, payload, 'broadcast:take');
  res.json(payload);
}));

api.post('/broadcast/:id/take-out', requireScorerOrAdmin, h(async (req, res) => {
  const { assignment } = await componentForBroadcast(req.params.id, '');
  if (!assignment) return res.status(404).json({ error: 'match has no theme' });
  const state = await saveBroadcastState(req.params.id, assignment.theme_id, { programKey: null });
  const payload = { ...broadcastView(req.params.id, state), key: null };
  broadcast(req.params.id, payload, 'broadcast:take-out');
  res.json(payload);
}));

api.post('/broadcast/:id/clear', requireScorerOrAdmin, h(async (req, res) => {
  const assignment = await assignmentFor(req.params.id);
  const state = await saveBroadcastState(
    req.params.id,
    assignment?.theme_id ?? null,
    { programKey: null, previewKey: null },
  );
  const payload = broadcastView(req.params.id, state);
  broadcast(req.params.id, payload, 'broadcast:clear');
  res.json(payload);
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

  await q(
    `INSERT INTO ball_events
       (id, innings_id, seq, batter_id, non_striker_id, bowler_id, runs_bat, extra_runs, extra_type,
        is_wicket, wicket_type, dismissed_player_id, fielder_id, created_at)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,NULL,$13)`,
    [
      newId('e_'), innings.id, seq, strikerId, nonStrikerId ?? null, bowlerId,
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
    }
  }

  const view = await liveView(await matchRow(match.id));
  broadcast(match.id, view);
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

/* ---------------------------------------------------------- admin themes */

api.get('/admin/themes', requireAdmin, h(async (req, res) => {
  const status = req.query.status ? String(req.query.status) : null;
  const qtext = req.query.q ? `%${String(req.query.q).toLowerCase()}%` : null;
  const rows = await many(
    `SELECT t.*,
       (SELECT COUNT(*) FROM theme_components c WHERE c.theme_id = t.id) AS component_count,
       (SELECT COUNT(*) FROM match_theme_assignments a WHERE a.theme_id = t.id AND a.active = TRUE) AS assigned_matches
     FROM broadcast_themes t
     WHERE ($1::text IS NULL OR t.status = $1)
       AND ($2::text IS NULL OR lower(t.name) LIKE $2 OR lower(t.description) LIKE $2)
     ORDER BY t.updated_at DESC`,
    [status, qtext],
  );
  res.json(
    rows.map((row) => ({
      ...exposeTheme(row),
      componentCount: Number(row.component_count ?? 0),
      assignedMatches: Number(row.assigned_matches ?? 0),
    })),
  );
}));

api.post('/admin/themes', requireAdmin, h(async (req, res) => {
  const name = String(req.body?.name || '').trim();
  if (!name) return res.status(400).json({ error: 'name required' });
  const theme = await createTheme(
    {
      name,
      description: String(req.body?.description || ''),
      category: String(req.body?.category || 'custom'),
      tokens: req.body?.tokens && typeof req.body.tokens === 'object' ? req.body.tokens : {},
      background: String(req.body?.background || 'transparent'),
      components: Array.isArray(req.body?.components) && req.body.components.length
        ? req.body.components.map(validateComponent)
        : undefined,
    },
    req.headers['x-admin-key'] || null,
  );
  res.status(201).json(await themeBundle(theme.id));
}));

api.get('/admin/themes/:id', requireAdmin, h(async (req, res) => {
  const bundle = await themeBundle(req.params.id);
  if (!bundle) return res.status(404).json({ error: 'theme not found' });
  res.json(bundle);
}));

api.patch('/admin/themes/:id', requireAdmin, h(async (req, res) => {
  const theme = await themeRow(req.params.id);
  if (!theme) return res.status(404).json({ error: 'theme not found' });
  const body = req.body || {};
  const canvasWidth = body.canvas?.width ?? body.canvasWidth ?? theme.canvas_width;
  const canvasHeight = body.canvas?.height ?? body.canvasHeight ?? theme.canvas_height;
  const width = Number(canvasWidth);
  const height = Number(canvasHeight);
  if (!Number.isFinite(width) || width < 320 || width > 4096) return res.status(400).json({ error: 'invalid canvas width' });
  if (!Number.isFinite(height) || height < 240 || height > 4096) return res.status(400).json({ error: 'invalid canvas height' });
  await q(
    `UPDATE broadcast_themes SET
       name = $1, description = $2, category = $3, thumbnail_url = $4,
       canvas_width = $5, canvas_height = $6, background = $7,
       global_tokens = $8, config = $9, updated_at = $10
     WHERE id = $11`,
    [
      String(body.name ?? theme.name).trim() || theme.name,
      String(body.description ?? theme.description),
      String(body.category ?? theme.category),
      String(body.thumbnailUrl ?? theme.thumbnail_url),
      width,
      height,
      String(body.background ?? theme.background),
      JSON.stringify(body.tokens ?? theme.global_tokens),
      JSON.stringify(body.config ?? theme.config),
      now(),
      theme.id,
    ],
  );
  res.json(await themeBundle(theme.id));
}));

api.delete('/admin/themes/:id', requireAdmin, h(async (req, res) => {
  const theme = await themeRow(req.params.id);
  if (!theme) return res.status(404).json({ error: 'theme not found' });
  if (theme.status !== 'draft') return res.status(400).json({ error: 'only drafts can be deleted' });
  await q('DELETE FROM broadcast_themes WHERE id = $1', [theme.id]);
  res.json({ ok: true });
}));

api.post('/admin/themes/:id/duplicate', requireAdmin, h(async (req, res) => {
  const created = await duplicateTheme(req.params.id, req.headers['x-admin-key'] || null);
  res.status(201).json(await themeBundle(created.id));
}));

api.post('/admin/themes/:id/publish', requireAdmin, h(async (req, res) => {
  const version = await publishTheme(req.params.id, req.headers['x-admin-key'] || null);
  res.json({ ok: true, ...version });
}));

api.post('/admin/themes/:id/archive', requireAdmin, h(async (req, res) => {
  const theme = await themeRow(req.params.id);
  if (!theme) return res.status(404).json({ error: 'theme not found' });
  await q("UPDATE broadcast_themes SET status='archived', updated_at=$1 WHERE id=$2", [now(), theme.id]);
  res.json({ ok: true });
}));

api.get('/admin/themes/:id/versions', requireAdmin, h(async (req, res) => {
  const rows = await many(
    'SELECT id, theme_id, version, status, created_by, created_at, snapshot FROM theme_versions WHERE theme_id = $1 ORDER BY version DESC',
    [req.params.id],
  );
  res.json(rows);
}));

api.post('/admin/themes/:id/versions/:versionId/restore', requireAdmin, h(async (req, res) => {
  const version = await one(
    'SELECT * FROM theme_versions WHERE id = $1 AND theme_id = $2',
    [req.params.versionId, req.params.id],
  );
  if (!version) return res.status(404).json({ error: 'version not found' });
  const snapshot = version.snapshot || {};
  const theme = await themeRow(req.params.id);
  if (!theme) return res.status(404).json({ error: 'theme not found' });
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query(
      `UPDATE broadcast_themes SET
         name=$1, description=$2, category=$3, thumbnail_url=$4,
         canvas_width=$5, canvas_height=$6, background=$7,
         global_tokens=$8, config=$9, status='draft', updated_at=$10
       WHERE id=$11`,
      [
        snapshot.theme?.name ?? theme.name,
        snapshot.theme?.description ?? theme.description,
        snapshot.theme?.category ?? theme.category,
        snapshot.theme?.thumbnailUrl ?? theme.thumbnail_url,
        snapshot.theme?.canvas?.width ?? theme.canvas_width,
        snapshot.theme?.canvas?.height ?? theme.canvas_height,
        snapshot.theme?.canvas?.background ?? theme.background,
        JSON.stringify(snapshot.tokens ?? snapshot.theme?.tokens ?? {}),
        JSON.stringify(snapshot.theme?.config ?? {}),
        now(),
        theme.id,
      ],
    );
    await client.query('DELETE FROM theme_components WHERE theme_id = $1', [theme.id]);
    let order = 0;
    for (const component of snapshot.components || []) {
      await client.query(
        `INSERT INTO theme_components (id, theme_id, component_key, name, type, config, sort_order, created_at, updated_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$8)`,
        [
          newId('tc_'),
          theme.id,
          component.key,
          component.name || component.key,
          component.type || 'custom',
          JSON.stringify(component.config || {}),
          order++,
          now(),
        ],
      );
    }
    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
  res.json(await themeBundle(theme.id));
}));

api.put('/admin/themes/:id/components', requireAdmin, h(async (req, res) => {
  const theme = await themeRow(req.params.id);
  if (!theme) return res.status(404).json({ error: 'theme not found' });
  const components = Array.isArray(req.body?.components) ? req.body.components.map(validateComponent) : [];
  const keys = new Set();
  for (const component of components) {
    if (keys.has(component.key)) return res.status(400).json({ error: `duplicate component key ${component.key}` });
    keys.add(component.key);
  }
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query('DELETE FROM theme_components WHERE theme_id = $1', [theme.id]);
    let order = 0;
    for (const component of components) {
      await client.query(
        `INSERT INTO theme_components (id, theme_id, component_key, name, type, config, sort_order, created_at, updated_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$8)`,
        [
          newId('tc_'),
          theme.id,
          component.key,
          component.name,
          component.type,
          JSON.stringify(component.config || {}),
          Number(component.sortOrder ?? order),
          now(),
        ],
      );
      order++;
    }
    await client.query('UPDATE broadcast_themes SET updated_at=$1 WHERE id=$2', [now(), theme.id]);
    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
  res.json(await themeBundle(theme.id));
}));

api.post('/admin/themes/:id/components', requireAdmin, h(async (req, res) => {
  const theme = await themeRow(req.params.id);
  if (!theme) return res.status(404).json({ error: 'theme not found' });
  const component = validateComponent(req.body || {});
  const max = await one('SELECT COALESCE(MAX(sort_order), -1) + 1 AS n FROM theme_components WHERE theme_id = $1', [theme.id]);
  await q(
    `INSERT INTO theme_components (id, theme_id, component_key, name, type, config, sort_order, created_at, updated_at)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$8)`,
    [newId('tc_'), theme.id, component.key, component.name, component.type, JSON.stringify(component.config), Number(max.n), now()],
  );
  res.status(201).json(await themeBundle(theme.id));
}));

api.patch('/admin/themes/:id/components/:componentId', requireAdmin, h(async (req, res) => {
  const existing = await one('SELECT * FROM theme_components WHERE id = $1 AND theme_id = $2', [req.params.componentId, req.params.id]);
  if (!existing) return res.status(404).json({ error: 'component not found' });
  const body = req.body || {};
  const config = body.config && typeof body.config === 'object' ? body.config : existing.config;
  await q(
    `UPDATE theme_components SET name=$1, type=$2, config=$3, sort_order=$4, updated_at=$5 WHERE id=$6`,
    [
      String(body.name ?? existing.name),
      String(body.type ?? existing.type),
      JSON.stringify(config),
      Number(body.sortOrder ?? existing.sort_order),
      now(),
      existing.id,
    ],
  );
  res.json(await themeBundle(req.params.id));
}));

api.delete('/admin/themes/:id/components/:componentId', requireAdmin, h(async (req, res) => {
  await q('DELETE FROM theme_components WHERE id = $1 AND theme_id = $2', [req.params.componentId, req.params.id]);
  await q('UPDATE broadcast_themes SET updated_at=$1 WHERE id=$2', [now(), req.params.id]);
  res.json(await themeBundle(req.params.id));
}));

api.put('/admin/themes/:id/components/order', requireAdmin, h(async (req, res) => {
  const order = Array.isArray(req.body?.order) ? req.body.order : [];
  for (let i = 0; i < order.length; i++) {
    await q('UPDATE theme_components SET sort_order=$1, updated_at=$2 WHERE id=$3 AND theme_id=$4', [i, now(), order[i], req.params.id]);
  }
  res.json(await themeBundle(req.params.id));
}));

api.get('/admin/themes/:id/assets', requireAdmin, h(async (req, res) => {
  res.json(await many('SELECT id, theme_id, name, mime, size, data_url, created_at FROM theme_assets WHERE theme_id = $1 ORDER BY created_at DESC', [req.params.id]));
}));

api.post('/admin/themes/:id/assets', requireAdmin, h(async (req, res) => {
  const theme = await themeRow(req.params.id);
  if (!theme) return res.status(404).json({ error: 'theme not found' });
  const dataUrl = String(req.body?.dataUrl || '');
  if (!dataUrl.startsWith('data:')) return res.status(400).json({ error: 'dataUrl required' });
  if (dataUrl.length > 3_000_000) return res.status(413).json({ error: 'asset too large (max ~2 MB)' });
  const asset = {
    id: newId('ta_'),
    name: String(req.body?.name || 'asset'),
    mime: String(req.body?.mime || 'image/png'),
    size: dataUrl.length,
  };
  await q(
    `INSERT INTO theme_assets (id, theme_id, name, mime, size, data_url, created_at)
     VALUES ($1,$2,$3,$4,$5,$6,$7)`,
    [asset.id, theme.id, asset.name, asset.mime, asset.size, dataUrl, now()],
  );
  res.status(201).json({ ...asset, dataUrl });
}));

api.delete('/admin/themes/:id/assets/:assetId', requireAdmin, h(async (req, res) => {
  await q('DELETE FROM theme_assets WHERE id = $1 AND theme_id = $2', [req.params.assetId, req.params.id]);
  res.json({ ok: true });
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

api.get('/tickers', h(async (_req, res) => {
  const rows = await many(
    'SELECT id, text, kind, sort_order AS "sortOrder" FROM tickers WHERE active = 1 ORDER BY sort_order, created_at',
  );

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
    const short = (team) => String(team.shortName || team.name || '—').toUpperCase();
    let text =
      `${short(batting)} ${score.runs ?? 0}/${score.wickets ?? 0} ` +
      `(${score.overs ?? '0.0'}) vs ${short(bowling)}`;
    if (view.target) {
      const ballsLeft = Math.max(
        0,
        Number(match.overs || 0) * 6 - Number(score.legalBalls || 0),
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

  res.json([...liveItems, ...rows]);
}));

/* ---------------------------------------------------------------- graphics */

function safeJson(text) {
  try {
    return JSON.parse(text || '{}');
  } catch {
    return {};
  }
}

api.get('/graphics', h(async (req, res) => {
  const rows = req.query.all === '1'
    ? await many('SELECT * FROM graphics ORDER BY created_at DESC')
    : await many('SELECT * FROM graphics WHERE active = 1 ORDER BY created_at DESC');
  res.json(rows.map((g) => ({ ...g, config: safeJson(g.config) })));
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

/* Admin: graphics */

api.get('/admin/graphics', requireAdmin, h(async (_req, res) => {
  const rows = await many('SELECT * FROM graphics ORDER BY created_at DESC');
  res.json(rows.map((g) => ({ ...g, config: safeJson(g.config) })));
}));

api.post('/admin/graphics', requireAdmin, h(async (req, res) => {
  const { name, type, config = {}, active = true } = req.body || {};
  if (!name || !type) return res.status(400).json({ error: 'name and type required' });
  const graphic = {
    id: newId('gr_'),
    name: String(name),
    type: String(type),
    config: JSON.stringify(config ?? {}),
    active: active ? 1 : 0,
    created_at: now(),
  };
  await q(
    'INSERT INTO graphics (id, name, type, config, active, created_at) VALUES ($1,$2,$3,$4,$5,$6)',
    [graphic.id, graphic.name, graphic.type, graphic.config, graphic.active, graphic.created_at],
  );
  const row = await one('SELECT * FROM graphics WHERE id = $1', [graphic.id]);
  res.status(201).json({ ...row, config: safeJson(row.config) });
}));

api.patch('/admin/graphics/:id', requireAdmin, h(async (req, res) => {
  const existing = await one('SELECT * FROM graphics WHERE id = $1', [req.params.id]);
  if (!existing) return res.status(404).json({ error: 'graphic not found' });

  const body = req.body || {};
  const next = {
    name: body.name !== undefined ? String(body.name) : existing.name,
    type: body.type !== undefined ? String(body.type) : existing.type,
    config: body.config !== undefined ? JSON.stringify(body.config) : existing.config,
    active: body.active !== undefined ? (body.active ? 1 : 0) : existing.active,
  };

  const row = await one(
    'UPDATE graphics SET name = $1, type = $2, config = $3, active = $4 WHERE id = $5 RETURNING *',
    [next.name, next.type, next.config, next.active, req.params.id],
  );
  res.json({ ...row, config: safeJson(row.config) });
}));

api.delete('/admin/graphics/:id', requireAdmin, h(async (req, res) => {
  const deleted = await one('DELETE FROM graphics WHERE id = $1 RETURNING id', [req.params.id]);
  if (!deleted) return res.status(404).json({ error: 'graphic not found' });
  res.json({ deleted: true });
}));
