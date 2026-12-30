import { countsAsWicket } from './score.js';

/**
 * Our own MVP scoring engine.
 *
 * Design goals:
 * - Every point comes from something a scorer recorded.
 * - Weights live in the `mvp_config` table, so admins can tune the model.
 * - The ball-by-ball Pressure Index is used as a modifier, not the whole model,
 *   so a tight finish nudges the ranking without dominating it.
 *
 * Formula (all weights configurable):
 *
 * Batting   = runs × batting_run
 *           + 4s × batting_four + 6s × batting_six
 *           + strike-rate adjustment vs the team (capped %)
 *           + not-out bonus
 * Bowling   = wickets × bowling_wicket
 *           + dot balls × bowling_dot
 *           + maidens × bowling_maiden
 *           + 3/5/10-wicket milestone bonus
 *           + economy adjustment vs the team (capped points)
 * Fielding  = catches × fielding_catch
 *           + run outs × fielding_runout
 *           + stumpings × fielding_stumping
 * Pressure  = pressure_weight × (sum of this player's win-probability swings
 *             × 10), credited to the batter and debited from the bowler.
 *
 * Player of the Match: best winning-side player in the top three, otherwise
 * the overall leader. Fighter of the Match: best losing-side player in the top
 * three, skipped when that player already won the award.
 */

const sigmoid = (x) => 1 / (1 + Math.exp(-x));

const isLegal = (event) =>
  event.extra_type !== 'wide' && event.extra_type !== 'noBall';

const batRunsOf = (event) =>
  event.extra_type === 'none' || event.extra_type === 'noBall'
    ? Number(event.runs_bat || 0)
    : 0;

export const DEFAULT_CONFIG = {
  batting_run: 1.0,
  batting_four: 0.5,
  batting_six: 1.0,
  batting_sr_pct: 0.08,
  batting_sr_cap: 0.1,
  batting_not_out: 2.0,
  bowling_wicket: 20,
  bowling_dot: 0.5,
  bowling_maiden: 5,
  bowling_economy_cap: 10,
  bowling_w3: 5,
  bowling_w5: 10,
  bowling_w10: 15,
  fielding_catch: 8,
  fielding_runout: 10,
  fielding_stumping: 8,
  pressure_weight: 0.15,
};

const configNumber = (config, key) => {
  const value = Number(config?.[key]);
  return Number.isFinite(value) ? value : DEFAULT_CONFIG[key];
};

export function parScoreFor(overs) {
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
    const achievable = 5 + wicketsLeft * 0.9;
    return sigmoid((achievable - requiredRate) / 3);
  }

  const par = parScoreFor(oversLimit);
  const parRate = par / totalBalls;
  const currentRate = legalBalls === 0 ? parRate : runs / legalBalls;
  const weight = Math.min(1, legalBalls / totalBalls);
  const blendedRate = parRate * (1 - weight) + currentRate * weight;
  const projection =
    runs + blendedRate * ballsLeft * (0.55 + 0.045 * wicketsLeft);
  return sigmoid(((projection - par) / par) * 5);
}

const WICKET_TYPES = new Set([
  'bowled',
  'lbw',
  'stumped',
  'caught',
  'hitWicket',
]);

