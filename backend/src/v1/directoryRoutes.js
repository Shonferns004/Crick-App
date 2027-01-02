import { randomBytes } from 'node:crypto';
import rateLimit from 'express-rate-limit';
import { cityKey, cityKeys } from './grounds.js';
import { ApiError, asyncRoute, parseLimit, pictureUrl, validateInt, validateString } from './http.js';
import { LINK } from './messageRoutes.js';
import { normalizePhoneE164 } from './otp.js';
import { createSharedCache } from './sharedCache.js';

export const PEOPLE_ROLES = ['scorer', 'umpire', 'commentator', 'streamer'];
const PLACE_KINDS = ['academy', 'box_cricket', 'club', 'association'];
const TIMES = ['morning', 'afternoon', 'evening'];
const MAX_PLACES = 10;
/** New people and places one account may write to in 24 hours. */
const REQUESTS_PER_DAY = 20;
const PAGE = { fallback: 20, max: 50 };
/** Besides each list's own order. */
const SORTS = ['rating', 'name', 'name_desc'];

const newId = (prefix) => `${prefix}_${randomBytes(10).toString('hex')}`;
const time = (value) => (value == null ? null : Number(value));

export const searchWords = (text) =>
  String(text || '').slice(0, 80).toLowerCase().replace(/[^\p{L}\p{M}\p{N}]+/gu, ' ').trim().split(' ').filter(Boolean).slice(0, 6);

/** The free text of a listing is public, so numbers and links stay out of it. */
export function publicText(value, field, max) {
  if (value == null || value === '') return '';
  const text = validateString(value, field, { min: 1, max });
  if (LINK.test(text) || /\d{10,}/.test(text.replace(/[\s().-]/g, ''))) {
    throw ApiError.validation('Leave out phone numbers and links here. You can share them in the chat.', { field });
  }
  return text;
}

function oneOf(value, allowed, field) {
  if (!allowed.includes(value)) throw ApiError.validation(`${field} is not valid`, { field });
  return value;
}

/** Whole rupees; empty: they did not say. */
const rupees = (value, field) => validateInt(value, field, { min: 1, max: 1_000_000, optional: true }) ?? null;

function listOf(value, allowed, field, { min = 0 } = {}) {
  const list = Array.isArray(value) ? [...new Set(value)] : [];
  if (list.length < min || list.some((item) => !allowed.includes(item))) {
    throw ApiError.validation(`${field} is not valid`, { field });
  }
  return allowed.filter((item) => list.includes(item));
}

export const publicPerson = (row) => ({
  id: row.user_id,
  name: row.name || '',
  username: row.username || '',
  avatarUrl: row.avatar_url || '',
  city: row.city,
  roles: row.roles,
  verified: row.verified_at != null,
  days: row.days,
  times: row.times,
  experienceYears: row.experience_years ?? null,
  rateMatch: row.rate_match ?? null,
  rateDay: row.rate_day ?? null,
  about: row.about || '',
  // Counted from finished matches in the app, by role.
  matches: row.matches || {},
  lastActiveAt: time(row.last_active),
});

export const publicPlace = (row) => ({
  id: row.id,
  kind: row.kind,
  name: row.name,
  city: row.city,
  address: row.address || '',
  phone: row.phone || '',
  about: row.about || '',
  // For a month in an academy, for an hour of box cricket or nets.
  price: row.price ?? null,
  photoUrl: row.photo_url || '',
  owner: { id: row.owner_user_id, name: row.owner_name || '', avatarUrl: row.owner_avatar || '' },
});

const ownPlace = (row) => ({ ...publicPlace(row), status: row.status });

/**
 * The Community lists. People list themselves and are shown at once; an admin
 * can verify or suspend them. Academies, clubs and other places wait for an admin.
 * Contact starts with a request ([ask] in messageRoutes.js), so nobody's
 * number is shown.
 */
