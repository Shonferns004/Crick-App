import { randomBytes } from 'node:crypto';
import { ApiError, asyncRoute, validateString } from './http.js';
import { isAdmin } from './policy.js';
import { maskPhone } from '../security/crypto.js';
import { normalizePhoneE164 } from './otp.js';
import { computeCareerStats, computePlayerStats } from './stats.js';
import { createOutboxService } from './outbox.js';

const rid = (prefix) => `${prefix}_${randomBytes(10).toString('hex')}`;
const ROLES = new Set(['scorer', 'umpire', 'referee', 'commentator', 'stream_operator']);

function publicAssignment(row) {
  return {
    id: row.id,
    matchId: row.match_id,
    role: row.role,
    name: row.name,
    status: row.status || 'assigned',
    assignedAt: Number(row.assigned_at || 0),
    respondedAt: row.responded_at ? Number(row.responded_at) : null,
    isReplacementOf: row.is_replacement_of || null,
  };
}

function publicPrefs(row) {
  if (!row) return { inApp: true, whatsapp: true, push: false, categories: {} };
  return {
    inApp: Number(row.in_app) === 1,
    whatsapp: Number(row.whatsapp) === 1,
    push: Number(row.push) === 1,
    categories: row.categories && typeof row.categories === 'object' ? row.categories : {},
  };
}

function publicNotification(row) {
  return {
    id: row.id,
    type: row.type,
    entityId: row.entity_id || null,
    title: row.title || '',
    message: row.message || '',
    actorId: row.actor_id || null,
    isRead: Boolean(row.is_read),
    createdAt: Number(row.created_at || 0),
  };
}

