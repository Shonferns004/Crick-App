import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';
import { normalizeDelivery } from '../../src/v1/scoring.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);

async function setup(tctx) {
  const store = createMemoryStore();
  for (const [id, name, username] of [
    ['u_alice', 'Alice', 'alice'],
    ['u_bob', 'Bob', 'bob'],
  ]) {
    store.seedUser({ id, name, username, email: `${username}@example.com`, password_hash: PASSWORD_HASH });
  }
  store.seedTeam({ id: 'ta', name: 'Alpha XI', short_name: 'ALP', owner_user_id: 'u_alice' });
  store.seedTeam({ id: 'tb', name: 'Bravo XI', short_name: 'BRV', owner_user_id: 'u_bob' });
  // Alice organises the cup and Bob is her scorer.
  store.seedTournament({ id: 'cup', name: 'Test Cup', owner_user_id: 'u_alice', created_by: 'u_alice' });
  store.__state.tournamentMembers.push({ id: 'mem_bob', tournament_id: 'cup', user_id: 'u_bob', role: 'scorer', status: 'active' });
  store.seedMatch({ id: '4821937', team_a_id: 'ta', team_b_id: 'tb', overs: 2, status: 'live', created_by: 'u_alice', venue: 'Oval', tournament: 'Test Cup', tournament_id: 'cup' });
  store.seedInnings({ id: '4821937_i1', match_id: '4821937', number: 1, batting_team_id: 'ta', bowling_team_id: 'tb', target: null });
  let clock = 1_800_000_000_000;
  const app = await startTestApp({ store, now: () => clock });
  tctx.after(() => app.close());
  const login = async (email) => (await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } })).body;
  return {
    store,
    app,
    clock,
    advance: (ms) => {
      clock += ms;
    },
    alice: await login('alice@example.com'),
    bob: await login('bob@example.com'),
  };
}

const delivery = (expectedRevision, leaseEpoch, payload, commandId) => ({
  commandId,
  type: 'DELIVERY',
  expectedRevision,
  leaseEpoch,
  payload: { strikerId: 'p1', nonStrikerId: 'p2', bowlerId: 'p3', batRuns: 0, ...payload },
});

test('normalizeDelivery validates extras, dismissals and credit rules', () => {
  const plain = normalizeDelivery({ strikerId: 'p1', bowlerId: 'p3', batRuns: 4 });
  assert.equal(plain.runs_bat, 4);
  assert.equal(plain.extra_type, 'none');
  assert.equal(plain.is_wicket, 0);

  const wide = normalizeDelivery({ strikerId: 'p1', bowlerId: 'p3', batRuns: 4, extras: ['wide'] });
  assert.equal(wide.extra_type, 'wide');
  assert.equal(wide.extra_runs, 1);
  assert.equal(wide.runs_bat, 0, 'wides never credit the bat');

  const wide2 = normalizeDelivery({ strikerId: 'p1', bowlerId: 'p3', extras: [{ type: 'wd', runs: 3 }] });
  assert.equal(wide2.extra_type, 'wide');
  assert.equal(wide2.extra_runs, 3);

  const noball = normalizeDelivery({ strikerId: 'p1', bowlerId: 'p3', batRuns: 6, extras: [{ type: 'nb', runs: 1 }] });
  assert.equal(noball.extra_type, 'noBall');
  assert.equal(noball.runs_bat, 6);
  assert.equal(noball.extra_runs, 1);

  const wicket = normalizeDelivery({
    strikerId: 'p1',
    bowlerId: 'p3',
    dismissal: { type: 'caught', fielderId: 'p9' },
  });
  assert.equal(wicket.is_wicket, 1);
  assert.equal(wicket.dismissed_player_id, 'p1');
  assert.equal(wicket.fielder_id, 'p9');

  assert.throws(() => normalizeDelivery({ strikerId: 'p1', bowlerId: 'p3', batRuns: -1 }), /batRuns/);
  assert.throws(() => normalizeDelivery({ strikerId: 'p1', bowlerId: 'p3', extras: [{ type: 'bogus' }] }), /Unsupported extra/);
  assert.throws(() => normalizeDelivery({ strikerId: 'p1', bowlerId: 'p3', extras: ['wide', 'bye'] }), /At most one extra/);
  assert.throws(() => normalizeDelivery({ strikerId: 'p1', bowlerId: 'p1' }), /must differ/);
  assert.throws(() => normalizeDelivery({ strikerId: 'p1', bowlerId: 'p3', dismissal: { type: '' } }), /dismissal.type/);
});

