import { ProviderError, providerMeta } from './base.js';

/**
 * Development/test provider. Never allowed in production (the manager blocks
 * it when APP_ENV=production). Messages are kept in an in-memory sink that
 * tests and the dev admin screen can inspect.
 */
export function createMockProvider({ id = 'mock', sink = [], failNext = false, now = () => Date.now() } = {}) {
  let counter = 0;
  let connected = true;
  let shouldFail = failNext;
  const nextId = () => `mock_${Date.now()}_${++counter}`;
  const record = (entry) => {
    if (shouldFail) {
      shouldFail = false;
      throw new ProviderError('Mock provider simulated outage', {
        code: 'MOCK_OUTAGE',
        retryable: true,
        status: 503,
      });
    }
    const row = { id: nextId(), provider: id, at: now(), ...entry };
    sink.push(row);
    return { providerMessageId: row.id, status: 'accepted' };
  };

  return {
    ...providerMeta(id, { media: true, deliveryReceipts: false, qrPairing: false }),
    validateConfiguration: () => ({ ok: true, errors: [] }),
    connect: async () => {
      connected = true;
      return { connected: true };
    },
    disconnect: async () => {
      connected = false;
      return { connected: false };
    },
    getStatus: async () => ({ connected, state: connected ? 'connected' : 'offline' }),
    healthCheck: async () => ({ ok: connected }),
    sendOTP: async ({ to, code, templateKey, text }) => record({ to, kind: 'otp', code, templateKey, text }),
    sendTemplate: async ({ to, templateKey, variables, text }) => record({ to, kind: 'template', templateKey, variables, text }),
    sendMessage: async ({ to, text }) => record({ to, kind: 'text', text }),
    sendMedia: async ({ to, mediaUrl, caption }) => record({ to, kind: 'media', mediaUrl, caption }),
    /* test helpers */
    setFailNext(value) {
      shouldFail = Boolean(value);
    },
    outbox: () => sink,
  };
}
