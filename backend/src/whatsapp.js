import {
  Browsers,
  BufferJSON,
  DisconnectReason,
  initAuthCreds,
  makeCacheableSignalKeyStore,
  makeWASocket,
} from '@whiskeysockets/baileys';
import pino from 'pino';
import QRCode from 'qrcode';

import { newId, now, one, q } from './db.js';

// Hosted (Render/Linux) keeps the existing 'crikapp' session; a Windows local
// dev backend gets its own session id so it can never clash with production
// even if someone connects it manually.
const SESSION_ID =
  process.env.WHATSAPP_SESSION || (process.platform === 'win32' ? 'local-dev' : 'crikapp');
const ENABLED = String(process.env.WHATSAPP_ENABLED ?? '1') !== '0';
const COUNTRY_CODE = String(process.env.WHATSAPP_COUNTRY_CODE || '91');
const SEND_DELAY_MS = Math.max(
  500,
  Number(process.env.WHATSAPP_SEND_DELAY_MS) || 1800,
);
const DAILY_LIMIT = Math.max(1, Number(process.env.WHATSAPP_DAILY_LIMIT) || 200);

const logger = pino({ level: process.env.WHATSAPP_LOG_LEVEL || 'silent' });

const status = {
  state: ENABLED ? 'offline' : 'disabled',
  phone: null,
  qrDataUrl: null,
  error: null,
  startedAt: null,
  connectedAt: null,
};

let socket = null;
let starting = null;
let qr = null;
let manualClose = false;
let reconnectTimer = null;
let queueBusy = false;
let socketGeneration = 0;

/**
 * Only one server instance may own a WhatsApp session at a time. A database
 * lease (job_leases row) is renewed every 10s and expires after 30s if the
 * process dies, so overlapping Render deploys / duplicate services wait instead
 * of fighting over the same creds ("Stream Errored (conflict)", code 440).
 * Table-based lease works reliably even through Supabase/PgBouncer pooling.
 */
const SESSION_LOCK_NAME = `whatsapp_session:${SESSION_ID}`;
const SESSION_LOCK_OWNER = `wa_${process.pid}_${Math.random().toString(36).slice(2, 10)}`;
const SESSION_LOCK_TTL_MS = 30_000;
let lockHeld = false;
let lockRenewTimer = null;

function startLockRenewal() {
  if (lockRenewTimer) clearInterval(lockRenewTimer);
  lockRenewTimer = setInterval(async () => {
    try {
      const timestamp = now();
      const renewed = await one(
        `UPDATE job_leases SET lease_until = $3, updated_at = $4
         WHERE name = $1 AND owner = $2 RETURNING owner`,
        [SESSION_LOCK_NAME, SESSION_LOCK_OWNER, timestamp + SESSION_LOCK_TTL_MS, timestamp],
      );
      if (!renewed) {
        console.error('[whatsapp] lost session lease to another instance; closing socket');
        lockHeld = false;
        if (lockRenewTimer) {
          clearInterval(lockRenewTimer);
          lockRenewTimer = null;
        }
        const current = socket;
        socket = null;
        if (current) {
          try {
            current.end(new Error('session lease lost'));
          } catch {
            /* ignore */
          }
        }
        status.state = 'disconnected';
        status.error = 'WhatsApp session moved to another instance';
        scheduleReconnect();
      }
    } catch (err) {
      console.warn(`[whatsapp] session lease renewal failed: ${err.message}`);
    }
  }, 10_000);
  if (typeof lockRenewTimer.unref === 'function') lockRenewTimer.unref();
}

async function ensureSessionLock() {
  if (lockHeld) return true;
  const timestamp = now();
  const row = await one(
    `INSERT INTO job_leases (name, owner, lease_until, fencing_epoch, updated_at)
     VALUES ($1, $2, $3, 1, $4)
     ON CONFLICT (name) DO UPDATE
       SET owner = EXCLUDED.owner,
           lease_until = EXCLUDED.lease_until,
           fencing_epoch = job_leases.fencing_epoch + 1,
           updated_at = EXCLUDED.updated_at
     WHERE job_leases.lease_until <= $4 OR job_leases.owner = EXCLUDED.owner
     RETURNING owner`,
    [SESSION_LOCK_NAME, SESSION_LOCK_OWNER, timestamp + SESSION_LOCK_TTL_MS, timestamp],
  );
  if (!row || row.owner !== SESSION_LOCK_OWNER) return false;
  lockHeld = true;
  startLockRenewal();
  console.log(
    `[whatsapp] acquired session lease (session=${SESSION_ID}, pid=${process.pid}, instance=${process.env.RENDER_INSTANCE_ID || 'local'})`,
  );
  return true;
}

