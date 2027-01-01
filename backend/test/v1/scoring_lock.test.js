import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);

async function setup(tctx) {
  const store = createMemoryStore();
  for (const id of ['org', 'raj', 'cap', 'solo']) {
    store.seedUser({ id: `u_${id}`, name: id[0].toUpperCase() + id.slice(1), username: id, email: `${id}@example.com`, password_hash: PASSWORD_HASH });
  }
  store.seedTournament({ id: 'cup', owner_user_id: 'u_org', created_by: 'u_org' });
  store.__state.tournamentMembers.push(
    { id: 'm1', tournament_id: 'cup', user_id: 'u_raj', role: 'scorer', status: 'active' },
    { id: 'm2', tournament_id: 'cup', user_id: 'u_cap', role: 'captain', status: 'active' },
  );
  // Raj started the tournament match; Solo plays a friendly; nobody owns the old one.
  store.seedMatch({ id: 'cupmatch', status: 'live', tournament_id: 'cup', created_by: 'u_raj' });
  store.seedMatch({ id: 'friendly', status: 'live', created_by: 'u_solo' });
  store.seedMatch({ id: 'old', status: 'live' });
  store.seedMatch({ id: 'done', status: 'completed', created_by: 'u_solo' });
  const clock = { at: 1_800_000_000_000 };
  const app = await startTestApp({ store, now: () => clock.at });
  tctx.after(() => app.close());
  const tokens = {};
  for (const id of ['org', 'raj', 'cap', 'solo']) {
    tokens[id] = (await app.request('POST', '/auth/login', { body: { email: `${id}@example.com`, password: PASSWORD } })).body.accessToken;
  }
  const lease = (who, match, deviceId, takeOver) =>
    app.request('POST', `/matches/${match}/lease`, { token: tokens[who], body: { deviceId, takeOver } });
  return { app, tokens, lease, clock, store };
}

test('only the organiser, their scorers or the creator can start scoring', async (tctx) => {
  const { app, tokens, lease } = await setup(tctx);
  const status = async (who, match) => (await lease(who, match, `${who}-phone`)).status;
  assert.equal(await status('cap', 'cupmatch'), 403);
  assert.equal(await status('solo', 'cupmatch'), 403);
  assert.equal(await status('org', 'friendly'), 403);
  assert.equal(await status('solo', 'friendly'), 200);
  for (const who of ['org', 'raj', 'cap', 'solo']) assert.equal(await status(who, 'old'), 403);
  assert.equal((await lease('solo', 'done', 'solo-phone')).body.error.code, 'MATCH_FINISHED');
  assert.equal((await app.request('POST', '/matches/friendly/lease', { body: {} })).status, 401);

  const mine = async (who) => (await app.request('GET', '/me/scoring', { token: tokens[who] })).body.matchIds;
  assert.deepEqual(await mine('org'), ['cupmatch']);
  assert.deepEqual(await mine('raj'), ['cupmatch']);
  assert.deepEqual(await mine('cap'), []);
  assert.deepEqual(await mine('solo'), ['friendly']);
});

test('one phone scores at a time; the organiser can take over, a scorer cannot', async (tctx) => {
  const { lease, clock } = await setup(tctx);
  const first = await lease('raj', 'cupmatch', 'raj-phone');
  assert.equal(first.status, 200);
  assert.equal(first.body.lease.epoch, 1);
  assert.equal(first.body.resumed, false);
  assert.equal((await lease('raj', 'cupmatch', 'raj-phone')).body.resumed, true);

  const held = await lease('org', 'cupmatch', 'org-phone');
  assert.equal(held.status, 409);
  assert.equal(held.body.error.message, 'Raj is scoring this match.');
  assert.equal(held.body.error.details.canTakeOver, true);

  // The same account on a second phone is asked too, and may move the match.
  const second = await lease('raj', 'cupmatch', 'raj-tablet');
  assert.equal(second.status, 409);
  assert.equal(second.body.error.message, 'You are scoring this match on another phone.');
  assert.equal(second.body.error.details.canTakeOver, true);

  const taken = await lease('org', 'cupmatch', 'org-phone', true);
  assert.equal(taken.status, 200);
  assert.equal(taken.body.lease.epoch, 2);

  const back = await lease('raj', 'cupmatch', 'raj-phone', true);
  assert.equal(back.status, 409);
  assert.equal(back.body.error.details.canTakeOver, false);

  // Five quiet minutes later another allowed scorer may start.
  clock.at += 5 * 60_000 + 1;
  const later = await lease('raj', 'cupmatch', 'raj-phone');
  assert.equal(later.status, 200);
  assert.equal(later.body.lease.epoch, 3);
  assert.equal(later.body.resumed, false);
});

