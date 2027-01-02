import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';
import { createRegistrationWaitlist } from '../../src/v1/registrationWaitlist.js';
import { createOutboxService } from '../../src/v1/outbox.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);
const HOUR = 3_600_000;

async function setup(t, { capacity = 1, closesInHours = null } = {}) {
  const store = createMemoryStore();
  const tokens = {};
  let clock = 1_800_000_000_000;
  const app = await startTestApp({ store, now: () => clock });
  t.after(() => app.close());
  const signIn = async (name) => {
    if (tokens[name]) return tokens[name];
    store.seedUser({
      id: `u_${name}`, name, username: name, email: `${name}@example.com`, password_hash: PASSWORD_HASH,
    });
    const res = await app.request('POST', '/auth/login', { body: { email: `${name}@example.com`, password: PASSWORD } });
    tokens[name] = res.body.accessToken;
    return tokens[name];
  };
  const call = async (user, method, path, body) =>
    app.request(method, path, { token: user ? await signIn(user) : undefined, body });
  const created = await call('org', 'POST', '/tournaments', {
    name: 'City Cup', capacity, ...(closesInHours ? { registrationClosesAt: clock + closesInHours * HOUR } : {}),
  });
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const tid = created.body.tournament.id;
  await call('org', 'POST', `/tournaments/${tid}/publish`);
  await call('org', 'POST', `/tournaments/${tid}/registration/open`);

  const sweep = () =>
    createRegistrationWaitlist({
      store, now: () => clock, outbox: createOutboxService({ store, now: () => clock }),
    }).sweep();
  const enter = async (captain, name, count = 2) => {
    const team = (await call(captain, 'POST', '/teams', { name, shortName: name.slice(0, 3) })).body.team;
    for (let i = 1; i <= count; i += 1) {
      await call(captain, 'POST', `/teams/${team.id}/players`, { name: `${name} ${i}` });
    }
    const res = await call(captain, 'POST', `/tournaments/${tid}/registrations`, { teamId: team.id });
    assert.equal(res.status, 201, JSON.stringify(res.body));
    return { team, reg: res.body.registration };
  };
  const links = async (captain, regId, body) =>
    (await call(captain, 'POST', `/tournaments/${tid}/registrations/${regId}/player-links`, body)).body.items;
  const join = (user, link) => call(user, 'POST', `/invitations/${link.inviteUrl.split('/').pop()}/accept`);
  const complete = async (captain, regId, prefix) => {
    let i = 0;
    for (const link of await links(captain, regId)) assert.equal((await join(`${prefix}${(i += 1)}`, link)).status, 200);
  };
  const reg = (id) => store.__state.registrations.find((r) => r.id === id);
  const notes = (user, type) =>
    store.__state.notifications.filter((n) => n.user_id === `u_${user}` && n.type === `tournament.registration_${type}`);
  return {
    store, app, call, tid, sweep, enter, links, join, complete, reg, notes,
    advance: (ms) => { clock += ms; },
    now: () => clock,
  };
}

test('team waits until its last player registers, then goes to the organiser', async (t) => {
  const c = await setup(t);
  const { reg } = await c.enter('cap', 'Tigers', 3);
  assert.equal(reg.status, 'waitlisted');
  assert.equal(reg.waitReason, 'players');
  assert.equal(reg.registeredCount, 0);
  assert.equal(reg.canManage, true);
  assert.equal(c.notes('org', 'submitted').length, 0, 'the organiser is not asked about incomplete teams');

  // A waiting team takes no slot and cannot be approved early.
  assert.equal((await c.call(null, 'GET', `/tournaments/${c.tid}`)).body.tournament.slotsLeft, 1);
  const early = await c.call('org', 'PATCH', `/tournaments/${c.tid}/registrations/${reg.id}`, { status: 'approved' });
  assert.equal(early.status, 409);
  assert.equal(early.body.error.code, 'PLAYERS_PENDING');

  // Links stay the same when the captain asks for them again.
  const first = await c.links('cap', reg.id);
  assert.equal(first.length, 3);
  assert.deepEqual((await c.links('cap', reg.id)).map((l) => l.inviteUrl), first.map((l) => l.inviteUrl));

  // The captain plays too.
  const claim = await c.call('cap', 'POST', `/tournaments/${c.tid}/registrations/${reg.id}/players/${first[0].playerId}/claim`);
  assert.equal(claim.status, 200, JSON.stringify(claim.body));
  assert.equal(claim.body.registration.registeredCount, 1);

  const joined = await c.join('p2', first[1]);
  assert.equal(joined.status, 200, JSON.stringify(joined.body));
  assert.equal(joined.body.player.name, 'Tigers 2');
  assert.equal(joined.body.tournament.name, 'City Cup');
  assert.equal(c.reg(reg.id).status, 'waitlisted');

  // One account cannot stand in for two players, and the link stays usable.
  const twice = await c.join('p2', first[2]);
  assert.equal(twice.status, 409);
  assert.equal(twice.body.error.code, 'ACCOUNT_ALREADY_LINKED');

  assert.equal((await c.join('p3', first[2])).status, 200);
  assert.equal(c.reg(reg.id).status, 'submitted');
  const note = c.notes('cap', 'completed');
  assert.equal(note.length, 1);
  assert.equal(
    note[0].message,
    'All players in Tigers are now registered. Your entry for City Cup has been sent to the organiser for approval.',
  );
  assert.equal(note[0].entity_id, c.tid);
  assert.equal(c.notes('org', 'submitted').length, 1);

  const ok = await c.call('org', 'PATCH', `/tournaments/${c.tid}/registrations/${reg.id}`, { status: 'approved' });
  assert.equal(ok.status, 200, JSON.stringify(ok.body));
  assert.equal(ok.body.registration.waitReason, '');
});