test('lease fencing, idempotent commands, revision checks and scorecard projection', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, alice, bob, store, advance } = ctx;

  // Bob cannot command without a lease.
  const noLease = await app.request('POST', '/matches/4821937/commands', {
    token: bob.accessToken,
    body: delivery(0, 1, { batRuns: 1 }, 'cmd-bob-0001'),
  });
  assert.equal(noLease.status, 409);
  assert.equal(noLease.body.error.code, 'LEASE_REQUIRED');

  const lease = await app.request('POST', '/matches/4821937/lease', { token: alice.accessToken, body: { ttlSeconds: 120 } });
  assert.equal(lease.status, 200, JSON.stringify(lease.body));
  assert.equal(lease.body.lease.epoch, 1);
  assert.equal(lease.body.lease.scorerUserId, 'u_alice');
  assert.equal(lease.body.revision, 0);
  const renew = await app.request('POST', '/matches/4821937/lease', { token: alice.accessToken, body: { ttlSeconds: 120 } });
  assert.equal(renew.body.lease.epoch, 1, 'same holder renews the same epoch');

  const held = await app.request('POST', '/matches/4821937/lease', { token: bob.accessToken });
  assert.equal(held.status, 409);
  assert.equal(held.body.error.code, 'LEASE_HELD');

  // Alice is not the lease holder? Bob sending with any epoch gets LEASE_REQUIRED.
  const bobCmd = await app.request('POST', '/matches/4821937/commands', {
    token: bob.accessToken,
    body: delivery(0, 1, { batRuns: 1 }, 'cmd-bob-0002'),
  });
  assert.equal(bobCmd.status, 409);
  assert.equal(bobCmd.body.error.code, 'LEASE_REQUIRED');

  // Revision conflict before any command.
  const stale = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: delivery(5, 1, { batRuns: 1 }, 'cmd-stale-01'),
  });
  assert.equal(stale.status, 409);
  assert.equal(stale.body.error.code, 'REVISION_CONFLICT');
  assert.equal(stale.body.error.details.currentRevision, 0);

  // Epoch mismatch.
  const badEpoch = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: delivery(0, 2, { batRuns: 1 }, 'cmd-epoch-01'),
  });
  assert.equal(badEpoch.status, 409);
  assert.equal(badEpoch.body.error.code, 'EPOCH_STALE');

  // Valid delivery: four runs.
  const four = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: delivery(0, 1, { batRuns: 4 }, 'cmd-00000001'),
  });
  assert.equal(four.status, 201, JSON.stringify(four.body));
  assert.equal(four.body.revision, 1);
  assert.equal(four.body.result.score.runs, 4);
  assert.equal(four.body.result.score.legalBalls, 1);
  assert.equal(four.body.event.seq, 1);
  assert.equal(four.body.event.batRuns, 4);

  // Duplicate identical command replays the original result (even with stale expectedRevision).
  const replay = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: delivery(0, 1, { batRuns: 4 }, 'cmd-00000001'),
  });
  assert.equal(replay.status, 200);
  assert.equal(replay.body.duplicate, true);
  assert.equal(replay.body.revision, 1);
  assert.equal(replay.body.result.eventId, four.body.result.eventId);
  assert.equal(store.__state.events.length, 1);

  // Same commandId with a different payload is rejected.
  const reused = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: delivery(1, 1, { batRuns: 6 }, 'cmd-00000001'),
  });
  assert.equal(reused.status, 409);
  assert.equal(reused.body.error.code, 'COMMAND_ID_REUSED');

  // Wide adds a run without a legal ball; no-ball adds bat runs + 1; bye adds a legal ball.
  const sequence = [
    [{ extras: ['wide'] }, { runs: 5, legalBalls: 1 }],
    [{ batRuns: 4, extras: [{ type: 'noBall', runs: 1 }] }, { runs: 10, legalBalls: 1 }],
    [{ extras: [{ type: 'bye', runs: 2 }] }, { runs: 12, legalBalls: 2 }],
    [{ dismissal: { type: 'bowled' } }, { runs: 12, legalBalls: 3, wickets: 1 }],
  ];
  let revision = 1;
  for (let i = 0; i < sequence.length; i += 1) {
    const res = await app.request('POST', '/matches/4821937/commands', {
      token: alice.accessToken,
      body: delivery(revision, 1, sequence[i][0], `cmd-seq-000${i + 1}`),
    });
    assert.equal(res.status, 201, JSON.stringify(res.body));
    revision = res.body.revision;
    for (const [key, value] of Object.entries(sequence[i][1])) {
      assert.equal(res.body.result.score[key], value, `after step ${i + 1} ${key}`);
    }
  }

  const card = await app.request('GET', '/matches/4821937/scorecard');
  assert.equal(card.status, 200);
  assert.equal(card.body.revision, revision);
  assert.equal(card.body.innings.length, 1);
  assert.equal(card.body.innings[0].score.runs, 12);
  assert.equal(card.body.innings[0].score.wickets, 1);
  assert.equal(card.body.innings[0].score.legalBalls, 3);

  // Lease expiry: commands blocked; Bob takes over with epoch 2.
  advance(130_000);
  const expired = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: delivery(revision, 1, { batRuns: 1 }, 'cmd-expired-1'),
  });
  assert.equal(expired.status, 409);
  assert.equal(expired.body.error.code, 'LEASE_EXPIRED');

  const takeover = await app.request('POST', '/matches/4821937/lease', { token: bob.accessToken });
  assert.equal(takeover.status, 200);
  assert.equal(takeover.body.lease.epoch, 2);
  assert.equal(takeover.body.revision, revision);

  const oldEpoch = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: delivery(revision, 1, { batRuns: 1 }, 'cmd-old-epoch'),
  });
  assert.equal(oldEpoch.status, 409);
  assert.equal(oldEpoch.body.error.code, 'EPOCH_STALE');

  const bobRun = await app.request('POST', '/matches/4821937/commands', {
    token: bob.accessToken,
    body: delivery(revision, 2, { batRuns: 1 }, 'cmd-bob-0003'),
  });
  assert.equal(bobRun.status, 201, JSON.stringify(bobRun.body));
  assert.equal(bobRun.body.revision, revision + 1);
  revision = bobRun.body.revision;

  // Release → commands blocked; next acquire bumps epoch again.
  const released = await app.request('DELETE', '/matches/4821937/lease', { token: bob.accessToken });
  assert.equal(released.status, 200);
  const afterRelease = await app.request('POST', '/matches/4821937/commands', {
    token: bob.accessToken,
    body: delivery(revision, 2, { batRuns: 1 }, 'cmd-after-rel'),
  });
  assert.equal(afterRelease.status, 409);
  assert.equal(afterRelease.body.error.code, 'LEASE_REQUIRED');

  const aliceAgain = await app.request('POST', '/matches/4821937/lease', { token: alice.accessToken });
  assert.equal(aliceAgain.body.lease.epoch, 3);
  revision = aliceAgain.body.revision;

  // Compensating UNDO: void flag preserves history; revision bumps; replay is idempotent.
  const undo = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: { commandId: 'cmd-undo-001', type: 'UNDO', expectedRevision: revision, leaseEpoch: 3, payload: {} },
  });
  assert.equal(undo.status, 201, JSON.stringify(undo.body));
  assert.equal(undo.body.result.undoneEventId, bobRun.body.event.id);
  assert.equal(undo.body.result.score.runs, 12);
  revision = undo.body.revision;
  const undoneEvent = store.__state.events.find((e) => e.id === bobRun.body.event.id);
  assert.ok(undoneEvent.voided_at > 0, 'voided event is kept, not deleted');
  assert.equal(undoneEvent.voided_by, 'cmd-undo-001');
  const undoReplay = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: { commandId: 'cmd-undo-001', type: 'UNDO', expectedRevision: revision - 1, leaseEpoch: 3, payload: {} },
  });
  assert.equal(undoReplay.status, 200);
  assert.equal(undoReplay.body.duplicate, true);

  // CORRECTION: void the first (oldest) delivery without replacement.
  const firstEventId = four.body.result.eventId;
  const voidOlder = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: {
      commandId: 'cmd-correct-1',
      type: 'CORRECTION',
      expectedRevision: revision,
      leaseEpoch: 3,
      payload: { targetEventId: firstEventId, reason: 'Scored as four, actually dot' },
    },
  });
  assert.equal(voidOlder.status, 201, JSON.stringify(voidOlder.body));
  assert.equal(voidOlder.body.result.voidedEventId, firstEventId);
  assert.equal(voidOlder.body.result.score.runs, 8);
  revision = voidOlder.body.revision;

  // Correcting the same event again is rejected.
  const again = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: {
      commandId: 'cmd-correct-2',
      type: 'CORRECTION',
      expectedRevision: revision,
      leaseEpoch: 3,
      payload: { targetEventId: firstEventId },
    },
  });
  assert.equal(again.status, 409);
  assert.equal(again.body.error.code, 'EVENT_ALREADY_VOIDED');

  // Replace the latest active delivery (wicket → six).
  const active = store.__state.events.filter((e) => !e.voided_at);
  const latest = active[active.length - 1];
  const replaced = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: {
      commandId: 'cmd-correct-3',
      type: 'CORRECTION',
      expectedRevision: revision,
      leaseEpoch: 3,
      payload: {
        targetEventId: latest.id,
        replacement: { strikerId: 'p1', nonStrikerId: 'p2', bowlerId: 'p3', batRuns: 6 },
      },
    },
  });
  assert.equal(replaced.status, 201, JSON.stringify(replaced.body));
  assert.ok(replaced.body.result.replacementEventId);
  assert.equal(replaced.body.result.score.wickets, 0);
  assert.equal(replaced.body.result.score.runs, 14);
  assert.equal(replaced.body.event.batRuns, 6);
  revision = replaced.body.revision;

  // Replacing a non-latest active event is rejected.
  const olderActive = store.__state.events.filter((e) => !e.voided_at && e.id !== replaced.body.event.id);
  const notLatest = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: {
      commandId: 'cmd-correct-4',
      type: 'CORRECTION',
      expectedRevision: revision,
      leaseEpoch: 3,
      payload: {
        targetEventId: olderActive[olderActive.length - 1].id,
        replacement: { strikerId: 'p1', bowlerId: 'p3', batRuns: 1 },
      },
    },
  });
  assert.equal(notLatest.status, 422);

  await app.close();
});

