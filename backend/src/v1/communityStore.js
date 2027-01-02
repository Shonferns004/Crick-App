/**
 * Database access for the Community lists: people for match jobs, organisers,
 * academies and box cricket. [db] is the side pool, as in socialStore.js.
 */
const OWNER = 'COALESCE(t.owner_user_id, t.created_by)';
const ACTIVE = 'u.deleted_at IS NULL AND u.suspended_at IS NULL';

/** What a search for a person looks through. */
const WHO = "lower(u.name || ' ' || COALESCE(u.username, ''))";

const PERSON = `
  SELECT p.*, u.name, u.username, u.avatar_url, (${ACTIVE}) AS active,
         COALESCE((SELECT jsonb_object_agg(s.role, s.matches) FROM community_role_stats s
                    WHERE s.user_id = p.user_id AND s.matches > 0), '{}'::jsonb) AS matches,
         (SELECT max(s.last_active) FROM community_role_stats s WHERE s.user_id = p.user_id) AS last_active
    FROM community_profiles p JOIN users u ON u.id = p.user_id`;

const PLACE = `
  SELECT c.*, u.name AS owner_name, u.avatar_url AS owner_avatar, (${ACTIVE}) AS active
    FROM community_places c JOIN users u ON u.id = c.owner_user_id`;

/** Finished matches somebody scored, stood in, commentated on or streamed. */
const WORK = `
  SELECT w.user_id, w.role, count(DISTINCT m.id)::int AS matches, max(m.updated_at) AS last_active
    FROM (SELECT scorer_user_id AS user_id, 'scorer' AS role, match_id FROM scorer_leases
          UNION ALL
          SELECT user_id, CASE role WHEN 'stream_operator' THEN 'streamer' ELSE role END, match_id
            FROM match_officials
           WHERE status = 'accepted' AND role IN ('scorer', 'umpire', 'commentator', 'stream_operator')
          UNION ALL
          SELECT created_by, 'streamer', match_id FROM live_streams) w
    JOIN matches m ON m.id = w.match_id AND m.status = 'completed'`;

/** The orders a list can have; [own] is the one it has by itself. */
const order = (sort, own, name) => ({ name: `lower(${name})`, name_desc: `lower(${name}) DESC` })[sort] || own;

const like = (words) => words.map((word) => `%${word}%`);

