import { newId, now, pool } from './db.js';
import { buildOverlayStats } from './overlaystats.js';
import { chaseResult, computeInnings, oversOfInnings, rulesOf } from './score.js';
import { CONSOLE_DEVICE } from './v1/matchAccess.js';

/**
 * Balls scored from the admin panel.
 *
 * The app saves its whole ball list after every ball, so a ball it does not
 * know about would be deleted again. The panel therefore takes the match over
 * first, the same way a second phone does: the old phone's saves are refused
 * and it loads the saved score before it scores again.
 */

/** Without a ball for this long, a phone may continue the match. */
const CONSOLE_MS = 5 * 60_000;

const fail = (message, status = 409, code = undefined) => Object.assign(new Error(message), { status, code });

const finished = (match) => ['completed', 'abandoned'].includes(match.status);

/** Runs [work] with the match locked and held by the panel; all or nothing. */
async function onConsole(matchId, takeOver, work) {
  const client = await pool.connect();
  const run = async (text, params) => (await client.query(text, params)).rows;
  try {
    await client.query('BEGIN');
    // Lease first, then the match: the app's save locks them in this order too.
    const [lease] = await run('SELECT * FROM scorer_leases WHERE match_id = $1 FOR UPDATE', [matchId]);
    const [match] = await run('SELECT * FROM matches WHERE id = $1 FOR UPDATE', [matchId]);
    if (!match) throw fail('match not found', 404);

    const onPhone =
      lease && lease.device_id !== CONSOLE_DEVICE && Number(lease.lease_expires_at) > now();
    if (onPhone && !takeOver) {
      const [scorer] = await run('SELECT name FROM users WHERE id = $1', [lease.scorer_user_id]);
      throw fail(`${scorer?.name || 'Another scorer'} is scoring this match on a phone.`, 409, 'SCORING_ON_PHONE');
    }

    const innings = await run('SELECT * FROM innings WHERE match_id = $1 ORDER BY number', [matchId]);
    if (!innings.length) throw fail('match has no innings');
    const change = await work({ match, innings, run });

    const timestamp = now();
    const status = change.status ?? match.status;
    await run(
      'UPDATE matches SET status = $2, result_text = $3, completed_at = $4, updated_at = $5 WHERE id = $1',
      [
        matchId,
        status,
        change.resultText ?? match.result_text ?? '',
        status === 'live' ? null : status === match.status ? match.completed_at : timestamp,
        timestamp,
      ],
    );
    const until = finished({ status }) ? 0 : timestamp + CONSOLE_MS;
    const scorerId = lease?.scorer_user_id ?? match.created_by;
    if (scorerId) {
      await run(
        `INSERT INTO scorer_leases (match_id, scorer_user_id, epoch, lease_expires_at, created_at, updated_at, device_id)
         VALUES ($1, $2, 1, $3, $4, $4, $5)
         ON CONFLICT (match_id) DO UPDATE SET
           epoch = scorer_leases.epoch + CASE WHEN scorer_leases.device_id = $5 THEN 0 ELSE 1 END,
           lease_expires_at = EXCLUDED.lease_expires_at, updated_at = EXCLUDED.updated_at,
           device_id = EXCLUDED.device_id`,
        [matchId, scorerId, until, timestamp, CONSOLE_DEVICE],
      );
    }
    await client.query('COMMIT');
    return { ...change, status, before: match.status, fixtureId: match.fixture_id ?? null };
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    throw error;
  } finally {
    client.release();
  }
}

const eventsOf = (run, inningsId) =>
  run('SELECT * FROM ball_events WHERE innings_id = $1 AND voided_at IS NULL ORDER BY seq', [inningsId]);

/** The side's players in batting order; the whole team when no squad was picked. */
async function squadOf(run, matchId, teamId) {
  const squad = await run(
    'SELECT player_id AS id FROM match_players WHERE match_id = $1 AND team_id = $2 ORDER BY batting_order',
    [matchId, teamId],
  );
  const list = squad.length ? squad : await run('SELECT id FROM players WHERE team_id = $1 ORDER BY name', [teamId]);
  return list.map((row) => row.id);
}

const startChase = (run, match, first, runs) =>
  run(
    `INSERT INTO innings (id, match_id, number, batting_team_id, bowling_team_id, target)
     VALUES ($1, $2, 2, $3, $4, $5)`,
    [`${match.id}_i2`, match.id, first.bowling_team_id, first.batting_team_id, runs + 1],
  );

/** Who faces the next ball. Anyone named in the request comes first. */
export function nextPair(events, squad, body = {}) {
  const pair = events.length ? buildOverlayStats(events, () => '', squad).batters : [];
  const current = events.length
    ? [pair.find((b) => b.onStrike)?.id ?? null, pair.find((b) => !b.onStrike)?.id ?? null]
    : [squad[0] ?? null, squad[1] ?? null];
  const other = (id) => current.find((c) => c && c !== id) ?? null;
  const asked = body.nonStrikerId ? String(body.nonStrikerId) : null;
  const strikerId = body.batterId ? String(body.batterId) : asked ? other(asked) : current[0];
  const nonStrikerId = asked ?? (strikerId === current[0] ? current[1] : other(strikerId));
  return { strikerId, nonStrikerId };
}

