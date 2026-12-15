import { computeInnings } from '../score.js';

/** Pure fixture generation, scheduling conflict checks and standings maths. */

export class FixtureError extends Error {
  constructor(message, code = 'FIXTURE_ERROR') {
    super(message);
    this.name = 'FixtureError';
    this.code = code;
  }
}

const MINUTE = 60 * 1000;

export function generateRoundRobin(
  teamIds,
  { double = false, startAt = null, intervalMinutes = 60, venue = '', roundPrefix = 'Round' } = {},
) {
  const ids = (teamIds || []).filter(Boolean);
  if (ids.length < 2) throw new FixtureError('At least 2 teams are required to generate fixtures', 'TEAMS_REQUIRED');
  const unique = [...new Set(ids)];
  if (unique.length !== ids.length) throw new FixtureError('Duplicate team in fixture generation', 'DUPLICATE_TEAM');
  const teams = ids.length % 2 === 1 ? [...ids, null] : [...ids];
  const n = teams.length;
  const roundsCount = n - 1;
  const half = n / 2;
  const intervalMs = Math.max(5, Number(intervalMinutes) || 60) * MINUTE;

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
        scheduledAt: startAt != null ? Number(startAt) + counter * intervalMs : null,
        venue: venue || '',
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
  { startAt = null, intervalMinutes = 60, venue = '' } = {},
) {
  const ids = (teamIds || []).filter(Boolean);
  if (ids.length < 2) throw new FixtureError('At least 2 teams are required to generate fixtures', 'TEAMS_REQUIRED');
  const unique = [...new Set(ids)];
  if (unique.length !== ids.length) throw new FixtureError('Duplicate team in fixture generation', 'DUPLICATE_TEAM');
  const size = 2 ** Math.ceil(Math.log2(ids.length));
  const roundsCount = Math.log2(size);
  const intervalMs = Math.max(5, Number(intervalMinutes) || 60) * MINUTE;
  const fixtures = [];
  let counter = 0;
  let roundTeams = size;

  // Bracket seeding: pair seed i with seed (size-1-i); missing seeds become
  // byes for the higher seed.
  const pairs = [];
  for (let i = 0; i < size / 2; i += 1) {
    const a = ids[i] ?? null;
    const bIdx = size - 1 - i;
    const b = bIdx >= ids.length ? null : ids[bIdx];
    pairs.push([a, b]);
  }

  const roundName1 = knockoutRoundName(size);
  for (const [a, b] of pairs) {
    if (a == null && b == null) continue;
    const teamAId = a ?? b;
    const teamBId = a != null && b != null ? b : null;
    fixtures.push({
      round: roundName1,
      slot: counter,
      teamAId,
      teamBId,
      bye: teamBId == null,
      placeholder: teamBId == null ? 'BYE' : '',
      scheduledAt: startAt != null ? Number(startAt) + counter * intervalMs : null,
      venue: venue || '',
    });
    counter += 1;
  }

  // Later rounds are placeholders filled in after earlier results.
  roundTeams = size / 2;
  while (roundTeams >= 2) {
    const name = knockoutRoundName(roundTeams);
    const count = Math.max(1, Math.floor(roundTeams / 2));
    if (roundTeams === 2) {
      fixtures.push({
        round: 'Final',
        slot: counter,
        teamAId: null,
        teamBId: null,
        bye: false,
        placeholder: 'Winner SF1 vs Winner SF2',
        scheduledAt: startAt != null ? Number(startAt) + counter * intervalMs : null,
        venue: venue || '',
      });
      counter += 1;
    } else {
      for (let i = 0; i < count; i += 1) {
        fixtures.push({
          round: name,
          slot: counter,
          teamAId: null,
          teamBId: null,
          bye: false,
          placeholder: `Winner of previous round #${i * 2 + 1} vs #${i * 2 + 2}`,
          scheduledAt: startAt != null ? Number(startAt) + counter * intervalMs : null,
          venue: venue || '',
        });
        counter += 1;
      }
    }
    roundTeams /= 2;
  }
  return fixtures;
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
  points: 0,
  runsFor: 0,
  ballsFor: 0,
  runsAgainst: 0,
  ballsAgainst: 0,
});

const oversText = (balls) => `${Math.floor(balls / 6)}.${balls % 6}`;

/**
 * Compute standings from completed fixtures / linked matches.
 * NRR uses aggregate runs and overs; an all-out side is charged its full quota.
 */
export function computeStandings({
  teams = [],
  fixtures = [],
  matchesById = {},
  inningsByMatch = {},
  eventsByInnings = {},
  rules = {},
  defaultOvers = 20,
} = {}) {
  const pointsWin = Number(rules.points_win ?? rules.pointsWin ?? 2);
  const pointsTie = Number(rules.points_tie ?? rules.pointsTie ?? 1);
  const pointsNoResult = Number(rules.points_no_result ?? rules.pointsNoResult ?? 1);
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
      rowA.points += pointsNoResult;
      rowB.points += pointsNoResult;
      continue;
    }
    if (status !== 'completed' && !(match?.status === 'completed')) continue;

    const innings = match ? inningsByMatch[match.id] || [] : [];
    let winner = fixture.winner_team_id ?? null;
    let tie = false;

    if (innings.length >= 1) {
      const oversLimit = Number(match.overs || defaultOvers) || defaultOvers;
      const scores = [...innings]
        .sort((a, b) => Number(a.number) - Number(b.number))
        .map((inn) => {
          const events = eventsByInnings[inn.id] || [];
          const score = computeInnings(events, oversLimit, inn.target);
          return { innings: inn, score };
        });
      for (const { innings: inn, score } of scores) {
        const bat = ensure(inn.batting_team_id);
        const bowl = ensure(inn.bowling_team_id);
        const allOut = Number(score.wickets) >= 10;
        const balls = allOut ? oversLimit * 6 : Number(score.legalBalls || 0);
        bat.runsFor += Number(score.runs || 0);
        bat.ballsFor += balls;
        bowl.runsAgainst += Number(score.runs || 0);
        bowl.ballsAgainst += balls;
      }
      if (scores.length >= 2) {
        const first = scores[0];
        const second = scores[1];
        if (Number(second.score.runs) > Number(first.score.runs)) {
          winner = second.innings.batting_team_id;
        } else if (Number(second.score.runs) < Number(first.score.runs)) {
          winner = first.innings.batting_team_id;
        } else {
          tie = true;
        }
      } else if (scores.length === 1) {
        // Only one innings recorded: only trust an explicit fixture winner.
        tie = !winner;
      }
    }

    rowA.played += 1;
    rowB.played += 1;
    if (tie) {
      rowA.tied += 1;
      rowB.tied += 1;
      rowA.points += pointsTie;
      rowB.points += pointsTie;
    } else if (winner === teamA) {
      rowA.won += 1;
      rowB.lost += 1;
      rowA.points += pointsWin;
    } else if (winner === teamB) {
      rowB.won += 1;
      rowA.lost += 1;
      rowB.points += pointsWin;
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
