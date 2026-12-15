import { randomBytes, randomUUID } from 'node:crypto';
import jwt from 'jsonwebtoken';
import { ApiError, sha256 } from './http.js';
import { publicSession } from './projections.js';

/**
 * V2 session model:
 *  - short-lived access JWT (default 15 min), typ=access, bound to a session id
 *  - rotating opaque refresh token (default 30 days), only its SHA-256 is stored
 *  - refresh-token reuse revokes the whole session family
 */

export const DEFAULT_ACCESS_TTL_SECONDS = 15 * 60;
export const DEFAULT_REFRESH_TTL_MS = 30 * 24 * 60 * 60 * 1000;

const randomId = (prefix) => `${prefix}${randomBytes(12).toString('hex')}`;
const newRefreshToken = () => randomBytes(32).toString('hex');

function readTtl(env = process.env) {
  const access = Number(env.AUTH_ACCESS_TTL_SECONDS);
  const refreshDays = Number(env.AUTH_REFRESH_TTL_DAYS);
  return {
    accessTtlSeconds:
      Number.isFinite(access) && access >= 60 ? Math.floor(access) : DEFAULT_ACCESS_TTL_SECONDS,
    refreshTtlMs:
      Number.isFinite(refreshDays) && refreshDays > 0
        ? Math.floor(refreshDays * 24 * 60 * 60 * 1000)
        : DEFAULT_REFRESH_TTL_MS,
  };
}

export function createSessionService({ store, secret, env = process.env, now = () => Date.now() }) {
  if (!store) throw new Error('createSessionService requires a store');
  if (!secret) throw new Error('createSessionService requires a secret');
  const ttl = readTtl(env);

  function signAccess(user, sessionRow) {
    return jwt.sign(
      {
        sub: user.id,
        typ: 'access',
        sid: sessionRow.id,
        role: user.role || 'player',
        name: user.name || '',
      },
      secret,
      { expiresIn: ttl.accessTtlSeconds, jwtid: randomUUID() },
    );
  }

  function buildRefresh(user, { familyId = null, userAgent = '', ipHash = '' } = {}) {
    const refreshToken = newRefreshToken();
    const timestamp = now();
    const row = {
      id: randomId('sess_'),
      user_id: user.id,
      family_id: familyId || randomId('fam_'),
      refresh_hash: sha256(refreshToken),
      user_agent: String(userAgent || '').slice(0, 200),
      ip_hash: String(ipHash || ''),
      created_at: timestamp,
      last_used_at: timestamp,
      expires_at: timestamp + ttl.refreshTtlMs,
      revoked_at: null,
      revoked_reason: null,
      replaced_by: null,
    };
    return { refreshToken, row };
  }

  function tokenResponse(user, refreshToken, row) {
    return {
      tokenType: 'Bearer',
      accessToken: signAccess(user, row),
      refreshToken,
      expiresIn: ttl.accessTtlSeconds,
      refreshExpiresAt: Number(row.expires_at),
      session: publicSession(row, row.id),
    };
  }

  async function createSession({ user, userAgent = '', ipHash = '' }) {
    if (!user?.id) throw new Error('createSession requires a user');
    const { refreshToken, row } = buildRefresh(user, { userAgent, ipHash });
    await store.insertSession(row);
    return tokenResponse(user, refreshToken, row);
  }

  async function rotate(refreshToken) {
    if (typeof refreshToken !== 'string' || refreshToken.length < 32) {
      throw ApiError.unauthenticated('Invalid refresh token');
    }
    const row = await store.findSessionByRefreshHash(sha256(refreshToken));
    if (!row) throw ApiError.unauthenticated('Invalid refresh token');

    if (row.revoked_at) {
      if (row.revoked_reason === 'rotated') {
        // A rotated token was presented again: assume theft and kill the family.
        await store.revokeFamily(row.family_id, 'reuse_detected', now());
      }
      throw ApiError.unauthenticated('Refresh token is no longer valid');
    }
    if (Number(row.expires_at) <= now()) {
      throw ApiError.unauthenticated('Refresh token expired');
    }

    const user = await store.findUserById(row.user_id);
    if (!user || user.deleted_at || user.suspended_at) {
      await store.revokeFamily(row.family_id, 'account_unavailable', now());
      throw ApiError.unauthenticated('Account is not available');
    }

    const { refreshToken: nextToken, row: nextRow } = buildRefresh(user, {
      familyId: row.family_id,
      userAgent: row.user_agent,
      ipHash: row.ip_hash,
    });
    const swapped = await store.rotateSession(row.id, nextRow, now());
    if (!swapped) {
      // Lost a race with another refresh using the same token.
      await store.revokeFamily(row.family_id, 'reuse_detected', now());
      throw ApiError.unauthenticated('Refresh token is no longer valid');
    }
    return tokenResponse(user, nextToken, nextRow);
  }

  async function logout(refreshToken) {
    if (typeof refreshToken === 'string' && refreshToken.length >= 32) {
      const row = await store.findSessionByRefreshHash(sha256(refreshToken));
      if (row && !row.revoked_at) {
        await store.revokeSessionById(row.id, row.user_id, 'logout', now());
      }
    }
    return { ok: true };
  }

  async function logoutAll(userId) {
    const revoked = await store.revokeAllForUser(userId, 'logout_all', now());
    return { ok: true, revoked: Number(revoked || 0) };
  }

  async function listSessions(userId, currentSessionId) {
    const rows = await store.listSessionsByUser(userId);
    return rows.map((row) => publicSession(row, currentSessionId));
  }

  async function revokeSession(userId, sessionId) {
    const target = await store.findSessionById(sessionId);
    if (!target || target.user_id !== userId) throw ApiError.notFound('Session not found');
    const ok = await store.revokeSessionById(sessionId, userId, 'revoked_by_user', now());
    if (!ok) throw ApiError.notFound('Session not found');
    return { ok: true };
  }

  function verifyAccessToken(token) {
    let payload;
    try {
      payload = jwt.verify(token, secret);
    } catch {
      throw ApiError.unauthenticated('Invalid or expired access token');
    }
    if (payload?.typ !== 'access' || !payload.sub || !payload.sid) {
      throw ApiError.unauthenticated('Invalid access token');
    }
    return payload;
  }

  /** Express middleware: require a v1 access token. */
  function requireAuth(req, _res, next) {
    const header = String(req.headers.authorization || '');
    const token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
    if (!token) return next(ApiError.unauthenticated('Missing bearer token'));
    try {
      req.user = verifyAccessToken(token);
      return next();
    } catch (err) {
      return next(err);
    }
  }

  return {
    ttl,
    createSession,
    rotate,
    logout,
    logoutAll,
    listSessions,
    revokeSession,
    verifyAccessToken,
    requireAuth,
  };
}
