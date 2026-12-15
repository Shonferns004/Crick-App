import test from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { decryptJson, encryptJson, maskPhone, credentialSecret } from '../../src/security/crypto.js';
import { generateTotpSecret, hotp, otpauthUri, verifyTotp } from '../../src/v1/totp.js';
import {
  normalizePhoneE164,
  sanitizeOtpPolicy,
  OTP_POLICY_DEFAULTS,
} from '../../src/v1/otp.js';
import {
  createMetaProvider,
  parseMetaWebhook,
  validateMetaConfig,
  verifyMetaSignature,
} from '../../src/whatsapp/providers/meta.js';
import { createMockProvider } from '../../src/whatsapp/providers/mock.js';
import { createBaileysProvider } from '../../src/whatsapp/providers/baileys.js';
import { ProviderError } from '../../src/whatsapp/providers/base.js';
import { createProviderManager } from '../../src/whatsapp/providers/manager.js';
import { createJobQueue } from '../../src/v1/queue.js';
import { createMemoryStore } from './helpers/memoryStore.js';

const ENC_SECRET = 'unit-encryption-secret-0123456789abcdef';
const META_CONFIG = {
  wabaId: 'waba_1',
  phoneNumberId: 'pn_123',
  accessToken: 'token-secret',
  appSecret: 'app-secret-value',
  webhookVerifyToken: 'verify-token',
  graphVersion: 'v21.0',
  otpTemplateName: 'auth_otp',
  templateLanguage: 'en',
};

test('AES-256-GCM encryption round-trips, binds AAD and rejects tampering', () => {
  const payload = { accessToken: 'secret-token', nested: [1, 2, 3] };
  const encrypted = encryptJson(payload, ENC_SECRET, 'account:wa_1');
  assert.match(encrypted, /^v1\./);
  assert.ok(!encrypted.includes('secret-token'));
  assert.deepEqual(decryptJson(encrypted, ENC_SECRET, 'account:wa_1'), payload);

  assert.throws(() => decryptJson(encrypted, ENC_SECRET, 'account:wa_2'), /Unsupported|authenticate|Unsupported/);
  assert.throws(() => decryptJson(encrypted, 'other-secret-0123456789abcdef', 'account:wa_1'));
  const parts = encrypted.split('.');
  const tampered = [parts[0], parts[1], parts[2], parts[3].slice(0, -2) + (parts[3].endsWith('AA') ? 'BB' : 'AA')].join('.');
  assert.throws(() => decryptJson(tampered, ENC_SECRET, 'account:wa_1'));
  assert.throws(() => encryptJson(payload, ''), /CREDENTIAL_ENCRYPTION_KEY/);
});

test('credentialSecret requires an explicit key in production, allows dev fallback', () => {
  assert.equal(credentialSecret({ APP_ENV: 'production' }), '');
  assert.equal(
    credentialSecret({ APP_ENV: 'production', CREDENTIAL_ENCRYPTION_KEY: ENC_SECRET }),
    ENC_SECRET,
  );
  assert.equal(credentialSecret({ APP_ENV: 'development', JWT_SECRET: 'dev-jwt' }), 'dev-jwt');
});

test('maskPhone never exposes the full number', () => {
  assert.equal(maskPhone('+919876543210'), '+********10');
  assert.ok(!maskPhone('+919876543210').includes('98765'));
  assert.equal(maskPhone(''), '****');
});

test('TOTP matches RFC 6238 SHA-1 test vector and window checks', () => {
  const secret = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ'; // ASCII "12345678901234567890"
  assert.equal(hotp(secret, 1, 8), '94287082');
  assert.equal(hotp(secret, 1, 6), '287082');
  assert.equal(verifyTotp(secret, '287082', { now: 59_000 }), true);
  assert.equal(verifyTotp(secret, '287082', { now: 59_000 + 30_000 }), true); // previous window
  assert.equal(verifyTotp(secret, '287082', { now: 59_000 + 90_000 }), false);
  assert.equal(verifyTotp(secret, '000000', { now: 59_000 }), false);
  assert.equal(verifyTotp(secret, 'abc', { now: 59_000 }), false);
  assert.equal(verifyTotp('', '287082', { now: 59_000 }), false);

  const generated = generateTotpSecret();
  assert.match(generated, /^[A-Z2-7]{32}$/);
  const uri = otpauthUri({ account: 'admin', secret: generated });
  assert.match(uri, /^otpauth:\/\/totp\/ActiScore:admin\?secret=/);
});

