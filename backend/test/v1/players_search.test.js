import assert from 'node:assert/strict';
import test, { after } from 'node:test';
import bcrypt from 'bcryptjs';
import { startTestApp } from './helpers/testApp.js';

/**
 * The Players tab of the search. Runs only with a throwaway PostgreSQL:
 *   TEST_DATABASE_URL=postgres://... PGSSL=0 node --test test/v1/players_search.test.js
 */
const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';
const PASSWORD = 'password123';

after(async () => {
  if (TEST_DATABASE_URL) await (await import('../../src/db.js')).closeDb();
});

test('players are found once, with their teams', { skip: !TEST_DATABASE_URL }, async (t) => {
  process.env.DATABASE_URL = TEST_DATABASE_URL;
  process.env.PGSSL ??= '0';
  const { initDb, pool } = await import('../../src/db.js');
  const { createPgStore } = await import('../../src/v1/store.js');
  await initDb();
  // Letters only, so that the word is found in no other test's names.
  const word = `zq${[...String(Date.now())].map((n) => 'abcdefghij'[n]).join('')}`;
  const id = (name) => `${name}_${word}`;
  const sql = (text, values) => pool.query(text, values);
  const user = (name, shown, extra = '') =>
    sql(
      `INSERT INTO users (id, name, username, email, password_hash, role, city, avatar_url, created_at ${extra && ', is_private'})
       VALUES ($1, $2, $4, $1 || '@example.com', $3, 'player', 'Pune', 'https://x.example/a.webp', 1 ${extra && ', 1'})`,
      [id(name), shown, bcrypt.hashSync(PASSWORD, 4), `${name}${Date.now()}`],
    );
  await user('ravi', `Ravi ${word}`);
  await user('hidden', `Hidden ${word}`, 'private');
  await user('me', 'Somebody Else');
  for (const team of ['a', 'b']) {
    await sql("INSERT INTO teams (id, name, short_name, color, city, logo_url, created_at) VALUES ($1, $2, 'TTT', 1, 'Nashik', '', 1)", [id(team), `Team ${team}`]);
  }
  const player = async (key, team, name, account) => {
    await sql("INSERT INTO players (id, team_id, name, role, created_at) VALUES ($1, $2, $3, 'bowler', 1)", [id(key), id(team), name]);
    if (account) {
      await sql(
        `INSERT INTO team_memberships (id, team_id, user_id, player_id, role, state, created_at, updated_at)
         VALUES ($1, $2, $3, $4, 'player', 'active', 1, 1)`,
        [id(`m_${key}`), id(team), id(account), id(key)],
      );
    }
  };
  await player('p1', 'a', `Ravi ${word}`, 'ravi');
  await player('p2', 'b', `R. ${word}`, 'ravi');
  await player('p3', 'a', `${word} Kumar`);
  await player('p4', 'b', `Hidden ${word}`, 'hidden');

  let clock = 1_790_000_000_000;
  const app = await startTestApp({ store: createPgStore(), now: () => clock, mediaStorage: null });
  t.after(() => app.close());
  const token = (await app.request('POST', '/auth/login', { body: { email: `${id('me')}@example.com`, password: PASSWORD } })).body.accessToken;
  const find = async (q, options = { token }) => (await app.request('GET', `/players/search?q=${encodeURIComponent(q)}`, options)).body;

  const { items, nextOffset } = await find(word);
  assert.deepEqual(items.map((p) => p.name), [`${word} Kumar`, `Hidden ${word}`, `Ravi ${word}`], 'names that begin with the word first');
  assert.equal(nextOffset, null);
  const ravi = items[2];
  assert.deepEqual([ravi.userId, ravi.avatarUrl, ravi.teams.map((team) => team.name).sort()], [id('ravi'), 'https://x.example/a.webp', ['Team a', 'Team b']]);
  assert.deepEqual([items[0].userId, items[0].playerId, items[0].city, items[0].role], [null, id('p3'), 'Nashik', 'bowler']);
  // A private account shows only what its team shows anyway.
  assert.deepEqual([items[1].userId, items[1].avatarUrl, items[1].username, items[1].teams.length], [null, '', '', 1]);

  const guest = await find(word, {});
  assert.ok(guest.items.length >= 3 && guest.items.every((p) => p.userId === null && p.avatarUrl === ''), 'no accounts for a guest');
  assert.deepEqual((await find('   ')).items, []);
  const first = (await app.request('GET', `/players/search?q=${word}&limit=2`, { token })).body;
  const second = (await app.request('GET', `/players/search?q=${word}&limit=2&offset=2`, { token })).body;
  assert.deepEqual([first.items.length, first.nextOffset, second.items.map((p) => p.userId), second.nextOffset], [2, 2, [id('ravi')], null]);

  await sql('INSERT INTO user_blocks (blocker_id, blocked_id, created_at) VALUES ($1, $2, 1)', [id('ravi'), id('me')]);
  clock += 60_000;
  assert.ok((await find(word)).items.every((p) => p.userId === null), 'blocked people do not see each other');
});
