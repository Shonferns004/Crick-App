import test from 'node:test';
import assert from 'node:assert/strict';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

test('admin key from the control-room shell opens v2 admin tabs and actions without TOTP', async (tctx) => {
  const store = createMemoryStore();
  store.seedUser({ id: 'u_alice', name: 'Alice', username: 'alice', email: 'alice@example.com' });
  const app = await startTestApp({ store, env: { ADMIN_KEY: 'shared-admin-key-for-tests' } });
  tctx.after(() => app.close());

  // No credentials at all are rejected.
  const anon = await app.request('GET', '/admin/auth/me');
  assert.equal(anon.status, 401);
  // Wrong admin key is rejected.
  const wrong = await app.request('GET', '/admin/auth/me', { headers: { 'x-admin-key': 'nope' } });
  assert.equal(wrong.status, 401);

  const headers = { 'x-admin-key': 'shared-admin-key-for-tests' };
  const me = await app.request('GET', '/admin/auth/me', { headers });
  assert.equal(me.status, 200);
  assert.equal(me.body.admin.username, 'admin');
  assert.equal(me.body.admin.role, 'superadmin');

  const accounts = await app.request('GET', '/admin/whatsapp/accounts', { headers });
  assert.equal(accounts.status, 200);
  const tournaments = await app.request('GET', '/admin/tournaments', { headers });
  assert.equal(tournaments.status, 200);
  const reports = await app.request('GET', '/admin/moderation/reports', { headers });
  assert.equal(reports.status, 200);

  // Sensitive action works straight away — no individual-admin TOTP prompt.
  const grant = await app.request('POST', '/admin/entitlements/grant', {
    headers,
    body: { userId: 'u_alice', entitlementKey: 'pro_pass', source: 'manual' },
  });
  assert.equal(grant.status, 201, JSON.stringify(grant.body));
  assert.equal(grant.body.entitlement.key, 'pro_pass');
});
