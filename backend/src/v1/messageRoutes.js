import { randomBytes } from 'node:crypto';
import rateLimit from 'express-rate-limit';
import { ApiError, asyncRoute, decodeCursor, encodeCursor, parseLimit, validateInt, validateString } from './http.js';

const DAY = 24 * 60 * 60 * 1000;

/** New people one account may write to in 24 hours. */
export const REQUESTS_PER_DAY = 10;
/** After a "no", the same person can ask the same organiser again after this long. */
export const ASK_AGAIN_MS = 7 * DAY;
const MAX_TEXT = 1000;
export const LINK = /https?:\/\/|www\.|\b[a-z0-9-]+\.(?:com|net|org|in|io|me|co|app|link|live|online|shop|site|xyz|ly)\b/i;

const newId = (prefix) => `${prefix}_${randomBytes(10).toString('hex')}`;
const numberOrNull = (value) => (value == null ? null : Number(value));

/** A conversation as one of its two people sees it. */
function publicConversation(row, userId) {
  const organiser = row.organiser_id === userId;
  const read = Number(organiser ? row.organiser_read : row.requester_read);
  const blocked = row.blocked_by_me || row.blocked_me;
  return {
    id: row.id,
    status: row.status,
    role: organiser ? 'organiser' : 'requester',
    tournament: { id: row.tournament_id || null, name: row.tournament_name || '' },
    // Started from a Community listing: 'person' or 'place:<id>'.
    about: row.about_key || null,
    other: {
      id: row.other_id,
      name: row.other_name || '',
      username: row.other_username || '',
      avatarUrl: row.other_avatar || '',
    },
    // The other side is only told that they cannot write, not why.
    blockedByMe: Boolean(row.blocked_by_me),
    canSend: row.status === 'accepted' && !blocked,
    unread: Math.max(0, Number(row.message_seq) - read),
    lastSeq: Number(row.message_seq),
    lastMessage: row.last_message || '',
    lastFromMe: row.last_sender_id === userId,
    lastMessageAt: Number(row.last_message_at),
    askAgainAt: !organiser && row.status === 'rejected' ? Number(row.responded_at) + ASK_AGAIN_MS : null,
    whatsapp: {
      sharedByMe: (organiser ? row.organiser_whatsapp_at : row.requester_whatsapp_at) != null,
      otherNumber: blocked ? null : row.other_phone || null,
    },
  };
}

const publicMessage = (row, userId) => ({
  id: row.id,
  seq: Number(row.seq),
  clientId: row.client_id,
  kind: row.kind,
  text: row.body,
  fromMe: row.sender_id === userId,
  createdAt: Number(row.created_at),
});

/** Text without invisible control characters; line breaks stay. */
function readText(value) {
  const raw = typeof value === 'string' ? value.replace(/[\u0000-\u0009\u000B-\u001F\u007F]/g, '') : value;
  return validateString(raw, 'text', { min: 1, max: MAX_TEXT });
}

const readClientId = (value) => {
  const id = String(value || '');
  if (!/^[A-Za-z0-9_-]{8,64}$/.test(id)) throw ApiError.validation('clientId is not valid', { field: 'clientId' });
  return id;
};

/**
 * Messages to a tournament's organiser or to somebody in the Community lists.
 * Somebody asks first; the two can chat once the other one accepts. Phone numbers stay hidden until their owner
 * chooses to share one in the chat.
 */
