import test from 'node:test';
import assert from 'node:assert/strict';
import jwt from 'jsonwebtoken';
import { createMemoryStore } from './helpers/memoryStore.js';
import { createSessionService } from '../../src/v1/sessions.js';
import { sha256 } from '../../src/v1/http.js';

const SECRET = 'unit-test-secret-0123456789abcdef0123456789';
const DAY = 24 * 60 * 60 * 1000;

function setup({ start = 1_700_000_000_000 } = {}) {
  const store = createMemoryStore();
  const user = store.seedUser({ id: 'u_a', name: 'Alice', email: 'alice@example.com', role: 'player' });
  let clock = start;
  const sessions = createSessionService({
    store,
    secret: SECRET,
    env: { AUTH_ACCESS_TTL_SECONDS: '900', AUTH_REFRESH_TTL_DAYS: '30' },
    now: () => clock,
  });
  return {
    store,
    user,
    sessions,
    advance: (ms) => {
      clock += ms;
    },
  };
}

test('createSession returns a short access JWT and stores only a refresh hash', async () => {
  const { store, user, sessions } = setup();
  const result = await sessions.createSession({ user, userAgent: 'test-agent', ipHash: 'ip' });
  assert.equal(result.tokenType, 'Bearer');
  assert.equal(result.expiresIn, 900);
  assert.ok(result.refreshToken.length >= 64);
  assert.equal(store.__state.sessions.length, 1);
  const row = store.__state.sessions[0];
  assert.equal(row.refresh_hash, sha256(result.refreshToken));
  assert.notEqual(row.refresh_hash, result.refreshToken);

  const payload = jwt.verify(result.accessToken, SECRET);
  assert.equal(payload.sub, 'u_a');
  assert.equal(payload.typ, 'access');
  assert.equal(payload.sid, result.session.id);
  assert.equal(payload.role, 'player');
  assert.equal(sessions.verifyAccessToken(result.accessToken).sid, row.id);
});

test('legacy tokens without typ=access are rejected by v1 auth', () => {
  const { sessions } = setup();
  const legacy = jwt.sign({ sub: 'u_a', name: 'Alice', role: 'player' }, SECRET, { expiresIn: '30d' });
  assert.throws(() => sessions.verifyAccessToken(legacy), /Invalid access token/);
  assert.throws(() => sessions.verifyAccessToken('not-a-token'), /Invalid or expired/);
});

test('refresh rotates the token and reuse revokes the whole family', async () => {
  const { store, user, sessions } = setup();
  const first = await sessions.createSession({ user });
  const second = await sessions.rotate(first.refreshToken);
  assert.notEqual(second.refreshToken, first.refreshToken);
  assert.notEqual(second.session.id, first.session.id);
  assert.equal(second.session.id !== first.session.id, true);
  assert.equal(store.__state.sessions.length, 2);
  assert.equal(store.__state.sessions[0].revoked_reason, 'rotated');

  // Presenting the rotated (old) token again is treated as theft.
  await assert.rejects(() => sessions.rotate(first.refreshToken), /no longer valid/);
  assert.equal(store.__state.sessions.length, 2);
  assert.ok(store.__state.sessions.every((s) => s.revoked_at), 'all family sessions revoked');

  // The previously valid new token is now dead too.
  await assert.rejects(() => sessions.rotate(second.refreshToken), /no longer valid/);
});

test('expired and unknown refresh tokens are rejected', async () => {
  const { user, sessions, advance } = setup();
  const first = await sessions.createSession({ user });
  advance(31 * DAY);
  await assert.rejects(() => sessions.rotate(first.refreshToken), /expired/);
  await assert.rejects(() => sessions.rotate('f'.repeat(64)), /Invalid refresh token/);
  await assert.rejects(() => sessions.rotate('short'), /Invalid refresh token/);
});

test('suspended users cannot refresh and lose their sessions', async () => {
  const { store, user, sessions } = setup();
  const first = await sessions.createSession({ user });
  store.__state.users[0].suspended_at = Date.now();
  await assert.rejects(() => sessions.rotate(first.refreshToken), /Account is not available/);
  assert.ok(store.__state.sessions.every((s) => s.revoked_reason === 'account_unavailable'));
});

test('logout, logout-all, session listing and revocation are scoped to the owner', async () => {
  const { store, user, sessions } = setup();
  const otherUser = store.seedUser({ id: 'u_b', name: 'Bob', email: 'bob@example.com' });
  const a1 = await sessions.createSession({ user });
  const a2 = await sessions.createSession({ user });
  const b1 = await sessions.createSession({ user: otherUser });

  const list = await sessions.listSessions('u_a', a1.session.id);
  assert.equal(list.length, 2);
  assert.equal(list.filter((s) => s.current).length, 1);
  assert.ok(list.every((s) => !('user_id' in s) && !('refresh_hash' in s)));

  // Alice cannot revoke Bob's session.
  await assert.rejects(() => sessions.revokeSession('u_a', b1.session.id), /Session not found/);
  await sessions.revokeSession('u_a', a2.session.id);
  await assert.rejects(() => sessions.rotate(a2.refreshToken), /no longer valid/);
  assert.equal((await sessions.rotate(a1.refreshToken)).tokenType, 'Bearer');

  await sessions.logout(b1.refreshToken);
  await assert.rejects(() => sessions.rotate(b1.refreshToken), /no longer valid/);

  const result = await sessions.logoutAll('u_a');
  assert.equal(result.ok, true);
  assert.equal(result.revoked, 1); // only the rotated-in active session remains
});
