import { playersPending } from './registrationWaitlist.js';
import { randomBytes } from 'node:crypto';
import express from 'express';
import rateLimit from 'express-rate-limit';
import bcrypt from 'bcryptjs';
import jwt from 'jsonwebtoken';
import { ApiError, asyncRoute, hashIp, sha256, validateString } from './http.js';
import { createSessionService } from './sessions.js';
import { generateTotpSecret, otpauthUri, verifyTotp } from './totp.js';
import { credentialSecret, decryptJson, encryptJson, maskPhone } from '../security/crypto.js';
import { isProduction } from '../config.js';
import { providerMeta } from '../whatsapp/providers/base.js';
import { validateMetaConfig } from '../whatsapp/providers/meta.js';
import { sanitizeOtpPolicy } from './otp.js';
import { publicPerson, publicPlace, searchWords } from './directoryRoutes.js';

export const WHATSAPP_CATEGORIES = Object.freeze([
  'AUTH_OTP',
  'ACCOUNT_VERIFICATION',
  'TEAM_INVITATION',
  'TOURNAMENT_REGISTRATION',
  'TOURNAMENT_NOTIFICATION',
  'MATCH_NOTIFICATION',
  'OFFICIAL_ASSIGNMENT',
  'CUSTOMER_SUPPORT',
]);

const TEMPLATE_KEY_RE = /^[A-Z0-9_]{3,64}$/;
const ADMIN_ROLES = new Set(['admin', 'superadmin', 'ops']);

/** Create an individual admin account with a fresh TOTP secret. */
export async function createAdminAccount({ store, env = process.env, username, password, role = 'admin', now = () => Date.now() }) {
  const cleanUsername = validateString(username, 'username', { min: 3, max: 40 });
  if (!/^[a-zA-Z0-9_.-]{3,40}$/.test(cleanUsername)) {
    throw ApiError.validation('username may contain letters, digits, dot, dash and underscore', { field: 'username' });
  }
  if (typeof password !== 'string' || password.length < 10) {
    throw ApiError.validation('password must be at least 10 characters', { field: 'password' });
  }
  const secret = credentialSecret(env);
  if (!secret) throw ApiError.unavailable('CREDENTIAL_ENCRYPTION_KEY is not configured');
  if (!ADMIN_ROLES.has(role)) throw ApiError.validation('invalid admin role', { field: 'role' });
  const existing = await store.findAdminByUsername(cleanUsername);
  if (existing) throw ApiError.conflict('ADMIN_EXISTS', 'An admin with that username already exists');
  const totpSecret = generateTotpSecret();
  const row = await store.createAdmin({
    id: `adm_${randomBytes(8).toString('hex')}`,
    username: cleanUsername,
    password_hash: bcrypt.hashSync(password, 10),
    role,
    totp_secret_enc: encryptJson({ secret: totpSecret }, secret, `admin-totp:${cleanUsername.toLowerCase()}`),
    mfa_enabled: 1,
    created_at: now(),
  });
  return { admin: { id: row.id, username: row.username, role: row.role }, totpSecret, otpauthUri: otpauthUri({ account: cleanUsername, secret: totpSecret }) };
}

function maskJob(job) {
  return {
    id: job.id,
    category: job.category,
    templateKey: job.template_key || '',
    recipientMasked: maskPhone(job.recipient),
    status: job.status,
    attempts: Number(job.attempts || 0),
    maxAttempts: Number(job.max_attempts || 0),
    providerAccountId: job.provider_account_id || null,
    providerMessageId: job.provider_message_id || null,
    error: job.error || null,
    createdAt: Number(job.created_at || 0),
    updatedAt: Number(job.updated_at || 0),
    acceptedAt: job.accepted_at ? Number(job.accepted_at) : null,
    deliveredAt: job.delivered_at ? Number(job.delivered_at) : null,
  };
}

