import test, { after } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import bcrypt from 'bcryptjs';
import { createMediaStorage } from '../../src/v1/mediaStorage.js';
import { DESIGNS, PICTURES_PER_HOUR } from '../../src/v1/pictureRoutes.js';
import { startFakeStorage } from './helpers/fakeStorage.js';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';
const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);

const JPEG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(400, 1)]);

/** The memory store, or PostgreSQL with the same few helpers. */
async function memory() {
  const store = createMemoryStore();
  const state = store.__state;
  return {
    store,
    addUser: (user) => store.seedUser(user),
    setUser: (id, fields) => Object.assign(state.users.find((u) => u.id === id), fields),
    count: (table, key, value) => state[table].filter((row) => row[key] === value).length,
    dump: () => JSON.stringify(state),
  };
}
let tables;
async function postgres() {
  process.env.DATABASE_URL = TEST_DATABASE_URL;
  process.env.PGSSL = process.env.PGSSL ?? '0';
  const { initDb, pool } = await import('../../src/db.js');
  const { createPgStore } = await import('../../src/v1/store.js');
  await (tables ??= initDb());
  return {
    store: createPgStore(),
    addUser: (u) =>
      pool.query(
        `INSERT INTO users (id, name, username, email, password_hash, phone_e164, role, created_at) VALUES ($1,$2,$3,$4,$5,$6,'player',1)`,
        [u.id, u.name, u.username, u.email, u.password_hash, u.phone_e164],
      ),
    setUser: async (id, fields) => {
      for (const [key, value] of Object.entries(fields)) await pool.query(`UPDATE users SET ${key} = $2 WHERE id = $1`, [id, value]);
    },
    count: async (table, key, value) => (await pool.query(`SELECT 1 FROM ${table} WHERE ${key} = $1`, [value])).rowCount,
    dump: async () =>
      JSON.stringify([(await pool.query('SELECT * FROM idempotency_records')).rows, (await pool.query('SELECT * FROM team_invitations')).rows]),
  };
}
after(async () => {
  if (TEST_DATABASE_URL) await (await import('../../src/db.js')).closeDb();
});

async function setup(t, make, { storage = null } = {}) {
  const db = await make();
  let clock = 1_800_000_000_000;
  const app = await startTestApp({ store: db.store, now: () => clock, mediaStorage: storage });
  t.after(() => app.close());
  const tag = randomUUID().slice(0, 8);
  const digits = String(Date.now() + Math.floor(Math.random() * 1e6)).slice(-8);
  const id = (n) => `${tag}-d9cb-469f-a165-7086772895${String(n).padStart(2, '0')}`;
  const uid = (name) => `u_${name}_${tag}`;
  const phone = (n) => `9${n}${digits}`;
  const tokens = {};
  const call = async (user, method, path, body, headers) => {
    if (user && !tokens[user]) {
      const email = `${user}${tag}@example.com`;
      await db.addUser({
        id: uid(user), name: user, username: `${user}_${tag}`, email, password_hash: PASSWORD_HASH,
        phone_e164: `+91${phone(Object.keys(tokens).length + 1)}`,
      });
      const res = await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } });
      tokens[user] = res.body.accessToken;
    }
    return app.request(method, path, { token: user ? tokens[user] : undefined, body, headers });
  };
  const newTeam = (more = {}) => ({
    id: id(1), name: 'Tala', shortName: 'TAL', city: 'Pune', logoUrl: 'https://ticker.example/designs/logo-lion.webp',
    captain: { id: id(2), name: 'Asha', phone: phone(2), canAddPlayers: true },
    me: { playerId: id(3) },
    ...more,
  });
  return { ...db, app, call, id, uid, phone, newTeam, TEAM: id(1), advance: (ms) => { clock += ms; } };
}

const stores = [
  ['memory', memory, {}],
  ['Postgres', postgres, { skip: !TEST_DATABASE_URL }],
];