async function releaseSessionLock() {
  if (lockRenewTimer) {
    clearInterval(lockRenewTimer);
    lockRenewTimer = null;
  }
  if (!lockHeld) return;
  lockHeld = false;
  try {
    await q(
      `UPDATE job_leases SET lease_until = 0, updated_at = $3
       WHERE name = $1 AND owner = $2`,
      [SESSION_LOCK_NAME, SESSION_LOCK_OWNER, now()],
    );
  } catch {
    /* lease will expire on its own */
  }
}

export function getWhatsAppStatus() {
  return {
    state: status.state,
    phone: status.phone,
    qrDataUrl: status.qrDataUrl,
    error: status.error,
    startedAt: status.startedAt,
    connectedAt: status.connectedAt,
    enabled: ENABLED,
    dailyLimit: DAILY_LIMIT,
  };
}

export function normalizePhone(value) {
  let digits = String(value || '').replace(/\D/g, '');
  if (digits.startsWith('00')) digits = digits.slice(2);
  if (digits.startsWith('0') && digits.length === 11) digits = digits.slice(1);
  if (digits.length === 10) digits = `${COUNTRY_CODE}${digits}`;
  if (digits.length < 8 || digits.length > 15) return '';
  return digits;
}

/**
 * The lookup answers only with numbers that have WhatsApp, so an empty list
 * means that this one has not. No answer at all says nothing either way.
 */
export function notOnWhatsApp(found) {
  return Array.isArray(found) && !found.some((entry) => entry?.exists);
}

export function renderTemplate(body, values) {
  return String(body || '').replace(
    /\{\{\s*([a-zA-Z0-9_]+)\s*\}\}/g,
    (_, key) => String(values?.[key] ?? ''),
  );
}

async function readAuthValue(authKey) {
  const row = await one(
    'SELECT value FROM whatsapp_auth WHERE session_id = $1 AND auth_key = $2',
    [SESSION_ID, authKey],
  );
  return row?.value ?? null;
}

async function writeAuthValue(authKey, value) {
  if (value == null) {
    await q(
      'DELETE FROM whatsapp_auth WHERE session_id = $1 AND auth_key = $2',
      [SESSION_ID, authKey],
    );
    return;
  }
  const serialized = JSON.parse(JSON.stringify(value, BufferJSON.replacer));
  await q(
    `INSERT INTO whatsapp_auth (session_id, auth_key, value, updated_at)
     VALUES ($1,$2,$3,$4)
     ON CONFLICT (session_id, auth_key)
     DO UPDATE SET value = EXCLUDED.value, updated_at = EXCLUDED.updated_at`,
    [SESSION_ID, authKey, serialized, now()],
  );
}

async function clearAuth() {
  await q('DELETE FROM whatsapp_auth WHERE session_id = $1', [SESSION_ID]);
}

async function loadAuthState() {
  const storedCreds = await readAuthValue('creds');
  const creds = storedCreds
    ? JSON.parse(JSON.stringify(storedCreds), BufferJSON.reviver)
    : initAuthCreds();

  const store = {
    async get(type, ids) {
      const result = {};
      for (const id of ids) {
        const value = await readAuthValue(`${type}:${id}`);
        if (value != null) {
          result[id] = JSON.parse(JSON.stringify(value), BufferJSON.reviver);
        }
      }
      return result;
    },
    async set(data) {
      for (const type of Object.keys(data || {})) {
        const records = data[type] || {};
        for (const id of Object.keys(records)) {
          const value = records[id];
          if (value == null) {
            await writeAuthValue(`${type}:${id}`, null);
          } else {
            await writeAuthValue(`${type}:${id}`, value);
          }
        }
      }
    },
    async remove(type, ids) {
      for (const id of ids) {
        await writeAuthValue(`${type}:${id}`, null);
      }
    },
  };

  return {
    state: {
      creds,
      keys: makeCacheableSignalKeyStore(store, logger),
    },
    saveCreds: () => writeAuthValue('creds', creds),
  };
}

function scheduleReconnect() {
  clearTimeout(reconnectTimer);
  if (!ENABLED || manualClose) return;
  reconnectTimer = setTimeout(() => {
    startWhatsApp().catch((error) => {
      status.state = 'error';
      status.error = error?.message || String(error);
    });
  }, 5000);
}

