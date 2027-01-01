import { createHmac, timingSafeEqual } from 'node:crypto';
import rateLimit from 'express-rate-limit';
import { ApiError, asyncRoute } from './http.js';
import { matchAccess } from './matchAccess.js';
import { normalizePhoneE164 } from './otp.js';

const CODE_MS = 10 * 60_000;

/**
 * Handing the scoring of one match to another person: they scan a code that
 * the scorer shows, or the scorer picks them. Afterwards that person may score
 * this match and take it over on their own phone.
 */
export function registerScorerInviteRoutes(
  router,
  { store, requireAuth, audit, now, env = process.env, outbox = null, publicBase },
) {
  const secret = String(env.JWT_SECRET || 'dev-secret-change-me');
  const sign = (matchId, expires) =>
    createHmac('sha256', secret).update(`match-scorer:${matchId}:${expires}`).digest('base64url').slice(0, 32);
  const makeCode = (matchId, expires) => `${expires.toString(36)}.${sign(matchId, expires)}`;
  function codeIsGood(matchId, code) {
    const [when, mark, ...rest] = String(code || '').split('.');
    const expires = parseInt(when, 36);
    if (rest.length || !mark || !Number.isSafeInteger(expires) || expires < now()) return false;
    const right = Buffer.from(sign(matchId, expires));
    const given = Buffer.from(mark);
    return given.length === right.length && timingSafeEqual(given, right);
  }

  const limiter = rateLimit({
    windowMs: 60_000,
    limit: 20,
    keyGenerator: (req) => req.user.sub,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    handler: (_req, _res, next) => next(ApiError.tooMany('Too many tries. Please wait a minute.')),
  });

  async function openMatch(id) {
    const match = await store.getMatch(String(id));
    if (!match) throw ApiError.notFound('Match not found');
    if (['completed', 'abandoned'].includes(match.status)) {
      throw ApiError.conflict('MATCH_FINISHED', 'This match has finished.');
    }
    return match;
  }

  async function matchOfScorer(req) {
    const match = await openMatch(req.params.id);
    if (!(await matchAccess({ store, user: req.user, match })).canScore) {
      throw ApiError.forbidden('Only the organiser and their scorers can change the scorer.');
    }
    return match;
  }

  /** The account behind a player, an official, a phone number or an email. */
  async function findPerson({ playerId, officialId, contact }) {
    if (playerId) return store.findUserOfPlayer(String(playerId));
    if (officialId) {
      const official = await store.getOfficialById(String(officialId));
      return official ? store.findUserByPhone(normalizePhoneE164(official.phone, env.WHATSAPP_COUNTRY_CODE || '91')) : null;
    }
    const text = String(contact || '').trim().slice(0, 120);
    if (text.includes('@')) return store.findUserByEmail(text.toLowerCase());
    const phone = normalizePhoneE164(text, env.WHATSAPP_COUNTRY_CODE || '91');
    if (!phone) throw ApiError.validation('Enter a mobile number or an email address', { field: 'contact' });
    return store.findUserByPhone(phone);
  }

  router.post(
    '/matches/:id/scorers',
    requireAuth,
    limiter,
    asyncRoute(async (req, res) => {
      const match = await matchOfScorer(req);
      const person = await findPerson(req.body || {});
      if (!person) {
        throw new ApiError(404, 'NOT_ON_APP', 'This person has no ActiScore account yet. Let them scan the QR code after they sign in.');
      }
      if (person.id === req.user.sub) throw ApiError.validation('You are already scoring this match.');
      const added = await store.addMatchScorer({ matchId: match.id, userId: person.id, addedBy: req.user.sub, at: now() });
      await audit(req, 'match.scorer_added', 'match', match.id, { userId: person.id });
      if (outbox) {
        const asker = await store.findUserById(req.user.sub);
        await outbox.enqueue({
          eventType: 'match.scorer_invited',
          aggregateType: 'match',
          aggregateId: match.id,
          recipientUserId: person.id,
          payload: {
            category: 'matches',
            entityId: match.id,
            actorUserId: req.user.sub,
            title: 'You can score this match',
            message: `${asker?.name || 'The scorer'} asks you to go on with the scoring. Open the match to take over.`,
          },
          dedupeKey: `match.scorer_invited:${match.id}:${person.id}:${Math.floor(now() / 60_000)}`,
        });
        outbox.kick?.();
      }
      res.status(added ? 201 : 200).json({ user: { id: person.id, name: person.name } });
    }),
  );

  router.post(
    '/matches/:id/scorer-code',
    requireAuth,
    asyncRoute(async (req, res) => {
      const match = await matchOfScorer(req);
      const expiresAt = now() + CODE_MS;
      const code = makeCode(match.id, expiresAt);
      res.json({ code, expiresAt, url: `${publicBase}/m/${encodeURIComponent(match.id)}?scorer=${code}` });
    }),
  );

  router.post(
    '/matches/:id/scorer-code/accept',
    requireAuth,
    limiter,
    asyncRoute(async (req, res) => {
      const match = await openMatch(req.params.id);
      const known = (await matchAccess({ store, user: req.user, match })).canScore;
      if (!known) {
        if (!codeIsGood(match.id, req.body?.code)) {
          throw new ApiError(410, 'CODE_EXPIRED', 'This code is no longer valid. Ask the scorer to show a new one.');
        }
        await store.addMatchScorer({ matchId: match.id, userId: req.user.sub, addedBy: null, at: now() });
        await audit(req, 'match.scorer_joined', 'match', match.id, {});
      }
      res.json({ matchId: match.id });
    }),
  );
}