test('innings break, auto completion, undo across innings and match result', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, alice, store } = ctx;
  store.seedMatch({ id: '7654321', team_a_id: 'ta', team_b_id: 'tb', overs: 1, status: 'live', created_by: 'u_alice' });
  store.seedInnings({ id: '7654321_i1', match_id: '7654321', number: 1, batting_team_id: 'ta', bowling_team_id: 'tb', target: null });
  await app.request('POST', '/matches/7654321/lease', { token: alice.accessToken });
  let revision = 0;
  const send = (body) =>
    app.request('POST', '/matches/7654321/commands', { token: alice.accessToken, body: { ...body, leaseEpoch: 1 } });

  for (let i = 0; i < 6; i += 1) {
    const res = await send(delivery(revision, 1, { batRuns: 1 }, `cmd-i1-000${i + 1}`));
    assert.equal(res.status, 201, JSON.stringify(res.body));
    revision = res.body.revision;
  }
  let card = await app.request('GET', '/matches/7654321/scorecard');
  assert.equal(card.body.innings.length, 2, 'second innings created automatically');
  assert.equal(card.body.innings[0].score.runs, 6);
  assert.equal(card.body.innings[1].target, 7);
  assert.equal(card.body.innings[1].score.runs, 0);

  // Undo immediately after the innings break removes the empty second innings and voids the last ball.
  const undoBreak = await send({ commandId: 'cmd-undo-break', type: 'UNDO', expectedRevision: revision, payload: {} });
  assert.equal(undoBreak.status, 201, JSON.stringify(undoBreak.body));
  revision = undoBreak.body.revision;
  card = await app.request('GET', '/matches/7654321/scorecard');
  assert.equal(card.body.innings.length, 1);
  assert.equal(card.body.innings[0].score.runs, 5);

  // Re-score the final ball → innings 2 again.
  const sixth = await send(delivery(revision, 1, { batRuns: 1 }, 'cmd-i1-0007'));
  assert.equal(sixth.status, 201);
  revision = sixth.body.revision;

  // Chase: 6 then 1 → target reached (7) on ball 2, match completed.
  const chase1 = await send(delivery(revision, 1, { batRuns: 6 }, 'cmd-i2-0001'));
  assert.equal(chase1.status, 201);
  revision = chase1.body.revision;
  const chase2 = await send(delivery(revision, 1, { batRuns: 1 }, 'cmd-i2-0002'));
  assert.equal(chase2.status, 201, JSON.stringify(chase2.body));
  assert.equal(chase2.body.result.matchStatus, 'completed');
  assert.match(chase2.body.result.resultText, /won/);
  revision = chase2.body.revision;

  card = await app.request('GET', '/matches/7654321/scorecard');
  assert.equal(card.body.status, 'completed');
  assert.ok(card.body.resultText.includes('won'));

  // Undo the winning ball → match returns to live.
  const undoWin = await send({ commandId: 'cmd-undo-win', type: 'UNDO', expectedRevision: revision, payload: {} });
  assert.equal(undoWin.status, 201, JSON.stringify(undoWin.body));
  assert.equal(undoWin.body.result.matchStatus, 'live');
  card = await app.request('GET', '/matches/7654321/scorecard');
  assert.equal(card.body.status, 'live');
  assert.equal(card.body.resultText, '');
  await app.close();
});

