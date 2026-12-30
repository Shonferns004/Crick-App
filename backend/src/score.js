/**
 * Scoring rules shared by every server path: the app's saves, the admin panel,
 * the v1 commands, the overlays and the points table. The app has the same
 * rules in sports/lib/domain/scoring_engine.dart; change both together.
 */

/** Dismissals a scorecard gives to the bowler. */
const NOT_THE_BOWLERS = new Set(['runOut', 'retiredHurt', 'obstructing', 'timedOut']);

const typeOf = (e) => e.wicket_type ?? e.wicketType ?? null;

/** A batter who retires hurt leaves the field but is not out. */
export const isRetiredHurt = (e) => Boolean(e?.is_wicket) && typeOf(e) === 'retiredHurt';

/** True when this ball adds one to the wickets of the innings. */
export const countsAsWicket = (e) => Boolean(e?.is_wicket) && !isRetiredHurt(e);

/** True when the bowler gets the wicket. */
export const isBowlersWicket = (e) => Boolean(e?.is_wicket) && !NOT_THE_BOWLERS.has(typeOf(e));

/**
 * True when the batters change ends because of the runs of this ball (the end
 * of an over is separate). One run of every wide and no-ball is the penalty:
 * nobody runs it, so a plain wide leaves the same batter on strike.
 */
export function runsSwapStrike(e) {
  if (e.extra_type === 'penalty') return false;
  const extra = Number(e.extra_runs || 0);
  if (e.extra_type === 'wide') return Math.max(0, extra - 1) % 2 === 1;
  if (e.extra_type === 'noBall') return (Number(e.runs_bat || 0) + Math.max(0, extra - 1)) % 2 === 1;
  const bat = e.extra_type === 'none' ? Number(e.runs_bat || 0) : 0;
  return (bat + extra) % 2 === 1;
}

/** Wickets that end an innings: ten, or fewer for a side with fewer players. */
export const wicketsForAllOut = (squadSize = 0) =>
  Number(squadSize) >= 2 ? Math.min(10, Number(squadSize) - 1) : 10;

/** The result once the second innings is over. */
export function chaseResult({ runs, target, chasing, defending }) {
  const goal = Number(target ?? 1);
  if (runs >= goal) return `${chasing || 'Chasing side'} won`;
  const margin = goal - 1 - runs;
  if (margin === 0) return 'Match tied';
  return `${defending || 'Batting side'} won by ${margin} run${margin === 1 ? '' : 's'}`;
}

/**
 * Minimal innings replay for live score strips.
 * Mirrors the app's engine: legal balls, extras, wickets, target.
 * [squadSize] is the number of players in the batting side, 0 when unknown.
 */
export function computeInnings(events, oversLimit, target = null, squadSize = 0) {
  let runs = 0;
  let wickets = 0;
  let legal = 0;

  for (const e of events) {
    const bat = e.extra_type === 'none' || e.extra_type === 'noBall' ? e.runs_bat : 0;
    const total = bat + e.extra_runs;
    if (e.extra_type !== 'penalty') runs += total;
    if (e.extra_type !== 'wide' && e.extra_type !== 'noBall') legal += 1;
    if (countsAsWicket(e)) wickets += 1;
  }

  // Someone who has just retired hurt cannot be their own replacement, so with
  // nobody else left to bat the innings is over.
  const missing = isRetiredHurt(events[events.length - 1]) ? 1 : 0;
  const allOut = wickets + missing >= wicketsForAllOut(squadSize);
  const complete = (target != null && runs >= target) || legal >= oversLimit * 6 || allOut;

  return {
    runs,
    wickets,
    legalBalls: legal,
    overs: `${Math.floor(legal / 6)}.${legal % 6}`,
    runRate: legal === 0 ? 0 : Number((runs / (legal / 6)).toFixed(2)),
    complete,
  };
}
