import { ApiError } from './http.js';

/**
 * Server-side resource policies. Every mutation in /api/v1 must pass through
 * one of these checks — UI visibility is never the control.
 *
 * `user` is the verified access-token payload: { sub, role, name, sid }.
 */

const ADMIN_ROLES = new Set(['admin', 'superadmin']);

export const isAdmin = (user) =>
  Boolean(user && ADMIN_ROLES.has(String(user.role || '').toLowerCase()));

/** Team owner (or platform admin) may manage a team. Legacy rows with no owner are admin-only. */
export function canManageTeam(user, team) {
  if (!user?.sub || !team) return false;
  if (isAdmin(user)) return true;
  return Boolean(team.owner_user_id) && team.owner_user_id === user.sub;
}

/** Tournament organiser (created_by) or platform admin. Untracked legacy rows are admin-only. */
export function canManageTournament(user, tournament) {
  if (!user?.sub || !tournament) return false;
  if (isAdmin(user)) return true;
  if (tournament.owner_user_id && tournament.owner_user_id === user.sub) return true;
  return Boolean(tournament.created_by) && tournament.created_by === user.sub;
}

/** Match creator/admin may manage a standalone match. Extended in later phases (scorer lease). */
export function canManageMatch(user, match) {
  if (!user?.sub || !match) return false;
  if (isAdmin(user)) return true;
  return Boolean(match.created_by) && match.created_by === user.sub;
}

export function assertCanManageTeam(user, team) {
  if (!team) throw ApiError.notFound('Team not found');
  if (!canManageTeam(user, team)) throw ApiError.forbidden('Only the team owner can change this team');
  return true;
}

export function assertCanManageTournament(user, tournament) {
  if (!tournament) throw ApiError.notFound('Tournament not found');
  if (!canManageTournament(user, tournament)) {
    throw ApiError.forbidden('Only the tournament organiser can change this tournament');
  }
  return true;
}

export function assertCanManageMatch(user, match) {
  if (!match) throw ApiError.notFound('Match not found');
  if (!canManageMatch(user, match)) {
    throw ApiError.forbidden('You do not have permission to manage this match');
  }
  return true;
}
