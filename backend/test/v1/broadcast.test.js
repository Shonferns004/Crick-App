import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';
import { resolveOutputRedirect } from '../../src/v1/broadcastRoutes.js';
import { verifyDeviceToken } from '../../src/auth.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);

async function setup(tctx) {
  const store = createMemoryStore();
  store.seedUser({ id: 'u_alice', name: 'Alice', username: 'alice', email: 'alice@example.com', password_hash: PASSWORD_HASH });
  store.seedUser({ id: 'u_bob', name: 'Bob', username: 'bob', email: 'bob@example.com', password_hash: PASSWORD_HASH });
  store.seedTeam({ id: 'ta', name: 'Alpha XI', short_name: 'ALP', owner_user_id: 'u_alice' });
  store.seedTeam({ id: 'tb', name: 'Bravo XI', short_name: 'BRV', owner_user_id: 'u_bob' });
  store.seedMatch({ id: '4821937', team_a_id: 'ta', team_b_id: 'tb', overs: 20, status: 'live', created_by: 'u_alice' });
  store.seedMatch({ id: '5555555', team_a_id: 'ta', team_b_id: 'tb', overs: 20, status: 'live', created_by: 'u_alice' });
  store.seedPackage({ id: 'pkg1', name: 'Neon Strike', slug: 'neon-strike', version: '1.2.0', status: 'published' });
  store.seedPackage({ id: 'pkg2', name: 'Work In Progress', slug: 'wip', version: '0.1.0', status: 'draft' });
  store.seedPackage({ id: 'pkg3', name: 'Lime Classic', slug: 'lime-classic', version: '2.0.0', status: 'published' });
  let clock = 1_800_000_000_000;
  const app = await startTestApp({ store, now: () => clock });
  tctx.after(() => app.close());
  const login = async (email) => (await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } })).body;
  return {
    store,
    app,
    now: () => clock,
    advance: (ms) => {
      clock += ms;
    },
    alice: await login('alice@example.com'),
    bob: await login('bob@example.com'),
  };
}

