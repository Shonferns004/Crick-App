import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';
import {
  FixtureError,
  computeStandings,
  findScheduleConflict,
  generateKnockout,
  generateRoundRobin,
} from '../../src/v1/fixtures.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);

function pairsOf(fixtures) {
  return fixtures
    .filter((f) => f.teamAId && f.teamBId)
    .map((f) => [f.teamAId, f.teamBId].sort().join('|'))
    .sort();
}

test('round robin generation handles even teams, odd-team byes and double round robin', () => {
  const even = generateRoundRobin(['a', 'b', 'c', 'd']);
  assert.equal(even.length, 6);
  assert.deepEqual(pairsOf(even), ['a|b', 'a|c', 'a|d', 'b|c', 'b|d', 'c|d']);
  assert.equal(new Set(even.map((f) => f.round)).size, 3);
  assert.equal(even.filter((f) => f.bye).length, 0);

  const odd = generateRoundRobin(['a', 'b', 'c']);
  // With 3 teams each round has one real match and one bye row.
  assert.equal(odd.length, 6);
  assert.equal(new Set(odd.map((f) => f.round)).size, 3);
  assert.equal(odd.filter((f) => f.bye).length, 3);
  const realMatches = odd.filter((f) => f.teamBId);
  assert.equal(realMatches.length, 3);
  assert.equal(new Set(realMatches.map((f) => [f.teamAId, f.teamBId].sort().join('|'))).size, 3);
  assert.deepEqual(new Set(realMatches.map((f) => [f.teamAId, f.teamBId].sort().join('|'))), new Set(['a|b', 'a|c', 'b|c']));

  const double = generateRoundRobin(['a', 'b', 'c', 'd'], { double: true });
  assert.equal(double.length, 12);
  assert.equal(new Set(double.map((f) => f.round)).size, 6);

  assert.throws(() => generateRoundRobin(['a']), FixtureError);
  assert.throws(() => generateRoundRobin(['a', 'a']), FixtureError);
  const scheduled = generateRoundRobin(['a', 'b', 'c', 'd'], { startAt: 1_800_000_000_000, intervalMinutes: 30 });
  assert.equal(scheduled[1].scheduledAt - scheduled[0].scheduledAt, 30 * 60_000);
});

test('knockout generation creates byes and placeholder later rounds', () => {
  const four = generateKnockout(['a', 'b', 'c', 'd']);
  assert.equal(four.length, 3);
  assert.deepEqual([...new Set(four.map((f) => f.round))], ['Semi-final', 'Final']);
  const five = generateKnockout(['a', 'b', 'c', 'd', 'e'], { startAt: 1000 });
  // size 8 → 4 first-round pairs (3 byes + 1 match), 2 SF placeholders, 1 final.
  assert.equal(five.length, 7);
  assert.equal(five.filter((f) => f.bye).length, 3);
  assert.equal(five.filter((f) => f.round === 'Quarter-final').length, 4);
  assert.equal(five.filter((f) => f.round === 'Semi-final').length, 2);
  assert.equal(five.filter((f) => f.round === 'Final').length, 1);
  assert.ok(five.every((f) => f.scheduledAt != null));
  const two = generateKnockout(['a', 'b']);
  assert.equal(two.length, 1);
  assert.equal(two[0].round, 'Final');
  // No team appears twice in the first round.
  const firstRoundTeams = five.filter((f) => f.round === 'Quarter-final').flatMap((f) => [f.teamAId, f.teamBId].filter(Boolean));
  assert.equal(new Set(firstRoundTeams).size, 5);
});

test('schedule conflict detection catches team and venue clashes', () => {
  const existing = [
    { id: 'fx1', team_a_id: 'a', team_b_id: 'b', scheduled_at: 1000, venue: 'Oval', status: 'scheduled' },
  ];
  assert.equal(findScheduleConflict(existing, { teamAId: 'c', teamBId: 'd', scheduledAt: 2000 }), null);
  assert.equal(findScheduleConflict(existing, { teamAId: 'a', teamBId: 'c', scheduledAt: 1000 }).reason, 'team');
  assert.equal(findScheduleConflict(existing, { teamAId: 'c', teamBId: 'd', scheduledAt: 1000, venue: 'oval' }).reason, 'venue');
  assert.equal(findScheduleConflict(existing, { teamAId: 'a', teamBId: 'b', scheduledAt: 1000 }, { ignoreId: 'fx1' }), null);
  assert.equal(findScheduleConflict(existing, { teamAId: 'a', teamBId: 'c', scheduledAt: 1000, status: 'cancelled' }), null);
});

