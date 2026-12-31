/**
 * Database access for messages, the tournament gallery, page views, insights
 * and organiser reviews. [db] is the side pool, so a rush on these never takes
 * a connection that live scoring or registration needs.
 */
const OWNER = 'COALESCE(t.owner_user_id, t.created_by)';

/** A conversation as [$1] sees it, with the other person. */
const CONVERSATION = `
  SELECT c.*, u.id AS other_id, u.name AS other_name, u.username AS other_username, u.avatar_url AS other_avatar,
         CASE WHEN c.status = 'accepted' AND
                   (CASE WHEN c.requester_id = $1 THEN c.organiser_whatsapp_at ELSE c.requester_whatsapp_at END) IS NOT NULL
              THEN u.phone_e164 END AS other_phone,
         EXISTS (SELECT 1 FROM user_blocks b WHERE b.blocker_id = $1 AND b.blocked_id = u.id) AS blocked_by_me,
         EXISTS (SELECT 1 FROM user_blocks b WHERE b.blocker_id = u.id AND b.blocked_id = $1) AS blocked_me
    FROM conversations c
    JOIN users u ON u.id = CASE WHEN c.requester_id = $1 THEN c.organiser_id ELSE c.requester_id END
   WHERE $1 IN (c.requester_id, c.organiser_id)`;

