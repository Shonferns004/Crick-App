import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  bowlerRunsOf, byesOf, computeInnings, countsAsWicket, isBowlersWicket, isFaced, isFour, isLegalBall, isSix, outWords,
  oversOfInnings, runsSwapStrike, wicketsForAllOut,
} from '../src/score.js';
import { buildOverlayStats } from '../src/overlaystats.js';
import { computePlayerStats } from '../src/v1/stats.js';
import { computeStandings, matchWinner } from '../src/v1/fixtures.js';

const ball = (fields = {}) => ({
  id: 'e', batter_id: 'a', non_striker_id: 'b', bowler_id: 'x', runs_bat: 0, extra_runs: 0, extra_type: 'none',
  is_wicket: 0, wicket_type: null, details: null, ...fields,
});
const out = (type, fields = {}) => ball({ is_wicket: 1, wicket_type: type, ...fields });
const many = (n, fields) => Array.from({ length: n }, () => ball(fields));

test('a four that was run is no boundary', () => {
  const run = ball({ runs_bat: 4, details: { ran: true } });
  assert.deepEqual([isFour(run), isFour(ball({ runs_bat: 4 }))], [false, true]);
  assert.deepEqual([isSix(ball({ runs_bat: 6, details: { ran: true } })), isSix(ball({ runs_bat: 6 }))], [false, true]);
  const stats = buildOverlayStats([run, ball({ runs_bat: 4 })], (id) => id, ['a', 'b']);
  assert.equal(stats.batters.find((b) => b.id === 'a').fours, 1);
  assert.equal(stats.score.runs, 8);
});

test('a wide or no-ball counts as a ball only when the match says so', () => {
  const wide = ball({ extra_type: 'wide', extra_runs: 1 });
  assert.equal(isLegalBall(wide), false);
  const counted = ball({ extra_type: 'wide', extra_runs: 2, details: { legal: true, pen: 2 } });
  assert.equal(isLegalBall(counted), true);
  assert.equal(isFaced(counted), false);
  assert.equal(computeInnings(many(6, { extra_type: 'wide', extra_runs: 2, details: { legal: true, pen: 2 } }), 1).complete, true);
  assert.equal(runsSwapStrike(counted), false, 'nobody ran');
  assert.equal(runsSwapStrike(ball({ extra_type: 'wide', extra_runs: 3, details: { pen: 2 } })), true);
});

test('byes off a no-ball are not charged to the bowler', () => {
  const noBall = ball({ extra_type: 'noBall', extra_runs: 3, details: { via: 'bye' } });
  assert.deepEqual([byesOf(noBall), bowlerRunsOf(noBall)], [2, 1]);
  assert.equal(bowlerRunsOf(ball({ extra_type: 'noBall', extra_runs: 1, runs_bat: 2 })), 3);
});

test('penalty runs count for the team, but are no ball', () => {
  const events = [ball({ runs_bat: 1 }), ball({ extra_type: 'penalty', extra_runs: 5 })];
  const score = computeInnings(events, 20);
  assert.deepEqual([score.runs, score.legalBalls], [6, 1]);
  const { players, totals } = computePlayerStats(events);
  assert.deepEqual([totals.runs, players.find((p) => p.playerId === 'x').bowling.runs], [6, 1]);
  assert.deepEqual(buildOverlayStats(events, (id) => id, ['a', 'b']).thisOver, ['1', 'P5']);
});

test('runs between two balls leave the batters where they are', () => {
  // A single off the last ball keeps the batter on strike for the next over.
  const over = [...many(5), ball({ runs_bat: 1 })];
  const before = buildOverlayStats(over, (id) => id, ['a', 'b', 'c']);
  const after = buildOverlayStats([...over, ball({ id: 'p', extra_type: 'penalty', extra_runs: 5 })], (id) => id, ['a', 'b', 'c']);
  const striker = (stats) => stats.batters.find((b) => b.onStrike).id;
  assert.equal(striker(before), 'a');
  assert.equal(striker(after), 'a');
  assert.deepEqual([after.score.runs, after.score.wickets], [6, 0]);
});

test('an absent batter does not change who is in', () => {
  const gone = ball({ id: 'w', extra_type: 'penalty', is_wicket: 1, wicket_type: 'absent', dismissed_player_id: 'd' });
  const stats = buildOverlayStats([ball({ runs_bat: 2 }), gone], (id) => id, ['a', 'b', 'c', 'd']);
  assert.deepEqual(stats.batters.map((b) => b.id).sort(), ['a', 'b']);
  assert.equal(stats.score.wickets, 1);
});

