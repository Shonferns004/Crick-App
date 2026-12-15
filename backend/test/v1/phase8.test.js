import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';
import { computeCareerStats, computePlayerStats } from '../../src/v1/stats.js';
import { createOutboxService } from '../../src/v1/outbox.js';
import { createJobQueue } from '../../src/v1/queue.js';
import { createProviderManager } from '../../src/whatsapp/providers/manager.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);

const event = (seq, overrides = {}) => ({
  id: `e${seq}`,
  innings_id: 'i1',
  seq,
  batter_id: 'p1',
  non_striker_id: 'p2',
  bowler_id: 'p3',
  runs_bat: 0,
  extra_runs: 0,
  extra_type: 'none',
  is_wicket: 0,
  wicket_type: null,
  dismissed_player_id: null,
  fielder_id: null,
  voided_at: null,
  ...overrides,
});

test('player stats: batting/bowling/fielding rules, voided ignored, career aggregation', () => {
  const events = [
    event(1, { runs_bat: 4 }),
    event(2, { runs_bat: 6 }),
    event(3, { extra_type: 'wide', extra_runs: 1 }),
    event(4, { runs_bat: 2, extra_type: 'noBall', extra_runs: 1 }),
    event(5, { extra_type: 'bye', extra_runs: 2 }),
    event(6, { is_wicket: 1, wicket_type: 'caught', fielder_id: 'p9', batter_id: 'p2' }),
    event(7, { is_wicket: 1, wicket_type: 'runOut', fielder_id: 'p9', dismissed_player_id: 'p2' }),
    event(8, { runs_bat: 100, voided_at: 12345 }),
  ];
  const stats = computePlayerStats(events);
  const byId = (id) => stats.players.find((p) => p.playerId === id);
  const batter = byId('p1');
  assert.equal(batter.batting.runs, 12); // 4 + 6 + 2 (no-ball bat runs)
  // Balls faced: 4, 6, no-ball, bye, run-out (wide does not count; voided ignored).
  assert.equal(batter.batting.balls, 5);
  assert.equal(batter.batting.fours, 1);
  assert.equal(batter.batting.sixes, 1);
  assert.equal(batter.batting.strikeRate, 240);

  const bowler = byId('p3');
  assert.equal(bowler.bowling.balls, 5); // legal balls only (1,2,4,6,7)
  assert.equal(bowler.bowling.runs, 14); // 4+6 + wide 1 + nb bat 2 + nb 1; bye not charged
  assert.equal(bowler.bowling.wickets, 1); // caught only (run out not credited)
  assert.equal(stats.totals.wickets, 1);
  assert.equal(stats.totals.legalBalls, 5);

  const fielder = byId('p9');
  assert.equal(fielder.fielding.catches, 1);
  assert.equal(fielder.fielding.runOuts, 1);

  const career = computeCareerStats('p1', [
    { ...event(1, { runs_bat: 4, match_id: 'm1' }) },
    { ...event(2, { runs_bat: 6, match_id: 'm1' }) },
    { ...event(3, { runs_bat: 10, match_id: 'm2' }) },
    { ...event(4, { runs_bat: 50, match_id: 'm2', voided_at: 5 }) },
  ]);
  assert.equal(career.matches, 2);
  assert.equal(career.batting.runs, 20);
  assert.equal(career.batting.innings, 2);
  assert.equal(career.batting.balls, 3);
});

