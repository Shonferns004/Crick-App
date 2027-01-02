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

/**
 * Test logins for development: +91 10000 00001 to +91 10000 00999. Indian
 * mobile numbers never start with 1, so these can never be a real person.
 */
export const isTestPhone = (phone) => /^\+911000000(?!000)\d{3}$/.test(String(phone || ''));

/**
 * Resend wait and hourly limits are off unless OTP_LIMITS=1 (owner request,
 * 30 Dec 2026: off while the app is being tested). Turn on before launch.
 */
export const otpLimitsOn = (env = process.env) => String(env.OTP_LIMITS || '').trim() === '1';

/** The fixed code for test numbers, or '' when test logins are off. */
export function testLoginCode(env = process.env) {
  const code = String(env.TEST_LOGIN_CODE || '').trim();
  // A live server allows test numbers only when told so, for a test round.
  // Test numbers (+91 10000 00001-00999) can never be a real person's phone.
  const allowed = !isProduction(env) || String(env.TEST_LOGIN_IN_PRODUCTION || '').trim() === '1';
  return allowed && /^\d{6}$/.test(code) ? code : '';
}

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
  // "+65 8123 4567" has ten digits too, but already names its country.
  const international = source.startsWith('+') || source.startsWith('00');
  if (source.startsWith('00')) digits = digits.slice(2);
  if (!international) {
    if (/^0\d{10}$/.test(digits)) digits = digits.slice(1);
    if (digits.length === 10) digits = `${String(defaultCountry).replace(/\D/g, '')}${digits}`;
  }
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

  const waitFor = (seconds) =>
    new ApiError(
      429,
      'OTP_RESEND_WAIT',
      `Please wait ${seconds} second${seconds === 1 ? '' : 's'} before asking for a new code.`,
      { retryAfterSeconds: seconds },
    );

  const tooManyCodes = (seconds, forThisNumber) => {
    const minutes = Math.max(1, Math.ceil(seconds / 60));
    return new ApiError(
      429,
      'OTP_LIMIT_REACHED',
      `${forThisNumber ? 'Too many codes were asked for this number' : 'Too many codes were asked from this network'}. ` +
        `Please try again in ${minutes} minute${minutes === 1 ? '' : 's'}.`,
      { retryAfterSeconds: Math.max(1, Math.ceil(seconds)) },
    );
  };

  /**
   * A new code for a number waits until the last one may be resent (unless
   * that one was used or never delivered), and each number and each network
   * gets a limited number of codes per hour.
   */
  async function checkLimits(phone, ipHash, policy, timestamp) {
    const latest = await store.findLatestOtpChallengeByPhone(phone);
    if (latest && !latest.consumed_at && latest.delivery_status !== 'failed') {
      const wait = Math.ceil((Number(latest.resend_available_at || 0) - timestamp) / 1000);
      if (wait > 0) throw waitFor(wait);
    }
    const hourAgo = timestamp - 3_600_000;
    const byPhone = await store.countOtpChallengesByPhoneSince(phone, hourAgo);
    if (byPhone >= policy.perPhonePerHour) {
      throw tooManyCodes(await secondsUntilFree(phone, hourAgo, timestamp), true);
    }
    if (ipHash) {
      const byIp = await store.countOtpChallengesByIpSince(ipHash, hourAgo);
      if (byIp >= policy.perIpHour) throw tooManyCodes(3600, false);
    }
  }

  /** Seconds until the oldest code of the last hour drops out of the count. */
  async function secondsUntilFree(phone, hourAgo, timestamp) {
    const oldest = await store.findOldestOtpChallengeByPhoneSince(phone, hourAgo);
    if (!oldest) return 3600;
    return Math.max(60, Math.ceil((Number(oldest.created_at) + 3_600_000 - timestamp) / 1000));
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
    const testCode = isTestPhone(normalized) ? testLoginCode(env) : '';
    const limited = otpLimitsOn(env) && !testCode;
    // Test numbers never get a message, so they are not limited.
    if (limited) await checkLimits(normalized, ipHash, policy, timestamp);
    const code = testCode || String(randomInt(0, 10 ** 6)).padStart(6, '0');
    const challengeId = `otp_${randomBytes(12).toString('hex')}`;
    const challenge = {
      id: challengeId,
      phone_e164: normalized,
      purpose,
      digest: digestFor(challengeId, code),
      expires_at: timestamp + policy.ttlSeconds * 1000,
      resend_available_at: limited ? timestamp + policy.resendSeconds * 1000 : timestamp,
      attempts: 0,
      max_attempts: policy.maxAttempts,
      created_at: timestamp,
      request_ip_hash: ipHash || '',
      delivery_status: 'pending',
    };
    await store.supersedeOtpChallenges(normalized, timestamp);
    await store.insertOtpChallenge(challenge);
    if (testCode) {
      // Nothing is sent: the tester already knows the code.
      await store.setOtpDeliveryStatus(challengeId, 'accepted', null);
      return {
        ok: true,
        challengeId,
        phoneMasked: maskPhone(normalized),
        expiresAt: challenge.expires_at,
        resendAt: challenge.resend_available_at,
      };
    }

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

    // Only this request's own job: with several people asking at once, a
    // shared drain could send this code to someone else's number.
    const sent = await queue.drain({
      categories: ['AUTH_OTP'],
      jobIds: job?.id ? [job.id] : [],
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
        // The job's own payload (decrypted by the queue) is what is sent.
        return undefined;
      },
    });

    const finished = job?.id ? await store.getJob(job.id) : null;
    if (!finished || finished.status !== 'accepted') {
      await store.expireOtpChallenge(challengeId, now(), 'failed');
      if (sent?.errorCode === 'NOT_ON_WHATSAPP') {
        throw new ApiError(
          422,
          'NOT_ON_WHATSAPP',
          'This number is not on WhatsApp. Please enter a number that has WhatsApp.',
          { field: 'phone' },
        );
      }
      if (sent?.errorCode === 'BAILEYS_OFFLINE') {
        throw new ApiError(
          503,
          'LOGIN_CODES_OFFLINE',
          'Login codes cannot be sent at the moment. Please try again in a few minutes.',
        );
      }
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
    const wait = Math.ceil((Number(existing.resend_available_at || 0) - now()) / 1000);
    if (wait > 0 && otpLimitsOn(env) && !(isTestPhone(existing.phone_e164) && testLoginCode(env))) {
      throw waitFor(wait);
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
