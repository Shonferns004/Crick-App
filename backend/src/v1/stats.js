/** Revision-aware player statistics computed from active (non-voided) deliveries. */

const emptyBatting = () => ({ runs: 0, balls: 0, fours: 0, sixes: 0 });
const emptyBowling = () => ({ balls: 0, runs: 0, wickets: 0 });
const emptyFielding = () => ({ catches: 0, stumpings: 0, runOuts: 0 });

const BOWLER_WICKETS = new Set(['bowled', 'caught', 'lbw', 'stumped', 'hitWicket', 'hit_wicket', 'caughtAndBowled']);

/**
 * @param {Array} events active ball_events rows (snake_case, voided rows already removed)
 * @returns {{ players: Array, totals: object }}
 */
export function computePlayerStats(events = []) {
  const map = new Map();
  const ensure = (id) => {
    if (!map.has(id)) {
      map.set(id, {
        playerId: id,
        batting: emptyBatting(),
        bowling: emptyBowling(),
        fielding: emptyFielding(),
      });
    }
    return map.get(id);
  };
  const totals = { runs: 0, wickets: 0, legalBalls: 0, fours: 0, sixes: 0, extras: 0 };

  const ordered = [...events].filter((e) => !e.voided_at).sort((a, b) => Number(a.seq) - Number(b.seq));
  for (const e of ordered) {
    const extra = e.extra_type || 'none';
    const isWide = extra === 'wide';
    const isNoBall = extra === 'noBall';
    const batRuns = extra === 'none' || isNoBall ? Number(e.runs_bat || 0) : 0;
    const total = batRuns + Number(e.extra_runs || 0);
    totals.runs += extra === 'penalty' ? 0 : total;
    totals.extras += extra === 'penalty' ? 0 : Number(e.extra_runs || 0);
    if (!isWide && !isNoBall) totals.legalBalls += 1;

    const bat = ensure(e.batter_id);
    bat.batting.runs += batRuns;
    if (!isWide) bat.batting.balls += 1;
    if (batRuns === 4) bat.batting.fours += 1;
    if (batRuns === 6) bat.batting.sixes += 1;
    totals.fours += batRuns === 4 ? 1 : 0;
    totals.sixes += batRuns === 6 ? 1 : 0;

    if (e.bowler_id) {
      const bowl = ensure(e.bowler_id);
      if (!isWide && !isNoBall) bowl.bowling.balls += 1;
      if (!['bye', 'legBye', 'penalty'].includes(extra)) bowl.bowling.runs += total;
      if (Number(e.is_wicket) === 1 && BOWLER_WICKETS.has(String(e.wicket_type || ''))) {
        bowl.bowling.wickets += 1;
        totals.wickets += 1;
      }
    }

    if (Number(e.is_wicket) === 1) {
      const wicketType = String(e.wicket_type || '');
      if (!BOWLER_WICKETS.has(wicketType) && wicketType !== 'runOut') {
        // retired/obstructing/timedOut do not count as a bowled wicket in totals
      }
      if (e.fielder_id) {
        const field = ensure(e.fielder_id);
        if (wicketType === 'caught' || wicketType === 'caughtAndBowled') field.fielding.catches += 1;
        else if (wicketType === 'stumped') field.fielding.stumpings += 1;
        else if (wicketType === 'runOut') field.fielding.runOuts += 1;
      }
    }
  }

  const players = [...map.values()].map((row) => ({
    ...row,
    batting: {
      ...row.batting,
      strikeRate: row.batting.balls ? Number(((row.batting.runs / row.batting.balls) * 100).toFixed(2)) : 0,
    },
    bowling: {
      ...row.bowling,
      overs: `${Math.floor(row.bowling.balls / 6)}.${row.bowling.balls % 6}`,
      economy: row.bowling.balls ? Number((row.bowling.runs / (row.bowling.balls / 6)).toFixed(2)) : 0,
    },
  }));
  players.sort((a, b) => b.batting.runs - a.batting.runs || b.bowling.wickets - a.bowling.wickets);
  return { players, totals };
}

/** Aggregate career totals for one player from events across matches. */
export function computeCareerStats(playerId, events = []) {
  const perMatch = new Map();
  for (const e of events) {
    if (e.voided_at) continue;
    const matchId = e.match_id || 'unknown';
    if (!perMatch.has(matchId)) perMatch.set(matchId, []);
    perMatch.get(matchId).push(e);
  }
  const career = {
    playerId,
    matches: 0,
    batting: { runs: 0, balls: 0, fours: 0, sixes: 0, innings: 0 },
    bowling: { balls: 0, runs: 0, wickets: 0, innings: 0 },
    fielding: { catches: 0, stumpings: 0, runOuts: 0 },
  };
  for (const matchEvents of perMatch.values()) {
    const { players } = computePlayerStats(matchEvents);
    const row = players.find((p) => p.playerId === playerId);
    if (!row) continue;
    career.matches += 1;
    if (row.batting.balls > 0 || row.batting.runs > 0) {
      career.batting.innings += 1;
      career.batting.runs += row.batting.runs;
      career.batting.balls += row.batting.balls;
      career.batting.fours += row.batting.fours;
      career.batting.sixes += row.batting.sixes;
    }
    if (row.bowling.balls > 0 || row.bowling.runs > 0) {
      career.bowling.innings += 1;
      career.bowling.balls += row.bowling.balls;
      career.bowling.runs += row.bowling.runs;
      career.bowling.wickets += row.bowling.wickets;
    }
    career.fielding.catches += row.fielding.catches;
    career.fielding.stumpings += row.fielding.stumpings;
    career.fielding.runOuts += row.fielding.runOuts;
  }
  career.batting.strikeRate = career.batting.balls
    ? Number(((career.batting.runs / career.batting.balls) * 100).toFixed(2))
    : 0;
  career.bowling.overs = `${Math.floor(career.bowling.balls / 6)}.${career.bowling.balls % 6}`;
  career.bowling.economy = career.bowling.balls
    ? Number((career.bowling.runs / (career.bowling.balls / 6)).toFixed(2))
    : 0;
  return career;
}
