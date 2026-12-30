import { createClient } from '@supabase/supabase-js';

export const BUCKET = 'tournament-media';
export const MAX_PHOTO_BYTES = 5 * 1024 * 1024;
export const PHOTO_TYPES = Object.freeze({ 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp' });

/** The picture type a file really has, from its first bytes; null when it is not a picture. */
export function pictureType(head) {
  const at = (start, ...bytes) => bytes.every((byte, i) => head[start + i] === byte);
  if (at(0, 0xff, 0xd8, 0xff)) return 'image/jpeg';
  if (at(0, 0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a)) return 'image/png';
  if (at(0, 0x52, 0x49, 0x46, 0x46) && at(8, 0x57, 0x45, 0x42, 0x50)) return 'image/webp';
  return null;
}

/**
 * Photos in Supabase Storage. Anyone may look at a photo whose address they
 * have; only this server (service key) can give an upload link or delete. The
 * bucket itself refuses other file types and files over 5 MB.
 *
 * Null when the server has no Supabase keys.
 */
export function createMediaStorage({ env = process.env, fetchImpl = globalThis.fetch, logger = console } = {}) {
  const url = String(env.SUPABASE_URL || '').replace(/\/+$/, '');
  const key = env.SUPABASE_SERVICE_ROLE_KEY;
  if (!url || !key) return null;
  // Storage that hangs must not keep requests open.
  const fetchWithin = (input, init = {}) => fetchImpl(input, { ...init, signal: init.signal ?? AbortSignal.timeout(10_000) });
  const storage = createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { fetch: fetchWithin },
  }).storage;
  const bucket = storage.from(BUCKET);
  const ask = async (what) => {
    const { data, error } = await what;
    if (error) throw error;
    return data;
  };

  let ready = null;
  /** Makes the bucket the first time, and puts its limits right if they differ. */
  const prepare = () => {
    ready ??= (async () => {
      const wanted = { public: true, fileSizeLimit: MAX_PHOTO_BYTES, allowedMimeTypes: Object.keys(PHOTO_TYPES) };
      const { data: found, error } = await storage.getBucket(BUCKET);
      if (error && !/not found/i.test(error.message)) throw error;
      if (!found) {
        const { error: failed } = await storage.createBucket(BUCKET, wanted);
        // Another server may have made it a moment ago.
        if (failed && !/exist/i.test(failed.message)) throw failed;
        logger.log?.(`[gallery] made the storage bucket ${BUCKET}`);
      } else if (
        !found.public ||
        Number(found.file_size_limit) !== wanted.fileSizeLimit ||
        [...(found.allowed_mime_types || [])].sort().join() !== [...wanted.allowedMimeTypes].sort().join()
      ) {
        await ask(storage.updateBucket(BUCKET, wanted));
      }
    })().catch((err) => {
      ready = null;
      throw err;
    });
    return ready;
  };

  return {
    prepare,
    publicUrl: (path) => `${url}/storage/v1/object/public/${BUCKET}/${path}`,

    /** A link the phone may send this one file to; it works for two hours. */
    async uploadUrl(path) {
      await prepare();
      return (await ask(bucket.createSignedUploadUrl(path, { upsert: true }))).signedUrl;
    },

    /** Size and real type of an uploaded file; null when it is not there. */
    async inspect(path) {
      const res = await fetchWithin(`${url}/storage/v1/object/${BUCKET}/${path}`, {
        headers: { authorization: `Bearer ${key}`, apikey: key, range: 'bytes=0-15' },
      });
      if (res.status === 400 || res.status === 404) {
        await res.body?.cancel();
        return null;
      }
      if (!res.ok) throw new Error(`Storage answered ${res.status}`);
      const reader = res.body.getReader();
      const { value } = await reader.read();
      await reader.cancel().catch(() => {});
      const total = /\/(\d+)$/.exec(res.headers.get('content-range') || '')?.[1] ?? res.headers.get('content-length');
      return { bytes: Number(total || 0), type: pictureType(value || []) };
    },

    remove: (paths) => ask(bucket.remove(paths)),
  };
}
