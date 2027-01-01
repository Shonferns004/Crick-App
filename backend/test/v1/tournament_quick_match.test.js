import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const PASSWORD = 'correct horse battery staple';
const HASH = bcrypt.hashSync(PASSWORD, 4);

async function setup(t) {
  const store = createMemoryStore();
  const app = await startTestApp({ store, now: () => 1_800_000_000_000 });
  t.after(() => app.close());
  const tokens = {};
  const call = async (user, method, path, body) => {
    if (user && !tokens[user]) {
      store.seedUser({ id: `u_${user}`, name: user, username: user, email: `${user}@example.com`, password_hash: HASH });
      tokens[user] = (await app.request('POST', '/auth/login', { body: { email: `${user}@example.com`, password: PASSWORD } })).body.accessToken;
    }
    return app.request(method, path, { token: user ? tokens[user] : undefined, body });
  };
  const created = (await call('org', 'POST', '/tournaments', { name: 'Demo Cup' })).body.tournament;
  await call('org', 'POST', `/tournaments/${created.id}/publish`);
  const teams = [];
  for (const name of ['Alpha', 'Bravo']) teams.push((await call('org', 'POST', '/teams', { name })).body.team.id);
  return { app, store, call, id: created.id, teams };
}

test('a match started inside a tournament counts in its points table', async (t) => {
  const { store, call, id, teams } = await setup(t);
  const start = (user, body) => call(user, 'POST', `/tournaments/${id}/matches`, body);

  assert.equal((await start('guest', { teamAId: teams[0], teamBId: teams[1] })).status, 403, 'only the organiser side');
  assert.equal((await start('org', { teamAId: teams[0], teamBId: teams[0] })).status, 422);
  assert.equal((await start('org', { teamAId: teams[0], teamBId: 'nope' })).status, 422);

  const made = await start('org', { teamAId: teams[0], teamBId: teams[1], overs: 5, venue: 'Sec 9 ground' });
  assert.equal(made.status, 201, JSON.stringify(made.body));
  const matchId = made.body.match.matchId;
  assert.match(matchId, /^\d{7}$/);
  const match = await store.getMatch(matchId);
  assert.deepEqual([match.tournament_id, match.fixture_id, match.overs, match.status], [id, made.body.fixture.id, 5, 'setup']);

  // A second one goes into the same "Other matches" stage.
  const second = await start('org', { teamAId: teams[1], teamBId: teams[0] });
  assert.equal(second.status, 201);
  const stages = (await call(null, 'GET', `/tournaments/${id}/stages`)).body.items;
  assert.deepEqual(stages.map((s) => [s.name, s.format]), [['Other matches', 'manual']]);

  const table = async () => (await call(null, 'GET', `/matches/${matchId}/points-table`)).body.rows;
  assert.deepEqual((await table()).map((r) => r.played), [0, 0], 'nothing until it ends');

  // The app finishes the match and its fixture follows: Alpha won.
  store.__state.matches.find((m) => m.id === matchId).status = 'completed';
  await store.updateFixture(made.body.fixture.id, { status: 'completed', winnerTeamId: teams[0] });
  const rows = await table();
  const alpha = rows.find((r) => r.teamId === teams[0]);
  assert.deepEqual([alpha.position, alpha.played, alpha.won, alpha.points], [1, 1, 1, 2]);
});

test('a semi final gives no points, a league match does', async (t) => {
  const { store, call, id, teams } = await setup(t);
  const play = async (round) => {
    const made = await call('org', 'POST', `/tournaments/${id}/matches`, {
      teamAId: teams[0], teamBId: teams[1], overs: 5, round,
    });
    assert.equal(made.status, 201, JSON.stringify(made.body));
    store.__state.matches.find((m) => m.id === made.body.match.matchId).status = 'completed';
    await store.updateFixture(made.body.fixture.id, { status: 'completed', winnerTeamId: teams[0] });
    return made.body.match.matchId;
  };
  const played = async (matchId) =>
    (await call(null, 'GET', `/matches/${matchId}/points-table`)).body.rows.find((r) => r.teamId === teams[0])?.played ?? 0;
  assert.equal(await played(await play('Semi Final 1')), 0);
  assert.equal(await played(await play('League Matches')), 1);
  assert.equal(await played(await play('Warm up Match')), 1);
  assert.equal(await played(await play('Super Six')), 2);
});

test('the shared page says why play has stopped', async (t) => {
  const { store, call, id, teams } = await setup(t);
  const made = await call('org', 'POST', `/tournaments/${id}/matches`, { teamAId: teams[0], teamBId: teams[1], overs: 5 });
  const matchId = made.body.match.matchId;
  const match = store.__state.matches.find((m) => m.id === matchId);
  Object.assign(match, { status: 'live', details: { break: 'Rain' } });
  assert.equal((await call(null, 'GET', `/matches/${matchId}/score`)).body.statusText, 'Rain');
});