function ballsFor(inningsId, count, runs) {
  return Array.from({ length: count }, (_, i) => ({
    id: `${inningsId}_e${i + 1}`,
    innings_id: inningsId,
    seq: i + 1,
    batter_id: 'p1',
    non_striker_id: 'p2',
    bowler_id: 'p3',
    runs_bat: runs,
    extra_runs: 0,
    extra_type: 'none',
    is_wicket: 0,
    wicket_type: null,
  }));
}

test('standings: points, NRR, ties and abandonments', () => {
  const teams = [
    { id: 'a', name: 'Alpha', short_name: 'ALP' },
    { id: 'b', name: 'Bravo', short_name: 'BRV' },
    { id: 'c', name: 'Charlie', short_name: 'CHR' },
  ];
  const fixtures = [
    { id: 'f1', team_a_id: 'a', team_b_id: 'b', status: 'completed', match_id: 'm1' },
    { id: 'f2', team_a_id: 'a', team_b_id: 'c', status: 'completed', winner_team_id: 'c', match_id: null },
    { id: 'f3', team_a_id: 'b', team_b_id: 'c', status: 'abandoned' },
    { id: 'f4', team_a_id: 'a', team_b_id: null, status: 'scheduled' },
  ];
  const matchesById = { m1: { id: 'm1', overs: 20, status: 'completed' } };
  const inningsByMatch = {
    m1: [
      { id: 'i1', match_id: 'm1', number: 1, batting_team_id: 'a', bowling_team_id: 'b', target: null },
      { id: 'i2', match_id: 'm1', number: 2, batting_team_id: 'b', bowling_team_id: 'a', target: 25 },
    ],
  };
  const eventsByInnings = {
    i1: ballsFor('i1', 12, 2), // 24 runs in 2 overs
    i2: ballsFor('i2', 12, 1), // 12 runs in 2 overs
  };
  const rows = computeStandings({
    teams,
    fixtures,
    matchesById,
    inningsByMatch,
    eventsByInnings,
    rules: { points_win: 2, points_tie: 1, points_no_result: 1, points_loss: 0 },
  });
  const get = (id) => rows.find((r) => r.teamId === id);
  const a = get('a');
  const b = get('b');
  const c = get('c');
  assert.equal(a.played, 2);
  assert.equal(a.won, 1);
  assert.equal(a.lost, 1);
  assert.equal(a.points, 2);
  assert.equal(a.runsFor, 24);
  assert.equal(a.runsAgainst, 12);
  assert.equal(a.ballsFor, 12);
  assert.equal(a.nrr, 6);
  assert.equal(a.oversFor, '2.0');
  assert.equal(b.played, 2); // loss to A + abandonment vs C
  assert.equal(b.lost, 1);
  assert.equal(b.noResult, 1);
  assert.equal(b.points, 1);
  assert.equal(b.nrr, -6);
  assert.equal(c.played, 2);
  assert.equal(c.won, 1);
  assert.equal(c.noResult, 1);
  assert.equal(c.points, 3);
  assert.equal(rows[0].teamId, 'c');
  assert.equal(rows[0].position, 1);
  assert.equal(rows[1].teamId, 'a');
  assert.equal(rows[2].teamId, 'b');

  // Custom points rule changes ordering/points.
  const custom = computeStandings({
    teams,
    fixtures: [fixtures[1]],
    rules: { points_win: 3, points_loss: 0 },
  });
  assert.equal(custom.find((r) => r.teamId === 'c').points, 3);
  // A match marked completed on the linked match overrides a stale fixture status.
  const auto = computeStandings({
    teams,
    fixtures: [{ id: 'f9', team_a_id: 'a', team_b_id: 'b', status: 'scheduled', match_id: 'm1' }],
    matchesById,
    inningsByMatch,
    eventsByInnings,
  });
  assert.equal(auto.find((r) => r.teamId === 'a').won, 1);
});

