import { randomBytes } from 'node:crypto';
import express from 'express';
import rateLimit from 'express-rate-limit';
import bcrypt from 'bcryptjs';
import {
  ApiError,
  asyncRoute,
  errorHandler,
  hashIp,
  notFoundHandler,
  parseLimit,
  requestIdMiddleware,
  sha256,
  validateInt,
  validateString,
} from './http.js';
import { createSessionService } from './sessions.js';
import { publicMatch, publicPlayer, publicTeam, publicTournament, managerTeam, managerTournament, publicSession, selfUser } from './projections.js';
import { isAdmin } from './policy.js';
import { registerTeamAndTournamentRoutes } from './teamRoutes.js';
import { registerFixtureRoutes } from './fixtureRoutes.js';
import { registerScoringRoutes } from './scoringRoutes.js';
import { registerPhase8Routes } from './officialsRoutes.js';
import { createOutboxService } from './outbox.js';
import { registerBroadcastRoutes } from './broadcastRoutes.js';
import { registerCommunityRoutes } from './communityRoutes.js';
import { createOtpService } from './otp.js';
import { createJobQueue } from './queue.js';
import { createAdminRouter } from './admin.js';
import { createProviderManager } from '../whatsapp/providers/manager.js';
import { parseMetaWebhook, verifyMetaSignature } from '../whatsapp/providers/meta.js';
import { credentialSecret, decryptJson } from '../security/crypto.js';

const IDEMPOTENCY_TTL_MS = 24 * 60 * 60 * 1000;
const newAuditId = () => `aud_${randomBytes(12).toString('hex')}`;

/** Deterministic JSON stringify so equivalent bodies hash identically. */
function stableStringify(value) {
  if (value === null || typeof value !== 'object') return JSON.stringify(value);
  if (Array.isArray(value)) return `[${value.map(stableStringify).join(',')}]`;
  const keys = Object.keys(value).sort();
  return `{${keys.map((k) => `${JSON.stringify(k)}:${stableStringify(value[k])}`).join(',')}}`;
}

function buildUpdates(body, validators) {
  const fields = {};
  for (const [key, validate] of Object.entries(validators)) {
    if (body?.[key] === undefined) continue;
    fields[key] = validate(body[key]);
  }
  return fields;
}

const optionalText = (field, max) => (value) => {
  if (value === '' || value == null) return '';
  return validateString(value, field, { min: 1, max });
};

/**
 * /api/v1 router (Phase 1 foundation).
 * Auth: short-lived access JWT + rotating refresh tokens.
 * Writes: resource policies + optional Idempotency-Key replay + audit rows.
 * Reads: allowlisted projections only.
 */