export function createCommunityStore(db) {
  const { one, many, q } = db;

  return {
    /* ---------------------------------------------------------- people */

    getCommunityPerson: (userId) => one(`${PERSON} WHERE p.user_id = $1`, [userId]),

    /** People listed for [role], by matches in that role. */
    listCommunityPeople: ({ role, cityKeys = [], words = [], day = null, sort = '', offset, limit }) =>
      many(
        `${PERSON}
          WHERE p.roles @> ARRAY[$1::text] AND p.visible AND p.status = 'listed' AND ${ACTIVE}
            AND (cardinality($2::text[]) = 0 OR p.city_key = ANY($2))
            AND ${WHO} LIKE ALL($3::text[])
            AND ($4::int IS NULL OR cardinality(p.days) = 0 OR $4 = ANY(p.days))
          ORDER BY ${order(
            sort,
            `COALESCE((SELECT s.matches FROM community_role_stats s WHERE s.user_id = p.user_id AND s.role = $1), 0) DESC,
             (p.verified_at IS NOT NULL) DESC`,
            'u.name',
          )}, p.user_id
          OFFSET $5 LIMIT $6`,
        [role, cityKeys, like(words), day, offset, limit],
      ),

    /** A new role has not been checked by an admin, so it takes the tick away. */
    saveCommunityPerson: (r) =>
      one(
        `INSERT INTO community_profiles AS p
           (user_id, roles, city, city_key, days, times, experience_years, about, visible, created_at, updated_at,
            rate_match, rate_day)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$10,$11,$12)
         ON CONFLICT (user_id) DO UPDATE SET
           verified_at = CASE WHEN EXCLUDED.roles <@ p.roles THEN p.verified_at END,
           roles = EXCLUDED.roles, city = EXCLUDED.city, city_key = EXCLUDED.city_key, days = EXCLUDED.days,
           times = EXCLUDED.times, experience_years = EXCLUDED.experience_years, about = EXCLUDED.about,
           visible = EXCLUDED.visible, updated_at = EXCLUDED.updated_at, rate_match = EXCLUDED.rate_match,
           rate_day = EXCLUDED.rate_day
         RETURNING user_id`,
        [r.userId, r.roles, r.city, r.cityKey, r.days, r.times, r.experienceYears, r.about, r.visible, r.at,
         r.rateMatch, r.rateDay],
      ),

    /** The jobs this person has done in finished matches. */
    communityWork: (userId) => many(`${WORK} WHERE w.user_id = $1 GROUP BY 1, 2 ORDER BY 3 DESC, 2`, [userId]),

    /** Counts the matches of one listed person again, or of all. */
    refreshCommunityStats: (userId = null) =>
      q(
        `INSERT INTO community_role_stats AS s (user_id, role, matches, last_active)
         ${WORK} JOIN community_profiles p ON p.user_id = w.user_id
          WHERE ($1::text IS NULL OR w.user_id = $1) GROUP BY 1, 2
         ON CONFLICT (user_id, role) DO UPDATE SET matches = EXCLUDED.matches, last_active = EXCLUDED.last_active
           WHERE (s.matches, s.last_active) IS DISTINCT FROM (EXCLUDED.matches, EXCLUDED.last_active)`,
        [userId],
      ),

    blockedWith: async (userId) =>
      (
        await many(
          `SELECT CASE WHEN blocker_id = $1 THEN blocked_id ELSE blocker_id END AS id
             FROM user_blocks WHERE blocker_id = $1 OR blocked_id = $1`,
          [userId],
        )
      ).map((row) => row.id),

    /** The chat this person has started from a listing. */
    conversationAbout: async (aboutKey, requesterId, otherId) =>
      (
        await one('SELECT id FROM conversations WHERE about_key = $1 AND requester_id = $2 AND organiser_id = $3', [
          aboutKey,
          requesterId,
          otherId,
        ])
      )?.id || null,

    /* ------------------------------------------------------ organisers */

    /** Everybody who has published a tournament, the most active first. */
    listCommunityOrganisers: ({ cityKeys = [], words = [], sort = '', offset, limit }) =>
      many(
        `SELECT u.id, u.name, u.username, u.avatar_url, u.city, o.tournaments, r.reviews, r.rating
           FROM (SELECT ${OWNER} AS id, count(*)::int AS tournaments,
                        bool_or(CASE WHEN lower(btrim(t.city)) = 'new delhi' THEN 'delhi' ELSE lower(btrim(t.city)) END = ANY($1::text[])) AS here
                   FROM tournaments t WHERE t.state <> 'draft' AND ${OWNER} IS NOT NULL GROUP BY 1) o
           JOIN users u ON u.id = o.id
           LEFT JOIN LATERAL (SELECT count(*)::int AS reviews, round(avg(rating), 1)::float8 AS rating
                                FROM organiser_reviews x WHERE x.organiser_user_id = u.id AND x.hidden_at IS NULL) r ON TRUE
          WHERE ${ACTIVE} AND (cardinality($1::text[]) = 0 OR o.here) AND ${WHO} LIKE ALL($2::text[])
          ORDER BY ${sort === 'rating' ? 'r.rating DESC NULLS LAST, r.reviews DESC' : order(sort, 'o.tournaments DESC', 'u.name')}, u.id OFFSET $3 LIMIT $4`,
        [cityKeys, like(words), offset, limit],
      ),

    /* ---------------------------------------------------------- places */

    listCommunityPlaces: ({ kind, cityKeys = [], words = [], sort = '', offset, limit }) =>
      many(
        `${PLACE}
          WHERE c.kind = $1 AND c.status = 'approved' AND ${ACTIVE}
            AND (cardinality($2::text[]) = 0 OR c.city_key = ANY($2)) AND lower(c.name || ' ' || c.address) LIKE ALL($3::text[])
          ORDER BY ${order(sort, 'lower(c.name)', 'c.name')}, c.id OFFSET $4 LIMIT $5`,
        [kind, cityKeys, like(words), offset, limit],
      ),

    getCommunityPlace: (id) => one(`${PLACE} WHERE c.id = $1`, [id]),

    listPlacesOf: (userId) => many(`${PLACE} WHERE c.owner_user_id = $1 ORDER BY c.created_at, c.id`, [userId]),

    insertCommunityPlace: (r) =>
      one(
        `INSERT INTO community_places (id, kind, name, city, city_key, address, phone, about, owner_user_id, created_at, updated_at, price, photo_url)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$10,$11,COALESCE($12, '')) RETURNING *`,
        [r.id, r.kind, r.name, r.city, r.cityKey, r.address, r.phone, r.about, r.ownerId, r.at, r.price, r.photoUrl ?? null],
      ),

    /** [again]: an admin has to look at it once more. */
    updateCommunityPlace: (id, r, again) =>
      one(
        `UPDATE community_places SET kind = $2, name = $3, city = $4, city_key = $5, address = $6, phone = $7, about = $8,
                status = CASE WHEN $9 THEN 'pending' ELSE status END, updated_at = $10, price = $11,
                photo_url = COALESCE($12, photo_url)
          WHERE id = $1 RETURNING *`,
        [id, r.kind, r.name, r.city, r.cityKey, r.address, r.phone, r.about, again, r.at, r.price, r.photoUrl ?? null],
      ),

    deleteCommunityPlace: (id) => q('DELETE FROM community_places WHERE id = $1', [id]),

    /* ----------------------------------------------------------- admin */

    adminCommunityPeople: ({ status = null, words = [], limit }) =>
      many(
        `${PERSON} WHERE ($1::text IS NULL OR p.status = $1) AND lower(u.name || ' ' || p.city) LIKE ALL($2::text[])
          ORDER BY p.updated_at DESC, p.user_id LIMIT $3`,
        [status, like(words), limit],
      ),

    setCommunityPerson: (userId, { status = null, verifiedAt }) =>
      one(
        `UPDATE community_profiles SET status = COALESCE($2, status), verified_at = CASE WHEN $3 THEN $4::bigint ELSE verified_at END
          WHERE user_id = $1 RETURNING user_id`,
        [userId, status, verifiedAt !== undefined, verifiedAt ?? null],
      ),

    /** [same]: how many other places have this name in this city. */
    adminCommunityPlaces: ({ status = null, words = [], limit }) =>
      many(
        `SELECT x.*, (SELECT count(*)::int FROM community_places o
                       WHERE o.id <> x.id AND o.city_key = x.city_key AND lower(btrim(o.name)) = lower(btrim(x.name))) AS same
           FROM (${PLACE} WHERE ($1::text IS NULL OR c.status = $1) AND lower(c.name || ' ' || c.city) LIKE ALL($2::text[])
                  ORDER BY c.updated_at DESC, c.id LIMIT $3) x`,
        [status, like(words), limit],
      ),

    setCommunityPlaceStatus: (id, status, at) =>
      one('UPDATE community_places SET status = $2, reviewed_at = $3 WHERE id = $1 RETURNING *', [id, status, at]),
  };
}
