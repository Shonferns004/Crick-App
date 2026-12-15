import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import jwt from 'jsonwebtoken';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);

async function bootstrap() {
  const store = createMemoryStore();
  const alice = store.seedUser({
    id: 'u_alice',
    name: 'Alice',
    username: 'alice',
    email: 'alice@example.com',
    password_hash: PASSWORD_HASH,
    role: 'player',
  });
  const bob = store.seedUser({
    id: 'u_bob',
    name: 'Bob',
    username: 'bob',
    email: 'bob@example.com',
    password_hash: PASSWORD_HASH,
    role: 'player',
  });
  const admin = store.seedUser({
    id: 'u_admin',
    name: 'Admin',
    username: 'admin_user',
    email: 'admin@example.com',
    password_hash: PASSWORD_HASH,
    role: 'admin',
  });
  store.seedTeam({ id: 't_legacy', name: 'Legacy XI', short_name: 'LXI', owner_user_id: null });
  store.seedPlayer({ id: 'pl_1', name: 'Kabir', role: 'batter', team_id: 't_legacy' });
  store.seedTournament({
    id: 'tr_alice',
    name: 'Alice Cup',
    organiser_name: 'Alice',
    organiser_email: 'alice@example.com',
    organiser_number: '919111111111',
    created_by: 'u_alice',
  });
  store.seedTournament({
    id: 'tr_legacy',
    name: 'Legacy Cup',
    organiser_name: 'Old Organiser',
    organiser_email: 'old@example.com',
    organiser_number: '919222222222',
    created_by: null,
  });
  store.seedMatch({
    id: '4821937',
    team_a_id: 't_legacy',
    team_b_id: 't_other',
    status: 'live',
    created_by: 'u_alice',
  });
  store.seedTeam({ id: 't_other', name: 'Other XI', short_name: 'OXI', owner_user_id: 'u_bob' });

  const app = await startTestApp({ store });
  const login = async (email) => {
    const res = await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } });
    assert.equal(res.status, 200, JSON.stringify(res.body));
    return res.body;
  };
  return { store, app, alice, bob, admin, login };
}

test('health and ready endpoints respond', async () => {
  const { app } = await bootstrap();
  const health = await app.request('GET', '/health');
  assert.equal(health.status, 200);
  assert.equal(health.body.ok, true);
  assert.equal(health.body.version, 'v1');
  assert.ok(health.headers.get('x-request-id'));
  const ready = await app.request('GET', '/ready');
  assert.equal(ready.status, 200);
  assert.equal(ready.body.db, true);
  await app.close();
});

test('login, me and error envelope', async () => {
  const { app, login } = await bootstrap();

  const wrong = await app.request('POST', '/auth/login', {
    body: { email: 'alice@example.com', password: 'wrong password' },
  });
  assert.equal(wrong.status, 401);
  assert.equal(wrong.body.error.code, 'UNAUTHENTICATED');
  assert.ok(wrong.body.error.requestId);
  assert.equal(wrong.body.error.details, null);

  const unknown = await app.request('POST', '/auth/login', {
    body: { email: 'nobody@example.com', password: PASSWORD },
  });
  assert.equal(unknown.status, 401);
  assert.equal(unknown.body.error.message, 'Invalid email or password');

  const tokens = await login('alice@example.com');
  assert.ok(tokens.accessToken && tokens.refreshToken);
  assert.equal(tokens.expiresIn, 900);
  assert.equal(tokens.user.email, 'alice@example.com');
  assert.ok(!('password_hash' in tokens.user));

  const me = await app.request('GET', '/me', { token: tokens.accessToken });
  assert.equal(me.status, 200);
  assert.equal(me.body.user.id, 'u_alice');
  assert.equal(me.body.user.username, 'alice');

  // No token → 401; legacy (typ-less) token → 401 on v1.
  const anon = await app.request('GET', '/me');
  assert.equal(anon.status, 401);
  const legacy = jwt.sign({ sub: 'u_alice', name: 'Alice', role: 'player' }, app.secret, {
    expiresIn: '30d',
  });
  const legacyRes = await app.request('GET', '/me', { token: legacy });
  assert.equal(legacyRes.status, 401);

  const missing = await app.request('GET', '/does-not-exist');
  assert.equal(missing.status, 404);
  assert.equal(missing.body.error.code, 'NOT_FOUND');
  assert.ok(missing.body.error.requestId);

  await app.close();
});

