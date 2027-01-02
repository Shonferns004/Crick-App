import assert from 'node:assert/strict';
import { test } from 'node:test';
import express from 'express';
import { buildDemoData } from '../src/v1/demoData.js';
import { teamRunsOf } from '../src/score.js';

const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';
const BASE = 'https://demo.example';

test('the demo matches add up', () => {
  const rows = buildDemoData({ now: Date.UTC(2027, 0, 2), publicBase: BASE });
  for (const match of rows.matches) {
    const [first, second] = [1, 2].map((n) => {
      const balls = rows.ball_events.filter((ball) => ball.innings_id === `${match.id}_i${n}`);
      return { runs: balls.reduce((sum, ball) => sum + teamRunsOf(ball), 0), wickets: balls.filter((ball) => ball.is_wicket).length };
    });
    if (match.status === 'live') {
      assert.ok(second.runs <= first.runs && second.wickets < 10);
      assert.equal(match.result_text, '');
      continue;
    }
    const runs = first.runs - second.runs;
    const won = match.result_text.match(/ won by (\d+) (run|wicket)/);
    assert.equal(Number(won[1]), runs > 0 ? runs : 10 - second.wickets, match.result_text);
    assert.equal(won[2], runs > 0 ? 'run' : 'wicket');
  }
  const ids = Object.values(rows).flat().filter((row) => row.created_at && row.id).map((row) => row.id);
  assert.equal(new Set(ids).size, ids.length, 'every id once');
  assert.ok(ids.every((id) => id.startsWith('demo_') || /^99090\d\d$/.test(id)));
  // The same day gives the same matches.
  assert.deepEqual(buildDemoData({ now: Date.UTC(2027, 0, 2), publicBase: BASE }), rows);
});

/**
 * Runs only with a throwaway PostgreSQL (create the Supabase role "anon" first):
 *   TEST_DATABASE_URL=postgres://... PGSSL=0 node --test test/demo_data.test.js
 */
test('demo data comes and goes without a trace', { skip: !TEST_DATABASE_URL }, async (t) => {
  process.env.DATABASE_URL = TEST_DATABASE_URL;
  process.env.PGSSL ??= '0';
  process.env.ADMIN_KEY = 'demo-test-key';
  const { closeDb, initDb, pool } = await import('../src/db.js');
  const { api, matchHooks } = await import('../src/routes.js');
  const { createPgStore } = await import('../src/v1/store.js');
  const { sideDb } = await import('../src/sideDb.js');
  await initDb();
  const removed = [];
  Object.assign(matchHooks, { store: createPgStore(sideDb), removePictures: async (paths) => removed.push(...paths) });

  const app = express();
  app.use(express.json());
  app.use('/api', api);
  const server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  t.after(async () => {
    matchHooks.store = null;
    server.closeAllConnections();
    server.close();
    await closeDb();
  });
  const sql = async (text, params) => (await pool.query(text, params)).rows;
  const call = async (method, key = 'demo-test-key') => {
    const res = await fetch(`http://127.0.0.1:${server.address().port}/api/admin/demo-data`, { method, headers: { 'x-admin-key': key } });
    return { status: res.status, body: await res.json() };
  };
  const tables = (await sql("SELECT table_name AS name FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE' ORDER BY 1")).map((row) => row.name);
  const counts = async () => Object.fromEntries(await Promise.all(tables.map(async (name) => [name, (await sql(`SELECT count(*)::int AS n FROM ${name}`))[0].n])));

  // Somebody real, who tests with the demo data: nothing of theirs may go.
  const me = `real_${Date.now().toString(36)}`;
  await sql("INSERT INTO users (id, name, username, email, password_hash, created_at) VALUES ($1, 'Real Person', $1, $1 || '@example.com', '!', 1)", [me]);
  await sql("INSERT INTO teams (id, name, short_name, color, owner_user_id, created_at) VALUES ($1, 'Real Team', 'REA', 1, $2, 1)", [`${me}_t`, me]);
  await sql("INSERT INTO players (id, team_id, name, created_at) VALUES ($1, $2, 'Real Player', 1)", [`${me}_p`, `${me}_t`]);
  await sql("INSERT INTO posts (id, author, user_id, title, body, kind, created_at) VALUES ($1, 'Real Person', $2, 'Hi', 'Hello', 'community', 1)", [`${me}_n`, me]);
  const before = await counts();

  assert.equal((await call('POST', 'wrong')).status, 401);
  assert.equal((await call('GET')).body.added, false);
  const added = await call('POST');
  assert.equal(added.status, 200, JSON.stringify(added.body));
  assert.deepEqual(added.body, { added: true, people: 12, teams: 8, tournaments: 3, matches: 6, places: 14, posts: 10 });
  const first = await counts();
  assert.ok(first.match_awards > before.match_awards, 'medals');
  assert.ok((await sql("SELECT 1 FROM community_role_stats WHERE user_id LIKE 'demo_%' AND matches > 0")).length >= 5);

  // What a tester does with it in between goes too.
  await sql("INSERT INTO post_comments (id, post_id, user_id, author_name, body, created_at) VALUES ($1, 'demo_n1', $2, 'Real Person', 'Nice', 1)", [`${me}_k`, me]);
  await sql("INSERT INTO follows (id, follower_id, following_id, created_at) VALUES ($1, $2, 'demo_u1', 1)", [`${me}_f`, me]);
  await sql(
    `INSERT INTO matches (id, team_a_id, team_b_id, overs, venue, status, created_by, created_at, updated_at)
     VALUES ($1, 'demo_t1', $2, 5, 'Ground', 'setup', $3, 1, 1)`,
    [`${me}_m`, `${me}_t`, me],
  );
  await sql("INSERT INTO pictures (id, owner_user_id, kind, path, mime, created_at) VALUES ($1, 'demo_u1', 'logo', 'pictures/demo.webp', 'image/webp', 1)", [`${me}_i`]);

  // A second time: as new, nothing twice.
  assert.equal((await call('POST')).status, 200);
  assert.deepEqual(await counts(), first);
  assert.deepEqual(removed, ['pictures/demo.webp']);

  const gone = await call('DELETE');
  assert.equal(gone.status, 200, JSON.stringify(gone.body));
  assert.deepEqual(gone.body, { added: false, people: 0, teams: 0, tournaments: 0, matches: 0, places: 0, posts: 0 });
  assert.deepEqual(await counts(), before);
  assert.equal((await call('DELETE')).status, 200, 'again: nothing to do');
  for (const [table, id] of [['posts', `${me}_n`], ['players', `${me}_p`], ['teams', `${me}_t`], ['users', me]]) {
    await sql(`DELETE FROM ${table} WHERE id = $1`, [id]);
  }
});