test('a finished match takes no more balls, a tie is a tie, and a short side is all out', async (tctx) => {
  const { app, alice, store } = await setup(tctx);
  store.seedMatch({ id: '7654321', team_a_id: 'ta', team_b_id: 'tb', overs: 1, status: 'live', created_by: 'u_alice' });
  store.seedInnings({ id: '7654321_i1', match_id: '7654321', number: 1, batting_team_id: 'ta', bowling_team_id: 'tb', target: null });
  store.__state.matchPlayers.push(
    ...['a1', 'a2', 'a3'].map((id, i) => ({ match_id: '7654321', team_id: 'ta', player_id: id, batting_order: i })),
    ...['b1', 'b2', 'b3', 'b4'].map((id, i) => ({ match_id: '7654321', team_id: 'tb', player_id: id, batting_order: i })),
  );
  await app.request('POST', '/matches/7654321/lease', { token: alice.accessToken });
  let revision = 0;
  const send = async (payload, type = 'DELIVERY') => {
    const res = await app.request('POST', '/matches/7654321/commands', {
      token: alice.accessToken,
      body: { ...delivery(revision, 1, payload, `cmd-short-${revision}-${Math.random().toString(36).slice(2)}`), type },
    });
    revision = res.body.revision ?? revision;
    return res;
  };

  await send({ batRuns: 2 });
  const hurt = await send({ dismissal: { type: 'retiredHurt' } });
  assert.equal(hurt.body.result.score.wickets, 0);
  await send({ dismissal: { type: 'bowled' } });
  const allOut = await send({ dismissal: { type: 'bowled' } });
  assert.equal(allOut.body.result.score.complete, true, 'two wickets end a side of three');
  let card = (await app.request('GET', '/matches/7654321/scorecard')).body;
  assert.equal(card.innings[0].score.complete, true);
  assert.equal(card.innings[1].target, 3);

  await send({ batRuns: 2 });
  for (let i = 0; i < 4; i += 1) await send({ batRuns: 0 });
  const tied = await send({ batRuns: 0 });
  assert.equal(tied.body.result.matchStatus, 'completed');
  assert.equal(tied.body.result.resultText, 'Match tied');

  const late = await send({ batRuns: 6 });
  assert.equal(late.status, 409);
  assert.equal(late.body.error.code, 'MATCH_FINISHED');
  card = (await app.request('GET', '/matches/7654321/scorecard')).body;
  assert.equal(card.innings[1].score.runs, 2);

  // An undo opens the match again.
  assert.equal((await app.request('POST', '/matches/7654321/commands', {
    token: alice.accessToken,
    body: { commandId: 'cmd-short-undo', type: 'UNDO', expectedRevision: revision, leaseEpoch: 1, payload: {} },
  })).status, 201);
  revision += 1;
  assert.equal((await send({ batRuns: 1 })).body.result.resultText, 'BRV won');
});

