/**
 * Minimal innings replay for live score strips.
 * Mirrors the app's engine: legal balls, extras, wickets, target.
 */
export function computeInnings(events, oversLimit, target = null) {
  let runs = 0;
  let wickets = 0;
  let legal = 0;

  for (const e of events) {
    const bat = e.extra_type === 'none' || e.extra_type === 'noBall' ? e.runs_bat : 0;
    const total = bat + e.extra_runs;
    if (e.extra_type !== 'penalty') runs += total;
    if (e.extra_type !== 'wide' && e.extra_type !== 'noBall') legal += 1;
    if (e.is_wicket) wickets += 1;
  }

  const complete =
    (target != null && runs >= target) || legal >= oversLimit * 6 || wickets >= 10;

  return {
    runs,
    wickets,
    legalBalls: legal,
    overs: `${Math.floor(legal / 6)}.${legal % 6}`,
    runRate: legal === 0 ? 0 : Number((runs / (legal / 6)).toFixed(2)),
    complete,
  };
}
