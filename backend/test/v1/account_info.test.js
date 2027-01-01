import test, { after } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import bcrypt from 'bcryptjs';
import { DEFAULT_SUPPORT_EMAIL, GUIDES, supportPhone } from '../../src/v1/appInfoRoutes.js';
import { createMediaStorage } from '../../src/v1/mediaStorage.js';
import { startFakeStorage } from './helpers/fakeStorage.js';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';
const PASSWORD = 'correct horse battery staple';
const HASH = bcrypt.hashSync(PASSWORD, 4);
const PUBLIC = join(import.meta.dirname, '..', '..', 'public');
const JPEG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(400, 1)]);

after(async () => {
  if (TEST_DATABASE_URL) await (await import('../../src/db.js')).closeDb();
});

test('support details come from the environment and are checked', async (t) => {
  const ask = async (env) => {
    const app = await startTestApp({ store: createMemoryStore(), env });
    t.after(() => app.close());
    return (await app.request('GET', '/support')).body;
  };
  assert.deepEqual(await ask({}), { email: DEFAULT_SUPPORT_EMAIL, phone: '' });
  assert.deepEqual(await ask({ SUPPORT_EMAIL: ' help@example.com ', SUPPORT_PHONE: '+91 98000-00000' }), {
    email: 'help@example.com',
    phone: '+919800000000',
  });
  // Nothing that could turn the mail link into something else.
  assert.deepEqual(await ask({ SUPPORT_EMAIL: 'a@b.com?bcc=x@y.com', SUPPORT_PHONE: '9800000000' }), {
    email: DEFAULT_SUPPORT_EMAIL,
    phone: '',
  });
  assert.equal(supportPhone('+0123456789'), '');
});

test('guides are the films of the server, or a link from the environment', async (t) => {
  const app = await startTestApp({
    store: createMemoryStore(),
    env: {
      PUBLIC_BASE_URL: 'https://score.example.com/',
      GUIDE_GO_LIVE: 'https://youtu.be/aaaaaaaaaaa',
      GUIDE_GO_LIVE_HI: 'https://cdn.example.com/live-hi.mp4',
      GUIDE_CAPTURE_SETUP: 'javascript:alert(1)',
    },
  });
  t.after(() => app.close());
  const { items } = (await app.request('GET', '/guides')).body;
  assert.deepEqual(items.map((g) => g.id), GUIDES.map((g) => g.id));
  assert.deepEqual([items[0].en, items[0].hi], [{ youtubeId: 'aaaaaaaaaaa' }, { url: 'https://cdn.example.com/live-hi.mp4' }]);
  assert.equal(items[1].hi.url, 'https://score.example.com/guides/add-streamers-hi.mp4');
  assert.equal(items[2].en.url, 'https://score.example.com/guides/capture-setup-en.mp4');
  for (const { id } of GUIDES) {
    for (const file of [`${id}.webp`, `${id}-en.mp4`, `${id}-hi.mp4`]) {
      assert.ok(existsSync(join(PUBLIC, 'guides', file)), `public/guides/${file} is missing`);
    }
  }
});

/* -------------------------------------------------------- deleting an account */

async function memory() {
  const store = createMemoryStore();
  return { store, addUser: (user) => store.seedUser(user), fill: async () => {}, rows: async () => 0 };
}
let tables;
async function postgres() {
  process.env.DATABASE_URL = TEST_DATABASE_URL;
  process.env.PGSSL = process.env.PGSSL ?? '0';
  const { initDb, pool } = await import('../../src/db.js');
  const { createPgStore } = await import('../../src/v1/store.js');
  await (tables ??= initDb());
  const insert = (table, row) => {
    const keys = Object.keys(row);
    return pool.query(
      `INSERT INTO ${table} (${keys.join(', ')}) VALUES (${keys.map((_, i) => `$${i + 1}`).join(', ')})`,
      Object.values(row),
    );
  };
  return {
    store: createPgStore(),
    addUser: (user) => insert('users', { role: 'player', created_at: 1, ...user }),
    async fill(me, other, tag) {
      await insert('teams', { id: `t_${tag}`, name: 'Lions', short_name: 'LIO', color: 1, owner_user_id: me, created_at: 1 });
      await insert('players', { id: `p_${tag}`, name: 'Asha', team_id: `t_${tag}`, role: 'batter', created_at: 1 });
      await insert('cricket_profiles', { user_id: me, player_id: `p_${tag}`, updated_at: 1 });
      await insert('team_memberships', { id: `tm_${tag}`, team_id: `t_${tag}`, user_id: me, player_id: `p_${tag}`, created_at: 1, updated_at: 1 });
      await insert('follows', { id: `f1_${tag}`, follower_id: me, following_id: other, created_at: 1 });
      await insert('follows', { id: `f2_${tag}`, follower_id: other, following_id: me, created_at: 1 });
    },
    rows: async (me, tag) =>
      (
        await pool.query(
          `SELECT (SELECT COUNT(*) FROM follows WHERE follower_id = $1 OR following_id = $1)::int
                + (SELECT COUNT(*) FROM cricket_profiles WHERE user_id = $1)::int
                + (SELECT COUNT(*) FROM team_memberships WHERE user_id = $1)::int
                + (SELECT COUNT(*) FROM auth_sessions WHERE user_id = $1)::int AS n,
                  (SELECT COUNT(*) FROM players p JOIN teams t ON t.id = p.team_id WHERE p.id = $2 AND t.owner_user_id = $1)::int AS kept`,
          [me, `p_${tag}`],
        )
      ).rows[0],
  };
}

