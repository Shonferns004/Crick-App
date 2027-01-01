const clone = (value) => (value == null ? value : JSON.parse(JSON.stringify(value)));

/** The same answers as src/v1/teamStore.js, from memory. */
export function memoryTeams(state) {
  state.pictures ??= [];
  const user = (id) => state.users.find((u) => u.id === id && !u.deleted_at && !u.suspended_at);
  const active = (m) => m.state === 'active' && m.user_id;
  const mayShow = (u, viewer, teamId) =>
    Boolean(viewer) &&
    !state.userBlocks.some((b) => (b.by === u.id && b.who === viewer) || (b.by === viewer && b.who === u.id)) &&
    (!u.is_private || u.id === viewer || state.teamMemberships.some((m) => m.team_id === teamId && m.user_id === viewer && m.state === 'active'));
  const linkOf = (p) => state.teamMemberships.find((m) => m.player_id === p.id && active(m));

  return {
    async listTeamSquad(teamId, viewer = null) {
      return clone(
        state.players.filter((p) => p.team_id === teamId).map((p) => {
          const m = linkOf(p);
          const u = m && user(m.user_id);
          const shown = u && mayShow(u, viewer, teamId);
          return {
            id: p.id, name: p.name, role: p.role, joined: Boolean(m),
            admin: Boolean(m) && (m.role !== 'player' || state.teams.find((t) => t.id === teamId)?.owner_user_id === m.user_id),
            user_id: shown ? u.id : null, username: shown ? u.username : null, avatar_url: shown ? u.avatar_url : null,
          };
        }),
      );
    },
    async findPlayerAccount(playerId, viewer = null) {
      const p = state.players.find((x) => x.id === playerId);
      const u = p && user(linkOf(p)?.user_id);
      return u ? clone({ id: u.id, name: u.name, username: u.username, city: u.city, avatar_url: u.avatar_url, cover_url: u.cover_url, visible: mayShow(u, viewer, p.team_id) }) : null;
    },
    async listPlayerIdsOfUser(userId) {
      return state.teamMemberships.filter((m) => m.user_id === userId && m.player_id && active(m)).map((m) => m.player_id);
    },
    async listGalleriesOfPlayers(playerIds) {
      const played = state.matches.filter((m) => state.matchPlayers.some((p) => p.match_id === m.id && playerIds.includes(p.player_id)));
      const ids = played.map((m) => m.tournament_id ?? state.fixtures?.find((f) => f.match_id === m.id)?.tournament_id);
      return state.tournaments
        .filter((t) => ids.includes(t.id) && t.state !== 'draft' && state.media.some((m) => m.tournament_id === t.id && m.status === 'ready'))
        .slice(0, 6)
        .map((t) => ({ id: t.id, name: t.name }));
    },
    async listBadgesOfPlayers() {
      return [];
    },
    async setTeamCaptain(teamId, playerId) {
      const team = state.teams.find((t) => t.id === teamId);
      if (team) team.captain_player_id = playerId;
      return clone(team) || null;
    },
    async addToFollowingSquads(teamId, playerId, timestamp) {
      for (const r of state.registrations) {
        const t = state.tournaments.find((x) => x.id === r.tournament_id);
        if (r.team_id !== teamId || !r.follows_team || !['submitted', 'approved', 'waitlisted'].includes(r.status)) continue;
        if (t.state === 'completed' || (t.squad_lock_at && t.squad_lock_at <= timestamp)) continue;
        (state.registrationRoster[r.id] ??= []).push(playerId);
      }
    },
    async insertPicture(row) {
      state.pictures.push({ status: 'pending', ...clone(row) });
      return clone(row);
    },
    async getPicture(id) {
      return clone(state.pictures.find((p) => p.id === id)) || null;
    },
    async setPictureReady(id) {
      const row = state.pictures.find((p) => p.id === id);
      row.status = 'ready';
      return clone(row);
    },
    async countPicturesSince(userId, since) {
      return state.pictures.filter((p) => p.owner_user_id === userId && p.created_at > since).length;
    },
    async listUnfinishedPictures(before, limit) {
      return clone(state.pictures.filter((p) => p.status === 'pending' && p.created_at < before).slice(0, limit));
    },
    async removePictures(ids) {
      state.pictures = state.pictures.filter((p) => !ids.includes(p.id));
    },
  };
}
