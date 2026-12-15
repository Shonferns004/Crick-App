import test from 'node:test';
import assert from 'node:assert/strict';
import {
  INSECURE_DEFAULTS,
  allowedOrigins,
  detectWeakSecrets,
  isProduction,
  validateStartupConfig,
} from '../../src/config.js';

const STRONG = {
  JWT_SECRET: 'j'.repeat(48),
  ADMIN_KEY: 'a'.repeat(24),
  SYNC_KEY: 's'.repeat(24),
  REPLAY_BRIDGE_TOKEN: 'b'.repeat(32),
};

test('detectWeakSecrets reports missing and default keys without exposing values', () => {
  const issues = detectWeakSecrets({});
  assert.deepEqual(
    issues.map((i) => i.key).sort(),
    ['ADMIN_KEY', 'JWT_SECRET', 'REPLAY_BRIDGE_TOKEN', 'SYNC_KEY'],
  );
  assert.ok(issues.every((i) => i.reason === 'missing'));

  const defaults = detectWeakSecrets({ ...INSECURE_DEFAULTS });
  assert.ok(defaults.every((i) => i.reason === 'default'));
});

test('detectWeakSecrets rejects short values and accepts strong ones', () => {
  const short = detectWeakSecrets({
    ...STRONG,
    JWT_SECRET: 'abc123',
    ADMIN_KEY: 'x',
  });
  assert.deepEqual(short, [
    { key: 'JWT_SECRET', reason: 'too-short' },
    { key: 'ADMIN_KEY', reason: 'too-short' },
  ]);
  assert.deepEqual(detectWeakSecrets(STRONG), []);
});

test('validateStartupConfig throws only when STRICT_CONFIG=1', () => {
  const env = { ...STRONG, JWT_SECRET: 'abc123', STRICT_CONFIG: '1' };
  assert.throws(() => validateStartupConfig(env, { warn() {}, error() {} }), (err) => {
    assert.match(err.message, /JWT_SECRET/);
    assert.match(err.message, /too-short/);
    assert.ok(!err.message.includes('abc123'), 'must never echo secret values');
    return true;
  });

  assert.throws(
    () => validateStartupConfig({ ...INSECURE_DEFAULTS, STRICT_CONFIG: '1' }, { warn() {} }),
    /Weak\/default secrets/,
  );

  // Strong config passes silently in strict mode too.
  assert.deepEqual(
    validateStartupConfig({ ...STRONG, APP_ENV: 'production', STRICT_CONFIG: '1' }),
    [],
  );
});

test('validateStartupConfig logs error in production without crashing, warns in development', () => {
  const prodErrors = [];
  const issues = validateStartupConfig(
    { ...INSECURE_DEFAULTS, APP_ENV: 'production' },
    { warn() {}, error: (m) => prodErrors.push(m) },
  );
  assert.equal(issues.length, 4);
  assert.equal(prodErrors.length, 1);
  assert.match(prodErrors[0], /Weak\/default secrets/);
  assert.ok(!prodErrors[0].includes(INSECURE_DEFAULTS.ADMIN_KEY));

  const warnings = [];
  const devIssues = validateStartupConfig({}, { warn: (m) => warnings.push(m), error() {} });
  assert.equal(devIssues.length, 4);
  assert.equal(warnings.length, 1);
  assert.match(warnings[0], /Weak\/default secrets/);
});

test('isProduction understands APP_ENV and NODE_ENV', () => {
  assert.equal(isProduction({ APP_ENV: 'production' }), true);
  assert.equal(isProduction({ NODE_ENV: 'production' }), true);
  assert.equal(isProduction({ APP_ENV: 'development' }), false);
  assert.equal(isProduction({}), false);
});

test('allowedOrigins parses allowlist and keeps legacy open CORS when unset', () => {
  assert.equal(allowedOrigins({}), null);
  assert.equal(allowedOrigins({ ALLOWED_ORIGINS: '  ' }), null);
  assert.deepEqual(
    allowedOrigins({ ALLOWED_ORIGINS: 'https://a.example, https://b.example ' }),
    ['https://a.example', 'https://b.example'],
  );
});
