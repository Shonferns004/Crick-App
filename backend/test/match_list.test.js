import assert from 'node:assert/strict';
import { test } from 'node:test';
import express from 'express';

const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';

/**
 * The list of matches on the home page. Runs only with a throwaway PostgreSQL
 * (create the Supabase role "anon" in it first):
 *   TEST_DATABASE_URL=postgres://... PGSSL=0 node --test test/match_list.test.js
 */
test('the list of matches is read together, and a change shows at once', { skip: !TEST_DATABASE_URL }, async (t) => {
  process.env.DATABASE_URL = TEST_DATABASE_URL;
  process.env.PGSSL ??= '0';
  const { closeDb, initDb, pool, sidePool } = await import('../src/db.js');
  const { api } = await import('../src/routes.js');
  await initDb();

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

  const run = `list_${Date.now().toString(36)}`;
  const sql = (text, params) => pool.query(text, params);
  const team = async (id) => {
    await sql('INSERT INTO teams (id, name, short_name, color, created_at) VALUES ($1, $2, $3, 1, 1)', [id, `Team ${id}`, 'TTT']);
    for (const n of [1, 2, 3]) await sql('INSERT INTO players (id, team_id, name, created_at) VALUES ($1, $2, $3, 1)', [`${id}_${n}`, id, `${id} ${n}`]);
  };
  const ball = (matchId, number, seq, runs) =>
    sql(
      `INSERT INTO ball_events (id, innings_id, seq, batter_id, non_striker_id, bowler_id, runs_bat, created_at)
       VALUES ($1, $2, $3, $4, $5, $6, $7, 1)`,
      [`${matchId}_${number}_${seq}`, `${matchId}_i${number}`, seq, `${matchId}_${number === 1 ? 'a' : 'b'}_1`, `${matchId}_${number === 1 ? 'a' : 'b'}_2`, `${matchId}_${number === 1 ? 'b' : 'a'}_3`, runs],
    );
  const COUNT = 60; // more than are read in one go
  for (let n = 1; n <= COUNT; n++) {
    const id = `${run}_${n}`;
    await team(`${id}_a`);
    await team(`${id}_b`);
    const status = n === 1 ? 'setup' : n % 2 ? 'completed' : 'live';
    await sql(
      `INSERT INTO matches (id, team_a_id, team_b_id, overs, venue, status, created_at, updated_at)
       VALUES ($1, $2, $3, 5, 'Ground', $4, $5, $5)`,
      [id, `${id}_a`, `${id}_b`, status, Date.now() + n],
    );
    if (n === 1) continue;
    for (const number of n % 2 ? [1, 2] : [1]) {
      const [bat, bowl] = number === 1 ? ['a', 'b'] : ['b', 'a'];
      await sql('INSERT INTO innings (id, match_id, number, batting_team_id, bowling_team_id, target) VALUES ($1, $2, $3, $4, $5, $6)', [
        `${id}_i${number}`, id, number, `${id}_${bat}`, `${id}_${bowl}`, number === 2 ? n + 1 : null,
      ]);
      await ball(id, number, 1, n % 7);
      await ball(id, number, 2, 1);
    }
  }

  let asked = 0;
  for (const one of [pool, sidePool]) {
    const query = one.query.bind(one);
    one.query = (...args) => {
      asked += 1;
      return query(...args);
    };
  }
  const list = async () => {
    asked = 0;
    const res = await fetch(`http://127.0.0.1:${server.address().port}/api/matches`);
    assert.equal(res.status, 200);
    return (await res.json()).filter((m) => m.matchId.startsWith(run));
  };

  const first = await list();
  assert.ok(asked < 40, `${asked} questions for ${COUNT} matches`);
  assert.deepEqual(first.map((m) => m.matchId), Array.from({ length: COUNT }, (_, i) => `${run}_${COUNT - i}`), 'the newest first');
  for (const m of first) {
    const n = Number(m.matchId.split('_').at(-1));
    assert.deepEqual([m.teamA.id, m.teamB.id], [`${m.matchId}_a`, `${m.matchId}_b`]);
    if (n === 1) {
      assert.equal(m.status, 'setup');
      assert.equal(m.score, undefined, 'nothing was played yet');
      continue;
    }
    assert.equal(m.score.runs, (n % 7) + 1, `match ${n} has its own balls`);
    assert.equal(m.inningsNumber, n % 2 ? 2 : 1);
    assert.equal(m.battingTeamId, `${m.matchId}_${n % 2 ? 'b' : 'a'}`);
    assert.ok(m.batters.every((b) => b.name.startsWith(`${m.matchId}_`)), 'its own players');
  }

  await list();
  assert.ok(asked <= 3, `${asked} questions when nothing has changed`);

  // Another ball, and a match that is over now: both show in the next list.
  await ball(`${run}_2`, 1, 3, 6);
  await sql('UPDATE matches SET updated_at = updated_at + 1 WHERE id = $1', [`${run}_2`]);
  await sql("UPDATE matches SET status = 'completed', updated_at = updated_at + 1 WHERE id = $1", [`${run}_4`]);
  const later = await list();
  const one = (n) => later.find((m) => m.matchId === `${run}_${n}`);
  assert.equal(one(2).score.runs, 9);
  assert.equal(one(4).status, 'completed');
  assert.equal(one(6).score.runs, 7);
});
