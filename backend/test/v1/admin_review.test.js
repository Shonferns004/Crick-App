import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';
import { createAdminAccount } from '../../src/v1/admin.js';
import { hotp } from '../../src/v1/totp.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);
const ADMIN_PASSWORD = 'admin-password-12345';

test('admin tournaments review: list, registrations with rosters, approve with capacity, waitlist, reject', async (tctx) => {
  const store = createMemoryStore();
  for (const [id, name, username] of [
    ['u_alice', 'Alice', 'alice'],
    ['u_bob', 'Bob', 'bob'],
    ['u_carol', 'Carol', 'carol'],
  ]) {
    store.seedUser({ id, name, username, email: `${username}@example.com`, password_hash: PASSWORD_HASH });
  }
  let clock = 1_800_000_000_000;
  const app = await startTestApp({ store, now: () => clock });
  tctx.after(() => app.close());
  const admin = await createAdminAccount({
    store,
    env: app.env,
    username: 'root_admin',
    password: ADMIN_PASSWORD,
    now: () => clock,
  });
  const login = async (email) => (await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } })).body;
  const alice = await login('alice@example.com');
  const bob = await login('bob@example.com');
  const carol = await login('carol@example.com');
  const totp = () => hotp(admin.totpSecret, Math.floor(clock / 30000), 6);
  const adminLogin = await app.request('POST', '/admin/auth/login', {
    body: { username: 'root_admin', password: ADMIN_PASSWORD, totp: totp() },
  });
  assert.equal(adminLogin.status, 200, JSON.stringify(adminLogin.body));
  const adminToken = adminLogin.body.accessToken;

  const makeTeam = async (token, name, short, prefix) => {
    const res = await app.request('POST', '/teams', { token, body: { name, shortName: short } });
    assert.equal(res.status, 201, JSON.stringify(res.body));
    const team = res.body.team;
    for (const suffix of ['1', '2']) {
      const p = await app.request('POST', `/teams/${team.id}/players`, {
        token,
        body: { name: `${name} ${suffix}`, role: 'batter' },
      });
      assert.equal(p.status, 201);
    }
    return team;
  };
  const teamA = await makeTeam(alice.accessToken, 'Alpha XI', 'ALP', 'pa');
  const teamB = await makeTeam(bob.accessToken, 'Bravo XI', 'BRV', 'pb');
  const teamC = await makeTeam(carol.accessToken, 'Charlie XI', 'CHR', 'pc');

  const t = (
    await app.request('POST', '/tournaments', {
      token: alice.accessToken,
      body: { name: 'Admin Review Cup', city: 'Pune', capacity: 1 },
    })
  ).body.tournament;
  await app.request('POST', `/tournaments/${t.id}/publish`, { token: alice.accessToken });
  await app.request('POST', `/tournaments/${t.id}/registration/open`, { token: alice.accessToken });
  const regA = (
    await app.request('POST', `/tournaments/${t.id}/registrations`, { token: alice.accessToken, body: { teamId: teamA.id } })
  ).body.registration;
  const regB = (
    await app.request('POST', `/tournaments/${t.id}/registrations`, { token: bob.accessToken, body: { teamId: teamB.id } })
  ).body.registration;
  const regC = (
    await app.request('POST', `/tournaments/${t.id}/registrations`, { token: carol.accessToken, body: { teamId: teamC.id } })
  ).body.registration;

  // Regular user tokens are rejected by admin endpoints.
  const denied = await app.request('GET', '/admin/tournaments', { token: alice.accessToken });
  assert.equal(denied.status, 401);

  const list = await app.request('GET', '/admin/tournaments', { token: adminToken });
  assert.equal(list.status, 200);
  const row = list.body.items.find((x) => x.id === t.id);
  assert.ok(row);
  assert.equal(row.state, 'published');
  assert.equal(row.registrationState, 'open');
  assert.equal(row.ownerUserId, 'u_alice');

  const regs = await app.request('GET', `/admin/tournaments/${t.id}/registrations`, { token: adminToken });
  assert.equal(regs.status, 200);
  assert.equal(regs.body.items.length, 3);
  assert.equal(regs.body.tournament.capacity, 1);
  const regRow = regs.body.items.find((x) => x.id === regA.id);
  assert.equal(regRow.teamName, 'Alpha XI');
  assert.equal(regRow.roster.length, 2);

  const missingTournament = await app.request('GET', '/admin/tournaments/nope/registrations', { token: adminToken });
  assert.equal(missingTournament.status, 404);
  const badStatus = await app.request('PATCH', `/admin/tournaments/${t.id}/registrations/${regA.id}`, {
    token: adminToken,
    body: { status: 'withdrawn' },
  });
  assert.equal(badStatus.status, 422);

  // Approve Bob, then approving Alice fails capacity (capacity = 1).
  const approved = await app.request('PATCH', `/admin/tournaments/${t.id}/registrations/${regB.id}`, {
    token: adminToken,
    body: { status: 'approved' },
  });
  assert.equal(approved.status, 200, JSON.stringify(approved.body));
  assert.equal(approved.body.registration.status, 'approved');
  const full = await app.request('PATCH', `/admin/tournaments/${t.id}/registrations/${regA.id}`, {
    token: adminToken,
    body: { status: 'approved' },
  });
  assert.equal(full.status, 409);
  assert.equal(full.body.error.code, 'CAPACITY_FULL');

  // Waitlist then reject paths.
  const waitlisted = await app.request('PATCH', `/admin/tournaments/${t.id}/registrations/${regA.id}`, {
    token: adminToken,
    body: { status: 'waitlisted' },
  });
  assert.equal(waitlisted.status, 200);
  assert.equal(waitlisted.body.registration.status, 'waitlisted');
  const rejected = await app.request('PATCH', `/admin/tournaments/${t.id}/registrations/${regC.id}`, {
    token: adminToken,
    body: { status: 'rejected' },
  });
  assert.equal(rejected.status, 200);
  assert.equal(rejected.body.registration.status, 'rejected');
  const rejectAgain = await app.request('PATCH', `/admin/tournaments/${t.id}/registrations/${regC.id}`, {
    token: adminToken,
    body: { status: 'rejected' },
  });
  assert.equal(rejectAgain.status, 409);
  assert.equal(rejectAgain.body.error.code, 'NOT_REVIEWABLE');
  const waitlistApproved = await app.request('PATCH', `/admin/tournaments/${t.id}/registrations/${regB.id}`, {
    token: adminToken,
    body: { status: 'waitlisted' },
  });
  assert.equal(waitlistApproved.status, 409, 'an approved registration cannot be waitlisted');

  const actions = store.__state.audits.map((a) => a.action);
  assert.ok(actions.includes('admin.registration_approved'));
  assert.ok(actions.includes('admin.registration_waitlisted'));
  assert.ok(actions.includes('admin.registration_rejected'));
});