test('phone normalisation and OTP policy sanitisation', () => {
  assert.equal(normalizePhoneE164('9876543210'), '+919876543210');
  assert.equal(normalizePhoneE164('+91 98765 43210'), '+919876543210');
  assert.equal(normalizePhoneE164('00919876543210'), '+919876543210');
  assert.equal(normalizePhoneE164('01234567890'), '+911234567890');
  assert.equal(normalizePhoneE164('9876543210', '44'), '+449876543210');
  assert.equal(normalizePhoneE164('123'), null);
  assert.equal(normalizePhoneE164(''), null);
  assert.equal(normalizePhoneE164('abcdefghij'), null);

  assert.deepEqual(sanitizeOtpPolicy({}), { ...OTP_POLICY_DEFAULTS });
  assert.deepEqual(
    sanitizeOtpPolicy({ ttlSeconds: 9999, resendSeconds: 1, maxAttempts: 99, perPhonePerHour: 0, perIpHour: 9999 }),
    { ttlSeconds: 600, resendSeconds: 30, maxAttempts: 10, perPhonePerHour: 1, perIpHour: 200 },
  );
});

test('Meta Cloud API adapter sends text/template payloads and classifies errors', async () => {
  const calls = [];
  const okFetch = async (url, init) => {
    calls.push({ url, init, body: JSON.parse(init.body) });
    return { ok: true, status: 200, json: async () => ({ messages: [{ id: 'wamid.ABC' }] }) };
  };
  const provider = createMetaProvider({ id: 'meta_1', config: META_CONFIG, fetchImpl: okFetch });
  assert.deepEqual(provider.validateConfiguration(), { ok: true, errors: [] });

  const otp = await provider.sendOTP({ to: '+919876543210', code: '123456' });
  assert.equal(otp.providerMessageId, 'wamid.ABC');
  assert.equal(calls[0].url, 'https://graph.facebook.com/v21.0/pn_123/messages');
  assert.equal(calls[0].init.headers.authorization, 'Bearer token-secret');
  assert.equal(calls[0].body.type, 'template');
  assert.equal(calls[0].body.template.name, 'auth_otp');
  assert.equal(calls[0].body.template.components[0].parameters[0].text, '123456');
  assert.equal(calls[0].body.to, '919876543210');

  const template = await provider.sendTemplate({
    to: '+919876543210',
    mapping: { provider_template_name: 'match_result', language: 'en', components: [{ variable: 'teamA' }] },
    variables: { teamA: 'XI' },
  });
  assert.equal(template.providerMessageId, 'wamid.ABC');
  assert.equal(calls[1].body.template.name, 'match_result');
  assert.equal(calls[1].body.template.components[0].parameters[0].text, 'XI');

  const text = await provider.sendMessage({ to: '+919876543210', text: 'hello' });
  assert.equal(text.providerMessageId, 'wamid.ABC');
  assert.equal(calls[2].body.type, 'text');
  assert.equal(calls[2].body.text.body, 'hello');

  await assert.rejects(
    () => provider.sendTemplate({ to: '+919876543210', mapping: null, text: '' }),
    /No approved Meta template mapping/,
  );

  const rateLimited = createMetaProvider({
    id: 'meta_rate',
    config: META_CONFIG,
    fetchImpl: async () => ({ ok: false, status: 429, json: async () => ({ error: { message: 'slow down' } }) }),
  });
  await assert.rejects(
    () => rateLimited.sendMessage({ to: '+919876543210', text: 'x' }),
    (err) => err instanceof ProviderError && err.retryable === true && err.status === 429,
  );
  const badRequest = createMetaProvider({
    id: 'meta_bad',
    config: META_CONFIG,
    fetchImpl: async () => ({ ok: false, status: 400, json: async () => ({ error: { message: 'bad template' } }) }),
  });
  await assert.rejects(
    () => badRequest.sendMessage({ to: '+919876543210', text: 'x' }),
    (err) => err instanceof ProviderError && err.retryable === false && err.status === 400,
  );
  const notConfigured = createMetaProvider({ id: 'meta_none', config: {}, fetchImpl: okFetch });
  assert.equal(notConfigured.validateConfiguration().ok, false);
  await assert.rejects(() => notConfigured.sendMessage({ to: '+91', text: 'x' }), /not configured/);
  assert.equal(validateMetaConfig({ wabaId: 'w' }).ok, false);
});

