import { computeInnings, oversOfInnings, rulesOf, wicketsForAllOut } from '../score.js';

/** Pure fixture generation, scheduling conflict checks and standings maths. */

export class FixtureError extends Error {
  constructor(message, code = 'FIXTURE_ERROR') {
    super(message);
    this.name = 'FixtureError';
    this.code = code;
  }
}

const MINUTE = 60 * 1000;
const DAY = 24 * 60 * MINUTE;

/**
 * Hands out start times one after the other. With matchesPerDay the next match
 * after a full day starts at the first match's time on the following day.
 */
function timeSlots({ startAt = null, intervalMinutes = 60, matchesPerDay = 0 }) {
  if (startAt == null) return () => null;
  const interval = Math.max(5, Number(intervalMinutes) || 60) * MINUTE;
  const perDay = Math.max(0, Number(matchesPerDay) || 0);
  let count = 0;
  return () => {
    const day = perDay ? Math.floor(count / perDay) : 0;
    const position = perDay ? count % perDay : count;
    count += 1;
    return Number(startAt) + day * DAY + position * interval;
  };
}

export function generateRoundRobin(
  teamIds,
  {
    double = false,
    startAt = null,
    intervalMinutes = 60,
    matchesPerDay = 0,
    venue = '',
    roundPrefix = 'Round',
  } = {},
) {
  const ids = (teamIds || []).filter(Boolean);
  if (ids.length < 2) throw new FixtureError('At least 2 teams are required to generate fixtures', 'TEAMS_REQUIRED');
  const unique = [...new Set(ids)];
  if (unique.length !== ids.length) throw new FixtureError('Duplicate team in fixture generation', 'DUPLICATE_TEAM');
  const teams = ids.length % 2 === 1 ? [...ids, null] : [...ids];
  const n = teams.length;
  const roundsCount = n - 1;
  const half = n / 2;
  const nextTime = timeSlots({ startAt, intervalMinutes, matchesPerDay });

  // Circle method: keep position 0 fixed, rotate the rest.
  const rounds = [];
  let arr = [...teams];
  for (let r = 0; r < roundsCount; r += 1) {
    rounds.push([...arr]);
    arr = [arr[0], arr[n - 1], ...arr.slice(1, n - 1)];
  }

  const fixtures = [];
  let counter = 0;
  const emit = (roundTeams, roundNumber, leg) => {
    for (let i = 0; i < half; i += 1) {
      const a = roundTeams[i];
      const b = roundTeams[n - 1 - i];
      if (a == null && b == null) continue;
      let teamAId = leg === 2 ? b : a;
      let teamBId = leg === 2 ? a : b;
      // For a bye, keep the real team on side A and null on side B.
      if (teamAId == null) {
        teamAId = teamBId;
        teamBId = null;
      }
      const bye = teamBId == null;
      fixtures.push({
        round: `${roundPrefix} ${roundNumber}`,
        slot: counter,
        teamAId,
        teamBId,
        bye,
        placeholder: bye ? 'BYE' : '',
        scheduledAt: bye ? null : nextTime(),
        venue: bye ? '' : venue || '',
      });
      counter += 1;
    }
  };

  rounds.forEach((r, index) => emit(r, index + 1, 1));
  if (double) rounds.forEach((r, index) => emit(r, roundsCount + index + 1, 2));
  return fixtures;
}

export function knockoutRoundName(teamsRemaining) {
  if (teamsRemaining <= 2) return 'Final';
  if (teamsRemaining === 4) return 'Semi-final';
  if (teamsRemaining === 8) return 'Quarter-final';
  if (teamsRemaining === 16) return 'Round of 16';
  return `Round of ${teamsRemaining}`;
}

