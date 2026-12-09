import assert from 'node:assert/strict';
import { test } from 'node:test';

import { buildOverlayStats } from '../src/overlaystats.js';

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
