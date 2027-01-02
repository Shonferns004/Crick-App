/** In-memory twin of src/v1/communityStore.js; the same tests run on both. */
const clone = (value) => (value == null ? value : JSON.parse(JSON.stringify(value)));

export function memoryCommunity(state) {
  Object.assign(state, { communityPeople: [], communityStats: [], communityPlaces: [] });
  const user = (id) => state.users.find((u) => u.id === id);
  const active = (id) => Boolean(user(id) && !user(id).deleted_at && !user(id).suspended_at);
  const has = (text, words) => words.every((word) => text.toLowerCase().includes(word));
  const stats = (id, role) => state.communityStats.find((s) => s.user_id === id && s.role === role)?.matches || 0;
  const person = (p) => {
    const u = user(p.user_id);
    const mine = state.communityStats.filter((s) => s.user_id === p.user_id);
    return clone({
      ...p, name: u.name, username: u.username, avatar_url: u.avatar_url, active: active(u.id),
      matches: Object.fromEntries(mine.map((s) => [s.role, s.matches])),
      last_active: mine.length ? Math.max(...mine.map((s) => s.last_active)) : null,
    });
  };
  const place = (c) => clone({
    ...c, owner_name: user(c.owner_user_id)?.name, owner_avatar: user(c.owner_user_id)?.avatar_url, active: active(c.owner_user_id),
  });
  const work = (userId) => {
    const jobs = [
      ...Object.values(state.scoreLeases).map((l) => [l.scorer_user_id, 'scorer', l.match_id]),
      ...state.matchOfficials.filter((o) => o.status === 'accepted')
        .map((o) => [o.user_id, o.role === 'stream_operator' ? 'streamer' : o.role, o.match_id]),
    ].filter(([who, , match]) => who === userId && state.matches.find((m) => m.id === match)?.status === 'completed');
    return [...new Set(jobs.map((job) => job[1]))].map((role) => {
      const ids = new Set(jobs.filter((job) => job[1] === role).map((job) => job[2]));
      return {
        user_id: userId, role, matches: ids.size,
        last_active: Math.max(...state.matches.filter((m) => ids.has(m.id)).map((m) => m.updated_at || 0)),
      };
    }).sort((a, b) => b.matches - a.matches || (a.role < b.role ? -1 : 1));
  };
  /** What a search for a person looks in. */
  const who = (id) => `${user(id).name} ${user(id).username || ''}`;
  const inCity = (keys, key) => !keys.length || keys.includes(key);
  /** By name when asked for, else in the list's [own] order. */
  const order = (sort, own, name) => (a, b) => {
    const [x, y] = [name(a).toLowerCase(), name(b).toLowerCase()];
    if (sort === 'name') return x.localeCompare(y);
    return sort === 'name_desc' ? y.localeCompare(x) : own(a, b);
  };
  const find = (id) => state.communityPlaces.find((c) => c.id === id);

  return {
    getCommunityPerson: async (id) => {
      const p = state.communityPeople.find((x) => x.user_id === id);
      return p ? person(p) : null;
    },
    listCommunityPeople: async ({ role, cityKeys = [], words = [], day = null, sort = '', offset, limit }) =>
      state.communityPeople
        .filter((p) => p.roles.includes(role) && p.visible && p.status === 'listed' && active(p.user_id) &&
          inCity(cityKeys, p.city_key) && has(who(p.user_id), words) &&
          (day == null || !p.days.length || p.days.includes(day)))
        .sort(order(
          sort,
          (a, b) => stats(b.user_id, role) - stats(a.user_id, role) ||
            Number(b.verified_at != null) - Number(a.verified_at != null) || (a.user_id < b.user_id ? -1 : 1),
          (p) => user(p.user_id).name,
        ))
        .slice(offset, offset + limit).map(person),
    async saveCommunityPerson(r) {
      let p = state.communityPeople.find((x) => x.user_id === r.userId);
      if (!p) state.communityPeople.push((p = { user_id: r.userId, status: 'listed', verified_at: null, roles: r.roles, created_at: r.at }));
      if (r.roles.some((role) => !p.roles.includes(role))) p.verified_at = null;
      Object.assign(p, {
        roles: r.roles, city: r.city, city_key: r.cityKey, days: r.days, times: r.times,
        experience_years: r.experienceYears, about: r.about, visible: r.visible, updated_at: r.at,
        rate_match: r.rateMatch, rate_day: r.rateDay,
      });
      return { user_id: r.userId };
    },
    communityWork: async (id) => work(id),
    async refreshCommunityStats(id = null) {
      for (const p of state.communityPeople.filter((x) => id == null || x.user_id === id)) {
        state.communityStats = state.communityStats.filter((s) => s.user_id !== p.user_id).concat(work(p.user_id));
      }
    },
    blockedWith: async (id) =>
      state.userBlocks.filter((b) => b.by === id || b.who === id).map((b) => (b.by === id ? b.who : b.by)),
    conversationAbout: async (key, me, other) =>
      state.conversations.find((c) => c.about_key === key && c.requester_id === me && c.organiser_id === other)?.id || null,

    async listCommunityOrganisers({ cityKeys = [], words = [], sort = '', offset, limit }) {
      const key = (city) => { const k = String(city || '').trim().toLowerCase(); return k === 'new delhi' ? 'delhi' : k; };
      const cups = state.tournaments.filter((t) => t.state !== 'draft');
      const owner = (t) => t.owner_user_id || t.created_by;
      return clone([...new Set(cups.map(owner))]
        .filter((id) => active(id) && has(who(id), words) && cups.some((t) => owner(t) === id && inCity(cityKeys, key(t.city))))
        .map((id) => {
          const ratings = state.reviews.filter((r) => r.organiser_user_id === id && !r.hidden_at).map((r) => r.rating);
          return {
            ...user(id), tournaments: cups.filter((t) => owner(t) === id).length, reviews: ratings.length,
            rating: ratings.length ? Math.round((ratings.reduce((a, b) => a + b, 0) / ratings.length) * 10) / 10 : null,
          };
        })
        .sort(order(
          sort,
          (a, b) => (sort === 'rating' ? (b.rating ?? 0) - (a.rating ?? 0) : b.tournaments - a.tournaments) || (a.id < b.id ? -1 : 1),
          (o) => o.name,
        ))
        .slice(offset, offset + limit));
    },

    listCommunityPlaces: async ({ kind, cityKeys = [], words = [], sort = '', offset, limit }) =>
      state.communityPlaces
        .filter((c) => c.kind === kind && c.status === 'approved' && active(c.owner_user_id) &&
          inCity(cityKeys, c.city_key) && has(`${c.name} ${c.address}`, words))
        .sort(order(sort || 'name', null, (c) => c.name))
        .slice(offset, offset + limit).map(place),
    getCommunityPlace: async (id) => (find(id) ? place(find(id)) : null),
    listPlacesOf: async (id) => state.communityPlaces.filter((c) => c.owner_user_id === id).map(place),
    async insertCommunityPlace({ ownerId, cityKey, at, photoUrl, ...r }) {
      state.communityPlaces.push({ ...r, photo_url: photoUrl ?? '', city_key: cityKey, owner_user_id: ownerId, status: 'pending', created_at: at, updated_at: at });
      return clone(find(r.id));
    },
    async updateCommunityPlace(id, { cityKey, at, photoUrl, ...r }, again) {
      return clone(Object.assign(find(id), r, { city_key: cityKey, updated_at: at }, photoUrl == null ? {} : { photo_url: photoUrl }, again ? { status: 'pending' } : {}));
    },
    async deleteCommunityPlace(id) {
      state.communityPlaces = state.communityPlaces.filter((c) => c.id !== id);
    },

    adminCommunityPeople: async ({ status = null, words = [], limit }) =>
      state.communityPeople.filter((p) => (!status || p.status === status) && has(`${user(p.user_id).name} ${p.city}`, words))
        .slice(0, limit).map(person),
    async setCommunityPerson(id, { status = null, verifiedAt }) {
      const p = state.communityPeople.find((x) => x.user_id === id);
      if (!p) return null;
      if (status) p.status = status;
      if (verifiedAt !== undefined) p.verified_at = verifiedAt;
      return { user_id: id };
    },
    adminCommunityPlaces: async ({ status = null, words = [], limit }) =>
      state.communityPlaces.filter((c) => (!status || c.status === status) && has(`${c.name} ${c.city}`, words)).slice(0, limit)
        .map((c) => ({
          ...place(c),
          same: state.communityPlaces.filter((o) => o.id !== c.id && o.city_key === c.city_key && o.name.toLowerCase() === c.name.toLowerCase()).length,
        })),
    async setCommunityPlaceStatus(id, status, at) {
      return find(id) ? clone(Object.assign(find(id), { status, reviewed_at: at })) : null;
    },
  };
}
