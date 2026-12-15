import { randomBytes, randomInt } from 'node:crypto';
import { ApiError, asyncRoute, sha256, validateString } from './http.js';
import { isAdmin } from './policy.js';
import { signDeviceToken } from '../auth.js';

const rid = (prefix) => `${prefix}_${randomBytes(10).toString('hex')}`;
const SLUG_RE = /^[a-z0-9][a-z0-9-]{1,60}$/;
const TOKEN_RE = /^[A-Za-z0-9_-]{20,200}$/;

function publicOutput(row) {
  return {
    id: row.id,
    matchId: row.match_id,
    label: row.label || '',
    kind: row.kind || 'graphics',
    tokenPrefix: row.token_prefix || '',
    createdAt: Number(row.created_at || 0),
    revokedAt: row.revoked_at ? Number(row.revoked_at) : null,
    lastAccessedAt: row.last_accessed_at ? Number(row.last_accessed_at) : null,
  };
}

function publicDevice(row) {
  return {
    id: row.id,
    matchId: row.match_id || null,
    name: row.name,
    platform: row.platform || '',
    appVersion: row.app_version || '',
    connected: Boolean(Number(row.connected)),
    createdAt: Number(row.created_at || 0),
    revokedAt: row.revoked_at ? Number(row.revoked_at) : null,
    lastSeenAt: row.last_seen_at ? Number(row.last_seen_at) : null,
  };
}

async function themeView(store, matchId) {
  const row = await store.getMatchTheme(matchId);
  const slug = row?.slug || '';
  if (!slug) {
    return { matchId, slug: '', builtIn: true, packageName: '', version: '', updatedAt: row ? Number(row.updated_at) : null };
  }
  const pkg = await store.getPackageBySlug(slug);
  return {
    matchId,
    slug,
    builtIn: false,
    packageName: pkg?.name || '',
    version: pkg?.version || '',
    published: pkg?.status === 'published',
    updatedAt: row ? Number(row.updated_at) : null,
  };
}

/**
 * Resolve a read-only stable output token to the current overlay URL for its match.
 * Returns null when the token is unknown or revoked.
 */
export async function resolveOutputRedirect(store, token, now = () => Date.now()) {
  if (!TOKEN_RE.test(String(token || ''))) return null;
  const output = await store.findOverlayOutputByTokenHash(sha256(token));
  if (!output || output.revoked_at) return null;
  await store.touchOverlayOutput?.(output.id, now());
  const theme = await store.getMatchTheme(output.match_id);
  const slug = theme?.slug || '';
  if (slug) {
    const pkg = await store.getPackageBySlug(slug);
    if (pkg && pkg.status === 'published') {
      return `/overlay/controller.html?slug=${encodeURIComponent(slug)}&match=${encodeURIComponent(output.match_id)}&output=obs`;
    }
  }
  return `/overlay/?match=${encodeURIComponent(output.match_id)}&output=obs`;
}