for (const [db, make, options] of stores) {
  test(`${db}: "Create your team" saves city, logo, captain and me, and gives the captain a link`, options, async (t) => {
    const c = await setup(t, make);
    await c.call('owner', 'GET', '/me');
    await c.call('asha', 'GET', '/me');
    await c.call('other', 'GET', '/me');
    const made = await c.call('owner', 'POST', '/teams', c.newTeam());
    assert.equal(made.status, 201, JSON.stringify(made.body));
    assert.equal(made.body.team.city, 'Pune');
    assert.match(made.body.team.logoUrl, /logo-lion/);
    assert.equal(made.body.team.captainPlayerId, c.id(2));
    assert.equal(made.body.captainInvite.name, 'Asha');
    assert.match(made.body.captainInvite.url, /\/invite\/team\/[\w-]{20,}$/);

    // Sent again after a lost answer: nobody twice, and only the new link works.
    const again = await c.call('owner', 'POST', '/teams', c.newTeam());
    assert.equal(again.status, 200);
    assert.equal(await c.count('players', 'team_id', c.TEAM), 2);
    const token = (res) => res.body.captainInvite.url.split('/').pop();
    assert.notEqual(token(again), token(made));
    assert.equal((await c.call('asha', 'POST', `/invitations/${token(made)}/accept`)).status, 409);
    assert.equal((await c.call('other', 'POST', `/invitations/${token(again)}/accept`)).body.error.code, 'INVITE_OTHER_PHONE');
    assert.equal((await c.call('asha', 'POST', `/invitations/${token(again)}/accept`)).status, 200);

    // The captain may now add players, and takes the place that was kept.
    assert.equal((await c.call('asha', 'POST', `/teams/${c.TEAM}/players`, { name: 'Ravi' })).status, 201);
    const squad = (await c.call('owner', 'GET', `/teams/${c.TEAM}/squad`)).body;
    const row = (name) => squad.players.find((p) => p.name === name);
    assert.deepEqual(
      [row('Asha').captain, row('Asha').admin, row('Asha').joined, row('Asha').userId],
      [true, true, true, c.uid('asha')],
    );
    assert.deepEqual([row('owner').captain, row('owner').admin, row('owner').userId], [false, true, c.uid('owner')]);
    assert.deepEqual([row('Ravi').captain, row('Ravi').admin, row('Ravi').joined], [false, false, false]);
    assert.equal((await c.call(null, 'GET', `/teams/${c.TEAM}/squad`)).body.players.find((p) => p.name === 'Asha').userId, null);

    // A third request adds no link: the captain has joined.
    assert.equal((await c.call('owner', 'POST', '/teams', c.newTeam())).body.captainInvite, undefined);
  });

  test(`${db}: the link is not kept with the saved answer of a repeated request`, options, async (t) => {
    const c = await setup(t, make);
    const key = { 'Idempotency-Key': 'create-team-1' };
    const first = await c.call('owner', 'POST', '/teams', c.newTeam(), key);
    assert.ok(first.body.captainInvite.url);
    const token = first.body.captainInvite.url.split('/').pop();
    assert.ok(!(await c.dump()).includes(token));
    assert.equal((await c.call('owner', 'POST', '/teams', c.newTeam(), key)).body.team.id, c.TEAM);
    assert.equal(await c.count('teams', 'owner_user_id', c.uid('owner')), 1);
  });

  test(`${db}: my own number makes me the captain, without a link`, options, async (t) => {
    const c = await setup(t, make);
    await c.call('owner', 'GET', '/me');
    const res = await c.call('owner', 'POST', '/teams', c.newTeam({ captain: { id: c.id(2), name: 'Me', phone: c.phone(1) } }));
    assert.equal(res.status, 201);
    assert.equal(res.body.captainInvite, undefined);
    const { players } = (await c.call('owner', 'GET', `/teams/${c.TEAM}/squad`)).body;
    assert.equal(players.length, 1);
    assert.deepEqual([players[0].captain, players[0].userId], [true, c.uid('owner')]);
  });

  test(`${db}: a team made for a tournament brings its later players along`, options, async (t) => {
    const c = await setup(t, make);
    await c.call('owner', 'GET', '/me');
    const cup = (await c.call('owner', 'POST', '/tournaments', { name: 'City Cup' })).body.tournament.id;
    await c.call('owner', 'POST', `/tournaments/${cup}/publish`);
    await c.call('owner', 'POST', '/teams', c.newTeam({ me: null }));
    const enter = (user, id = c.TEAM) =>
      c.call(user, 'POST', `/tournaments/${cup}/teams/manual`, { id, name: 'Tala', existingTeam: true });
    assert.equal((await enter('other')).status, 403);
    assert.equal((await enter('owner', c.id(8))).status, 404);
    const entry = await enter('owner');
    assert.equal(entry.status, 201, JSON.stringify(entry.body));
    assert.equal(entry.body.registration.status, 'approved');
    assert.equal((await enter('owner')).body.created, false, 'once');
    const names = async () => {
      const { items } = (await c.call(null, 'GET', `/tournaments/${cup}/teams`)).body;
      return items[0].roster.map((p) => p.name).sort();
    };
    assert.deepEqual(await names(), ['Asha']);
    await c.call('owner', 'POST', `/teams/${c.TEAM}/players`, { id: c.id(4), name: 'Ravi' });
    await c.call('owner', 'POST', `/teams/${c.TEAM}/players`, { id: c.id(5), name: 'Sam' });
    assert.deepEqual(await names(), ['Asha', 'Ravi', 'Sam']);
    assert.equal((await c.call('owner', 'DELETE', `/teams/${c.TEAM}/players/${c.id(5)}`)).status, 200);
    assert.deepEqual(await names(), ['Asha', 'Ravi']);

    // Set by hand, the squad stays as it was set.
    const squad = await c.call('owner', 'POST', `/tournaments/${cup}/registrations/${entry.body.registration.id}/squad`, {
      playerIds: [c.id(2), c.id(4)],
    });
    assert.equal(squad.status, 200, JSON.stringify(squad.body));
    await c.call('owner', 'POST', `/teams/${c.TEAM}/players`, { id: c.id(6), name: 'Tom' });
    assert.deepEqual(await names(), ['Asha', 'Ravi']);
    assert.equal((await c.call('owner', 'DELETE', `/teams/${c.TEAM}/players/${c.id(4)}`)).body.error.code, 'PLAYER_IN_SQUAD');
  });

  test(`${db}: a captain without the permission joins as a player`, options, async (t) => {
    const c = await setup(t, make);
    await c.call('owner', 'GET', '/me');
    await c.call('asha', 'GET', '/me');
    const captain = { ...c.newTeam().captain, canAddPlayers: false };
    const { captainInvite } = (await c.call('owner', 'POST', '/teams', c.newTeam({ captain, me: null }))).body;
    assert.equal((await c.call('asha', 'POST', `/invitations/${captainInvite.url.split('/').pop()}/accept`)).status, 200);
    assert.equal((await c.call('asha', 'POST', `/teams/${c.TEAM}/players`, { name: 'Ravi' })).status, 403);
  });

  test(`${db}: older apps create teams as before, and wrong values are turned away`, options, async (t) => {
    const c = await setup(t, make);
    const old = await c.call('owner', 'POST', '/teams', { id: c.TEAM, name: 'Tigers', shortName: 'T' });
    assert.equal(old.status, 201);
    assert.deepEqual([old.body.team.city, old.body.team.logoUrl, old.body.team.captainPlayerId], ['', '', null]);
    for (const bad of [
      { logoUrl: 'javascript:alert(1)' },
      { logoUrl: 'https://x.example/"onerror="' },
      { city: 'x'.repeat(81) },
      { captain: { id: 'nope', name: 'A' } },
      { captain: { id: c.id(4), name: '' } },
      { captain: { id: c.id(4), name: 'A', phone: '12' } },
      { me: {} },
    ]) {
      const res = await c.call('owner', 'POST', '/teams', { id: c.id(9), name: 'Bad', ...bad });
      assert.equal(res.status, 422, JSON.stringify(bad));
    }
    assert.equal(await c.count('teams', 'owner_user_id', c.uid('owner')), 1, 'nothing half made');
    // A player id of another team is not taken over.
    await c.call('owner', 'POST', `/teams/${c.TEAM}/players`, { id: c.id(5), name: 'Asha' });
    const taken = await c.call('other', 'POST', '/teams', { id: c.id(6), name: 'Lions', captain: { id: c.id(5), name: 'Asha' } });
    assert.equal(taken.body.error.code, 'ID_IN_USE');
  });

  test(`${db}: staff choose the captain from the squad`, options, async (t) => {
    const c = await setup(t, make);
    await c.call('owner', 'POST', '/teams', { id: c.TEAM, name: 'Tala' });
    await c.call('owner', 'POST', '/teams', { id: c.id(6), name: 'Lions' });
    await c.call('owner', 'POST', `/teams/${c.TEAM}/players`, { id: c.id(2), name: 'Asha' });
    await c.call('owner', 'POST', `/teams/${c.id(6)}/players`, { id: c.id(3), name: 'Ravi' });
    const patch = (user, body) => c.call(user, 'PATCH', `/teams/${c.TEAM}`, body);
    assert.equal((await patch('owner', { captainPlayerId: c.id(3) })).status, 422);
    assert.equal((await patch('other', { captainPlayerId: c.id(2) })).status, 403);
    const set = await patch('owner', { captainPlayerId: c.id(2), city: 'Mumbai' });
    assert.deepEqual([set.body.team.captainPlayerId, set.body.team.city], [c.id(2), 'Mumbai']);
    assert.equal((await patch('owner', { name: 'Tala XI' })).body.team.captainPlayerId, c.id(2), 'other changes keep it');

    // Only the captain's own link may carry the right to change the squad.
    const invite = (playerId) => c.call('owner', 'POST', `/teams/${c.TEAM}/invitations`, { role: 'captain', playerId });
    assert.equal((await invite(c.id(2))).status, 201);
    await patch('owner', { captainPlayerId: null });
    assert.equal((await invite(c.id(2))).status, 422);

    await patch('owner', { captainPlayerId: c.id(2) });
    await c.call('owner', 'DELETE', `/teams/${c.TEAM}/players/${c.id(2)}`);
    assert.equal((await c.call('owner', 'GET', `/teams/${c.TEAM}/squad`)).body.team.captainPlayerId, null);
  });

  test(`${db}: a player card shows the account behind the player, and views count once a person`, options, async (t) => {
    const c = await setup(t, make);
    for (const user of ['owner', 'asha', 'fan']) await c.call(user, 'GET', '/me');
    const { captainInvite } = (await c.call('owner', 'POST', '/teams', c.newTeam())).body;
    await c.call('asha', 'POST', `/invitations/${captainInvite.url.split('/').pop()}/accept`);
    await c.setUser(c.uid('asha'), { city: 'Nashik', avatar_url: 'https://x.example/a.jpg', cover_url: 'https://x.example/c.jpg' });

    const card = (user, player = c.id(2)) => c.call(user, 'GET', `/players/${player}/card`);
    const seen = (await card('fan')).body;
    assert.equal(seen.player.name, 'Asha');
    assert.equal(seen.team.id, c.TEAM);
    assert.deepEqual(seen.playerIds, [c.id(2)]);
    assert.deepEqual([seen.user.id, seen.user.city, seen.user.me], [c.uid('asha'), 'Nashik', false]);
    assert.deepEqual([seen.user.avatarUrl, seen.user.coverUrl, seen.galleries], ['https://x.example/a.jpg', 'https://x.example/c.jpg', []]);
    assert.equal(seen.conversationId, null);
    assert.deepEqual([seen.badges, seen.user.playingRole], [[], '']);
    await card('fan');
    await card('asha');
    await c.app.background.sweep();
    assert.equal((await card('asha')).body.views, 1, 'one person once, and not the player');
    assert.equal((await card('asha')).body.user.me, true);
    assert.equal((await card(null)).body.user, null, 'accounts are for people who are signed in');
    assert.equal((await card('fan', 'nope')).status, 404);

    // A private account shows only to the team.
    await c.setUser(c.uid('asha'), { is_private: 1 });
    assert.equal((await card('fan')).body.user, null);
    assert.equal((await card('owner')).body.user.id, c.uid('asha'));
  });

  test(`${db}: a player with an account can be written to`, options, async (t) => {
    const c = await setup(t, make);
    for (const user of ['owner', 'asha', 'fan']) await c.call(user, 'GET', '/me');
    const { captainInvite } = (await c.call('owner', 'POST', '/teams', c.newTeam())).body;
    const write = (user, player, text = 'Hello') => c.call(user, 'POST', `/players/${player}/messages`, { text, clientId: `msg-${player}-${user}` });
    assert.equal((await write('fan', c.id(2))).status, 404, 'nobody there yet');
    await c.call('asha', 'POST', `/invitations/${captainInvite.url.split('/').pop()}/accept`);
    const sent = await write('fan', c.id(2));
    assert.equal(sent.status, 201, JSON.stringify(sent.body));
    assert.ok((await c.call('fan', 'GET', `/players/${c.id(2)}/card`)).body.conversationId);
    // "Ask again" in the chat knows the account, and only accounts that play can be asked.
    assert.notEqual((await write('fan', `user:${c.uid('asha')}`)).status, 404);
    assert.equal((await write('asha', `user:${c.uid('fan')}`)).status, 404);
    assert.ok((await write('asha', c.id(2))).status >= 400, 'not to oneself');
    assert.equal((await write(null, c.id(2))).status, 401);
    assert.equal((await c.call('asha', 'POST', `/conversations/${sent.body.conversation.id}/block`)).status, 200);
    assert.equal((await write('fan', c.id(2))).status, 404);
  });

  test(`${db}: pictures go to storage and are checked before their address is used`, options, async (t) => {
    const fake = await startFakeStorage();
    t.after(() => fake.close());
    const logger = { error() {}, warn() {}, log() {} };
    const c = await setup(t, make, { storage: createMediaStorage({ env: fake.env, logger }) });
    const start = (user, body) => c.call(user, 'POST', '/pictures', { kind: 'banner', mime: 'image/jpeg', bytes: JPEG.length, ...body });
    assert.equal((await start(null)).status, 401);
    for (const bad of [{ kind: 'video' }, { kind: 'toString' }, { mime: 'image/svg+xml' }, { bytes: 0 }, { bytes: 6 * 1024 * 1024 }]) {
      assert.equal((await start('owner', bad)).status, 422, JSON.stringify(bad));
    }
    const { id: picture, uploadUrl } = (await start('owner')).body;
    const finish = (user) => c.call(user, 'POST', `/pictures/${picture}/complete`);
    assert.equal((await finish('owner')).body.error.code, 'UPLOAD_MISSING');
    assert.equal((await fetch(uploadUrl, { method: 'PUT', headers: { 'content-type': 'image/jpeg' }, body: JPEG })).status, 200);
    assert.equal((await finish('other')).status, 404);
    const { url } = (await finish('owner')).body;
    assert.equal((await finish('owner')).body.url, url, 'asking again is safe');
    assert.deepEqual(Buffer.from(await (await fetch(url)).arrayBuffer()), JPEG);
    assert.equal((await c.call('owner', 'POST', '/teams', { id: c.TEAM, name: 'Tala', logoUrl: url })).status, 201);

    // Something else under a picture's name is refused.
    const fakeOne = (await start('owner')).body;
    await fetch(fakeOne.uploadUrl, { method: 'PUT', headers: { 'content-type': 'image/jpeg' }, body: Buffer.from('<html>'.repeat(40)) });
    assert.equal((await c.call('owner', 'POST', `/pictures/${fakeOne.id}/complete`)).status, 422);

    // What was never finished goes away; the picture in use stays.
    c.advance(7 * 60 * 60 * 1000);
    await c.app.background.sweep();
    assert.equal(await c.count('pictures', 'owner_user_id', c.uid('owner')), 1);
    assert.equal(await c.count('pictures', 'id', picture), 1);
    assert.equal(fake.files.size, 1);

    for (let i = 0; i < PICTURES_PER_HOUR; i += 1) {
      await c.store.insertPicture({
        id: `p${i}${c.TEAM}`, owner_user_id: c.uid('owner'), kind: 'logo', path: 'x', mime: 'image/png', created_at: 1_800_000_000_000 + 7 * 60 * 60 * 1000,
      });
    }
    assert.equal((await start('owner')).status, 429);
  });

  test(`${db}: ready-made designs work without storage, and every file is there`, options, async (t) => {
    const c = await setup(t, make);
    const { banners, logos, canUpload } = (await c.call(null, 'GET', '/designs')).body;
    assert.equal(canUpload, false);
    assert.deepEqual([banners.length, logos.length], [DESIGNS.banner.length, DESIGNS.logo.length]);
    for (const { url } of [...banners, ...logos]) {
      const file = new URL(`../../public/designs/${url.split('/').pop()}`, import.meta.url);
      assert.ok(existsSync(file), url);
      assert.equal(readFileSync(file).subarray(8, 12).toString(), 'WEBP');
    }
    const res = await c.call('owner', 'POST', '/pictures', { kind: 'logo', mime: 'image/png', bytes: 10 });
    assert.equal(res.status, 503);
    assert.match(res.body.error.message, /select one from the gallery/);
  });
}
