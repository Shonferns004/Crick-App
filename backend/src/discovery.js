import { Router } from 'express';
import rateLimit from 'express-rate-limit';
import { many, newId, now, one, pool, q } from './db.js';
import { requireAdmin, requireAuth } from './auth.js';
import { weightsFromEnv } from './discovery/scoring_weights.js';
import { scoreCandidate } from './discovery/scorer.js';
import { createTeamStore } from './v1/teamStore.js';

export const discoveryApi = Router();

const CATEGORIES = new Set([
  'for-you',
  'people-you-may-know',
  'cricket-fans',
  'players',
  'creators',
  'communities',
  'groups',
  'trending',
  'match-interest',
]);

const EVENT_TYPES = new Set([
  'impression',
  'profile_opened',
  'follow_clicked',
  'follow_completed',
  'dismissed',
  'unfollow',
]);

const cache = new Map();
const CACHE_TTL = 60_000;
const WEIGHTS = weightsFromEnv();

/** Which squad players an account is. */
const players = createTeamStore({ many, one, q });

const h = (fn) => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);

const clampLimit = (value) => Math.max(1, Math.min(50, Number(value) || 20));

const encodeCursor = (value) =>
  Buffer.from(JSON.stringify(value), 'utf8').toString('base64url');

const decodeCursor = (value) => {
  if (!value) return null;
  try {
    return JSON.parse(Buffer.from(String(value), 'base64url').toString('utf8'));
  } catch {
    return null;
  }
};

const cacheGet = (key) => {
  const hit = cache.get(key);
  if (!hit) return null;
  if (Date.now() > hit.expires) {
    cache.delete(key);
    return null;
  }
  return hit.value;
};

const cacheSet = (key, value) => {
  cache.set(key, { value, expires: Date.now() + CACHE_TTL });
  if (cache.size > 400) {
    const first = cache.keys().next().value;
    if (first) cache.delete(first);
  }
};

const invalidateDiscovery = () => cache.clear();

const asBool = (value) => value === true || value === 1 || value === '1';

const lower = (value) => String(value || '').trim().toLowerCase();

