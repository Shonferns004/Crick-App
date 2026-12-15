import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);

test('registration outbox events notify the organiser on submit and the captain on review', async (tctx) => {
  const store = createMemoryStore();
  for (const [id, name, username] of [
    ['u_alice', 'Alice', 'alice'],
    ['u_bob', 'Bob', 'bob'],
  ]) {
    store.seedUser({ id, name, username, email: `${username}@example.com`, password_hash: PASSWORD_HASH });
  }
  let clock = 1_800_000_000_000;
  const app = await startTestApp({ store, now: () => clock });
  tctx.after(() => app.close());
  const login = async (email) => (await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } })).body;
  const alice = await login('alice@example.com');
  const bob = await login('bob@example.com');

  const makeTeam = async (token, name, short, prefix) => {
    const res = await app.request('POST', '/teams', { token, body: { name, shortName: short } });
    const team = res.body.team;
    for (const suffix of ['1', '2']) {
      await app.request('POST', `/teams/${team.id}/players`, { token, body: { name: `${prefix}${suffix}` } });
    }
    return team;
  };
  const teamA = await makeTeam(alice.accessToken, 'Alpha XI', 'ALP', 'a');
  const teamB = await makeTeam(bob.accessToken, 'Bravo XI', 'BRV', 'b');

  const t = (
    await app.request('POST', '/tournaments', { token: alice.accessToken, body: { name: 'Notify Cup', capacity: 4 } })
  ).body.tournament;
  await app.request('POST', `/tournaments/${t.id}/publish`, { token: alice.accessToken });
  await app.request('POST', `/tournaments/${t.id}/registration/open`, { token: alice.accessToken });

  const regA = await app.request('POST', `/tournaments/${t.id}/registrations`, {
    token: alice.accessToken,
    body: { teamId: teamA.id },
  });
  assert.equal(regA.status, 201);
  const regB = await app.request('POST', `/tournaments/${t.id}/registrations`, {
    token: bob.accessToken,
    body: { teamId: teamB.id },
  });
  assert.equal(regB.status, 201);

  // Organiser gets one submitted notification per active registration (deduped per registration).
  const aliceNotes = await app.request('GET', '/me/notifications', { token: alice.accessToken });
  assert.equal(aliceNotes.status, 200);
  const submitted = aliceNotes.body.items.filter((n) => n.type === 'tournament.registration_submitted');
  assert.equal(submitted.length, 2); // organiser is notified for both active registrations
  assert.ok(submitted.every((n) => n.entityId === t.id));

  // Approve Bob's registration → Bob is notified; Alice's own registration notifies Alice.
  const approved = await app.request('PATCH', `/tournaments/${t.id}/registrations/${regB.body.registration.id}`, {
    token: alice.accessToken,
    body: { status: 'approved' },
  });
  assert.equal(approved.status, 200);
  const bobNotes = await app.request('GET', '/me/notifications', { token: bob.accessToken });
  assert.equal(bobNotes.status, 200);
  const approvedNote = bobNotes.body.items.find((n) => n.type === 'tournament.registration_approved');
  assert.ok(approvedNote);
  assert.equal(approvedNote.entityId, t.id);

  const waitlisted = await app.request('PATCH', `/tournaments/${t.id}/registrations/${regA.body.registration.id}`, {
    token: alice.accessToken,
    body: { status: 'waitlisted' },
  });
  assert.equal(waitlisted.status, 200);
  const aliceAfter = await app.request('GET', '/me/notifications', { token: alice.accessToken });
  assert.ok(aliceAfter.body.items.some((n) => n.type === 'tournament.registration_waitlisted'));

  // Duplicate code paths cannot produce duplicate notifications (dedupe keys).
  assert.equal(store.__state.notifications.filter((n) => n.type === 'tournament.registration_approved').length, 1);
  assert.ok(store.__state.outbox.every((o) => o.status === 'processed'));
});