test('theme assignment, stable output token redirect, built-in fallback, rollback and revocation', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, alice, bob, store } = ctx;

  const initial = await app.request('GET', '/matches/4821937/theme');
  assert.equal(initial.status, 200);
  assert.equal(initial.body.theme.slug, '');
  assert.equal(initial.body.theme.builtIn, true);

  // Permission + validation.
  const bobTheme = await app.request('PUT', '/matches/4821937/theme', { token: bob.accessToken, body: { slug: 'neon-strike' } });
  assert.equal(bobTheme.status, 403);
  const draft = await app.request('PUT', '/matches/4821937/theme', { token: alice.accessToken, body: { slug: 'wip' } });
  assert.equal(draft.status, 422);
  const missing = await app.request('PUT', '/matches/4821937/theme', { token: alice.accessToken, body: { slug: 'no-such-theme' } });
  assert.equal(missing.status, 422);
  const badSlug = await app.request('PUT', '/matches/4821937/theme', { token: alice.accessToken, body: { slug: 'Bad Slug!' } });
  assert.equal(badSlug.status, 422);

  const themed = await app.request('PUT', '/matches/4821937/theme', { token: alice.accessToken, body: { slug: 'neon-strike' } });
  assert.equal(themed.status, 200, JSON.stringify(themed.body));
  assert.equal(themed.body.theme.slug, 'neon-strike');
  assert.equal(themed.body.theme.packageName, 'Neon Strike');
  assert.equal(themed.body.theme.version, '1.2.0');
  assert.equal(themed.body.theme.builtIn, false);

  const pubTheme = await app.request('GET', '/matches/4821937/theme');
  assert.equal(pubTheme.body.theme.slug, 'neon-strike');

  // Outputs: organiser creates a read-only token shown once.
  const bobOutput = await app.request('POST', '/matches/4821937/outputs', { token: bob.accessToken, body: {} });
  assert.equal(bobOutput.status, 403);
  const created = await app.request('POST', '/matches/4821937/outputs', { token: alice.accessToken, body: { label: 'OBS main' } });
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const { token, id } = created.body.output;
  assert.ok(token.length >= 24);
  assert.equal(created.body.output.url, `https://ticker.acticossportsandevents.com/output/match/${token}`);

  const list = await app.request('GET', '/matches/4821937/outputs', { token: alice.accessToken });
  assert.equal(list.status, 200);
  assert.equal(list.body.items.length, 1);
  assert.ok(!JSON.stringify(list.body).includes(token), 'token is never listed again');
  assert.ok(!('token_hash' in list.body.items[0]));
  assert.equal(list.body.items[0].label, 'OBS main');

  // Stable token resolves to the assigned theme.
  let target = await resolveOutputRedirect(store, token, ctx.now);
  assert.equal(target, '/overlay/controller.html?slug=neon-strike&match=4821937&output=obs');
  assert.equal(await resolveOutputRedirect(store, 'not-a-real-token-xxxxxxxxxxxxxxxx', ctx.now), null);

  // Switching theme keeps the same URL but resolves to the new target.
  const builtIn = await app.request('PUT', '/matches/4821937/theme', { token: alice.accessToken, body: { slug: '' } });
  assert.equal(builtIn.status, 200);
  target = await resolveOutputRedirect(store, token, ctx.now);
  assert.equal(target, '/overlay/?match=4821937&output=obs');

  // Rollback goes to the previous distinct theme.
  const rolled = await app.request('POST', '/matches/4821937/theme/rollback', { token: alice.accessToken });
  assert.equal(rolled.status, 200, JSON.stringify(rolled.body));
  assert.equal(rolled.body.theme.slug, 'neon-strike');
  assert.equal(await resolveOutputRedirect(store, token, ctx.now), '/overlay/controller.html?slug=neon-strike&match=4821937&output=obs');
  const rolledBack = await app.request('POST', '/matches/4821937/theme/rollback', { token: alice.accessToken });
  assert.equal(rolledBack.status, 200);
  assert.equal(rolledBack.body.theme.slug, '');

  // Theme without earlier distinct assignment has no rollback target.
  await app.request('PUT', '/matches/5555555/theme', { token: alice.accessToken, body: { slug: 'lime-classic' } });
  const none = await app.request('POST', '/matches/5555555/theme/rollback', { token: alice.accessToken });
  assert.equal(none.status, 409);
  assert.equal(none.body.error.code, 'NO_THEME_HISTORY');

  // Revocation kills the output token; only the organiser can revoke.
  const bobRevoke = await app.request('DELETE', `/outputs/${id}`, { token: bob.accessToken });
  assert.equal(bobRevoke.status, 403);
  const revoked = await app.request('DELETE', `/outputs/${id}`, { token: alice.accessToken });
  assert.equal(revoked.status, 200);
  assert.equal(await resolveOutputRedirect(store, token, ctx.now), null);
  const again = await app.request('DELETE', `/outputs/${id}`, { token: alice.accessToken });
  assert.equal(again.status, 409);
  assert.equal(again.body.error.code, 'OUTPUT_ALREADY_REVOKED');
});