const slugify = (value, fallback = 'player') => {
  const slug = String(value || '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '')
    .slice(0, 24);
  return slug || fallback;
};

export async function ensureUsername(user) {
  if (user.username) return user.username;
  const base = slugify(user.name || user.email || 'player');
  let candidate = base;
  let index = 0;
  while (
    await one(
      'SELECT id FROM users WHERE lower(username) = lower($1) AND id <> $2',
      [candidate, user.id],
    )
  ) {
    index += 1;
    candidate = `${base}${index}`.slice(0, 28);
  }
  await q('UPDATE users SET username = $1 WHERE id = $2', [candidate, user.id]);
  return candidate;
}

const publicUser = (row, extra = {}) => ({
  id: row.id,
  username: row.username || `user_${row.id}`,
  name: row.name,
  avatarUrl: row.avatar_url || '',
  coverUrl: row.cover_url || '',
  bio: row.bio || '',
  city: row.city || '',
  accountType: row.account_type || 'player',
  role: row.playing_role || '',
  playerId: row.player_id || null,
  teamId: row.team_id || null,
  teamName: row.team_name || '',
  followerCount: Number(row.follower_count || 0),
  followingCount: Number(row.following_count || 0),
  isFollowing: asBool(row.is_following),
  isFollowedBy: asBool(row.is_followed_by),
  mutualCount: Number(row.mutual_count || 0),
  ...extra,
});

async function loadViewer(viewerId) {
  const [user, profile, teamRows, interestRows, tournamentRows, groupRows, followingRows, followerRows, settings] =
    await Promise.all([
      one(
        'SELECT id, username, name, email, city, bio, avatar_url, cover_url, account_type FROM users WHERE id = $1 AND deleted_at IS NULL',
        [viewerId],
      ),
      one('SELECT * FROM cricket_profiles WHERE user_id = $1', [viewerId]),
      many(
        `SELECT uft.team_id, t.name
         FROM user_favourite_teams uft
         LEFT JOIN teams t ON t.id = uft.team_id
         WHERE uft.user_id = $1`,
        [viewerId],
      ),
      many('SELECT interest FROM user_cricket_interests WHERE user_id = $1', [viewerId]),
      many('SELECT tournament FROM user_tournament_interests WHERE user_id = $1', [viewerId]),
      many(
        `SELECT gm.group_id, g.name
         FROM group_members gm
         LEFT JOIN cricket_groups g ON g.id = gm.group_id
         WHERE gm.user_id = $1`,
        [viewerId],
      ),
      many('SELECT following_id FROM follows WHERE follower_id = $1', [viewerId]),
      many('SELECT follower_id FROM follows WHERE following_id = $1', [viewerId]),
      one('SELECT * FROM user_discovery_settings WHERE user_id = $1', [viewerId]),
    ]);

  if (!user) {
    const error = new Error('user not found');
    error.status = 404;
    throw error;
  }

  const blockRows = await many(
    `SELECT blocker_id, blocked_id
     FROM user_blocks
     WHERE blocker_id = $1 OR blocked_id = $1`,
    [viewerId],
  );
  const blocked = new Set();
  for (const row of blockRows) {
    blocked.add(row.blocker_id === viewerId ? row.blocked_id : row.blocker_id);
  }

  const cooldownDays = Math.max(1, Number(settings?.dismissed_cooldown_days ?? 30));
  const dismissedRows = await many(
    `SELECT dismissed_user_id
     FROM dismissed_suggestions
     WHERE user_id = $1 AND created_at >= $2`,
    [viewerId, now() - cooldownDays * 86_400_000],
  );
  const mutedRows = await many('SELECT muted_id FROM user_mutes WHERE muter_id = $1', [
    viewerId,
  ]);

  const teamIds = new Set(teamRows.map((row) => row.team_id));
  const teamNames = new Map(teamRows.map((row) => [row.team_id, row.name || '']));
  const groupIds = new Set(groupRows.map((row) => row.group_id));
  const groupNames = new Map(groupRows.map((row) => [row.group_id, row.name || '']));

  return {
    id: viewerId,
    username: user.username || `user_${user.id}`,
    name: user.name,
    city: user.city || '',
    bio: user.bio || '',
    avatarUrl: user.avatar_url || '',
    coverUrl: user.cover_url || '',
    accountType: user.account_type || 'player',
    role: profile?.playing_role || '',
    battingStyle: profile?.batting_style || '',
    bowlingStyle: profile?.bowling_style || '',
    playerId: profile?.player_id || null,
    teamId: profile?.team_id ?? null,
    teamIds,
    teamNames,
    interests: new Set(interestRows.map((row) => lower(row.interest))),
    tournaments: new Set(tournamentRows.map((row) => lower(row.tournament))),
    groupIds,
    groupNames,
    playerIds: new Set(
      (await many('SELECT player_user_id FROM user_favourite_players WHERE user_id = $1', [
        viewerId,
      ])).map((row) => row.player_user_id),
    ),
    following: new Set(followingRows.map((row) => row.following_id)),
    followingCount: followingRows.length,
    followerCount: followerRows.length,
    blocked,
    dismissed: new Set(dismissedRows.map((row) => row.dismissed_user_id)),
    muted: new Set(mutedRows.map((row) => row.muted_id)),
    locationDiscovery: asBool(settings?.location_discovery),
    discoverable: asBool(settings?.discoverable ?? 1),
  };
}

async function loadCandidateProfiles(ids, viewerId) {
  if (!ids.length) return [];
  const rows = await many(
    `SELECT u.id, u.username, u.name, u.avatar_url, u.cover_url, u.bio, u.city, u.account_type, u.is_private,
            cp.playing_role, cp.player_id, COALESCE(cp.team_id, p.team_id) AS team_id, t.name AS team_name,
            COALESCE(fc.n, 0)::int AS follower_count,
            COALESCE(gc.n, 0)::int AS following_count,
            EXISTS (
              SELECT 1 FROM follows f
              WHERE f.follower_id = $2 AND f.following_id = u.id
            ) AS is_following,
            EXISTS (
              SELECT 1 FROM follows f
              WHERE f.follower_id = u.id AND f.following_id = $2
            ) AS is_followed_by
     FROM users u
     LEFT JOIN cricket_profiles cp ON cp.user_id = u.id
     LEFT JOIN players p ON p.id = cp.player_id
     LEFT JOIN teams t ON t.id = COALESCE(cp.team_id, p.team_id)
     LEFT JOIN user_discovery_settings ds ON ds.user_id = u.id
     LEFT JOIN LATERAL (
       SELECT COUNT(*) AS n FROM follows WHERE following_id = u.id
     ) fc ON TRUE
     LEFT JOIN LATERAL (
       SELECT COUNT(*) AS n FROM follows WHERE follower_id = u.id
     ) gc ON TRUE
     WHERE u.id = ANY($1::text[])
       AND u.deleted_at IS NULL
       AND u.suspended_at IS NULL
       AND COALESCE(ds.discoverable, 1) = 1
       AND COALESCE(u.is_private, 0) = 0`,
    [ids, viewerId],
  );

  const [teamRows, interestRows, tournamentRows, groupRows, playerRows] = await Promise.all([
    many(
      'SELECT user_id, team_id FROM user_favourite_teams WHERE user_id = ANY($1::text[])',
      [ids],
    ),
    many(
      'SELECT user_id, interest FROM user_cricket_interests WHERE user_id = ANY($1::text[])',
      [ids],
    ),
    many(
      'SELECT user_id, tournament FROM user_tournament_interests WHERE user_id = ANY($1::text[])',
      [ids],
    ),
    many(
      `SELECT gm.user_id, gm.group_id, g.name
       FROM group_members gm
       LEFT JOIN cricket_groups g ON g.id = gm.group_id
       WHERE gm.user_id = ANY($1::text[])`,
      [ids],
    ),
    many(
      'SELECT user_id, player_user_id FROM user_favourite_players WHERE user_id = ANY($1::text[])',
      [ids],
    ),
  ]);

  const maps = new Map();
  const ensure = (id) => {
    if (!maps.has(id)) {
      maps.set(id, {
        teamIds: new Set(),
        teamNames: new Map(),
        interests: new Set(),
        tournaments: new Set(),
        groupIds: new Set(),
        groupNames: new Map(),
        playerIds: new Set(),
      });
    }
    return maps.get(id);
  };

  for (const row of teamRows) {
    const map = ensure(row.user_id);
    map.teamIds.add(row.team_id);
  }
  // Team names come from the viewer's team query when available; load the
  // candidate side too so reasons can name a shared team.
  const candidateTeamNames = await many(
    `SELECT id, name FROM teams WHERE id = ANY($1::text[])`,
    [[...new Set(teamRows.map((row) => row.team_id))]],
  );
  const teamNameById = new Map(candidateTeamNames.map((row) => [row.id, row.name]));
  for (const row of teamRows) {
    ensure(row.user_id).teamNames.set(row.team_id, teamNameById.get(row.team_id) || '');
  }
  for (const row of interestRows) ensure(row.user_id).interests.add(lower(row.interest));
  for (const row of tournamentRows) ensure(row.user_id).tournaments.add(lower(row.tournament));
  for (const row of groupRows) {
    const map = ensure(row.user_id);
    map.groupIds.add(row.group_id);
    map.groupNames.set(row.group_id, row.name || '');
  }
  for (const row of playerRows) ensure(row.user_id).playerIds.add(row.player_user_id);

  return rows.map((row) => {
    const map = ensure(row.id);
    return {
      ...publicUser(row),
      ...map,
      mutualCount: 0,
    };
  });
}

async function candidatePool(viewer) {
  const poolMap = new Map();
  const add = (id, extra = {}) => {
    if (!id || id === viewer.id) return;
    let item = poolMap.get(id);
    if (!item) {
      item = { id, mutualCount: 0, signalCount: 0 };
      poolMap.set(id, item);
    }
    item.signalCount += Number(extra.signal || 1);
    if (extra.mutual) item.mutualCount += Number(extra.mutual);
  };

  if (viewer.followingCount > 0) {
    const rows = await many(
      `SELECT f2.following_id AS id, COUNT(*)::int AS n
       FROM follows f1
       JOIN follows f2 ON f2.follower_id = f1.following_id
       WHERE f1.follower_id = $1 AND f2.following_id <> $1
       GROUP BY f2.following_id
       ORDER BY n DESC
       LIMIT 120`,
      [viewer.id],
    );
    for (const row of rows) add(row.id, { mutual: row.n });
  }

  if (viewer.teamIds.size) {
    const rows = await many(
      `SELECT uft2.user_id AS id, COUNT(*)::int AS n
       FROM user_favourite_teams uft1
       JOIN user_favourite_teams uft2 ON uft2.team_id = uft1.team_id
       WHERE uft1.user_id = $1 AND uft2.user_id <> $1
       GROUP BY uft2.user_id
       ORDER BY n DESC
       LIMIT 100`,
      [viewer.id],
    );
    for (const row of rows) add(row.id, { signal: row.n });
  }

  if (viewer.interests.size) {
    const rows = await many(
      `SELECT i2.user_id AS id, COUNT(*)::int AS n
       FROM user_cricket_interests i1
       JOIN user_cricket_interests i2 ON lower(i2.interest) = lower(i1.interest)
       WHERE i1.user_id = $1 AND i2.user_id <> $1
       GROUP BY i2.user_id
       ORDER BY n DESC
       LIMIT 100`,
      [viewer.id],
    );
    for (const row of rows) add(row.id, { signal: row.n });
  }

  if (viewer.playerIds.size) {
    const rows = await many(
      `SELECT p2.user_id AS id, COUNT(*)::int AS n
       FROM user_favourite_players p1
       JOIN user_favourite_players p2 ON p2.player_user_id = p1.player_user_id
       WHERE p1.user_id = $1 AND p2.user_id <> $1
       GROUP BY p2.user_id
       ORDER BY n DESC
       LIMIT 100`,
      [viewer.id],
    );
    for (const row of rows) add(row.id, { signal: row.n });
  }

  if (viewer.tournaments.size) {
    const rows = await many(
      `SELECT t2.user_id AS id, COUNT(*)::int AS n
       FROM user_tournament_interests t1
       JOIN user_tournament_interests t2 ON lower(t2.tournament) = lower(t1.tournament)
       WHERE t1.user_id = $1 AND t2.user_id <> $1
       GROUP BY t2.user_id
       ORDER BY n DESC
       LIMIT 100`,
      [viewer.id],
    );
    for (const row of rows) add(row.id, { signal: row.n });
  }

  if (viewer.groupIds.size) {
    const rows = await many(
      `SELECT g2.user_id AS id, COUNT(*)::int AS n
       FROM group_members g1
       JOIN group_members g2 ON g2.group_id = g1.group_id
       WHERE g1.user_id = $1 AND g2.user_id <> $1
       GROUP BY g2.user_id
       ORDER BY n DESC
       LIMIT 100`,
      [viewer.id],
    );
    for (const row of rows) add(row.id, { signal: row.n });
  }

  if (viewer.role) {
    const rows = await many(
      `SELECT user_id AS id
       FROM cricket_profiles
       WHERE lower(playing_role) = lower($1) AND playing_role <> '' AND user_id <> $2
       LIMIT 100`,
      [viewer.role, viewer.id],
    );
    for (const row of rows) add(row.id);
  }

  if (viewer.locationDiscovery && viewer.city) {
    const rows = await many(
      `SELECT id FROM users
       WHERE lower(city) = lower($1) AND city <> '' AND id <> $2
       LIMIT 100`,
      [viewer.city, viewer.id],
    );
    for (const row of rows) add(row.id);
  }

  const popular = await many(
    `SELECT u.id, COALESCE(f.n, 0)::int AS follower_count
     FROM users u
     LEFT JOIN (
       SELECT following_id, COUNT(*) AS n FROM follows GROUP BY following_id
     ) f ON f.following_id = u.id
     LEFT JOIN user_discovery_settings ds ON ds.user_id = u.id
     WHERE u.id <> $1
       AND u.deleted_at IS NULL
       AND u.suspended_at IS NULL
       AND COALESCE(ds.discoverable, 1) = 1
       AND COALESCE(u.is_private, 0) = 0
     ORDER BY follower_count DESC, u.created_at DESC
     LIMIT 60`,
    [viewer.id],
  );
  for (const row of popular) add(row.id);

  return [...poolMap.values()]
    .filter((item) => !viewer.following.has(item.id))
    .filter((item) => !viewer.blocked.has(item.id))
    .filter((item) => !viewer.dismissed.has(item.id))
    .filter((item) => !viewer.muted.has(item.id))
    .sort((a, b) => b.mutualCount - a.mutualCount || b.signalCount - a.signalCount)
    .slice(0, 400);
}

function categoryMatches(candidate, category, result) {
  const signals = result.signals;
  switch (category) {
    case 'people-you-may-know':
      return candidate.mutualCount > 0;
    case 'cricket-fans':
      return signals.teams > 0 || signals.interests > 0;
    case 'players':
      return candidate.accountType === 'player' || Boolean(candidate.role);
    case 'creators':
      return candidate.accountType === 'creator' || candidate.accountType === 'analyst';
    case 'communities':
    case 'groups':
      return signals.groups > 0;
    case 'match-interest':
      return signals.tournaments > 0;
    default:
      return true;
  }
}

async function suggestionsFor(viewer, { category, limit, cursor }) {
  const poolItems = await candidatePool(viewer);
  const profiles = await loadCandidateProfiles(
    poolItems.map((item) => item.id),
    viewer.id,
  );
  const mutualById = new Map(poolItems.map((item) => [item.id, item.mutualCount]));
  const scored = [];
  for (const candidate of profiles) {
    candidate.mutualCount = mutualById.get(candidate.id) || 0;
    const result = scoreCandidate({ viewer, candidate, weights: WEIGHTS });
    if (!categoryMatches(candidate, category, result)) continue;
    const popularity = Math.min(Number(candidate.followerCount || 0) / 500, 1);
    const rankScore =
      category === 'trending'
        ? result.score * 0.7 + popularity * 0.3
        : result.score;
    const reasons = [...result.reasons];
    if (
      !reasons.length &&
      (category === 'trending' ||
        category === 'for-you' ||
        candidate.accountType === 'creator')
    ) {
      if (candidate.followerCount > 0) reasons.push('Popular cricket account');
    }
    if (!reasons.length && candidate.role) reasons.push(`Plays as ${candidate.role}`);
    if (
      category === 'for-you' &&
      rankScore <= 0 &&
      reasons.length === 0
    ) {
      continue;
    }
    scored.push({
      ...publicUser(candidate, {
        username: candidate.username,
        name: candidate.name,
        avatarUrl: candidate.avatarUrl,
        bio: candidate.bio,
        city: candidate.city,
        accountType: candidate.accountType,
        role: candidate.role,
        playerId: candidate.playerId,
        teamId: candidate.teamId,
        teamName: candidate.teamName,
        followerCount: candidate.followerCount,
        followingCount: candidate.followingCount,
        isFollowing: candidate.isFollowing,
        isFollowedBy: candidate.isFollowedBy,
        mutualCount: candidate.mutualCount,
        similarity: result.similarity,
        similarityReliable: result.availableWeight >= 30 && reasons.length > 0,
        reasons,
        reason: reasons[0] || '',
        favouriteTeams: [...candidate.teamIds].map((id) => ({
          id,
          name: candidate.teamNames.get(id) || '',
        })),
        interests: [...candidate.interests],
        tournaments: [...candidate.tournaments],
        groups: [...candidate.groupIds].map((id) => ({
          id,
          name: candidate.groupNames.get(id) || '',
        })),
      }),
      _rank: Math.round(rankScore * 1_000_000) / 1_000_000,
    });
  }

  scored.sort(
    (a, b) =>
      b._rank - a._rank ||
      b.followerCount - a.followerCount ||
      a.id.localeCompare(b.id),
  );

  const stored = decodeCursor(cursor);
  let items = scored;
  if (stored && typeof stored.s === 'number' && stored.i) {
    items = scored.filter(
      (item) =>
        item._rank < stored.s ||
        (item._rank === stored.s && item.id > String(stored.i)),
    );
  }
  const page = items.slice(0, limit);
  const nextCursor =
    items.length > limit
      ? encodeCursor({ s: page[page.length - 1]._rank, i: page[page.length - 1].id })
      : null;

  for (const item of page) delete item._rank;

  if (page.length) {
    const values = [];
    const params = [];
    page.forEach((item, index) => {
      const base = index * 5;
      values.push(`($${base + 1},$${base + 2},$${base + 3},$${base + 4},$${base + 5})`);
      params.push(
        newId('imp_'),
        viewer.id,
        item.id,
        category,
        now(),
      );
    });
    await q(
      `INSERT INTO recommendation_impressions
        (id, user_id, target_user_id, category, created_at)
       VALUES ${values.join(',')}`,
      params,
    );
  }

  return { items: page, nextCursor, category };
}

/** Somebody found by name or by phone number, without a reason to suggest them. */
const userCard = (profile) =>
  publicUser(profile, {
    username: profile.username,
    name: profile.name,
    avatarUrl: profile.avatarUrl,
    bio: profile.bio,
    city: profile.city,
    accountType: profile.accountType,
    role: profile.role,
    playerId: profile.playerId,
    teamId: profile.teamId,
    teamName: profile.teamName,
    followerCount: profile.followerCount,
    followingCount: profile.followingCount,
    isFollowing: profile.isFollowing,
    isFollowedBy: profile.isFollowedBy,
    similarity: null,
    similarityReliable: false,
    reasons: [],
    reason: '',
    favouriteTeams: [...profile.teamIds].map((id) => ({
      id,
      name: profile.teamNames.get(id) || '',
    })),
    interests: [...profile.interests],
    tournaments: [...profile.tournaments],
    groups: [...profile.groupIds].map((id) => ({
      id,
      name: profile.groupNames.get(id) || '',
    })),
  });

/** People in [phones] who can be found. The numbers are not saved or logged. */
async function usersByPhone(viewer, phones) {
  if (!phones.length) return [];
  const rows = await many(
    `SELECT u.id FROM users u
      WHERE u.phone_e164 = ANY($1::text[]) AND u.id <> $2
        AND NOT EXISTS (SELECT 1 FROM user_blocks b
                         WHERE (b.blocker_id = $2 AND b.blocked_id = u.id)
                            OR (b.blocker_id = u.id AND b.blocked_id = $2))`,
    [phones, viewer.id],
  );
  const profiles = await loadCandidateProfiles(rows.map((row) => row.id), viewer.id);
  return profiles.map(userCard).sort((a, b) => a.name.localeCompare(b.name));
}

async function searchUsers(viewer, query, limit, cursor) {
  const pattern = `%${String(query || '').trim()}%`;
  if (!String(query || '').trim()) return { items: [], nextCursor: null, query: '' };
  const stored = decodeCursor(cursor);
  const rows = await many(
    `SELECT u.id, lower(u.name) AS sort_name
     FROM users u
     LEFT JOIN cricket_profiles cp ON cp.user_id = u.id
     LEFT JOIN user_discovery_settings ds ON ds.user_id = u.id
     WHERE u.id <> $1
       AND u.deleted_at IS NULL
       AND u.suspended_at IS NULL
       AND COALESCE(ds.discoverable, 1) = 1
       AND COALESCE(u.is_private, 0) = 0
       AND NOT EXISTS (
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id = $1 AND b.blocked_id = u.id)
            OR (b.blocker_id = u.id AND b.blocked_id = $1)
       )
       AND NOT EXISTS (
         SELECT 1 FROM user_mutes m
         WHERE m.muter_id = $1 AND m.muted_id = u.id
       )
       AND (
         u.name ILIKE $2 OR u.username ILIKE $2 OR u.city ILIKE $2
         OR cp.playing_role ILIKE $2
         OR EXISTS (
           SELECT 1 FROM user_favourite_teams uft
           JOIN teams t ON t.id = uft.team_id
           WHERE uft.user_id = u.id AND t.name ILIKE $2
         )
         OR EXISTS (
           SELECT 1 FROM user_cricket_interests i
           WHERE i.user_id = u.id AND i.interest ILIKE $2
         )
       )
       AND (
         $3::text IS NULL
         OR (lower(u.name), u.id) > ($3::text, $4::text)
       )
     ORDER BY lower(u.name), u.id
     LIMIT $5`,
    [
      viewer.id,
      pattern,
      stored?.n ?? null,
      stored?.i ?? null,
      limit + 1,
    ],
  );

  const hasMore = rows.length > limit;
  const pageRows = hasMore ? rows.slice(0, limit) : rows;
  const profiles = await loadCandidateProfiles(
    pageRows.map((row) => row.id),
    viewer.id,
  );
  const byId = new Map(profiles.map((profile) => [profile.id, profile]));
  const items = pageRows.map((row) => byId.get(row.id)).filter(Boolean).map(userCard);
  const nextCursor = hasMore
    ? encodeCursor({
        n: pageRows[pageRows.length - 1].sort_name,
        i: pageRows[pageRows.length - 1].id,
      })
    : null;
  return { items, nextCursor, query: String(query).trim() };
}

async function followStatus(viewerId, targetId) {
  const target = await one(
    'SELECT id FROM users WHERE id = $1 AND deleted_at IS NULL',
    [targetId],
  );
  if (!target) {
    const error = new Error('user not found');
    error.status = 404;
    throw error;
  }
  const [isFollowing, isFollowedBy, followers, following, mutual] = await Promise.all([
    one('SELECT 1 AS ok FROM follows WHERE follower_id = $1 AND following_id = $2', [
      viewerId,
      targetId,
    ]),
    one('SELECT 1 AS ok FROM follows WHERE follower_id = $1 AND following_id = $2', [
      targetId,
      viewerId,
    ]),
    one('SELECT COUNT(*)::int AS n FROM follows WHERE following_id = $1', [targetId]),
    one('SELECT COUNT(*)::int AS n FROM follows WHERE follower_id = $1', [targetId]),
    one(
      `SELECT COUNT(*)::int AS n
       FROM follows mine
       JOIN follows theirs ON theirs.follower_id = mine.following_id
       WHERE mine.follower_id = $1 AND theirs.following_id = $2`,
      [viewerId, targetId],
    ),
  ]);
  return {
    userId: targetId,
    isFollowing: Boolean(isFollowing),
    isFollowedBy: Boolean(isFollowedBy),
    followerCount: Number(followers?.n || 0),
    followingCount: Number(following?.n || 0),
    mutualCount: Number(mutual?.n || 0),
  };
}

const listSelect = `
  u.id, u.username, u.name, u.avatar_url, u.bio, u.city, u.account_type,
  cp.playing_role, cp.player_id, COALESCE(cp.team_id, p.team_id) AS team_id, t.name AS team_name,
  COALESCE(fc.n, 0)::int AS follower_count,
  COALESCE(gc.n, 0)::int AS following_count,
  EXISTS (SELECT 1 FROM follows ff WHERE ff.follower_id = $2 AND ff.following_id = u.id) AS is_following,
  EXISTS (SELECT 1 FROM follows ff WHERE ff.follower_id = u.id AND ff.following_id = $2) AS is_followed_by
`;

async function followList(userId, direction, viewerId, limit, cursor) {
  const stored = decodeCursor(cursor);
  const isFollowers = direction === 'followers';
  const rows = await many(
    `SELECT ${listSelect}, f.created_at AS follow_created_at
     FROM follows f
     JOIN users u ON u.id = ${isFollowers ? 'f.follower_id' : 'f.following_id'}
     LEFT JOIN cricket_profiles cp ON cp.user_id = u.id
     LEFT JOIN players p ON p.id = cp.player_id
     LEFT JOIN teams t ON t.id = COALESCE(cp.team_id, p.team_id)
     LEFT JOIN LATERAL (SELECT COUNT(*) AS n FROM follows WHERE following_id = u.id) fc ON TRUE
     LEFT JOIN LATERAL (SELECT COUNT(*) AS n FROM follows WHERE follower_id = u.id) gc ON TRUE
     WHERE ${isFollowers ? 'f.following_id' : 'f.follower_id'} = $1
       AND u.deleted_at IS NULL
       AND u.suspended_at IS NULL
       AND ($3::bigint IS NULL OR (f.created_at, ${isFollowers ? 'f.follower_id' : 'f.following_id'}) < ($3::bigint, $4::text))
     ORDER BY f.created_at DESC, ${isFollowers ? 'f.follower_id' : 'f.following_id'} DESC
     LIMIT $5`,
    [userId, viewerId, stored?.t ?? null, stored?.i ?? null, limit + 1],
  );
  const hasMore = rows.length > limit;
  const pageRows = hasMore ? rows.slice(0, limit) : rows;
  const items = pageRows.map((row) => publicUser(row));
  const nextCursor = hasMore
    ? encodeCursor({
        t: Number(pageRows[pageRows.length - 1].follow_created_at),
        i: pageRows[pageRows.length - 1].id,
      })
    : null;
  return { items, nextCursor, direction };
}

async function mutualFollowers(userId, viewerId, limit) {
  const rows = await many(
    `SELECT ${listSelect.replaceAll('$2', '$3')}
     FROM follows mine
     JOIN follows theirs ON theirs.follower_id = mine.following_id
     JOIN users u ON u.id = mine.following_id
     LEFT JOIN cricket_profiles cp ON cp.user_id = u.id
     LEFT JOIN players p ON p.id = cp.player_id
     LEFT JOIN teams t ON t.id = COALESCE(cp.team_id, p.team_id)
     LEFT JOIN LATERAL (SELECT COUNT(*) AS n FROM follows WHERE following_id = u.id) fc ON TRUE
     LEFT JOIN LATERAL (SELECT COUNT(*) AS n FROM follows WHERE follower_id = u.id) gc ON TRUE
     WHERE mine.follower_id = $1
       AND theirs.following_id = $2
       AND u.deleted_at IS NULL
       AND u.suspended_at IS NULL
     ORDER BY u.name
     LIMIT $4`,
    [viewerId, userId, viewerId, Math.max(1, Math.min(50, limit))],
  );
  return { items: rows.map((row) => publicUser(row)) };
}

async function recordEvent(viewerId, targetUserId, event, category) {
  if (!EVENT_TYPES.has(event)) return false;
  await q(
    `INSERT INTO recommendation_events (id, user_id, target_user_id, event, category, created_at)
     VALUES ($1,$2,$3,$4,$5,$6)`,
    [newId('rev_'), viewerId, targetUserId || null, event, category || '', now()],
  );
  return true;
}

const socialLimiter = rateLimit({
  windowMs: 60_000,
  limit: 180,
  standardHeaders: 'draft-7',
  legacyHeaders: false,
});

// This router shares the /api parent with health/auth/state. Only guard the
// social paths, otherwise every request would require a JWT.
discoveryApi.use((req, res, next) => {
  const path = req.path || '';
  const isSocial =
    path === '/notifications' ||
    path.startsWith('/notifications/') ||
    path === '/discovery' ||
    path.startsWith('/discovery/') ||
    path === '/groups' ||
    path.startsWith('/groups/') ||
    path.startsWith('/users/') ||
    path === '/me/cricket-profile';
  if (!isSocial) return next();
  return requireAuth(req, res, (error) => {
    if (error) return next(error);
    return socialLimiter(req, res, next);
  });
});

discoveryApi.get(
  '/discovery/suggestions',
  h(async (req, res) => {
    const viewer = await loadViewer(req.user.sub);
    const category = CATEGORIES.has(String(req.query.category))
      ? String(req.query.category)
      : 'for-you';
    const limit = clampLimit(req.query.limit);
    const cursor = req.query.cursor ? String(req.query.cursor) : '';
    const key = JSON.stringify({ viewer: viewer.id, category, limit, cursor });
    const cached = cacheGet(key);
    if (cached) return res.json(cached);
    const result = await suggestionsFor(viewer, { category, limit, cursor });
    cacheSet(key, result);
    res.json(result);
  }),
);

discoveryApi.get(
  '/discovery/search',
  h(async (req, res) => {
    const viewer = await loadViewer(req.user.sub);
    const limit = clampLimit(req.query.limit);
    const qtext = String(req.query.q || '').trim();
    const cursor = req.query.cursor ? String(req.query.cursor) : '';
    if (!qtext) return res.json({ items: [], nextCursor: null, query: '' });
    const key = JSON.stringify({ viewer: viewer.id, search: qtext.toLowerCase(), limit, cursor });
    const cached = cacheGet(key);
    if (cached) return res.json(cached);
    const result = await searchUsers(viewer, qtext, limit, cursor);
    cacheSet(key, result);
    res.json(result);
  }),
);

// A person looks up their own contacts now and then; anything faster is
// somebody trying numbers.
const contactLimiter = rateLimit({
  windowMs: 24 * 60 * 60_000,
  limit: 10,
  keyGenerator: (req) => req.user.sub,
  standardHeaders: 'draft-7',
  legacyHeaders: false,
  message: { error: 'You have checked your contacts many times today. Please try again tomorrow.', code: 'RATE_LIMITED' },
});

discoveryApi.post(
  '/discovery/contacts',
  contactLimiter,
  h(async (req, res) => {
    const sent = Array.isArray(req.body?.phones) ? req.body.phones : [];
    const phones = [...new Set(sent.filter((p) => typeof p === 'string' && /^\+\d{8,15}$/.test(p)))].slice(0, 3000);
    res.set('Cache-Control', 'no-store');
    res.json({ items: await usersByPhone({ id: req.user.sub }, phones), checked: phones.length });
  }),
);

for (const [path, category] of [
  ['/discovery/people-you-may-know', 'people-you-may-know'],
  ['/discovery/cricket-fans', 'cricket-fans'],
  ['/discovery/players', 'players'],
  ['/discovery/creators', 'creators'],
  ['/discovery/groups', 'groups'],
  ['/discovery/trending', 'trending'],
]) {
  discoveryApi.get(
    path,
    h(async (req, res) => {
      const viewer = await loadViewer(req.user.sub);
      const limit = clampLimit(req.query.limit);
      const cursor = req.query.cursor ? String(req.query.cursor) : '';
      const key = JSON.stringify({ viewer: viewer.id, category, limit, cursor });
      const cached = cacheGet(key);
      if (cached) return res.json(cached);
      const result = await suggestionsFor(viewer, { category, limit, cursor });
      cacheSet(key, result);
      res.json(result);
    }),
  );
}

discoveryApi.get(
  '/users/:userId',
  h(async (req, res) => {
    const viewer = await loadViewer(req.user.sub);
    const [profile] = await loadCandidateProfiles([req.params.userId], viewer.id);
    if (!profile) return res.status(404).json({ error: 'user not found' });
    const status = await followStatus(viewer.id, req.params.userId);
    const [blocked, muted] = await Promise.all([
      one(
        `SELECT 1 AS ok FROM user_blocks
         WHERE (blocker_id = $1 AND blocked_id = $2)
            OR (blocker_id = $2 AND blocked_id = $1)`,
        [viewer.id, req.params.userId],
      ),
      one(
        'SELECT 1 AS ok FROM user_mutes WHERE muter_id = $1 AND muted_id = $2',
        [viewer.id, req.params.userId],
      ),
    ]);
    const favouriteTeams = [...profile.teamIds].map((id) => ({
      id,
      name: profile.teamNames.get(id) || '',
    }));
    const groups = [...profile.groupIds].map((id) => ({
      id,
      name: profile.groupNames.get(id) || '',
    }));
    res.json({
      ...publicUser(profile, {
        username: profile.username,
        name: profile.name,
        avatarUrl: profile.avatarUrl,
        coverUrl: profile.coverUrl,
        bio: profile.bio,
        city: profile.city,
        accountType: profile.accountType,
        role: profile.role,
        playerId: profile.playerId,
        teamId: profile.teamId,
        teamName: profile.teamName,
        followerCount: status.followerCount,
        followingCount: status.followingCount,
        isFollowing: status.isFollowing,
        isFollowedBy: status.isFollowedBy,
        mutualCount: status.mutualCount,
        isBlocked: Boolean(blocked),
        isMuted: Boolean(muted),
        favouriteTeams,
        interests: [...profile.interests],
        tournaments: [...profile.tournaments],
        groups,
      }),
      followStatus: status,
    });
  }),
);

discoveryApi.get(
  '/users/:userId/follow-status',
  h(async (req, res) => {
    res.json(await followStatus(req.user.sub, req.params.userId));
  }),
);

discoveryApi.get(
  '/users/:userId/followers',
  h(async (req, res) => {
    const limit = clampLimit(req.query.limit);
    res.json(
      await followList(
        req.params.userId,
        'followers',
        req.user.sub,
        limit,
        req.query.cursor ? String(req.query.cursor) : '',
      ),
    );
  }),
);

discoveryApi.get(
  '/users/:userId/following',
  h(async (req, res) => {
    const limit = clampLimit(req.query.limit);
    res.json(
      await followList(
        req.params.userId,
        'following',
        req.user.sub,
        limit,
        req.query.cursor ? String(req.query.cursor) : '',
      ),
    );
  }),
);

discoveryApi.get(
  '/users/:userId/mutual-followers',
  h(async (req, res) => {
    res.json(
      await mutualFollowers(
        req.params.userId,
        req.user.sub,
        Number(req.query.limit || 20),
      ),
    );
  }),
);

async function blockOrMute(table, viewerId, targetId, insert = true) {
  if (viewerId === targetId) {
    const error = new Error('cannot target yourself');
    error.status = 400;
    throw error;
  }
  const target = await one('SELECT id FROM users WHERE id = $1 AND deleted_at IS NULL', [
    targetId,
  ]);
  if (!target) {
    const error = new Error('user not found');
    error.status = 404;
    throw error;
  }
  const column = table === 'user_blocks' ? ['blocker_id', 'blocked_id'] : ['muter_id', 'muted_id'];
  if (insert) {
    await q(
      `INSERT INTO ${table} (${column[0]}, ${column[1]}, created_at)
       VALUES ($1,$2,$3)
       ON CONFLICT DO NOTHING`,
      [viewerId, targetId, now()],
    );
    if (table === 'user_blocks') {
      await q(
        `DELETE FROM follows
         WHERE (follower_id = $1 AND following_id = $2)
            OR (follower_id = $2 AND following_id = $1)`,
        [viewerId, targetId],
      );
    }
  } else {
    await q(
      `DELETE FROM ${table} WHERE ${column[0]} = $1 AND ${column[1]} = $2`,
      [viewerId, targetId],
    );
  }
  invalidateDiscovery();
}

discoveryApi.post(
  '/users/:userId/block',
  h(async (req, res) => {
    await blockOrMute('user_blocks', req.user.sub, req.params.userId, true);
    res.json({ ok: true, blocked: true });
  }),
);

discoveryApi.delete(
  '/users/:userId/block',
  h(async (req, res) => {
    await blockOrMute('user_blocks', req.user.sub, req.params.userId, false);
    res.json({ ok: true, blocked: false });
  }),
);

discoveryApi.post(
  '/users/:userId/mute',
  h(async (req, res) => {
    await blockOrMute('user_mutes', req.user.sub, req.params.userId, true);
    res.json({ ok: true, muted: true });
  }),
);

discoveryApi.delete(
  '/users/:userId/mute',
  h(async (req, res) => {
    await blockOrMute('user_mutes', req.user.sub, req.params.userId, false);
    res.json({ ok: true, muted: false });
  }),
);

discoveryApi.post(
  '/users/:userId/follow',
  h(async (req, res) => {
    const targetId = req.params.userId;
    if (targetId === req.user.sub) {
      return res.status(400).json({ error: 'you cannot follow yourself' });
    }
    const target = await one(
      'SELECT id FROM users WHERE id = $1 AND deleted_at IS NULL AND suspended_at IS NULL',
      [targetId],
    );
    if (!target) return res.status(404).json({ error: 'user not found' });
    const blocked = await one(
      `SELECT 1 AS ok FROM user_blocks
       WHERE (blocker_id = $1 AND blocked_id = $2)
          OR (blocker_id = $2 AND blocked_id = $1)`,
      [req.user.sub, targetId],
    );
    if (blocked) return res.status(403).json({ error: 'follow is blocked' });

    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const inserted = await client.query(
        `INSERT INTO follows (id, follower_id, following_id, created_at)
         VALUES ($1,$2,$3,$4)
         ON CONFLICT (follower_id, following_id) DO NOTHING
         RETURNING id`,
        [newId('fol_'), req.user.sub, targetId, now()],
      );
      if (inserted.rowCount) {
        await client.query(
          `INSERT INTO notifications
            (id, user_id, actor_id, type, entity_id, is_read, created_at)
           SELECT $1,$2,$3,'follow',$4,0,$5::bigint
            WHERE COALESCE((SELECT in_app = 1 AND COALESCE((categories->>'follows')::boolean, TRUE)
                              FROM user_notification_preferences WHERE user_id = $2), TRUE)`,
          [newId('ntf_'), targetId, req.user.sub, inserted.rows[0].id, now()],
        );
        await client.query(
          `INSERT INTO recommendation_events
            (id, user_id, target_user_id, event, category, created_at)
           VALUES ($1,$2,$3,'follow_completed','follow',$4)`,
          [newId('rev_'), req.user.sub, targetId, now()],
        );
      }
      await client.query('COMMIT');
    } catch (error) {
      await client.query('ROLLBACK');
      throw error;
    } finally {
      client.release();
    }
    invalidateDiscovery();
    res.json(await followStatus(req.user.sub, targetId));
  }),
);

