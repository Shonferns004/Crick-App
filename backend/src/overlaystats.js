/**
 * Broadcast scorebar data: who is batting, who is bowling, this over, partnership.
 * Replayed from ball_events so it always matches the scorecard.
 */
export function buildOverlayStats(events, playerName) {
  const batters = new Map();
  const bowlers = new Map();
  const thisOver = [];

  let runs = 0;
  let wickets = 0;
  let legal = 0;
  let sixes = 0;
  let partnershipRuns = 0;
  let partnershipBalls = 0;
  let strikerId = null;
  let nonStrikerId = null;
  let bowlerId = null;

  for (const e of events) {
    const isWide = e.extra_type === 'wide';
    const isNoBall = e.extra_type === 'noBall';
    const batRuns = e.extra_type === 'none' || isNoBall ? Number(e.runs_bat) : 0;
    const total = batRuns + Number(e.extra_runs || 0);

    // First ball of a new over clears the over strip.
    if (legal > 0 && legal % 6 === 0) thisOver.length = 0;

    if (e.extra_type !== 'penalty') runs += total;

    const bat = batters.get(e.batter_id) ?? { runs: 0, balls: 0, fours: 0, sixes: 0 };
    bat.runs += batRuns;
    if (!isWide) bat.balls += 1;
    if (batRuns === 4) bat.fours += 1;
    if (batRuns === 6) bat.sixes += 1;
    batters.set(e.batter_id, bat);

    const bowl = bowlers.get(e.bowler_id) ?? { balls: 0, runs: 0, wickets: 0 };
    if (!isWide && !isNoBall) bowl.balls += 1;
    if (!['bye', 'legBye', 'penalty'].includes(e.extra_type)) bowl.runs += total;
    if (e.is_wicket) bowl.wickets += 1;
    bowlers.set(e.bowler_id, bowl);

    if (!isWide && !isNoBall) {
      legal += 1;
      partnershipBalls += 1;
    }
    partnershipRuns += total;
    if (batRuns === 6) sixes += 1;

    let display = '•';
    if (isWide) display = Number(e.extra_runs) > 1 ? `${e.extra_runs}wd` : 'wd';
    else if (isNoBall) display = batRuns ? `${batRuns}nb` : 'nb';
    else if (e.extra_type === 'bye') display = `${e.extra_runs}b`;
    else if (e.extra_type === 'legBye') display = `${e.extra_runs}lb`;
    else if (batRuns) display = `${batRuns}`;
    if (e.is_wicket) display = 'W';
    thisOver.push(display);

    if (e.is_wicket) {
      wickets += 1;
      partnershipRuns = 0;
      partnershipBalls = 0;
    }

    strikerId = e.batter_id;
    nonStrikerId = e.non_striker_id;
    bowlerId = e.bowler_id;
  }

  const batterRow = (id, onStrike) => {
    if (!id) return null;
    const s = batters.get(id) ?? { runs: 0, balls: 0, fours: 0, sixes: 0 };
    return {
      id,
      name: playerName(id),
      runs: s.runs,
      balls: s.balls,
      fours: s.fours ?? 0,
      sixes: s.sixes ?? 0,
      strikeRate: s.balls ? Number(((s.runs / s.balls) * 100).toFixed(1)) : 0,
      onStrike,
    };
  };

  const bowlerRow = () => {
    if (!bowlerId) return null;
    const b = bowlers.get(bowlerId) ?? { balls: 0, runs: 0, wickets: 0 };
    return {
      id: bowlerId,
      name: playerName(bowlerId),
      overs: `${Math.floor(b.balls / 6)}.${b.balls % 6}`,
      runs: b.runs,
      wickets: b.wickets,
      economy: b.balls === 0 ? 0 : Number((b.runs / (b.balls / 6)).toFixed(2)),
    };
  };

  const allBowlers = [...bowlers.entries()]
    .map(([id, b]) => ({
      id,
      name: playerName(id),
      overs: `${Math.floor(b.balls / 6)}.${b.balls % 6}`,
      runs: b.runs,
      wickets: b.wickets,
    }))
    .sort((a, b) => b.wickets - a.wickets || a.runs - b.runs)
    .slice(0, 6);

  return {
    score: {
      runs,
      wickets,
      legalBalls: legal,
      overs: `${Math.floor(legal / 6)}.${legal % 6}`,
      runRate: legal === 0 ? 0 : Number((runs / (legal / 6)).toFixed(2)),
    },
    batters: [batterRow(strikerId, true), batterRow(nonStrikerId, false)].filter(Boolean),
    bowler: bowlerRow(),
    bowlers: allBowlers,
    thisOver,
    partnership: { runs: partnershipRuns, balls: partnershipBalls },
    sixes,
  };
}
