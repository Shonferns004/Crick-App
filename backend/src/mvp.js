/**
 * CricHeroes-style Most Valuable Player scoring, computed on the server from
 * the ball log so every client (app, admin, overlays) reads the same numbers.
 *
 * Rules (with CricHeroes' published updates):
 * - 10 runs = 1 MVP point.
 * - Batting: base points + strike-rate bonus only when the batter outscores
 *   the team strike rate. Par-score bonuses are no longer applied and slow
 *   innings are not penalised.
 * - Bowling: each wicket is worth the format's base runs per wicket, scaled by
 *   the dismissed batter's position (top 4 = 100%, 5-8 = 80%, 9-11 = 60%).
 *   3/5/10 wickets add 0.5/1/1.5. Maiden overs convert to wickets per format.
 * - Fielding: catches and stumpings give the fielder 20% of the wicket's
 *   points; a run out is worth the full wicket.
 * - Player of the Match: best winning-side player in the top three, otherwise
 *   the overall leader. Fighter of the Match: best losing-side player in the
 *   top three.
 */

const CREDITED_WICKETS = new Set([
  'bowled',
  'lbw',
  'stumped',
  'caught',
  'hitWicket',
]);

const RUNS_PER_POINT = 10;

export function baseRunsPerWicket(overs) {
  if (overs <= 7) return 12;
  if (overs <= 12) return 14;
  if (overs <= 16) return 16;
  if (overs <= 20) return 18;
  if (overs <= 26) return 20;
  if (overs <= 40) return 22;
  if (overs <= 50) return 25;
  if (overs <= 99) return 27;
  return 25;
}

export function strikeRateBonusPercent(overs) {
  if (overs <= 20) return 0.08;
  if (overs <= 35) return 0.06;
  if (overs <= 50) return 0.04;
  return 0.02;
}

export function maidensPerWicket(overs) {
  if (overs <= 7) return 1;
  if (overs <= 26) return 2;
  if (overs <= 50) return 3;
  return 6;
}

export function orderStrength(order) {
  if (order <= 4) return 1.0;
  if (order <= 8) return 0.8;
  return 0.6;
}

const isLegal = (event) =>
  event.extra_type !== 'wide' && event.extra_type !== 'noBall';

const batRunsOf = (event) =>
  event.extra_type === 'none' || event.extra_type === 'noBall'
    ? Number(event.runs_bat || 0)
    : 0;

