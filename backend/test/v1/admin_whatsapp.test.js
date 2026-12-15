import test from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';
import { createAdminAccount } from '../../src/v1/admin.js';
import { hotp } from '../../src/v1/totp.js';

const ADMIN_PASSWORD = 'admin-password-12345';
const META_CONFIG = {
  wabaId: 'waba_1',
  phoneNumberId: 'pn_123',
  accessToken: 'EAAG-super-secret-token',
  appSecret: 'app-secret-value',
  webhookVerifyToken: 'verify-token',
  graphVersion: 'v21.0',
  otpTemplateName: 'auth_otp',
  templateLanguage: 'en',
};

const totpNow = (secret, clock) => hotp(secret, Math.floor(clock / 1000 / 30), 6);

async function setup(env = {}) {
  const store = createMemoryStore();
  let clock = 1_700_000_000_000;
  const app = await startTestApp({
    store,
    env,
    now: () => clock,
    otpRandomInt: () => 123456,
  });
  const created = await createAdminAccount({
    store,
    env: app.env,
    username: 'root_admin',
    password: ADMIN_PASSWORD,
    now: () => clock,
  });
  return {
    store,
    app,
    admin: created.admin,
    totpSecret: created.totpSecret,
    advance: (ms) => {
      clock += ms;
    },
    code: () => totpNow(created.totpSecret, clock),
  };
}

async function loginAdmin(ctx) {
  const res = await ctx.app.request('POST', '/admin/auth/login', {
    body: { username: 'root_admin', password: ADMIN_PASSWORD, totp: ctx.code() },
  });
  assert.equal(res.status, 200, JSON.stringify(res.body));
  return res.body.accessToken;
}

test('admin login requires password and TOTP, sessions can be revoked', async () => {
  const ctx = await setup();
  const { app } = ctx;

  const noTotp = await app.request('POST', '/admin/auth/login', {
    body: { username: 'root_admin', password: ADMIN_PASSWORD },
  });
  assert.equal(noTotp.status, 401);
  assert.equal(noTotp.body.error.code, 'TOTP_REQUIRED');

  const wrongPass = await app.request('POST', '/admin/auth/login', {
    body: { username: 'root_admin', password: 'wrong-password', totp: ctx.code() },
  });
  assert.equal(wrongPass.status, 401);

  const wrongTotp = await app.request('POST', '/admin/auth/login', {
    body: { username: 'root_admin', password: ADMIN_PASSWORD, totp: '000000' },
  });
  assert.equal(wrongTotp.status, 401);

  const ok = await app.request('POST', '/admin/auth/login', {
    body: { username: 'root_admin', password: ADMIN_PASSWORD, totp: ctx.code() },
  });
  assert.equal(ok.status, 200);
  assert.equal(ok.body.admin.username, 'root_admin');
  const token = ok.body.accessToken;

  const me = await app.request('GET', '/admin/auth/me', { token });
  assert.equal(me.status, 200);
  assert.equal(me.body.admin.username, 'root_admin');

  // A user access token is not an admin token.
  const denied = await app.request('GET', '/admin/whatsapp/overview');
  assert.equal(denied.status, 401);

  const overview = await app.request('GET', '/admin/whatsapp/overview', { token });
  assert.equal(overview.status, 200);
  assert.equal(overview.body.otpPolicy.ttlSeconds, 300);

  const logout = await app.request('POST', '/admin/auth/logout', { token });
  assert.equal(logout.status, 200);
  const afterLogout = await app.request('GET', '/admin/auth/me', { token });
  assert.equal(afterLogout.status, 401);

  assert.ok(ctx.store.__state.audits.some((a) => a.action === 'admin.login'));
  await app.close();
});

