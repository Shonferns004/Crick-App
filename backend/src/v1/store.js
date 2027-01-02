import { randomBytes } from 'node:crypto';
import { many, one, pool, q } from '../db.js';
import { sideDb } from '../sideDb.js';
import { createAccountStore } from './accountStore.js';
import { createCommunityStore } from './communityStore.js';
import { createSocialStore } from './socialStore.js';
import { createStoryStore } from './storyStore.js';
import { createTeamStore } from './teamStore.js';

/**
 * PostgreSQL data access for /api/v1. Every method is an explicit query with
 * bound parameters; routes never build SQL. Tests substitute an in-memory store
 * with the same method names.
 */

const USER_COLUMNS = {
  name: 'name',
  email: 'email',
  username: 'username',
  bio: 'bio',
  city: 'city',
  avatarUrl: 'avatar_url',
  phoneE164: 'phone_e164',
  onboardingCompletedAt: 'onboarding_completed_at',
  termsVersion: 'terms_version',
  termsAcceptedAt: 'terms_accepted_at',
};

const TEAM_COLUMNS = {
  name: 'name',
  shortName: 'short_name',
  color: 'color',
  city: 'city',
  logoUrl: 'logo_url',
};

const TOURNAMENT_COLUMNS = {
  name: 'name',
  city: 'city',
  ground: 'ground',
  organiserName: 'organiser_name',
  organiserNumber: 'organiser_number',
  organiserEmail: 'organiser_email',
  category: 'category',
  ballType: 'ball_type',
  pitchType: 'pitch_type',
  bannerUrl: 'banner_url',
  logoUrl: 'logo_url',
  teamTarget: 'team_target',
  needsOfficials: 'needs_officials',
  rounds: 'rounds',
  groups: 'groups',
  heroes: 'heroes',
  sponsors: 'sponsors',
  startDate: 'start_date',
  endDate: 'end_date',
  capacity: 'capacity',
  state: 'state',
  registrationState: 'registration_state',
  rulesVersion: 'rules_version',
  ownerUserId: 'owner_user_id',
  matchTypes: 'match_types',
  squadLockAt: 'squad_lock_at',
  registrationClosesAt: 'registration_closes_at',
};
const TOURNAMENT_JSON = new Set(['rounds', 'groups', 'heroes', 'sponsors', 'matchTypes']);

/** Saves a squad in the given order with a single query. */
const insertRoster = (client, registrationId, playerIds) =>
  client.query(
    `INSERT INTO registration_roster (registration_id, player_id, batting_order)
     SELECT $1, id, n FROM unnest($2::text[]) WITH ORDINALITY AS squad(id, n)
     ON CONFLICT DO NOTHING`,
    [registrationId, playerIds],
  );

/**
 * Joins a squad player to an account inside the caller's transaction. One
 * account holds one player per team and one player belongs to one account.
 */
async function linkPlayer(
  client,
  { teamId, playerId, userId, membershipId, role = 'player', invitedBy = null, timestamp },
) {
  const player = await client.query('SELECT id FROM players WHERE id = $1 AND team_id = $2 FOR UPDATE', [
    playerId,
    teamId,
  ]);
  if (!player.rowCount) return { error: 'PLAYER_NOT_FOUND' };
  const holder = await client.query(
    `SELECT * FROM team_memberships WHERE player_id = $1 AND state = 'active' AND user_id IS NOT NULL LIMIT 1`,
    [playerId],
  );
  if (holder.rowCount) {
    const membership = holder.rows[0];
    if (membership.team_id === teamId) {
      return membership.user_id === userId
        ? { membership, alreadyMember: true }
        : { error: 'PLAYER_ALREADY_LINKED' };
    }
    // The player has moved to another team since; the old link no longer counts.
    await client.query('UPDATE team_memberships SET player_id = NULL, updated_at = $2 WHERE id = $1', [
      membership.id,
      timestamp,
    ]);
  }
  const mine = await client.query(
    `SELECT * FROM team_memberships WHERE team_id = $1 AND user_id = $2 AND state = 'active' LIMIT 1 FOR UPDATE`,
    [teamId, userId],
  );
  if (mine.rowCount) {
    if (mine.rows[0].player_id) return { error: 'ACCOUNT_ALREADY_LINKED', membership: mine.rows[0] };
    const updated = await client.query(
      'UPDATE team_memberships SET player_id = $2, updated_at = $3 WHERE id = $1 RETURNING *',
      [mine.rows[0].id, playerId, timestamp],
    );
    return { membership: updated.rows[0], alreadyMember: true };
  }
  const created = await client.query(
    `INSERT INTO team_memberships
       (id, team_id, user_id, player_id, role, state, invited_by, created_at, updated_at)
     VALUES ($1,$2,$3,$4,$5,'active',$6,$7,$7) RETURNING *`,
    [membershipId, teamId, userId, playerId, role, invitedBy ?? null, timestamp],
  );
  return { membership: created.rows[0], alreadyMember: false };
}

async function updateAllowlisted(table, id, fields, columnMap, jsonColumns = new Set()) {
  const sets = [];
  const params = [];
  for (const [key, value] of Object.entries(fields || {})) {
    const column = columnMap[key];
    if (!column || value === undefined) continue;
    params.push(jsonColumns.has(key) ? JSON.stringify(value) : value);
    sets.push(`${column} = $${params.length}`);
  }
  if (!sets.length) return one(`SELECT * FROM ${table} WHERE id = $1`, [id]);
  params.push(id);
  return one(
    `UPDATE ${table} SET ${sets.join(', ')} WHERE id = $${params.length} RETURNING *`,
    params,
  );
}

const SESSION_INSERT = `
  INSERT INTO auth_sessions
    (id, user_id, family_id, refresh_hash, user_agent, ip_hash, created_at, last_used_at,
     expires_at, revoked_at, revoked_reason, replaced_by)
  VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)
`;
const sessionParams = (row) => [
  row.id,
  row.user_id,
  row.family_id,
  row.refresh_hash,
  row.user_agent || '',
  row.ip_hash || '',
  row.created_at,
  row.last_used_at ?? null,
  row.expires_at,
  row.revoked_at ?? null,
  row.revoked_reason ?? null,
  row.replaced_by ?? null,
];

const HIGHLIGHT_SELECT = `
  SELECT h.*, v.youtube_id, v.kind AS video_kind, v.started_at, v.offset_seconds,
         p.name AS player_name,
         t.name AS team_name, t.short_name AS team_short_name, t.color AS team_color,
         tr.name AS tournament_name,
         a.name AS team_a_name, b.name AS team_b_name,
         m.result_text, m.created_at AS match_created_at,
         ball.innings_number, ball.legal_before
    FROM highlights h
    JOIN matches m ON m.id = h.match_id
    LEFT JOIN LATERAL (
      SELECT i.number AS innings_number,
             (SELECT COUNT(*)::int FROM ball_events x
               WHERE x.innings_id = e.innings_id AND x.seq < e.seq AND x.voided_at IS NULL
                 AND (x.extra_type NOT IN ('wide', 'noBall', 'penalty')
                      OR (x.extra_type <> 'penalty' AND x.details->>'legal' = 'true'))) AS legal_before
        FROM ball_events e JOIN innings i ON i.id = e.innings_id
       WHERE e.id = h.ball_ref AND i.match_id = h.match_id
    ) ball ON TRUE
    LEFT JOIN match_videos v ON v.id = h.video_id
    LEFT JOIN players p ON p.id = h.player_id
    LEFT JOIN teams t ON t.id = h.team_id
    LEFT JOIN tournaments tr ON tr.id = h.tournament_id
    LEFT JOIN teams a ON a.id = m.team_a_id
    LEFT JOIN teams b ON b.id = m.team_b_id`;
/** Has a video, and a place in it that was set or can be worked out. */
const HIGHLIGHT_PLAYABLE =
  '(v.id IS NOT NULL AND (h.start_seconds IS NOT NULL OR (h.happened_at IS NOT NULL AND v.started_at IS NOT NULL)))';

