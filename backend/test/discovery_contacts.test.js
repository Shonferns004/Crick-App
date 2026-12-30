import assert from 'node:assert/strict';
import test from 'node:test';

const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';

test('people in the phone’s contacts, and a search that also finds who I follow', { skip: !TEST_DATABASE_URL }, async (t) => {
  process.env.DATABASE_URL = TEST_DATABASE_URL;
  process.env.PGSSL = process.env.PGSSL ?? '0';
  process.env.JWT_SECRET = process.env.JWT_SECRET || 'test-secret-0123456789abcdef0123456789abcdef';
  const { default: express } = await import('express');
  const { default: jwt } = await import('jsonwebtoken');
  const { closeDb, initDb, pool } = await import('../src/db.js');
  const { discoveryApi } = await import('../src/discovery.js');
  await initDb();
  const tag = Date.now().toString(36);
  const digits = String(Date.now()).slice(-8);
  const people = ['me', 'friend', 'hidden', 'blocker', 'stranger'];
  const phone = (name) => `+9199${people.indexOf(name)}${digits}`;
  for (const name of people) {
    await pool.query(
      `INSERT INTO users (id, name, email, username, password_hash, role, phone_e164, created_at) VALUES ($1,$2,$3,$1,'',$4,$5,1)`,
      [`${name}_${tag}`, `${name} ${tag}`, `${name}_${tag}@example.com`, 'player', phone(name)],
    );
  }
  await pool.query('INSERT INTO user_discovery_settings (user_id, discoverable, updated_at) VALUES ($1, 0, 1)', [`hidden_${tag}`]);
  await pool.query('INSERT INTO user_blocks (blocker_id, blocked_id, created_at) VALUES ($1,$2,1)', [`blocker_${tag}`, `me_${tag}`]);
  await pool.query('INSERT INTO follows (id, follower_id, following_id, created_at) VALUES ($1 || $2, $1, $2, 1)', [`me_${tag}`, `friend_${tag}`]);

  const app = express().use(express.json({ limit: '1mb' }), discoveryApi);
  const server = await new Promise((resolve) => {
    const s = app.listen(0, '127.0.0.1', () => resolve(s));
  });
  t.after(async () => {
    server.close();
    await closeDb();
  });
  const token = jwt.sign({ sub: `me_${tag}`, role: 'player' }, process.env.JWT_SECRET);
  const call = async (path, body, auth = token) => {
    const res = await fetch(`http://127.0.0.1:${server.address().port}${path}`, {
      method: body ? 'POST' : 'GET',
      headers: { 'content-type': 'application/json', ...(auth ? { authorization: `Bearer ${auth}` } : {}) },
      body: body && JSON.stringify(body),
    });
    return { status: res.status, body: await res.json() };
  };

  const phones = [phone('friend'), phone('friend'), phone('hidden'), phone('blocker'), phone('me'), '98765', null, { a: 1 }];
  assert.equal((await call('/discovery/contacts', { phones }, null)).status, 401);
  const found = await call('/discovery/contacts', { phones });
  assert.equal(found.status, 200);
  assert.deepEqual(found.body.items.map((u) => [u.id, u.isFollowing]), [[`friend_${tag}`, true]], 'not myself, nobody hidden or blocking me');
  assert.equal(found.body.checked, 4);
  assert.ok(!JSON.stringify(found.body).includes(digits), 'no numbers in the answer');
  assert.deepEqual((await call('/discovery/contacts', { phones: 'x' })).body.items, []);

  const search = await call(`/discovery/search?q=${tag}`);
  assert.deepEqual(search.body.items.map((u) => u.id), [`friend_${tag}`, `stranger_${tag}`]);
  for (let i = 0; i < 8; i += 1) await call('/discovery/contacts', { phones: [] });
  assert.equal((await call('/discovery/contacts', { phones: [] })).status, 429, 'trying numbers is stopped');
});
