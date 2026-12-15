import { randomBytes } from 'node:crypto';
import { ApiError, asyncRoute, validateInt, validateString } from './http.js';
import { isAdmin } from './policy.js';
import { publicMatch } from './projections.js';
import {
  FixtureError,
  computeStandings,
  findScheduleConflict,
  generateKnockout,
  generateRoundRobin,
} from './fixtures.js';

const rid = (prefix) => `${prefix}_${randomBytes(10).toString('hex')}`;
const FORMATS = new Set(['round_robin', 'double_round_robin', 'knockout', 'manual']);
const TIE_BREAK_KEYS = new Set(['points', 'nrr', 'wins', 'played', 'head_to_head', 'name']);
const DEFAULT_RULES = {
  points_win: 2,
  points_tie: 1,
  points_no_result: 1,
  points_loss: 0,
  tie_break_order: ['points', 'nrr', 'wins', 'head_to_head', 'name'],
  version: 0,
};

function publicRules(row) {
  const r = row || DEFAULT_RULES;
  return {
    tournamentId: r.tournament_id || null,
    pointsWin: Number(r.points_win),
    pointsTie: Number(r.points_tie),
    pointsNoResult: Number(r.points_no_result),
    pointsLoss: Number(r.points_loss),
    tieBreakOrder: Array.isArray(r.tie_break_order) ? r.tie_break_order : DEFAULT_RULES.tie_break_order,
    version: Number(r.version || 0),
    updatedAt: Number(r.updated_at || 0),
  };
}

function publicFixture(row, teamMap) {
  const team = (id) => {
    if (!id) return null;
    const t = teamMap.get(id);
    return t ? { id: t.id, name: t.name, shortName: t.short_name || '' } : { id, name: id, shortName: '' };
  };
  return {
    id: row.id,
    tournamentId: row.tournament_id,
    stageId: row.stage_id,
    round: row.round || '',
    slot: Number(row.slot || 0),
    teamA: team(row.team_a_id),
    teamB: team(row.team_b_id),
    bye: !row.team_b_id,
    placeholder: row.placeholder || '',
    scheduledAt: row.scheduled_at != null ? Number(row.scheduled_at) : null,
    venue: row.venue || '',
    status: row.status,
    matchId: row.match_id || null,
    winnerTeamId: row.winner_team_id || null,
    resultText: row.result_text || '',
    createdAt: Number(row.created_at || 0),
    updatedAt: Number(row.updated_at || 0),
  };
}

function publicStage(row) {
  return {
    id: row.id,
    tournamentId: row.tournament_id,
    seq: Number(row.seq || 1),
    name: row.name,
    format: row.format,
    roundName: row.round_name || '',
    published: Boolean(Number(row.published)),
    config: row.config || {},
    createdAt: Number(row.created_at || 0),
  };
}