discoveryApi.delete(
  '/users/:userId/follow',
  h(async (req, res) => {
    const removed = await one(
      `DELETE FROM follows
       WHERE follower_id = $1 AND following_id = $2
       RETURNING id`,
      [req.user.sub, req.params.userId],
    );
    if (removed) {
      await q(
        `INSERT INTO recommendation_events
          (id, user_id, target_user_id, event, category, created_at)
         VALUES ($1,$2,$3,'unfollow','follow',$4)`,
        [newId('rev_'), req.user.sub, req.params.userId, now()],
      );
    }
    invalidateDiscovery();
    res.json(await followStatus(req.user.sub, req.params.userId));
  }),
);

discoveryApi.get(
  '/discovery/following',
  h(async (req, res) => {
    const limit = clampLimit(req.query.limit);
    res.json(
      await followList(
        req.user.sub,
        'following',
        req.user.sub,
        limit,
        req.query.cursor ? String(req.query.cursor) : '',
      ),
    );
  }),
);

const publicGroup = (row) => ({
  id: row.id,
  name: row.name,
  slug: row.slug,
  description: row.description || '',
  city: row.city || '',
  memberCount: Number(row.member_count || 0),
  isMember: asBool(row.is_member),
  createdAt: Number(row.created_at || 0),
});

