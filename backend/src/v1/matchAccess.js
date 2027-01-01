import { isAdmin } from './policy.js';
import { hasTournamentPermission, resolveTournamentAccess } from './tournamentAccess.js';

/**
 * Who may score a match and who manages it.
 *  - tournament match: the organiser manages it, the organiser's scorers score it
 *  - any other match: only the person who created it
 *  - whoever the scorer asked to go on scores it as well (scorerInvites.js)
 */
export async function matchAccess({ store, user, match }) {
  if (!user?.sub || !match) return { canScore: false, canManage: false };
  if (isAdmin(user)) return { canScore: true, canManage: true };
  const tournament = match.tournament_id ? await store.getTournament(match.tournament_id) : null;
  let canManage;
  let canScore;
  if (tournament) {
    const access = await resolveTournamentAccess({ store, user, tournament });
    canManage = hasTournamentPermission(access, 'manage_fixtures');
    canScore = canManage || hasTournamentPermission(access, 'score_matches');
  } else {
    canManage = canScore = Boolean(match.created_by) && match.created_by === user.sub;
  }
  const invited = !canManage && (await store.isMatchScorer(match.id, user.sub));
  return { canScore: canScore || invited, canManage, invited };
}

/** Stands in for a phone's device id while the admin panel scores a match. */
export const CONSOLE_DEVICE = 'console';

const TRUST_MS = 60_000;
const scorers = new Map();

/**
 * The phone whose last save was accepted. Its next ball goes to the overlay at
 * once; the database still checks every save.
 */
export const currentScorer = {
  set(matchId, holder, at = Date.now()) {
    if (scorers.size > 1000) scorers.clear();
    scorers.set(String(matchId), { holder, at });
  },
  is(matchId, holder, at = Date.now()) {
    const known = scorers.get(String(matchId));
    return Boolean(known && known.holder === holder && at - known.at < TRUST_MS);
  },
  clear(matchId) {
    scorers.delete(String(matchId));
  },
};