export function generateKnockout(
  teamIds,
  { startAt = null, intervalMinutes = 60, matchesPerDay = 0, venue = '' } = {},
) {
  const ids = (teamIds || []).filter(Boolean);
  if (ids.length < 2) throw new FixtureError('At least 2 teams are required to generate fixtures', 'TEAMS_REQUIRED');
  const unique = [...new Set(ids)];
  if (unique.length !== ids.length) throw new FixtureError('Duplicate team in fixture generation', 'DUPLICATE_TEAM');
  const size = 2 ** Math.ceil(Math.log2(ids.length));
  const nextTime = timeSlots({ startAt, intervalMinutes, matchesPerDay });
  const fixtures = [];
  let counter = 0;

  // Neighbouring matches meet in the next round, and the best two seeds can
  // only meet in the final. Missing seeds become byes for the higher seed.
  let order = [0];
  while (order.length < size / 2) {
    const total = order.length * 2;
    order = order.flatMap((seed) => [seed, total - 1 - seed]);
  }
  for (const seed of order) {
    const teamBId = ids[size - 1 - seed] ?? null;
    const bye = teamBId == null;
    fixtures.push({
      round: knockoutRoundName(size),
      slot: counter,
      teamAId: ids[seed],
      teamBId,
      bye,
      placeholder: bye ? 'BYE' : '',
      scheduledAt: bye ? null : nextTime(),
      venue: bye ? '' : venue || '',
    });
    counter += 1;
  }

  // Later rounds wait for the winners of the round before.
  for (let teams = size / 2; teams >= 2; teams /= 2) {
    const before = knockoutRoundName(teams * 2);
    for (let i = 0; i < teams / 2; i += 1) {
      fixtures.push({
        round: knockoutRoundName(teams),
        slot: counter,
        teamAId: null,
        teamBId: null,
        bye: false,
        placeholder: `Winner of ${before} ${i * 2 + 1} vs Winner of ${before} ${i * 2 + 2}`,
        scheduledAt: nextTime(),
        venue: venue || '',
      });
      counter += 1;
    }
  }
  // A team with a bye is already through.
  fixtures.forEach((fixture, index) => {
    if (!fixture.bye) return;
    const next = knockoutNext(fixtures.length, index);
    if (next) fixtures[next.index][next.side === 'a' ? 'teamAId' : 'teamBId'] = fixture.teamAId;
  });
  return fixtures;
}

/**
 * Where the winner of match [index] plays next. A knockout draw is stored round
 * by round, so [total] is always 1, 3, 7, 15 ... matches.
 */
export function knockoutNext(total, index) {
  let start = 0;
  for (let matches = (total + 1) / 2; matches > 1; matches /= 2) {
    if (index < start + matches) {
      const position = index - start;
      return { index: start + matches + Math.floor(position / 2), side: position % 2 ? 'b' : 'a' };
    }
    start += matches;
  }
  return null;
}

/**
 * Who won by the runs: { winner } or { tie: true }. After a revised target
 * (rain) the chasing side has to reach that one, whatever the first side made.
 */
function byRuns(match, first, second) {
  const goal = match?.details?.revised && second.target != null ? Number(second.target) : first.runs + 1;
  if (second.runs >= goal) return { winner: second.team, tie: false };
  if (second.runs === goal - 1) return { winner: null, tie: true };
  return { winner: first.team, tie: false };
}

/** Winner from the two sides in batting order, each { team, target, runs }. */
export function winnerOf(match, [first, second]) {
  // The scorer ended the match and said who won.
  const said = match?.details?.result;
  if (said?.kind === 'draw') return null;
  if (said?.winnerId) return String(said.winnerId);
  if (!first || !second) return null;
  return byRuns(match, first, second).winner;
}

/** Winner of a scored match; null for a tie or when one side never batted. */
export function matchWinner(match, innings = [], eventsByInnings = {}) {
  const sides = [...innings]
    .sort((a, b) => Number(a.number) - Number(b.number))
    .map((inn) => ({
      team: inn.batting_team_id,
      target: inn.target ?? null,
      runs: Number(computeInnings(eventsByInnings[inn.id] || [], oversOfInnings(match, inn.number), inn.target).runs || 0),
    }));
  return winnerOf(match, sides);
}

/** Find a same-time team or venue clash against existing fixtures. */
export function findScheduleConflict(existing, candidate, { ignoreId = null } = {}) {
  if (['cancelled', 'abandoned'].includes(candidate.status)) return null;
  const at = candidate.scheduledAt ?? candidate.scheduled_at;
  if (at == null) return null;
  const teams = new Set(
    [candidate.teamAId ?? candidate.team_a_id, candidate.teamBId ?? candidate.team_b_id].filter(Boolean),
  );
  const venue = String(candidate.venue || '').trim().toLowerCase();
  for (const row of existing || []) {
    if (ignoreId && row.id === ignoreId) continue;
    if (['cancelled', 'abandoned'].includes(row.status)) continue;
    const rowAt = row.scheduledAt ?? row.scheduled_at;
    if (rowAt == null || Number(rowAt) !== Number(at)) continue;
    const rowTeams = [row.teamAId ?? row.team_a_id, row.teamBId ?? row.team_b_id].filter(Boolean);
    const clash = rowTeams.find((id) => teams.has(id));
    if (clash) {
      return { reason: 'team', teamId: clash, fixtureId: row.id, scheduledAt: Number(at) };
    }
    if (venue && String(row.venue || '').trim().toLowerCase() === venue) {
      return { reason: 'venue', venue: candidate.venue, fixtureId: row.id, scheduledAt: Number(at) };
    }
  }
  return null;
}

