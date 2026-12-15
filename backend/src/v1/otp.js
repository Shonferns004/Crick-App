import { createHmac, randomBytes, randomInt as cryptoRandomInt, timingSafeEqual } from 'node:crypto';
import { isProduction } from '../config.js';
import { maskPhone } from '../security/crypto.js';
import { ApiError } from './http.js';
import { ProviderError } from '../whatsapp/providers/base.js';

export const OTP_POLICY_DEFAULTS = Object.freeze({
  ttlSeconds: 300,
  resendSeconds: 60,
  maxAttempts: 5,
  perPhonePerHour: 5,
  perIpHour: 15,
});

const clampInt = (value, fallback, min, max) => {
  const n = Number(value);
  if (!Number.isFinite(n)) return fallback;
  return Math.max(min, Math.min(max, Math.floor(n)));
};

export function sanitizeOtpPolicy(patch = {}, base = OTP_POLICY_DEFAULTS) {
  return {
    ttlSeconds: clampInt(patch.ttlSeconds ?? base.ttlSeconds, 300, 60, 600),
    resendSeconds: clampInt(patch.resendSeconds ?? base.resendSeconds, 60, 30, 300),
    maxAttempts: clampInt(patch.maxAttempts ?? base.maxAttempts, 5, 3, 10),
    perPhonePerHour: clampInt(patch.perPhonePerHour ?? base.perPhonePerHour, 5, 1, 30),
    perIpHour: clampInt(patch.perIpHour ?? base.perIpHour, 15, 1, 200),
  };
}

export function normalizePhoneE164(raw, defaultCountry = '91') {
  const source = String(raw ?? '').trim();
  if (!source) return null;
  let digits = source.replace(/\D/g, '');
  if (source.startsWith('00')) digits = digits.slice(2);
  if (/^0\d{10}$/.test(digits)) digits = digits.slice(1);
  if (digits.length === 10) digits = `${String(defaultCountry).replace(/\D/g, '')}${digits}`;
  if (digits.length < 8 || digits.length > 15) return null;
  return `+${digits}`;
}

const GENERIC_INVALID = () =>
  new ApiError(400, 'OTP_INVALID', 'Invalid or expired code');

/**
 * WhatsApp OTP service. Challenges store only an HMAC digest of the code;
 * plaintext exists only inside the encrypted queue payload until submission.
 */
