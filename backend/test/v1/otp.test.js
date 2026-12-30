import test from 'node:test';
import assert from 'node:assert/strict';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';
import { isTestPhone, testLoginCode } from '../../src/v1/otp.js';

async function setup(env = {}) {
  const store = createMemoryStore();
  let clock = 1_700_000_000_000;
  const app = await startTestApp({
    store,
    env,
    now: () => clock,
    otpRandomInt: () => 123456,
  });
  return {
    store,
    app,
    advance: (ms) => {
      clock += ms;
    },
  };
}

test('OTP send stores only a digest, clears queue payload, verifies and onboards', async () => {
  const { store, app, advance } = await setup();

  const invalid = await app.request('POST', '/auth/otp/send', { body: { phone: '123' } });
  assert.equal(invalid.status, 422);
  assert.equal(invalid.body.error.code, 'VALIDATION_FAILED');

  const sent = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
  assert.equal(sent.status, 202, JSON.stringify(sent.body));
  assert.equal(sent.body.ok, true);
  assert.ok(sent.body.challengeId.startsWith('otp_'));
  assert.ok(!JSON.stringify(sent.body).includes('123456'), 'code must never be returned');
  assert.ok(!JSON.stringify(sent.body).includes('9876543210'), 'full phone must not be echoed');

  const challenge = store.__state.otpChallenges[0];
  assert.equal(challenge.phone_e164, '+919876543210');
  assert.equal(challenge.digest.length, 64);
  assert.ok(!JSON.stringify(challenge).includes('123456'), 'challenge stores digest only');
  assert.equal(challenge.delivery_status, 'accepted');
  assert.equal(challenge.attempts, 0);

  const job = store.__state.jobs[0];
  assert.equal(job.category, 'AUTH_OTP');
  assert.equal(job.status, 'accepted');
  assert.equal(job.payload_enc, null, 'plaintext OTP payload cleared after send');
  assert.equal(job.priority, 1);
  assert.equal(job.max_attempts, 1);
  assert.equal(store.__state.jobAttempts.length, 1);

  // Dev mock delivered the message with the code (dev-only sink).
  assert.equal(store.__state.jobs.length, 1);

  // Wrong code increments attempts and stays generic.
  const wrong = await app.request('POST', '/auth/otp/verify', {
    body: { challengeId: sent.body.challengeId, code: '000000' },
  });
  assert.equal(wrong.status, 400);
  assert.equal(wrong.body.error.code, 'OTP_INVALID');
  assert.equal(wrong.body.error.message, 'Invalid or expired code');
  assert.equal(store.__state.otpChallenges[0].attempts, 1);

  // Correct code creates the account, marks phone verified and starts a session.
  const verified = await app.request('POST', '/auth/otp/verify', {
    body: { challengeId: sent.body.challengeId, code: '123456' },
  });
  assert.equal(verified.status, 200, JSON.stringify(verified.body));
  assert.equal(verified.body.newUser, true);
  assert.equal(verified.body.onboardingRequired, true);
  assert.ok(verified.body.accessToken && verified.body.refreshToken);
  assert.equal(verified.body.user.phoneE164, '+919876543210');
  assert.ok(!('password_hash' in verified.body.user));
  assert.ok(verified.body.user.email.endsWith('@phone.actiscore.local'));
  assert.equal(store.__state.otpChallenges[0].consumed_at > 0, true);
  assert.ok(store.__state.users.some((u) => u.phone_e164 === '+919876543210' && u.phone_verified_at > 0));

  // Reusing the consumed code fails.
  const replay = await app.request('POST', '/auth/otp/verify', {
    body: { challengeId: sent.body.challengeId, code: '123456' },
  });
  assert.equal(replay.status, 400);
  assert.equal(replay.body.error.code, 'OTP_INVALID');

  // Access token works on /me; onboarding completes required profile.
  const meBefore = await app.request('GET', '/me', { token: verified.body.accessToken });
  assert.equal(meBefore.status, 200);
  assert.equal(meBefore.body.user.onboardingCompleted, false);

  // Email is mandatory while creating the player profile.
  const noEmail = await app.request('POST', '/auth/onboarding', {
    token: verified.body.accessToken,
    body: { name: 'OTP Player', username: 'otp_player', termsVersion: 'v1' },
  });
  assert.equal(noEmail.status, 422);
  assert.equal(noEmail.body.error.details.field, 'email');

  const onboard = await app.request('POST', '/auth/onboarding', {
    token: verified.body.accessToken,
    body: {
      name: 'OTP Player',
      username: 'otp_player',
      email: 'OTP.Player@Example.com',
      termsVersion: 'v1',
    },
  });
  assert.equal(onboard.status, 200, JSON.stringify(onboard.body));
  assert.equal(onboard.body.user.onboardingCompleted, true);
  assert.equal(onboard.body.user.username, 'otp_player');
  assert.equal(onboard.body.user.email, 'otp.player@example.com');
  assert.equal(onboard.body.user.termsVersion, 'v1');

  // The same phone returns the same account (restore), not a duplicate.
  advance(61_000);
  const secondSend = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
  assert.equal(secondSend.status, 202);
  const secondVerify = await app.request('POST', '/auth/otp/verify', {
    body: { phone: '9876543210', code: '123456' },
  });
  assert.equal(secondVerify.status, 200);
  assert.equal(secondVerify.body.newUser, false);
  assert.equal(secondVerify.body.user.id, verified.body.user.id);
  assert.equal(secondVerify.body.onboardingRequired, false);
  assert.equal(store.__state.users.filter((u) => u.phone_e164 === '+919876543210').length, 1);

  await app.close();
});