export function createSocialStore(db) {
  const { one, many, q, transaction } = db;

  const insertMessage = (run, row) =>
    run(
      `INSERT INTO messages (id, conversation_id, seq, sender_id, kind, body, client_id, created_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
      [row.id, row.conversationId, row.seq, row.senderId, row.kind || 'text', row.body, row.clientId, row.at],
    );

  return {
    /* -------------------------------------------------------- messages */

    getConversation: (id, userId) => one(`${CONVERSATION} AND c.id = $2`, [userId, id]),

    /** box: 'requests' (waiting for this organiser) or 'chats' (the rest). */
    listConversations: ({ userId, box = 'chats', tournamentId = null, after = null, limit }) => {
      const params = [userId];
      const add = (value) => `$${params.push(value)}`;
      let where = '';
      if (box === 'requests') {
        where += ` AND c.organiser_id = $1 AND c.status = 'pending'
          AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE b.blocker_id = $1 AND b.blocked_id = c.requester_id)`;
      } else if (box === 'chats') {
        where += ` AND (c.status = 'accepted' OR c.requester_id = $1)`;
      }
      if (tournamentId) where += ` AND c.tournament_id = ${add(tournamentId)}`;
      if (after) where += ` AND (c.last_message_at, c.id) < (${add(after[0])}, ${add(after[1])})`;
      return many(`${CONVERSATION}${where} ORDER BY c.last_message_at DESC, c.id DESC LIMIT ${add(limit)}`, params);
    },

    /**
     * Saves a request to an organiser, or to somebody in the Community lists. Answers what stopped it instead when
     * one is waiting already, was turned down lately, or the day's limit is
     * reached. The lock makes two quick taps one request.
     */
    requestConversation: (r) =>
      transaction(async (run) => {
        await run('SELECT pg_advisory_xact_lock(hashtext($1))', [`message-request:${r.requesterId}`]);
        const known = (
          await run(
            `SELECT c.*, EXISTS (SELECT 1 FROM messages m WHERE m.conversation_id = c.id AND m.client_id = $4) AS sent
               FROM conversations c
              WHERE requester_id = $2 AND organiser_id = $3 AND (tournament_id = $1 OR about_key = $5) FOR UPDATE`,
            [r.tournamentId, r.requesterId, r.organiserId, r.clientId, r.aboutKey ?? null],
          )
        ).rows[0];
        if (known?.sent) return { id: known.id, duplicate: true };
        if (known && known.status !== 'rejected') return { id: known.id, stopped: known.status };
        if (known && Number(known.responded_at) + r.askAgainMs > r.at) {
          return { id: known.id, stopped: 'rejected', askAgainAt: Number(known.responded_at) + r.askAgainMs };
        }
        const sent = (
          await run('SELECT count(*)::int AS n FROM message_request_log WHERE user_id = $1 AND created_at > $2', [
            r.requesterId,
            r.at - 24 * 60 * 60 * 1000,
          ])
        ).rows[0].n;
        if (sent >= r.dayLimit) return { stopped: 'limit' };
        const id = known?.id || r.id;
        const seq = Number(known?.message_seq || 0) + 1;
        if (known) {
          await run(
            `UPDATE conversations SET status = 'pending', message_seq = $2, requester_read = $2, last_message = $3,
                    last_sender_id = requester_id, last_message_at = $4, requested_at = $4, responded_at = NULL,
                    tournament_name = $5
              WHERE id = $1`,
            [id, seq, r.body, r.at, r.tournamentName],
          );
        } else {
          await run(
            `INSERT INTO conversations (id, tournament_id, tournament_name, requester_id, organiser_id, message_seq,
                    requester_read, last_message, last_sender_id, last_message_at, requested_at, created_at, about_key)
             VALUES ($1,$2,$3,$4,$5,1,1,$6,$4,$7,$7,$7,$8)`,
            [id, r.tournamentId, r.tournamentName, r.requesterId, r.organiserId, r.body, r.at, r.aboutKey ?? null],
          );
        }
        await insertMessage(run, { ...r, id: r.messageId, conversationId: id, seq, senderId: r.requesterId });
        await run('INSERT INTO message_request_log (user_id, created_at) VALUES ($1,$2)', [r.requesterId, r.at]);
        return { id };
      }),

    /** Only the organiser of a waiting request changes anything. */
    answerConversation: (id, organiserId, status, at) =>
      one(
        `UPDATE conversations SET status = $3, responded_at = $4, organiser_read = message_seq
          WHERE id = $1 AND organiser_id = $2 AND status = 'pending' RETURNING *`,
        [id, organiserId, status, at],
      ),

    /**
     * Adds a message in one statement. Null when the chat is not open to this
     * person; the message already saved when the phone sends it again.
     */
    async addMessage({ id, conversationId, senderId, kind = 'text', body, clientId, preview = body, at }) {
      const again = () =>
        one(
          `SELECT m.*, CASE WHEN c.requester_id = m.sender_id THEN c.organiser_id ELSE c.requester_id END AS other_id,
                  TRUE AS duplicate
             FROM messages m JOIN conversations c ON c.id = m.conversation_id
            WHERE m.conversation_id = $1 AND m.client_id = $2 AND m.sender_id = $3`,
          [conversationId, clientId, senderId],
        );
      try {
        const row = await one(
          `WITH bumped AS (
             UPDATE conversations SET message_seq = message_seq + 1, last_message = $6, last_sender_id = $3,
                    last_message_at = $7,
                    requester_read = CASE WHEN requester_id = $3 THEN message_seq + 1 ELSE requester_read END,
                    organiser_read = CASE WHEN organiser_id = $3 THEN message_seq + 1 ELSE organiser_read END
              WHERE id = $2 AND status = 'accepted' AND $3 IN (requester_id, organiser_id)
                AND NOT EXISTS (SELECT 1 FROM messages WHERE conversation_id = $2 AND client_id = $5)
                AND NOT EXISTS (SELECT 1 FROM user_blocks
                                 WHERE (blocker_id = requester_id AND blocked_id = organiser_id)
                                    OR (blocker_id = organiser_id AND blocked_id = requester_id))
              RETURNING *
           ), saved AS (
             INSERT INTO messages (id, conversation_id, seq, sender_id, kind, body, client_id, created_at)
             SELECT $1, id, message_seq, $3, $8, $4, $5, $7 FROM bumped RETURNING *
           )
           SELECT saved.*, CASE WHEN bumped.requester_id = $3 THEN bumped.organiser_id ELSE bumped.requester_id END AS other_id
             FROM saved, bumped`,
          [id, conversationId, senderId, body, clientId, preview, at, kind],
        );
        return row || (await again());
      } catch (err) {
        // The same message arrived twice at the same moment.
        if (err?.code === '23505') return again();
        throw err;
      }
    },

    /** Messages after or before a number, oldest first. */
    async listMessages({ conversationId, after = null, before = null, limit }) {
      const newer = after != null;
      const rows = await many(
        `SELECT * FROM messages WHERE conversation_id = $1 AND seq ${newer ? '>' : '<'} $2
          ORDER BY seq ${newer ? 'ASC' : 'DESC'} LIMIT $3`,
        [conversationId, newer ? after : (before ?? 2_147_483_647), limit],
      );
      return newer ? rows : rows.reverse();
    },

    markConversationRead: (id, userId, seq) =>
      one(
        `WITH seen AS (
           UPDATE notifications SET is_read = 1
            WHERE user_id = $2 AND entity_id = $1 AND is_read = 0 AND type LIKE 'message.%'
         )
         UPDATE conversations SET
                requester_read = CASE WHEN requester_id = $2 THEN GREATEST(requester_read, LEAST($3, message_seq)) ELSE requester_read END,
                organiser_read = CASE WHEN organiser_id = $2 THEN GREATEST(organiser_read, LEAST($3, message_seq)) ELSE organiser_read END
          WHERE id = $1 AND $2 IN (requester_id, organiser_id) RETURNING id`,
        [id, userId, seq],
      ),

    setWhatsAppShared: (id, userId, at) =>
      one(
        `UPDATE conversations SET
                requester_whatsapp_at = CASE WHEN requester_id = $2 THEN $3::bigint ELSE requester_whatsapp_at END,
                organiser_whatsapp_at = CASE WHEN organiser_id = $2 THEN $3::bigint ELSE organiser_whatsapp_at END
          WHERE id = $1 AND $2 IN (requester_id, organiser_id) AND status = 'accepted' RETURNING id`,
        [id, userId, at],
      ),

    setUserBlock: (blockerId, blockedId, blocked, at) =>
      blocked
        ? q('INSERT INTO user_blocks (blocker_id, blocked_id, created_at) VALUES ($1,$2,$3) ON CONFLICT DO NOTHING', [blockerId, blockedId, at])
        : q('DELETE FROM user_blocks WHERE blocker_id = $1 AND blocked_id = $2', [blockerId, blockedId]),

    isBlockedBetween: async (a, b) =>
      Boolean(
        await one(
          `SELECT 1 AS ok FROM user_blocks
            WHERE (blocker_id = $1 AND blocked_id = $2) OR (blocker_id = $2 AND blocked_id = $1) LIMIT 1`,
          [a, b],
        ),
      ),

    /** What the badges on the bell and the Messages button show. */
    unreadCounts: (userId) =>
      one(
        `SELECT
           (SELECT count(*)::int FROM conversations
             WHERE status = 'accepted' AND ((requester_id = $1 AND requester_read < message_seq)
                                         OR (organiser_id = $1 AND organiser_read < message_seq))) AS messages,
           (SELECT count(*)::int FROM conversations c
             WHERE organiser_id = $1 AND status = 'pending'
               AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE b.blocker_id = $1 AND b.blocked_id = c.requester_id)) AS requests,
           (SELECT count(*)::int FROM notifications WHERE user_id = $1 AND is_read = 0) AS notifications`,
        [userId],
      ),

    /**
     * One unread notification per chat, however many messages arrive, and none
     * for people who switched message notifications off.
     */
    notifyMessage: (row) =>
      q(
        `INSERT INTO notifications (id, user_id, actor_id, type, entity_id, is_read, created_at, title, message)
         SELECT $1,$2,$3,$4,$5,0,$6,$7,$8
          WHERE NOT EXISTS (SELECT 1 FROM notifications
                             WHERE user_id = $2 AND is_read = 0 AND entity_id = $5 AND type = $4)
            AND COALESCE((SELECT in_app = 1 AND COALESCE((categories->>'messages')::boolean, TRUE)
                            FROM user_notification_preferences WHERE user_id = $2), TRUE)`,
        [row.id, row.userId, row.actorId, row.type, row.entityId, row.at, row.title, row.message],
      ),

    personName: async (userId) => (await one('SELECT name FROM users WHERE id = $1', [userId]))?.name || '',

    pruneMessageRequestLog: (before) => q('DELETE FROM message_request_log WHERE created_at < $1', [before]),

    saveReport: (row) =>
      one(
        `INSERT INTO content_reports (id, entity_type, entity_id, reporter_user_id, reason, status, context, created_at)
         SELECT $1,$2,$3,$4,$5,'open',$6::jsonb,$7
          WHERE NOT EXISTS (SELECT 1 FROM content_reports
                             WHERE entity_type = $2 AND entity_id = $3 AND reporter_user_id = $4 AND status = 'open')
         RETURNING *`,
        [row.id, row.entityType, row.entityId, row.reporterId, row.reason, JSON.stringify(row.context ?? null), row.at],
      ),

    /* --------------------------------------------------------- gallery */

    countMedia: (tournamentId, userId, since) =>
      one(
        `SELECT (SELECT count(*)::int FROM tournament_media WHERE tournament_id = $1 AND status <> 'deleting') AS total,
                (SELECT count(*)::int FROM tournament_media WHERE added_by = $2 AND created_at > $3) AS recent`,
        [tournamentId, userId, since],
      ),

    /** Saves new photos and answers them with any saved earlier under the same client ids. */
    async insertMedia(tournamentId, rows) {
      await q(
        `INSERT INTO tournament_media (id, tournament_id, path, thumb_path, mime, width, height, caption, added_by,
                client_id, created_at, updated_at)
         SELECT r.id, $1, r.path, r.thumb_path, r.mime, r.width, r.height, r.caption, r.added_by, r.client_id, r.at, r.at
           FROM jsonb_to_recordset($2::jsonb) AS r(id text, path text, thumb_path text, mime text, width int, height int,
                caption text, added_by text, client_id text, at bigint)
         ON CONFLICT (tournament_id, client_id) DO NOTHING`,
        [tournamentId, JSON.stringify(rows)],
      );
      return many('SELECT * FROM tournament_media WHERE tournament_id = $1 AND client_id = ANY($2)', [
        tournamentId,
        rows.map((r) => r.client_id),
      ]);
    },

    getMedia: (id) => one('SELECT * FROM tournament_media WHERE id = $1', [id]),

    setMediaReady: (id, bytes, at) =>
      one(
        `UPDATE tournament_media SET status = 'ready', bytes = $2, updated_at = $3
          WHERE id = $1 AND status = 'pending' RETURNING *`,
        [id, bytes, at],
      ),

    setMediaDeleting: (id, at) =>
      one(`UPDATE tournament_media SET status = 'deleting', updated_at = $2 WHERE id = $1 RETURNING *`, [id, at]),

    listMedia: ({ tournamentId, after = null, limit }) =>
      many(
        `SELECT m.*, u.name AS added_by_name FROM tournament_media m LEFT JOIN users u ON u.id = m.added_by
          WHERE m.tournament_id = $1 AND m.status = 'ready'
            ${after ? 'AND (m.created_at, m.id) < ($3, $4)' : ''}
          ORDER BY m.created_at DESC, m.id DESC LIMIT $2`,
        [tournamentId, limit, ...(after || [])],
      ),

    /** Photos to remove from storage: deleted ones, uploads that never finished, and those of deleted tournaments. */
    async mediaToRemove({ pendingBefore, limit, at }) {
      await q(
        `UPDATE tournament_media m SET status = 'deleting', updated_at = $1
          WHERE status = 'ready' AND NOT EXISTS (SELECT 1 FROM tournaments t WHERE t.id = m.tournament_id)`,
        [at],
      );
      return many(
        `SELECT * FROM tournament_media WHERE status = 'deleting' OR (status = 'pending' AND created_at < $1)
          ORDER BY updated_at LIMIT $2`,
        [pendingBefore, limit],
      );
    },

    removeMediaRows: (ids) => q('DELETE FROM tournament_media WHERE id = ANY($1)', [ids]),

    /* --------------------------------------------- views and insights */

    /** Counts each person once a day; pages that do not exist are left out. */
    addViews: (views) =>
      q(
        `WITH fresh AS (
           INSERT INTO page_views (kind, entity_id, day, viewer_key)
           SELECT v.kind, v.entity_id, v.day, v.viewer_key
             FROM unnest($1::text[], $2::text[], $3::int[], $4::text[]) AS v(kind, entity_id, day, viewer_key)
            WHERE (v.kind = 'tournament' AND EXISTS (SELECT 1 FROM tournaments t WHERE t.id = v.entity_id))
               OR (v.kind = 'match' AND EXISTS (SELECT 1 FROM matches m WHERE m.id = v.entity_id))
               OR (v.kind = 'player' AND EXISTS (SELECT 1 FROM players p WHERE p.id = v.entity_id))
           ON CONFLICT DO NOTHING RETURNING kind, entity_id, day
         )
         INSERT INTO page_view_days AS d (kind, entity_id, day, views)
         SELECT kind, entity_id, day, count(*)::int FROM fresh GROUP BY kind, entity_id, day ORDER BY 1, 2, 3
         ON CONFLICT (kind, entity_id, day) DO UPDATE SET views = d.views + EXCLUDED.views`,
        [views.map((v) => v.kind), views.map((v) => v.id), views.map((v) => v.day), views.map((v) => v.key)],
      ),

    pruneViews: (beforeDay) => q('DELETE FROM page_views WHERE day < $1', [beforeDay]),

    countViews: async (kind, id) =>
      Number((await one('SELECT COALESCE(sum(views), 0)::int AS n FROM page_view_days WHERE kind = $1 AND entity_id = $2', [kind, id])).n),

    async tournamentInsights(tournament, { fromDay, dayMs, offsetMs }) {
      const [views, followers, matches, registrations, totals] = await Promise.all([
        many(`SELECT day, views FROM page_view_days WHERE kind = 'tournament' AND entity_id = $1 AND day >= $2`, [tournament.id, fromDay]),
        many(
          `SELECT ((created_at + $3::bigint) / $4::bigint)::int AS day, count(*)::int AS followers FROM tournament_follows
            WHERE tournament_id = $1 AND created_at >= $2 GROUP BY 1`,
          [tournament.id, fromDay * dayMs - offsetMs, offsetMs, dayMs],
        ),
        many(
          `SELECT m.id, a.name AS team_a, b.name AS team_b, sum(v.views)::int AS views
             FROM matches m
             JOIN page_view_days v ON v.kind = 'match' AND v.entity_id = m.id
             LEFT JOIN teams a ON a.id = m.team_a_id LEFT JOIN teams b ON b.id = m.team_b_id
            WHERE m.tournament_id = $1 OR (m.tournament_id IS NULL AND lower(m.tournament) = lower($2))
            GROUP BY m.id, a.name, b.name ORDER BY views DESC, m.id LIMIT 5`,
          [tournament.id, tournament.name],
        ),
        many('SELECT status, count(*)::int AS n FROM tournament_registrations WHERE tournament_id = $1 GROUP BY status', [tournament.id]),
        one(
          `SELECT (SELECT COALESCE(sum(views), 0)::int FROM page_view_days WHERE kind = 'tournament' AND entity_id = $1) AS views,
                  (SELECT count(*)::int FROM tournament_follows WHERE tournament_id = $1) AS followers,
                  (SELECT count(*)::int FROM tournament_media WHERE tournament_id = $1 AND status = 'ready') AS photos,
                  (SELECT count(*)::int FROM conversations WHERE tournament_id = $1) AS enquiries`,
          [tournament.id],
        ),
      ]);
      return { views, followers, matches, registrations, totals };
    },

    /** Innings and balls of a match, for the score on the shared web page. */
    async matchScoreRows(matchId) {
      const [innings, events, squads] = await Promise.all([
        many('SELECT * FROM innings WHERE match_id = $1 ORDER BY number', [matchId]),
        many(
          'SELECT e.* FROM ball_events e JOIN innings i ON i.id = e.innings_id WHERE i.match_id = $1 ORDER BY e.innings_id, e.seq',
          [matchId],
        ),
        many('SELECT team_id, count(*)::int AS players FROM match_players WHERE match_id = $1 GROUP BY team_id', [matchId]),
      ]);
      return { innings, events, squads };
    },

    /* ------------------------------------------------------- organiser */

    organiserProfile: (userId) =>
      one(
        `SELECT u.id, u.name, u.username, u.city, u.bio, u.avatar_url,
                (SELECT count(*)::int FROM tournaments t WHERE ${OWNER} = u.id AND t.state <> 'draft') AS tournaments,
                (SELECT count(*)::int FROM organiser_reviews r WHERE r.organiser_user_id = u.id AND r.hidden_at IS NULL) AS reviews,
                (SELECT round(avg(rating), 1)::float8 FROM organiser_reviews r WHERE r.organiser_user_id = u.id AND r.hidden_at IS NULL) AS rating
           FROM users u WHERE u.id = $1 AND u.deleted_at IS NULL AND u.suspended_at IS NULL`,
        [userId],
      ),

    listOrganiserTournaments: (userId, { offset, limit }) =>
      many(
        `SELECT t.* FROM tournaments t WHERE ${OWNER} = $1 AND t.state <> 'draft'
          ORDER BY COALESCE(t.start_date, t.created_at) DESC, t.id OFFSET $2 LIMIT $3`,
        [userId, offset, limit],
      ),

    listOrganiserReviews: ({ organiserId, after = null, limit }) =>
      many(
        `SELECT r.*, u.name AS reviewer_name, u.avatar_url AS reviewer_avatar
           FROM organiser_reviews r JOIN users u ON u.id = r.reviewer_user_id
          WHERE r.organiser_user_id = $1 AND r.hidden_at IS NULL
            ${after ? 'AND (r.updated_at, r.id) < ($3, $4)' : ''}
          ORDER BY r.updated_at DESC, r.id DESC LIMIT $2`,
        [organiserId, limit, ...(after || [])],
      ),

    /** The review this person wrote, and whether they may write one: only teams that played for this organiser. */
    myOrganiserReview: (organiserId, userId) =>
      one(
        `SELECT (SELECT row_to_json(r) FROM organiser_reviews r WHERE r.organiser_user_id = $1 AND r.reviewer_user_id = $2) AS review,
                EXISTS (SELECT 1 FROM tournament_registrations g JOIN tournaments t ON t.id = g.tournament_id
                         WHERE g.status = 'approved' AND ${OWNER} = $1
                           AND (g.submitted_by = $2
                             OR EXISTS (SELECT 1 FROM teams x WHERE x.id = g.team_id AND x.owner_user_id = $2)
                             OR EXISTS (SELECT 1 FROM team_memberships m
                                         WHERE m.team_id = g.team_id AND m.user_id = $2 AND m.state = 'active'))) AS allowed`,
        [organiserId, userId],
      ),

    getOrganiserReview: (id) => one('SELECT * FROM organiser_reviews WHERE id = $1', [id]),

    saveOrganiserReview: (r) =>
      one(
        `INSERT INTO organiser_reviews (id, organiser_user_id, reviewer_user_id, rating, body, created_at, updated_at)
         VALUES ($1,$2,$3,$4,$5,$6,$6)
         ON CONFLICT (organiser_user_id, reviewer_user_id)
         DO UPDATE SET rating = EXCLUDED.rating, body = EXCLUDED.body, updated_at = EXCLUDED.updated_at
         RETURNING *`,
        [r.id, r.organiserId, r.reviewerId, r.rating, r.body, r.at],
      ),

    deleteOrganiserReview: (organiserId, reviewerId) =>
      q('DELETE FROM organiser_reviews WHERE organiser_user_id = $1 AND reviewer_user_id = $2', [organiserId, reviewerId]),

    hideOrganiserReview: (id, at) => q('UPDATE organiser_reviews SET hidden_at = $2 WHERE id = $1', [id, at]),
  };
}
