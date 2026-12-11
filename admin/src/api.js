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
    throw new Error(body.error || `HTTP ${res.status}`);
  }
  return res.json();
}

export const fmtDate = (ms) => (ms ? new Date(ms).toLocaleString() : '—');