for (const [name, make, options] of [
  ['memory', memory, {}],
  ['postgres', postgres, { skip: TEST_DATABASE_URL ? false : 'TEST_DATABASE_URL not set' }],
]) {
  test(`${name}: a deleted account is gone, and its number can start again`, options, async (t) => {
    const db = await make();
    const fake = await startFakeStorage();
    t.after(() => fake.close());
    const app = await startTestApp({ store: db.store, mediaStorage: createMediaStorage({ env: fake.env, logger: { error() {} } }) });
    t.after(() => app.close());
    const tag = Date.now().toString(36);
    const phone = `+9190${String(Date.now()).slice(-8)}`;
    const me = `u_me_${tag}`;
    const user = { id: me, name: 'Asha', username: `asha_${tag}`, email: `asha_${tag}@example.com`, password_hash: HASH, phone_e164: phone, cover_url: 'https://x.example/c.jpg' };
    await db.addUser(user);
    await db.addUser({ id: `u_o_${tag}`, name: 'Bina', username: `bina_${tag}`, email: `bina_${tag}@example.com`, password_hash: HASH });
    await db.fill(me, `u_o_${tag}`, tag);
    const login = () => app.request('POST', '/auth/login', { body: { email: user.email, password: PASSWORD } });
    const { accessToken: token, refreshToken } = (await login()).body;

    // A profile photo and a cover of their own, and a banner that others see too.
    const upload = async (kind) => {
      const started = await app.request('POST', '/pictures', { token, body: { kind, mime: 'image/jpeg', bytes: JPEG.length } });
      assert.equal(started.status, 201, JSON.stringify(started.body));
      await fetch(started.body.uploadUrl, { method: 'PUT', headers: { 'content-type': 'image/jpeg' }, body: JPEG });
      const done = await app.request('POST', `/pictures/${started.body.id}/complete`, { token, body: {} });
      assert.equal(done.status, 200, JSON.stringify(done.body));
      return done;
    };
    const photo = await upload('avatar');
    await upload('cover');
    await upload('banner');
    assert.equal((await app.request('PATCH', '/me', { token, body: { avatarUrl: photo.body.url } })).body.user.avatarUrl, photo.body.url);
    assert.equal(fake.files.size, 3);

    assert.equal((await app.request('DELETE', '/me')).status, 401);
    assert.equal((await app.request('DELETE', '/me', { token, body: {} })).status, 422, 'it has to be confirmed');
    assert.equal((await app.request('GET', '/me', { token })).status, 200);
    assert.equal((await app.request('DELETE', '/me', { token, body: { confirm: 'DELETE' } })).status, 200);

    assert.equal((await app.request('GET', '/me', { token })).status, 401);
    assert.equal((await app.request('DELETE', '/me', { token, body: { confirm: 'DELETE' } })).status, 401);
    assert.equal((await app.request('POST', '/auth/refresh', { body: { refreshToken } })).status, 401);
    assert.equal((await login()).status, 401);
    assert.equal(fake.files.size, 1, 'the photo and the cover are removed from storage, the banner stays in use');

    const left = await db.store.findUserById(me);
    assert.deepEqual([left.name, left.phone_e164, left.avatar_url, left.cover_url], ['Deleted account', null, '', '']);
    assert.ok(!JSON.stringify(left).includes(`asha_${tag}`));
    assert.equal(await db.store.findUserByPhone(phone), null);
    if (name === 'postgres') assert.deepEqual(await db.rows(me, tag), { n: 0, kept: 1 }, 'the squad keeps the name');

    // The same number, mail address and username are free again.
    await db.addUser({ ...user, id: `u_new_${tag}` });
    assert.equal((await login()).status, 200);
  });
}