export function computeMatchMvp({
  match,
  innings,
  eventsByInnings,
  players = [],
  matchPlayers = [],
  winnerTeamId = null,
}) {
  const names = new Map(players.map((p) => [p.id, p.name]));
  const orders = new Map();
  const playerTeams = new Map();
  for (const entry of matchPlayers) {
    playerTeams.set(entry.player_id, entry.team_id);
    orders.set(
      `${entry.team_id}:${entry.player_id}`,
      Number(entry.batting_order || 0) + 1,
    );
  }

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
      });
    }
    return drafts.get(id);
  };

  const overs = Number(match.overs || 20);
  const srPct = strikeRateBonusPercent(overs);
  const wicketRuns = baseRunsPerWicket(overs);
  const perMaiden = maidensPerWicket(overs);

  const inningsRuns = new Map();
  for (const inn of innings) {
    const events = eventsByInnings[inn.id] || [];
    let runs = 0;
    let legal = 0;
    for (const event of events) {
      runs += batRunsOf(event) + Number(event.extra_runs || 0);
      if (isLegal(event)) legal += 1;
    }
    inningsRuns.set(inn.id, { runs, legal });
  }

  for (const inn of innings) {
    const events = eventsByInnings[inn.id] || [];
    const { runs: teamRuns, legal: teamBalls } = inningsRuns.get(inn.id);
    const teamSr = teamBalls === 0 ? 0 : (teamRuns / teamBalls) * 100;

    // Batting.
    const faced = new Map();
    for (const event of events) {
      const id = event.batter_id;
      const entry = faced.get(id) || { runs: 0, balls: 0 };
      entry.runs += batRunsOf(event);
      if (event.extra_type !== 'wide') entry.balls += 1;
      faced.set(id, entry);
    }
    for (const [id, entry] of faced) {
      if (entry.balls === 0 && entry.runs === 0) continue;
      const player = draft(id);
      player.runs += entry.runs;
      player.balls += entry.balls;
      const basic = entry.runs / RUNS_PER_POINT;
      player.batting += basic;
      if (teamSr > 0 && entry.balls > 0) {
        const playerSr = (entry.runs / entry.balls) * 100;
        if (playerSr > teamSr) {
          player.batting += (playerSr / teamSr) * srPct * basic;
        }
      }
    }

    // Bowling + fielding.
    const bowlers = new Map();
    const bowl = (id) => {
      if (!bowlers.has(id)) {
        bowlers.set(id, {
          balls: 0,
          runs: 0,
          wickets: 0,
          maidens: 0,
          overBalls: 0,
          overRuns: 0,
        });
      }
      return bowlers.get(id);
    };

    for (const event of events) {
      const bowler = bowl(event.bowler_id);
      const bat = batRunsOf(event);
      const conceded = bat + (isLegal(event) ? 0 : Number(event.extra_runs || 0));
      bowler.runs += conceded;
      bowler.overRuns += conceded;

      if (isLegal(event)) {
        bowler.balls += 1;
        bowler.overBalls += 1;
        if (bowler.overBalls === 6) {
          if (bowler.overRuns === 0) bowler.maidens += 1;
          bowler.overBalls = 0;
          bowler.overRuns = 0;
        }
      }

      if (!event.is_wicket) continue;
      const dismissed = event.dismissed_player_id || event.batter_id;
      const order =
        orders.get(`${inn.batting_team_id}:${dismissed}`) || 6;
      const base = (wicketRuns * orderStrength(order)) / RUNS_PER_POINT;
      const type = event.wicket_type;

      if (CREDITED_WICKETS.has(type)) {
        bowler.wickets += 1;
        draft(event.bowler_id).bowling += base;
        if ((type === 'caught' || type === 'stumped') && event.fielder_id) {
          draft(event.fielder_id).fielding += base * 0.2;
          draft(event.fielder_id).catches += 1;
        }
      } else if (type === 'runOut' && event.fielder_id) {
        draft(event.fielder_id).fielding += base;
        draft(event.fielder_id).catches += 1;
      }
    }

    for (const [id, stat] of bowlers) {
      const player = draft(id);
      player.wickets += stat.wickets;
      if (stat.wickets >= 10) player.bowling += 1.5;
      else if (stat.wickets >= 5) player.bowling += 1.0;
      else if (stat.wickets >= 3) player.bowling += 0.5;

      if (perMaiden > 0 && stat.maidens > 0) {
        player.bowling +=
          (stat.maidens / perMaiden) * (wicketRuns / RUNS_PER_POINT);
      }

      if (stat.balls > 0 && teamSr > 0) {
        const playerSr = (stat.runs / stat.balls) * 100;
        if (playerSr > 0 && playerSr < teamSr) {
          player.bowling +=
            (teamSr / playerSr) * (teamSr - playerSr) * srPct;
        }
      }
    }
  }

  const playersOut = [...drafts.values()]
    .map((entry) => ({
      ...entry,
      total: entry.batting + entry.bowling + entry.fielding,
    }))
    .sort((a, b) => b.total - a.total);

  let winner = winnerTeamId;
  if (winner === null && match.status === 'completed' && innings.length >= 2) {
    const first = inningsRuns.get(innings[0].id);
    const last = inningsRuns.get(innings[innings.length - 1].id);
    if (last.runs > first.runs) winner = innings[innings.length - 1].batting_team_id;
    else if (first.runs > last.runs) winner = innings[0].batting_team_id;
  }

  let playerOfMatch = null;
  let fighterOfMatch = null;
  if (playersOut.length) {
    const top = playersOut.slice(0, 3);
    if (winner) {
      playerOfMatch = top.find((p) => playerTeams.get(p.playerId) === winner) || playersOut[0];
      fighterOfMatch =
        top.find(
          (p) =>
            p.playerId !== playerOfMatch.playerId &&
            playerTeams.get(p.playerId) &&
            playerTeams.get(p.playerId) !== winner,
        ) || null;
    } else {
      playerOfMatch = playersOut[0];
    }
  }

  return {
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
      };
      entry.matches += 1;
      entry.batting += player.batting;
      entry.bowling += player.bowling;
      entry.fielding += player.fielding;
      entry.total += player.total;
      totals.set(player.playerId, entry);
    }
  }
  const players = [...totals.values()].sort((a, b) => b.total - a.total);
  const bestBatting = [...players].sort((a, b) => b.batting - a.batting)[0] || null;
  const bestBowling = [...players].sort((a, b) => b.bowling - a.bowling)[0] || null;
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