async function handleConnectionUpdate(update, generation) {
  if (generation !== socketGeneration) return;
  if (update.qr) {
    qr = update.qr;
    status.state = 'awaiting_scan';
    status.error = null;
    try {
      const dataUrl = await QRCode.toDataURL(qr, {
        margin: 1,
        width: 320,
        color: { dark: '#0b0b0b', light: '#ffffff' },
      });
      if (qr === update.qr) status.qrDataUrl = dataUrl;
    } catch {
      status.qrDataUrl = null;
    }
  }

  if (update.connection === 'connecting') {
    status.state = 'connecting';
  }

  if (update.connection === 'open') {
    qr = null;
    status.state = 'connected';
    status.qrDataUrl = null;
    status.error = null;
    status.connectedAt = now();
    const jid = socket?.user?.id || '';
    status.phone = jid ? String(jid).split(':')[0].split('@')[0] : null;
    console.log(
      `[whatsapp] connected${status.phone ? ` (+${status.phone})` : ''} (pid=${process.pid}, instance=${process.env.RENDER_INSTANCE_ID || 'local'})`,
    );
    processQueue().catch(() => {});
  }

  if (update.connection === 'close') {
    const code = update.lastDisconnect?.error?.output?.statusCode;
    socket = null;
    status.qrDataUrl = null;
    if (code === DisconnectReason.loggedOut) {
      status.state = 'logged_out';
      status.phone = null;
      status.error = 'WhatsApp unlinked. Scan the QR again.';
      await clearAuth();
    } else if (manualClose) {
      status.state = 'offline';
    } else {
      status.state = 'disconnected';
      status.error =
        update.lastDisconnect?.error?.message || 'WhatsApp connection closed';
      console.error(
        `[whatsapp] connection closed (code ${code ?? 'unknown'}): ${status.error}; reconnecting in 5s`,
      );
      scheduleReconnect();
    }
  }
}

export async function startWhatsApp({ reset = false } = {}) {
  if (!ENABLED) {
    status.state = 'disabled';
    return getWhatsAppStatus();
  }
  if (reset) {
    await clearAuth();
    status.phone = null;
    if (socket) {
      manualClose = true;
      clearTimeout(reconnectTimer);
      const current = socket;
      socket = null;
      try {
        current.end(new Error('reset'));
      } catch {
        /* ignore */
      }
    }
  }
  if (socket) return getWhatsAppStatus();
  if (starting) return starting;

  manualClose = false;
  status.startedAt = now();
  status.error = null;

  starting = (async () => {
    try {
      const ownsSession = await ensureSessionLock();
      if (!ownsSession) {
        status.state = 'disconnected';
        status.error = 'Another server instance is using this WhatsApp session; waiting';
        console.log(
          `[whatsapp] session ${SESSION_ID} is owned by another instance (pid=${process.pid}); retrying in 5s`,
        );
        scheduleReconnect();
        return getWhatsAppStatus();
      }
      // Recover anything interrupted by a deploy/restart.
      await q("UPDATE whatsapp_messages SET status = 'queued' WHERE status = 'sending'");
      const generation = ++socketGeneration;
      const { state, saveCreds } = await loadAuthState();
      const sock = makeWASocket({
        auth: state,
        logger,
        printQRInTerminal: false,
        browser: Browsers.ubuntu('ActiScore Admin'),
        markOnlineOnConnect: false,
        syncFullHistory: false,
        generateHighQualityLinkPreview: false,
      });
      socket = sock;
      sock.ev.on('creds.update', saveCreds);
      sock.ev.on('connection.update', (update) => {
        handleConnectionUpdate(update, generation).catch((error) => {
          status.error = error?.message || String(error);
        });
      });
      status.state = 'starting';
    } catch (error) {
      socket = null;
      status.state = 'error';
      status.error = error?.message || String(error);
      scheduleReconnect();
    } finally {
      starting = null;
    }
  })();

  return starting;
}

export async function logoutWhatsApp() {
  manualClose = true;
  clearTimeout(reconnectTimer);
  await releaseSessionLock();
  const current = socket;
  socket = null;
  if (current) {
    try {
      await current.logout();
    } catch {
      try {
        current.end(new Error('logout'));
      } catch {
        /* ignore */
      }
    }
  }
  await clearAuth();
  qr = null;
  status.state = 'logged_out';
  status.phone = null;
  status.qrDataUrl = null;
  status.error = null;
  return getWhatsAppStatus();
}