async function groupDetail(groupId, viewerId) {
  const row = await one(
    `SELECT g.*,
            (SELECT COUNT(*)::int FROM group_members m WHERE m.group_id = g.id) AS member_count,
            EXISTS (
              SELECT 1 FROM group_members m
              WHERE m.group_id = g.id AND m.user_id = $2
            ) AS is_member
     FROM cricket_groups g
     WHERE g.id = $1`,
    [groupId, viewerId],
  );
  if (!row) return null;
  const members = await many(
    `SELECT u.id, u.username, u.name, u.avatar_url, u.account_type,
            cp.playing_role, gm.role
     FROM group_members gm
     JOIN users u ON u.id = gm.user_id
     LEFT JOIN cricket_profiles cp ON cp.user_id = u.id
     WHERE gm.group_id = $1 AND u.deleted_at IS NULL
     ORDER BY CASE WHEN gm.role = 'owner' THEN 0 ELSE 1 END, u.name
     LIMIT 100`,
    [groupId],
  );
  return {
    ...publicGroup(row),
    members: members.map((member) => ({
      id: member.id,
      username: member.username || `user_${member.id}`,
      name: member.name,
      avatarUrl: member.avatar_url || '',
      accountType: member.account_type || 'player',
      role: member.playing_role || '',
      groupRole: member.role,
    })),
  };
}

