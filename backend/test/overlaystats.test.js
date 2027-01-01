import assert from 'node:assert/strict';
import { test } from 'node:test';

import { buildInningsCard, buildOverlayStats, scoreRevision } from '../src/overlaystats.js';

const name = (id) => id;

const ball = (overrides = {}) => ({
  batter_id: 'a',
  non_striker_id: 'b',
  bowler_id: 'x',
  runs_bat: 0,
  extra_runs: 0,
  extra_type: 'none',
  is_wicket: 0,
  dismissed_player_id: null,
  ...overrides,
});

test('a wicket puts the incoming batter on the overlay', () => {
  const events = [ball(), ball({ is_wicket: 1, dismissed_player_id: 'a' })];
  const stats = buildOverlayStats(events, name, ['a', 'b', 'c', 'd']);
  assert.deepEqual(
    stats.batters.map((batter) => batter.id),
    ['c', 'b'],
  );
});

test('a non-striker run-out brings the new batter in at that end', () => {
  const events = [ball(), ball({ is_wicket: 1, dismissed_player_id: 'b' })];
  const stats = buildOverlayStats(events, name, ['a', 'b', 'c', 'd']);
  assert.deepEqual(
    stats.batters.map((batter) => batter.id),
    ['a', 'c'],
  );
});

test('a wicket on the last ball of the over swaps the strike after the sub', () => {
  const events = [
    ball(),
    ball(),
    ball(),
    ball(),
    ball(),
    ball({ is_wicket: 1, dismissed_player_id: 'a' }),
  ];
  const stats = buildOverlayStats(events, name, ['a', 'b', 'c', 'd']);
  assert.deepEqual(
    stats.batters.map((batter) => batter.id),
    ['b', 'c'],
  );
});

test('no batting order keeps the surviving batter instead of the out one', () => {
  const events = [ball(), ball({ is_wicket: 1, dismissed_player_id: 'a' })];
  const stats = buildOverlayStats(events, name);
  assert.deepEqual(
    stats.batters.map((batter) => batter.id),
    ['b'],
  );
});

test('the last ball tells the overlay to show FOUR, SIX or OUT', () => {
  const kinds = (events) => buildOverlayStats(events, name, ['a', 'b', 'c']).lastBall;
  assert.equal(buildOverlayStats([], name).lastBall, null);
  const four = kinds([ball({ id: 'e1', runs_bat: 1 }), ball({ id: 'e2', runs_bat: 4 })]);
  assert.deepEqual(
    [four.id, four.number, four.kind, four.runs, four.batter, four.bowler, four.dismissed, four.how],
    ['e2', 2, 'four', 4, 'a', 'x', '', ''],
  );
  assert.deepEqual(four.player, { name: 'a', runs: 5, balls: 2, fours: 1, sixes: 0 }, 'the batter card');
  assert.deepEqual([four.inningsFours, four.inningsSixes], [1, 0]);
  assert.equal(kinds([ball({ runs_bat: 6 })]).kind, 'six');
  assert.equal(kinds([ball({ extra_type: 'noBall', runs_bat: 6, extra_runs: 1 })]).kind, 'six', 'a six off a no-ball');
  assert.equal(kinds([ball({ extra_type: 'bye', extra_runs: 4 })]).kind, 'ball', 'four byes are not a FOUR');
  assert.equal(kinds([ball({ extra_type: 'wide', extra_runs: 4 })]).kind, 'ball', 'five wides are not a FOUR');
  const out = kinds([ball({ is_wicket: 1, dismissed_player_id: 'b', runs_bat: 4 })]);
  assert.deepEqual([out.kind, out.dismissed], ['wicket', 'b'], 'a run-out beats the runs, and names who is out');
  assert.equal(kinds([ball({ is_wicket: 1, dismissedPlayerId: 'b' })]).dismissed, 'b', 'the app snapshot spelling');
});

test('the OUT card says how the batter got out', () => {
  const how = (o) => buildOverlayStats([ball({ runs_bat: 2 }), ball({ is_wicket: 1, ...o })], name).lastBall;
  assert.equal(how({ wicket_type: 'bowled' }).how, 'b x');
  assert.equal(how({ wicket_type: 'caught', fielder_id: 'f' }).how, 'c f b x');
  assert.equal(how({ wicket_type: 'caught', fielder_id: 'x' }).how, 'c & b x');
  assert.equal(how({ wicket_type: 'lbw' }).how, 'lbw b x');
  assert.equal(how({ wicket_type: 'stumped', fielder_id: 'k' }).how, 'st k b x');
  assert.equal(how({ wicketType: 'runOut', fielderId: 'f', dismissedPlayerId: 'b' }).how, 'run out (f)', 'the app snapshot spelling');
  const out = how({ wicket_type: 'bowled', dismissed_player_id: 'a' });
  assert.deepEqual(out.player, { name: 'a', runs: 2, balls: 2, fours: 0, sixes: 0 });
  assert.equal(how({ wicket_type: 'retiredHurt' }).kind, 'ball', 'retiring hurt is not celebrated');
});

