/** In-memory twin of src/v1/socialStore.js; the same tests run on both. */
const clone = (value) => (value == null ? value : JSON.parse(JSON.stringify(value)));
const byNewest = (field) => (a, b) => b[field] - a[field] || (a.id < b.id ? 1 : -1);
const before = (row, after, field) => !after || row[field] < after[0] || (row[field] === after[0] && row.id < after[1]);

export function memorySocial(state) {
  Object.assign(state, {
    conversations: [], messages: [], requestLog: [], userBlocks: [], media: [], views: new Set(), viewDays: new Map(), reviews: [],
  });
  const find = (list, id) => list.find((row) => row.id === id);
  const blocked = (a, b) => state.userBlocks.some((x) => x.by === a && x.who === b);
  const seen = (c, me) => {
    if (!c || (c.requester_id !== me && c.organiser_id !== me)) return null;
    const asRequester = c.requester_id === me;
    const other = find(state.users, asRequester ? c.organiser_id : c.requester_id);
    const shared = asRequester ? c.organiser_whatsapp_at : c.requester_whatsapp_at;
    return clone({
      ...c,
      other_id: other.id, other_name: other.name, other_username: other.username, other_avatar: other.avatar_url,
      other_phone: c.status === 'accepted' && shared != null ? other.phone_e164 ?? null : null,
      blocked_by_me: blocked(me, other.id), blocked_me: blocked(other.id, me),
    });
  };
  const put = (c, m) => {
    c.message_seq += 1;
    const asRequester = c.requester_id === m.senderId;
    c[asRequester ? 'requester_read' : 'organiser_read'] = c.message_seq;
    Object.assign(c, { last_message: m.preview ?? m.body, last_sender_id: m.senderId, last_message_at: m.at });
    const row = {
      id: m.id, conversation_id: c.id, seq: c.message_seq, sender_id: m.senderId, kind: m.kind || 'text', body: m.body,
      client_id: m.clientId, created_at: m.at,
    };
    state.messages.push(row);
    return { ...clone(row), other_id: asRequester ? c.organiser_id : c.requester_id };
  };
  const owner = (t) => t.owner_user_id || t.created_by;
  const organised = (id) => state.tournaments.filter((t) => owner(t) === id && t.state !== 'draft');
  const reviewsOf = (id) => state.reviews.filter((r) => r.organiser_user_id === id && !r.hidden_at);

  return {
    getConversation: async (id, me) => seen(find(state.conversations, id), me),
    async listConversations({ userId, box = 'chats', tournamentId = null, after = null, limit }) {
      return state.conversations
        .filter((c) =>
          seen(c, userId) &&
          (box !== 'requests' || (c.organiser_id === userId && c.status === 'pending' && !blocked(userId, c.requester_id))) &&
          (box !== 'chats' || c.status === 'accepted' || c.requester_id === userId) &&
          (!tournamentId || c.tournament_id === tournamentId) &&
          before(c, after, 'last_message_at'))
        .sort(byNewest('last_message_at'))
        .slice(0, limit)
        .map((c) => seen(c, userId));
    },
    async requestConversation(r) {
      let c = state.conversations.find(
        (x) => x.requester_id === r.requesterId && x.organiser_id === r.organiserId &&
          (r.tournamentId ? x.tournament_id === r.tournamentId : x.about_key === r.aboutKey),
      );
      if (c && state.messages.some((m) => m.conversation_id === c.id && m.client_id === r.clientId)) return { id: c.id, duplicate: true };
      if (c && c.status !== 'rejected') return { id: c.id, stopped: c.status };
      if (c && c.responded_at + r.askAgainMs > r.at) {
        return { id: c.id, stopped: 'rejected', askAgainAt: c.responded_at + r.askAgainMs };
      }
      if (state.requestLog.filter((x) => x.user === r.requesterId && x.at > r.at - 86_400_000).length >= r.dayLimit) return { stopped: 'limit' };
      if (!c) {
        c = {
          id: r.id, tournament_id: r.tournamentId, about_key: r.aboutKey ?? null, tournament_name: r.tournamentName, requester_id: r.requesterId,
          organiser_id: r.organiserId, message_seq: 0, requester_read: 0, organiser_read: 0, requester_whatsapp_at: null,
          organiser_whatsapp_at: null, created_at: r.at,
        };
        state.conversations.push(c);
      }
      Object.assign(c, { status: 'pending', requested_at: r.at, responded_at: null, tournament_name: r.tournamentName });
      put(c, { ...r, id: r.messageId, senderId: r.requesterId });
      state.requestLog.push({ user: r.requesterId, at: r.at });
      return { id: c.id };
    },
    async answerConversation(id, organiserId, status, at) {
      const c = find(state.conversations, id);
      if (!c || c.organiser_id !== organiserId || c.status !== 'pending') return null;
      Object.assign(c, { status, responded_at: at, organiser_read: c.message_seq });
      return clone(c);
    },
    async addMessage(m) {
      const c = find(state.conversations, m.conversationId);
      const known = state.messages.find((x) => x.conversation_id === m.conversationId && x.client_id === m.clientId && x.sender_id === m.senderId);
      if (known) return { ...clone(known), duplicate: true };
      if (!c || c.status !== 'accepted' || !seen(c, m.senderId)) return null;
      if (blocked(c.requester_id, c.organiser_id) || blocked(c.organiser_id, c.requester_id)) return null;
      return put(c, m);
    },
    async listMessages({ conversationId, after = null, before: until = null, limit }) {
      const all = state.messages.filter((m) => m.conversation_id === conversationId).sort((a, b) => a.seq - b.seq);
      return clone(after != null ? all.filter((m) => m.seq > after).slice(0, limit) : all.filter((m) => m.seq < (until ?? Infinity)).slice(-limit));
    },
    async markConversationRead(id, me, seq) {
      const c = find(state.conversations, id);
      if (!seen(c, me)) return null;
      const side = c.requester_id === me ? 'requester_read' : 'organiser_read';
      c[side] = Math.max(c[side], Math.min(seq, c.message_seq));
      for (const n of state.notifications) if (n.user_id === me && n.entity_id === id && n.type.startsWith('message.')) n.is_read = 1;
      return { id };
    },
    async setWhatsAppShared(id, me, at) {
      const c = find(state.conversations, id);
      if (!seen(c, me) || c.status !== 'accepted') return null;
      c[c.requester_id === me ? 'requester_whatsapp_at' : 'organiser_whatsapp_at'] = at;
      return { id };
    },
    async setUserBlock(by, who, on) {
      state.userBlocks = state.userBlocks.filter((x) => x.by !== by || x.who !== who);
      if (on) state.userBlocks.push({ by, who });
    },
    isBlockedBetween: async (a, b) => blocked(a, b) || blocked(b, a),
    async unreadCounts(me) {
      return {
        messages: state.conversations.filter((c) => c.status === 'accepted' &&
          ((c.requester_id === me && c.requester_read < c.message_seq) || (c.organiser_id === me && c.organiser_read < c.message_seq))).length,
        requests: state.conversations.filter((c) => c.organiser_id === me && c.status === 'pending' && !blocked(me, c.requester_id)).length,
        notifications: state.notifications.filter((n) => n.user_id === me && !n.is_read).length,
      };
    },
    async notifyMessage(row) {
      const prefs = state.notificationPrefs[row.userId];
      if (prefs && (Number(prefs.in_app) !== 1 || prefs.categories?.messages === false)) return;
      if (state.notifications.some((n) => n.user_id === row.userId && !n.is_read && n.entity_id === row.entityId && n.type === row.type)) return;
      state.notifications.push({
        id: row.id, user_id: row.userId, actor_id: row.actorId, type: row.type, entity_id: row.entityId, is_read: 0,
        created_at: row.at, title: row.title, message: row.message,
      });
    },
    personName: async (id) => find(state.users, id)?.name || '',
    async pruneMessageRequestLog(at) {
      state.requestLog = state.requestLog.filter((x) => x.at >= at);
    },
    async saveReport(r) {
      if (state.reports.some((x) => x.entity_type === r.entityType && x.entity_id === r.entityId && x.reporter_user_id === r.reporterId && x.status === 'open')) return null;
      const row = {
        id: r.id, entity_type: r.entityType, entity_id: r.entityId, reporter_user_id: r.reporterId, reason: r.reason,
        status: 'open', context: clone(r.context), created_at: r.at,
      };
      state.reports.push(row);
      return clone(row);
    },

    countMedia: async (tournamentId, userId, since) => ({
      total: state.media.filter((m) => m.tournament_id === tournamentId && m.status !== 'deleting').length,
      recent: state.media.filter((m) => m.added_by === userId && m.created_at > since).length,
    }),
    async insertMedia(tournamentId, rows) {
      const known = (clientId) => state.media.find((m) => m.tournament_id === tournamentId && m.client_id === clientId);
      for (const { at, ...r } of rows) {
        if (!known(r.client_id)) state.media.push({ ...r, tournament_id: tournamentId, status: 'pending', bytes: 0, created_at: at, updated_at: at });
      }
      return clone(rows.map((r) => known(r.client_id)));
    },
    getMedia: async (id) => clone(find(state.media, id) ?? null),
    async setMediaReady(id, bytes, at) {
      const m = find(state.media, id);
      return m?.status === 'pending' ? clone(Object.assign(m, { status: 'ready', bytes, updated_at: at })) : null;
    },
    setMediaDeleting: async (id, at) => clone(Object.assign(find(state.media, id), { status: 'deleting', updated_at: at })),
    async listMedia({ tournamentId, after = null, limit }) {
      state.mediaReads = (state.mediaReads || 0) + 1;
      return clone(
        state.media
          .filter((m) => m.tournament_id === tournamentId && m.status === 'ready' && before(m, after, 'created_at'))
          .sort(byNewest('created_at'))
          .slice(0, limit)
          .map((m) => ({ ...m, added_by_name: find(state.users, m.added_by)?.name })),
      );
    },
    async mediaToRemove({ pendingBefore, limit, at }) {
      for (const m of state.media) {
        if (m.status === 'ready' && !find(state.tournaments, m.tournament_id)) Object.assign(m, { status: 'deleting', updated_at: at });
      }
      return clone(state.media.filter((m) => m.status === 'deleting' || (m.status === 'pending' && m.created_at < pendingBefore)).slice(0, limit));
    },
    async removeMediaRows(ids) {
      state.media = state.media.filter((m) => !ids.includes(m.id));
    },

    async addViews(views) {
      state.viewWrites = (state.viewWrites || 0) + 1;
      for (const v of views) {
        const once = `${v.kind} ${v.id} ${v.day} ${v.key}`;
        if (!find({ match: state.matches, tournament: state.tournaments, player: state.players }[v.kind], v.id) || state.views.has(once)) continue;
        state.views.add(once);
        const day = `${v.kind} ${v.id} ${v.day}`;
        state.viewDays.set(day, (state.viewDays.get(day) || 0) + 1);
      }
    },
    async pruneViews(day) {
      for (const v of [...state.views]) if (Number(v.split(' ')[2]) < day) state.views.delete(v);
    },
    async countViews(kind, id) {
      let n = 0;
      for (const [key, views] of state.viewDays) if (key.startsWith(`${kind} ${id} `)) n += views;
      return n;
    },
    async tournamentInsights(t, { fromDay, dayMs, offsetMs }) {
      const count = (rows, keyOf) => {
        const found = new Map();
        for (const row of rows) found.set(keyOf(row), (found.get(keyOf(row)) || 0) + 1);
        return [...found];
      };
      const follows = (state.tournamentFollows || []).filter((f) => f.tournament_id === t.id);
      const matches = state.matches.filter((m) => m.tournament_id === t.id || (!m.tournament_id && m.tournament?.toLowerCase() === t.name.toLowerCase()));
      const top = await Promise.all(matches.map(async (m) => ({
        id: m.id, team_a: find(state.teams, m.team_a_id)?.name, team_b: find(state.teams, m.team_b_id)?.name, views: await this.countViews('match', m.id),
      })));
      return {
        views: [...state.viewDays].filter(([k]) => k.startsWith(`tournament ${t.id} `)).map(([k, views]) => ({ day: Number(k.split(' ')[2]), views })),
        followers: count(follows, (f) => Math.floor((f.created_at + offsetMs) / dayMs)).filter(([day]) => day >= fromDay).map(([day, followers]) => ({ day, followers })),
        matches: top.filter((m) => m.views).sort((a, b) => b.views - a.views).slice(0, 5),
        registrations: count(state.registrations.filter((r) => r.tournament_id === t.id), (r) => r.status).map(([status, n]) => ({ status, n })),
        totals: {
          views: await this.countViews('tournament', t.id),
          followers: follows.length,
          photos: state.media.filter((m) => m.tournament_id === t.id && m.status === 'ready').length,
          enquiries: state.conversations.filter((c) => c.tournament_id === t.id).length,
        },
      };
    },
    async matchScoreRows(matchId) {
      const innings = state.innings.filter((i) => i.match_id === matchId).sort((a, b) => a.number - b.number);
      return clone({
        innings,
        events: state.events.filter((e) => innings.some((i) => i.id === e.innings_id)).sort((a, b) => a.seq - b.seq),
        squads: [],
      });
    },

    async organiserProfile(id) {
      const u = find(state.users, id);
      if (!u || u.deleted_at || u.suspended_at) return null;
      const ratings = reviewsOf(id).map((r) => r.rating);
      return {
        ...clone(u),
        tournaments: organised(id).length,
        reviews: ratings.length,
        rating: ratings.length ? Math.round((ratings.reduce((a, b) => a + b, 0) / ratings.length) * 10) / 10 : null,
      };
    },
    listOrganiserTournaments: async (id, { offset, limit }) =>
      clone(organised(id).sort((a, b) => (b.start_date || b.created_at) - (a.start_date || a.created_at)).slice(offset, offset + limit)),
    listOrganiserReviews: async ({ organiserId, after = null, limit }) =>
      clone(reviewsOf(organiserId).filter((r) => before(r, after, 'updated_at')).sort(byNewest('updated_at')).slice(0, limit)
        .map((r) => ({ ...r, reviewer_name: find(state.users, r.reviewer_user_id)?.name }))),
    myOrganiserReview: async (organiserId, me) => ({
      review: clone(state.reviews.find((r) => r.organiser_user_id === organiserId && r.reviewer_user_id === me) ?? null),
      allowed: state.registrations.some((g) => {
        const t = find(state.tournaments, g.tournament_id);
        return g.status === 'approved' && t && owner(t) === organiserId &&
          (g.submitted_by === me || find(state.teams, g.team_id)?.owner_user_id === me ||
            state.teamMemberships.some((m) => m.team_id === g.team_id && m.user_id === me && m.state === 'active'));
      }),
    }),
    getOrganiserReview: async (id) => clone(find(state.reviews, id) ?? null),
    async saveOrganiserReview(r) {
      let row = state.reviews.find((x) => x.organiser_user_id === r.organiserId && x.reviewer_user_id === r.reviewerId);
      if (!row) {
        row = { id: r.id, organiser_user_id: r.organiserId, reviewer_user_id: r.reviewerId, hidden_at: null, created_at: r.at };
        state.reviews.push(row);
      }
      return clone(Object.assign(row, { rating: r.rating, body: r.body, updated_at: r.at }));
    },
    async deleteOrganiserReview(organiserId, me) {
      state.reviews = state.reviews.filter((r) => r.organiser_user_id !== organiserId || r.reviewer_user_id !== me);
    },
    async hideOrganiserReview(id, at) {
      find(state.reviews, id).hidden_at = at;
    },
  };
}
