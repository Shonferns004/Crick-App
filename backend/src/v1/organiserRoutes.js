import { randomBytes } from 'node:crypto';
import rateLimit from 'express-rate-limit';
import { ApiError, asyncRoute, decodeCursor, encodeCursor, hashIp, parseLimit, validateInt, validateString } from './http.js';
import { DAY_MS, DAY_OFFSET, dayOf } from './pageViews.js';
import { publicTournament } from './projections.js';
import { createSharedCache } from './sharedCache.js';
import { tournamentStatus } from './tournamentBrowseRoutes.js';
import { hasTournamentPermission, resolveTournamentAccess } from './tournamentAccess.js';

const newId = (prefix) => `${prefix}_${randomBytes(10).toString('hex')}`;
const INSIGHT_DAYS = 30;

const publicReview = (row) => ({
  id: row.id,
  rating: Number(row.rating),
  text: row.body || '',
  reviewer: { name: row.reviewer_name || '', avatarUrl: row.reviewer_avatar || '' },
  updatedAt: Number(row.updated_at),
});

/** Page views, the organiser's insights, and the organiser's public page with reviews. */
export function registerOrganiserRoutes(router, { store, views, requireAuth, optionalAuth, audit, now }) {
  const limited = (limit, keyGenerator, message) =>
    rateLimit({
      windowMs: 60_000,
      limit,
      ...(keyGenerator ? { keyGenerator } : {}),
      standardHeaders: 'draft-7',
      legacyHeaders: false,
      handler: (_req, _res, next) => next(ApiError.tooMany(message)),
    });
  // Many phones share one address on a mobile network.
  const viewLimiter = limited(1200, null, 'Too many requests. Please wait a minute.');
  const reviewLimiter = limited(10, (req) => req.user.sub, 'Too many review changes. Please wait a minute.');

  /* --------------------------------------------------------------- views */

  for (const kind of ['tournament', 'match']) {
    router.post(`/${kind === 'match' ? 'matches' : 'tournaments'}/:id/view`, optionalAuth, viewLimiter, (req, res) => {
      const device = String(req.body?.deviceId || '').slice(0, 64);
      const viewer = req.user ? `user:${req.user.sub}` : device ? `device:${device}` : `ip:${hashIp(req)}`;
      views.add(kind, String(req.params.id).slice(0, 128), viewer);
      res.status(202).json({ ok: true });
    });
  }

  /* ------------------------------------------------------------ insights */

  const insights = createSharedCache({ ttlMs: 5 * 60_000, now });

  router.get(
    '/tournaments/:id/insights',
    requireAuth,
    asyncRoute(async (req, res) => {
      const tournament = await store.getTournament(String(req.params.id));
      if (!tournament) throw ApiError.notFound('Tournament not found');
      const access = await resolveTournamentAccess({ store, user: req.user, tournament });
      if (!hasTournamentPermission(access, 'manage_tournament')) {
        throw ApiError.forbidden('Only the organiser can see the insights.');
      }
      const body = await insights.get(tournament.id, async () => {
        const at = now();
        const fromDay = dayOf(at) - INSIGHT_DAYS + 1;
        const found = await store.tournamentInsights(tournament, { fromDay, dayMs: DAY_MS, offsetMs: DAY_OFFSET });
        const viewsOf = new Map(found.views.map((r) => [Number(r.day), Number(r.views)]));
        const followersOf = new Map(found.followers.map((r) => [Number(r.day), Number(r.followers)]));
        const registrations = Object.fromEntries(found.registrations.map((r) => [r.status, Number(r.n)]));
        return {
          days: Array.from({ length: INSIGHT_DAYS }, (_, i) => ({
            date: (fromDay + i) * DAY_MS - DAY_OFFSET,
            views: viewsOf.get(fromDay + i) || 0,
            followers: followersOf.get(fromDay + i) || 0,
          })),
          topMatches: found.matches.map((m) => ({
            id: m.id,
            teamA: m.team_a || 'Team A',
            teamB: m.team_b || 'Team B',
            views: Number(m.views),
          })),
          registrations: {
            approved: registrations.approved || 0,
            waiting: (registrations.submitted || 0) + (registrations.waitlisted || 0),
            rejected: registrations.rejected || 0,
            withdrawn: registrations.withdrawn || 0,
          },
          totals: {
            views: Number(found.totals.views),
            followers: Number(found.totals.followers),
            photos: Number(found.totals.photos),
            enquiries: Number(found.totals.enquiries),
          },
          updatedAt: at,
        };
      });
      res.set('Cache-Control', 'no-store');
      res.json(body);
    }),
  );

  /* ----------------------------------------------------------- organiser */

  const profiles = createSharedCache({ ttlMs: 60_000, now });
  const profileOf = (id) => profiles.get(id, () => store.organiserProfile(id));
  const loadOrganiser = async (req) => {
    const row = await profileOf(String(req.params.userId));
    // Only people who have organised something have this page.
    if (!row || !Number(row.tournaments)) throw ApiError.notFound('Organiser not found');
    return row;
  };

  router.get(
    '/organisers/:userId',
    optionalAuth,
    asyncRoute(async (req, res) => {
      const row = await loadOrganiser(req);
      const own = req.user?.sub === row.id;
      const mine = req.user && !own ? await store.myOrganiserReview(row.id, req.user.sub) : null;
      res.set('Cache-Control', req.user ? 'no-store' : 'public, max-age=60');
      res.json({
        organiser: {
          id: row.id,
          name: row.name || '',
          username: row.username || '',
          city: row.city || '',
          bio: row.bio || '',
          avatarUrl: row.avatar_url || '',
          tournamentsOrganised: Number(row.tournaments),
          rating: row.rating == null ? null : Number(row.rating),
          reviewCount: Number(row.reviews),
        },
        canReview: Boolean(mine?.allowed),
        myReview: mine?.review ? { rating: Number(mine.review.rating), text: mine.review.body || '' } : null,
      });
    }),
  );

  router.get(
    '/organisers/:userId/tournaments',
    asyncRoute(async (req, res) => {
      const row = await loadOrganiser(req);
      const limit = parseLimit(req.query.limit, { fallback: 20, max: 30 });
      const offset = Math.max(0, Math.min(10_000, Math.floor(Number(req.query.offset) || 0)));
      const rows = await store.listOrganiserTournaments(row.id, { offset, limit: limit + 1 });
      const at = now();
      res.set('Cache-Control', 'public, max-age=30');
      res.json({
        items: rows.slice(0, limit).map((t) => ({ ...publicTournament(t), status: tournamentStatus(t, at) })),
        nextOffset: rows.length > limit ? offset + limit : null,
      });
    }),
  );

  router.get(
    '/organisers/:userId/reviews',
    asyncRoute(async (req, res) => {
      const row = await loadOrganiser(req);
      const limit = parseLimit(req.query.limit, { fallback: 20, max: 50 });
      const raw = decodeCursor(req.query.cursor);
      const rows = await store.listOrganiserReviews({
        organiserId: row.id,
        after: Array.isArray(raw) && Number.isFinite(raw[0]) && typeof raw[1] === 'string' ? raw : null,
        limit: limit + 1,
      });
      const page = rows.slice(0, limit);
      const last = page.at(-1);
      res.json({
        items: page.map(publicReview),
        nextCursor: rows.length > limit ? encodeCursor([Number(last.updated_at), last.id]) : null,
      });
    }),
  );

  router.put(
    '/organisers/:userId/review',
    requireAuth,
    reviewLimiter,
    asyncRoute(async (req, res) => {
      const organiser = await loadOrganiser(req);
      if (organiser.id === req.user.sub) throw ApiError.forbidden('You cannot review yourself.');
      const rating = validateInt(req.body?.rating, 'rating', { min: 1, max: 5 });
      const text = req.body?.text ? validateString(String(req.body.text), 'text', { min: 1, max: 500 }) : '';
      if (!(await store.myOrganiserReview(organiser.id, req.user.sub))?.allowed) {
        throw ApiError.forbidden('Only teams that played in this organiser’s tournaments can write a review.');
      }
      const saved = await store.saveOrganiserReview({
        id: newId('rev'), organiserId: organiser.id, reviewerId: req.user.sub, rating, body: text, at: now(),
      });
      profiles.forget(organiser.id);
      await audit(req, 'organiser.reviewed', 'user', organiser.id, { rating });
      res.json({ review: { rating: Number(saved.rating), text: saved.body || '' } });
    }),
  );

  router.delete(
    '/organisers/:userId/review',
    requireAuth,
    reviewLimiter,
    asyncRoute(async (req, res) => {
      await store.deleteOrganiserReview(String(req.params.userId), req.user.sub);
      profiles.forget(String(req.params.userId));
      res.json({ ok: true });
    }),
  );

  router.post(
    '/organiser-reviews/:id/report',
    requireAuth,
    reviewLimiter,
    asyncRoute(async (req, res) => {
      const review = await store.getOrganiserReview(String(req.params.id));
      if (!review || review.hidden_at) throw ApiError.notFound('Review not found');
      const reason = validateString(req.body?.reason, 'reason', { min: 3, max: 300 });
      const report = await store.saveReport({
        id: newId('rep'), entityType: 'review', entityId: review.id, reporterId: req.user.sub, reason,
        context: { rating: Number(review.rating), text: review.body, organiserId: review.organiser_user_id },
        at: now(),
      });
      if (report) await audit(req, 'content.reported', 'review', review.id, { reportId: report.id });
      res.status(report ? 201 : 200).json({ ok: true });
    }),
  );

  return { ratingOf: profileOf, forgetOrganiser: (id) => profiles.forget(id) };
}
