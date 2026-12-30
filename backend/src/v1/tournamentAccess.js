import { isAdmin } from './policy.js';
import { maskPhone } from '../security/crypto.js';

/**
 * Tournament collaboration authorization model.
 *
 * Roles: owner, co_organizer, scorer, captain, manager, player, viewer.
 * Co-organizers receive ONLY explicitly granted permissions (least privilege).
 * The owner always has every permission. The server checks these permissions on
 * every protected route; hiding UI controls is never treated as security.
 */
export const TOURNAMENT_ROLES = Object.freeze([
  'owner',
  'co_organizer',
  'scorer',
  'captain',
  'manager',
  'player',
  'viewer',
]);

export const INVITABLE_ROLES = Object.freeze([
  'co_organizer',
  'scorer',
  'captain',
  'manager',
  'player',
  'viewer',
]);

export const TOURNAMENT_PERMISSIONS = Object.freeze([
  'manage_tournament',
  'manage_members',
  'manage_registrations',
  'manage_teams',
  'manage_fixtures',
  'manage_rules',
  'manage_announcements',
  'approve_announcements',
  'submit_announcements',
  'score_matches',
  'manage_gallery',
]);

export const PERMISSION_SET = new Set(TOURNAMENT_PERMISSIONS);

/** Default capabilities implied by a role (explicit grants add to these). */
export const ROLE_DEFAULT_PERMISSIONS = Object.freeze({
  owner: [...TOURNAMENT_PERMISSIONS],
  co_organizer: [],
  scorer: ['score_matches'],
  captain: ['submit_announcements'],
  manager: ['submit_announcements'],
  player: [],
  viewer: [],
});

export const ANNOUNCEMENT_CATEGORIES = Object.freeze([
  'general',
  'match_update',
  'schedule_change',
  'registration',
  'ground_venue_update',
  'important_notice',
  'result_winner',
]);

export const ANNOUNCEMENT_CATEGORY_SET = new Set(ANNOUNCEMENT_CATEGORIES);
export const ANNOUNCEMENT_STATUSES = Object.freeze([
  'draft',
  'pending_approval',
  'approved',
  'published',
  'rejected',
  'archived',
]);

export function normalizePermissions(list) {
  if (!Array.isArray(list)) return [];
  return [...new Set(list.map((p) => String(p).trim()).filter((p) => PERMISSION_SET.has(p)))];
}

function tournamentOwnerId(row) {
  return row?.owner_user_id || row?.created_by || null;
}

export function isTournamentOwner(user, tournament) {
  if (!user?.sub || !tournament) return false;
  if (isAdmin(user)) return true;
  const owner = tournamentOwnerId(tournament);
  return Boolean(owner && owner === user.sub);
}

/**
 * Resolve a user's effective role + permission set for one tournament.
 * Never throws for anonymous/non-member viewers; callers decide whether an
 * action needs a permission.
 */
export async function resolveTournamentAccess({ store, user, tournament }) {
  if (!tournament) {
    return { role: 'viewer', permissions: new Set(), member: null, authenticated: false };
  }
  if (!user?.sub) {
    return {
      role: 'viewer',
      permissions: new Set(),
      member: null,
      authenticated: false,
      owner: false,
    };
  }
  if (isTournamentOwner(user, tournament)) {
    let member = null;
    try {
      member = (await store.findActiveTournamentMember?.(tournament.id, user.sub)) || null;
    } catch {
      member = null;
    }
    return {
      role: 'owner',
      permissions: new Set(TOURNAMENT_PERMISSIONS),
      member,
      authenticated: true,
      owner: true,
    };
  }
  const member = (await store.findActiveTournamentMember(tournament.id, user.sub)) || null;
  if (!member || member.status !== 'active') {
    return {
      role: 'viewer',
      permissions: new Set(),
      member: null,
      authenticated: true,
      owner: false,
    };
  }
  const role = TOURNAMENT_ROLES.includes(member.role) ? member.role : 'viewer';
  const perms = new Set(ROLE_DEFAULT_PERMISSIONS[role] || []);
  if (role === 'co_organizer' || role === 'scorer') {
    try {
      const rows = await store.listTournamentMemberPermissions([member.id]);
      for (const row of rows || []) {
        if (row.granted !== false && PERMISSION_SET.has(row.permission_key)) {
          perms.add(row.permission_key);
        }
      }
    } catch {
      /* store without permission table: role defaults only */
    }
  }
  return {
    role,
    permissions: perms,
    member,
    authenticated: true,
    owner: role === 'owner',
  };
}

export function hasTournamentPermission(access, permission) {
  if (!access) return false;
  if (access.role === 'owner' || access.permissions?.has('manage_tournament')) {
    // manage_tournament is owner-only; co-organizers cannot be granted it.
    return true;
  }
  return Boolean(access.permissions?.has(permission));
}

