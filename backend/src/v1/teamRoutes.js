import { randomBytes } from 'node:crypto';
import {
  ApiError,
  asyncRoute,
  parseLimit,
  sha256,
  validateInt,
  validateString,
} from './http.js';
import { isAdmin } from './policy.js';
import {
  managerTeam,
  managerTournament,
  publicTeam,
  publicTournament,
} from './projections.js';
import { maskPhone } from '../security/crypto.js';
import { normalizePhoneE164 } from './otp.js';

const rid = (prefix) => `${prefix}_${randomBytes(10).toString('hex')}`;
const INVITE_ROLES = new Set(['captain', 'manager', 'player']);
const ASSIGNABLE_ROLES = new Set(['captain', 'manager', 'player']);
const REG_STATUSES = new Set(['submitted', 'approved', 'rejected', 'waitlisted', 'withdrawn']);
const FEE_STATUSES = new Set(['unpaid', 'paid', 'waived', 'not_required']);

function publicInvitation(row, nowMs) {
  let status = 'pending';
  if (row.revoked_at) status = 'revoked';
  else if (row.accepted_at) status = 'accepted';
  else if (Number(row.expires_at) <= nowMs) status = 'expired';
  return {
    id: row.id,
    teamId: row.team_id,
    role: row.role,
    phoneMasked: row.phone_e164 ? maskPhone(row.phone_e164) : null,
    status,
    expiresAt: Number(row.expires_at),
    createdAt: Number(row.created_at),
    acceptedAt: row.accepted_at ? Number(row.accepted_at) : null,
    revokedAt: row.revoked_at ? Number(row.revoked_at) : null,
  };
}

function publicMembership(row) {
  return {
    id: row.id,
    teamId: row.team_id,
    userId: row.user_id || null,
    name: row.user_name || '',
    username: row.user_username || '',
    avatarUrl: row.user_avatar || '',
    role: row.role,
    state: row.state,
    createdAt: Number(row.created_at),
    updatedAt: Number(row.updated_at),
  };
}

function publicRoster(rows) {
  return (rows || []).map((r) => ({
    playerId: r.player_id,
    name: r.name || '',
    role: r.role || '',
    battingOrder: Number(r.batting_order || 0),
  }));
}

function publicRegistration(row, roster = []) {
  return {
    id: row.id,
    tournamentId: row.tournament_id,
    teamId: row.team_id,
    team: row.team_name
      ? { id: row.team_id, name: row.team_name, shortName: row.team_short_name || '' }
      : null,
    status: row.status,
    feeStatus: row.fee_status,
    note: row.note || '',
    roster: publicRoster(roster),
    createdAt: Number(row.created_at),
    updatedAt: Number(row.updated_at),
    reviewedAt: row.reviewed_at ? Number(row.reviewed_at) : null,
  };
}

/**
 * Phase 4/5 routes: team memberships + invitations and tournament
 * publishing/registration workflows. Registered on the v1 router with the
 * shared store, auth middleware and audit helper.
 */
