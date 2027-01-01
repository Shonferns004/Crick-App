import assert from 'node:assert/strict';
import { test } from 'node:test';
import express from 'express';

const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';
// Never the real database: without a test database nothing here connects.
process.env.DATABASE_URL = TEST_DATABASE_URL || 'postgres://test:test@127.0.0.1:1/test';
if (TEST_DATABASE_URL) process.env.PGSSL ??= '0';
const { nextPair } = await import('../src/manual_scoring.js');

const ball = (o = {}) => ({
  batter_id: 'a', non_striker_id: 'b', bowler_id: 'x', runs_bat: 0, extra_runs: 0, extra_type: 'none', is_wicket: 0, ...o,
});

test('the panel works out who faces the next ball', () => {
  const squad = ['a', 'b', 'c', 'd'];
  const pair = (events, body) => Object.values(nextPair(events, squad, body));
  assert.deepEqual(pair([]), ['a', 'b']);
  assert.deepEqual(pair([ball({ runs_bat: 1 })]), ['b', 'a']);
  assert.deepEqual(pair([ball({ extra_type: 'wide', extra_runs: 1 })]), ['a', 'b']);
  assert.deepEqual(pair([ball({ is_wicket: 1, wicket_type: 'bowled', dismissed_player_id: 'a' })]), ['c', 'b']);
  assert.deepEqual(pair([ball({ is_wicket: 1, wicket_type: 'runOut', dismissed_player_id: 'b' })]), ['a', 'c']);
  // A wicket on the last ball of the over: the new batter waits at the other end.
  const over = [...Array(5).fill(ball()), ball({ is_wicket: 1, wicket_type: 'bowled', dismissed_player_id: 'a' })];
  assert.deepEqual(pair(over), ['b', 'c']);
  // Six runs off an over, a single last: the same batter keeps the strike.
  assert.deepEqual(pair([...Array(5).fill(ball()), ball({ runs_bat: 1 })]), ['a', 'b']);
  assert.deepEqual(pair([ball()], { batterId: 'b' }), ['b', 'a']);
  assert.deepEqual(pair([ball()], { batterId: 'd', nonStrikerId: 'a' }), ['d', 'a']);
});

/**
 * Runs only with a throwaway PostgreSQL (create the Supabase role "anon" in it first):
 *   TEST_DATABASE_URL=postgres://... PGSSL=0 node --test test/manual_scoring.test.js
 */