export function accessProjection(access, tournament) {
  return {
    tournamentId: tournament?.id || null,
    role: access?.role || 'viewer',
    authenticated: Boolean(access?.authenticated),
    owner: Boolean(access?.owner),
    permissions: [...(access?.permissions || [])].sort(),
    memberId: access?.member?.id || null,
    teamId: access?.member?.team_id || null,
    canManageTournament: Boolean(access?.owner),
    canManageMembers: hasTournamentPermission(access, 'manage_members'),
    canManageRegistrations: hasTournamentPermission(access, 'manage_registrations'),
    canManageTeams: hasTournamentPermission(access, 'manage_teams'),
    canManageFixtures: hasTournamentPermission(access, 'manage_fixtures'),
    canManageRules: hasTournamentPermission(access, 'manage_rules'),
    canManageAnnouncements: hasTournamentPermission(access, 'manage_announcements'),
    canApproveAnnouncements: hasTournamentPermission(access, 'approve_announcements'),
    canSubmitAnnouncements: Boolean(
      access?.permissions?.has('submit_announcements') ||
        access?.role === 'captain' ||
        access?.role === 'manager',
    ),
    canManageGallery: hasTournamentPermission(access, 'manage_gallery'),
    canScoreMatches: Boolean(access?.permissions?.has('score_matches')),
  };
}

export function publicMember(row) {
  if (!row) return null;
  const role = TOURNAMENT_ROLES.includes(row.role) ? row.role : 'viewer';
  return {
    id: row.id,
    tournamentId: row.tournament_id,
    userId: row.user_id || null,
    name: row.user_name || '',
    username: row.user_username || '',
    avatarUrl: row.user_avatar || '',
    role,
    status: row.status,
    teamId: row.team_id || null,
    teamName: row.team_name || '',
    invitedBy: row.invited_by || null,
    permissions: Array.isArray(row.permissions)
      ? row.permissions
      : Array.isArray(row.permissionKeys)
        ? row.permissionKeys
        : [],
    createdAt: Number(row.created_at || 0),
    updatedAt: Number(row.updated_at || 0),
  };
}

export function invitationStatus(row, nowMs) {
  if (row.revoked_at) return 'revoked';
  if (row.accepted_at) return 'accepted';
  if (Number(row.expires_at) <= nowMs) return 'expired';
  return 'pending';
}

export function publicTournamentInvitation(row, nowMs) {
  if (!row) return null;
  return {
    id: row.id,
    tournamentId: row.tournament_id,
    invitedUserId: row.invited_user_id || null,
    invitedUserName: row.invited_user_name || '',
    invitedUserUsername: row.invited_user_username || '',
    phoneMasked: row.phone_e164 ? maskPhone(row.phone_e164) : null,
    role: row.role,
    teamId: row.team_id || null,
    permissions: Array.isArray(row.permissions) ? row.permissions : [],
    status: invitationStatus(row, nowMs),
    expiresAt: Number(row.expires_at || 0),
    acceptedAt: row.accepted_at ? Number(row.accepted_at) : null,
    revokedAt: row.revoked_at ? Number(row.revoked_at) : null,
    createdAt: Number(row.created_at || 0),
  };
}

/** Public announcement projection. Never includes rejection reason/private IDs. */
export function publicAnnouncement(row, { manager = false } = {}) {
  if (!row) return null;
  const out = {
    id: row.id,
    tournamentId: row.tournament_id,
    title: row.title,
    message: row.message,
    category: row.category || 'general',
    status: row.status,
    pinned: Boolean(row.pinned),
    imageUrl: row.image_url || '',
    attachmentUrl: row.attachment_url || '',
    scheduledAt: row.scheduled_at != null ? Number(row.scheduled_at) : null,
    createdBy: row.created_by || null,
    createdByName: row.creator_name || row.creator_username || 'Tournament organiser',
    approvedBy: row.approved_by || null,
    approvedByName: row.approver_name || '',
    publishedAt: row.published_at != null ? Number(row.published_at) : null,
    createdAt: Number(row.created_at || 0),
    updatedAt: Number(row.updated_at || 0),
  };
  if (manager) {
    out.rejectionReason = row.rejection_reason || '';
    out.pendingApproval = row.status === 'pending_approval';
  }
  return out;
}

export function publicApprovedTeam(registrationRow, rosterRows = []) {
  return {
    registrationId: registrationRow.id,
    team: {
      id: registrationRow.team_id,
      name: registrationRow.team_name || '',
      shortName: registrationRow.team_short_name || '',
      color: Number(registrationRow.team_color ?? 0),
    },
    roster: (rosterRows || []).map((r) => ({
      playerId: r.player_id,
      name: r.name || '',
      role: r.role || '',
      battingOrder: Number(r.batting_order || 0),
    })),
  };
}
