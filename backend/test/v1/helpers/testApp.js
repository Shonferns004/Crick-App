import express from 'express';
import { createV1Router } from '../../../src/v1/router.js';

const TEST_CREDENTIAL_SECRET = 'test-credential-encryption-key-0123456789';
const TEST_OTP_HMAC = 'test-otp-hmac-key-0123456789';

/** Boot the v1 router on an ephemeral port for real HTTP tests. */
export async function startTestApp({
  store,
  secret = 'test-secret-0123456789abcdef0123456789abcdef',
  env = {},
  now,
  fetchImpl,
  legacyBaileys,
  otpRandomInt,
  onScoreCommitted,
  onPointsChanged,
  mediaStorage,
} = {}) {
  const app = express();
  const mergedEnv = {
    AUTH_ACCESS_TTL_SECONDS: '900',
    AUTH_REFRESH_TTL_DAYS: '30',
    APP_ENV: 'test',
    NODE_ENV: 'test',
    JWT_SECRET: secret,
    CREDENTIAL_ENCRYPTION_KEY: TEST_CREDENTIAL_SECRET,
    OTP_HMAC_KEY: TEST_OTP_HMAC,
    ...env,
  };
  const router = createV1Router({
      store,
      secret,
      env: mergedEnv,
      now,
      fetchImpl,
      legacyBaileys,
      otpRandomInt,
      onScoreCommitted,
      onPointsChanged,
      mediaStorage,
      logger: { error() {}, warn() {}, log() {} },
    });
  app.use('/api/v1', router);
  const server = await new Promise((resolve) => {
    const s = app.listen(0, '127.0.0.1', () => resolve(s));
  });
  const base = `http://127.0.0.1:${server.address().port}/api/v1`;

  async function request(method, path, { token, body, headers = {}, rawBody } = {}) {
    const res = await fetch(`${base}${path}`, {
      method,
      headers: {
        ...(body !== undefined ? { 'content-type': 'application/json' } : {}),
        ...(token ? { authorization: `Bearer ${token}` } : {}),
        ...headers,
      },
      body: rawBody !== undefined ? rawBody : body !== undefined ? JSON.stringify(body) : undefined,
    });
    let json = null;
    let text = null;
    const contentType = res.headers.get('content-type') || '';
    if (contentType.includes('application/json')) {
      try {
        json = await res.json();
      } catch {
        json = null;
      }
    } else {
      try {
        text = await res.text();
      } catch {
        text = null;
      }
    }
    return { status: res.status, body: json, text, headers: res.headers };
  }

  return {
    request,
    fixtureHooks: router.fixtureHooks,
    background: router.background,
    secret,
    base,
    env: mergedEnv,
    credentialSecret: TEST_CREDENTIAL_SECRET,
    otpHmacKey: TEST_OTP_HMAC,
    close: () => new Promise((resolve) => server.close(resolve)),
  };
}
