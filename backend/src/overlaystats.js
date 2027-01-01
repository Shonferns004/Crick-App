import {
  batRunsOf, bowlerRunsOf, countsAsWicket, isBowlersWicket, isDelivery, isFaced, isFour, isLegalBall, isSix, runsSwapStrike, teamRunsOf,
} from './score.js';

/**
 * Broadcast scorebar data: who is batting, who is bowling, this over, partnership.
 * Replayed from ball_events so it always matches the scorecard.
 */
export function buildOverlayStats(events, playerName, battingOrder = []) {
  const batters = new Map();
  const bowlers = new Map();
  const thisOver = [];
  const order = Array.isArray(battingOrder) ? battingOrder.filter(Boolean) : [];
  const dismissed = new Set();
  // Retired hurt: off the field, but may bat again when nobody else is left.
  const retired = new Set();

  let runs = 0;
  let wickets = 0;
  let legal = 0;
  let sixes = 0;
  let fours = 0;
  let partnershipRuns = 0;
  let partnershipBalls = 0;
  let strikerId = null;
  let nonStrikerId = null;
  let bowlerId = null;
  let lastWasWicket = false;
  let prevOverCompleted = false;
  let rows = [];
  let lastBall = null;
  let lastEvent = null;

  for (const e of events) {
    const isWide = e.extra_type === 'wide';
    const isNoBall = e.extra_type === 'noBall';
    const legalBall = isLegalBall(e);
    const batRuns = batRunsOf(e);
    const total = teamRunsOf(e);

    // First ball of a new over clears the over strip and swaps the display rows.
    if (prevOverCompleted && isDelivery(e)) {
      thisOver.length = 0;
      if (rows.length === 2 && rows[1] === e.batter_id) rows = [rows[1], rows[0]];
      prevOverCompleted = false;
    }

    runs += total;
    // Penalty and bonus runs belong to no ball: who is in stays as it was.
    if (!isDelivery(e) && !e.is_wicket) {
      partnershipRuns += total;
      if (total) thisOver.push(`P${total}`);
      continue;
    }
    lastEvent = e;
    retired.delete(e.batter_id);
    retired.delete(e.non_striker_id);

    const bat = batters.get(e.batter_id) ?? { runs: 0, balls: 0, fours: 0, sixes: 0 };
    bat.runs += batRuns;
    if (isFaced(e)) bat.balls += 1;
    if (isFour(e)) bat.fours += 1;
    if (isSix(e)) bat.sixes += 1;
    batters.set(e.batter_id, bat);

    const bowl = bowlers.get(e.bowler_id) ?? { balls: 0, runs: 0, wickets: 0 };
    if (legalBall) bowl.balls += 1;
    bowl.runs += bowlerRunsOf(e);
    if (isBowlersWicket(e)) bowl.wickets += 1;
    bowlers.set(e.bowler_id, bowl);

    if (legalBall) {
      legal += 1;
      partnershipBalls += 1;
      if (legal > 0 && legal % 6 === 0) prevOverCompleted = true;
    }
    partnershipRuns += total;
    if (isSix(e)) sixes += 1;
    if (isFour(e)) fours += 1;

    // Keep the two display rows stable. A new batter takes the row of the
    // batter who left, so only the striker arrow moves during an over.
    const pair = [e.batter_id, e.non_striker_id].filter(Boolean);
    if (!rows.length) {
      rows = [...pair];
    } else {
      for (const id of pair) {
        if (rows.includes(id)) continue;
        const staleIndex = rows.findIndex((rowId) => !pair.includes(rowId));
        if (staleIndex >= 0) rows[staleIndex] = id;
        else rows.push(id);
      }
      rows = rows.filter((id) => pair.includes(id));
    }

    let display = '•';
    if (isWide) display = Number(e.extra_runs) > 1 ? `${e.extra_runs}wd` : 'wd';
    else if (isNoBall) display = batRuns ? `${batRuns}nb` : 'nb';
    else if (e.extra_type === 'bye') display = `${e.extra_runs}b`;
    else if (e.extra_type === 'legBye') display = `${e.extra_runs}lb`;
    else if (!isDelivery(e)) display = total ? `P${total}` : '';
    else if (batRuns) display = `${batRuns}`;
    if (countsAsWicket(e)) display = 'W';
    if (display) thisOver.push(display);

    // What the overlay celebrates: a wicket beats a boundary off the same ball.
    // Retiring hurt is not a wicket to celebrate.
    const wicketType = e.wicket_type ?? e.wicketType ?? null;
    let kind = 'ball';
    if (countsAsWicket(e)) kind = 'wicket';
    else if (isSix(e)) kind = 'six';
    else if (isFour(e)) kind = 'four';
    lastBall = {
      id: e.id ?? null,
      kind,
      runs: batRuns,
      batterId: e.batter_id ?? null,
      bowlerId: e.bowler_id ?? null,
      dismissedId: e.is_wicket ? e.dismissed_player_id || e.dismissedPlayerId || e.batter_id || null : null,
      wicketType,
      fielderId: e.fielder_id ?? e.fielderId ?? null,
      how: e.details?.how ?? null,
      inningsFours: fours,
      inningsSixes: sixes,
    };

    if (e.is_wicket) {
      const leftId = e.dismissed_player_id || e.batter_id;
      if (countsAsWicket(e)) {
        wickets += 1;
        dismissed.add(leftId);
      } else {
        retired.add(leftId);
      }
      // Somebody who is absent never came in: the two at the crease go on.
      lastWasWicket = leftId === e.batter_id || leftId === e.non_striker_id;
      if (lastWasWicket) {
        partnershipRuns = 0;
        partnershipBalls = 0;
      }
    } else {
      lastWasWicket = false;
    }

    strikerId = e.batter_id;
    nonStrikerId = e.non_striker_id;
    bowlerId = e.bowler_id;
  }

  const playerCard = (id) => {
    if (!id) return null;
    const s = batters.get(id) ?? { runs: 0, balls: 0, fours: 0, sixes: 0 };
    return { name: playerName(id), runs: s.runs, balls: s.balls, fours: s.fours ?? 0, sixes: s.sixes ?? 0 };
  };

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

  // Stable rows for the scorebar: rows only swap when an over ends.
  const overEnd = prevOverCompleted;

  // Mirror the app engine: a wicket brings in the next batter at the dismissed
  // batter's end, then odd runs / over-end swap the strike.
  let finalStrikerId = strikerId;
  let finalNonStrikerId = nonStrikerId;
  if (lastWasWicket && lastEvent) {
    const dismissedId = lastEvent.dismissed_player_id || lastEvent.batter_id;
    const free = (id) => !dismissed.has(id) && id !== finalStrikerId && id !== finalNonStrikerId;
    const fresh = (id) => free(id) && !retired.has(id) && !batters.get(id)?.balls;
    const incoming = order.find(fresh) ?? order.find(free);
    if (dismissedId === lastEvent.batter_id) finalStrikerId = incoming || null;
    else finalNonStrikerId = incoming || null;

    // Keep the scorebar's stable rows pointing at the player who is actually
    // at the crease, not the batter who just walked off.
    if (incoming) {
      const rowIndex = rows.indexOf(dismissedId);
      if (rowIndex >= 0) rows[rowIndex] = incoming;
    }
  }
  // The last batter may bat on alone: nobody to change ends with.
  const both = finalStrikerId && finalNonStrikerId;
  if (both && lastEvent && runsSwapStrike(lastEvent)) {
    [finalStrikerId, finalNonStrikerId] = [finalNonStrikerId, finalStrikerId];
  }
  if (both && overEnd) {
    [finalStrikerId, finalNonStrikerId] = [finalNonStrikerId, finalStrikerId];
  }
  if (!finalStrikerId) [finalStrikerId, finalNonStrikerId] = [finalNonStrikerId, null];

  const nextStrikerId = finalStrikerId;
  if (overEnd && rows.length === 2 && rows[1] === nextStrikerId) rows = [rows[1], rows[0]];
  const rowBatters = rows.map((id) => batterRow(id, id === nextStrikerId)).filter(Boolean);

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
    batters: [batterRow(finalStrikerId, true), batterRow(finalNonStrikerId, false)].filter(Boolean),
    rowBatters,
    bowler: bowlerRow(),
    bowlers: allBowlers,
    thisOver,
    partnership: { runs: partnershipRuns, balls: partnershipBalls },
    sixes,
    // The newest ball of this innings, so the overlay can show FOUR, SIX or OUT
    // once. `number` counts the balls, so an undo is never celebrated again.
    lastBall: lastBall
      ? {
          id: lastBall.id,
          number: events.length,
          kind: lastBall.kind,
          runs: lastBall.runs,
          batter: lastBall.batterId ? playerName(lastBall.batterId) : '',
          bowler: lastBall.bowlerId ? playerName(lastBall.bowlerId) : '',
          dismissed: lastBall.dismissedId ? playerName(lastBall.dismissedId) : '',
          // For the big FOUR / SIX / OUT card: the player it is about.
          player: playerCard(lastBall.kind === 'wicket' ? lastBall.dismissedId : lastBall.batterId),
          how: lastBall.kind === 'wicket' ? howOut(lastBall, playerName) : '',
          inningsFours: lastBall.inningsFours,
          inningsSixes: lastBall.inningsSixes,
        }
      : null,
  };
}