test('outbox: dedupe once, preferences skip, idempotent drain', async () => {
  const store = createMemoryStore();
  let clock = 1_800_000_000_000;
  const user = store.seedUser({ id: 'u_a', name: 'A', email: 'a@example.com', phone_e164: '+919000000001' });
  const outbox = createOutboxService({ store, now: () => clock });
  const first = await outbox.enqueue({
    eventType: 'test.event',
    aggregateType: 'match',
    aggregateId: 'm1',
    recipientUserId: user.id,
    payload: { category: 'matches', entityId: 'm1' },
    dedupeKey: 'test:m1',
  });
  assert.equal(first.enqueued, true);
  const duplicate = await outbox.enqueue({
    eventType: 'test.event',
    aggregateType: 'match',
    aggregateId: 'm1',
    recipientUserId: user.id,
    payload: {},
    dedupeKey: 'test:m1',
  });
  assert.equal(duplicate.enqueued, false);

  let summary = await outbox.drain();
  assert.equal(summary.processed, 1);
  assert.equal(store.__state.notifications.length, 1);
  summary = await outbox.drain();
  assert.equal(summary.claimed, 0, 'already processed event is never re-delivered');

  // Preferences: category disabled â†’ skipped and processed without notification.
  await store.upsertNotificationPreferences({
    user_id: user.id,
    in_app: 1,
    whatsapp: 1,
    push: 0,
    categories: { officials: false },
    updated_at: clock,
  });
  await outbox.enqueue({
    eventType: 'official.assigned',
    aggregateType: 'match',
    aggregateId: 'm1',
    recipientUserId: user.id,
    payload: { category: 'officials', entityId: 'm1' },
    dedupeKey: 'test:officials',
  });
  summary = await outbox.drain();
  assert.equal(summary.skipped, 1);
  assert.equal(store.__state.notifications.length, 1);
  assert.equal(store.__state.outbox.find((o) => o.dedupe_key === 'test:officials').status, 'processed');

  // No recipient â†’ skipped.
  await outbox.enqueue({
    eventType: 'orphan.event',
    aggregateType: 'match',
    aggregateId: 'm1',
    recipientUserId: null,
    payload: {},
    dedupeKey: 'test:orphan',
  });
  summary = await outbox.drain();
  assert.equal(summary.skipped, 1);
});

async function setup(tctx) {
  const store = createMemoryStore();
  store.seedUser({ id: 'u_alice', name: 'Alice', username: 'alice', email: 'alice@example.com', password_hash: PASSWORD_HASH });
  store.seedUser({ id: 'u_bob', name: 'Bob', username: 'bob', email: 'bob@example.com', password_hash: PASSWORD_HASH, phone_e164: '+919876543210' });
  store.seedUser({ id: 'u_carol', name: 'Carol', username: 'carol', email: 'carol@example.com', password_hash: PASSWORD_HASH, phone_e164: '+919000000003' });
  store.seedTeam({ id: 'ta', name: 'Alpha XI', short_name: 'ALP', owner_user_id: 'u_alice' });
  store.seedTeam({ id: 'tb', name: 'Bravo XI', short_name: 'BRV', owner_user_id: 'u_bob' });
  store.seedPlayer({ id: 'p1', name: 'Striker', role: 'batter', team_id: 'ta' });
  store.seedPlayer({ id: 'p2', name: 'Partner', role: 'batter', team_id: 'ta' });
  store.seedPlayer({ id: 'p3', name: 'Bowler', role: 'bowler', team_id: 'tb' });
  store.seedMatch({ id: '4821937', team_a_id: 'ta', team_b_id: 'tb', overs: 2, status: 'live', created_by: 'u_alice', venue: 'Oval' });
  store.seedInnings({ id: '4821937_i1', match_id: '4821937', number: 1, batting_team_id: 'ta', bowling_team_id: 'tb', target: null });
  let clock = 1_800_000_000_000;
  const app = await startTestApp({ store, now: () => clock });
  tctx.after(() => app.close());
  const login = async (email) => (await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } })).body;
  return {
    store,
    app,
    advance: (ms) => {
      clock += ms;
    },
    alice: await login('alice@example.com'),
    bob: await login('bob@example.com'),
    carol: await login('carol@example.com'),
  };
}

const delivery = (rev, seq, payload) => ({
  commandId: `cmd-phase8-${String(seq).padStart(4, '0')}`,
  type: 'DELIVERY',
  expectedRevision: rev,
  leaseEpoch: 1,
  payload: { strikerId: 'p1', nonStrikerId: 'p2', bowlerId: 'p3', batRuns: 0, ...payload },
});

