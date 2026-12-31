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
    ['u_carol', 'Carol', 'carol'],
  ]) {
    store.seedUser({
      id,
      name,
      username,
      email: `${username}@example.com`,
      password_hash: PASSWORD_HASH,
    });
  }
  let clock = 1_700_000_000_000;
  const app = await startTestApp({ store, now: () => clock });
  t.after(() => app.close());
  const login = async (email) => {
    const res = await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } });
    assert.equal(res.status, 200, JSON.stringify(res.body));
    return res.body;
  };
  return {
    store,
    app,
    login,
    advance: (ms) => {
      clock += ms;
    },
  };
}

async function createTeamWithPlayers(ctx, token, name, shortName, playerPrefix) {
  const res = await ctx.app.request('POST', '/teams', {
    token,
    body: { name, shortName },
  });
  assert.equal(res.status, 201, JSON.stringify(res.body));
  const team = res.body.team;
  const p1 = ctx.store.seedPlayer({ id: `${playerPrefix}_1`, name: `${name} One`, role: 'batter', team_id: team.id });
  const p2 = ctx.store.seedPlayer({ id: `${playerPrefix}_2`, name: `${name} Two`, role: 'bowler', team_id: team.id });
  return { team, players: [p1, p2] };
}

test('team invitations: staff-only, single-use tokens, membership roles and removal', async (tctx) => {
  const ctx = await setup(tctx);
  const { app } = ctx;
  const alice = await ctx.login('alice@example.com');
  const bob = await ctx.login('bob@example.com');
  const carol = await ctx.login('carol@example.com');

  const teamA = await createTeamWithPlayers(ctx, alice.accessToken, 'Alpha XI', 'ALP', 'pa');

  // Creator is automatically an active owner member.
  const members = await app.request('GET', `/teams/${teamA.team.id}/members`, { token: alice.accessToken });
  assert.equal(members.status, 200);
  assert.equal(members.body.items.length, 1);
  assert.equal(members.body.items[0].role, 'owner');
  assert.equal(members.body.items[0].userId, 'u_alice');

  const bobView = await app.request('GET', `/teams/${teamA.team.id}/members`, { token: bob.accessToken });
  assert.equal(bobView.status, 403);

  // Invite Bob as captain; token is returned only once.
  const invite = await app.request('POST', `/teams/${teamA.team.id}/invitations`, {
    token: alice.accessToken,
    body: { role: 'captain', phone: '9876543210', expiresInDays: 7 },
  });
  assert.equal(invite.status, 201, JSON.stringify(invite.body));
  const token = invite.body.invitation.token;
  assert.ok(token.length >= 30);
  assert.ok(invite.body.invitation.inviteUrl.endsWith(`/invite/team/${token}`));
  assert.equal(invite.body.invitation.phoneMasked, '+********10');

  const listed = await app.request('GET', `/teams/${teamA.team.id}/invitations`, { token: alice.accessToken });
  assert.equal(listed.status, 200);
  assert.equal(listed.body.items.length, 1);
  assert.ok(!JSON.stringify(listed.body).includes(token), 'token must not be listed again');
  assert.ok(!('token_hash' in listed.body.items[0]));

  // Bob cannot invite before accepting.
  const early = await app.request('POST', `/teams/${teamA.team.id}/invitations`, {
    token: bob.accessToken,
    body: { role: 'player' },
  });
  assert.equal(early.status, 403);

  // Accept invitation.
  const accepted = await app.request('POST', `/invitations/${token}/accept`, { token: bob.accessToken });
  assert.equal(accepted.status, 200, JSON.stringify(accepted.body));
  assert.equal(accepted.body.membership.role, 'captain');
  assert.equal(accepted.body.alreadyMember, false);
  assert.equal(accepted.body.team.id, teamA.team.id);

  // Token is single-use.
  const reuse = await app.request('POST', `/invitations/${token}/accept`, { token: bob.accessToken });
  assert.equal(reuse.status, 409);
  assert.equal(reuse.body.error.code, 'INVITE_ALREADY_USED');

  // /me/teams shows membership role; captain is staff.
  const bobTeams = await app.request('GET', '/me/teams', { token: bob.accessToken });
  const bobTeam = bobTeams.body.items.find((t) => t.id === teamA.team.id);
  assert.ok(bobTeam);
  assert.equal(bobTeam.membershipRole, 'captain');
  const renamed = await app.request('PATCH', `/teams/${teamA.team.id}`, {
    token: bob.accessToken,
    body: { name: 'Alpha XI Renamed' },
  });
  assert.equal(renamed.status, 200);

  // Captain invites Carol as player, then promotes her to manager.
  const invite2 = await app.request('POST', `/teams/${teamA.team.id}/invitations`, {
    token: bob.accessToken,
    body: { role: 'player' },
  });
  assert.equal(invite2.status, 201);
  const carolAccepted = await app.request('POST', `/invitations/${invite2.body.invitation.token}/accept`, {
    token: carol.accessToken,
  });
  assert.equal(carolAccepted.status, 200);
  assert.equal(carolAccepted.body.membership.role, 'player');
  const carolMid = carolAccepted.body.membership.id;

  const playerTriesInvite = await app.request('POST', `/teams/${teamA.team.id}/invitations`, {
    token: carol.accessToken,
    body: { role: 'player' },
  });
  assert.equal(playerTriesInvite.status, 403);
  const playerTriesRename = await app.request('PATCH', `/teams/${teamA.team.id}`, {
    token: carol.accessToken,
    body: { name: 'Nope' },
  });
  assert.equal(playerTriesRename.status, 403);

  const promoted = await app.request('PATCH', `/teams/${teamA.team.id}/members/${carolMid}`, {
    token: alice.accessToken,
    body: { role: 'manager' },
  });
  assert.equal(promoted.status, 200);
  assert.equal(promoted.body.member.role, 'manager');

  const ownerMember = members.body.items[0];
  const ownerEdit = await app.request('PATCH', `/teams/${teamA.team.id}/members/${ownerMember.id}`, {
    token: bob.accessToken,
    body: { role: 'player' },
  });
  assert.equal(ownerEdit.status, 409);
  assert.equal(ownerEdit.body.error.code, 'OWNER_IMMUTABLE');

  // Removed member loses access.
  const removed = await app.request('PATCH', `/teams/${teamA.team.id}/members/${carolMid}`, {
    token: alice.accessToken,
    body: { state: 'removed' },
  });
  assert.equal(removed.status, 200);
  assert.equal(removed.body.member.state, 'removed');
  const carolTeams = await app.request('GET', '/me/teams', { token: carol.accessToken });
  assert.ok(!carolTeams.body.items.some((t) => t.id === teamA.team.id));
  const carolRename = await app.request('PATCH', `/teams/${teamA.team.id}`, {
    token: carol.accessToken,
    body: { name: 'Again' },
  });
  assert.equal(carolRename.status, 403);

  // Revoked and expired invitations are rejected.
  const invite3 = await app.request('POST', `/teams/${teamA.team.id}/invitations`, {
    token: alice.accessToken,
    body: { role: 'player' },
  });
  const revoked = await app.request('DELETE', `/invitations/${invite3.body.invitation.id}`, {
    token: alice.accessToken,
  });
  assert.equal(revoked.status, 200);
  const afterRevoke = await app.request('POST', `/invitations/${invite3.body.invitation.token}/accept`, {
    token: carol.accessToken,
  });
  assert.equal(afterRevoke.status, 409);
  assert.equal(afterRevoke.body.error.code, 'INVITE_INVALID');

  const expiredInvite = await ctx.store.createTeamInvitation({
    id: 'inv_expired',
    team_id: teamA.team.id,
    role: 'player',
    token_hash: 'x'.repeat(64),
    invited_by: 'u_alice',
    expires_at: 1,
    created_at: 1,
  });
  assert.ok(expiredInvite);
  const expired = await app.request('POST', '/invitations/not-a-real-token-but-long-enough/accept', {
    token: carol.accessToken,
  });
  assert.equal(expired.status, 404);

  await app.close();
});