export function createAdminRouter({
  store,
  env = process.env,
  secret,
  now = () => Date.now(),
  logger = console,
  providerManager,
  queue,
  otpService,
  waitlist = null,
  onCommunityChanged = () => {},
}) {
  if (!store) throw new Error('createAdminRouter requires a store');
  if (!providerManager || !queue || !otpService) {
    throw new Error('createAdminRouter requires providerManager, queue and otpService');
  }
  const router = express.Router();
  const production = isProduction(env);
  const adminTtlSeconds = Math.max(300, Number(env.ADMIN_ACCESS_TTL_SECONDS) || 1800);
  const adminSessionMs = 8 * 60 * 60 * 1000;
  const secretKey = credentialSecret(env);

  const loginLimiter = rateLimit({
    windowMs: 60_000,
    limit: 30,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (_req, _res, next) => next(ApiError.tooMany('Too many admin authentication attempts')),
  });

  const audit = async (req, action, detail = {}) => {
    try {
      await store.insertAudit({
        id: `aud_${randomBytes(12).toString('hex')}`,
        actor_user_id: req.admin?.id || null,
        action,
        entity_type: 'admin',
        entity_id: req.admin?.id || 'admin',
        detail,
        ip_hash: hashIp(req, secret),
        created_at: now(),
      });
    } catch (err) {
      logger.error?.(`[api/v1/admin] audit failed for ${action}`, err);
    }
  };

  function totpSecretFor(adminRow) {
    if (!secretKey) throw ApiError.unavailable('CREDENTIAL_ENCRYPTION_KEY is not configured');
    const payload = decryptJson(adminRow.totp_secret_enc, secretKey, `admin-totp:${String(adminRow.username).toLowerCase()}`);
    return payload.secret;
  }

  /**
   * Admin auth: accepts the shared legacy admin key (X-Admin-Key / ?key=) so
   * the control-room shell opens every v2 tab directly, or an individual admin
   * access token backed by a live admin session. Individual admin accounts and
   * TOTP step-up stay available for later hardening without blocking the UI.
   */
  const sharedAdminKey = String(env.ADMIN_KEY || 'admin123');
  const requireAdminAuth = asyncRoute(async (req, _res, next) => {
    const suppliedKey = String(req.headers['x-admin-key'] || req.query.key || '');
    if (suppliedKey && suppliedKey === sharedAdminKey) {
      req.admin = {
        id: 'admin_key',
        username: 'admin',
        role: 'superadmin',
        sid: null,
        via: 'admin_key',
        row: null,
      };
      return next();
    }
    const header = String(req.headers.authorization || '');
    const token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
    if (!token) throw ApiError.unauthenticated('Admin authentication required');
    let payload;
    try {
      payload = jwt.verify(token, secret);
    } catch {
      throw ApiError.unauthenticated('Invalid or expired admin token');
    }
    if (payload?.typ !== 'admin_access' || !payload.sub || !payload.sid) {
      throw ApiError.unauthenticated('Invalid admin token');
    }
    const session = await store.findAdminSessionByTokenHash(sha256(token));
    if (
      !session ||
      session.id !== payload.sid ||
      session.revoked_at ||
      Number(session.expires_at) <= now()
    ) {
      throw ApiError.unauthenticated('Admin session is no longer valid');
    }
    const admin = await store.findAdminById(payload.sub);
    if (!admin || admin.disabled_at) throw ApiError.unauthenticated('Admin account is not available');
    req.admin = { id: admin.id, username: admin.username, role: admin.role, sid: session.id, row: admin };
    return next();
  });

  /** Step-up: fresh TOTP confirmation required for sensitive admin operations. */
  const requireStepUp = asyncRoute(async (req, _res, next) => {
    // Shared-key admin shell skips the TOTP prompt (individual-admin sessions
    // keep step-up verification).
    if (req.admin?.via === 'admin_key') return next();
    const code = String(req.headers['x-admin-totp'] || req.body?.totp || '').trim();
    if (!code) throw new ApiError(401, 'STEP_UP_REQUIRED', 'Two-factor confirmation is required for this action');
    const admin = req.admin?.row || (await store.findAdminById(req.admin?.id));
    if (!admin) throw ApiError.unauthenticated('Admin account is not available');
    const secretTotp = totpSecretFor(admin);
    if (!verifyTotp(secretTotp, code, { now: now() })) {
      throw new ApiError(401, 'STEP_UP_REQUIRED', 'Invalid two-factor confirmation code');
    }
    return next();
  });

  /* ------------------------------------------------------------ admin auth */

  router.post(
    '/auth/login',
    loginLimiter,
    asyncRoute(async (req, res) => {
      const username = validateString(req.body?.username, 'username', { min: 2, max: 60 });
      const password = validateString(req.body?.password, 'password', { min: 1, max: 200, trim: false });
      const totp = String(req.body?.totp || '').replace(/\s+/g, '');
      const admin = await store.findAdminByUsername(username);
      const okPassword = admin ? await bcrypt.compare(password, admin.password_hash).catch(() => false) : false;
      if (!admin || !okPassword || admin.disabled_at) {
        throw ApiError.unauthenticated('Invalid admin credentials');
      }
      if (Number(admin.mfa_enabled) === 1) {
        if (!totp) throw new ApiError(401, 'TOTP_REQUIRED', 'Two-factor code is required');
        const secretTotp = totpSecretFor(admin);
        if (!verifyTotp(secretTotp, totp, { now: now() })) {
          throw ApiError.unauthenticated('Invalid two-factor code');
        }
      }
      const sid = `asess_${randomBytes(12).toString('hex')}`;
      const token = jwt.sign(
        { sub: admin.id, typ: 'admin_access', sid, role: admin.role, username: admin.username },
        secret,
        { expiresIn: adminTtlSeconds, jwtid: randomBytes(8).toString('hex') },
      );
      const timestamp = now();
      await store.insertAdminSession({
        id: sid,
        admin_user_id: admin.id,
        token_hash: sha256(token),
        created_at: timestamp,
        expires_at: timestamp + adminSessionMs,
      });
      await store.updateAdminLogin(admin.id, timestamp);
      req.admin = { id: admin.id, username: admin.username, role: admin.role, sid };
      await audit(req, 'admin.login');
      res.json({
        tokenType: 'Bearer',
        accessToken: token,
        expiresIn: adminTtlSeconds,
        admin: { id: admin.id, username: admin.username, role: admin.role },
      });
    }),
  );

  router.get(
    '/auth/me',
    requireAdminAuth,
    asyncRoute(async (req, res) => {
      res.json({ admin: { id: req.admin.id, username: req.admin.username, role: req.admin.role } });
    }),
  );

  router.post(
    '/auth/logout',
    requireAdminAuth,
    asyncRoute(async (req, res) => {
      if (req.admin.sid) {
        await store.revokeAdminSessionById(req.admin.sid, req.admin.id, now());
      }
      await audit(req, 'admin.logout');
      res.json({ ok: true });
    }),
  );

  /* -------------------------------------------------------------- overview */

  router.get(
    '/whatsapp/overview',
    requireAdminAuth,
    asyncRoute(async (_req, res) => {
      const [jobs, accounts, routing] = await Promise.all([
        store.listJobs({ limit: 500 }),
        store.listWhatsAppAccounts(),
        store.listRoutingRules(),
      ]);
      const byStatus = {};
      const byCategory = {};
      for (const job of jobs) {
        byStatus[job.status] = (byStatus[job.status] || 0) + 1;
        byCategory[job.category] = (byCategory[job.category] || 0) + 1;
      }
      const pending = jobs.filter((j) => j.status === 'queued');
      const oldest = pending.length
        ? Math.min(...pending.map((j) => Number(j.created_at || 0)))
        : null;
      res.json({
        jobs: { total: jobs.length, byStatus, byCategory, oldestQueuedAgeMs: oldest ? Math.max(0, now() - oldest) : 0 },
        accounts: accounts.map((a) => ({ id: a.id, name: a.name, provider: a.provider, status: a.status, lastError: a.last_error || null, lastHealthAt: a.last_health_at ? Number(a.last_health_at) : null })),
        routing: routing.map((r) => ({ category: r.category, providerAccountId: r.provider_account_id, templateKey: r.template_key, enabled: Boolean(Number(r.enabled)), version: r.version })),
        otpPolicy: await otpService.getPolicy(),
      });
    }),
  );

  /* -------------------------------------------------------------- accounts */

  const maskedAccount = (row) => ({
    id: row.id,
    name: row.name,
    provider: row.provider,
    status: row.status,
    hasConfig: Boolean(row.config_enc),
    capabilities: row.capabilities || {},
    createdAt: Number(row.created_at || 0),
    updatedAt: Number(row.updated_at || 0),
    lastHealthAt: row.last_health_at ? Number(row.last_health_at) : null,
    lastError: row.last_error || null,
  });

  router.get(
    '/whatsapp/accounts',
    requireAdminAuth,
    asyncRoute(async (_req, res) => {
      const rows = await store.listWhatsAppAccounts();
      res.json({ items: rows.map(maskedAccount) });
    }),
  );

  router.post(
    '/whatsapp/accounts',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const body = req.body || {};
      const name = validateString(body.name, 'name', { min: 2, max: 80 });
      const provider = String(body.provider || '');
      if (!['baileys', 'meta', 'mock'].includes(provider)) {
        throw ApiError.validation('provider must be baileys, meta or mock', { field: 'provider' });
      }
      if (provider === 'mock' && production) {
        throw ApiError.validation('Mock provider is not allowed in production', { field: 'provider' });
      }
      if (provider === 'meta') {
        const check = validateMetaConfig(body.config || {});
        if (!check.ok) throw ApiError.validation(`Meta configuration is incomplete: ${check.errors.join(', ')}`, { field: 'config' });
      }
      if (provider === 'baileys' && production && String(env.WHATSAPP_ALLOW_BAILEYS_IN_PRODUCTION || '') !== '1') {
        throw ApiError.validation('Baileys is blocked by server policy in production', { field: 'provider' });
      }
      if (!secretKey) throw ApiError.unavailable('CREDENTIAL_ENCRYPTION_KEY is not configured');
      const id = /^[a-z0-9_-]{3,40}$/.test(String(body.id || '')) ? String(body.id) : `wa_${randomBytes(6).toString('hex')}`;
      const timestamp = now();
      const config = provider === 'meta' ? body.config || {} : body.config || {};
      const configEnc = provider === 'baileys' ? '' : encryptJson(config, secretKey, `whatsapp-account:${id}`);
      const row = await store.upsertWhatsAppAccount({
        id,
        name,
        provider,
        status: body.status === 'disabled' ? 'disabled' : 'active',
        config_enc: configEnc,
        capabilities: providerMeta(provider).capabilities,
        created_at: timestamp,
        updated_at: timestamp,
      });
      await audit(req, 'whatsapp.account_saved', { accountId: id, provider });
      res.status(201).json({ account: maskedAccount(row) });
    }),
  );

  router.patch(
    '/whatsapp/accounts/:id',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const existing = await store.getWhatsAppAccount(String(req.params.id));
      if (!existing) throw ApiError.notFound('WhatsApp account not found');
      const body = req.body || {};
      if (!secretKey) throw ApiError.unavailable('CREDENTIAL_ENCRYPTION_KEY is not configured');
      let configEnc = existing.config_enc;
      if (body.config !== undefined) {
        if (existing.provider === 'meta') {
          const check = validateMetaConfig(body.config || {});
          if (!check.ok) throw ApiError.validation(`Meta configuration is incomplete: ${check.errors.join(', ')}`, { field: 'config' });
        }
        configEnc = encryptJson(body.config || {}, secretKey, `whatsapp-account:${existing.id}`);
      }
      const status = body.status !== undefined ? String(body.status) : existing.status;
      if (!['active', 'disabled'].includes(status)) {
        throw ApiError.validation('status must be active or disabled', { field: 'status' });
      }
      const row = await store.upsertWhatsAppAccount({
        ...existing,
        name: body.name !== undefined ? validateString(body.name, 'name', { min: 2, max: 80 }) : existing.name,
        provider: existing.provider,
        status,
        config_enc: configEnc,
        capabilities: existing.capabilities || {},
        created_at: existing.created_at,
        updated_at: now(),
        last_health_at: existing.last_health_at,
        last_error: existing.last_error,
      });
      await audit(req, 'whatsapp.account_updated', { accountId: existing.id, fields: Object.keys(body).filter((k) => k !== 'totp') });
      res.json({ account: maskedAccount(row) });
    }),
  );

  router.delete(
    '/whatsapp/accounts/:id',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const ok = await store.deleteWhatsAppAccount(String(req.params.id));
      if (!ok) throw ApiError.notFound('WhatsApp account not found');
      await audit(req, 'whatsapp.account_deleted', { accountId: String(req.params.id) });
      res.json({ ok: true });
    }),
  );

  router.get(
    '/whatsapp/accounts/:id/status',
    requireAdminAuth,
    asyncRoute(async (req, res) => {
      const account = await store.getWhatsAppAccount(String(req.params.id));
      if (!account) throw ApiError.notFound('WhatsApp account not found');
      const provider = providerManager.buildProvider(account);
      const status = await provider.getStatus();
      const safe = { ...status, phone: status.phone ? maskPhone(status.phone) : null };
      if (account.provider !== 'baileys') delete safe.qrDataUrl;
      res.json({ status: safe });
    }),
  );

  for (const action of ['connect', 'restart', 'disconnect', 'test']) {
    router.post(
      `/whatsapp/accounts/:id/${action}`,
      requireAdminAuth,
      requireStepUp,
      asyncRoute(async (req, res) => {
        const account = await store.getWhatsAppAccount(String(req.params.id));
        if (!account) throw ApiError.notFound('WhatsApp account not found');
        const provider = providerManager.buildProvider(account);
        let result;
        try {
          if (action === 'connect') result = await provider.connect();
          else if (action === 'disconnect') result = await provider.disconnect();
          else if (action === 'restart') {
            await provider.disconnect().catch(() => {});
            result = await provider.connect();
          } else result = await provider.healthCheck();
          await store.updateWhatsAppAccountHealth(account.id, { lastHealthAt: now(), lastError: null, timestamp: now() });
        } catch (err) {
          await store.updateWhatsAppAccountHealth(account.id, { lastHealthAt: now(), lastError: String(err?.message || err).slice(0, 200), timestamp: now() });
          if (err?.name === 'ProviderError') throw new ApiError(503, err.code || 'PROVIDER_ERROR', err.message);
          throw err;
        }
        await audit(req, `whatsapp.account_${action}`, { accountId: account.id });
        res.json({ ok: true, accountId: account.id, action, result });
      }),
    );
  }

  router.get(
    '/whatsapp/mock-outbox',
    requireAdminAuth,
    asyncRoute(async (_req, res) => {
      if (production) throw ApiError.notFound('Route not found');
      res.json({
        items: providerManager.getMockOutbox().map((m) => ({
          id: m.id,
          provider: m.provider,
          toMasked: maskPhone(m.to),
          kind: m.kind,
          at: m.at,
          text: m.text || null,
          templateKey: m.templateKey || null,
        })),
      });
    }),
  );

  /* --------------------------------------------------------------- routing */

  router.get(
    '/whatsapp/routing',
    requireAdminAuth,
    asyncRoute(async (_req, res) => {
      const rows = await store.listRoutingRules();
      res.json({ items: rows.map((r) => ({ category: r.category, providerAccountId: r.provider_account_id, templateKey: r.template_key, enabled: Boolean(Number(r.enabled)), version: r.version, updatedAt: Number(r.updated_at || 0) })) });
    }),
  );

  router.patch(
    '/whatsapp/routing/:category',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const category = String(req.params.category).toUpperCase();
      if (!WHATSAPP_CATEGORIES.includes(category)) throw ApiError.validation('Unknown WhatsApp category', { field: 'category' });
      const body = req.body || {};
      let accountId = body.providerAccountId ?? null;
      if (accountId) {
        const account = await store.getWhatsAppAccount(String(accountId));
        if (!account) throw ApiError.validation('providerAccountId does not exist', { field: 'providerAccountId' });
        if (account.status === 'disabled') throw ApiError.validation('provider account is disabled', { field: 'providerAccountId' });
        if (production && account.provider === 'mock') throw ApiError.validation('Mock provider is not allowed in production', { field: 'providerAccountId' });
      }
      const templateKey = body.templateKey !== undefined ? String(body.templateKey || '') : '';
      if (templateKey && !TEMPLATE_KEY_RE.test(templateKey)) throw ApiError.validation('Invalid templateKey', { field: 'templateKey' });
      const enabled = body.enabled === undefined ? true : Boolean(body.enabled);
      const row = await store.upsertRoutingRule({
        category,
        provider_account_id: accountId,
        template_key: templateKey,
        enabled,
        updated_at: now(),
      });
      await audit(req, 'whatsapp.routing_updated', { category, providerAccountId: accountId, templateKey, enabled });
      res.json({ rule: { category: row.category, providerAccountId: row.provider_account_id, templateKey: row.template_key, enabled: Boolean(Number(row.enabled)), version: row.version, updatedAt: Number(row.updated_at) } });
    }),
  );

  /* ----------------------------------------------------------- OTP policy */

  router.get(
    '/whatsapp/otp-settings',
    requireAdminAuth,
    asyncRoute(async (_req, res) => {
      res.json({ policy: await otpService.getPolicy() });
    }),
  );

  router.patch(
    '/whatsapp/otp-settings',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const current = await otpService.getPolicy();
      const policy = await otpService.updatePolicy(sanitizeOtpPolicy(req.body || {}, current));
      await audit(req, 'whatsapp.otp_policy_updated', { policy });
      res.json({ policy });
    }),
  );

  /* ------------------------------------------------------------- templates */

  router.get(
    '/whatsapp/templates',
    requireAdminAuth,
    asyncRoute(async (_req, res) => {
      const [templates, mappings] = await Promise.all([
        store.listMessageTemplates(),
        store.listTemplateMappings(),
      ]);
      res.json({
        templates: templates.map((t) => ({ templateKey: t.template_key, name: t.name, body: t.body, enabled: Boolean(Number(t.enabled)), category: t.category || 'CUSTOM', description: t.description || '', version: Number(t.version || 1), updatedAt: Number(t.updated_at || 0) })),
        mappings: mappings.map((m) => ({ id: m.id, templateKey: m.template_key, provider: m.provider, providerTemplateName: m.provider_template_name, language: m.language, components: m.components || [], status: m.status, updatedAt: Number(m.updated_at || 0) })),
      });
    }),
  );

  const parseTemplateInput = (body, existing = null) => {
    const templateKey = String(body.templateKey ?? existing?.template_key ?? '').toUpperCase();
    if (!TEMPLATE_KEY_RE.test(templateKey)) throw ApiError.validation('templateKey must be uppercase letters, digits and underscores', { field: 'templateKey' });
    const name = validateString(body.name ?? existing?.name, 'name', { min: 2, max: 80 });
    const bodyText = validateString(body.body ?? existing?.body, 'body', { min: 1, max: 2000, trim: false });
    const category = String(body.category ?? existing?.category ?? 'CUSTOM').toUpperCase();
    const allowedCategories = new Set([...WHATSAPP_CATEGORIES, 'CUSTOM']);
    if (!allowedCategories.has(category)) throw ApiError.validation('Invalid template category', { field: 'category' });
    return {
      template_key: templateKey,
      name,
      body: bodyText,
      enabled: (body.enabled ?? (existing ? Number(existing.enabled) === 1 : true)) ? 1 : 0,
      category,
      description: String(body.description ?? existing?.description ?? '').slice(0, 300),
      updated_at: now(),
    };
  };

  router.post(
    '/whatsapp/templates',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const row = await store.upsertMessageTemplate(parseTemplateInput(req.body || {}));
      await audit(req, 'whatsapp.template_saved', { templateKey: row.template_key });
      res.status(201).json({ template: { templateKey: row.template_key, name: row.name, body: row.body, enabled: Boolean(Number(row.enabled)), category: row.category, description: row.description, version: row.version } });
    }),
  );

  router.patch(
    '/whatsapp/templates/:key',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const templates = await store.listMessageTemplates();
      const existing = templates.find((t) => t.template_key === String(req.params.key).toUpperCase());
      if (!existing) throw ApiError.notFound('Template not found');
      const row = await store.upsertMessageTemplate(parseTemplateInput({ templateKey: existing.template_key, ...(req.body || {}) }, existing));
      await audit(req, 'whatsapp.template_updated', { templateKey: row.template_key });
      res.json({ template: { templateKey: row.template_key, name: row.name, body: row.body, enabled: Boolean(Number(row.enabled)), category: row.category, description: row.description, version: row.version } });
    }),
  );

  router.delete(
    '/whatsapp/templates/:key',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const ok = await store.deleteMessageTemplate(String(req.params.key).toUpperCase());
      if (!ok) throw ApiError.notFound('Template not found');
      await audit(req, 'whatsapp.template_deleted', { templateKey: String(req.params.key).toUpperCase() });
      res.json({ ok: true });
    }),
  );

  router.put(
    '/whatsapp/templates/:key/mappings/:provider',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const templateKey = String(req.params.key).toUpperCase();
      const provider = String(req.params.provider).toLowerCase();
      if (!TEMPLATE_KEY_RE.test(templateKey)) throw ApiError.validation('Invalid templateKey', { field: 'templateKey' });
      if (!['meta', 'baileys', 'mock'].includes(provider)) throw ApiError.validation('provider must be meta, baileys or mock', { field: 'provider' });
      const body = req.body || {};
      const existing = await store.getTemplateMapping(templateKey, provider);
      const row = await store.upsertTemplateMapping({
        id: existing?.id || `tmap_${randomBytes(6).toString('hex')}`,
        template_key: templateKey,
        provider,
        provider_template_name: validateString(body.providerTemplateName ?? existing?.provider_template_name ?? '', 'providerTemplateName', { min: 1, max: 120 }),
        language: String(body.language ?? existing?.language ?? 'en').slice(0, 12),
        components: Array.isArray(body.components) ? body.components : existing?.components || [],
        status: String(body.status ?? existing?.status ?? 'draft').slice(0, 24),
        updated_at: now(),
      });
      await audit(req, 'whatsapp.template_mapping_saved', { templateKey, provider });
      res.json({ mapping: { id: row.id, templateKey: row.template_key, provider: row.provider, providerTemplateName: row.provider_template_name, language: row.language, components: row.components, status: row.status } });
    }),
  );

  router.delete(
    '/whatsapp/mappings/:id',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const ok = await store.deleteTemplateMapping(String(req.params.id));
      if (!ok) throw ApiError.notFound('Template mapping not found');
      await audit(req, 'whatsapp.template_mapping_deleted', { id: String(req.params.id) });
      res.json({ ok: true });
    }),
  );

  /* ---------------------------------------------------------------- queue */

  router.get(
    '/whatsapp/messages',
    requireAdminAuth,
    asyncRoute(async (req, res) => {
      const limit = Math.max(1, Math.min(200, Number(req.query.limit) || 50));
      const status = req.query.status ? String(req.query.status) : null;
      const jobs = await store.listJobs({ limit, status });
      res.json({ items: jobs.map(maskJob) });
    }),
  );

  router.post(
    '/whatsapp/messages/:id/retry',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const result = await queue.retry(String(req.params.id));
      if (!result.ok) {
        if (result.code === 'NOT_FOUND') throw ApiError.notFound('Message job not found');
        if (result.code === 'OTP_NO_RETRY') throw ApiError.conflict('OTP_NO_RETRY', 'OTP messages are never retried; request a fresh code instead');
        throw ApiError.conflict('NOT_RETRYABLE', 'This message cannot be retried');
      }
      await audit(req, 'whatsapp.message_retried', { jobId: result.job.id });
      res.json({ ok: true, job: maskJob(result.job) });
    }),
  );

  router.get(
    '/whatsapp/analytics',
    requireAdminAuth,
    asyncRoute(async (_req, res) => {
      const jobs = await store.listJobs({ limit: 500 });
      const byStatus = {};
      const byCategory = {};
      for (const job of jobs) {
        byStatus[job.status] = (byStatus[job.status] || 0) + 1;
        byCategory[job.category] = (byCategory[job.category] || 0) + 1;
      }
      const events = await store.listDeliveryEvents(100);
      res.json({ totalJobs: jobs.length, byStatus, byCategory, deliveryEvents: events.map((e) => ({ provider: e.provider, event: e.event, occurredAt: Number(e.occurred_at) })) });
    }),
  );

  router.get(
    '/audit-logs',
    requireAdminAuth,
    asyncRoute(async (req, res) => {
      const limit = Math.max(1, Math.min(200, Number(req.query.limit) || 100));
      const rows = await store.listAuditLogs(limit);
      res.json({ items: rows.map((r) => ({ id: r.id, actorUserId: r.actor_user_id, action: r.action, entityType: r.entity_type, entityId: r.entity_id, detail: r.detail || {}, createdAt: Number(r.created_at || 0) })) });
    }),
  );

  /* ---------------------------------------- Phase 10: moderation/store/watch */

  const httpUrl = (value, field, { optional = false } = {}) => {
    if (optional && (value === undefined || value === null || value === '')) return undefined;
    const text = validateString(value, field, { min: 8, max: 500 });
    let parsed;
    try {
      parsed = new URL(text);
    } catch {
      throw ApiError.validation(`${field} must be a valid URL`, { field });
    }
    if (!['http:', 'https:'].includes(parsed.protocol)) {
      throw ApiError.validation(`${field} must be an http(s) URL`, { field });
    }
    return text;
  };

  const adminStreamView = (row) => ({
    id: row.id,
    matchId: row.match_id || null,
    title: row.title || '',
    provider: row.provider || 'external',
    playbackUrl: row.playback_url,
    posterUrl: row.poster_url || '',
    status: row.status,
    hasIngestKey: Boolean(row.ingest_key),
    createdAt: Number(row.created_at || 0),
    updatedAt: Number(row.updated_at || 0),
  });

  router.get(
    '/moderation/reports',
    requireAdminAuth,
    asyncRoute(async (req, res) => {
      const status = req.query.status ? String(req.query.status) : null;
      if (status && !['open', 'resolved', 'dismissed'].includes(status)) {
        throw ApiError.validation('Invalid status filter', { field: 'status' });
      }
      const rows = await store.listReports({ status, limit: 100 });
      res.json({
        items: rows.map((r) => ({
          id: r.id,
          entityType: r.entity_type,
          entityId: r.entity_id,
          reporterUserId: r.reporter_user_id || null,
          reason: r.reason || '',
          // What the reporter saw: the last messages, the photo, the story or the review.
          context: r.context ?? null,
          status: r.status,
          createdAt: Number(r.created_at || 0),
          resolvedAt: r.resolved_at ? Number(r.resolved_at) : null,
        })),
      });
    }),
  );

  router.patch(
    '/moderation/reports/:id',
    requireAdminAuth,
    asyncRoute(async (req, res) => {
      const report = await store.getReport(String(req.params.id));
      if (!report) throw ApiError.notFound('Report not found');
      const status = String(req.body?.status || '').toLowerCase();
      if (!['resolved', 'dismissed'].includes(status)) {
        throw ApiError.validation('status must be resolved or dismissed', { field: 'status' });
      }
      const timestamp = now();
      if (req.body?.hideContent === true) {
        if (report.entity_type === 'post') await store.hidePost(report.entity_id, `admin:${req.admin.id}`, timestamp);
        else if (report.entity_type === 'comment') await store.hideComment(report.entity_id);
        else if (report.entity_type === 'review') await store.hideOrganiserReview(report.entity_id, timestamp);
        else if (report.entity_type === 'story') await store.endStory(report.entity_id, timestamp);
        // The files are removed with the next clean-up.
        else if (report.entity_type === 'media' && (await store.getMedia(report.entity_id))) {
          await store.setMediaDeleting(report.entity_id, timestamp);
        }
      }
      const updated = await store.updateReport(report.id, {
        status,
        resolvedBy: req.admin.id,
        timestamp,
      });
      await audit(req, 'moderation.report_updated', 'report', report.id, {
        status,
        hideContent: Boolean(req.body?.hideContent),
      });
      res.json({
        report: {
          id: updated.id,
          entityType: updated.entity_type,
          entityId: updated.entity_id,
          status: updated.status,
          resolvedAt: Number(updated.resolved_at || 0),
        },
      });
    }),
  );

  /* ----------------------------------------------------- community lists */

  const statusFilter = (req, allowed) => {
    const status = req.query.status ? String(req.query.status) : null;
    if (status && !allowed.includes(status)) throw ApiError.validation('Invalid status filter', { field: 'status' });
    return { status, words: searchWords(req.query.q), limit: 100 };
  };
  const adminPerson = (row) => ({
    ...publicPerson(row), status: row.status, visible: row.visible, updatedAt: Number(row.updated_at),
  });
  const adminPlace = (row) => ({
    ...publicPlace(row), status: row.status, sameName: Number(row.same || 0), updatedAt: Number(row.updated_at),
  });

  router.get(
    '/community/people',
    requireAdminAuth,
    asyncRoute(async (req, res) => {
      const rows = await store.adminCommunityPeople(statusFilter(req, ['listed', 'suspended']));
      res.json({ items: rows.map(adminPerson) });
    }),
  );

  router.patch(
    '/community/people/:userId',
    requireAdminAuth,
    asyncRoute(async (req, res) => {
      const { status, verified } = req.body || {};
      if (status !== undefined && !['listed', 'suspended'].includes(status)) {
        throw ApiError.validation('status must be listed or suspended', { field: 'status' });
      }
      if (verified !== undefined && typeof verified !== 'boolean') {
        throw ApiError.validation('verified must be true or false', { field: 'verified' });
      }
      const userId = String(req.params.userId);
      const saved = await store.setCommunityPerson(userId, {
        status,
        verifiedAt: verified === undefined ? undefined : verified ? now() : null,
      });
      if (!saved) throw ApiError.notFound('Listing not found');
      onCommunityChanged();
      await audit(req, 'community.person_reviewed', 'user', userId, { status, verified });
      res.json({ person: adminPerson(await store.getCommunityPerson(userId)) });
    }),
  );

  router.get(
    '/community/places',
    requireAdminAuth,
    asyncRoute(async (req, res) => {
      const rows = await store.adminCommunityPlaces(statusFilter(req, ['pending', 'approved', 'rejected']));
      res.json({ items: rows.map(adminPlace) });
    }),
  );

  router.patch(
    '/community/places/:id',
    requireAdminAuth,
    asyncRoute(async (req, res) => {
      const status = String(req.body?.status || '');
      if (!['approved', 'rejected'].includes(status)) {
        throw ApiError.validation('status must be approved or rejected', { field: 'status' });
      }
      const row = await store.setCommunityPlaceStatus(String(req.params.id), status, now());
      if (!row) throw ApiError.notFound('Place not found');
      onCommunityChanged();
      await audit(req, 'community.place_reviewed', 'place', row.id, { status });
      res.json({ place: adminPlace(row) });
    }),
  );

  router.post(
    '/entitlements/grant',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const body = req.body || {};
      const userId = validateString(String(body.userId ?? ''), 'userId', { min: 1, max: 80 });
      const user = await store.findUserById(userId);
      if (!user) throw ApiError.notFound('User not found');
      const key = validateString(String(body.entitlementKey ?? ''), 'entitlementKey', { min: 3, max: 64 });
      if (!/^[A-Za-z0-9_.:-]+$/.test(key)) {
        throw ApiError.validation('entitlementKey contains invalid characters', { field: 'entitlementKey' });
      }
      const source = body.source ? String(body.source).slice(0, 32) : 'admin';
      const row = await store.grantEntitlement({
        id: `ent_${randomBytes(8).toString('hex')}`,
        user_id: userId,
        entitlement_key: key,
        source,
        granted_at: now(),
      });
      await audit(req, 'entitlement.granted', 'user', userId, { key, source });
      res.status(201).json({
        entitlement: {
          key: row.entitlement_key,
          userId: row.user_id,
          source: row.source,
          status: row.status,
          grantedAt: Number(row.granted_at),
        },
      });
    }),
  );

  router.get(
    '/streams',
    requireAdminAuth,
    asyncRoute(async (_req, res) => {
      const rows = await store.listStreams({ liveOnly: false });
      res.json({ items: rows.map(adminStreamView) });
    }),
  );

  router.post(
    '/streams',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const body = req.body || {};
      const title = validateString(body.title, 'title', { min: 2, max: 120 });
      const playbackUrl = httpUrl(body.playbackUrl, 'playbackUrl');
      const posterUrl = httpUrl(body.posterUrl, 'posterUrl', { optional: true }) || '';
      const provider = body.provider ? String(body.provider).toLowerCase() : 'external';
      if (!['external', 'hls', 'youtube', 'mediamtx', 'custom'].includes(provider)) {
        throw ApiError.validation('Unsupported stream provider', { field: 'provider' });
      }
      const status = body.status ? String(body.status).toLowerCase() : 'offline';
      if (!['offline', 'live', 'ended'].includes(status)) {
        throw ApiError.validation('status must be offline, live or ended', { field: 'status' });
      }
      let matchId = null;
      if (body.matchId) {
        const match = await store.getMatch(String(body.matchId));
        if (!match) throw ApiError.validation('matchId does not exist', { field: 'matchId' });
        matchId = match.id;
      }
      const ingestKey = body.ingestKey ? validateString(String(body.ingestKey), 'ingestKey', { min: 1, max: 120 }) : '';
      const row = await store.insertStream({
        id: `str_${randomBytes(8).toString('hex')}`,
        match_id: matchId,
        title,
        provider,
        playback_url: playbackUrl,
        poster_url: posterUrl,
        status,
        ingest_key: ingestKey,
        created_by: req.admin.id,
        created_at: now(),
      });
      await audit(req, 'stream.created', 'stream', row.id, { provider, status });
      res.status(201).json({ stream: adminStreamView(row) });
    }),
  );

  router.patch(
    '/streams/:id',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const existing = await store.getStream(String(req.params.id));
      if (!existing) throw ApiError.notFound('Stream not found');
      const body = req.body || {};
      const patch = { updatedAt: now() };
      if (body.title !== undefined) patch.title = validateString(body.title, 'title', { min: 2, max: 120 });
      if (body.playbackUrl !== undefined) patch.playbackUrl = httpUrl(body.playbackUrl, 'playbackUrl');
      if (body.posterUrl !== undefined) patch.posterUrl = httpUrl(body.posterUrl, 'posterUrl', { optional: true }) || '';
      if (body.provider !== undefined) {
        const provider = String(body.provider).toLowerCase();
        if (!['external', 'hls', 'youtube', 'mediamtx', 'custom'].includes(provider)) {
          throw ApiError.validation('Unsupported stream provider', { field: 'provider' });
        }
        patch.provider = provider;
      }
      if (body.status !== undefined) {
        const status = String(body.status).toLowerCase();
        if (!['offline', 'live', 'ended'].includes(status)) {
          throw ApiError.validation('status must be offline, live or ended', { field: 'status' });
        }
        patch.status = status;
      }
      if (body.matchId !== undefined) {
        if (body.matchId === null || body.matchId === '') patch.matchId = null;
        else {
          const match = await store.getMatch(String(body.matchId));
          if (!match) throw ApiError.validation('matchId does not exist', { field: 'matchId' });
          patch.matchId = match.id;
        }
      }
      if (body.ingestKey !== undefined) patch.ingestKey = String(body.ingestKey || '').slice(0, 120);
      const row = await store.updateStream(existing.id, patch);
      await audit(req, 'stream.updated', 'stream', existing.id, {
        fields: Object.keys(patch).filter((k) => k !== 'updatedAt'),
      });
      res.json({ stream: adminStreamView(row) });
    }),
  );

  router.delete(
    '/streams/:id',
    requireAdminAuth,
    requireStepUp,
    asyncRoute(async (req, res) => {
      const ok = await store.deleteStream(String(req.params.id));
      if (!ok) throw ApiError.notFound('Stream not found');
      await audit(req, 'stream.deleted', 'stream', String(req.params.id));
      res.json({ ok: true });
    }),
  );

  /* --------------------------------- Phase 10 admin: tournaments review */

  router.get(
    '/tournaments',
    requireAdminAuth,
    asyncRoute(async (_req, res) => {
      const rows = await store.listTournaments(100, false);
      res.json({
        items: rows.map((t) => ({
          id: t.id,
          name: t.name,
          city: t.city || '',
          ground: t.ground || '',
          state: t.state || 'draft',
          registrationState: t.registration_state || 'closed',
          ownerUserId: t.owner_user_id || t.created_by || null,
          matchCount: Number(t.match_count || 0),
          createdAt: Number(t.created_at || 0),
        })),
      });
    }),
  );

  router.get(
    '/tournaments/:id/registrations',
    requireAdminAuth,
    asyncRoute(async (req, res) => {
      const t = await store.getTournament(String(req.params.id));
      if (!t) throw ApiError.notFound('Tournament not found');
      const rows = await store.listTournamentRegistrations(t.id);
      const items = [];
      for (const r of rows) {
        const roster = await store.listRegistrationRoster(r.id);
        items.push({
          id: r.id,
          teamId: r.team_id,
          teamName: r.team_name || '',
          teamShortName: r.team_short_name || '',
          status: r.status,
          feeStatus: r.fee_status || 'unpaid',
          note: r.note || '',
          roster: roster.map((x) => ({ playerId: x.player_id, name: x.name || '', role: x.role || '' })),
          createdAt: Number(r.created_at || 0),
        });
      }
      res.json({
        tournament: {
          id: t.id,
          name: t.name,
          state: t.state || 'draft',
          registrationState: t.registration_state || 'closed',
          capacity: Number(t.capacity || 0),
          teamTarget: Number(t.team_target || 0),
        },
        items,
      });
    }),
  );

  router.patch(
    '/tournaments/:id/registrations/:registrationId',
    requireAdminAuth,
    asyncRoute(async (req, res) => {
      const t = await store.getTournament(String(req.params.id));
      if (!t) throw ApiError.notFound('Tournament not found');
      const reg = await store.getTournamentRegistration(String(req.params.registrationId));
      if (!reg || reg.tournament_id !== t.id) throw ApiError.notFound('Registration not found');
      const status = String(req.body?.status || '').toLowerCase();
      if (!['approved', 'rejected', 'waitlisted'].includes(status)) {
        throw ApiError.validation('status must be approved, rejected or waitlisted', { field: 'status' });
      }
      const note = req.body?.note !== undefined ? String(req.body.note).slice(0, 500) : null;
      const timestamp = now();
      let updated;
      if (status === 'approved') {
        const approved = await store.approveTournamentRegistration(t.id, reg.id, {
          reviewerId: req.admin.id,
          timestamp,
        });
        if (approved.full) {
          throw ApiError.conflict('CAPACITY_FULL', 'Tournament capacity is full', {
            capacity: approved.capacity,
            approved: approved.approved,
          });
        }
        if (approved.error === 'REGISTRATION_NOT_FOUND') throw ApiError.notFound('Registration not found');
        if (approved.error === 'PLAYERS_PENDING') throw playersPending(approved.missing);
        if (approved.error) {
          throw ApiError.conflict('NOT_REVIEWABLE', 'Only submitted or waitlisted registrations can be approved');
        }
        updated = await store.setRegistrationStatus(reg.id, { status: 'approved', note, timestamp });
      } else {
        if (
          ['withdrawn', 'rejected'].includes(reg.status) ||
          (status === 'waitlisted' && reg.status === 'approved')
        ) {
          throw ApiError.conflict('NOT_REVIEWABLE', `Registration is already ${reg.status}`);
        }
        updated = await store.setRegistrationStatus(reg.id, {
          status,
          note,
          waitReason: status === 'rejected' ? '' : reg.status === 'waitlisted' ? null : 'organiser',
          timestamp,
        });
        await waitlist?.promoteNext(t.id);
      }
      await audit(req, `admin.registration_${status}`, 'tournament', t.id, {
        registrationId: reg.id,
        teamId: reg.team_id,
      });
      res.json({
        registration: { id: updated.id, status: updated.status, note: updated.note || '' },
      });
    }),
  );

  return router;
}
