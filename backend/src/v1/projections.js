/**
 * Allowlisted public/private projections.
 *
 * Never spread raw DB rows into a public response: these functions are the only
 * place that decides which columns leave the server.
 */

const num = (value) => (value == null ? null : Number(value));

export function publicUser(row) {
  if (!row) return null;
  return {
    id: row.id,
    username: row.username || '',
    name: row.name || '',
    avatarUrl: row.avatar_url || '',
    bio: row.bio || '',
    city: row.city || '',
    accountType: row.account_type || 'player',
    createdAt: num(row.created_at),
  };
}

/** Self projection — adds account fields, still excludes password_hash and internal flags. */
export function selfUser(row) {
  if (!row) return null;
  return {
    ...publicUser(row),
    email: row.email || '',
    phoneE164: row.phone_e164 || '',
    role: row.role || 'player',
    onboardingCompleted: Boolean(row.onboarding_completed_at),
    termsVersion: row.terms_version || null,
  };
}

export function publicPlayer(row) {
  if (!row) return null;
  return {
    id: row.id,
    name: row.name || '',
    role: row.role || 'batter',
    teamId: row.team_id ?? null,
  };
}

export function publicTeam(row, players = null) {
  if (!row) return null;
  const out = {
    id: row.id,
    name: row.name || '',
    shortName: row.short_name || '',
    color: Number(row.color ?? 0),
    city: row.city || '',
    logoUrl: row.logo_url || '',
    captainPlayerId: row.captain_player_id ?? null,
    createdAt: num(row.created_at),
  };
  if (Array.isArray(players)) out.players = players.map(publicPlayer);
  return out;
}

export function managerTeam(row, players = null) {
  if (!row) return null;
  return { ...publicTeam(row, players), ownerUserId: row.owner_user_id ?? null };
}

export function publicTournament(row, { matchCount } = {}) {
  if (!row) return null;
  const out = {
    id: row.id,
    name: row.name || '',
    city: row.city || '',
    ground: row.ground || '',
    category: row.category || 'OPEN',
    ballType: row.ball_type || 'Tennis',
    pitchType: row.pitch_type || 'Turf',
    startDate: num(row.start_date),
    endDate: num(row.end_date),
    bannerUrl: row.banner_url || '',
    logoUrl: row.logo_url || '',
    teamTarget: Number(row.team_target || 0),
    needsOfficials: Boolean(row.needs_officials),
    matchTypes: Array.isArray(row.match_types) ? row.match_types : [],
    rounds: Array.isArray(row.rounds) ? row.rounds : [],
    groups: Array.isArray(row.groups) ? row.groups : [],
    heroes: row.heroes && typeof row.heroes === 'object' ? row.heroes : {},
    sponsors: Array.isArray(row.sponsors) ? row.sponsors : [],
    state: row.state || 'published',
    registrationState: row.registration_state || 'closed',
    registrationOpen:
      (row.state === 'published' || row.state === 'in_progress') &&
      row.registration_state === 'open',
    capacity: Number(row.capacity || 0),
    rulesVersion: Number(row.rules_version || 1),
    squadLockAt: row.squad_lock_at != null ? Number(row.squad_lock_at) : null,
    registrationClosesAt:
      row.registration_closes_at != null ? Number(row.registration_closes_at) : null,
    createdAt: num(row.created_at),
  };
  if (matchCount !== undefined) out.matchCount = Number(matchCount || 0);
  return out;
}

/** Organiser-scoped projection; includes contact fields only for a verified manager. */
export function managerTournament(row, { matchCount } = {}) {
  if (!row) return null;
  return {
    ...publicTournament(row, { matchCount }),
    organiserName: row.organiser_name || '',
    organiserNumber: row.organiser_number || '',
    organiserEmail: row.organiser_email || '',
    createdBy: row.created_by ?? null,
    ownerUserId: row.owner_user_id ?? null,
  };
}

export function publicMatch(row, { teamA = null, teamB = null } = {}) {
  if (!row) return null;
  return {
    matchId: row.id,
    status: row.status || 'setup',
    overs: Number(row.overs ?? 0),
    venue: row.venue || '',
    tournament: row.tournament || 'ActiScore League',
    overlaySlug: row.overlay_slug || '',
    overlayName: row.overlay_name || '',
    resultText: row.result_text || '',
    teamA: publicTeam(teamA),
    teamB: publicTeam(teamB),
    createdAt: num(row.created_at),
    updatedAt: num(row.updated_at),
  };
}

export function publicSession(row, currentSessionId = null) {
  if (!row) return null;
  return {
    id: row.id,
    createdAt: num(row.created_at),
    lastUsedAt: num(row.last_used_at),
    expiresAt: num(row.expires_at),
    revokedAt: num(row.revoked_at),
    userAgent: String(row.user_agent || '').slice(0, 160),
    current: currentSessionId ? row.id === currentSessionId : false,
  };
}