test('the rules and details of a match are kept', { skip: !TEST_DATABASE_URL }, async (t) => {
  const { closeDb, initDb, pool } = await import('../src/db.js');
  const { api, matchHooks } = await import('../src/routes.js');
  const { createPgStore } = await import('../src/v1/store.js');
  const { signUser } = await import('../src/auth.js');
  await initDb();
  const store = createPgStore();
  Object.assign(matchHooks, { store, changed: async () => {} });
  const app = express();
  app.use(express.json());
  app.use('/api', api);
  const server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  t.after(() => {
    server.closeAllConnections();
    server.close();
  });

  const run = `r${Date.now().toString(36)}`;
  const id = (name) => `${name}_${run}`;
  const matchId = id('m');
  for (const who of ['raj', 'mina']) {
    await pool.query("INSERT INTO users (id, name, email, password_hash, created_at) VALUES ($1, $2, $3, 'x', 1)", [
      id(who), who, `${who}.${run}@example.com`,
    ]);
  }
  const phone = { 'content-type': 'application/json', authorization: `Bearer ${signUser({ id: id('raj'), name: 'Raj', role: 'user' })}` };
  const base = `http://127.0.0.1:${server.address().port}/api`;
  let epoch = 0;
  const save = async (details, events, status = 'live') => {
    const res = await fetch(`${base}/match`, {
      method: 'POST',
      headers: phone,
      body: JSON.stringify({
        match: { id: matchId, teamAId: id('A'), teamBId: id('B'), overs: 2, status, createdAt: 1, ...(details ? { details } : {}) },
        teams: ['A', 'B'].map((team) => ({ id: id(team), name: `Team ${team}`, shortName: team })),
        players: ['A', 'B'].flatMap((team) => [1, 2, 3].map((n) => ({ id: id(`${team}${n}`), name: `${team}${n}`, teamId: id(team) }))),
        matchPlayers: ['A', 'B'].flatMap((team) => [1, 2, 3].map((n) => ({ playerId: id(`${team}${n}`), teamId: id(team), battingOrder: n - 1 }))),
        innings: [{ id: `${matchId}_i1`, number: 1, battingTeamId: id('A'), bowlingTeamId: id('B') }],
        events,
        scoring: { deviceId: 'phone', epoch },
      }),
    });
    assert.equal(res.status, 200, await res.text());
  };
  const ball = (n, more) => ({
    id: id(`e${n}`), inningsId: `${matchId}_i1`, seq: n, batterId: id('A1'), nonStrikerId: id('A2'), bowlerId: id('B1'), runsBat: 0, ...more,
  });
  const row = async () => (await pool.query('SELECT * FROM matches WHERE id = $1', [matchId])).rows[0];
  const view = async () => {
    const list = await (await fetch(`${base}/matches`)).json();
    return (list.matches ?? list).find((one) => one.matchId === matchId);
  };

  const rules = { format: 'limited', ballType: 'TENNIS', powerPlays: [[2], [], []] };
  await save(rules, [], 'setup');
  const held = await store.acquireScorerLease({ matchId, userId: id('raj'), deviceId: 'phone', ttlMs: 300_000, timestamp: Date.now() });
  epoch = held.lease.epoch;
  await save(rules, [
    ball(1, { runsBat: 4, details: { ran: true, shot: 'cover' } }),
    ball(2, { extraType: 'wide', extraRuns: 1, details: { legal: true } }),
    ball(3, { extraType: 'penalty', extraRuns: 5, details: { legal: false } }),
  ]);
  const saved = (await pool.query('SELECT details FROM ball_events WHERE innings_id = $1 ORDER BY seq', [`${matchId}_i1`])).rows;
  assert.deepEqual(saved.map((one) => one.details), [{ ran: true, shot: 'cover' }, { legal: true }, { legal: false }]);
  assert.deepEqual((await row()).details, rules);
  const state = await view();
  assert.equal(state.score.runs, 10);
  assert.equal(state.score.legalBalls, 2, 'the wide counts here, the penalty is no ball');
  assert.equal(state.batters[0].fours, 0, 'four runs that were run are no boundary');

  // Play stops for rain and goes on. An older app sends no details at all.
  await save({ ...rules, break: 'Rain' }, [ball(1, { runsBat: 4 })]);
  assert.equal((await view()).breakStatus, 'Rain');
  await save(null, [ball(1, { runsBat: 4 })]);
  assert.equal((await view()).breakStatus, 'Rain');
  await save({}, [ball(1, { runsBat: 4 })]);
  assert.equal((await view()).breakStatus, '');

  // Somebody else is asked to go on with this match.
  assert.ok(!(await store.listScorableMatchIds(id('mina'))).includes(matchId));
  const invite = { matchId, userId: id('mina'), addedBy: id('raj'), at: 5 };
  assert.deepEqual([await store.addMatchScorer(invite), await store.addMatchScorer(invite)], [true, false]);
  assert.equal(await store.isMatchScorer(matchId, id('mina')), true);
  assert.deepEqual(await store.listScorableMatchIds(id('mina')), [matchId]);
  assert.equal(await store.findUserOfPlayer(id('A1')), null);
});

