import assert from 'node:assert/strict';
import { test } from 'node:test';

import { chaseResult, computeInnings, countsAsWicket, isBowlersWicket, runsSwapStrike, wicketsForAllOut } from '../src/score.js';

const ball = (o = {}) => ({ batter_id: 'a', runs_bat: 0, extra_runs: 0, extra_type: 'none', is_wicket: 0, ...o });
const out = (wicket_type = 'bowled') => ball({ is_wicket: 1, wicket_type });

test('only runs the batters ran change the strike', () => {
  const swaps = (extra_type, extra_runs, runs_bat = 0) => runsSwapStrike(ball({ extra_type, extra_runs, runs_bat }));
  assert.equal(swaps('none', 0, 1), true);
  assert.equal(swaps('none', 0, 4), false);
  assert.equal(swaps('wide', 1), false, 'a plain wide');
  assert.equal(swaps('wide', 2), true, 'a wide and one run');
  assert.equal(swaps('wide', 5), false, 'a wide to the boundary');
  assert.equal(swaps('noBall', 1), false, 'a plain no-ball');
  assert.equal(swaps('noBall', 1, 1), true, 'a no-ball and a single');
  assert.equal(swaps('noBall', 1, 4), false, 'a no-ball hit for four');
  assert.equal(swaps('noBall', 2), true, 'a no-ball and a bye');
  assert.equal(swaps('bye', 1), true);
  assert.equal(swaps('legBye', 2), false);
  assert.equal(swaps('penalty', 5), false);
});

test('retiring hurt is not a wicket for anyone', () => {
  assert.equal(countsAsWicket(out('retiredHurt')), false);
  assert.equal(countsAsWicket({ is_wicket: 1, wicketType: 'retiredHurt' }), false, 'the app snapshot spelling');
  assert.equal(countsAsWicket(out('runOut')), true);
  assert.equal(countsAsWicket(ball()), false);
  assert.equal(isBowlersWicket(out('caught')), true);
  for (const type of ['runOut', 'retiredHurt', 'obstructing', 'timedOut']) assert.equal(isBowlersWicket(out(type)), false, type);
  assert.equal(computeInnings([out('retiredHurt'), out()], 20).wickets, 1);
});

test('a side with fewer players is all out sooner', () => {
  assert.deepEqual([0, 1, 2, 6, 11, 15].map(wicketsForAllOut), [10, 10, 1, 5, 10, 10]);
  const five = Array.from({ length: 5 }, () => out());
  assert.equal(computeInnings(five, 20).complete, false, 'squad unknown');
  assert.equal(computeInnings(five, 20, null, 6).complete, true);
  assert.equal(computeInnings(five, 20, null, 7).complete, false);
});

test('a retirement ends the innings only when nobody else can bat', () => {
  const three = [out(), out(), out('retiredHurt')];
  assert.equal(computeInnings(three, 20, null, 4).complete, true, 'the last pair is broken');
  assert.equal(computeInnings(three, 20, null, 5).complete, false);
  // The retired batter comes back for the last wicket.
  const back = [out('retiredHurt'), out(), out()];
  assert.equal(computeInnings(back, 20, null, 4).complete, false);
  assert.equal(computeInnings([...back, out()], 20, null, 4).complete, true);
});

test('the result names the right side, or a tie', () => {
  const result = (runs) => chaseResult({ runs, target: 51, chasing: 'BRV', defending: 'ALP' });
  assert.equal(result(51), 'BRV won');
  assert.equal(result(50), 'Match tied');
  assert.equal(result(49), 'ALP won by 1 run');
  assert.equal(result(20), 'ALP won by 30 runs');
});
