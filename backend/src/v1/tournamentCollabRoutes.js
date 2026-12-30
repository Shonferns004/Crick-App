import { randomBytes } from 'node:crypto';
import rateLimit from 'express-rate-limit';
import {
  ApiError,
  asyncRoute,
  sha256,
  validateInt,
  validateString,
} from './http.js';
import { isAdmin } from './policy.js';
import { publicTeam, publicTournament } from './projections.js';
import { normalizePhoneE164 } from './otp.js';
import { afterPlayerJoined, assertPlayerLinked } from './registrationWaitlist.js';
import {
  ANNOUNCEMENT_CATEGORY_SET,
  INVITABLE_ROLES,
  PERMISSION_SET,
  TOURNAMENT_PERMISSIONS,
  accessProjection,
  hasTournamentPermission,
  normalizePermissions,
  publicAnnouncement,
  publicMember,
  publicTournamentInvitation,
  resolveTournamentAccess,
} from './tournamentAccess.js';

const rid = (prefix) => `${prefix}_${randomBytes(10).toString('hex')}`;

function optionalHttpUrl(value, field) {
  if (value === undefined) return undefined;
  if (value === null || value === '') return '';
  const url = validateString(String(value), field, { min: 8, max: 500 });
  if (!/^https?:\/\//i.test(url)) {
    throw ApiError.validation(`${field} must be an http(s) URL`, { field });
  }
  return url;
}

function assertPermission(access, permission, message) {
  if (!hasTournamentPermission(access, permission)) {
    throw ApiError.forbidden(message || 'You do not have permission for this action');
  }
}

/**
 * Phase 12: tournament roles, granular permissions, invitations, member
 * management and the announcement submission/approval/publish workflow.
 */