export function registerMessageRoutes(router, { store, requireAuth, audit, now, logger = console }) {
  const limited = (limit, message) =>
    rateLimit({
      windowMs: 60_000,
      limit,
      keyGenerator: (req) => req.user.sub,
      standardHeaders: 'draft-7',
      legacyHeaders: false,
      handler: (_req, _res, next) => next(ApiError.tooMany(message)),
    });
  const requestLimiter = limited(10, 'Too many requests. Please wait a minute.');
  const sendLimiter = limited(30, 'You are sending messages too fast. Please wait a minute.');
  const readLimiter = limited(240, 'Too many requests. Please wait a minute.');
  const actionLimiter = limited(40, 'Too many changes. Please wait a minute.');

  const load = async (req, id = req.params.id) => {
    const row = await store.getConversation(String(id), req.user.sub);
    if (!row) throw ApiError.notFound('Conversation not found');
    return row;
  };
  const show = async (id, userId) => publicConversation(await store.getConversation(id, userId), userId);

  /** Tells the other person without keeping the sender waiting. */
  const notify = (type, { userId, actorId, conversationId, title, message }) => {
    store
      .notifyMessage({ id: newId('ntf'), userId, actorId, type, entityId: conversationId, title, message, at: now() })
      .catch((err) => logger.warn?.(`[messages] notification failed: ${err.message}`));
  };
  const nameOf = async (userId) => (await store.personName(userId)) || 'A player';

  /** The numbers on the badges. */
  router.get(
    '/me/unread',
    requireAuth,
    readLimiter,
    asyncRoute(async (req, res) => {
      res.set('Cache-Control', 'no-store');
      res.json(await store.unreadCounts(req.user.sub));
    }),
  );

  router.get(
    '/conversations',
    requireAuth,
    readLimiter,
    asyncRoute(async (req, res) => {
      const box = req.query.box === 'requests' ? 'requests' : req.query.tournament ? 'any' : 'chats';
      const limit = parseLimit(req.query.limit, { fallback: 20, max: 50 });
      const raw = decodeCursor(req.query.cursor);
      const rows = await store.listConversations({
        userId: req.user.sub,
        box,
        tournamentId: req.query.tournament ? String(req.query.tournament).slice(0, 128) : null,
        after: Array.isArray(raw) && Number.isFinite(raw[0]) && typeof raw[1] === 'string' ? raw : null,
        limit: limit + 1,
      });
      const page = rows.slice(0, limit);
      const last = page.at(-1);
      res.set('Cache-Control', 'no-store');
      res.json({
        items: page.map((row) => publicConversation(row, req.user.sub)),
        nextCursor: rows.length > limit ? encodeCursor([Number(last.last_message_at), last.id]) : null,
      });
    }),
  );

  /**
   * The first message to [toId], about a tournament or a Community listing
   * ([aboutKey]). [about] is what both see it is about.
   */
  const send = async (req, res, { toId, about, tournamentId = null, aboutKey = null, dayLimit = REQUESTS_PER_DAY }) => {
    const text = readText(req.body?.text);
    const clientId = readClientId(req.body?.clientId);
    const me = req.user.sub;
    const them = tournamentId ? 'the organiser' : 'this person';
    if (toId === me) {
      throw tournamentId
        ? ApiError.conflict('OWN_TOURNAMENT', 'You are the organiser of this tournament.')
        : ApiError.conflict('OWN_LISTING', 'This is your own listing.');
    }
    if (LINK.test(text)) {
      throw ApiError.validation(`Links can be sent after ${them} accepts your request.`, { field: 'text' });
    }
    if (await store.isBlockedBetween(me, toId)) {
      throw ApiError.forbidden(`You cannot send a message to ${tournamentId ? 'this organiser' : them}.`);
    }
    const result = await store.requestConversation({
      id: newId('cnv'),
      messageId: newId('msg'),
      tournamentId,
      aboutKey,
      tournamentName: about,
      requesterId: me,
      organiserId: toId,
      body: text,
      clientId,
      at: now(),
      dayLimit,
      askAgainMs: ASK_AGAIN_MS,
    });
    if (result.stopped === 'limit') {
      throw ApiError.tooMany('You have sent many requests today. Please try again tomorrow.');
    }
    if (result.stopped) {
      const messages = {
        pending: `Your request is waiting for ${them}.`,
        accepted: `You can already chat with ${tournamentId ? 'this organiser' : them}.`,
        rejected: `${them[0].toUpperCase()}${them.slice(1)} did not accept your request. You can ask again after 7 days.`,
      };
      throw ApiError.conflict(`REQUEST_${result.stopped.toUpperCase()}`, messages[result.stopped], {
        conversationId: result.id,
        askAgainAt: result.askAgainAt ?? null,
      });
    }
    if (!result.duplicate) {
      nameOf(me).then((name) =>
        notify('message.request', {
          userId: toId,
          actorId: me,
          conversationId: result.id,
          title: `${name} wants to message you`,
          message: `${about}: ${text}`.slice(0, 140),
        }),
      ).catch(() => {});
      await audit(req, 'message.requested', 'conversation', result.id, tournamentId ? { tournamentId } : { about: aboutKey });
    }
    res.status(result.duplicate ? 200 : 201).json({ conversation: await show(result.id, me) });
  };

  router.post(
    '/tournaments/:id/messages',
    requireAuth,
    requestLimiter,
    asyncRoute(async (req, res) => {
      const tournament = await store.getTournament(String(req.params.id));
      if (!tournament || (tournament.state || 'published') === 'draft') throw ApiError.notFound('Tournament not found');
      const toId = tournament.owner_user_id || tournament.created_by;
      if (!toId) throw ApiError.conflict('NO_ORGANISER', 'This tournament has no organiser to write to.');
      await send(req, res, { toId, tournamentId: tournament.id, about: tournament.name || '' });
    }),
  );

  /** The chat; with ?after= only what is new, which costs one short query while nothing is. */
  router.get(
    '/conversations/:id',
    requireAuth,
    readLimiter,
    asyncRoute(async (req, res) => {
      const row = await load(req);
      const after = req.query.after == null ? null : validateInt(req.query.after, 'after', { min: 0, max: 2_147_483_646 });
      const before = req.query.before == null ? null : validateInt(req.query.before, 'before', { min: 1, max: 2_147_483_647 });
      const limit = parseLimit(req.query.limit, { fallback: 30, max: 100 });
      const rows = after != null && Number(row.message_seq) <= after
        ? []
        : await store.listMessages({ conversationId: row.id, after, before, limit });
      res.set('Cache-Control', 'no-store');
      res.json({
        conversation: publicConversation(row, req.user.sub),
        messages: rows.map((m) => publicMessage(m, req.user.sub)),
        hasOlder: after == null && rows.length > 0 && Number(rows[0].seq) > 1,
      });
    }),
  );

  /** Why a message was not taken. */
  const refuse = async (req, id) => {
    const row = await load(req, id);
    if (row.blocked_by_me) throw ApiError.conflict('BLOCKED_BY_YOU', 'Unblock this person to write to them.');
    if (row.status === 'pending') {
      throw ApiError.conflict(
        'REQUEST_PENDING',
        row.organiser_id === req.user.sub ? 'Accept the request to reply.' : 'Your request is waiting for an answer.',
      );
    }
    throw ApiError.forbidden('You cannot send messages in this chat.');
  };

  /** Writes the text of the request into an accepted chat; [before] says what it answers. */
  const reply = async (req, res, conversationId, before = '') => {
    const text = before + readText(req.body?.text);
    const saved = await store.addMessage({
      id: newId('msg'),
      conversationId,
      senderId: req.user.sub,
      body: text,
      clientId: readClientId(req.body?.clientId),
      at: now(),
    });
    if (!saved) return refuse(req, conversationId);
    if (!saved.duplicate) {
      nameOf(req.user.sub).then((name) =>
        notify('message.received', {
          userId: saved.other_id,
          actorId: req.user.sub,
          conversationId: saved.conversation_id,
          title: `New message from ${name}`,
          message: text.slice(0, 140),
        }),
      ).catch(() => {});
    }
    return res.status(saved.duplicate ? 200 : 201).json({ message: publicMessage(saved, req.user.sub) });
  };

  router.post(
    '/conversations/:id/messages',
    requireAuth,
    sendLimiter,
    asyncRoute((req, res) => reply(req, res, String(req.params.id))),
  );

  router.post(
    '/conversations/:id/read',
    requireAuth,
    readLimiter,
    asyncRoute(async (req, res) => {
      const seq = validateInt(req.body?.seq, 'seq', { min: 0, max: 2_147_483_647 });
      if (!(await store.markConversationRead(String(req.params.id), req.user.sub, seq))) {
        throw ApiError.notFound('Conversation not found');
      }
      res.json({ ok: true });
    }),
  );

  for (const [action, status] of [['accept', 'accepted'], ['reject', 'rejected']]) {
    router.post(
      `/conversations/:id/${action}`,
      requireAuth,
      actionLimiter,
      asyncRoute(async (req, res) => {
        const row = await load(req);
        if (row.organiser_id !== req.user.sub) throw ApiError.forbidden('Only the person who was asked can answer this request.');
        // Answered already, for example by a second tap or on another phone.
        if (row.status !== status) {
          const updated = await store.answerConversation(row.id, req.user.sub, status, now());
          if (!updated) throw ApiError.conflict('REQUEST_ANSWERED', 'This request is already answered.');
          if (status === 'accepted') {
            notify('message.accepted', {
              userId: row.requester_id,
              actorId: req.user.sub,
              conversationId: row.id,
              title: 'Your message request is accepted',
              message: row.about_key ? 'Tap to open the chat.' : `You can now chat about ${row.tournament_name || 'the tournament'}.`,
            });
          }
          await audit(req, `message.request_${status}`, 'conversation', row.id);
        }
        res.json({ conversation: await show(row.id, req.user.sub) });
      }),
    );
  }

  const setBlock = (blocked) =>
    asyncRoute(async (req, res) => {
      const row = await load(req);
      await store.setUserBlock(req.user.sub, row.other_id, blocked, now());
      await audit(req, blocked ? 'user.blocked' : 'user.unblocked', 'user', row.other_id, { conversationId: row.id });
      res.json({ conversation: await show(row.id, req.user.sub) });
    });
  router.post('/conversations/:id/block', requireAuth, actionLimiter, setBlock(true));
  router.delete('/conversations/:id/block', requireAuth, actionLimiter, setBlock(false));

  /** Sends the last messages along, so an admin can judge without opening the chat. */
  router.post(
    '/conversations/:id/report',
    requireAuth,
    actionLimiter,
    asyncRoute(async (req, res) => {
      const row = await load(req);
      const reason = validateString(req.body?.reason, 'reason', { min: 3, max: 300 });
      const messages = await store.listMessages({ conversationId: row.id, limit: 20 });
      const report = await store.saveReport({
        id: newId('rep'),
        entityType: 'conversation',
        entityId: row.id,
        reporterId: req.user.sub,
        reason,
        context: {
          tournament: row.tournament_name,
          reportedUserId: row.other_id,
          reportedName: row.other_name,
          messages: messages.map((m) => ({
            from: m.sender_id === req.user.sub ? 'reporter' : 'reported',
            text: m.kind === 'text' ? m.body : '(shared their WhatsApp number)',
            at: Number(m.created_at),
          })),
        },
        at: now(),
      });
      if (req.body?.block === true) await store.setUserBlock(req.user.sub, row.other_id, true, now());
      if (report) await audit(req, 'content.reported', 'conversation', row.id, { reportId: report.id });
      res.status(report ? 201 : 200).json({ ok: true, conversation: await show(row.id, req.user.sub) });
    }),
  );

  /** Shows this person's own WhatsApp number to the other one, or hides it again. */
  router.put(
    '/conversations/:id/whatsapp',
    requireAuth,
    actionLimiter,
    asyncRoute(async (req, res) => {
      if (typeof req.body?.share !== 'boolean') throw ApiError.validation('share must be true or false', { field: 'share' });
      const share = req.body.share;
      const row = await load(req);
      const mine = row.organiser_id === req.user.sub ? row.organiser_whatsapp_at : row.requester_whatsapp_at;
      if (share && mine == null) {
        const me = await store.findUserById(req.user.sub);
        if (!me?.phone_e164) throw ApiError.conflict('NO_PHONE', 'Your account has no phone number to share.');
        // The message shows them in the chat that the number is there.
        const saved = await store.addMessage({
          id: newId('msg'),
          conversationId: row.id,
          senderId: req.user.sub,
          kind: 'whatsapp',
          body: '',
          preview: 'Shared WhatsApp number',
          clientId: newId('wa'),
          at: now(),
        });
        if (!saved) return refuse(req);
        await store.setWhatsAppShared(row.id, req.user.sub, now());
      } else if (!share && mine != null) {
        await store.setWhatsAppShared(row.id, req.user.sub, null);
      }
      if (share !== (mine != null)) {
        await audit(req, share ? 'message.whatsapp_shared' : 'message.whatsapp_hidden', 'conversation', row.id);
      }
      res.json({ conversation: await show(row.id, req.user.sub) });
    }),
  );

  return { send, reply, limiter: requestLimiter };
}
