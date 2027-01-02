import { ProviderError, providerMeta } from './base.js';

/**
 * Development adapter around the existing Baileys module (backend/src/whatsapp.js).
 * The legacy module owns the socket, QR flow and auth-state persistence; this
 * adapter only exposes the common provider contract. Not for production use by
 * default (server policy can block it — see manager.js / WHATSAPP_PRODUCTION_PROVIDER).
 */
export function createBaileysProvider({ id = 'baileys', legacy, waitMs = 15_000, pollMs = 250 } = {}) {
  function requireLegacy() {
    if (!legacy) {
      throw new ProviderError('Baileys module is not loaded', { code: 'BAILEYS_UNAVAILABLE' });
    }
    return legacy;
  }

  function mapLegacyError(error) {
    const message = String(error?.message || error || 'Baileys send failed');
    const offline = /not connected/i.test(message);
    if (/not on WhatsApp/i.test(message)) {
      return new ProviderError(message, { code: 'NOT_ON_WHATSAPP' });
    }
    return new ProviderError(message, {
      code: offline ? 'BAILEYS_OFFLINE' : 'BAILEYS_ERROR',
      retryable: offline || /timed? ?out|closed/i.test(message),
    });
  }

  /**
   * After a deploy or a short break the session comes back by itself within
   * seconds. Somebody is waiting for a login code, so give it that time; a
   * session that needs a new QR scan is not waited for.
   */
  async function waitWhileConnecting() {
    const until = Date.now() + waitMs;
    const comingBack = ['starting', 'connecting', 'disconnected'];
    while (comingBack.includes(requireLegacy().getWhatsAppStatus?.()?.state) && Date.now() < until) {
      await new Promise((resolve) => setTimeout(resolve, pollMs));
    }
  }

  async function sendText(to, text) {
    const mod = requireLegacy();
    const status = mod.getWhatsAppStatus?.();
    if (!status || status.state !== 'connected') {
      throw new ProviderError('WhatsApp (Baileys) is not connected', {
        code: 'BAILEYS_OFFLINE',
        retryable: true,
      });
    }
    try {
      const result = await mod.sendTestMessage({ phone: to, text });
      const messageId = result?.waMessageId || `baileys_${Date.now()}`;
      return { providerMessageId: String(messageId), status: 'accepted' };
    } catch (err) {
      throw mapLegacyError(err);
    }
  }

  const renderText = (template, variables = {}) =>
    String(template || '').replace(/\{\{\s*([a-zA-Z0-9_]+)\s*\}\}/g, (_, key) => String(variables[key] ?? ''));

  return {
    ...providerMeta(id, { qrPairing: true }),
    validateConfiguration: () => ({ ok: true, errors: [] }),
    connect: async () => {
      const result = await requireLegacy().startWhatsApp();
      return { state: result?.state || 'starting' };
    },
    disconnect: async () => {
      const mod = requireLegacy();
      // Stop the socket only — do NOT log out/unlink the number. Rescanning QR
      // is only for explicit legacy "logout".
      const result =
        typeof mod.stopWhatsApp === 'function'
          ? await mod.stopWhatsApp()
          : await mod.logoutWhatsApp();
      return { state: result?.state || 'offline' };
    },
    getStatus: async () => {
      const status = requireLegacy().getWhatsAppStatus();
      return {
        connected: status.state === 'connected',
        state: status.state,
        phone: status.phone || null,
        hasQr: Boolean(status.qrDataUrl),
        qrDataUrl: status.qrDataUrl || null,
        error: status.error || null,
      };
    },
    healthCheck: async () => {
      const status = requireLegacy().getWhatsAppStatus();
      return { ok: status.state === 'connected', state: status.state };
    },
    async sendOTP({ to, code, text, variables = {} }) {
      await waitWhileConnecting();
      return sendText(
        to,
        text || `Your ActiScore verification code is ${code}. It expires in 5 minutes.`,
      );
    },
    async sendTemplate({ to, text, variables = {}, templateBody = '' }) {
      const body = text || renderText(templateBody, variables);
      if (!body) throw new ProviderError('Message body is empty', { code: 'BAILEYS_EMPTY_BODY' });
      return sendText(to, body);
    },
    sendMessage: ({ to, text }) => sendText(to, text),
    async sendMedia() {
      throw new ProviderError('Baileys media sending is not supported by this adapter', {
        code: 'BAILEYS_UNSUPPORTED',
      });
    },
  };
}
