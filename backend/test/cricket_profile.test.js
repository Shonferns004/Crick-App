import assert from 'node:assert/strict';
import test from 'node:test';

const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';

test('my cricket profile: cover photo, my players in every team, and the photos of my tournaments', { skip: !TEST_DATABASE_URL }, async (t) => {
  process.env.DATABASE_URL = TEST_DATABASE_URL;
  process.env.PGSSL = process.env.PGSSL ?? '0';
  process.env.JWT_SECRET = process.env.JWT_SECRET || 'test-secret-0123456789abcdef0123456789abcdef';
  const { default: express } = await import('express');
  const { default: jwt } = await import('jsonwebtoken');
  const { closeDb, initDb, pool } = await import('../src/db.js');
  const { discoveryApi } = await import('../src/discovery.js');
  await initDb();
  const tag = Date.now().toString(36);
  const id = (name) => `${name}_${tag}`;
  for (const name of ['me', 'other']) {
    await pool.query(
      `INSERT INTO users (id, name, email, username, password_hash, role, created_at) VALUES ($1,$2,$3,$1,'','player',1)`,
      [id(name), name, `${id(name)}@example.com`],
    );
  }
  for (const team of ['ta', 'tb']) {
    await pool.query('INSERT INTO teams (id, name, short_name, created_at) VALUES ($1,$2,$2,1)', [id(team), team]);
  }
  for (const [player, team] of [['p1', 'ta'], ['p2', 'tb'], ['p3', 'tb']]) {
    await pool.query('INSERT INTO players (id, name, team_id, created_at) VALUES ($1,$2,$3,1)', [id(player), player, id(team)]);
  }
  // I play as p2 in the second team; p3 is somebody else.
  for (const [user, player] of [['me', 'p2'], ['other', 'p3']]) {
    await pool.query(
      `INSERT INTO team_memberships (id, team_id, user_id, player_id, state, created_at, updated_at) VALUES ($1,$2,$3,$4,'active',1,1)`,
      [id(`m_${user}`), id('tb'), id(user), id(player)],
    );
  }
  // Matches of p1 in a cup with photos and in a draft, and one of p2 in a cup whose photo is not ready.
  for (const [cup, player, status, state] of [
    ['photos', 'p1', 'ready', 'published'],
    ['draft', 'p1', 'ready', 'draft'],
    ['bare', 'p2', 'pending', 'published'],
  ]) {
    await pool.query('INSERT INTO tournaments (id, name, state, created_at) VALUES ($1,$2,$3,1)', [id(cup), cup, state]);
    await pool.query(
      'INSERT INTO matches (id, team_a_id, team_b_id, overs, tournament_id, created_at) VALUES ($1,$2,$3,20,$4,1)',
      [id(`x_${cup}`), id('ta'), id('tb'), id(cup)],
    );
    await pool.query('INSERT INTO match_players (match_id, team_id, player_id) VALUES ($1,$2,$3)', [id(`x_${cup}`), id('ta'), id(player)]);
    await pool.query(
      `INSERT INTO tournament_media (id, tournament_id, status, path, thumb_path, mime, width, height, client_id, created_at, updated_at)
       VALUES ($1,$2,$3,'a','b','image/webp',10,10,$1,1,1)`,
      [id(`g_${cup}`), id(cup), status],
    );
  }

  const app = express().use(express.json(), discoveryApi);
  const server = await new Promise((resolve) => {
    const s = app.listen(0, '127.0.0.1', () => resolve(s));
  });
  t.after(async () => {
    server.close();
    await closeDb();
  });
  const call = async (method, path, body, user = 'me') => {
    const token = jwt.sign({ sub: id(user), role: 'player' }, process.env.JWT_SECRET);
    const res = await fetch(`http://127.0.0.1:${server.address().port}${path}`, {
      method,
      headers: { 'content-type': 'application/json', authorization: `Bearer ${token}` },
      body: body && JSON.stringify(body),
    });
    return { status: res.status, body: await res.json() };
  };
  const profile = async () => (await call('GET', '/me/cricket-profile')).body;
  const save = (body, user) => call('PATCH', '/me/cricket-profile', body, user);

  let mine = await profile();
  assert.equal(mine.coverUrl, '');
  assert.deepEqual(mine.playerIds, [id('p2')], 'my player in a team counts without linking');
  assert.deepEqual(mine.galleries, [], 'photos that are not ready are not shown');

  // The cover photo: saved, seen by others, refused when it is no web address.
  const cover = 'https://pictures.example/cover.webp';
  assert.equal((await save({ coverUrl: cover })).status, 200);
  mine = await profile();
  assert.equal(mine.coverUrl, cover);
  assert.equal(mine.name, 'me', 'everything else stays');
  const seen = await call('GET', `/users/${id('me')}`, undefined, 'other');
  assert.equal(seen.status, 200);
  assert.equal((seen.body.user ?? seen.body).coverUrl, cover);
  for (const bad of ['javascript:alert(1)', 'cover.webp', `https://x.example/${'a'.repeat(500)}`]) {
    assert.equal((await save({ coverUrl: bad })).status, 400, bad.slice(0, 30));
  }
  assert.equal((await profile()).coverUrl, cover);

  // Linking my player.
  assert.equal((await save({ playerId: id('p1') })).status, 200);
  mine = await profile();
  assert.equal(mine.playerId, id('p1'));
  assert.deepEqual(mine.playerIds, [id('p1'), id('p2')], 'the linked player first');
  assert.deepEqual(mine.galleries, [{ id: id('photos'), name: 'photos' }]);

  // A player of another account is refused, and nothing else is saved with it.
  const taken = await save({ name: 'Changed', city: 'Pune', playerId: id('p3') });
  assert.equal(taken.status, 409);
  assert.equal((await save({ playerId: id('p1') }, 'other')).status, 409);
  assert.equal((await save({ name: 'Changed', playerId: 'nobody' })).status, 400);
  assert.equal((await save({ name: 'Changed', teamId: 'no-team' })).status, 400);
  mine = await profile();
  assert.deepEqual([mine.name, mine.city, mine.playerId], ['me', '', id('p1')]);

  // The cover and the link can be taken away again.
  assert.equal((await save({ coverUrl: '', playerId: null })).status, 200);
  mine = await profile();
  assert.deepEqual([mine.coverUrl, mine.playerId, mine.playerIds], ['', null, [id('p2')]]);
});
