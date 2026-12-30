#!/usr/bin/env node
/**
 * Load test: 100, 500 and 1,000 people using the app at once, while matches
 * are scored ball by ball and teams register.
 *
 * On this computer, with an EMPTY throwaway PostgreSQL (create the Supabase
 * roles "anon" and "authenticated" in it first):
 *   LOADTEST_DATABASE_URL=postgres://... PGSSL=0 npm run loadtest
 *
 * Against a staging server that is already running:
 *   LOADTEST_BASE=https://staging.example.com LOADTEST_DATABASE_URL=<staging database> \
 *   JWT_SECRET=<staging secret> npm run loadtest
 *
 * Options: --users 100,500,1000  --seconds 12  --think 3  --db-delay 0
 *   --think     average seconds between two taps of one person
 *   --db-delay  extra milliseconds to and from the database (own server only),
 *               like a database in another city
 *
 * It writes test rows (ids start with "lt_") and removes them at the end. It
 * refuses the database of backend/.env and the live server.
 */
import { randomUUID } from 'node:crypto';
import { spawn } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { connect, createServer } from 'node:net';
import { monitorEventLoopDelay } from 'node:perf_hooks';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import jwt from 'jsonwebtoken';
import pg from 'pg';
import { startFakeStorage } from '../test/v1/helpers/fakeStorage.js';

const LIVE_HOST = 'ticker.acticossportsandevents.com';
const root = fileURLToPath(new URL('..', import.meta.url));
const { values: options } = parseArgs({
  options: {
    users: { type: 'string', default: '100,500,1000' },
    seconds: { type: 'string', default: '12' },
    think: { type: 'string', default: '3' },
    'db-delay': { type: 'string', default: '0' },
  },
});
const steps = options.users.split(',').map(Number);
const seconds = Number(options.seconds);
const thinkMs = Number(options.think) * 1000;
const dbDelay = Number(options['db-delay']);
const databaseUrl = process.env.LOADTEST_DATABASE_URL || '';
const ownServer = !process.env.LOADTEST_BASE;

function stop(message) {
  console.error(message);
  process.exit(1);
}

/** The database a connection string points to, without its password. */
const target = (url) => {
  const u = new URL(url);
  return `${u.username}@${u.hostname}:${u.port || 5432}${u.pathname}`;
};