test('refresh rotation, reuse detection and session management', async () => {
  const { app, login } = await bootstrap();
  const first = await login('alice@example.com');
  const rotated = await app.request('POST', '/auth/refresh', {
    body: { refreshToken: first.refreshToken },
  });
  assert.equal(rotated.status, 200);
  assert.notEqual(rotated.body.refreshToken, first.refreshToken);

  const me = await app.request('GET', '/me', { token: rotated.body.accessToken });
  assert.equal(me.status, 200);

  const sessions = await app.request('GET', '/auth/sessions', { token: rotated.body.accessToken });
  assert.equal(sessions.status, 200);
  assert.equal(sessions.body.items.length, 2);
  const current = sessions.body.items.find((s) => s.current);
  assert.equal(current.id, rotated.body.session.id);
  assert.ok(sessions.body.items.every((s) => !('refresh_hash' in s)));

  // Reusing the old refresh token revokes the family.
  const reuse = await app.request('POST', '/auth/refresh', {
    body: { refreshToken: first.refreshToken },
  });
  assert.equal(reuse.status, 401);
  const afterReuse = await app.request('POST', '/auth/refresh', {
    body: { refreshToken: rotated.body.refreshToken },
  });
  assert.equal(afterReuse.status, 401);

  // Fresh login → revoke one session by id, then logout-all.
  const s1 = await login('alice@example.com');
  const s2 = await login('alice@example.com');
  const del = await app.request('DELETE', `/auth/sessions/${s2.session.id}`, {
    token: s1.accessToken,
  });
  assert.equal(del.status, 200);
  const deadRefresh = await app.request('POST', '/auth/refresh', {
    body: { refreshToken: s2.refreshToken },
  });
  assert.equal(deadRefresh.status, 401);

  const bob = await login('bob@example.com');
  const cross = await app.request('DELETE', `/auth/sessions/${bob.session.id}`, {
    token: s1.accessToken,
  });
  assert.equal(cross.status, 404);

  const all = await app.request('POST', '/auth/logout-all', { token: s1.accessToken });
  assert.equal(all.status, 200);
  assert.ok(all.body.revoked >= 1);
  const afterAll = await app.request('POST', '/auth/refresh', {
    body: { refreshToken: s1.refreshToken },
  });
  assert.equal(afterAll.status, 401);

  await app.close();
});

test('me updates validate input and enforce username uniqueness', async () => {
  const { app, login } = await bootstrap();
  const alice = await login('alice@example.com');
  const bob = await login('bob@example.com');

  const taken = await app.request('PATCH', '/me', {
    token: bob.accessToken,
    body: { username: 'ALICE' },
  });
  assert.equal(taken.status, 409);
  assert.equal(taken.body.error.code, 'USERNAME_TAKEN');

  const invalid = await app.request('PATCH', '/me', {
    token: bob.accessToken,
    body: { username: 'bad name!' },
  });
  assert.equal(invalid.status, 422);
  assert.equal(invalid.body.error.code, 'VALIDATION_FAILED');

  const updated = await app.request('PATCH', '/me', {
    token: bob.accessToken,
    body: { bio: 'Left-arm spinner', city: 'Pune', username: 'bob_cricket' },
  });
  assert.equal(updated.status, 200);
  assert.equal(updated.body.user.bio, 'Left-arm spinner');
  assert.equal(updated.body.user.username, 'bob_cricket');

  const aliceMe = await app.request('GET', '/me', { token: alice.accessToken });
  assert.equal(aliceMe.body.user.id, 'u_alice');
  await app.close();
});

