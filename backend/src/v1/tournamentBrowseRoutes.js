import QRCode from 'qrcode';
import rateLimit from 'express-rate-limit';
import { ApiError, asyncRoute, parseLimit } from './http.js';
import { isAdmin } from './policy.js';
import { publicTournament } from './projections.js';
import { createSharedCache } from './sharedCache.js';

const DAY = 24 * 60 * 60 * 1000;
const FILTERS = new Set(['all', 'your', 'following', 'join', 'near']);
const STATUSES = new Set(['ongoing', 'upcoming', 'past']);
const STATUS_ORDER = { ongoing: 0, upcoming: 1, past: 2 };

const clean = (value) => String(value || '').trim().toLowerCase();

/**
 * Ongoing, upcoming or past, from the tournament's dates. A finished
 * tournament is past whatever its dates say; a tournament with no dates is
 * ongoing once published.
 */
export function tournamentStatus(row, nowMs) {
  if (row.state === 'completed' || row.state === 'archived') return 'past';
  const start = row.start_date == null ? null : Number(row.start_date);
  const end = row.end_date == null ? null : Number(row.end_date);
  if (start != null && start > nowMs) return 'upcoming';
  // The end date is a day: the tournament runs until that day is over.
  if (end != null && end + DAY <= nowMs) return 'past';
  return 'ongoing';
}

/**
 * The Tournaments tab of "Your cricket": one list with Your, Following,
 * Join and Near me filters, follower counts and the Follow button, plus the
 * tournament page's summary and QR code.
 */
