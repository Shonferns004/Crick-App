import test from 'node:test';
import assert from 'node:assert/strict';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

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

  // Resend inside the 60 s cooldown is rejected.
  const cooldown = await app.request('POST', '/auth/otp/send', { body: { phone: '+919876543210' } });
  assert.equal(cooldown.status, 429);
  assert.equal(cooldown.body.error.code, 'OTP_COOLDOWN');
  assert.ok(cooldown.body.error.details.retryAfterSeconds >= 1);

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

  const onboard = await app.request('POST', '/auth/onboarding', {
    token: verified.body.accessToken,
    body: { name: 'OTP Player', username: 'otp_player', termsVersion: 'v1' },
  });
  assert.equal(onboard.status, 200, JSON.stringify(onboard.body));
  assert.equal(onboard.body.user.onboardingCompleted, true);
  assert.equal(onboard.body.user.username, 'otp_player');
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
  const { store, app, advance } = await setup();
  const first = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
  assert.equal(first.status, 202);

  const early = await app.request('POST', '/auth/otp/resend', {
    body: { challengeId: first.body.challengeId },
  });
  assert.equal(early.status, 429);
  assert.equal(early.body.error.code, 'OTP_COOLDOWN');

  advance(61_000);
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

test('OTP request limits per phone block abuse', async () => {
  const { app, advance } = await setup();
  for (let i = 0; i < 5; i += 1) {
    const res = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
    assert.equal(res.status, 202, `send ${i + 1} failed`);
    advance(61_000);
  }
  const blocked = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
  assert.equal(blocked.status, 429);
  assert.equal(blocked.body.error.code, 'RATE_LIMITED');
  assert.match(blocked.body.error.message, /Too many codes/);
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