test('teams: ownership policy blocks cross-account access, public view is safe', async () => {
  const { app, login } = await bootstrap();
  const alice = await login('alice@example.com');
  const bob = await login('bob@example.com');
  const admin = await login('admin@example.com');

  const anonCreate = await app.request('POST', '/teams', { body: { name: 'Nope FC' } });
  assert.equal(anonCreate.status, 401);

  const created = await app.request('POST', '/teams', {
    token: alice.accessToken,
    body: { name: 'Pune Panthers', shortName: 'pp', color: 0x1f6feb },
  });
  assert.equal(created.status, 201);
  const team = created.body.team;
  assert.equal(team.ownerUserId, 'u_alice');
  assert.equal(team.shortName, 'PP');

  // Bob cannot modify or delete Alice's team.
  const patchByBob = await app.request('PATCH', `/teams/${team.id}`, {
    token: bob.accessToken,
    body: { name: 'Hijacked' },
  });
  assert.equal(patchByBob.status, 403);
  assert.equal(patchByBob.body.error.code, 'FORBIDDEN');
  const deleteByBob = await app.request('DELETE', `/teams/${team.id}`, { token: bob.accessToken });
  assert.equal(deleteByBob.status, 403);

  // Owner can.
  const patched = await app.request('PATCH', `/teams/${team.id}`, {
    token: alice.accessToken,
    body: { name: 'Pune Panthers A', shortName: 'PPA', color: 7 },
  });
  assert.equal(patched.status, 200);
  assert.equal(patched.body.team.name, 'Pune Panthers A');
  assert.equal(patched.body.team.ownerUserId, 'u_alice');

  // Public read hides owner id and exposes only safe player fields.
  const pub = await app.request('GET', `/teams/${team.id}`);
  assert.equal(pub.status, 200);
  assert.equal(pub.body.team.name, 'Pune Panthers A');
  assert.ok(!('ownerUserId' in pub.body.team));
  assert.ok(!('owner_user_id' in pub.body.team));
  const legacyPub = await app.request('GET', '/teams/t_legacy');
  assert.deepEqual(legacyPub.body.team.players, [{ id: 'pl_1', name: 'Kabir', role: 'batter', teamId: 't_legacy' }]);

  // Legacy unowned team is admin-only.
  const legacyByAlice = await app.request('PATCH', '/teams/t_legacy', {
    token: alice.accessToken,
    body: { name: 'Taken over' },
  });
  assert.equal(legacyByAlice.status, 403);
  const legacyByAdmin = await app.request('PATCH', '/teams/t_legacy', {
    token: admin.accessToken,
    body: { name: 'Legacy XI (admin)' },
  });
  assert.equal(legacyByAdmin.status, 200);

  // /me/teams lists only owned teams.
  const mine = await app.request('GET', '/me/teams', { token: alice.accessToken });
  assert.equal(mine.status, 200);
  assert.ok(mine.body.items.some((t) => t.id === team.id));
  const bobMine = await app.request('GET', '/me/teams', { token: bob.accessToken });
  assert.ok(!bobMine.body.items.some((t) => t.id === team.id));

  // Deleting a team detaches its players (no FK orphan).
  const del = await app.request('DELETE', '/teams/t_legacy', { token: admin.accessToken });
  assert.equal(del.status, 200);
  const player = await app.request('GET', '/players/pl_1');
  assert.equal(player.status, 200);
  assert.equal(player.body.player.teamId, null);

  await app.close();
});

test('idempotency keys replay the same response and reject mismatched bodies', async () => {
  const { app, login } = await bootstrap();
  const alice = await login('alice@example.com');
  const key = 'team-create-0001';

  const first = await app.request('POST', '/teams', {
    token: alice.accessToken,
    headers: { 'idempotency-key': key },
    body: { name: 'Idempotent XI' },
  });
  assert.equal(first.status, 201);
  assert.equal(first.headers.get('idempotency-replayed'), 'false');

  const replay = await app.request('POST', '/teams', {
    token: alice.accessToken,
    headers: { 'idempotency-key': key },
    body: { name: 'Idempotent XI' },
  });
  assert.equal(replay.status, 201);
  assert.equal(replay.headers.get('idempotency-replayed'), 'true');
  assert.equal(replay.body.team.id, first.body.team.id);

  const teams = await app.request('GET', '/teams');
  assert.equal(teams.body.items.filter((t) => t.name === 'Idempotent XI').length, 1);

  const mismatch = await app.request('POST', '/teams', {
    token: alice.accessToken,
    headers: { 'idempotency-key': key },
    body: { name: 'Different XI' },
  });
  assert.equal(mismatch.status, 409);
  assert.equal(mismatch.body.error.code, 'IDEMPOTENCY_MISMATCH');

  const badKey = await app.request('POST', '/teams', {
    token: alice.accessToken,
    headers: { 'idempotency-key': 'short' },
    body: { name: 'Whatever XI' },
  });
  assert.equal(badKey.status, 400);

  // Same key from another user does not collide (scope includes user).
  const bob = await login('bob@example.com');
  const bobSameKey = await app.request('POST', '/teams', {
    token: bob.accessToken,
    headers: { 'idempotency-key': key },
    body: { name: 'Bob XI' },
  });
  assert.equal(bobSameKey.status, 201);
  assert.notEqual(bobSameKey.body.team.id, first.body.team.id);

  await app.close();
});

