import './env.js';

/**
 * Runtime configuration guards.
 *
 * Legacy defaults still exist so local development works out of the box, but
 * production/CI can demand real secrets with APP_ENV=production or
 * STRICT_CONFIG=1. Values are never logged — only key names and reasons.
 */
export const INSECURE_DEFAULTS = Object.freeze({
  JWT_SECRET: 'dev-secret-change-me',
  ADMIN_KEY: 'admin123',
  SYNC_KEY: 'cricket',
  REPLAY_BRIDGE_TOKEN: 'cricket-bridge',
});

export function isProduction(env = process.env) {
  const value = String(env.APP_ENV || env.NODE_ENV || '').toLowerCase();
  return value === 'production' || value === 'prod';
}

/**
 * Report weak or missing secrets without exposing their values.
 * @returns {{ key: string, reason: string }[]}
 */
export function detectWeakSecrets(env = process.env) {
  const issues = [];
  const check = (key, minLength) => {
    const value = env[key];
    if (!value) return issues.push({ key, reason: 'missing' });
    if (value === INSECURE_DEFAULTS[key]) return issues.push({ key, reason: 'default' });
    if (value.length < minLength) return issues.push({ key, reason: 'too-short' });
    return null;
  };
  check('JWT_SECRET', 32);
  check('ADMIN_KEY', 12);
  check('SYNC_KEY', 12);
  check('REPLAY_BRIDGE_TOKEN', 16);
  return issues;
}

/**
 * Validate the environment at boot.
 *
 * STRICT_CONFIG=1 makes boot fail on weak/default secrets (use this in CI and
 * after the owner has rotated every secret). Otherwise production logs an
 * error and development logs a warning, so an existing deployment is never
 * taken offline by a config rollout alone — secret rotation is an explicit
 * operational step documented in PROGRESS.md.
 */
export function validateStartupConfig(env = process.env, log = console) {
  const issues = detectWeakSecrets(env);
  if (!issues.length) return issues;
  const summary = issues.map((i) => `${i.key} (${i.reason})`).join(', ');
  const message =
    `Weak/default secrets in use: ${summary}. ` +
    'Set strong values in the environment (see backend/.env.example).';
  if (String(env.STRICT_CONFIG || '') === '1') throw new Error(message);
  if (isProduction(env)) {
    log.error?.(`[config] ${message} Set STRICT_CONFIG=1 to enforce at boot.`);
  } else {
    log.warn?.(`[config] ${message} Set STRICT_CONFIG=1 to fail fast.`);
  }
  return issues;
}

/**
 * ALLOWED_ORIGINS is an optional comma-separated allowlist. When unset, the
 * legacy open CORS behavior is preserved for existing clients.
 */
export function allowedOrigins(env = process.env) {
  const raw = String(env.ALLOWED_ORIGINS || '').trim();
  if (!raw) return null;
  return raw
    .split(',')
    .map((origin) => origin.trim())
    .filter(Boolean);
}