test('Meta webhook signature verification and status parsing', () => {
  const raw = Buffer.from(JSON.stringify({ hello: 'world' }));
  const sig = `sha256=${createHmac('sha256', 'app-secret-value').update(raw).digest('hex')}`;
  assert.equal(verifyMetaSignature(raw, sig, 'app-secret-value'), true);
  assert.equal(verifyMetaSignature(raw, sig, 'wrong-secret'), false);
  assert.equal(verifyMetaSignature(raw, '', 'app-secret-value'), false);
  assert.equal(verifyMetaSignature(raw, 'sha256=deadbeef', 'app-secret-value'), false);

  const events = parseMetaWebhook({
    entry: [
      {
        changes: [
          {
            value: {
              statuses: [
                { id: 'wamid.1', status: 'delivered', timestamp: '1700000000', recipient_id: '919876543210' },
                { id: 'wamid.2', status: 'failed', timestamp: '1700000001', errors: [{ title: 'Undeliverable' }] },
              ],
            },
          },
        ],
      },
    ],
  });
  assert.equal(events.length, 2);
  assert.deepEqual(events[0], {
    providerMessageId: 'wamid.1',
    event: 'delivered',
    occurredAt: 1700000000000,
    recipient: '+919876543210',
    error: null,
  });
  assert.equal(events[1].event, 'failed');
  assert.equal(events[1].error, 'Undeliverable');
});

test('mock and Baileys adapters follow the provider contract', async () => {
  const sink = [];
  const mock = createMockProvider({ sink });
  const sent = await mock.sendOTP({ to: '+919876543210', code: '111111', templateKey: 'AUTH_LOGIN_OTP' });
  assert.ok(sent.providerMessageId.startsWith('mock_'));
  assert.equal(sink.length, 1);
  assert.equal(sink[0].code, '111111');
  mock.setFailNext(true);
  await assert.rejects(
    () => mock.sendMessage({ to: '+919876543210', text: 'x' }),
    (err) => err instanceof ProviderError && err.retryable === true,
  );
  assert.equal(await mock.sendMessage({ to: '+919876543210', text: 'x' }).then((r) => r.status), 'accepted');

  let connected = true;
  const calls = [];
  const legacy = {
    getWhatsAppStatus: () => ({ state: connected ? 'connected' : 'offline' }),
    sendTestMessage: async ({ phone, text }) => {
      calls.push({ phone, text });
      return { waMessageId: 'wa_1' };
    },
    startWhatsApp: async () => ({ state: 'starting' }),
    logoutWhatsApp: async () => ({ state: 'logged_out' }),
  };
  const baileys = createBaileysProvider({ id: 'baileys_1', legacy });
  const result = await baileys.sendMessage({ to: '+919876543210', text: 'hello' });
  assert.equal(result.providerMessageId, 'wa_1');
  assert.deepEqual(calls[0], { phone: '+919876543210', text: 'hello' });
  assert.equal((await baileys.getStatus()).connected, true);
  connected = false;
  await assert.rejects(
    () => baileys.sendOTP({ to: '+919876543210', code: '123456' }),
    (err) => err.code === 'BAILEYS_OFFLINE' && err.retryable === true,
  );
  assert.equal((await baileys.getStatus()).connected, false);
});