test('publishing fixtures notifies approved team captains once per stage', async (tctx) => {
  const store = createMemoryStore();
  for (const [id, name, username] of [
    ['u_alice', 'Alice', 'alice'],
    ['u_bob', 'Bob', 'bob'],
  ]) {
    store.seedUser({ id, name, username, email: `${username}@example.com`, password_hash: PASSWORD_HASH });
  }
  let clock = 1_800_000_000_000;
  const app = await startTestApp({ store, now: () => clock });
  tctx.after(() => app.close());
  const login = async (email) => (await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } })).body;
  const alice = await login('alice@example.com');
  const bob = await login('bob@example.com');
  const mk = async (token, name, short, p) => {
    const team = (await app.request('POST', '/teams', { token, body: { name, shortName: short } })).body.team;
    for (const n of ['1', '2']) await app.request('POST', `/teams/${team.id}/players`, { token, body: { name: `${p}${n}` } });
    return team;
  };
  const teamA = await mk(alice.accessToken, 'Alpha XI', 'ALP', 'a');
  const teamB = await mk(bob.accessToken, 'Bravo XI', 'BRV', 'b');
  const t = (await app.request('POST', '/tournaments', { token: alice.accessToken, body: { name: 'Fixture Notify Cup', capacity: 4 } })).body.tournament;
  await app.request('POST', `/tournaments/${t.id}/publish`, { token: alice.accessToken });
  await app.request('POST', `/tournaments/${t.id}/registration/open`, { token: alice.accessToken });
  for (const [token, team] of [[alice.accessToken, teamA], [bob.accessToken, teamB]]) {
    const reg = await app.request('POST', `/tournaments/${t.id}/registrations`, { token, body: { teamId: team.id } });
    await app.request('PATCH', `/tournaments/${t.id}/registrations/${reg.body.registration.id}`, { token: alice.accessToken, body: { status: 'approved' } });
  }
  const published = await app.request('POST', `/tournaments/${t.id}/fixtures/publish`, {
    token: alice.accessToken,
    body: { format: 'round_robin', startAt: 1_800_000_000_000 },
  });
  assert.equal(published.status, 201);
  const bobNotes = await app.request('GET', '/me/notifications', { token: bob.accessToken });
  const fixtureNotes = bobNotes.body.items.filter((n) => n.type === 'tournament.fixtures_published');
  assert.equal(fixtureNotes.length, 1);
  assert.equal(fixtureNotes[0].entityId, t.id);
  const all = store.__state.notifications.filter((n) => n.type === 'tournament.fixtures_published');
  assert.equal(all.length, 2); // one for each approved captain
  assert.ok(store.__state.outbox.every((o) => o.status === 'processed'));
});

test('fixture reminder enqueues a deduped match.reminder_due notification for both captains', async (tctx) => {
  const store = createMemoryStore();
  for (const [id, name, username] of [
    ['u_alice', 'Alice', 'alice'],
    ['u_bob', 'Bob', 'bob'],
  ]) {
    store.seedUser({ id, name, username, email: `${username}@example.com`, password_hash: PASSWORD_HASH });
  }
  const app = await startTestApp({ store, now: () => 1_800_000_000_000 });
  tctx.after(() => app.close());
  const login = async (email) => (await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } })).body;
  const alice = await login('alice@example.com');
  const bob = await login('bob@example.com');
  const mk = async (token, name, short, p) => {
    const team = (await app.request('POST', '/teams', { token, body: { name, shortName: short } })).body.team;
    for (const n of ['1', '2']) await app.request('POST', `/teams/${team.id}/players`, { token, body: { name: `${p}${n}` } });
    return team;
  };
  const teamA = await mk(alice.accessToken, 'Alpha XI', 'ALP', 'a');
  const teamB = await mk(bob.accessToken, 'Bravo XI', 'BRV', 'b');
  const t = (await app.request('POST', '/tournaments', { token: alice.accessToken, body: { name: 'Reminder Cup', capacity: 4 } })).body.tournament;
  await app.request('POST', `/tournaments/${t.id}/publish`, { token: alice.accessToken });
  await app.request('POST', `/tournaments/${t.id}/registration/open`, { token: alice.accessToken });
  for (const [token, team] of [[alice.accessToken, teamA], [bob.accessToken, teamB]]) {
    const reg = await app.request('POST', `/tournaments/${t.id}/registrations`, { token, body: { teamId: team.id } });
    await app.request('PATCH', `/tournaments/${t.id}/registrations/${reg.body.registration.id}`, { token: alice.accessToken, body: { status: 'approved' } });
  }
  const published = await app.request('POST', `/tournaments/${t.id}/fixtures/publish`, {
    token: alice.accessToken,
    body: { format: 'round_robin', startAt: 1_800_000_000_000 },
  });
  const fixture = published.body.fixtures[0];

  const denied = await app.request('POST', `/tournaments/${t.id}/fixtures/${fixture.id}/remind`, { token: bob.accessToken });
  assert.equal(denied.status, 403);
  const first = await app.request('POST', `/tournaments/${t.id}/fixtures/${fixture.id}/remind`, { token: alice.accessToken });
  assert.equal(first.status, 200, JSON.stringify(first.body));
  assert.equal(first.body.notified, 2);
  const bobNotes = await app.request('GET', '/me/notifications', { token: bob.accessToken });
  const reminders = bobNotes.body.items.filter((n) => n.type === 'match.reminder_due');
  assert.equal(reminders.length, 1);
  assert.equal(reminders[0].entityId, fixture.id);

  const second = await app.request('POST', `/tournaments/${t.id}/fixtures/${fixture.id}/remind`, { token: alice.accessToken });
  assert.equal(second.status, 200);
  assert.equal(second.body.notified, 0, 'reminder is deduped per fixture + registration');
  assert.equal(store.__state.notifications.filter((n) => n.type === 'match.reminder_due').length, 2);
});