export function registerTournamentBrowseRoutes(
  router,
  { store, requireAuth, optionalAuth, audit, now, env = process.env, ratingOf },
) {
  const publicBase = String(env.PUBLIC_BASE_URL || 'https://ticker.acticossportsandevents.com').replace(/\/+$/, '');

  // Every phone on the Tournaments tab asks for the same list; the list and its
  // follower counts are read from the database at most every 15 seconds, and
  // phones that ask while it is being read wait for that same read.
  // "Your" is read fresh, so a tournament someone just made shows at once.
  let cached = null;
  let reading = null;
  const readTournaments = async () => {
    const at = now();
    const rows = await store.listTournaments(300, false);
    const { counts } = await store.tournamentFollowStats(rows.map((row) => row.id));
    if (!cached || at >= cached.at) cached = { at, rows, counts };
    return { rows, counts };
  };
  const allTournaments = ({ fresh = false } = {}) => {
    if (fresh) return readTournaments();
    if (cached && now() - cached.at < 15_000) return cached;
    reading ??= readTournaments()
      .catch((err) => {
        // Busy: the list of the past ten minutes is better than none.
        if (cached && now() - cached.at < 10 * 60_000) return cached;
        throw err;
      })
      .finally(() => {
        reading = null;
      });
    return reading;
  };

  const followLimiter = rateLimit({
    windowMs: 60_000,
    limit: 60,
    keyGenerator: (req) => req.user.sub,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (_req, _res, next) => next(ApiError.tooMany('Too many follow changes. Please wait a minute.')),
  });

  // Asked for with every list and tournament page.
  const follows = createSharedCache({ ttlMs: 30_000, now, max: 5000 });
  const followedBy = (user) => follows.get(user.sub, () => store.listFollowedTournamentIds(user.sub));

  const canManage = (user, row) =>
    Boolean(user) &&
    (isAdmin(user) ||
      (row.owner_user_id && row.owner_user_id === user.sub) ||
      (row.created_by && row.created_by === user.sub));

  router.get(
    '/tournaments/browse',
    optionalAuth,
    asyncRoute(async (req, res) => {
      const filter = FILTERS.has(clean(req.query.filter)) ? clean(req.query.filter) : 'all';
      const status = STATUSES.has(clean(req.query.status)) ? clean(req.query.status) : '';
      const city = clean(req.query.city);
      const ballType = clean(req.query.ballType);
      const category = clean(req.query.category);
      const words = clean(req.query.q).split(/\s+/).filter(Boolean).slice(0, 6);
      const limit = parseLimit(req.query.limit, { fallback: 20, max: 30 });
      const offset = Math.max(0, Math.min(10_000, Math.floor(Number(req.query.offset) || 0)));
      const user = req.user || null;

      if ((filter === 'your' || filter === 'following') && !user) {
        throw ApiError.unauthenticated('Log in to see your tournaments');
      }
      if (filter === 'near' && !city) {
        throw ApiError.validation('Choose a city for tournaments near you', { field: 'city' });
      }

      const at = now();
      const [all, followedIds, memberRows] = await Promise.all([
        allTournaments({ fresh: filter === 'your' }),
        user ? followedBy(user) : [],
        filter === 'your' ? store.listUserTournamentMemberTournamentIds(user.sub) : [],
      ]);
      const followed = new Set(followedIds);
      let rows = all.rows;
      if (filter === 'your') {
        const member = new Set(memberRows.map((m) => m.tournament_id));
        rows = rows.filter((row) => canManage(user, row) || member.has(row.id));
      } else {
        // Drafts are shown to the people who run them only.
        rows = rows.filter((row) => (row.state || 'published') !== 'draft');
        if (filter === 'following') {
          rows = rows.filter((row) => followed.has(row.id));
        } else if (filter === 'join') {
          rows = rows.filter(
            (row) =>
              (row.state === 'published' || row.state === 'in_progress') &&
              row.registration_state === 'open' &&
              !(row.registration_closes_at != null && Number(row.registration_closes_at) < at),
          );
        }
      }
      if (filter === 'near' || city) rows = rows.filter((row) => clean(row.city) === city);
      if (ballType) rows = rows.filter((row) => clean(row.ball_type) === ballType);
      if (category) rows = rows.filter((row) => clean(row.category) === category);
      if (words.length) {
        rows = rows.filter((row) => {
          const text = `${clean(row.name)} ${clean(row.city)} ${clean(row.ground)}`;
          return words.every((word) => text.includes(word));
        });
      }

      const withStatus = rows.map((row) => ({ row, status: tournamentStatus(row, at) }));
      const shown = (status ? withStatus.filter((entry) => entry.status === status) : withStatus).sort((a, b) => {
        if (a.status !== b.status) return STATUS_ORDER[a.status] - STATUS_ORDER[b.status];
        const aStart = Number(a.row.start_date || a.row.created_at || 0);
        const bStart = Number(b.row.start_date || b.row.created_at || 0);
        // Upcoming: soonest first. Ongoing and past: the most recent first.
        return a.status === 'upcoming' ? aStart - bStart : bStart - aStart;
      });

      const page = shown.slice(offset, offset + limit);
      res.set('Cache-Control', 'no-store');
      res.json({
        items: page.map(({ row, status: rowStatus }) => ({
          ...publicTournament(row, { matchCount: Number(row.match_count ?? 0) }),
          status: rowStatus,
          followerCount: all.counts.get(row.id) || 0,
          isFollowing: followed.has(row.id),
          canManage: canManage(user, row),
        })),
        total: shown.length,
        nextOffset: offset + limit < shown.length ? offset + limit : null,
      });
    }),
  );

  const loadVisible = async (id, user) => visible(await store.getTournament(String(id)), user);
  function visible(row, user) {
    if (!row) throw ApiError.notFound('Tournament not found');
    if ((row.state || 'published') === 'draft' && !canManage(user, row)) {
      throw ApiError.notFound('Tournament not found');
    }
    return row;
  }

  // The part of the summary that is the same for everybody.
  const summaries = createSharedCache({ ttlMs: 15_000, now });
  const pages = createSharedCache({ ttlMs: 5_000, now });

  router.get(
    '/tournaments/:id/summary',
    optionalAuth,
    asyncRoute(async (req, res) => {
      const user = req.user || null;
      const row = visible(await pages.get(String(req.params.id), () => store.getTournament(String(req.params.id))), user);
      const organiserId = row.owner_user_id || row.created_by || null;
      const [shared, followed] = await Promise.all([
        summaries.get(row.id, async () => {
          const [stats, viewCount, organiser] = await Promise.all([
            store.tournamentFollowStats([row.id]),
            store.countViews('tournament', row.id),
            organiserId ? ratingOf(organiserId) : null,
          ]);
          return { followerCount: stats.counts.get(row.id) || 0, viewCount, organiser };
        }),
        user ? followedBy(user) : [],
      ]);
      const { followerCount, viewCount, organiser } = shared;
      res.json({
        tournamentId: row.id,
        status: tournamentStatus(row, now()),
        followerCount,
        viewCount,
        isFollowing: followed.includes(row.id),
        // The organiser's name is shown on the tournament page; the number and
        // email stay with the people who manage the tournament.
        organiser: {
          userId: organiser ? organiserId : null,
          name: row.organiser_name || organiser?.name || '',
          city: row.city || '',
          tournamentsOrganised: Number(organiser?.tournaments || 0),
          rating: organiser?.rating == null ? null : Number(organiser.rating),
          reviewCount: Number(organiser?.reviews || 0),
        },
        // Everybody but the organiser may ask to chat.
        canMessage: Boolean(user && organiser && organiserId !== user.sub),
        shareUrl: `${publicBase}/t/${encodeURIComponent(row.id)}`,
      });
    }),
  );

  const setFollow = (follow) =>
    asyncRoute(async (req, res) => {
      const row = await loadVisible(req.params.id, req.user);
      if (follow) await store.followTournament(row.id, req.user.sub, now());
      else await store.unfollowTournament(row.id, req.user.sub);
      const stats = await store.tournamentFollowStats([row.id], req.user.sub);
      cached?.counts.set(row.id, stats.counts.get(row.id) || 0);
      summaries.forget(row.id);
      follows.forget(req.user.sub);
      await audit(req, follow ? 'tournament.followed' : 'tournament.unfollowed', 'tournament', row.id);
      res.json({ following: stats.mine.has(row.id), followerCount: stats.counts.get(row.id) || 0 });
    });

  router.post('/tournaments/:id/follow', requireAuth, followLimiter, setFollow(true));
  router.delete('/tournaments/:id/follow', requireAuth, followLimiter, setFollow(false));

  // A QR code of the tournament's share link, for the QR sheet and posters.
  router.get(
    '/tournaments/:id/qr.png',
    asyncRoute(async (req, res) => {
      const row = await loadVisible(req.params.id, null);
      const png = await QRCode.toBuffer(`${publicBase}/t/${encodeURIComponent(row.id)}`, {
        type: 'png',
        width: 512,
        margin: 1,
        errorCorrectionLevel: 'M',
      });
      res.set('Cache-Control', 'public, max-age=86400');
      res.type('png').send(png);
    }),
  );
}