discoveryApi.get(
  '/groups',
  h(async (req, res) => {
    const limit = Math.max(1, Math.min(50, Number(req.query.limit) || 20));
    const stored = decodeCursor(req.query.cursor ? String(req.query.cursor) : '');
    const rows = await many(
      `SELECT g.*,
              (SELECT COUNT(*)::int FROM group_members m WHERE m.group_id = g.id) AS member_count,
              EXISTS (
                SELECT 1 FROM group_members m
                WHERE m.group_id = g.id AND m.user_id = $1
              ) AS is_member
       FROM cricket_groups g
       WHERE (
         $2::bigint IS NULL
         OR (g.created_at, g.id) < ($2::bigint, $3::text)
       )
       ORDER BY g.created_at DESC, g.id DESC
       LIMIT $4`,
      [req.user.sub, stored?.t ?? null, stored?.i ?? null, limit + 1],
    );
    const hasMore = rows.length > limit;
    const page = hasMore ? rows.slice(0, limit) : rows;
    res.json({
      items: page.map(publicGroup),
      nextCursor: hasMore
        ? encodeCursor({
            t: Number(page[page.length - 1].created_at),
            i: page[page.length - 1].id,
          })
        : null,
    });
  }),
);

discoveryApi.post(
  '/groups',
  h(async (req, res) => {
    const name = String(req.body?.name || '').trim();
    const description = String(req.body?.description || '').trim().slice(0, 280);
    const city = String(req.body?.city || '').trim().slice(0, 80);
    if (name.length < 3 || name.length > 80) {
      return res.status(400).json({ error: 'group name must be 3-80 characters' });
    }
    let slug = slugify(name, 'group');
    if (await one('SELECT id FROM cricket_groups WHERE slug = $1', [slug])) {
      slug = `${slug}-${Date.now().toString(36).slice(-4)}`;
    }
    const id = newId('grp_');
    const createdAt = now();
    await q(
      `INSERT INTO cricket_groups
        (id, name, slug, description, city, created_by, created_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7)`,
      [id, name, slug, description, city, req.user.sub, createdAt],
    );
    await q(
      `INSERT INTO group_members (group_id, user_id, role, joined_at)
       VALUES ($1,$2,'owner',$3)
       ON CONFLICT DO NOTHING`,
      [id, req.user.sub, createdAt],
    );
    invalidateDiscovery();
    res.status(201).json(await groupDetail(id, req.user.sub));
  }),
);

