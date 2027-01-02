/** Queries behind the team page, the player card and uploaded pictures. */
export function createTeamStore({ many, one, q }) {
  // An account is shown to members of the team, and to others unless it is
  // private or one of the two has blocked the other.
  const mayShow = (viewer, team) => `
    ${viewer}::text IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM user_blocks b
                     WHERE (b.blocker_id = u.id AND b.blocked_id = ${viewer}) OR (b.blocker_id = ${viewer} AND b.blocked_id = u.id))
    AND (COALESCE(u.is_private, 0) = 0 OR u.id = ${viewer}
         OR EXISTS (SELECT 1 FROM team_memberships v WHERE v.team_id = ${team} AND v.user_id = ${viewer} AND v.state = 'active'))`;

  return {
    /** The squad with the account and team role of everyone who has joined. */
    listTeamSquad: (teamId, viewerId = null) =>
      many(
        `SELECT p.id, p.name, p.role, m.user_id IS NOT NULL AS joined,
                COALESCE(m.user_id = t.owner_user_id OR m.role <> 'player', FALSE) AS admin,
                CASE WHEN ${mayShow('$2', 'p.team_id')} THEN u.id END AS user_id,
                CASE WHEN ${mayShow('$2', 'p.team_id')} THEN u.username END AS username,
                CASE WHEN ${mayShow('$2', 'p.team_id')} THEN u.avatar_url END AS avatar_url
           FROM players p
           JOIN teams t ON t.id = p.team_id
           LEFT JOIN team_memberships m
             ON m.player_id = p.id AND m.team_id = p.team_id AND m.state = 'active' AND m.user_id IS NOT NULL
           LEFT JOIN users u ON u.id = m.user_id AND u.deleted_at IS NULL AND u.suspended_at IS NULL
          WHERE p.team_id = $1
          ORDER BY p.created_at, p.id`,
        [teamId, viewerId],
      ),

    /** The account behind a squad player, when the viewer may see it. */
    findPlayerAccount: (playerId, viewerId = null) =>
      one(
        `SELECT u.id, u.name, u.username, u.city, u.avatar_url, u.cover_url, cp.playing_role, cp.batting_style, cp.bowling_style,
                ${mayShow('$2', 'p.team_id')} AS visible
           FROM players p
           JOIN LATERAL (
             SELECT user_id FROM team_memberships
              WHERE player_id = p.id AND state = 'active' AND user_id IS NOT NULL
             UNION ALL
             SELECT user_id FROM cricket_profiles WHERE player_id = p.id
             LIMIT 1
           ) link ON TRUE
           JOIN users u ON u.id = link.user_id AND u.deleted_at IS NULL AND u.suspended_at IS NULL
           LEFT JOIN cricket_profiles cp ON cp.user_id = u.id
          WHERE p.id = $1`,
        [playerId, viewerId],
      ),

    /** Every squad player that is this account: one per team. */
    listPlayerIdsOfUser: async (userId) =>
      (
        await many(
          `SELECT player_id FROM team_memberships WHERE user_id = $1 AND player_id IS NOT NULL AND state = 'active'
           UNION SELECT player_id FROM cricket_profiles WHERE user_id = $1 AND player_id IS NOT NULL`,
          [userId],
        )
      ).map((row) => row.player_id),

    /**
     * People whose name has all [words]: accounts the viewer may see, and squad
     * players without one. Somebody in three teams is one person once they have
     * an account. Names that begin with [start] come first.
     */
    async searchPlayers({ words, start, viewerId = null, offset, limit }) {
      const rows = await many(
        `WITH hits AS (
           SELECT p.id, p.name, p.role, p.team_id, link.user_id
             FROM players p
             LEFT JOIN LATERAL (
               SELECT user_id FROM team_memberships
                WHERE player_id = p.id AND state = 'active' AND user_id IS NOT NULL
               UNION ALL
               SELECT user_id FROM cricket_profiles WHERE player_id = p.id
               LIMIT 1
             ) link ON TRUE
            WHERE lower(p.name) LIKE ALL($2::text[])
         ), people AS (
           SELECT u.id, u.name, u.username, u.city, u.avatar_url, cp.playing_role
             FROM users u
             LEFT JOIN cricket_profiles cp ON cp.user_id = u.id
             LEFT JOIN user_discovery_settings ds ON ds.user_id = u.id
            WHERE (lower(u.name || ' ' || COALESCE(u.username, '')) LIKE ALL($2::text[])
                   OR u.id IN (SELECT user_id FROM hits WHERE user_id IS NOT NULL))
              AND u.deleted_at IS NULL AND u.suspended_at IS NULL
              AND (COALESCE(ds.discoverable, 1) = 1 OR u.id = $1)
              AND ${mayShow('$1', 'NULL::text')}
         )
         SELECT * FROM (
           SELECT x.id AS user_id, NULL::text AS player_id, x.name, x.username, x.city, x.avatar_url, x.playing_role AS role
             FROM people x
           UNION ALL
           SELECT NULL, h.id, h.name, '', COALESCE(t.city, ''), '', h.role
             FROM hits h LEFT JOIN teams t ON t.id = h.team_id
            WHERE h.user_id IS NULL OR h.user_id NOT IN (SELECT id FROM people)
         ) found
         ORDER BY (left(lower(name), length($3)) = $3) DESC, lower(name), user_id NULLS LAST, player_id
         OFFSET $4 LIMIT $5`,
        [viewerId, words.map((word) => `%${word}%`), start, offset, limit],
      );
      if (!rows.length) return [];
      const teams = await many(
        `SELECT m.user_id, p.id AS player_id, t.id, t.name, t.short_name, t.color, t.city, t.logo_url, t.captain_player_id, t.created_at
           FROM players p
           LEFT JOIN teams t ON t.id = p.team_id
           LEFT JOIN team_memberships m ON m.player_id = p.id AND m.state = 'active' AND m.user_id IS NOT NULL
          WHERE p.id = ANY($1::text[]) OR m.user_id = ANY($2::text[])
          ORDER BY p.created_at DESC, p.id`,
        [rows.map((row) => row.player_id).filter(Boolean), rows.map((row) => row.user_id).filter(Boolean)],
      );
      return rows.map((row) => {
        const own = teams.filter((t) => (row.user_id ? t.user_id === row.user_id : t.player_id === row.player_id));
        return { ...row, player_id: row.player_id ?? own[0]?.player_id ?? null, teams: own.filter((t) => t.id) };
      });
    },

    /** Tournaments these players have a match in, when there are photos of it to see. */
    listGalleriesOfPlayers: (playerIds) =>
      many(
        `SELECT t.id, t.name, MAX(m.created_at) AS played_at
           FROM match_players mp
           JOIN matches m ON m.id = mp.match_id
           LEFT JOIN fixtures f ON f.match_id = m.id
           JOIN tournaments t ON t.id = COALESCE(m.tournament_id, f.tournament_id)
          WHERE mp.player_id = ANY($1::text[]) AND COALESCE(t.state, 'published') <> 'draft'
            AND EXISTS (SELECT 1 FROM tournament_media tm WHERE tm.tournament_id = t.id AND tm.status = 'ready')
          GROUP BY t.id, t.name ORDER BY played_at DESC, t.id LIMIT 6`,
        [playerIds],
      ),

    listBadgesOfPlayers: (playerIds) =>
      many(
        `SELECT ba.earned_at, ba.match_id, b.id, b.name, b.description, b.icon, b.image_url, b.color
           FROM badge_awards ba JOIN badges b ON b.id = ba.badge_id
          WHERE ba.player_id = ANY($1::text[])
          ORDER BY ba.earned_at DESC LIMIT 100`,
        [playerIds],
      ),

    setTeamCaptain: (teamId, playerId) =>
      one('UPDATE teams SET captain_player_id = $2 WHERE id = $1 RETURNING *', [teamId, playerId]),

    /** Somebody new in the team also joins the tournament squads that follow it. */
    addToFollowingSquads: (teamId, playerId, timestamp) =>
      q(
        `INSERT INTO registration_roster (registration_id, player_id, batting_order)
         SELECT r.id, $2, COALESCE((SELECT max(x.batting_order) FROM registration_roster x WHERE x.registration_id = r.id), 0) + 1
           FROM tournament_registrations r
           JOIN tournaments t ON t.id = r.tournament_id
          WHERE r.team_id = $1 AND r.follows_team AND r.status IN ('submitted', 'approved', 'waitlisted')
            AND t.state <> 'completed' AND (t.squad_lock_at IS NULL OR t.squad_lock_at > $3)
         ON CONFLICT DO NOTHING`,
        [teamId, playerId, timestamp],
      ),

    /* ---------------------------------------------------------- pictures */

    insertPicture: (row) =>
      one(
        `INSERT INTO pictures (id, owner_user_id, kind, path, mime, created_at)
         VALUES ($1,$2,$3,$4,$5,$6) RETURNING *`,
        [row.id, row.owner_user_id, row.kind, row.path, row.mime, row.created_at],
      ),
    getPicture: (id) => one('SELECT * FROM pictures WHERE id = $1', [id]),
    setPictureReady: (id) => one(`UPDATE pictures SET status = 'ready' WHERE id = $1 RETURNING *`, [id]),
    countPicturesSince: async (userId, since) =>
      Number(
        (await one('SELECT count(*)::int AS n FROM pictures WHERE owner_user_id = $1 AND created_at > $2', [userId, since])).n,
      ),
    listUnfinishedPictures: (before, limit) =>
      many(`SELECT * FROM pictures WHERE status = 'pending' AND created_at < $1 ORDER BY created_at LIMIT $2`, [before, limit]),
    removePictures: (ids) => q('DELETE FROM pictures WHERE id = ANY($1)', [ids]),
  };
}
