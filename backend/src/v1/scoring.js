import { randomBytes } from 'node:crypto';
import { chaseResult, computeInnings, oversOfInnings, rulesOf } from '../score.js';
import { ApiError, validateInt } from './http.js';
import { CONSOLE_DEVICE, currentScorer, matchAccess } from './matchAccess.js';
import { isAdmin } from './policy.js';

const EXTRA_ALIASES = {
  none: 'none',
  wide: 'wide',
  wd: 'wide',
  noball: 'noBall',
  nb: 'noBall',
  bye: 'bye',
  b: 'bye',
  legbye: 'legBye',
  lb: 'legBye',
  penalty: 'penalty',
};

const stableStringify = (value) => {
  if (value === null || typeof value !== 'object') return JSON.stringify(value);
  if (Array.isArray(value)) return `[${value.map(stableStringify).join(',')}]`;
  return `{${Object.keys(value).sort().map((k) => `${JSON.stringify(k)}:${stableStringify(value[k])}`).join(',')}}`;
};

function normalizeExtraType(raw) {
  const key = String(raw ?? 'none').toLowerCase().replace(/[^a-z]/g, '');
  const mapped = EXTRA_ALIASES[key];
  if (!mapped) {
    throw ApiError.validation(`Unsupported extra type: ${raw}`, { field: 'extras' });
  }
  return mapped;
}

/** Validate + normalise a delivery payload shared by DELIVERY and CORRECTION replacements. */
export function normalizeDelivery(payload = {}) {
  const strikerId = payload.strikerId ?? payload.batterId;
  const nonStrikerId = payload.nonStrikerId ?? null;
  const bowlerId = payload.bowlerId;
  if (!strikerId || typeof strikerId !== 'string') {
    throw ApiError.validation('strikerId is required', { field: 'strikerId' });
  }
  if (!bowlerId || typeof bowlerId !== 'string') {
    throw ApiError.validation('bowlerId is required', { field: 'bowlerId' });
  }
  if (strikerId === bowlerId) {
    throw ApiError.validation('strikerId and bowlerId must differ', { field: 'bowlerId' });
  }
  let batRuns = payload.batRuns ?? 0;
  if (!Number.isInteger(batRuns) || batRuns < 0 || batRuns > 36) {
    throw ApiError.validation('batRuns must be an integer between 0 and 36', { field: 'batRuns' });
  }

  let extraType = normalizeExtraType(payload.extraType ?? 'none');
  let extraRuns = payload.extraRuns !== undefined && payload.extraRuns !== null ? Number(payload.extraRuns) : null;
  if (Array.isArray(payload.extras) && payload.extras.length) {
    if (payload.extras.length > 1) {
      throw ApiError.validation('At most one extra per delivery is supported', { field: 'extras' });
    }
    const first = payload.extras[0];
    if (typeof first === 'string') {
      extraType = normalizeExtraType(first);
    } else if (first && typeof first === 'object') {
      extraType = normalizeExtraType(first.type ?? first.kind ?? 'none');
      if (first.runs !== undefined && first.runs !== null) extraRuns = Number(first.runs);
    } else {
      throw ApiError.validation('Invalid extras entry', { field: 'extras' });
    }
  } else if (payload.extras !== undefined && !Array.isArray(payload.extras)) {
    throw ApiError.validation('extras must be an array', { field: 'extras' });
  }

  if (extraType === 'none') {
    if (extraRuns != null && extraRuns !== 0) {
      throw ApiError.validation('extraRuns requires an extraType', { field: 'extraRuns' });
    }
    extraRuns = 0;
  } else {
    if (extraRuns == null) extraRuns = 1;
    if (!Number.isInteger(extraRuns) || extraRuns < 0 || extraRuns > 20) {
      throw ApiError.validation('extraRuns must be an integer between 0 and 20', { field: 'extraRuns' });
    }
    if (extraType === 'wide' || extraType === 'noBall') {
      extraRuns = Math.max(1, extraRuns);
    }
    if (extraType !== 'noBall') batRuns = 0; // wides/byes/leg-byes/penalties never credit the bat
  }

  let dismissal = payload.dismissal ?? null;
  let wicketType = null;
  let dismissedPlayerId = null;
  let fielderId = null;
  if (dismissal) {
    if (typeof dismissal !== 'object' || Array.isArray(dismissal)) {
      throw ApiError.validation('dismissal must be an object or null', { field: 'dismissal' });
    }
    wicketType = String(dismissal.type ?? dismissal.wicketType ?? '').trim().slice(0, 30);
    if (!wicketType) throw ApiError.validation('dismissal.type is required', { field: 'dismissal' });
    dismissedPlayerId = dismissal.dismissedPlayerId ? String(dismissal.dismissedPlayerId) : strikerId;
    fielderId = dismissal.fielderId ? String(dismissal.fielderId) : null;
  }

  return {
    batter_id: strikerId,
    non_striker_id: nonStrikerId ? String(nonStrikerId) : null,
    bowler_id: bowlerId,
    runs_bat: batRuns,
    extra_runs: extraRuns,
    extra_type: extraType,
    is_wicket: wicketType ? 1 : 0,
    wicket_type: wicketType,
    dismissed_player_id: dismissedPlayerId,
    fielder_id: fielderId,
  };
}