export function registerDirectoryRoutes(router, { store, ask, requireAuth, optionalAuth, audit, now, env = process.env }) {
  const saveLimiter = rateLimit({
    windowMs: 60_000,
    limit: 20,
    keyGenerator: (req) => req.user.sub,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (_req, _res, next) => next(ApiError.tooMany('Too many changes. Please wait a minute.')),
  });
  const lists = createSharedCache({ ttlMs: 30_000, now });

  /** One page, read once for everybody; blocked people are left out per viewer. */
  const page = (name, readFilters, read, show, idOf) =>
    asyncRoute(async (req, res) => {
      const filters = {
        ...readFilters(req.query),
        cityKeys: cityKeys(req.query.city),
        sort: req.query.sort ? oneOf(String(req.query.sort), SORTS, 'sort') : '',
        words: searchWords(req.query.q),
        offset: Math.max(0, Math.min(10_000, Math.floor(Number(req.query.offset) || 0))),
      };
      const limit = parseLimit(req.query.limit, PAGE);
      const rows = await lists.get(`${name}:${JSON.stringify([filters, limit])}`, () => read({ ...filters, limit: limit + 1 }));
      const hidden = new Set(req.user && rows.length ? await store.blockedWith(req.user.sub) : []);
      res.set('Cache-Control', req.user ? 'no-store' : 'public, max-age=30');
      res.json({
        items: rows.slice(0, limit).filter((row) => !hidden.has(idOf(row))).map(show),
        nextOffset: rows.length > limit ? filters.offset + limit : null,
      });
    });

  /* -------------------------------------------------------------- people */

  router.get(
    '/community/people',
    optionalAuth,
    page(
      'people',
      (query) => ({
        role: oneOf(String(query.role || ''), PEOPLE_ROLES, 'role'),
        day: query.day ? validateInt(query.day, 'day', { min: 1, max: 7 }) : null,
      }),
      (filters) => store.listCommunityPeople(filters),
      publicPerson,
      (row) => row.user_id,
    ),
  );

  const loadPerson = async (req) => {
    const row = await store.getCommunityPerson(String(req.params.userId));
    const own = row && req.user?.sub === row.user_id;
    if (!row || !row.active || (!own && (!row.visible || row.status !== 'listed'))) {
      throw ApiError.notFound('This person is not listed any more.');
    }
    if (req.user && !own && (await store.isBlockedBetween(req.user.sub, row.user_id))) {
      throw ApiError.notFound('This person is not listed any more.');
    }
    return row;
  };

  router.get(
    '/community/people/:userId',
    optionalAuth,
    asyncRoute(async (req, res) => {
      const row = await loadPerson(req);
      res.set('Cache-Control', 'no-store');
      res.json({
        person: publicPerson(row),
        conversationId: req.user ? await store.conversationAbout('person', req.user.sub, row.user_id) : null,
      });
    }),
  );

  router.post(
    '/community/people/:userId/messages',
    requireAuth,
    ask.limiter,
    asyncRoute(async (req, res) => {
      const row = await loadPerson(req);
      const role = oneOf(String(req.body?.role || ''), row.roles, 'role');
      await ask.send(req, res, {
        aboutKey: 'person',
        about: `${role[0].toUpperCase()}${role.slice(1)} request`,
        toId: row.user_id,
        dayLimit: REQUESTS_PER_DAY,
      });
    }),
  );

  /** This person's own listings, and the jobs their matches suggest. */
  router.get(
    '/me/community',
    requireAuth,
    asyncRoute(async (req, res) => {
      const me = req.user.sub;
      const [row, work, places] = await Promise.all([
        store.getCommunityPerson(me),
        store.communityWork(me),
        store.listPlacesOf(me),
      ]);
      res.set('Cache-Control', 'no-store');
      res.json({
        person: row ? { ...publicPerson(row), visible: row.visible, status: row.status } : null,
        suggested: work
          .filter((job) => !row?.roles.includes(job.role))
          .map((job) => ({ role: job.role, matches: Number(job.matches) })),
        places: places.map(ownPlace),
      });
    }),
  );

  router.put(
    '/me/community',
    requireAuth,
    saveLimiter,
    asyncRoute(async (req, res) => {
      const body = req.body || {};
      const city = validateString(body.city, 'city', { min: 2, max: 80 });
      const me = req.user.sub;
      await store.saveCommunityPerson({
        userId: me,
        roles: listOf(body.roles, PEOPLE_ROLES, 'roles', { min: 1 }),
        city,
        cityKey: cityKey(city),
        days: listOf(body.days, [1, 2, 3, 4, 5, 6, 7], 'days'),
        times: listOf(body.times, TIMES, 'times'),
        experienceYears: validateInt(body.experienceYears, 'experienceYears', { min: 0, max: 70, optional: true }) ?? null,
        rateMatch: rupees(body.rateMatch, 'rateMatch'),
        rateDay: rupees(body.rateDay, 'rateDay'),
        about: publicText(body.about, 'about', 500),
        visible: body.visible !== false,
        at: now(),
      });
      await store.refreshCommunityStats(me);
      lists.forget('people');
      await audit(req, 'community.listed', 'user', me, { visible: body.visible !== false });
      const row = await store.getCommunityPerson(me);
      res.json({ person: { ...publicPerson(row), visible: row.visible, status: row.status } });
    }),
  );

  /* ---------------------------------------------------------- organisers */

  router.get(
    '/community/organisers',
    optionalAuth,
    page(
      'organisers',
      () => ({}),
      (filters) => store.listCommunityOrganisers(filters),
      (row) => ({
        id: row.id,
        name: row.name || '',
        username: row.username || '',
        avatarUrl: row.avatar_url || '',
        city: row.city || '',
        tournamentsOrganised: Number(row.tournaments),
        rating: row.rating == null ? null : Number(row.rating),
        reviewCount: Number(row.reviews || 0),
      }),
      (row) => row.id,
    ),
  );

  /* -------------------------------------------------------------- places */

  router.get(
    '/community/places',
    optionalAuth,
    page(
      'places',
      (query) => ({ kind: oneOf(String(query.kind || ''), PLACE_KINDS, 'kind') }),
      (filters) => store.listCommunityPlaces(filters),
      publicPlace,
      (row) => row.owner_user_id,
    ),
  );

  const loadPlace = async (req) => {
    const row = await store.getCommunityPlace(String(req.params.id));
    if (!row || !row.active || (row.status !== 'approved' && row.owner_user_id !== req.user?.sub)) {
      throw ApiError.notFound('This place is not listed any more.');
    }
    return row;
  };
  const loadOwnPlace = async (req) => {
    const row = await loadPlace(req);
    if (row.owner_user_id !== req.user.sub) throw ApiError.forbidden('Only the owner can change this place.');
    return row;
  };

  router.get(
    '/community/places/:id',
    optionalAuth,
    asyncRoute(async (req, res) => {
      const row = await loadPlace(req);
      res.set('Cache-Control', 'no-store');
      res.json({
        place: publicPlace(row),
        conversationId: req.user ? await store.conversationAbout(`place:${row.id}`, req.user.sub, row.owner_user_id) : null,
      });
    }),
  );

  router.post(
    '/community/places/:id/messages',
    requireAuth,
    ask.limiter,
    asyncRoute(async (req, res) => {
      const row = await loadPlace(req);
      await ask.send(req, res, { aboutKey: `place:${row.id}`, about: row.name, toId: row.owner_user_id, dayLimit: REQUESTS_PER_DAY });
    }),
  );

  const readPlace = (body) => {
    const city = validateString(body.city, 'city', { min: 2, max: 80 });
    const phone = body.phone ? normalizePhoneE164(body.phone, env.WHATSAPP_COUNTRY_CODE || '91') : '';
    if (phone == null) throw ApiError.validation('Enter a valid phone number', { field: 'phone' });
    const name = validateString(body.name, 'name', { min: 3, max: 80 });
    return {
      kind: oneOf(body.kind, PLACE_KINDS, 'kind'),
      name: publicText(name, 'name', 80),
      city,
      cityKey: cityKey(city),
      address: publicText(body.address, 'address', 200),
      phone,
      about: publicText(body.about, 'about', 500),
      price: rupees(body.price, 'price'),
      // An older app does not know about photos: what is saved stays.
      photoUrl: body.photoUrl === undefined ? null : pictureUrl('photoUrl')(body.photoUrl),
      at: now(),
    };
  };

  router.post(
    '/community/places',
    requireAuth,
    saveLimiter,
    asyncRoute(async (req, res) => {
      const fields = readPlace(req.body || {});
      const mine = await store.listPlacesOf(req.user.sub);
      // Sent again after a lost answer: still one place.
      const same = mine.find((row) => row.kind === fields.kind && row.city_key === fields.cityKey && row.name === fields.name);
      if (same) return res.json({ place: ownPlace(same) });
      if (mine.length >= MAX_PLACES) throw ApiError.conflict('TOO_MANY_PLACES', `You can add ${MAX_PLACES} places.`);
      const row = await store.insertCommunityPlace({ ...fields, id: newId('plc'), ownerId: req.user.sub });
      await audit(req, 'community.place_added', 'place', row.id, { kind: row.kind });
      return res.status(201).json({ place: ownPlace(row) });
    }),
  );

  router.put(
    '/community/places/:id',
    requireAuth,
    saveLimiter,
    asyncRoute(async (req, res) => {
      const old = await loadOwnPlace(req);
      const fields = readPlace(req.body || {});
      const again =
        old.status === 'rejected' ||
        ['kind', 'name', 'city', 'address', 'phone'].some((key) => fields[key] !== old[key]) ||
        // Everybody sees the photo, so an admin looks at a new one too.
        Boolean(fields.photoUrl && fields.photoUrl !== old.photo_url);
      const row = await store.updateCommunityPlace(old.id, fields, again);
      lists.forget('places');
      await audit(req, 'community.place_changed', 'place', row.id);
      res.json({ place: ownPlace(row) });
    }),
  );

  router.delete(
    '/community/places/:id',
    requireAuth,
    saveLimiter,
    asyncRoute(async (req, res) => {
      const row = await loadOwnPlace(req);
      await store.deleteCommunityPlace(row.id);
      lists.forget('places');
      await audit(req, 'community.place_removed', 'place', row.id);
      res.json({ ok: true });
    }),
  );

  /** For the admin panel: its changes show up at once. */
  return { forget: () => lists.forget() };
}
