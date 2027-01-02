import { randomBytes } from 'node:crypto';
import rateLimit from 'express-rate-limit';
import { ApiError, asyncRoute, parseLimit, pictureUrl, validateString } from './http.js';

/** "New Delhi" and "Delhi" share one list. */
export function cityKey(city) {
  const key = String(city || '').trim().toLowerCase().replace(/\s+/g, ' ');
  return key === 'new delhi' ? 'delhi' : key;
}

/** The keys of `?city=`, which may be there several times (an object, when there are many). */
export function cityKeys(value) {
  const cities = value && typeof value === 'object' ? Object.values(value) : [value];
  return [...new Set(cities.slice(0, 100).map((city) => cityKey(String(city || '').slice(0, 80))))].filter(Boolean).sort();
}

/** Same key for "Sec 9", "Sector-9" and "sector 09", so a ground is listed once. */
export function groundKey(name) {
  return String(name || '')
    .normalize('NFKC')
    .toLowerCase()
    .replace(/[^\p{L}\p{M}\p{N}]+/gu, ' ')
    .replace(/(^| )sec(?:tor)?(?= |\d|$)/g, '$1sector')
    .replace(/sector(?=\d)/g, 'sector ')
    .replace(/(^| )0+(?=\d)/g, '$1')
    .trim();
}

export function groundRow({
  name, city, pitch = '', photoUrl = '', source = 'user', lat = null, lng = null, createdBy = null, timestamp,
}) {
  return {
    id: `gr_${randomBytes(8).toString('hex')}`,
    name,
    name_key: groundKey(name),
    city,
    city_key: cityKey(city),
    pitch,
    photo_url: photoUrl,
    source,
    lat,
    lng,
    created_by: createdBy,
    created_at: timestamp,
  };
}

const publicGround = (row) => ({
  id: row.id,
  name: row.name,
  city: row.city,
  pitch: row.pitch || '',
  photoUrl: row.photo_url || '',
  matches: Number(row.match_count || 0),
});

/** Only a ground's name: no phone numbers or links, as everyone sees the list. */
export function cleanGroundName(name) {
  const text = String(name || '').trim();
  return (
    text.length >= 3 &&
    text.length <= 80 &&
    Boolean(groundKey(text)) &&
    !/\d{7,}/.test(text.replace(/[\s-]/g, '')) &&
    !/https?:|www\.|@/i.test(text)
  );
}

/** "Sector 9 Charkop, Mumbai" → name and city (the app saves venue as "ground, city"). */
export function venueParts(venue) {
  const text = String(venue || '').trim();
  const at = text.lastIndexOf(',');
  if (at < 0) return { name: text, city: '' };
  return { name: text.slice(0, at).trim(), city: text.slice(at + 1).trim() };
}

/**
 * Matches played per ground, keyed "city|ground" with the same keys as the
 * grounds list, so "Sec 9 Charkop, Mumbai" and "Sector-9 Charkop, mumbai"
 * count as one ground. Keeps the most used spelling for display.
 */
export function playedAtGrounds(rows) {
  const out = new Map();
  for (const { venue, n } of rows) {
    const { name, city } = venueParts(venue);
    const key = `${cityKey(city)}|${groundKey(name)}`;
    if (!groundKey(name)) continue;
    const count = Number(n || 0);
    const seen = out.get(key);
    if (!seen) {
      out.set(key, { count, name, city, best: count });
    } else {
      seen.count += count;
      if (count > seen.best) Object.assign(seen, { name, city, best: count });
    }
  }
  return out;
}

const PLAYED_CACHE_MS = 30_000;

export function registerGroundRoutes(router, { store, requireAuth, audit, now }) {
  const addLimiter = rateLimit({
    windowMs: 60 * 60_000,
    limit: 30,
    keyGenerator: (req) => req.user.sub,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (_req, _res, next) => next(ApiError.tooMany('Too many new grounds. Please try again later.')),
  });

  // Counting every match is one grouped query; it is shared for a short while.
  let played = null;
  const playedCounts = async () => {
    if (!store.venueMatchCounts) return new Map();
    if (played && Date.now() - played.at < PLAYED_CACHE_MS) return played.counts;
    const counts = playedAtGrounds(await store.venueMatchCounts());
    played = { at: Date.now(), counts };
    return counts;
  };

  router.get(
    '/grounds',
    asyncRoute(async (req, res) => {
      const cities = cityKeys(req.query.city);
      const words = groundKey(String(req.query.q || '').slice(0, 80)).split(' ').filter(Boolean).slice(0, 8);
      const limit = parseLimit(req.query.limit, { fallback: 60, max: 100 });
      const [rows, counts, hidden] = await Promise.all([
        store.searchGrounds({ cityKeys: cities, words, limit }),
        playedCounts(),
        store.hiddenGroundKeys ? store.hiddenGroundKeys() : [],
      ]);
      const hiddenKeys = new Set(hidden);
      const listed = new Set();
      const items = rows.map((row) => {
        const key = `${row.city_key}|${row.name_key}`;
        listed.add(key);
        return { ...publicGround(row), matches: counts.get(key)?.count ?? 0, here: cities.includes(row.city_key) };
      });
      // Grounds that matches were played at but nobody added to the list yet
      // (a well-known ground, or one typed while offline).
      for (const [key, ground] of counts) {
        if (listed.has(key) || hiddenKeys.has(key)) continue;
        const split = key.lastIndexOf('|');
        const groundCity = key.slice(0, split);
        const nameKey = key.slice(split + 1);
        if (!groundCity || !ground.count || !cleanGroundName(ground.name)) continue;
        if (!words.every((word) => nameKey.includes(word))) continue;
        if (cities.length && !cities.includes(groundCity) && !words.length) continue;
        items.push({
          id: `venue_${Buffer.from(key).toString('base64url').slice(0, 40)}`,
          name: ground.name,
          city: ground.city,
          pitch: '',
          photoUrl: '',
          matches: ground.count,
          here: cities.includes(groundCity),
        });
      }
      // The asked cities first, then the grounds with the most matches.
      items.sort(
        (a, b) =>
          Number(b.here) - Number(a.here) || b.matches - a.matches || a.name.localeCompare(b.name),
      );
      res.json({ items: items.slice(0, limit).map(({ here, ...ground }) => ground) });
    }),
  );

  router.post(
    '/grounds',
    requireAuth,
    addLimiter,
    asyncRoute(async (req, res) => {
      const name = validateString(req.body?.name, 'name', { min: 3, max: 80 }).replace(/\s+/g, ' ');
      const city = validateString(req.body?.city, 'city', { min: 2, max: 80 });
      // Everyone sees this list, so no phone numbers or links.
      if (!cleanGroundName(name)) {
        throw ApiError.validation('Enter only the name of the ground', { field: 'name' });
      }
      const photoUrl = pictureUrl('photoUrl')(req.body?.photoUrl);
      const row = groundRow({ name, city, photoUrl, createdBy: req.user.sub, timestamp: now() });
      const added = await store.insertGround(row);
      if (added) await audit(req, 'ground.added', 'ground', added.id, { city });
      const ground = added || (await store.findGround(row.city_key, row.name_key));
      res.status(added ? 201 : 200).json({ ground: publicGround(ground) });
    }),
  );
}
