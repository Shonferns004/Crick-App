/**
 * Scoring rules shared by every server path: the app's saves, the admin panel,
 * the v1 commands, the overlays and the points table. The app has the same
 * rules in sports/lib/domain/scoring_engine.dart; change both together.
 *
 * A ball can carry `details` (all optional):
 *   shot   where it was hit, for the wagon wheel
 *   ran    a four or six that the batters ran: no boundary
 *   legal  this wide or no-ball counts as one of the six balls
 *   pen    runs given for the wide or no-ball itself, 1 when missing
 *   via    'bye' or 'legBye': the other runs of a no-ball were not off the bat
 *   side   'over', 'between' or 'round' the wicket
 *   how    'mankad', 'behind', 'bonus' ...: only for the words on the scorecard
 */

/** Dismissals a scorecard does not give to the bowler. */
const NOT_THE_BOWLERS = new Set([
  'runOut', 'retiredHurt', 'retired', 'retiredOut', 'obstructing', 'timedOut', 'absent', 'hitBallTwice',
]);

/** The batter leaves the field but is not out, and may bat again. */
const NOT_OUT = new Set(['retiredHurt', 'retired']);

const typeOf = (e) => e.wicket_type ?? e.wicketType ?? null;
const extraOf = (e) => e.extra_type ?? 'none';
const more = (e) => e?.details ?? {};

/**
 * False for what is written down between two balls: penalty or bonus runs, and
 * a batter who leaves without a ball being bowled.
 */
export const isDelivery = (e) => extraOf(e) !== 'penalty';

/** One of the six balls of the over. */
export const isLegalBall = (e) =>
  isDelivery(e) && (!['wide', 'noBall'].includes(extraOf(e)) || more(e).legal === true);

/** A ball the striker faced. */
export const isFaced = (e) => isDelivery(e) && extraOf(e) !== 'wide';

/** Runs off the bat. */
export const batRunsOf = (e) => (['none', 'noBall'].includes(extraOf(e)) ? Number(e.runs_bat || 0) : 0);

/** Everything the team gets for this ball. */
export const teamRunsOf = (e) => batRunsOf(e) + Number(e.extra_runs || 0);

export const isFour = (e) => batRunsOf(e) === 4 && more(e).ran !== true;
export const isSix = (e) => batRunsOf(e) === 6 && more(e).ran !== true;

/** Runs of a wide or no-ball that nobody ran. */
const givenRuns = (e) =>
  ['wide', 'noBall'].includes(extraOf(e)) ? Math.min(Number(more(e).pen ?? 1), Number(e.extra_runs || 0)) : 0;

/** Byes and leg byes, also the ones taken off a no-ball. */
export const byesOf = (e) => {
  const extra = Number(e.extra_runs || 0);
  if (['bye', 'legBye'].includes(extraOf(e))) return extra;
  return extraOf(e) === 'noBall' && more(e).via ? extra - givenRuns(e) : 0;
};

/** Runs that count against the bowler. */
export const bowlerRunsOf = (e) => (isDelivery(e) ? teamRunsOf(e) - byesOf(e) : 0);

/** A batter who retires hurt leaves the field but is not out. */
export const isRetiredHurt = (e) => Boolean(e?.is_wicket) && NOT_OUT.has(typeOf(e));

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
  if (!isDelivery(e)) return false;
  return Math.max(0, teamRunsOf(e) - givenRuns(e)) % 2 === 1;
}

/** The match rules the scorer set; both spellings of the row are understood. */
export const rulesOf = (match) => match?.details?.rules ?? {};

/** Overs of one innings: a target that was revised may have shortened the chase. */
export const oversOfInnings = (match, number) =>
  Number((Number(number) === 1 ? match?.details?.firstOvers : null) ?? match?.overs ?? 20) || 20;

/**
 * Wickets that end an innings: ten, or fewer for a side with fewer players.
 * With [lastBatter] the last one bats on alone, so everybody has to be out.
 */
export const wicketsForAllOut = (squadSize = 0, lastBatter = false) => {
  const size = Number(squadSize);
  const alone = lastBatter === true;
  if (size < 2) return alone ? 11 : 10;
  return alone ? size : Math.min(10, size - 1);
};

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
export function computeInnings(events, oversLimit, target = null, squadSize = 0, { lastBatter = false } = {}) {
  let runs = 0;
  let wickets = 0;
  let legal = 0;

  for (const e of events) {
    runs += teamRunsOf(e);
    if (isLegalBall(e)) legal += 1;
    if (countsAsWicket(e)) wickets += 1;
  }

  // Someone who has just retired hurt cannot be their own replacement, so with
  // nobody else left to bat the innings is over.
  const missing = isRetiredHurt(events[events.length - 1]) ? 1 : 0;
  const allOut = wickets + missing >= wicketsForAllOut(squadSize, lastBatter);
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

/** The ways out in the words of a scorecard. */
const OUT_WORDS = {
  bowled: 'bowled',
  caught: 'caught',
  lbw: 'lbw',
  stumped: 'stumped',
  runOut: 'run out',
  hitWicket: 'hit wicket',
  retiredHurt: 'retired hurt',
  retired: 'retired',
  retiredOut: 'retired out',
  obstructing: 'obstructing the field',
  timedOut: 'timed out',
  absent: 'absent',
  hitBallTwice: 'hit the ball twice',
};

/** "run out", "obstructing the field": the way out in plain words. */
export const outWords = (e) => {
  const type = typeOf(e);
  if (type === 'runOut' && more(e).how === 'mankad') return 'run out (mankaded)';
  return OUT_WORDS[type] ?? 'out';
};
