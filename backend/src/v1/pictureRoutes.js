import { randomBytes } from 'node:crypto';
import rateLimit from 'express-rate-limit';
import { ApiError, asyncRoute } from './http.js';
import { MAX_PHOTO_BYTES, PHOTO_TYPES } from './mediaStorage.js';

const HOUR = 60 * 60 * 1000;
export const PICTURES_PER_HOUR = 40;
/** Upload links work for two hours; what never arrived is removed later. */
const UNFINISHED_AFTER = 6 * HOUR;

/** What a person can upload. */
const KINDS = new Set(['banner', 'logo', 'avatar', 'cover', 'story']);

/** Ready-made banners and logos: photographs in public/designs, see PHOTO_CREDITS.md. */
export const DESIGNS = Object.freeze({
  banner: [
    ['floodlights', 'Floodlights'],
    ['evening-stadium', 'Evening stadium'],
    ['sunset-ground', 'Sunset ground'],
    ['mountain-ground', 'Mountain ground'],
    ['stumps', 'Stumps'],
    ['pitch', 'Pitch'],
    ['red-ball', 'Red ball'],
    ['batter', 'Batter'],
  ],
  logo: [
    ['lion', 'Lion'],
    ['tiger', 'Tiger'],
    ['eagle', 'Eagle'],
    ['trophy', 'Trophy'],
    ['red-ball', 'Red ball'],
    ['leather-ball', 'Leather ball'],
    ['ball-in-hand', 'Ball in hand'],
    ['stumps', 'Stumps'],
  ],
});

/**
 * Banners and logos of tournaments and teams, profile photos, covers and
 * photos for a story: a list of ready-made ones, and uploads. Like the gallery, the phone sends the file straight to storage and
 * the server checks it before its address is used.
 */
export function registerPictureRoutes(router, { store, storage, publicBase, requireAuth, audit, now, logger = console }) {
  const limiter = rateLimit({
    windowMs: 60_000,
    limit: 60,
    keyGenerator: (req) => req.user.sub,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (_req, _res, next) => next(ApiError.tooMany('Too many pictures. Please wait a minute.')),
  });
  const needStorage = () => {
    if (!storage) throw ApiError.unavailable('Uploading is not set up on this server yet. Please select one from the gallery.');
  };
  const busy = (what) => (err) => {
    logger.error?.(`[pictures] ${what}:`, err.message);
    throw ApiError.unavailable('Photo storage is not answering. Please try again.');
  };

  router.get('/designs', (_req, res) => {
    const list = (kind) =>
      DESIGNS[kind].map(([id, name]) => ({ id, name, url: `${publicBase}/designs/${kind}-${id}.webp` }));
    res.set('Cache-Control', 'public, max-age=300');
    res.json({ banners: list('banner'), logos: list('logo'), canUpload: Boolean(storage) });
  });

  router.post(
    '/pictures',
    requireAuth,
    limiter,
    asyncRoute(async (req, res) => {
      needStorage();
      const kind = String(req.body?.kind || '');
      if (!KINDS.has(kind)) throw ApiError.validation('kind must be banner, logo, avatar, cover or story', { field: 'kind' });
      const mime = String(req.body?.mime || '').toLowerCase();
      if (!Object.hasOwn(PHOTO_TYPES, mime)) {
        throw ApiError.validation('Only JPEG, PNG and WebP pictures can be used.', { field: 'mime' });
      }
      const bytes = Number(req.body?.bytes);
      if (!(bytes > 0)) throw ApiError.validation('bytes is required', { field: 'bytes' });
      if (bytes > MAX_PHOTO_BYTES) throw ApiError.validation('A picture can be up to 5 MB.', { field: 'bytes' });
      const at = now();
      if ((await store.countPicturesSince(req.user.sub, at - HOUR)) >= PICTURES_PER_HOUR) {
        throw ApiError.tooMany('You have added many pictures. Please try again in an hour.');
      }
      const id = `pic_${randomBytes(12).toString('hex')}`;
      const row = await store.insertPicture({
        id,
        owner_user_id: req.user.sub,
        kind,
        path: `pictures/${id}.${PHOTO_TYPES[mime]}`,
        mime,
        created_at: at,
      });
      const uploadUrl = await storage.uploadUrl(row.path).catch(busy('no upload link'));
      res.status(201).json({ id, uploadUrl });
    }),
  );

  /** The file is sent: it is checked, and then its address is given out. */
  router.post(
    '/pictures/:id/complete',
    requireAuth,
    limiter,
    asyncRoute(async (req, res) => {
      needStorage();
      const row = await store.getPicture(String(req.params.id));
      if (!row || row.owner_user_id !== req.user.sub) throw ApiError.notFound('Picture not found');
      if (row.status !== 'ready') {
        const file = await storage.inspect(row.path).catch(busy('could not check a picture'));
        if (!file) throw ApiError.conflict('UPLOAD_MISSING', 'The picture has not arrived. Please try again.');
        if (file.type !== row.mime || file.bytes > MAX_PHOTO_BYTES) {
          throw ApiError.validation('This file is not a picture that can be shown.', { field: 'file' });
        }
        await store.setPictureReady(row.id);
        await audit(req, 'picture.added', 'picture', row.id, { kind: row.kind });
      }
      res.json({ url: storage.publicUrl(row.path) });
    }),
  );

  /** Removes uploads that never finished. */
  async function cleanUp() {
    if (!storage) return 0;
    const rows = await store.listUnfinishedPictures(now() - UNFINISHED_AFTER, 100);
    if (!rows.length) return 0;
    await storage.remove(rows.map((row) => row.path));
    await store.removePictures(rows.map((row) => row.id));
    return rows.length;
  }

  return { cleanUp };
}
