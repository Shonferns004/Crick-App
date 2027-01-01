const clone = (value) => (value == null ? value : JSON.parse(JSON.stringify(value)));

/** The same answers as src/v1/storyStore.js, from memory. */
export function memoryStories(state) {
  state.stories = [];
  state.storyMarks = [];
  /** { by, who }: [by] follows or mutes [who]. */
  state.follows = [];
  state.mutes = [];
  const has = (list, by, who) => list.some((x) => x.by === by && x.who === who);
  const open = (viewer, at) =>
    state.stories
      .filter((s) => s.expires_at > at)
      .map((s) => {
        const u = state.users.find((x) => x.id === s.user_id && !x.deleted_at && !x.suspended_at);
        const own = s.user_id === viewer;
        if (!u) return null;
        if (
          !own &&
          (!has(state.follows, viewer, u.id) || (u.is_private && !has(state.follows, u.id, viewer)) ||
            has(state.mutes, viewer, u.id) || has(state.userBlocks, viewer, u.id) || has(state.userBlocks, u.id, viewer))
        ) return null;
        const marks = state.storyMarks.filter((m) => m.story_id === s.id);
        const mine = marks.find((m) => m.user_id === viewer);
        const picture = state.pictures.find((p) => p.id === s.picture_id);
        return clone({
          ...s, name: u.name, username: u.username, avatar_url: u.avatar_url, path: picture?.path, mime: picture?.mime,
          seen_at: mine?.seen_at ?? null, liked_at: mine?.liked_at ?? null,
          views: own ? marks.length : null, likes: own ? marks.filter((m) => m.liked_at != null).length : null,
        });
      })
      .filter(Boolean)
      .sort((a, b) => b.created_at - a.created_at || (a.id < b.id ? -1 : 1));

  return {
    async listStories(viewer, at) {
      return open(viewer, at).slice(0, 300);
    },
    async getStory(id, viewer, at) {
      return open(viewer, at).find((s) => s.id === id) || null;
    },
    async countPhotoStories(userId, at) {
      return state.stories.filter((s) => s.user_id === userId && s.kind === 'photo' && s.expires_at > at).length;
    },
    async insertStory(row) {
      if (row.picture_id && state.stories.some((s) => s.picture_id === row.picture_id)) return null;
      state.stories.push({ caption: '', year: null, cards: null, picture_id: null, ...clone(row) });
      return clone(row);
    },
    async removeInningsStories(userId) {
      state.stories = state.stories.filter((s) => s.user_id !== userId || s.kind !== 'innings');
    },
    async markStorySeen(storyId, userId, at) {
      if (!state.storyMarks.some((m) => m.story_id === storyId && m.user_id === userId)) {
        state.storyMarks.push({ story_id: storyId, user_id: userId, seen_at: at, liked_at: null });
      }
    },
    async setStoryLike(storyId, userId, likedAt, at) {
      await this.markStorySeen(storyId, userId, at);
      state.storyMarks.find((m) => m.story_id === storyId && m.user_id === userId).liked_at = likedAt;
    },
    async endStory(id, at) {
      const row = state.stories.find((s) => s.id === id);
      if (row) row.expires_at = Math.min(row.expires_at, at);
      return row ? { id } : null;
    },
    async removeStoriesEndedBefore(at) {
      state.stories = state.stories.filter((s) => s.expires_at >= at);
    },
    async listLeftStoryPictures(before, limit) {
      return clone(
        state.pictures
          .filter((p) => p.kind === 'story' && p.created_at < before && !state.stories.some((s) => s.picture_id === p.id))
          .slice(0, limit),
      );
    },
    async chatBetween(a, b) {
      return (
        state.conversations
          .filter((c) => c.status === 'accepted' && !c.tournament_id && [c.requester_id, c.organiser_id].sort().join() === [a, b].sort().join())
          .sort((x, y) => y.last_message_at - x.last_message_at)[0]?.id || null
      );
    },

    async listFinishedMatchesOf(playerIds, from, to) {
      const when = (m) => m.completed_at ?? m.created_at;
      return clone(
        state.matches
          .filter((m) => m.status === 'completed' && when(m) >= from && when(m) <= to &&
            state.matchPlayers.some((p) => p.match_id === m.id && playerIds.includes(p.player_id)))
          .sort((a, b) => when(b) - when(a)),
      );
    },
    async listInningsTotals(matchIds) {
      return state.innings.filter((i) => matchIds.includes(i.match_id)).map((i) => ({
        ...clone(i),
        runs: state.events
          .filter((e) => e.innings_id === i.id && !e.voided_at)
          .reduce((sum, e) => sum + e.extra_runs + (['none', 'noBall'].includes(e.extra_type) ? e.runs_bat : 0), 0),
      }));
    },
    async listBallsOf(playerIds, matchIds) {
      const sides = state.innings.filter((i) => matchIds.includes(i.match_id)).map((i) => i.id);
      return clone(
        state.events.filter(
          (e) => sides.includes(e.innings_id) && !e.voided_at &&
            [e.batter_id, e.bowler_id, e.fielder_id, e.dismissed_player_id].some((id) => playerIds.includes(id)),
        ),
      );
    },
    async listSquadsOfMatches(matchIds) {
      return state.matchPlayers.filter((p) => matchIds.includes(p.match_id)).map((p) => ({
        match_id: p.match_id, team_id: p.team_id, player_id: p.player_id,
        name: state.players.find((x) => x.id === p.player_id)?.name || '',
        user_id: state.teamMemberships.find((m) => m.player_id === p.player_id && m.state === 'active' && m.user_id)?.user_id ?? null,
      }));
    },
  };
}