function openSse(url, headers = {}) {
  return new Promise((resolve, reject) => {
    const req = http.get(url, { headers }, (res) => {
      const frames = [];
      let buffer = '';
      res.setEncoding('utf8');
      res.on('data', (chunk) => {
        buffer += chunk;
        let idx;
        while ((idx = buffer.indexOf('\n\n')) >= 0) {
          frames.push(buffer.slice(0, idx));
          buffer = buffer.slice(idx + 2);
        }
      });
      resolve({
        status: res.statusCode,
        headers: res.headers,
        frames,
        waitFor(predicate, timeoutMs = 3000) {
          return new Promise((res2, rej2) => {
            const existing = frames.find(predicate);
            if (existing) return res2(existing);
            const timer = setTimeout(() => {
              res.off('data', check);
              rej2(new Error(`SSE timeout; frames=${JSON.stringify(frames)}`));
            }, timeoutMs);
            const check = () => {
              const found = frames.find(predicate);
              if (found) {
                clearTimeout(timer);
                res.off('data', check);
                res2(found);
              }
            };
            res.on('data', check);
          });
        },
        close: () => req.destroy(),
      });
    });
    req.on('error', reject);
  });
}

test('revisioned SSE: snapshot, committed events, Last-Event-ID replay', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, alice } = ctx;
  const base = `http://127.0.0.1:${new URL(app.base).port}`;
  const sseUrl = `${base}/api/v1/matches/4821937/stream`;

  const stream = await openSse(sseUrl);
  assert.equal(stream.status, 200);
  assert.match(stream.headers['content-type'], /text\/event-stream/);
  const snapshot = await stream.waitFor((f) => f.includes('event: snapshot'));
  assert.match(snapshot, /"revision":0/);

  await app.request('POST', '/matches/4821937/lease', { token: alice.accessToken });
  const live = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: delivery(0, 1, { batRuns: 4 }, 'cmd-sse-0001'),
  });
  assert.equal(live.status, 201);

  const event = await stream.waitFor((f) => f.includes('event: score.delivery'));
  assert.match(event, /^id: 1/m);
  assert.match(event, /"schemaVersion":1/);
  assert.match(event, /"revision":1/);
  assert.match(event, /"type":"score.delivery"/);
  assert.match(event, /"committedAt":/);
  assert.ok(!event.includes('snapshot'));
  stream.close();

  // Resume from Last-Event-ID 0: contiguous replay of committed event 1.
  const resumed = await openSse(sseUrl, { 'Last-Event-ID': '0' });
  const replayed = await resumed.waitFor((f) => f.includes('event: score.delivery'));
  assert.match(replayed, /^id: 1/m);
  assert.ok(!resumed.frames.some((f) => f.includes('event: snapshot')));
  resumed.close();

  // Resume from the current revision: no snapshot and no old events.
  const current = await openSse(sseUrl, { 'Last-Event-ID': '1' });
  await new Promise((resolve) => setTimeout(resolve, 80));
  assert.equal(current.frames.length, 0);
  current.close();

  // Resume from a future/unknown revision: falls back to a fresh snapshot.
  const future = await openSse(sseUrl, { 'Last-Event-ID': '50' });
  const fresh = await future.waitFor((f) => f.includes('event: snapshot'));
  assert.match(fresh, /"revision":1/);
  future.close();

  await app.close();
});

