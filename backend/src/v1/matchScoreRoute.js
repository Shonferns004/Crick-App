import { computeInnings, oversOfInnings, rulesOf } from '../score.js';
import { ApiError, asyncRoute } from './http.js';
import { createSharedCache } from './sharedCache.js';

/** GET /matches/:id/score: the few numbers the shared match page shows. */
export function registerMatchScoreRoute(router, { store, now }) {
  const scores = createSharedCache({ ttlMs: 10_000, now });

  router.get(
    '/matches/:id/score',
    asyncRoute(async (req, res) => {
      const id = String(req.params.id);
      const body = await scores.get(id, async () => {
        const match = await store.getMatch(id);
        if (!match) return null;
        const [teamA, teamB, { innings, events, squads }] = await Promise.all([
          store.getTeam(match.team_a_id),
          store.getTeam(match.team_b_id),
          store.matchScoreRows(id),
        ]);
        const players = new Map(squads.map((s) => [s.team_id, Number(s.players)]));
        const scored = innings.map((i) => ({
          team: i.batting_team_id,
          target: i.target == null ? null : Number(i.target),
          ...computeInnings(
            events.filter((e) => e.innings_id === i.id),
            oversOfInnings(match, i.number), i.target, players.get(i.batting_team_id), rulesOf(match),
          ),
        }));
        const last = scored.at(-1);
        const needs = match.status === 'live' && last?.target != null ? last.target - last.runs : 0;
        // Drinks, rain, stumps: why nothing happens at the moment.
        const pause = match.status === 'live' ? String(match.details?.break ?? '') : '';
        const nameOf = (id_) => (id_ === match.team_a_id ? teamA : teamB)?.name || 'Team';
        return {
          matchId: id,
          status: match.status,
          tournament: match.tournament || '',
          teams: [match.team_a_id, match.team_b_id].map((teamId) => ({
            name: nameOf(teamId),
            score: scored.filter((i) => i.team === teamId).map((i) => `${i.runs}/${i.wickets} (${i.overs})`).join(' & '),
          })),
          statusText:
            match.result_text ||
            [pause, needs > 0 ? `${nameOf(last.team)} need ${needs} to win` : ''].filter(Boolean).join(' · ') ||
            (match.status === 'live' ? 'Live' : match.status === 'setup' ? 'Not started yet' : ''),
        };
      });
      if (!body) throw ApiError.notFound('Match not found');
      res.set('Cache-Control', 'public, max-age=10');
      res.json(body);
    }),
  );
}