test('broadcast device pairing: code flow, scoped JWT, refresh rotation and revocation', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, alice, bob, store, advance } = ctx;

  const denied = await app.request('POST', '/matches/4821937/pairing', { token: bob.accessToken });
  assert.equal(denied.status, 403);
  const pairing = await app.request('POST', '/matches/4821937/pairing', { token: alice.accessToken });
  assert.equal(pairing.status, 201, JSON.stringify(pairing.body));
  const code = pairing.body.pairing.code;
  assert.match(code, /^\d{6}$/);
  assert.equal(pairing.body.pairing.expiresAt - ctx.now(), 600000);

  const badCode = await app.request('POST', '/broadcast/pair', { body: { code: '000000', name: 'OBS PC' } });
  assert.equal(badCode.status, 410);
  assert.equal(badCode.body.error.code, 'INVALID_PAIRING_CODE');

  const paired = await app.request('POST', '/broadcast/pair', {
    body: {
      code,
      name: 'OBS Venue PC',
      platform: 'win32',
      appVersion: '1.4.0',
      capabilities: { obs: true, vmix: false },
    },
  });
  assert.equal(paired.status, 201, JSON.stringify(paired.body));
  assert.equal(paired.body.device.matchId, '4821937');
  assert.equal(paired.body.tokenType, 'Bearer');
  const { accessToken, refreshToken } = paired.body;
  const payload = verifyDeviceToken(accessToken);
  assert.equal(payload.typ, 'broadcast-device');
  assert.equal(payload.sub, paired.body.device.id);
  assert.equal(payload.matchId, '4821937');

  // Pairing code is single use.
  const reuse = await app.request('POST', '/broadcast/pair', { body: { code, name: 'Second PC' } });
  assert.equal(reuse.status, 410);

  // Expired pairing code is rejected.
  const secondPairing = await app.request('POST', '/matches/4821937/pairing', { token: alice.accessToken });
  advance(11 * 60 * 1000);
  const expired = await app.request('POST', '/broadcast/pair', {
    body: { code: secondPairing.body.pairing.code, name: 'Late PC' },
  });
  assert.equal(expired.status, 410);

  // Device listing is organiser-only and never leaks tokens.
  const devicesBob = await app.request('GET', '/matches/4821937/devices', { token: bob.accessToken });
  assert.equal(devicesBob.status, 403);
  const devices = await app.request('GET', '/matches/4821937/devices', { token: alice.accessToken });
  assert.equal(devices.status, 200);
  assert.equal(devices.body.items.length, 1);
  assert.equal(devices.body.items[0].name, 'OBS Venue PC');
  assert.equal(devices.body.items[0].platform, 'win32');
  assert.ok(!JSON.stringify(devices.body).includes(accessToken));
  assert.ok(!JSON.stringify(devices.body).includes(refreshToken));
  assert.ok(!JSON.stringify(devices.body).includes('refresh'));

  // Refresh rotation: old token is invalidated.
  const refreshed = await app.request('POST', '/broadcast/device/refresh', { body: { refreshToken } });
  assert.equal(refreshed.status, 200, JSON.stringify(refreshed.body));
  assert.notEqual(refreshed.body.refreshToken, refreshToken);
  assert.equal(verifyDeviceToken(refreshed.body.accessToken).sub, paired.body.device.id);
  const oldRefresh = await app.request('POST', '/broadcast/device/refresh', { body: { refreshToken } });
  assert.equal(oldRefresh.status, 401);
  assert.equal(oldRefresh.body.error.code, 'INVALID_DEVICE_REFRESH');

  // Revoke: only organiser; revoked device can no longer refresh.
  const deviceId = paired.body.device.id;
  const revokeByBob = await app.request('DELETE', `/devices/${deviceId}`, { token: bob.accessToken });
  assert.equal(revokeByBob.status, 403);
  const revoked = await app.request('DELETE', `/devices/${deviceId}`, { token: alice.accessToken });
  assert.equal(revoked.status, 200);
  const afterRevoke = await app.request('POST', '/broadcast/device/refresh', {
    body: { refreshToken: refreshed.body.refreshToken },
  });
  assert.equal(afterRevoke.status, 401);
  assert.equal(afterRevoke.body.error.code, 'DEVICE_REVOKED');
  const revokeAgain = await app.request('DELETE', `/devices/${deviceId}`, { token: alice.accessToken });
  assert.equal(revokeAgain.status, 409);
  assert.equal(revokeAgain.body.error.code, 'DEVICE_ALREADY_REVOKED');

  const events = store.__state.broadcastAudit.map((a) => a.event);
  assert.ok(events.includes('device.paired'));
  assert.ok(events.includes('device.revoked'));
});