test('HTTP: officials assignment lifecycle, replacement, notifications and preferences', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, alice, bob, carol, store } = ctx;

  const empty = await app.request('GET', '/matches/4821937/officials');
  assert.equal(empty.status, 200);
  assert.deepEqual(empty.body.items, []);

  // Organiser creates an official (masked phone).
  const created = await app.request('POST', '/officials', {
    token: alice.accessToken,
    body: { name: 'Umpire One', phone: '9876543210', role: 'umpire' },
  });
  assert.equal(created.status, 201, JSON.stringify(created.body));
  assert.equal(created.body.official.phoneMasked, '+********10');
  assert.ok(!JSON.stringify(created.body).includes('9876543210'));
  const umpireId = created.body.official.id;

  // Non-organiser cannot assign.
  const denied = await app.request('POST', '/matches/4821937/officials', {
    token: bob.accessToken,
    body: { officialId: umpireId, role: 'umpire' },
  });
  assert.equal(denied.status, 403);

  const assigned = await app.request('POST', '/matches/4821937/officials', {
    token: alice.accessToken,
    body: { officialId: umpireId, role: 'umpire' },
  });
  assert.equal(assigned.status, 201, JSON.stringify(assigned.body));
  const asg = assigned.body.assignment;
  assert.equal(asg.status, 'assigned');
  assert.equal(asg.role, 'umpire');
  assert.ok(!('phone' in asg), 'public assignment must not expose phone');
  assert.equal(store.__state.matchOfficials[0].user_id, 'u_bob', 'official linked to user by phone');

  // Duplicate assignment for same role/official rejected.
  const duplicate = await app.request('POST', '/matches/4821937/officials', {
    token: alice.accessToken,
    body: { officialId: umpireId, role: 'umpire' },
  });
  assert.equal(duplicate.status, 409);
  assert.equal(duplicate.body.error.code, 'OFFICIAL_ALREADY_ASSIGNED');

  // Role conflict â†’ 409 ROLE_TAKEN; replace:true revokes the old one.
  const second = await app.request('POST', '/officials', {
    token: alice.accessToken,
    body: { name: 'Umpire Two', phone: '9000000004', role: 'umpire' },
  });
  const conflict = await app.request('POST', '/matches/4821937/officials', {
    token: alice.accessToken,
    body: { officialId: second.body.official.id, role: 'umpire' },
  });
  assert.equal(conflict.status, 409);
  assert.equal(conflict.body.error.code, 'ROLE_TAKEN');
  const replaced = await app.request('POST', '/matches/4821937/officials', {
    token: alice.accessToken,
    body: { officialId: second.body.official.id, role: 'umpire', replace: true },
  });
  assert.equal(replaced.status, 201);
  assert.equal(replaced.body.assignment.isReplacementOf, asg.id);
  const list = await app.request('GET', '/matches/4821937/officials');
  assert.equal(list.body.items.length, 2);
  assert.equal(list.body.items.find((a) => a.id === asg.id).status, 'revoked');
  assert.equal(list.body.items.find((a) => a.id === replaced.body.assignment.id).status, 'assigned');

  // Assign Bob (linked) as scorer for the accept flow; Bob sees an in-app notification.
  const scorerOfficial = await app.request('POST', '/officials', {
    token: alice.accessToken,
    body: { name: 'Bob Scorer', phone: '9876543210', role: 'scorer' },
  });
  const scorerAsg = await app.request('POST', '/matches/4821937/officials', {
    token: alice.accessToken,
    body: { officialId: scorerOfficial.body.official.id, role: 'scorer' },
  });
  assert.equal(scorerAsg.status, 201);

  const bobNotes = await app.request('GET', '/me/notifications', { token: bob.accessToken });
  assert.equal(bobNotes.status, 200);
  assert.equal(bobNotes.body.unreadCount, 2); // umpire + scorer assignments linked to Bob's phone
  assert.ok(bobNotes.body.items.every((n) => n.type === 'official.assigned'));

  // Ownership: Carol cannot respond to Bob's assignment; Bob accepts (idempotent).
  const wrongUser = await app.request('POST', `/assignments/${scorerAsg.body.assignment.id}/accept`, { token: carol.accessToken });
  assert.equal(wrongUser.status, 403);
  const accepted = await app.request('POST', `/assignments/${scorerAsg.body.assignment.id}/accept`, { token: bob.accessToken });
  assert.equal(accepted.status, 200);
  assert.equal(accepted.body.assignment.status, 'accepted');
  assert.ok(accepted.body.assignment.respondedAt > 0);
  const again = await app.request('POST', `/assignments/${scorerAsg.body.assignment.id}/accept`, { token: bob.accessToken });
  assert.equal(again.status, 200);
  const declineAfter = await app.request('POST', `/assignments/${scorerAsg.body.assignment.id}/decline`, { token: bob.token || bob.accessToken });
  assert.equal(declineAfter.status, 409);
  assert.equal(declineAfter.body.error.code, 'ASSIGNMENT_NOT_PENDING');

  const aliceNotes = await app.request('GET', '/me/notifications', { token: alice.accessToken });
  assert.ok(aliceNotes.body.items.some((n) => n.type === 'official.accepted'));

  // Decline + revoke flows.
  const carolAsg = await app.request('POST', '/matches/4821937/officials', {
    token: alice.accessToken,
    body: { name: 'Carol Commentator', phone: '9000000003', role: 'commentator' },
  });
  assert.equal(store.__state.matchOfficials.find((m) => m.id === carolAsg.body.assignment.id).user_id, 'u_carol');
  const declined = await app.request('POST', `/assignments/${carolAsg.body.assignment.id}/decline`, { token: carol.accessToken });
  assert.equal(declined.status, 200);
  assert.equal(declined.body.assignment.status, 'declined');
  const revoked = await app.request('POST', `/assignments/${scorerAsg.body.assignment.id}/revoke`, { token: alice.accessToken });
  assert.equal(revoked.status, 200);
  assert.equal(revoked.body.assignment.status, 'revoked');
  const revokeAgain = await app.request('POST', `/assignments/${scorerAsg.body.assignment.id}/revoke`, { token: alice.accessToken });
  assert.equal(revokeAgain.status, 409);

  // Preferences: disable officials category â†’ new assignment notification skipped.
  const prefs = await app.request('PATCH', '/me/notification-preferences', {
    token: bob.accessToken,
    body: { categories: { officials: false } },
  });
  assert.equal(prefs.status, 200);
  assert.equal(prefs.body.preferences.categories.officials, false);
  const beforeCount = (await app.request('GET', '/me/notifications', { token: bob.accessToken })).body.items.length;
  const refereeOfficial = await app.request('POST', '/officials', {
    token: alice.accessToken,
    body: { name: 'Bob Referee', phone: '9876543210', role: 'referee' },
  });
  const refereeAsg = await app.request('POST', '/matches/4821937/officials', {
    token: alice.accessToken,
    body: { officialId: refereeOfficial.body.official.id, role: 'referee' },
  });
  assert.equal(refereeAsg.status, 201);
  const afterCount = (await app.request('GET', '/me/notifications', { token: bob.accessToken })).body.items.length;
  assert.equal(afterCount, beforeCount, 'disabled category produces no in-app notification');
  assert.equal(store.__state.outbox.find((o) => o.event_type === 'official.assigned' && o.payload?.category === 'officials' && o.dedupe_key.includes(refereeAsg.body.assignment.id))?.status || store.__state.outbox.at(-1).status, 'processed');

  // Mark read.
  const read = await app.request('POST', '/me/notifications/read', { token: bob.accessToken });
  assert.equal(read.status, 200);
  const afterRead = await app.request('GET', '/me/notifications', { token: bob.accessToken });
  assert.equal(afterRead.body.unreadCount, 0);

  const badPrefs = await app.request('PATCH', '/me/notification-preferences', {
    token: bob.accessToken,
    body: { categories: { officials: 'yes' } },
  });
  assert.equal(badPrefs.status, 422);
});

