const BASE_KEY = 'crikapp_admin_base';
const KEY_KEY = 'crikapp_admin_key';

export function defaultBase() {
  return (
    localStorage.getItem(BASE_KEY) || 'https://ticker.acticossportsandevents.com'
  );
}

export function savedKey() {
  return localStorage.getItem(KEY_KEY) || '';
}

export function persist(base, key) {
  localStorage.setItem(BASE_KEY, base);
  localStorage.setItem(KEY_KEY, key);
}

export function clearSession() {
  localStorage.removeItem(KEY_KEY);
}

export async function adminLogin(base, key) {
  const res = await fetch(`${base}/api/admin/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ key }),
  });
  if (!res.ok) throw new Error('Wrong admin key');
  return true;
}

export async function api(base, path, options = {}) {
  const res = await fetch(`${base}/api${path}`, {
    ...options,
    headers: {
      'Content-Type': 'application/json',
      'X-Admin-Key': savedKey(),
      ...(options.headers || {}),
    },
  });

  if (res.status === 401) {
    const error = new Error('Session expired');
    error.status = 401;
    throw error;
  }
  if (!res.ok) {
    const body = await res.json().catch(() => ({}));
    const error = new Error(body.error || `HTTP ${res.status}`);
    error.status = res.status;
    error.code = body.code;
    throw error;
  }
  return res.json();
}

export const fmtDate = (ms) => (ms ? new Date(ms).toLocaleString() : '—');

/* ---------------------------------------------- V2 individual admin (MFA) */

const ADMIN_TOKEN_KEY = 'actiscore_admin_v1_token';

export function savedAdminToken() {
  return localStorage.getItem(ADMIN_TOKEN_KEY) || '';
}

export function persistAdminToken(token) {
  if (token) localStorage.setItem(ADMIN_TOKEN_KEY, token);
  else localStorage.removeItem(ADMIN_TOKEN_KEY);
}

async function v1Request(base, method, path, { body, token, stepUp } = {}) {
  const headers = { accept: 'application/json' };
  if (body !== undefined) headers['content-type'] = 'application/json';
  // The control-room shell already authenticated with the admin key; reuse it
  // so v2 tabs open directly without a second individual-admin sign-in.
  const key = savedKey();
  if (key && !token) headers['x-admin-key'] = key;
  if (token) headers.authorization = `Bearer ${token}`;
  if (stepUp) headers['x-admin-totp'] = String(stepUp);
  const res = await fetch(
    `${String(base).replace(/\/+$/, '')}/api/v1${path}`,
    {
      method,
      headers,
      body: body !== undefined ? JSON.stringify(body) : undefined,
    },
  );
  const payload = await res.json().catch(() => ({}));
  if (!res.ok) {
    const err = new Error(payload?.error?.message || `HTTP ${res.status}`);
    err.status = res.status;
    err.code = payload?.error?.code || 'ERROR';
    err.details = payload?.error?.details ?? null;
    throw err;
  }
  return payload;
}

export async function adminV1Login(base, { username, password, totp }) {
  return v1Request(base, 'POST', '/admin/auth/login', {
    body: { username, password, totp },
  });
}

/**
 * Call /api/v1/admin/* from the control room. Uses the saved admin key from
 * the outer shell sign-in, so all v2 tabs show immediately (no separate
 * individual-admin login / TOTP prompt). The backend still accepts individual
 * admin tokens for future hardening.
 */
export async function adminV1Api(base, method, path, { body } = {}) {
  return v1Request(base, method, `/admin${path}`, { body });
}