test('WhatsApp admin: step-up, masked accounts, routing, templates, settings, queue', async () => {
  const ctx = await setup();
  const { app, store } = ctx;
  const token = await loginAdmin(ctx);
  const stepUp = () => ({ 'x-admin-totp': ctx.code() });

  // Step-up is required for sensitive operations.
  const noStep = await app.request('POST', '/admin/whatsapp/accounts', {
    token,
    body: { name: 'Meta main', provider: 'meta', config: META_CONFIG },
  });
  assert.equal(noStep.status, 401);
  assert.equal(noStep.body.error.code, 'STEP_UP_REQUIRED');

  // Creating a Meta account never returns secrets.
  const metaCreated = await app.request('POST', '/admin/whatsapp/accounts', {
    token,
    headers: stepUp(),
    body: { id: 'wa_meta', name: 'Meta main', provider: 'meta', config: META_CONFIG },
  });
  assert.equal(metaCreated.status, 201, JSON.stringify(metaCreated.body));
  const serialized = JSON.stringify(metaCreated.body);
  assert.ok(!serialized.includes(META_CONFIG.accessToken));
  assert.ok(!serialized.includes(META_CONFIG.appSecret));
  assert.equal(metaCreated.body.account.hasConfig, true);
  assert.ok(store.__state.whatsappAccounts[0].config_enc.startsWith('v1.'));

  // Incomplete Meta config is rejected.
  const badMeta = await app.request('POST', '/admin/whatsapp/accounts', {
    token,
    headers: stepUp(),
    body: { name: 'Broken', provider: 'meta', config: { phoneNumberId: 'x' } },
  });
  assert.equal(badMeta.status, 422);

  // Mock provider is allowed outside production for dev journeys.
  const mockCreated = await app.request('POST', '/admin/whatsapp/accounts', {
    token,
    headers: stepUp(),
    body: { id: 'wa_mock', name: 'Dev mock', provider: 'mock' },
  });
  assert.equal(mockCreated.status, 201);

  // Health check action works with full Meta config.
  const tested = await app.request('POST', '/admin/whatsapp/accounts/wa_meta/test', {
    token,
    headers: stepUp(),
  });
  assert.equal(tested.status, 200);
  assert.equal(tested.body.result.ok, true);

  // Routing updates bump the version atomically.
  const route1 = await app.request('PATCH', '/admin/whatsapp/routing/AUTH_OTP', {
    token,
    headers: stepUp(),
    body: { providerAccountId: 'wa_mock', templateKey: 'AUTH_LOGIN_OTP', enabled: true },
  });
  assert.equal(route1.status, 200, JSON.stringify(route1.body));
  assert.equal(route1.body.rule.version, 1);
  const route2 = await app.request('PATCH', '/admin/whatsapp/routing/AUTH_OTP', {
    token,
    headers: stepUp(),
    body: { providerAccountId: 'wa_mock', templateKey: 'AUTH_LOGIN_OTP', enabled: true },
  });
  assert.equal(route2.body.rule.version, 2);

  const badCategory = await app.request('PATCH', '/admin/whatsapp/routing/NOPE', {
    token,
    headers: stepUp(),
    body: { providerAccountId: 'wa_mock' },
  });
  assert.equal(badCategory.status, 422);
  const badAccount = await app.request('PATCH', '/admin/whatsapp/routing/CUSTOMER_SUPPORT', {
    token,
    headers: stepUp(),
    body: { providerAccountId: 'wa_missing' },
  });
  assert.equal(badAccount.status, 422);

  // OTP policy is clamped and persisted with step-up.
  const policy = await app.request('PATCH', '/admin/whatsapp/otp-settings', {
    token,
    headers: stepUp(),
    body: { ttlSeconds: 9999, maxAttempts: 2, perPhonePerHour: 3 },
  });
  assert.equal(policy.status, 200);
  assert.deepEqual(policy.body.policy, {
    ttlSeconds: 600,
    resendSeconds: 60,
    maxAttempts: 3,
    perPhonePerHour: 3,
    perIpHour: 15,
  });
  const gotPolicy = await app.request('GET', '/admin/whatsapp/otp-settings', { token });
  assert.equal(gotPolicy.body.policy.ttlSeconds, 600);

  // Templates + provider mapping.
  const tpl = await app.request('POST', '/admin/whatsapp/templates', {
    token,
    headers: stepUp(),
    body: {
      templateKey: 'TOURNAMENT_FIXTURES_PUBLISHED',
      name: 'Fixtures published',
      body: 'Hi {{name}}, fixtures for {{tournament}} are live.',
      category: 'TOURNAMENT_NOTIFICATION',
    },
  });
  assert.equal(tpl.status, 201, JSON.stringify(tpl.body));
  assert.equal(tpl.body.template.version, 1);
  const patched = await app.request('PATCH', '/admin/whatsapp/templates/TOURNAMENT_FIXTURES_PUBLISHED', {
    token,
    headers: stepUp(),
    body: { body: 'Updated {{name}}: {{tournament}} fixtures are live.' },
  });
  assert.equal(patched.status, 200);
  assert.equal(patched.body.template.version, 2);

  const mapping = await app.request('PUT', '/admin/whatsapp/templates/TOURNAMENT_FIXTURES_PUBLISHED/mappings/meta', {
    token,
    headers: stepUp(),
    body: { providerTemplateName: 'tournament_fixtures_published', language: 'en', components: [{ variable: 'name' }, { variable: 'tournament' }], status: 'approved' },
  });
  assert.equal(mapping.status, 200, JSON.stringify(mapping.body));
  assert.equal(mapping.body.mapping.providerTemplateName, 'tournament_fixtures_published');

  const templates = await app.request('GET', '/admin/whatsapp/templates', { token });
  assert.equal(templates.body.templates.length, 1);
  assert.equal(templates.body.mappings.length, 1);

  const deletedTpl = await app.request('DELETE', '/admin/whatsapp/templates/TOURNAMENT_FIXTURES_PUBLISHED', {
    token,
    headers: stepUp(),
  });
  assert.equal(deletedTpl.status, 200);

  // Real OTP flow routed to the admin-created mock account.
  const sent = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
  assert.equal(sent.status, 202, JSON.stringify(sent.body));
  const outbox = await app.request('GET', '/admin/whatsapp/mock-outbox', { token });
  assert.equal(outbox.status, 200);
  assert.equal(outbox.body.items.length, 1);
  assert.ok(outbox.body.items[0].text.includes('123456'));
  assert.ok(!JSON.stringify(outbox.body).includes('9876543210'));

  // Queue listing masks recipients and never retries OTP.
  const messages = await app.request('GET', '/admin/whatsapp/messages', { token });
  assert.equal(messages.status, 200);
  assert.equal(messages.body.items.length, 1);
  assert.ok(!JSON.stringify(messages.body).includes('9876543210'));
  assert.equal(messages.body.items[0].status, 'accepted');
  const otpJobId = messages.body.items[0].id;
  const retry = await app.request('POST', `/admin/whatsapp/messages/${otpJobId}/retry`, {
    token,
    headers: stepUp(),
  });
  assert.equal(retry.status, 409);
  assert.equal(retry.body.error.code, 'OTP_NO_RETRY');

  const audit = await app.request('GET', '/admin/audit-logs', { token });
  assert.equal(audit.status, 200);
  const actions = audit.body.items.map((a) => a.action);
  assert.ok(actions.includes('whatsapp.account_saved'));
  assert.ok(actions.includes('whatsapp.otp_policy_updated'));

  await app.close();
});