export function registerTeamAndTournamentRoutes(
  router,
  { store, requireAuth, audit, now, secret, env = process.env, outbox = null },
) {
  const publicBase = String(env.PUBLIC_BASE_URL || 'https://ticker.acticossportsandevents.com').replace(/\/+$/, '');
  void secret;

  async function notifyRegistration(tournament, registration, status, extra = {}) {
    if (!outbox) return;
    const recipient =
      status === 'submitted'
        ? tournament.owner_user_id || tournament.created_by
        : registration.submitted_by;
    if (!recipient) return;
    try {
      await outbox.enqueue({
        eventType: `tournament.registration_${status}`,
        aggregateType: 'tournament',
        aggregateId: tournament.id,
        recipientUserId: recipient,
        payload: {
          category: 'tournaments',
          entityId: tournament.id,
          registrationId: registration.id,
          teamId: registration.team_id,
          status,
          ...extra,
        },
        dedupeKey: `tournament.registration_${status}:${registration.id}`,
      });
      await outbox.drain({ limit: 10 });
    } catch {
      // Notification failures never block registration operations.
    }
  }

  async function teamRole(user, team) {
    if (!user?.sub || !team) return null;
    if (isAdmin(user)) return 'admin';
    if (team.owner_user_id && team.owner_user_id === user.sub) return 'owner';
    const membership = await store.findActiveTeamMembership(team.id, user.sub);
    return membership && ['owner', 'captain', 'manager'].includes(membership.role)
      ? membership.role
      : null;
  }

  const canManageTournamentRow = (user, row) =>
    Boolean(row) &&
    (isAdmin(user) ||
      (row.owner_user_id && row.owner_user_id === user.sub) ||
      (row.created_by && row.created_by === user.sub));

  async function requireTournamentManager(user, id) {
    const row = await store.getTournament(String(id));
    if (!row) throw ApiError.notFound('Tournament not found');
    if (!canManageTournamentRow(user, row)) {
      throw ApiError.forbidden('Only the tournament organiser can do this');
    }
    return row;
  }

  /* --------------------------------------------------------- team members */

  router.get(
    '/teams/:id/members',
    requireAuth,
    asyncRoute(async (req, res) => {
      const team = await store.getTeam(String(req.params.id));
      if (!team) throw ApiError.notFound('Team not found');
      const role = await teamRole(req.user, team);
      if (!role) throw ApiError.forbidden('Only team staff can view members');
      const rows = await store.listTeamMemberships(team.id);
      res.json({ items: rows.map(publicMembership) });
    }),
  );

  router.post(
    '/teams/:id/players',
    requireAuth,
    asyncRoute(async (req, res) => {
      const team = await store.getTeam(String(req.params.id));
      if (!team) throw ApiError.notFound('Team not found');
      const role = await teamRole(req.user, team);
      if (!role) throw ApiError.forbidden('Only team staff can add players');
      if (typeof store.createPlayer !== 'function') throw ApiError.unavailable('Players are not available');
      const name = validateString(req.body?.name, 'name', { min: 1, max: 80 });
      const playerRole = req.body?.role
        ? validateString(req.body.role, 'role', { min: 2, max: 24 }).toLowerCase()
        : 'batter';
      const row = await store.createPlayer({
        id: rid('pl'),
        name,
        team_id: team.id,
        role: playerRole,
        created_at: now(),
      });
      await audit(req, 'team.player_added', 'team', team.id, { playerId: row.id });
      res.status(201).json({
        player: { id: row.id, name: row.name, role: row.role, teamId: row.team_id },
      });
    }),
  );

  router.post(
    '/teams/:id/invitations',
    requireAuth,
    asyncRoute(async (req, res) => {
      const team = await store.getTeam(String(req.params.id));
      if (!team) throw ApiError.notFound('Team not found');
      const role = await teamRole(req.user, team);
      if (!role) throw ApiError.forbidden('Only team staff can invite members');
      const body = req.body || {};
      const inviteRole = String(body.role || 'player').toLowerCase();
      if (!INVITE_ROLES.has(inviteRole)) {
        throw ApiError.validation('role must be captain, manager or player', { field: 'role' });
      }
      let phone = null;
      if (body.phone) {
        phone = normalizePhoneE164(body.phone, env.WHATSAPP_COUNTRY_CODE || '91');
        if (!phone) throw ApiError.validation('Enter a valid phone number', { field: 'phone' });
      }
      const expiresInDays = validateInt(body.expiresInDays ?? 7, 'expiresInDays', { min: 1, max: 30 });
      const timestamp = now();
      const token = randomBytes(24).toString('base64url');
      const expiresAt = timestamp + expiresInDays * 24 * 60 * 60 * 1000;
      const row = await store.createTeamInvitation({
        id: rid('inv'),
        team_id: team.id,
        phone_e164: phone,
        role: inviteRole,
        token_hash: sha256(token),
        invited_by: req.user.sub,
        expires_at: expiresAt,
        created_at: timestamp,
      });
      await audit(req, 'team.invitation_created', 'team', team.id, {
        invitationId: row.id,
        role: inviteRole,
      });
      res.status(201).json({
        invitation: {
          ...publicInvitation(row, timestamp),
          token,
          inviteUrl: `${publicBase}/invite/${token}`,
        },
      });
    }),
  );

  router.get(
    '/teams/:id/invitations',
    requireAuth,
    asyncRoute(async (req, res) => {
      const team = await store.getTeam(String(req.params.id));
      if (!team) throw ApiError.notFound('Team not found');
      const role = await teamRole(req.user, team);
      if (!role) throw ApiError.forbidden('Only team staff can view invitations');
      const rows = await store.listTeamInvitations(team.id);
      const timestamp = now();
      res.json({ items: rows.map((row) => publicInvitation(row, timestamp)) });
    }),
  );

  router.delete(
    '/invitations/:id',
    requireAuth,
    asyncRoute(async (req, res) => {
      const invitation = await store.getTeamInvitation(String(req.params.id));
      if (!invitation) throw ApiError.notFound('Invitation not found');
      const team = await store.getTeam(invitation.team_id);
      const role = await teamRole(req.user, team);
      if (!role) throw ApiError.forbidden('Only team staff can revoke invitations');
      const ok = await store.revokeTeamInvitation(invitation.id, invitation.team_id, now());
      if (!ok) throw ApiError.conflict('INVITE_NOT_REVOCABLE', 'Invitation is already accepted or revoked');
      await audit(req, 'team.invitation_revoked', 'team', invitation.team_id, {
        invitationId: invitation.id,
      });
      res.json({ ok: true });
    }),
  );

  router.post(
    '/invitations/:token/accept',
    requireAuth,
    asyncRoute(async (req, res) => {
      const token = String(req.params.token || '');
      if (token.length < 16) throw ApiError.notFound('Invitation not found');
      const invitation = await store.findInvitationByTokenHash(sha256(token));
      if (!invitation) throw ApiError.notFound('Invitation not found');
      const timestamp = now();
      if (invitation.revoked_at) {
        throw new ApiError(409, 'INVITE_INVALID', 'This invitation is no longer valid');
      }
      if (invitation.accepted_at) {
        throw new ApiError(409, 'INVITE_ALREADY_USED', 'This invitation has already been used');
      }
      if (Number(invitation.expires_at) <= timestamp) {
        throw new ApiError(410, 'INVITE_EXPIRED', 'This invitation has expired');
      }
      const team = await store.getTeam(invitation.team_id);
      if (!team) throw ApiError.notFound('Team not found');
      const accepted = await store.acceptTeamInvitation(invitation.id, {
        membershipId: rid('tmem'),
        userId: req.user.sub,
        timestamp,
      });
      if (!accepted) {
        throw new ApiError(409, 'INVITE_INVALID', 'This invitation is no longer valid');
      }
      await audit(req, 'team.invitation_accepted', 'team', team.id, {
        invitationId: invitation.id,
        role: accepted.membership.role,
      });
      res.json({
        team: publicTeam(team),
        membership: {
          id: accepted.membership.id,
          role: accepted.membership.role,
          state: accepted.membership.state,
        },
        alreadyMember: accepted.alreadyMember,
      });
    }),
  );

  router.patch(
    '/teams/:id/members/:membershipId',
    requireAuth,
    asyncRoute(async (req, res) => {
      const team = await store.getTeam(String(req.params.id));
      if (!team) throw ApiError.notFound('Team not found');
      const role = await teamRole(req.user, team);
      if (!role) throw ApiError.forbidden('Only team staff can change members');
      const target = await store.getTeamMembership(String(req.params.membershipId));
      if (!target || target.team_id !== team.id) throw ApiError.notFound('Member not found');
      if (target.role === 'owner') {
        throw ApiError.conflict('OWNER_IMMUTABLE', 'Transfer ownership instead of editing the owner membership');
      }
      const body = req.body || {};
      const patch = {};
      if (body.role !== undefined) {
        const nextRole = String(body.role).toLowerCase();
        if (!ASSIGNABLE_ROLES.has(nextRole)) {
          throw ApiError.validation('role must be captain, manager or player', { field: 'role' });
        }
        patch.role = nextRole;
      }
      if (body.state !== undefined) {
        const nextState = String(body.state).toLowerCase();
        if (!['active', 'removed'].includes(nextState)) {
          throw ApiError.validation('state must be active or removed', { field: 'state' });
        }
        patch.state = nextState;
        if (nextState === 'removed') patch.left_at = now();
      }
      if (!Object.keys(patch).length) return res.json({ member: publicMembership(target) });
      patch.updated_at = now();
      const updated = await store.updateTeamMembership(target.id, patch);
      await audit(req, 'team.member_updated', 'team', team.id, {
        membershipId: target.id,
        fields: Object.keys(patch).filter((k) => k !== 'updated_at' && k !== 'left_at'),
        state: updated.state,
      });
      res.json({ member: publicMembership(updated) });
    }),
  );

  /* --------------------------------------------------------- tournaments */

  router.get(
    '/me/tournaments',
    requireAuth,
    asyncRoute(async (req, res) => {
      const rows = await store.listTournaments(50, false);
      const mine = rows.filter((row) => canManageTournamentRow(req.user, row));
      res.json({ items: mine.map((row) => managerTournament(row, { matchCount: Number(row.match_count || 0) })) });
    }),
  );

  router.post(
    '/tournaments',
    requireAuth,
    asyncRoute(async (req, res) => {
      const body = req.body || {};
      const name = validateString(body.name, 'name', { min: 3, max: 80 });
      const timestamp = now();
      const row = await store.createTournament({
        id: rid('tr'),
        name,
        city: body.city ? validateString(body.city, 'city', { min: 1, max: 80 }) : '',
        ground: body.ground ? validateString(body.ground, 'ground', { min: 1, max: 120 }) : '',
        organiser_name: body.organiserName ? validateString(body.organiserName, 'organiserName', { min: 1, max: 80 }) : '',
        organiser_number: body.organiserNumber ? validateString(body.organiserNumber, 'organiserNumber', { min: 5, max: 20 }) : '',
        organiser_email: body.organiserEmail ? validateString(body.organiserEmail, 'organiserEmail', { min: 3, max: 120 }) : '',
        start_date: body.startDate != null ? validateInt(body.startDate, 'startDate', { min: 0, max: 4_000_000_000_000 }) : null,
        end_date: body.endDate != null ? validateInt(body.endDate, 'endDate', { min: 0, max: 4_000_000_000_000 }) : null,
        category: body.category ? validateString(body.category, 'category', { min: 2, max: 40 }).toUpperCase() : 'OPEN',
        ball_type: body.ballType ? validateString(body.ballType, 'ballType', { min: 1, max: 40 }) : 'Tennis',
        pitch_type: body.pitchType ? validateString(body.pitchType, 'pitchType', { min: 1, max: 40 }) : 'Turf',
        team_target: body.teamTarget != null ? validateInt(body.teamTarget, 'teamTarget', { min: 0, max: 256 }) : 0,
        capacity: body.capacity != null ? validateInt(body.capacity, 'capacity', { min: 0, max: 256 }) : 0,
        needs_officials: Boolean(body.needsOfficials),
        banner_url: body.bannerUrl ? validateString(body.bannerUrl, 'bannerUrl', { min: 1, max: 500 }) : '',
        logo_url: body.logoUrl ? validateString(body.logoUrl, 'logoUrl', { min: 1, max: 500 }) : '',
        created_by: req.user.sub,
        owner_user_id: req.user.sub,
        state: 'draft',
        registration_state: 'closed',
        created_at: timestamp,
      });
      await audit(req, 'tournament.created', 'tournament', row.id, { name: row.name });
      res.status(201).json({ tournament: managerTournament(row) });
    }),
  );

  router.post(
    '/tournaments/:id/publish',
    requireAuth,
    asyncRoute(async (req, res) => {
      const row = await requireTournamentManager(req.user, req.params.id);
      if (row.state === 'cancelled') {
        throw ApiError.conflict('INVALID_STATE', 'A cancelled tournament cannot be published');
      }
      if (row.state === 'draft') {
        const updated = await store.updateTournament(row.id, { state: 'published' });
        await audit(req, 'tournament.published', 'tournament', row.id);
        return res.json({ tournament: managerTournament(updated) });
      }
      res.json({ tournament: managerTournament(row) });
    }),
  );

  router.post(
    '/tournaments/:id/registration/open',
    requireAuth,
    asyncRoute(async (req, res) => {
      const row = await requireTournamentManager(req.user, req.params.id);
      if (!['published', 'in_progress'].includes(row.state)) {
        throw ApiError.conflict('TOURNAMENT_NOT_PUBLISHED', 'Publish the tournament before opening registration');
      }
      const updated = await store.updateTournament(row.id, { registrationState: 'open' });
      await audit(req, 'tournament.registration_opened', 'tournament', row.id);
      res.json({ tournament: managerTournament(updated) });
    }),
  );

  router.post(
    '/tournaments/:id/registration/close',
    requireAuth,
    asyncRoute(async (req, res) => {
      const row = await requireTournamentManager(req.user, req.params.id);
      const updated = await store.updateTournament(row.id, { registrationState: 'closed' });
      await audit(req, 'tournament.registration_closed', 'tournament', row.id);
      res.json({ tournament: managerTournament(updated) });
    }),
  );

  router.post(
    '/tournaments/:id/registrations',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await store.getTournament(String(req.params.id));
      if (!tournament || tournament.state === 'draft') throw ApiError.notFound('Tournament not found');
      if (!['published', 'in_progress'].includes(tournament.state)) {
        throw ApiError.conflict('REGISTRATION_CLOSED', 'Registration is not open for this tournament');
      }
      if (tournament.registration_state !== 'open') {
        throw ApiError.conflict('REGISTRATION_CLOSED', 'Registration is not open for this tournament');
      }
      const body = req.body || {};
      const teamId = body.teamId ? String(body.teamId) : '';
      if (!teamId) throw ApiError.validation('teamId is required', { field: 'teamId' });
      const team = await store.getTeam(teamId);
      if (!team) throw ApiError.notFound('Team not found');
      const role = await teamRole(req.user, team);
      if (!role) throw ApiError.forbidden('Only team staff can register this team');

      let roster;
      if (Array.isArray(body.playerIds) && body.playerIds.length) {
        roster = [...new Set(body.playerIds.map((id) => String(id)))];
      } else {
        roster = (await store.listPlayersByTeam(team.id)).map((p) => p.id);
      }
      if (roster.length < 2) {
        throw ApiError.validation('Select at least 2 players for the squad', { field: 'playerIds' });
      }
      if (roster.length > 30) {
        throw ApiError.validation('A squad can have at most 30 players', { field: 'playerIds' });
      }
      const players = await store.getPlayersByIds(roster);
      if (players.length !== roster.length || players.some((p) => p.team_id !== team.id)) {
        throw ApiError.validation('Every squad player must belong to the registering team', {
          field: 'playerIds',
        });
      }
      const existing = await store.findActiveTournamentRegistration(tournament.id, team.id);
      if (existing) {
        throw ApiError.conflict('ALREADY_REGISTERED', 'This team already has an active registration');
      }
      const timestamp = now();
      let row;
      try {
        row = await store.createTournamentRegistration(
          {
            id: rid('reg'),
            tournament_id: tournament.id,
            team_id: team.id,
            submitted_by: req.user.sub,
            status: 'submitted',
            fee_status: 'unpaid',
            note: '',
            created_at: timestamp,
          },
          roster,
        );
      } catch (err) {
        if (err?.code === 'ALREADY_REGISTERED') {
          throw ApiError.conflict('ALREADY_REGISTERED', 'This team already has an active registration');
        }
        throw err;
      }
      const rosterRows = await store.listRegistrationRoster(row.id);
      await audit(req, 'tournament.registration_submitted', 'tournament', tournament.id, {
        registrationId: row.id,
        teamId: team.id,
      });
      await notifyRegistration(tournament, row, 'submitted', { teamName: team.name });
      res.status(201).json({
        registration: publicRegistration({ ...row, team_name: team.name, team_short_name: team.short_name }, rosterRows),
      });
    }),
  );

  router.get(
    '/tournaments/:id/registrations',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await requireTournamentManager(req.user, req.params.id);
      const rows = await store.listTournamentRegistrations(tournament.id);
      const items = [];
      for (const row of rows) {
        const roster = await store.listRegistrationRoster(row.id);
        items.push(publicRegistration(row, roster));
      }
      res.json({ items });
    }),
  );

  router.patch(
    '/tournaments/:id/registrations/:registrationId',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await requireTournamentManager(req.user, req.params.id);
      const reg = await store.getTournamentRegistration(String(req.params.registrationId));
      if (!reg || reg.tournament_id !== tournament.id) {
        throw ApiError.notFound('Registration not found');
      }
      const body = req.body || {};
      const timestamp = now();
      let status = body.status !== undefined ? String(body.status).toLowerCase() : null;
      if (status && !REG_STATUSES.has(status)) {
        throw ApiError.validation('Invalid registration status', { field: 'status' });
      }
      if (status === 'submitted' || status === 'withdrawn') {
        throw ApiError.validation('Organisers can approve, reject or waitlist a registration', {
          field: 'status',
        });
      }
      const feeStatus = body.feeStatus !== undefined ? String(body.feeStatus).toLowerCase() : null;
      if (feeStatus && !FEE_STATUSES.has(feeStatus)) {
        throw ApiError.validation('Invalid fee status', { field: 'feeStatus' });
      }
      const note = body.note !== undefined ? String(body.note).slice(0, 500) : null;

      let updated;
      if (status === 'approved') {
        const approved = await store.approveTournamentRegistration(tournament.id, reg.id, {
          reviewerId: req.user.sub,
          timestamp,
        });
        if (approved.full) {
          throw ApiError.conflict('CAPACITY_FULL', 'Tournament capacity is full', {
            capacity: approved.capacity,
            approved: approved.approved,
          });
        }
        if (approved.error === 'NOT_REVIEWABLE') {
          throw ApiError.conflict('NOT_REVIEWABLE', 'Only submitted or waitlisted registrations can be approved');
        }
        if (approved.error === 'REGISTRATION_NOT_FOUND') throw ApiError.notFound('Registration not found');
        if (approved.error) throw ApiError.conflict(approved.error, 'Registration cannot be approved');
        updated = await store.setRegistrationStatus(reg.id, {
          status: 'approved',
          feeStatus,
          note,
          timestamp,
        });
        await audit(req, 'tournament.registration_approved', 'tournament', tournament.id, {
          registrationId: reg.id,
          teamId: reg.team_id,
        });
      } else if (status === 'rejected' || status === 'waitlisted') {
        if (['withdrawn', 'rejected'].includes(reg.status)) {
          throw ApiError.conflict('NOT_REVIEWABLE', `Registration is already ${reg.status}`);
        }
        if (status === 'waitlisted' && reg.status === 'approved') {
          throw ApiError.conflict('NOT_REVIEWABLE', 'An approved registration cannot be waitlisted');
        }
        updated = await store.setRegistrationStatus(reg.id, {
          status,
          feeStatus,
          note,
          reviewedBy: req.user.sub,
          timestamp,
        });
        await audit(req, `tournament.registration_${status}`, 'tournament', tournament.id, {
          registrationId: reg.id,
          teamId: reg.team_id,
        });
      } else {
        if (feeStatus === null && note === null) {
          throw ApiError.validation('No changes provided', { field: 'status' });
        }
        updated = await store.setRegistrationStatus(reg.id, {
          status: reg.status,
          feeStatus,
          note,
          timestamp,
        });
        await audit(req, 'tournament.registration_updated', 'tournament', tournament.id, {
          registrationId: reg.id,
        });
      }
      if (['approved', 'rejected', 'waitlisted'].includes(status)) {
        await notifyRegistration(tournament, reg, status, { note: note || '' });
      }
      const team = await store.getTeam(reg.team_id);
      const roster = await store.listRegistrationRoster(reg.id);
      res.json({
        registration: publicRegistration(
          { ...updated, team_name: team?.name || '', team_short_name: team?.short_name || '' },
          roster,
        ),
      });
    }),
  );

  router.post(
    '/registrations/:id/withdraw',
    requireAuth,
    asyncRoute(async (req, res) => {
      const reg = await store.getTournamentRegistration(String(req.params.id));
      if (!reg) throw ApiError.notFound('Registration not found');
      const team = await store.getTeam(reg.team_id);
      const role = await teamRole(req.user, team);
      const tournament = await store.getTournament(reg.tournament_id);
      if (!role && !canManageTournamentRow(req.user, tournament)) {
        throw ApiError.forbidden('Only team staff or the organiser can withdraw this registration');
      }
      if (reg.status === 'withdrawn') return res.json({ registration: publicRegistration(reg) });
      if (reg.status === 'rejected') {
        throw ApiError.conflict('NOT_WITHDRAWABLE', 'A rejected registration cannot be withdrawn');
      }
      const updated = await store.setRegistrationStatus(reg.id, {
        status: 'withdrawn',
        timestamp: now(),
      });
      await audit(req, 'tournament.registration_withdrawn', 'tournament', reg.tournament_id, {
        registrationId: reg.id,
      });
      const roster = await store.listRegistrationRoster(reg.id);
      res.json({ registration: publicRegistration(updated, roster) });
    }),
  );

  return { teamRole };
}
