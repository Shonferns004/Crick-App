import { Router } from 'express';
import bcrypt from 'bcryptjs';
import { createClient } from '@supabase/supabase-js';
import { many, newId, now, one, pool, q } from './db.js';
import { requireAdmin, requireAuth, signUser, ADMIN_KEY } from './auth.js';
import { computeInnings } from './score.js';
import { buildOverlayStats } from './overlaystats.js';

export const api = Router();

/** Express 4 does not forward async rejections; wrap every handler. */
const h = (fn) => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);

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
function snapshotView({ match, teams = [], players = [], innings = [], events = [] }) {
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

  return {
    matchId: match.id,
    status: match.status,
    overs: match.overs,
    venue: match.venue,
    teamA: await teamById(match.team_a_id),
    teamB: await teamById(match.team_b_id),
    battingTeamId: current.batting_team_id,
    inningsNumber: current.number,
    target: current.target,
    score: { ...score, ...bar.score },
    batters: bar.batters,
    bowler: bar.bowler,
    thisOver: bar.thisOver,
    partnership: bar.partnership,
    sixes: bar.sixes,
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

function broadcast(matchId, payload) {
  const set = streams.get(matchId);
  if (!set) return;
  for (const res of set) res.write(`event: ball\ndata: ${JSON.stringify(payload)}\n\n`);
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
  const quickView = snapshotView({ match, teams, players, innings, events });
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