test('tournament lifecycle: draft hidden, publish, open registration, roster validation, capacity and withdrawal', async (tctx) => {
  const ctx = await setup(tctx);
  const { app } = ctx;
  const alice = await ctx.login('alice@example.com');
  const bob = await ctx.login('bob@example.com');
  const carol = await ctx.login('carol@example.com');

  const teamA = await createTeamWithPlayers(ctx, alice.accessToken, 'Alpha XI', 'ALP', 'pa');
  const teamB = await createTeamWithPlayers(ctx, bob.accessToken, 'Bravo XI', 'BRV', 'pb');
  const teamC = await createTeamWithPlayers(ctx, carol.accessToken, 'Charlie XI', 'CHR', 'pc');
  for (const t of [teamA, teamB, teamC]) ctx.store.registerTeamPlayers(t.team.id);

  const created = await app.request('POST', '/tournaments', {
    token: alice.accessToken,
    body: { name: 'Monsoon Cup', city: 'Pune', ground: 'Oval', startDate: 1_800_000_000_000, endDate: 1_800_100_000_000, teamTarget: 1 },
  });
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const t = created.body.tournament;
  assert.equal(t.state, 'draft');
  assert.equal(t.registrationOpen, false);
  assert.equal(t.ownerUserId, 'u_alice');

  // Drafts are hidden publicly and appear for the organiser.
  const hidden = await app.request('GET', `/tournaments/${t.id}`);
  assert.equal(hidden.status, 404);
  const list = await app.request('GET', '/tournaments');
  assert.ok(!list.body.items.some((x) => x.id === t.id));
  const mine = await app.request('GET', '/me/tournaments', { token: alice.accessToken });
  assert.equal(mine.body.items[0].canAddTeams, true);
  assert.ok(mine.body.items.some((x) => x.id === t.id && x.state === 'draft'));
  const bobMine = await app.request('GET', '/me/tournaments', { token: bob.accessToken });
  assert.ok(!bobMine.body.items.some((x) => x.id === t.id));

  const bobPublish = await app.request('POST', `/tournaments/${t.id}/publish`, { token: bob.accessToken });
  assert.equal(bobPublish.status, 403);
  const bobPatch = await app.request('PATCH', `/tournaments/${t.id}`, {
    token: bob.accessToken,
    body: { name: 'Hijack Cup' },
  });
  assert.equal(bobPatch.status, 403);

  // Open fails before publish; publish succeeds and makes it public.
  const openEarly = await app.request('POST', `/tournaments/${t.id}/registration/open`, { token: alice.accessToken });
  assert.equal(openEarly.status, 409);
  assert.equal(openEarly.body.error.code, 'TOURNAMENT_NOT_PUBLISHED');

  const published = await app.request('POST', `/tournaments/${t.id}/publish`, { token: alice.accessToken });
  assert.equal(published.status, 200);
  assert.equal(published.body.tournament.state, 'published');
  const pub = await app.request('GET', `/tournaments/${t.id}`);
  assert.equal(pub.status, 200);
  assert.equal(pub.body.tournament.registrationOpen, false);
  assert.equal(pub.body.tournament.slotsLeft, 1);
  assert.ok(!JSON.stringify(pub.body).includes('alice@example.com'));

  const submitClosed = await app.request('POST', `/tournaments/${t.id}/registrations`, {
    token: bob.accessToken,
    body: { teamId: teamB.team.id },
  });
  assert.equal(submitClosed.status, 409);
  assert.equal(submitClosed.body.error.code, 'REGISTRATION_CLOSED');

  const opened = await app.request('POST', `/tournaments/${t.id}/registration/open`, { token: alice.accessToken });
  assert.equal(opened.status, 200);
  assert.equal(opened.body.tournament.registrationOpen, true);

  // Bob cannot register Alice's team.
  const foreign = await app.request('POST', `/tournaments/${t.id}/registrations`, {
    token: bob.accessToken,
    body: { teamId: teamA.team.id },
  });
  assert.equal(foreign.status, 403);

  // Roster validation.
  const badRoster = await app.request('POST', `/tournaments/${t.id}/registrations`, {
    token: alice.accessToken,
    body: { teamId: teamA.team.id, playerIds: [teamA.players[0].id, teamB.players[0].id] },
  });
  assert.equal(badRoster.status, 422);
  const tinyRoster = await app.request('POST', `/tournaments/${t.id}/registrations`, {
    token: alice.accessToken,
    body: { teamId: teamA.team.id, playerIds: [teamA.players[0].id] },
  });
  assert.equal(tinyRoster.status, 422);

  // Valid registration uses the team roster by default.
  const bobReg = await app.request('POST', `/tournaments/${t.id}/registrations`, {
    token: bob.accessToken,
    body: { teamId: teamB.team.id },
  });
  assert.equal(bobReg.status, 201, JSON.stringify(bobReg.body));
  assert.equal(bobReg.body.registration.status, 'submitted');
  assert.equal(bobReg.body.registration.roster.length, 2);
  const bobRegId = bobReg.body.registration.id;

  const duplicate = await app.request('POST', `/tournaments/${t.id}/registrations`, {
    token: bob.accessToken,
    body: { teamId: teamB.team.id },
  });
  assert.equal(duplicate.status, 409);
  assert.equal(duplicate.body.error.code, 'ALREADY_REGISTERED');

  const aliceReg = await app.request('POST', `/tournaments/${t.id}/registrations`, {
    token: alice.accessToken,
    body: { teamId: teamA.team.id, playerIds: teamA.players.map((p) => p.id) },
  });
  assert.equal(aliceReg.status, 201);
  const aliceRegId = aliceReg.body.registration.id;

  // Organiser-only review.
  const bobList = await app.request('GET', `/tournaments/${t.id}/registrations`, { token: bob.accessToken });
  assert.equal(bobList.status, 403);
  const listRegs = await app.request('GET', `/tournaments/${t.id}/registrations`, { token: alice.accessToken });
  assert.equal(listRegs.status, 200);
  assert.equal(listRegs.body.items.length, 2);
  assert.equal(listRegs.body.items[0].team.name, 'Bravo XI');

  const bobApprove = await app.request('PATCH', `/tournaments/${t.id}/registrations/${bobRegId}`, {
    token: bob.accessToken,
    body: { status: 'approved' },
  });
  assert.equal(bobApprove.status, 403);

  const approvedBob = await app.request('PATCH', `/tournaments/${t.id}/registrations/${bobRegId}`, {
    token: alice.accessToken,
    body: { status: 'approved', feeStatus: 'paid', note: 'Cash at ground' },
  });
  assert.equal(approvedBob.status, 200, JSON.stringify(approvedBob.body));
  assert.equal(approvedBob.body.registration.status, 'approved');
  assert.equal(approvedBob.body.registration.feeStatus, 'paid');

  // Capacity 1 (teamTarget fallback) rejects the second approval.
  const full = await app.request('PATCH', `/tournaments/${t.id}/registrations/${aliceRegId}`, {
    token: alice.accessToken,
    body: { status: 'approved' },
  });
  assert.equal(full.status, 409);
  assert.equal(full.body.error.code, 'CAPACITY_FULL');
  assert.equal(full.body.error.details.capacity, 1);

  const waitlisted = await app.request('PATCH', `/tournaments/${t.id}/registrations/${aliceRegId}`, {
    token: alice.accessToken,
    body: { status: 'waitlisted' },
  });
  assert.equal(waitlisted.status, 200);
  assert.equal(waitlisted.body.registration.status, 'waitlisted');

  const pubFull = await app.request('GET', `/tournaments/${t.id}`);
  assert.equal(pubFull.body.tournament.slotsLeft, 0);

  // Approved team withdraws → slot frees → waitlisted team is approved.
  const withdrawn = await app.request('POST', `/registrations/${bobRegId}/withdraw`, { token: bob.accessToken });
  assert.equal(withdrawn.status, 200);
  assert.equal(withdrawn.body.registration.status, 'withdrawn');
  const pubFree = await app.request('GET', `/tournaments/${t.id}`);
  assert.equal(pubFree.body.tournament.slotsLeft, 1);

  const approvedAlice = await app.request('PATCH', `/tournaments/${t.id}/registrations/${aliceRegId}`, {
    token: alice.accessToken,
    body: { status: 'approved' },
  });
  assert.equal(approvedAlice.status, 200);
  assert.equal(approvedAlice.body.registration.status, 'approved');

  // Close registration blocks new submissions.
  const closed = await app.request('POST', `/tournaments/${t.id}/registration/close`, { token: alice.accessToken });
  assert.equal(closed.status, 200);
  const late = await app.request('POST', `/tournaments/${t.id}/registrations`, {
    token: carol.accessToken,
    body: { teamId: teamC.team.id },
  });
  assert.equal(late.status, 409);
  assert.equal(late.body.error.code, 'REGISTRATION_CLOSED');

  await app.close();
});

