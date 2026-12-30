import { randomBytes } from 'node:crypto';
import { ApiError, asyncRoute, validateInt, validateString } from './http.js';
import { matchAccess } from './matchAccess.js';

const STATES = new Set(['scheduled', 'live', 'ended']);
const VIDEO_ID = /^[A-Za-z0-9_-]{11}$/;
const YOUTUBE_HOSTS = new Set(['youtube.com', 'www.youtube.com', 'm.youtube.com']);

/** A match video that nobody ended is not shown as live for longer than this. */
export const LIVE_FOR_MS = 12 * 60 * 60 * 1000;

/** The video id in a YouTube watch, live or short link; null for anything else. */
export function youtubeVideoId(link) {
  let url;
  try {
    url = new URL(String(link ?? '').trim());
  } catch {
    return null;
  }
  if (url.protocol !== 'https:' || url.username || url.password || url.port) return null;
  const [first, second, ...rest] = url.pathname.split('/').filter(Boolean);
  let id = null;
  if (url.hostname === 'youtu.be') id = second ? null : first;
  else if (YOUTUBE_HOSTS.has(url.hostname)) {
    if (first === 'watch' && !second) id = url.searchParams.get('v');
    else if (first === 'live' && !rest.length) id = second;
  }
  return id && VIDEO_ID.test(id) ? id : null;
}

export const isShownLive = (row, at) =>
  row.status === 'live' && (!row.is_match_stream || at - Number(row.updated_at || 0) < LIVE_FOR_MS);

export const publicStream = (row, at) => ({
  id: row.id,
  matchId: row.match_id || null,
  title: row.title || '',
  provider: row.provider || 'external',
  playbackUrl: row.playback_url,
  videoId: row.provider === 'youtube' ? youtubeVideoId(row.playback_url) : null,
  posterUrl: row.poster_url || '',
  status: row.status === 'live' && !isShownLive(row, at) ? 'ended' : row.status,
  version: Number(row.version || 1),
  updatedAt: Number(row.updated_at || 0),
});

/** The video people can watch for one match. (/matches/:id/stream is the live score feed.) */
export function registerMatchStreamRoutes(router, { store, requireAuth, optionalAuth, audit, now, onSaved = null }) {
  const loadMatch = async (id) => {
    const match = await store.getMatch(String(id));
    if (!match) throw ApiError.notFound('Match not found');
    return match;
  };

  router.get(
    '/matches/:id/video',
    optionalAuth,
    asyncRoute(async (req, res) => {
      // An expired sign-in is renewed by the app, instead of hiding the organiser's button.
      if (req.headers.authorization && !req.user) throw ApiError.unauthenticated();
      const match = await loadMatch(req.params.id);
      const [row, access] = await Promise.all([
        store.getMatchStream(match.id),
        matchAccess({ store, user: req.user, match }),
      ]);
      res.json({ stream: row ? publicStream(row, now()) : null, canManage: access.canManage });
    }),
  );

  router.patch(
    '/matches/:id/video',
    requireAuth,
    asyncRoute(async (req, res) => {
      const match = await loadMatch(req.params.id);
      if (!(await matchAccess({ store, user: req.user, match })).canManage) {
        throw ApiError.forbidden('Only the match organiser can change the video link.');
      }
      const body = req.body || {};
      if (body.provider !== undefined && body.provider !== 'youtube') {
        throw ApiError.validation('Only YouTube links can be added here.', { field: 'provider' });
      }
      const expected = validateInt(body.expectedVersion ?? 0, 'expectedVersion', { min: 0, max: 1_000_000_000 });
      const current = await store.getMatchStream(match.id, { own: true });

      const state = body.state === undefined ? current?.status || 'scheduled' : String(body.state);
      if (!STATES.has(state)) {
        throw ApiError.validation('state must be scheduled, live or ended', { field: 'state' });
      }
      let playbackUrl = current?.playback_url;
      if (body.url !== undefined) {
        const videoId = youtubeVideoId(body.url);
        if (!videoId) {
          throw ApiError.validation('Paste the link of one YouTube video or live stream.', { field: 'url' });
        }
        playbackUrl = `https://www.youtube.com/watch?v=${videoId}`;
      }
      if (!playbackUrl) throw ApiError.validation('Paste the YouTube link first.', { field: 'url' });
      let title = current?.title;
      if (body.title) title = validateString(body.title, 'title', { min: 2, max: 120 });
      if (!title) {
        const [a, b] = await Promise.all([store.getTeam(match.team_a_id), store.getTeam(match.team_b_id)]);
        title = `${a?.name || 'Team A'} vs ${b?.name || 'Team B'}`;
      }

      const row = await store.saveMatchStream({
        id: `str_${randomBytes(8).toString('hex')}`,
        matchId: match.id,
        provider: 'youtube',
        playbackUrl,
        title,
        status: state,
        userId: req.user.sub,
        expectedVersion: expected,
        at: now(),
      });
      if (!row) {
        const latest = await store.getMatchStream(match.id, { own: true });
        throw ApiError.conflict('STREAM_CHANGED', 'Someone else changed this video link. Check it and try again.', {
          stream: latest ? publicStream(latest, now()) : null,
        });
      }
      const videoId = youtubeVideoId(row.playback_url);
      await onSaved?.({
        matchId: match.id,
        youtubeId: videoId,
        wentLive: state === 'live' && (current?.status !== 'live' || current.playback_url !== row.playback_url),
        userId: req.user.sub,
      });
      await audit(req, 'match.stream_saved', 'match', match.id, {
        streamId: row.id,
        videoId,
        previousVideoId: current ? youtubeVideoId(current.playback_url) : null,
        state,
        version: Number(row.version),
      });
      res.json({ stream: publicStream(row, now()), canManage: true });
    }),
  );
}
