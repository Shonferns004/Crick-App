/** Queries behind the stories on Home. */
export function createStoryStore({ many, one, q }) {
  /**
   * The stories $1 may open at $2: their own and those of the people they
   * follow. A private account shows them only to people it follows too.
   */
  const open = (more = '') => `
    SELECT s.*, u.name, u.username, u.avatar_url, p.path, p.mime, m.seen_at, m.liked_at,
           CASE WHEN s.user_id = $1 THEN (SELECT count(*)::int FROM story_marks x WHERE x.story_id = s.id) END AS views,
           CASE WHEN s.user_id = $1 THEN (SELECT count(*)::int FROM story_marks x WHERE x.story_id = s.id AND x.liked_at IS NOT NULL) END AS likes
      FROM stories s
      JOIN users u ON u.id = s.user_id AND u.deleted_at IS NULL AND u.suspended_at IS NULL
      LEFT JOIN pictures p ON p.id = s.picture_id
      LEFT JOIN story_marks m ON m.story_id = s.id AND m.user_id = $1
     WHERE s.expires_at > $2 ${more}
       AND (s.user_id = $1 OR (
             EXISTS (SELECT 1 FROM follows f WHERE f.follower_id = $1 AND f.following_id = s.user_id)
             AND (COALESCE(u.is_private, 0) = 0
                  OR EXISTS (SELECT 1 FROM follows b WHERE b.follower_id = s.user_id AND b.following_id = $1))
             AND NOT EXISTS (SELECT 1 FROM user_blocks b
                              WHERE (b.blocker_id = $1 AND b.blocked_id = s.user_id) OR (b.blocker_id = s.user_id AND b.blocked_id = $1))
             AND NOT EXISTS (SELECT 1 FROM user_mutes x WHERE x.muter_id = $1 AND x.muted_id = s.user_id)))`;

  return {
    listStories: (viewerId, at) => many(`${open()} ORDER BY s.created_at DESC, s.id LIMIT 300`, [viewerId, at]),
    getStory: (id, viewerId, at) => one(open('AND s.id = $3'), [viewerId, at, id]),
    countPhotoStories: async (userId, at) =>
      (await one(`SELECT count(*)::int AS n FROM stories WHERE user_id = $1 AND kind = 'photo' AND expires_at > $2`, [userId, at])).n,

    /** Nothing when the picture is in another story already. */
    insertStory: (row) =>
      one(
        `INSERT INTO stories (id, user_id, kind, picture_id, caption, year, cards, created_at, expires_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7::jsonb,$8,$9) ON CONFLICT (picture_id) DO NOTHING RETURNING *`,
        [
          row.id, row.user_id, row.kind, row.picture_id ?? null, row.caption || '', row.year ?? null,
          row.cards ? JSON.stringify(row.cards) : null, row.created_at, row.expires_at,
        ],
      ),
    /** The innings of a year are shared once; sharing them again renews them. */
    removeInningsStories: (userId) => q(`DELETE FROM stories WHERE user_id = $1 AND kind = 'innings'`, [userId]),

    markStorySeen: (storyId, userId, at) =>
      q('INSERT INTO story_marks (story_id, user_id, seen_at) VALUES ($1,$2,$3) ON CONFLICT DO NOTHING', [storyId, userId, at]),
    setStoryLike: (storyId, userId, likedAt, at) =>
      q(
        `INSERT INTO story_marks (story_id, user_id, seen_at, liked_at) VALUES ($1,$2,$4,$3)
         ON CONFLICT (story_id, user_id) DO UPDATE SET liked_at = EXCLUDED.liked_at`,
        [storyId, userId, likedAt, at],
      ),

    /** Ends a story for everybody at once; its picture goes with the next clean-up. */
    endStory: (id, at) => one('UPDATE stories SET expires_at = LEAST(expires_at, $2) WHERE id = $1 RETURNING id', [id, at]),
    removeStoriesEndedBefore: (at) => q('DELETE FROM stories WHERE expires_at < $1', [at]),
    /** Pictures for stories that no open story shows. */
    listLeftStoryPictures: (before, limit) =>
      many(
        `SELECT p.* FROM pictures p
          WHERE p.kind = 'story' AND p.created_at < $1 AND NOT EXISTS (SELECT 1 FROM stories s WHERE s.picture_id = p.id)
          ORDER BY p.created_at LIMIT $2`,
        [before, limit],
      ),

    /** The chat two people already have, whoever asked first. */
    chatBetween: async (a, b) =>
      (
        await one(
          `SELECT id FROM conversations
            WHERE status = 'accepted' AND tournament_id IS NULL
              AND ((requester_id = $1 AND organiser_id = $2) OR (requester_id = $2 AND organiser_id = $1))
            ORDER BY last_message_at DESC LIMIT 1`,
          [a, b],
        )
      )?.id || null,

    /* --------------------------------------------- innings of the year */

    /** The finished matches these players were in between two moments. */
    listFinishedMatchesOf: (playerIds, from, to) =>
      many(
        `SELECT m.id, m.venue, m.overs, m.details FROM matches m
          WHERE m.status = 'completed' AND COALESCE(m.completed_at, m.created_at) BETWEEN $2 AND $3
            AND EXISTS (SELECT 1 FROM match_players mp WHERE mp.match_id = m.id AND mp.player_id = ANY($1::text[]))
          ORDER BY COALESCE(m.completed_at, m.created_at) DESC LIMIT 400`,
        [playerIds, from, to],
      ),
    /** Every innings of these matches with the runs of the side. */
    listInningsTotals: (matchIds) =>
      many(
        `SELECT i.id, i.match_id, i.number, i.batting_team_id, i.target,
                COALESCE((SELECT sum(e.extra_runs + CASE WHEN e.extra_type IN ('none', 'noBall') THEN e.runs_bat ELSE 0 END)
                            FROM ball_events e WHERE e.innings_id = i.id AND e.voided_at IS NULL), 0)::int AS runs
           FROM innings i WHERE i.match_id = ANY($1::text[])`,
        [matchIds],
      ),
    /** The balls these players batted, bowled, fielded or were out on. */
    listBallsOf: (playerIds, matchIds) =>
      many(
        `SELECT e.* FROM ball_events e JOIN innings i ON i.id = e.innings_id
          WHERE i.match_id = ANY($2::text[]) AND e.voided_at IS NULL
            AND (e.batter_id = ANY($1::text[]) OR e.bowler_id = ANY($1::text[])
                 OR e.fielder_id = ANY($1::text[]) OR e.dismissed_player_id = ANY($1::text[]))`,
        [playerIds, matchIds],
      ),
    /** Who played in these matches, and the account behind them. */
    listSquadsOfMatches: (matchIds) =>
      many(
        `SELECT mp.match_id, mp.team_id, mp.player_id, p.name, link.user_id
           FROM match_players mp
           JOIN players p ON p.id = mp.player_id
           LEFT JOIN LATERAL (SELECT user_id FROM team_memberships t
                               WHERE t.player_id = mp.player_id AND t.state = 'active' AND t.user_id IS NOT NULL LIMIT 1) link ON TRUE
          WHERE mp.match_id = ANY($1::text[])`,
        [matchIds],
      ),
  };
}
