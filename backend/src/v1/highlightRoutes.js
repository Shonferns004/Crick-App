import { randomBytes } from 'node:crypto';
import rateLimit from 'express-rate-limit';
import {
  ApiError,
  asyncRoute,
  decodeCursor,
  encodeCursor,
  parseLimit,
  validateInt,
} from './http.js';
import { matchAccess } from './matchAccess.js';
import { createSharedCache } from './sharedCache.js';
import { youtubeVideoId } from './matchStreamRoutes.js';
import { hasTournamentPermission, resolveTournamentAccess } from './tournamentAccess.js';

const EVENTS = new Set(['four', 'six', 'wicket', 'catch', 'milestone']);
const KINDS = new Set(['live', 'recorded']);
const DAY_SECONDS = 24 * 60 * 60;
const CACHE_MS = 30_000;

/** A ball is entered a few seconds after it was bowled, so the clip starts before that. */
export const LEAD_SECONDS = 12;
export const CLIP_SECONDS = 20;
const MAX_CLIP_SECONDS = 300;

const leadOf = (row) => Number(row.lead_seconds ?? LEAD_SECONDS);
const lengthOf = (row) => Number(row.clip_seconds ?? CLIP_SECONDS);

const newId = (prefix) => `${prefix}_${randomBytes(8).toString('hex')}`;
const numberOrNull = (value) => (value == null ? null : Number(value));

/**
 * Where a highlight is in its video: the time someone set, or else worked out
 * from when the ball was scored and when the video began. Null while the
 * video's beginning is not known.
 */
export function clipOf(row) {
  if (row.start_seconds != null) {
    const start = Number(row.start_seconds);
    return { start, end: Number(row.end_seconds ?? start + lengthOf(row)), automatic: false };
  }
  if (row.happened_at == null || row.started_at == null) return { start: null, end: null, automatic: true };
  const into = Math.round((Number(row.happened_at) - Number(row.started_at)) / 1000);
  const from = into - leadOf(row) + Number(row.offset_seconds || 0);
  const start = Math.max(0, from);
  return { start, end: Math.max(start + 1, from + lengthOf(row)), automatic: true };
}

const publicVideo = (row) => ({
  id: row.id,
  matchId: row.match_id,
  youtubeId: row.youtube_id,
  kind: row.kind,
  startedAt: numberOrNull(row.started_at),
  offsetSeconds: Number(row.offset_seconds || 0),
});

/** The ball a highlight belongs to, like the scorecard writes it: 4.3. */
const overOf = (row) =>
  row.legal_before == null ? null : `${Math.floor(row.legal_before / 6)}.${(row.legal_before % 6) + 1}`;

const publicHighlight = (row) => {
  const clip = clipOf(row);
  return {
    id: row.id,
    matchId: row.match_id,
    event: row.event,
    ballRef: row.ball_ref || null,
    over: overOf(row),
    innings: numberOrNull(row.innings_number),
    source: row.source,
    createdAt: Number(row.created_at),
    video: row.youtube_id ? { id: row.video_id, youtubeId: row.youtube_id, kind: row.video_kind } : null,
    startSeconds: clip.start,
    endSeconds: clip.end,
    automaticTime: clip.automatic,
    leadSeconds: leadOf(row),
    clipSeconds: lengthOf(row),
    player: row.player_id ? { id: row.player_id, name: row.player_name || '' } : null,
    team: row.team_id
      ? { id: row.team_id, name: row.team_name || '', shortName: row.team_short_name || '', color: numberOrNull(row.team_color) }
      : null,
    tournament: row.tournament_id ? { id: row.tournament_id, name: row.tournament_name || '' } : null,
    match: {
      teamA: row.team_a_name || 'Team A',
      teamB: row.team_b_name || 'Team B',
      resultText: row.result_text || '',
      createdAt: numberOrNull(row.match_created_at),
    },
  };
};

/**
 * Highlights: marked moments of a match that play from the match's YouTube
 * video. Marking has its own API and never touches scoring; the time in the
 * video is worked out when a highlight is read, so a ball costs nothing extra.
 */