test('the admin panel and a phone share one match', { skip: !TEST_DATABASE_URL }, async (t) => {
  const { closeDb, initDb, pool } = await import('../src/db.js');
  const { api, matchHooks } = await import('../src/routes.js');
  const { createPgStore } = await import('../src/v1/store.js');
  const { ADMIN_KEY, signUser } = await import('../src/auth.js');
  await initDb();
  const store = createPgStore();
  const changed = [];
  Object.assign(matchHooks, { store, changed: async (id) => changed.push(id) });

  const app = express();
  app.use(express.json());
  app.use('/api', api);
  const server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  t.after(async () => {
    server.closeAllConnections();
    server.close();
    await closeDb();
  });

  const run = Date.now().toString(36);
  const id = (name) => `${name}_${run}`;
  const matchId = id('m');
  await pool.query("INSERT INTO users (id, name, email, password_hash, created_at) VALUES ($1, 'Raj', $2, 'x', 1)", [
    id('raj'), `${run}@example.com`,
  ]);
  const post = async (path, body, headers) => {
    const res = await fetch(`http://127.0.0.1:${server.address().port}/api${path}`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', ...headers },
      body: JSON.stringify(body ?? {}),
    });
    return { status: res.status, body: await res.json() };
  };
  const panel = (action, body) => post(`/broadcast/${matchId}/${action}`, body, { 'x-admin-key': ADMIN_KEY });
  const phone = { authorization: `Bearer ${signUser({ id: id('raj'), name: 'Raj', role: 'user' })}` };
  const squad = (team) => [1, 2, 3, 4].map((n) => id(`${team}${n}`));
  const save = (events, epoch, status = 'live') =>
    post('/match', {
      match: { id: matchId, teamAId: id('A'), teamBId: id('B'), overs: 1, status, createdAt: 1 },
      teams: ['A', 'B'].map((team) => ({ id: id(team), name: `Team ${team}`, shortName: team })),
      players: ['A', 'B'].flatMap((team) => squad(team).map((p) => ({ id: p, name: p, teamId: id(team) }))),
      matchPlayers: ['A', 'B'].flatMap((team) => squad(team).map((p, i) => ({ playerId: p, teamId: id(team), battingOrder: i }))),
      innings: [{ id: `${matchId}_i1`, number: 1, battingTeamId: id('A'), bowlingTeamId: id('B') }],
      events,
      scoring: { deviceId: 'phone', epoch },
    }, phone);
  const phoneBall = (n) => ({
    id: id(`e${n}`), inningsId: `${matchId}_i1`, seq: n, batterId: id('A1'), nonStrikerId: id('A2'), bowlerId: id('B1'), runsBat: 2,
  });
  const lease = (extra) =>
    store.acquireScorerLease({ matchId, userId: id('raj'), deviceId: 'phone', ttlMs: 300_000, timestamp: Date.now(), ...extra });
  const balls = async () =>
    (await pool.query('SELECT e.* FROM ball_events e JOIN innings i ON i.id = e.innings_id WHERE i.match_id = $1 ORDER BY i.number, e.seq', [matchId])).rows;
  const saved = async () => (await pool.query('SELECT * FROM matches WHERE id = $1', [matchId])).rows[0];
  const onStrike = (view) => view.batters.find((b) => b.onStrike)?.id;

  // Raj scores the first ball on a phone.
  assert.equal((await save([], 0, 'setup')).status, 200);
  assert.equal((await lease()).lease.epoch, 1);
  assert.equal((await save([phoneBall(1)], 1)).status, 200);

  // The panel asks before it takes the match, and changes nothing until then.
  for (const action of ['score', 'undo', 'end-innings']) {
    const refused = await panel(action, { runsBat: 1 });
    assert.equal(refused.status, 409);
    assert.equal(refused.body.code, 'SCORING_ON_PHONE');
    assert.equal(refused.body.error, 'Raj is scoring this match on a phone.');
  }
  assert.equal((await balls()).length, 1);

  const single = await panel('score', { runsBat: 1, takeOver: true });
  assert.equal(single.status, 200, JSON.stringify(single.body));
  assert.equal(single.body.score.runs, 3);
  assert.equal(onStrike(single.body), id('A2'));

  // The phone's next save no longer deletes the ball of the panel.
  const late = await save([phoneBall(1), phoneBall(2)], 1);
  assert.equal(late.status, 409);
  assert.equal(late.body.code, 'SCORING_MOVED');
  assert.equal((await balls()).length, 2);
  assert.equal((await lease()).held, true);

  // Raj takes the match back, with the balls of the panel, and saves on.
  const back = await lease({ force: true });
  assert.deepEqual([back.lease.epoch, back.resumed], [3, false]);
  const [first, second] = await balls();
  const again = await save([phoneBall(1), { ...phoneBall(2), id: second.id, runsBat: 1 }], 3);
  assert.equal(again.status, 200);
  assert.deepEqual((await balls()).map((b) => b.id), [first.id, second.id]);

  // A wide keeps the strike; retiring hurt brings in the next batter without a wicket.
  const wide = await panel('score', { extraType: 'wide', takeOver: true });
  assert.equal(onStrike(wide.body), id('A2'));
  const hurt = await panel('score', { isWicket: true, wicketType: 'retiredHurt' });
  assert.equal(hurt.status, 200, 'no second question while the panel is scoring');
  assert.equal(hurt.body.score.wickets, 0);
  assert.equal(hurt.body.wicketsLeft, 3);
  assert.equal(onStrike(hurt.body), id('A3'));
  assert.match(hurt.body.battingCardHtml, /retired hurt/);
  await panel('undo');

  // Three wickets end a side of four and start the chase.
  await panel('score', { isWicket: true });
  await panel('score', { isWicket: true, wicketType: 'caught' });
  const allOut = await panel('score', { isWicket: true });
  assert.equal(allOut.body.inningsNumber, 2);
  assert.equal(allOut.body.target, 5);

  // Undo opens the first innings again; the same ball ends it again.
  assert.equal((await panel('undo')).body.inningsNumber, 1);
  assert.equal((await panel('score', { isWicket: true })).body.inningsNumber, 2);

  // Two people press a key at once: both balls count, each with its own number.
  await pool.query("UPDATE matches SET fixture_id = 'f' WHERE id = $1", [matchId]);
  await Promise.all([panel('score', { runsBat: 2 }), panel('score', { runsBat: 0 })]);
  const chase = (await balls()).filter((b) => b.innings_id === `${matchId}_i2`);
  assert.deepEqual(chase.map((b) => b.seq), [1, 2]);

  for (const runsBat of [2, 0, 0]) await panel('score', { runsBat });
  const tied = await panel('score', { runsBat: 0 });
  assert.equal(tied.body.status, 'completed');
  assert.equal(tied.body.resultText, 'Match tied');
  assert.ok((await saved()).completed_at > 0);
  assert.equal((await store.getScorerLease(matchId)).lease_expires_at, 0);

  // Finished means finished, for the old address too.
  const more = await panel('score', { runsBat: 6 });
  assert.deepEqual([more.status, more.body.code], [409, 'MATCH_FINISHED']);
  const old = await post(`/matches/${matchId}/balls`, { batterId: id('B1'), bowlerId: id('A1'), runsBat: 6 }, { 'x-admin-key': ADMIN_KEY });
  assert.deepEqual([old.status, old.body.code], [409, 'MATCH_FINISHED']);

  await panel('undo');
  assert.deepEqual([(await saved()).status, (await saved()).completed_at, (await saved()).result_text], ['live', null, '']);
  const runOut = await panel('score', { isWicket: true, wicketType: 'runOut' });
  assert.equal(runOut.body.resultText, 'Match tied');
  await panel('undo');
  assert.equal((await panel('score', { runsBat: 1 })).body.resultText, 'B won');
  assert.equal(changed.length, 5, 'the points table follows every finish and every undo of one');
});
