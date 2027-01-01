import { randomBytes } from 'node:crypto';
import express from 'express';
import rateLimit from 'express-rate-limit';
import bcrypt from 'bcryptjs';
import {
  ApiError,
  asyncRoute,
  clientId,
  errorHandler,
  hashIp,
  notFoundHandler,
  parseLimit,
  requestIdMiddleware,
  sha256,
  validateInt,
  validateString,
} from './http.js';
import {
  emailTaken,
  isDefaultUsername,
  isPlaceholderEmail,
  isValidUsername,
  rethrowIdentityConflict,
  suggestUsername,
  usernameTaken,
  validateEmail,
} from './identity.js';
import { createSessionService } from './sessions.js';
import { publicMatch, publicPlayer, publicTeam, publicTournament, managerTeam, managerTournament, publicSession, selfUser } from './projections.js';
import { isAdmin } from './policy.js';
import { teamStaffRole } from './teamAccess.js';
import { registerTeamAndTournamentRoutes } from './teamRoutes.js';
import { registerTournamentCollabRoutes } from './tournamentCollabRoutes.js';
import { registerFixtureRoutes } from './fixtureRoutes.js';
import { registerScoringRoutes } from './scoringRoutes.js';
import { registerScorerInviteRoutes } from './scorerInvites.js';
import { registerPhase8Routes } from './officialsRoutes.js';
import { createOutboxService } from './outbox.js';
import { createRegistrationWaitlist } from './registrationWaitlist.js';
import { registerGroundRoutes } from './grounds.js';
import { registerTournamentBrowseRoutes } from './tournamentBrowseRoutes.js';
import { registerBroadcastRoutes } from './broadcastRoutes.js';
import { registerCommunityRoutes } from './communityRoutes.js';
import { registerDirectoryRoutes } from './directoryRoutes.js';
import { registerMatchStreamRoutes } from './matchStreamRoutes.js';
import { registerHighlightRoutes } from './highlightRoutes.js';
import { registerLookingRoutes } from './lookingRoutes.js';
import { registerMessageRoutes } from './messageRoutes.js';
import { registerMediaRoutes } from './mediaRoutes.js';
import { registerPictureRoutes } from './pictureRoutes.js';
import { registerStoryRoutes } from './storyRoutes.js';
import { registerAppInfoRoutes } from './appInfoRoutes.js';
import { registerPlayerRoutes } from './playerRoutes.js';
import { createMediaStorage } from './mediaStorage.js';
import { registerOrganiserRoutes } from './organiserRoutes.js';
import { registerMatchScoreRoute } from './matchScoreRoute.js';
import { createViewCounter } from './pageViews.js';
import {
  hasTournamentPermission,
  resolveTournamentAccess,
} from './tournamentAccess.js';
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