export function createV1Router({
  store,
  secret = process.env.JWT_SECRET || 'dev-secret-change-me',
  env = process.env,
  now = () => Date.now(),
  logger = console,
  fetchImpl = globalThis.fetch,
  legacyBaileys = null,
  providerManager = null,
  queue = null,
  otpService = null,
  otpRandomInt = undefined,
  onScoreCommitted = null,
} = {}) {
  if (!store) throw new Error('createV1Router requires a store');
  const router = express.Router();
  const sessions = createSessionService({ store, secret, env, now });
  const providers =
    providerManager ||
    createProviderManager({ store, env, fetchImpl, legacyBaileys, now, logger });
  const jobs = queue || createJobQueue({ store, providerManager: providers, env, now, logger });
  const otp = otpService || createOtpService({ store, queue: jobs, env, now, randomInt: otpRandomInt });

  const authLimiter = rateLimit({
    windowMs: 60_000,
    limit: 60,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (_req, _res, next) => next(ApiError.tooMany('Too many authentication attempts')),
  });

  router.use(requestIdMiddleware);
  router.use(
    express.json({
      limit: '256kb',
      verify: (req, _res, buf) => {
        req.rawBody = buf;
      },
    }),
  );

  const audit = async (req, action, entityType, entityId, detail = {}) => {
    try {
      await store.insertAudit({
        id: newAuditId(),
        actor_user_id: req.user?.sub ?? null,
        action,
        entity_type: entityType,
        entity_id: entityId,
        detail,
        ip_hash: hashIp(req, secret),
        created_at: now(),
      });
    } catch (err) {
      logger.error?.(`[api/v1] audit write failed for ${action}`, err);
    }
  };

  async function withIdempotency(req, scope, handler) {
    const rawKey = String(req.headers['idempotency-key'] || '').trim();
    if (!rawKey) return { ...(await handler()), replayed: false };
    if (!/^[A-Za-z0-9._:-]{8,128}$/.test(rawKey)) {
      throw ApiError.badRequest('Idempotency-Key must be 8-128 safe characters');
    }
    const fullScope = `${scope}:${req.user?.sub || 'anonymous'}`;
    const requestHash = sha256(stableStringify(req.body || {}));
    const existing = await store.getIdempotency(fullScope, rawKey, now());
    if (existing) {
      if (existing.request_hash !== requestHash) {
        throw ApiError.conflict(
          'IDEMPOTENCY_MISMATCH',
          'Idempotency-Key was already used with a different request body',
        );
      }
      return { status: existing.status_code, body: existing.response_json, replayed: true };
    }
    const result = await handler();
    const record = {
      scope: fullScope,
      key: rawKey,
      user_id: req.user?.sub || '',
      request_hash: requestHash,
      status_code: result.status,
      response_json: result.body,
      created_at: now(),
      expires_at: now() + IDEMPOTENCY_TTL_MS,
    };
    const inserted = await store.insertIdempotency(record);
    if (!inserted) {
      const raced = await store.getIdempotency(fullScope, rawKey, now());
      if (raced && raced.request_hash === requestHash) {
        return { status: raced.status_code, body: raced.response_json, replayed: true };
      }
      throw ApiError.conflict('IDEMPOTENCY_MISMATCH', 'Idempotency-Key conflict');
    }
    return { ...result, replayed: false };
  }

  /** Team staff = admin, team owner or active owner/captain/manager membership. */
  async function teamManagerRole(user, team) {
    if (!user?.sub || !team) return null;
    if (isAdmin(user)) return 'admin';
    if (team.owner_user_id && team.owner_user_id === user.sub) return 'owner';
    const membership = await store.findActiveTeamMembership(team.id, user.sub);
    if (membership && ['owner', 'captain', 'manager'].includes(membership.role)) {
      return membership.role;
    }
    return null;
  }

  const canManageTournamentRow = (user, row) =>
    Boolean(row) &&
    (isAdmin(user) ||
      (row.owner_user_id && row.owner_user_id === user.sub) ||
      (row.created_by && row.created_by === user.sub));

  const outbox = createOutboxService({ store, now, whatsappQueue: jobs });

  registerTeamAndTournamentRoutes(router, {
    store,
    requireAuth: sessions.requireAuth,
    audit,
    now,
    secret,
    env,
    outbox,
  });

  registerFixtureRoutes(router, {
    store,
    requireAuth: sessions.requireAuth,
    audit,
    now,
    outbox,
  });

  registerScoringRoutes(router, {
    store,
    requireAuth: sessions.requireAuth,
    audit,
    now,
    env,
    outbox,
    onScoreCommitted,
  });

  registerPhase8Routes(router, {
    store,
    requireAuth: sessions.requireAuth,
    audit,
    now,
    env,
    outbox,
  });

  registerBroadcastRoutes(router, {
    store,
    requireAuth: sessions.requireAuth,
    audit,
    now,
    env,
    secret,
  });

  registerCommunityRoutes(router, {
    store,
    requireAuth: sessions.requireAuth,
    audit,
    now,
  });

  /* --------------------------------------------------------------- health */

  router.get('/health', (req, res) => {
    res.json({ ok: true, version: 'v1', time: now(), requestId: req.id });
  });

  router.get(
    '/ready',
    asyncRoute(async (_req, res) => {
      const ok = await store.ping();
      if (!ok) throw ApiError.unavailable('Database is not ready');
      res.json({ ok: true, version: 'v1', db: true });
    }),
  );

  /* ----------------------------------------------------------------- auth */

  router.post(
    '/auth/login',
    authLimiter,
    asyncRoute(async (req, res) => {
      const email = validateString(req.body?.email, 'email', { min: 3, max: 200 }).toLowerCase();
      const password = validateString(req.body?.password, 'password', { min: 1, max: 200, trim: false });
      const user = await store.findUserByEmail(email);
      const hash = user?.password_hash || '';
      const matches = hash ? await bcrypt.compare(password, hash).catch(() => false) : false;
      if (!user || !matches || user.deleted_at || user.suspended_at) {
        throw ApiError.unauthenticated('Invalid email or password');
      }
      const tokens = await sessions.createSession({
        user,
        userAgent: req.headers['user-agent'] || '',
        ipHash: hashIp(req, secret),
      });
      req.user = { sub: user.id };
      await audit(req, 'auth.login', 'user', user.id);
      res.json({ ...tokens, user: selfUser(user) });
    }),
  );

  router.post(
    '/auth/refresh',
    authLimiter,
    asyncRoute(async (req, res) => {
      const tokens = await sessions.rotate(req.body?.refreshToken);
      res.json(tokens);
    }),
  );

  router.post(
    '/auth/logout',
    asyncRoute(async (req, res) => {
      res.json(await sessions.logout(req.body?.refreshToken));
    }),
  );

  router.post(
    '/auth/logout-all',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      const result = await sessions.logoutAll(req.user.sub);
      await audit(req, 'auth.logout_all', 'user', req.user.sub, { revoked: result.revoked });
      res.json(result);
    }),
  );

  router.get(
    '/auth/sessions',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      const items = await sessions.listSessions(req.user.sub, req.user.sid);
      res.json({ items: items.map((s) => publicSession(s, req.user.sid)) });
    }),
  );

  router.delete(
    '/auth/sessions/:id',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      const result = await sessions.revokeSession(req.user.sub, String(req.params.id));
      await audit(req, 'auth.session_revoked', 'auth_session', String(req.params.id));
      res.json(result);
    }),
  );

  /* ---------------------------------------------------------- OTP (WhatsApp) */

  router.post(
    '/auth/otp/send',
    authLimiter,
    asyncRoute(async (req, res) => {
      const phone = req.body?.phone;
      const purpose = req.body?.purpose ? String(req.body.purpose).slice(0, 24) : 'login';
      const result = await otp.request({ phone, ipHash: hashIp(req, secret), purpose });
      res.status(202).json(result);
    }),
  );

  router.post(
    '/auth/otp/resend',
    authLimiter,
    asyncRoute(async (req, res) => {
      const result = await otp.resend({
        challengeId: req.body?.challengeId,
        ipHash: hashIp(req, secret),
      });
      res.status(202).json(result);
    }),
  );

  router.post(
    '/auth/otp/verify',
    authLimiter,
    asyncRoute(async (req, res) => {
      const verified = await otp.verify({
        challengeId: req.body?.challengeId || null,
        phone: req.body?.phone || null,
        code: req.body?.code,
      });
      const tokens = await sessions.createSession({
        user: verified.user,
        userAgent: req.headers['user-agent'] || '',
        ipHash: hashIp(req, secret),
      });
      req.user = { sub: verified.user.id };
      await audit(req, 'auth.otp_verified', 'user', verified.user.id, { newUser: verified.isNewUser });
      res.json({
        ...tokens,
        user: selfUser(verified.user),
        newUser: verified.isNewUser,
        onboardingRequired: !verified.user.onboarding_completed_at,
      });
    }),
  );

  router.post(
    '/auth/onboarding',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      const user = await store.findUserById(req.user.sub);
      if (!user || user.deleted_at || user.suspended_at) {
        throw ApiError.unauthenticated('Account is not available');
      }
      const body = req.body || {};
      const name = validateString(body.name, 'name', { min: 2, max: 80 });
      let username = body.username
        ? validateString(body.username, 'username', { min: 3, max: 24 }).toLowerCase()
        : String(user.username || '').toLowerCase();
      if (!/^[a-z0-9_]{3,24}$/.test(username)) {
        username = `user_${String(user.id).replace(/[^a-z0-9]/gi, '').slice(-8).toLowerCase()}`;
      }
      const termsVersion = validateString(body.termsVersion ?? 'v1', 'termsVersion', { min: 1, max: 24 });
      if (username !== String(user.username || '').toLowerCase()) {
        const taken = await store.findUserByUsername(username);
        if (taken && taken.id !== user.id) {
          throw ApiError.conflict('USERNAME_TAKEN', 'That username is already taken');
        }
      }
      const timestamp = now();
      const updated = await store.updateUser(user.id, {
        name,
        username,
        termsVersion,
        termsAcceptedAt: timestamp,
        onboardingCompletedAt: timestamp,
      });
      await audit(req, 'user.onboarded', 'user', user.id, { termsVersion });
      res.json({ user: selfUser(updated) });
    }),
  );

  /* ------------------------------------------------------------- admin API */

  router.use(
    '/admin',
    createAdminRouter({
      store,
      env,
      secret,
      now,
      logger,
      providerManager: providers,
      queue: jobs,
      otpService: otp,
    }),
  );

  /* ------------------------------------------------- WhatsApp webhook (Meta) */

  async function metaAccountFor(phoneNumberId) {
    const accounts = (await store.listWhatsAppAccounts()).filter((a) => a.provider === 'meta');
    const secretKey = credentialSecret(env);
    if (!secretKey) return null;
    for (const account of accounts) {
      try {
        const config = account.config_enc
          ? decryptJson(account.config_enc, secretKey, `whatsapp-account:${account.id}`)
          : {};
        if (!phoneNumberId || String(config.phoneNumberId) === String(phoneNumberId)) {
          return { account, config };
        }
      } catch {
        /* skip unreadable account */
      }
    }
    return null;
  }

  router.get(
    '/webhooks/whatsapp/meta',
    asyncRoute(async (req, res) => {
      const mode = String(req.query['hub.mode'] || '');
      const token = String(req.query['hub.verify_token'] || '');
      const challenge = String(req.query['hub.challenge'] || '');
      if (mode !== 'subscribe' || !token) throw ApiError.forbidden('Webhook verification failed');
      if (env.META_WEBHOOK_VERIFY_TOKEN && token === env.META_WEBHOOK_VERIFY_TOKEN) {
        return res.status(200).type('text/plain').send(challenge);
      }
      const match = await metaAccountFor(null);
      if (match && match.config.webhookVerifyToken && token === match.config.webhookVerifyToken) {
        return res.status(200).type('text/plain').send(challenge);
      }
      throw ApiError.forbidden('Webhook verification failed');
    }),
  );

  router.post(
    '/webhooks/whatsapp/meta',
    asyncRoute(async (req, res) => {
      const payload = req.body || {};
      const phoneNumberId = payload?.entry?.[0]?.changes?.[0]?.value?.metadata?.phone_number_id || '';
      const match = await metaAccountFor(phoneNumberId);
      const appSecret = match?.config?.appSecret || env.META_APP_SECRET || '';
      const rawBody = req.rawBody || Buffer.from(JSON.stringify(payload), 'utf8');
      const signature = req.headers['x-hub-signature-256'];
      if (!appSecret || !verifyMetaSignature(rawBody, signature, appSecret)) {
        throw ApiError.unauthenticated('Invalid webhook signature');
      }
      const events = parseMetaWebhook(payload);
      let stored = 0;
      for (const event of events) {
        const inserted = await store.insertDeliveryEvent({
          id: `wdev_${randomBytes(10).toString('hex')}`,
          provider: 'meta',
          provider_message_id: event.providerMessageId,
          event: event.event,
          occurred_at: event.occurredAt,
          raw: { phoneNumberId, error: event.error || null },
          created_at: now(),
        });
        if (!inserted) continue;
        stored += 1;
        if (['delivered', 'read', 'failed'].includes(event.event)) {
          await store.updateJobDeliveryStatus(event.providerMessageId, event.event, now()).catch(() => {});
        }
      }
      res.json({ received: true, stored, duplicates: events.length - stored });
    }),
  );

  /* ------------------------------------------------------------------- me */

  router.get(
    '/me',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      const user = await store.findUserById(req.user.sub);
      if (!user || user.deleted_at || user.suspended_at) {
        throw ApiError.unauthenticated('Account is not available');
      }
      res.json({ user: selfUser(user) });
    }),
  );

  router.patch(
    '/me',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      const user = await store.findUserById(req.user.sub);
      if (!user || user.deleted_at || user.suspended_at) {
        throw ApiError.unauthenticated('Account is not available');
      }
      const body = req.body || {};
      const fields = buildUpdates(body, {
        name: (v) => validateString(v, 'name', { min: 2, max: 80 }),
        username: (v) => {
          const username = validateString(v, 'username', { min: 3, max: 24 }).toLowerCase();
          if (!/^[a-z0-9_]{3,24}$/.test(username)) {
            throw ApiError.validation('username may contain lowercase letters, digits and underscores', {
              field: 'username',
            });
          }
          return username;
        },
        bio: optionalText('bio', 300),
        city: optionalText('city', 80),
        avatarUrl: (v) => {
          if (v === '' || v == null) return '';
          const url = validateString(v, 'avatarUrl', { min: 4, max: 500 });
          if (!/^https?:\/\//i.test(url)) {
            throw ApiError.validation('avatarUrl must be an http(s) URL', { field: 'avatarUrl' });
          }
          return url;
        },
      });

      if (fields.username && fields.username !== String(user.username || '').toLowerCase()) {
        const taken = await store.findUserByUsername(fields.username);
        if (taken && taken.id !== user.id) {
          throw ApiError.conflict('USERNAME_TAKEN', 'That username is already taken');
        }
      }
      if (!Object.keys(fields).length) {
        return res.json({ user: selfUser(user) });
      }
      const updated = await store.updateUser(user.id, fields);
      await audit(req, 'user.updated', 'user', user.id, { fields: Object.keys(fields) });
      res.json({ user: selfUser(updated) });
    }),
  );

  router.get(
    '/me/teams',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      const memberships = await store.listUserTeamMemberships(req.user.sub);
      const seen = new Set();
      const items = [];
      for (const membership of memberships) {
        const team = await store.getTeam(membership.team_id);
        if (!team || seen.has(team.id)) continue;
        seen.add(team.id);
        const staff = ['owner', 'captain', 'manager'].includes(membership.role);
        items.push({
          ...(staff ? managerTeam(team) : publicTeam(team)),
          membershipRole: membership.role,
        });
      }
      // Legacy owned teams that predate memberships.
      for (const team of await store.listTeamsByOwner(req.user.sub)) {
        if (seen.has(team.id)) continue;
        seen.add(team.id);
        items.push({ ...managerTeam(team), membershipRole: 'owner' });
      }
      res.json({ items });
    }),
  );

  /* -------------------------------------------------------------- players */

  router.get(
    '/players/:id',
    asyncRoute(async (req, res) => {
      const player = await store.getPlayer(String(req.params.id));
      if (!player) throw ApiError.notFound('Player not found');
      res.json({ player: publicPlayer(player) });
    }),
  );

  /* ---------------------------------------------------------------- teams */

  router.get(
    '/teams',
    asyncRoute(async (_req, res) => {
      const rows = await store.listTeams();
      res.json({ items: rows.map((row) => publicTeam(row)) });
    }),
  );

  router.post(
    '/teams',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      const body = req.body || {};
      const name = validateString(body.name, 'name', { min: 2, max: 60 });
      let shortName = body.shortName
        ? validateString(body.shortName, 'shortName', { min: 2, max: 6 }).toUpperCase()
        : name.replace(/[^A-Za-z0-9]/g, '').slice(0, 3).toUpperCase().padEnd(3, 'X');
      const color = validateInt(body.color ?? 0x0b6b3a, 'color', { min: 0, max: 0xffffffff });
      const teamRow = {
        id: `t_${randomBytes(8).toString('hex')}`,
        name,
        short_name: shortName,
        color,
        owner_user_id: req.user.sub,
        created_at: now(),
      };
      const result = await withIdempotency(req, 'POST /teams', async () => {
        const created = await store.createTeam(teamRow);
        await store.insertTeamMembership({
          id: `tmem_${randomBytes(8).toString('hex')}`,
          team_id: created.id,
          user_id: req.user.sub,
          role: 'owner',
          state: 'active',
          invited_by: req.user.sub,
          created_at: now(),
          updated_at: now(),
        });
        await audit(req, 'team.created', 'team', created.id);
        return { status: 201, body: { team: managerTeam(created) } };
      });
      res
        .status(result.status)
        .set('Idempotency-Replayed', String(Boolean(result.replayed)))
        .json(result.body);
    }),
  );

  router.get(
    '/teams/:id',
    asyncRoute(async (req, res) => {
      const team = await store.getTeam(String(req.params.id));
      if (!team) throw ApiError.notFound('Team not found');
      const players = await store.listPlayersByTeam(team.id);
      res.json({ team: publicTeam(team, players) });
    }),
  );

  router.patch(
    '/teams/:id',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      const team = await store.getTeam(String(req.params.id));
      if (!team) throw ApiError.notFound('Team not found');
      if (!(await teamManagerRole(req.user, team))) {
        throw ApiError.forbidden('Only team staff can change this team');
      }
      const fields = buildUpdates(req.body || {}, {
        name: (v) => validateString(v, 'name', { min: 2, max: 60 }),
        shortName: (v) => validateString(v, 'shortName', { min: 2, max: 6 }).toUpperCase(),
        color: (v) => validateInt(v, 'color', { min: 0, max: 0xffffffff }),
      });
      if (!Object.keys(fields).length) return res.json({ team: managerTeam(team) });
      const updated = await store.updateTeam(team.id, fields);
      await audit(req, 'team.updated', 'team', team.id, { fields: Object.keys(fields) });
      res.json({ team: managerTeam(updated) });
    }),
  );

  router.delete(
    '/teams/:id',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      const team = await store.getTeam(String(req.params.id));
      if (!team) throw ApiError.notFound('Team not found');
      if (!(await teamManagerRole(req.user, team))) {
        throw ApiError.forbidden('Only team staff can delete this team');
      }
      await store.deleteTeam(team.id);
      await audit(req, 'team.deleted', 'team', team.id);
      res.json({ ok: true });
    }),
  );

  /* ---------------------------------------------------------- tournaments */

  router.get(
    '/tournaments',
    asyncRoute(async (req, res) => {
      const limit = parseLimit(req.query.limit, { fallback: 30, max: 50 });
      const rows = await store.listTournaments(limit, true);
      res.json({
        items: rows.map((row) =>
          publicTournament(row, { matchCount: Number(row.match_count ?? row.matchCount ?? 0) }),
        ),
      });
    }),
  );

  router.get(
    '/tournaments/:id',
    asyncRoute(async (req, res) => {
      const row = await store.getTournament(String(req.params.id));
      if (!row || (row.state || 'published') === 'draft') {
        throw ApiError.notFound('Tournament not found');
      }
      const capacity = Number(row.capacity || 0) || Number(row.team_target || 0) || 0;
      const approvedCount = await store.countApprovedRegistrations(row.id);
      res.json({
        tournament: {
          ...publicTournament(row),
          approvedCount,
          slotsLeft: capacity > 0 ? Math.max(0, capacity - approvedCount) : null,
        },
      });
    }),
  );

  router.patch(
    '/tournaments/:id',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      const row = await store.getTournament(String(req.params.id));
      if (!row) throw ApiError.notFound('Tournament not found');
      if (!canManageTournamentRow(req.user, row)) {
        throw ApiError.forbidden('Only the tournament organiser can change this tournament');
      }
      const optional = (field, max) => (v) => validateString(v, field, { min: 1, max });
      const optionalText = (field, max) => (v) => (v === '' || v == null ? '' : validateString(v, field, { min: 1, max }));
      const optionalDate = (field) => (v) => (v == null || v === '' ? null : validateInt(v, field, { min: 0, max: 4_000_000_000_000 }));
      const jsonValue = (check, label) => (v) => {
        if (!check(v)) throw ApiError.validation(`${label} has an invalid shape`, { field: label });
        return v;
      };
      const fields = buildUpdates(req.body || {}, {
        name: (v) => validateString(v, 'name', { min: 3, max: 80 }),
        city: optional('city', 80),
        ground: optional('ground', 120),
        organiserName: optionalText('organiserName', 80),
        organiserNumber: optionalText('organiserNumber', 20),
        organiserEmail: optionalText('organiserEmail', 120),
        category: (v) => validateString(v, 'category', { min: 2, max: 40 }).toUpperCase(),
        ballType: optional('ballType', 40),
        pitchType: optional('pitchType', 40),
        startDate: optionalDate('startDate'),
        endDate: optionalDate('endDate'),
        teamTarget: (v) => validateInt(v, 'teamTarget', { min: 0, max: 256 }),
        capacity: (v) => validateInt(v, 'capacity', { min: 0, max: 256 }),
        needsOfficials: (v) => Boolean(v),
        bannerUrl: optionalText('bannerUrl', 500),
        logoUrl: optionalText('logoUrl', 500),
        rounds: jsonValue(Array.isArray, 'rounds'),
        groups: jsonValue(Array.isArray, 'groups'),
        sponsors: jsonValue(Array.isArray, 'sponsors'),
        heroes: jsonValue((v) => v && typeof v === 'object' && !Array.isArray(v), 'heroes'),
      });
      if (!Object.keys(fields).length) return res.json({ tournament: managerTournament(row) });
      const updated = await store.updateTournament(row.id, fields);
      await audit(req, 'tournament.updated', 'tournament', row.id, {
        fields: Object.keys(fields),
      });
      res.json({ tournament: managerTournament(updated) });
    }),
  );

  router.delete(
    '/tournaments/:id',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      const row = await store.getTournament(String(req.params.id));
      if (!row) throw ApiError.notFound('Tournament not found');
      if (!canManageTournamentRow(req.user, row)) {
        throw ApiError.forbidden('Only the tournament organiser can delete this tournament');
      }
      await store.deleteTournament(row.id);
      await audit(req, 'tournament.deleted', 'tournament', row.id);
      res.json({ ok: true });
    }),
  );

  /* -------------------------------------------------------------- matches */

  router.get(
    '/matches/:id',
    asyncRoute(async (req, res) => {
      const match = await store.getMatch(String(req.params.id));
      if (!match) throw ApiError.notFound('Match not found');
      const [teamA, teamB] = await Promise.all([
        store.getTeam(match.team_a_id),
        store.getTeam(match.team_b_id),
      ]);
      res.json({ match: publicMatch(match, { teamA, teamB }) });
    }),
  );

  /* ------------------------------------------------------ 404 + errors */

  router.use(notFoundHandler);
  router.use(errorHandler(logger));

  return router;
}