test('HTTP: match stats are revision-aware, recomputed after undo, and career aggregates', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, alice } = ctx;

  await app.request('POST', '/matches/4821937/lease', { token: alice.accessToken });
  let r = await app.request('POST', '/matches/4821937/commands', { token: alice.accessToken, body: delivery(0, 1, { batRuns: 4 }) });
  assert.equal(r.status, 201);
  r = await app.request('POST', '/matches/4821937/commands', { token: alice.accessToken, body: delivery(1, 2, { batRuns: 6 }) });
  assert.equal(r.status, 201);

  let stats = await app.request('GET', '/matches/4821937/stats');
  assert.equal(stats.status, 200);
  assert.equal(stats.body.revision, 2);
  const batter = stats.body.players.find((p) => p.playerId === 'p1');
  assert.equal(batter.batting.runs, 10);
  assert.equal(batter.batting.balls, 2);
  assert.equal(batter.batting.fours, 1);
  assert.equal(batter.batting.sixes, 1);
  const bowler = stats.body.players.find((p) => p.playerId === 'p3');
  assert.equal(bowler.bowling.wickets, 0);
  assert.equal(bowler.bowling.runs, 10);
  const firstComputedAt = stats.body.computedAt;
  const cached = await app.request('GET', '/matches/4821937/stats');
  assert.equal(cached.body.computedAt, firstComputedAt, 'same revision reuses snapshot');

  // Undo the six â†’ stats recompute at the new revision and exclude voided delivery.
  const undo = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: { commandId: 'cmd-phase8-undo1', type: 'UNDO', expectedRevision: 2, leaseEpoch: 1, payload: {} },
  });
  assert.equal(undo.status, 201);
  stats = await app.request('GET', '/matches/4821937/stats');
  assert.equal(stats.body.revision, 3);
  assert.equal(stats.body.players.find((p) => p.playerId === 'p1').batting.runs, 4);
  assert.equal(stats.body.players.find((p) => p.playerId === 'p3').bowling.runs, 4);

  const career = await app.request('GET', '/players/p1/career');
  assert.equal(career.status, 200);
  assert.equal(career.body.player.name, 'Striker');
  assert.equal(career.body.career.matches, 1);
  assert.equal(career.body.career.batting.runs, 4);
  assert.equal(career.body.career.batting.balls, 1);

  const missingCareer = await app.request('GET', '/players/nope/career');
  assert.equal(missingCareer.status, 404);
});