test('OTP resend supersedes the old challenge and enforces expiry and attempt limits', async () => {
  const { store, app, advance } = await setup({ OTP_LIMITS: '1' });
  const first = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
  assert.equal(first.status, 202);

  // Resend waits for its cooldown, and the app is told when it may.
  assert.equal(first.body.resendAt, 1_700_000_000_000 + 60_000);
  const early = await app.request('POST', '/auth/otp/resend', {
    body: { challengeId: first.body.challengeId },
  });
  assert.equal(early.status, 429, JSON.stringify(early.body));
  assert.equal(early.body.error.code, 'OTP_RESEND_WAIT');
  assert.equal(early.body.error.message, 'Please wait 60 seconds before asking for a new code.');
  advance(30_000);
  const stillEarly = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
  assert.equal(stillEarly.status, 429, 'a fresh send waits too');
  assert.equal(stillEarly.body.error.message, 'Please wait 30 seconds before asking for a new code.');

  advance(31_000);
  const resent = await app.request('POST', '/auth/otp/resend', {
    body: { challengeId: first.body.challengeId },
  });
  assert.equal(resent.status, 202, JSON.stringify(resent.body));
  assert.notEqual(resent.body.challengeId, first.body.challengeId);

  // Old challenge cannot be verified after being superseded.
  const oldCode = await app.request('POST', '/auth/otp/verify', {
    body: { challengeId: first.body.challengeId, code: '123456' },
  });
  assert.equal(oldCode.status, 400);

  // Attempt limit: 5 wrong tries burn the challenge.
  for (let i = 0; i < 5; i += 1) {
    const wrong = await app.request('POST', '/auth/otp/verify', {
      body: { challengeId: resent.body.challengeId, code: '000000' },
    });
    assert.equal(wrong.status, 400);
  }
  const afterLimit = await app.request('POST', '/auth/otp/verify', {
    body: { challengeId: resent.body.challengeId, code: '123456' },
  });
  assert.equal(afterLimit.status, 400);
  assert.equal(store.__state.otpChallenges.find((c) => c.id === resent.body.challengeId).attempts, 5);

  // Expiry: a fresh challenge past ttl cannot be verified.
  advance(61_000);
  const third = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
  assert.equal(third.status, 202);
  advance(301_000);
  const expired = await app.request('POST', '/auth/otp/verify', {
    body: { challengeId: third.body.challengeId, code: '123456' },
  });
  assert.equal(expired.status, 400);
  assert.equal(expired.body.error.message, 'Invalid or expired code');

  await app.close();
});

