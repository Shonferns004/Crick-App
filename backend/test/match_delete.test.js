import assert from 'node:assert/strict';
import { test } from 'node:test';
import express from 'express';

const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';

/**
 * Deleting a match. Runs only with a throwaway PostgreSQL (create the Supabase
 * role "anon" in it first):
 *   TEST_DATABASE_URL=postgres://... PGSSL=0 node --test test/match_delete.test.js
 */
test('a deleted match takes its score and its medals with it', { skip: !TEST_DATABASE_URL }, async (t) => {
  process.env.DATABASE_URL = TEST_DATABASE_URL;
  process.env.PGSSL ??= '0';
  process.env.ADMIN_KEY = 'delete-test-key';
  const { closeDb, initDb, pool } = await import('../src/db.js');
  const { api } = await import('../src/routes.js');
  const { awardMatch } = await import('../src/badges.js');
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

  const run = `del_${Date.now().toString(36)}`;
  const sql = async (text, params) => (await pool.query(text, params)).rows;
  const player = (side, n) => `${run}_${side}_${n}`;
  for (const side of ['a', 'b']) {
    await sql('INSERT INTO teams (id, name, short_name, color, created_at) VALUES ($1, $2, $3, 1, 1)', [`${run}_${side}`, `Team ${side}`, 'TTT']);
    for (const n of [1, 2, 3]) {
      await sql('INSERT INTO players (id, team_id, name, created_at) VALUES ($1, $2, $3, 1)', [player(side, n), `${run}_${side}`, `${side} ${n}`]);
    }
  }
  const match = async (id, status) => {
    await sql(
      `INSERT INTO matches (id, team_a_id, team_b_id, overs, venue, status, created_at, updated_at)
       VALUES ($1, $2, $3, 5, 'Ground', $4, $5, $5)`,
      [id, `${run}_a`, `${run}_b`, status, Date.now()],
    );
    for (const side of ['a', 'b']) {
      for (const n of [1, 2, 3]) {
        await sql('INSERT INTO match_players (match_id, team_id, player_id, batting_order) VALUES ($1, $2, $3, $4)', [id, `${run}_${side}`, player(side, n), n]);
      }
    }
    await sql("INSERT INTO match_officials (id, match_id, role, name, phone, assigned_at) VALUES ($1, $2, 'umpire', 'Somebody', '0000000000', 1)", [`${id}_o`, id]);
    await sql('INSERT INTO innings (id, match_id, number, batting_team_id, bowling_team_id) VALUES ($1, $2, 1, $3, $4)', [`${id}_i1`, id, `${run}_a`, `${run}_b`]);
    for (let seq = 1; seq <= 10; seq++) {
      await sql(
        `INSERT INTO ball_events (id, innings_id, seq, batter_id, non_striker_id, bowler_id, runs_bat, created_at)
         VALUES ($1, $2, $3, $4, $5, $6, 6, 1)`,
        [`${id}_${seq}`, `${id}_i1`, seq, player('a', 1), player('a', 2), player('b', 3)],
      );
    }
  };
  const left = async (id) => {
    const count = async (table, where = 'match_id = $1') => Number((await sql(`SELECT COUNT(*) AS n FROM ${table} WHERE ${where}`, [id]))[0].n);
    return {
      matches: await count('matches', 'id = $1'),
      players: await count('match_players'),
      innings: await count('innings'),
      balls: await count('ball_events', "innings_id = $1 || '_i1'"),
      officials: await count('match_officials'),
      awards: await count('match_awards'),
      badges: await count('badge_awards'),
    };
  };
  const base = `http://127.0.0.1:${server.address().port}/api`;
  const remove = (id, headers = {}) => fetch(`${base}/match/${id}`, { method: 'DELETE', headers });
  const key = { 'x-admin-key': 'delete-test-key' };
  const live = async () => (await (await fetch(`${base}/live`)).json()).map((m) => m.matchId);

  const [gone, stays] = [`${run}_1`, `${run}_2`];
  await match(gone, 'completed');
  await match(stays, 'completed');
  await awardMatch(gone);
  await awardMatch(stays);
  await sql("INSERT INTO badge_awards (id, badge_id, player_id, match_id, earned_at) VALUES ($1, 'bdg_500_runs', $2, '', 1)", [`${run}_career`, player('a', 1)]);
  const before = await left(stays);
  assert.ok(before.awards > 0 && before.badges > 0, 'sixty runs earn medals');
  assert.deepEqual(await left(gone), before);

  assert.equal((await remove(gone)).status, 401, 'not for strangers');
  assert.deepEqual(await left(gone), before);

  assert.equal((await remove(gone, key)).status, 200);
  assert.deepEqual(await left(gone), { matches: 0, players: 0, innings: 0, balls: 0, officials: 0, awards: 0, badges: 0 });
  assert.deepEqual(await left(stays), before, 'the other match keeps everything');
  assert.equal((await sql('SELECT id FROM badge_awards WHERE id = $1', [`${run}_career`])).length, 1, 'career badges stay');

  // A live match leaves the home page at once, not seconds later.
  const now = `${run}_3`;
  await match(now, 'live');
  await sql('UPDATE matches SET updated_at = $2 WHERE id = $1', [now, Date.now()]);
  assert.ok((await live()).includes(now));
  assert.equal((await remove(now, key)).status, 200);
  assert.ok(!(await live()).includes(now));
  assert.equal((await fetch(`${base}/match/${now}/live`)).status, 404);
});
