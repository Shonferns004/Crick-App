import { randomBytes } from 'node:crypto';
import rateLimit from 'express-rate-limit';
import { ApiError, asyncRoute, decodeCursor, encodeCursor, parseLimit, validateInt, validateString } from './http.js';
import { MAX_PHOTO_BYTES, PHOTO_TYPES } from './mediaStorage.js';
import { createSharedCache } from './sharedCache.js';
import { hasTournamentPermission, resolveTournamentAccess } from './tournamentAccess.js';

const HOUR = 60 * 60 * 1000;
export const PHOTOS_PER_TOURNAMENT = 500;
export const PHOTOS_PER_HOUR = 200;
/** Upload links work for two hours; anything not finished long after is removed. */
const UNFINISHED_AFTER = 6 * HOUR;

const newId = (prefix) => `${prefix}_${randomBytes(10).toString('hex')}`;

/**
 * A tournament's photo gallery. The phone makes each photo small, asks for
 * upload links, sends the files straight to storage and then reports them
 * done; the server checks each file before it is shown.
 */
export function registerMediaRoutes(router, { store, storage, requireAuth, optionalAuth, audit, now, logger = console }) {
  const lists = createSharedCache({ ttlMs: 30_000, now });
  const forget = (tournamentId) => lists.forget(`${tournamentId} `);

  const limiter = rateLimit({
    windowMs: 60_000,
    limit: 120,
    keyGenerator: (req) => req.user.sub,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (_req, _res, next) => next(ApiError.tooMany('Too many photo changes. Please wait a minute.')),
  });

  const publicMedia = (row) => ({
    id: row.id,
    url: storage?.publicUrl(row.path) || '',
    thumbUrl: storage?.publicUrl(row.thumb_path) || '',
    width: Number(row.width),
    height: Number(row.height),
    caption: row.caption || '',
    addedBy: row.added_by_name || '',
    createdAt: Number(row.created_at),
  });

  const loadTournament = async (req) => {
    const row = await store.getTournament(String(req.params.id));
    if (!row) throw ApiError.notFound('Tournament not found');
    return row;
  };
  const mayManage = async (user, tournament) =>
    hasTournamentPermission(await resolveTournamentAccess({ store, user, tournament }), 'manage_gallery');
  const loadForChange = async (req) => {
    const tournament = await loadTournament(req);
    if (!(await mayManage(req.user, tournament))) {
      throw ApiError.forbidden('Only the organiser and people with gallery access can change these photos.');
    }
    return tournament;
  };
  const loadMedia = async (req) => {
    const media = await store.getMedia(String(req.params.mediaId));
    if (!media || media.tournament_id !== String(req.params.id)) throw ApiError.notFound('Photo not found');
    return media;
  };

  router.get(
    '/tournaments/:id/media',
    optionalAuth,
    asyncRoute(async (req, res) => {
      const id = String(req.params.id);
      const limit = parseLimit(req.query.limit, { fallback: 30, max: 60 });
      const raw = decodeCursor(req.query.cursor);
      const after = Array.isArray(raw) && Number.isFinite(raw[0]) && typeof raw[1] === 'string' ? raw : null;
      // Who may add photos depends on the person, the photos do not.
      const [tournament, page] = await Promise.all([
        lists.get(`${id} tournament`, () => store.getTournament(id)),
        lists.get(`${id} ${JSON.stringify([limit, after])}`, async () => {
          const rows = await store.listMedia({ tournamentId: id, after, limit: limit + 1 });
          const items = rows.slice(0, limit);
          const last = items.at(-1);
          return {
            items: items.map(publicMedia),
            nextCursor: rows.length > limit ? encodeCursor([Number(last.created_at), last.id]) : null,
          };
        }),
      ]);
      const canEdit = req.user && tournament && !after ? await mayManage(req.user, tournament) : false;
      if (!tournament || ((tournament.state || 'published') === 'draft' && !canEdit)) {
        throw ApiError.notFound('Tournament not found');
      }
      res.set('Cache-Control', req.user ? 'no-store' : 'public, max-age=30');
      res.json({ ...page, canEdit: canEdit && Boolean(storage) });
    }),
  );

  const readFile = (file, index) => {
    const where = (field) => `files[${index}].${field}`;
    if (!file || typeof file !== 'object') throw ApiError.validation('Invalid photo', { field: `files[${index}]` });
    const clientId = String(file.clientId || '');
    if (!/^[A-Za-z0-9_-]{8,64}$/.test(clientId)) throw ApiError.validation('clientId is not valid', { field: where('clientId') });
    const mime = String(file.mime || '').toLowerCase();
    if (!PHOTO_TYPES[mime]) throw ApiError.validation('Only JPEG, PNG and WebP photos can be added.', { field: where('mime') });
    const bytes = Number(file.bytes);
    if (!(bytes > 0)) throw ApiError.validation('bytes is required', { field: where('bytes') });
    if (bytes > MAX_PHOTO_BYTES) throw ApiError.validation('A photo can be up to 5 MB.', { field: where('bytes') });
    return {
      clientId,
      mime,
      width: validateInt(file.width, where('width'), { min: 1, max: 20_000 }),
      height: validateInt(file.height, where('height'), { min: 1, max: 20_000 }),
      caption: file.caption ? validateString(String(file.caption), where('caption'), { min: 1, max: 140 }) : '',
    };
  };

  /** Links to send up to ten photos to. Asking again with the same client ids gives links for the same photos. */
  router.post(
    '/tournaments/:id/media/uploads',
    requireAuth,
    limiter,
    asyncRoute(async (req, res) => {
      if (!storage) throw ApiError.unavailable('Photos are not set up on this server yet.');
      const files = req.body?.files;
      if (!Array.isArray(files) || !files.length || files.length > 10) {
        throw ApiError.validation('Send 1 to 10 photos at a time', { field: 'files' });
      }
      const wanted = files.map(readFile);
      if (new Set(wanted.map((f) => f.clientId)).size !== wanted.length) {
        throw ApiError.validation('Each photo needs its own clientId', { field: 'files' });
      }
      const tournament = await loadForChange(req);
      const at = now();
      const count = await store.countMedia(tournament.id, req.user.sub, at - HOUR);
      if (count.total + wanted.length > PHOTOS_PER_TOURNAMENT) {
        throw ApiError.conflict('GALLERY_FULL', `A gallery holds up to ${PHOTOS_PER_TOURNAMENT} photos.`);
      }
      if (count.recent + wanted.length > PHOTOS_PER_HOUR) {
        throw ApiError.tooMany('You have added many photos. Please try again in an hour.');
      }
      const rows = await store.insertMedia(
        tournament.id,
        wanted.map((f, i) => {
          const id = newId('pho');
          const path = `${tournament.id}/${id}`;
          return {
            id,
            path: `${path}.${PHOTO_TYPES[f.mime]}`,
            thumb_path: `${path}_t.${PHOTO_TYPES[f.mime]}`,
            mime: f.mime,
            width: f.width,
            height: f.height,
            caption: f.caption,
            added_by: req.user.sub,
            client_id: f.clientId,
            // Keeps the order they were chosen in.
            at: at + i,
          };
        }),
      );
      const items = await Promise.all(
        rows.map(async (row) => {
          const item = { id: row.id, clientId: row.client_id, status: row.status };
          if (row.status !== 'pending') return item;
          const [uploadUrl, thumbUploadUrl] = await Promise.all([storage.uploadUrl(row.path), storage.uploadUrl(row.thumb_path)]);
          return { ...item, uploadUrl, thumbUploadUrl };
        }),
      ).catch((err) => {
        logger.error?.('[gallery] no upload link:', err.message);
        throw ApiError.unavailable('Photo storage is not answering. Please try again.');
      });
      res.status(201).json({ items });
    }),
  );

  /** The files are sent: they are checked, and then the photo is shown. */
  router.post(
    '/tournaments/:id/media/:mediaId/complete',
    requireAuth,
    limiter,
    asyncRoute(async (req, res) => {
      if (!storage) throw ApiError.unavailable('Photos are not set up on this server yet.');
      const media = await loadMedia(req);
      if (media.added_by !== req.user.sub) await loadForChange(req);
      if (media.status === 'deleting') throw ApiError.notFound('Photo not found');
      if (media.status === 'ready') return res.json({ photo: publicMedia(media) });
      let files;
      try {
        files = await Promise.all([storage.inspect(media.path), storage.inspect(media.thumb_path)]);
      } catch (err) {
        logger.error?.('[gallery] could not check a photo:', err.message);
        throw ApiError.unavailable('Photo storage is not answering. Please try again.');
      }
      if (files.some((file) => !file)) throw ApiError.conflict('UPLOAD_MISSING', 'The photo has not arrived. Please try again.');
      if (files.some((file) => file.type !== media.mime || file.bytes > MAX_PHOTO_BYTES)) {
        await store.setMediaDeleting(media.id, now());
        throw ApiError.validation('This file is not a photo that can be shown.', { field: 'file' });
      }
      const ready = (await store.setMediaReady(media.id, files[0].bytes, now())) || (await store.getMedia(media.id));
      forget(media.tournament_id);
      await audit(req, 'media.added', 'tournament', media.tournament_id, { mediaId: media.id });
      return res.json({ photo: publicMedia(ready) });
    }),
  );

  router.delete(
    '/tournaments/:id/media/:mediaId',
    requireAuth,
    limiter,
    asyncRoute(async (req, res) => {
      await loadForChange(req);
      const media = await loadMedia(req);
      if (media.status !== 'deleting') {
        await store.setMediaDeleting(media.id, now());
        forget(media.tournament_id);
        await audit(req, 'media.deleted', 'tournament', media.tournament_id, { mediaId: media.id });
      }
      cleanUp().catch((err) => logger.warn?.(`[gallery] cleaning up later: ${err.message}`));
      res.json({ ok: true });
    }),
  );

  router.post(
    '/tournaments/:id/media/:mediaId/report',
    requireAuth,
    limiter,
    asyncRoute(async (req, res) => {
      const media = await loadMedia(req);
      if (media.status !== 'ready') throw ApiError.notFound('Photo not found');
      const reason = validateString(req.body?.reason, 'reason', { min: 3, max: 300 });
      const report = await store.saveReport({
        id: newId('rep'),
        entityType: 'media',
        entityId: media.id,
        reporterId: req.user.sub,
        reason,
        context: {
          url: storage?.publicUrl(media.path) || '',
          thumbUrl: storage?.publicUrl(media.thumb_path) || '',
          caption: media.caption,
          tournamentId: media.tournament_id,
        },
        at: now(),
      });
      if (report) await audit(req, 'content.reported', 'media', media.id, { reportId: report.id });
      res.status(report ? 201 : 200).json({ ok: true });
    }),
  );

  /** Removes the files of deleted photos and of uploads that never finished. */
  let cleaning = null;
  function cleanUp() {
    if (!storage) return Promise.resolve(0);
    cleaning ??= (async () => {
      let removed = 0;
      for (;;) {
        const rows = await store.mediaToRemove({ pendingBefore: now() - UNFINISHED_AFTER, limit: 50, at: now() });
        if (!rows.length) return removed;
        await storage.remove(rows.flatMap((row) => [row.path, row.thumb_path]));
        await store.removeMediaRows(rows.map((row) => row.id));
        removed += rows.length;
      }
    })().finally(() => {
      cleaning = null;
    });
    return cleaning;
  }

  return { cleanUp, forget };
}