discoveryApi.get(
  '/groups/:groupId',
  h(async (req, res) => {
    const group = await groupDetail(req.params.groupId, req.user.sub);
    if (!group) return res.status(404).json({ error: 'group not found' });
    res.json(group);
  }),
);

discoveryApi.post(
  '/groups/:groupId/join',
  h(async (req, res) => {
    const group = await one('SELECT id FROM cricket_groups WHERE id = $1', [
      req.params.groupId,
    ]);
    if (!group) return res.status(404).json({ error: 'group not found' });
    await q(
      `INSERT INTO group_members (group_id, user_id, role, joined_at)
       VALUES ($1,$2,'member',$3)
       ON CONFLICT DO NOTHING`,
      [req.params.groupId, req.user.sub, now()],
    );
    invalidateDiscovery();
    res.json(await groupDetail(req.params.groupId, req.user.sub));
  }),
);

discoveryApi.delete(
  '/groups/:groupId/join',
  h(async (req, res) => {
    await q('DELETE FROM group_members WHERE group_id = $1 AND user_id = $2', [
      req.params.groupId,
      req.user.sub,
    ]);
    const left = await one(
      'SELECT COUNT(*)::int AS n FROM group_members WHERE group_id = $1',
      [req.params.groupId],
    );
    if (Number(left?.n || 0) === 0) {
      await q('DELETE FROM cricket_groups WHERE id = $1', [req.params.groupId]);
    }
    invalidateDiscovery();
    res.json({ ok: true });
  }),
);

discoveryApi.get(
  '/discovery/blocked',
  h(async (req, res) => {
    const limit = Math.max(1, Math.min(100, Number(req.query.limit) || 50));
    const rows = await many(
      `SELECT ${listSelect}
       FROM user_blocks rel
       JOIN users u ON u.id = rel.blocked_id
       LEFT JOIN cricket_profiles cp ON cp.user_id = u.id
       LEFT JOIN players p ON p.id = cp.player_id
       LEFT JOIN teams t ON t.id = COALESCE(cp.team_id, p.team_id)
       LEFT JOIN LATERAL (SELECT COUNT(*) AS n FROM follows WHERE following_id = u.id) fc ON TRUE
       LEFT JOIN LATERAL (SELECT COUNT(*) AS n FROM follows WHERE follower_id = u.id) gc ON TRUE
       WHERE rel.blocker_id = $1
       ORDER BY rel.created_at DESC
       LIMIT $3`,
      [req.user.sub, req.user.sub, limit],
    );
    res.json({ items: rows.map((row) => publicUser(row)) });
  }),
);

discoveryApi.get(
  '/discovery/muted',
  h(async (req, res) => {
    const limit = Math.max(1, Math.min(100, Number(req.query.limit) || 50));
    const rows = await many(
      `SELECT ${listSelect}
       FROM user_mutes rel
       JOIN users u ON u.id = rel.muted_id
       LEFT JOIN cricket_profiles cp ON cp.user_id = u.id
       LEFT JOIN players p ON p.id = cp.player_id
       LEFT JOIN teams t ON t.id = COALESCE(cp.team_id, p.team_id)
       LEFT JOIN LATERAL (SELECT COUNT(*) AS n FROM follows WHERE following_id = u.id) fc ON TRUE
       LEFT JOIN LATERAL (SELECT COUNT(*) AS n FROM follows WHERE follower_id = u.id) gc ON TRUE
       WHERE rel.muter_id = $1
       ORDER BY rel.created_at DESC
       LIMIT $3`,
      [req.user.sub, req.user.sub, limit],
    );
    res.json({ items: rows.map((row) => publicUser(row)) });
  }),
);

discoveryApi.get(
  '/discovery/settings',
  h(async (req, res) => {
    const row = await one('SELECT * FROM user_discovery_settings WHERE user_id = $1', [
      req.user.sub,
    ]);
    res.json({
      discoverable: row ? asBool(row.discoverable) : true,
      locationDiscovery: row ? asBool(row.location_discovery) : false,
      dismissedCooldownDays: Number(row?.dismissed_cooldown_days ?? 30),
    });
  }),
);

