import assert from 'node:assert/strict';
import { test } from 'node:test';
import express from 'express';

const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';

/**
 * How the phone's saves reach the database. Runs only with a throwaway
 * PostgreSQL (create the Supabase role "anon" in it first):
 *   TEST_DATABASE_URL=postgres://... PGSSL=0 node --test test/phone_save.test.js
 */
test('a phone saves a match ball by ball', { skip: !TEST_DATABASE_URL }, async (t) => {
  process.env.DATABASE_URL = TEST_DATABASE_URL;
  process.env.PGSSL ??= '0';
  const { closeDb, initDb, pool } = await import('../src/db.js');
  const { api, matchHooks } = await import('../src/routes.js');
  const { createPgStore } = await import('../src/v1/store.js');
  const { signUser } = await import('../src/auth.js');
  await initDb();
  const store = createPgStore();
  Object.assign(matchHooks, { store, changed: async () => {} });

  const app = express();
  app.use(express.json());
  app.use('/api', api);
  const server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  t.after(async () => {
    server.closeAllConnections();
    server.close();
    await closeDb();
  });

  const run = Date.now().toString(36);
  const id = (name) => `${name}_${run}`;
  const all = async (sql, params) => (await pool.query(sql, params)).rows;
  await all("INSERT INTO users (id, name, email, password_hash, created_at) VALUES ($1, 'Raj', $2, 'x', 1)", [id('raj'), `${run}@example.com`]);
  const token = signUser({ id: id('raj'), name: 'Raj', role: 'user' });
  const get = async (path) => (await fetch(`http://127.0.0.1:${server.address().port}/api${path}`)).json();

  /** One match on one phone; [save] sends its balls as the app does. */
  function match(name) {
    const matchId = id(name);
    const side = (team, count = 4) =>
      Array.from({ length: count }, (_, i) => ({ id: `${matchId}_${team}${i + 1}`, name: `${team}${i + 1}`, teamId: `${matchId}_${team}` }));
    const lease = { epoch: 0 };
    const innings = [{ id: `${matchId}_i1`, number: 1, battingTeamId: `${matchId}_A`, bowlingTeamId: `${matchId}_B` }];
    return {
      matchId,
      innings,
      lease,
      ball: (n, more = {}) => ({
        id: `${matchId}_e${n}`, inningsId: `${matchId}_i1`, seq: n, batterId: `${matchId}_A1`, nonStrikerId: `${matchId}_A2`, bowlerId: `${matchId}_B1`, runsBat: 1, ...more,
      }),
      async save(events, { status = 'live', epoch = lease.epoch, players = [...side('A'), ...side('B')], ...fields } = {}) {
        const res = await fetch(`http://127.0.0.1:${server.address().port}/api/match`, {
          method: 'POST',
          headers: { 'content-type': 'application/json', authorization: `Bearer ${token}` },
          body: JSON.stringify({
            match: { id: matchId, teamAId: `${matchId}_A`, teamBId: `${matchId}_B`, overs: 5, status, createdAt: 1, ...fields },
            teams: ['A', 'B'].map((team) => ({ id: `${matchId}_${team}`, name: `Team ${team}`, shortName: team })),
            players,
            matchPlayers: players.map((p, i) => ({ playerId: p.id, teamId: p.teamId, battingOrder: i })),
            innings,
            events,
            scoring: { deviceId: 'phone', epoch, sentAt: Math.round((performance.timeOrigin + performance.now()) * 1000) },
          }),
        });
        return { status: res.status, body: await res.json() };
      },
      async start() {
        assert.equal((await this.save([], { status: 'setup' })).status, 200);
        const taken = await store.acquireScorerLease({ matchId, userId: id('raj'), deviceId: 'phone', ttlMs: 300_000, timestamp: Date.now() });
        lease.epoch = taken.lease.epoch;
      },
      side,
      row: async () => (await all('SELECT * FROM matches WHERE id = $1', [matchId]))[0],
      hold: async () => (await all('SELECT * FROM scorer_leases WHERE match_id = $1', [matchId]))[0],
      balls: () => all('SELECT e.*, e.xmin::text AS version FROM ball_events e JOIN innings i ON i.id = e.innings_id WHERE i.match_id = $1 ORDER BY i.number, e.seq', [matchId]),
    };
  }
  const ids = (rows) => rows.map((row) => row.id.replace(/.*_/, ''));

  await t.test('new, changed and undone balls', async () => {
    const m = match('a');
    await m.start();
    for (let n = 1; n <= 3; n += 1) {
      assert.equal((await m.save(Array.from({ length: n }, (_, i) => m.ball(i + 1)))).status, 200);
    }
    const before = await m.balls();
    assert.deepEqual(ids(before), ['e1', 'e2', 'e3']);
    assert.deepEqual([before[0].runs_bat, before[0].extra_type, before[0].is_wicket, before[0].batter_id], [1, 'none', 0, `${m.matchId}_A1`]);
    assert.ok((await m.hold()).lease_expires_at > Date.now() + 200_000, 'each ball keeps the hold');

    // The second ball is corrected, the third undone, a wicket comes in.
    const wicket = m.ball(4, { seq: 3, runsBat: 0, isWicket: true, wicketType: 'bowled', dismissedPlayerId: `${m.matchId}_A1` });
    const saved = await m.save([m.ball(1), m.ball(2, { runsBat: 6 }), wicket], { venue: 'Shivaji Park' });
    assert.equal(saved.body.score.runs, 7);
    const after = await m.balls();
    assert.deepEqual(ids(after), ['e1', 'e2', 'e4']);
    assert.deepEqual(after.map((b) => b.runs_bat), [1, 6, 0]);
    assert.deepEqual([after[2].is_wicket, after[2].wicket_type], [1, 'bowled']);
    assert.equal(after[0].version, before[0].version, 'a ball that did not change is not written again');
    assert.equal((await m.row()).venue, 'Shivaji Park');

    // Everything undone.
    await m.save([]);
    assert.deepEqual(await m.balls(), []);
  });

  await t.test('a new squad, the chase and the result', async () => {
    const m = match('b');
    await m.start();
    await m.save([m.ball(1)]);
    await m.save([m.ball(1)], { players: [...m.side('A', 3), ...m.side('B')] });
    assert.equal((await all('SELECT 1 FROM match_players WHERE match_id = $1', [m.matchId])).length, 7);

    m.innings.push({ id: `${m.matchId}_i2`, number: 2, battingTeamId: `${m.matchId}_B`, bowlingTeamId: `${m.matchId}_A`, target: 2 });
    const chase = m.ball(2, { inningsId: `${m.matchId}_i2`, seq: 1, batterId: `${m.matchId}_B1`, nonStrikerId: `${m.matchId}_B2`, bowlerId: `${m.matchId}_A1`, runsBat: 0 });
    await m.save([m.ball(1), chase]);
    // What a viewer gets has the first innings too.
    let view = null;
    for (let i = 0; i < 40 && !view?.comparison?.first; i += 1) {
      await new Promise((resolve) => setTimeout(resolve, 25));
      view = await get(`/live/${m.matchId}`);
    }
    assert.deepEqual([view.inningsNumber, view.target, view.teamA.shortName, view.comparison.first.runs, view.comparison.first.teamName], [2, 2, 'A', 1, 'Team A']);

    const done = await m.save([m.ball(1), { ...chase, runsBat: 4 }], { status: 'completed', resultText: 'B won', completedAt: 5 });
    assert.equal(done.status, 200);
    const row = await m.row();
    assert.deepEqual([row.status, row.result_text, row.completed_at], ['completed', 'B won', 5]);
    assert.equal((await m.hold()).lease_expires_at, 0);
  });

  await t.test('a phone that does not hold the match writes nothing', async () => {
    const m = match('c');
    await m.start();
    await m.save([m.ball(1)]);
    for (const [epoch, code] of [[m.lease.epoch + 1, 'SCORING_MOVED'], [0, 'LEASE_REQUIRED']]) {
      const refused = await m.save([m.ball(2)], { epoch, venue: 'Elsewhere' });
      assert.deepEqual([refused.status, refused.body.code], [409, code]);
    }
    assert.deepEqual(ids(await m.balls()), ['e1']);
    assert.equal((await m.row()).venue, '');
  });

  await t.test('another phone takes over while a ball is being saved', async () => {
    const m = match('d');
    await m.start();
    await m.save([m.ball(1)]);
    const other = await pool.connect();
    await other.query('BEGIN');
    await other.query('SELECT * FROM scorer_leases WHERE match_id = $1 FOR UPDATE', [m.matchId]);
    const waiting = m.save([m.ball(1), m.ball(2)]);
    await new Promise((resolve) => setTimeout(resolve, 200));
    await other.query("UPDATE scorer_leases SET epoch = epoch + 1, device_id = 'other' WHERE match_id = $1", [m.matchId]);
    await other.query(
      "INSERT INTO ball_events (id, innings_id, seq, batter_id, bowler_id, created_at) VALUES ($1, $2, 2, 'x', 'y', 1)",
      [`${m.matchId}_e9`, `${m.matchId}_i1`],
    );
    await other.query('COMMIT');
    other.release();
    assert.equal((await waiting).body.code, 'SCORING_MOVED');
    assert.deepEqual(ids(await m.balls()), ['e1', 'e9']);
  });

  await t.test('an undo that is sent while the ball is still being saved', async () => {
    const m = match('e');
    await m.start();
    await m.save([m.ball(1)]);
    const slow = await pool.connect();
    await slow.query('BEGIN');
    await slow.query('SELECT * FROM scorer_leases WHERE match_id = $1 FOR UPDATE', [m.matchId]);
    const ball = m.save([m.ball(1), m.ball(2)]);
    await new Promise((resolve) => setTimeout(resolve, 150));
    const undo = m.save([m.ball(1)]);
    await new Promise((resolve) => setTimeout(resolve, 150));
    await slow.query('COMMIT');
    slow.release();
    assert.deepEqual([(await ball).status, (await undo).status], [200, 200]);
    assert.deepEqual(ids(await m.balls()), ['e1']);
    assert.equal((await get(`/live/${m.matchId}`)).score.legalBalls, 1);
  });
});