test('committed v1 scoring commands invoke the overlay fan-out hook once (duplicates excluded)', async (tctx) => {
  const store = createMemoryStore();
  store.seedUser({ id: 'u_alice', name: 'Alice', username: 'alice', email: 'alice@example.com', password_hash: PASSWORD_HASH });
  store.seedTeam({ id: 'ta', name: 'Alpha XI', short_name: 'ALP', owner_user_id: 'u_alice' });
  store.seedTeam({ id: 'tb', name: 'Bravo XI', short_name: 'BRV' });
  store.seedMatch({ id: '4821937', team_a_id: 'ta', team_b_id: 'tb', overs: 2, status: 'live', created_by: 'u_alice' });
  store.seedInnings({ id: '4821937_i1', match_id: '4821937', number: 1, batting_team_id: 'ta', bowling_team_id: 'tb', target: null });
  const captured = [];
  const app = await startTestApp({ store, onScoreCommitted: async (event) => { captured.push(event); } });
  tctx.after(() => app.close());
  const alice = (await app.request('POST', '/auth/login', { body: { email: 'alice@example.com', password: PASSWORD } })).body;
  await app.request('POST', '/matches/4821937/lease', { token: alice.accessToken });
  const body = delivery(0, 1, { batRuns: 4 }, 'cmd-fanout-0001');
  const first = await app.request('POST', '/matches/4821937/commands', { token: alice.accessToken, body });
  assert.equal(first.status, 201);
  assert.equal(captured.length, 1);
  assert.equal(captured[0].match_id, '4821937');
  assert.equal(captured[0].event_type, 'score.delivery');
  assert.equal(captured[0].revision, 1);
  const replay = await app.request('POST', '/matches/4821937/commands', { token: alice.accessToken, body });
  assert.equal(replay.status, 200);
  assert.equal(captured.length, 1, 'duplicate command must not fan out again');
});

