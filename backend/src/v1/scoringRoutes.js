import { computeInnings, oversOfInnings, rulesOf } from '../score.js';
import { ApiError, asyncRoute } from './http.js';
import { createScoringService } from './scoring.js';

export async function buildScorecard(store, matchId) {
  const match = await store.getMatch(matchId);
  if (!match) return null;
  const inningsRows = await store.listInningsForMatches([matchId]);
  const [allEvents, squads] = await Promise.all([
    store.listEventsForMatches([matchId]),
    store.countMatchPlayers([matchId]),
  ]);
  const activeEvents = allEvents.filter((e) => !e.voided_at);
  const eventsByInnings = new Map();
  for (const ev of activeEvents) {
    if (!eventsByInnings.has(ev.innings_id)) eventsByInnings.set(ev.innings_id, []);
    eventsByInnings.get(ev.innings_id).push(ev);
  }
  const innings = [...inningsRows]
    .sort((a, b) => Number(a.number) - Number(b.number))
    .map((inn) => ({
      id: inn.id,
      number: Number(inn.number),
      battingTeamId: inn.batting_team_id,
      bowlingTeamId: inn.bowling_team_id,
      target: inn.target ?? null,
      score: computeInnings(
        (eventsByInnings.get(inn.id) || []).sort((a, b) => Number(a.seq) - Number(b.seq)),
        oversOfInnings(match, inn.number),
        inn.target ?? null,
        squads.find((row) => row.team_id === inn.batting_team_id)?.players,
        rulesOf(match),
      ),
    }));
  return {
    matchId: match.id,
    revision: Number(match.revision || 0),
    status: match.status,
    overs: Number(match.overs),
    resultText: match.result_text || '',
    updatedAt: Number(match.updated_at || 0),
    innings,
  };
}

function frameFor(row) {
  const payload = typeof row.payload === 'string' ? JSON.parse(row.payload) : row.payload || {};
  return `id: ${row.revision}\nevent: ${row.event_type}\ndata: ${JSON.stringify({
    schemaVersion: 1,
    eventId: row.id,
    ...payload,
    revision: Number(row.revision),
    committedAt: Number(row.committed_at || payload.committedAt || 0),
  })}\n\n`;
}

/**
 * Phase 7 scoring routes: lease, commands, committed scorecard, revisioned SSE.
 * SSE payloads are only published after the command transaction commits.
 */
