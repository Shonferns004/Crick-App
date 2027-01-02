import { searchWords } from './directoryRoutes.js';
import { ApiError, asyncRoute, hashIp, parseLimit } from './http.js';
import { publicPlayer, publicTeam } from './projections.js';
import { createSharedCache } from './sharedCache.js';

/** The team page and what opens when a player on it is tapped. */
export function registerPlayerRoutes(router, { store, views, messages, requireAuth, optionalAuth, now }) {
  const searches = createSharedCache({ ttlMs: 20_000, now });

  /** The Players tab of the search. Comes before /players/:id. */
  router.get(
    '/players/search',
    optionalAuth,
    asyncRoute(async (req, res) => {
      const words = searchWords(req.query.q);
      const offset = Math.max(0, Math.min(10_000, Math.floor(Number(req.query.offset) || 0)));
      const limit = parseLimit(req.query.limit, { fallback: 20, max: 50 });
      const viewerId = req.user?.sub ?? null;
      const rows = words.length
        ? await searches.get(JSON.stringify([viewerId, words, offset, limit]), () =>
            store.searchPlayers({ words, start: words.join(' '), viewerId, offset, limit: limit + 1 }))
        : [];
      res.set('Cache-Control', 'no-store');
      res.json({
        items: rows.slice(0, limit).map((row) => ({
          playerId: row.player_id,
          userId: row.user_id,
          name: row.name || '',
          username: row.username || '',
          city: row.city || '',
          avatarUrl: row.avatar_url || '',
          role: row.role || '',
          teams: row.teams.map((team) => publicTeam(team)),
        })),
        nextOffset: rows.length > limit ? offset + limit : null,
      });
    }),
  );

  router.get(
    '/teams/:id/squad',
    optionalAuth,
    asyncRoute(async (req, res) => {
      const team = await store.getTeam(String(req.params.id));
      if (!team) throw ApiError.notFound('Team not found');
      const rows = await store.listTeamSquad(team.id, req.user?.sub ?? null);
      res.set('Cache-Control', 'no-store');
      res.json({
        team: publicTeam(team),
        players: rows.map((row) => ({
          id: row.id,
          name: row.name || '',
          role: row.role || 'batter',
          joined: Boolean(row.joined),
          admin: Boolean(row.admin),
          captain: row.id === team.captain_player_id,
          userId: row.user_id || null,
          username: row.username || '',
          avatarUrl: row.avatar_url || '',
        })),
      });
    }),
  );

  /**
   * Who a squad player is: the account behind them, their teams' player ids
   * (one person has one per team) and how often the page was opened.
   */
  router.get(
    '/players/:id/card',
    optionalAuth,
    asyncRoute(async (req, res) => {
      const player = await store.getPlayer(String(req.params.id));
      if (!player) throw ApiError.notFound('Player not found');
      const viewer = req.user?.sub ?? null;
      const [account, team] = await Promise.all([
        store.findPlayerAccount(player.id, viewer),
        player.team_id ? store.getTeam(player.team_id) : null,
      ]);
      const shown = account?.visible ? account : null;
      const playerIds = [...new Set([player.id, ...(shown ? await store.listPlayerIdsOfUser(shown.id) : [])])];
      const [badges, galleries, seen, conversationId] = await Promise.all([
        store.listBadgesOfPlayers(playerIds),
        store.listGalleriesOfPlayers(playerIds),
        store.countViews('player', player.id),
        shown && viewer && shown.id !== viewer ? store.conversationAbout('player', viewer, shown.id) : null,
      ]);
      if (account?.id !== viewer || !viewer) {
        const device = String(req.query.deviceId || '').slice(0, 64);
        views.add('player', player.id, viewer ? `user:${viewer}` : device ? `device:${device}` : `ip:${hashIp(req)}`);
      }
      res.set('Cache-Control', 'no-store');
      res.json({
        player: publicPlayer(player),
        team: publicTeam(team),
        playerIds,
        badges: badges.map((row) => ({
          id: row.id,
          name: row.name || '',
          description: row.description || '',
          icon: row.icon || '',
          imageUrl: row.image_url || '',
          color: row.color || '#E8A317',
          matchId: row.match_id || '',
          earnedAt: Number(row.earned_at || 0),
        })),
        galleries: galleries.map((row) => ({ id: row.id, name: row.name || '' })),
        views: seen,
        user: shown && {
          id: shown.id,
          name: shown.name || '',
          username: shown.username || '',
          city: shown.city || '',
          avatarUrl: shown.avatar_url || '',
          coverUrl: shown.cover_url || '',
          playingRole: shown.playing_role || '',
          battingStyle: shown.batting_style || '',
          bowlingStyle: shown.bowling_style || '',
          me: shown.id === viewer,
        },
        conversationId,
      });
    }),
  );

  router.post(
    '/players/:id/messages',
    requireAuth,
    messages.limiter,
    asyncRoute(async (req, res) => {
      const asked = String(req.params.id);
      // Asking again from the chat: only the account is known there.
      const [playerId] = asked.startsWith('user:') ? await store.listPlayerIdsOfUser(asked.slice(5)) : [asked];
      const account = playerId && (await store.findPlayerAccount(playerId, req.user.sub));
      if (!account?.visible) throw ApiError.notFound('This player has no account to write to.');
      await messages.send(req, res, { aboutKey: 'player', about: 'Player profile', toId: account.id });
    }),
  );
}