test('the new ways to get out', () => {
  for (const type of ['retiredOut', 'absent', 'hitBallTwice']) {
    assert.deepEqual([countsAsWicket(out(type)), isBowlersWicket(out(type))], [true, false], type);
  }
  assert.deepEqual([countsAsWicket(out('retired')), isBowlersWicket(out('retired'))], [false, false]);
  assert.equal(outWords(out('hitBallTwice')), 'hit the ball twice');
  assert.equal(outWords(out('runOut', { details: { how: 'mankad' } })), 'run out (mankaded)');
  // Run out before the ball was bowled: a wicket, but not a ball.
  const mankad = out('runOut', {
    extra_type: 'penalty', dismissed_player_id: 'b', fielder_id: 'x', details: { how: 'mankad' },
  });
  const stats = buildOverlayStats([ball(), mankad], (id) => id.toUpperCase(), ['a', 'b', 'c']);
  assert.deepEqual([stats.score.wickets, stats.score.legalBalls], [1, 1]);
  assert.deepEqual(stats.batters.map((b) => b.id), ['a', 'c']);
  assert.equal(stats.lastBall.how, 'run out (X)');
});

test('with the last batter rule everybody has to be out', () => {
  assert.deepEqual([wicketsForAllOut(6), wicketsForAllOut(6, true), wicketsForAllOut(11, true)], [5, 6, 11]);
  const five = Array.from({ length: 5 }, () => out('bowled'));
  assert.equal(computeInnings(five, 20, null, 6).complete, true);
  assert.equal(computeInnings(five, 20, null, 6, { lastBatter: true }).complete, false);
});

test('a revised target decides the match', () => {
  const match = { id: 'm', overs: 5, details: { revised: { method: 'dls' }, firstOvers: 10 } };
  assert.deepEqual([oversOfInnings(match, 1), oversOfInnings(match, 2), oversOfInnings({ overs: 8 }, 1)], [10, 5, 8]);
  const innings = [
    { id: 'i1', number: 1, batting_team_id: 't1', bowling_team_id: 't2', target: null },
    { id: 'i2', number: 2, batting_team_id: 't2', bowling_team_id: 't1', target: 7 },
  ];
  const first = many(10, { runs_bat: 1 });
  assert.equal(matchWinner(match, innings, { i1: first, i2: many(7, { runs_bat: 1 }) }), 't2');
  assert.equal(matchWinner(match, innings, { i1: first, i2: many(6, { runs_bat: 1 }) }), null, 'tied');
  assert.equal(matchWinner(match, innings, { i1: first, i2: many(5, { runs_bat: 1 }) }), 't1');
  assert.equal(matchWinner({ overs: 5 }, innings, { i1: first, i2: many(7, { runs_bat: 1 }) }), 't1', 'not revised');
});

test('the scorer may end a match and name the winner', () => {
  const innings = [
    { id: 'i1', number: 1, batting_team_id: 't1', bowling_team_id: 't2', target: null },
    { id: 'i2', number: 2, batting_team_id: 't2', bowling_team_id: 't1', target: 11 },
  ];
  const events = { i1: many(10, { runs_bat: 1 }), i2: many(6, { runs_bat: 1 }) };
  const table = (details, played = innings) => {
    const match = { id: 'm', overs: 2, status: 'completed', details };
    return computeStandings({
      teams: [{ id: 't1', name: 'One' }, { id: 't2', name: 'Two' }],
      fixtures: [{ id: 'f', match_id: 'm', team_a_id: 't1', team_b_id: 't2', status: 'completed' }],
      matchesById: { m: match },
      inningsByMatch: { m: played },
      eventsByInnings: events,
    });
  };
  const row = (rows, id) => rows.find((r) => r.teamId === id);
  assert.equal(row(table(null), 't1').won, 1);
  const named = table({ result: { kind: 'won', winnerId: 't2', allOvers: true } });
  assert.deepEqual([row(named, 't2').won, row(named, 't1').lost], [1, 1]);
  assert.equal(row(named, 't2').ballsFor, 12, 'every over counts for the run rate');
  assert.equal(row(table({ result: { kind: 'won', winnerId: 't2' } }), 't2').ballsFor, 6);
  assert.equal(row(table({ ended: { 2: 'All out' } }), 't2').ballsFor, 12, 'all out with fewer players than the squad');
  assert.equal(row(table({ ended: { 2: 'Rain' } }), 't2').ballsFor, 6);
  // A walkover has no innings at all.
  const walkover = table({ result: { kind: 'won', winnerId: 't2', reason: 'Walkover' } }, []);
  assert.deepEqual([row(walkover, 't2').won, row(walkover, 't2').points, row(walkover, 't1').lost], [1, 2, 1]);

  const draw = table({ result: { kind: 'draw' } });
  assert.deepEqual([row(draw, 't1').tied, row(draw, 't2').tied], [1, 1]);
  assert.equal(matchWinner({ overs: 2, details: { result: { kind: 'won', winnerId: 't2' } } }, innings, events), 't2');
});