discoveryApi.patch(
  '/discovery/settings',
  h(async (req, res) => {
    const current = await one('SELECT * FROM user_discovery_settings WHERE user_id = $1', [
      req.user.sub,
    ]);
    const discoverable =
      req.body?.discoverable === undefined
        ? rowBool(current?.discoverable, true)
        : Boolean(req.body.discoverable);
    const locationDiscovery =
      req.body?.locationDiscovery === undefined
        ? rowBool(current?.location_discovery, false)
        : Boolean(req.body.locationDiscovery);
    const cooldown = Math.max(
      1,
      Math.min(365, Number(req.body?.dismissedCooldownDays ?? current?.dismissed_cooldown_days ?? 30)),
    );
    await q(
      `INSERT INTO user_discovery_settings
        (user_id, discoverable, location_discovery, dismissed_cooldown_days, updated_at)
       VALUES ($1,$2,$3,$4,$5)
       ON CONFLICT (user_id) DO UPDATE SET
         discoverable = EXCLUDED.discoverable,
         location_discovery = EXCLUDED.location_discovery,
         dismissed_cooldown_days = EXCLUDED.dismissed_cooldown_days,
         updated_at = EXCLUDED.updated_at`,
      [req.user.sub, discoverable ? 1 : 0, locationDiscovery ? 1 : 0, cooldown, now()],
    );
    invalidateDiscovery();
    res.json({ discoverable, locationDiscovery, dismissedCooldownDays: cooldown });
  }),
);

function rowBool(value, fallback) {
  if (value === undefined || value === null) return fallback;
  return asBool(value);
}

discoveryApi.post(
  '/discovery/dismiss/:userId',
  h(async (req, res) => {
    await q(
      `INSERT INTO dismissed_suggestions (user_id, dismissed_user_id, created_at)
       VALUES ($1,$2,$3)
       ON CONFLICT (user_id, dismissed_user_id)
       DO UPDATE SET created_at = EXCLUDED.created_at`,
      [req.user.sub, req.params.userId, now()],
    );
    await recordEvent(req.user.sub, req.params.userId, 'dismissed', 'discovery');
    invalidateDiscovery();
    res.json({ ok: true });
  }),
);

discoveryApi.post(
  '/discovery/refresh',
  h(async (_req, res) => {
    invalidateDiscovery();
    res.json({ ok: true, refreshedAt: now() });
  }),
);

discoveryApi.post(
  '/discovery/events',
  h(async (req, res) => {
    const event = String(req.body?.event || '');
    if (!EVENT_TYPES.has(event)) return res.status(400).json({ error: 'invalid event' });
    await recordEvent(
      req.user.sub,
      req.body?.targetUserId ? String(req.body.targetUserId) : null,
      event,
      String(req.body?.category || ''),
    );
    res.json({ ok: true });
  }),
);

discoveryApi.get(
  '/notifications',
  h(async (req, res) => {
    const limit = Math.max(1, Math.min(50, Number(req.query.limit) || 30));
    const rows = await many(
      `SELECT n.id, n.type, n.entity_id, n.is_read, n.created_at, n.title, n.message,
              u.id AS actor_id, u.username AS actor_username, u.name AS actor_name,
              u.avatar_url AS actor_avatar_url
       FROM notifications n
       LEFT JOIN users u ON u.id = n.actor_id
       WHERE n.user_id = $1
       ORDER BY n.created_at DESC
       LIMIT $2`,
      [req.user.sub, limit],
    );
    res.json({
      items: rows.map((row) => ({
        id: row.id,
        type: row.type,
        entityId: row.entity_id,
        title: row.title || '',
        message: row.message || '',
        isRead: asBool(row.is_read),
        createdAt: Number(row.created_at),
        actor: row.actor_id
          ? {
              id: row.actor_id,
              username: row.actor_username || `user_${row.actor_id}`,
              name: row.actor_name || '',
              avatarUrl: row.actor_avatar_url || '',
            }
          : null,
      })),
    });
  }),
);

discoveryApi.post(
  '/notifications/read',
  h(async (req, res) => {
    await q('UPDATE notifications SET is_read = 1 WHERE user_id = $1', [req.user.sub]);
    res.json({ ok: true });
  }),
);

discoveryApi.get(
  '/me/cricket-profile',
  h(async (req, res) => {
    const viewer = await loadViewer(req.user.sub);
    // The linked player first; the same person has one more in each other team.
    const joined = await players.listPlayerIdsOfUser(viewer.id);
    const playerIds = [...new Set([viewer.playerId, ...joined.sort()].filter(Boolean))];
    const galleries = playerIds.length ? await players.listGalleriesOfPlayers(playerIds) : [];
    res.json({
      id: viewer.id,
      username: viewer.username,
      name: viewer.name,
      city: viewer.city,
      bio: viewer.bio,
      avatarUrl: viewer.avatarUrl,
      coverUrl: viewer.coverUrl,
      accountType: viewer.accountType,
      role: viewer.role,
      battingStyle: viewer.battingStyle,
      bowlingStyle: viewer.bowlingStyle,
      playerId: viewer.playerId,
      playerIds,
      galleries: galleries.map((row) => ({ id: row.id, name: row.name || '' })),
      teamId: viewer.teamId,
      followerCount: viewer.followerCount,
      followingCount: viewer.followingCount,
      favouriteTeams: [...viewer.teamIds].map((id) => ({
        id,
        name: viewer.teamNames.get(id) || '',
      })),
      favouritePlayers: [...viewer.playerIds],
      interests: [...viewer.interests],
      tournaments: [...viewer.tournaments],
      groups: [...viewer.groupIds].map((id) => ({
        id,
        name: viewer.groupNames.get(id) || '',
      })),
    });
  }),
);