test('lease inspection and explicit handover bump the fencing epoch', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, alice, bob, store } = ctx;
  const lease = await app.request('POST', '/matches/4821937/lease', { token: alice.accessToken });
  assert.equal(lease.status, 200);

  const inspected = await app.request('GET', '/matches/4821937/lease', { token: bob.accessToken });
  assert.equal(inspected.status, 200);
  assert.equal(inspected.body.lease.scorerUserId, 'u_alice');
  assert.equal(inspected.body.lease.epoch, 1);
  assert.equal(inspected.body.revision, 0);

  const bobHandover = await app.request('POST', '/matches/4821937/handover', {
    token: bob.accessToken,
    body: { toUserId: 'u_bob' },
  });
  assert.equal(bobHandover.status, 409);
  assert.equal(bobHandover.body.error.code, 'LEASE_REQUIRED');

  const missingTarget = await app.request('POST', '/matches/4821937/handover', {
    token: alice.accessToken,
    body: { toUserId: 'u_nope' },
  });
  assert.equal(missingTarget.status, 404);

  const handed = await app.request('POST', '/matches/4821937/handover', {
    token: alice.accessToken,
    body: { toUserId: 'u_bob', ttlSeconds: 600 },
  });
  assert.equal(handed.status, 200, JSON.stringify(handed.body));
  assert.equal(handed.body.lease.scorerUserId, 'u_bob');
  assert.equal(handed.body.lease.epoch, 2);
  assert.equal(handed.body.previousEpoch, 1);

  // Old holder's commands are fenced off with EPOCH_STALE.
  const stale = await app.request('POST', '/matches/4821937/commands', {
    token: alice.accessToken,
    body: delivery(0, 1, { batRuns: 1 }, 'cmd-handover-a'),
  });
  assert.equal(stale.status, 409);
  assert.equal(stale.body.error.code, 'EPOCH_STALE');

  // New holder can score with the new epoch.
  const scored = await app.request('POST', '/matches/4821937/commands', {
    token: bob.accessToken,
    body: delivery(0, 2, { batRuns: 4 }, 'cmd-handover-b'),
  });
  assert.equal(scored.status, 201, JSON.stringify(scored.body));
  assert.equal(scored.body.revision, 1);
  assert.ok(store.__state.audits.some((a) => a.action === 'match.lease_handover'));
});