export function registerTournamentCollabRoutes(
  router,
  { store, requireAuth, optionalAuth, audit, now, env = process.env, outbox = null, waitlist = null },
) {
  const publicBase = String(env.PUBLIC_BASE_URL || 'https://ticker.acticossportsandevents.com').replace(/\/+$/, '');

  const inviteLimiter = rateLimit({
    windowMs: 60_000,
    limit: 30,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (_req, _res, next) => next(ApiError.tooMany('Too many invitations, try again shortly')),
  });
  const announcementLimiter = rateLimit({
    windowMs: 60_000,
    limit: 30,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (_req, _res, next) => next(ApiError.tooMany('Too many announcement updates, try again shortly')),
  });

  async function loadTournament(id) {
    const row = await store.getTournament(String(id));
    if (!row) throw ApiError.notFound('Tournament not found');
    return row;
  }

  async function notify(eventType, recipientUserId, { tournamentId, actorUserId = null, note = '', dedupeKey, extra = {} }) {
    if (!outbox || !recipientUserId) return;
    try {
      await outbox.enqueue({
        eventType,
        aggregateType: 'tournament',
        aggregateId: tournamentId,
        recipientUserId,
        payload: {
          category: 'tournaments',
          entityId: tournamentId,
          actorUserId,
          note,
          ...extra,
        },
        dedupeKey: dedupeKey || null,
      });
    } catch {
      // Notification delivery must never fail the primary operation.
    }
  }

  function drainOutbox() {
    outbox?.kick();
  }

  async function activeMemberRecipientIds(tournament) {
    const ids = new Set();
    if (tournament.owner_user_id) ids.add(tournament.owner_user_id);
    else if (tournament.created_by) ids.add(tournament.created_by);
    try {
      const members = await store.listTournamentMembers(tournament.id);
      for (const m of members || []) {
        if (m.status === 'active' && m.user_id) ids.add(m.user_id);
      }
    } catch {
      /* membership table optional during rolling deploys */
    }
    return [...ids];
  }

  /** Accept a tournament invitation for the signed-in user (shared by typed + legacy links). */
  async function acceptTournamentInvitationFor(req, res, invitation) {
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
    const tournament = await store.getTournament(invitation.tournament_id);
    if (!tournament) throw ApiError.notFound('Tournament not found');
    const user = await store.findUserById(req.user.sub);
    if (!user || user.deleted_at || user.suspended_at) {
      throw ApiError.unauthenticated('Account is not available');
    }
    if (invitation.invited_user_id && invitation.invited_user_id !== user.id) {
      throw ApiError.forbidden('This invitation was issued to a different account');
    }
    if (
      !invitation.invited_user_id &&
      invitation.phone_e164 &&
      user.phone_e164 &&
      user.phone_e164 !== invitation.phone_e164
    ) {
      throw ApiError.forbidden('This invitation was issued to a different phone number');
    }
    const accepted = await store.acceptTournamentInvitation(invitation.id, {
      memberId: rid('tmem'),
      userId: user.id,
      timestamp,
    });
    if (!accepted) throw new ApiError(409, 'INVITE_INVALID', 'This invitation is no longer valid');
    await audit(req, 'tournament.invitation_accepted', 'tournament', tournament.id, {
      invitationId: invitation.id,
      role: accepted.membership.role,
    });
    if (invitation.invited_by) {
      await notify('tournament.invitation_accepted', invitation.invited_by, {
        tournamentId: tournament.id,
        actorUserId: user.id,
        note: `${user.name || 'A user'} accepted the ${accepted.membership.role} invitation`,
        dedupeKey: `tournament.invitation_accepted:${invitation.id}`,
        extra: { invitationId: invitation.id },
      });
      await drainOutbox();
    }
    const member = (await store.getTournamentMember(accepted.membership.id)) || accepted.membership;
    const perms = await store.listTournamentMemberPermissions([accepted.membership.id]);
    res.json({
      inviteType: 'tournament',
      tournament: publicTournament(tournament),
      membership: publicMember({
        ...member,
        permissionKeys: (perms || []).map((p) => p.permission_key),
      }),
      alreadyMember: accepted.alreadyMember,
    });
  }

  /** Accept a team invitation for the signed-in user (shared by typed + legacy links). */
  async function acceptTeamInvitationFor(req, res, invitation) {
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
    if (!accepted) throw new ApiError(409, 'INVITE_INVALID', 'This invitation is no longer valid');
    assertPlayerLinked(accepted);
    await audit(req, 'team.invitation_accepted', 'team', team.id, {
      invitationId: invitation.id,
      role: accepted.membership.role,
    });
    res.json({
      inviteType: 'team',
      team: publicTeam(team),
      membership: {
        id: accepted.membership.id,
        role: accepted.membership.role,
        state: accepted.membership.state,
      },
      alreadyMember: accepted.alreadyMember,
      ...(await afterPlayerJoined(store, waitlist, accepted)),
    });
  }

  /* ------------------------------------------------------------- access */

  router.get(
    '/tournaments/:id/access',
    optionalAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournament(req.params.id);
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      if (tournament.state === 'draft' && !access.owner && !(access.member && access.role !== 'viewer')) {
        throw ApiError.notFound('Tournament not found');
      }
      res.json({ access: accessProjection(access, tournament) });
    }),
  );

  /* ------------------------------------------------------------ members */

  router.get(
    '/tournaments/:id/members',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournament(req.params.id);
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      assertPermission(access, 'manage_members', 'Only tournament managers can view members');
      const rows = await store.listTournamentMembers(tournament.id);
      const ids = (rows || []).map((m) => m.id);
      const perms = await store.listTournamentMemberPermissions(ids);
      const byMember = new Map();
      for (const p of perms || []) {
        if (p.granted === false) continue;
        const list = byMember.get(p.tournament_member_id) || [];
        list.push(p.permission_key);
        byMember.set(p.tournament_member_id, list);
      }
      const items = (rows || []).map((m) =>
        publicMember({ ...m, permissionKeys: byMember.get(m.id) || [] }),
      );
      res.json({
        items,
        access: accessProjection(access, tournament),
        permissionKeys: TOURNAMENT_PERMISSIONS,
      });
    }),
  );

  router.post(
    '/tournaments/:id/invitations',
    requireAuth,
    inviteLimiter,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournament(req.params.id);
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      assertPermission(access, 'manage_members', 'Only tournament managers can invite members');
      const body = req.body || {};
      const role = String(body.role || '').toLowerCase();
      if (!INVITABLE_ROLES.includes(role)) {
        throw ApiError.validation(
          `role must be one of ${INVITABLE_ROLES.join(', ')}`,
          { field: 'role' },
        );
      }
      const rawPermissions = Array.isArray(body.permissions) ? body.permissions.map((p) => String(p)) : [];
      if (rawPermissions.includes('manage_tournament')) {
        throw ApiError.validation('manage_tournament belongs to the owner only', { field: 'permissions' });
      }
      const invalid = rawPermissions.filter((p) => !PERMISSION_SET.has(p) || p === 'manage_tournament');
      if (invalid.length) {
        throw ApiError.validation('Unknown permission key', { field: 'permissions', invalid });
      }
      let permissions = normalizePermissions(rawPermissions);
      if (role !== 'co_organizer' && role !== 'scorer') permissions = [];

      let invitedUser = null;
      let phone = null;
      const rawUserId = body.userId ? String(body.userId).trim() : '';
      const rawUsername = body.username ? String(body.username).trim().toLowerCase() : '';
      const rawEmail = body.email ? String(body.email).trim().toLowerCase() : '';
      const rawPhone = body.phone ? String(body.phone).trim() : '';
      if (rawUserId) {
        invitedUser = await store.findUserById(rawUserId);
        if (!invitedUser) throw ApiError.notFound('User not found');
      } else if (rawUsername) {
        invitedUser = await store.findUserByUsername(rawUsername);
        if (!invitedUser) throw ApiError.notFound('User not found');
      } else if (rawEmail) {
        invitedUser = await store.findUserByEmail(rawEmail);
        if (!invitedUser) throw ApiError.notFound('User not found');
      }
      if (rawPhone) {
        phone = normalizePhoneE164(rawPhone, env.WHATSAPP_COUNTRY_CODE || '91');
        if (!phone) throw ApiError.validation('Enter a valid phone number', { field: 'phone' });
        if (!invitedUser) invitedUser = (await store.findUserByPhone?.(phone)) || null;
      }
      if (!invitedUser && !phone) {
        throw ApiError.validation('Provide a user id, username, email or phone number', {
          field: 'phone',
        });
      }
      if (invitedUser?.id) {
        const existing = await store.findActiveTournamentMember(tournament.id, invitedUser.id);
        if (existing) {
          throw ApiError.conflict('ALREADY_MEMBER', 'This user is already an active member');
        }
        if (
          invitedUser.id === (tournament.owner_user_id || tournament.created_by) ||
          isAdmin({ sub: invitedUser.id })
        ) {
          throw ApiError.conflict('ALREADY_MEMBER', 'This user already owns the tournament');
        }
      }
      let teamId = null;
      if (body.teamId) {
        const team = await store.getTeam(String(body.teamId));
        if (!team) throw ApiError.notFound('Team not found');
        teamId = team.id;
      }
      const expiresInDays = validateInt(body.expiresInDays ?? 7, 'expiresInDays', { min: 1, max: 30 });
      const timestamp = now();
      const token = randomBytes(24).toString('base64url');
      const row = await store.createTournamentInvitation({
        id: rid('tinv'),
        tournament_id: tournament.id,
        invited_user_id: invitedUser?.id || null,
        phone_e164: phone || invitedUser?.phone_e164 || null,
        role,
        team_id: teamId,
        permissions,
        token_hash: sha256(token),
        invited_by: req.user.sub,
        expires_at: timestamp + expiresInDays * 24 * 60 * 60 * 1000,
        created_at: timestamp,
      });
      await audit(req, 'tournament.invitation_created', 'tournament', tournament.id, {
        invitationId: row.id,
        role,
        permissions,
      });
      if (invitedUser?.id) {
        await notify('tournament.invitation_sent', invitedUser.id, {
          tournamentId: tournament.id,
          actorUserId: req.user.sub,
          note: `You were invited as ${role} to ${tournament.name}`,
          dedupeKey: `tournament.invitation_sent:${row.id}`,
          extra: { invitationId: row.id, role },
        });
        await drainOutbox();
      }
      res.status(201).json({
        invitation: {
          ...publicTournamentInvitation(
            {
              ...row,
              invited_user_name: invitedUser?.name || '',
              invited_user_username: invitedUser?.username || '',
            },
            timestamp,
          ),
          token,
          inviteUrl: `${publicBase}/invite/tournament/${token}`,
        },
      });
    }),
  );

  router.get(
    '/tournaments/:id/invitations',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournament(req.params.id);
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      assertPermission(access, 'manage_members', 'Only tournament managers can view invitations');
      const rows = await store.listTournamentInvitations(tournament.id);
      const timestamp = now();
      res.json({ items: (rows || []).map((row) => publicTournamentInvitation(row, timestamp)) });
    }),
  );

  router.delete(
    '/tournaments/:id/invitations/:invitationId',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournament(req.params.id);
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      assertPermission(access, 'manage_members', 'Only tournament managers can revoke invitations');
      const invitation = await store.getTournamentInvitation(String(req.params.invitationId));
      if (!invitation || invitation.tournament_id !== tournament.id) {
        throw ApiError.notFound('Invitation not found');
      }
      const timestamp = now();
      const ok = await store.revokeTournamentInvitation(invitation.id, tournament.id, timestamp);
      if (!ok) {
        throw ApiError.conflict('INVITE_NOT_REVOCABLE', 'Invitation is already accepted or revoked');
      }
      await audit(req, 'tournament.invitation_revoked', 'tournament', tournament.id, {
        invitationId: invitation.id,
      });
      if (invitation.invited_user_id) {
        await notify('tournament.invitation_revoked', invitation.invited_user_id, {
          tournamentId: tournament.id,
          actorUserId: req.user.sub,
          note: `Your invitation to ${tournament.name} was cancelled`,
          dedupeKey: `tournament.invitation_revoked:${invitation.id}`,
          extra: { invitationId: invitation.id },
        });
        await drainOutbox();
      }
      res.json({ ok: true });
    }),
  );

  router.post(
    '/tournament-invitations/:token/accept',
    requireAuth,
    asyncRoute(async (req, res) => {
      const token = String(req.params.token || '');
      if (token.length < 16) throw ApiError.notFound('Invitation not found');
      const invitation = await store.findTournamentInvitationByTokenHash(sha256(token));
      if (!invitation) throw ApiError.notFound('Invitation not found');
      await acceptTournamentInvitationFor(req, res, invitation);
    }),
  );

  // Robust legacy fallback for `/invite/<token>` links created before typed
  // invite paths (`/invite/team/<token>` and `/invite/tournament/<token>`).
  router.post(
    '/invitation-links/:token/accept',
    requireAuth,
    asyncRoute(async (req, res) => {
      const token = String(req.params.token || '');
      if (token.length < 16) throw ApiError.notFound('Invitation not found');
      const hash = sha256(token);
      const teamInvitation = await store.findInvitationByTokenHash(hash);
      if (teamInvitation) {
        await acceptTeamInvitationFor(req, res, teamInvitation);
        return;
      }
      const tournamentInvitation = await store.findTournamentInvitationByTokenHash(hash);
      if (tournamentInvitation) {
        await acceptTournamentInvitationFor(req, res, tournamentInvitation);
        return;
      }
      throw ApiError.notFound('Invitation not found');
    }),
  );

  router.patch(
    '/tournaments/:id/members/:memberId',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournament(req.params.id);
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      assertPermission(access, 'manage_members', 'Only tournament managers can change members');
      const target = await store.getTournamentMember(String(req.params.memberId));
      if (!target || target.tournament_id !== tournament.id) {
        throw ApiError.notFound('Member not found');
      }
      const ownerId = tournament.owner_user_id || tournament.created_by;
      if (target.role === 'owner' || (ownerId && target.user_id === ownerId)) {
        throw ApiError.conflict('OWNER_IMMUTABLE', 'The tournament owner cannot be modified');
      }
      const body = req.body || {};
      const patch = {};
      let nextRole = target.role;
      if (body.role !== undefined) {
        const role = String(body.role).toLowerCase();
        if (!INVITABLE_ROLES.includes(role)) {
          throw ApiError.validation(`role must be one of ${INVITABLE_ROLES.join(', ')}`, {
            field: 'role',
          });
        }
        patch.role = role;
        nextRole = role;
      }
      if (body.status !== undefined) {
        const status = String(body.status).toLowerCase();
        if (!['active', 'suspended', 'removed'].includes(status)) {
          throw ApiError.validation('status must be active, suspended or removed', { field: 'status' });
        }
        patch.status = status;
      }
      if (body.teamId !== undefined) {
        if (body.teamId === null || body.teamId === '') patch.team_id = null;
        else {
          const team = await store.getTeam(String(body.teamId));
          if (!team) throw ApiError.notFound('Team not found');
          patch.team_id = team.id;
        }
      }
      let permissions = null;
      if (body.permissions !== undefined) {
        const raw = Array.isArray(body.permissions) ? body.permissions.map((p) => String(p)) : null;
        if (!raw) throw ApiError.validation('permissions must be an array', { field: 'permissions' });
        if (raw.includes('manage_tournament')) {
          throw ApiError.validation('manage_tournament belongs to the owner only', { field: 'permissions' });
        }
        const invalid = raw.filter((p) => !PERMISSION_SET.has(p) || p === 'manage_tournament');
        if (invalid.length) {
          throw ApiError.validation('Unknown permission key', { field: 'permissions', invalid });
        }
        permissions = normalizePermissions(raw);
        if (nextRole !== 'co_organizer' && nextRole !== 'scorer') permissions = [];
      }
      const timestamp = now();
      patch.updated_at = timestamp;
      const updated = await store.updateTournamentMember(target.id, patch);
      if (permissions !== null) {
        await store.replaceTournamentMemberPermissions(target.id, permissions, timestamp);
      }
      const permRows = await store.listTournamentMemberPermissions([target.id]);
      const keys = (permRows || []).map((p) => p.permission_key);
      await audit(req, 'tournament.member_updated', 'tournament', tournament.id, {
        memberId: target.id,
        fields: Object.keys(patch).filter((k) => k !== 'updated_at'),
        permissions: permissions === null ? undefined : keys,
      });
      if (patch.status === 'removed' && target.user_id) {
        await notify('tournament.member_removed', target.user_id, {
          tournamentId: tournament.id,
          actorUserId: req.user.sub,
          note: `You were removed from ${tournament.name}`,
          dedupeKey: `tournament.member_removed:${target.id}:${timestamp}`,
          extra: { memberId: target.id },
        });
        await drainOutbox();
      }
      const hydrated = (await store.listTournamentMembers(tournament.id)).find((m) => m.id === target.id);
      res.json({
        member: publicMember({ ...(hydrated || updated), permissionKeys: keys }),
      });
    }),
  );

  router.delete(
    '/tournaments/:id/members/:memberId',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournament(req.params.id);
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      assertPermission(access, 'manage_members', 'Only tournament managers can remove members');
      const target = await store.getTournamentMember(String(req.params.memberId));
      if (!target || target.tournament_id !== tournament.id) {
        throw ApiError.notFound('Member not found');
      }
      const ownerId = tournament.owner_user_id || tournament.created_by;
      if (target.role === 'owner' || (ownerId && target.user_id === ownerId)) {
        throw ApiError.conflict('OWNER_IMMUTABLE', 'The tournament owner cannot be removed');
      }
      const timestamp = now();
      await store.updateTournamentMember(target.id, {
        status: 'removed',
        updated_at: timestamp,
      });
      await audit(req, 'tournament.member_removed', 'tournament', tournament.id, {
        memberId: target.id,
      });
      if (target.user_id) {
        await notify('tournament.member_removed', target.user_id, {
          tournamentId: tournament.id,
          actorUserId: req.user.sub,
          note: `You were removed from ${tournament.name}`,
          dedupeKey: `tournament.member_removed:${target.id}:${timestamp}`,
          extra: { memberId: target.id },
        });
        await drainOutbox();
      }
      res.json({ ok: true });
    }),
  );

  /* ------------------------------------------------------- announcements */

  function validateAnnouncementFields(body, { partial = false, access, tournament }) {
    const out = {};
    if (!partial || body.title !== undefined) {
      out.title = validateString(body.title, 'title', { min: 3, max: 120 });
    }
    if (!partial || body.message !== undefined) {
      out.message = validateString(body.message, 'message', { min: 1, max: 4000 });
    }
    if (body.category !== undefined || !partial) {
      const category = String(body.category ?? 'general').trim().toLowerCase();
      if (!ANNOUNCEMENT_CATEGORY_SET.has(category)) {
        throw ApiError.validation('Invalid announcement category', { field: 'category' });
      }
      out.category = category;
    }
    if (body.pinned !== undefined) {
      if (body.pinned === true && !hasTournamentPermission(access, 'manage_announcements')) {
        throw ApiError.forbidden('Only tournament managers can pin announcements');
      }
      out.pinned = Boolean(body.pinned);
    }
    const imageUrl = optionalHttpUrl(body.imageUrl, 'imageUrl');
    if (imageUrl !== undefined) out.image_url = imageUrl;
    const attachmentUrl = optionalHttpUrl(body.attachmentUrl, 'attachmentUrl');
    if (attachmentUrl !== undefined) out.attachment_url = attachmentUrl;
    if (body.scheduledAt !== undefined) {
      if (body.scheduledAt === null || body.scheduledAt === '') out.scheduled_at = null;
      else {
        const ts = validateInt(body.scheduledAt, 'scheduledAt', { min: 0, max: 4_000_000_000_000 });
        if (ts > 0 && ts <= now()) {
          throw ApiError.validation('scheduledAt must be in the future', { field: 'scheduledAt' });
        }
        out.scheduled_at = ts;
      }
    }
    void tournament;
    return out;
  }

  async function hydrateAnnouncement(row) {
    const list = await store.listTournamentAnnouncements(row.tournament_id);
    return (list || []).find((a) => a.id === row.id) || row;
  }

  router.get(
    '/tournaments/:id/announcements',
    optionalAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournament(req.params.id);
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      const member = access.authenticated && (access.member || access.owner);
      if (tournament.state === 'draft' && !member) throw ApiError.notFound('Tournament not found');
      const manager =
        hasTournamentPermission(access, 'manage_announcements') ||
        hasTournamentPermission(access, 'approve_announcements');
      const rows = await store.listTournamentAnnouncements(tournament.id);
      const timestamp = now();
      const visible = [];
      for (const row of rows || []) {
        const isPublished = row.status === 'published' && Number(row.published_at || 0) <= timestamp;
        const isOwn = Boolean(req.user?.sub && row.created_by === req.user.sub);
        if (manager || (isOwn && member && row.status !== 'published')) {
          visible.push(publicAnnouncement(row, { manager: true }));
        } else if (isPublished) {
          visible.push(publicAnnouncement(row, { manager: false }));
        } else if (isOwn) {
          visible.push(publicAnnouncement(row, { manager: true }));
        }
      }
      res.json({ items: visible });
    }),
  );

  router.post(
    '/tournaments/:id/announcements',
    requireAuth,
    announcementLimiter,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournament(req.params.id);
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      if (tournament.state === 'draft' && !hasTournamentPermission(access, 'manage_announcements')) {
        throw ApiError.notFound('Tournament not found');
      }
      if (['completed', 'cancelled'].includes(tournament.state) && !access.owner) {
        throw ApiError.conflict('TOURNAMENT_LOCKED', 'Only the owner can post announcements after completion');
      }
      const canManage = hasTournamentPermission(access, 'manage_announcements');
      const canSubmit = canManage || access.permissions.has('submit_announcements');
      if (!canSubmit) {
        throw ApiError.forbidden('You cannot create announcements for this tournament');
      }
      const body = req.body || {};
      const requested = String(body.status || '').trim().toLowerCase();
      if (requested && !['draft', 'published', 'submitted'].includes(requested)) {
        throw ApiError.validation('status must be draft or published', { field: 'status' });
      }
      const fields = validateAnnouncementFields(body, { partial: false, access, tournament });
      const timestamp = now();
      const wantPublish = canManage && (requested === 'published' || (!requested && body.publish !== false));
      let status;
      let publishedAt = null;
      let approvedBy = null;
      if (canManage) {
        if (wantPublish) {
          status = 'published';
          publishedAt = fields.scheduled_at && fields.scheduled_at > timestamp ? fields.scheduled_at : timestamp;
          approvedBy = req.user.sub;
        } else {
          status = 'draft';
        }
      } else {
        if (requested === 'published' || body.publish === true) {
          throw ApiError.forbidden('Only authorised organisers can publish announcements');
        }
        status = 'pending_approval';
      }
      const row = await store.createTournamentAnnouncement({
        id: rid('tann'),
        tournament_id: tournament.id,
        title: fields.title,
        message: fields.message,
        category: fields.category,
        status,
        pinned: fields.pinned ?? false,
        image_url: fields.image_url ?? '',
        attachment_url: fields.attachment_url ?? '',
        scheduled_at: fields.scheduled_at ?? null,
        created_by: req.user.sub,
        approved_by: approvedBy,
        published_at: publishedAt,
        rejection_reason: '',
        created_at: timestamp,
      });
      await audit(req, 'tournament.announcement_created', 'tournament', tournament.id, {
        announcementId: row.id,
        status,
      });
      if (status === 'pending_approval') {
        const owner = tournament.owner_user_id || tournament.created_by;
        await notify('tournament.announcement_submitted', owner, {
          tournamentId: tournament.id,
          actorUserId: req.user.sub,
          note: `New announcement awaiting approval: ${row.title}`,
          dedupeKey: `tournament.announcement_submitted:${row.id}`,
          extra: { announcementId: row.id },
        });
        await drainOutbox();
      } else if (status === 'published') {
        const recipients = (await activeMemberRecipientIds(tournament)).filter((id) => id !== req.user.sub);
        for (const recipient of recipients) {
          await notify('tournament.announcement_published', recipient, {
            tournamentId: tournament.id,
            actorUserId: req.user.sub,
            note: row.title,
            dedupeKey: `tournament.announcement_published:${row.id}:${recipient}`,
            extra: { announcementId: row.id, category: row.category },
          });
        }
        await drainOutbox();
      }
      const hydrated = await hydrateAnnouncement(row);
      res.status(201).json({ announcement: publicAnnouncement(hydrated, { manager: true }) });
    }),
  );

  router.patch(
    '/tournaments/:id/announcements/:announcementId',
    requireAuth,
    announcementLimiter,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournament(req.params.id);
      const announcement = await store.getTournamentAnnouncement(String(req.params.announcementId));
      if (!announcement || announcement.tournament_id !== tournament.id) {
        throw ApiError.notFound('Announcement not found');
      }
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      const canManage = hasTournamentPermission(access, 'manage_announcements');
      const isCreator = announcement.created_by === req.user.sub;
      const creatorEditable =
        isCreator &&
        access.permissions.has('submit_announcements') &&
        ['draft', 'pending_approval', 'rejected'].includes(announcement.status);
      if (!canManage && !creatorEditable) {
        throw ApiError.forbidden('You cannot edit this announcement');
      }
      const body = req.body || {};
      const fields = validateAnnouncementFields(body, { partial: true, access, tournament });
      const timestamp = now();
      if (body.status !== undefined) {
        const next = String(body.status).trim().toLowerCase();
        if (!canManage && next !== 'pending_approval') {
          throw ApiError.forbidden('Only authorised organisers can change announcement status');
        }
        if (canManage) {
          if (!['draft', 'published', 'archived'].includes(next)) {
            throw ApiError.validation('status must be draft, published or archived', { field: 'status' });
          }
          if (next === 'draft' && announcement.status === 'published') {
            throw ApiError.conflict('INVALID_STATUS_TRANSITION', 'Archive a published announcement instead');
          }
          fields.status = next;
          if (next === 'published') {
            fields.approved_by = announcement.approved_by || req.user.sub;
            fields.published_at =
              fields.scheduled_at && fields.scheduled_at > timestamp
                ? fields.scheduled_at
                : timestamp;
            fields.rejection_reason = '';
          }
          if (next === 'archived') fields.published_at = announcement.published_at || null;
        }
      } else if (!canManage && creatorEditable) {
        fields.status = 'pending_approval';
        fields.rejection_reason = '';
      }
      fields.updated_at = timestamp;
      const updated = await store.updateTournamentAnnouncement(announcement.id, fields);
      await audit(req, 'tournament.announcement_updated', 'tournament', tournament.id, {
        announcementId: announcement.id,
        fields: Object.keys(fields).filter((k) => k !== 'updated_at'),
      });
      if (fields.status === 'published' && announcement.status !== 'published') {
        const recipients = (await activeMemberRecipientIds(tournament)).filter((id) => id !== req.user.sub);
        for (const recipient of recipients) {
          await notify('tournament.announcement_published', recipient, {
            tournamentId: tournament.id,
            actorUserId: req.user.sub,
            note: updated.title,
            dedupeKey: `tournament.announcement_published:${updated.id}:${recipient}`,
            extra: { announcementId: updated.id, category: updated.category },
          });
        }
        await drainOutbox();
      }
      const hydrated = await hydrateAnnouncement(updated);
      res.json({ announcement: publicAnnouncement(hydrated, { manager: true }) });
    }),
  );

  router.post(
    '/tournaments/:id/announcements/:announcementId/approve',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournament(req.params.id);
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      assertPermission(access, 'approve_announcements', 'Only authorised organisers can approve announcements');
      const announcement = await store.getTournamentAnnouncement(String(req.params.announcementId));
      if (!announcement || announcement.tournament_id !== tournament.id) {
        throw ApiError.notFound('Announcement not found');
      }
      if (announcement.status !== 'pending_approval') {
        throw ApiError.conflict('NOT_PENDING_APPROVAL', 'Only pending announcements can be approved');
      }
      const timestamp = now();
      await store.insertAnnouncementApproval({
        id: rid('tappr'),
        announcement_id: announcement.id,
        reviewer_id: req.user.sub,
        decision: 'approve',
        rejection_reason: '',
        reviewed_at: timestamp,
      });
      const updated = await store.updateTournamentAnnouncement(announcement.id, {
        status: 'approved',
        approved_by: req.user.sub,
        rejection_reason: '',
        published_at: null,
        updated_at: timestamp,
      });
      await audit(req, 'tournament.announcement_approved', 'tournament', tournament.id, {
        announcementId: announcement.id,
      });
      if (announcement.created_by) {
        await notify('tournament.announcement_approved', announcement.created_by, {
          tournamentId: tournament.id,
          actorUserId: req.user.sub,
          note: `Your announcement was approved: ${announcement.title}`,
          dedupeKey: `tournament.announcement_approved:${announcement.id}`,
          extra: { announcementId: announcement.id },
        });
        await drainOutbox();
      }
      const hydrated = await hydrateAnnouncement(updated);
      res.json({ announcement: publicAnnouncement(hydrated, { manager: true }) });
    }),
  );

  router.post(
    '/tournaments/:id/announcements/:announcementId/reject',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournament(req.params.id);
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      assertPermission(access, 'approve_announcements', 'Only authorised organisers can reject announcements');
      const announcement = await store.getTournamentAnnouncement(String(req.params.announcementId));
      if (!announcement || announcement.tournament_id !== tournament.id) {
        throw ApiError.notFound('Announcement not found');
      }
      if (!['pending_approval', 'approved'].includes(announcement.status)) {
        throw ApiError.conflict('NOT_REVIEWABLE', 'Only pending or approved announcements can be rejected');
      }
      const reason = req.body?.reason ?? req.body?.rejectionReason ?? '';
      const rejectionReason = reason
        ? validateString(String(reason), 'reason', { min: 1, max: 500 })
        : 'Rejected by organiser';
      const timestamp = now();
      await store.insertAnnouncementApproval({
        id: rid('tappr'),
        announcement_id: announcement.id,
        reviewer_id: req.user.sub,
        decision: 'reject',
        rejection_reason: rejectionReason,
        reviewed_at: timestamp,
      });
      const updated = await store.updateTournamentAnnouncement(announcement.id, {
        status: 'rejected',
        approved_by: req.user.sub,
        rejection_reason: rejectionReason,
        published_at: null,
        updated_at: timestamp,
      });
      await audit(req, 'tournament.announcement_rejected', 'tournament', tournament.id, {
        announcementId: announcement.id,
      });
      if (announcement.created_by) {
        await notify('tournament.announcement_rejected', announcement.created_by, {
          tournamentId: tournament.id,
          actorUserId: req.user.sub,
          note: `Your announcement was rejected: ${rejectionReason}`,
          dedupeKey: `tournament.announcement_rejected:${announcement.id}:${timestamp}`,
          extra: { announcementId: announcement.id, rejectionReason },
        });
        await drainOutbox();
      }
      const hydrated = await hydrateAnnouncement(updated);
      res.json({ announcement: publicAnnouncement(hydrated, { manager: true }) });
    }),
  );

  router.post(
    '/tournaments/:id/announcements/:announcementId/publish',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournament(req.params.id);
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      const allowed =
        hasTournamentPermission(access, 'manage_announcements') ||
        hasTournamentPermission(access, 'approve_announcements');
      if (!allowed) throw ApiError.forbidden('Only authorised organisers can publish announcements');
      const announcement = await store.getTournamentAnnouncement(String(req.params.announcementId));
      if (!announcement || announcement.tournament_id !== tournament.id) {
        throw ApiError.notFound('Announcement not found');
      }
      if (announcement.status === 'published') {
        return res.json({ announcement: publicAnnouncement(announcement, { manager: true }) });
      }
      if (!['approved', 'draft'].includes(announcement.status)) {
        throw ApiError.conflict('NOT_PUBLISHABLE', 'Approve the announcement before publishing');
      }
      if (['completed', 'cancelled'].includes(tournament.state) && !access.owner) {
        throw ApiError.conflict('TOURNAMENT_LOCKED', 'Only the owner can publish after completion');
      }
      const timestamp = now();
      const scheduledAt = req.body?.scheduledAt !== undefined
        ? req.body.scheduledAt === null || req.body.scheduledAt === ''
          ? null
          : validateInt(req.body.scheduledAt, 'scheduledAt', { min: 0, max: 4_000_000_000_000 })
        : announcement.scheduled_at;
      if (scheduledAt && scheduledAt > 0 && scheduledAt <= timestamp) {
        throw ApiError.validation('scheduledAt must be in the future', { field: 'scheduledAt' });
      }
      const publishedAt = scheduledAt && scheduledAt > timestamp ? scheduledAt : timestamp;
      const updated = await store.updateTournamentAnnouncement(announcement.id, {
        status: 'published',
        approved_by: announcement.approved_by || req.user.sub,
        published_at: publishedAt,
        scheduled_at: scheduledAt ?? null,
        rejection_reason: '',
        updated_at: timestamp,
      });
      await audit(req, 'tournament.announcement_published', 'tournament', tournament.id, {
        announcementId: announcement.id,
        scheduled: publishedAt > timestamp,
      });
      const recipients = (await activeMemberRecipientIds(tournament)).filter((id) => id !== req.user.sub);
      for (const recipient of recipients) {
        await notify('tournament.announcement_published', recipient, {
          tournamentId: tournament.id,
          actorUserId: req.user.sub,
          note: updated.title,
          dedupeKey: `tournament.announcement_published:${updated.id}:${recipient}`,
          extra: { announcementId: updated.id, category: updated.category },
        });
      }
      await drainOutbox();
      const hydrated = await hydrateAnnouncement(updated);
      res.json({ announcement: publicAnnouncement(hydrated, { manager: true }) });
    }),
  );

  router.delete(
    '/tournaments/:id/announcements/:announcementId',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await loadTournament(req.params.id);
      const announcement = await store.getTournamentAnnouncement(String(req.params.announcementId));
      if (!announcement || announcement.tournament_id !== tournament.id) {
        throw ApiError.notFound('Announcement not found');
      }
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      const canManage = hasTournamentPermission(access, 'manage_announcements');
      const ownPending =
        announcement.created_by === req.user.sub &&
        access.permissions.has('submit_announcements') &&
        ['draft', 'pending_approval', 'rejected'].includes(announcement.status);
      if (!canManage && !ownPending) {
        throw ApiError.forbidden('You cannot delete this announcement');
      }
      await store.deleteTournamentAnnouncement(announcement.id);
      await audit(req, 'tournament.announcement_deleted', 'tournament', tournament.id, {
        announcementId: announcement.id,
      });
      res.json({ ok: true });
    }),
  );
}