/** Address of a picture on the web, or nothing. */
const pictureUrl = (field) => (value) => {
  const url = optionalText(field, 500)(value);
  if (url && !/^https?:\/\/[^\s"'<>]+$/i.test(url)) throw ApiError.validation(`${field} must be a web address`, { field });
  return url;
};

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
  /** The same store for pages people only look at; see index.js. */
  watchStore = store,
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
  onPointsChanged = null,
  mediaStorage = undefined,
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
  // Separate from authLimiter: checking while typing must not use up OTP tries.
  const usernameLimiter = rateLimit({
    windowMs: 60_000,
    limit: 120,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (_req, _res, next) => next(ApiError.tooMany('Please wait a moment and try again')),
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

  const auditIn = (target) => async (req, action, entityType, entityId, detail = {}) => {
    try {
      await target.insertAudit({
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
  const audit = auditIn(store);
  const watchAudit = auditIn(watchStore);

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

  const teamManagerRole = (user, team) => teamStaffRole({ store, user, team });

  const canManageTournamentRow = (user, row) =>
    Boolean(row) &&
    (isAdmin(user) ||
      (row.owner_user_id && row.owner_user_id === user.sub) ||
      (row.created_by && row.created_by === user.sub));

  const outbox = createOutboxService({ store, now, whatsappQueue: jobs });
  const waitlist = createRegistrationWaitlist({
    store,
    outbox,
    now,
    secret,
    publicBase: String(env.PUBLIC_BASE_URL || 'https://ticker.acticossportsandevents.com').replace(/\/+$/, ''),
  });
  // index.js runs waitlist.sweep() every minute once the database is ready.
  router.waitlist = waitlist;

  const firstPlayers = registerTeamAndTournamentRoutes(router, {
    store,
    requireAuth: sessions.requireAuth,
    optionalAuth: sessions.optionalAuth,
    audit,
    now,
    secret,
    env,
    outbox,
    waitlist,
  });

  registerTournamentCollabRoutes(router, {
    store,
    requireAuth: sessions.requireAuth,
    optionalAuth: sessions.optionalAuth,
    audit,
    now,
    env,
    outbox,
    waitlist,
  });

  registerGroundRoutes(router, { store, requireAuth: sessions.requireAuth, audit, now });

  const views = createViewCounter({ store, now, secret, logger });
  const organisers = registerOrganiserRoutes(router, {
    store: watchStore,
    views,
    requireAuth: sessions.requireAuth,
    optionalAuth: sessions.optionalAuth,
    audit: watchAudit,
    now,
  });

  // Before the /tournaments/:id routes below, so "browse" is not read as an id.
  registerTournamentBrowseRoutes(router, {
    store: watchStore,
    requireAuth: sessions.requireAuth,
    optionalAuth: sessions.optionalAuth,
    audit: watchAudit,
    now,
    env,
    ratingOf: organisers.ratingOf,
  });

  const ask = registerMessageRoutes(router, {
    store: watchStore, requireAuth: sessions.requireAuth, audit: watchAudit, now, logger,
  });

  const directory = registerDirectoryRoutes(router, {
    store: watchStore,
    ask,
    requireAuth: sessions.requireAuth,
    optionalAuth: sessions.optionalAuth,
    audit: watchAudit,
    now,
    env,
  });

  registerPlayerRoutes(router, {
    store: watchStore,
    views,
    messages: ask,
    requireAuth: sessions.requireAuth,
    optionalAuth: sessions.optionalAuth,
  });

  const publicBase = String(env.PUBLIC_BASE_URL || 'https://ticker.acticossportsandevents.com').replace(/\/+$/, '');
  registerAppInfoRoutes(router, { env, publicBase });

  const storage = mediaStorage === undefined ? createMediaStorage({ env, logger }) : mediaStorage;
  const pictures = registerPictureRoutes(router, {
    store: watchStore,
    storage,
    publicBase,
    requireAuth: sessions.requireAuth,
    audit: watchAudit,
    now,
    logger,
  });

  const stories = registerStoryRoutes(router, {
    store: watchStore,
    storage,
    ask,
    requireAuth: sessions.requireAuth,
    audit: watchAudit,
    now,
    logger,
  });

  const gallery = registerMediaRoutes(router, {
    store: watchStore,
    storage,
    requireAuth: sessions.requireAuth,
    optionalAuth: sessions.optionalAuth,
    audit: watchAudit,
    now,
    logger,
  });

  registerMatchScoreRoute(router, { store: watchStore, now });

  // Work nobody waits for; index.js runs it every minute.
  let lastTidy = 0;
  let lastCount = 0;
  router.background = {
    views,
    gallery,
    async sweep() {
      const tidy = now() - lastTidy > 10 * 60_000;
      if (tidy) lastTidy = now();
      const jobs = [outbox.kick(), views.flush()];
      if (tidy) {
        jobs.push(
          gallery.cleanUp(), pictures.cleanUp(), stories.cleanUp(), views.prune(),
          store.pruneMessageRequestLog(now() - 2 * 24 * 60 * 60 * 1000),
        );
      }
      if (now() - lastCount > 24 * 60 * 60_000) {
        lastCount = now();
        jobs.push(store.refreshCommunityStats());
      }
      for (const done of await Promise.allSettled(jobs)) {
        if (done.status === 'rejected') logger.warn?.(`[background] ${done.reason?.message}`);
      }
    },
  };

  registerFixtureRoutes(router, {
    store,
    requireAuth: sessions.requireAuth,
    audit,
    now,
    outbox,
    onPointsChanged,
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

  registerScorerInviteRoutes(router, {
    store,
    requireAuth: sessions.requireAuth,
    audit,
    now,
    env,
    outbox,
    publicBase,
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

  const highlights = registerHighlightRoutes(router, {
    store: watchStore,
    requireAuth: sessions.requireAuth,
    optionalAuth: sessions.optionalAuth,
    audit: watchAudit,
    now,
  });

  registerMatchStreamRoutes(router, {
    store,
    requireAuth: sessions.requireAuth,
    optionalAuth: sessions.optionalAuth,
    audit,
    now,
    onSaved: highlights.onMatchStreamSaved,
  });

  registerCommunityRoutes(router, {
    store,
    requireAuth: sessions.requireAuth,
    optionalAuth: sessions.optionalAuth,
    audit,
    now,
  });
  registerLookingRoutes(router, { store, ask, requireAuth: sessions.requireAuth, audit, now });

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
      const { sub } = sessions.verifyAccessToken(tokens.accessToken);
      const user = await store.findUserById(sub);
      res.json({ ...tokens, user: selfUser(user) });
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

  /** Live "is this username free?" check, with a free alternative when it is not. */
  router.get(
    '/auth/username-check',
    usernameLimiter,
    sessions.optionalAuth,
    asyncRoute(async (req, res) => {
      const username = String(req.query.username || '').trim().toLowerCase();
      if (!isValidUsername(username)) {
        throw ApiError.validation(
          'Username must be 3-24 characters: lowercase letters, numbers or underscore',
          { field: 'username' },
        );
      }
      const owner = await store.findUserByUsername(username);
      const available = !owner || owner.id === req.user?.sub;
      const seed = String(req.query.name || '').trim().slice(0, 80) || username;
      res.json({
        username,
        available,
        suggestion: available ? null : await suggestUsername(store, seed),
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
      if (body.username && !isValidUsername(username)) {
        throw ApiError.validation(
          'Username must be 3-24 characters: lowercase letters, numbers or underscore',
          { field: 'username' },
        );
      }
      if (!body.username && isDefaultUsername(username)) {
        username = (await suggestUsername(store, name)) || username;
      }
      if (!isValidUsername(username)) {
        username = `user_${String(user.id).replace(/[^a-z0-9]/gi, '').slice(-8).toLowerCase()}`;
      }
      // Email is mandatory, but an account that already has one may keep it.
      const email =
        body.email || isPlaceholderEmail(user.email) ? validateEmail(body.email) : undefined;
      const termsVersion = validateString(body.termsVersion ?? 'v1', 'termsVersion', { min: 1, max: 24 });
      if (username !== String(user.username || '').toLowerCase()) {
        const taken = await store.findUserByUsername(username);
        if (taken && taken.id !== user.id) {
          throw usernameTaken(await suggestUsername(store, name));
        }
      }
      if (email && email !== String(user.email || '').toLowerCase()) {
        const taken = await store.findUserByEmail(email);
        if (taken && taken.id !== user.id) throw emailTaken();
      }
      const timestamp = now();
      const updated = await store.updateUser(user.id, {
        name,
        username,
        email,
        termsVersion,
        termsAcceptedAt: timestamp,
        onboardingCompletedAt: timestamp,
      }).catch(rethrowIdentityConflict);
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
      waitlist,
      onCommunityChanged: directory.forget,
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
        email: validateEmail,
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
          throw usernameTaken(await suggestUsername(store, fields.name || user.name));
        }
      }
      if (fields.email && fields.email !== String(user.email || '').toLowerCase()) {
        const taken = await store.findUserByEmail(fields.email);
        if (taken && taken.id !== user.id) throw emailTaken();
      }
      if (!Object.keys(fields).length) {
        return res.json({ user: selfUser(user) });
      }
      const updated = await store.updateUser(user.id, fields).catch(rethrowIdentityConflict);
      await audit(req, 'user.updated', 'user', user.id, { fields: Object.keys(fields) });
      res.json({ user: selfUser(updated) });
    }),
  );

  /**
   * Deletes the account for good. Scorecards keep the names that were typed in
   * them; everything that says who this person is goes, and the phone number
   * can start a new account.
   */
  router.delete(
    '/me',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      if (req.body?.confirm !== 'DELETE') {
        throw ApiError.validation('Please confirm that the account should be deleted.', { field: 'confirm' });
      }
      const user = await store.findUserById(req.user.sub);
      if (!user || user.deleted_at) throw ApiError.unauthenticated('Account is not available');
      const photos = await store.deleteAccount(user.id, now());
      await audit(req, 'user.deleted', 'user', user.id);
      if (photos.length && storage) {
        await storage.remove(photos).catch((err) => logger.error?.('[account] photos are still in storage:', err.message));
      }
      res.json({ ok: true });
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
        ? validateString(body.shortName, 'shortName', { min: 1, max: 6 }).toUpperCase()
        : name.replace(/[^A-Za-z0-9]/g, '').slice(0, 3).toUpperCase().padEnd(3, 'X');
      const color = validateInt(body.color ?? 0x0b6b3a, 'color', { min: 0, max: 0xffffffff });
      // The app names a new team itself, so a repeated request cannot add it twice.
      const id = body.id === undefined ? `t_${randomBytes(8).toString('hex')}` : clientId(body.id);
      const first = firstPlayers.readFirstPlayers(body);
      const known = body.id === undefined ? null : await store.getTeam(id);
      const answer = async (team) => {
        const done = await firstPlayers.addFirstPlayers(req, team, first);
        return { team: managerTeam(done.team), ...(done.captainInvite ? { captainInvite: done.captainInvite } : {}) };
      };
      if (known) {
        if (known.owner_user_id !== req.user.sub) throw ApiError.conflict('ID_IN_USE', 'Please try again.');
        return res.json(await answer(known));
      }
      const teamRow = {
        id,
        name,
        short_name: shortName,
        color,
        city: optionalText('city', 80)(body.city),
        logo_url: pictureUrl('logoUrl')(body.logoUrl),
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
      // Outside the saved answer above: a captain's link is never stored.
      const body201 = first.captain || first.me ? await answer(await store.getTeam(result.body.team.id)) : result.body;
      res
        .status(result.status)
        .set('Idempotency-Replayed', String(Boolean(result.replayed)))
        .json(body201);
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
        throw ApiError.forbidden('Only the owner, captain or manager can change this team.');
      }
      const fields = buildUpdates(req.body || {}, {
        name: (v) => validateString(v, 'name', { min: 2, max: 60 }),
        shortName: (v) => validateString(v, 'shortName', { min: 1, max: 6 }).toUpperCase(),
        color: (v) => validateInt(v, 'color', { min: 0, max: 0xffffffff }),
        city: optionalText('city', 80),
        logoUrl: pictureUrl('logoUrl'),
      });
      const captainId = req.body?.captainPlayerId;
      if (captainId) {
        const player = await store.getPlayer(String(captainId));
        if (!player || player.team_id !== team.id) {
          throw ApiError.validation('The captain must be in the squad.', { field: 'captainPlayerId' });
        }
      }
      if (!Object.keys(fields).length && captainId === undefined) return res.json({ team: managerTeam(team) });
      let updated = await store.updateTeam(team.id, fields);
      if (captainId !== undefined) updated = await store.setTeamCaptain(team.id, captainId ? String(captainId) : null);
      await audit(req, 'team.updated', 'team', team.id, {
        fields: [...Object.keys(fields), ...(captainId === undefined ? [] : ['captainPlayerId'])],
      });
      res.json({ team: managerTeam(updated) });
    }),
  );

  router.delete(
    '/teams/:id',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      const team = await store.getTeam(String(req.params.id));
      if (!team) throw ApiError.notFound('Team not found');
      if (!['admin', 'owner'].includes(await teamManagerRole(req.user, team))) {
        throw ApiError.forbidden('Only the owner can delete this team.');
      }
      if (await store.teamInUse(team.id)) {
        throw ApiError.conflict(
          'TEAM_IN_USE',
          'This team has played matches or entered a tournament, so it cannot be deleted.',
        );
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
    sessions.optionalAuth,
    asyncRoute(async (req, res) => {
      const row = await store.getTournament(String(req.params.id));
      if (!row) throw ApiError.notFound('Tournament not found');
      const access = await resolveTournamentAccess({ store, user: req.user, tournament: row });
      if ((row.state || 'published') === 'draft' && !access.owner && !(access.member && access.role !== 'viewer')) {
        throw ApiError.notFound('Tournament not found');
      }
      const capacity = Number(row.capacity || 0) || Number(row.team_target || 0) || 0;
      const approvedCount = await store.countApprovedRegistrations(row.id);
      res.json({
        tournament: {
          // Contact details only for people who manage this tournament.
          ...(hasTournamentPermission(access, 'manage_tournament')
            ? managerTournament(row)
            : publicTournament(row)),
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
      const access = await resolveTournamentAccess({ store, user: req.user, tournament: row });
      if (!hasTournamentPermission(access, 'manage_tournament')) {
        throw ApiError.forbidden('Only the tournament owner can change these settings');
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
        matchTypes: (v) => {
          if (!Array.isArray(v)) throw ApiError.validation('matchTypes must be an array', { field: 'matchTypes' });
          return [...new Set(v.map((item) => validateString(String(item), 'matchTypes', { min: 1, max: 40 })))].slice(0, 8);
        },
        squadLockAt: optionalDate('squadLockAt'),
        registrationClosesAt: (v) => {
          const next = optionalDate('registrationClosesAt')(v);
          if (next && next !== Number(row.registration_closes_at) && next <= now()) {
            throw ApiError.validation('Choose a last date in the future', { field: 'registrationClosesAt' });
          }
          return next || null;
        },
        state: (v) => {
          const next = String(v).trim().toLowerCase();
          const allowed = {
            draft: ['published', 'cancelled'],
            published: ['in_progress', 'completed', 'cancelled'],
            in_progress: ['completed', 'cancelled'],
            completed: [],
            cancelled: [],
          };
          const current = row.state || 'published';
          if (next === current) return next;
          if (!['draft', 'published', 'in_progress', 'completed', 'cancelled'].includes(next) || !(allowed[current] || []).includes(next)) {
            throw ApiError.conflict('INVALID_STATE', `Cannot move tournament from ${current} to ${next}`, {
              from: current,
              to: next,
            });
          }
          return next;
        },
        registrationState: (v) => {
          const next = String(v).trim().toLowerCase();
          if (!['closed', 'open', 'paused'].includes(next)) {
            throw ApiError.validation('registrationState must be closed, open or paused', { field: 'registrationState' });
          }
          if (next === 'open' && !['published', 'in_progress'].includes(
            req.body?.state !== undefined ? String(req.body.state).toLowerCase() : row.state,
          )) {
            throw ApiError.conflict('TOURNAMENT_NOT_PUBLISHED', 'Publish the tournament before opening registration');
          }
          return next;
        },
      });
      if (!Object.keys(fields).length) return res.json({ tournament: managerTournament(row) });
      const updated = await store.updateTournament(row.id, fields);
      await audit(req, 'tournament.updated', 'tournament', row.id, {
        fields: Object.keys(fields),
      });
      // More slots may have been added: ready teams move up straight away.
      if (fields.capacity !== undefined || fields.teamTarget !== undefined) {
        await waitlist.promoteNext(row.id);
      }
      res.json({ tournament: managerTournament(updated) });
    }),
  );

  router.delete(
    '/tournaments/:id',
    sessions.requireAuth,
    asyncRoute(async (req, res) => {
      const row = await store.getTournament(String(req.params.id));
      if (!row) throw ApiError.notFound('Tournament not found');
      const access = await resolveTournamentAccess({ store, user: req.user, tournament: row });
      if (!hasTournamentPermission(access, 'manage_tournament')) {
        throw ApiError.forbidden('Only the tournament owner can delete this tournament');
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