if (!databaseUrl) stop('Set LOADTEST_DATABASE_URL to a throwaway or staging database.');
const envFile = `${root}.env`;
const usual = existsSync(envFile) ? /^DATABASE_URL\s*=\s*["']?([^"'\r\n]+)/m.exec(readFileSync(envFile, 'utf8'))?.[1] : null;
if (usual && target(usual) === target(databaseUrl)) stop('This is the database of backend/.env. Use another one.');
if (String(process.env.LOADTEST_BASE).includes(LIVE_HOST)) stop('This is the live server. Use a staging server.');
if (!ownServer && !process.env.JWT_SECRET) stop('Set JWT_SECRET to the secret of the staging server.');

const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const pick = (list) => list[Math.floor(Math.random() * list.length)];
const db = new pg.Pool({
  connectionString: databaseUrl,
  ssl: process.env.PGSSL === '0' ? false : { rejectUnauthorized: false },
  max: 2,
  application_name: 'loadtest',
});

/* ------------------------------------------------------------- test data */

const USERS = Math.max(...steps);
const CUPS = 100;
const LIVE = 40;
/** Forty matches with a ball every ten seconds: four balls a second. */
const BALL_MS = 10_000;
const MATCHES = 1000;
const TEAMS = 300;
const at = Date.now();
const day = 86_400_000;

/** Removes every row that is, or belongs to, a row of this test. */
async function removeData() {
  const { rows } = await db.query(
    `SELECT c.table_name AS name, array_agg(quote_ident(c.column_name)) AS columns
     FROM information_schema.columns c JOIN information_schema.tables t USING (table_schema, table_name)
     WHERE c.table_schema = 'public' AND t.table_type = 'BASE TABLE' AND c.data_type = 'text' AND c.column_name ~ '(^id|_id|_by)$'
     GROUP BY c.table_name`,
  );
  for (const { name, columns } of rows) {
    await db.query(`DELETE FROM "${name}" WHERE ${columns.map((column) => `${column} LIKE 'lt\\_%'`).join(' OR ')}`);
  }
}

async function addData() {
  await db.query(
    `INSERT INTO users (id, name, email, password_hash, created_at)
     SELECT 'lt_u' || i, 'User ' || i, 'lt_u' || i || '@example.invalid', 'x', $1::bigint FROM generate_series(1, $2::int) i`,
    [at, USERS],
  );
  await db.query(
    `INSERT INTO teams (id, name, short_name, color, created_at, owner_user_id)
     SELECT 'lt_t' || i, 'Team ' || i, 'T' || i, 1, 1, 'lt_u' || (1 + i % $2::int) FROM generate_series(1, $1::int) i`,
    [TEAMS, USERS],
  );
  await db.query(
    `INSERT INTO players (id, name, team_id, role, created_at)
     SELECT 'lt_p' || t || '_' || p, 'Player ' || p, 'lt_t' || t, 'batter', 1
     FROM generate_series(1, $1::int) t, generate_series(1, 11) p`,
    [TEAMS],
  );
  // Every cup belongs to one of twenty organisers.
  await db.query(
    `INSERT INTO tournaments (id, name, city, created_by, owner_user_id, state, registration_state, start_date, end_date, created_at, category)
     SELECT 'lt_c' || i, 'Premier Cup ' || i, 'Pune', 'lt_u' || (1 + i % 20), 'lt_u' || (1 + i % 20), 'published', 'open',
            $1::bigint + ${day}, $1::bigint + ${9 * day}, $1::bigint, 'OPEN'
     FROM generate_series(1, ${CUPS}) i`,
    [at],
  );
  await db.query(
    `INSERT INTO matches (id, team_a_id, team_b_id, overs, status, created_by, created_at, updated_at, tournament, tournament_id)
     SELECT 'lt_m' || i, 'lt_t' || (1 + i % ${TEAMS}), 'lt_t' || (1 + (i + 7) % ${TEAMS}), 50,
            CASE WHEN i <= ${LIVE} THEN 'live' ELSE 'completed' END, 'lt_u' || i % 20 + 1, $1::bigint, $1::bigint,
            'Premier Cup ' || (1 + i % ${CUPS}), 'lt_c' || (1 + i % ${CUPS})
     FROM generate_series(1, ${MATCHES}) i`,
    [at],
  );
  await db.query(
    `INSERT INTO innings (id, match_id, number, batting_team_id, bowling_team_id)
     SELECT 'lt_i' || i, 'lt_m' || i, 1, 'lt_t' || (1 + i % ${TEAMS}), 'lt_t' || (1 + (i + 7) % ${TEAMS})
     FROM generate_series(1, ${MATCHES}) i`,
  );
  await db.query(
    `INSERT INTO tournament_follows SELECT DISTINCT 'lt_c' || (1 + (u * 7 + j * 13) % ${CUPS}), 'lt_u' || u, 1
     FROM generate_series(1, $1::int) u, generate_series(1, 5) j`,
    [USERS],
  );
  // One open chat for each person from the 21st on, with forty messages in it.
  await db.query(
    `INSERT INTO conversations (id, tournament_id, tournament_name, requester_id, organiser_id, status, message_seq,
                                last_message, last_sender_id, last_message_at, requested_at, created_at)
     SELECT 'lt_v' || u, 'lt_c' || (1 + u % ${CUPS}), 'Premier Cup', 'lt_u' || u, 'lt_u' || (1 + (1 + u % ${CUPS}) % 20),
            'accepted', 40, 'Hello', 'lt_u' || u, $1::bigint, $1::bigint, $1::bigint
     FROM generate_series(21, $2::int) u`,
    [at, USERS],
  );
  await db.query(
    `INSERT INTO messages (id, conversation_id, seq, sender_id, body, client_id, created_at)
     SELECT 'lt_x' || u || '_' || s, 'lt_v' || u, s, 'lt_u' || u, 'Message ' || s, 'lt_x' || u || '_' || s, $1::bigint
     FROM generate_series(21, $2::int) u, generate_series(1, 40) s`,
    [at, USERS],
  );
  await db.query(
    `INSERT INTO tournament_media (id, tournament_id, status, path, thumb_path, mime, width, height, added_by, client_id, created_at, updated_at)
     SELECT 'lt_g' || c || '_' || p, 'lt_c' || c, 'ready', 'lt/' || c || '/' || p, 'lt/' || c || '/' || p || '_t', 'image/jpeg', 1600, 900,
            'lt_u' || (1 + c % 20), 'lt_g' || c || '_' || p, $1::bigint - p, $1::bigint
     FROM generate_series(1, ${CUPS}) c, generate_series(1, 30) p`,
    [at],
  );
  await db.query(
    `INSERT INTO match_videos (id, match_id, youtube_id, started_at, created_at)
     SELECT 'lt_y' || i, 'lt_m' || i, 'aaaaaaaaaaa', $1::bigint, $1::bigint FROM generate_series(1, 300) i`,
    [at],
  );
  await db.query(
    `INSERT INTO highlights (id, match_id, video_id, event, tournament_id, start_seconds, end_seconds, created_at)
     SELECT 'lt_h' || i || '_' || h, 'lt_m' || i, 'lt_y' || i, 'six', 'lt_c' || (1 + i % ${CUPS}), h * 60, h * 60 + 20, $1::bigint - i * 1000 - h
     FROM generate_series(1, 300) i, generate_series(1, 5) h`,
    [at],
  );
  await db.query('ANALYZE');
}

/* ---------------------------------------------------------------- server */

/** Passes everything on to the database, a little later. */
function startDelay(url, delay) {
  const u = new URL(url);
  const real = [Number(u.port || 5432), u.hostname];
  const pass = (from, to) => {
    from.on('data', (data) => setTimeout(() => to.writable && to.write(data), delay));
    from.on('close', () => setTimeout(() => to.destroy(), delay));
    from.on('error', () => to.destroy());
  };
  const server = createServer((socket) => {
    const upstream = connect(...real);
    socket.setNoDelay(true);
    upstream.setNoDelay(true);
    pass(socket, upstream);
    pass(upstream, socket);
  });
  return new Promise((resolve) => {
    server.listen(0, '127.0.0.1', () => {
      u.hostname = '127.0.0.1';
      u.port = String(server.address().port);
      resolve({ url: u.href, close: () => server.close() });
    });
  });
}

let base = String(process.env.LOADTEST_BASE || '').replace(/\/+$/, '');
let secret = process.env.JWT_SECRET || '';
let child = null;
let storage = null;
let delayed = null;
const serverLog = [];

async function startServer() {
  secret = 'loadtest-secret-0123456789abcdef0123456789';
  storage = await startFakeStorage({ delayMs: 60 });
  delayed = dbDelay ? await startDelay(databaseUrl, dbDelay) : null;
  const port = 45_000 + Math.floor(Math.random() * 5000);
  base = `http://127.0.0.1:${port}`;
  // Set here so that nothing of backend/.env reaches a real service.
  child = spawn(process.execPath, ['--no-warnings', 'src/index.js'], {
    cwd: root,
    env: {
      ...process.env,
      ...storage.env,
      DATABASE_URL: delayed?.url ?? databaseUrl,
      PGSSL: process.env.PGSSL ?? '0',
      PORT: String(port),
      JWT_SECRET: secret,
      APP_ENV: 'loadtest',
      NODE_ENV: 'production',
      STRICT_CONFIG: '0',
      WHATSAPP_ENABLED: '0',
      WHATSAPP_AUTO_START: '0',
      STREAMING: '0',
      TEST_LOGIN_CODE: '',
    },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  for (const stream of [child.stdout, child.stderr]) stream.on('data', (data) => serverLog.push(String(data)));
  child.on('exit', (code) => code && stop(`The server stopped:\n${serverLog.slice(-20).join('')}`));
  process.on('exit', () => child.kill());
  // The first time all tables have to be made.
  for (let i = 0; i < 360 && !serverLog.join('').includes('server ready'); i += 1) await wait(500);
  if (!serverLog.join('').includes('server ready')) stop(`The server did not start:\n${serverLog.slice(-20).join('')}`);
}

/* -------------------------------------------------------------- requests */

let step = null;
const tokens = new Map();
function token(n) {
  if (!tokens.has(n)) {
    tokens.set(n, jwt.sign({ sub: `lt_u${n}`, typ: 'access', sid: 'loadtest', role: 'player', name: `User ${n}` }, secret, { expiresIn: '1h' }));
  }
  return tokens.get(n);
}

/** One request, noted under [name] when it is started inside a measured step. */
async function call(name, method, path, { user, body } = {}) {
  const notes = step;
  const started = performance.now();
  let status = 0;
  let json = null;
  let problem = '';
  try {
    const isJson = body !== undefined && !Buffer.isBuffer(body);
    const response = await fetch(`${base}/api${path}`, {
      method,
      signal: AbortSignal.timeout(30_000),
      headers: {
        ...(isJson ? { 'content-type': 'application/json' } : body ? { 'content-type': 'image/jpeg' } : {}),
        // To the own server every person comes from their own address.
        ...(user ? { authorization: `Bearer ${token(user)}`, ...(ownServer ? { 'x-forwarded-for': `10.0.${user >> 8}.${user & 255}` } : {}) } : {}),
      },
      body: isJson ? JSON.stringify(body) : body,
    });
    status = response.status;
    const text = await response.text();
    if ((response.headers.get('content-type') || '').includes('json')) json = JSON.parse(text);
    if (status >= 400) problem = `${status} ${json?.error?.code ?? ''}`.trim();
  } catch (error) {
    problem = error.name === 'TimeoutError' ? 'no answer in 30 s' : `network ${error.cause?.code ?? error.message}`;
  }
  if (notes?.open) {
    const list = notes.times.get(name) ?? [];
    list.push(performance.now() - started);
    notes.times.set(name, list);
    if (problem) notes.problems.set(`${name}: ${problem}`, (notes.problems.get(`${name}: ${problem}`) ?? 0) + 1);
  }
  if (problem && !notes) console.log(`  ${name}: ${problem} ${json?.error?.message ?? ''}`);
  return problem ? null : (json ?? {});
}

/* ---------------------------------------------------------------- people */

const PHOTO = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(150_000, 7)]);
const THUMB = PHOTO.subarray(0, 15_000);
const n = (max) => 1 + Math.floor(Math.random() * max);

async function addPhoto() {
  const cup = n(CUPS);
  const user = 1 + (cup % 20);
  const path = `/v1/tournaments/lt_c${cup}/media`;
  const links = await call('photo: link', 'POST', `${path}/uploads`, {
    user,
    body: { files: [{ clientId: randomUUID(), mime: 'image/jpeg', bytes: PHOTO.length, width: 1600, height: 900 }] },
  });
  const item = links?.items?.[0];
  if (!item) return;
  // Straight to the storage, not through the server.
  await Promise.all([
    fetch(item.uploadUrl, { method: 'PUT', headers: { 'content-type': 'image/jpeg' }, body: PHOTO }).then((r) => r.text()),
    fetch(item.thumbUploadUrl, { method: 'PUT', headers: { 'content-type': 'image/jpeg' }, body: THUMB }).then((r) => r.text()),
  ]).catch(() => {});
  await call('photo: check', 'POST', `${path}/${item.id}/complete`, { user, body: {} });
}

/** What people do, and how often out of a hundred taps. */
const taps = [
  [22, () => call('live match score', 'GET', `/v1/matches/lt_m${n(LIVE)}/score`)],
  [10, () => call('live matches', 'GET', '/live')],
  [10, (user) => call('tournament list', 'GET', '/v1/tournaments/browse', { user })],
  [10, (user) => call('tournament page', 'GET', `/v1/tournaments/lt_c${n(CUPS)}/summary`, { user })],
  [7, (user) => call('photos', 'GET', `/v1/tournaments/lt_c${n(CUPS)}/media`, { user })],
  [7, () => call('highlights', 'GET', '/v1/highlights')],
  [3, () => call('match highlights', 'GET', `/v1/matches/lt_m${n(300)}/highlights`)],
  [8, (user) => call('message counts', 'GET', '/v1/me/unread', { user })],
  [10, (user) => user > 20 && call('open chat', 'GET', `/v1/conversations/lt_v${user}?after=38`, { user })],
  [6, (user) => user > 20 && call('send message', 'POST', `/v1/conversations/lt_v${user}/messages`, { user, body: { text: 'Is the ground dry?', clientId: randomUUID() } })],
  [5, (user) => call('count a view', 'POST', `/v1/tournaments/lt_c${n(CUPS)}/view`, { user, body: {} })],
  [2, addPhoto],
];
const total = taps.reduce((sum, [share]) => sum + share, 0);
function tap(user) {
  let left = Math.random() * total;
  return taps.find(([share]) => (left -= share) < 0)[1](user);
}

let people = 0;
async function person(user) {
  await wait(Math.random() * thinkMs);
  while (user <= people) {
    await tap(user);
    await wait(thinkMs * (0.5 + Math.random()));
  }
}

let working = true;
/** Scores one match as the phone does: the whole score is sent after each ball. */
async function scorer(i) {
  // The organiser of the cup it belongs to.
  const user = 1 + ((1 + (i % CUPS)) % 20);
  const id = `lt_m${i}`;
  const batting = 1 + (i % TEAMS);
  const bowling = 1 + ((i + 7) % TEAMS);
  const deviceId = `lt_phone${i}`;
  await wait(Math.random() * BALL_MS);
  const lease = await call('scoring: start', 'POST', `/v1/matches/${id}/lease`, { user, body: { deviceId } });
  if (!lease) stop(`Match ${i} cannot be scored, so this test says nothing.`);
  const side = (team) =>
    Array.from({ length: 11 }, (_, p) => ({ id: `lt_p${team}_${p + 1}`, name: `Player ${p + 1}`, teamId: `lt_t${team}`, role: 'batter' }));
  const players = [...side(batting), ...side(bowling)];
  const events = [];
  const play = () =>
    events.push({
      id: `lt_b${i}_${events.length}`,
      inningsId: `lt_i${i}`,
      seq: events.length + 1,
      batterId: `lt_p${batting}_1`,
      nonStrikerId: `lt_p${batting}_2`,
      bowlerId: `lt_p${bowling}_${1 + (Math.floor(events.length / 6) % 2)}`,
      runsBat: pick([0, 0, 2, 4, 6]),
      extraRuns: 0,
      extraType: 'none',
      isWicket: false,
    });
  // Ten overs are over already.
  for (let ball = 0; ball < 60; ball += 1) play();
  while (working) {
    play();
    const next = wait(BALL_MS);
    await call('scoring: ball', 'POST', '/match', {
      user,
      body: {
        match: { id, teamAId: `lt_t${batting}`, teamBId: `lt_t${bowling}`, overs: 50, status: 'live', tournament: `Premier Cup ${1 + (i % CUPS)}` },
        teams: [batting, bowling].map((team) => ({ id: `lt_t${team}`, name: `Team ${team}`, shortName: `T${team}`, color: 1 })),
        players,
        innings: [{ id: `lt_i${i}`, number: 1, battingTeamId: `lt_t${batting}`, bowlingTeamId: `lt_t${bowling}` }],
        events,
        matchPlayers: players.map((p, order) => ({ teamId: p.teamId, playerId: p.id, battingOrder: order % 11 })),
        scoring: { deviceId, epoch: lease.lease.epoch, sentAt: Math.round((performance.timeOrigin + performance.now()) * 1000) },
      },
    });
    await next;
  }
}

/** One team a second enters a tournament. */
async function registrations() {
  for (let i = 1; working; i += 1) {
    const team = 1 + (i % TEAMS);
    // Not awaited: teams do not wait for each other.
    call('registration', 'POST', `/v1/tournaments/lt_c${1 + ((team + Math.floor(i / TEAMS)) % CUPS)}/registrations`, {
      user: 1 + (team % USERS),
      body: { teamId: `lt_t${team}` },
    });
    await wait(1000);
  }
}

/* --------------------------------------------------------------- results */

const ms = (value) => `${Math.round(value)}`.padStart(6);
const at_ = (sorted, q) => sorted[Math.min(sorted.length - 1, Math.floor(sorted.length * q))] ?? 0;
function line(name, times) {
  const sorted = [...times].sort((a, b) => a - b);
  return `  ${name.padEnd(20)}${String(sorted.length).padStart(7)}${ms(at_(sorted, 0.5))}${ms(at_(sorted, 0.95))}${ms(at_(sorted, 0.99))}${ms(sorted.at(-1) ?? 0)}`;
}

async function measure(label, forSeconds) {
  const lag = monitorEventLoopDelay();
  lag.enable();
  step = { open: true, times: new Map(), problems: new Map() };
  const notes = step;
  let most = 0;
  let busiest = 0;
  const started = performance.now();
  while (performance.now() - started < forSeconds * 1000) {
    const { rows } = await db.query(
      `SELECT COUNT(*)::int AS open, COUNT(*) FILTER (WHERE state = 'active')::int AS active
       FROM pg_stat_activity WHERE datname = current_database() AND application_name <> 'loadtest' AND backend_type = 'client backend'`,
    );
    most = Math.max(most, rows[0].open);
    busiest = Math.max(busiest, rows[0].active);
    await wait(500);
  }
  notes.open = false;
  const took = (performance.now() - started) / 1000;
  lag.disable();
  const all = [...notes.times.values()].flat();
  const failed = [...notes.problems.values()].reduce((sum, count) => sum + count, 0);
  console.log(`\n${label}`);
  console.log(`  ${(all.length / took).toFixed(0)} requests a second, ${failed} failed (${((failed / Math.max(1, all.length)) * 100).toFixed(2)} %), database connections: ${most} open, up to ${busiest} busy`);
  console.log(`  ${'milliseconds'.padEnd(20)}${'count'.padStart(7)}${'P50'.padStart(6)}${'P95'.padStart(6)}${'P99'.padStart(6)}${'most'.padStart(6)}`);
  const first = ['scoring: ball', 'registration'];
  const others = [...notes.times].filter(([name]) => !first.includes(name));
  for (const name of first) if (notes.times.has(name)) console.log(line(name, notes.times.get(name)));
  if (others.length > 1) console.log(line('everything else', others.flatMap(([, times]) => times)));
  for (const [name, times] of others.sort((a, b) => a[0].localeCompare(b[0]))) console.log(line(`  ${name}`, times));
  for (const [problem, count] of notes.problems) console.log(`  FAILED ${count} x ${problem}`);
  if (lag.percentile(99) / 1e6 > 60) console.log(`  This test was busy itself (${Math.round(lag.percentile(99) / 1e6)} ms late), so the real times are lower.`);
  return failed / Math.max(1, all.length);
}

/* ------------------------------------------------------------------ run */

let worst = 0;
try {
  if (ownServer) await startServer();
  await removeData();
  await addData();
  // Measured by the server at its start; timers are coarse, so not simply twice --db-delay.
  const distance = /each query takes about (\d+)/.exec(serverLog.join(''))?.[1];
  console.log(`Server ${base}, database ${target(databaseUrl)}${distance ? `, about ${distance} ms away` : ''}. One tap every ${options.think} s per person.`);
  for (let i = 1; i <= LIVE; i += 1) scorer(i);
  registrations();
  await wait(BALL_MS + 1000);
  await measure('Nobody else: only scoring and registration', seconds);
  for (const count of steps) {
    const before = people;
    people = count;
    for (let user = before + 1; user <= count; user += 1) person(user);
    await wait(thinkMs + 1000);
    worst = Math.max(worst, await measure(`${count} people`, seconds));
  }
  people = 0;
  working = false;
  await wait(1500);
} finally {
  child?.removeAllListeners('exit');
  child?.kill();
  await wait(300);
  await removeData().catch((error) => console.error(`Test rows are still there: ${error.message}`));
  await db.end();
  delayed?.close();
}
const slow = serverLog.join('').split('\n').filter((l) => /error|slow|failed/i.test(l));
if (slow.length) console.log(`\nServer log, ${slow.length} lines, for example:\n${[...new Set(slow)].slice(0, 8).join('\n')}`);
process.exit(worst > 0.01 ? 1 : 0);