test('HTTP: completing a match enqueues exactly one match.completed notification', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, alice, store } = ctx;
  store.seedMatch({ id: '7654321', team_a_id: 'ta', team_b_id: 'tb', overs: 1, status: 'live', created_by: 'u_alice' });
  store.seedInnings({ id: '7654321_i1', match_id: '7654321', number: 1, batting_team_id: 'ta', bowling_team_id: 'tb', target: null });
  await app.request('POST', '/matches/7654321/lease', { token: alice.accessToken });
  let rev = 0;
  const send = async (payload, id) => {
    const res = await app.request('POST', '/matches/7654321/commands', {
      token: alice.accessToken,
      body: { commandId: id, type: 'DELIVERY', expectedRevision: rev, leaseEpoch: 1, payload: { strikerId: 'p1', nonStrikerId: 'p2', bowlerId: 'p3', batRuns: 0, ...payload } },
    });
    assert.equal(res.status, 201, JSON.stringify(res.body));
    rev = res.body.revision;
    return res;
  };
  for (let i = 1; i <= 6; i += 1) await send({ batRuns: 1 }, `cmd-p8-i1-${i}`);
  await send({ batRuns: 6 }, 'cmd-p8-i2-1');
  const done = await send({ batRuns: 1 }, 'cmd-p8-i2-2');
  assert.equal(done.body.result.matchStatus, 'completed');

  const outboxRows = store.__state.outbox.filter((o) => o.event_type === 'match.completed');
  assert.equal(outboxRows.length, 1);
  assert.equal(outboxRows[0].dedupe_key, 'match.completed:7654321');
  assert.equal(outboxRows[0].status, 'processed');
  const notes = await app.request('GET', '/me/notifications', { token: alice.accessToken });
  const completed = notes.body.items.filter((n) => n.type === 'match.completed');
  assert.equal(completed.length, 1);
  assert.equal(completed[0].entityId, '7654321');
});