test('a scorer who is removed cannot score any more', async (tctx) => {
  const { lease, store } = await setup(tctx);
  store.__state.tournamentMembers[0].status = 'removed';
  assert.equal((await lease('raj', 'cupmatch', 'raj-phone')).status, 403);
});

test('a match scored in the admin panel says so, and its organiser can take it back', async (tctx) => {
  const { lease, store, clock } = await setup(tctx);
  await lease('raj', 'cupmatch', 'raj-phone');
  Object.assign(store.__state.scoreLeases.cupmatch, { device_id: 'console', epoch: 2, lease_expires_at: clock.at + 60_000 });
  const held = await lease('raj', 'cupmatch', 'raj-phone');
  assert.equal(held.status, 409);
  assert.equal(held.body.error.message, 'This match is being scored from the admin panel.');
  assert.equal(held.body.error.details.canTakeOver, true);
  const back = await lease('raj', 'cupmatch', 'raj-phone', true);
  assert.equal(back.body.lease.epoch, 3);
  assert.equal(back.body.resumed, false, 'the phone loads the balls of the panel first');
});

test('the scorer hands the match to somebody who scans their code', async (tctx) => {
  const { app, tokens, lease, clock } = await setup(tctx);
  await lease('solo', 'friendly', 'solo-phone');
  const post = (who, path, body = {}) => app.request('POST', `/matches/friendly/${path}`, { token: tokens[who], body });

  assert.equal((await post('raj', 'scorer-code')).status, 403, 'a stranger gets no code');
  const made = await post('solo', 'scorer-code');
  assert.equal(made.status, 200);
  assert.match(made.body.url, /\/m\/friendly\?scorer=/);

  assert.equal((await post('raj', 'scorer-code/accept', { code: 'zz.zz' })).status, 410);
  assert.equal(
    (await app.request('POST', '/matches/cupmatch/scorer-code/accept', { token: tokens.cap, body: { code: made.body.code } })).status,
    410,
    'the code is for one match',
  );
  assert.equal((await post('raj', 'scorer-code/accept', { code: made.body.code })).status, 200);
  assert.deepEqual((await app.request('GET', '/me/scoring', { token: tokens.raj })).body.matchIds.sort(), ['cupmatch', 'friendly']);

  const held = await lease('raj', 'friendly', 'raj-phone');
  assert.equal(held.status, 409);
  assert.equal(held.body.error.details.canTakeOver, true);
  assert.equal((await lease('raj', 'friendly', 'raj-phone', true)).status, 200);
  // The person who made the match can take it back.
  assert.equal((await lease('solo', 'friendly', 'solo-phone', true)).status, 200);

  clock.at += 11 * 60_000;
  assert.equal((await post('cap', 'scorer-code/accept', { code: made.body.code })).body.error.code, 'CODE_EXPIRED');
});

test('the scorer picks the next one by email or from a team', async (tctx) => {
  const { app, tokens, lease, store } = await setup(tctx);
  store.__state.teamMemberships.push({ id: 'tm', team_id: 't', player_id: 'p9', user_id: 'u_cap', state: 'active' });
  const ask = (who, body) => app.request('POST', '/matches/friendly/scorers', { token: tokens[who], body });
  assert.equal((await ask('raj', { contact: 'cap@example.com' })).status, 403);
  assert.equal((await ask('solo', { contact: 'nobody@example.com' })).body.error.code, 'NOT_ON_APP');
  assert.equal((await ask('solo', { contact: 'solo@example.com' })).status, 422);
  assert.equal((await ask('solo', { contact: 'hello' })).status, 422);

  const picked = await ask('solo', { contact: 'RAJ@example.com' });
  assert.deepEqual([picked.status, picked.body.user.name], [201, 'Raj']);
  assert.equal((await ask('solo', { contact: 'raj@example.com' })).status, 200);
  assert.equal((await ask('solo', { playerId: 'p9' })).body.user.id, 'u_cap');
  assert.equal((await lease('cap', 'friendly', 'cap-phone')).status, 200);

  const done = await app.request('POST', '/matches/done/scorers', { token: tokens.solo, body: { contact: 'raj@example.com' } });
  assert.equal(done.body.error.code, 'MATCH_FINISHED');
});
