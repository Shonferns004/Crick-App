import { youtubeVideoId } from './matchStreamRoutes.js';

export const DEFAULT_SUPPORT_EMAIL = 'support@acticossportsandevents.com';

/**
 * Short films of the "Go live" pages. The files are in public/guides. Another
 * film can be put in their place with a YouTube or https .mp4 link in the
 * environment: GUIDE_GO_LIVE, GUIDE_GO_LIVE_HI and so on.
 */
export const GUIDES = Object.freeze([
  { id: 'go-live', title: 'How to go live?' },
  { id: 'add-streamers', title: 'How to add live streamers?' },
  { id: 'capture-setup', title: 'How to install' },
]);

/** The number written like +919800000000, or an empty text. */
export function supportPhone(value) {
  const phone = String(value ?? '').replace(/[\s()-]/g, '');
  return /^\+[1-9]\d{7,14}$/.test(phone) ? phone : '';
}

const supportEmail = (value) => {
  const email = String(value ?? '').trim();
  return /^[^\s@?&]+@[^\s@?&]+\.[^\s@?&]+$/.test(email) ? email : DEFAULT_SUPPORT_EMAIL;
};

/** What the environment puts in the place of a guide, or null. */
function otherFilm(link) {
  const text = String(link ?? '').trim();
  if (!text) return null;
  const youtubeId = youtubeVideoId(text);
  if (youtubeId) return { youtubeId };
  return /^https:\/\/[^\s"'<>]+\.mp4$/i.test(text) ? { url: text } : null;
}

/** Small things the app asks for once: how to reach support, and guides. */
export function registerAppInfoRoutes(router, { env, publicBase }) {
  router.get('/support', (_req, res) => {
    res.set('Cache-Control', 'public, max-age=300');
    res.json({ email: supportEmail(env.SUPPORT_EMAIL), phone: supportPhone(env.SUPPORT_PHONE) });
  });

  router.get('/guides', (_req, res) => {
    const film = (id, language) =>
      otherFilm(env[`GUIDE_${id.replace(/-/g, '_').toUpperCase()}${language === 'hi' ? '_HI' : ''}`]) ?? {
        url: `${publicBase}/guides/${id}-${language}.mp4`,
      };
    res.set('Cache-Control', 'public, max-age=300');
    res.json({
      items: GUIDES.map(({ id, title }) => ({
        id,
        title,
        posterUrl: `${publicBase}/guides/${id}.webp`,
        en: film(id, 'en'),
        hi: film(id, 'hi'),
      })),
    });
  });
}