export function createOtpService({
  store,
  queue,
  env = process.env,
  now = () => Date.now(),
  randomInt = cryptoRandomInt,
  defaultCountry = () => env.WHATSAPP_COUNTRY_CODE || '91',
} = {}) {
  if (!store || !queue) throw new Error('createOtpService requires store and queue');
  const production = isProduction(env);
  const hmacKey =
    env.OTP_HMAC_KEY || (!production ? env.JWT_SECRET || 'dev-secret-change-me' : '');

  function ensureConfigured() {
    if (!hmacKey) throw ApiError.unavailable('OTP is not configured');
  }

  async function getPolicy() {
    const saved = typeof store.getSetting === 'function' ? await store.getSetting('otp_policy') : null;
    return sanitizeOtpPolicy(saved || {});
  }

  async function updatePolicy(patch = {}) {
    const current = await getPolicy();
    const next = sanitizeOtpPolicy(patch, current);
    await store.setSetting('otp_policy', next, now());
    return next;
  }

  const digestFor = (challengeId, code) =>
    createHmac('sha256', hmacKey).update(`${challengeId}:${code}`).digest('hex');

  function codesMatch(expectedHex, givenCode, challengeId) {
    const expected = Buffer.from(expectedHex, 'hex');
    const actual = Buffer.from(digestFor(challengeId, givenCode), 'hex');
    return expected.length === actual.length && timingSafeEqual(expected, actual);
  }

  async function request({ phone, ipHash = '', purpose = 'login' }) {
    ensureConfigured();
    const policy = await getPolicy();
    const normalized = normalizePhoneE164(phone, defaultCountry());
    if (!normalized) {
      throw ApiError.validation('Enter a valid phone number', { field: 'phone' });
    }
    const timestamp = now();
    const hourAgo = timestamp - 60 * 60 * 1000;
    const [phoneCount, ipCount] = await Promise.all([
      store.countOtpChallengesByPhoneSince(normalized, hourAgo),
      ipHash ? store.countOtpChallengesByIpSince(ipHash, hourAgo) : Promise.resolve(0),
    ]);
    if (phoneCount >= policy.perPhonePerHour || (ipHash && ipCount >= policy.perIpHour)) {
      throw new ApiError(429, 'RATE_LIMITED', 'Too many codes requested. Please try again later.');
    }
    const latest = await store.findLatestOtpChallengeByPhone(normalized);
    if (latest) {
      const nextAllowed = Number(latest.created_at) + policy.resendSeconds * 1000;
      if (timestamp < nextAllowed) {
        throw new ApiError(429, 'OTP_COOLDOWN', 'Please wait before requesting another code', {
          retryAfterSeconds: Math.max(1, Math.ceil((nextAllowed - timestamp) / 1000)),
        });
      }
    }

    const code = String(randomInt(0, 10 ** 6)).padStart(6, '0');
    const challengeId = `otp_${randomBytes(12).toString('hex')}`;
    const challenge = {
      id: challengeId,
      phone_e164: normalized,
      purpose,
      digest: digestFor(challengeId, code),
      expires_at: timestamp + policy.ttlSeconds * 1000,
      resend_available_at: timestamp + policy.resendSeconds * 1000,
      attempts: 0,
      max_attempts: policy.maxAttempts,
      created_at: timestamp,
      request_ip_hash: ipHash || '',
      delivery_status: 'pending',
    };
    await store.supersedeOtpChallenges(normalized, timestamp);
    await store.insertOtpChallenge(challenge);

    const minutes = Math.max(1, Math.round(policy.ttlSeconds / 60));
    const payload = {
      code,
      purpose,
      ttlSeconds: policy.ttlSeconds,
      variables: { code, ttlMinutes: String(minutes) },
      text: `Your ActiScore verification code is ${code}. It expires in ${minutes} minute${minutes === 1 ? '' : 's'}. Do not share it with anyone.`,
    };
    const { job } = await queue.enqueue({
      category: 'AUTH_OTP',
      recipient: normalized,
      templateKey: 'AUTH_LOGIN_OTP',
      payload,
      priority: 1,
      maxAttempts: 1,
      idempotencyKey: `otp:${challengeId}`,
      challengeId,
    });

    await queue.drain({
      categories: ['AUTH_OTP'],
      limit: 1,
      onBeforeSend: async (claimedJob) => {
        const current = await store.getOtpChallenge(claimedJob.challenge_id);
        if (
          !current ||
          current.consumed_at ||
          current.superseded_at ||
          Number(current.expires_at) <= now()
        ) {
          throw new ProviderError('OTP challenge is no longer active', {
            code: 'OTP_EXPIRED',
            retryable: false,
          });
        }
        return payload;
      },
    });

    const finished = job?.id ? await store.getJob(job.id) : null;
    if (!finished || finished.status !== 'accepted') {
      await store.expireOtpChallenge(challengeId, now(), 'failed');
      throw ApiError.unavailable('Could not send the verification code right now. Please try again.');
    }
    await store.setOtpDeliveryStatus(challengeId, 'accepted', finished.provider_account_id || null);

    return {
      ok: true,
      challengeId,
      phoneMasked: maskPhone(normalized),
      expiresAt: challenge.expires_at,
      resendAt: challenge.resend_available_at,
    };
  }

  async function resend({ challengeId, ipHash = '' }) {
    ensureConfigured();
    const existing = challengeId ? await store.getOtpChallenge(String(challengeId)) : null;
    if (!existing || existing.consumed_at || existing.superseded_at) {
      throw new ApiError(400, 'OTP_INVALID', 'This code request is no longer valid. Request a new code.');
    }
    const timestamp = now();
    if (Number(existing.resend_available_at) > timestamp) {
      throw new ApiError(429, 'OTP_COOLDOWN', 'Please wait before requesting another code', {
        retryAfterSeconds: Math.max(1, Math.ceil((Number(existing.resend_available_at) - timestamp) / 1000)),
      });
    }
    return request({ phone: existing.phone_e164, ipHash, purpose: existing.purpose });
  }

  async function findOrCreateUser(normalized) {
    let user = await store.findUserByPhone(normalized);
    if (user) {
      if (user.deleted_at || user.suspended_at) {
        throw ApiError.forbidden('This account is not available');
      }
      if (!user.phone_verified_at) {
        user = (await store.verifyUserPhone(user.id, now())) || user;
      }
      return { user, isNewUser: false };
    }
    const digits = normalized.replace(/\D/g, '');
    let username = '';
    for (let i = 0; i < 6; i += 1) {
      const candidate = `user_${randomBytes(3).toString('hex')}`;
      const taken = await store.findUserByUsername(candidate);
      if (!taken) {
        username = candidate;
        break;
      }
    }
    if (!username) username = `user_${digits.slice(-6)}_${randomBytes(2).toString('hex')}`;
    const timestamp = now();
    try {
      const created = await store.createPhoneUser({
        id: `u_${randomBytes(8).toString('hex')}`,
        name: 'Player',
        email: `phone_${digits}@phone.actiscore.local`,
        password_hash: '!',
        role: 'player',
        created_at: timestamp,
        username,
        phone_e164: normalized,
        phone_verified_at: timestamp,
      });
      return { user: created, isNewUser: true };
    } catch (err) {
      const raced = await store.findUserByPhone(normalized);
      if (raced) return { user: raced, isNewUser: false };
      throw err;
    }
  }

  async function verify({ challengeId = null, phone = null, code }) {
    ensureConfigured();
    const cleanCode = String(code ?? '').replace(/\s+/g, '');
    if (!/^\d{6}$/.test(cleanCode)) throw GENERIC_INVALID();
    const timestamp = now();

    let challenge = null;
    if (challengeId) {
      challenge = await store.getOtpChallenge(String(challengeId));
    } else if (phone) {
      const normalized = normalizePhoneE164(phone, defaultCountry());
      if (normalized) challenge = await store.findLatestActiveOtpChallenge(normalized, timestamp);
    }
    if (
      !challenge ||
      challenge.consumed_at ||
      challenge.superseded_at ||
      Number(challenge.expires_at) <= timestamp
    ) {
      throw GENERIC_INVALID();
    }

    const attempted = await store.incrementOtpAttempts(challenge.id, timestamp);
    if (!attempted) throw GENERIC_INVALID();
    if (!codesMatch(attempted.digest, cleanCode, attempted.id)) throw GENERIC_INVALID();

    const consumed = await store.consumeOtpChallenge(attempted.id, timestamp);
    if (!consumed) throw GENERIC_INVALID();

    const { user, isNewUser } = await findOrCreateUser(attempted.phone_e164);
    return { user, isNewUser, challengeId: attempted.id };
  }

  return { request, resend, verify, getPolicy, updatePolicy, normalizePhone: (v) => normalizePhoneE164(v, defaultCountry()) };
}