test('Meta webhook verifies token, checks raw-body signature, dedupes receipts and updates jobs', async () => {
  const ctx = await setup();
  const { app, store } = ctx;
  const token = await loginAdmin(ctx);
  const stepUp = () => ({ 'x-admin-totp': ctx.code() });
  await app.request('POST', '/admin/whatsapp/accounts', {
    token,
    headers: stepUp(),
    body: { id: 'wa_meta', name: 'Meta main', provider: 'meta', config: META_CONFIG },
  });

  const verify = await app.request(
    'GET',
    '/webhooks/whatsapp/meta?hub.mode=subscribe&hub.verify_token=verify-token&hub.challenge=challenge-123',
  );
  assert.equal(verify.status, 200);
  assert.equal(verify.text, 'challenge-123');
  const badVerify = await app.request(
    'GET',
    '/webhooks/whatsapp/meta?hub.mode=subscribe&hub.verify_token=nope&hub.challenge=x',
  );
  assert.equal(badVerify.status, 403);

  // Seed an accepted job whose provider message id will receive the receipt.
  const ts = 1_700_000_000_000;
  await store.insertJob({
    id: 'job_meta_1',
    category: 'AUTH_OTP',
    recipient: '+919876543210',
    template_key: 'AUTH_LOGIN_OTP',
    payload_enc: null,
    priority: 1,
    max_attempts: 1,
    available_at: ts,
    created_at: ts,
  });
  store.__state.jobs[0].status = 'accepted';
  store.__state.jobs[0].provider_message_id = 'wamid.TEST1';
  store.__state.jobs[0].accepted_at = ts;

  const payload = {
    object: 'whatsapp_business_account',
    entry: [
      {
        changes: [
          {
            value: {
              metadata: { phone_number_id: 'pn_123' },
              statuses: [
                { id: 'wamid.TEST1', status: 'delivered', timestamp: '1700000000', recipient_id: '919876543210' },
              ],
            },
          },
        ],
      },
    ],
  };
  const raw = JSON.stringify(payload);
  const sign = (body, secret) => `sha256=${createHmac('sha256', secret).update(body).digest('hex')}`;

  const badSig = await app.request('POST', '/webhooks/whatsapp/meta', {
    rawBody: raw,
    headers: { 'content-type': 'application/json', 'x-hub-signature-256': sign(raw, 'wrong-secret') },
  });
  assert.equal(badSig.status, 401);

  const delivered = await app.request('POST', '/webhooks/whatsapp/meta', {
    rawBody: raw,
    headers: { 'content-type': 'application/json', 'x-hub-signature-256': sign(raw, META_CONFIG.appSecret) },
  });
  assert.equal(delivered.status, 200, JSON.stringify(delivered.body));
  assert.equal(delivered.body.stored, 1);
  assert.equal(store.__state.jobs[0].status, 'delivered');

  // Duplicate receipt is ignored.
  const duplicate = await app.request('POST', '/webhooks/whatsapp/meta', {
    rawBody: raw,
    headers: { 'content-type': 'application/json', 'x-hub-signature-256': sign(raw, META_CONFIG.appSecret) },
  });
  assert.equal(duplicate.status, 200);
  assert.equal(duplicate.body.stored, 0);
  assert.equal(duplicate.body.duplicates, 1);

  await app.close();
});

test('production blocks mock accounts and hides the dev outbox', async () => {
  const ctx = await setup({ APP_ENV: 'production' });
  const { app } = ctx;
  const token = await loginAdmin(ctx);
  const stepUp = { 'x-admin-totp': ctx.code() };

  const mock = await app.request('POST', '/admin/whatsapp/accounts', {
    token,
    headers: stepUp,
    body: { name: 'Mock', provider: 'mock' },
  });
  assert.equal(mock.status, 422);
  assert.equal(mock.body.error.code, 'VALIDATION_FAILED');

  const outbox = await app.request('GET', '/admin/whatsapp/mock-outbox', { token });
  assert.equal(outbox.status, 404);
  await app.close();
});
