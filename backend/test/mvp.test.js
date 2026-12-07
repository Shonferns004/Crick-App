import assert from 'node:assert/strict';
import { test } from 'node:test';

import { aggregateMvp, computeMatchMvp, winProbabilityFor } from '../src/mvp.js';

const match = (overrides = {}) => ({
  id: 'm1',
  team_a_id: 't1',
  team_b_id: 't2',
  overs: 2,
  status: 'completed',
  ...overrides,
});

const innings = (overrides = {}) => ({
  id: 'i1',
  match_id: 'm1',
  batting_team_id: 't1',
  bowling_team_id: 't2',
  number: 1,
  target: null,
  ...overrides,
});

let sequence = 0;
const ball = (overrides = {}) => ({
  id: `e${sequence++}`,
  innings_id: 'i1',
  seq: sequence,
  batter_id: 'p1',
  non_striker_id: 'p2',
  bowler_id: 'b1',
  runs_bat: 0,
  extra_runs: 0,
  extra_type: 'none',
  is_wicket: 0,
  wicket_type: null,
  dismissed_player_id: null,
  fielder_id: null,
  ...overrides,
});

const squad = (players) =>
  players.map(([playerId, teamId, order]) => ({
    player_id: playerId,
    team_id: teamId,
    batting_order: order,
  }));

test('win probability rises with runs and falls with wickets', () => {
  const base = winProbabilityFor({
    inningsNumber: 2,
    runs: 30,
    wickets: 2,
    legalBalls: 6,
    oversLimit: 20,
    target: 160,
  });
  const better = winProbabilityFor({
    inningsNumber: 2,
    runs: 60,
    wickets: 2,
    legalBalls: 6,
    oversLimit: 20,
    target: 160,
  });
  const worse = winProbabilityFor({
    inningsNumber: 2,
    runs: 30,
    wickets: 6,
    legalBalls: 6,
    oversLimit: 20,
    target: 160,
  });
  assert.ok(better > base);
  assert.ok(worse < base);
  assert.ok(base > 0 && base < 1);
});

test('a six earns the batter points and costs the bowler', () => {
  const events = [ball({ runs_bat: 6 })];
  const result = computeMatchMvp({
    match: match(),
    innings: [innings()],
    eventsByInnings: { i1: events },
    players: [
      { id: 'p1', name: 'Batter' },
      { id: 'b1', name: 'Bowler' },
    ],
    matchPlayers: squad([
      ['p1', 't1', 0],
      ['b1', 't2', 5],
    ]),
  });
  const batter = result.players.find((p) => p.playerId === 'p1');
  const bowler = result.players.find((p) => p.playerId === 'b1');
  assert.ok(batter.batting > 0, `bat ${batter.batting}`);
  assert.ok(bowler.bowling < 0, `bowl ${bowler.bowling}`);
  assert.equal(batter.items[0].label.includes('Six'), true);
  assert.ok(batter.items[0].points > 0);
});

test('a wicket earns the bowler points', () => {
  const chase = innings({
    id: 'i2',
    number: 2,
    batting_team_id: 't2',
    bowling_team_id: 't1',
    target: 13,
  });
  const events = [
    ball({
      innings_id: 'i2',
      is_wicket: 1,
      wicket_type: 'bowled',
      dismissed_player_id: 'p1',
    }),
  ];
  const result = computeMatchMvp({
    match: match(),
    innings: [chase],
    eventsByInnings: { i2: events },
    players: [
      { id: 'p1', name: 'Batter' },
      { id: 'b1', name: 'Bowler' },
    ],
    matchPlayers: squad([
      ['p1', 't2', 0],
      ['b1', 't1', 5],
    ]),
  });
  const bowler = result.players.find((p) => p.playerId === 'b1');
  assert.ok(bowler.bowling > 0, `bowl ${bowler.bowling}`);
  assert.equal(bowler.wickets, 1);
});

test('catches give the fielder a share of the wicket swing', () => {
  const chase = innings({
    id: 'i2',
    number: 2,
    batting_team_id: 't2',
    bowling_team_id: 't1',
    target: 13,
  });
  const events = [
    ball({
      innings_id: 'i2',
      is_wicket: 1,
      wicket_type: 'caught',
      dismissed_player_id: 'p1',
      fielder_id: 'f1',
    }),
  ];
  const result = computeMatchMvp({
    match: match(),
    innings: [chase],
    eventsByInnings: { i2: events },
    players: [
      { id: 'p1', name: 'Batter' },
      { id: 'b1', name: 'Bowler' },
      { id: 'f1', name: 'Fielder' },
    ],
    matchPlayers: squad([
      ['p1', 't2', 0],
      ['b1', 't1', 5],
      ['f1', 't1', 6],
    ]),
  });
  const fielder = result.players.find((p) => p.playerId === 'f1');
  assert.ok(fielder.fielding > 0, `field ${fielder.fielding}`);
  assert.equal(fielder.catches, 1);
});

test('player of the match comes from the winning side in the top three', () => {
  // t1 30 runs, t2 chases 31 with a big over.
  const first = innings();
  const second = innings({
    id: 'i2',
    number: 2,
    batting_team_id: 't2',
    bowling_team_id: 't1',
    target: 31,
  });
  const firstEvents = Array.from({ length: 6 }, () =>
    ball({ runs_bat: 5 }),
  );
  const secondEvents = Array.from({ length: 7 }, () =>
    ball({ innings_id: 'i2', runs_bat: 5, batter_id: 'q1', bowler_id: 'a1' }),
  );
  const result = computeMatchMvp({
    match: match({ overs: 2 }),
    innings: [first, second],
    eventsByInnings: { i1: firstEvents, i2: secondEvents },
    players: [
      { id: 'p1', name: 'First batter' },
      { id: 'q1', name: 'Chaser' },
      { id: 'a1', name: 'First bowler' },
    ],
    matchPlayers: squad([
      ['p1', 't1', 0],
      ['a1', 't1', 5],
      ['q1', 't2', 0],
    ]),
  });
  assert.equal(result.winnerTeamId, 't2');
  assert.ok(result.playerOfMatch);
  assert.equal(result.playerOfMatch.playerId, 'q1');
});

test('aggregateMvp sums match points', () => {
  const aggregate = aggregateMvp([
    {
      players: [
        { playerId: 'p1', name: 'A', batting: 1.2, bowling: 0, fielding: 0, total: 1.2 },
        { playerId: 'p2', name: 'B', batting: 0, bowling: 0.8, fielding: 0, total: 0.8 },
      ],
    },
    {
      players: [
        { playerId: 'p1', name: 'A', batting: 0.4, bowling: 0.1, fielding: 0, total: 0.5 },
      ],
    },
  ]);
  assert.equal(aggregate.players[0].playerId, 'p1');
  assert.equal(aggregate.players[0].total, 1.7);
  assert.deepEqual(aggregate.heroes, { player: 'A', batter: 'A', bowler: 'B' });
});