test('a number gets at most 5 codes an hour, and a network 15', async (t) => {
  const { app, advance } = await setup({ OTP_LIMITS: '1' });
  t.after(() => app.close());
  const send = (phone) => app.request('POST', '/auth/otp/send', { body: { phone } });
  for (let i = 0; i < 5; i += 1) {
    const res = await send('9876543210');
    assert.equal(res.status, 202, `send ${i + 1}: ${JSON.stringify(res.body)}`);
    advance(61_000);
  }
  const sixth = await send('9876543210');
  assert.equal(sixth.status, 429);
  assert.equal(sixth.body.error.code, 'OTP_LIMIT_REACHED');
  assert.match(sixth.body.error.message, /^Too many codes were asked for this number\. Please try again in 55 minutes\.$/);
  assert.equal(sixth.body.error.details.retryAfterSeconds, 3600 - 5 * 61);
  advance(3600_000);
  assert.equal((await send('9876543210')).status, 202, 'free again after an hour');

  // Other numbers from the same network: 15 an hour in all.
  advance(3600_001);
  for (let i = 0; i < 15; i += 1) {
    const res = await send(`98765432${String(i).padStart(2, '0')}`);
    assert.equal(res.status, 202, `network send ${i + 1}: ${JSON.stringify(res.body)}`);
  }
  const blocked = await send('9123456789');
  assert.equal(blocked.status, 429);
  assert.match(blocked.body.error.message, /from this network/);
});

test('a code that was never delivered or was used does not hold back the next one', async () => {
  const { store, app } = await setup({ OTP_LIMITS: '1' });
  const sent = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
  assert.equal(sent.status, 202);
  const verified = await app.request('POST', '/auth/otp/verify', {
    body: { challengeId: sent.body.challengeId, code: '123456' },
  });
  assert.equal(verified.status, 200);
  // Logged out and back in a moment later.
  assert.equal((await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } })).status, 202);
  store.__state.otpChallenges.at(-1).delivery_status = 'failed';
  assert.equal((await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } })).status, 202);
  await app.close();
});

test('limits are off unless OTP_LIMITS=1: codes and resends right away', async () => {
  const { app } = await setup();
  let last;
  for (let i = 0; i < 8; i += 1) {
    last = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
    assert.equal(last.status, 202, `send ${i + 1} failed: ${JSON.stringify(last.body)}`);
  }
  const resent = await app.request('POST', '/auth/otp/resend', { body: { challengeId: last.body.challengeId } });
  assert.equal(resent.status, 202, JSON.stringify(resent.body));
  // The app may offer "Resend" at once: resendAt is the moment the code was sent.
  assert.equal(resent.body.expiresAt - resent.body.resendAt, 300_000);
  await app.close();
});

test('test numbers are never limited', async () => {
  const { app } = await setup({ TEST_LOGIN_CODE: '246810', OTP_LIMITS: '1' });
  for (let i = 0; i < 8; i += 1) {
    const res = await app.request('POST', '/auth/otp/send', { body: { phone: '1000000001' } });
    assert.equal(res.status, 202, `send ${i + 1}`);
    assert.equal(res.body.resendAt, 1_700_000_000_000, 'no countdown either');
    const again = await app.request('POST', '/auth/otp/resend', { body: { challengeId: res.body.challengeId } });
    assert.equal(again.status, 202);
  }
  await app.close();
});

test('production without a routed provider fails closed and never verifies', async () => {
  const { store, app } = await setup({ APP_ENV: 'production' });
  const sent = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
  assert.equal(sent.status, 503);
  assert.equal(sent.body.error.code, 'UNAVAILABLE');
  assert.ok(!JSON.stringify(sent.body).includes('123456'));

  const challenge = store.__state.otpChallenges[0];
  assert.ok(challenge.superseded_at > 0, 'undelivered challenge is expired');
  assert.equal(store.__state.jobs[0].status, 'failed');
  assert.equal(store.__state.jobs[0].payload_enc, null);

  const verify = await app.request('POST', '/auth/otp/verify', {
    body: { challengeId: challenge.id, code: '123456' },
  });
  assert.equal(verify.status, 400);
  await app.close();
});