/** [db] runs the single queries; whatever needs a transaction uses the main connections. */
export function createPgStore(db = { q, one, many }) {
  const { q, one, many } = db;
  return {
    ...createSocialStore(sideDb),
    ...createCommunityStore(sideDb),
    ...createTeamStore(sideDb),
    ...createStoryStore(sideDb),
    ...createAccountStore({ pool }),

    async ping() {
      const row = await one('SELECT 1 AS ok');
      return Boolean(row?.ok);
    },

    /* ------------------------------------------------------------- users */
    findUserById: (id) => one('SELECT * FROM users WHERE id = $1', [id]),
    findUserByEmail: (email) =>
      one('SELECT * FROM users WHERE lower(email) = lower($1) LIMIT 1', [String(email)]),
    findUserByUsername: (username) =>
      one('SELECT * FROM users WHERE lower(username) = lower($1) LIMIT 1', [String(username)]),
    updateUser: (id, fields) => updateAllowlisted('users', id, fields, USER_COLUMNS),

    /* ----------------------------------------------------------- players */
    findUserOfPlayer: (playerId) =>
      one(
        `SELECT u.* FROM team_memberships m JOIN users u ON u.id = m.user_id
          WHERE m.player_id = $1 AND m.state = 'active' LIMIT 1`,
        [playerId],
      ),
    getPlayer: (id) => one('SELECT id, name, role, team_id FROM players WHERE id = $1', [id]),
    createPlayer: (row) =>
      one(
        `INSERT INTO players (id, name, team_id, role, created_at)
         VALUES ($1,$2,$3,$4,$5) RETURNING id, name, role, team_id, created_at`,
        [row.id, row.name, row.team_id ?? null, row.role || 'batter', row.created_at],
      ),

    updatePlayer: (id, fields) =>
      one(
        `UPDATE players SET name = COALESCE($2, name), role = COALESCE($3, role)
          WHERE id = $1 RETURNING id, name, role, team_id, created_at`,
        [id, fields.name ?? null, fields.role ?? null],
      ),
    /** Someone who has played is kept without a team, so old scorecards stay complete. */
    async removePlayerFromTeam(teamId, playerId, timestamp) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        await client.query(
          `UPDATE team_memberships
              SET state = CASE WHEN role = 'player' THEN 'removed' ELSE state END,
                  left_at = CASE WHEN role = 'player' THEN $3::bigint ELSE left_at END,
                  player_id = NULL, updated_at = $3
            WHERE team_id = $1 AND player_id = $2 AND state = 'active'`,
          [teamId, playerId, timestamp],
        );
        await client.query('UPDATE teams SET captain_player_id = NULL WHERE id = $1 AND captain_player_id = $2', [teamId, playerId]);
        await client.query(
          `DELETE FROM registration_roster rr USING tournament_registrations r, tournaments t
            WHERE r.id = rr.registration_id AND t.id = r.tournament_id AND rr.player_id = $1
              AND r.follows_team AND t.state <> 'completed'`,
          [playerId],
        );
        const played = await client.query(
          `SELECT 1 WHERE EXISTS (SELECT 1 FROM match_players WHERE player_id = $1)
              OR EXISTS (SELECT 1 FROM registration_roster WHERE player_id = $1)
              OR EXISTS (SELECT 1 FROM ball_events
                          WHERE $1 IN (batter_id, non_striker_id, bowler_id, dismissed_player_id))`,
          [playerId],
        );
        await client.query(
          played.rowCount
            ? 'UPDATE players SET team_id = NULL WHERE id = $1'
            : 'DELETE FROM players WHERE id = $1',
          [playerId],
        );
        await client.query('COMMIT');
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },

    /* ------------------------------------------------------------- teams */
    teamInUse: async (id) =>
      Boolean(
        await one(
          `SELECT 1 AS used WHERE EXISTS (SELECT 1 FROM matches WHERE team_a_id = $1 OR team_b_id = $1)
              OR EXISTS (SELECT 1 FROM tournament_registrations
                          WHERE team_id = $1 AND status IN ('submitted', 'approved', 'waitlisted'))`,
          [id],
        ),
      ),
    listTeams: () => many('SELECT * FROM teams ORDER BY created_at DESC'),
    listTeamsByOwner: (userId) =>
      many('SELECT * FROM teams WHERE owner_user_id = $1 ORDER BY created_at DESC', [userId]),
    getTeam: (id) => one('SELECT * FROM teams WHERE id = $1', [id]),
    listPlayersByTeam: (teamId) =>
      many('SELECT id, name, role, team_id FROM players WHERE team_id = $1 ORDER BY name', [teamId]),
    createTeam: (team) =>
      one(
        `INSERT INTO teams (id, name, short_name, color, owner_user_id, created_at, city, logo_url)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8) RETURNING *`,
        [team.id, team.name, team.short_name, team.color, team.owner_user_id ?? null, team.created_at, team.city ?? '', team.logo_url ?? ''],
      ),
    updateTeam: (id, fields) => updateAllowlisted('teams', id, fields, TEAM_COLUMNS),
    async deleteTeam(id) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        await client.query('UPDATE players SET team_id = NULL WHERE team_id = $1', [id]);
        await client.query('DELETE FROM teams WHERE id = $1', [id]);
        await client.query('COMMIT');
        return true;
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },

    /* ------------------------------------------------------- tournaments */
    listTournaments: (limit = 30, publicOnly = false) =>
      many(
        `SELECT t.*,
                (SELECT COUNT(*)::int FROM matches m
                  WHERE lower(m.tournament) = lower(t.name)) AS match_count
           FROM tournaments t
          WHERE ($2::boolean = FALSE OR t.state <> 'draft')
          ORDER BY t.created_at DESC
          LIMIT $1`,
        [limit, Boolean(publicOnly)],
      ),
    createTournament: (row) =>
      one(
        `INSERT INTO tournaments
           (id, name, city, ground, organiser_name, organiser_number, organiser_email,
            start_date, end_date, category, ball_type, pitch_type, match_types, banner_url,
            logo_url, team_target, capacity, needs_officials, rounds, groups, heroes, sponsors,
            created_by, owner_user_id, state, registration_state, rules_version, created_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13::jsonb,$14,$15,$16,$17,$18,
                 $19::jsonb,$20::jsonb,$21::jsonb,$22::jsonb,$23,$24,$25,$26,$27,$28)
         RETURNING *`,
        [
          row.id,
          row.name,
          row.city || '',
          row.ground || '',
          row.organiser_name || '',
          row.organiser_number || '',
          row.organiser_email || '',
          row.start_date ?? null,
          row.end_date ?? null,
          row.category || 'OPEN',
          row.ball_type || 'Tennis',
          row.pitch_type || 'Turf',
          JSON.stringify(row.match_types || []),
          row.banner_url || '',
          row.logo_url || '',
          row.team_target ?? 0,
          row.capacity ?? 0,
          Boolean(row.needs_officials),
          JSON.stringify(row.rounds || []),
          JSON.stringify(row.groups || []),
          JSON.stringify(row.heroes || {}),
          JSON.stringify(row.sponsors || []),
          row.created_by ?? null,
          row.owner_user_id ?? row.created_by ?? null,
          row.state || 'draft',
          row.registration_state || 'closed',
          row.rules_version ?? 1,
          row.created_at,
        ],
      ),
    getTournament: (id) => one('SELECT * FROM tournaments WHERE id = $1', [id]),
    updateTournament: (id, fields) =>
      updateAllowlisted('tournaments', id, fields, TOURNAMENT_COLUMNS, TOURNAMENT_JSON),
    deleteTournament: async (id) => {
      const rows = await q('DELETE FROM tournaments WHERE id = $1 RETURNING id', [id]);
      return rows.rowCount > 0;
    },

    /* ------------------------------ Phase 12: tournament collaboration */
    findActiveTournamentMember: (tournamentId, userId) =>
      one(
        `SELECT * FROM tournament_members
          WHERE tournament_id = $1 AND user_id = $2 AND status = 'active' LIMIT 1`,
        [tournamentId, userId],
      ),
    getTournamentMember: (id) => one('SELECT * FROM tournament_members WHERE id = $1', [id]),
    listTournamentMembers: (tournamentId) =>
      many(
        `SELECT m.*, u.name AS user_name, u.username AS user_username, u.avatar_url AS user_avatar,
                t.name AS team_name, t.short_name AS team_short_name
           FROM tournament_members m
           LEFT JOIN users u ON u.id = m.user_id
           LEFT JOIN teams t ON t.id = m.team_id
          WHERE m.tournament_id = $1 AND m.status <> 'removed'
          ORDER BY m.created_at ASC`,
        [tournamentId],
      ),
    /* ------------------------------------------------ tournament follows */
    followTournament: (tournamentId, userId, at) =>
      q(
        `INSERT INTO tournament_follows (tournament_id, user_id, created_at)
         VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`,
        [tournamentId, userId, at],
      ),
    unfollowTournament: (tournamentId, userId) =>
      q('DELETE FROM tournament_follows WHERE tournament_id = $1 AND user_id = $2', [
        tournamentId,
        userId,
      ]),
    /** Follower counts for these tournaments, and which of them this person follows. */
    async tournamentFollowStats(ids, userId = null) {
      const list = [...new Set((ids || []).map(String))];
      const counts = new Map();
      const mine = new Set();
      if (!list.length) return { counts, mine };
      const rows = await many(
        `SELECT tournament_id, COUNT(*)::int AS followers,
                BOOL_OR(user_id = $2) AS mine
           FROM tournament_follows
          WHERE tournament_id = ANY($1::text[])
          GROUP BY tournament_id`,
        [list, userId || ''],
      );
      for (const row of rows) {
        counts.set(row.tournament_id, Number(row.followers || 0));
        if (row.mine) mine.add(row.tournament_id);
      }
      return { counts, mine };
    },
    listFollowedTournamentIds: async (userId) =>
      (
        await many('SELECT tournament_id FROM tournament_follows WHERE user_id = $1', [userId])
      ).map((row) => row.tournament_id),
    /** Published tournaments this organiser has made, for the organiser card. */
    countTournamentsByCreator: async (userId) =>
      Number(
        (
          await one(
            `SELECT COUNT(*)::int AS n FROM tournaments
              WHERE created_by = $1 AND state <> 'draft'`,
            [userId],
          )
        )?.n || 0,
      ),

    listUserTournamentMemberTournamentIds: (userId) =>
      many(
        `SELECT tournament_id FROM tournament_members
          WHERE user_id = $1 AND status = 'active'`,
        [userId],
      ),
    insertTournamentMember: (row) =>
      one(
        `INSERT INTO tournament_members
           (id, tournament_id, user_id, role, status, team_id, invited_by, created_at, updated_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)
         ON CONFLICT DO NOTHING
         RETURNING *`,
        [
          row.id,
          row.tournament_id,
          row.user_id ?? null,
          row.role || 'viewer',
          row.status || 'active',
          row.team_id ?? null,
          row.invited_by ?? null,
          row.created_at,
          row.updated_at ?? row.created_at,
        ],
      ),
    updateTournamentMember: (id, fields) => {
      const map = {
        role: 'role',
        status: 'status',
        team_id: 'team_id',
        updated_at: 'updated_at',
      };
      const sets = [];
      const params = [];
      for (const [key, value] of Object.entries(fields || {})) {
        if (!map[key] || value === undefined) continue;
        params.push(value);
        sets.push(`${map[key]} = $${params.length}`);
      }
      if (!sets.length) return one('SELECT * FROM tournament_members WHERE id = $1', [id]);
      params.push(id);
      return one(
        `UPDATE tournament_members SET ${sets.join(', ')} WHERE id = $${params.length} RETURNING *`,
        params,
      );
    },
    listTournamentMemberPermissions: (memberIds) =>
      memberIds?.length
        ? many(
            `SELECT * FROM tournament_permissions
              WHERE tournament_member_id = ANY($1::text[]) AND granted = TRUE`,
            [memberIds],
          )
        : [],
    replaceTournamentMemberPermissions: async (memberId, keys = [], timestamp) => {
      const unique = [...new Set((keys || []).map((k) => String(k)))];
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        await client.query('DELETE FROM tournament_permissions WHERE tournament_member_id = $1', [memberId]);
        for (const key of unique) {
          await client.query(
            `INSERT INTO tournament_permissions
               (id, tournament_member_id, permission_key, granted, updated_at)
             VALUES ($1,$2,$3,TRUE,$4)`,
            [`tperm_${randomBytes(10).toString('hex')}`, memberId, key, timestamp],
          );
        }
        await client.query('COMMIT');
        return unique;
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },
    createTournamentInvitation: (row) =>
      one(
        `INSERT INTO tournament_invitations
           (id, tournament_id, invited_user_id, phone_e164, role, team_id, permissions,
            token_hash, invited_by, expires_at, created_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7::jsonb,$8,$9,$10,$11) RETURNING *`,
        [
          row.id,
          row.tournament_id,
          row.invited_user_id ?? null,
          row.phone_e164 ?? null,
          row.role,
          row.team_id ?? null,
          JSON.stringify(row.permissions || []),
          row.token_hash,
          row.invited_by ?? null,
          row.expires_at,
          row.created_at,
        ],
      ),
    findTournamentInvitationByTokenHash: (hash) =>
      one('SELECT * FROM tournament_invitations WHERE token_hash = $1', [hash]),
    getTournamentInvitation: (id) =>
      one('SELECT * FROM tournament_invitations WHERE id = $1', [id]),
    listTournamentInvitations: (tournamentId) =>
      many(
        `SELECT i.*, u.name AS invited_user_name, u.username AS invited_user_username
           FROM tournament_invitations i
           LEFT JOIN users u ON u.id = i.invited_user_id
          WHERE i.tournament_id = $1
          ORDER BY i.created_at DESC LIMIT 200`,
        [tournamentId],
      ),
    revokeTournamentInvitation: async (id, tournamentId, timestamp) => {
      const res = await q(
        `UPDATE tournament_invitations SET revoked_at = $3
          WHERE id = $1 AND tournament_id = $2 AND revoked_at IS NULL AND accepted_at IS NULL
          RETURNING id`,
        [id, tournamentId, timestamp],
      );
      return res.rowCount > 0;
    },
    acceptTournamentInvitation: async (invitationId, { memberId, userId, timestamp }) => {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const invitation = await client.query(
          `UPDATE tournament_invitations SET accepted_by = $2, accepted_at = $3
            WHERE id = $1 AND accepted_at IS NULL AND revoked_at IS NULL AND expires_at > $3
            RETURNING *`,
          [invitationId, userId, timestamp],
        );
        if (!invitation.rowCount) {
          await client.query('ROLLBACK');
          return null;
        }
        const inv = invitation.rows[0];
        const existing = await client.query(
          `SELECT * FROM tournament_members
            WHERE tournament_id = $1 AND user_id = $2 AND status = 'active' LIMIT 1`,
          [inv.tournament_id, userId],
        );
        if (existing.rowCount) {
          await client.query('COMMIT');
          return { invitation: inv, membership: existing.rows[0], alreadyMember: true };
        }
        const membership = await client.query(
          `INSERT INTO tournament_members
             (id, tournament_id, user_id, role, status, team_id, invited_by, created_at, updated_at)
           VALUES ($1,$2,$3,$4,'active',$5,$6,$7,$7) RETURNING *`,
          [memberId, inv.tournament_id, userId, inv.role, inv.team_id ?? null, inv.invited_by ?? null, timestamp],
        );
        const permissions = Array.isArray(inv.permissions) ? inv.permissions : [];
        for (const key of [...new Set(permissions.map((p) => String(p)))]) {
          await client.query(
            `INSERT INTO tournament_permissions
               (id, tournament_member_id, permission_key, granted, updated_at)
             VALUES ($1,$2,$3,TRUE,$4)`,
            [`tperm_${randomBytes(10).toString('hex')}`, memberId, key, timestamp],
          );
        }
        await client.query('COMMIT');
        return { invitation: inv, membership: membership.rows[0], alreadyMember: false };
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },
    createTournamentAnnouncement: (row) =>
      one(
        `INSERT INTO tournament_announcements
           (id, tournament_id, title, message, category, status, pinned, image_url,
            attachment_url, scheduled_at, created_by, approved_by, published_at,
            rejection_reason, created_at, updated_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$15) RETURNING *`,
        [
          row.id,
          row.tournament_id,
          row.title,
          row.message,
          row.category || 'general',
          row.status || 'draft',
          Boolean(row.pinned),
          row.image_url || '',
          row.attachment_url || '',
          row.scheduled_at ?? null,
          row.created_by ?? null,
          row.approved_by ?? null,
          row.published_at ?? null,
          row.rejection_reason || '',
          row.created_at,
        ],
      ),
    getTournamentAnnouncement: (id) =>
      one('SELECT * FROM tournament_announcements WHERE id = $1', [id]),
    listTournamentAnnouncements: (tournamentId) =>
      many(
        `SELECT a.*, u.name AS creator_name, u.username AS creator_username,
                ab.name AS approver_name
           FROM tournament_announcements a
           LEFT JOIN users u ON u.id = a.created_by
           LEFT JOIN users ab ON ab.id = a.approved_by
          WHERE a.tournament_id = $1
          ORDER BY a.pinned DESC, COALESCE(a.published_at, a.created_at) DESC, a.created_at DESC`,
        [tournamentId],
      ),
    updateTournamentAnnouncement: (id, fields) => {
      const map = {
        title: 'title',
        message: 'message',
        category: 'category',
        status: 'status',
        pinned: 'pinned',
        image_url: 'image_url',
        attachment_url: 'attachment_url',
        scheduled_at: 'scheduled_at',
        approved_by: 'approved_by',
        published_at: 'published_at',
        rejection_reason: 'rejection_reason',
        updated_at: 'updated_at',
      };
      const sets = [];
      const params = [];
      for (const [key, value] of Object.entries(fields || {})) {
        if (!map[key] || value === undefined) continue;
        params.push(value);
        sets.push(`${map[key]} = $${params.length}`);
      }
      if (!sets.length) return one('SELECT * FROM tournament_announcements WHERE id = $1', [id]);
      params.push(id);
      return one(
        `UPDATE tournament_announcements SET ${sets.join(', ')} WHERE id = $${params.length} RETURNING *`,
        params,
      );
    },
    deleteTournamentAnnouncement: async (id) => {
      const res = await q('DELETE FROM tournament_announcements WHERE id = $1 RETURNING id', [id]);
      return res.rowCount > 0;
    },
    insertAnnouncementApproval: (row) =>
      one(
        `INSERT INTO announcement_approvals
           (id, announcement_id, reviewer_id, decision, rejection_reason, reviewed_at)
         VALUES ($1,$2,$3,$4,$5,$6) RETURNING *`,
        [
          row.id,
          row.announcement_id,
          row.reviewer_id ?? null,
          row.decision,
          row.rejection_reason || '',
          row.reviewed_at,
        ],
      ),
    listAnnouncementApprovals: (announcementId) =>
      many(
        `SELECT * FROM announcement_approvals
          WHERE announcement_id = $1 ORDER BY reviewed_at DESC LIMIT 50`,
        [announcementId],
      ),
    // One statement: the whole squad changes or nothing does.
    replaceRegistrationRoster: async (registrationId, playerIds = [], timestamp) => {
      await q(
        `WITH squad AS (
           SELECT id, n FROM unnest($2::text[]) WITH ORDINALITY AS t(id, n)
         ), gone AS (
           DELETE FROM registration_roster
            WHERE registration_id = $1 AND player_id <> ALL($2::text[])
         ), kept AS (
           INSERT INTO registration_roster (registration_id, player_id, batting_order)
           SELECT $1, id, n FROM squad
           ON CONFLICT (registration_id, player_id) DO UPDATE SET batting_order = EXCLUDED.batting_order
         )
         UPDATE tournament_registrations SET updated_at = $3, follows_team = FALSE WHERE id = $1`,
        [registrationId, playerIds, timestamp],
      );
      return true;
    },
    listApprovedRegistrations: (tournamentId) =>
      many(
        `SELECT r.*, t.name AS team_name, t.short_name AS team_short_name, t.color AS team_color
           FROM tournament_registrations r
           LEFT JOIN teams t ON t.id = r.team_id
          WHERE r.tournament_id = $1 AND r.status = 'approved'
          ORDER BY r.created_at ASC`,
        [tournamentId],
      ),
    listRegistrationsForTeams: (tournamentId, teamIds = []) =>
      teamIds?.length
        ? many(
            `SELECT r.*, t.name AS team_name, t.short_name AS team_short_name,
                    t.city AS team_city, t.color AS team_color, t.logo_url AS team_logo, t.captain_player_id AS team_captain
               FROM tournament_registrations r
               LEFT JOIN teams t ON t.id = r.team_id
              WHERE r.tournament_id = $1 AND r.team_id = ANY($2::text[])
              ORDER BY r.created_at DESC`,
            [tournamentId, teamIds],
          )
        : [],

    /* ----------------------------------------------------------- grounds */
    /** Null when the city already has this ground. */
    insertGround: (row) =>
      one(
        `INSERT INTO grounds
           (id, name, name_key, city, city_key, pitch, source, lat, lng, created_by, created_at, photo_url)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)
         ON CONFLICT (city_key, name_key) DO NOTHING RETURNING *`,
        [
          row.id, row.name, row.name_key, row.city, row.city_key, row.pitch || '',
          row.source || 'user', row.lat ?? null, row.lng ?? null, row.created_by ?? null, row.created_at,
          row.photo_url || '',
        ],
      ),
    findGround: (cityKey, nameKey) =>
      one('SELECT * FROM grounds WHERE city_key = $1 AND name_key = $2', [cityKey, nameKey]),
    /** Without words: the cities' grounds. With words: every city, these first. */
    searchGrounds: ({ cityKeys = [], words = [], limit = 60 }) =>
      many(
        `SELECT g.*, (SELECT COUNT(*)::int FROM matches m
                       WHERE lower(m.venue) IN (lower(g.name), lower(g.name || ', ' || g.city))) AS match_count
           FROM grounds g
          WHERE NOT g.hidden
            AND g.name_key LIKE ALL($2::text[])
            AND (cardinality($1::text[]) = 0 OR g.city_key = ANY($1) OR cardinality($2::text[]) > 0)
          ORDER BY (g.city_key = ANY($1)) DESC, match_count DESC, g.name ASC
          LIMIT $3`,
        [cityKeys, words.map((word) => `%${word}%`), limit],
      ),

    /** Matches played (live or finished) per venue text, e.g. "Sector 9 Charkop, Mumbai". */
    venueMatchCounts: () =>
      many(
        `SELECT venue, COUNT(*)::int AS n
           FROM matches
          WHERE status IN ('live', 'completed') AND venue <> ''
          GROUP BY venue`,
      ),
    hiddenGroundKeys: async () =>
      (await many('SELECT city_key, name_key FROM grounds WHERE hidden')).map(
        (r) => `${r.city_key}|${r.name_key}`,
      ),

    /* ----------------------------------------------------------- matches */
    getMatch: (id) => one('SELECT * FROM matches WHERE id = $1', [id]),

    /* ---------------------------------------------------------- sessions */
    async insertSession(row) {
      await q(SESSION_INSERT, sessionParams(row));
      return row;
    },
    findSessionByRefreshHash: (hash) =>
      one('SELECT * FROM auth_sessions WHERE refresh_hash = $1', [hash]),
    findSessionById: (id) => one('SELECT * FROM auth_sessions WHERE id = $1', [id]),
    listSessionsByUser: (userId) =>
      many('SELECT * FROM auth_sessions WHERE user_id = $1 ORDER BY created_at DESC LIMIT 100', [
        userId,
      ]),
    async rotateSession(oldId, newRow, timestamp) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const updated = await client.query(
          `UPDATE auth_sessions
              SET revoked_at = $2, revoked_reason = 'rotated', replaced_by = $3, last_used_at = $2
            WHERE id = $1 AND revoked_at IS NULL
            RETURNING id`,
          [oldId, timestamp, newRow.id],
        );
        if (!updated.rowCount) {
          await client.query('ROLLBACK');
          return false;
        }
        await client.query(SESSION_INSERT, sessionParams(newRow));
        await client.query('COMMIT');
        return true;
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },
    /** The answer with session [lostId] never arrived: puts [newRow] in its place. */
    async replaceLostSession(oldId, lostId, newRow, timestamp) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const lost = await client.query(
          `UPDATE auth_sessions SET revoked_at = $2, revoked_reason = 'superseded'
            WHERE id = $1 AND revoked_at IS NULL RETURNING id`,
          [lostId, timestamp],
        );
        if (!lost.rowCount) {
          await client.query('ROLLBACK');
          return false;
        }
        await client.query(SESSION_INSERT, sessionParams(newRow));
        await client.query('UPDATE auth_sessions SET replaced_by = $2 WHERE id = $1', [oldId, newRow.id]);
        await client.query('COMMIT');
        return true;
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },
    async revokeSessionById(id, userId, reason, timestamp) {
      const res = await q(
        `UPDATE auth_sessions
            SET revoked_at = $4, revoked_reason = $3
          WHERE id = $1 AND user_id = $2 AND revoked_at IS NULL
          RETURNING id`,
        [id, userId, reason, timestamp],
      );
      return res.rowCount > 0;
    },
    async revokeFamily(familyId, reason, timestamp) {
      const res = await q(
        `UPDATE auth_sessions
            SET revoked_at = $3, revoked_reason = $2
          WHERE family_id = $1 AND revoked_at IS NULL`,
        [familyId, reason, timestamp],
      );
      return res.rowCount;
    },
    async revokeAllForUser(userId, reason, timestamp) {
      const res = await q(
        `UPDATE auth_sessions
            SET revoked_at = $3, revoked_reason = $2
          WHERE user_id = $1 AND revoked_at IS NULL`,
        [userId, reason, timestamp],
      );
      return res.rowCount;
    },

    /* ------------------------------------------------------- idempotency */
    getIdempotency: (scope, key, nowMs) =>
      one(
        'SELECT * FROM idempotency_records WHERE scope = $1 AND key = $2 AND expires_at > $3',
        [scope, key, nowMs],
      ),
    async insertIdempotency(record) {
      const res = await q(
        `INSERT INTO idempotency_records
           (scope, key, user_id, request_hash, status_code, response_json, created_at, expires_at)
         VALUES ($1,$2,$3,$4,$5,$6::jsonb,$7,$8)
         ON CONFLICT (scope, key) DO NOTHING
         RETURNING scope`,
        [
          record.scope,
          record.key,
          record.user_id || '',
          record.request_hash,
          record.status_code,
          JSON.stringify(record.response_json),
          record.created_at,
          record.expires_at,
        ],
      );
      return res.rowCount > 0;
    },

    /* -------------------------------------------------------------- audit */
    async insertAudit(row) {
      await q(
        `INSERT INTO audit_logs
           (id, actor_user_id, action, entity_type, entity_id, detail, ip_hash, created_at)
         VALUES ($1,$2,$3,$4,$5,$6::jsonb,$7,$8)`,
        [
          row.id,
          row.actor_user_id ?? null,
          row.action,
          row.entity_type,
          row.entity_id,
          JSON.stringify(row.detail || {}),
          row.ip_hash || '',
          row.created_at,
        ],
      );
      return row;
    },
    listAuditLogs: (limit = 100) =>
      many('SELECT * FROM audit_logs ORDER BY created_at DESC LIMIT $1', [limit]),

    /* ------------------------------------------------- Phase 2: OTP + users */
    findUserByPhone: (phone) => one('SELECT * FROM users WHERE phone_e164 = $1', [phone]),
    createPhoneUser: (row) =>
      one(
        `INSERT INTO users (id, name, email, password_hash, role, created_at, username, phone_e164, phone_verified_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING *`,
        [
          row.id,
          row.name,
          row.email,
          row.password_hash,
          row.role || 'player',
          row.created_at,
          row.username,
          row.phone_e164,
          row.phone_verified_at ?? row.created_at,
        ],
      ),
    verifyUserPhone: (id, timestamp) =>
      one(
        `UPDATE users SET phone_verified_at = COALESCE(phone_verified_at, $2) WHERE id = $1 RETURNING *`,
        [id, timestamp],
      ),
    countOtpChallengesSince: async ({ phone = null, ipHash = null, since }) => {
      const row = await one(
        `SELECT COUNT(*)::int AS n FROM otp_challenges
          WHERE created_at >= $1
            AND (($2::text IS NOT NULL AND phone_e164 = $2) OR ($3::text IS NOT NULL AND request_ip_hash = $3))`,
        [since, phone, ipHash],
      );
      return Number(row?.n || 0);
    },
    countOtpChallengesByPhoneSince: async (phone, since) => {
      const row = await one(
        'SELECT COUNT(*)::int AS n FROM otp_challenges WHERE phone_e164 = $1 AND created_at >= $2',
        [phone, since],
      );
      return Number(row?.n || 0);
    },
    countOtpChallengesByIpSince: async (ipHash, since) => {
      const row = await one(
        'SELECT COUNT(*)::int AS n FROM otp_challenges WHERE request_ip_hash = $1 AND created_at >= $2',
        [ipHash, since],
      );
      return Number(row?.n || 0);
    },
    findOldestOtpChallengeByPhoneSince: (phone, since) =>
      one(
        'SELECT * FROM otp_challenges WHERE phone_e164 = $1 AND created_at >= $2 ORDER BY created_at ASC LIMIT 1',
        [phone, since],
      ),
    findLatestOtpChallengeByPhone: (phone) =>
      one('SELECT * FROM otp_challenges WHERE phone_e164 = $1 ORDER BY created_at DESC LIMIT 1', [
        phone,
      ]),
    findLatestActiveOtpChallenge: (phone, timestamp) =>
      one(
        `SELECT * FROM otp_challenges
          WHERE phone_e164 = $1 AND consumed_at IS NULL AND superseded_at IS NULL
            AND expires_at > $2 AND attempts < max_attempts
          ORDER BY created_at DESC LIMIT 1`,
        [phone, timestamp],
      ),
    async supersedeOtpChallenges(phone, timestamp) {
      const res = await q(
        `UPDATE otp_challenges SET superseded_at = $2
          WHERE phone_e164 = $1 AND consumed_at IS NULL AND superseded_at IS NULL`,
        [phone, timestamp],
      );
      return res.rowCount;
    },
    insertOtpChallenge: (row) =>
      one(
        `INSERT INTO otp_challenges
           (id, phone_e164, purpose, digest, provider_account_id, expires_at, resend_available_at,
            attempts, max_attempts, consumed_at, superseded_at, created_at, request_ip_hash, delivery_status)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14) RETURNING *`,
        [
          row.id,
          row.phone_e164,
          row.purpose || 'login',
          row.digest,
          row.provider_account_id ?? null,
          row.expires_at,
          row.resend_available_at,
          row.attempts ?? 0,
          row.max_attempts ?? 5,
          row.consumed_at ?? null,
          row.superseded_at ?? null,
          row.created_at,
          row.request_ip_hash || '',
          row.delivery_status || 'pending',
        ],
      ),
    getOtpChallenge: (id) => one('SELECT * FROM otp_challenges WHERE id = $1', [id]),
    incrementOtpAttempts: (id, timestamp) =>
      one(
        `UPDATE otp_challenges SET attempts = attempts + 1
          WHERE id = $1 AND consumed_at IS NULL AND superseded_at IS NULL
            AND expires_at > $2 AND attempts < max_attempts
          RETURNING *`,
        [id, timestamp],
      ),
    async consumeOtpChallenge(id, timestamp) {
      const res = await q(
        `UPDATE otp_challenges SET consumed_at = $2, delivery_status = 'verified'
          WHERE id = $1 AND consumed_at IS NULL AND superseded_at IS NULL AND expires_at > $2
          RETURNING id`,
        [id, timestamp],
      );
      return res.rowCount > 0;
    },
    async expireOtpChallenge(id, timestamp, deliveryStatus = 'failed') {
      await q(
        `UPDATE otp_challenges
            SET superseded_at = COALESCE(superseded_at, $2), delivery_status = $3
          WHERE id = $1`,
        [id, timestamp, deliveryStatus],
      );
    },
    async setOtpDeliveryStatus(id, status, providerAccountId = null) {
      await q(
        `UPDATE otp_challenges
            SET delivery_status = $2, provider_account_id = COALESCE($3, provider_account_id)
          WHERE id = $1`,
        [id, status, providerAccountId],
      );
    },

    /* ------------------------------------------------ Phase 2: app settings */
    getSetting: async (key) => {
      const row = await one('SELECT value FROM app_settings WHERE key = $1', [key]);
      return row?.value ?? null;
    },
    setSetting: (key, value, timestamp) =>
      one(
        `INSERT INTO app_settings (key, value, updated_at) VALUES ($1, $2::jsonb, $3)
         ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = EXCLUDED.updated_at
         RETURNING *`,
        [key, JSON.stringify(value ?? {}), timestamp],
      ),

    /* ------------------------------------------------ Phase 2: job queue */
    async insertJob(row) {
      const inserted = await one(
        `INSERT INTO whatsapp_jobs
           (id, category, recipient, template_key, payload_enc, status, priority, attempts,
            max_attempts, provider_account_id, idempotency_key, available_at, challenge_id,
            created_at, updated_at)
         VALUES ($1,$2,$3,$4,$5,'queued',$6,0,$7,$8,$9,$10,$11,$12,$12)
         ON CONFLICT (idempotency_key) DO NOTHING
         RETURNING *`,
        [
          row.id,
          row.category,
          row.recipient,
          row.template_key || '',
          row.payload_enc ?? null,
          row.priority ?? 5,
          row.max_attempts ?? 3,
          row.provider_account_id ?? null,
          row.idempotency_key ?? null,
          row.available_at ?? row.created_at,
          row.challenge_id ?? null,
          row.created_at,
        ],
      );
      if (inserted) return { job: inserted, inserted: true };
      if (row.idempotency_key) {
        const existing = await one(
          'SELECT * FROM whatsapp_jobs WHERE idempotency_key = $1',
          [row.idempotency_key],
        );
        return { job: existing, inserted: false };
      }
      return { job: null, inserted: false };
    },
    getJob: (id) => one('SELECT * FROM whatsapp_jobs WHERE id = $1', [id]),
    getJobByIdempotency: (key) =>
      one('SELECT * FROM whatsapp_jobs WHERE idempotency_key = $1', [key]),
    getJobByChallenge: (challengeId) =>
      one(
        'SELECT * FROM whatsapp_jobs WHERE challenge_id = $1 ORDER BY created_at DESC LIMIT 1',
        [challengeId],
      ),
    async requeueExpiredLeases(timestamp) {
      const res = await q(
        `UPDATE whatsapp_jobs
            SET status = CASE WHEN category = 'AUTH_OTP' OR attempts >= max_attempts THEN 'failed' ELSE 'queued' END,
                error = COALESCE(error, 'worker lease expired'),
                payload_enc = CASE WHEN category = 'AUTH_OTP' OR attempts >= max_attempts THEN NULL ELSE payload_enc END,
                available_at = $1, locked_by = NULL, locked_at = NULL, lease_until = NULL, updated_at = $1
          WHERE status = 'claimed' AND lease_until IS NOT NULL AND lease_until < $1`,
        [timestamp],
      );
      return res.rowCount;
    },
    // ids: only these jobs (an OTP request sends its own code and no other).
    // exclude: categories a general drain must leave alone.
    claimDueJobs: ({ workerId, timestamp, leaseMs = 60_000, limit = 10, categories = null, ids = null, exclude = null }) =>
      many(
        `UPDATE whatsapp_jobs AS j
            SET status = 'claimed', locked_by = $1, locked_at = $2, lease_until = $3,
                attempts = j.attempts + 1, updated_at = $2
          WHERE j.id IN (
            SELECT id FROM whatsapp_jobs
             WHERE status = 'queued' AND available_at <= $2
               AND ($4::text[] IS NULL OR category = ANY($4::text[]))
               AND ($6::text[] IS NULL OR id = ANY($6::text[]))
               AND ($7::text[] IS NULL OR NOT (category = ANY($7::text[])))
             ORDER BY priority ASC, available_at ASC
             FOR UPDATE SKIP LOCKED
             LIMIT $5
          )
          RETURNING j.*`,
        [workerId, timestamp, timestamp + leaseMs, categories, limit, ids, exclude],
      ),
    markJobAccepted: (id, { providerMessageId, providerAccountId = null, timestamp }) =>
      one(
        `UPDATE whatsapp_jobs
            SET status = 'accepted', provider_message_id = $2,
                provider_account_id = COALESCE($3, provider_account_id),
                accepted_at = $4, updated_at = $4, payload_enc = NULL, error = NULL,
                locked_by = NULL, locked_at = NULL, lease_until = NULL
          WHERE id = $1 RETURNING *`,
        [id, providerMessageId, providerAccountId, timestamp],
      ),
    markJobFailed: (id, { status = 'failed', error = null, availableAt = null, clearPayload = false, timestamp }) => {
      if (availableAt != null) {
        return one(
          `UPDATE whatsapp_jobs
              SET status = 'queued', available_at = $3, error = $2, updated_at = $4,
                  locked_by = NULL, locked_at = NULL, lease_until = NULL
            WHERE id = $1 RETURNING *`,
          [id, error, availableAt, timestamp],
        );
      }
      return one(
        `UPDATE whatsapp_jobs
            SET status = $2, error = $3, updated_at = $4,
                payload_enc = CASE WHEN $5 THEN NULL ELSE payload_enc END,
                locked_by = NULL, locked_at = NULL, lease_until = NULL
          WHERE id = $1 RETURNING *`,
        [id, status, error, timestamp, Boolean(clearPayload)],
      );
    },
    recordJobAttempt: (row) =>
      one(
        `INSERT INTO whatsapp_message_attempts
           (id, job_id, provider_account_id, status, error, started_at, finished_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING *`,
        [
          row.id,
          row.job_id,
          row.provider_account_id ?? null,
          row.status,
          row.error ?? null,
          row.started_at,
          row.finished_at ?? null,
        ],
      ),
    retryJob: (id, timestamp) =>
      one(
        `UPDATE whatsapp_jobs
            SET status = 'queued', available_at = $2, locked_by = NULL, locked_at = NULL,
                lease_until = NULL, error = NULL, updated_at = $2
          WHERE id = $1 AND category <> 'AUTH_OTP' AND status IN ('failed', 'dead_letter', 'unknown')
          RETURNING *`,
        [id, timestamp],
      ),
    listJobs: ({ limit = 50, status = null } = {}) =>
      status
        ? many(
            'SELECT * FROM whatsapp_jobs WHERE status = $1 ORDER BY created_at DESC LIMIT $2',
            [status, limit],
          )
        : many('SELECT * FROM whatsapp_jobs ORDER BY created_at DESC LIMIT $1', [limit]),
    updateJobDeliveryStatus: (providerMessageId, status, timestamp) =>
      one(
        `UPDATE whatsapp_jobs
            SET status = $2,
                delivered_at = CASE WHEN $2 = 'delivered' THEN COALESCE(delivered_at, $3) ELSE delivered_at END,
                updated_at = $3
          WHERE provider_message_id = $1 AND status IN ('accepted', 'delivered', 'read')
          RETURNING *`,
        [providerMessageId, status, timestamp],
      ),

    /* ------------------------------------------- Phase 2: WhatsApp config */
    listWhatsAppAccounts: () => many('SELECT * FROM whatsapp_accounts ORDER BY created_at ASC'),
    getWhatsAppAccount: (id) => one('SELECT * FROM whatsapp_accounts WHERE id = $1', [id]),
    upsertWhatsAppAccount: (row) =>
      one(
        `INSERT INTO whatsapp_accounts
           (id, name, provider, status, config_enc, capabilities, created_at, updated_at, last_health_at, last_error)
         VALUES ($1,$2,$3,$4,$5,$6::jsonb,$7,$8,$9,$10)
         ON CONFLICT (id) DO UPDATE SET
           name = EXCLUDED.name, provider = EXCLUDED.provider, status = EXCLUDED.status,
           config_enc = CASE WHEN EXCLUDED.config_enc = '' THEN whatsapp_accounts.config_enc ELSE EXCLUDED.config_enc END,
           capabilities = EXCLUDED.capabilities, updated_at = EXCLUDED.updated_at,
           last_error = EXCLUDED.last_error
         RETURNING *`,
        [
          row.id,
          row.name,
          row.provider,
          row.status || 'active',
          row.config_enc || '',
          JSON.stringify(row.capabilities || {}),
          row.created_at,
          row.updated_at,
          row.last_health_at ?? null,
          row.last_error ?? null,
        ],
      ),
    async deleteWhatsAppAccount(id) {
      const res = await q('DELETE FROM whatsapp_accounts WHERE id = $1 RETURNING id', [id]);
      return res.rowCount > 0;
    },
    async updateWhatsAppAccountHealth(id, { lastHealthAt, lastError = null, timestamp }) {
      await q(
        'UPDATE whatsapp_accounts SET last_health_at = $2, last_error = $3, updated_at = $4 WHERE id = $1',
        [id, lastHealthAt, lastError, timestamp],
      );
    },
    listRoutingRules: () => many('SELECT * FROM whatsapp_routing_rules ORDER BY category'),
    getRoutingRule: (category) =>
      one('SELECT * FROM whatsapp_routing_rules WHERE category = $1', [category]),
    upsertRoutingRule: (row) =>
      one(
        `INSERT INTO whatsapp_routing_rules
           (category, provider_account_id, template_key, enabled, version, updated_at)
         VALUES ($1,$2,$3,$4,1,$5)
         ON CONFLICT (category) DO UPDATE SET
           provider_account_id = EXCLUDED.provider_account_id,
           template_key = EXCLUDED.template_key,
           enabled = EXCLUDED.enabled,
           version = whatsapp_routing_rules.version + 1,
           updated_at = EXCLUDED.updated_at
         RETURNING *`,
        [
          row.category,
          row.provider_account_id ?? null,
          row.template_key || '',
          row.enabled === false || Number(row.enabled) === 0 ? 0 : 1,
          row.updated_at,
        ],
      ),
    getTemplateMapping: (templateKey, provider) =>
      one(
        'SELECT * FROM whatsapp_template_mappings WHERE template_key = $1 AND provider = $2',
        [templateKey, provider],
      ),
    listTemplateMappings: () => many('SELECT * FROM whatsapp_template_mappings ORDER BY template_key, provider'),
    upsertTemplateMapping: (row) =>
      one(
        `INSERT INTO whatsapp_template_mappings
           (id, template_key, provider, provider_template_name, language, components, status, updated_at)
         VALUES ($1,$2,$3,$4,$5,$6::jsonb,$7,$8)
         ON CONFLICT (template_key, provider) DO UPDATE SET
           provider_template_name = EXCLUDED.provider_template_name,
           language = EXCLUDED.language,
           components = EXCLUDED.components,
           status = EXCLUDED.status,
           updated_at = EXCLUDED.updated_at
         RETURNING *`,
        [
          row.id,
          row.template_key,
          row.provider,
          row.provider_template_name || '',
          row.language || 'en',
          JSON.stringify(row.components || []),
          row.status || 'draft',
          row.updated_at,
        ],
      ),
    async deleteTemplateMapping(id) {
      const res = await q('DELETE FROM whatsapp_template_mappings WHERE id = $1 RETURNING id', [id]);
      return res.rowCount > 0;
    },
    listMessageTemplates: () => many('SELECT * FROM whatsapp_templates ORDER BY template_key'),
    upsertMessageTemplate: (row) =>
      one(
        `INSERT INTO whatsapp_templates
           (template_key, name, body, enabled, category, description, version, updated_at)
         VALUES ($1,$2,$3,$4,$5,$6,1,$7)
         ON CONFLICT (template_key) DO UPDATE SET
           name = EXCLUDED.name, body = EXCLUDED.body, enabled = EXCLUDED.enabled,
           category = EXCLUDED.category, description = EXCLUDED.description,
           version = whatsapp_templates.version + 1, updated_at = EXCLUDED.updated_at
         RETURNING *`,
        [
          row.template_key,
          row.name,
          row.body,
          row.enabled === false || Number(row.enabled) === 0 ? 0 : 1,
          row.category || 'CUSTOM',
          row.description || '',
          row.updated_at,
        ],
      ),
    async deleteMessageTemplate(key) {
      const res = await q('DELETE FROM whatsapp_templates WHERE template_key = $1 RETURNING template_key', [
        key,
      ]);
      return res.rowCount > 0;
    },
    async insertDeliveryEvent(row) {
      const res = await q(
        `INSERT INTO whatsapp_delivery_events
           (id, provider, provider_message_id, event, occurred_at, raw, created_at)
         VALUES ($1,$2,$3,$4,$5,$6::jsonb,$7)
         ON CONFLICT (provider, provider_message_id, event, occurred_at) DO NOTHING
         RETURNING id`,
        [
          row.id,
          row.provider,
          row.provider_message_id,
          row.event,
          row.occurred_at,
          JSON.stringify(row.raw || {}),
          row.created_at,
        ],
      );
      return res.rowCount > 0;
    },
    listDeliveryEvents: (limit = 100) =>
      many('SELECT * FROM whatsapp_delivery_events ORDER BY occurred_at DESC LIMIT $1', [limit]),

    /* ------------------------------------------------ Phase 2: admin auth */
    findAdminByUsername: (username) =>
      one('SELECT * FROM admin_users WHERE lower(username) = lower($1)', [String(username)]),
    findAdminById: (id) => one('SELECT * FROM admin_users WHERE id = $1', [id]),
    createAdmin: (row) =>
      one(
        `INSERT INTO admin_users
           (id, username, password_hash, role, totp_secret_enc, mfa_enabled, created_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING *`,
        [row.id, row.username, row.password_hash, row.role || 'admin', row.totp_secret_enc || '', row.mfa_enabled === false ? 0 : 1, row.created_at],
      ),
    updateAdminLogin: (id, timestamp) =>
      one('UPDATE admin_users SET last_login_at = $2 WHERE id = $1 RETURNING *', [id, timestamp]),
    insertAdminSession: (row) =>
      one(
        `INSERT INTO admin_sessions (id, admin_user_id, token_hash, created_at, expires_at)
         VALUES ($1,$2,$3,$4,$5) RETURNING *`,
        [row.id, row.admin_user_id, row.token_hash, row.created_at, row.expires_at],
      ),
    findAdminSessionByTokenHash: (hash) =>
      one('SELECT * FROM admin_sessions WHERE token_hash = $1', [hash]),
    revokeAdminSessionById: async (id, adminUserId, timestamp) => {
      const res = await q(
        `UPDATE admin_sessions SET revoked_at = $3
          WHERE id = $1 AND admin_user_id = $2 AND revoked_at IS NULL RETURNING id`,
        [id, adminUserId, timestamp],
      );
      return res.rowCount > 0;
    },
    revokeAllAdminSessions: async (adminUserId, timestamp) => {
      const res = await q(
        `UPDATE admin_sessions SET revoked_at = $2 WHERE admin_user_id = $1 AND revoked_at IS NULL`,
        [adminUserId, timestamp],
      );
      return res.rowCount;
    },

    /* ------------------------------------------- Phase 4: team membership */
    insertTeamMembership: (row) =>
      one(
        `INSERT INTO team_memberships
           (id, team_id, user_id, player_id, role, state, invited_by, created_at, updated_at, left_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) RETURNING *`,
        [
          row.id,
          row.team_id,
          row.user_id ?? null,
          row.player_id ?? null,
          row.role || 'player',
          row.state || 'active',
          row.invited_by ?? null,
          row.created_at,
          row.updated_at ?? row.created_at,
          row.left_at ?? null,
        ],
      ),
    findActiveTeamMembership: (teamId, userId) =>
      one(
        `SELECT * FROM team_memberships WHERE team_id = $1 AND user_id = $2 AND state = 'active' LIMIT 1`,
        [teamId, userId],
      ),
    getTeamMembership: (id) => one('SELECT * FROM team_memberships WHERE id = $1', [id]),
    listTeamMemberships: (teamId) =>
      many(
        `SELECT m.*, u.name AS user_name, u.username AS user_username, u.avatar_url AS user_avatar
           FROM team_memberships m
           LEFT JOIN users u ON u.id = m.user_id
          WHERE m.team_id = $1 AND m.state <> 'left'
          ORDER BY m.created_at ASC`,
        [teamId],
      ),
    listUserTeamMemberships: (userId) =>
      many(
        `SELECT * FROM team_memberships WHERE user_id = $1 AND state = 'active' ORDER BY created_at DESC`,
        [userId],
      ),
    updateTeamMembership: (id, fields) => {
      const sets = [];
      const params = [];
      const map = { role: 'role', state: 'state', left_at: 'left_at', updated_at: 'updated_at' };
      for (const [key, value] of Object.entries(fields || {})) {
        if (!map[key] || value === undefined) continue;
        params.push(value);
        sets.push(`${map[key]} = $${params.length}`);
      }
      if (!sets.length) return one('SELECT * FROM team_memberships WHERE id = $1', [id]);
      params.push(id);
      return one(
        `UPDATE team_memberships SET ${sets.join(', ')} WHERE id = $${params.length} RETURNING *`,
        params,
      );
    },
    createTeamInvitation: (row) =>
      one(
        `INSERT INTO team_invitations
           (id, team_id, phone_e164, role, token_hash, invited_by, expires_at, created_at,
            player_id, registration_id)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) RETURNING *`,
        [
          row.id,
          row.team_id,
          row.phone_e164 ?? null,
          row.role || 'player',
          row.token_hash,
          row.invited_by ?? null,
          row.expires_at,
          row.created_at,
          row.player_id ?? null,
          row.registration_id ?? null,
        ],
      ),
    findInvitationByTokenHash: (hash) =>
      one('SELECT * FROM team_invitations WHERE token_hash = $1', [hash]),
    getTeamInvitation: (id) => one('SELECT * FROM team_invitations WHERE id = $1', [id]),
    listTeamInvitations: (teamId) =>
      many(
        `SELECT * FROM team_invitations
          WHERE team_id = $1 AND player_id IS NULL ORDER BY created_at DESC LIMIT 100`,
        [teamId],
      ),
    /** The newest usable personal link of each given player. */
    listPlayerInvitations: (registrationId, playerIds, validUntil) =>
      many(
        `SELECT DISTINCT ON (player_id) * FROM team_invitations
          WHERE registration_id = $1 AND player_id = ANY($2::text[])
            AND accepted_at IS NULL AND revoked_at IS NULL AND expires_at > $3
          ORDER BY player_id, created_at DESC`,
        [registrationId, playerIds, validUntil],
      ),
    /** Closes the open team links of one squad player; links of an entry stay. */
    revokePlayerInvitations: (teamId, playerId, timestamp) =>
      q(
        `UPDATE team_invitations SET revoked_at = $3
          WHERE team_id = $1 AND player_id = $2 AND registration_id IS NULL
            AND accepted_at IS NULL AND revoked_at IS NULL`,
        [teamId, playerId, timestamp],
      ),
    async revokeTeamInvitation(id, teamId, timestamp) {
      const res = await q(
        `UPDATE team_invitations SET revoked_at = $3
          WHERE id = $1 AND team_id = $2 AND revoked_at IS NULL AND accepted_at IS NULL
          RETURNING id`,
        [id, teamId, timestamp],
      );
      return res.rowCount > 0;
    },
    async acceptTeamInvitation(invitationId, { membershipId, userId, timestamp }) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const invitation = await client.query(
          `UPDATE team_invitations SET accepted_by = $2, accepted_at = $3
            WHERE id = $1 AND accepted_at IS NULL AND revoked_at IS NULL AND expires_at > $3
            RETURNING *`,
          [invitationId, userId, timestamp],
        );
        if (!invitation.rowCount) {
          await client.query('ROLLBACK');
          return null;
        }
        const inv = invitation.rows[0];
        if (inv.player_id) {
          const linked = await linkPlayer(client, {
            teamId: inv.team_id,
            playerId: inv.player_id,
            userId,
            membershipId,
            role: inv.role,
            invitedBy: inv.invited_by,
            timestamp,
          });
          await client.query(linked.error ? 'ROLLBACK' : 'COMMIT');
          return linked.error ? linked : { invitation: inv, ...linked };
        }
        const existing = await client.query(
          `SELECT * FROM team_memberships WHERE team_id = $1 AND user_id = $2 AND state = 'active' LIMIT 1`,
          [inv.team_id, userId],
        );
        if (existing.rowCount) {
          await client.query('COMMIT');
          return { invitation: inv, membership: existing.rows[0], alreadyMember: true };
        }
        const membership = await client.query(
          `INSERT INTO team_memberships
             (id, team_id, user_id, role, state, invited_by, created_at, updated_at)
           VALUES ($1,$2,$3,$4,'active',$5,$6,$6) RETURNING *`,
          [membershipId, inv.team_id, userId, inv.role, inv.invited_by ?? null, timestamp],
        );
        await client.query('COMMIT');
        return { invitation: inv, membership: membership.rows[0], alreadyMember: false };
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },

    async linkTeamPlayer(link) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const linked = await linkPlayer(client, link);
        await client.query(linked.error ? 'ROLLBACK' : 'COMMIT');
        return linked;
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },
    /** Open entries that have this player in the squad. */
    listActiveRegistrationsOfPlayer: (playerId) =>
      many(
        `SELECT r.*, t.name AS tournament_name
           FROM registration_roster rr
           JOIN tournament_registrations r ON r.id = rr.registration_id
           JOIN tournaments t ON t.id = r.tournament_id
          WHERE rr.player_id = $1 AND r.status IN ('submitted', 'approved', 'waitlisted')
            AND t.state IN ('draft', 'published', 'in_progress')`,
        [playerId],
      ),
    /** Which of these accounts are in the squad of another team in the tournament. */
    listPlayersInOtherTeams: (tournamentId, teamId, userIds) =>
      many(
        `SELECT DISTINCT ON (m.user_id) m.user_id, u.name, t.name AS team_name
           FROM tournament_registrations r
           JOIN registration_roster rr ON rr.registration_id = r.id
           JOIN players p ON p.id = rr.player_id
           JOIN team_memberships m
             ON m.player_id = p.id AND m.team_id = p.team_id AND m.state = 'active'
           JOIN users u ON u.id = m.user_id
           JOIN teams t ON t.id = r.team_id
          WHERE r.tournament_id = $1 AND r.team_id <> $2
            AND r.status IN ('submitted', 'approved', 'waitlisted')
            AND m.user_id = ANY($3::text[])`,
        [tournamentId, teamId, userIds],
      ),
    listPlayerLinks: (teamId, playerIds) =>
      playerIds?.length
        ? many(
            `SELECT player_id, user_id FROM team_memberships
              WHERE team_id = $1 AND player_id = ANY($2::text[])
                AND state = 'active' AND user_id IS NOT NULL`,
            [teamId, playerIds],
          )
        : [],

    /* ------------------------------------------- Phase 5: registrations */
    getPlayersByIds: (ids) =>
      ids?.length
        ? many('SELECT id, name, role, team_id FROM players WHERE id = ANY($1::text[])', [ids])
        : [],
    async createTournamentRegistration(row, playerIds = []) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const existing = await client.query(
          `SELECT id FROM tournament_registrations
            WHERE tournament_id = $1 AND team_id = $2 AND status IN ('submitted', 'approved', 'waitlisted')
            LIMIT 1`,
          [row.tournament_id, row.team_id],
        );
        if (existing.rowCount) {
          const err = new Error('Team already has an active registration');
          err.code = 'ALREADY_REGISTERED';
          throw err;
        }
        const inserted = await client.query(
          `INSERT INTO tournament_registrations
             (id, tournament_id, team_id, submitted_by, status, fee_status, note, created_at, updated_at,
              players_required, wait_reason, completed_at, follows_team)
           VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$8,$9,$10,$11,$12) RETURNING *`,
          [
            row.id,
            row.tournament_id,
            row.team_id,
            row.submitted_by ?? null,
            row.status || 'submitted',
            row.fee_status || 'unpaid',
            row.note || '',
            row.created_at,
            Boolean(row.players_required),
            row.wait_reason || '',
            row.completed_at ?? null,
            Boolean(row.follows_team),
          ],
        );
        await insertRoster(client, row.id, playerIds);
        await client.query('COMMIT');
        return inserted.rows[0];
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },
    getTournamentRegistration: (id) =>
      one('SELECT * FROM tournament_registrations WHERE id = $1', [id]),
    findActiveTournamentRegistration: (tournamentId, teamId) =>
      one(
        `SELECT * FROM tournament_registrations
          WHERE tournament_id = $1 AND team_id = $2
            AND status IN ('submitted', 'approved', 'waitlisted') LIMIT 1`,
        [tournamentId, teamId],
      ),
    listTournamentRegistrations: (tournamentId) =>
      many(
        `SELECT r.*, t.name AS team_name, t.short_name AS team_short_name,
                t.city AS team_city, t.color AS team_color, t.logo_url AS team_logo, t.captain_player_id AS team_captain
           FROM tournament_registrations r
           LEFT JOIN teams t ON t.id = r.team_id
          WHERE r.tournament_id = $1
          ORDER BY r.created_at ASC`,
        [tournamentId],
      ),
    listRegistrationRoster: (registrationId) =>
      many(
        `SELECT rr.player_id, rr.batting_order, p.name, p.role,
                u.id AS linked_user_id, u.username AS linked_username, u.avatar_url AS linked_avatar
           FROM registration_roster rr
           JOIN players p ON p.id = rr.player_id
           LEFT JOIN team_memberships m
             ON m.player_id = p.id AND m.team_id = p.team_id AND m.state = 'active'
           LEFT JOIN users u ON u.id = m.user_id
          WHERE rr.registration_id = $1
          ORDER BY rr.batting_order ASC, p.name ASC`,
        [registrationId],
      ),
    countApprovedRegistrations: async (tournamentId) => {
      const row = await one(
        `SELECT COUNT(*)::int AS n FROM tournament_registrations WHERE tournament_id = $1 AND status = 'approved'`,
        [tournamentId],
      );
      return Number(row?.n || 0);
    },
    countSubmittedRegistrations: async (tournamentId) => {
      const row = await one(
        `SELECT COUNT(*)::int AS n FROM tournament_registrations WHERE tournament_id = $1 AND status = 'submitted'`,
        [tournamentId],
      );
      return Number(row?.n || 0);
    },
    /* Waiting list. Every move is conditional on the state it was read in. */
    moveRegistration: (
      id,
      { fromStatus, fromReason, status, waitReason, completedAt = null, timestamp },
    ) =>
      one(
        `UPDATE tournament_registrations
            SET status = $4, wait_reason = $5, completed_at = $6, updated_at = $7
          WHERE id = $1 AND status = $2 AND wait_reason = $3 RETURNING *`,
        [id, fromStatus, fromReason, status, waitReason, completedAt, timestamp],
      ),
    listFullWaitlist: (tournamentId) =>
      many(
        `SELECT * FROM tournament_registrations
          WHERE tournament_id = $1 AND status = 'waitlisted' AND wait_reason = 'full'
          ORDER BY completed_at ASC, id ASC`,
        [tournamentId],
      ),
    listTournamentsWithFullWaitlist: async () => {
      const rows = await many(
        `SELECT DISTINCT tournament_id FROM tournament_registrations
          WHERE status = 'waitlisted' AND wait_reason = 'full'`,
        [],
      );
      return rows.map((r) => r.tournament_id);
    },
    listOpenPlayerRegistrations: (teamId) =>
      many(
        `SELECT * FROM tournament_registrations
          WHERE team_id = $1 AND players_required AND status IN ('submitted', 'waitlisted')`,
        [teamId],
      ),
    listWaitingWithDeadline: (before) =>
      many(
        `SELECT r.* FROM tournament_registrations r
           JOIN tournaments t ON t.id = r.tournament_id
          WHERE r.status = 'waitlisted' AND r.wait_reason = 'players'
            AND t.registration_closes_at IS NOT NULL AND t.registration_closes_at <= $1
            AND t.state IN ('published', 'in_progress')`,
        [before],
      ),
    listReadyWaitingRegistrations: () =>
      many(
        `SELECT r.* FROM tournament_registrations r
          WHERE r.status = 'waitlisted' AND r.wait_reason = 'players'
            AND NOT EXISTS (
              SELECT 1 FROM registration_roster rr
                JOIN players p ON p.id = rr.player_id
                LEFT JOIN team_memberships m
                  ON m.player_id = p.id AND m.team_id = p.team_id
                 AND m.state = 'active' AND m.user_id IS NOT NULL
               WHERE rr.registration_id = r.id AND m.id IS NULL)`,
        [],
      ),
    closeDueRegistrations: async (timestamp) => {
      const res = await q(
        `UPDATE tournaments SET registration_state = 'closed'
          WHERE registration_state = 'open' AND registration_closes_at IS NOT NULL
            AND registration_closes_at <= $1`,
        [timestamp],
      );
      return res.rowCount;
    },
    setRegistrationStatus: (
      id,
      { status, feeStatus = null, note = null, reviewedBy = null, waitReason = null, timestamp },
    ) =>
      one(
        `UPDATE tournament_registrations
            SET status = $2,
                fee_status = COALESCE($3, fee_status),
                note = COALESCE($4, note),
                reviewed_by = COALESCE($5, reviewed_by),
                reviewed_at = CASE WHEN $5 IS NULL THEN reviewed_at ELSE $6 END,
                wait_reason = COALESCE($7, wait_reason),
                updated_at = $6
          WHERE id = $1 RETURNING *`,
        [id, status, feeStatus, note, reviewedBy, timestamp, waitReason],
      ),
    async approveTournamentRegistration(tournamentId, registrationId, { reviewerId, timestamp }) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const tournament = await client.query(
          `SELECT id, COALESCE(NULLIF(capacity, 0), NULLIF(team_target, 0), 0)::int AS cap
             FROM tournaments WHERE id = $1 FOR UPDATE`,
          [tournamentId],
        );
        if (!tournament.rowCount) {
          await client.query('ROLLBACK');
          return { error: 'TOURNAMENT_NOT_FOUND' };
        }
        const reg = await client.query(
          `SELECT * FROM tournament_registrations WHERE id = $1 AND tournament_id = $2 FOR UPDATE`,
          [registrationId, tournamentId],
        );
        if (!reg.rowCount) {
          await client.query('ROLLBACK');
          return { error: 'REGISTRATION_NOT_FOUND' };
        }
        const current = reg.rows[0];
        if (!['submitted', 'waitlisted'].includes(current.status)) {
          await client.query('ROLLBACK');
          return { error: 'NOT_REVIEWABLE', registration: current };
        }
        if (current.players_required) {
          const missing = await client.query(
            `SELECT p.id AS player_id, p.name FROM registration_roster rr
               JOIN players p ON p.id = rr.player_id
               LEFT JOIN team_memberships m
                 ON m.player_id = p.id AND m.team_id = p.team_id
                AND m.state = 'active' AND m.user_id IS NOT NULL
              WHERE rr.registration_id = $1 AND m.id IS NULL
              ORDER BY rr.batting_order ASC`,
            [registrationId],
          );
          if (missing.rowCount) {
            await client.query('ROLLBACK');
            return { error: 'PLAYERS_PENDING', missing: missing.rows };
          }
        }
        const cap = Number(tournament.rows[0].cap || 0);
        const approved = await client.query(
          `SELECT COUNT(*)::int AS n FROM tournament_registrations WHERE tournament_id = $1 AND status = 'approved'`,
          [tournamentId],
        );
        const approvedCount = Number(approved.rows[0].n || 0);
        if (cap > 0 && approvedCount >= cap) {
          await client.query('ROLLBACK');
          return { full: true, capacity: cap, approved: approvedCount };
        }
        const updated = await client.query(
          `UPDATE tournament_registrations
              SET status = 'approved', wait_reason = '', reviewed_by = $2, reviewed_at = $3, updated_at = $3
            WHERE id = $1 RETURNING *`,
          [registrationId, reviewerId, timestamp],
        );
        await client.query('COMMIT');
        return { registration: updated.rows[0], capacity: cap, approved: approvedCount + 1 };
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },
    listApprovedTeamIds: async (tournamentId) => {
      const rows = await many(
        `SELECT team_id FROM tournament_registrations WHERE tournament_id = $1 AND status = 'approved' ORDER BY created_at ASC`,
        [tournamentId],
      );
      return rows.map((r) => r.team_id);
    },

    /* ------------------------------------------- Phase 6: fixtures */
    listTeamsByIds: (ids) =>
      ids?.length
        ? many('SELECT id, name, short_name, color, created_at FROM teams WHERE id = ANY($1::text[])', [ids])
        : [],
    getTournamentRules: (tournamentId) =>
      one('SELECT * FROM tournament_rules WHERE tournament_id = $1', [tournamentId]),
    /** Null when the rules are no longer at the version that was read. */
    upsertTournamentRules: (row, expectedVersion) =>
      one(
        `INSERT INTO tournament_rules
           (tournament_id, points_win, points_tie, points_no_result, points_loss, tie_break_order, version, updated_at,
            bonus_enabled, bonus_points)
         VALUES ($1,$2,$3,$4,$5,$6::jsonb,1,$7,$8,$9)
         ON CONFLICT (tournament_id) DO UPDATE SET
           points_win = EXCLUDED.points_win, points_tie = EXCLUDED.points_tie,
           points_no_result = EXCLUDED.points_no_result, points_loss = EXCLUDED.points_loss,
           tie_break_order = EXCLUDED.tie_break_order,
           bonus_enabled = EXCLUDED.bonus_enabled, bonus_points = EXCLUDED.bonus_points,
           version = tournament_rules.version + 1, updated_at = EXCLUDED.updated_at
         WHERE tournament_rules.version = $10
         RETURNING *`,
        [
          row.tournament_id,
          row.points_win,
          row.points_tie,
          row.points_no_result,
          row.points_loss,
          JSON.stringify(row.tie_break_order),
          row.updated_at,
          row.bonus_enabled,
          row.bonus_points,
          expectedVersion,
        ],
      ),
    createTournamentStage: (row) =>
      one(
        `INSERT INTO tournament_stages
           (id, tournament_id, seq, name, format, round_name, published, config, created_at, updated_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8::jsonb,$9,$9) RETURNING *`,
        [
          row.id,
          row.tournament_id,
          row.seq ?? 1,
          row.name,
          row.format,
          row.round_name || '',
          row.published ? 1 : 0,
          JSON.stringify(row.config || {}),
          row.created_at,
        ],
      ),
    listTournamentStages: (tournamentId) =>
      many('SELECT * FROM tournament_stages WHERE tournament_id = $1 ORDER BY seq ASC, created_at ASC', [
        tournamentId,
      ]),
    createFixture: (row) =>
      one(
        `INSERT INTO fixtures
           (id, tournament_id, stage_id, round, slot, match_id, team_a_id, team_b_id, scheduled_at,
            venue, status, depends_on_fixture_id, winner_team_id, result_text, placeholder,
            created_at, updated_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$16) RETURNING *`,
        [
          row.id,
          row.tournament_id,
          row.stage_id,
          row.round || '',
          row.slot ?? 0,
          row.match_id ?? null,
          row.team_a_id ?? null,
          row.team_b_id ?? null,
          row.scheduled_at ?? null,
          row.venue || '',
          row.status || 'draft',
          row.depends_on_fixture_id ?? null,
          row.winner_team_id ?? null,
          row.result_text || '',
          row.placeholder || '',
          row.created_at,
        ],
      ),
    /** Saves a whole draw with one query. */
    createFixtures: async (rows) => {
      const saved = await many(
        `INSERT INTO fixtures
           (id, tournament_id, stage_id, round, slot, team_a_id, team_b_id, scheduled_at,
            venue, status, placeholder, created_at, updated_at)
         SELECT id, tournament_id, stage_id, round, slot, team_a_id, team_b_id, scheduled_at,
                venue, status, placeholder, created_at, created_at
           FROM jsonb_to_recordset($1::jsonb)
             AS x(id text, tournament_id text, stage_id text, round text, slot int, team_a_id text,
                  team_b_id text, scheduled_at bigint, venue text, status text, placeholder text,
                  created_at bigint)
         RETURNING *`,
        [JSON.stringify(rows)],
      );
      return saved.sort((a, b) => a.slot - b.slot);
    },
    getFixture: (id) => one('SELECT * FROM fixtures WHERE id = $1', [id]),
    getFixtureByMatch: (matchId) => one('SELECT * FROM fixtures WHERE match_id = $1', [matchId]),
    /** Its fixtures go with it; matches stay. */
    deleteTournamentStage: (id) => q('DELETE FROM tournament_stages WHERE id = $1', [id]),
    listFixtures: (tournamentId) =>
      many(
        `SELECT * FROM fixtures WHERE tournament_id = $1
          ORDER BY CASE WHEN scheduled_at IS NULL THEN 1 ELSE 0 END, scheduled_at ASC, slot ASC, created_at ASC`,
        [tournamentId],
      ),
    updateFixture: (id, fields) => {
      const map = {
        round: 'round',
        slot: 'slot',
        matchId: 'match_id',
        teamAId: 'team_a_id',
        teamBId: 'team_b_id',
        scheduledAt: 'scheduled_at',
        venue: 'venue',
        status: 'status',
        dependsOnFixtureId: 'depends_on_fixture_id',
        winnerTeamId: 'winner_team_id',
        resultText: 'result_text',
        placeholder: 'placeholder',
        bonusEligible: 'bonus_eligible',
        updatedAt: 'updated_at',
      };
      const sets = [];
      const params = [];
      for (const [key, value] of Object.entries(fields || {})) {
        if (!map[key] || value === undefined) continue;
        params.push(value);
        sets.push(`${map[key]} = $${params.length}`);
      }
      if (!sets.length) return one('SELECT * FROM fixtures WHERE id = $1', [id]);
      params.push(id);
      return one(
        `UPDATE fixtures SET ${sets.join(', ')} WHERE id = $1 RETURNING *`.replace('WHERE id = $1', `WHERE id = $${params.length}`),
        params,
      );
    },
    createMatchForFixture: (row) =>
      one(
        `INSERT INTO matches
           (id, team_a_id, team_b_id, overs, venue, tournament, overlay_slug, overlay_name,
            status, result_text, toss_winner_id, toss_decision, created_by, tournament_id, fixture_id,
            created_at, updated_at)
         VALUES ($1,$2,$3,$4,$5,$6,'','',$7,'',$8,'bat',$9,$10,$11,$12,$12) RETURNING *`,
        [
          row.id,
          row.team_a_id,
          row.team_b_id,
          row.overs,
          row.venue || '',
          row.tournament || 'ActiScore League',
          row.status || 'setup',
          row.toss_winner_id ?? null,
          row.created_by ?? null,
          row.tournament_id ?? null,
          row.fixture_id ?? null,
          row.created_at,
        ],
      ),
    /** Open matches this person may score. Same rules as matchAccess.js. */
    listScorableMatchIds: async (userId) =>
      (
        await many(
          `SELECT m.id
             FROM matches m
             LEFT JOIN tournaments t ON t.id = m.tournament_id
            WHERE m.status IN ('setup', 'live')
              AND (EXISTS (SELECT 1 FROM match_scorers s WHERE s.match_id = m.id AND s.user_id = $1)
              OR CASE
                WHEN t.id IS NULL THEN m.created_by = $1
                ELSE COALESCE(NULLIF(t.owner_user_id, ''), t.created_by) = $1
                  OR EXISTS (
                    SELECT 1 FROM tournament_members mem
                     WHERE mem.tournament_id = t.id AND mem.user_id = $1 AND mem.status = 'active'
                       AND (mem.role IN ('owner', 'scorer')
                         OR (mem.role = 'co_organizer' AND EXISTS (
                           SELECT 1 FROM tournament_permissions p
                            WHERE p.tournament_member_id = mem.id AND p.granted
                              AND p.permission_key IN ('manage_tournament', 'manage_fixtures', 'score_matches')))))
              END)`,
          [userId],
        )
      ).map((row) => row.id),
    isMatchScorer: async (matchId, userId) =>
      Boolean(await one('SELECT 1 FROM match_scorers WHERE match_id = $1 AND user_id = $2', [matchId, userId])),
    /** True when the person was not a scorer of the match before. */
    addMatchScorer: async ({ matchId, userId, addedBy, at }) =>
      Boolean(
        await one(
          `INSERT INTO match_scorers (match_id, user_id, added_by, created_at) VALUES ($1,$2,$3,$4)
           ON CONFLICT (match_id, user_id) DO NOTHING RETURNING user_id`,
          [matchId, userId, addedBy, at],
        ),
      ),
    countMatchPlayers: (ids) =>
      ids?.length
        ? many(
            `SELECT match_id, team_id, COUNT(*)::int AS players
               FROM match_players WHERE match_id = ANY($1::text[]) GROUP BY match_id, team_id`,
            [ids],
          )
        : [],
    listInningsForMatches: (ids) =>
      ids?.length
        ? many('SELECT * FROM innings WHERE match_id = ANY($1::text[]) ORDER BY match_id, number', [ids])
        : [],
    listEventsForMatches: (ids) =>
      ids?.length
        ? many(
            `SELECT e.* FROM ball_events e
               JOIN innings i ON i.id = e.innings_id
              WHERE i.match_id = ANY($1::text[])
              ORDER BY e.innings_id, e.seq`,
            [ids],
          )
        : [],
    saveStandingsSnapshot: (tournamentId, rows, computedAt) =>
      one(
        `INSERT INTO standings_snapshots (tournament_id, computed_at, rows)
         VALUES ($1,$2,$3::jsonb)
         ON CONFLICT (tournament_id) DO UPDATE SET computed_at = EXCLUDED.computed_at, rows = EXCLUDED.rows
         RETURNING *`,
        [tournamentId, computedAt, JSON.stringify(rows || [])],
      ),
    getStandingsSnapshot: (tournamentId) =>
      one('SELECT * FROM standings_snapshots WHERE tournament_id = $1', [tournamentId]),

    /* ------------------------------------------- Phase 7: scoring commands */
    getScorerLease: (matchId) =>
      one('SELECT * FROM scorer_leases WHERE match_id = $1', [matchId]),
    async acquireScorerLease({ matchId, userId, ttlMs, timestamp, deviceId = null, force = false }) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const match = await client.query('SELECT id, revision FROM matches WHERE id = $1', [matchId]);
        if (!match.rowCount) {
          await client.query('ROLLBACK');
          return { error: 'MATCH_NOT_FOUND' };
        }
        const revision = Number(match.rows[0].revision || 0);
        const existing = (
          await client.query('SELECT * FROM scorer_leases WHERE match_id = $1 FOR UPDATE', [matchId])
        ).rows[0];
        // The same account on a second phone is a different scorer.
        const same =
          existing?.scorer_user_id === userId &&
          (!deviceId || !existing.device_id || existing.device_id === deviceId);
        const active = existing && Number(existing.lease_expires_at) > timestamp;
        let row;
        if (!existing) {
          row = (
            await client.query(
              `INSERT INTO scorer_leases (match_id, scorer_user_id, epoch, lease_expires_at, created_at, updated_at, device_id)
               VALUES ($1,$2,1,$3,$4,$4,$5) RETURNING *`,
              [matchId, userId, timestamp + ttlMs, timestamp, deviceId],
            )
          ).rows[0];
        } else if (same && active) {
          row = (
            await client.query(
              `UPDATE scorer_leases
                  SET lease_expires_at = $2, updated_at = $3, device_id = COALESCE($4, device_id)
                WHERE match_id = $1 RETURNING *`,
              [matchId, timestamp + ttlMs, timestamp, deviceId],
            )
          ).rows[0];
        } else if (active && !force) {
          await client.query('ROLLBACK');
          return {
            held: true,
            scorerUserId: existing.scorer_user_id,
            epoch: Number(existing.epoch),
            leaseExpiresAt: Number(existing.lease_expires_at),
            deviceId: existing.device_id,
          };
        } else {
          row = (
            await client.query(
              `UPDATE scorer_leases
                  SET scorer_user_id = $2, epoch = epoch + 1, lease_expires_at = $3, updated_at = $4,
                      device_id = $5
                WHERE match_id = $1 RETURNING *`,
              [matchId, userId, timestamp + ttlMs, timestamp, deviceId],
            )
          ).rows[0];
        }
        await client.query('COMMIT');
        return {
          lease: {
            matchId: row.match_id,
            scorerUserId: row.scorer_user_id,
            epoch: Number(row.epoch),
            leaseExpiresAt: Number(row.lease_expires_at),
          },
          revision,
          // Nobody else has scored since this phone last did.
          resumed: Boolean(same && deviceId && existing.device_id === deviceId),
        };
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },
    async releaseScorerLease({ matchId, userId, timestamp }) {
      const row = await one(
        `UPDATE scorer_leases SET lease_expires_at = 0, updated_at = $3
          WHERE match_id = $1 AND scorer_user_id = $2 RETURNING *`,
        [matchId, userId, timestamp],
      );
      return row
        ? {
            matchId: row.match_id,
            scorerUserId: row.scorer_user_id,
            epoch: Number(row.epoch),
            leaseExpiresAt: Number(row.lease_expires_at),
            released: true,
          }
        : null;
    },
    listScoreEvents: (matchId, afterRevision = 0) =>
      many(
        `SELECT * FROM match_score_events WHERE match_id = $1 AND revision > $2
          ORDER BY revision ASC LIMIT 500`,
        [matchId, afterRevision],
      ),
    async withScoringTransaction(matchId, fn) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const tx = {
          getMatch: async () =>
            (await client.query('SELECT * FROM matches WHERE id = $1 FOR UPDATE', [matchId])).rows[0] || null,
          getLease: async () =>
            (await client.query('SELECT * FROM scorer_leases WHERE match_id = $1 FOR UPDATE', [matchId])).rows[0] || null,
          getCommand: async (id) =>
            (await client.query('SELECT * FROM match_commands WHERE id = $1', [id])).rows[0] || null,
          getInnings: async () =>
            (await client.query('SELECT * FROM innings WHERE match_id = $1 ORDER BY number', [matchId])).rows,
          getEvents: async (inningsId) =>
            (
              await client.query(
                'SELECT * FROM ball_events WHERE innings_id = $1 AND voided_at IS NULL ORDER BY seq',
                [inningsId],
              )
            ).rows,
          countSquad: async (teamId) =>
            Number(
              (
                await client.query(
                  'SELECT COUNT(*) AS players FROM match_players WHERE match_id = $1 AND team_id = $2',
                  [matchId, teamId],
                )
              ).rows[0].players,
            ),
          getMaxSeq: async (inningsId) =>
            Number(
              (
                await client.query('SELECT COALESCE(MAX(seq), 0) AS s FROM ball_events WHERE innings_id = $1', [
                  inningsId,
                ])
              ).rows[0].s,
            ),
          getEvent: async (id) =>
            (await client.query('SELECT * FROM ball_events WHERE id = $1', [id])).rows[0] || null,
          insertEvent: async (row) =>
            (
              await client.query(
                `INSERT INTO ball_events
                   (id, innings_id, seq, batter_id, non_striker_id, bowler_id, runs_bat, extra_runs,
                    extra_type, is_wicket, wicket_type, dismissed_player_id, fielder_id, created_at,
                    voided_at, voided_by)
                 VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,NULL,NULL) RETURNING *`,
                [
                  row.id,
                  row.innings_id,
                  row.seq,
                  row.batter_id,
                  row.non_striker_id ?? null,
                  row.bowler_id,
                  row.runs_bat,
                  row.extra_runs,
                  row.extra_type,
                  row.is_wicket,
                  row.wicket_type ?? null,
                  row.dismissed_player_id ?? null,
                  row.fielder_id ?? null,
                  row.created_at,
                ],
              )
            ).rows[0],
          voidEvent: async (id, voidedAt, voidedBy) => {
            await client.query(
              `UPDATE ball_events SET voided_at = $2, voided_by = $3 WHERE id = $1 AND voided_at IS NULL`,
              [id, voidedAt, voidedBy],
            );
          },
          insertInnings: async (row) =>
            (
              await client.query(
                `INSERT INTO innings (id, match_id, number, batting_team_id, bowling_team_id, target)
                 VALUES ($1,$2,$3,$4,$5,$6)
                 ON CONFLICT (id) DO NOTHING RETURNING *`,
                [row.id, matchId, row.number, row.batting_team_id, row.bowling_team_id, row.target ?? null],
              )
            ).rows[0] || null,
          deleteInnings: async (id) => {
            const res = await client.query(
              'DELETE FROM innings WHERE id = $1 AND match_id = $2',
              [id, matchId],
            );
            return res.rowCount > 0;
          },
          updateMatch: async (fields) => {
            const map = {
              revision: 'revision',
              status: 'status',
              resultText: 'result_text',
              completedAt: 'completed_at',
              finalisedAt: 'finalised_at',
              finalisedBy: 'finalised_by',
              updatedAt: 'updated_at',
            };
            const sets = [];
            const params = [];
            for (const [key, value] of Object.entries(fields || {})) {
              if (!map[key] || value === undefined) continue;
              params.push(value);
              sets.push(`${map[key]} = $${params.length}`);
            }
            if (!sets.length) return null;
            params.push(matchId);
            return (
              await client.query(
                `UPDATE matches SET ${sets.join(', ')} WHERE id = $${params.length} RETURNING *`,
                params,
              )
            ).rows[0];
          },
          getTeamShort: async (id) => {
            const row = (
              await client.query('SELECT id, name, short_name FROM teams WHERE id = $1', [id])
            ).rows[0];
            return row || null;
          },
          insertCommand: async (row) =>
            (
              await client.query(
                `INSERT INTO match_commands
                   (id, match_id, revision, lease_epoch, actor_user_id, type, payload, result, created_at)
                 VALUES ($1,$2,$3,$4,$5,$6,$7::jsonb,$8::jsonb,$9) RETURNING *`,
                [
                  row.id,
                  matchId,
                  row.revision,
                  row.lease_epoch,
                  row.actor_user_id ?? null,
                  row.type,
                  JSON.stringify(row.payload || {}),
                  JSON.stringify(row.result || {}),
                  row.created_at,
                ],
              )
            ).rows[0],
          insertScoreEvent: async (row) =>
            (
              await client.query(
                `INSERT INTO match_score_events
                   (id, match_id, revision, event_type, payload, committed_at)
                 VALUES ($1,$2,$3,$4,$5::jsonb,$6) RETURNING *`,
                [
                  row.id,
                  matchId,
                  row.revision,
                  row.event_type,
                  JSON.stringify(row.payload || {}),
                  row.committed_at,
                ],
              )
            ).rows[0],
        };
        const result = await fn(tx);
        await client.query('COMMIT');
        return result;
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },

    /* ------------------------------------------- Phase 8: officials/stats */
    listOfficials: (role = null) =>
      role
        ? many('SELECT * FROM officials WHERE active = 1 AND role = $1 ORDER BY name', [role])
        : many('SELECT * FROM officials WHERE active = 1 ORDER BY role, name'),
    getOfficialById: (id) => one('SELECT * FROM officials WHERE id = $1', [id]),
    createOfficialRow: (row) =>
      one(
        `INSERT INTO officials (id, name, phone, role, active, notes, created_at, updated_at)
         VALUES ($1,$2,$3,$4,1,'',$5,$5) RETURNING *`,
        [row.id, row.name, row.phone, row.role, row.created_at],
      ),
    listMatchOfficials: (matchId) =>
      many('SELECT * FROM match_officials WHERE match_id = $1 ORDER BY assigned_at ASC', [matchId]),
    getMatchOfficial: (id) => one('SELECT * FROM match_officials WHERE id = $1', [id]),
    findActiveMatchOfficialForRole: (matchId, role) =>
      one(
        `SELECT * FROM match_officials WHERE match_id = $1 AND role = $2
          AND status IN ('assigned', 'accepted') ORDER BY assigned_at DESC LIMIT 1`,
        [matchId, role],
      ),
    insertMatchOfficial: (row) =>
      one(
        `INSERT INTO match_officials
           (id, match_id, official_id, role, name, phone, template_key, message_status,
            assigned_at, status, user_id, is_replacement_of, updated_at)
         VALUES ($1,$2,$3,$4,$5,$6,'officials_assignment','queued',$7,$8,$9,$10,$7) RETURNING *`,
        [
          row.id,
          row.match_id,
          row.official_id ?? null,
          row.role,
          row.name,
          row.phone,
          row.assigned_at,
          row.status || 'assigned',
          row.user_id ?? null,
          row.is_replacement_of ?? null,
        ],
      ),
    updateMatchOfficial: (id, fields) => {
      const map = { status: 'status', responded_at: 'responded_at', updated_at: 'updated_at' };
      const sets = [];
      const params = [];
      for (const [key, value] of Object.entries(fields || {})) {
        if (!map[key] || value === undefined) continue;
        params.push(value);
        sets.push(`${map[key]} = $${params.length}`);
      }
      if (!sets.length) return one('SELECT * FROM match_officials WHERE id = $1', [id]);
      params.push(id);
      return one(
        `UPDATE match_officials SET ${sets.join(', ')} WHERE id = $${params.length} RETURNING *`,
        params,
      );
    },

    /* ------------------------------------------- Phase 8: notifications */
    getNotificationPreferences: (userId) =>
      one('SELECT * FROM user_notification_preferences WHERE user_id = $1', [userId]),
    upsertNotificationPreferences: (row) =>
      one(
        `INSERT INTO user_notification_preferences (user_id, in_app, whatsapp, push, categories, updated_at)
         VALUES ($1,$2,$3,$4,$5::jsonb,$6)
         ON CONFLICT (user_id) DO UPDATE SET
           in_app = EXCLUDED.in_app, whatsapp = EXCLUDED.whatsapp, push = EXCLUDED.push,
           categories = EXCLUDED.categories, updated_at = EXCLUDED.updated_at
         RETURNING *`,
        [
          row.user_id,
          row.in_app ? 1 : 0,
          row.whatsapp ? 1 : 0,
          row.push ? 1 : 0,
          JSON.stringify(row.categories || {}),
          row.updated_at,
        ],
      ),
    insertNotification: (row) =>
      one(
        `INSERT INTO notifications
           (id, user_id, actor_id, type, entity_id, is_read, created_at, title, message)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING *`,
        [
          row.id,
          row.user_id,
          row.actor_id ?? null,
          row.type,
          row.entity_id ?? null,
          row.is_read ? 1 : 0,
          row.created_at,
          row.title || '',
          row.message || '',
        ],
      ),
    listNotifications: (userId, limit = 50) =>
      many('SELECT * FROM notifications WHERE user_id = $1 ORDER BY created_at DESC LIMIT $2', [userId, limit]),
    markNotificationsRead: async (userId, ids = null) => {
      const res = ids?.length
        ? await q(
            'UPDATE notifications SET is_read = 1 WHERE user_id = $1 AND id = ANY($2::text[]) AND is_read = 0',
            [userId, ids],
          )
        : await q('UPDATE notifications SET is_read = 1 WHERE user_id = $1 AND is_read = 0', [userId]);
      return res.rowCount;
    },
    enqueueOutbox: (row) =>
      one(
        `INSERT INTO notification_outbox
           (id, event_type, aggregate_type, aggregate_id, recipient_user_id, payload, status,
            attempts, available_at, dedupe_key, created_at)
         VALUES ($1,$2,$3,$4,$5,$6::jsonb,'pending',0,$7,$8,$9)
         ON CONFLICT (dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING
         RETURNING *`,
        [
          row.id,
          row.event_type,
          row.aggregate_type,
          row.aggregate_id,
          row.recipient_user_id ?? null,
          JSON.stringify(row.payload || {}),
          row.available_at ?? row.created_at,
          row.dedupe_key ?? null,
          row.created_at,
        ],
      ),
    async requeueExpiredOutbox(timestamp) {
      const res = await q(
        `UPDATE notification_outbox
            SET status = CASE WHEN attempts >= 5 THEN 'failed' ELSE 'pending' END,
                last_error = COALESCE(last_error, 'worker lease expired'), available_at = $1,
                locked_by = NULL, locked_at = NULL, lease_until = NULL
          WHERE status = 'claimed' AND lease_until IS NOT NULL AND lease_until < $1`,
        [timestamp],
      );
      return res.rowCount;
    },
    claimOutbox: ({ workerId, timestamp, limit = 20, leaseMs = 60_000 }) =>
      many(
        `UPDATE notification_outbox AS o
            SET status = 'claimed', locked_by = $1, locked_at = $2, lease_until = $3,
                attempts = o.attempts + 1
          WHERE o.id IN (
            SELECT id FROM notification_outbox
             WHERE status = 'pending' AND available_at <= $2
             ORDER BY available_at ASC
             FOR UPDATE SKIP LOCKED
             LIMIT $4
          )
          RETURNING o.*`,
        [workerId, timestamp, timestamp + leaseMs, limit],
      ),
    markOutboxProcessed: (id, timestamp, note = null) =>
      one(
        `UPDATE notification_outbox
            SET status = 'processed', processed_at = $2, last_error = $3,
                locked_by = NULL, locked_at = NULL, lease_until = NULL
          WHERE id = $1 RETURNING *`,
        [id, timestamp, note],
      ),
    markOutboxFailed: (id, { status = 'pending', availableAt = null, error = null, timestamp }) =>
      availableAt != null
        ? one(
            `UPDATE notification_outbox
                SET status = 'pending', available_at = $3, last_error = $2,
                    locked_by = NULL, locked_at = NULL, lease_until = NULL
              WHERE id = $1 RETURNING *`,
            [id, error, availableAt],
          )
        : one(
            `UPDATE notification_outbox
                SET status = $2, last_error = $3,
                    locked_by = NULL, locked_at = NULL, lease_until = NULL
              WHERE id = $1 RETURNING *`,
            [id, status, error],
          ),
    listOutbox: ({ limit = 100, status = null } = {}) =>
      status
        ? many('SELECT * FROM notification_outbox WHERE status = $1 ORDER BY created_at DESC LIMIT $2', [status, limit])
        : many('SELECT * FROM notification_outbox ORDER BY created_at DESC LIMIT $1', [limit]),

    /* ------------------------------------------- Phase 8: stats snapshots */
    saveMatchStatsSnapshot: (matchId, revision, payload, timestamp) =>
      one(
        `INSERT INTO match_stats_snapshots (match_id, revision, computed_at, payload)
         VALUES ($1,$2,$3,$4::jsonb)
         ON CONFLICT (match_id) DO UPDATE SET
           revision = EXCLUDED.revision, computed_at = EXCLUDED.computed_at, payload = EXCLUDED.payload
         RETURNING *`,
        [matchId, revision, timestamp, JSON.stringify(payload || {})],
      ),
    getMatchStatsSnapshot: (matchId) =>
      one('SELECT * FROM match_stats_snapshots WHERE match_id = $1', [matchId]),
    listActiveEventsForPlayer: (playerId) =>
      many(
        `SELECT e.*, i.match_id
           FROM ball_events e
           JOIN innings i ON i.id = e.innings_id
          WHERE e.voided_at IS NULL
            AND (e.batter_id = $1 OR e.bowler_id = $1 OR e.fielder_id = $1)
          ORDER BY i.match_id, i.number, e.seq`,
        [playerId],
      ),

    /* ------------------------------------------- Phase 9: broadcast */
    getPackageBySlug: (slug) =>
      one('SELECT id, name, slug, version, status, manifest FROM graphics_packages WHERE slug = $1', [slug]),
    insertOverlayOutput: (row) =>
      one(
        `INSERT INTO overlay_outputs
           (id, match_id, label, kind, token_hash, token_prefix, created_by, created_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8) RETURNING *`,
        [row.id, row.match_id, row.label || '', row.kind || 'graphics', row.token_hash, row.token_prefix || '', row.created_by ?? null, row.created_at],
      ),
    findOverlayOutputByTokenHash: (hash) =>
      one('SELECT * FROM overlay_outputs WHERE token_hash = $1', [hash]),
    getOverlayOutput: (id) => one('SELECT * FROM overlay_outputs WHERE id = $1', [id]),
    listOverlayOutputs: (matchId) =>
      many('SELECT * FROM overlay_outputs WHERE match_id = $1 ORDER BY created_at DESC', [matchId]),
    async revokeOverlayOutput(id, matchId, timestamp) {
      const res = await q(
        `UPDATE overlay_outputs SET revoked_at = $3
          WHERE id = $1 AND match_id = $2 AND revoked_at IS NULL RETURNING id`,
        [id, matchId, timestamp],
      );
      return res.rowCount > 0;
    },
    async touchOverlayOutput(id, timestamp) {
      await q('UPDATE overlay_outputs SET last_accessed_at = $2 WHERE id = $1', [id, timestamp]);
    },
    getMatchTheme: (matchId) =>
      one('SELECT * FROM match_theme_assignments WHERE match_id = $1', [matchId]),
    upsertMatchTheme: (row) =>
      one(
        `INSERT INTO match_theme_assignments (match_id, slug, package_id, updated_by, updated_at)
         VALUES ($1,$2,$3,$4,$5)
         ON CONFLICT (match_id) DO UPDATE SET
           slug = EXCLUDED.slug, package_id = EXCLUDED.package_id,
           updated_by = EXCLUDED.updated_by, updated_at = EXCLUDED.updated_at
         RETURNING *`,
        [row.match_id, row.slug || '', row.package_id ?? null, row.updated_by ?? null, row.updated_at],
      ),
    insertThemeHistory: (row) =>
      one(
        `INSERT INTO match_theme_history (id, match_id, slug, package_id, changed_by, changed_at)
         VALUES ($1,$2,$3,$4,$5,$6) RETURNING *`,
        [row.id, row.match_id, row.slug || '', row.package_id ?? null, row.changed_by ?? null, row.changed_at],
      ),
    listThemeHistory: (matchId, limit = 20) =>
      many(
        'SELECT * FROM match_theme_history WHERE match_id = $1 ORDER BY changed_at DESC, id DESC LIMIT $2',
        [matchId, limit],
      ),
    createPairingCode: (row) =>
      one(
        `INSERT INTO broadcast_pairing_codes (code, match_id, created_by, expires_at, created_at)
         VALUES ($1,$2,$3,$4,$5) RETURNING *`,
        [row.code, row.match_id, row.created_by ?? null, row.expires_at, row.created_at],
      ),
    findValidPairingCode: (code, timestamp) =>
      one(
        `SELECT * FROM broadcast_pairing_codes
          WHERE code = $1 AND used_at IS NULL AND expires_at > $2 LIMIT 1`,
        [code, timestamp],
      ),
    markPairingCodeUsed: (code, deviceId, timestamp) =>
      one(
        `UPDATE broadcast_pairing_codes SET used_at = $2, device_id = $3
          WHERE code = $1 AND used_at IS NULL RETURNING *`,
        [code, timestamp, deviceId],
      ),
    insertBroadcastDevice: (row) =>
      one(
        `INSERT INTO broadcast_devices
           (id, user_id, name, platform, app_version, match_id, engine, capabilities, status,
            refresh_hash, connected, created_at, updated_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8::jsonb,$9::jsonb,$10,0,$11,$11) RETURNING *`,
        [
          row.id,
          row.user_id ?? null,
          row.name || 'ActiScore Broadcast Connect',
          row.platform || '',
          row.app_version || '',
          row.match_id ?? null,
          row.engine || '',
          JSON.stringify(row.capabilities || {}),
          JSON.stringify(row.status || {}),
          row.refresh_hash || '',
          row.created_at,
        ],
      ),
    getBroadcastDevice: (id) => one('SELECT * FROM broadcast_devices WHERE id = $1', [id]),
    getBroadcastDeviceByRefreshHash: (hash) =>
      one('SELECT * FROM broadcast_devices WHERE refresh_hash = $1', [hash]),
    listBroadcastDevices: (matchId) =>
      many('SELECT * FROM broadcast_devices WHERE match_id = $1 ORDER BY created_at DESC', [matchId]),
    async revokeBroadcastDevice(id, timestamp) {
      const res = await q(
        `UPDATE broadcast_devices SET revoked_at = $2, connected = 0, updated_at = $2
          WHERE id = $1 AND revoked_at IS NULL RETURNING id`,
        [id, timestamp],
      );
      return res.rowCount > 0;
    },
    updateBroadcastDeviceRefresh: (id, refreshHash, timestamp) =>
      one('UPDATE broadcast_devices SET refresh_hash = $2, updated_at = $3 WHERE id = $1 RETURNING *', [
        id,
        refreshHash,
        timestamp,
      ]),
    insertBroadcastAudit: (row) =>
      one(
        `INSERT INTO broadcast_audit (id, match_id, device_id, event, detail, created_at)
         VALUES ($1,$2,$3,$4,$5::jsonb,$6) RETURNING *`,
        [row.id, row.match_id ?? null, row.device_id ?? null, row.event, JSON.stringify(row.detail || {}), row.created_at],
      ),

    /* ------------------------------------------- Phase 10: community/store */
    /** Newest first; a "Looking for" post goes away when its day is over. */
    listPosts: ({ kind = null, tag = null, cityKeys = [], offset = 0, limit = 20, at = Date.now() } = {}) =>
      many(
        `SELECT p.*, u.avatar_url, u.username,
                (SELECT COUNT(*)::int FROM post_comments c WHERE c.post_id = p.id AND c.hidden = 0) AS comment_count
           FROM posts p LEFT JOIN users u ON u.id = p.user_id
          WHERE p.hidden = 0 AND ($2::text IS NULL OR p.kind = $2)
            AND ($3::text IS NULL OR p.tag = $3)
            AND (cardinality($4::text[]) = 0 OR p.city_key = ANY($4))
            AND (p.open_until IS NULL OR p.open_until >= $5)
            AND (p.user_id IS NULL OR (u.deleted_at IS NULL AND u.suspended_at IS NULL))
          ORDER BY p.created_at DESC, p.id DESC OFFSET $6 LIMIT $1`,
        [limit, kind, tag, cityKeys, at, offset],
      ),
    countOpenPosts: async (userId, at) =>
      (await one(
        `SELECT COUNT(*)::int AS n FROM posts
          WHERE user_id = $1 AND kind = 'looking' AND hidden = 0 AND open_until >= $2`,
        [userId, at],
      ))?.n ?? 0,
    insertPost: (row) =>
      one(
        `INSERT INTO posts (id, kind, author, title, body, tag, likes, hidden, user_id, created_at, updated_at,
                            details, city, city_key, contact, open_until)
         VALUES ($1,$2,$3,$4,$5,$6,0,0,$7,$8,$8,$9::jsonb,$10,$11,$12,$13) RETURNING *`,
        [
          row.id, row.kind || 'community', row.author, row.title, row.body, row.tag ?? null, row.user_id ?? null, row.created_at,
          JSON.stringify(row.details || {}), row.city || '', row.city_key || '', row.contact || 'message', row.open_until ?? null,
        ],
      ),
    getPost: (id) => one('SELECT * FROM posts WHERE id = $1', [id]),
    hidePost: (id, hiddenBy, timestamp) =>
      one(
        `UPDATE posts SET hidden = 1, hidden_by = $2, hidden_at = $3, updated_at = $3
          WHERE id = $1 AND hidden = 0 RETURNING *`,
        [id, hiddenBy ?? null, timestamp],
      ),
    listComments: (postId) =>
      many('SELECT * FROM post_comments WHERE post_id = $1 AND hidden = 0 ORDER BY created_at ASC', [postId]),
    getComment: (id) => one('SELECT * FROM post_comments WHERE id = $1', [id]),
    insertComment: (row) =>
      one(
        `INSERT INTO post_comments (id, post_id, user_id, author_name, body, hidden, created_at)
         VALUES ($1,$2,$3,$4,$5,0,$6) RETURNING *`,
        [row.id, row.post_id, row.user_id ?? null, row.author_name || '', row.body, row.created_at],
      ),
    hideComment: (id) =>
      one('UPDATE post_comments SET hidden = 1 WHERE id = $1 RETURNING *', [id]),
    async togglePostReaction(postId, userId, timestamp) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const existing = await client.query(
          'SELECT post_id FROM post_reactions WHERE post_id = $1 AND user_id = $2',
          [postId, userId],
        );
        let liked;
        if (existing.rowCount) {
          await client.query('DELETE FROM post_reactions WHERE post_id = $1 AND user_id = $2', [postId, userId]);
          liked = false;
        } else {
          await client.query(
            `INSERT INTO post_reactions (post_id, user_id, kind, created_at) VALUES ($1,$2,'like',$3)`,
            [postId, userId, timestamp],
          );
          liked = true;
        }
        await client.query(
          'UPDATE posts SET likes = (SELECT COUNT(*)::int FROM post_reactions WHERE post_id = $1) WHERE id = $1',
          [postId],
        );
        const row = await client.query('SELECT likes FROM posts WHERE id = $1', [postId]);
        await client.query('COMMIT');
        return { liked, likes: Number(row.rows[0]?.likes || 0) };
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },
    insertReport: (row) =>
      one(
        `INSERT INTO content_reports (id, entity_type, entity_id, reporter_user_id, reason, status, created_at)
         VALUES ($1,$2,$3,$4,$5,'open',$6) RETURNING *`,
        [row.id, row.entity_type, row.entity_id, row.reporter_user_id ?? null, row.reason || '', row.created_at],
      ),
    findOpenReport: (entityType, entityId, reporterId) =>
      one(
        `SELECT * FROM content_reports WHERE entity_type = $1 AND entity_id = $2
          AND reporter_user_id = $3 AND status = 'open' LIMIT 1`,
        [entityType, entityId, reporterId],
      ),
    getReport: (id) => one('SELECT * FROM content_reports WHERE id = $1', [id]),
    listReports: ({ status = null, limit = 100 } = {}) =>
      status
        ? many('SELECT * FROM content_reports WHERE status = $1 ORDER BY created_at DESC LIMIT $2', [status, limit])
        : many('SELECT * FROM content_reports ORDER BY created_at DESC LIMIT $1', [limit]),
    updateReport: (id, { status, resolvedBy = null, timestamp }) =>
      one(
        `UPDATE content_reports SET status = $2, resolved_by = $3, resolved_at = $4 WHERE id = $1 RETURNING *`,
        [id, status, resolvedBy, timestamp],
      ),
    listProducts: () => many('SELECT * FROM products ORDER BY category, name'),
    getProductsByIds: (ids) =>
      ids?.length ? many('SELECT * FROM products WHERE id = ANY($1::text[])', [ids]) : [],
    async createOrderWithItems(order, items) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const inserted = await client.query(
          `INSERT INTO orders (id, user_id, total, items_json, created_at, status, payment_mode)
           VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING *`,
          [order.id, order.user_id, order.total, JSON.stringify(order.items_json || []), order.created_at, order.status || 'placed', order.payment_mode || 'demo'],
        );
        const savedItems = [];
        for (const item of items) {
          savedItems.push(
            (
              await client.query(
                `INSERT INTO order_items (id, order_id, product_id, name, unit_price, quantity)
                 VALUES ($1,$2,$3,$4,$5,$6) RETURNING *`,
                [item.id, order.id, item.product_id ?? null, item.name || '', item.unit_price, item.quantity],
              )
            ).rows[0],
          );
        }
        await client.query('COMMIT');
        return { order: inserted.rows[0], items: savedItems };
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },
    listOrdersByUser: (userId) =>
      many('SELECT * FROM orders WHERE user_id = $1 ORDER BY created_at DESC LIMIT 100', [userId]),
    listOrderItems: (orderId) =>
      many('SELECT * FROM order_items WHERE order_id = $1 ORDER BY id ASC', [orderId]),
    grantEntitlement: (row) =>
      one(
        `INSERT INTO entitlements (id, user_id, entitlement_key, source, status, order_id, granted_at)
         VALUES ($1,$2,$3,$4,'active',$5,$6)
         ON CONFLICT (user_id, entitlement_key) DO UPDATE SET
           status = 'active', source = EXCLUDED.source, order_id = EXCLUDED.order_id,
           granted_at = EXCLUDED.granted_at, revoked_at = NULL
         RETURNING *`,
        [row.id, row.user_id, row.entitlement_key, row.source || 'admin', row.order_id ?? null, row.granted_at],
      ),
    listUserEntitlements: (userId) =>
      many('SELECT * FROM entitlements WHERE user_id = $1 AND revoked_at IS NULL ORDER BY granted_at DESC', [userId]),
    listStreams: ({ liveOnly = false } = {}) =>
      liveOnly
        ? many("SELECT * FROM live_streams WHERE status = 'live' ORDER BY updated_at DESC")
        : many('SELECT * FROM live_streams ORDER BY updated_at DESC'),
    getStream: (id) => one('SELECT * FROM live_streams WHERE id = $1', [id]),
    /** The organiser's video for a match, or else the newest one an admin added. */
    getMatchStream: (matchId, { own = false } = {}) =>
      one(
        `SELECT * FROM live_streams
          WHERE match_id = $1 AND (is_match_stream OR (NOT $2::boolean AND status IN ('live', 'ended')))
          ORDER BY is_match_stream DESC, (status = 'live') DESC, updated_at DESC LIMIT 1`,
        [matchId, own],
      ),
    /** Adds the video at version 0, or changes the version the user saw; null when it is newer. */
    saveMatchStream: (row) =>
      row.expectedVersion === 0
        ? one(
            `INSERT INTO live_streams
               (id, match_id, title, provider, playback_url, status, created_by, created_at, updated_at, is_match_stream)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$8,TRUE)
             ON CONFLICT (match_id) WHERE is_match_stream DO NOTHING RETURNING *`,
            [row.id, row.matchId, row.title, row.provider, row.playbackUrl, row.status, row.userId, row.at],
          )
        : one(
            `UPDATE live_streams
                SET title = $3, provider = $4, playback_url = $5, status = $6, updated_at = $7, version = version + 1
              WHERE match_id = $1 AND is_match_stream AND version = $2 RETURNING *`,
            [row.matchId, row.expectedVersion, row.title, row.provider, row.playbackUrl, row.status, row.at],
          ),
    /* -------------------------------------------------------- highlights */
    /** Adds a video to a match and gives it the highlights that had none. The first known start stays. */
    async saveMatchVideo(row) {
      const video = await sideDb.one(
        `INSERT INTO match_videos (id, match_id, youtube_id, kind, started_at, added_by, created_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7)
         ON CONFLICT (match_id, youtube_id) DO UPDATE SET
           started_at = COALESCE(match_videos.started_at, EXCLUDED.started_at), kind = EXCLUDED.kind
         RETURNING *`,
        [row.id, row.matchId, row.youtubeId, row.kind, row.startedAt, row.userId ?? null, row.at],
      );
      await sideDb.q('UPDATE highlights SET video_id = $2 WHERE match_id = $1 AND video_id IS NULL', [row.matchId, video.id]);
      return video;
    },
    getMatchVideo: (id) => sideDb.one('SELECT * FROM match_videos WHERE id = $1', [id]),
    listMatchVideos: (matchId) =>
      sideDb.many('SELECT * FROM match_videos WHERE match_id = $1 ORDER BY created_at DESC, id DESC', [matchId]),
    /** The video new highlights go to: the newest one whose beginning is known. */
    latestMatchVideo: (matchId) =>
      sideDb.one(
        `SELECT * FROM match_videos WHERE match_id = $1
          ORDER BY (started_at IS NOT NULL) DESC, created_at DESC, id DESC LIMIT 1`,
        [matchId],
      ),
    setMatchVideoTiming: (id, { startedAt, offsetSeconds }) =>
      sideDb.one('UPDATE match_videos SET started_at = $2, offset_seconds = $3 WHERE id = $1 RETURNING *', [
        id,
        startedAt,
        offsetSeconds,
      ]),
    deleteMatchVideo: (id) => sideDb.q('DELETE FROM match_videos WHERE id = $1', [id]),
    getBallEvent: (id) => sideDb.one('SELECT id, created_at FROM ball_events WHERE id = $1', [id]),
    findTournamentByName: (name) =>
      sideDb.one('SELECT * FROM tournaments WHERE lower(name) = lower($1) ORDER BY created_at DESC LIMIT 1', [
        String(name).trim(),
      ]),
    /** A player of one of the match's teams, with that team; null for anyone else. */
    matchPlayerTeam: (matchId, playerId) =>
      sideDb.one(
        `SELECT p.id, COALESCE(mp.team_id, p.team_id) AS team_id
           FROM players p
           JOIN matches m ON m.id = $1
           LEFT JOIN match_players mp ON mp.match_id = m.id AND mp.player_id = p.id
          WHERE p.id = $2 AND COALESCE(mp.team_id, p.team_id) IN (m.team_a_id, m.team_b_id)
          LIMIT 1`,
        [matchId, playerId],
      ),
    async insertHighlight(row) {
      const keys = [
        'id', 'match_id', 'video_id', 'ball_ref', 'event', 'player_id', 'team_id', 'tournament_id',
        'happened_at', 'start_seconds', 'end_seconds', 'lead_seconds', 'clip_seconds', 'source', 'created_by', 'created_at',
      ];
      const created = await sideDb.one(
        `INSERT INTO highlights (${keys.join(', ')}) VALUES (${keys.map((_, i) => `$${i + 1}`).join(', ')})
         ON CONFLICT (match_id, ball_ref, event) WHERE ball_ref IS NOT NULL DO NOTHING RETURNING id`,
        keys.map((key) => row[key] ?? null),
      );
      if (created) return { id: created.id, created: true };
      const known = await sideDb.one('SELECT id FROM highlights WHERE match_id = $1 AND ball_ref = $2 AND event = $3', [
        row.match_id,
        row.ball_ref,
        row.event,
      ]);
      return { id: known.id, created: false };
    },
    async updateHighlight(id, fields) {
      const keys = [
        'event', 'player_id', 'team_id', 'video_id', 'start_seconds', 'end_seconds', 'lead_seconds', 'clip_seconds',
      ].filter((key) => fields[key] !== undefined);
      if (!keys.length) return;
      await sideDb.q(`UPDATE highlights SET ${keys.map((key, i) => `${key} = $${i + 2}`).join(', ')} WHERE id = $1`, [
        id,
        ...keys.map((key) => fields[key]),
      ]);
    },
    deleteHighlight: (id) => sideDb.q('DELETE FROM highlights WHERE id = $1', [id]),
    getHighlight: (id) => sideDb.one(`${HIGHLIGHT_SELECT} WHERE h.id = $1`, [id]),
    /** Newest first. [playable] leaves out what has no video or no time in it yet. */
    listHighlights: ({ player, team, tournament, match, events, ids, playable = false, after = null, limit }) => {
      const params = [];
      const where = [];
      const add = (sql, value) => {
        params.push(value);
        where.push(sql.replace('?', `$${params.length}`));
      };
      if (player) add('h.player_id = ?', player);
      if (team) add('h.team_id = ?', team);
      if (tournament) add('h.tournament_id = ?', tournament);
      if (match) add('h.match_id = ?', match);
      if (events) add('h.event = ANY(?)', events);
      if (ids) add('h.id = ANY(?)', ids);
      if (playable) where.push(HIGHLIGHT_PLAYABLE);
      if (after) {
        params.push(after[0], after[1]);
        where.push(`(h.created_at, h.id) < ($${params.length - 1}::bigint, $${params.length}::text)`);
      }
      params.push(limit);
      return sideDb.many(
        `${HIGHLIGHT_SELECT} ${where.length ? `WHERE ${where.join(' AND ')}` : ''}
          ORDER BY h.created_at DESC, h.id DESC LIMIT $${params.length}`,
        params,
      );
    },
    /** Names that have a highlight people can play, the most marked first. */
    listHighlightFilters: () =>
      sideDb.many(
        `WITH shown AS (
           SELECT h.* FROM highlights h JOIN match_videos v ON v.id = h.video_id WHERE ${HIGHLIGHT_PLAYABLE}
         )
         (SELECT 'tournaments' AS kind, t.id, t.name, COUNT(*)::int AS count
            FROM shown s JOIN tournaments t ON t.id = s.tournament_id
           GROUP BY t.id, t.name ORDER BY count DESC, t.name LIMIT 200)
         UNION ALL
         (SELECT 'teams', t.id, t.name, COUNT(*)::int AS count
            FROM shown s JOIN teams t ON t.id = s.team_id
           GROUP BY t.id, t.name ORDER BY count DESC, t.name LIMIT 200)
         UNION ALL
         (SELECT 'players', p.id, p.name, COUNT(*)::int AS count
            FROM shown s JOIN players p ON p.id = s.player_id
           GROUP BY p.id, p.name ORDER BY count DESC, p.name LIMIT 200)
         UNION ALL
         (SELECT 'matches', m.id, COALESCE(a.name, 'Team A') || ' vs ' || COALESCE(b.name, 'Team B'), COUNT(*)::int AS count
            FROM shown s JOIN matches m ON m.id = s.match_id
            LEFT JOIN teams a ON a.id = m.team_a_id LEFT JOIN teams b ON b.id = m.team_b_id
           GROUP BY m.id, a.name, b.name ORDER BY MAX(s.created_at) DESC LIMIT 200)`,
      ),
    insertStream: (row) =>
      one(
        `INSERT INTO live_streams
           (id, match_id, title, provider, playback_url, poster_url, status, ingest_key, created_by, created_at, updated_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$10) RETURNING *`,
        [row.id, row.match_id ?? null, row.title || '', row.provider || 'external', row.playback_url, row.poster_url || '', row.status || 'offline', row.ingest_key || '', row.created_by ?? null, row.created_at],
      ),
    updateStream: (id, fields) => {
      const map = {
        title: 'title',
        provider: 'provider',
        playbackUrl: 'playback_url',
        posterUrl: 'poster_url',
        status: 'status',
        ingestKey: 'ingest_key',
        matchId: 'match_id',
        updatedAt: 'updated_at',
        lastCheckedAt: 'last_checked_at',
      };
      const sets = [];
      const params = [];
      for (const [key, value] of Object.entries(fields || {})) {
        if (!map[key] || value === undefined) continue;
        params.push(value);
        sets.push(`${map[key]} = $${params.length}`);
      }
      if (!sets.length) return one('SELECT * FROM live_streams WHERE id = $1', [id]);
      params.push(id);
      return one(
        `UPDATE live_streams SET ${sets.join(', ')} WHERE id = $${params.length} RETURNING *`,
        params,
      );
    },
    async deleteStream(id) {
      const res = await q('DELETE FROM live_streams WHERE id = $1 RETURNING id', [id]);
      return res.rowCount > 0;
    },
  };
}
