import { randomBytes } from 'node:crypto';
import { isProduction } from '../config.js';
import { decryptJson, encryptJson } from '../security/crypto.js';

/** Secret used to encrypt queued payloads. Required explicitly in production. */
export function payloadSecret(env = process.env) {
  if (env.CREDENTIAL_ENCRYPTION_KEY && env.CREDENTIAL_ENCRYPTION_KEY.length >= 16) {
    return env.CREDENTIAL_ENCRYPTION_KEY;
  }
  if (isProduction(env)) return '';
  return env.JWT_SECRET || 'dev-secret-change-me';
}

const newJobId = () => `job_${randomBytes(10).toString('hex')}`;
const newAttemptId = () => `att_${randomBytes(8).toString('hex')}`;

/**
 * Durable PostgreSQL-backed WhatsApp job queue.
 *  - jobs are claimed with FOR UPDATE SKIP LOCKED (store.claimDueJobs) and a lease
 *  - payloads are AES-256-GCM encrypted at rest and cleared after submission
 *  - OTP jobs are never blindly retried; failures/ambiguous timeouts force a fresh code
 *  - each queued job is pinned to the provider account resolved at send time
 */
export function createJobQueue({
  store,
  providerManager,
  env = process.env,
  now = () => Date.now(),
  workerId = `worker_${randomBytes(4).toString('hex')}`,
  logger = console,
} = {}) {
  const secret = payloadSecret(env);

  async function enqueue({
    id = newJobId(),
    category,
    recipient,
    templateKey = '',
    payload = {},
    priority = 5,
    maxAttempts = 3,
    availableAt = null,
    idempotencyKey = null,
    challengeId = null,
  }) {
    if (!secret) throw new Error('CREDENTIAL_ENCRYPTION_KEY is not configured');
    const timestamp = now();
    const row = {
      id,
      category,
      recipient,
      template_key: templateKey,
      payload_enc: encryptJson(payload, secret, `job:${id}`),
      priority,
      max_attempts: maxAttempts,
      available_at: availableAt ?? timestamp,
      idempotency_key: idempotencyKey,
      challenge_id: challengeId,
      created_at: timestamp,
    };
    const result = await store.insertJob(row);
    return { job: result.job, inserted: result.inserted };
  }

  function decryptPayload(job) {
    if (!job?.payload_enc) return {};
    if (!secret) throw new Error('CREDENTIAL_ENCRYPTION_KEY is not configured');
    return decryptJson(job.payload_enc, secret, `job:${job.id}`);
  }

  async function drain({
    categories = null,
    jobIds = null,
    limit = 10,
    leaseMs = 60_000,
    onBeforeSend = null,
  } = {}) {
    const summary = { claimed: 0, accepted: 0, failed: 0, retried: 0, cancelled: 0 };
    await store.requeueExpiredLeases(now());
    const claimed = await store.claimDueJobs({
      workerId,
      timestamp: now(),
      leaseMs,
      limit,
      categories,
      ids: jobIds,
      // A login code is sent only by the request that asked for it, which
      // checks that its challenge is still active. A general drain (outbox
      // notifications) must never pick one up.
      exclude: jobIds || (categories && categories.includes('AUTH_OTP')) ? null : ['AUTH_OTP'],
    });
    summary.claimed = claimed.length;

    for (const job of claimed) {
      const startedAt = now();
      try {
        let payload = decryptPayload(job);
        if (onBeforeSend) payload = (await onBeforeSend(job, payload)) ?? payload;
        const sent = await providerManager.send(job, payload || {});
        await store.markJobAccepted(job.id, {
          providerMessageId: sent.providerMessageId,
          providerAccountId: sent.providerAccountId,
          timestamp: now(),
        });
        await store
          .recordJobAttempt({
            id: newAttemptId(),
            job_id: job.id,
            provider_account_id: sent.providerAccountId,
            status: 'accepted',
            error: null,
            started_at: startedAt,
            finished_at: now(),
          })
          .catch(() => {});
        if (job.challenge_id) {
          await store.setOtpDeliveryStatus(job.challenge_id, 'accepted', sent.providerAccountId).catch(() => {});
        }
        summary.accepted += 1;
      } catch (err) {
        const message = String(err?.message || err).slice(0, 300);
        const cancelled = err?.code === 'OTP_EXPIRED' || err?.code === 'OTP_CANCELLED';
        const isOtp = job.category === 'AUTH_OTP';
        const retryable = Boolean(err?.retryable);
        await store
          .recordJobAttempt({
            id: newAttemptId(),
            job_id: job.id,
            provider_account_id: job.provider_account_id || null,
            status: cancelled ? 'cancelled' : 'failed',
            error: message,
            started_at: startedAt,
            finished_at: now(),
          })
          .catch(() => {});

        if (cancelled) {
          await store.markJobFailed(job.id, {
            status: 'cancelled',
            error: message,
            clearPayload: true,
            timestamp: now(),
          });
          if (job.challenge_id) {
            await store.expireOtpChallenge(job.challenge_id, now(), 'cancelled').catch(() => {});
          }
          summary.cancelled += 1;
        } else if (isOtp) {
          const ambiguous = /timeout|timed out|abort/i.test(message) && retryable;
          await store.markJobFailed(job.id, {
            status: ambiguous ? 'unknown' : 'failed',
            error: message,
            clearPayload: true,
            timestamp: now(),
          });
          if (job.challenge_id && ambiguous) {
            await store.setOtpDeliveryStatus(job.challenge_id, 'unknown').catch(() => {});
          }
          logger.warn?.(`[queue] OTP job ${job.id} failed: ${message}`);
          summary.failed += 1;
          summary.errorCode = err?.code || '';
        } else if (retryable && Number(job.attempts) < Number(job.max_attempts)) {
          const backoffMs = Math.min(15 * 60_000, 5000 * Number(job.attempts) ** 2);
          await store.markJobFailed(job.id, {
            error: message,
            availableAt: now() + backoffMs,
            timestamp: now(),
          });
          summary.retried += 1;
        } else {
          const exhausted = retryable && Number(job.attempts) >= Number(job.max_attempts);
          await store.markJobFailed(job.id, {
            status: exhausted ? 'dead_letter' : 'failed',
            error: message,
            clearPayload: false,
            timestamp: now(),
          });
          summary.failed += 1;
          logger.warn?.(`[queue] job ${job.id} (${job.category}) ${exhausted ? 'dead-lettered' : 'failed'}: ${message}`);
        }
      }
    }
    return summary;
  }

  async function retry(jobId) {
    const job = await store.getJob(jobId);
    if (!job) return { ok: false, code: 'NOT_FOUND' };
    if (job.category === 'AUTH_OTP') return { ok: false, code: 'OTP_NO_RETRY' };
    const updated = await store.retryJob(jobId, now());
    return updated ? { ok: true, job: updated } : { ok: false, code: 'NOT_RETRYABLE' };
  }

  return { enqueue, drain, decryptPayload, retry, workerId };
}