test('finalisation requires a completed match and the active scorer (idempotent), records audit revision', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, alice, bob, store } = ctx;
  store.seedMatch({ id: '7654321', team_a_id: 'ta', team_b_id: 'tb', overs: 1, status: 'live', created_by: 'u_alice' });
  store.seedInnings({ id: '7654321_i1', match_id: '7654321', number: 1, batting_team_id: 'ta', bowling_team_id: 'tb', target: null });
  await app.request('POST', '/matches/7654321/lease', { token: alice.accessToken });
  const send = async (rev, payload, id) => {
    const res = await app.request('POST', '/matches/7654321/commands', {
      token: alice.accessToken,
      body: { commandId: id, type: 'DELIVERY', expectedRevision: rev, leaseEpoch: 1, payload: { strikerId: 'p1', nonStrikerId: 'p2', bowlerId: 'p3', batRuns: 0, ...payload } },
    });
    if (res.status !== 201) throw new Error('delivery failed: ' + JSON.stringify(res.body));
    return res.body;
  };
  const bobEarly = await app.request('POST', '/matches/7654321/finalise', { token: bob.accessToken });
  if (bobEarly.status !== 409 || bobEarly.body.error.code !== 'LEASE_REQUIRED') throw new Error('expected LEASE_REQUIRED');
  const early = await app.request('POST', '/matches/7654321/finalise', { token: alice.accessToken });
  if (early.status !== 409 || early.body.error.code !== 'MATCH_NOT_COMPLETE') throw new Error('expected MATCH_NOT_COMPLETE');

  let rev = 0;
  for (let i = 1; i <= 6; i += 1) rev = (await send(rev, { batRuns: 1 }, 'cmd-fin-i1-' + i)).revision;
  rev = (await send(rev, { batRuns: 6 }, 'cmd-fin-i2-1')).revision;
  const done = await send(rev, { batRuns: 1 }, 'cmd-fin-i2-2');
  if (done.result.matchStatus !== 'completed') throw new Error('match should complete');
  rev = done.revision;

  const bobFinal = await app.request('POST', '/matches/7654321/finalise', { token: bob.accessToken });
  if (bobFinal.status !== 409 || bobFinal.body.error.code !== 'LEASE_REQUIRED') throw new Error('non-holder finalise should fail');

  const finalised = await app.request('POST', '/matches/7654321/finalise', { token: alice.accessToken });
  if (finalised.status !== 200) throw new Error('finalise failed: ' + JSON.stringify(finalised.body));
  if (finalised.body.alreadyFinalised !== false) throw new Error('expected fresh finalisation');
  if (finalised.body.revision !== rev + 1) throw new Error('revision should bump');
  if (finalised.body.finalisedBy !== 'u_alice') throw new Error('finalisedBy mismatch');
  if (!(finalised.body.finalisedAt > 0)) throw new Error('finalisedAt missing');
  const row = store.__state.matches.find((m) => m.id === '7654321');
  if (row.finalised_by !== 'u_alice' || !(row.finalised_at > 0)) throw new Error('match row not marked finalised');
  const scoreEvents = store.__state.scoreEvents.filter((e) => e.match_id === '7654321');
  if (scoreEvents[scoreEvents.length - 1].event_type !== 'match.final') throw new Error('match.final event missing');

  const again = await app.request('POST', '/matches/7654321/finalise', { token: bob.accessToken });
  if (again.status !== 200 || again.body.alreadyFinalised !== true || again.body.revision !== rev + 1) throw new Error('idempotent finalise expected');
  if (!store.__state.audits.some((a) => a.action === 'match.finalised')) throw new Error('audit row missing');
});