async function setup(tctx) {
  const store = createMemoryStore();
  for (const [id, name, username] of [
    ['u_alice', 'Alice', 'alice'],
    ['u_bob', 'Bob', 'bob'],
    ['u_carol', 'Carol', 'carol'],
    ['u_dan', 'Dan', 'dan'],
  ]) {
    store.seedUser({ id, name, username, email: `${username}@example.com`, password_hash: PASSWORD_HASH });
  }
  let clock = 1_800_000_000_000;
  const app = await startTestApp({ store, now: () => clock });
  tctx.after(() => app.close());
  const login = async (email) => (await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } })).body;
  const alice = await login('alice@example.com');
  const bob = await login('bob@example.com');
  const carol = await login('carol@example.com');
  const dan = await login('dan@example.com');
  const makeTeam = async (token, name, short, prefix) => {
    const res = await app.request('POST', '/teams', { token, body: { name, shortName: short } });
    assert.equal(res.status, 201, JSON.stringify(res.body));
    const team = res.body.team;
    store.seedPlayer({ id: `${prefix}_1`, name: `${name} 1`, team_id: team.id });
    store.seedPlayer({ id: `${prefix}_2`, name: `${name} 2`, team_id: team.id });
    return team;
  };
  const teams = [
    await makeTeam(alice.accessToken, 'Alpha XI', 'ALP', 'pa'),
    await makeTeam(bob.accessToken, 'Bravo XI', 'BRV', 'pb'),
    await makeTeam(carol.accessToken, 'Charlie XI', 'CHR', 'pc'),
    await makeTeam(dan.accessToken, 'Delta XI', 'DLT', 'pd'),
  ];
  const tokens = { alice: alice.accessToken, bob: bob.accessToken, carol: carol.accessToken, dan: dan.accessToken };
  const created = await app.request('POST', '/tournaments', { token: tokens.alice, body: { name: 'Fixture Cup', capacity: 8 } });
  const tournament = created.body.tournament;
  await app.request('POST', `/tournaments/${tournament.id}/publish`, { token: tokens.alice });
  await app.request('POST', `/tournaments/${tournament.id}/registration/open`, { token: tokens.alice });
  const registrations = [];
  for (let i = 0; i < teams.length; i += 1) {
    const token = [tokens.alice, tokens.bob, tokens.carol, tokens.dan][i];
    const reg = await app.request('POST', `/tournaments/${tournament.id}/registrations`, {
      token,
      body: { teamId: teams[i].id },
    });
    assert.equal(reg.status, 201, JSON.stringify(reg.body));
    registrations.push(reg.body.registration);
    const approved = await app.request('PATCH', `/tournaments/${tournament.id}/registrations/${reg.body.registration.id}`, {
      token: tokens.alice,
      body: { status: 'approved' },
    });
    assert.equal(approved.status, 200, JSON.stringify(approved.body));
  }
  return { store, app, tokens, teams, tournament, registrations };
}

