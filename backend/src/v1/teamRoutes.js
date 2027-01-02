import { randomBytes } from 'node:crypto';
import {
  ApiError,
  asyncRoute,
  clientId,
  parseLimit,
  sha256,
  validateInt,
  validateString,
} from './http.js';
import { isAdmin } from './policy.js';
import { assertFreeForTournament, requireTeamStaff, teamStaffRole } from './teamAccess.js';
import {
  managerTeam,
  managerTournament,
  publicTeam,
  publicTournament,
} from './projections.js';
import { maskPhone } from '../security/crypto.js';
import { normalizePhoneE164 } from './otp.js';
import {
  afterPlayerJoined,
  assertPlayerLinked,
  isPlayerRegistered,
  missingPlayers,
  playersPending,
} from './registrationWaitlist.js';
import {
  accessProjection,
  hasTournamentPermission,
  publicApprovedTeam,
  resolveTournamentAccess,
} from './tournamentAccess.js';

const rid = (prefix) => `${prefix}_${randomBytes(10).toString('hex')}`;
/** Player roles as the app writes them. */
const PLAYER_ROLES = ['batter', 'bowler', 'allRounder', 'wicketKeeper'];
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
    registered: isPlayerRegistered(r),
    avatarUrl: r.linked_avatar || '',
    username: r.linked_username || '',
    userId: r.linked_user_id || null,
  }));
}

function publicRegistration(row, roster = [], extra = {}) {
  return {
    id: row.id,
    tournamentId: row.tournament_id,
    teamId: row.team_id,
    team: row.team_name
      ? {
          id: row.team_id,
          name: row.team_name,
          shortName: row.team_short_name || '',
          city: row.team_city || '',
          color: Number(row.team_color ?? 0),
          logoUrl: row.team_logo || '',
          captainPlayerId: row.team_captain || null,
        }
      : null,
    status: row.status,
    feeStatus: row.fee_status,
    note: row.note || '',
    roster: publicRoster(roster),
    playersRequired: Boolean(row.players_required),
    waitReason: row.wait_reason || '',
    registeredCount: (roster || []).filter(isPlayerRegistered).length,
    completedAt: row.completed_at ? Number(row.completed_at) : null,
    createdAt: Number(row.created_at),
    updatedAt: Number(row.updated_at),
    reviewedAt: row.reviewed_at ? Number(row.reviewed_at) : null,
    ...extra,
  };
}

/**
 * Phase 4/5 routes: team memberships + invitations and tournament
 * publishing/registration workflows. Registered on the v1 router with the
 * shared store, auth middleware and audit helper.
 */