test('provider manager routes by category, enforces production policy, blocks mock in production', async () => {
  const store = createMemoryStore();
  const now = () => 1_700_000_000_000;
  // Non-production with no routing rule falls back to a dev mock provider.
  const devManager = createProviderManager({ store, env: { APP_ENV: 'test', JWT_SECRET: 'x'.repeat(40) }, now });
  const resolved = await devManager.resolve('AUTH_OTP');
  assert.equal(resolved.mock, true);
  assert.equal(resolved.account.provider, 'mock');
  const sent = await devManager.send(
    { category: 'AUTH_OTP', recipient: '+919876543210' },
    { code: '123456', templateKey: 'AUTH_LOGIN_OTP' },
  );
  assert.equal(sent.provider, 'mock');
  assert.equal(devManager.getMockOutbox().length, 1);

  // Production without routing → PROVIDER_UNAVAILABLE.
  const prodEnv = {
    APP_ENV: 'production',
    JWT_SECRET: 'x'.repeat(40),
    CREDENTIAL_ENCRYPTION_KEY: ENC_SECRET,
  };
  const prodManager = createProviderManager({
    store,
    env: prodEnv,
    fetchImpl: async () => ({ ok: true, status: 200, json: async () => ({ messages: [{ id: 'wamid.P' }] }) }),
    now,
  });
  await assert.rejects(() => prodManager.resolve('AUTH_OTP'), (err) => err.code === 'PROVIDER_UNAVAILABLE');

  // A routed Meta account works in production and decrypts its config.
  const metaRow = {
    id: 'wa_meta',
    name: 'Meta Prod',
    provider: 'meta',
    status: 'active',
    config_enc: encryptJson(META_CONFIG, ENC_SECRET, 'whatsapp-account:wa_meta'),
    created_at: 1,
    updated_at: 1,
  };
  await store.upsertWhatsAppAccount(metaRow);
  await store.upsertRoutingRule({
    category: 'AUTH_OTP',
    provider_account_id: 'wa_meta',
    template_key: 'AUTH_LOGIN_OTP',
    enabled: 1,
    updated_at: 1,
  });
  const prodSent = await prodManager.send(
    { category: 'AUTH_OTP', recipient: '+919876543210' },
    { code: '654321' },
  );
  assert.equal(prodSent.provider, 'meta');
  assert.equal(prodSent.providerAccountId, 'wa_meta');
  assert.equal(prodSent.providerMessageId, 'wamid.P');

  // Mock and Baileys are rejected by production policy.
  await store.upsertWhatsAppAccount({
    id: 'wa_mock',
    name: 'Mock',
    provider: 'mock',
    status: 'active',
    config_enc: '',
    created_at: 1,
    updated_at: 1,
  });
  await store.upsertRoutingRule({ category: 'CUSTOMER_SUPPORT', provider_account_id: 'wa_mock', template_key: '', enabled: 1, updated_at: 1 });
  await assert.rejects(() => prodManager.resolve('CUSTOMER_SUPPORT'), (err) => err.code === 'MOCK_BLOCKED_PRODUCTION');

  await store.upsertWhatsAppAccount({
    id: 'wa_baileys',
    name: 'Baileys',
    provider: 'baileys',
    status: 'active',
    config_enc: '',
    created_at: 1,
    updated_at: 1,
  });
  await store.upsertRoutingRule({ category: 'MATCH_NOTIFICATION', provider_account_id: 'wa_baileys', template_key: '', enabled: 1, updated_at: 1 });
  // Baileys is allowed in production (simple scan-QR flow).
  const routedBaileys = await prodManager.resolve('MATCH_NOTIFICATION');
  assert.equal(routedBaileys.account.provider, 'baileys');

  // Zero-config production fallback: with no routing rule, use the legacy
  // scanned WhatsApp session when the module is wired.
  const prodLegacy = createProviderManager({
    store,
    env: prodEnv,
    now,
    legacyBaileys: {
      getWhatsAppStatus: () => ({ state: 'connected', phone: '+919876543210' }),
      sendTestMessage: async () => ({ waMessageId: 'wa_legacy_1' }),
    },
  });
  const fallback = await prodLegacy.resolve('TOURNAMENT_NOTIFICATION');
  assert.equal(fallback.account.provider, 'baileys');
  assert.equal(fallback.account.id, 'legacy-baileys');
  const fallbackSent = await prodLegacy.send(
    { category: 'TOURNAMENT_NOTIFICATION', recipient: '+919876543210' },
    { text: 'hello' },
  );
  assert.equal(fallbackSent.provider, 'baileys');
  assert.equal(fallbackSent.providerMessageId, 'wa_legacy_1');

  // Disabled routing rule blocks the category.
  await store.upsertRoutingRule({ category: 'TEAM_INVITATION', provider_account_id: 'wa_meta', template_key: '', enabled: 0, updated_at: 1 });
  await assert.rejects(() => prodManager.resolve('TEAM_INVITATION'), (err) => err.code === 'PROVIDER_UNROUTED');
});