test('tournaments: public projection hides contact info, organiser policy enforced', async () => {
  const { app, login } = await bootstrap();
  const alice = await login('alice@example.com');
  const bob = await login('bob@example.com');
  const admin = await login('admin@example.com');

  const list = await app.request('GET', '/tournaments');
  assert.equal(list.status, 200);
  const aliceCup = list.body.items.find((t) => t.id === 'tr_alice');
  assert.ok(aliceCup);
  const serialized = JSON.stringify(list.body);
  assert.ok(!serialized.includes('alice@example.com'));
  assert.ok(!serialized.includes('919111111111'));
  assert.ok(!serialized.includes('Old Organiser'));
  assert.ok(!serialized.includes('organiserEmail'));

  const detail = await app.request('GET', '/tournaments/tr_alice');
  assert.equal(detail.status, 200);
  assert.ok(!('organiserEmail' in detail.body.tournament));
  assert.ok(!('organiserNumber' in detail.body.tournament));

  const byBob = await app.request('PATCH', '/tournaments/tr_alice', {
    token: bob.accessToken,
    body: { name: 'Bob Cup' },
  });
  assert.equal(byBob.status, 403);

  const byAlice = await app.request('PATCH', '/tournaments/tr_alice', {
    token: alice.accessToken,
    body: { name: 'Alice Cup 2027', city: 'Mumbai' },
  });
  assert.equal(byAlice.status, 200);
  assert.equal(byAlice.body.tournament.name, 'Alice Cup 2027');
  assert.equal(byAlice.body.tournament.organiserEmail, 'alice@example.com');

  // Legacy untracked tournament is admin-only.
  const legacyByAlice = await app.request('PATCH', '/tournaments/tr_legacy', {
    token: alice.accessToken,
    body: { city: 'Delhi' },
  });
  assert.equal(legacyByAlice.status, 403);
  const legacyByAdmin = await app.request('PATCH', '/tournaments/tr_legacy', {
    token: admin.accessToken,
    body: { city: 'Delhi' },
  });
  assert.equal(legacyByAdmin.status, 200);

  const delByBob = await app.request('DELETE', '/tournaments/tr_alice', { token: bob.accessToken });
  assert.equal(delByBob.status, 403);
  const delByAlice = await app.request('DELETE', '/tournaments/tr_alice', { token: alice.accessToken });
  assert.equal(delByAlice.status, 200);
  const gone = await app.request('GET', '/tournaments/tr_alice');
  assert.equal(gone.status, 404);

  await app.close();
});

test('public match projection is safe and audit rows are written', async () => {
  const { app, store, login } = await bootstrap();
  const alice = await login('alice@example.com');

  const match = await app.request('GET', '/matches/4821937');
  assert.equal(match.status, 200);
  assert.equal(match.body.match.matchId, '4821937');
  assert.equal(match.body.match.teamA.name, 'Legacy XI');
  assert.equal(match.body.match.teamB.name, 'Other XI');
  assert.ok(!JSON.stringify(match.body).includes('created_by'));
  assert.ok(!JSON.stringify(match.body).includes('u_alice'));

  await app.request('POST', '/teams', { token: alice.accessToken, body: { name: 'Audit XI' } });
  const actions = store.__state.audits.map((a) => a.action);
  assert.ok(actions.includes('auth.login'));
  assert.ok(actions.includes('team.created'));
  const teamAudit = store.__state.audits.find((a) => a.action === 'team.created');
  assert.equal(teamAudit.actor_user_id, 'u_alice');
  assert.ok(teamAudit.ip_hash && teamAudit.ip_hash.length === 64);

  await app.close();
});