test('the organiser sees logo, city and captain of a team that asks', async (t) => {
  const { call, tid, enter } = await setup(t, { capacity: 4 });
  const { team } = await enter('asha', 'Lions');
  const { items } = (await call('org', 'GET', `/tournaments/${tid}/registrations`)).body;
  assert.equal(items[0].team.id, team.id);
  for (const key of ['name', 'shortName', 'city', 'color', 'logoUrl', 'captainPlayerId']) assert.ok(key in items[0].team, key);
  assert.ok(items[0].roster.length && items[0].roster.every((player) => typeof player.avatarUrl === 'string'));
});

test('a full tournament keeps ready teams in order of completion', async (t) => {
  const c = await setup(t, { capacity: 1 });
  const a = await c.enter('capa', 'Alpha');
  const b = await c.enter('capb', 'Bravo');
  const d = await c.enter('capd', 'Delta');
  await c.complete('capa', a.reg.id, 'a');
  await c.call('org', 'PATCH', `/tournaments/${c.tid}/registrations/${a.reg.id}`, { status: 'approved' });

  // Delta entered last but completed first.
  c.advance(1000);
  await c.complete('capd', d.reg.id, 'd');
  c.advance(1000);
  await c.complete('capb', b.reg.id, 'b');
  assert.equal(c.reg(d.reg.id).wait_reason, 'full');
  assert.match(c.notes('capd', 'completed_full')[0].message, /currently full, so your team remains on the waiting list/);
  assert.equal(c.notes('capd', 'completed').length, 0);

  c.advance(1000);
  await c.call('capa', 'POST', `/registrations/${a.reg.id}/withdraw`);
  assert.equal(c.reg(d.reg.id).status, 'submitted');
  assert.equal(c.reg(b.reg.id).status, 'waitlisted');
  assert.equal(c.notes('capd', 'slot_open').length, 1);

  // Rejecting that entry frees the slot for the next team; more slots do too.
  await c.call('org', 'PATCH', `/tournaments/${c.tid}/registrations/${d.reg.id}`, { status: 'rejected' });
  assert.equal(c.reg(b.reg.id).status, 'submitted');
});

test('captain can remove or replace a player who never registers', async (t) => {
  const c = await setup(t, { capacity: 4 });
  const { team, reg } = await c.enter('cap', 'Tigers', 3);
  const links = await c.links('cap', reg.id);
  await c.join('p1', links[0]);
  await c.join('p2', links[1]);
  const squad = `/tournaments/${c.tid}/registrations/${reg.id}/squad`;
  const removed = await c.call('cap', 'POST', squad, { playerIds: [links[0].playerId, links[1].playerId] });
  assert.equal(removed.body.registration.status, 'submitted');

  // Adding someone without an account sends the team back to waiting.
  const back = await c.call('cap', 'POST', squad, { playerIds: links.map((l) => l.playerId) });
  assert.equal(back.body.registration.status, 'waitlisted');
  assert.equal(back.body.registration.waitReason, 'players');
  await c.join('p3', links[2]);
  await c.call('org', 'PATCH', `/tournaments/${c.tid}/registrations/${reg.id}`, { status: 'approved' });

  // Approved squads only take registered players, but the link can be sent first.
  const extra = (await c.call('cap', 'POST', `/teams/${team.id}/players`, { name: 'New Guy' })).body.player;
  const all = [...links.map((l) => l.playerId), extra.id];
  const denied = await c.call('cap', 'POST', squad, { playerIds: all });
  assert.equal(denied.status, 409);
  assert.equal(denied.body.error.code, 'PLAYERS_PENDING');
  const [extraLink] = await c.links('cap', reg.id, { playerIds: [extra.id] });
  await c.join('p4', extraLink);
  assert.equal((await c.call('cap', 'POST', squad, { playerIds: all })).status, 200);
  assert.equal(c.reg(reg.id).status, 'approved');
});