test('durable queue encrypts payloads, clears them after acceptance and never retries OTP', async () => {
  const store = createMemoryStore();
  let clock = 1_700_000_000_000;
  const env = { APP_ENV: 'test', JWT_SECRET: 'y'.repeat(40), CREDENTIAL_ENCRYPTION_KEY: ENC_SECRET };
  const manager = createProviderManager({ store, env, now: () => clock });
  const queue = createJobQueue({ store, providerManager: manager, env, now: () => clock, workerId: 'test-worker' });

  const { job } = await queue.enqueue({
    category: 'TOURNAMENT_NOTIFICATION',
    recipient: '+919876543210',
    templateKey: 'TOURNAMENT_FIXTURES_PUBLISHED',
    payload: { variables: { teamA: 'XI' }, text: 'Fixtures out' },
    maxAttempts: 2,
  });
  assert.ok(job.payload_enc.startsWith('v1.'));
  assert.ok(!job.payload_enc.includes('Fixtures out'));

  const summary = await queue.drain({ limit: 5 });
  assert.equal(summary.accepted, 1);
  const done = await store.getJob(job.id);
  assert.equal(done.status, 'accepted');
  assert.equal(done.payload_enc, null, 'payload cleared after submission');
  assert.ok(done.provider_message_id.startsWith('mock_'));
  assert.equal(store.__state.jobAttempts.length, 1);

  // A job whose pre-send check fails is cancelled and its payload cleared.
  const { job: otpJob } = await queue.enqueue({
    category: 'AUTH_OTP',
    recipient: '+919876543210',
    templateKey: 'AUTH_LOGIN_OTP',
    payload: { code: '123456' },
    priority: 1,
    maxAttempts: 1,
    challengeId: 'otp_missing',
  });
  const cancelled = await queue.drain({
    categories: ['AUTH_OTP'],
    onBeforeSend: async () => {
      throw new ProviderError('OTP challenge is no longer active', { code: 'OTP_EXPIRED' });
    },
  });
  assert.equal(cancelled.cancelled, 1);
  const cancelledJob = await store.getJob(otpJob.id);
  assert.equal(cancelledJob.status, 'cancelled');
  assert.equal(cancelledJob.payload_enc, null);

  // Retry rules: OTP never retried; non-OTP failed job requeued.
  assert.equal((await queue.retry(otpJob.id)).code, 'OTP_NO_RETRY');
  const failedJob = await store.insertJob({
    id: 'job_failed_1',
    category: 'CUSTOMER_SUPPORT',
    recipient: '+919000000000',
    template_key: 'CUSTOM',
    payload_enc: null,
    priority: 5,
    max_attempts: 3,
    available_at: clock,
    created_at: clock,
  });
  await store.markJobFailed(failedJob.job.id, { status: 'failed', error: 'boom', timestamp: clock });
  const retried = await queue.retry(failedJob.job.id);
  assert.equal(retried.ok, true);
  assert.equal((await store.getJob(failedJob.job.id)).status, 'queued');
});

test('Baileys provider disconnect stops the socket without unlinking (no logout)', async () => {
  let stopped = 0;
  let loggedOut = 0;
  const provider = createBaileysProvider({
    id: 'baileys_stop',
    legacy: {
      getWhatsAppStatus: () => ({ state: 'connected', phone: '+919876543210' }),
      stopWhatsApp: async () => {
        stopped += 1;
        return { state: 'offline' };
      },
      logoutWhatsApp: async () => {
        loggedOut += 1;
        return { state: 'logged_out' };
      },
    },
  });
  const result = await provider.disconnect();
  if (result.state !== 'offline') throw new Error('disconnect should report offline');
  if (stopped !== 1 || loggedOut !== 0) throw new Error('disconnect must stop, not logout/unlink');
});
