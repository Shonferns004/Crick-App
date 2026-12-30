import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);

async function setup(t) {
  const store = createMemoryStore();
  for (const [id, name, username] of [
    ['u_alice', 'Alice', 'alice'],
    ['u_bob', 'Bob', 'bob'],
  ]) {
    store.seedUser({ id, name, username, email: `${username}@example.com`, password_hash: PASSWORD_HASH });
  }
  const app = await startTestApp({ store, now: () => 1_700_000_000_000 });
  t.after(() => app.close());
  const login = async (email) => {
    const res = await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } });
    assert.equal(res.status, 200, JSON.stringify(res.body));
    return res.body.accessToken;
  };
  return { store, app, login };
}

async function cup(app, token, body = {}) {
  const created = await app.request('POST', '/tournaments', {
    token,
    body: { name: 'Manual Cup', city: 'Mumbai', ground: 'Oval | Azad Maidan', ...body },
  });
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const t = created.body.tournament;
  const published = await app.request('POST', `/tournaments/${t.id}/publish`, { token });
  assert.equal(published.status, 200, JSON.stringify(published.body));
  return t;
}

test('the organiser adds a team by hand and it is approved at once', async (tctx) => {
  const { app, login } = await setup(tctx);
  const alice = await login('alice@example.com');
  const t = await cup(app, alice);

  const added = await app.request('POST', `/tournaments/${t.id}/teams/manual`, {
    token: alice,
    body: {
      id: 't_manual_0123456789ab',
      name: 'Street Kings',
      players: [{ name: 'Ravi' }, { name: 'Sameer', role: 'bowler' }, { name: 'Ali' }],
    },
  });
  assert.equal(added.status, 201, JSON.stringify(added.body));
  const reg = added.body.registration;
  assert.equal(reg.status, 'approved');
  assert.equal(reg.playersRequired, false);
  assert.equal(reg.team.name, 'Street Kings');
  assert.equal(reg.team.shortName, 'STR');
  assert.deepEqual(reg.roster.map((p) => p.name).sort(), ['Ali', 'Ravi', 'Sameer']);

  // It shows with the tournament's teams, without any player account.
  const teams = await app.request('GET', `/tournaments/${t.id}/teams`);
  assert.equal(teams.status, 200);
  assert.equal(teams.body.items.length, 1);

  // The same request again (a lost answer) adds nothing twice.
  const again = await app.request('POST', `/tournaments/${t.id}/teams/manual`, {
    token: alice,
    body: { id: 't_manual_0123456789ab', name: 'Street Kings', players: [{ name: 'Ravi' }, { name: 'Sameer' }] },
  });
  assert.equal(again.status, 200, JSON.stringify(again.body));
  assert.equal(again.body.created, false);
  assert.equal(again.body.registration.id, reg.id);
  const after = await app.request('GET', `/tournaments/${t.id}/teams`);
  assert.equal(after.body.items.length, 1);
});

test('only the organiser can add a team by hand, with at least 2 players', async (tctx) => {
  const { app, login } = await setup(tctx);
  const alice = await login('alice@example.com');
  const bob = await login('bob@example.com');
  const t = await cup(app, alice);

  const stranger = await app.request('POST', `/tournaments/${t.id}/teams/manual`, {
    token: bob,
    body: { name: 'Bob XI', players: [{ name: 'A' }, { name: 'B' }] },
  });
  assert.equal(stranger.status, 403, JSON.stringify(stranger.body));

  const tooFew = await app.request('POST', `/tournaments/${t.id}/teams/manual`, {
    token: alice,
    body: { name: 'Solo XI', players: [{ name: 'Only one' }] },
  });
  assert.equal(tooFew.status, 422, JSON.stringify(tooFew.body));

  const noName = await app.request('POST', `/tournaments/${t.id}/teams/manual`, {
    token: alice,
    body: { name: 'Blank XI', players: [{ name: 'A' }, { name: '' }] },
  });
  assert.equal(noName.status, 422, JSON.stringify(noName.body));
});

test('a full tournament takes no team by hand', async (tctx) => {
  const { app, login } = await setup(tctx);
  const alice = await login('alice@example.com');
  const t = await cup(app, alice, { teamTarget: 1 });

  const first = await app.request('POST', `/tournaments/${t.id}/teams/manual`, {
    token: alice,
    body: { name: 'First XI', players: [{ name: 'A' }, { name: 'B' }] },
  });
  assert.equal(first.status, 201, JSON.stringify(first.body));
  const second = await app.request('POST', `/tournaments/${t.id}/teams/manual`, {
    token: alice,
    body: { name: 'Second XI', players: [{ name: 'C' }, { name: 'D' }] },
  });
  assert.equal(second.status, 409, JSON.stringify(second.body));
  assert.equal(second.body.error.code, 'CAPACITY_FULL');
});
