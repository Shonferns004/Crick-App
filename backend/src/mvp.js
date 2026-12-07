/**
 * MVP scoring built on a Pressure Index: every delivery moves the batting
 * side's win probability, and that movement is credited to the batter, the
 * bowler and (on wickets) the fielder.
 *
 * CricHeroes' current MVP is also pressure-index based, but their win
 * probability curve is proprietary. This is our own documented curve, so the
 * points stay explainable: each row in the breakdown is one delivery's swing.
 *
 * The model:
 * - Innings 1: project the final total from the current run rate, adjusted for
 *   wickets in hand, and compare it with the format par score.
 * - Innings 2: compare the required run rate with an achievable rate that
 *   depends on wickets in hand.
 * - Win probability is a logistic curve, so the same boundary is worth more
 *   when the game is tight and less in a dead match.
 */

const POINTS_PER_PROBABILITY = 10;

const sigmoid = (x) => 1 / (1 + Math.exp(-x));

const isLegal = (event) =>
  event.extra_type !== 'wide' && event.extra_type !== 'noBall';

const batRunsOf = (event) =>
  event.extra_type === 'none' || event.extra_type === 'noBall'
    ? Number(event.runs_bat || 0)
    : 0;

const legalBallsOf = (events) => events.filter(isLegal).length;

const runsOf = (events) =>
  events.reduce(
    (sum, event) => sum + batRunsOf(event) + Number(event.extra_runs || 0),
    0,
  );

export function parScoreFor(overs) {
  // A reasonable amateur par score per format, used for first-innings pressure.
  if (overs <= 5) return overs * 9;
  if (overs <= 10) return overs * 8;
  if (overs <= 20) return 150;
  if (overs <= 35) return 230;
  if (overs <= 50) return 280;
  return 300;
}

export function winProbabilityFor({
  inningsNumber,
  runs,
  wickets,
  legalBalls,
  oversLimit,
  target,
}) {
  const totalBalls = Math.max(1, oversLimit * 6);
  const ballsLeft = Math.max(0, totalBalls - legalBalls);
  const wicketsLeft = Math.max(0, 10 - wickets);

  if (inningsNumber >= 2) {
    const needed = Math.max(0, Number(target || 0) - runs);
    if (ballsLeft === 0) return needed === 0 ? 1 : 0;
    if (needed === 0) return 1;
    const requiredRate = needed / (ballsLeft / 6);
    // A side with wickets in hand can sustain a higher rate.
    const achievable = 5 + wicketsLeft * 0.9;
    return sigmoid((achievable - requiredRate) / 3);
  }

  const par = parScoreFor(oversLimit);
  const parRate = par / totalBalls;
  const currentRate = legalBalls === 0 ? parRate : runs / legalBalls;
  // Early in the innings the par rate carries more weight; later the actual
  // scoring rate takes over.
  const weight = Math.min(1, legalBalls / totalBalls);
  const blendedRate = parRate * (1 - weight) + currentRate * weight;
  const projection =
    runs + blendedRate * ballsLeft * (0.55 + 0.045 * wicketsLeft);
  return sigmoid(((projection - par) / par) * 5);
}

function labelFor(event) {
  if (event.is_wicket) return 'Wicket';
  if (event.extra_type === 'wide') return 'Wide';
  if (event.extra_type === 'noBall') return 'No ball';
  if (event.runs_bat === 6) return 'Six';
  if (event.runs_bat === 4) return 'Four';
  if (event.runs_bat === 0) return 'Dot ball';
  return `${event.runs_bat} run${event.runs_bat === 1 ? '' : 's'}`;
}