const emptyRow = (team) => ({
  teamId: team.id,
  teamName: team.name || '',
  shortName: team.short_name || team.shortName || '',
  played: 0,
  won: 0,
  lost: 0,
  tied: 0,
  noResult: 0,
  basePoints: 0,
  bonusPoints: 0,
  points: 0,
  matches: [],
  runsFor: 0,
  ballsFor: 0,
  runsAgainst: 0,
  ballsAgainst: 0,
});

const oversText = (balls) => `${Math.floor(balls / 6)}.${balls % 6}`;

/**
 * Does a match of this round count in the points table? League rounds do;
 * finals, play-offs, position and warm-up matches decide themselves.
 */
export const roundGivesPoints = (round) =>
  !/final|qualifier|eliminator|knock|play ?off|position|deciding|warm|^round (one|two|three|four|five)$/i.test(
    String(round || '').trim(),
  );

/**
 * Compute standings from completed fixtures / linked matches.
 * NRR uses aggregate runs and overs; an all-out side is charged its full quota.
 * squadSizes ({ matchId: { teamId: players } }) tells when a small side is all out.
 * points = basePoints + bonusPoints; `matches` lists what each match gave.
 */
export function computeStandings({
  teams = [],
  fixtures = [],
  matchesById = {},
  inningsByMatch = {},
  eventsByInnings = {},
  rules = {},
  squadSizes = {},
  defaultOvers = 20,
} = {}) {
  const pointsWin = Number(rules.points_win ?? rules.pointsWin ?? 2);
  const pointsTie = Number(rules.points_tie ?? rules.pointsTie ?? 1);
  const pointsNoResult = Number(rules.points_no_result ?? rules.pointsNoResult ?? 1);
  const pointsLoss = Number(rules.points_loss ?? rules.pointsLoss ?? 0);
  const winnerBonus = rules.bonus_enabled ?? rules.bonusEnabled ? Number(rules.bonus_points ?? rules.bonusPoints ?? 1) : 0;
  const tieBreak = Array.isArray(rules.tie_break_order)
    ? rules.tie_break_order
    : Array.isArray(rules.tieBreakOrder)
      ? rules.tieBreakOrder
      : ['points', 'nrr', 'wins', 'head_to_head', 'name'];

  const table = new Map();
  for (const team of teams) table.set(team.id, emptyRow(team));
  const ensure = (teamId) => {
    if (!table.has(teamId)) {
      table.set(teamId, emptyRow({ id: teamId, name: teamId, short_name: '' }));
    }
    return table.get(teamId);
  };
  const credit = (fixture, row, other, result, base, bonus = 0) => {
    row.basePoints += base;
    row.bonusPoints += bonus;
    row.points += base + bonus;
    row.matches.push({ fixtureId: fixture.id, opponentName: other.teamName, result, base, bonus });
  };
  const creditWin = (fixture, winner, loser) => {
    winner.won += 1;
    loser.lost += 1;
    const eligible = fixture.bonus_eligible ?? fixture.bonusEligible;
    credit(fixture, winner, loser, 'won', pointsWin, eligible ? winnerBonus : 0);
    credit(fixture, loser, winner, 'lost', pointsLoss);
  };

  for (const fixture of fixtures || []) {
    const teamA = fixture.team_a_id ?? fixture.teamAId;
    const teamB = fixture.team_b_id ?? fixture.teamBId;
    if (!teamA || !teamB) continue; // byes and unfilled placeholders
    if (fixture.status === 'cancelled' || fixture.status === 'draft') continue;
    const match = fixture.match_id ? matchesById[fixture.match_id] : null;
    let status = fixture.status;
    if (match?.status === 'completed') status = 'completed';
    if (match?.status === 'abandoned') status = 'abandoned';

    const rowA = ensure(teamA);
    const rowB = ensure(teamB);

    if (status === 'abandoned') {
      rowA.played += 1;
      rowB.played += 1;
      rowA.noResult += 1;
      rowB.noResult += 1;
      credit(fixture, rowA, rowB, 'no_result', pointsNoResult);
      credit(fixture, rowB, rowA, 'no_result', pointsNoResult);
      continue;
    }
    if (status !== 'completed' && !(match?.status === 'completed')) continue;

    const innings = match ? inningsByMatch[match.id] || [] : [];
    // The scorer ended the match, or it was a walkover without a ball.
    const said = match?.details?.result ?? null;
    const decided = said?.kind === 'draw' || Boolean(said?.winnerId);
    let winner = fixture.winner_team_id ?? null;
    let tie = false;

    if (innings.length >= 1) {
      const overs = match.overs ? match : { ...match, overs: defaultOvers };
      const scores = [...innings]
        .sort((a, b) => Number(a.number) - Number(b.number))
        .map((inn) => {
          const events = eventsByInnings[inn.id] || [];
          const oversLimit = oversOfInnings(overs, inn.number);
          const score = computeInnings(events, oversLimit, inn.target);
          return { innings: inn, score, oversLimit };
        });
      for (const { innings: inn, score, oversLimit } of scores) {
        const bat = ensure(inn.batting_team_id);
        const bowl = ensure(inn.bowling_team_id);
        const squad = Number(squadSizes[match.id]?.[inn.batting_team_id] || 0);
        const allOut =
          Number(score.wickets) >= wicketsForAllOut(squad, rulesOf(match).lastBatter) ||
          // Fewer players came than the squad has: the scorer ended the innings.
          match.details?.ended?.[inn.number] === 'All out';
        // Ended early: the scorer may ask for every over to be counted.
        const balls = allOut || said?.allOvers === true ? oversLimit * 6 : Number(score.legalBalls || 0);
        bat.runsFor += Number(score.runs || 0);
        bat.ballsFor += balls;
        bowl.runsAgainst += Number(score.runs || 0);
        bowl.ballsAgainst += balls;
      }
      if (!decided && scores.length >= 2) {
        const [first, second] = scores.map((one) => ({
          team: one.innings.batting_team_id,
          target: one.innings.target ?? null,
          runs: Number(one.score.runs),
        }));
        ({ winner, tie } = byRuns(match, first, second));
      } else if (!decided) {
        // Only one innings recorded: only trust an explicit fixture winner.
        tie = !winner;
      }
    } else {
      // Result entered by the organiser without scoring.
      tie = !winner;
    }
    if (decided) {
      tie = said.kind === 'draw';
      winner = tie ? null : String(said.winnerId);
    }

    rowA.played += 1;
    rowB.played += 1;
    if (tie) {
      rowA.tied += 1;
      rowB.tied += 1;
      credit(fixture, rowA, rowB, 'tied', pointsTie);
      credit(fixture, rowB, rowA, 'tied', pointsTie);
    } else if (winner === teamA) {
      creditWin(fixture, rowA, rowB);
    } else if (winner === teamB) {
      creditWin(fixture, rowB, rowA);
    }
  }

  const rows = [...table.values()].map((row) => {
    const oversFor = row.ballsFor / 6;
    const oversAgainst = row.ballsAgainst / 6;
    const nrr =
      oversFor > 0 && oversAgainst > 0
        ? row.runsFor / oversFor - row.runsAgainst / oversAgainst
        : 0;
    return {
      ...row,
      oversFor: oversText(row.ballsFor),
      oversAgainst: oversText(row.ballsAgainst),
      nrr: Number(nrr.toFixed(3)),
      nrrText: (nrr >= 0 ? '+' : '') + nrr.toFixed(3),
    };
  });

  const compare = (a, b) => {
    for (const key of tieBreak) {
      let diff = 0;
      if (key === 'points') diff = b.points - a.points;
      else if (key === 'nrr') diff = b.nrr - a.nrr;
      else if (key === 'wins') diff = b.won - a.won;
      else if (key === 'played') diff = b.played - a.played;
      else if (key === 'name') return String(a.teamName).localeCompare(String(b.teamName));
      else diff = 0;
      if (diff !== 0) return diff;
    }
    return String(a.teamName).localeCompare(String(b.teamName));
  };
  rows.sort(compare);
  rows.forEach((row, index) => {
    row.position = index + 1;
  });
  return rows;
}