export function registerBroadcastRoutes(
  router,
  { store, requireAuth, audit, now, env = process.env, secret = '' },
) {
  const publicBase = String(env.PUBLIC_BASE_URL || 'https://ticker.acticossportsandevents.com').replace(/\/+$/, '');
  void secret;

  async function loadMatchForManager(user, matchId) {
    const match = await store.getMatch(String(matchId));
    if (!match) throw ApiError.notFound('Match not found');
    if (isAdmin(user) || (match.created_by && match.created_by === user.sub)) return match;
    if (match.tournament_id) {
      const tournament = await store.getTournament(match.tournament_id);
      if (tournament && (tournament.owner_user_id === user.sub || tournament.created_by === user.sub)) {
        return match;
      }
    }
    const lease = await store.getScorerLease?.(match.id);
    if (lease && lease.scorer_user_id === user.sub && Number(lease.lease_expires_at) > now()) return match;
    throw ApiError.forbidden('Only the match organiser, tournament owner or active scorer can do this');
  }

  async function validateSlug(slugRaw) {
    const slug = String(slugRaw ?? '').trim().toLowerCase();
    if (!slug) return { slug: '', pkg: null };
    if (!SLUG_RE.test(slug)) {
      throw ApiError.validation('slug must be lowercase letters, digits and dashes', { field: 'slug' });
    }
    const pkg = await store.getPackageBySlug(slug);
    if (!pkg) throw ApiError.validation('Unknown overlay package', { field: 'slug' });
    if (pkg.status !== 'published') {
      throw ApiError.validation('Overlay package is not published', { field: 'slug' });
    }
    return { slug, pkg };
  }

  /* ---------------------------------------------------------------- themes */

  router.get(
    '/matches/:id/theme',
    asyncRoute(async (req, res) => {
      const match = await store.getMatch(String(req.params.id));
      if (!match) throw ApiError.notFound('Match not found');
      res.json({ theme: await themeView(store, match.id) });
    }),
  );

  router.put(
    '/matches/:id/theme',
    requireAuth,
    asyncRoute(async (req, res) => {
      const match = await loadMatchForManager(req.user, req.params.id);
      const { slug, pkg } = await validateSlug(req.body?.slug);
      const timestamp = now();
      const row = await store.upsertMatchTheme({
        match_id: match.id,
        slug,
        package_id: pkg?.id || null,
        updated_by: req.user.sub,
        updated_at: timestamp,
      });
      await store.insertThemeHistory({
        id: rid('th'),
        match_id: match.id,
        slug,
        package_id: pkg?.id || null,
        changed_by: req.user.sub,
        changed_at: timestamp,
      });
      await audit(req, 'match.theme_updated', 'match', match.id, { slug });
      const view = await themeView(store, match.id);
      void row;
      res.json({ theme: view });
    }),
  );

  router.post(
    '/matches/:id/theme/rollback',
    requireAuth,
    asyncRoute(async (req, res) => {
      const match = await loadMatchForManager(req.user, req.params.id);
      const current = await store.getMatchTheme(match.id);
      const currentSlug = current?.slug || '';
      const history = await store.listThemeHistory(match.id, 30);
      const target = history.find((entry) => (entry.slug || '') !== currentSlug);
      if (!target) {
        throw ApiError.conflict('NO_THEME_HISTORY', 'There is no earlier theme to roll back to');
      }
      const { slug, pkg } = await validateSlug(target.slug);
      const timestamp = now();
      await store.upsertMatchTheme({
        match_id: match.id,
        slug,
        package_id: pkg?.id || null,
        updated_by: req.user.sub,
        updated_at: timestamp,
      });
      await store.insertThemeHistory({
        id: rid('th'),
        match_id: match.id,
        slug,
        package_id: pkg?.id || null,
        changed_by: req.user.sub,
        changed_at: timestamp,
      });
      await audit(req, 'match.theme_rolled_back', 'match', match.id, { slug });
      res.json({ theme: await themeView(store, match.id) });
    }),
  );

  /* --------------------------------------------------------------- outputs */

  router.get(
    '/matches/:id/outputs',
    requireAuth,
    asyncRoute(async (req, res) => {
      const match = await loadMatchForManager(req.user, req.params.id);
      const rows = await store.listOverlayOutputs(match.id);
      res.json({ items: rows.map(publicOutput) });
    }),
  );

  router.post(
    '/matches/:id/outputs',
    requireAuth,
    asyncRoute(async (req, res) => {
      const match = await loadMatchForManager(req.user, req.params.id);
      const label = req.body?.label ? validateString(req.body.label, 'label', { min: 1, max: 60 }) : '';
      const token = randomBytes(24).toString('base64url');
      const timestamp = now();
      const row = await store.insertOverlayOutput({
        id: rid('out'),
        match_id: match.id,
        label,
        kind: 'graphics',
        token_hash: sha256(token),
        token_prefix: `${token.slice(0, 6)}…`,
        created_by: req.user.sub,
        created_at: timestamp,
      });
      await audit(req, 'match.output_created', 'match', match.id, { outputId: row.id });
      res.status(201).json({
        output: {
          ...publicOutput(row),
          token,
          url: `${publicBase}/output/match/${token}`,
          note: 'Copy this read-only URL now. The token is not shown again.',
        },
      });
    }),
  );

  router.delete(
    '/outputs/:id',
    requireAuth,
    asyncRoute(async (req, res) => {
      const output = await store.getOverlayOutput(String(req.params.id));
      if (!output) throw ApiError.notFound('Output not found');
      await loadMatchForManager(req.user, output.match_id);
      const ok = await store.revokeOverlayOutput(output.id, output.match_id, now());
      if (!ok) throw ApiError.conflict('OUTPUT_ALREADY_REVOKED', 'Output link is already revoked');
      await audit(req, 'match.output_revoked', 'match', output.match_id, { outputId: output.id });
      res.json({ ok: true });
    }),
  );

  /* ---------------------------------------------------------- device pairing */

  router.post(
    '/matches/:id/pairing',
    requireAuth,
    asyncRoute(async (req, res) => {
      const match = await loadMatchForManager(req.user, req.params.id);
      const timestamp = now();
      const expiresAt = timestamp + 10 * 60 * 1000;
      let code = null;
      for (let attempt = 0; attempt < 8; attempt += 1) {
        const candidate = String(randomInt(100000, 1000000));
        try {
          await store.createPairingCode({
            code: candidate,
            match_id: match.id,
            created_by: req.user.sub,
            expires_at: expiresAt,
            created_at: timestamp,
          });
          code = candidate;
          break;
        } catch (err) {
          if (err?.code !== '23505' && !/duplicate/i.test(String(err?.message))) throw err;
        }
      }
      if (!code) throw ApiError.unavailable('Could not allocate a pairing code');
      await audit(req, 'device.pairing_created', 'match', match.id);
      res.status(201).json({
        pairing: { code, matchId: match.id, expiresAt, ttlSeconds: 600 },
      });
    }),
  );

  router.post(
    '/broadcast/pair',
    asyncRoute(async (req, res) => {
      const body = req.body || {};
      const code = String(body.code || '').replace(/\D/g, '');
      if (!/^\d{6}$/.test(code)) {
        throw new ApiError(410, 'INVALID_PAIRING_CODE', 'Pairing code is invalid or expired');
      }
      const timestamp = now();
      const pairing = await store.findValidPairingCode(code, timestamp);
      if (!pairing) {
        throw new ApiError(410, 'INVALID_PAIRING_CODE', 'Pairing code is invalid or expired');
      }
      const deviceId = `dev_${randomBytes(8).toString('hex')}`;
      const refreshToken = randomBytes(32).toString('hex');
      const name = body.name ? validateString(body.name, 'name', { min: 1, max: 80 }) : 'ActiScore Broadcast Connect';
      const capabilities =
        body.capabilities && typeof body.capabilities === 'object' && !Array.isArray(body.capabilities)
          ? body.capabilities
          : {};
      const deviceRow = {
        id: deviceId,
        user_id: pairing.created_by ?? null,
        name,
        platform: String(body.platform || '').slice(0, 40),
        app_version: String(body.appVersion || '').slice(0, 40),
        match_id: pairing.match_id,
        engine: String(body.engine || '').slice(0, 40),
        capabilities,
        status: { paired: true },
        refresh_hash: sha256(refreshToken),
        created_at: timestamp,
      };
      await store.insertBroadcastDevice(deviceRow);
      const marked = await store.markPairingCodeUsed(code, deviceId, timestamp);
      if (!marked) {
        await store.revokeBroadcastDevice(deviceId, timestamp);
        throw new ApiError(410, 'INVALID_PAIRING_CODE', 'Pairing code is invalid or expired');
      }
      const accessToken = signDeviceToken(deviceRow);
      await store.insertBroadcastAudit({
        id: rid('bau'),
        match_id: pairing.match_id,
        device_id: deviceId,
        event: 'device.paired',
        detail: { name, platform: deviceRow.platform },
        created_at: timestamp,
      });
      res.status(201).json({
        device: {
          id: deviceId,
          matchId: pairing.match_id,
          name,
          platform: deviceRow.platform,
          appVersion: deviceRow.app_version,
        },
        tokenType: 'Bearer',
        accessToken,
        refreshToken,
      });
    }),
  );

  router.post(
    '/broadcast/device/refresh',
    asyncRoute(async (req, res) => {
      const refreshToken = String(req.body?.refreshToken || '');
      if (refreshToken.length < 32) {
        throw new ApiError(401, 'INVALID_DEVICE_REFRESH', 'Invalid device refresh token');
      }
      const device = await store.getBroadcastDeviceByRefreshHash(sha256(refreshToken));
      if (!device) throw new ApiError(401, 'INVALID_DEVICE_REFRESH', 'Invalid device refresh token');
      if (device.revoked_at) throw new ApiError(401, 'DEVICE_REVOKED', 'This broadcast device was revoked');
      const nextRefresh = randomBytes(32).toString('hex');
      const timestamp = now();
      await store.updateBroadcastDeviceRefresh(device.id, sha256(nextRefresh), timestamp);
      const accessToken = signDeviceToken(device);
      res.json({
        tokenType: 'Bearer',
        accessToken,
        refreshToken: nextRefresh,
        device: { id: device.id, matchId: device.match_id || null, name: device.name },
      });
    }),
  );

  router.get(
    '/matches/:id/devices',
    requireAuth,
    asyncRoute(async (req, res) => {
      const match = await loadMatchForManager(req.user, req.params.id);
      const rows = await store.listBroadcastDevices(match.id);
      res.json({ items: rows.map(publicDevice) });
    }),
  );

  router.delete(
    '/devices/:id',
    requireAuth,
    asyncRoute(async (req, res) => {
      const device = await store.getBroadcastDevice(String(req.params.id));
      if (!device) throw ApiError.notFound('Device not found');
      if (device.match_id) await loadMatchForManager(req.user, device.match_id);
      const ok = await store.revokeBroadcastDevice(device.id, now());
      if (!ok) throw ApiError.conflict('DEVICE_ALREADY_REVOKED', 'Device is already revoked');
      await audit(req, 'device.revoked', 'match', device.match_id || device.id, { deviceId: device.id });
      await store.insertBroadcastAudit({
        id: rid('bau'),
        match_id: device.match_id || null,
        device_id: device.id,
        event: 'device.revoked',
        detail: {},
        created_at: now(),
      });
      res.json({ ok: true });
    }),
  );
}