export function computeMatchMvp({
  match,
  innings,
  eventsByInnings,
  players = [],
  matchPlayers = [],
}) {
  const names = new Map(players.map((player) => [player.id, player.name]));
  const playerTeams = new Map(
    matchPlayers.map((entry) => [entry.player_id, entry.team_id]),
  );

  const drafts = new Map();
  const draft = (id) => {
    if (!drafts.has(id)) {
      drafts.set(id, {
        playerId: id,
        name: names.get(id) || id,
        batting: 0,
        bowling: 0,
        fielding: 0,
        runs: 0,
        balls: 0,
        wickets: 0,
        catches: 0,
        items: [],
      });
    }
    return drafts.get(id);
  };

  const oversLimit = Number(match.overs || 20);

  for (const inn of innings) {
    const events = eventsByInnings[inn.id] || [];
    const target = inn.target ?? null;

    let runs = 0;
    let legalBalls = 0;
    let wickets = 0;
    let probability = winProbabilityFor({
      inningsNumber: inn.number,
      runs,
      wickets,
      legalBalls,
      oversLimit,
      target,
    });

    for (const event of events) {
      runs += batRunsOf(event) + Number(event.extra_runs || 0);
      if (isLegal(event)) legalBalls += 1;
      if (event.is_wicket) wickets += 1;

      const next = winProbabilityFor({
        inningsNumber: inn.number,
        runs,
        wickets,
        legalBalls,
        oversLimit,
        target,
      });
      const delta = next - probability;
      probability = next;

      const batter = draft(event.batter_id);
      batter.runs += batRunsOf(event);
      if (event.extra_type !== 'wide') batter.balls += 1;
      batter.batting += delta * POINTS_PER_PROBABILITY;

      const bowler = draft(event.bowler_id);
      bowler.bowling -= delta * POINTS_PER_PROBABILITY;
      if (event.is_wicket && event.wicket_type) {
        const credited = [
          'bowled',
          'lbw',
          'stumped',
          'caught',
          'hitWicket',
        ].includes(event.wicket_type);
        if (credited) bowler.wickets += 1;
      }

      const points = Math.abs(delta) * POINTS_PER_PROBABILITY;
      if (points >= 0.02) {
        const over = `${Math.floor((legalBalls - 1) / 6)}.${((legalBalls - 1) % 6) + 1}`;
        const swing = `${(delta * 100).toFixed(0)}%`;
        batter.items.push({
          section: 'Batting',
          label: `${over} ${labelFor(event)}`,
          detail: `Win probability ${delta >= 0 ? '+' : ''}${swing}`,
          points: delta * POINTS_PER_PROBABILITY,
        });
        bowler.items.push({
          section: 'Bowling',
          label: `${over} ${labelFor(event)}`,
          detail: `Win probability ${delta >= 0 ? '-' : '+'}${swing}`,
          points: -delta * POINTS_PER_PROBABILITY,
        });
      }

      if (event.is_wicket && event.fielder_id) {
        const share =
          event.wicket_type === 'runOut'
            ? 1
            : event.wicket_type === 'caught' || event.wicket_type === 'stumped'
              ? 0.2
              : 0;
        if (share > 0) {
          const fielder = draft(event.fielder_id);
          const fielding = -delta * POINTS_PER_PROBABILITY * share;
          fielder.fielding += fielding;
          fielder.catches += 1;
          fielder.items.push({
            section: 'Fielding',
            label: `${Math.floor((legalBalls - 1) / 6)}.${((legalBalls - 1) % 6) + 1} ${labelFor(event)}`,
            detail:
              event.wicket_type === 'runOut'
                ? 'Run out · full wicket swing'
                : 'Catch / stumping · 20% of the wicket swing',
            points: fielding,
          });
        }
      }
    }
  }

  const playersOut = [...drafts.values()]
    .map((entry) => {
      const items = entry.items
        .filter((item) => Math.abs(item.points) >= 0.01)
        .sort((a, b) => Math.abs(b.points) - Math.abs(a.points))
        .slice(0, 10)
        .map((item) => ({ ...item, points: Number(item.points.toFixed(3)) }));
      return {
        ...entry,
        total: Number(
          (
            entry.batting +
            entry.bowling +
            entry.fielding
          ).toFixed(3),
        ),
        batting: Number(entry.batting.toFixed(3)),
        bowling: Number(entry.bowling.toFixed(3)),
        fielding: Number(entry.fielding.toFixed(3)),
        items,
        breakdown: {
          batting: Number(entry.batting.toFixed(3)),
          bowling: Number(entry.bowling.toFixed(3)),
          fielding: Number(entry.fielding.toFixed(3)),
        },
      };
    })
    .sort((a, b) => b.total - a.total);

  let winner = null;
  if (match.status === 'completed' && innings.length >= 2) {
    const first = innings[0];
    const last = innings[innings.length - 1];
    const firstRuns = runsOf(eventsByInnings[first.id] || []);
    const lastRuns = runsOf(eventsByInnings[last.id] || []);
    if (lastRuns > firstRuns) winner = last.batting_team_id;
    else if (firstRuns > lastRuns) winner = first.batting_team_id;
  }

  let playerOfMatch = null;
  let fighterOfMatch = null;
  if (playersOut.length) {
    const top = playersOut.slice(0, 3);
    if (winner) {
      playerOfMatch =
        top.find((player) => playerTeams.get(player.playerId) === winner) ||
        playersOut[0];
      fighterOfMatch =
        top.find(
          (player) =>
            player.playerId !== playerOfMatch.playerId &&
            playerTeams.get(player.playerId) &&
            playerTeams.get(player.playerId) !== winner,
        ) || null;
    } else {
      playerOfMatch = playersOut[0];
    }
  }

  // Wickets and balls are useful context for the hero cards.
  for (const entry of playersOut) {
    entry.balls = drafts.get(entry.playerId).balls;
  }

  return {
    matchId: match.id ?? null,
    winnerTeamId: winner,
    players: playersOut,
    playerOfMatch,
    fighterOfMatch,
  };
}

/** Rolls per-match MVP results into a tournament table. */
export function aggregateMvp(results) {
  const totals = new Map();
  for (const result of results) {
    for (const player of result.players || []) {
      const entry = totals.get(player.playerId) || {
        playerId: player.playerId,
        name: player.name,
        matches: 0,
        batting: 0,
        bowling: 0,
        fielding: 0,
        total: 0,
        items: [],
        matchPoints: [],
      };
      entry.matches += 1;
      entry.batting += player.batting;
      entry.bowling += player.bowling;
      entry.fielding += player.fielding;
      entry.total += player.total;
      entry.matchPoints.push({
        matchId: result.matchId || null,
        total: Number(Number(player.total).toFixed(2)),
      });
      totals.set(player.playerId, entry);
    }
  }
  const players = [...totals.values()]
    .map((entry) => ({
      ...entry,
      batting: Number(entry.batting.toFixed(3)),
      bowling: Number(entry.bowling.toFixed(3)),
      fielding: Number(entry.fielding.toFixed(3)),
      total: Number(entry.total.toFixed(3)),
      breakdown: {
        batting: Number(entry.batting.toFixed(3)),
        bowling: Number(entry.bowling.toFixed(3)),
        fielding: Number(entry.fielding.toFixed(3)),
      },
    }))
    .sort((a, b) => b.total - a.total);

  const bestBatting =
    [...players].sort((a, b) => b.batting - a.batting)[0] || null;
  const bestBowling =
    [...players].sort((a, b) => b.bowling - a.bowling)[0] || null;

  return {
    players,
    heroes: players.length
      ? {
          player: players[0].name,
          batter: bestBatting?.name || players[0].name,
          bowler: bestBowling?.name || players[0].name,
        }
      : null,
  };
}