export function registerFixtureRoutes(router, { store, requireAuth, audit, now, outbox = null }) {
  const canManage = (user, tournament) =>
    Boolean(tournament) &&
    (isAdmin(user) ||
      (tournament.owner_user_id && tournament.owner_user_id === user.sub) ||
      (tournament.created_by && tournament.created_by === user.sub));

  async function loadTournamentForManager(user, id) {
    const tournament = await store.getTournament(String(id));
    if (!tournament) throw ApiError.notFound('Tournament not found');
    if (!canManage(user, tournament)) {
      throw ApiError.forbidden('Only the tournament organiser can manage fixtures');
    }
    return tournament;
  }

  async function loadPublicTournament(id) {
    const tournament = await store.getTournament(String(id));
    if (!tournament || tournament.state === 'draft') throw ApiError.notFound('Tournament not found');
    return tournament;
  }

  async function teamMapFor(tournamentId, extraIds = []) {
    const [fixtures, approved] = await Promise.all([
      store.listFixtures(tournamentId),
      store.listApprovedTeamIds(tournamentId),
    ]);
    const ids = new Set([...approved, ...extraIds]);
    for (const f of fixtures) {
      if (f.team_a_id) ids.add(f.team_a_id);
      if (f.team_b_id) ids.add(f.team_b_id);
    }
    const teams = await store.listTeamsByIds([...ids]);
    return { map: new Map(teams.map((t) => [t.id, t])), fixtures, approved, teams };
  }

  async function resolveTeams(tournamentId, requested) {
    const approved = await store.listApprovedTeamIds(tournamentId);
    const ids =
      Array.isArray(requested) && requested.length
        ? [...new Set(requested.map((id) => String(id)))]
        : approved;
    if (!ids.length) {
      throw ApiError.validation('No approved teams to seed. Approve registrations or pass teams.', {
        field: 'teams',
      });
    }
    const teams = await store.listTeamsByIds(ids);
    if (teams.length !== ids.length) {
      throw ApiError.validation('One or more teams do not exist', { field: 'teams' });
    }
    if (approved.length) {
      const approvedSet = new Set(approved);
      const invalid = ids.filter((id) => !approvedSet.has(id));
      if (invalid.length) {
        throw ApiError.validation('Only approved teams can be seeded into fixtures', {
          field: 'teams',
          invalid,
        });
      }
    }
    return { ids, approved };
  }

  function scheduleOptions(body) {
    const startAt =
      body.startAt != null && body.startAt !== ''
        ? validateInt(body.startAt, 'startAt', { min: 0, max: 4_000_000_000_000 })
        : null;
    const intervalMinutes =
      body.intervalMinutes != null
        ? validateInt(body.intervalMinutes, 'intervalMinutes', { min: 5, max: 24 * 60 })
        : 60;
    const venue = body.venue ? validateString(body.venue, 'venue', { min: 1, max: 120 }) : '';
    const roundPrefix = body.roundPrefix
      ? validateString(body.roundPrefix, 'roundPrefix', { min: 1, max: 24 })
      : 'Round';
    return { startAt, intervalMinutes, venue, roundPrefix };
  }

  /* -------------------------------------------------------------- rules */

  router.get(
    '/tournaments/:id/rules',
    asyncRoute(async (req, res) => {
      const tournament = await loadPublicTournament(req.params.id);
      const row = await store.getTournamentRules(tournament.id);
      res.json({ rules: publicRules(row) });
    }),
  );

  router.patch(
    '/tournaments/:id/rules',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournamentForManager(req.user, req.params.id);
      const current = (await store.getTournamentRules(tournament.id)) || {
        ...DEFAULT_RULES,
        tournament_id: tournament.id,
      };
      const body = req.body || {};
      const intField = (key, fallback) =>
        body[key] !== undefined
          ? validateInt(body[key], key, { min: 0, max: 10 })
          : Number(fallback);
      const order =
        body.tieBreakOrder !== undefined
          ? body.tieBreakOrder
          : current.tie_break_order || DEFAULT_RULES.tie_break_order;
      if (!Array.isArray(order) || !order.length || order.some((k) => !TIE_BREAK_KEYS.has(k))) {
        throw ApiError.validation('tieBreakOrder must be a non-empty list of known tie-break keys', {
          field: 'tieBreakOrder',
        });
      }
      const row = await store.upsertTournamentRules({
        tournament_id: tournament.id,
        points_win: intField('pointsWin', current.points_win),
        points_tie: intField('pointsTie', current.points_tie),
        points_no_result: intField('pointsNoResult', current.points_no_result),
        points_loss: intField('pointsLoss', current.points_loss),
        tie_break_order: order,
        updated_at: now(),
      });
      await audit(req, 'tournament.rules_updated', 'tournament', tournament.id, {
        version: row.version,
      });
      res.json({ rules: publicRules(row) });
    }),
  );

  /* ------------------------------------------------------------- stages */

  router.get(
    '/tournaments/:id/stages',
    asyncRoute(async (req, res) => {
      const tournament = await loadPublicTournament(req.params.id);
      const rows = await store.listTournamentStages(tournament.id);
      res.json({ items: rows.map(publicStage) });
    }),
  );

  router.post(
    '/tournaments/:id/stages',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournamentForManager(req.user, req.params.id);
      const body = req.body || {};
      const name = validateString(body.name, 'name', { min: 2, max: 80 });
      const format = String(body.format || '');
      if (!FORMATS.has(format)) {
        throw ApiError.validation('format must be round_robin, double_round_robin, knockout or manual', {
          field: 'format',
        });
      }
      const stages = await store.listTournamentStages(tournament.id);
      const timestamp = now();
      const stage = await store.createTournamentStage({
        id: rid('stg'),
        tournament_id: tournament.id,
        seq: stages.length + 1,
        name,
        format,
        round_name: body.roundName ? validateString(body.roundName, 'roundName', { min: 1, max: 60 }) : '',
        published: body.published === true,
        config: body.config && typeof body.config === 'object' && !Array.isArray(body.config) ? body.config : {},
        created_at: timestamp,
      });
      await audit(req, 'tournament.stage_created', 'tournament', tournament.id, {
        stageId: stage.id,
        format,
      });
      res.status(201).json({ stage: publicStage(stage) });
    }),
  );

  /* ----------------------------------------------------------- fixtures */

  router.get(
    '/tournaments/:id/fixtures',
    asyncRoute(async (req, res) => {
      const tournament = await loadPublicTournament(req.params.id);
      const { map, fixtures } = await teamMapFor(tournament.id);
      res.json({ items: fixtures.map((f) => publicFixture(f, map)) });
    }),
  );

  router.post(
    '/tournaments/:id/fixtures/preview',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournamentForManager(req.user, req.params.id);
      const body = req.body || {};
      const format = String(body.format || 'round_robin');
      if (!['round_robin', 'double_round_robin', 'knockout'].includes(format)) {
        throw ApiError.validation('format must be round_robin, double_round_robin or knockout', {
          field: 'format',
        });
      }
      const { ids } = await resolveTeams(tournament.id, body.teams);
      const options = scheduleOptions(body);
      let generated;
      try {
        if (format === 'knockout') {
          generated = generateKnockout(ids, options);
        } else {
          generated = generateRoundRobin(ids, { ...options, double: format === 'double_round_robin' });
        }
      } catch (err) {
        if (err instanceof FixtureError) throw ApiError.validation(err.message);
        throw err;
      }
      const existing = await store.listFixtures(tournament.id);
      const conflicts = [];
      const accepted = [];
      for (const fx of generated) {
        const conflict = findScheduleConflict([...existing, ...accepted], fx);
        if (conflict) conflicts.push({ round: fx.round, slot: fx.slot, conflict });
        else accepted.push(fx);
      }
      const { map } = await teamMapFor(tournament.id, ids);
      const previewFixtures = generated.map((fx) =>
        publicFixture(
          {
            id: `preview_${fx.slot}`,
            tournament_id: tournament.id,
            stage_id: 'preview',
            round: fx.round,
            slot: fx.slot,
            team_a_id: fx.teamAId,
            team_b_id: fx.teamBId,
            scheduled_at: fx.scheduledAt,
            venue: fx.venue,
            status: fx.scheduledAt != null ? 'scheduled' : 'draft',
            placeholder: fx.placeholder,
            created_at: 0,
            updated_at: 0,
          },
          map,
        ),
      );
      const byes = generated.filter((f) => f.bye).length;
      res.json({
        format,
        teams: ids,
        fixtureCount: generated.length,
        byes,
        conflicts,
        warnings: byes ? [`${byes} bye${byes === 1 ? '' : 's'} in this draw`] : [],
        fixtures: previewFixtures,
      });
    }),
  );

  router.post(
    '/tournaments/:id/fixtures/publish',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournamentForManager(req.user, req.params.id);
      const body = req.body || {};
      const format = String(body.format || '');
      if (!FORMATS.has(format)) {
        throw ApiError.validation('format must be round_robin, double_round_robin, knockout or manual', {
          field: 'format',
        });
      }
      const timestamp = now();
      let generated;
      let seededTeams = [];

      if (format === 'manual') {
        if (!Array.isArray(body.fixtures) || !body.fixtures.length) {
          throw ApiError.validation('fixtures list is required for manual format', { field: 'fixtures' });
        }
        if (body.fixtures.length > 200) {
          throw ApiError.validation('At most 200 fixtures per publish', { field: 'fixtures' });
        }
        const teamIds = new Set();
        for (const fx of body.fixtures) if (fx.teamAId) teamIds.add(String(fx.teamAId));
        for (const fx of body.fixtures) if (fx.teamBId) teamIds.add(String(fx.teamBId));
        const teams = await store.listTeamsByIds([...teamIds]);
        if (teams.length !== teamIds.size) {
          throw ApiError.validation('One or more fixture teams do not exist', { field: 'fixtures' });
        }
        generated = body.fixtures.map((fx, index) => {
          const teamAId = fx.teamAId ? String(fx.teamAId) : null;
          const teamBId = fx.teamBId ? String(fx.teamBId) : null;
          if (teamAId && teamBId && teamAId === teamBId) {
            throw ApiError.validation('A team cannot play itself', { field: 'fixtures', index });
          }
          if (!teamAId) throw ApiError.validation('teamAId is required', { field: 'fixtures', index });
          return {
            round: fx.round ? String(fx.round).slice(0, 60) : 'Round 1',
            slot: fx.slot != null ? Number(fx.slot) : index,
            teamAId,
            teamBId,
            bye: !teamBId,
            placeholder: fx.placeholder ? String(fx.placeholder).slice(0, 120) : '',
            scheduledAt:
              fx.scheduledAt != null
                ? validateInt(fx.scheduledAt, 'scheduledAt', { min: 0, max: 4_000_000_000_000 })
                : null,
            venue: fx.venue ? String(fx.venue).slice(0, 120) : '',
          };
        });
        seededTeams = [...teamIds];
      } else {
        const { ids } = await resolveTeams(tournament.id, body.teams);
        seededTeams = ids;
        const options = scheduleOptions(body);
        try {
          generated =
            format === 'knockout'
              ? generateKnockout(ids, options)
              : generateRoundRobin(ids, { ...options, double: format === 'double_round_robin' });
        } catch (err) {
          if (err instanceof FixtureError) throw ApiError.validation(err.message);
          throw err;
        }
      }

      // Schedule conflict detection against existing + already accepted fixtures.
      const existing = await store.listFixtures(tournament.id);
      const accepted = [];
      for (const fx of generated) {
        const conflict = findScheduleConflict([...existing, ...accepted], fx);
        if (conflict) {
          throw ApiError.conflict('SCHEDULE_CONFLICT', 'Fixture schedule has a team or venue clash', {
            round: fx.round,
            slot: fx.slot,
            conflict,
          });
        }
        accepted.push(fx);
      }

      const stages = await store.listTournamentStages(tournament.id);
      const stage = await store.createTournamentStage({
        id: rid('stg'),
        tournament_id: tournament.id,
        seq: stages.length + 1,
        name: body.name
          ? validateString(body.name, 'name', { min: 2, max: 80 })
          : `${format.replace(/_/g, ' ')} · Stage ${stages.length + 1}`,
        format,
        round_name: body.roundName ? String(body.roundName).slice(0, 60) : '',
        published: true,
        config: { teams: seededTeams },
        created_at: timestamp,
      });
      const saved = [];
      for (const fx of generated) {
        const row = await store.createFixture({
          id: rid('fx'),
          tournament_id: tournament.id,
          stage_id: stage.id,
          round: fx.round || '',
          slot: fx.slot ?? 0,
          team_a_id: fx.teamAId ?? null,
          team_b_id: fx.teamBId ?? null,
          scheduled_at: fx.scheduledAt ?? null,
          venue: fx.venue || '',
          status: fx.scheduledAt != null ? 'scheduled' : 'draft',
          placeholder: fx.placeholder || '',
          created_at: timestamp,
        });
        saved.push(row);
      }
      const { map } = await teamMapFor(tournament.id, seededTeams);
      await audit(req, 'tournament.fixtures_published', 'tournament', tournament.id, {
        stageId: stage.id,
        format,
        count: saved.length,
      });
      if (outbox) {
        try {
          const regs = await store.listTournamentRegistrations(tournament.id);
          for (const reg of regs) {
            if (reg.status !== 'approved' || !reg.submitted_by) continue;
            await outbox.enqueue({
              eventType: 'tournament.fixtures_published',
              aggregateType: 'tournament',
              aggregateId: tournament.id,
              recipientUserId: reg.submitted_by,
              payload: {
                category: 'tournaments',
                entityId: tournament.id,
                stageId: stage.id,
                teamId: reg.team_id,
                fixtureCount: saved.length,
              },
              dedupeKey: `tournament.fixtures_published:${stage.id}:${reg.id}`,
            });
          }
          await outbox.drain({ limit: 20 });
        } catch {
          // Notification failures never block fixture publishing.
        }
      }
      res.status(201).json({
        stage: publicStage(stage),
        fixtures: saved.map((f) => publicFixture(f, map)),
      });
    }),
  );

  router.patch(
    '/tournaments/:id/fixtures/:fixtureId',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournamentForManager(req.user, req.params.id);
      const fixture = await store.getFixture(String(req.params.fixtureId));
      if (!fixture || fixture.tournament_id !== tournament.id) {
        throw ApiError.notFound('Fixture not found');
      }
      const body = req.body || {};
      const patch = { updatedAt: now() };
      if (body.round !== undefined) patch.round = validateString(body.round, 'round', { min: 1, max: 60 });
      if (body.slot !== undefined) patch.slot = validateInt(body.slot, 'slot', { min: 0, max: 100000 });
      if (body.teamAId !== undefined || body.teamBId !== undefined) {
        const teamAId = body.teamAId !== undefined ? body.teamAId || null : fixture.team_a_id;
        const teamBId = body.teamBId !== undefined ? body.teamBId || null : fixture.team_b_id;
        if (!teamAId) throw ApiError.validation('teamAId is required', { field: 'teamAId' });
        if (teamBId && teamAId === teamBId) {
          throw ApiError.validation('A team cannot play itself', { field: 'teamBId' });
        }
        const ids = [teamAId, teamBId].filter(Boolean);
        const teams = await store.listTeamsByIds(ids);
        if (teams.length !== new Set(ids).size) {
          throw ApiError.validation('One or more teams do not exist', { field: 'teamAId' });
        }
        patch.teamAId = teamAId;
        patch.teamBId = teamBId;
      }
      if (body.scheduledAt !== undefined) {
        patch.scheduledAt =
          body.scheduledAt === null || body.scheduledAt === ''
            ? null
            : validateInt(body.scheduledAt, 'scheduledAt', { min: 0, max: 4_000_000_000_000 });
      }
      if (body.venue !== undefined) patch.venue = String(body.venue || '').slice(0, 120);
      if (body.status !== undefined) {
        const status = String(body.status);
        if (!['draft', 'scheduled'].includes(status)) {
          throw ApiError.validation('Only draft or scheduled can be set here; use /result for outcomes', {
            field: 'status',
          });
        }
        patch.status = status;
      }
      if (patch.scheduledAt !== undefined) {
        const existing = await store.listFixtures(tournament.id);
        const conflict = findScheduleConflict(
          existing,
          {
            teamAId: patch.teamAId ?? fixture.team_a_id,
            teamBId: patch.teamBId ?? fixture.team_b_id,
            scheduledAt: patch.scheduledAt,
            venue: patch.venue !== undefined ? patch.venue : fixture.venue,
          },
          { ignoreId: fixture.id },
        );
        if (conflict) {
          throw ApiError.conflict('SCHEDULE_CONFLICT', 'Fixture schedule has a team or venue clash', {
            conflict,
          });
        }
        if (patch.scheduledAt != null && !patch.status && fixture.status === 'draft') {
          patch.status = 'scheduled';
        }
      }
      const updated = await store.updateFixture(fixture.id, patch);
      const { map } = await teamMapFor(tournament.id);
      await audit(req, 'tournament.fixture_updated', 'tournament', tournament.id, {
        fixtureId: fixture.id,
        fields: Object.keys(patch).filter((k) => k !== 'updatedAt'),
      });
      res.json({ fixture: publicFixture(updated, map) });
    }),
  );

  router.post(
    '/tournaments/:id/fixtures/:fixtureId/match',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournamentForManager(req.user, req.params.id);
      const fixture = await store.getFixture(String(req.params.fixtureId));
      if (!fixture || fixture.tournament_id !== tournament.id) {
        throw ApiError.notFound('Fixture not found');
      }
      if (fixture.match_id) {
        const existing = await store.getMatch(fixture.match_id);
        if (existing) {
          const [teamA, teamB] = await Promise.all([
            store.getTeam(existing.team_a_id),
            store.getTeam(existing.team_b_id),
          ]);
          const { map } = await teamMapFor(tournament.id);
          return res.json({
            match: publicMatch(existing, { teamA, teamB }),
            fixture: publicFixture(fixture, map),
            linked: true,
          });
        }
      }
      if (!fixture.team_a_id || !fixture.team_b_id || fixture.team_a_id === fixture.team_b_id) {
        throw ApiError.conflict('FIXTURE_INCOMPLETE', 'Both teams must be set before creating a match');
      }
      const overs = req.body?.overs !== undefined ? validateInt(req.body.overs, 'overs', { min: 1, max: 200 }) : 20;
      let matchId = '';
      for (let attempt = 0; attempt < 10; attempt += 1) {
        const candidate = String(1000000 + Math.floor(Math.random() * 9000000));
        if (!(await store.getMatch(candidate))) {
          matchId = candidate;
          break;
        }
      }
      if (!matchId) throw ApiError.unavailable('Could not allocate a match id');
      const timestamp = now();
      const match = await store.createMatchForFixture({
        id: matchId,
        team_a_id: fixture.team_a_id,
        team_b_id: fixture.team_b_id,
        overs,
        venue: fixture.venue || tournament.ground || '',
        tournament: tournament.name,
        status: 'setup',
        created_by: req.user.sub,
        tournament_id: tournament.id,
        fixture_id: fixture.id,
        created_at: timestamp,
      });
      const updatedFixture = await store.updateFixture(fixture.id, {
        matchId: match.id,
        status: fixture.status === 'draft' ? 'scheduled' : fixture.status,
        updatedAt: timestamp,
      });
      const [teamA, teamB] = await Promise.all([
        store.getTeam(fixture.team_a_id),
        store.getTeam(fixture.team_b_id),
      ]);
      const { map } = await teamMapFor(tournament.id);
      await audit(req, 'tournament.fixture_match_created', 'tournament', tournament.id, {
        fixtureId: fixture.id,
        matchId: match.id,
      });
      res.status(201).json({
        match: publicMatch(match, { teamA, teamB }),
        fixture: publicFixture(updatedFixture, map),
        linked: false,
      });
    }),
  );

  router.post(
    '/tournaments/:id/fixtures/:fixtureId/result',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournamentForManager(req.user, req.params.id);
      const fixture = await store.getFixture(String(req.params.fixtureId));
      if (!fixture || fixture.tournament_id !== tournament.id) {
        throw ApiError.notFound('Fixture not found');
      }
      const body = req.body || {};
      const status = String(body.status || '');
      if (!['completed', 'abandoned', 'cancelled'].includes(status)) {
        throw ApiError.validation('status must be completed, abandoned or cancelled', { field: 'status' });
      }
      let winnerTeamId = null;
      if (status === 'completed' && body.winnerTeamId) {
        winnerTeamId = String(body.winnerTeamId);
        if (![fixture.team_a_id, fixture.team_b_id].includes(winnerTeamId)) {
          throw ApiError.validation('winnerTeamId must be one of the fixture teams', {
            field: 'winnerTeamId',
          });
        }
      }
      const resultText = body.resultText ? String(body.resultText).slice(0, 200) : '';
      const updated = await store.updateFixture(fixture.id, {
        status,
        winnerTeamId,
        resultText,
        updatedAt: now(),
      });
      const { map } = await teamMapFor(tournament.id);
      await audit(req, 'tournament.fixture_result', 'tournament', tournament.id, {
        fixtureId: fixture.id,
        status,
        winnerTeamId,
      });
      res.json({ fixture: publicFixture(updated, map) });
    }),
  );

  router.post(
    '/tournaments/:id/fixtures/:fixtureId/remind',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournamentForManager(req.user, req.params.id);
      const fixture = await store.getFixture(String(req.params.fixtureId));
      if (!fixture || fixture.tournament_id !== tournament.id) {
        throw ApiError.notFound('Fixture not found');
      }
      const teams = new Set([fixture.team_a_id, fixture.team_b_id].filter(Boolean));
      if (!teams.size) {
        throw ApiError.conflict('FIXTURE_INCOMPLETE', 'Fixture has no teams to remind');
      }
      let notified = 0;
      if (outbox) {
        const regs = await store.listTournamentRegistrations(tournament.id);
        for (const reg of regs) {
          if (reg.status !== 'approved' || !reg.submitted_by || !teams.has(reg.team_id)) continue;
          const result = await outbox.enqueue({
            eventType: 'match.reminder_due',
            aggregateType: 'fixture',
            aggregateId: fixture.id,
            recipientUserId: reg.submitted_by,
            payload: {
              category: 'matches',
              entityId: fixture.id,
              matchId: fixture.match_id || null,
              tournamentId: tournament.id,
              teamId: reg.team_id,
              scheduledAt: fixture.scheduled_at ? Number(fixture.scheduled_at) : null,
              venue: fixture.venue || '',
            },
            dedupeKey: `match.reminder_due:${fixture.id}:${reg.id}`,
          });
          if (result.enqueued) notified += 1;
        }
        await outbox.drain({ limit: 20 });
      }
      await audit(req, 'tournament.fixture_reminder_sent', 'tournament', tournament.id, {
        fixtureId: fixture.id,
        notified,
      });
      res.json({ ok: true, fixtureId: fixture.id, notified });
    }),
  );

  /* ---------------------------------------------------------- standings */

  router.get(
    '/tournaments/:id/standings',
    asyncRoute(async (req, res) => {
      const tournament = await loadPublicTournament(req.params.id);
      const { map, fixtures, approved, teams } = await teamMapFor(tournament.id);
      const rulesRow = await store.getTournamentRules(tournament.id);
      const rules = publicRules(rulesRow);
      const matchIds = fixtures.map((f) => f.match_id).filter(Boolean);
      const matches = matchIds.length
        ? await Promise.all(matchIds.map((id) => store.getMatch(id)))
        : [];
      const matchesById = {};
      for (const m of matches) if (m) matchesById[m.id] = m;
      const [innings, events] = matchIds.length
        ? await Promise.all([
            store.listInningsForMatches(matchIds),
            store.listEventsForMatches(matchIds),
          ])
        : [[], []];
      const inningsByMatch = {};
      for (const inn of innings) (inningsByMatch[inn.match_id] ||= []).push(inn);
      const eventsByInnings = {};
      for (const ev of events) (eventsByInnings[ev.innings_id] ||= []).push(ev);

      const teamList = teams.length
        ? teams
        : (await store.listTeamsByIds([...new Set(fixtures.flatMap((f) => [f.team_a_id, f.team_b_id]).filter(Boolean))]));
      const rows = computeStandings({
        teams: teamList,
        fixtures,
        matchesById,
        inningsByMatch,
        eventsByInnings,
        rules: rulesRow || {},
      });
      void map;
      void approved;
      const computedAt = now();
      await store.saveStandingsSnapshot(tournament.id, rows, computedAt);
      res.json({ tournamentId: tournament.id, rules, computedAt, rows });
    }),
  );
}