/** Stop the socket without unlinking the WhatsApp device or clearing auth. */
export async function stopWhatsApp() {
  manualClose = true;
  clearTimeout(reconnectTimer);
  await releaseSessionLock();
  const current = socket;
  socket = null;
  if (current) {
    try {
      current.end(new Error('manual stop'));
    } catch {
      /* ignore */
    }
  }
  qr = null;
  status.qrDataUrl = null;
  status.state = 'offline';
  status.error = null;
  return getWhatsAppStatus();
}

export async function restartWhatsApp() {
  manualClose = true;
  clearTimeout(reconnectTimer);
  const current = socket;
  socket = null;
  if (current) {
    try {
      current.end(new Error('restart'));
    } catch {
      /* ignore */
    }
  }
  status.state = 'starting';
  status.qrDataUrl = null;
  status.phone = null;
  status.error = null;
  const result = await startWhatsApp();
  return result;
}

export async function sendTestMessage({ phone, text }) {
  if (!socket || status.state !== 'connected') {
    throw new Error('WhatsApp is not connected');
  }
  const number = normalizePhone(phone);
  if (!number) throw new Error('Invalid phone number');
  const message = String(text || '').trim();
  if (!message) throw new Error('Message text is required');
  const jid = `${number}@s.whatsapp.net`;
  if (notOnWhatsApp(await socket.onWhatsApp(jid))) {
    throw new Error('That number is not on WhatsApp');
  }
  const result = await socket.sendMessage(jid, { text: message });
  return {
    ok: true,
    phone: number,
    waMessageId: result?.key?.id || '',
  };
}

export async function queueMessage({
  matchId = null,
  officialId = null,
  phone,
  templateKey = '',
  body,
}) {
  const number = normalizePhone(phone);
  if (!number) throw new Error('Invalid phone number');
  const text = String(body || '').trim();
  if (!text) throw new Error('Message body is empty');
  const id = newId('wm_');
  await q(
    `INSERT INTO whatsapp_messages
       (id, match_id, official_id, phone, template_key, body, status, created_at)
     VALUES ($1,$2,$3,$4,$5,$6,'queued',$7)`,
    [id, matchId, officialId, number, templateKey || null, text, now()],
  );
  if (queueBusy) {
    setTimeout(() => processQueue().catch(() => {}), 1000);
  } else {
    processQueue().catch(() => {});
  }
  return { id, phone: number };
}

async function markMatchOfficial(phone, matchId, statusValue, waId, error) {
  if (!matchId) return;
  await q(
    `UPDATE match_officials
     SET message_status = $1, wa_message_id = $2, error = $3,
         sent_at = $4::bigint
     WHERE match_id = $5 AND phone = $6`,
    [
      statusValue,
      waId || null,
      error || null,
      statusValue === 'sent' ? now() : null,
      matchId,
      phone,
    ],
  );
}

export async function processQueue() {
  if (queueBusy || status.state !== 'connected' || !socket) return;
  queueBusy = true;
  try {
    const sentToday = await one(
      `SELECT COUNT(*) AS count FROM whatsapp_messages
       WHERE status = 'sent' AND sent_at >= $1`,
      [now() - 24 * 60 * 60 * 1000],
    );
    let sentCount = Number(sentToday?.count || 0);

    while (status.state === 'connected' && socket) {
      if (sentCount >= DAILY_LIMIT) break;
      const row = await one(
        `SELECT * FROM whatsapp_messages
         WHERE status = 'queued'
         ORDER BY created_at
         LIMIT 1`,
      );
      if (!row) break;

      await q("UPDATE whatsapp_messages SET status = 'sending' WHERE id = $1", [
        row.id,
      ]);

      try {
        const number = normalizePhone(row.phone);
        const jid = `${number}@s.whatsapp.net`;
        if (notOnWhatsApp(await socket.onWhatsApp(jid))) {
          throw new Error('Number is not on WhatsApp');
        }
        const result = await socket.sendMessage(jid, { text: row.body });
        const waId = result?.key?.id || '';
        await q(
          `UPDATE whatsapp_messages
           SET status = 'sent', wa_message_id = $2, sent_at = $3, error = NULL
           WHERE id = $1`,
          [row.id, waId, now()],
        );
        await markMatchOfficial(row.phone, row.match_id, 'sent', waId, null);
        sentCount += 1;
      } catch (error) {
        const message = error?.message || String(error);
        await q(
          `UPDATE whatsapp_messages
           SET status = 'failed', error = $2
           WHERE id = $1`,
          [row.id, message],
        );
        await markMatchOfficial(row.phone, row.match_id, 'failed', null, message);
      }

      await new Promise((resolve) => setTimeout(resolve, SEND_DELAY_MS));
    }
  } finally {
    queueBusy = false;
  }
}