test('HTTP: preview, publish fixtures, schedule conflicts, link matches and standings', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, tokens, teams, tournament } = ctx;
  const tid = tournament.id;

  // Non-organiser cannot preview or publish.
  const denied = await app.request('POST', `/tournaments/${tid}/fixtures/preview`, {
    token: tokens.bob,
    body: { format: 'round_robin' },
  });
  assert.equal(denied.status, 403);

  // Preview round robin for 4 approved teams → 6 fixtures, 3 rounds.
  const preview = await app.request('POST', `/tournaments/${tid}/fixtures/preview`, {
    token: tokens.alice,
    body: { format: 'round_robin', startAt: 1_800_000_000_000, intervalMinutes: 60, venue: 'Oval' },
  });
  assert.equal(preview.status, 200, JSON.stringify(preview.body));
  assert.equal(preview.body.fixtureCount, 6);
  assert.equal(preview.body.byes, 0);
  assert.equal(preview.body.fixtures.length, 6);
  assert.equal(preview.body.conflicts.length, 0);

  // Preview with an unapproved team is rejected.
  const rogue = ctx.store.seedTeam({ id: 't_rogue', name: 'Rogue XI', short_name: 'ROG' });
  const badPreview = await app.request('POST', `/tournaments/${tid}/fixtures/preview`, {
    token: tokens.alice,
    body: { format: 'round_robin', teams: [rogue.id] },
  });
  assert.equal(badPreview.status, 422);

  // Preview knockout for 3 approved teams → byes and placeholder final.
  const koPreview = await app.request('POST', `/tournaments/${tid}/fixtures/preview`, {
    token: tokens.alice,
    body: { format: 'knockout', teams: teams.slice(0, 3).map((t) => t.id) },
  });
  assert.equal(koPreview.status, 200);
  assert.equal(koPreview.body.byes, 1);
  assert.ok(koPreview.body.fixtures.some((f) => f.round === 'Final' && !f.teamA && !f.teamB));

  // Publish round robin fixtures for all 4 teams.
  const published = await app.request('POST', `/tournaments/${tid}/fixtures/publish`, {
    token: tokens.alice,
    body: { format: 'round_robin', startAt: 1_800_000_000_000, intervalMinutes: 60, venue: 'Oval' },
  });
  assert.equal(published.status, 201, JSON.stringify(published.body));
  assert.equal(published.body.fixtures.length, 6);
  assert.equal(published.body.stage.published, true);
  const fixtures = published.body.fixtures;
  assert.ok(fixtures.every((f) => f.status === 'scheduled'));

  // Public fixtures/stages visible; draft tournament endpoints hidden.
  const publicFixtures = await app.request('GET', `/tournaments/${tid}/fixtures`);
  assert.equal(publicFixtures.status, 200);
  assert.equal(publicFixtures.body.items.length, 6);
  const publicStages = await app.request('GET', `/tournaments/${tid}/stages`);
  assert.equal(publicStages.body.items.length, 1);

  // Schedule conflict: move a fixture onto another fixture's time with an overlapping team or venue.
  const first = fixtures.find((f) => f.teamA.id === teams[0].id);
  const second = fixtures.find((f) => f.teamA.id === teams[1].id && f.id !== first.id);
  const clash = await app.request('PATCH', `/tournaments/${tid}/fixtures/${second.id}`, {
    token: tokens.alice,
    body: { scheduledAt: first.scheduledAt, venue: 'Oval' },
  });
  assert.equal(clash.status, 409);
  assert.equal(clash.body.error.code, 'SCHEDULE_CONFLICT');

  // Manual publish detects conflicts at publish time.
  const manualConflict = await app.request('POST', `/tournaments/${tid}/fixtures/publish`, {
    token: tokens.alice,
    body: {
      format: 'manual',
      fixtures: [
        { round: 'M1', teamAId: teams[0].id, teamBId: teams[1].id, scheduledAt: 1_900_000_000_000, venue: 'Ground' },
        { round: 'M2', teamAId: teams[1].id, teamBId: teams[2].id, scheduledAt: 1_900_000_000_000, venue: 'Other' },
      ],
    },
  });
  assert.equal(manualConflict.status, 409);
  assert.equal(manualConflict.body.error.code, 'SCHEDULE_CONFLICT');

  const manualOk = await app.request('POST', `/tournaments/${tid}/fixtures/publish`, {
    token: tokens.alice,
    body: {
      format: 'manual',
      fixtures: [
        { round: 'M1', teamAId: teams[0].id, teamBId: teams[1].id, scheduledAt: 1_900_000_000_000, venue: 'Ground' },
        { round: 'M2', teamAId: teams[1].id, teamBId: teams[2].id, scheduledAt: 1_900_3600_000, venue: 'Ground' },
      ],
    },
  });
  assert.equal(manualOk.status, 201, JSON.stringify(manualOk.body));

  // Link a match to a fixture; repeat call returns the same match.
  const target = fixtures[0];
  const linked = await app.request('POST', `/tournaments/${tid}/fixtures/${target.id}/match`, {
    token: tokens.alice,
    body: { overs: 20 },
  });
  assert.equal(linked.status, 201, JSON.stringify(linked.body));
  assert.match(linked.body.match.matchId, /^\d{7}$/);
  assert.equal(linked.body.fixture.matchId, linked.body.match.matchId);
  const again = await app.request('POST', `/tournaments/${tid}/fixtures/${target.id}/match`, { token: tokens.alice });
  assert.equal(again.status, 200);
  assert.equal(again.body.linked, true);
  assert.equal(again.body.match.matchId, linked.body.match.matchId);

  // Complete the fixture manually with a winner; standings show 2 points.
  const result = await app.request('POST', `/tournaments/${tid}/fixtures/${target.id}/result`, {
    token: tokens.alice,
    body: { status: 'completed', winnerTeamId: target.teamA.id, resultText: 'Alpha won' },
  });
  assert.equal(result.status, 200);
  assert.equal(result.body.fixture.winnerTeamId, target.teamA.id);
  const outsider = teams.find((t) => t.id !== target.teamA.id && t.id !== target.teamB.id);
  const badWinner = await app.request('POST', `/tournaments/${tid}/fixtures/${target.id}/result`, {
    token: tokens.alice,
    body: { status: 'completed', winnerTeamId: outsider.id },
  });
  assert.equal(badWinner.status, 422);

  const standings = await app.request('GET', `/tournaments/${tid}/standings`);
  assert.equal(standings.status, 200);
  const top = standings.body.rows[0];
  assert.equal(top.teamId, target.teamA.id);
  assert.equal(top.points, 2);
  assert.equal(top.won, 1);
  assert.equal(standings.body.rules.pointsWin, 2);

  // Rules update bumps version and affects recomputation.
  const rules1 = await app.request('PATCH', `/tournaments/${tid}/rules`, {
    token: tokens.alice,
    body: { pointsWin: 3, tieBreakOrder: ['points', 'nrr', 'wins', 'name'] },
  });
  assert.equal(rules1.status, 200);
  assert.equal(rules1.body.rules.pointsWin, 3);
  assert.equal(rules1.body.rules.version, 1);
  const standings2 = await app.request('GET', `/tournaments/${tid}/standings`);
  assert.equal(standings2.body.rows[0].points, 3);
  assert.equal(standings2.body.rules.version, 1);

  // Rules are organiser-only; bad rules rejected.
  const rulesByBob = await app.request('PATCH', `/tournaments/${tid}/rules`, {
    token: tokens.bob,
    body: { pointsWin: 5 },
  });
  assert.equal(rulesByBob.status, 403);
  const badRules = await app.request('PATCH', `/tournaments/${tid}/rules`, {
    token: tokens.alice,
    body: { tieBreakOrder: ['bogus'] },
  });
  assert.equal(badRules.status, 422);

  // Abandoning a fixture gives both teams a no-result point.
  const another = fixtures[1];
  const abandoned = await app.request('POST', `/tournaments/${tid}/fixtures/${another.id}/result`, {
    token: tokens.alice,
    body: { status: 'abandoned' },
  });
  assert.equal(abandoned.status, 200);
  const standings3 = await app.request('GET', `/tournaments/${tid}/standings`);
  const rowA = standings3.body.rows.find((r) => r.teamId === another.teamA.id);
  const rowB = standings3.body.rows.find((r) => r.teamId === another.teamB.id);
  assert.equal(rowA.noResult, 1);
  assert.equal(rowB.noResult, 1);
  assert.ok(rowA.points >= 1 && rowB.points >= 1);
});

