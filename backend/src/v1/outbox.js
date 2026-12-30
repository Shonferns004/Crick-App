import { randomBytes } from 'node:crypto';
import { isTestPhone } from './otp.js';

/**
 * Transactional outbox worker/delivery service.
 * Events are enqueued once (dedupe_key unique) and drained with SKIP LOCKED
 * claims; each processed event creates at most one in-app notification for a
 * consenting recipient, respecting notification preferences.
 */
const WHATSAPP_CATEGORY_BY_GROUP = {
  matches: 'MATCH_NOTIFICATION',
  officials: 'OFFICIAL_ASSIGNMENT',
  tournaments: 'TOURNAMENT_NOTIFICATION',
};

export function createOutboxService({
  store,
  now = () => Date.now(),
  workerId = `outbox_${randomBytes(4).toString('hex')}`,
  whatsappQueue = null,
} = {}) {
  async function enqueue({
    eventType,
    aggregateType,
    aggregateId,
    recipientUserId = null,
    payload = {},
    dedupeKey = null,
    availableAt = null,
  }) {
    const timestamp = now();
    const row = {
      id: `obx_${randomBytes(10).toString('hex')}`,
      event_type: eventType,
      aggregate_type: aggregateType,
      aggregate_id: String(aggregateId),
      recipient_user_id: recipientUserId,
      payload,
      status: 'pending',
      attempts: 0,
      available_at: availableAt ?? timestamp,
      dedupe_key: dedupeKey,
      created_at: timestamp,
    };
    const inserted = await store.enqueueOutbox(row);
    return { enqueued: Boolean(inserted), event: inserted || null, id: inserted?.id || row.id };
  }

  function messageText(event, payload) {
    if (payload.message) return `ActiScore: ${payload.message}`;
    const label = String(event.event_type || '')
      .replace(/[._]/g, ' ')
      .replace(/\b\w/g, (c) => c.toUpperCase());
    const detail = payload.resultText || payload.note || payload.teamName || '';
    return detail ? `ActiScore: ${label} — ${detail}` : `ActiScore: ${label}`;
  }

  async function deliver(event) {
    const payload = typeof event.payload === 'string' ? JSON.parse(event.payload) : event.payload || {};
    const recipient = event.recipient_user_id;
    if (!recipient) return { skipped: true, reason: 'no recipient' };
    const prefs = (await store.getNotificationPreferences(recipient)) || {
      in_app: 1,
      whatsapp: 1,
      push: 0,
      categories: {},
    };
    const category = payload.category || 'general';
    const categories = prefs.categories && typeof prefs.categories === 'object' ? prefs.categories : {};
    const categoryEnabled = categories[category] !== false;

    let inApp = false;
    if (Number(prefs.in_app) === 1 && categoryEnabled) {
      await store.insertNotification({
        id: `ntf_${randomBytes(10).toString('hex')}`,
        user_id: recipient,
        actor_id: payload.actorUserId || null,
        type: event.event_type,
        entity_id: payload.entityId || event.aggregate_id,
        is_read: 0,
        created_at: now(),
        title: payload.title || '',
        message: payload.message || '',
      });
      inApp = true;
    }

    // Optional WhatsApp dispatch through the routed provider queue. Each
    // outbox event maps to at most one WhatsApp job (idempotency key).
    let whatsapp = false;
    if (whatsappQueue && Number(prefs.whatsapp) === 1 && categoryEnabled) {
      try {
        const user = await store.findUserById(recipient);
        if (user?.phone_e164 && !isTestPhone(user.phone_e164)) {
          const queueCategory =
            WHATSAPP_CATEGORY_BY_GROUP[category] || 'CUSTOMER_SUPPORT';
          await whatsappQueue.enqueue({
            category: queueCategory,
            recipient: user.phone_e164,
            templateKey: String(event.event_type || '').toUpperCase(),
            payload: {
              text: messageText(event, payload),
              variables: {
                event: event.event_type,
                entityId: payload.entityId || event.aggregate_id,
                teamName: payload.teamName || '',
                note: payload.note || '',
                resultText: payload.resultText || '',
              },
            },
            priority: 5,
            maxAttempts: 3,
            idempotencyKey: `outbox:${event.id}`,
          });
          await whatsappQueue.drain({ limit: 5 });
          whatsapp = true;
        }
      } catch {
        // Provider outages must not fail outbox processing; in-app delivery stands.
      }
    }

    if (!inApp && !whatsapp) return { skipped: true, reason: 'preferences' };
    return { delivered: true, inApp, whatsapp };
  }

  async function drain({ limit = 20 } = {}) {
    const summary = { claimed: 0, processed: 0, skipped: 0, retried: 0, failed: 0 };
    await store.requeueExpiredOutbox(now());
    const claimed = await store.claimOutbox({ workerId, timestamp: now(), limit, leaseMs: 60_000 });
    summary.claimed = claimed.length;
    for (const event of claimed) {
      try {
        const result = await deliver(event);
        await store.markOutboxProcessed(event.id, now(), result.skipped ? `skipped:${result.reason}` : null);
        if (result.skipped) summary.skipped += 1;
        else summary.processed += 1;
      } catch (err) {
        const message = String(err?.message || err).slice(0, 300);
        const maxAttempts = 5;
        if (Number(event.attempts) < maxAttempts) {
          const backoff = Math.min(15 * 60_000, 5000 * Number(event.attempts || 1) ** 2);
          await store.markOutboxFailed(event.id, { availableAt: now() + backoff, error: message, timestamp: now() });
          summary.retried += 1;
        } else {
          await store.markOutboxFailed(event.id, { status: 'failed', error: message, timestamp: now() });
          summary.failed += 1;
        }
      }
    }
    return summary;
  }

  /**
   * Sends what is waiting without keeping anybody waiting: whoever scores a
   * ball or registers a team never waits for somebody else's notification.
   * Rows are already saved, so the sweep every minute sends what is left after
   * a restart.
   */
  let running = null;
  let again = false;
  function kick() {
    again = true;
    running ??= (async () => {
      try {
        while (again) {
          again = false;
          // A full batch means that more may be waiting.
          if ((await drain({ limit: 20 })).claimed === 20) again = true;
        }
      } catch {
        // The next kick or sweep tries again.
      } finally {
        running = null;
      }
    })();
    return running;
  }

  return { enqueue, drain, kick };
}