/**
 * One innings as a scorecard for the full-screen graphics (match summary,
 * innings break): the best batters and bowlers first. Null before the first ball.
 */
export function buildInningsCard(events, playerName, innings = {}, top = 5) {
  if (!events.length) return null;
  const batting = new Map();
  const bowling = new Map();
  const sum = { runs: 0, wickets: 0, legal: 0, fours: 0, sixes: 0, extras: 0 };
  const batter = (id) => {
    if (!batting.has(id)) batting.set(id, { name: playerName(id), runs: 0, balls: 0, fours: 0, sixes: 0, out: false });
    return batting.get(id);
  };
  for (const e of events) {
    const legal = isLegalBall(e);
    const bat = batRunsOf(e);
    sum.runs += teamRunsOf(e);
    sum.extras += Number(e.extra_runs || 0);
    if (legal) sum.legal += 1;

    const row = batter(e.batter_id);
    row.runs += bat;
    if (isFaced(e)) row.balls += 1;
    if (isFour(e)) { row.fours += 1; sum.fours += 1; }
    if (isSix(e)) { row.sixes += 1; sum.sixes += 1; }

    if (!bowling.has(e.bowler_id)) bowling.set(e.bowler_id, { name: playerName(e.bowler_id), balls: 0, runs: 0, wickets: 0 });
    const bowl = bowling.get(e.bowler_id);
    if (legal) bowl.balls += 1;
    bowl.runs += bowlerRunsOf(e);
    if (isBowlersWicket(e)) bowl.wickets += 1;
    if (countsAsWicket(e)) {
      sum.wickets += 1;
      batter(e.dismissed_player_id || e.batter_id).out = true;
    }
  }
  const overs = (balls) => `${Math.floor(balls / 6)}.${balls % 6}`;
  return {
    number: Number(innings.number ?? 1),
    battingTeamId: innings.batting_team_id ?? innings.battingTeamId ?? null,
    runs: sum.runs,
    wickets: sum.wickets,
    overs: overs(sum.legal),
    runRate: sum.legal ? Number((sum.runs / (sum.legal / 6)).toFixed(2)) : 0,
    fours: sum.fours,
    sixes: sum.sixes,
    extras: sum.extras,
    batting: [...batting.values()].sort((a, b) => b.runs - a.runs || a.balls - b.balls).slice(0, top),
    bowling: [...bowling.values()]
      .sort((a, b) => b.wickets - a.wickets || a.runs - b.runs || b.balls - a.balls)
      .slice(0, top)
      .map(({ balls, ...row }) => ({ ...row, overs: overs(balls) })),
  };
}