test('outbox dispatches queued WhatsApp messages respecting whatsapp preference', async () => {
  const store = createMemoryStore();
  let clock = 1_800_000_000_000;
  const user = store.seedUser({ id: 'u_wa', name: 'WA User', email: 'wa@example.com', phone_e164: '+919876543210' });
  const env = { APP_ENV: 'test', JWT_SECRET: 'o'.repeat(40), CREDENTIAL_ENCRYPTION_KEY: 'outbox-encryption-key-0123456789ab' };
  const manager = createProviderManager({ store, env, now: () => clock });
  const queue = createJobQueue({ store, providerManager: manager, env, now: () => clock });
  const outbox = createOutboxService({ store, now: () => clock, whatsappQueue: queue });

  await outbox.enqueue({
    eventType: 'tournament.registration_approved',
    aggregateType: 'tournament',
    aggregateId: 't1',
    recipientUserId: user.id,
    payload: { category: 'tournaments', entityId: 't1', teamName: 'Alpha XI' },
    dedupeKey: 'wa:approved:1',
  });
  let summary = await outbox.drain();
  if (summary.processed !== 1) throw new Error('expected processed event');
  if (store.__state.notifications.length !== 1) throw new Error('in-app notification missing');
  const sent = manager.getMockOutbox();
  if (sent.length !== 1) throw new Error('expected one WhatsApp message, got ' + sent.length);
  if (sent[0].to !== '+919876543210') throw new Error('wrong whatsapp recipient');
  if (!String(sent[0].text || '').includes('Alpha XI')) throw new Error('message text missing team');
  const jobsForOutbox = store.__state.jobs.filter((j) => String(j.idempotency_key || '').startsWith('outbox:'));
  if (jobsForOutbox.length !== 1 || jobsForOutbox[0].status !== 'accepted') throw new Error('whatsapp job not accepted');
  if (jobsForOutbox[0].payload_enc !== null) throw new Error('job payload should be cleared after send');

  // Turn WhatsApp off: next event only creates the in-app notification.
  await store.upsertNotificationPreferences({ user_id: user.id, in_app: 1, whatsapp: 0, push: 0, categories: {}, updated_at: clock });
  await outbox.enqueue({
    eventType: 'tournament.registration_rejected',
    aggregateType: 'tournament',
    aggregateId: 't2',
    recipientUserId: user.id,
    payload: { category: 'tournaments', entityId: 't2' },
    dedupeKey: 'wa:rejected:1',
  });
  summary = await outbox.drain();
  if (summary.processed !== 1) throw new Error('second event should process in-app');
  if (store.__state.notifications.length !== 2) throw new Error('expected second in-app notification');
  if (manager.getMockOutbox().length !== 1) throw new Error('WhatsApp should be skipped when preference is off');

  // Chain dedupe: same event outbox id cannot create a second WhatsApp job.
  const replayJob = await queue.enqueue({
    category: 'TOURNAMENT_NOTIFICATION',
    recipient: '+919876543210',
    templateKey: 'TEST',
    payload: { text: 'dup' },
    idempotencyKey: 'outbox:dup-key',
  });
  if (!replayJob.inserted) throw new Error('first enqueue should insert');
  const again = await queue.enqueue({
    category: 'TOURNAMENT_NOTIFICATION',
    recipient: '+919876543210',
    templateKey: 'TEST',
    payload: { text: 'dup' },
    idempotencyKey: 'outbox:dup-key',
  });
  if (again.inserted) throw new Error('duplicate idempotency key should not insert');
});