test('a live server with the test switch logs in test numbers only', async () => {
  const { app } = await setup({ APP_ENV: 'production', TEST_LOGIN_CODE: '246810', TEST_LOGIN_IN_PRODUCTION: '1' });
  const sent = await app.request('POST', '/auth/otp/send', { body: { phone: '1000000001' } });
  assert.equal(sent.status, 202, JSON.stringify(sent.body));
  const verify = await app.request('POST', '/auth/otp/verify', { body: { challengeId: sent.body.challengeId, code: '246810' } });
  assert.equal(verify.status, 200, JSON.stringify(verify.body));
  assert.ok(verify.body.accessToken);
  // A real number still needs a real WhatsApp code; without a provider it fails closed.
  const real = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
  assert.equal(real.status, 503);
  await app.close();
});

test('test numbers log in, log out and log in again with the fixed code', async () => {
  const { store, app, advance } = await setup({ TEST_LOGIN_CODE: '246810' });
  const login = async (phone, code) => {
    const sent = await app.request('POST', '/auth/otp/send', { body: { phone } });
    assert.equal(sent.status, 202, JSON.stringify(sent.body));
    assert.ok(!JSON.stringify(sent.body).includes('246810'));
    return app.request('POST', '/auth/otp/verify', { body: { challengeId: sent.body.challengeId, code } });
  };
  const first = await login('1000000001', '246810');
  assert.equal(first.status, 200, JSON.stringify(first.body));
  assert.equal(first.body.onboardingRequired, true);
  assert.equal(store.__state.jobs.length, 0, 'no WhatsApp message for test numbers');
  const setupDone = await app.request('POST', '/auth/onboarding', {
    token: first.body.accessToken,
    body: { name: 'Test One', username: 'test_one', email: 'one@example.com' },
  });
  assert.equal(setupDone.status, 200, JSON.stringify(setupDone.body));

  await app.request('POST', '/auth/logout', { body: { refreshToken: first.body.refreshToken } });
  const stale = await app.request('POST', '/auth/refresh', { body: { refreshToken: first.body.refreshToken } });
  assert.equal(stale.status, 401);

  const again = await login('+91 10000 00001', '246810');
  assert.equal(again.body.newUser, false);
  assert.equal(again.body.onboardingRequired, false);
  assert.equal(again.body.user.username, 'test_one');

  assert.equal((await login('1000000001', '111111')).status, 400);
  // Real numbers never accept the test code.
  assert.equal((await login('9876543210', '246810')).status, 400);
  advance(61_000);
  assert.equal((await login('9876543210', '123456')).status, 200);
  await app.close();
});

test('test numbers do not work on a production server or without the setting', () => {
  assert.equal(testLoginCode({ TEST_LOGIN_CODE: '246810', APP_ENV: 'production' }), '');
  assert.equal(testLoginCode({ TEST_LOGIN_CODE: '246810', NODE_ENV: 'production' }), '');
  assert.equal(testLoginCode({}), '');
  assert.equal(testLoginCode({ TEST_LOGIN_CODE: '12' }), '');
  assert.equal(testLoginCode({ TEST_LOGIN_CODE: '246810', APP_ENV: 'development' }), '246810');
  // A live server allows them only with its own switch, for a test round.
  assert.equal(
    testLoginCode({ TEST_LOGIN_CODE: '246810', APP_ENV: 'production', TEST_LOGIN_IN_PRODUCTION: '1' }),
    '246810',
  );
  assert.equal(testLoginCode({ TEST_LOGIN_CODE: '246810', APP_ENV: 'production', TEST_LOGIN_IN_PRODUCTION: '0' }), '');
  for (const phone of ['+919876543210', '+911000000000', '+9110000000010', '+9211000000001']) {
    assert.equal(isTestPhone(phone), false, phone);
  }
  assert.equal(isTestPhone('+911000000999'), true);
});