test('removing a member from the team makes the entry wait again', async (t) => {
  const c = await setup(t);
  const { team, reg } = await c.enter('cap', 'Tigers');
  await c.complete('cap', reg.id, 'p');
  assert.equal(c.reg(reg.id).status, 'submitted');
  const member = c.store.__state.teamMemberships.find((m) => m.user_id === 'u_p1');
  await c.call('cap', 'PATCH', `/teams/${team.id}/members/${member.id}`, { state: 'removed' });
  assert.equal(c.reg(reg.id).wait_reason, 'players');
});

test('last date: one reminder 24 hours before, then the entry closes', async (t) => {
  const c = await setup(t, { closesInHours: 48, capacity: 4 });
  const slow = await c.enter('cap', 'Tigers');
  const ready = await c.enter('capb', 'Bravo');
  await c.complete('capb', ready.reg.id, 'b');
  await c.sweep();
  assert.equal(c.notes('cap', 'reminder').length, 0);
  c.advance(25 * HOUR);
  await c.sweep();
  await c.sweep();
  assert.equal(c.notes('cap', 'reminder').length, 1);
  assert.match(c.notes('cap', 'reminder')[0].message, /2 players in Tigers still need to register/);

  c.advance(24 * HOUR);
  const late = await c.call('capx', 'POST', '/teams', { name: 'Late XI', shortName: 'LAT' });
  for (const n of ['x', 'y']) await c.call('capx', 'POST', `/teams/${late.body.team.id}/players`, { name: n });
  const refused = await c.call('capx', 'POST', `/tournaments/${c.tid}/registrations`, { teamId: late.body.team.id });
  assert.equal(refused.body.error.code, 'REGISTRATION_CLOSED');

  await c.sweep();
  await c.sweep();
  assert.equal(c.reg(slow.reg.id).status, 'rejected');
  assert.equal(c.reg(slow.reg.id).wait_reason, 'deadline');
  assert.equal(c.notes('cap', 'expired').length, 1);
  assert.equal(c.reg(ready.reg.id).status, 'submitted', 'complete teams stay with the organiser');
  assert.equal((await c.call(null, 'GET', `/tournaments/${c.tid}`)).body.tournament.registrationOpen, false);

  // Opening again needs a new last date.
  const reopen = await c.call('org', 'POST', `/tournaments/${c.tid}/registration/open`);
  assert.equal(reopen.body.error.code, 'REGISTRATION_DATE_PASSED');
  const past = await c.call('org', 'PATCH', `/tournaments/${c.tid}`, { registrationClosesAt: c.now() - 1 });
  assert.equal(past.status, 422);
  await c.call('org', 'PATCH', `/tournaments/${c.tid}`, { registrationClosesAt: c.now() + 72 * HOUR });
  assert.equal((await c.call('org', 'POST', `/tournaments/${c.tid}/registration/open`)).status, 200);
});

test('organiser contact details are shown to the organiser only', async (t) => {
  const c = await setup(t);
  await c.call('org', 'PATCH', `/tournaments/${c.tid}`, { organiserName: 'Demo', organiserNumber: '1000000001' });
  const own = await c.call('org', 'GET', `/tournaments/${c.tid}`);
  assert.equal(own.body.tournament.organiserNumber, '1000000001');
  const other = await c.call('someone', 'GET', `/tournaments/${c.tid}`);
  assert.equal(other.body.tournament.organiserNumber, undefined);
});

test('links are private to team staff and older entries keep the old behaviour', async (t) => {
  const c = await setup(t);
  const { team, reg } = await c.enter('cap', 'Tigers');
  const path = `/tournaments/${c.tid}/registrations/${reg.id}`;
  assert.equal((await c.call('stranger', 'POST', `${path}/player-links`)).status, 403);
  const [link] = await c.links('cap', reg.id);
  assert.equal((await c.call('stranger', 'POST', `${path}/players/${link.playerId}/claim`)).status, 403);
  assert.equal((await c.call('org', 'POST', `${path}/player-links`)).status, 200);
  // Personal links do not clutter the team's own invitation list.
  assert.equal((await c.call('cap', 'GET', `/teams/${team.id}/invitations`)).body.items.length, 0);

  // Same entry as it was stored before this rule existed.
  Object.assign(c.reg(reg.id), { players_required: false, status: 'submitted', wait_reason: '' });
  await c.sweep();
  const ok = await c.call('org', 'PATCH', path, { status: 'approved' });
  assert.equal(ok.status, 200, JSON.stringify(ok.body));
});
