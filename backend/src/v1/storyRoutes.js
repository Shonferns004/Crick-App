import { randomBytes } from 'node:crypto';
import rateLimit from 'express-rate-limit';
import { publicText } from './directoryRoutes.js';
import { ApiError, asyncRoute, validateInt, validateString } from './http.js';
import { yearInnings, yearSpan, yearToShow } from './yearInnings.js';

const HOUR = 60 * 60 * 1000;
const OPEN_FOR = 24 * HOUR;
/** Photos one person may have in their story at the same time. */
export const MAX_STORIES = 10;
const CAPTION = 140;
/** Nobody's cricket is in here before this. */
const FIRST_YEAR = 2020;

const newId = (prefix) => `${prefix}_${randomBytes(10).toString('hex')}`;

/**
 * Stories on Home: a photo or the innings of the year, open for 24 hours to
 * the people who follow somebody. Answers go to the chat ([ask] in
 * messageRoutes.js), and the numbers of an innings story are always counted
 * here, never taken from the phone.
 */
export function registerStoryRoutes(router, { store, storage, ask, requireAuth, audit, now, logger = console }) {
  const limited = (limit, text) =>
    rateLimit({
      windowMs: 60_000,
      limit,
      keyGenerator: (req) => req.user.sub,
      standardHeaders: 'draft-7',
      legacyHeaders: false,
      handler: (_req, _res, next) => next(ApiError.tooMany(text)),
    });
  const looking = limited(240, 'Too many requests. Please wait a minute.');
  const changing = limited(30, 'Too many changes. Please wait a minute.');

  const shown = (row, me) => ({
    id: row.id,
    kind: row.kind,
    createdAt: Number(row.created_at),
    expiresAt: Number(row.expires_at),
    caption: row.caption || '',
    pictureUrl: row.path && storage ? storage.publicUrl(row.path) : '',
    year: row.year ?? null,
    cards: row.cards ?? [],
    seen: row.user_id === me || row.seen_at != null,
    liked: row.liked_at != null,
    ...(row.user_id === me ? { views: Number(row.views || 0), likes: Number(row.likes || 0) } : {}),
  });

  const load = async (req) => {
    const row = await store.getStory(String(req.params.id), req.user.sub, now());
    if (!row) throw ApiError.notFound('This story is not there any more.');
    return row;
  };
  const loadTheirs = async (req) => {
    const row = await load(req);
    if (row.user_id === req.user.sub) throw ApiError.conflict('OWN_STORY', 'This is your own story.');
    return row;
  };

  /** The cards of one year, or an empty list. */
  async function innings(userId, year) {
    const playerIds = await store.listPlayerIdsOfUser(userId);
    const matches = playerIds.length ? await store.listFinishedMatchesOf(playerIds, ...yearSpan(year)) : [];
    if (!matches.length) return { year, matches: 0, cards: [] };
    const ids = matches.map((match) => match.id);
    const [sides, events, squads] = await Promise.all([
      store.listInningsTotals(ids),
      store.listBallsOf(playerIds, ids),
      store.listSquadsOfMatches(ids),
    ]);
    return { year, ...yearInnings({ playerIds, matches, innings: sides, events, squads }) };
  }
  const askedYear = (value) => {
    const last = new Date(now() + 24 * HOUR).getUTCFullYear();
    return validateInt(value, 'year', { min: FIRST_YEAR, max: last, optional: true });
  };
  /** Without a year: the one people look back on, or the new one when that was empty. */
  async function inningsToShow(userId, asked) {
    const year = asked ?? yearToShow(now());
    const found = await innings(userId, year);
    const next = yearToShow(now() + 60 * 24 * HOUR);
    return found.cards.length || asked || next === year ? found : innings(userId, next);
  }

  router.get(
    '/stories',
    requireAuth,
    looking,
    asyncRoute(async (req, res) => {
      const me = req.user.sub;
      const rows = await store.listStories(me, now());
      const people = new Map();
      for (const row of rows) {
        if (!people.has(row.user_id)) {
          people.set(row.user_id, {
            id: row.user_id,
            name: row.name || '',
            username: row.username || '',
            avatarUrl: row.avatar_url || '',
            me: row.user_id === me,
            stories: [],
          });
        }
        // The newest person comes first, but a story is read from its start.
        people.get(row.user_id).stories.unshift(shown(row, me));
      }
      const list = [...people.values()];
      const rank = (p) => (p.me ? 0 : p.stories.some((s) => !s.seen) ? 1 : 2);
      res.set('Cache-Control', 'no-store');
      res.json({ people: list.sort((a, b) => rank(a) - rank(b)), canUpload: Boolean(storage) });
    }),
  );

  /** What sharing "My innings" would show; only the person sees it here. */
  router.get(
    '/me/innings',
    requireAuth,
    changing,
    asyncRoute(async (req, res) => {
      res.set('Cache-Control', 'no-store');
      res.json(await inningsToShow(req.user.sub, askedYear(req.query.year)));
    }),
  );

  router.post(
    '/stories',
    requireAuth,
    changing,
    asyncRoute(async (req, res) => {
      const me = req.user.sub;
      const at = now();
      const kind = String(req.body?.kind || '');
      const row = { id: newId('sty'), user_id: me, kind, created_at: at, expires_at: at + OPEN_FOR };
      if (kind === 'photo') {
        if (!storage) throw ApiError.unavailable('Photos are not set up on this server yet.');
        if ((await store.countPhotoStories(me, at)) >= MAX_STORIES) {
          throw ApiError.conflict('TOO_MANY_STORIES', `You can have ${MAX_STORIES} photos in your story. Delete one first.`);
        }
        row.caption = publicText(req.body?.caption, 'caption', CAPTION) || '';
        row.picture_id = validateString(String(req.body?.pictureId ?? ''), 'pictureId', { min: 1, max: 80 });
        const picture = await store.getPicture(row.picture_id);
        if (!picture || picture.owner_user_id !== me || picture.kind !== 'story' || picture.status !== 'ready') {
          throw ApiError.validation('The photo has not arrived. Please try again.', { field: 'pictureId' });
        }
      } else if (kind === 'innings') {
        const found = await inningsToShow(me, askedYear(req.body?.year));
        if (!found.cards.length) {
          throw ApiError.conflict('NO_INNINGS', `There are no finished matches of yours in ${found.year} yet.`);
        }
        Object.assign(row, { year: found.year, cards: found.cards });
      } else {
        throw ApiError.validation('kind must be photo or innings', { field: 'kind' });
      }
      if (kind === 'innings') await store.removeInningsStories(me);
      if (!(await store.insertStory(row))) throw ApiError.conflict('ALREADY_SHARED', 'This photo is in your story already.');
      await audit(req, 'story.shared', 'story', row.id, { kind });
      res.status(201).json({ story: shown(await store.getStory(row.id, me, at), me) });
    }),
  );

  router.delete(
    '/stories/:id',
    requireAuth,
    changing,
    asyncRoute(async (req, res) => {
      const row = await load(req);
      if (row.user_id !== req.user.sub) throw ApiError.forbidden('Only the person who shared a story can delete it.');
      await store.endStory(row.id, now());
      await audit(req, 'story.deleted', 'story', row.id);
      res.json({ ok: true });
    }),
  );

  router.post(
    '/stories/:id/seen',
    requireAuth,
    looking,
    asyncRoute(async (req, res) => {
      const row = await load(req);
      if (row.user_id !== req.user.sub) await store.markStorySeen(row.id, req.user.sub, now());
      res.json({ ok: true });
    }),
  );

  const like = (liked) =>
    asyncRoute(async (req, res) => {
      const row = await loadTheirs(req);
      await store.setStoryLike(row.id, req.user.sub, liked ? now() : null, now());
      res.json({ liked });
    });
  router.put('/stories/:id/like', requireAuth, looking, like(true));
  router.delete('/stories/:id/like', requireAuth, looking, like(false));

  /** An answer: in the chat the two have already, or as a request. */
  router.post(
    '/stories/:id/messages',
    requireAuth,
    ask.limiter,
    asyncRoute(async (req, res) => {
      const row = await loadTheirs(req);
      const chat = await store.chatBetween(req.user.sub, row.user_id);
      if (chat) return ask.reply(req, res, chat, 'Story: ');
      return ask.send(req, res, { aboutKey: 'story', about: 'Story', toId: row.user_id });
    }),
  );

  router.post(
    '/stories/:id/report',
    requireAuth,
    changing,
    asyncRoute(async (req, res) => {
      const row = await loadTheirs(req);
      const report = await store.saveReport({
        id: newId('rep'),
        entityType: 'story',
        entityId: row.id,
        reporterId: req.user.sub,
        reason: validateString(req.body?.reason, 'reason', { min: 3, max: 300 }),
        // What the reporter saw; the story itself is gone after a day.
        context: {
          reportedUserId: row.user_id,
          reportedName: row.name,
          caption: row.caption || (row.kind === 'innings' ? `Cricket year ${row.year}` : ''),
          url: row.path && storage ? storage.publicUrl(row.path) : '',
        },
        at: now(),
      });
      if (report) await audit(req, 'content.reported', 'story', row.id, { reportId: report.id });
      res.status(report ? 201 : 200).json({ ok: true });
    }),
  );

  /** Removes stories that are over and the photos no story shows any more. */
  async function cleanUp() {
    await store.removeStoriesEndedBefore(now());
    if (!storage) return 0;
    const rows = await store.listLeftStoryPictures(now() - HOUR, 100);
    if (!rows.length) return 0;
    try {
      await storage.remove(rows.map((row) => row.path));
    } catch (err) {
      logger.warn?.(`[stories] could not remove old photos: ${err.message}`);
      return 0;
    }
    await store.removePictures(rows.map((row) => row.id));
    return rows.length;
  }

  return { cleanUp };
}
