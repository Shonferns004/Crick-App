import { createHmac, timingSafeEqual } from 'node:crypto';
import { ProviderError, providerMeta } from './base.js';

/**
 * Official WhatsApp Business Cloud API adapter (Meta Graph API).
 * Configuration: { wabaId, phoneNumberId, accessToken, appSecret,
 * webhookVerifyToken, graphVersion, otpTemplateName, templateLanguage }.
 */

export function validateMetaConfig(config = {}) {
  const errors = [];
  if (!config.phoneNumberId) errors.push('phoneNumberId is required');
  if (!config.accessToken) errors.push('accessToken is required');
  if (!config.wabaId) errors.push('wabaId is required');
  if (!config.appSecret) errors.push('appSecret is required');
  if (!config.webhookVerifyToken) errors.push('webhookVerifyToken is required');
  return { ok: errors.length === 0, errors };
}

export function verifyMetaSignature(rawBody, signatureHeader, appSecret) {
  if (!appSecret || !signatureHeader) return false;
  const expected = `sha256=${createHmac('sha256', appSecret).update(rawBody).digest('hex')}`;
  const given = String(signatureHeader);
  const a = Buffer.from(expected);
  const b = Buffer.from(given);
  return a.length === b.length && timingSafeEqual(a, b);
}

/** Normalise Meta webhook status entries into provider delivery events. */
export function parseMetaWebhook(payload) {
  const events = [];
  for (const entry of payload?.entry || []) {
    for (const change of entry?.changes || []) {
      const value = change?.value || {};
      for (const status of value.statuses || []) {
        if (!status?.id || !status?.status) continue;
        events.push({
          providerMessageId: String(status.id),
          event: String(status.status),
          occurredAt: Number(status.timestamp) ? Number(status.timestamp) * 1000 : Date.now(),
          recipient: status.recipient_id ? `+${String(status.recipient_id).replace(/\D/g, '')}` : '',
          error: status.errors?.[0]?.title || null,
        });
      }
    }
  }
  return events;
}

export function createMetaProvider({ id = 'meta', config = {}, fetchImpl = globalThis.fetch, now = () => Date.now() }) {
  const graphVersion = config.graphVersion || 'v21.0';
  const language = config.templateLanguage || 'en';

  async function call(payload) {
    const check = validateMetaConfig({ ...config, wabaId: config.wabaId || 'n/a' });
    if (!check.ok) {
      throw new ProviderError(`Meta Cloud API is not configured: ${check.errors.join(', ')}`, {
        code: 'META_NOT_CONFIGURED',
      });
    }
    if (typeof fetchImpl !== 'function') {
      throw new ProviderError('No fetch implementation available', { code: 'META_NO_FETCH' });
    }
    const url = `https://graph.facebook.com/${graphVersion}/${encodeURIComponent(config.phoneNumberId)}/messages`;
    let res;
    try {
      res = await fetchImpl(url, {
        method: 'POST',
        headers: {
          authorization: `Bearer ${config.accessToken}`,
          'content-type': 'application/json',
        },
        body: JSON.stringify(payload),
      });
    } catch {
      throw new ProviderError('Could not reach Meta Cloud API', {
        code: 'META_NETWORK',
        retryable: true,
      });
    }
    const body = await res.json().catch(() => null);
    if (!res.ok) {
      const status = Number(res.status) || 500;
      throw new ProviderError(body?.error?.message || `Meta Cloud API error (${status})`, {
        code: `META_HTTP_${status}`,
        retryable: status === 429 || status >= 500,
        status,
      });
    }
    const messageId = body?.messages?.[0]?.id;
    if (!messageId) {
      throw new ProviderError('Meta Cloud API response did not include a message id', {
        code: 'META_BAD_RESPONSE',
        retryable: true,
      });
    }
    return { providerMessageId: String(messageId), status: 'accepted' };
  }

  const sendText = (to, text) =>
    call({
      messaging_product: 'whatsapp',
      recipient_type: 'individual',
      to: String(to).replace(/^\+/, ''),
      type: 'text',
      text: { preview_url: false, body: String(text || '') },
    });

  const sendTemplateMessage = (to, templateName, params, lang = language) =>
    call({
      messaging_product: 'whatsapp',
      to: String(to).replace(/^\+/, ''),
      type: 'template',
      template: {
        name: templateName,
        language: { code: lang || 'en' },
        components: params?.length
          ? [{ type: 'body', parameters: params.map((text) => ({ type: 'text', text: String(text) })) }]
          : [],
      },
    });

  return {
    ...providerMeta(id, { deliveryReceipts: true, media: true }),
    validateConfiguration: () => validateMetaConfig({ ...config, wabaId: config.wabaId || 'n/a' }),
    connect: async () => ({ connected: true }),
    disconnect: async () => ({ connected: false }),
    getStatus: async () => {
      const check = validateMetaConfig({ ...config, wabaId: config.wabaId || 'n/a' });
      return { connected: check.ok, state: check.ok ? 'configured' : 'unconfigured', errors: check.errors };
    },
    healthCheck: async () => {
      const check = validateMetaConfig({ ...config, wabaId: config.wabaId || 'n/a' });
      return { ok: check.ok, errors: check.errors };
    },
    async sendOTP({ to, code, templateKey, variables = {}, text }) {
      const name = config.otpTemplateName || variables.templateName;
      if (name) {
        const params = [code, ...(variables.templateParams || [])];
        return sendTemplateMessage(to, name, params, variables.language || language);
      }
      return sendText(to, text || `Your ActiScore verification code is ${code}. It expires in 5 minutes.`);
    },
    async sendTemplate({ to, mapping = null, variables = {}, text }) {
      const name = mapping?.provider_template_name;
      if (name) {
        const params = (mapping.components || []).map((component) => {
          const key = component.variable || component.name || '';
          return variables[key] ?? variables[key.replace(/^\{\{|\}\}$/g, '')] ?? '';
        });
        return sendTemplateMessage(to, name, params, mapping.language || language);
      }
      if (!text) {
        throw new ProviderError('No approved Meta template mapping and no text fallback provided', {
          code: 'META_TEMPLATE_UNMAPPED',
        });
      }
      return sendText(to, text);
    },
    sendMessage: ({ to, text }) => sendText(to, text),
    sendMedia: ({ to, mediaUrl, caption, text }) =>
      sendText(to, text || caption || mediaUrl),
  };
}
