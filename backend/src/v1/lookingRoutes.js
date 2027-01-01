import rateLimit from 'express-rate-limit';
import { publicText } from './directoryRoutes.js';
import { cityKey } from './grounds.js';
import { ApiError, asyncRoute, validateInt, validateString } from './http.js';

/** What somebody can look for, and how a chat about it is called. */
export const LOOKING = {
  match: 'Looking for a match',
  team: 'Looking for a team',
  players: 'Looking for a player',
  tournament: 'Looking for a tournament',
  tournament_teams: 'Teams for a tournament',
  ground: 'Looking for a ground',
  umpire: 'Looking for an umpire',
  scorer: 'Looking for a scorer',
  commentator: 'Looking for a commentator',
  streamer: 'Looking for a live streamer',
};

const DAY = 24 * 60 * 60 * 1000;
/** Posts without a date are shown this long. */
const OPEN_FOR = 30 * DAY;
/** Open posts one person may have. */
export const MAX_OPEN = 10;
/** New people one account may write to, and numbers it may see, in 24 hours. */
const PER_DAY = 20;

const TEXTS = { team: 60, groundName: 80, tournamentName: 80, prize: 60, style: 40 };
const CHOICES = {
  ball: ['leather', 'tennis', 'other'],
  ground: ['open', 'box', 'turf', 'indoor'],
  days: ['weekends', 'weekdays', 'all'],
  format: ['league', 'knockout', 'league_knockout'],
  timings: ['day', 'night', 'day_night'],
  role: ['batter', 'bowler', 'all_rounder', 'keeper'],
  purpose: ['match', 'tournament'],
};
const NUMBERS = { totalTeams: 256, neededTeams: 256, overs: 999 };

/** The end of a day in India, or NaN when there is no such day. */
function endOfDay(date) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) return NaN;
  const noon = new Date(`${date}T12:00:00Z`);
  return !Number.isNaN(noon.getTime()) && noon.toISOString().startsWith(date) ? Date.parse(`${date}T23:59:59+05:30`) : NaN;
}

/** The fields of a "Looking for" post, checked one by one; others are left out. */
export function readLooking(body, at) {
  const given = body.details;
  if (given == null) return {};
  if (typeof given !== 'object' || Array.isArray(given)) throw ApiError.validation('details is not valid', { field: 'details' });
  const details = {};
  for (const [field, max] of Object.entries(TEXTS)) {
    const text = publicText(given[field], field, max);
    if (text) details[field] = text;
  }
  for (const [field, allowed] of Object.entries(CHOICES)) {
    const value = given[field];
    if (value == null || value === '') continue;
    if (!allowed.includes(value)) throw ApiError.validation(`${field} is not valid`, { field });
    details[field] = value;
  }
  for (const [field, max] of Object.entries(NUMBERS)) {
    const value = validateInt(given[field], field, { min: 1, max, optional: true });
    if (value !== undefined) details[field] = value;
  }
  let openUntil = at + OPEN_FOR;
  if (given.date) {
    openUntil = endOfDay(String(given.date));
    if (Number.isNaN(openUntil) || openUntil < at || openUntil > at + 370 * DAY) {
      throw ApiError.validation('Choose a date from today on.', { field: 'date' });
    }
    details.date = String(given.date);
  }
  if (given.time) {
    if (!/^([01]\d|2[0-3]):[0-5]\d$/.test(String(given.time))) throw ApiError.validation('time is not valid', { field: 'time' });
    details.time = String(given.time);
  }
  if (given.tournamentId) details.tournamentId = validateString(String(given.tournamentId), 'tournamentId', { max: 80 });
  const contact = body.contact == null ? 'message' : body.contact;
  if (!['message', 'whatsapp'].includes(contact)) throw ApiError.validation('contact is not valid', { field: 'contact' });
  const city = publicText(body.city, 'city', 60);
  return { details, contact, city, city_key: cityKey(city), open_until: openUntil };
}

/**
 * Answering a "Looking for" post: a request in the app ([ask] in
 * messageRoutes.js), or the WhatsApp number of an author who agreed to show it.
 */
export function registerLookingRoutes(router, { store, ask, requireAuth, audit, now }) {
  const numbers = rateLimit({
    windowMs: DAY,
    limit: PER_DAY,
    keyGenerator: (req) => req.user.sub,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (_req, _res, next) => next(ApiError.tooMany('You have contacted many people today. Please try again tomorrow.')),
  });

  const load = async (req) => {
    const post = await store.getPost(String(req.params.id));
    const over = post?.open_until != null && Number(post.open_until) < now();
    const author = post?.user_id ? await store.findUserById(post.user_id) : null;
    if (
      !post || post.kind !== 'looking' || Number(post.hidden) === 1 || over ||
      !author || author.deleted_at || author.suspended_at ||
      (author.id !== req.user.sub && (await store.isBlockedBetween(req.user.sub, author.id)))
    ) {
      throw ApiError.notFound('This post is not open any more.');
    }
    return { post, author };
  };

  router.post(
    '/posts/:id/messages',
    requireAuth,
    ask.limiter,
    asyncRoute(async (req, res) => {
      const { post } = await load(req);
      await ask.send(req, res, {
        aboutKey: `post:${post.id}`,
        about: LOOKING[post.tag] || 'Looking for',
        toId: post.user_id,
        dayLimit: PER_DAY,
      });
    }),
  );

  router.post(
    '/posts/:id/contact',
    requireAuth,
    numbers,
    asyncRoute(async (req, res) => {
      const { post, author } = await load(req);
      if (author.id === req.user.sub) throw ApiError.conflict('OWN_LISTING', 'This is your own post.');
      if (post.contact !== 'whatsapp' || !author.phone_e164) {
        throw ApiError.conflict('NO_NUMBER', 'This person does not show a number. Send a message instead.');
      }
      await audit(req, 'post.contact_shown', 'post', post.id);
      res.set('Cache-Control', 'no-store');
      res.json({ phone: author.phone_e164 });
    }),
  );
}