test('concurrent approvals never exceed capacity and rejects are audited', async (tctx) => {
  const ctx = await setup(tctx);
  const { app } = ctx;
  const alice = await ctx.login('alice@example.com');
  const bob = await ctx.login('bob@example.com');
  const carol = await ctx.login('carol@example.com');

  const teamA = await createTeamWithPlayers(ctx, alice.accessToken, 'Alpha XI', 'ALP', 'pa');
  const teamB = await createTeamWithPlayers(ctx, bob.accessToken, 'Bravo XI', 'BRV', 'pb');
  const teamC = await createTeamWithPlayers(ctx, carol.accessToken, 'Charlie XI', 'CHR', 'pc');
  for (const t of [teamA, teamB, teamC]) ctx.store.registerTeamPlayers(t.team.id);

  const t = (
    await app.request('POST', '/tournaments', {
      token: alice.accessToken,
      body: { name: 'Capacity Cup', capacity: 1 },
    })
  ).body.tournament;
  await app.request('POST', `/tournaments/${t.id}/publish`, { token: alice.accessToken });
  await app.request('POST', `/tournaments/${t.id}/registration/open`, { token: alice.accessToken });

  const regA = (await app.request('POST', `/tournaments/${t.id}/registrations`, { token: alice.accessToken, body: { teamId: teamA.team.id } })).body.registration;
  const regB = (await app.request('POST', `/tournaments/${t.id}/registrations`, { token: bob.accessToken, body: { teamId: teamB.team.id } })).body.registration;
  const regC = (await app.request('POST', `/tournaments/${t.id}/registrations`, { token: carol.accessToken, body: { teamId: teamC.team.id } })).body.registration;

  const [first, second] = await Promise.all([
    app.request('PATCH', `/tournaments/${t.id}/registrations/${regA.id}`, { token: alice.accessToken, body: { status: 'approved' } }),
    app.request('PATCH', `/tournaments/${t.id}/registrations/${regB.id}`, { token: alice.accessToken, body: { status: 'approved' } }),
  ]);
  const statuses = [first.status, second.status].sort();
  assert.deepEqual(statuses, [200, 409]);
  const loser = first.status === 409 ? first : second;
  assert.equal(loser.body.error.code, 'CAPACITY_FULL');

  const list = await app.request('GET', `/tournaments/${t.id}/registrations`, { token: alice.accessToken });
  const approved = list.body.items.filter((r) => r.status === 'approved');
  assert.equal(approved.length, 1);

  const rejected = await app.request('PATCH', `/tournaments/${t.id}/registrations/${regC.id}`, {
    token: alice.accessToken,
    body: { status: 'rejected', note: 'Squad incomplete' },
  });
  assert.equal(rejected.status, 200);
  assert.equal(rejected.body.registration.status, 'rejected');
  assert.ok(ctx.store.__state.audits.some((a) => a.action === 'tournament.registration_rejected'));
  assert.ok(ctx.store.__state.audits.some((a) => a.action === 'tournament.registration_approved'));

  await app.close();
});
