import assert from 'node:assert/strict';
import { test } from 'node:test';

import { aggregateMvp, computeMatchMvp } from '../src/mvp.js';

const match = (overrides = {}) => ({
  id: 'm1',
  team_a_id: 't1',
  team_b_id: 't2',
  overs: 20,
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

const ball = (overrides = {}) => ({
  id: `e${Math.random()}`,
  innings_id: 'i1',
  seq: 0,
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

test('batting: 10 runs is one point', () => {
  const events = [
    ...Array.from({ length: 4 }, () => ball({ runs_bat: 6 })),
    ...Array.from({ length: 4 }, () => ball({ runs_bat: 4 })),
    ...Array.from({ length: 20 }, () => ball({ runs_bat: 1, batter_id: 'p2' })),
  ];
  let i = 0;
  for (const event of events) {
    event.seq = i;
    event.id = `e${i++}`;
  }
  // p1 40 off 8, p2 20 off 20 → team 60 in 28 balls. p1 outscores team SR.
  const result = computeMatchMvp({
    match: match(),
    innings: [innings()],
    eventsByInnings: { i1: events },
    players: [
      { id: 'p1', name: 'P One' },
      { id: 'p2', name: 'P Two' },
      { id: 'b1', name: 'B One' },
    ],
    matchPlayers: squad([
      ['p1', 't1', 0],
      ['p2', 't1', 1],
      ['b1', 't2', 10],
    ]),
  });
  const p1 = result.players.find((player) => player.playerId === 'p1');
  const p2 = result.players.find((player) => player.playerId === 'p2');
  assert.equal(p1.batting > 0, true);
  assert.ok(p1.items.some((item) => item.label === 'Strike-rate bonus'));
  // 20 off 20 (SR 100) is slower than the team (SR 214) so it is penalised.
  assert.ok(p2.batting < 2, `p2 batting ${p2.batting}`);
  assert.ok(p2.items.some((item) => item.label === 'Strike-rate penalty'));
  assert.ok(
    Math.abs(
      p1.items.reduce((sum, item) => sum + item.points, 0) - p1.batting,
    ) < 0.01,
  );
});

test('bowling: a costly spell is penalised against the team strike rate', () => {
  const events = [
    // Four expensive balls: 6, 6, 4, 4 → 20 runs, team SR 500.
    ball({ id: 'e1', seq: 0, runs_bat: 6 }),
    ball({ id: 'e2', seq: 1, runs_bat: 6 }),
    ball({ id: 'e3', seq: 2, runs_bat: 4 }),
    ball({ id: 'e4', seq: 3, runs_bat: 4 }),
  ];
  // Bowler concedes 20 off 4 balls (SR 500) — same as the team, no bonus.
  const even = computeMatchMvp({
    match: match(),
    innings: [innings()],
    eventsByInnings: { i1: events },
    players: [{ id: 'b1', name: 'Bowler' }],
    matchPlayers: squad([['b1', 't2', 6]]),
  });
  const evenBowler = even.players.find((p) => p.playerId === 'b1');
  assert.ok(Math.abs(evenBowler.bowling) < 0.01);

  // Now a bowler who concedes 12 in 2 balls (SR 600) while the rest of the
  // attack concedes 12 in 12 balls — the team SR is 171, so he is penalised.
  const costly = [
    ball({ id: 'e5', seq: 4, runs_bat: 6 }),
    ball({ id: 'e6', seq: 5, runs_bat: 6 }),
    ...Array.from({ length: 12 }, (_, i) =>
      ball({
        id: `s${i}`,
        seq: 6 + i,
        runs_bat: 1,
        bowler_id: 'b2',
      }),
    ),
  ];
  const result = computeMatchMvp({
    match: match(),
    innings: [innings()],
    eventsByInnings: { i1: costly },
    players: [
      { id: 'b1', name: 'Bowler' },
      { id: 'b2', name: 'Other' },
    ],
    matchPlayers: squad([
      ['b1', 't2', 6],
      ['b2', 't2', 7],
    ]),
  });
  const bowler = result.players.find((p) => p.playerId === 'b1');
  assert.ok(bowler.bowling < 0, `bowling ${bowler.bowling}`);
  // The economy swing is capped at one point.
  assert.ok(bowler.bowling >= -1.0001, `capped bowling ${bowler.bowling}`);
  assert.ok(bowler.items.some((item) => item.label === 'Economy penalty'));
});

test('bowling: wicket quality, 3-wicket bonus and fielder 20%', () => {
  const events = [
    ball({
      id: 'e1',
      seq: 0,
      is_wicket: 1,
      wicket_type: 'caught',
      fielder_id: 'f1',
      dismissed_player_id: 'p1',
    }),
    ball({
      id: 'e2',
      seq: 1,
      batter_id: 'p3',
      is_wicket: 1,
      wicket_type: 'bowled',
      dismissed_player_id: 'p3',
    }),
    ball({
      id: 'e3',
      seq: 2,
      batter_id: 'p4',
      is_wicket: 1,
      wicket_type: 'lbw',
      dismissed_player_id: 'p4',
    }),
    ball({ id: 'e4', seq: 3, batter_id: 'p2', runs_bat: 2 }),
  ];
  const result = computeMatchMvp({
    match: match(),
    innings: [innings()],
    eventsByInnings: { i1: events },
    players: [
      { id: 'b1', name: 'Bowler' },
      { id: 'f1', name: 'Fielder' },
    ],
    matchPlayers: squad([
      ['p1', 't1', 0],
      ['p2', 't1', 1],
      ['p3', 't1', 2],
      ['p4', 't1', 3],
      ['b1', 't2', 6],
      ['f1', 't2', 7],
    ]),
  });
  const bowler = result.players.find((player) => player.playerId === 'b1');
  const fielder = result.players.find((player) => player.playerId === 'f1');
  // 3 top-order wickets at 1.8 each plus 0.5 for the third wicket.
  assert.ok(Math.abs(bowler.bowling - 5.9) < 0.2, `bowling ${bowler.bowling}`);
  assert.ok(Math.abs(fielder.fielding - 0.36) < 0.0001);

  // The breakdown explains every point.
  assert.ok(Math.abs(bowler.breakdown.wicketBase - 5.4) < 0.2);
  assert.ok(Math.abs(bowler.breakdown.milestoneBonus - 0.5) < 0.0001);
  assert.ok(bowler.items.some((item) => item.label === 'Wicket #1'));
  assert.ok(bowler.items.some((item) => item.label === '3-wicket bonus'));
  assert.ok(
    fielder.items.some(
      (item) => item.section === 'Fielding' && item.label === 'Catch',
    ),
  );
  assert.ok(
    Math.abs(
      bowler.items.reduce((sum, item) => sum + item.points, 0) - bowler.bowling,
    ) < 0.01,
  );
});

test('player of the match: winning side wins inside the top three', () => {
  const firstEvents = [
    ...Array.from({ length: 5 }, () => ball({ runs_bat: 6, batter_id: 'a1' })),
    ...Array.from({ length: 5 }, () => ball({ runs_bat: 6, batter_id: 'a1' })),
  ];
  let i = 0;
  for (const event of firstEvents) {
    event.seq = i;
    event.id = `a${i++}`;
  }
  const secondEvents = Array.from({ length: 5 }, () =>
    ball({ innings_id: 'i2', runs_bat: 6, batter_id: 'b1', bowler_id: 'a3' }),
  );
  let j = 0;
  for (const event of secondEvents) {
    event.seq = j;
    event.id = `b${j++}`;
  }

  const result = computeMatchMvp({
    match: match(),
    innings: [
      innings(),
      innings({
        id: 'i2',
        number: 2,
        batting_team_id: 't2',
        bowling_team_id: 't1',
        target: 61,
      }),
    ],
    eventsByInnings: { i1: firstEvents, i2: secondEvents },
    players: [
      { id: 'a1', name: 'Top' },
      { id: 'b1', name: 'Fighter' },
      { id: 'a3', name: 'Bowler A' },
    ],
    matchPlayers: squad([
      ['a1', 't1', 0],
      ['a2', 't1', 1],
      ['a3', 't1', 5],
      ['b1', 't2', 0],
      ['b2', 't2', 1],
    ]),
  });

  assert.equal(result.winnerTeamId, 't1');
  assert.equal(result.playerOfMatch.playerId, 'a1');
  assert.equal(result.fighterOfMatch.playerId, 'b1');
});

test('aggregateMvp sums matches and suggests heroes', () => {
  const aggregate = aggregateMvp([
    {
      players: [
        { playerId: 'p1', name: 'A', batting: 6, bowling: 0, fielding: 0, total: 6 },
        { playerId: 'p2', name: 'B', batting: 2, bowling: 3, fielding: 0, total: 5 },
      ],
    },
    {
      players: [
        { playerId: 'p1', name: 'A', batting: 2, bowling: 1, fielding: 0, total: 3 },
        { playerId: 'p2', name: 'B', batting: 0, bowling: 2, fielding: 1, total: 3 },
      ],
    },
  ]);
  assert.equal(aggregate.players[0].playerId, 'p1');
  assert.equal(aggregate.players[0].total, 9);
  assert.deepEqual(aggregate.heroes, { player: 'A', batter: 'A', bowler: 'B' });
});