export function registerScoringRoutes(router, { store, requireAuth, audit, now, env = process.env, outbox = null, onScoreCommitted = null }) {
  const clients = new Map();

  const publish = (scoreEvent) => {
    const set = clients.get(scoreEvent.match_id);
    if (!set || !set.size) return;
    const frame = frameFor(scoreEvent);
    for (const res of set) {
      try {
        res.write(frame);
      } catch {
        // closed socket is cleaned up by its close handler
      }
    }
  };

  async function onCommitted(scoreEvent) {
    publish(scoreEvent);
    if (typeof onScoreCommitted === 'function') {
      try {
        await onScoreCommitted(scoreEvent);
      } catch {
        // Overlay fan-out failures must not affect the committed response.
      }
    }
    if (!outbox || scoreEvent.event_type !== 'score.delivery') return;
    try {
      const payload = typeof scoreEvent.payload === 'string' ? JSON.parse(scoreEvent.payload) : scoreEvent.payload || {};
      const result = payload.result || {};
      if (result.matchStatus !== 'completed') return;
      const match = await store.getMatch(scoreEvent.match_id);
      if (!match?.created_by) return;
      await outbox.enqueue({
        eventType: 'match.completed',
        aggregateType: 'match',
        aggregateId: match.id,
        recipientUserId: match.created_by,
        payload: {
          category: 'matches',
          entityId: match.id,
          resultText: result.resultText || match.result_text || '',
          revision: Number(scoreEvent.revision),
        },
        dedupeKey: `match.completed:${match.id}`,
      });
      outbox.kick();
    } catch {
      // Notification delivery must not break the committed response.
    }
  }

  const scoring = createScoringService({ store, env, now, onCommitted });

  /** Open matches the signed-in person may score; the app labels them with it. */
  router.get(
    '/me/scoring',
    requireAuth,
    asyncRoute(async (req, res) => {
      res.json({ matchIds: await store.listScorableMatchIds(req.user.sub) });
    }),
  );

  router.post(
    '/matches/:id/lease',
    requireAuth,
    asyncRoute(async (req, res) => {
      const matchId = String(req.params.id);
      const result = await scoring.acquireLease({
        matchId,
        user: req.user,
        ttlSeconds: req.body?.ttlSeconds,
        deviceId: req.body?.deviceId ? String(req.body.deviceId).slice(0, 64) : null,
        takeOver: req.body?.takeOver === true,
      });
      await audit(req, 'match.lease_acquired', 'match', matchId, { epoch: result.lease.epoch });
      res.json(result);
    }),
  );

  router.get(
    '/matches/:id/lease',
    requireAuth,
    asyncRoute(async (req, res) => {
      const matchId = String(req.params.id);
      const match = await store.getMatch(matchId);
      if (!match) throw ApiError.notFound('Match not found');
      const lease = await store.getScorerLease(matchId);
      res.json({
        lease: lease
          ? {
              matchId: lease.match_id,
              scorerUserId: lease.scorer_user_id,
              epoch: Number(lease.epoch),
              leaseExpiresAt: Number(lease.lease_expires_at),
            }
          : null,
        revision: Number(match.revision || 0),
      });
    }),
  );

  router.post(
    '/matches/:id/handover',
    requireAuth,
    asyncRoute(async (req, res) => {
      const matchId = String(req.params.id);
      const result = await scoring.handoverLease({
        matchId,
        user: req.user,
        toUserId: req.body?.toUserId,
        ttlSeconds: req.body?.ttlSeconds,
      });
      await audit(req, 'match.lease_handover', 'match', matchId, {
        epoch: result.lease.epoch,
        scorerUserId: result.lease.scorerUserId,
        previousEpoch: result.previousEpoch,
      });
      res.json(result);
    }),
  );

  router.delete(
    '/matches/:id/lease',
    requireAuth,
    asyncRoute(async (req, res) => {
      const matchId = String(req.params.id);
      const result = await scoring.releaseLease({ matchId, user: req.user });
      await audit(req, 'match.lease_released', 'match', matchId, { epoch: result.lease.epoch });
      res.json(result);
    }),
  );

  router.post(
    '/matches/:id/commands',
    requireAuth,
    asyncRoute(async (req, res) => {
      const matchId = String(req.params.id);
      const outcome = await scoring.applyCommand({ matchId, user: req.user, command: req.body || {} });
      await audit(req, 'match.command', 'match', matchId, {
        commandId: outcome.commandId,
        type: outcome.type,
        revision: outcome.revision,
        duplicate: outcome.duplicate,
      });
      res.status(outcome.duplicate ? 200 : 201).json({
        duplicate: outcome.duplicate,
        commandId: outcome.commandId,
        type: outcome.type,
        revision: outcome.revision,
        result: outcome.result,
        event: outcome.event || null,
      });
    }),
  );

  router.post(
    '/matches/:id/finalise',
    requireAuth,
    asyncRoute(async (req, res) => {
      const matchId = String(req.params.id);
      const outcome = await scoring.finaliseMatch({ matchId, user: req.user });
      await audit(req, 'match.finalised', 'match', matchId, {
        revision: outcome.revision,
        alreadyFinalised: outcome.alreadyFinalised,
      });
      res.json({
        alreadyFinalised: outcome.alreadyFinalised,
        revision: outcome.revision,
        finalisedAt: outcome.finalisedAt,
        finalisedBy: outcome.finalisedBy,
        resultText: outcome.resultText,
      });
    }),
  );

  router.get(
    '/matches/:id/scorecard',
    asyncRoute(async (req, res) => {
      const card = await buildScorecard(store, String(req.params.id));
      if (!card) throw ApiError.notFound('Match not found');
      res.json(card);
    }),
  );

  router.get(
    '/matches/:id/stream',
    asyncRoute(async (req, res) => {
      const matchId = String(req.params.id);
      const match = await store.getMatch(matchId);
      if (!match) throw ApiError.notFound('Match not found');

      const rawLast = req.headers['last-event-id'] ?? req.query.lastEventId;
      const lastRevision =
        rawLast != null && /^\d+$/.test(String(rawLast)) ? Number(rawLast) : null;

      res.set({
        'Content-Type': 'text/event-stream',
        'Cache-Control': 'no-cache, no-transform',
        Connection: 'keep-alive',
        'X-Accel-Buffering': 'no',
      });
      res.flushHeaders?.();

      let replayed = false;
      if (lastRevision != null) {
        const events = await store.listScoreEvents(matchId, lastRevision);
        const currentRevision = Number(match.revision || 0);
        const contiguous =
          events.length > 0 &&
          Number(events[0].revision) === lastRevision + 1 &&
          Number(events[events.length - 1].revision) === currentRevision;
        const alreadyCurrent = events.length === 0 && currentRevision === lastRevision;
        if (contiguous) {
          for (const ev of events) res.write(frameFor(ev));
          replayed = true;
        } else if (alreadyCurrent) {
          replayed = true;
        }
      }
      if (!replayed) {
        const card = await buildScorecard(store, matchId);
        res.write(
          `id: ${card.revision}\nevent: snapshot\ndata: ${JSON.stringify({
            schemaVersion: 1,
            eventId: `snapshot:${card.revision}`,
            ...card,
          })}\n\n`,
        );
      }

      const set = clients.get(matchId) || new Set();
      set.add(res);
      clients.set(matchId, set);
      const timer = setInterval(() => {
        try {
          res.write(': ping\n\n');
        } catch {
          // ignore
        }
      }, 20000);
      req.on('close', () => {
        clearInterval(timer);
        const current = clients.get(matchId);
        if (current) {
          current.delete(res);
          if (!current.size) clients.delete(matchId);
        }
      });
    }),
  );

  return { scoring, clients };
}