test('HTTP: knockout placeholders require both teams before match creation, and fixtures stay hidden for drafts', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, tokens, teams, tournament } = ctx;

  const ko = await app.request('POST', `/tournaments/${tournament.id}/fixtures/publish`, {
    token: tokens.alice,
    body: { format: 'knockout', teams: teams.slice(0, 3).map((t) => t.id), startAt: 1_800_000_000_000, intervalMinutes: 90 },
  });
  assert.equal(ko.status, 201, JSON.stringify(ko.body));
  const final = ko.body.fixtures.find((f) => f.round === 'Final');
  assert.ok(final);
  const incomplete = await app.request('POST', `/tournaments/${tournament.id}/fixtures/${final.id}/match`, {
    token: tokens.alice,
  });
  assert.equal(incomplete.status, 409);
  assert.equal(incomplete.body.error.code, 'FIXTURE_INCOMPLETE');

  // Fill in the final teams later.
  const patched = await app.request('PATCH', `/tournaments/${tournament.id}/fixtures/${final.id}`, {
    token: tokens.alice,
    body: { teamAId: teams[0].id, teamBId: teams[1].id },
  });
  assert.equal(patched.status, 200);
  const created = await app.request('POST', `/tournaments/${tournament.id}/fixtures/${final.id}/match`, {
    token: tokens.alice,
  });
  assert.equal(created.status, 201);
  assert.ok(created.body.match.matchId);
  assert.equal(created.body.match.teamA.id, teams[0].id);

  // Draft tournament hides fixtures and standings publicly.
  const draft = await app.request('POST', '/tournaments', {
    token: tokens.alice,
    body: { name: 'Hidden Draft Cup' },
  });
  const draftId = draft.body.tournament.id;
  assert.equal((await app.request('GET', `/tournaments/${draftId}/fixtures`)).status, 404);
  assert.equal((await app.request('GET', `/tournaments/${draftId}/standings`)).status, 404);
  assert.equal((await app.request('GET', `/tournaments/${draftId}/rules`)).status, 404);
});