export function registerHighlightRoutes(router, { store, requireAuth, optionalAuth, audit, now }) {
  // The same first page is on every phone: it is read once per 30 seconds, and
  // phones that ask while it is being read wait for that same read.
  const cache = createSharedCache({ ttlMs: CACHE_MS, now, max: 200 });
  const cached = cache.get;

  const limiter = rateLimit({
    windowMs: 60_000,
    limit: 60,
    keyGenerator: (req) => req.user.sub,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (_req, _res, next) => next(ApiError.tooMany('Too many highlight changes. Please wait a minute.')),
  });

  const loadMatch = async (id) => {
    const match = await store.getMatch(String(id));
    if (!match) throw ApiError.notFound('Match not found');
    return match;
  };

  /** The match, for the organiser and the people who may score it. */
  const loadForChange = async (req, matchId) => {
    const match = await loadMatch(matchId);
    if (!(await matchAccess({ store, user: req.user, match })).canScore) {
      throw ApiError.forbidden('Only the organiser and the scorers of this match can change its highlights.');
    }
    return match;
  };

  const loadVideo = async (matchId, id) => {
    const video = await store.getMatchVideo(String(id));
    if (!video || video.match_id !== matchId) throw ApiError.notFound('Video not found');
    return video;
  };

  const readEvent = (value) => {
    const event = String(value || '');
    if (!EVENTS.has(event)) {
      throw ApiError.validation('event must be four, six, wicket, catch or milestone', { field: 'event' });
    }
    return event;
  };

  const readClip = (body) => {
    const start = validateInt(body.startSeconds, 'startSeconds', { min: 0, max: DAY_SECONDS });
    const end = body.endSeconds == null
      ? start + CLIP_SECONDS
      : validateInt(body.endSeconds, 'endSeconds', { min: start + 1, max: start + MAX_CLIP_SECONDS });
    return { start, end };
  };

  /** A clip around the ball: it starts "leadSeconds" before it and is "clipSeconds" long. */
  const readAroundBall = (body) => {
    const lead = validateInt(body.leadSeconds, 'leadSeconds', { min: 0, max: MAX_CLIP_SECONDS, optional: true });
    const length = validateInt(body.clipSeconds, 'clipSeconds', { min: 1, max: MAX_CLIP_SECONDS, optional: true });
    return {
      ...(lead === undefined ? {} : { lead_seconds: lead }),
      ...(length === undefined ? {} : { clip_seconds: length }),
    };
  };

  /** The player, with the team they play for in this match. */
  const readPlayer = async (match, id) => {
    if (id == null || id === '') return { playerId: null, teamId: null };
    const player = await store.matchPlayerTeam(match.id, String(id));
    if (!player) throw ApiError.validation('This player is not in the match.', { field: 'playerId' });
    return { playerId: player.id, teamId: player.team_id };
  };

  /**
   * The match's tournament. A match that only carries the tournament's name
   * counts when the person marking it also scores for that tournament.
   */
  const tournamentOf = async (match, user) => {
    if (match.tournament_id) return match.tournament_id;
    const tournament = match.tournament ? await store.findTournamentByName(match.tournament) : null;
    if (!tournament) return null;
    const access = await resolveTournamentAccess({ store, user, tournament });
    return hasTournamentPermission(access, 'score_matches') ? tournament.id : null;
  };

  /** The video a new highlight belongs to; the link on the match page counts too. */
  const videoFor = async (match, userId) => {
    const known = await store.latestMatchVideo(match.id);
    if (known) return known;
    const stream = await store.getMatchStream(match.id, { own: true });
    const youtubeId = stream ? youtubeVideoId(stream.playback_url) : null;
    if (!youtubeId) return null;
    return store.saveMatchVideo({
      id: newId('mv'), matchId: match.id, youtubeId, kind: 'live', startedAt: null, userId, at: now(),
    });
  };

  const show = async (id) => publicHighlight(await store.getHighlight(id));

  /* ------------------------------------------------------------- reading */

  router.get(
    '/highlights',
    asyncRoute(async (req, res) => {
      const filter = {};
      for (const key of ['player', 'team', 'tournament', 'match']) {
        if (req.query[key]) filter[key] = String(req.query[key]).slice(0, 128);
      }
      // "event=wicket,catch" shows both; "ids" is what somebody saved on their phone.
      const listed = (value) => [...new Set(String(value).split(',').map((v) => v.trim()).filter(Boolean))].slice(0, 40).sort();
      if (req.query.event) filter.events = listed(req.query.event).filter((event) => EVENTS.has(event));
      if (req.query.ids) filter.ids = listed(req.query.ids).map((id) => id.slice(0, 64));
      const limit = parseLimit(req.query.limit, { fallback: 20, max: 40 });
      const raw = decodeCursor(req.query.cursor);
      const after = Array.isArray(raw) && Number.isFinite(raw[0]) && typeof raw[1] === 'string' ? raw : null;
      const body = await cached(JSON.stringify(['list', filter, limit, after]), async () => {
        const rows = await store.listHighlights({ ...filter, playable: true, after, limit: limit + 1 });
        const page = rows.slice(0, limit);
        const last = page.at(-1);
        return {
          items: page.map(publicHighlight),
          nextCursor: rows.length > limit ? encodeCursor([Number(last.created_at), last.id]) : null,
        };
      });
      res.set('Cache-Control', 'public, max-age=30');
      res.json(body);
    }),
  );

  /** What the list can be narrowed to: only names that have a highlight. */
  router.get(
    '/highlights/filters',
    asyncRoute(async (_req, res) => {
      const body = await cached('filters', async () => {
        const groups = { tournaments: [], teams: [], players: [], matches: [] };
        for (const row of await store.listHighlightFilters()) {
          groups[row.kind].push({ id: row.id, name: row.name, count: Number(row.count) });
        }
        return groups;
      });
      res.set('Cache-Control', 'public, max-age=30');
      res.json(body);
    }),
  );

  /** One match with everything marked in it, also what still needs a video or a time. */
  router.get(
    '/matches/:id/highlights',
    optionalAuth,
    asyncRoute(async (req, res) => {
      // An expired sign-in is renewed by the app, instead of hiding the scorer's buttons.
      if (req.headers.authorization && !req.user) throw ApiError.unauthenticated();
      const match = await loadMatch(req.params.id);
      const { canScore } = await matchAccess({ store, user: req.user, match });
      const [videos, rows] = await Promise.all([
        store.listMatchVideos(match.id),
        store.listHighlights({ match: match.id, playable: !canScore, limit: 200 }),
      ]);
      res.set('Cache-Control', 'no-store');
      // "now" lets the phone work out how far into a live video a ball is, whatever its own clock says.
      res.json({ canEdit: canScore, now: now(), videos: videos.map(publicVideo), items: rows.map(publicHighlight) });
    }),
  );

  /* -------------------------------------------------------------- videos */

  router.post(
    '/matches/:id/videos',
    requireAuth,
    limiter,
    asyncRoute(async (req, res) => {
      const match = await loadForChange(req, req.params.id);
      const body = req.body || {};
      const youtubeId = youtubeVideoId(body.url);
      if (!youtubeId) {
        throw ApiError.validation('Paste the link of one YouTube video or live stream.', { field: 'url' });
      }
      const kind = body.kind === undefined ? 'live' : String(body.kind);
      if (!KINDS.has(kind)) throw ApiError.validation('kind must be live or recorded', { field: 'kind' });
      const at = now();
      const startedAt = validateInt(body.startedAt, 'startedAt', { min: 0, max: at + 60_000, optional: true });
      const video = await store.saveMatchVideo({
        id: newId('mv'), matchId: match.id, youtubeId, kind, startedAt: startedAt ?? null, userId: req.user.sub, at,
      });
      cache.forget();
      await audit(req, 'match.video_added', 'match', match.id, { videoId: video.id, youtubeId, kind });
      res.status(201).json({ video: publicVideo(video) });
    }),
  );

  router.patch(
    '/matches/:id/videos/:videoId',
    requireAuth,
    limiter,
    asyncRoute(async (req, res) => {
      const match = await loadForChange(req, req.params.id);
      const current = await loadVideo(match.id, req.params.videoId);
      const body = req.body || {};
      const range = { min: -DAY_SECONDS, max: DAY_SECONDS, optional: true };
      const offset = validateInt(body.offsetSeconds, 'offsetSeconds', range);
      const startedAt = validateInt(body.startedAt, 'startedAt', { min: 0, max: now() + 60_000, optional: true });
      const video = await store.setMatchVideoTiming(current.id, {
        startedAt: startedAt ?? numberOrNull(current.started_at),
        offsetSeconds: offset ?? Number(current.offset_seconds || 0),
      });
      cache.forget();
      await audit(req, 'match.video_timed', 'match', match.id, { videoId: video.id, offsetSeconds: Number(video.offset_seconds) });
      res.json({ video: publicVideo(video) });
    }),
  );

  router.delete(
    '/matches/:id/videos/:videoId',
    requireAuth,
    limiter,
    asyncRoute(async (req, res) => {
      const match = await loadForChange(req, req.params.id);
      const video = await loadVideo(match.id, req.params.videoId);
      await store.deleteMatchVideo(video.id);
      cache.forget();
      await audit(req, 'match.video_removed', 'match', match.id, { videoId: video.id, youtubeId: video.youtube_id });
      res.json({ ok: true });
    }),
  );

  /* ---------------------------------------------------------- highlights */

  router.post(
    '/matches/:id/highlights',
    requireAuth,
    limiter,
    asyncRoute(async (req, res) => {
      const match = await loadForChange(req, req.params.id);
      const body = req.body || {};
      const event = readEvent(body.event);
      const ballRef = body.ballRef ? String(body.ballRef).slice(0, 128) : null;
      const clip = body.startSeconds == null ? null : readClip(body);
      const around = readAroundBall(body);
      if (!ballRef && !clip) {
        throw ApiError.validation('Choose the time in the video.', { field: 'startSeconds' });
      }
      const at = now();
      // The phone says how long ago the ball was, so its clock does not matter.
      const ago = validateInt(body.agoSeconds, 'agoSeconds', { min: 0, max: DAY_SECONDS, optional: true });
      const [{ playerId, teamId }, tournamentId, video, ball] = await Promise.all([
        readPlayer(match, body.playerId),
        tournamentOf(match, req.user),
        body.videoId ? loadVideo(match.id, body.videoId) : videoFor(match, req.user.sub),
        ballRef && ago === undefined ? store.getBallEvent(ballRef) : null,
      ]);
      if (clip && !video) throw ApiError.validation('Add the YouTube link of this match first.', { field: 'videoId' });
      const saved = await store.insertHighlight({
        id: newId('hl'),
        match_id: match.id,
        video_id: video?.id ?? null,
        ball_ref: ballRef,
        event,
        player_id: playerId,
        team_id: teamId,
        tournament_id: tournamentId,
        happened_at: ago !== undefined ? at - ago * 1000 : numberOrNull(ball?.created_at),
        start_seconds: clip?.start ?? null,
        end_seconds: clip?.end ?? null,
        ...around,
        source: 'manual',
        created_by: req.user.sub,
        created_at: at,
      });
      cache.forget();
      if (saved.created) {
        await audit(req, 'highlight.created', 'match', match.id, { highlightId: saved.id, event });
      } else if (Object.keys(around).length) {
        await store.updateHighlight(saved.id, around);
      }
      // Marking the same ball twice gives the highlight that is already there, with the new clip.
      res.status(saved.created ? 201 : 200).json({ highlight: await show(saved.id) });
    }),
  );

  router.patch(
    '/highlights/:id',
    requireAuth,
    limiter,
    asyncRoute(async (req, res) => {
      const current = await store.getHighlight(String(req.params.id));
      if (!current) throw ApiError.notFound('Highlight not found');
      const match = await loadForChange(req, current.match_id);
      const body = req.body || {};
      const fields = {};
      if (body.event !== undefined) fields.event = readEvent(body.event);
      if (body.playerId !== undefined) {
        const { playerId, teamId } = await readPlayer(match, body.playerId);
        Object.assign(fields, { player_id: playerId, team_id: teamId });
      }
      const video = body.videoId !== undefined
        ? await loadVideo(match.id, body.videoId)
        : current.video_id
          ? await store.getMatchVideo(current.video_id)
          : null;
      if (body.videoId !== undefined) fields.video_id = video.id;
      const clip = body.startSeconds === undefined ? null : readClip(body);
      Object.assign(fields, readAroundBall(body));
      if (clip) {
        if (!video) throw ApiError.validation('Add the YouTube link of this match first.', { field: 'videoId' });
        Object.assign(fields, { start_seconds: clip.start, end_seconds: clip.end });
      }
      // One ball put right puts every automatic time of the video right.
      if (clip && body.applyToVideo === true && current.happened_at != null) {
        const happened = Number(current.happened_at);
        const known = video.started_at != null;
        const lead = leadOf({ ...current, ...fields });
        const startedAt = known ? Number(video.started_at) : happened - (clip.start + lead) * 1000;
        const into = Math.round((happened - startedAt) / 1000);
        await store.setMatchVideoTiming(video.id, {
          startedAt,
          offsetSeconds: clip.start + lead - into,
        });
      }
      await store.updateHighlight(current.id, fields);
      cache.forget();
      await audit(req, 'highlight.updated', 'match', match.id, {
        highlightId: current.id,
        ...fields,
        appliedToVideo: body.applyToVideo === true,
      });
      res.json({ highlight: await show(current.id) });
    }),
  );

  router.delete(
    '/highlights/:id',
    requireAuth,
    limiter,
    asyncRoute(async (req, res) => {
      const current = await store.getHighlight(String(req.params.id));
      if (!current) throw ApiError.notFound('Highlight not found');
      const match = await loadForChange(req, current.match_id);
      await store.deleteHighlight(current.id);
      cache.forget();
      await audit(req, 'highlight.deleted', 'match', match.id, { highlightId: current.id, event: current.event });
      res.json({ ok: true });
    }),
  );

  /** The link on the match page is the match's highlight video too. */
  const onMatchStreamSaved = async ({ matchId, youtubeId, wentLive, userId }) => {
    if (!youtubeId) return;
    const at = now();
    try {
      await store.saveMatchVideo({
        id: newId('mv'), matchId, youtubeId, kind: 'live', startedAt: wentLive ? at : null, userId, at,
      });
      cache.forget();
    } catch (err) {
      // Going live must not fail because of the highlights.
      console.error('[highlights] could not keep the match video', err);
    }
  };
  return { onMatchStreamSaved };
}