export function registerTeamAndTournamentRoutes(
  router,
  { store, requireAuth, audit, now, secret, env = process.env, outbox = null, waitlist },
) {
  const publicBase = String(env.PUBLIC_BASE_URL || 'https://ticker.acticossportsandevents.com').replace(/\/+$/, '');
  void secret;

  const notifyRegistration = (tournament, registration, status, extra = {}) =>
    waitlist.notify(status, tournament, registration, extra);

  const teamRole = (user, team) => teamStaffRole({ store, user, team });

  const canManageTournamentRow = (user, row) =>
    Boolean(row) &&
    (isAdmin(user) ||
      (row.owner_user_id && row.owner_user_id === user.sub) ||
      (row.created_by && row.created_by === user.sub));

  async function requireTournamentPermission(user, id, permission, message) {
    const row = await store.getTournament(String(id));
    if (!row) throw ApiError.notFound('Tournament not found');
    const access = await resolveTournamentAccess({ store, user, tournament: row });
    if (!hasTournamentPermission(access, permission)) {
      throw ApiError.forbidden(message || 'You do not have permission for this tournament');
    }
    return { row, access };
  }

  async function requireTournamentManager(user, id, permission = 'manage_tournament') {
    const { row } = await requireTournamentPermission(
      user,
      id,
      permission,
      permission === 'manage_tournament'
        ? 'Only the tournament organiser can do this'
        : 'You do not have permission for this tournament action',
    );
    return row;
  }

  const publicSquadPlayer = (row) => ({ id: row.id, name: row.name, role: row.role, teamId: row.team_id });

  function playerFields(body = {}) {
    const fields = {};
    if (body?.name !== undefined) fields.name = validateString(body.name, 'name', { min: 1, max: 80 });
    if (body?.role) {
      const role = validateString(body.role, 'role', { min: 2, max: 24 });
      fields.role = PLAYER_ROLES.find((known) => known.toLowerCase() === role.toLowerCase()) || role.toLowerCase();
    }
    return fields;
  }

  async function loadSquadPlayer(req) {
    const [{ team }, player] = await Promise.all([
      requireTeamStaff({ store, user: req.user, teamId: req.params.id }),
      store.getPlayer(String(req.params.playerId)),
    ]);
    if (!player || player.team_id !== team.id) throw ApiError.notFound('Player not found');
    return { team, player };
  }

  /** The team owner hears about someone leaving; a failure never blocks it. */
  async function tellOwner(team, user, membership) {
    if (!outbox || !team.owner_user_id) return;
    try {
      const name = (await store.findUserById(user.sub))?.name || 'A player';
      await outbox.enqueue({
        eventType: 'team.member_left',
        aggregateType: 'team',
        aggregateId: team.id,
        recipientUserId: team.owner_user_id,
        payload: {
          category: 'teams',
          entityId: team.id,
          teamId: team.id,
          title: 'Player left the team',
          message: `${name} has left ${team.name}.`,
        },
        dedupeKey: `team.member_left:${membership.id}`,
      });
      outbox.drain({ limit: 5 }).catch(() => {});
    } catch {
      // The person has left either way.
    }
  }

  async function addPlayer(row) {
    const player = await store.createPlayer(row);
    await store.addToFollowingSquads(row.team_id, player.id, row.created_at);
    return player;
  }

  async function addToSquad(team, userId, membershipId) {
    const player = await addPlayer({
      id: rid('pl'),
      name: (await store.findUserById(userId))?.name || 'Player',
      team_id: team.id,
      role: 'batter',
      created_at: now(),
    });
    await store.linkTeamPlayer({
      teamId: team.id,
      playerId: player.id,
      userId,
      membershipId,
      timestamp: now(),
    });
  }

  /** A link with which one person joins; the token is only in this answer. */
  async function createInvitation(req, team, { role, phone = null, player = null, days = 7 }) {
    const timestamp = now();
    const token = randomBytes(24).toString('base64url');
    // Only the newest link of a squad player works.
    if (player) await store.revokePlayerInvitations(team.id, player.id, timestamp);
    const row = await store.createTeamInvitation({
      id: rid('inv'),
      team_id: team.id,
      phone_e164: phone,
      role,
      token_hash: sha256(token),
      invited_by: req.user.sub,
      expires_at: timestamp + days * 24 * 60 * 60 * 1000,
      created_at: timestamp,
      player_id: player?.id ?? null,
    });
    await audit(req, 'team.invitation_created', 'team', team.id, {
      invitationId: row.id,
      role,
      playerId: player?.id ?? null,
    });
    return {
      ...publicInvitation(row, timestamp),
      token,
      inviteUrl: `${publicBase}/invite/team/${token}`,
    };
  }

  /** The captain and the person themself, as "Create your team" sends them. */
  function readFirstPlayers(body = {}) {
    const captain = body.captain == null ? null : {
      id: clientId(body.captain.id),
      name: validateString(body.captain.name, 'captain.name', { min: 1, max: 80 }),
      phone: null,
      canAddPlayers: body.captain.canAddPlayers !== false,
    };
    if (captain && body.captain.phone) {
      captain.phone = normalizePhoneE164(body.captain.phone, env.WHATSAPP_COUNTRY_CODE || '91');
      if (!captain.phone) throw ApiError.validation('Enter a valid phone number', { field: 'captain.phone' });
    }
    return { captain, me: body.me == null ? null : { playerId: clientId(body.me.playerId) } };
  }

  /**
   * Puts them in the squad of a new team. The app chooses the ids, so the same
   * request sent again adds nobody twice; the captain gets a fresh link then.
   */
  async function addFirstPlayers(req, team, { captain, me }) {
    if (!captain && !me) return { team, captainInvite: null };
    const user = await store.findUserById(req.user.sub);
    const add = async (id, name) => {
      const known = await store.getPlayer(id);
      if (known && known.team_id !== team.id) throw ApiError.conflict('ID_IN_USE', 'Please try again.');
      return known || addPlayer({ id, name, team_id: team.id, role: 'batter', created_at: now() });
    };
    const captainIsMe = Boolean(captain?.phone) && captain.phone === user?.phone_e164;
    const captainPlayer = captain && (await add(captain.id, captain.name));
    const myPlayer = captainIsMe ? captainPlayer : me && (await add(me.playerId, user?.name || 'Player'));
    if (myPlayer) {
      await store.linkTeamPlayer({
        teamId: team.id,
        playerId: myPlayer.id,
        userId: req.user.sub,
        membershipId: rid('tmem'),
        timestamp: now(),
      });
    }
    if (!captain) return { team, captainInvite: null };
    const updated = (await store.setTeamCaptain(team.id, captainPlayer.id)) || team;
    const joined = captainIsMe || (await store.listPlayerLinks(team.id, [captainPlayer.id])).length > 0;
    if (!captain.phone || joined) return { team: updated, captainInvite: null };
    const { inviteUrl } = await createInvitation(req, team, {
      role: captain.canAddPlayers ? 'captain' : 'player',
      phone: captain.phone,
      player: captainPlayer,
    });
    return { team: updated, captainInvite: { name: captain.name, url: inviteUrl, canAddPlayers: captain.canAddPlayers } };
  }

  /** Accounts of these squad players. */
  const linkedUsers = async (teamId, playerIds) =>
    (await store.listPlayerLinks(teamId, playerIds)).map((row) => row.user_id);

  /** Before an account is joined to a squad player who is entered somewhere. */
  async function assertMayPlayAs(playerId, teamId, userId) {
    for (const entry of await store.listActiveRegistrationsOfPlayer(playerId)) {
      await assertFreeForTournament({
        store,
        tournament: { id: entry.tournament_id, name: entry.tournament_name || 'this tournament' },
        teamId,
        userIds: [userId],
        self: true,
      });
    }
  }

  /* --------------------------------------------------------- team members */

  router.get(
    '/teams/:id/members',
    requireAuth,
    asyncRoute(async (req, res) => {
      const team = await store.getTeam(String(req.params.id));
      if (!team) throw ApiError.notFound('Team not found');
      const role =
        (await teamRole(req.user, team)) ||
        (await store.findActiveTeamMembership(team.id, req.user.sub));
      if (!role) throw ApiError.forbidden('Only members of this team can see this list.');
      const rows = await store.listTeamMemberships(team.id);
      res.json({ items: rows.map(publicMembership) });
    }),
  );

  router.post(
    '/teams/:id/players',
    requireAuth,
    asyncRoute(async (req, res) => {
      const { team } = await requireTeamStaff({ store, user: req.user, teamId: req.params.id });
      if (typeof store.createPlayer !== 'function') throw ApiError.unavailable('Players are not available');
      const fields = playerFields(req.body);
      const name = validateString(req.body?.name, 'name', { min: 1, max: 80 });
      const id = req.body?.id === undefined ? rid('pl') : clientId(req.body.id);
      const known = req.body?.id === undefined ? null : await store.getPlayer(id);
      if (known && known.team_id !== team.id) throw ApiError.conflict('ID_IN_USE', 'Please try again.');
      // The phone sends the same id again after a lost answer: nothing to add then.
      if (known) return res.json({ player: publicSquadPlayer(known), created: false });
      let row;
      try {
        row = await addPlayer({
          id,
          name,
          team_id: team.id,
          role: fields.role || 'batter',
          created_at: now(),
        });
      } catch (err) {
        // The same request twice at the same moment: the other one added the player.
        const added = err?.code === '23505' ? await store.getPlayer(id) : null;
        if (added?.team_id !== team.id) throw err;
        return res.json({ player: publicSquadPlayer(added), created: false });
      }
      await audit(req, 'team.player_added', 'team', team.id, { playerId: row.id });
      res.status(201).json({ player: publicSquadPlayer(row), created: true });
    }),
  );

  router.patch(
    '/teams/:id/players/:playerId',
    requireAuth,
    asyncRoute(async (req, res) => {
      const { team, player } = await loadSquadPlayer(req);
      const fields = playerFields(req.body);
      const row = Object.keys(fields).length ? await store.updatePlayer(player.id, fields) : player;
      await audit(req, 'team.player_updated', 'team', team.id, { playerId: player.id });
      res.json({ player: publicSquadPlayer(row) });
    }),
  );

  /**
   * Takes a player out of the squad. Someone who has played stays in old
   * scorecards; the account that was joined to the player leaves the team too.
   */
  router.delete(
    '/teams/:id/players/:playerId',
    requireAuth,
    asyncRoute(async (req, res) => {
      const { team, player } = await loadSquadPlayer(req);
      const entered = (await store.listActiveRegistrationsOfPlayer(player.id)).filter((r) => !r.follows_team);
      if (entered.length) {
        throw ApiError.conflict(
          'PLAYER_IN_SQUAD',
          `${player.name} is in the squad for ${entered[0].tournament_name || 'a tournament'}. Change that squad first.`,
        );
      }
      await store.removePlayerFromTeam(team.id, player.id, now());
      await audit(req, 'team.player_removed', 'team', team.id, { playerId: player.id });
      res.json({ ok: true });
    }),
  );

  router.post(
    '/teams/:id/leave',
    requireAuth,
    asyncRoute(async (req, res) => {
      const team = await store.getTeam(String(req.params.id));
      if (!team) throw ApiError.notFound('Team not found');
      const mine = await store.findActiveTeamMembership(team.id, req.user.sub);
      if (team.owner_user_id === req.user.sub || mine?.role === 'owner') {
        throw ApiError.conflict('OWNER_CANNOT_LEAVE', 'You own this team, so you cannot leave it.');
      }
      if (!mine) throw ApiError.notFound('You are not a member of this team.');
      const timestamp = now();
      await store.updateTeamMembership(mine.id, { state: 'left', left_at: timestamp, updated_at: timestamp });
      await audit(req, 'team.member_left', 'team', team.id, { membershipId: mine.id });
      // Without their account the squad player counts as not registered again.
      if (mine.player_id) await waitlist.syncTeam(team.id);
      await tellOwner(team, req.user, mine);
      res.json({ ok: true });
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
      // A link for one squad player: joining fills that place instead of adding a new one.
      let player = null;
      if (body.playerId) {
        player = await store.getPlayer(String(body.playerId));
        if (!player || player.team_id !== team.id) throw ApiError.notFound('Player not found');
        // The team's captain may get the right to change the squad with it.
        if (inviteRole !== 'player' && !(inviteRole === 'captain' && team.captain_player_id === player.id)) {
          throw ApiError.validation('A link for a squad player has the player role', { field: 'role' });
        }
        if ((await store.listPlayerLinks(team.id, [player.id])).length) {
          throw ApiError.conflict('PLAYER_LINKED', `${player.name} has already joined.`);
        }
      }
      const expiresInDays = validateInt(body.expiresInDays ?? 7, 'expiresInDays', { min: 1, max: 30 });
      res.status(201).json({
        invitation: await createInvitation(req, team, { role: inviteRole, phone, player, days: expiresInDays }),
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
      if (invitation.player_id && invitation.phone_e164) {
        const user = await store.findUserById(req.user.sub);
        if (user?.phone_e164 !== invitation.phone_e164) {
          throw new ApiError(
            403,
            'INVITE_OTHER_PHONE',
            'This link is for another phone number. Sign in with the number that received it, or ask your captain for a new link.',
          );
        }
      }
      if (invitation.player_id) await assertMayPlayAs(invitation.player_id, team.id, req.user.sub);
      const accepted = await store.acceptTeamInvitation(invitation.id, {
        membershipId: rid('tmem'),
        userId: req.user.sub,
        timestamp,
      });
      if (!accepted) {
        throw new ApiError(409, 'INVITE_INVALID', 'This invitation is no longer valid');
      }
      assertPlayerLinked(accepted);
      // Joining as a player also adds the person to the squad.
      if (!invitation.player_id && invitation.role === 'player' && !accepted.membership.player_id) {
        await addToSquad(team, req.user.sub, accepted.membership.id);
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
        ...(await afterPlayerJoined(store, waitlist, accepted)),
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
      // Without their account the squad player counts as not registered again.
      if (updated.state === 'removed' && target.player_id) await waitlist.syncTeam(team.id);
      res.json({ member: publicMembership(updated) });
    }),
  );

  /* --------------------------------------------------------- tournaments */

  router.get(
    '/me/tournaments',
    requireAuth,
    asyncRoute(async (req, res) => {
      const rows = await store.listTournaments(200, false);
      const membershipRows = (await store.listUserTournamentMemberTournamentIds?.(req.user.sub)) || [];
      const memberRole = new Map();
      for (const entry of membershipRows) {
        if (entry.tournament_id) memberRole.set(entry.tournament_id, entry.role || 'member');
      }
      const mine = [];
      for (const row of rows) {
        let role = null;
        if (canManageTournamentRow(req.user, row)) role = 'owner';
        else {
          const member = await store.findActiveTournamentMember?.(row.id, req.user.sub);
          if (member) role = member.role;
        }
        if (!role) continue;
        const access = role === 'owner' ? null : await resolveTournamentAccess({ store, user: req.user, tournament: row });
        mine.push({
          ...managerTournament(row, { matchCount: Number(row.match_count || 0) }),
          membershipRole: role,
          canAddTeams: row.state !== 'completed' && (!access || hasTournamentPermission(access, 'manage_registrations')),
        });
      }
      res.json({ items: mine });
    }),
  );

  router.post(
    '/tournaments',
    requireAuth,
    asyncRoute(async (req, res) => {
      const body = req.body || {};
      const name = validateString(body.name, 'name', { min: 3, max: 80 });
      const timestamp = now();
      const closesAt = body.registrationClosesAt
        ? validateInt(body.registrationClosesAt, 'registrationClosesAt', { min: 0, max: 4_000_000_000_000 })
        : null;
      if (closesAt && closesAt <= timestamp) {
        throw ApiError.validation('Choose a last date in the future', { field: 'registrationClosesAt' });
      }
      let row = await store.createTournament({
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
        match_types: Array.isArray(body.matchTypes)
          ? [...new Set(body.matchTypes.map((v) => validateString(String(v), 'matchTypes', { min: 1, max: 40 })))].slice(0, 8)
          : [],
        team_target: body.teamTarget != null ? validateInt(body.teamTarget, 'teamTarget', { min: 0, max: 256 }) : 0,
        capacity: body.capacity != null ? validateInt(body.capacity, 'capacity', { min: 0, max: 256 }) : 0,
        needs_officials: Boolean(body.needsOfficials),
        banner_url: body.bannerUrl ? validateString(body.bannerUrl, 'bannerUrl', { min: 1, max: 500 }) : '',
        logo_url: body.logoUrl ? validateString(body.logoUrl, 'logoUrl', { min: 1, max: 500 }) : '',
        rounds: Array.isArray(body.rounds) ? body.rounds.slice(0, 20) : [],
        groups: Array.isArray(body.groups) ? body.groups.slice(0, 32) : [],
        sponsors: Array.isArray(body.sponsors) ? body.sponsors.slice(0, 20) : [],
        created_by: req.user.sub,
        owner_user_id: req.user.sub,
        state: 'draft',
        registration_state: 'closed',
        created_at: timestamp,
      });
      if (closesAt) row = await store.updateTournament(row.id, { registrationClosesAt: closesAt });
      await store.insertTournamentMember?.({
        id: rid('tmem'),
        tournament_id: row.id,
        user_id: req.user.sub,
        role: 'owner',
        status: 'active',
        created_at: timestamp,
        updated_at: timestamp,
      });
      await audit(req, 'tournament.created', 'tournament', row.id, { name: row.name });
      res.status(201).json({ tournament: managerTournament(row) });
    }),
  );

  router.post(
    '/tournaments/:id/publish',
    requireAuth,
    asyncRoute(async (req, res) => {
      const row = await requireTournamentManager(req.user, req.params.id, 'manage_tournament');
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
      const { row } = await requireTournamentPermission(
        req.user,
        req.params.id,
        'manage_registrations',
        'You do not have permission to manage registration',
      );
      if (!['published', 'in_progress'].includes(row.state)) {
        throw ApiError.conflict('TOURNAMENT_NOT_PUBLISHED', 'Publish the tournament before opening registration');
      }
      if (waitlist.isClosed(row)) {
        throw ApiError.conflict(
          'REGISTRATION_DATE_PASSED',
          'The last date for entries has passed. Change it in tournament settings, then open registration.',
        );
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
      const { row } = await requireTournamentPermission(
        req.user,
        req.params.id,
        'manage_registrations',
        'You do not have permission to manage registration',
      );
      const updated = await store.updateTournament(row.id, { registrationState: 'closed' });
      await audit(req, 'tournament.registration_closed', 'tournament', row.id);
      res.json({ tournament: managerTournament(updated) });
    }),
  );

  router.post(
    '/tournaments/:id/registrations',
    requireAuth,
    asyncRoute(async (req, res) => {
      const body = req.body || {};
      const teamId = body.teamId ? String(body.teamId) : '';
      const [tournament, team] = await Promise.all([
        store.getTournament(String(req.params.id)),
        teamId ? store.getTeam(teamId) : null,
      ]);
      if (!tournament || tournament.state === 'draft') throw ApiError.notFound('Tournament not found');
      if (!['published', 'in_progress'].includes(tournament.state)) {
        throw ApiError.conflict('REGISTRATION_CLOSED', 'Registration is not open for this tournament');
      }
      if (tournament.registration_state !== 'open' || waitlist.isClosed(tournament)) {
        throw ApiError.conflict('REGISTRATION_CLOSED', 'Registration is not open for this tournament');
      }
      if (!teamId) throw ApiError.validation('teamId is required', { field: 'teamId' });
      if (!team) throw ApiError.notFound('Team not found');
      const role = await teamRole(req.user, team);
      if (!role) throw ApiError.forbidden('Only team staff can register this team');

      let roster;
      if (Array.isArray(body.playerIds)) {
        // An empty choice is a mistake, not "everyone": the check below refuses it.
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
      await assertFreeForTournament({
        store,
        tournament,
        teamId: team.id,
        userIds: await linkedUsers(team.id, roster),
      });
      const timestamp = now();
      const start = await waitlist.initialState(tournament, team.id, roster);
      let row;
      try {
        row = await store.createTournamentRegistration(
          {
            id: rid('reg'),
            tournament_id: tournament.id,
            team_id: team.id,
            submitted_by: req.user.sub,
            ...start,
            players_required: true,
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
      const [rosterRows] = await Promise.all([
        store.listRegistrationRoster(row.id),
        audit(req, 'tournament.registration_submitted', 'tournament', tournament.id, {
          registrationId: row.id,
          teamId: team.id,
        }),
      ]);
      // A waiting team reaches the organiser only when its squad is complete.
      if (row.status === 'submitted') {
        await notifyRegistration(tournament, row, 'submitted', { dedupe: String(row.completed_at), team });
      }
      res.status(201).json({
        registration: publicRegistration(
          { ...row, team_name: team.name, team_short_name: team.short_name },
          rosterRows,
          { canManage: true },
        ),
      });
    }),
  );

  router.get(
    '/tournaments/:id/registrations',
    requireAuth,
    asyncRoute(async (req, res) => {
      const { row: tournament } = await requireTournamentPermission(
        req.user,
        req.params.id,
        'manage_registrations',
        'You do not have permission to review registrations',
      );
      const rows = await store.listTournamentRegistrations(tournament.id);
      const items = await Promise.all(
        rows.map(async (row) => publicRegistration(row, await store.listRegistrationRoster(row.id))),
      );
      res.json({ items });
    }),
  );

  router.get(
    '/tournaments/:id/my-registrations',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await store.getTournament(String(req.params.id));
      if (!tournament || tournament.state === 'draft') throw ApiError.notFound('Tournament not found');
      const memberships = (await store.listUserTeamMemberships?.(req.user.sub)) || [];
      const owned = (await store.listTeamsByOwner?.(req.user.sub)) || [];
      const teamIds = [
        ...new Set([
          ...memberships.map((m) => m.team_id),
          ...owned.map((t) => t.id),
        ]),
      ];
      const staffTeams = new Set([
        ...memberships.filter((m) => m.role !== 'player').map((m) => m.team_id),
        ...owned.map((t) => t.id),
      ]);
      const rows = await store.listRegistrationsForTeams(tournament.id, teamIds);
      const items = [];
      for (const row of rows || []) {
        const roster = await store.listRegistrationRoster(row.id);
        items.push(publicRegistration(row, roster, { canManage: staffTeams.has(row.team_id) }));
      }
      res.json({
        items,
        registrationClosesAt:
          tournament.registration_closes_at != null ? Number(tournament.registration_closes_at) : null,
      });
    }),
  );

  /**
   * The organiser adds a team by hand ("Add manually"): a new team with the
   * typed player names, entered and approved at once. These players need no
   * account, so the entry never waits for them. The organiser owns the team.
   */
  router.post(
    '/tournaments/:id/teams/manual',
    requireAuth,
    asyncRoute(async (req, res) => {
      const { row: tournament } = await requireTournamentPermission(
        req.user,
        req.params.id,
        'manage_registrations',
        'You do not have permission to add teams',
      );
      if (tournament.state === 'completed') {
        throw ApiError.conflict('TOURNAMENT_COMPLETED', 'This tournament has finished');
      }
      const body = req.body || {};
      const name = validateString(body.name, 'name', { min: 2, max: 60 });
      const shortName = body.shortName
        ? validateString(body.shortName, 'shortName', { min: 1, max: 6 }).toUpperCase()
        : name.replace(/[^A-Za-z0-9]/g, '').slice(0, 3).toUpperCase().padEnd(3, 'X');
      const color = validateInt(body.color ?? 0x0b6b3a, 'color', { min: 0, max: 0xffffffff });
      const typed = Array.isArray(body.players) ? body.players : [];
      // "Create your team" made the team just now: its players come later.
      const existing = body.existingTeam === true;
      if (typed.length < 2 && !existing) {
        throw ApiError.validation('Add at least 2 players', { field: 'players' });
      }
      if (typed.length > 30) {
        throw ApiError.validation('A squad can have at most 30 players', { field: 'players' });
      }
      const squad = typed.map((player, index) => ({
        name: validateString(player?.name, `players[${index}].name`, { min: 1, max: 80 }),
        role: PLAYER_ROLES.includes(player?.role) ? player.role : 'batter',
      }));

      // The app names the team itself, so a repeated request adds nothing twice.
      const teamId = body.id === undefined ? rid('t') : clientId(body.id);
      const known = body.id === undefined ? null : await store.getTeam(teamId);
      if (known && known.owner_user_id !== req.user.sub) {
        throw ApiError.conflict('ID_IN_USE', 'Please try again.');
      }
      if (existing && !known) throw ApiError.notFound('Team not found');
      if (known) {
        const entered = await store.findActiveTournamentRegistration(tournament.id, known.id);
        if (entered) {
          return res.json({
            registration: publicRegistration(
              { ...entered, team_name: known.name, team_short_name: known.short_name },
              await store.listRegistrationRoster(entered.id),
              { canManage: true },
            ),
            created: false,
          });
        }
      }

      const capacity = Number(tournament.capacity || 0) || Number(tournament.team_target || 0) || 0;
      if (capacity > 0 && (await store.listApprovedTeamIds(tournament.id)).length >= capacity) {
        throw ApiError.conflict('CAPACITY_FULL', 'This tournament already has all its teams', {
          capacity,
        });
      }

      const timestamp = now();
      let team = known;
      let playerIds;
      if (team) {
        playerIds = (await store.listPlayersByTeam(team.id)).map((p) => p.id);
      } else {
        team = await store.createTeam({
          id: teamId,
          name,
          short_name: shortName,
          color,
          owner_user_id: req.user.sub,
          created_at: timestamp,
        });
        await store.insertTeamMembership({
          id: rid('tmem'),
          team_id: team.id,
          user_id: req.user.sub,
          role: 'owner',
          state: 'active',
          invited_by: req.user.sub,
          created_at: timestamp,
          updated_at: timestamp,
        });
        playerIds = [];
        for (const player of squad) {
          const row = await store.createPlayer({
            id: rid('pl'),
            name: player.name,
            team_id: team.id,
            role: player.role,
            created_at: timestamp,
          });
          playerIds.push(row.id);
        }
      }

      const entry = await store.createTournamentRegistration(
        {
          id: rid('reg'),
          tournament_id: tournament.id,
          team_id: team.id,
          submitted_by: req.user.sub,
          status: 'submitted',
          players_required: false,
          fee_status: 'not_required',
          note: 'Added by the organiser',
          created_at: timestamp,
          completed_at: timestamp,
          follows_team: existing,
        },
        playerIds,
      );
      const approved = await store.approveTournamentRegistration(tournament.id, entry.id, {
        reviewerId: req.user.sub,
        timestamp,
      });
      if (approved.full) {
        throw ApiError.conflict('CAPACITY_FULL', 'This tournament already has all its teams', {
          capacity: approved.capacity,
        });
      }
      if (approved.error) throw ApiError.conflict(approved.error, 'The team could not be added');
      await audit(req, 'tournament.team_added_manually', 'tournament', tournament.id, {
        registrationId: entry.id,
        teamId: team.id,
      });
      res.status(201).json({
        registration: publicRegistration(
          { ...approved.registration, team_name: team.name, team_short_name: team.short_name },
          await store.listRegistrationRoster(entry.id),
          { canManage: true },
        ),
        created: true,
      });
    }),
  );

  router.get(
    '/tournaments/:id/teams',
    asyncRoute(async (req, res) => {
      const tournament = await store.getTournament(String(req.params.id));
      if (!tournament || tournament.state === 'draft') throw ApiError.notFound('Tournament not found');
      const registrations = await store.listApprovedRegistrations(tournament.id);
      const items = [];
      for (const reg of registrations || []) {
        const roster = await store.listRegistrationRoster(reg.id);
        items.push(publicApprovedTeam(reg, roster));
      }
      res.json({ items });
    }),
  );

  router.post(
    '/tournaments/:id/registrations/:registrationId/squad',
    requireAuth,
    asyncRoute(async (req, res) => {
      const [tournament, reg] = await Promise.all([
        store.getTournament(String(req.params.id)),
        store.getTournamentRegistration(String(req.params.registrationId)),
      ]);
      if (!tournament) throw ApiError.notFound('Tournament not found');
      if (!reg || reg.tournament_id !== tournament.id) {
        throw ApiError.notFound('Registration not found');
      }
      const team = await store.getTeam(reg.team_id);
      if (!team) throw ApiError.notFound('Team not found');
      const staffRole = await teamRole(req.user, team);
      if (!staffRole) {
        const access = await resolveTournamentAccess({ store, user: req.user, tournament });
        if (!hasTournamentPermission(access, 'manage_registrations')) {
          throw ApiError.forbidden('Only team staff or tournament managers can change this squad');
        }
      }
      const timestamp = now();
      if (tournament.squad_lock_at && Number(tournament.squad_lock_at) <= timestamp) {
        throw ApiError.conflict('SQUAD_LOCKED', 'The squad list is locked for this tournament');
      }
      if (!['submitted', 'approved', 'waitlisted'].includes(reg.status)) {
        throw ApiError.conflict('NOT_EDITABLE', `Registration is ${reg.status} and cannot be edited`);
      }
      const body = req.body || {};
      const roster = Array.isArray(body.playerIds)
        ? [...new Set(body.playerIds.map((id) => String(id)))]
        : [];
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
      if (reg.players_required && reg.status === 'approved') {
        const current = new Set((await store.listRegistrationRoster(reg.id)).map((r) => r.player_id));
        const linked = new Set((await store.listPlayerLinks(team.id, roster)).map((r) => r.player_id));
        const pending = players.filter((p) => !current.has(p.id) && !linked.has(p.id));
        if (pending.length) {
          throw playersPending(pending.map((p) => ({ player_id: p.id, name: p.name })));
        }
      }
      await assertFreeForTournament({
        store,
        tournament,
        teamId: team.id,
        userIds: await linkedUsers(team.id, roster),
      });
      await store.replaceRegistrationRoster(reg.id, roster, timestamp);
      await waitlist.syncRegistration(reg.id, { team });
      const [updated, rosterRows] = await Promise.all([
        store.getTournamentRegistration(reg.id),
        store.listRegistrationRoster(reg.id),
        audit(req, 'tournament.registration_squad_updated', 'tournament', tournament.id, {
          registrationId: reg.id,
          count: roster.length,
        }),
      ]);
      res.json({
        registration: publicRegistration(
          {
            ...updated,
            team_name: team.name,
            team_short_name: team.short_name,
          },
          rosterRows,
          { canManage: Boolean(staffRole) },
        ),
      });
    }),
  );

  /** Loads an entry for its team staff or a registration manager. */
  async function loadEntry(req) {
    const [tournament, reg] = await Promise.all([
      store.getTournament(String(req.params.id)),
      store.getTournamentRegistration(String(req.params.registrationId)),
    ]);
    if (!tournament) throw ApiError.notFound('Tournament not found');
    if (!reg || reg.tournament_id !== tournament.id) throw ApiError.notFound('Registration not found');
    const team = await store.getTeam(reg.team_id);
    if (!team) throw ApiError.notFound('Team not found');
    const staffRole = await teamRole(req.user, team);
    return { tournament, reg, team, staffRole };
  }

  // One personal registration link per squad player who has no account yet.
  router.post(
    '/tournaments/:id/registrations/:registrationId/player-links',
    requireAuth,
    asyncRoute(async (req, res) => {
      const { tournament, reg, team, staffRole } = await loadEntry(req);
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      if (!staffRole && !hasTournamentPermission(access, 'manage_registrations')) {
        throw ApiError.forbidden('Only team staff or tournament managers can share these links');
      }
      if (!['submitted', 'approved', 'waitlisted'].includes(reg.status)) {
        throw ApiError.conflict('NOT_EDITABLE', 'This entry is closed, so its links are no longer available');
      }
      const only = Array.isArray(req.body?.playerIds) ? req.body.playerIds.map(String).slice(0, 30) : null;
      let pending;
      if (only) {
        const chosen = (await store.getPlayersByIds(only)).filter((p) => p.team_id === team.id);
        const linked = new Set(
          (await store.listPlayerLinks(team.id, chosen.map((p) => p.id))).map((r) => r.player_id),
        );
        pending = chosen.filter((p) => !linked.has(p.id)).map((p) => ({ player_id: p.id, name: p.name }));
      } else {
        pending = missingPlayers(await store.listRegistrationRoster(reg.id));
      }
      const items = await waitlist.playerInvites(reg, pending, req.user.sub);
      await audit(req, 'tournament.player_links_created', 'tournament', tournament.id, {
        registrationId: reg.id,
        count: items.length,
      });
      res.json({ items, teamName: team.name, tournamentName: tournament.name });
    }),
  );

  // Team staff who also play: "this player is me".
  router.post(
    '/tournaments/:id/registrations/:registrationId/players/:playerId/claim',
    requireAuth,
    asyncRoute(async (req, res) => {
      const { tournament, reg, team, staffRole } = await loadEntry(req);
      if (!['owner', 'captain', 'manager'].includes(staffRole)) {
        throw ApiError.forbidden('Only team staff can do this. Players use their own registration link.');
      }
      await assertMayPlayAs(String(req.params.playerId), team.id, req.user.sub);
      const linked = await store.linkTeamPlayer({
        teamId: team.id,
        playerId: String(req.params.playerId),
        userId: req.user.sub,
        membershipId: rid('tmem'),
        role: staffRole,
        timestamp: now(),
      });
      if (linked.error === 'PLAYER_NOT_FOUND') throw ApiError.notFound('Player not found');
      assertPlayerLinked(linked);
      await waitlist.syncTeam(team.id, { team });
      const [updated, rosterRows] = await Promise.all([
        store.getTournamentRegistration(reg.id),
        store.listRegistrationRoster(reg.id),
        audit(req, 'team.player_claimed', 'team', team.id, { playerId: String(req.params.playerId) }),
      ]);
      res.json({
        registration: publicRegistration(
          { ...updated, team_name: team.name, team_short_name: team.short_name },
          rosterRows,
          { canManage: true },
        ),
        tournamentId: tournament.id,
      });
    }),
  );

  router.patch(
    '/tournaments/:id/registrations/:registrationId',
    requireAuth,
    asyncRoute(async (req, res) => {
      const [{ row: tournament }, reg] = await Promise.all([
        requireTournamentPermission(
          req.user,
          req.params.id,
          'manage_registrations',
          'You do not have permission to review registrations',
        ),
        store.getTournamentRegistration(String(req.params.registrationId)),
      ]);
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
        const squad = (await store.listRegistrationRoster(reg.id)).map((r) => r.player_id);
        await assertFreeForTournament({
          store,
          tournament,
          teamId: reg.team_id,
          userIds: await linkedUsers(reg.team_id, squad),
        });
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
        if (approved.error === 'PLAYERS_PENDING') throw playersPending(approved.missing);
        if (approved.error) throw ApiError.conflict(approved.error, 'Registration cannot be approved');
        updated =
          feeStatus === null && note === null
            ? approved.registration
            : await store.setRegistrationStatus(reg.id, {
                status: 'approved',
                feeStatus,
                note,
                timestamp,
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
          waitReason: status === 'rejected' ? '' : reg.status === 'waitlisted' ? null : 'organiser',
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
      const [team, roster] = await Promise.all([
        store.getTeam(reg.team_id),
        store.listRegistrationRoster(reg.id),
        status === 'approved'
          ? audit(req, 'tournament.registration_approved', 'tournament', tournament.id, {
              registrationId: reg.id,
              teamId: reg.team_id,
            })
          : null,
      ]);
      if (['approved', 'rejected', 'waitlisted'].includes(status)) {
        await notifyRegistration(tournament, reg, status, { note: note || '', team });
      }
      // A rejected or parked entry may free the slot for the next ready team.
      if (['rejected', 'waitlisted'].includes(status)) await waitlist.promoteNext(tournament.id);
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
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      if (!role && !hasTournamentPermission(access, 'manage_registrations')) {
        throw ApiError.forbidden('Only team staff or the organiser can withdraw this registration');
      }
      if (reg.status === 'withdrawn') return res.json({ registration: publicRegistration(reg) });
      if (reg.status === 'rejected') {
        throw ApiError.conflict('NOT_WITHDRAWABLE', 'A rejected registration cannot be withdrawn');
      }
      const updated = await store.setRegistrationStatus(reg.id, {
        status: 'withdrawn',
        waitReason: '',
        timestamp: now(),
      });
      await waitlist.promoteNext(reg.tournament_id);
      await audit(req, 'tournament.registration_withdrawn', 'tournament', reg.tournament_id, {
        registrationId: reg.id,
      });
      const roster = await store.listRegistrationRoster(reg.id);
      res.json({ registration: publicRegistration(updated, roster) });
    }),
  );

  return { teamRole, readFirstPlayers, addFirstPlayers };
}
