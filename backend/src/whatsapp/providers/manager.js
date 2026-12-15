import { isProduction } from '../../config.js';
import { decryptJson } from '../../security/crypto.js';
import { ProviderError } from './base.js';
import { createMockProvider } from './mock.js';
import { createMetaProvider } from './meta.js';
import { createBaileysProvider } from './baileys.js';

/**
 * Provider manager: picks the routed provider account for a category, builds
 * the provider adapter and sends a job payload. Provider details stay behind
 * this boundary so auth/tournament code only knows categories and templates.
 */
export function createProviderManager({
  store,
  env = process.env,
  fetchImpl = globalThis.fetch,
  legacyBaileys = null,
  now = () => Date.now(),
  logger = console,
}) {
  const production = isProduction(env);
  const mockSink = [];
  const devMockProvider = createMockProvider({ id: 'dev-mock', sink: mockSink, now });
  const encryptionSecret =
    env.CREDENTIAL_ENCRYPTION_KEY ||
    (!production ? env.JWT_SECRET || 'dev-secret-change-me' : '');

  function buildProvider(account) {
    if (account.provider === 'mock') {
      if (production) {
        throw new ProviderError('Mock WhatsApp provider is not allowed in production', {
          code: 'MOCK_BLOCKED_PRODUCTION',
        });
      }
      return createMockProvider({ id: account.id, sink: mockSink, now });
    }
    if (account.provider === 'meta') {
      let config = {};
      if (account.config_enc) {
        try {
          config = decryptJson(account.config_enc, encryptionSecret, `whatsapp-account:${account.id}`);
        } catch {
          throw new ProviderError('Stored Meta credentials could not be decrypted', {
            code: 'ACCOUNT_CONFIG_UNREADABLE',
          });
        }
      }
      return createMetaProvider({ id: account.id, config, fetchImpl, now });
    }
    if (account.provider === 'baileys') {
      // Simple scan-QR flow (owner decision): Baileys works in production too.
      return createBaileysProvider({ id: account.id, legacy: legacyBaileys });
    }
    throw new ProviderError(`Unsupported WhatsApp provider: ${account.provider}`, {
      code: 'PROVIDER_UNSUPPORTED',
    });
  }

  async function resolve(category) {
    const rule = await store.getRoutingRule(category);
    if (rule && Number(rule.enabled) === 0) {
      throw new ProviderError('Provider routing is disabled for this category', {
        code: 'PROVIDER_UNROUTED',
      });
    }
    let account = null;
    if (rule?.provider_account_id) {
      account = await store.getWhatsAppAccount(rule.provider_account_id);
    }
    if (account && account.status !== 'disabled') {
      return {
        account,
        provider: await buildProvider(account),
        templateKey: rule?.template_key || '',
        ruleVersion: rule?.version ?? null,
        mock: false,
      };
    }
    if (!production) {
      return {
        account: { id: 'dev-mock', name: 'Development mock', provider: 'mock', status: 'active' },
        provider: devMockProvider,
        templateKey: rule?.template_key || '',
        ruleVersion: rule?.version ?? null,
        mock: true,
      };
    }
    // Zero-config fallback: if no provider account/routing is set up, send via
    // the scanned legacy Baileys WhatsApp session (admin WhatsApp tab QR).
    if (legacyBaileys) {
      return {
        account: { id: 'legacy-baileys', name: 'WhatsApp (QR)', provider: 'baileys', status: 'active' },
        provider: createBaileysProvider({ id: 'legacy-baileys', legacy: legacyBaileys }),
        templateKey: rule?.template_key || '',
        ruleVersion: rule?.version ?? null,
        mock: false,
      };
    }
    throw new ProviderError('No WhatsApp provider is configured for this category', {
      code: 'PROVIDER_UNAVAILABLE',
      retryable: true,
    });
  }

  async function send(job, payload = {}) {
    const resolved = await resolve(job.category);
    const { account, provider, templateKey } = resolved;
    const mapping =
      templateKey && typeof store.getTemplateMapping === 'function'
        ? await store.getTemplateMapping(templateKey, account.provider)
        : null;
    const variables = payload.variables || {};
    let result;
    if (payload.code) {
      result = await provider.sendOTP({
        to: job.recipient,
        code: payload.code,
        templateKey,
        variables,
        text: payload.text,
        templateBody: mapping?.template_body || '',
      });
    } else if (mapping?.provider_template_name || payload.text) {
      result = await provider.sendTemplate({
        to: job.recipient,
        templateKey,
        mapping,
        variables,
        text: payload.text,
        templateBody: mapping?.template_body || '',
      });
    } else {
      result = await provider.sendMessage({ to: job.recipient, text: payload.text || '' });
    }
    return {
      providerMessageId: result.providerMessageId,
      status: result.status || 'accepted',
      providerAccountId: account.id,
      provider: account.provider,
    };
  }

  async function accountHealth(account) {
    try {
      const provider = await buildProvider(account);
      const health = await provider.healthCheck();
      return { ok: Boolean(health?.ok), details: health };
    } catch (err) {
      return { ok: false, details: { error: err.message, code: err.code || 'PROVIDER_ERROR' } };
    }
  }

  return {
    resolve,
    send,
    accountHealth,
    buildProvider,
    getMockOutbox: () => mockSink,
    mockSink,
    isProduction: production,
    logger,
  };
}