/**
 * Names one exact state of the score. The live stream repeats the newest one
 * every few seconds, so an overlay that missed a ball notices it and asks.
 */
export function scoreRevision(view) {
  const s = view.score ?? {};
  const ball = view.lastBall ?? {};
  return [view.inningsNumber, s.runs, s.wickets, s.legalBalls, ball.number ?? 0, ball.id ?? '', ball.kind ?? '', view.status, view.target ?? '']
    .join('|');
}

/** How a batter got out, the way a scorecard writes it: "c Rahul b Chirag". */
function howOut(ball, playerName) {
  const bowler = ball.bowlerId ? playerName(ball.bowlerId) : '';
  const fielder = ball.fielderId ? playerName(ball.fielderId) : '';
  switch (ball.wicketType) {
    case 'bowled':
      return bowler ? `b ${bowler}` : 'bowled';
    case 'caught':
      if (fielder && fielder === bowler) return `c & b ${bowler}`;
      return [fielder && `c ${fielder}`, bowler && `b ${bowler}`].filter(Boolean).join(' ') || 'caught';
    case 'lbw':
      return bowler ? `lbw b ${bowler}` : 'lbw';
    case 'stumped':
      return [fielder && `st ${fielder}`, bowler && `b ${bowler}`].filter(Boolean).join(' ') || 'stumped';
    case 'runOut':
      if (ball.how === 'mankad') return bowler ? `run out (${bowler})` : 'run out';
      return fielder ? `run out (${fielder})` : 'run out';
    case 'hitWicket':
      return bowler ? `hit wicket b ${bowler}` : 'hit wicket';
    case 'obstructing':
      return 'obstructing the field';
    case 'timedOut':
      return 'timed out';
    case 'retiredOut':
      return 'retired out';
    case 'absent':
      return 'absent';
    case 'hitBallTwice':
      return 'hit the ball twice';
    default:
      return bowler ? `b ${bowler}` : '';
  }
}