export function registerPhase8Routes(
  router,
  { store, requireAuth, audit, now, env = process.env, outbox = null },
) {
  const notifier = outbox || createOutboxService({ store, now });

  const canManageMatch = async (user, match) => {
    if (!user?.sub || !match) return false;
    if (isAdmin(user)) return true;
    if (match.created_by && match.created_by === user.sub) return true;
    if (match.tournament_id) {
      const t = await store.getTournament(match.tournament_id);
      if (t && (t.owner_user_id === user.sub || t.created_by === user.sub)) return true;
    }
    return false;
  };

  async function loadMatchManager(user, matchId) {
    const match = await store.getMatch(String(matchId));
    if (!match) throw ApiError.notFound('Match not found');
    if (!(await canManageMatch(user, match))) {
      throw ApiError.forbidden('Only the match organiser can manage officials');
    }
    return match;
  }

  /* ------------------------------------------------------------ officials */

  router.get(
    '/officials',
    requireAuth,
    asyncRoute(async (req, res) => {
      const role = req.query.role ? String(req.query.role).toLowerCase() : null;
      if (role && !ROLES.has(role)) throw ApiError.validation('Unknown official role', { field: 'role' });
      const rows = await store.listOfficials?.(role) || [];
      res.json({
        items: rows.map((o) => ({ id: o.id, name: o.name, role: o.role, active: Number(o.active) === 1 })),
      });
    }),
  );

  router.post(
    '/officials',
    requireAuth,
    asyncRoute(async (req, res) => {
      const body = req.body || {};
      const role = String(body.role || '').toLowerCase();
      if (!ROLES.has(role)) throw ApiError.validation('role must be scorer, umpire, referee, commentator or stream_operator', { field: 'role' });
      const name = validateString(body.name, 'name', { min: 2, max: 80 });
      const phone = normalizePhoneE164(body.phone, env.WHATSAPP_COUNTRY_CODE || '91');
      if (!phone) throw ApiError.validation('Enter a valid phone number', { field: 'phone' });
      if (typeof store.createOfficialRow !== 'function') throw ApiError.unavailable('Officials directory is not available');
      const row = await store.createOfficialRow({ id: rid('of'), name, phone, role, created_at: now() });
      await audit(req, 'official.created', 'official', row.id, { role });
      res.status(201).json({
        official: { id: row.id, name: row.name, role: row.role, phoneMasked: maskPhone(row.phone) },
      });
    }),
  );

  router.get(
    '/matches/:id/officials',
    asyncRoute(async (req, res) => {
      const match = await store.getMatch(String(req.params.id));
      if (!match) throw ApiError.notFound('Match not found');
      const rows = await store.listMatchOfficials(match.id);
      res.json({ items: rows.map(publicAssignment) });
    }),
  );

  router.post(
    '/matches/:id/officials',
    requireAuth,
    asyncRoute(async (req, res) => {
      const match = await loadMatchManager(req.user, req.params.id);
      const body = req.body || {};
      const role = String(body.role || '').toLowerCase();
      if (!ROLES.has(role)) throw ApiError.validation('Invalid official role', { field: 'role' });
      let official = null;
      if (body.officialId) {
        official = await store.getOfficialById(String(body.officialId));
        if (!official) throw ApiError.notFound('Official not found');
        if (official.role !== role) {
          throw ApiError.validation('officialId role does not match the requested role', { field: 'role' });
        }
      } else {
        const name = validateString(body.name, 'name', { min: 2, max: 80 });
        const phone = normalizePhoneE164(body.phone, env.WHATSAPP_COUNTRY_CODE || '91');
        if (!phone) throw ApiError.validation('Enter a valid phone number', { field: 'phone' });
        official = await store.createOfficialRow({ id: rid('of'), name, phone, role, created_at: now() });
      }
      const timestamp = now();
      const active = await store.findActiveMatchOfficialForRole(match.id, role);
      let replacedId = null;
      if (active) {
        if (active.phone === official.phone) {
          throw ApiError.conflict('OFFICIAL_ALREADY_ASSIGNED', 'This official is already assigned to that role', {
            assignmentId: active.id,
          });
        }
        if (!body.replace) {
          throw ApiError.conflict('ROLE_TAKEN', 'Another official already holds this role for the match', {
            assignmentId: active.id,
            name: active.name,
          });
        }
        await store.updateMatchOfficial(active.id, { status: 'revoked', responded_at: timestamp, updated_at: timestamp });
        replacedId = active.id;
      }
      const linkedUser = await store.findUserByPhone(official.phone);
      const row = await store.insertMatchOfficial({
        id: rid('asg'),
        match_id: match.id,
        official_id: official.id,
        role,
        name: official.name,
        phone: official.phone,
        template_key: body.templateKey ? String(body.templateKey).slice(0, 64) : 'officials_assignment',
        message_status: 'queued',
        status: 'assigned',
        user_id: linkedUser?.id || null,
        is_replacement_of: replacedId,
        assigned_at: timestamp,
      });
      await audit(req, 'match.official_assigned', 'match', match.id, {
        assignmentId: row.id,
        role,
        replaced: replacedId,
      });
      if (linkedUser) {
        await notifier.enqueue({
          eventType: 'official.assigned',
          aggregateType: 'match',
          aggregateId: match.id,
          recipientUserId: linkedUser.id,
          payload: {
            category: 'officials',
            entityId: match.id,
            assignmentId: row.id,
            role,
            actorUserId: req.user.sub,
          },
          dedupeKey: `official.assigned:${row.id}`,
        });
        notifier.kick();
      }
      res.status(201).json({ assignment: publicAssignment(row) });
    }),
  );

  for (const action of ['accept', 'decline']) {
    router.post(
      `/assignments/:id/${action}`,
      requireAuth,
      asyncRoute(async (req, res) => {
        const assignment = await store.getMatchOfficial(String(req.params.id));
        if (!assignment) throw ApiError.notFound('Assignment not found');
        let owns = assignment.user_id && assignment.user_id === req.user.sub;
        if (!owns) {
          const user = await store.findUserById(req.user.sub);
          owns = Boolean(user?.phone_e164 && user.phone_e164 === assignment.phone);
        }
        if (!owns) throw ApiError.forbidden('Only the assigned official can respond to this assignment');
        const target = action === 'accept' ? 'accepted' : 'declined';
        if (assignment.status === target) return res.json({ assignment: publicAssignment(assignment) });
        if (assignment.status !== 'assigned') {
          throw ApiError.conflict('ASSIGNMENT_NOT_PENDING', `Assignment is already ${assignment.status}`);
        }
        const timestamp = now();
        const updated = await store.updateMatchOfficial(assignment.id, {
          status: target,
          responded_at: timestamp,
          updated_at: timestamp,
        });
        await audit(req, `match.official_${target}`, 'match', assignment.match_id, {
          assignmentId: assignment.id,
        });
        const match = await store.getMatch(assignment.match_id);
        if (match?.created_by) {
          await notifier.enqueue({
            eventType: `official.${target}`,
            aggregateType: 'match',
            aggregateId: match.id,
            recipientUserId: match.created_by,
            payload: {
              category: 'officials',
              entityId: match.id,
              assignmentId: assignment.id,
              role: assignment.role,
              name: assignment.name,
              actorUserId: req.user.sub,
            },
            dedupeKey: `official.${target}:${assignment.id}`,
          });
          notifier.kick();
        }
        res.json({ assignment: publicAssignment(updated) });
      }),
    );
  }

  router.post(
    '/assignments/:id/revoke',
    requireAuth,
    asyncRoute(async (req, res) => {
      const assignment = await store.getMatchOfficial(String(req.params.id));
      if (!assignment) throw ApiError.notFound('Assignment not found');
      await loadMatchManager(req.user, assignment.match_id);
      if (!['assigned', 'accepted'].includes(assignment.status)) {
        throw ApiError.conflict('ASSIGNMENT_NOT_ACTIVE', `Assignment is already ${assignment.status}`);
      }
      const timestamp = now();
      const updated = await store.updateMatchOfficial(assignment.id, {
        status: 'revoked',
        responded_at: timestamp,
        updated_at: timestamp,
      });
      await audit(req, 'match.official_revoked', 'match', assignment.match_id, {
        assignmentId: assignment.id,
      });
      res.json({ assignment: publicAssignment(updated) });
    }),
  );

  /* -------------------------------------------------------- notifications */

  router.get(
    '/me/notifications',
    requireAuth,
    asyncRoute(async (req, res) => {
      const limit = Math.max(1, Math.min(100, Number(req.query.limit) || 50));
      const rows = await store.listNotifications(req.user.sub, limit);
      res.json({
        items: rows.map(publicNotification),
        unreadCount: rows.filter((n) => !Number(n.is_read)).length,
      });
    }),
  );

  router.post(
    '/me/notifications/read',
    requireAuth,
    asyncRoute(async (req, res) => {
      const ids = Array.isArray(req.body?.ids) ? req.body.ids.map(String).slice(0, 100) : null;
      const updated = await store.markNotificationsRead(req.user.sub, ids);
      res.json({ ok: true, updated });
    }),
  );

  router.get(
    '/me/notification-preferences',
    requireAuth,
    asyncRoute(async (req, res) => {
      const row = await store.getNotificationPreferences(req.user.sub);
      res.json({ preferences: publicPrefs(row) });
    }),
  );

  router.patch(
    '/me/notification-preferences',
    requireAuth,
    asyncRoute(async (req, res) => {
      const current = publicPrefs(await store.getNotificationPreferences(req.user.sub));
      const body = req.body || {};
      const bool = (key, fallback) => {
        if (body[key] === undefined) return fallback;
        if (typeof body[key] !== 'boolean') {
          throw ApiError.validation(`${key} must be a boolean`, { field: key });
        }
        return body[key];
      };
      let categories = current.categories;
      if (body.categories !== undefined) {
        if (!body.categories || typeof body.categories !== 'object' || Array.isArray(body.categories)) {
          throw ApiError.validation('categories must be an object of booleans', { field: 'categories' });
        }
        categories = {};
        for (const [key, value] of Object.entries(body.categories)) {
          if (typeof value !== 'boolean') {
            throw ApiError.validation('categories must be an object of booleans', { field: 'categories' });
          }
          categories[String(key).slice(0, 40)] = value;
        }
      }
      const row = await store.upsertNotificationPreferences({
        user_id: req.user.sub,
        in_app: bool('inApp', current.inApp),
        whatsapp: bool('whatsapp', current.whatsapp),
        push: bool('push', current.push),
        categories,
        updated_at: now(),
      });
      await audit(req, 'user.notification_preferences_updated', 'user', req.user.sub);
      res.json({ preferences: publicPrefs(row) });
    }),
  );

  /* ---------------------------------------------------------------- stats */

  router.get(
    '/matches/:id/stats',
    asyncRoute(async (req, res) => {
      const match = await store.getMatch(String(req.params.id));
      if (!match) throw ApiError.notFound('Match not found');
      const revision = Number(match.revision || 0);
      const existing = await store.getMatchStatsSnapshot?.(match.id);
      if (existing && Number(existing.revision) === revision) {
        const payload =
          typeof existing.payload === 'string' ? JSON.parse(existing.payload) : existing.payload || {};
        return res.json({
          matchId: match.id,
          revision,
          computedAt: Number(existing.computed_at),
          ...payload,
        });
      }
      const all = await store.listEventsForMatches([match.id]);
      const active = all.filter((e) => !e.voided_at);
      const stats = computePlayerStats(active);
      const computedAt = now();
      await store.saveMatchStatsSnapshot?.(match.id, revision, stats, computedAt);
      res.json({ matchId: match.id, revision, computedAt, ...stats });
    }),
  );

  router.get(
    '/players/:id/career',
    asyncRoute(async (req, res) => {
      const playerId = String(req.params.id);
      const player = await store.getPlayer(playerId);
      if (!player) throw ApiError.notFound('Player not found');
      const events = await store.listActiveEventsForPlayer(playerId);
      const career = computeCareerStats(playerId, events);
      res.json({
        player: {
          id: player.id,
          name: player.name,
          role: player.role,
          teamId: player.team_id ?? null,
        },
        career,
      });
    }),
  );
}
