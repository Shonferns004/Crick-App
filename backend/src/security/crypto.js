import { createCipheriv, createDecipheriv, createHash, randomBytes } from 'node:crypto';
import { isProduction } from '../config.js';

/**
 * AES-256-GCM encryption for credentials, provider configuration and queued
 * OTP payloads. Format: `v1.<iv>.<tag>.<ciphertext>` (base64url parts).
 * The key is derived from CREDENTIAL_ENCRYPTION_KEY (never stored in the DB).
 */

const VERSION = 'v1';

/** Encryption secret for stored credentials/queue payloads. Empty in production when unset. */
export function credentialSecret(env = process.env) {
  if (env.CREDENTIAL_ENCRYPTION_KEY && env.CREDENTIAL_ENCRYPTION_KEY.length >= 16) {
    return env.CREDENTIAL_ENCRYPTION_KEY;
  }
  if (isProduction(env)) return '';
  return env.JWT_SECRET || 'dev-secret-change-me';
}

export function hasEncryptionKey(env = process.env) {
  return Boolean(env.CREDENTIAL_ENCRYPTION_KEY && env.CREDENTIAL_ENCRYPTION_KEY.length >= 16);
}

function deriveKey(secret) {
  if (!secret) throw new Error('CREDENTIAL_ENCRYPTION_KEY is not configured');
  return createHash('sha256').update(String(secret)).digest();
}

export function encryptJson(value, secret, aad = '') {
  const key = deriveKey(secret);
  const iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', key, iv);
  if (aad) cipher.setAAD(Buffer.from(String(aad), 'utf8'));
  const plaintext = Buffer.from(JSON.stringify(value), 'utf8');
  const ciphertext = Buffer.concat([cipher.update(plaintext), cipher.final()]);
  const tag = cipher.getAuthTag();
  return [VERSION, iv.toString('base64url'), tag.toString('base64url'), ciphertext.toString('base64url')].join('.');
}

export function decryptJson(payload, secret, aad = '') {
  const key = deriveKey(secret);
  const parts = String(payload || '').split('.');
  if (parts.length !== 4 || parts[0] !== VERSION) {
    throw new Error('Unsupported encrypted payload format');
  }
  const iv = Buffer.from(parts[1], 'base64url');
  const tag = Buffer.from(parts[2], 'base64url');
  const ciphertext = Buffer.from(parts[3], 'base64url');
  if (iv.length !== 12 || tag.length !== 16) throw new Error('Corrupt encrypted payload');
  const decipher = createDecipheriv('aes-256-gcm', key, iv);
  if (aad) decipher.setAAD(Buffer.from(String(aad), 'utf8'));
  decipher.setAuthTag(tag);
  const plaintext = Buffer.concat([decipher.update(ciphertext), decipher.final()]);
  return JSON.parse(plaintext.toString('utf8'));
}

/** Mask a phone number for logs/admin listings: +9199******99 -> +91******99. */
export function maskPhone(phone) {
  const digits = String(phone || '').replace(/\D/g, '');
  if (digits.length <= 4) return '****';
  return `${phone.startsWith('+') ? '+' : ''}${'*'.repeat(Math.max(2, digits.length - 4))}${digits.slice(-2)}`;
}