test('a wide or no-ball keeps the strike unless the batters ran', () => {
  const striker = (o) => buildOverlayStats([ball(o)], name, ['a', 'b', 'c']).batters[0].id;
  assert.equal(striker({ extra_type: 'wide', extra_runs: 1 }), 'a');
  assert.equal(striker({ extra_type: 'wide', extra_runs: 2 }), 'b');
  assert.equal(striker({ extra_type: 'noBall', extra_runs: 1 }), 'a');
  assert.equal(striker({ extra_type: 'noBall', extra_runs: 1, runs_bat: 1 }), 'b');
  assert.equal(striker({ extra_type: 'noBall', extra_runs: 1, runs_bat: 4 }), 'a');
});

test('a batter who retires hurt is replaced, is not out and may return last', () => {
  const hurt = ball({ is_wicket: 1, wicket_type: 'retiredHurt', dismissed_player_id: 'a' });
  const stats = buildOverlayStats([ball(), hurt], name, ['a', 'b', 'c', 'd']);
  assert.deepEqual(stats.batters.map((b) => b.id), ['c', 'b']);
  assert.equal(stats.score.wickets, 0);
  assert.equal(stats.bowler.wickets, 0);
  assert.deepEqual(stats.thisOver, ['•', '•']);

  const out = (id, partner) => ball({ batter_id: id, non_striker_id: partner, is_wicket: 1, wicket_type: 'bowled', dismissed_player_id: id });
  const twoOut = [hurt, out('c', 'b')];
  assert.deepEqual(buildOverlayStats(twoOut, name, ['a', 'b', 'c', 'd']).batters.map((b) => b.id), ['d', 'b']);
  const back = buildOverlayStats([...twoOut, out('d', 'b')], name, ['a', 'b', 'c', 'd']);
  assert.deepEqual(back.batters.map((b) => b.id), ['a', 'b'], 'nobody else is left');
  assert.equal(back.score.wickets, 2);
});

test('a run-out is not the bowler\'s wicket', () => {
  const stats = buildOverlayStats([ball({ is_wicket: 1, wicket_type: 'runOut', dismissed_player_id: 'b' })], name, ['a', 'b', 'c']);
  assert.equal(stats.score.wickets, 1);
  assert.equal(stats.bowler.wickets, 0);
});

test('an innings as a scorecard: runs, extras, best batters and best bowlers', () => {
  assert.equal(buildInningsCard([], name), null, 'no card before the first ball');
  const card = buildInningsCard([
    ball({ runs_bat: 4 }),
    ball({ runs_bat: 6 }),
    ball({ extra_type: 'wide', extra_runs: 1 }),
    ball({ extra_type: 'noBall', extra_runs: 1, runs_bat: 4 }),
    ball({ extra_type: 'bye', extra_runs: 4 }),
    ball({ extra_type: 'penalty', extra_runs: 5 }),
    ball({ bowler_id: 'y', is_wicket: 1, wicket_type: 'bowled', dismissed_player_id: 'a' }),
    ball({ bowler_id: 'y', batter_id: 'c', is_wicket: 1, wicket_type: 'runOut', dismissed_player_id: 'b' }),
  ], name, { number: 2, batting_team_id: 't' });
  assert.deepEqual(
    [card.number, card.battingTeamId, card.runs, card.wickets, card.overs, card.fours, card.sixes],
    [2, 't', 25, 2, '0.5', 2, 1],
    'byes are not a boundary; penalty runs are in the total but are not a ball',
  );
  assert.equal(card.runRate, 30);
  assert.deepEqual(card.batting.map((b) => [b.name, b.runs, b.balls, b.out]), [
    ['a', 14, 5, true], ['b', 0, 0, true], ['c', 0, 1, false],
  ]);
  assert.deepEqual(card.bowling.map((b) => [b.name, b.wickets, b.runs, b.overs]), [['y', 1, 0, '0.2'], ['x', 0, 16, '0.3']]);
});

test('every ball, undo and new innings gives the score another name', () => {
  const view = { inningsNumber: 1, status: 'live', target: null, score: { runs: 10, wickets: 1, legalBalls: 9 }, lastBall: { id: 'e9', number: 9, kind: 'ball' } };
  const same = scoreRevision(structuredClone(view));
  assert.equal(scoreRevision(view), same);
  const others = [
    { ...view, lastBall: { id: 'e10', number: 10, kind: 'ball' } },
    { ...view, lastBall: { id: 'e9b', number: 9, kind: 'ball' } },
    { ...view, inningsNumber: 2 },
    { ...view, status: 'completed' },
    { ...view, target: 160 },
    { ...view, score: { ...view.score, runs: 11 } },
  ].map(scoreRevision);
  assert.equal(new Set([same, ...others]).size, 7);
  assert.equal(typeof scoreRevision({}), 'string', 'a match without a score has a name too');
});