function publicEvent(row) {
  if (!row) return null;
  return {
    id: row.id,
    inningsId: row.innings_id,
    seq: Number(row.seq),
    strikerId: row.batter_id,
    nonStrikerId: row.non_striker_id,
    bowlerId: row.bowler_id,
    batRuns: Number(row.runs_bat),
    extraRuns: Number(row.extra_runs),
    extraType: row.extra_type,
    isWicket: Boolean(row.is_wicket),
    wicketType: row.wicket_type,
    dismissedPlayerId: row.dismissed_player_id,
    fielderId: row.fielder_id,
    voidedAt: row.voided_at ? Number(row.voided_at) : null,
    voidedBy: row.voided_by || null,
  };
}

/**
 * Authoritative scoring service (Phase 7 core).
 *  - one active scorer lease per match with a fencing epoch
 *  - commands carry commandId (idempotent), expectedRevision, leaseEpoch
 *  - undo/correction append compensating records (void flag), never delete history
 *  - every accepted command bumps revision and writes a committed score event
 */
export function createScoringService({ store, env = process.env, now = () => Date.now(), onCommitted = null }) {
  const locks = new Map();
  function withLock(matchId, fn) {
    const previous = locks.get(matchId) || Promise.resolve();
    const run = previous.catch(() => {}).then(fn);
    locks.set(
      matchId,
      run.catch(() => {}),
    );
    return run;
  }

  /**
   * [deviceId] is sent by the app: one phone at a time, even for one account.
   * [takeOver] moves a match that somebody else is scoring right now.
   */
  async function acquireLease({ matchId, user, ttlSeconds, deviceId = null, takeOver = false }) {
    const match = await store.getMatch(matchId);
    if (!match) throw ApiError.notFound('Match not found');
    const access = await matchAccess({ store, user, match });
    if (!access.canScore) {
      throw ApiError.forbidden('Only the organiser and their scorers can score this match.');
    }
    if (deviceId && ['completed', 'abandoned'].includes(match.status)) {
      throw ApiError.conflict('MATCH_FINISHED', 'This match has finished.');
    }
    const mayTakeOver =
      Boolean(takeOver) &&
      (access.canManage || access.invited || (await store.getScorerLease(matchId))?.scorer_user_id === user.sub);
    const ttl = Math.min(3600, Math.max(60, Number(ttlSeconds) || Number(env.SCORER_LEASE_SECONDS) || 300));
    const result = await store.acquireScorerLease({
      matchId,
      userId: user.sub,
      ttlMs: ttl * 1000,
      timestamp: now(),
      deviceId,
      force: mayTakeOver,
    });
    if (result.error === 'MATCH_NOT_FOUND') throw ApiError.notFound('Match not found');
    if (result.held) {
      const mine = result.scorerUserId === user.sub;
      const onPanel = result.deviceId === CONSOLE_DEVICE;
      const name = mine || onPanel ? '' : (await store.findUserById(result.scorerUserId))?.name || 'Another scorer';
      const message = onPanel
        ? 'This match is being scored from the admin panel.'
        : mine
          ? 'You are scoring this match on another phone.'
          : `${name} is scoring this match.`;
      throw ApiError.conflict(
        'LEASE_HELD',
        message,
        {
          leaseExpiresAt: result.leaseExpiresAt,
          epoch: result.epoch,
          scorerName: name,
          canTakeOver: Boolean(access.canManage || access.invited || mine),
        },
      );
    }
    currentScorer.clear(matchId);
    return { lease: result.lease, revision: Number(result.revision || 0), resumed: Boolean(result.resumed) };
  }

  async function releaseLease({ matchId, user }) {
    const lease = await store.getScorerLease(matchId);
    if (!lease) throw ApiError.notFound('No active lease');
    const ownerId = isAdmin(user) ? lease.scorer_user_id : user.sub;
    if (lease.scorer_user_id !== ownerId) {
      throw ApiError.conflict('LEASE_REQUIRED', 'You do not hold this match lease');
    }
    const released = await store.releaseScorerLease({ matchId, userId: ownerId, timestamp: now() });
    if (!released) throw ApiError.conflict('LEASE_REQUIRED', 'You do not hold this match lease');
    return { lease: released };
  }

  async function applyCommand({ matchId, user, command }) {
    const body = command || {};
    const commandId = String(body.commandId || '').trim();
    if (!/^[A-Za-z0-9._:-]{8,100}$/.test(commandId)) {
      throw ApiError.validation('commandId must be 8-100 safe characters', { field: 'commandId' });
    }
    const type = String(body.type || '').toUpperCase();
    if (!['DELIVERY', 'UNDO', 'CORRECTION'].includes(type)) {
      throw ApiError.validation('type must be DELIVERY, UNDO or CORRECTION', { field: 'type' });
    }
    const expectedRevision = validateInt(body.expectedRevision, 'expectedRevision', { min: 0 });
    const leaseEpoch = validateInt(body.leaseEpoch, 'leaseEpoch', { min: 1 });
    const payload =
      body.payload && typeof body.payload === 'object' && !Array.isArray(body.payload) ? body.payload : {};
    if (type === 'DELIVERY') normalizeDelivery(payload);
    if (type === 'CORRECTION' && payload.replacement != null) normalizeDelivery(payload.replacement);

    return withLock(matchId, async () => {
      const timestamp = now();
      const outcome = await store.withScoringTransaction(matchId, async (tx) => {
        const match = await tx.getMatch();
        if (!match) throw ApiError.notFound('Match not found');

        // Dedupe BEFORE revision/lease checks so client retries are safe.
        const existing = await tx.getCommand(commandId);
        if (existing) {
          if (
            existing.match_id !== matchId ||
            existing.type !== type ||
            stableStringify(existing.payload) !== stableStringify(payload)
          ) {
            throw ApiError.conflict('COMMAND_ID_REUSED', 'commandId was already used for a different command');
          }
          const previousResult =
            typeof existing.result === 'string' ? JSON.parse(existing.result) : existing.result || {};
          return {
            duplicate: true,
            commandId,
            type,
            revision: Number(existing.revision),
            result: previousResult,
            event: null,
            scoreEvent: null,
          };
        }

        const lease = await tx.getLease();
        if (!lease) {
          throw ApiError.conflict('LEASE_REQUIRED', 'Acquire the scorer lease before sending commands');
        }
        if (lease.scorer_user_id !== user.sub) {
          // A previous holder using an older epoch gets the fencing signal.
          if (leaseEpoch < Number(lease.epoch)) {
            throw ApiError.conflict('EPOCH_STALE', 'Scorer lease was handed over to another scorer', {
              currentEpoch: Number(lease.epoch),
            });
          }
          throw ApiError.conflict('LEASE_REQUIRED', 'Acquire the scorer lease before sending commands');
        }
        if (Number(lease.epoch) !== leaseEpoch) {
          throw ApiError.conflict('EPOCH_STALE', 'Scorer lease epoch is not current', {
            currentEpoch: Number(lease.epoch),
          });
        }
        if (Number(lease.lease_expires_at) <= timestamp) {
          if (Number(lease.lease_expires_at) === 0) {
            throw ApiError.conflict('LEASE_REQUIRED', 'Scorer lease was released; acquire it again');
          }
          throw ApiError.conflict('LEASE_EXPIRED', 'Scorer lease expired; acquire it again', {
            leaseExpiresAt: Number(lease.lease_expires_at),
          });
        }
        const currentRevision = Number(match.revision || 0);
        if (currentRevision !== expectedRevision) {
          throw ApiError.conflict('REVISION_CONFLICT', 'Match revision is out of date', {
            currentRevision,
          });
        }

        const inningsList = await tx.getInnings();
        let currentInnings = inningsList.length ? inningsList[inningsList.length - 1] : null;
        let activeEvents = currentInnings ? await tx.getEvents(currentInnings.id) : [];
        const newRevision = expectedRevision + 1;
        let result;
        let eventType;
        let eventRow = null;
        let matchUpdate = { revision: newRevision, updatedAt: timestamp };

        if (type === 'DELIVERY') {
          if (!currentInnings) {
            throw ApiError.conflict('INNINGS_REQUIRED', 'Match has no innings to score');
          }
          if (['completed', 'abandoned'].includes(match.status)) {
            throw ApiError.conflict('MATCH_FINISHED', 'This match has finished.');
          }
          const squad = await tx.countSquad(currentInnings.batting_team_id);
          const overs = oversOfInnings(match, currentInnings.number);
          if (computeInnings(activeEvents, overs, currentInnings.target, squad, rulesOf(match)).complete) {
            throw ApiError.conflict('INNINGS_OVER', 'This innings is over.');
          }
          const normalized = normalizeDelivery(payload);
          const seq = (await tx.getMaxSeq(currentInnings.id)) + 1;
          const inserted = await tx.insertEvent({
            id: `e_${randomBytes(8).toString('hex')}`,
            innings_id: currentInnings.id,
            seq,
            ...normalized,
            created_at: timestamp,
          });
          eventRow = publicEvent(inserted);
          const nextEvents = [...activeEvents, inserted];
          const score = computeInnings(nextEvents, overs, currentInnings.target, squad, rulesOf(match));
          result = {
            revision: newRevision,
            inningsId: currentInnings.id,
            eventId: inserted.id,
            score,
            matchStatus: match.status,
            resultText: match.result_text || '',
          };
          if (score.complete) {
            if (Number(currentInnings.number) === 1) {
              const hasSecond = inningsList.some((i) => Number(i.number) === 2);
              if (!hasSecond) {
                await tx.insertInnings({
                  id: `${matchId}_i2`,
                  number: 2,
                  batting_team_id: currentInnings.bowling_team_id,
                  bowling_team_id: currentInnings.batting_team_id,
                  target: score.runs + 1,
                });
              }
              matchUpdate.status = 'live';
            } else {
              const first = inningsList.find((i) => Number(i.number) === 1);
              const firstShort = first ? (await tx.getTeamShort(first.batting_team_id))?.short_name : null;
              const batShort = (await tx.getTeamShort(currentInnings.batting_team_id))?.short_name;
              const resultText = chaseResult({
                runs: score.runs,
                target: currentInnings.target,
                chasing: batShort,
                defending: firstShort,
              });
              matchUpdate.status = 'completed';
              matchUpdate.resultText = resultText;
              matchUpdate.completedAt = timestamp;
              result.matchStatus = 'completed';
              result.resultText = resultText;
            }
          }
          eventType = 'score.delivery';
        } else if (type === 'UNDO') {
          if (!currentInnings) {
            throw ApiError.conflict('NOTHING_TO_UNDO', 'There is no delivery to undo');
          }
          let targetInnings = currentInnings;
          let targetEvents = activeEvents;
          if (activeEvents.length === 0 && Number(currentInnings.number) === 2 && inningsList.length >= 2) {
            // The second innings was opened by the previous command but has no balls yet.
            await tx.deleteInnings(currentInnings.id);
            targetInnings = inningsList[0];
            targetEvents = await tx.getEvents(targetInnings.id);
          }
          const last = targetEvents[targetEvents.length - 1];
          if (!last) throw ApiError.conflict('NOTHING_TO_UNDO', 'There is no delivery to undo');
          await tx.voidEvent(last.id, timestamp, commandId);
          const remaining = targetEvents.slice(0, -1);
          const score = computeInnings(
            remaining, oversOfInnings(match, targetInnings.number), targetInnings.target,
            await tx.countSquad(targetInnings.batting_team_id), rulesOf(match),
          );
          const wasCompleted = match.status === 'completed';
          if (wasCompleted) {
            matchUpdate.status = 'live';
            matchUpdate.resultText = '';
            matchUpdate.completedAt = null;
          }
          result = {
            revision: newRevision,
            inningsId: targetInnings.id,
            undoneEventId: last.id,
            score,
            matchStatus: wasCompleted ? 'live' : match.status,
          };
          eventType = 'score.undo';
        } else {
          const targetId = String(payload.targetEventId || '');
          if (!targetId) {
            throw ApiError.validation('targetEventId is required for CORRECTION', { field: 'targetEventId' });
          }
          const inningsIds = new Set(inningsList.map((i) => i.id));
          const target = await tx.getEvent(targetId);
          if (!target || !inningsIds.has(target.innings_id)) {
            throw ApiError.notFound('Delivery not found');
          }
          if (target.voided_at) {
            throw ApiError.conflict('EVENT_ALREADY_VOIDED', 'That delivery is already voided');
          }
          await tx.voidEvent(target.id, timestamp, commandId);
          let replacementEvent = null;
          if (payload.replacement != null) {
            const normalized = normalizeDelivery(payload.replacement);
            const targetIsCurrent = currentInnings && target.innings_id === currentInnings.id;
            const targetEvents = targetIsCurrent ? activeEvents : await tx.getEvents(target.innings_id);
            const last = targetEvents[targetEvents.length - 1];
            if (!last || last.id !== target.id) {
              throw ApiError.validation(
                'Only the latest active delivery can be replaced; void-only corrections work for older deliveries',
                { field: 'replacement' },
              );
            }
            const seq = (await tx.getMaxSeq(target.innings_id)) + 1;
            const inserted = await tx.insertEvent({
              id: `e_${randomBytes(8).toString('hex')}`,
              innings_id: target.innings_id,
              seq,
              ...normalized,
              created_at: timestamp,
            });
            replacementEvent = inserted;
            eventRow = publicEvent(inserted);
          }
          let score = null;
          if (currentInnings) {
            const refreshed = await tx.getEvents(currentInnings.id);
            score = computeInnings(
              refreshed, oversOfInnings(match, currentInnings.number), currentInnings.target,
              await tx.countSquad(currentInnings.batting_team_id), rulesOf(match),
            );
          }
          result = {
            revision: newRevision,
            inningsId: target.innings_id,
            voidedEventId: target.id,
            replacementEventId: replacementEvent?.id || null,
            score,
            matchStatus: match.status,
          };
          eventType = 'score.correction';
        }

        const updatedMatch = await tx.updateMatch(matchUpdate);
        const commandRow = await tx.insertCommand({
          id: commandId,
          revision: newRevision,
          lease_epoch: leaseEpoch,
          actor_user_id: user.sub,
          type,
          payload,
          result,
          created_at: timestamp,
        });
        const scoreEvent = await tx.insertScoreEvent({
          id: `sev_${newRevision}_${randomBytes(6).toString('hex')}`,
          revision: newRevision,
          event_type: eventType,
          payload: {
            matchId,
            revision: newRevision,
            type: eventType,
            commandId,
            result,
          },
          committed_at: timestamp,
        });
        void commandRow;
        void updatedMatch;
        return {
          duplicate: false,
          commandId,
          type,
          revision: newRevision,
          result,
          event: eventRow,
          scoreEvent,
        };
      });

      if (!outcome.duplicate && outcome.scoreEvent && typeof onCommitted === 'function') {
        try {
          await onCommitted(outcome.scoreEvent);
        } catch {
          // SSE fan-out failure must not roll back a committed command.
        }
      }
      return outcome;
    });
  }

  async function handoverLease({ matchId, user, toUserId, ttlSeconds }) {
    const lease = await store.getScorerLease(matchId);
    if (!lease) throw ApiError.notFound('No active lease');
    if (!isAdmin(user) && lease.scorer_user_id !== user.sub) {
      throw ApiError.conflict('LEASE_REQUIRED', 'You do not hold this match lease');
    }
    const targetId = toUserId ? String(toUserId) : user.sub;
    const target = await store.findUserById(targetId);
    if (!target) throw ApiError.notFound('Target user not found');
    const match = await store.getMatch(matchId);
    if (!(await matchAccess({ store, user: { sub: targetId }, match })).canScore) {
      throw ApiError.forbidden('That person cannot score this match. Add them as a scorer first.');
    }
    const ttl = Math.min(3600, Math.max(60, Number(ttlSeconds) || Number(env.SCORER_LEASE_SECONDS) || 300));
    const timestamp = now();
    await store.releaseScorerLease({ matchId, userId: lease.scorer_user_id, timestamp });
    const acquired = await store.acquireScorerLease({
      matchId,
      userId: targetId,
      ttlMs: ttl * 1000,
      timestamp,
    });
    if (acquired.error === 'MATCH_NOT_FOUND') throw ApiError.notFound('Match not found');
    if (acquired.held) throw ApiError.conflict('LEASE_HELD', 'Another scorer holds the active lease');
    return {
      lease: acquired.lease,
      revision: Number(acquired.revision || 0),
      previousEpoch: Number(lease.epoch),
    };
  }

  async function finaliseMatch({ matchId, user }) {
    return withLock(matchId, async () => {
      const timestamp = now();
      const outcome = await store.withScoringTransaction(matchId, async (tx) => {
        const match = await tx.getMatch();
        if (!match) throw ApiError.notFound('Match not found');
        if (match.finalised_at) {
          return {
            alreadyFinalised: true,
            revision: Number(match.revision || 0),
            finalisedAt: Number(match.finalised_at),
            finalisedBy: match.finalised_by || null,
            resultText: match.result_text || '',
            scoreEvent: null,
          };
        }
        const lease = await tx.getLease();
        const admin = isAdmin(user);
        if (!admin) {
          if (!lease || lease.scorer_user_id !== user.sub) {
            throw ApiError.conflict('LEASE_REQUIRED', 'Only the active scorer or a platform admin can finalise the match');
          }
          if (Number(lease.lease_expires_at) <= timestamp) {
            throw ApiError.conflict('LEASE_EXPIRED', 'Scorer lease expired; acquire it again before finalising');
          }
        }
        if (match.status !== 'completed') {
          throw ApiError.conflict('MATCH_NOT_COMPLETE', 'Only a completed match can be finalised');
        }
        const newRevision = Number(match.revision || 0) + 1;
        await tx.updateMatch({
          revision: newRevision,
          finalisedAt: timestamp,
          finalisedBy: user.sub,
          updatedAt: timestamp,
        });
        const scoreEvent = await tx.insertScoreEvent({
          id: `sev_${newRevision}_${randomBytes(6).toString('hex')}`,
          revision: newRevision,
          event_type: 'match.final',
          payload: {
            matchId,
            revision: newRevision,
            type: 'match.final',
            finalisedBy: user.sub,
            resultText: match.result_text || '',
          },
          committed_at: timestamp,
        });
        return {
          alreadyFinalised: false,
          revision: newRevision,
          finalisedAt: timestamp,
          finalisedBy: user.sub,
          resultText: match.result_text || '',
          scoreEvent,
        };
      });
      if (!outcome.alreadyFinalised && outcome.scoreEvent && typeof onCommitted === 'function') {
        try {
          await onCommitted(outcome.scoreEvent);
        } catch {
          // Fan-out failure must not roll back finalisation.
        }
      }
      return outcome;
    });
  }

  return { acquireLease, releaseLease, handoverLease, applyCommand, finaliseMatch };
}