discoveryApi.patch(
  '/me/cricket-profile',
  h(async (req, res) => {
    const body = req.body || {};
    const user = await one('SELECT * FROM users WHERE id = $1', [req.user.sub]);
    if (!user) return res.status(404).json({ error: 'user not found' });

    const name = body.name === undefined ? user.name : String(body.name).trim();
    if (!name) return res.status(400).json({ error: 'name required' });
    const city = body.city === undefined ? user.city : String(body.city).trim().slice(0, 80);
    const bio = body.bio === undefined ? user.bio : String(body.bio).trim().slice(0, 280);
    const avatarUrl =
      body.avatarUrl === undefined ? user.avatar_url : String(body.avatarUrl).trim().slice(0, 500);
    const coverUrl = body.coverUrl === undefined ? user.cover_url : String(body.coverUrl ?? '').trim();
    if (coverUrl && (coverUrl.length > 500 || !/^https?:\/\//i.test(coverUrl))) {
      return res.status(400).json({ error: 'The cover must be the web address of a picture.' });
    }
    const accountType = ['player', 'coach', 'analyst', 'creator'].includes(String(body.accountType))
      ? String(body.accountType)
      : user.account_type;

    // Everything is checked before anything is saved.
    const playerId = body.playerId ? String(body.playerId) : null;
    if (playerId) {
      const player = await one('SELECT id FROM players WHERE id = $1', [playerId]);
      if (!player) return res.status(400).json({ error: 'unknown player' });
      const taken = await one(
        `SELECT user_id FROM cricket_profiles WHERE player_id = $1 AND user_id <> $2
         UNION ALL
         SELECT user_id FROM team_memberships WHERE player_id = $1 AND user_id <> $2 AND state = 'active'
         LIMIT 1`,
        [playerId, req.user.sub],
      );
      if (taken) return res.status(409).json({ error: 'This player is linked to another account already.' });
    }
    const teamId = body.teamId ? String(body.teamId) : null;
    if (teamId) {
      const team = await one('SELECT id FROM teams WHERE id = $1', [teamId]);
      if (!team) return res.status(400).json({ error: 'unknown team' });
    }

    await q(
      `UPDATE users SET name=$1, city=$2, bio=$3, avatar_url=$4, account_type=$5, cover_url=$6 WHERE id=$7`,
      [name, city, bio, avatarUrl, accountType, coverUrl, req.user.sub],
    );

    const role = body.playingRole === undefined ? undefined : String(body.playingRole).trim().slice(0, 40);
    const battingStyle = body.battingStyle === undefined ? undefined : String(body.battingStyle).trim().slice(0, 40);
    const bowlingStyle = body.bowlingStyle === undefined ? undefined : String(body.bowlingStyle).trim().slice(0, 40);
    if (role !== undefined || battingStyle !== undefined || bowlingStyle !== undefined) {
      await q(
        `INSERT INTO cricket_profiles
          (user_id, playing_role, batting_style, bowling_style, updated_at)
         VALUES ($1,$2,$3,$4,$5)
         ON CONFLICT (user_id) DO UPDATE SET
           playing_role = CASE WHEN $6 THEN EXCLUDED.playing_role ELSE cricket_profiles.playing_role END,
           batting_style = CASE WHEN $7 THEN EXCLUDED.batting_style ELSE cricket_profiles.batting_style END,
           bowling_style = CASE WHEN $8 THEN EXCLUDED.bowling_style ELSE cricket_profiles.bowling_style END,
           updated_at = EXCLUDED.updated_at`,
        [
          req.user.sub,
          role ?? '',
          battingStyle ?? '',
          bowlingStyle ?? '',
          now(),
          role !== undefined,
          battingStyle !== undefined,
          bowlingStyle !== undefined,
        ],
      );
    }

    if (body.playerId !== undefined) {
      await q(
        `INSERT INTO cricket_profiles (user_id, player_id, updated_at)
         VALUES ($1,$2,$3)
         ON CONFLICT (user_id) DO UPDATE SET player_id = EXCLUDED.player_id, updated_at = EXCLUDED.updated_at`,
        [req.user.sub, playerId, now()],
      );
    }

    if (body.teamId !== undefined) {
      await q(
        `INSERT INTO cricket_profiles (user_id, team_id, updated_at)
         VALUES ($1,$2,$3)
         ON CONFLICT (user_id) DO UPDATE SET team_id = EXCLUDED.team_id, updated_at = EXCLUDED.updated_at`,
        [req.user.sub, teamId, now()],
      );
    }

    const teamIds = Array.isArray(body.favouriteTeamIds)
      ? [...new Set(body.favouriteTeamIds.map(String))].slice(0, 20)
      : null;
    if (teamIds) {
      if (teamIds.length) {
        const valid = await many('SELECT id FROM teams WHERE id = ANY($1::text[])', [teamIds]);
        if (valid.length !== teamIds.length) {
          return res.status(400).json({ error: 'unknown favourite team' });
        }
      }
      await q('DELETE FROM user_favourite_teams WHERE user_id = $1', [req.user.sub]);
      for (const teamId of teamIds) {
        await q(
          'INSERT INTO user_favourite_teams (user_id, team_id, created_at) VALUES ($1,$2,$3)',
          [req.user.sub, teamId, now()],
        );
      }
    }

    const playerIds = Array.isArray(body.favouritePlayerIds)
      ? [...new Set(body.favouritePlayerIds.map(String))].slice(0, 20)
      : null;
    if (playerIds) {
      const safe = playerIds.filter((id) => id !== req.user.sub);
      if (safe.length) {
        const valid = await many('SELECT id FROM users WHERE id = ANY($1::text[])', [safe]);
        if (valid.length !== safe.length) {
          return res.status(400).json({ error: 'unknown favourite player' });
        }
      }
      await q('DELETE FROM user_favourite_players WHERE user_id = $1', [req.user.sub]);
      for (const playerUserId of safe) {
        await q(
          'INSERT INTO user_favourite_players (user_id, player_user_id, created_at) VALUES ($1,$2,$3)',
          [req.user.sub, playerUserId, now()],
        );
      }
    }

    const interests = Array.isArray(body.interests)
      ? [...new Set(body.interests.map((v) => String(v).trim().toLowerCase()).filter(Boolean))].slice(0, 20)
      : null;
    if (interests) {
      await q('DELETE FROM user_cricket_interests WHERE user_id = $1', [req.user.sub]);
      for (const interest of interests) {
        await q(
          'INSERT INTO user_cricket_interests (user_id, interest, created_at) VALUES ($1,$2,$3)',
          [req.user.sub, interest, now()],
        );
      }
    }

    const tournaments = Array.isArray(body.tournaments)
      ? [...new Set(body.tournaments.map((v) => String(v).trim()).filter(Boolean))].slice(0, 20)
      : null;
    if (tournaments) {
      await q('DELETE FROM user_tournament_interests WHERE user_id = $1', [req.user.sub]);
      for (const tournament of tournaments) {
        await q(
          'INSERT INTO user_tournament_interests (user_id, tournament, created_at) VALUES ($1,$2,$3)',
          [req.user.sub, tournament, now()],
        );
      }
    }

    invalidateDiscovery();
    res.json({ ok: true });
  }),
);

discoveryApi.get(
  '/admin/discovery/analytics',
  requireAdmin,
  h(async (req, res) => {
    const days = Math.max(1, Math.min(90, Number(req.query.days) || 30));
    const since = now() - days * 86_400_000;
    const [impressions, eventRows, categories, topSuggested, topFollowed, totalFollows] =
      await Promise.all([
        one(
          'SELECT COUNT(*)::int AS n, COUNT(DISTINCT user_id)::int AS users FROM recommendation_impressions WHERE created_at >= $1',
          [since],
        ),
        many(
          `SELECT event, COUNT(*)::int AS n
           FROM recommendation_events
           WHERE created_at >= $1
           GROUP BY event`,
          [since],
        ),
        many(
          `SELECT category, COUNT(*)::int AS impressions
           FROM recommendation_impressions
           WHERE created_at >= $1
           GROUP BY category
           ORDER BY impressions DESC
           LIMIT 10`,
          [since],
        ),
        many(
          `SELECT u.id, u.name, u.username, COUNT(i.id)::int AS impressions
           FROM recommendation_impressions i
           JOIN users u ON u.id = i.target_user_id
           WHERE i.created_at >= $1
           GROUP BY u.id, u.name, u.username
           ORDER BY impressions DESC
           LIMIT 10`,
          [since],
        ),
        many(
          `SELECT u.id, u.name, u.username, COUNT(*)::int AS follows
           FROM recommendation_events e
           JOIN users u ON u.id = e.target_user_id
           WHERE e.event = 'follow_completed' AND e.created_at >= $1
           GROUP BY u.id, u.name, u.username
           ORDER BY follows DESC
           LIMIT 10`,
          [since],
        ),
        one('SELECT COUNT(*)::int AS n FROM follows WHERE created_at >= $1', [since]),
      ]);

    const events = Object.fromEntries(eventRows.map((row) => [row.event, Number(row.n)]));
    const impressionCount = Number(impressions?.n || 0);
    const profileOpens = Number(events.profile_opened || 0);
    const followClicks = Number(events.follow_clicked || 0);
    const followCompleted = Number(events.follow_completed || 0);
    const dismissals = Number(events.dismissed || 0);
    const rate = (numerator, denominator) =>
      denominator > 0 ? Math.round((numerator / denominator) * 1000) / 10 : 0;

    res.json({
      days,
      since,
      totals: {
        impressions: impressionCount,
        uniqueViewers: Number(impressions?.users || 0),
        profileOpens,
        followClicks,
        followCompleted,
        dismissals,
        unfollows: Number(events.unfollow || 0),
        followsCreated: Number(totalFollows?.n || 0),
      },
      rates: {
        profileCtr: rate(profileOpens, impressionCount),
        followConversion: rate(followCompleted, followClicks),
        dismissalRate: rate(dismissals, impressionCount),
      },
      categories: categories.map((row) => ({
        category: row.category || 'unknown',
        impressions: Number(row.impressions || 0),
      })),
      topSuggested: topSuggested.map((row) => ({
        id: row.id,
        name: row.name,
        username: row.username || `user_${row.id}`,
        impressions: Number(row.impressions || 0),
      })),
      topFollowed: topFollowed.map((row) => ({
        id: row.id,
        name: row.name,
        username: row.username || `user_${row.id}`,
        follows: Number(row.follows || 0),
      })),
    });
  }),
);

discoveryApi.get(
  '/discovery/options',
  h(async (_req, res) => {
    const [teams, tournaments, interests] = await Promise.all([
      many('SELECT id, name, short_name AS "shortName" FROM teams ORDER BY name'),
      many('SELECT DISTINCT tournament FROM matches WHERE tournament <> \'\' ORDER BY tournament'),
      many('SELECT DISTINCT interest FROM user_cricket_interests ORDER BY interest LIMIT 80'),
    ]);
    res.json({
      teams,
      tournaments: tournaments.map((row) => row.tournament),
      interests: interests.map((row) => row.interest),
      roles: ['Batter', 'Bowler', 'All-rounder', 'Wicket-keeper'],
      accountTypes: ['player', 'coach', 'analyst', 'creator'],
    });
  }),
);