export const scoreBall = (matchId, body = {}) =>
  onConsole(matchId, body.takeOver === true, async ({ match, innings, run }) => {
    if (finished(match)) {
      throw fail(
        match.status === 'completed'
          ? 'This match has finished. Undo the last ball to change the score.'
          : 'This match has finished.',
        409,
        'MATCH_FINISHED',
      );
    }
    const current = innings.at(-1);
    const events = await eventsOf(run, current.id);
    const squad = await squadOf(run, match.id, current.batting_team_id);
    const overs = oversOfInnings(match, current.number);
    if (computeInnings(events, overs, current.target, squad.length, rulesOf(match)).complete) {
      throw fail(
        current.number === 1
          ? 'The first innings is over. End it to start the chase.'
          : 'This innings is over. Undo the last ball to change the score.',
        409,
        'INNINGS_OVER',
      );
    }

    const { strikerId, nonStrikerId } = nextPair(events, squad, body);
    const bowlerId = body.bowlerId
      ? String(body.bowlerId)
      : events.at(-1)?.bowler_id ?? (await squadOf(run, match.id, current.bowling_team_id))[0];
    if (!strikerId) throw fail('no striker available');
    if (!bowlerId) throw fail('no bowler available');

    const extraType = String(body.extraType || 'none');
    const isWicket = Boolean(body.isWicket);
    const wicketType = isWicket ? String(body.wicketType || 'bowled') : null;
    const runsBat = Math.max(0, Number(body.runsBat ?? body.runs ?? 0));
    const oneExtra = ['wide', 'noBall', 'bye', 'legBye'].includes(extraType) ? 1 : 0;
    const extraRuns = Math.max(0, Number(body.extraRuns ?? oneExtra));
    // Undone balls keep their number, so they count here too.
    const [{ last }] = await run(
      'SELECT COALESCE(MAX(seq), 0) AS last FROM ball_events WHERE innings_id = $1',
      [current.id],
    );
    const [ball] = await run(
      `INSERT INTO ball_events
         (id, innings_id, seq, batter_id, non_striker_id, bowler_id, runs_bat, extra_runs, extra_type,
          is_wicket, wicket_type, dismissed_player_id, fielder_id, created_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,NULL,$13) RETURNING *`,
      [
        newId('e_'), current.id, Number(last) + 1, strikerId, nonStrikerId, bowlerId,
        runsBat, extraRuns, extraType, isWicket ? 1 : 0, wicketType,
        isWicket ? strikerId : null, now(),
      ],
    );

    const score = computeInnings([...events, ball], overs, current.target, squad.length, rulesOf(match));
    if (!score.complete) return { ball, status: 'live' };
    if (current.number === 1) {
      await startChase(run, match, current, score.runs);
      return { ball, status: 'live' };
    }
    const teams = await run('SELECT id, short_name FROM teams WHERE id = ANY($1::text[])', [
      [current.batting_team_id, current.bowling_team_id],
    ]);
    const shortName = (id) => teams.find((team) => team.id === id)?.short_name;
    return {
      ball,
      status: 'completed',
      resultText: chaseResult({
        runs: score.runs,
        target: current.target,
        chasing: shortName(current.batting_team_id),
        defending: shortName(current.bowling_team_id),
      }),
    };
  });

export const undoBall = (matchId, body = {}) =>
  onConsole(matchId, body.takeOver === true, async ({ innings, run }) => {
    let current = innings.at(-1);
    let last = (await eventsOf(run, current.id)).at(-1);
    if (!last && current.number === 2) {
      // The chase was opened by the ball that is being undone.
      await run('DELETE FROM innings WHERE id = $1', [current.id]);
      current = innings.at(-2);
      last = current && (await eventsOf(run, current.id)).at(-1);
    }
    if (!last) throw fail('nothing to undo');
    await run('DELETE FROM ball_events WHERE id = $1', [last.id]);
    return { status: 'live', resultText: '' };
  });

export const endInnings = (matchId, body = {}) =>
  onConsole(matchId, body.takeOver === true, async ({ match, innings, run }) => {
    if (finished(match)) throw fail('This match has finished.', 409, 'MATCH_FINISHED');
    const current = innings.at(-1);
    if (current.number !== 1) throw fail('the second innings has already started');
    const score = computeInnings(await eventsOf(run, current.id), match.overs, current.target);
    if (score.legalBalls === 0) throw fail('the first innings has not started yet');
    await startChase(run, match, current, score.runs);
    return { status: 'live' };
  });
