import { randomBytes } from 'node:crypto';
import { ApiError, asyncRoute, validateInt, validateString } from './http.js';
import { publicMatch } from './projections.js';
import { hasTournamentPermission, resolveTournamentAccess } from './tournamentAccess.js';
import {
  FixtureError,
  computeStandings,
  findScheduleConflict,
  generateKnockout,
  generateRoundRobin,
  knockoutNext,
  matchWinner,
  roundGivesPoints,
} from './fixtures.js';

const rid = (prefix) => `${prefix}_${randomBytes(10).toString('hex')}`;
/** The stage that holds matches started outside the schedule. */
const OTHER_MATCHES = 'Other matches';
const FORMATS = new Set(['round_robin', 'double_round_robin', 'knockout', 'manual']);
const TIE_BREAK_KEYS = new Set(['points', 'nrr', 'wins', 'played', 'head_to_head', 'name']);
const DEFAULT_RULES = {
  points_win: 2,
  points_tie: 1,
  points_no_result: 1,
  points_loss: 0,
  bonus_enabled: false,
  bonus_points: 1,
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
    bonusEnabled: Boolean(r.bonus_enabled),
    bonusPoints: Number(r.bonus_points ?? DEFAULT_RULES.bonus_points),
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
    bye: row.placeholder === 'BYE' || Boolean(row.team_a_id && !row.team_b_id && !row.placeholder),
    placeholder: row.placeholder || '',
    scheduledAt: row.scheduled_at != null ? Number(row.scheduled_at) : null,
    venue: row.venue || '',
    status: row.status,
    matchId: row.match_id || null,
    winnerTeamId: row.winner_team_id || null,
    resultText: row.result_text || '',
    bonusEligible: Boolean(row.bonus_eligible),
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

const CLASH_MESSAGE =
  'Two matches have the same team or ground at the same time. Change the start time, the gap or the ground.';

/** `Sat, 2 Jan, 10:00 am` in the tournament's own time zone. */
const whenText = (ms) =>
  new Intl.DateTimeFormat('en-IN', {
    weekday: 'short',
    day: 'numeric',
    month: 'short',
    hour: 'numeric',
    minute: '2-digit',
    hour12: true,
    timeZone: process.env.APP_TIME_ZONE || 'Asia/Kolkata',
  }).format(Number(ms));

const placeText = (fixture) =>
  [fixture.scheduled_at != null ? `on ${whenText(fixture.scheduled_at)}` : '', fixture.venue ? `at ${fixture.venue}` : '']
    .filter(Boolean)
    .join(' ');

export function registerFixtureRoutes(router, { store, requireAuth, audit, now, outbox = null, onPointsChanged = null }) {
  async function loadTournamentForManager(user, id, permission = 'manage_fixtures', orPermission = permission) {
    const tournament = await store.getTournament(String(id));
    if (!tournament) throw ApiError.notFound('Tournament not found');
    const access = await resolveTournamentAccess({ store, user, tournament });
    if (!hasTournamentPermission(access, permission) && !hasTournamentPermission(access, orPermission)) {
      throw ApiError.forbidden(
        permission === 'manage_rules'
          ? 'You do not have permission to manage tournament rules'
          : 'You do not have permission to manage fixtures',
      );
    }
    return tournament;
  }

  /**
   * Tells the captains of the given teams (all teams when null). `textFor`
   * returns { title, message } for one team. Sending happens in the background.
   */
  async function notifyTeams(tournament, eventType, { teamIds = null, category = 'tournaments', dedupe, textFor, payload = {} }) {
    if (!outbox) return 0;
    try {
      const regs = (await store.listTournamentRegistrations(tournament.id)).filter(
        (reg) => reg.status === 'approved' && reg.submitted_by && (!teamIds || teamIds.has(reg.team_id)),
      );
      const results = await Promise.all(
        regs.map((reg) =>
          outbox.enqueue({
            eventType,
            aggregateType: 'tournament',
            aggregateId: tournament.id,
            recipientUserId: reg.submitted_by,
            payload: { category, entityId: tournament.id, teamId: reg.team_id, ...payload, ...textFor(reg.team_id) },
            dedupeKey: `${eventType}:${dedupe}:${reg.id}`,
          }),
        ),
      );
      outbox.drain({ limit: 20 }).catch(() => {});
      return results.filter((result) => result.enqueued).length;
    } catch {
      return 0; // Notification failures never block fixtures.
    }
  }

  const matchText = (fixture, map) =>
    [fixture.team_a_id, fixture.team_b_id].map((id) => map.get(id)?.name || 'To be decided').join(' vs ');

  /**
   * Knockout: puts the winner (or nobody) into the next round. Returns false
   * when that next match has already started with someone else.
   */
  async function advanceWinner(fixture, winnerTeamId) {
    const stage = (await store.listTournamentStages(fixture.tournament_id)).find((s) => s.id === fixture.stage_id);
    if (stage?.format !== 'knockout') return true;
    const rows = (await store.listFixtures(fixture.tournament_id))
      .filter((row) => row.stage_id === fixture.stage_id)
      .sort((a, b) => Number(a.slot) - Number(b.slot));
    const next = knockoutNext(rows.length, rows.findIndex((row) => row.id === fixture.id));
    const target = next && rows[next.index];
    if (!target) return true;
    const current = next.side === 'a' ? target.team_a_id : target.team_b_id;
    if ((current ?? null) === (winnerTeamId ?? null)) return true;
    if (target.match_id || !['draft', 'scheduled'].includes(target.status)) return false;
    await store.updateFixture(target.id, {
      [next.side === 'a' ? 'teamAId' : 'teamBId']: winnerTeamId ?? null,
      updatedAt: now(),
    });
    return true;
  }

  /** Keeps a fixture in step with the match that is scored in the app. */
  async function matchChanged(matchId) {
    const [fixture, match] = await Promise.all([store.getFixtureByMatch(matchId), store.getMatch(matchId)]);
    if (!fixture || !match || !['live', 'completed', 'abandoned'].includes(match.status)) return;
    let winnerTeamId = null;
    if (match.status === 'completed') {
      const [innings, events] = await Promise.all([
        store.listInningsForMatches([matchId]),
        store.listEventsForMatches([matchId]),
      ]);
      const byInnings = {};
      for (const event of events) if (!event.voided_at) (byInnings[event.innings_id] ||= []).push(event);
      winnerTeamId = matchWinner(match, innings, byInnings);
    }
    await store.updateFixture(fixture.id, {
      status: match.status,
      winnerTeamId,
      resultText: match.status === 'live' ? '' : match.result_text || '',
      updatedAt: now(),
    });
    await advanceWinner(fixture, winnerTeamId);
    await notifyPoints(fixture.tournament_id);
  }

  async function matchRemoved(matchId) {
    const fixture = await store.getFixtureByMatch(matchId);
    if (!fixture) return;
    await store.updateFixture(fixture.id, {
      status: fixture.scheduled_at != null ? 'scheduled' : 'draft',
      winnerTeamId: null,
      resultText: '',
      matchId: null,
      updatedAt: now(),
    });
    await advanceWinner(fixture, null);
    await notifyPoints(fixture.tournament_id);
  }

  /**
   * Tells the overlays of this tournament's matches that the points table may
   * have changed, so they fetch it again. It never fails the caller.
   */
  async function notifyPoints(tournamentId) {
    if (typeof onPointsChanged !== 'function' || !tournamentId) return;
    try {
      const fixtures = await store.listFixtures(String(tournamentId));
      const matchIds = [...new Set(fixtures.map((f) => f.match_id).filter(Boolean))];
      if (matchIds.length) await onPointsChanged(matchIds);
    } catch (error) {
      console.error('[fixtures] could not refresh the points table:', error.message);
    }
  }

  async function pointsChangedForMatch(matchId) {
    const fixture = await store.getFixtureByMatch(String(matchId));
    if (fixture) await notifyPoints(fixture.tournament_id);
  }

  const safely = (run) => async (matchId) => {
    try {
      await run(matchId);
    } catch (error) {
      console.error('[fixtures] could not follow a match:', error.message);
    }
  };
  router.fixtureHooks = {
    changed: safely(matchChanged),
    removed: safely(matchRemoved),
    pointsChanged: safely(pointsChangedForMatch),
  };

  // Any saved change to a tournament's rules, stages or fixtures can move the
  // points table, so the overlays are told once the change has been saved.
  router.use('/tournaments/:id', (req, res, next) => {
    const saves = req.method !== 'GET' && req.method !== 'HEAD' && req.method !== 'OPTIONS';
    const path = String(req.path || '');
    if (saves && /^\/(rules|stages|fixtures)(\/|$)/.test(path) && !/\/(preview|remind)\/?$/.test(path)) {
      const tournamentId = req.params.id;
      res.on('finish', () => {
        if (res.statusCode >= 200 && res.statusCode < 300) notifyPoints(tournamentId);
      });
    }
    next();
  });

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
    const matchesPerDay =
      body.matchesPerDay != null
        ? validateInt(body.matchesPerDay, 'matchesPerDay', { min: 0, max: 50 })
        : 0;
    if (matchesPerDay && (matchesPerDay - 1) * intervalMinutes >= 24 * 60) {
      throw ApiError.validation('That many matches do not fit in one day. Reduce the gap or the matches per day.', {
        field: 'matchesPerDay',
      });
    }
    const venue = body.venue ? validateString(body.venue, 'venue', { min: 1, max: 120 }) : '';
    const roundPrefix = body.roundPrefix
      ? validateString(body.roundPrefix, 'roundPrefix', { min: 1, max: 24 })
      : 'Round';
    return { startAt, intervalMinutes, matchesPerDay, venue, roundPrefix };
  }

  /* -------------------------------------------------------------- rules */

  /** The league matches of a tournament and its points table for any rules. */
  async function loadLeague(tournamentId) {
    const [{ fixtures: all, teams }, rulesRow, stages] = await Promise.all([
      teamMapFor(tournamentId),
      store.getTournamentRules(tournamentId),
      store.listTournamentStages(tournamentId),
    ]);
    // Points are for league matches; a knockout decides itself.
    const knockout = new Set(stages.filter((s) => s.format === 'knockout').map((s) => s.id));
    // A final started from "Start a match" stands beside the league matches.
    const other = new Set(stages.filter((s) => s.format === 'manual' && s.name === OTHER_MATCHES).map((s) => s.id));
    const fixtures = all.filter(
      (f) => !knockout.has(f.stage_id) && (!other.has(f.stage_id) || roundGivesPoints(f.round)),
    );
    const matchIds = fixtures.map((f) => f.match_id).filter(Boolean);
    const matches = await Promise.all(matchIds.map((id) => store.getMatch(id)));
    const matchesById = {};
    for (const m of matches) if (m) matchesById[m.id] = m;
    const [innings, events, squads] = matchIds.length
      ? await Promise.all([
          store.listInningsForMatches(matchIds),
          store.listEventsForMatches(matchIds),
          store.countMatchPlayers(matchIds),
        ])
      : [[], [], []];
    const squadSizes = {};
    for (const row of squads) (squadSizes[row.match_id] ||= {})[row.team_id] = Number(row.players);
    const inningsByMatch = {};
    for (const inn of innings) (inningsByMatch[inn.match_id] ||= []).push(inn);
    const eventsByInnings = {};
    for (const ev of events) if (!ev.voided_at) (eventsByInnings[ev.innings_id] ||= []).push(ev);
    const teamList = teams.length
      ? teams
      : await store.listTeamsByIds([...new Set(fixtures.flatMap((f) => [f.team_a_id, f.team_b_id]).filter(Boolean))]);
    const rules = rulesRow || { ...DEFAULT_RULES, tournament_id: tournamentId };
    return {
      rules,
      table: (withRules = rules) =>
        computeStandings({
          teams: teamList,
          fixtures,
          matchesById,
          inningsByMatch,
          eventsByInnings,
          rules: withRules,
          squadSizes,
        }),
    };
  }

  const hasResults = (rows) => rows.some((row) => row.played > 0);

  /** The sent rules, with today's value for everything that was not sent. */
  function nextRules(body, current) {
    const points = (key, column) =>
      body[key] !== undefined ? validateInt(body[key], key, { min: 0, max: 10 }) : Number(current[column]);
    if (body.bonusEnabled !== undefined && typeof body.bonusEnabled !== 'boolean') {
      throw ApiError.validation('bonusEnabled must be true or false', { field: 'bonusEnabled' });
    }
    const order = body.tieBreakOrder ?? current.tie_break_order;
    if (!Array.isArray(order) || !order.length || order.some((k) => !TIE_BREAK_KEYS.has(k))) {
      throw ApiError.validation('tieBreakOrder must be a non-empty list of known tie-break keys', {
        field: 'tieBreakOrder',
      });
    }
    return {
      points_win: points('pointsWin', 'points_win'),
      points_tie: points('pointsTie', 'points_tie'),
      points_no_result: points('pointsNoResult', 'points_no_result'),
      points_loss: points('pointsLoss', 'points_loss'),
      bonus_enabled: body.bonusEnabled ?? Boolean(current.bonus_enabled),
      bonus_points: points('bonusPoints', 'bonus_points'),
      tie_break_order: order,
    };
  }

  /** Win, tie, no result, loss and bonus in short, for the audit log. */
  const auditRules = (r) =>
    [r.points_win, r.points_tie, r.points_no_result, r.points_loss, r.bonus_enabled ? r.bonus_points : 0].join('/');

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
      const tournament = await loadTournamentForManager(req.user, req.params.id, 'manage_rules');
      const league = await loadLeague(tournament.id);
      const body = req.body || {};
      const next = nextRules(body, league.rules);
      const expected = validateInt(body.expectedVersion, 'expectedVersion', { min: 0, max: 1_000_000 });
      const stale = () =>
        ApiError.conflict('RULES_CHANGED', 'Someone else changed the points rules. Check them and try again.');
      if (expected !== Number(league.rules.version || 0)) throw stale();
      // After the first result a change moves teams in the table, so it needs a reason.
      const locked = hasResults(league.table());
      if (locked && body.recalculate !== true) {
        throw ApiError.conflict(
          'RULES_LOCKED',
          'Matches have already been played. Recalculate the points table to change the rules.',
        );
      }
      const reason = locked ? validateString(body.reason, 'reason', { min: 3, max: 200 }) : null;
      const row = await store.upsertTournamentRules(
        { tournament_id: tournament.id, ...next, updated_at: now() },
        expected,
      );
      if (!row) throw stale();
      await audit(
        req,
        locked ? 'tournament.rules_recalculated' : 'tournament.rules_updated',
        'tournament',
        tournament.id,
        {
          version: row.version,
          ...(locked ? { reason } : {}),
          before: auditRules(league.rules),
          after: auditRules(row),
        },
      );
      res.json({ rules: publicRules(row), locked, rows: league.table(row) });
    }),
  );

  /** What the table would look like. Saves nothing; an empty body shows today's table. */
  router.post(
    '/tournaments/:id/rules/preview',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournamentForManager(req.user, req.params.id, 'manage_rules');
      const league = await loadLeague(tournament.id);
      const before = league.table();
      const was = new Map(before.map((row) => [row.teamId, row]));
      const rows = league.table({ ...league.rules, ...nextRules(req.body || {}, league.rules) });
      res.json({
        rules: publicRules(league.rules),
        locked: hasResults(before),
        rows: rows.map((row) => ({
          teamId: row.teamId,
          teamName: row.teamName,
          position: row.position,
          points: row.points,
          bonusPoints: row.bonusPoints,
          oldPosition: was.get(row.teamId).position,
          oldPoints: was.get(row.teamId).points,
        })),
      });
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
      const [{ map, fixtures }, stages] = await Promise.all([
        teamMapFor(tournament.id),
        store.listTournamentStages(tournament.id),
      ]);
      res.json({
        items: fixtures.map((f) => publicFixture(f, map)),
        stages: stages.map(publicStage),
      });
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
            round: fx.round == null ? 'Round 1' : String(fx.round).slice(0, 60),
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
          throw ApiError.conflict('SCHEDULE_CONFLICT', CLASH_MESSAGE, {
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
      const saved = await store.createFixtures(
        generated.map((fx) => ({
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
        })),
      );
      const { map } = await teamMapFor(tournament.id, seededTeams);
      await audit(req, 'tournament.fixtures_published', 'tournament', tournament.id, {
        stageId: stage.id,
        format,
        count: saved.length,
      });
      const games = saved.filter((fx) => fx.placeholder !== 'BYE');
      const gamesOf = (teamId) => games.filter((fx) => [fx.team_a_id, fx.team_b_id].includes(teamId));
      await notifyTeams(tournament, 'tournament.fixtures_published', {
        teamIds: new Set(seededTeams),
        dedupe: stage.id,
        payload: { stageId: stage.id, fixtureCount: games.length },
        textFor: (teamId) => {
          const own = gamesOf(teamId);
          const first = own[0];
          return {
            title: 'Match schedule published',
            message: first
              ? `${map.get(teamId)?.name || 'Your team'} has ${own.length} match${own.length === 1 ? '' : 'es'} in ${tournament.name}. First match: ${matchText(first, map)} ${placeText(first)}`.trim() + '.'
              : `The match schedule for ${tournament.name} is ready.`,
          };
        },
      });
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
      if (body.bonusEligible !== undefined) {
        if (typeof body.bonusEligible !== 'boolean') {
          throw ApiError.validation('bonusEligible must be true or false', { field: 'bonusEligible' });
        }
        await loadTournamentForManager(req.user, req.params.id, 'manage_rules');
        const [stages, match] = await Promise.all([
          store.listTournamentStages(tournament.id),
          fixture.match_id ? store.getMatch(fixture.match_id) : null,
        ]);
        if (stages.find((s) => s.id === fixture.stage_id)?.format === 'knockout' || !fixture.team_a_id || !fixture.team_b_id) {
          throw ApiError.conflict('BONUS_NOT_ALLOWED', 'Bonus points are only for league matches between two teams.');
        }
        if (!['draft', 'scheduled'].includes(fixture.status) || (match && match.status !== 'setup')) {
          throw ApiError.conflict('MATCH_STARTED', 'This match has already started, so its bonus cannot be changed.');
        }
        patch.bonusEligible = body.bonusEligible;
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
          throw ApiError.conflict('SCHEDULE_CONFLICT', CLASH_MESSAGE, {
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
      const moved =
        Number(updated.scheduled_at ?? 0) !== Number(fixture.scheduled_at ?? 0) || updated.venue !== fixture.venue;
      if (moved && updated.scheduled_at != null && fixture.scheduled_at != null) {
        await notifyTeams(tournament, 'tournament.fixture_changed', {
          teamIds: new Set([updated.team_a_id, updated.team_b_id].filter(Boolean)),
          dedupe: `${fixture.id}:${updated.updated_at}`,
          textFor: () => ({
            title: 'Match details changed',
            message: `${matchText(updated, map)} is now ${placeText(updated)}.`,
          }),
        });
      }
      res.json({ fixture: publicFixture(updated, map) });
    }),
  );

  /** Removes a draw that was made by mistake, as long as nobody has played. */
  router.delete(
    '/tournaments/:id/stages/:stageId',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournamentForManager(req.user, req.params.id);
      const [stages, fixtures] = await Promise.all([
        store.listTournamentStages(tournament.id),
        store.listFixtures(tournament.id),
      ]);
      const stage = stages.find((s) => s.id === String(req.params.stageId));
      if (!stage) throw ApiError.notFound('Schedule not found');
      const started = fixtures.some(
        (fx) => fx.stage_id === stage.id && ['live', 'completed', 'abandoned'].includes(fx.status),
      );
      if (started) {
        throw ApiError.conflict(
          'SCHEDULE_STARTED',
          'Matches from this schedule have already been played, so it cannot be deleted.',
        );
      }
      await store.deleteTournamentStage(stage.id);
      await audit(req, 'tournament.stage_deleted', 'tournament', tournament.id, { stageId: stage.id });
      res.json({ ok: true });
    }),
  );

  router.post(
    '/tournaments/:id/fixtures/:fixtureId/match',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournamentForManager(req.user, req.params.id, 'manage_fixtures', 'score_matches');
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
      const overs = req.body?.overs !== undefined ? validateInt(req.body.overs, 'overs', { min: 1, max: 999 }) : 20;
      const created = await createLinkedMatch(req, tournament, fixture, overs);
      res.status(201).json({ ...created, linked: false });
    }),
  );

  /** A new match for this fixture, scored in the app; its result counts in the table. */
  async function createLinkedMatch(req, tournament, fixture, overs) {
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
      // A tournament with several grounds keeps them as "A | B": use the first.
      venue: fixture.venue || String(tournament.ground || '').split('|')[0].trim(),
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
    return { match: publicMatch(match, { teamA, teamB }), fixture: publicFixture(updatedFixture, map) };
  }

  /**
   * A match started from "Start a match" inside a tournament. It gets its own
   * fixture in an "Other matches" stage, so its result counts in the points
   * table like a scheduled one. Only people who manage the fixtures may add one.
   */
  router.post(
    '/tournaments/:id/matches',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournamentForManager(req.user, req.params.id, 'manage_fixtures');
      const body = req.body || {};
      const teamAId = validateString(body.teamAId, 'teamAId', { min: 1, max: 80 });
      const teamBId = validateString(body.teamBId, 'teamBId', { min: 1, max: 80 });
      if (teamAId === teamBId) {
        throw ApiError.validation('Choose two different teams', { field: 'teamBId' });
      }
      const teams = await store.listTeamsByIds([teamAId, teamBId]);
      if (teams.length !== 2) throw ApiError.validation('One or more teams do not exist', { field: 'teamAId' });
      const overs = body.overs !== undefined ? validateInt(body.overs, 'overs', { min: 1, max: 999 }) : 20;
      const venue = body.venue ? validateString(body.venue, 'venue', { min: 1, max: 160 }) : '';
      // The round the organiser chose for it, such as "Semi Final".
      const round = body.round ? validateString(body.round, 'round', { min: 1, max: 60 }) : '';
      const timestamp = now();

      const stages = await store.listTournamentStages(tournament.id);
      let stage = stages.find((s) => s.format === 'manual' && s.name === OTHER_MATCHES);
      if (!stage) {
        stage = await store.createTournamentStage({
          id: rid('stg'),
          tournament_id: tournament.id,
          seq: stages.length + 1,
          name: OTHER_MATCHES,
          format: 'manual',
          round_name: '',
          published: true,
          config: {},
          created_at: timestamp,
        });
      }
      const existing = await store.listFixtures(tournament.id);
      const fixture = await store.createFixture({
        id: rid('fx'),
        tournament_id: tournament.id,
        stage_id: stage.id,
        round,
        slot: existing.filter((f) => f.stage_id === stage.id).length + 1,
        team_a_id: teamAId,
        team_b_id: teamBId,
        scheduled_at: timestamp,
        venue,
        status: 'scheduled',
        created_at: timestamp,
      });
      const created = await createLinkedMatch(req, tournament, fixture, overs);
      res.status(201).json(created);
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
      if (status === 'completed' && !winnerTeamId) {
        const stages = await store.listTournamentStages(tournament.id);
        if (stages.find((s) => s.id === fixture.stage_id)?.format === 'knockout') {
          throw ApiError.validation('Choose the winning team. A knockout match cannot end in a tie.', {
            field: 'winnerTeamId',
          });
        }
      }
      if (!(await advanceWinner(fixture, winnerTeamId))) {
        throw ApiError.conflict(
          'NEXT_MATCH_STARTED',
          'The next round has already started, so this result cannot be changed.',
        );
      }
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
      const { map } = await teamMapFor(tournament.id);
      const notified = await notifyTeams(tournament, 'match.reminder_due', {
        teamIds: teams,
        category: 'matches',
        // A new time or ground may be reminded again.
        dedupe: `${fixture.id}:${fixture.scheduled_at ?? ''}:${fixture.venue}`,
        payload: { fixtureId: fixture.id, matchId: fixture.match_id || null },
        textFor: () => ({
          title: 'Match reminder',
          message: `${matchText(fixture, map)} ${placeText(fixture)}`.trim() + '.',
        }),
      });
      await audit(req, 'tournament.fixture_reminder_sent', 'tournament', tournament.id, {
        fixtureId: fixture.id,
        notified,
      });
      res.json({ ok: true, fixtureId: fixture.id, notified });
    }),
  );

  /* ---------------------------------------------------------- standings */

  /**
   * The points table of the tournament this match belongs to, for the live
   * overlay. A match outside a published tournament gets an empty table.
   */
  router.get(
    '/matches/:id/points-table',
    asyncRoute(async (req, res) => {
      res.set('Cache-Control', 'no-store');
      const empty = { tournamentId: null, tournamentName: '', computedAt: now(), rows: [] };
      const fixture = await store.getFixtureByMatch(String(req.params.id));
      if (!fixture?.tournament_id) return res.json(empty);
      const tournament = await store.getTournament(String(fixture.tournament_id));
      if (!tournament || tournament.state === 'draft') return res.json(empty);
      const league = await loadLeague(tournament.id);
      const rows = league.table().map((row) => ({
        position: row.position,
        teamId: row.teamId,
        teamName: row.teamName,
        shortName: row.shortName,
        played: row.played,
        won: row.won,
        lost: row.lost,
        tied: row.tied,
        noResult: row.noResult,
        points: row.points,
        nrr: row.nrr,
        nrrText: row.nrrText,
      }));
      res.json({ tournamentId: tournament.id, tournamentName: tournament.name || '', computedAt: now(), rows });
    }),
  );

  router.get(
    '/tournaments/:id/standings',
    asyncRoute(async (req, res) => {
      const tournament = await loadPublicTournament(req.params.id);
      const league = await loadLeague(tournament.id);
      const rows = league.table();
      const computedAt = now();
      await store.saveStandingsSnapshot(tournament.id, rows, computedAt);
      res.json({ tournamentId: tournament.id, rules: publicRules(league.rules), computedAt, rows });
    }),
  );
}