export function computeMatchMvp({
  match,
  innings,
  eventsByInnings,
  players = [],
  matchPlayers = [],
  config = DEFAULT_CONFIG,
}) {
  const names = new Map(players.map((player) => [player.id, player.name]));
  const playerTeams = new Map(
    matchPlayers.map((entry) => [entry.player_id, entry.team_id]),
  );
  const cfg = (key) => configNumber(config, key);

  const drafts = new Map();
  const draft = (id) => {
    if (!drafts.has(id)) {
      drafts.set(id, {
        playerId: id,
        name: names.get(id) || id,
        batting: 0,
        bowling: 0,
        fielding: 0,
        pressure: 0,
        runs: 0,
        balls: 0,
        fours: 0,
        sixes: 0,
        fifties: 0,
        hundreds: 0,
        wickets: 0,
        catches: 0,
        dots: 0,
        maidens: 0,
        runsConceded: 0,
        ballsBowled: 0,
        items: [],
      });
    }
    return drafts.get(id);
  };

  const addItem = (player, section, label, detail, points) => {
    if (Math.abs(points) < 0.001) return;
    player.items.push({ section, label, detail, points });
  };

  const oversLimit = Number(match.overs || 20);

  for (const inn of innings) {
    const events = eventsByInnings[inn.id] || [];
    const target = inn.target ?? null;

    // Team baselines for the strike-rate adjustments.
    let teamRuns = 0;
    let teamBalls = 0;
    for (const event of events) {
      teamRuns += batRunsOf(event) + Number(event.extra_runs || 0);
      if (isLegal(event)) teamBalls += 1;
    }
    const teamSr = teamBalls === 0 ? 0 : (teamRuns / teamBalls) * 100;
    const teamRpo = teamBalls === 0 ? 0 : teamRuns / (teamBalls / 6);

    const batterRuns = new Map();
    const batterBalls = new Map();
    const batterFours = new Map();
    const batterSixes = new Map();
    const batterOut = new Map();
    const bowlers = new Map();
    let probability = winProbabilityFor({
      inningsNumber: inn.number,
      runs: 0,
      wickets: 0,
      legalBalls: 0,
      oversLimit,
      target,
    });
    let runs = 0;
    let legalBalls = 0;
    let wickets = 0;

    for (const event of events) {
      const bat = batRunsOf(event);
      const total = bat + Number(event.extra_runs || 0);
      runs += total;
      if (isLegal(event)) legalBalls += 1;
      if (countsAsWicket(event)) wickets += 1;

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

      batterRuns.set(event.batter_id, (batterRuns.get(event.batter_id) || 0) + bat);
      if (event.extra_type !== 'wide') {
        batterBalls.set(
          event.batter_id,
          (batterBalls.get(event.batter_id) || 0) + 1,
        );
      }
      if (bat === 4) {
        batterFours.set(event.batter_id, (batterFours.get(event.batter_id) || 0) + 1);
      }
      if (bat === 6) {
        batterSixes.set(event.batter_id, (batterSixes.get(event.batter_id) || 0) + 1);
      }
      // Someone who retired hurt earlier may be batting again.
      batterOut.delete(event.batter_id);
      if (event.is_wicket) {
        const dismissed = event.dismissed_player_id || event.batter_id;
        batterOut.set(dismissed, true);
      }

      const batter = draft(event.batter_id);
      batter.pressure += delta * 10;

      const bowlerEntry = bowlers.get(event.bowler_id) || {
        balls: 0,
        runs: 0,
        wickets: 0,
        dots: 0,
        maidens: 0,
        overBalls: 0,
        overRuns: 0,
      };
      const conceded = bat + (isLegal(event) ? 0 : Number(event.extra_runs || 0));
      bowlerEntry.runs += conceded;
      bowlerEntry.overRuns += conceded;
      if (isLegal(event)) {
        bowlerEntry.balls += 1;
        bowlerEntry.overBalls += 1;
        if (bowlerEntry.overBalls === 6) {
          if (bowlerEntry.overRuns === 0) bowlerEntry.maidens += 1;
          bowlerEntry.overBalls = 0;
          bowlerEntry.overRuns = 0;
        }
      }
      if (conceded === 0 && event.extra_type !== 'wide') bowlerEntry.dots += 1;
      if (event.is_wicket && WICKET_TYPES.has(event.wicket_type)) {
        bowlerEntry.wickets += 1;
      }
      bowlers.set(event.bowler_id, bowlerEntry);

      draft(event.bowler_id).pressure -= delta * 10;

      if (event.is_wicket && event.fielder_id) {
        const fielder = draft(event.fielder_id);
        if (event.wicket_type === 'runOut') {
          fielder.fielding += cfg('fielding_runout');
          addItem(
            fielder,
            'Fielding',
            'Run out',
            'Direct hit',
            cfg('fielding_runout'),
          );
        } else if (
          event.wicket_type === 'caught' ||
          event.wicket_type === 'stumped'
        ) {
          const isStumping = event.wicket_type === 'stumped';
          const points = cfg(isStumping ? 'fielding_stumping' : 'fielding_catch');
          fielder.fielding += points;
          addItem(
            fielder,
            'Fielding',
            isStumping ? 'Stumping' : 'Catch',
            isStumping ? 'Wicket-keeping' : 'Caught dismissal',
            points,
          );
        }
        fielder.catches += 1;
      }
    }

    for (const [id, entry] of bowlers) {
      const bowler = draft(id);
      bowler.wickets += entry.wickets;
      bowler.runsConceded += entry.runs;
      bowler.ballsBowled += entry.balls;
      bowler.dots += entry.dots;
      bowler.maidens += entry.maidens;

      const wicketPoints = entry.wickets * cfg('bowling_wicket');
      if (wicketPoints > 0) {
        bowler.bowling += wicketPoints;
        addItem(
          bowler,
          'Bowling',
          `${entry.wickets} wicket${entry.wickets === 1 ? '' : 's'}`,
          `${entry.wickets} × ${cfg('bowling_wicket')}`,
          wicketPoints,
        );
      }
      if (entry.wickets >= 10) {
        bowler.bowling += cfg('bowling_w10');
        addItem(bowler, 'Bowling', '10-wicket bonus', 'Milestone', cfg('bowling_w10'));
      } else if (entry.wickets >= 5) {
        bowler.bowling += cfg('bowling_w5');
        addItem(bowler, 'Bowling', '5-wicket bonus', 'Milestone', cfg('bowling_w5'));
      } else if (entry.wickets >= 3) {
        bowler.bowling += cfg('bowling_w3');
        addItem(bowler, 'Bowling', '3-wicket bonus', 'Milestone', cfg('bowling_w3'));
      }
      if (entry.dots > 0) {
        const dotPoints = entry.dots * cfg('bowling_dot');
        bowler.bowling += dotPoints;
        addItem(
          bowler,
          'Bowling',
          `${entry.dots} dot ball${entry.dots === 1 ? '' : 's'}`,
          `${entry.dots} × ${cfg('bowling_dot')}`,
          dotPoints,
        );
      }
      if (entry.maidens > 0) {
        const maidenPoints = entry.maidens * cfg('bowling_maiden');
        bowler.bowling += maidenPoints;
        addItem(
          bowler,
          'Bowling',
          `${entry.maidens} maiden${entry.maidens === 1 ? '' : 's'}`,
          `${entry.maidens} × ${cfg('bowling_maiden')}`,
          maidenPoints,
        );
      }
      if (entry.balls > 0 && teamRpo > 0) {
        const playerRpo = entry.runs / (entry.balls / 6);
        const cap = cfg('bowling_economy_cap');
        const adjustment = Math.max(
          -cap,
          Math.min(cap, (teamRpo - playerRpo) * (entry.balls / 6)),
        );
        bowler.bowling += adjustment;
        addItem(
          bowler,
          'Bowling',
          adjustment >= 0 ? 'Economy bonus' : 'Economy penalty',
          `${playerRpo.toFixed(1)} RPO vs team ${teamRpo.toFixed(1)}`,
          adjustment,
        );
      }
    }

    for (const [id, runsScored] of batterRuns) {
      const batter = draft(id);
      batter.runs += runsScored;
      batter.balls += batterBalls.get(id) || 0;
      batter.fours += batterFours.get(id) || 0;
      batter.sixes += batterSixes.get(id) || 0;
      if (runsScored >= 100) batter.hundreds += 1;
      else if (runsScored >= 50) batter.fifties += 1;

      const runPoints = runsScored * cfg('batting_run');
      if (runPoints > 0) {
        batter.batting += runPoints;
        addItem(
          batter,
          'Batting',
          `${runsScored} runs`,
          `${runsScored} × ${cfg('batting_run')}`,
          runPoints,
        );
      }
      const boundaryPoints =
        (batterFours.get(id) || 0) * cfg('batting_four') +
        (batterSixes.get(id) || 0) * cfg('batting_six');
      if (boundaryPoints > 0) {
        batter.batting += boundaryPoints;
        addItem(
          batter,
          'Batting',
          'Boundaries',
          `${batterFours.get(id) || 0} fours · ${batterSixes.get(id) || 0} sixes`,
          boundaryPoints,
        );
      }
      const balls = batterBalls.get(id) || 0;
      if (teamSr > 0 && balls > 0 && runsScored > 0) {
        const playerSr = (runsScored / balls) * 100;
        const base = runsScored * cfg('batting_run');
        const cap = base * cfg('batting_sr_cap');
        const raw =
          ((playerSr / teamSr - 1) * cfg('batting_sr_pct')) * base;
        const adjustment = Math.max(-cap, Math.min(cap, raw));
        batter.batting += adjustment;
        addItem(
          batter,
          'Batting',
          adjustment >= 0 ? 'Strike-rate bonus' : 'Strike-rate penalty',
          `SR ${playerSr.toFixed(0)} vs team ${teamSr.toFixed(0)}`,
          adjustment,
        );
      }
      if (!batterOut.get(id) && balls > 0) {
        batter.batting += cfg('batting_not_out');
        addItem(
          batter,
          'Batting',
          'Not out',
          'Finished the innings unbeaten',
          cfg('batting_not_out'),
        );
      }
    }
  }

  const pressureWeight = cfg('pressure_weight');
  const playersOut = [...drafts.values()]
    .map((entry) => {
      const pressure = entry.pressure * pressureWeight;
      if (Math.abs(pressure) >= 0.01) {
        entry.items.push({
          section: 'Pressure',
          label: 'Pressure Index',
          detail: 'Win-probability swing across your balls',
          points: pressure,
        });
      }
      const batting = Number(entry.batting.toFixed(3));
      const bowling = Number(entry.bowling.toFixed(3));
      const fielding = Number(entry.fielding.toFixed(3));
      const pressurePoints = Number(pressure.toFixed(3));
      return {
        ...entry,
        batting,
        bowling,
        fielding,
        pressure: pressurePoints,
        total: Number((batting + bowling + fielding + pressurePoints).toFixed(3)),
        items: entry.items
          .map((item) => ({ ...item, points: Number(item.points.toFixed(3)) }))
          .sort((a, b) => Math.abs(b.points) - Math.abs(a.points)),
        breakdown: {
          batting,
          bowling,
          fielding,
          pressure: pressurePoints,
        },
      };
    })
    .sort((a, b) => b.total - a.total);

  let winner = null;
  if (match.status === 'completed' && innings.length >= 2) {
    const firstInn = innings[0];
    const lastInn = innings[innings.length - 1];
    const firstRuns = (eventsByInnings[firstInn.id] || []).reduce(
      (sum, event) => sum + batRunsOf(event) + Number(event.extra_runs || 0),
      0,
    );
    const lastRuns = (eventsByInnings[lastInn.id] || []).reduce(
      (sum, event) => sum + batRunsOf(event) + Number(event.extra_runs || 0),
      0,
    );
    if (lastRuns > firstRuns) winner = lastInn.batting_team_id;
    else if (firstRuns > lastRuns) winner = firstInn.batting_team_id;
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
        pressure: 0,
        total: 0,
        matchPoints: [],
      };
      entry.matches += 1;
      entry.batting += player.batting || 0;
      entry.bowling += player.bowling || 0;
      entry.fielding += player.fielding || 0;
      entry.pressure += player.pressure || 0;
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
      pressure: Number(entry.pressure.toFixed(3)),
      total: Number(entry.total.toFixed(3)),
      breakdown: {
        batting: Number(entry.batting.toFixed(3)),
        bowling: Number(entry.bowling.toFixed(3)),
        fielding: Number(entry.fielding.toFixed(3)),
        pressure: Number(entry.pressure.toFixed(3)),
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
