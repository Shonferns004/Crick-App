/**
 * In-memory implementation of the v1 store contract for HTTP/service tests.
 * Mirrors the snake_case row shapes returned by the PostgreSQL store.
 */
import { deletedAccount } from '../../../src/v1/accountStore.js';
import { matchAccess } from '../../../src/v1/matchAccess.js';
import { memoryCommunity } from './memoryCommunity.js';
import { memorySocial } from './memorySocial.js';
import { memoryStories } from './memoryStories.js';
import { memoryTeams } from './memoryTeams.js';

const clone = (value) => (value == null ? value : JSON.parse(JSON.stringify(value)));

const USER_FIELDS = {
  name: 'name',
  email: 'email',
  username: 'username',
  bio: 'bio',
  city: 'city',
  avatarUrl: 'avatar_url',
  phoneE164: 'phone_e164',
  onboardingCompletedAt: 'onboarding_completed_at',
  termsVersion: 'terms_version',
  termsAcceptedAt: 'terms_accepted_at',
};

const TEAM_FIELDS = { name: 'name', shortName: 'short_name', color: 'color', city: 'city', logoUrl: 'logo_url' };

const TOURNAMENT_FIELDS = {
  name: 'name',
  city: 'city',
  ground: 'ground',
  organiserName: 'organiser_name',
  organiserNumber: 'organiser_number',
  organiserEmail: 'organiser_email',
  category: 'category',
  ballType: 'ball_type',
  pitchType: 'pitch_type',
  bannerUrl: 'banner_url',
  logoUrl: 'logo_url',
  teamTarget: 'team_target',
  needsOfficials: 'needs_officials',
  rounds: 'rounds',
  groups: 'groups',
  heroes: 'heroes',
  sponsors: 'sponsors',
  startDate: 'start_date',
  endDate: 'end_date',
  capacity: 'capacity',
  state: 'state',
  registrationState: 'registration_state',
  rulesVersion: 'rules_version',
  ownerUserId: 'owner_user_id',
  matchTypes: 'match_types',
  squadLockAt: 'squad_lock_at',
  registrationClosesAt: 'registration_closes_at',
};

function applyFields(target, fields, map, defaults = {}) {
  const merged = { ...defaults, ...target };
  for (const [key, value] of Object.entries(fields || {})) {
    const column = map[key];
    if (!column || value === undefined) continue;
    merged[column] = clone(value);
  }
  return merged;
}

export function createMemoryStore() {
  const state = {
    users: [],
    sessions: [],
    players: [],
    grounds: [],
    teams: [],
    tournaments: [],
    matches: [],
    idempotency: [],
    audits: [],
    otpChallenges: [],
    settings: {},
    jobs: [],
    jobAttempts: [],
    whatsappAccounts: [],
    routingRules: [],
    templateMappings: [],
    deliveryEvents: [],
    messageTemplates: [],
    adminUsers: [],
    adminSessions: [],
    teamMemberships: [],
    matchScorers: [],
    teamInvitations: [],
    tournamentMembers: [],
    matchPlayers: [],
    tournamentPermissions: [],
    tournamentInvitations: [],
    tournamentAnnouncements: [],
    announcementApprovals: [],
    registrations: [],
    registrationRoster: {},
    tournamentRules: [],
    stages: [],
    fixtures: [],
    standings: [],
    innings: [],
    events: [],
    scoreLeases: {},
    scoreCommands: [],
    scoreEvents: [],
    officials: [],
    matchOfficials: [],
    notificationPrefs: {},
    notifications: [],
    outbox: [],
    statsSnapshots: {},
    graphicsPackages: [],
    overlayOutputs: [],
    matchThemes: {},
    themeHistory: [],
    pairingCodes: [],
    broadcastDevices: [],
    broadcastAudit: [],
    posts: [],
    comments: [],
    reactions: [],
    reports: [],
    products: [],
    orders: [],
    orderItems: [],
    entitlements: [],
    streams: [],
  };

  const store = {
    ...memorySocial(state),
    ...memoryCommunity(state),
    ...memoryTeams(state),
    ...memoryStories(state),
    __state: state,

    /* test fixtures */
    seedUser(user) {
      const row = {
        id: user.id || `u_${state.users.length + 1}`,
        name: 'User',
        email: `user${state.users.length + 1}@example.com`,
        password_hash: '',
        role: 'player',
        created_at: Date.now(),
        username: `user_${state.users.length + 1}`,
        avatar_url: '',
        bio: '',
        city: '',
        account_type: 'player',
        is_private: 0,
        suspended_at: null,
        deleted_at: null,
        phone_e164: null,
        onboarding_completed_at: null,
        terms_version: null,
        terms_accepted_at: null,
        ...user,
      };
      state.users.push(row);
      return row;
    },
    seedTeam(team) {
      const row = {
        id: `t_${state.teams.length + 1}`,
        name: 'Team',
        short_name: 'TEA',
        color: 0x0b6b3a,
        created_at: Date.now(),
        owner_user_id: null,
        ...team,
      };
      state.teams.push(row);
      return row;
    },
    seedPlayer(player) {
      const row = {
        id: `pl_${state.players.length + 1}`,
        name: 'Player',
        role: 'batter',
        team_id: null,
        ...player,
      };
      state.players.push(row);
      return row;
    },
    seedTournament(t) {
      const row = {
        id: `tr_${state.tournaments.length + 1}`,
        name: 'Tournament',
        city: 'Pune',
        ground: 'Ground',
        organiser_name: 'Organiser',
        organiser_number: '919999999999',
        organiser_email: 'organiser@example.com',
        start_date: null,
        end_date: null,
        category: 'OPEN',
        ball_type: 'Tennis',
        pitch_type: 'Turf',
        match_types: [],
        banner_url: '',
        logo_url: '',
        team_target: 0,
        needs_officials: false,
        rounds: [],
        groups: [],
        heroes: {},
        sponsors: [],
        created_by: null,
        owner_user_id: null,
        state: 'published',
        registration_state: 'closed',
        capacity: 0,
        rules_version: 1,
        created_at: Date.now(),
        ...t,
      };
      state.tournaments.push(row);
      return row;
    },
    /** Gives every player of a team their own account, as the entry rule needs. */
    registerTeamPlayers(teamId) {
      for (const player of state.players.filter((p) => p.team_id === teamId)) {
        if (state.teamMemberships.some((m) => m.player_id === player.id && m.state === 'active')) continue;
        const user = this.seedUser({ id: `u_${player.id}`, name: player.name, username: `u_${player.id}`.toLowerCase() });
        this.seedMembership({ id: `tm_${player.id}`, team_id: teamId, user_id: user.id, player_id: player.id });
      }
    },
    seedMembership(membership) {
      const row = {
        id: `tm_${state.teamMemberships.length + 1}`,
        user_id: null,
        player_id: null,
        role: 'player',
        state: 'active',
        invited_by: null,
        created_at: Date.now(),
        updated_at: Date.now(),
        left_at: null,
        ...membership,
      };
      state.teamMemberships.push(row);
      return row;
    },
    seedPackage(pkg) {
      const row = {
        id: `pkg_${state.graphicsPackages.length + 1}`,
        name: 'Package',
        version: '1.0.0',
        status: 'published',
        manifest: {},
        ...pkg,
      };
      state.graphicsPackages.push(row);
      return row;
    },
    seedInnings(innings) {
      state.innings.push({ number: 1, target: null, ...innings });
      return state.innings[state.innings.length - 1];
    },
    seedEvent(event) {
      state.events.push({
        runs_bat: 0,
        extra_runs: 0,
        extra_type: 'none',
        is_wicket: 0,
        wicket_type: null,
        voided_at: null,
        voided_by: null,
        ...event,
      });
      return state.events[state.events.length - 1];
    },
    seedMatch(match) {
      const row = {
        id: `m_${state.matches.length + 1}`,
        team_a_id: '',
        team_b_id: '',
        overs: 20,
        venue: 'Ground',
        tournament: 'ActiScore League',
        overlay_slug: '',
        overlay_name: '',
        status: 'setup',
        result_text: '',
        revision: 0,
        finalised_at: null,
        finalised_by: null,
        created_at: Date.now(),
        updated_at: Date.now(),
        created_by: null,
        ...match,
      };
      state.matches.push(row);
      return row;
    },

    /* health */
    async ping() {
      return true;
    },

    /* users */
    async findUserById(id) {
      return clone(state.users.find((u) => u.id === id)) || null;
    },
    async findUserByEmail(email) {
      const needle = String(email).toLowerCase();
      return clone(state.users.find((u) => String(u.email).toLowerCase() === needle)) || null;
    },
    async findUserByUsername(username) {
      const needle = String(username).toLowerCase();
      return (
        clone(state.users.find((u) => String(u.username || '').toLowerCase() === needle)) || null
      );
    },
    async updateUser(id, fields) {
      const index = state.users.findIndex((u) => u.id === id);
      if (index < 0) return null;
      state.users[index] = applyFields(state.users[index], fields, USER_FIELDS);
      return clone(state.users[index]);
    },
    async deleteAccount(id, timestamp) {
      const user = state.users.find((u) => u.id === id);
      Object.assign(user, deletedAccount(id), {
        password_hash: '!', phone_e164: null, phone_verified_at: null, avatar_url: '', cover_url: '', bio: '', city: '', is_private: 1,
        deleted_at: timestamp,
      });
      state.sessions = state.sessions.filter((s) => s.user_id !== id);
      const photos = state.pictures.filter((p) => p.owner_user_id === id && ['avatar', 'cover', 'story'].includes(p.kind)).map((p) => p.path);
      state.pictures = state.pictures.filter((p) => !photos.includes(p.path));
      return photos;
    },

    /* players */
    async findUserOfPlayer(playerId) {
      const link = state.teamMemberships.find((m) => m.player_id === playerId && m.state === 'active' && m.user_id);
      return link ? this.findUserById(link.user_id) : null;
    },
    async getPlayer(id) {
      return clone(state.players.find((p) => p.id === id)) || null;
    },
    async createPlayer(row) {
      const created = {
        id: row.id,
        name: row.name,
        role: row.role || 'batter',
        team_id: row.team_id ?? null,
        created_at: row.created_at,
      };
      state.players.push(clone(created));
      return clone(created);
    },

    /* teams */
    async listTeams() {
      return clone(
        [...state.teams].sort((a, b) => Number(b.created_at) - Number(a.created_at)),
      );
    },
    async listTeamsByOwner(userId) {
      return clone(state.teams.filter((t) => t.owner_user_id === userId));
    },
    async getTeam(id) {
      return clone(state.teams.find((t) => t.id === id)) || null;
    },
    async listPlayersByTeam(teamId) {
      return clone(
        state.players
          .filter((p) => p.team_id === teamId)
          .sort((a, b) => a.name.localeCompare(b.name)),
      );
    },
    async createTeam(team) {
      state.teams.push(clone(team));
      return clone(team);
    },
    async updateTeam(id, fields) {
      const index = state.teams.findIndex((t) => t.id === id);
      if (index < 0) return null;
      state.teams[index] = applyFields(state.teams[index], fields, TEAM_FIELDS);
      return clone(state.teams[index]);
    },
    async deleteTeam(id) {
      for (const player of state.players) {
        if (player.team_id === id) player.team_id = null;
      }
      const index = state.teams.findIndex((t) => t.id === id);
      if (index >= 0) state.teams.splice(index, 1);
      return true;
    },

    /* tournaments */
    async listTournaments(limit = 30, publicOnly = false) {
      return clone(
        [...state.tournaments]
          .filter((t) => !publicOnly || t.state !== 'draft')
          .sort((a, b) => Number(b.created_at) - Number(a.created_at))
          .slice(0, limit)
          .map((t) => ({
            ...t,
            match_count: state.matches.filter(
              (m) => String(m.tournament).toLowerCase() === String(t.name).toLowerCase(),
            ).length,
          })),
      );
    },
    async createTournament(row) {
      const full = {
        city: '',
        ground: '',
        organiser_name: '',
        organiser_number: '',
        organiser_email: '',
        start_date: null,
        end_date: null,
        category: 'OPEN',
        ball_type: 'Tennis',
        pitch_type: 'Turf',
        match_types: [],
        banner_url: '',
        logo_url: '',
        team_target: 0,
        capacity: 0,
        needs_officials: false,
        rounds: [],
        groups: [],
        heroes: {},
        sponsors: [],
        created_by: null,
        owner_user_id: row.created_by ?? null,
        state: 'draft',
        registration_state: 'closed',
        rules_version: 1,
        ...clone(row),
      };
      state.tournaments.push(full);
      return clone(full);
    },
    async getTournament(id) {
      return clone(state.tournaments.find((t) => t.id === id)) || null;
    },
    async updateTournament(id, fields) {
      const index = state.tournaments.findIndex((t) => t.id === id);
      if (index < 0) return null;
      state.tournaments[index] = applyFields(state.tournaments[index], fields, TOURNAMENT_FIELDS);
      return clone(state.tournaments[index]);
    },
    async deleteTournament(id) {
      const index = state.tournaments.findIndex((t) => t.id === id);
      if (index < 0) return false;
      state.tournaments.splice(index, 1);
      return true;
    },

    /* --------------------------- tournament collaboration (Phase 12) */
    async findActiveTournamentMember(tournamentId, userId) {
      return (
        clone(
          state.tournamentMembers.find(
            (m) =>
              m.tournament_id === tournamentId &&
              m.user_id === userId &&
              m.status === 'active',
          ),
        ) || null
      );
    },
    async getTournamentMember(id) {
      return clone(state.tournamentMembers.find((m) => m.id === id)) || null;
    },
    async listTournamentMembers(tournamentId) {
      return clone(
        state.tournamentMembers
          .filter((m) => m.tournament_id === tournamentId && m.status !== 'removed')
          .map((m) => {
            const user = state.users.find((u) => u.id === m.user_id);
            const team = state.teams.find((t) => t.id === m.team_id);
            return {
              ...m,
              user_name: user?.name || '',
              user_username: user?.username || '',
              user_avatar: user?.avatar_url || '',
              team_name: team?.name || '',
              team_short_name: team?.short_name || '',
            };
          })
          .sort((a, b) => Number(a.created_at) - Number(b.created_at)),
      );
    },
    async followTournament(tournamentId, userId, at) {
      state.tournamentFollows = state.tournamentFollows || [];
      const known = state.tournamentFollows.some(
        (f) => f.tournament_id === tournamentId && f.user_id === userId,
      );
      if (!known) state.tournamentFollows.push({ tournament_id: tournamentId, user_id: userId, created_at: at });
    },
    async unfollowTournament(tournamentId, userId) {
      state.tournamentFollows = (state.tournamentFollows || []).filter(
        (f) => !(f.tournament_id === tournamentId && f.user_id === userId),
      );
    },
    async tournamentFollowStats(ids, userId = null) {
      const counts = new Map();
      const mine = new Set();
      for (const f of state.tournamentFollows || []) {
        if (!(ids || []).includes(f.tournament_id)) continue;
        counts.set(f.tournament_id, (counts.get(f.tournament_id) || 0) + 1);
        if (userId && f.user_id === userId) mine.add(f.tournament_id);
      }
      return { counts, mine };
    },
    async listFollowedTournamentIds(userId) {
      return (state.tournamentFollows || []).filter((f) => f.user_id === userId).map((f) => f.tournament_id);
    },
    async countTournamentsByCreator(userId) {
      return state.tournaments.filter((t) => t.created_by === userId && t.state !== 'draft').length;
    },
    async listUserTournamentMemberTournamentIds(userId) {
      return state.tournamentMembers
        .filter((m) => m.user_id === userId && m.status === 'active')
        .map((m) => ({ tournament_id: m.tournament_id }));
    },
    async insertTournamentMember(row) {
      const exists = state.tournamentMembers.some(
        (m) =>
          m.tournament_id === row.tournament_id &&
          m.user_id === (row.user_id ?? null) &&
          m.status === 'active',
      );
      if (exists) return null;
      const full = {
        user_id: null,
        role: 'viewer',
        status: 'active',
        team_id: null,
        invited_by: null,
        updated_at: row.created_at,
        ...clone(row),
      };
      state.tournamentMembers.push(full);
      return clone(full);
    },
    async updateTournamentMember(id, fields) {
      const row = state.tournamentMembers.find((m) => m.id === id);
      if (!row) return null;
      if (fields.role !== undefined) row.role = fields.role;
      if (fields.status !== undefined) row.status = fields.status;
      if (fields.team_id !== undefined) row.team_id = fields.team_id;
      if (fields.updated_at !== undefined) row.updated_at = fields.updated_at;
      return clone(row);
    },
    async listTournamentMemberPermissions(memberIds) {
      return clone(
        state.tournamentPermissions.filter(
          (p) => (memberIds || []).includes(p.tournament_member_id) && p.granted,
        ),
      );
    },
    async replaceTournamentMemberPermissions(memberId, keys = [], timestamp) {
      state.tournamentPermissions = state.tournamentPermissions.filter(
        (p) => p.tournament_member_id !== memberId,
      );
      const unique = [...new Set((keys || []).map((k) => String(k)))];
      for (const key of unique) {
        state.tournamentPermissions.push({
          id: `tperm_${state.tournamentPermissions.length + 1}`,
          tournament_member_id: memberId,
          permission_key: key,
          granted: true,
          updated_at: timestamp,
        });
      }
      return unique;
    },
    async createTournamentInvitation(row) {
      const full = {
        invited_user_id: null,
        phone_e164: null,
        team_id: null,
        permissions: [],
        invited_by: null,
        accepted_by: null,
        accepted_at: null,
        revoked_at: null,
        ...clone(row),
      };
      state.tournamentInvitations.push(full);
      return clone(full);
    },
    async findTournamentInvitationByTokenHash(hash) {
      return clone(state.tournamentInvitations.find((i) => i.token_hash === hash)) || null;
    },
    async getTournamentInvitation(id) {
      return clone(state.tournamentInvitations.find((i) => i.id === id)) || null;
    },
    async listTournamentInvitations(tournamentId) {
      return clone(
        state.tournamentInvitations
          .filter((i) => i.tournament_id === tournamentId)
          .map((i) => {
            const user = state.users.find((u) => u.id === i.invited_user_id);
            return {
              ...i,
              invited_user_name: user?.name || '',
              invited_user_username: user?.username || '',
            };
          })
          .sort((a, b) => Number(b.created_at) - Number(a.created_at)),
      );
    },
    async revokeTournamentInvitation(id, tournamentId, timestamp) {
      const inv = state.tournamentInvitations.find(
        (i) =>
          i.id === id &&
          i.tournament_id === tournamentId &&
          !i.revoked_at &&
          !i.accepted_at,
      );
      if (!inv) return false;
      inv.revoked_at = timestamp;
      return true;
    },
    async acceptTournamentInvitation(invitationId, { memberId, userId, timestamp }) {
      const inv = state.tournamentInvitations.find(
        (i) =>
          i.id === invitationId &&
          !i.accepted_at &&
          !i.revoked_at &&
          Number(i.expires_at) > timestamp,
      );
      if (!inv) return null;
      inv.accepted_by = userId;
      inv.accepted_at = timestamp;
      const existing = state.tournamentMembers.find(
        (m) =>
          m.tournament_id === inv.tournament_id &&
          m.user_id === userId &&
          m.status === 'active',
      );
      if (existing) {
        return { invitation: clone(inv), membership: clone(existing), alreadyMember: true };
      }
      const membership = {
        id: memberId,
        tournament_id: inv.tournament_id,
        user_id: userId,
        role: inv.role,
        status: 'active',
        team_id: inv.team_id ?? null,
        invited_by: inv.invited_by ?? null,
        created_at: timestamp,
        updated_at: timestamp,
      };
      state.tournamentMembers.push(membership);
      for (const key of [...new Set(inv.permissions || [])]) {
        state.tournamentPermissions.push({
          id: `tperm_${state.tournamentPermissions.length + 1}`,
          tournament_member_id: memberId,
          permission_key: String(key),
          granted: true,
          updated_at: timestamp,
        });
      }
      return { invitation: clone(inv), membership: clone(membership), alreadyMember: false };
    },
    async createTournamentAnnouncement(row) {
      const full = {
        category: 'general',
        status: 'draft',
        pinned: false,
        image_url: '',
        attachment_url: '',
        scheduled_at: null,
        created_by: null,
        approved_by: null,
        published_at: null,
        rejection_reason: '',
        ...clone(row),
        updated_at: row.created_at,
      };
      state.tournamentAnnouncements.push(full);
      return clone(full);
    },
    async getTournamentAnnouncement(id) {
      return clone(state.tournamentAnnouncements.find((a) => a.id === id)) || null;
    },
    async listTournamentAnnouncements(tournamentId) {
      return clone(
        state.tournamentAnnouncements
          .filter((a) => a.tournament_id === tournamentId)
          .map((a) => {
            const creator = state.users.find((u) => u.id === a.created_by);
            const approver = state.users.find((u) => u.id === a.approved_by);
            return {
              ...a,
              creator_name: creator?.name || '',
              creator_username: creator?.username || '',
              approver_name: approver?.name || '',
            };
          })
          .sort(
            (a, b) =>
              Number(Boolean(b.pinned)) - Number(Boolean(a.pinned)) ||
              Number(b.published_at || b.created_at) - Number(a.published_at || a.created_at),
          ),
      );
    },
    async updateTournamentAnnouncement(id, fields) {
      const row = state.tournamentAnnouncements.find((a) => a.id === id);
      if (!row) return null;
      const map = {
        title: 'title',
        message: 'message',
        category: 'category',
        status: 'status',
        pinned: 'pinned',
        image_url: 'image_url',
        attachment_url: 'attachment_url',
        scheduled_at: 'scheduled_at',
        approved_by: 'approved_by',
        published_at: 'published_at',
        rejection_reason: 'rejection_reason',
        updated_at: 'updated_at',
      };
      for (const [key, value] of Object.entries(fields || {})) {
        if (!map[key] || value === undefined) continue;
        row[map[key]] = clone(value);
      }
      return clone(row);
    },
    async deleteTournamentAnnouncement(id) {
      const index = state.tournamentAnnouncements.findIndex((a) => a.id === id);
      if (index < 0) return false;
      state.tournamentAnnouncements.splice(index, 1);
      return true;
    },
    async insertAnnouncementApproval(row) {
      const full = {
        reviewer_id: null,
        rejection_reason: '',
        ...clone(row),
      };
      state.announcementApprovals.push(full);
      return clone(full);
    },
    async listAnnouncementApprovals(announcementId) {
      return clone(
        state.announcementApprovals
          .filter((a) => a.announcement_id === announcementId)
          .sort((a, b) => Number(b.reviewed_at) - Number(a.reviewed_at)),
      );
    },
    async replaceRegistrationRoster(registrationId, playerIds = [], timestamp) {
      if (!state.registrations.some((r) => r.id === registrationId)) return false;
      state.registrationRoster[registrationId] = [...playerIds];
      const reg = state.registrations.find((r) => r.id === registrationId);
      if (reg) Object.assign(reg, { updated_at: timestamp, follows_team: false });
      return true;
    },
    async listApprovedRegistrations(tournamentId) {
      return clone(
        state.registrations
          .filter((r) => r.tournament_id === tournamentId && r.status === 'approved')
          .map((r) => {
            const team = state.teams.find((t) => t.id === r.team_id);
            return {
              ...r,
              team_name: team?.name || '',
              team_short_name: team?.short_name || '',
              team_color: team?.color ?? 0,
            };
          }),
      );
    },
    async listRegistrationsForTeams(tournamentId, teamIds = []) {
      return clone(
        state.registrations
          .filter((r) => r.tournament_id === tournamentId && (teamIds || []).includes(r.team_id))
          .map((r) => {
            const team = state.teams.find((t) => t.id === r.team_id);
            return {
              ...r,
              team_name: team?.name || '',
              team_short_name: team?.short_name || '',
            };
          }),
      );
    },

    /* grounds */
    async insertGround(row) {
      if (await this.findGround(row.city_key, row.name_key)) return null;
      state.grounds.push(clone(row));
      return clone(row);
    },
    async findGround(cityKey, nameKey) {
      return clone(state.grounds.find((g) => g.city_key === cityKey && g.name_key === nameKey)) || null;
    },
    async searchGrounds({ cityKeys = [], words = [], limit = 60 }) {
      const here = (g) => (cityKeys.includes(g.city_key) ? 1 : 0);
      return clone(
        state.grounds
          .filter((g) => !g.hidden && words.every((w) => g.name_key.includes(w)))
          .filter((g) => !cityKeys.length || here(g) || words.length)
          .sort((a, b) => here(b) - here(a) || a.name.localeCompare(b.name))
          .slice(0, limit),
      );
    },

    async venueMatchCounts() {
      const counts = new Map();
      for (const m of state.matches) {
        if (!['live', 'completed'].includes(m.status) || !m.venue) continue;
        counts.set(m.venue, (counts.get(m.venue) || 0) + 1);
      }
      return [...counts].map(([venue, n]) => ({ venue, n }));
    },
    async hiddenGroundKeys() {
      return state.grounds.filter((g) => g.hidden).map((g) => `${g.city_key}|${g.name_key}`);
    },

    /* matches */
    async getMatch(id) {
      return clone(state.matches.find((m) => m.id === id)) || null;
    },

    /* sessions */
    async insertSession(row) {
      state.sessions.push(clone(row));
      return clone(row);
    },
    async findSessionByRefreshHash(hash) {
      return clone(state.sessions.find((s) => s.refresh_hash === hash)) || null;
    },
    async findSessionById(id) {
      return clone(state.sessions.find((s) => s.id === id)) || null;
    },
    async listSessionsByUser(userId) {
      return clone(
        state.sessions
          .filter((s) => s.user_id === userId)
          .sort((a, b) => Number(b.created_at) - Number(a.created_at)),
      );
    },
    async rotateSession(oldId, newRow, timestamp) {
      const old = state.sessions.find((s) => s.id === oldId);
      if (!old || old.revoked_at) return false;
      old.revoked_at = timestamp;
      old.revoked_reason = 'rotated';
      old.replaced_by = newRow.id;
      old.last_used_at = timestamp;
      state.sessions.push(clone(newRow));
      return true;
    },
    async replaceLostSession(oldId, lostId, newRow, timestamp) {
      const lost = state.sessions.find((s) => s.id === lostId);
      if (!lost || lost.revoked_at) return false;
      lost.revoked_at = timestamp;
      lost.revoked_reason = 'superseded';
      state.sessions.find((s) => s.id === oldId).replaced_by = newRow.id;
      state.sessions.push(clone(newRow));
      return true;
    },
    async revokeSessionById(id, userId, reason, timestamp) {
      const row = state.sessions.find(
        (s) => s.id === id && s.user_id === userId && !s.revoked_at,
      );
      if (!row) return false;
      row.revoked_at = timestamp;
      row.revoked_reason = reason;
      return true;
    },
    async revokeFamily(familyId, reason, timestamp) {
      let count = 0;
      for (const row of state.sessions) {
        if (row.family_id === familyId && !row.revoked_at) {
          row.revoked_at = timestamp;
          row.revoked_reason = reason;
          count += 1;
        }
      }
      return count;
    },
    async revokeAllForUser(userId, reason, timestamp) {
      let count = 0;
      for (const row of state.sessions) {
        if (row.user_id === userId && !row.revoked_at) {
          row.revoked_at = timestamp;
          row.revoked_reason = reason;
          count += 1;
        }
      }
      return count;
    },

    /* idempotency */
    async getIdempotency(scope, key, nowMs) {
      const row = state.idempotency.find(
        (r) => r.scope === scope && r.key === key && r.expires_at > nowMs,
      );
      return clone(row) || null;
    },
    async insertIdempotency(record) {
      if (state.idempotency.some((r) => r.scope === record.scope && r.key === record.key)) {
        return false;
      }
      state.idempotency.push(clone(record));
      return true;
    },

    /* audit */
    async insertAudit(row) {
      state.audits.push(clone(row));
      return clone(row);
    },
    async listAuditLogs(limit = 100) {
      return clone([...state.audits].sort((a, b) => b.created_at - a.created_at).slice(0, limit));
    },

    /* ------------------------------------------- Phase 2: OTP + users */
    async findUserByPhone(phone) {
      return clone(state.users.find((u) => u.phone_e164 === phone)) || null;
    },
    async createPhoneUser(row) {
      if (state.users.some((u) => u.email === row.email || u.phone_e164 === row.phone_e164)) {
        throw new Error('duplicate phone user');
      }
      const full = {
        id: row.id,
        name: row.name,
        email: row.email,
        password_hash: row.password_hash,
        role: row.role || 'player',
        created_at: row.created_at,
        username: row.username,
        avatar_url: '',
        bio: '',
        city: '',
        account_type: 'player',
        is_private: 0,
        suspended_at: null,
        deleted_at: null,
        phone_e164: row.phone_e164,
        phone_verified_at: row.phone_verified_at ?? row.created_at,
        onboarding_completed_at: null,
        terms_version: null,
        terms_accepted_at: null,
      };
      state.users.push(full);
      return clone(full);
    },
    async verifyUserPhone(id, timestamp) {
      const user = state.users.find((u) => u.id === id);
      if (!user) return null;
      if (!user.phone_verified_at) user.phone_verified_at = timestamp;
      return clone(user);
    },
    async countOtpChallengesByPhoneSince(phone, since) {
      return state.otpChallenges.filter((c) => c.phone_e164 === phone && c.created_at >= since).length;
    },
    async countOtpChallengesByIpSince(ipHash, since) {
      return state.otpChallenges.filter((c) => c.request_ip_hash === ipHash && c.created_at >= since).length;
    },
    async findOldestOtpChallengeByPhoneSince(phone, since) {
      const rows = state.otpChallenges
        .filter((c) => c.phone_e164 === phone && c.created_at >= since)
        .sort((a, b) => a.created_at - b.created_at);
      return clone(rows[0]) || null;
    },
    async findLatestOtpChallengeByPhone(phone) {
      const rows = state.otpChallenges.filter((c) => c.phone_e164 === phone).sort((a, b) => b.created_at - a.created_at);
      return clone(rows[0]) || null;
    },
    async findLatestActiveOtpChallenge(phone, timestamp) {
      const rows = state.otpChallenges
        .filter(
          (c) =>
            c.phone_e164 === phone &&
            !c.consumed_at &&
            !c.superseded_at &&
            c.expires_at > timestamp &&
            c.attempts < c.max_attempts,
        )
        .sort((a, b) => b.created_at - a.created_at);
      return clone(rows[0]) || null;
    },
    async supersedeOtpChallenges(phone, timestamp) {
      let count = 0;
      for (const c of state.otpChallenges) {
        if (c.phone_e164 === phone && !c.consumed_at && !c.superseded_at) {
          c.superseded_at = timestamp;
          count += 1;
        }
      }
      return count;
    },
    async insertOtpChallenge(row) {
      const full = {
        purpose: 'login',
        provider_account_id: null,
        attempts: 0,
        max_attempts: 5,
        consumed_at: null,
        superseded_at: null,
        request_ip_hash: '',
        delivery_status: 'pending',
        ...row,
      };
      state.otpChallenges.push(clone(full));
      return clone(full);
    },
    async getOtpChallenge(id) {
      return clone(state.otpChallenges.find((c) => c.id === id)) || null;
    },
    async incrementOtpAttempts(id, timestamp) {
      const c = state.otpChallenges.find((x) => x.id === id);
      if (
        !c ||
        c.consumed_at ||
        c.superseded_at ||
        c.expires_at <= timestamp ||
        c.attempts >= c.max_attempts
      ) {
        return null;
      }
      c.attempts += 1;
      return clone(c);
    },
    async consumeOtpChallenge(id, timestamp) {
      const c = state.otpChallenges.find((x) => x.id === id);
      if (!c || c.consumed_at || c.superseded_at || c.expires_at <= timestamp) return false;
      c.consumed_at = timestamp;
      c.delivery_status = 'verified';
      return true;
    },
    async expireOtpChallenge(id, timestamp, deliveryStatus = 'failed') {
      const c = state.otpChallenges.find((x) => x.id === id);
      if (!c) return;
      if (!c.superseded_at) c.superseded_at = timestamp;
      c.delivery_status = deliveryStatus;
    },
    async setOtpDeliveryStatus(id, status, providerAccountId = null) {
      const c = state.otpChallenges.find((x) => x.id === id);
      if (!c) return;
      c.delivery_status = status;
      if (providerAccountId) c.provider_account_id = providerAccountId;
    },

    /* ------------------------------------------- Phase 2: app settings */
    async getSetting(key) {
      return state.settings[key] === undefined ? null : clone(state.settings[key]);
    },
    async setSetting(key, value) {
      state.settings[key] = clone(value ?? {});
      return { key, value: clone(state.settings[key]) };
    },

    /* ------------------------------------------- Phase 2: job queue */
    async insertJob(row) {
      if (row.idempotency_key) {
        const existing = state.jobs.find((j) => j.idempotency_key === row.idempotency_key);
        if (existing) return { job: clone(existing), inserted: false };
      }
      const full = {
        status: 'queued',
        attempts: 0,
        provider_account_id: null,
        provider_message_id: null,
        locked_by: null,
        locked_at: null,
        lease_until: null,
        error: null,
        accepted_at: null,
        delivered_at: null,
        updated_at: row.created_at,
        ...row,
      };
      state.jobs.push(clone(full));
      return { job: clone(full), inserted: true };
    },
    async getJob(id) {
      return clone(state.jobs.find((j) => j.id === id)) || null;
    },
    async getJobByIdempotency(key) {
      return clone(state.jobs.find((j) => j.idempotency_key === key)) || null;
    },
    async getJobByChallenge(challengeId) {
      const rows = state.jobs.filter((j) => j.challenge_id === challengeId).sort((a, b) => b.created_at - a.created_at);
      return clone(rows[0]) || null;
    },
    async requeueExpiredLeases(timestamp) {
      let count = 0;
      for (const j of state.jobs) {
        if (j.status === 'claimed' && j.lease_until != null && j.lease_until < timestamp) {
          const exhausted = j.category === 'AUTH_OTP' || j.attempts >= j.max_attempts;
          j.status = exhausted ? 'failed' : 'queued';
          j.error = j.error || 'worker lease expired';
          if (exhausted) j.payload_enc = null;
          j.available_at = timestamp;
          j.locked_by = null;
          j.locked_at = null;
          j.lease_until = null;
          j.updated_at = timestamp;
          count += 1;
        }
      }
      return count;
    },
    async claimDueJobs({ workerId, timestamp, leaseMs = 60_000, limit = 10, categories = null, ids = null, exclude = null }) {
      const due = state.jobs
        .filter(
          (j) =>
            j.status === 'queued' &&
            j.available_at <= timestamp &&
            (!categories || categories.includes(j.category)) &&
            (!ids || ids.includes(j.id)) &&
            (!exclude || !exclude.includes(j.category)),
        )
        .sort((a, b) => a.priority - b.priority || a.available_at - b.available_at)
        .slice(0, limit);
      for (const j of due) {
        j.status = 'claimed';
        j.locked_by = workerId;
        j.locked_at = timestamp;
        j.lease_until = timestamp + leaseMs;
        j.attempts += 1;
        j.updated_at = timestamp;
      }
      return clone(due);
    },
    async markJobAccepted(id, { providerMessageId, providerAccountId = null, timestamp }) {
      const j = state.jobs.find((x) => x.id === id);
      if (!j) return null;
      Object.assign(j, {
        status: 'accepted',
        provider_message_id: providerMessageId,
        provider_account_id: providerAccountId ?? j.provider_account_id,
        accepted_at: timestamp,
        updated_at: timestamp,
        payload_enc: null,
        error: null,
        locked_by: null,
        locked_at: null,
        lease_until: null,
      });
      return clone(j);
    },
    async markJobFailed(id, { status = 'failed', error = null, availableAt = null, clearPayload = false, timestamp }) {
      const j = state.jobs.find((x) => x.id === id);
      if (!j) return null;
      if (availableAt != null) {
        Object.assign(j, { status: 'queued', available_at: availableAt, error, updated_at: timestamp, locked_by: null, locked_at: null, lease_until: null });
      } else {
        j.status = status;
        j.error = error;
        j.updated_at = timestamp;
        if (clearPayload) j.payload_enc = null;
        j.locked_by = null;
        j.locked_at = null;
        j.lease_until = null;
      }
      return clone(j);
    },
    async recordJobAttempt(row) {
      state.jobAttempts.push(clone(row));
      return clone(row);
    },
    async retryJob(id, timestamp) {
      const j = state.jobs.find((x) => x.id === id);
      if (!j || j.category === 'AUTH_OTP' || !['failed', 'dead_letter', 'unknown'].includes(j.status)) return null;
      Object.assign(j, { status: 'queued', available_at: timestamp, locked_by: null, locked_at: null, lease_until: null, error: null, updated_at: timestamp });
      return clone(j);
    },
    async listJobs({ limit = 50, status = null } = {}) {
      return clone(
        [...state.jobs]
          .filter((j) => !status || j.status === status)
          .sort((a, b) => b.created_at - a.created_at)
          .slice(0, limit),
      );
    },
    async updateJobDeliveryStatus(providerMessageId, status, timestamp) {
      const j = state.jobs.find(
        (x) => x.provider_message_id === providerMessageId && ['accepted', 'delivered', 'read'].includes(x.status),
      );
      if (!j) return null;
      j.status = status;
      if (status === 'delivered' && !j.delivered_at) j.delivered_at = timestamp;
      j.updated_at = timestamp;
      return clone(j);
    },

    /* ------------------------------------------- Phase 2: WhatsApp config */
    async listWhatsAppAccounts() {
      return clone(state.whatsappAccounts);
    },
    async getWhatsAppAccount(id) {
      return clone(state.whatsappAccounts.find((a) => a.id === id)) || null;
    },
    async upsertWhatsAppAccount(row) {
      const index = state.whatsappAccounts.findIndex((a) => a.id === row.id);
      if (index >= 0) {
        const merged = { ...state.whatsappAccounts[index], ...clone(row) };
        if (!row.config_enc) merged.config_enc = state.whatsappAccounts[index].config_enc;
        state.whatsappAccounts[index] = merged;
        return clone(merged);
      }
      state.whatsappAccounts.push(clone(row));
      return clone(row);
    },
    async deleteWhatsAppAccount(id) {
      const index = state.whatsappAccounts.findIndex((a) => a.id === id);
      if (index < 0) return false;
      state.whatsappAccounts.splice(index, 1);
      for (const r of state.routingRules) {
        if (r.provider_account_id === id) r.provider_account_id = null;
      }
      return true;
    },
    async updateWhatsAppAccountHealth(id, { lastHealthAt, lastError = null, timestamp }) {
      const a = state.whatsappAccounts.find((x) => x.id === id);
      if (!a) return;
      a.last_health_at = lastHealthAt;
      a.last_error = lastError;
      a.updated_at = timestamp;
    },
    async listRoutingRules() {
      return clone([...state.routingRules].sort((a, b) => a.category.localeCompare(b.category)));
    },
    async getRoutingRule(category) {
      return clone(state.routingRules.find((r) => r.category === category)) || null;
    },
    async upsertRoutingRule(row) {
      const index = state.routingRules.findIndex((r) => r.category === row.category);
      const enabled = row.enabled === false || Number(row.enabled) === 0 ? 0 : 1;
      if (index >= 0) {
        const existing = state.routingRules[index];
        const merged = {
          ...existing,
          provider_account_id: row.provider_account_id ?? null,
          template_key: row.template_key || '',
          enabled,
          version: Number(existing.version || 1) + 1,
          updated_at: row.updated_at,
        };
        state.routingRules[index] = merged;
        return clone(merged);
      }
      const created = {
        category: row.category,
        provider_account_id: row.provider_account_id ?? null,
        template_key: row.template_key || '',
        enabled,
        version: 1,
        updated_at: row.updated_at,
      };
      state.routingRules.push(created);
      return clone(created);
    },
    async getTemplateMapping(templateKey, provider) {
      return clone(state.templateMappings.find((m) => m.template_key === templateKey && m.provider === provider)) || null;
    },
    async listTemplateMappings() {
      return clone(state.templateMappings);
    },
    async upsertTemplateMapping(row) {
      const index = state.templateMappings.findIndex((m) => m.template_key === row.template_key && m.provider === row.provider);
      const full = {
        language: 'en',
        components: [],
        status: 'draft',
        ...row,
      };
      if (index >= 0) state.templateMappings[index] = clone(full);
      else state.templateMappings.push(clone(full));
      return clone(full);
    },
    async deleteTemplateMapping(id) {
      const index = state.templateMappings.findIndex((m) => m.id === id);
      if (index < 0) return false;
      state.templateMappings.splice(index, 1);
      return true;
    },
    async listMessageTemplates() {
      return clone(state.messageTemplates);
    },
    async upsertMessageTemplate(row) {
      const index = state.messageTemplates.findIndex((t) => t.template_key === row.template_key);
      if (index >= 0) {
        const existing = state.messageTemplates[index];
        const merged = { ...existing, ...clone(row), version: Number(existing.version || 1) + 1 };
        state.messageTemplates[index] = merged;
        return clone(merged);
      }
      const created = {
        enabled: 1,
        category: 'CUSTOM',
        description: '',
        version: 1,
        ...clone(row),
      };
      state.messageTemplates.push(created);
      return clone(created);
    },
    async deleteMessageTemplate(key) {
      const index = state.messageTemplates.findIndex((t) => t.template_key === key);
      if (index < 0) return false;
      state.messageTemplates.splice(index, 1);
      return true;
    },
    async insertDeliveryEvent(row) {
      const duplicate = state.deliveryEvents.some(
        (e) =>
          e.provider === row.provider &&
          e.provider_message_id === row.provider_message_id &&
          e.event === row.event &&
          e.occurred_at === row.occurred_at,
      );
      if (duplicate) return false;
      state.deliveryEvents.push(clone(row));
      return true;
    },
    async listDeliveryEvents(limit = 100) {
      return clone([...state.deliveryEvents].sort((a, b) => b.occurred_at - a.occurred_at).slice(0, limit));
    },

    /* ------------------------------------------- Phase 2: admin auth */
    async findAdminByUsername(username) {
      const needle = String(username).toLowerCase();
      return clone(state.adminUsers.find((a) => a.username.toLowerCase() === needle)) || null;
    },
    async findAdminById(id) {
      return clone(state.adminUsers.find((a) => a.id === id)) || null;
    },
    async createAdmin(row) {
      const full = { role: 'admin', totp_secret_enc: '', mfa_enabled: 1, disabled_at: null, last_login_at: null, ...row };
      state.adminUsers.push(clone(full));
      return clone(full);
    },
    async updateAdminLogin(id, timestamp) {
      const a = state.adminUsers.find((x) => x.id === id);
      if (!a) return null;
      a.last_login_at = timestamp;
      return clone(a);
    },
    async insertAdminSession(row) {
      const full = { revoked_at: null, ...row };
      state.adminSessions.push(clone(full));
      return clone(full);
    },
    async findAdminSessionByTokenHash(hash) {
      return clone(state.adminSessions.find((s) => s.token_hash === hash)) || null;
    },
    async revokeAdminSessionById(id, adminUserId, timestamp) {
      const s = state.adminSessions.find((x) => x.id === id && x.admin_user_id === adminUserId && !x.revoked_at);
      if (!s) return false;
      s.revoked_at = timestamp;
      return true;
    },
    async revokeAllAdminSessions(adminUserId, timestamp) {
      let count = 0;
      for (const s of state.adminSessions) {
        if (s.admin_user_id === adminUserId && !s.revoked_at) {
          s.revoked_at = timestamp;
          count += 1;
        }
      }
      return count;
    },

    /* ------------------------------------------- Phase 4: team membership */
    async insertTeamMembership(row) {
      const full = {
        user_id: null,
        player_id: null,
        role: 'player',
        state: 'active',
        invited_by: null,
        updated_at: row.created_at,
        left_at: null,
        ...clone(row),
      };
      state.teamMemberships.push(full);
      return clone(full);
    },
    async findActiveTeamMembership(teamId, userId) {
      return (
        clone(
          state.teamMemberships.find(
            (m) => m.team_id === teamId && m.user_id === userId && m.state === 'active',
          ),
        ) || null
      );
    },
    async getTeamMembership(id) {
      return clone(state.teamMemberships.find((m) => m.id === id)) || null;
    },
    async listTeamMemberships(teamId) {
      return clone(
        state.teamMemberships
          .filter((m) => m.team_id === teamId && m.state !== 'left')
          .map((m) => {
            const user = state.users.find((u) => u.id === m.user_id);
            return {
              ...m,
              user_name: user?.name || '',
              user_username: user?.username || '',
              user_avatar: user?.avatar_url || '',
            };
          }),
      );
    },
    async listUserTeamMemberships(userId) {
      return clone(
        state.teamMemberships
          .filter((m) => m.user_id === userId && m.state === 'active')
          .sort((a, b) => b.created_at - a.created_at),
      );
    },
    async updateTeamMembership(id, fields) {
      const row = state.teamMemberships.find((m) => m.id === id);
      if (!row) return null;
      if (fields.role !== undefined) row.role = fields.role;
      if (fields.state !== undefined) row.state = fields.state;
      if (fields.left_at !== undefined) row.left_at = fields.left_at;
      if (fields.updated_at !== undefined) row.updated_at = fields.updated_at;
      return clone(row);
    },
    async createTeamInvitation(row) {
      const full = { phone_e164: null, player_id: null, registration_id: null, role: 'player', invited_by: null, accepted_by: null, accepted_at: null, revoked_at: null, ...clone(row) };
      state.teamInvitations.push(full);
      return clone(full);
    },
    async findInvitationByTokenHash(hash) {
      return clone(state.teamInvitations.find((i) => i.token_hash === hash)) || null;
    },
    async getTeamInvitation(id) {
      return clone(state.teamInvitations.find((i) => i.id === id)) || null;
    },
    async listTeamInvitations(teamId) {
      return clone(state.teamInvitations.filter((i) => i.team_id === teamId && !i.player_id));
    },
    async listPlayerInvitations(registrationId, playerIds, validUntil) {
      return clone(
        state.teamInvitations.filter(
          (i) =>
            i.registration_id === registrationId &&
            playerIds.includes(i.player_id) &&
            !i.accepted_at &&
            !i.revoked_at &&
            i.expires_at > validUntil,
        ),
      );
    },
    async linkTeamPlayer({ teamId, playerId, userId, membershipId, role = 'player', timestamp }) {
      if (!state.players.some((p) => p.id === playerId && p.team_id === teamId)) return { error: 'PLAYER_NOT_FOUND' };
      const active = state.teamMemberships.filter((m) => m.state === 'active' && m.user_id);
      const holder = active.find((m) => m.player_id === playerId);
      if (holder && holder.team_id === teamId) {
        return holder.user_id === userId
          ? { membership: clone(holder), alreadyMember: true }
          : { error: 'PLAYER_ALREADY_LINKED' };
      }
      if (holder) holder.player_id = null;
      const mine = active.find((m) => m.team_id === teamId && m.user_id === userId);
      if (mine) {
        if (mine.player_id) return { error: 'ACCOUNT_ALREADY_LINKED', membership: clone(mine) };
        mine.player_id = playerId;
        return { membership: clone(mine), alreadyMember: true };
      }
      const membership = await this.insertTeamMembership({
        id: membershipId, team_id: teamId, user_id: userId, player_id: playerId, role, created_at: timestamp,
      });
      return { membership, alreadyMember: false };
    },
    async updatePlayer(id, fields) {
      const row = state.players.find((p) => p.id === id);
      if (row) Object.assign(row, fields);
      return clone(row) || null;
    },
    async removePlayerFromTeam(teamId, playerId, timestamp) {
      const team = state.teams.find((t) => t.id === teamId);
      if (team?.captain_player_id === playerId) team.captain_player_id = null;
      for (const r of state.registrations) {
        if (!r.follows_team || state.tournaments.find((t) => t.id === r.tournament_id)?.state === 'completed') continue;
        state.registrationRoster[r.id] = (state.registrationRoster[r.id] || []).filter((id) => id !== playerId);
      }
      for (const m of state.teamMemberships) {
        if (m.team_id !== teamId || m.player_id !== playerId || m.state !== 'active') continue;
        if (m.role === 'player') Object.assign(m, { state: 'removed', left_at: timestamp });
        m.player_id = null;
      }
      const played = (state.matchPlayers || []).some((p) => p.player_id === playerId);
      const index = state.players.findIndex((p) => p.id === playerId);
      if (played) state.players[index].team_id = null;
      else state.players.splice(index, 1);
    },
    async teamInUse(id) {
      return (
        state.matches.some((m) => m.team_a_id === id || m.team_b_id === id) ||
        state.registrations.some((r) => r.team_id === id && ['submitted', 'approved', 'waitlisted'].includes(r.status))
      );
    },
    async listActiveRegistrationsOfPlayer(playerId) {
      const out = [];
      for (const r of state.registrations) {
        if (!['submitted', 'approved', 'waitlisted'].includes(r.status)) continue;
        if (!(await this.listRegistrationRoster(r.id)).some((x) => x.player_id === playerId)) continue;
        out.push({ ...clone(r), tournament_name: state.tournaments.find((t) => t.id === r.tournament_id)?.name });
      }
      return out;
    },
    async listPlayersInOtherTeams(tournamentId, teamId, userIds) {
      const out = [];
      for (const r of state.registrations) {
        if (r.tournament_id !== tournamentId || r.team_id === teamId) continue;
        if (!['submitted', 'approved', 'waitlisted'].includes(r.status)) continue;
        for (const p of await this.listRegistrationRoster(r.id)) {
          if (!userIds.includes(p.linked_user_id)) continue;
          out.push({
            user_id: p.linked_user_id,
            name: state.users.find((u) => u.id === p.linked_user_id)?.name,
            team_name: state.teams.find((t) => t.id === r.team_id)?.name,
          });
        }
      }
      return out;
    },
    async listPlayerLinks(teamId, playerIds) {
      return clone(
        state.teamMemberships.filter(
          (m) => m.team_id === teamId && m.state === 'active' && m.user_id && playerIds.includes(m.player_id),
        ),
      );
    },
    async revokePlayerInvitations(teamId, playerId, timestamp) {
      for (const inv of state.teamInvitations) {
        if (inv.team_id === teamId && inv.player_id === playerId && !inv.registration_id && !inv.accepted_at && !inv.revoked_at) {
          inv.revoked_at = timestamp;
        }
      }
    },
    async revokeTeamInvitation(id, teamId, timestamp) {
      const inv = state.teamInvitations.find(
        (i) => i.id === id && i.team_id === teamId && !i.revoked_at && !i.accepted_at,
      );
      if (!inv) return false;
      inv.revoked_at = timestamp;
      return true;
    },
    async acceptTeamInvitation(invitationId, { membershipId, userId, timestamp }) {
      const inv = state.teamInvitations.find(
        (i) => i.id === invitationId && !i.accepted_at && !i.revoked_at && i.expires_at > timestamp,
      );
      if (!inv) return null;
      if (inv.player_id) {
        const linked = await this.linkTeamPlayer({
          teamId: inv.team_id, playerId: inv.player_id, userId, membershipId, role: inv.role, timestamp,
        });
        if (linked.error) return linked;
        inv.accepted_by = userId;
        inv.accepted_at = timestamp;
        return { invitation: clone(inv), ...linked };
      }
      inv.accepted_by = userId;
      inv.accepted_at = timestamp;
      const existing = state.teamMemberships.find(
        (m) => m.team_id === inv.team_id && m.user_id === userId && m.state === 'active',
      );
      if (existing) return { invitation: clone(inv), membership: clone(existing), alreadyMember: true };
      const membership = {
        id: membershipId,
        team_id: inv.team_id,
        user_id: userId,
        player_id: null,
        role: inv.role,
        state: 'active',
        invited_by: inv.invited_by ?? null,
        created_at: timestamp,
        updated_at: timestamp,
        left_at: null,
      };
      state.teamMemberships.push(membership);
      return { invitation: clone(inv), membership: clone(membership), alreadyMember: false };
    },

    /* ------------------------------------------- Phase 5: registrations */
    async getPlayersByIds(ids) {
      return clone(state.players.filter((p) => (ids || []).includes(p.id)));
    },
    async createTournamentRegistration(row, playerIds = []) {
      const duplicate = state.registrations.some(
        (r) =>
          r.tournament_id === row.tournament_id &&
          r.team_id === row.team_id &&
          ['submitted', 'approved', 'waitlisted'].includes(r.status),
      );
      if (duplicate) {
        const err = new Error('Team already has an active registration');
        err.code = 'ALREADY_REGISTERED';
        throw err;
      }
      const full = {
        submitted_by: row.submitted_by ?? null,
        status: 'submitted',
        fee_status: 'unpaid',
        note: '',
        reviewed_by: null,
        reviewed_at: null,
        updated_at: row.created_at,
        players_required: false,
        wait_reason: '',
        completed_at: null,
        ...clone(row),
      };
      state.registrations.push(full);
      state.registrationRoster[row.id] = [...playerIds];
      return clone(full);
    },
    async getTournamentRegistration(id) {
      return clone(state.registrations.find((r) => r.id === id)) || null;
    },
    async findActiveTournamentRegistration(tournamentId, teamId) {
      return (
        clone(
          state.registrations.find(
            (r) =>
              r.tournament_id === tournamentId &&
              r.team_id === teamId &&
              ['submitted', 'approved', 'waitlisted'].includes(r.status),
          ),
        ) || null
      );
    },
    async listTournamentRegistrations(tournamentId) {
      return clone(
        state.registrations
          .filter((r) => r.tournament_id === tournamentId)
          .map((r) => {
            const team = state.teams.find((t) => t.id === r.team_id);
            return { ...r, team_name: team?.name || '', team_short_name: team?.short_name || '' };
          }),
      );
    },
    async listRegistrationRoster(registrationId) {
      const ids = state.registrationRoster[registrationId] || [];
      return ids
        .map((playerId, index) => {
          const p = state.players.find((x) => x.id === playerId);
          if (!p) return null;
          const link = state.teamMemberships.find(
            (m) => m.player_id === p.id && m.team_id === p.team_id && m.state === 'active' && m.user_id,
          );
          const user = link && state.users.find((u) => u.id === link.user_id);
          return {
            player_id: p.id,
            batting_order: index + 1,
            name: p.name,
            role: p.role,
            linked_user_id: link?.user_id ?? null,
            linked_username: user?.username ?? null,
          };
        })
        .filter(Boolean);
    },
    async countApprovedRegistrations(tournamentId) {
      return state.registrations.filter(
        (r) => r.tournament_id === tournamentId && r.status === 'approved',
      ).length;
    },
    async countSubmittedRegistrations(tournamentId) {
      return state.registrations.filter(
        (r) => r.tournament_id === tournamentId && r.status === 'submitted',
      ).length;
    },
    async moveRegistration(id, { fromStatus, fromReason, status, waitReason, completedAt = null, timestamp }) {
      const row = state.registrations.find(
        (r) => r.id === id && r.status === fromStatus && r.wait_reason === fromReason,
      );
      if (!row) return null;
      Object.assign(row, { status, wait_reason: waitReason, completed_at: completedAt, updated_at: timestamp });
      return clone(row);
    },
    async listFullWaitlist(tournamentId) {
      return clone(
        state.registrations
          .filter((r) => r.tournament_id === tournamentId && r.status === 'waitlisted' && r.wait_reason === 'full')
          .sort((a, b) => a.completed_at - b.completed_at || a.id.localeCompare(b.id)),
      );
    },
    async listTournamentsWithFullWaitlist() {
      return [
        ...new Set(
          state.registrations
            .filter((r) => r.status === 'waitlisted' && r.wait_reason === 'full')
            .map((r) => r.tournament_id),
        ),
      ];
    },
    async listOpenPlayerRegistrations(teamId) {
      return clone(
        state.registrations.filter(
          (r) => r.team_id === teamId && r.players_required && ['submitted', 'waitlisted'].includes(r.status),
        ),
      );
    },
    async listWaitingWithDeadline(before) {
      return clone(
        state.registrations.filter((r) => {
          const t = state.tournaments.find((x) => x.id === r.tournament_id);
          return (
            r.status === 'waitlisted' &&
            r.wait_reason === 'players' &&
            t?.registration_closes_at != null &&
            t.registration_closes_at <= before &&
            ['published', 'in_progress'].includes(t.state)
          );
        }),
      );
    },
    async listReadyWaitingRegistrations() {
      const out = [];
      for (const r of state.registrations) {
        if (r.status !== 'waitlisted' || r.wait_reason !== 'players') continue;
        const roster = await this.listRegistrationRoster(r.id);
        if (roster.every((p) => p.linked_user_id)) out.push(clone(r));
      }
      return out;
    },
    async closeDueRegistrations(timestamp) {
      let count = 0;
      for (const t of state.tournaments) {
        if (t.registration_state !== 'open' || t.registration_closes_at == null) continue;
        if (t.registration_closes_at > timestamp) continue;
        t.registration_state = 'closed';
        count += 1;
      }
      return count;
    },
    async setRegistrationStatus(
      id,
      { status, feeStatus = null, note = null, reviewedBy = null, waitReason = null, timestamp },
    ) {
      const row = state.registrations.find((r) => r.id === id);
      if (!row) return null;
      row.status = status;
      if (feeStatus !== null) row.fee_status = feeStatus;
      if (note !== null) row.note = note;
      if (waitReason !== null) row.wait_reason = waitReason;
      if (reviewedBy !== null) {
        row.reviewed_by = reviewedBy;
        row.reviewed_at = timestamp;
      }
      row.updated_at = timestamp;
      return clone(row);
    },
    async approveTournamentRegistration(tournamentId, registrationId, { reviewerId, timestamp }) {
      const tournament = state.tournaments.find((t) => t.id === tournamentId);
      if (!tournament) return { error: 'TOURNAMENT_NOT_FOUND' };
      const reg = state.registrations.find(
        (r) => r.id === registrationId && r.tournament_id === tournamentId,
      );
      if (!reg) return { error: 'REGISTRATION_NOT_FOUND' };
      if (!['submitted', 'waitlisted'].includes(reg.status)) {
        return { error: 'NOT_REVIEWABLE', registration: clone(reg) };
      }
      if (reg.players_required) {
        const missing = (await this.listRegistrationRoster(reg.id)).filter((p) => !p.linked_user_id);
        if (missing.length) return { error: 'PLAYERS_PENDING', missing };
      }
      const cap = Number(tournament.capacity || 0) || Number(tournament.team_target || 0) || 0;
      const approved = state.registrations.filter(
        (r) => r.tournament_id === tournamentId && r.status === 'approved',
      ).length;
      if (cap > 0 && approved >= cap) return { full: true, capacity: cap, approved };
      reg.status = 'approved';
      reg.wait_reason = '';
      reg.reviewed_by = reviewerId;
      reg.reviewed_at = timestamp;
      reg.updated_at = timestamp;
      return { registration: clone(reg), capacity: cap, approved: approved + 1 };
    },
    async listApprovedTeamIds(tournamentId) {
      return state.registrations
        .filter((r) => r.tournament_id === tournamentId && r.status === 'approved')
        .sort((a, b) => a.created_at - b.created_at)
        .map((r) => r.team_id);
    },

    /* ------------------------------------------- Phase 6: fixtures */
    async listTeamsByIds(ids) {
      return clone(state.teams.filter((t) => (ids || []).includes(t.id)));
    },
    async getTournamentRules(tournamentId) {
      return clone(state.tournamentRules.find((r) => r.tournament_id === tournamentId)) || null;
    },
    async upsertTournamentRules(row, expectedVersion) {
      const index = state.tournamentRules.findIndex((r) => r.tournament_id === row.tournament_id);
      if (index >= 0) {
        const existing = state.tournamentRules[index];
        if (Number(existing.version) !== expectedVersion) return null;
        const merged = { ...existing, ...clone(row), version: Number(existing.version || 1) + 1 };
        state.tournamentRules[index] = merged;
        return clone(merged);
      }
      const created = {
        points_win: 2,
        points_tie: 1,
        points_no_result: 1,
        points_loss: 0,
        tie_break_order: ['points', 'nrr', 'wins', 'head_to_head', 'name'],
        version: 1,
        ...clone(row),
      };
      state.tournamentRules.push(created);
      return clone(created);
    },
    async createTournamentStage(row) {
      const full = { seq: 1, round_name: '', published: 0, config: {}, ...clone(row), updated_at: row.created_at };
      state.stages.push(full);
      return clone(full);
    },
    async listTournamentStages(tournamentId) {
      return clone(state.stages.filter((s) => s.tournament_id === tournamentId));
    },
    async createFixture(row) {
      const full = {
        round: '',
        slot: 0,
        match_id: null,
        team_a_id: null,
        team_b_id: null,
        scheduled_at: null,
        venue: '',
        status: 'draft',
        depends_on_fixture_id: null,
        winner_team_id: null,
        result_text: '',
        placeholder: '',
        ...clone(row),
        updated_at: row.created_at,
      };
      state.fixtures.push(full);
      return clone(full);
    },
    async createFixtures(rows) {
      const saved = [];
      for (const row of rows) saved.push(await this.createFixture(row));
      return saved;
    },
    async getFixtureByMatch(matchId) {
      return clone(state.fixtures.find((f) => f.match_id === matchId)) || null;
    },
    async deleteTournamentStage(id) {
      state.stages = state.stages.filter((s) => s.id !== id);
      state.fixtures = state.fixtures.filter((f) => f.stage_id !== id);
    },
    async getFixture(id) {
      return clone(state.fixtures.find((f) => f.id === id)) || null;
    },
    async listFixtures(tournamentId) {
      return clone(
        state.fixtures
          .filter((f) => f.tournament_id === tournamentId)
          .sort((a, b) => (a.scheduled_at ?? Infinity) - (b.scheduled_at ?? Infinity) || a.slot - b.slot),
      );
    },
    async updateFixture(id, fields) {
      const row = state.fixtures.find((f) => f.id === id);
      if (!row) return null;
      const map = {
        round: 'round',
        slot: 'slot',
        matchId: 'match_id',
        teamAId: 'team_a_id',
        teamBId: 'team_b_id',
        scheduledAt: 'scheduled_at',
        venue: 'venue',
        status: 'status',
        dependsOnFixtureId: 'depends_on_fixture_id',
        winnerTeamId: 'winner_team_id',
        resultText: 'result_text',
        placeholder: 'placeholder',
        bonusEligible: 'bonus_eligible',
        updatedAt: 'updated_at',
      };
      for (const [key, value] of Object.entries(fields || {})) {
        if (map[key] && value !== undefined) row[map[key]] = value;
      }
      return clone(row);
    },
    async createMatchForFixture(row) {
      const match = {
        id: row.id,
        team_a_id: row.team_a_id,
        team_b_id: row.team_b_id,
        overs: row.overs,
        venue: row.venue || '',
        tournament: row.tournament || 'ActiScore League',
        overlay_slug: '',
        overlay_name: '',
        status: row.status || 'setup',
        result_text: '',
        toss_winner_id: row.toss_winner_id ?? null,
        toss_decision: 'bat',
        created_by: row.created_by ?? null,
        tournament_id: row.tournament_id ?? null,
        fixture_id: row.fixture_id ?? null,
        created_at: row.created_at,
        updated_at: row.created_at,
        completed_at: null,
      };
      state.matches.push(match);
      return clone(match);
    },
    async listScorableMatchIds(userId) {
      const ids = [];
      for (const match of state.matches) {
        if (!['setup', 'live'].includes(match.status)) continue;
        if ((await matchAccess({ store: this, user: { sub: userId }, match })).canScore) ids.push(match.id);
      }
      return ids;
    },
    async isMatchScorer(matchId, userId) {
      return state.matchScorers.some((row) => row.match_id === matchId && row.user_id === userId);
    },
    async addMatchScorer({ matchId, userId, addedBy, at }) {
      if (await this.isMatchScorer(matchId, userId)) return false;
      state.matchScorers.push({ match_id: matchId, user_id: userId, added_by: addedBy, created_at: at });
      return true;
    },
    async countMatchPlayers(ids) {
      const counts = new Map();
      for (const row of state.matchPlayers || []) {
        if (!(ids || []).includes(row.match_id)) continue;
        const key = `${row.match_id}|${row.team_id}`;
        counts.set(key, { match_id: row.match_id, team_id: row.team_id, players: (counts.get(key)?.players || 0) + 1 });
      }
      return [...counts.values()];
    },
    async listInningsForMatches(ids) {
      return clone(state.innings.filter((i) => (ids || []).includes(i.match_id)));
    },
    async listEventsForMatches(ids) {
      const inningsIds = new Set(
        state.innings.filter((i) => (ids || []).includes(i.match_id)).map((i) => i.id),
      );
      return clone(state.events.filter((e) => inningsIds.has(e.innings_id)));
    },
    async saveStandingsSnapshot(tournamentId, rows, computedAt) {
      const index = state.standings.findIndex((s) => s.tournament_id === tournamentId);
      const entry = { tournament_id: tournamentId, computed_at: computedAt, rows: clone(rows || []) };
      if (index >= 0) state.standings[index] = entry;
      else state.standings.push(entry);
      return clone(entry);
    },
    async getStandingsSnapshot(tournamentId) {
      return clone(state.standings.find((s) => s.tournament_id === tournamentId)) || null;
    },

    /* ------------------------------------------- Phase 7: scoring commands */
    async getScorerLease(matchId) {
      return clone(state.scoreLeases[matchId]) || null;
    },
    async acquireScorerLease({ matchId, userId, ttlMs, timestamp, deviceId = null, force = false }) {
      const match = state.matches.find((m) => m.id === matchId);
      if (!match) return { error: 'MATCH_NOT_FOUND' };
      const revision = Number(match.revision || 0);
      const existing = state.scoreLeases[matchId];
      const same =
        existing?.scorer_user_id === userId &&
        (!deviceId || !existing.device_id || existing.device_id === deviceId);
      const active = existing && existing.lease_expires_at > timestamp;
      const resumed = Boolean(same && deviceId && existing.device_id === deviceId);
      if (!existing) {
        state.scoreLeases[matchId] = {
          match_id: matchId,
          scorer_user_id: userId,
          epoch: 1,
          lease_expires_at: timestamp + ttlMs,
          created_at: timestamp,
          updated_at: timestamp,
          device_id: deviceId,
        };
      } else if (same && active) {
        existing.device_id = deviceId ?? existing.device_id;
        existing.lease_expires_at = timestamp + ttlMs;
        existing.updated_at = timestamp;
      } else if (active && !force) {
        return {
          held: true,
          scorerUserId: existing.scorer_user_id,
          epoch: existing.epoch,
          leaseExpiresAt: existing.lease_expires_at,
          deviceId: existing.device_id,
        };
      } else {
        existing.scorer_user_id = userId;
        existing.device_id = deviceId;
        existing.epoch += 1;
        existing.lease_expires_at = timestamp + ttlMs;
        existing.updated_at = timestamp;
      }
      const row = state.scoreLeases[matchId];
      return {
        lease: {
          matchId,
          scorerUserId: row.scorer_user_id,
          epoch: row.epoch,
          leaseExpiresAt: row.lease_expires_at,
        },
        revision,
        resumed,
      };
    },
    async releaseScorerLease({ matchId, userId, timestamp }) {
      const row = state.scoreLeases[matchId];
      if (!row || row.scorer_user_id !== userId) return null;
      row.lease_expires_at = 0;
      row.updated_at = timestamp;
      return {
        matchId,
        scorerUserId: userId,
        epoch: row.epoch,
        leaseExpiresAt: 0,
        released: true,
      };
    },
    async listScoreEvents(matchId, afterRevision = 0) {
      return clone(
        state.scoreEvents
          .filter((e) => e.match_id === matchId && e.revision > afterRevision)
          .sort((a, b) => a.revision - b.revision)
          .slice(0, 500),
      );
    },
    async withScoringTransaction(matchId, fn) {
      const snapshot = JSON.stringify({
        matches: state.matches,
        innings: state.innings,
        events: state.events,
        scoreCommands: state.scoreCommands,
        scoreEvents: state.scoreEvents,
      });
      const tx = {
        getMatch: async () => clone(state.matches.find((m) => m.id === matchId)) || null,
        getLease: async () => clone(state.scoreLeases[matchId]) || null,
        getCommand: async (id) => clone(state.scoreCommands.find((c) => c.id === id)) || null,
        getInnings: async () =>
          clone(
            state.innings
              .filter((i) => i.match_id === matchId)
              .sort((a, b) => Number(a.number) - Number(b.number)),
          ),
        getEvents: async (inningsId) =>
          clone(
            state.events
              .filter((e) => e.innings_id === inningsId && !e.voided_at)
              .sort((a, b) => Number(a.seq) - Number(b.seq)),
          ),
        countSquad: async (teamId) =>
          (state.matchPlayers || []).filter((p) => p.match_id === matchId && p.team_id === teamId).length,
        getMaxSeq: async (inningsId) =>
          state.events
            .filter((e) => e.innings_id === inningsId)
            .reduce((max, e) => Math.max(max, Number(e.seq || 0)), 0),
        getEvent: async (id) => clone(state.events.find((e) => e.id === id)) || null,
        insertEvent: async (row) => {
          const full = {
            non_striker_id: null,
            wicket_type: null,
            dismissed_player_id: null,
            fielder_id: null,
            voided_at: null,
            voided_by: null,
            ...clone(row),
          };
          state.events.push(full);
          return clone(full);
        },
        voidEvent: async (id, voidedAt, voidedBy) => {
          const ev = state.events.find((e) => e.id === id);
          if (ev && !ev.voided_at) {
            ev.voided_at = voidedAt;
            ev.voided_by = voidedBy;
          }
        },
        insertInnings: async (row) => {
          if (state.innings.some((i) => i.id === row.id)) return null;
          const full = { target: null, ...clone(row), match_id: matchId };
          state.innings.push(full);
          return clone(full);
        },
        deleteInnings: async (id) => {
          const index = state.innings.findIndex((i) => i.id === id && i.match_id === matchId);
          if (index < 0) return false;
          state.innings.splice(index, 1);
          return true;
        },
        updateMatch: async (fields) => {
          const row = state.matches.find((m) => m.id === matchId);
          if (!row) return null;
          if (fields.revision !== undefined) row.revision = fields.revision;
          if (fields.status !== undefined) row.status = fields.status;
          if (fields.resultText !== undefined) row.result_text = fields.resultText;
          if (fields.completedAt !== undefined) row.completed_at = fields.completedAt;
          if (fields.finalisedAt !== undefined) row.finalised_at = fields.finalisedAt;
          if (fields.finalisedBy !== undefined) row.finalised_by = fields.finalisedBy;
          if (fields.updatedAt !== undefined) row.updated_at = fields.updatedAt;
          return clone(row);
        },
        getTeamShort: async (id) => {
          const t = state.teams.find((x) => x.id === id);
          return t ? { id: t.id, name: t.name, short_name: t.short_name } : null;
        },
        insertCommand: async (row) => {
          const full = clone({ ...row, match_id: matchId });
          state.scoreCommands.push(full);
          return clone(full);
        },
        insertScoreEvent: async (row) => {
          const full = clone({ ...row, match_id: matchId });
          state.scoreEvents.push(full);
          return clone(full);
        },
      };
      try {
        return await fn(tx);
      } catch (err) {
        const restored = JSON.parse(snapshot);
        Object.assign(state, restored);
        throw err;
      }
    },

    /* ------------------------------------------- Phase 8: officials/stats */
    async listOfficials(role = null) {
      return clone(state.officials.filter((o) => Number(o.active) === 1 && (!role || o.role === role)));
    },
    async getOfficialById(id) {
      return clone(state.officials.find((o) => o.id === id)) || null;
    },
    async createOfficialRow(row) {
      const full = { active: 1, notes: '', ...clone(row), updated_at: row.created_at };
      state.officials.push(full);
      return clone(full);
    },
    async listMatchOfficials(matchId) {
      return clone(
        state.matchOfficials
          .filter((m) => m.match_id === matchId)
          .sort((a, b) => a.assigned_at - b.assigned_at),
      );
    },
    async getMatchOfficial(id) {
      return clone(state.matchOfficials.find((m) => m.id === id)) || null;
    },
    async findActiveMatchOfficialForRole(matchId, role) {
      return (
        clone(
          state.matchOfficials
            .filter((m) => m.match_id === matchId && m.role === role && ['assigned', 'accepted'].includes(m.status))
            .sort((a, b) => b.assigned_at - a.assigned_at)[0],
        ) || null
      );
    },
    async insertMatchOfficial(row) {
      const full = {
        official_id: null,
        template_key: 'officials_assignment',
        message_status: 'queued',
        status: 'assigned',
        user_id: null,
        is_replacement_of: null,
        responded_at: null,
        ...clone(row),
        updated_at: row.assigned_at,
      };
      state.matchOfficials.push(full);
      return clone(full);
    },
    async updateMatchOfficial(id, fields) {
      const row = state.matchOfficials.find((m) => m.id === id);
      if (!row) return null;
      if (fields.status !== undefined) row.status = fields.status;
      if (fields.responded_at !== undefined) row.responded_at = fields.responded_at;
      if (fields.updated_at !== undefined) row.updated_at = fields.updated_at;
      return clone(row);
    },

    /* ------------------------------------------- Phase 8: notifications */
    async getNotificationPreferences(userId) {
      return clone(state.notificationPrefs[userId]) || null;
    },
    async upsertNotificationPreferences(row) {
      state.notificationPrefs[row.user_id] = clone({
        categories: {},
        ...row,
        in_app: row.in_app ? 1 : 0,
        whatsapp: row.whatsapp ? 1 : 0,
        push: row.push ? 1 : 0,
      });
      return clone(state.notificationPrefs[row.user_id]);
    },
    async insertNotification(row) {
      state.notifications.push(clone(row));
      return clone(row);
    },
    async listNotifications(userId, limit = 50) {
      return clone(
        state.notifications
          .filter((n) => n.user_id === userId)
          .sort((a, b) => b.created_at - a.created_at)
          .slice(0, limit),
      );
    },
    async markNotificationsRead(userId, ids = null) {
      let count = 0;
      for (const n of state.notifications) {
        if (n.user_id !== userId || n.is_read) continue;
        if (ids?.length && !ids.includes(n.id)) continue;
        n.is_read = 1;
        count += 1;
      }
      return count;
    },
    async enqueueOutbox(row) {
      if (row.dedupe_key && state.outbox.some((o) => o.dedupe_key === row.dedupe_key)) return null;
      const full = {
        status: 'pending',
        attempts: 0,
        locked_by: null,
        locked_at: null,
        lease_until: null,
        last_error: null,
        processed_at: null,
        recipient_user_id: null,
        ...clone(row),
      };
      state.outbox.push(full);
      return clone(full);
    },
    async requeueExpiredOutbox(timestamp) {
      let count = 0;
      for (const o of state.outbox) {
        if (o.status === 'claimed' && o.lease_until != null && o.lease_until < timestamp) {
          o.status = o.attempts >= 5 ? 'failed' : 'pending';
          o.last_error = o.last_error || 'worker lease expired';
          o.available_at = timestamp;
          o.locked_by = null;
          o.locked_at = null;
          o.lease_until = null;
          count += 1;
        }
      }
      return count;
    },
    async claimOutbox({ workerId, timestamp, limit = 20, leaseMs = 60_000 }) {
      const due = state.outbox
        .filter((o) => o.status === 'pending' && o.available_at <= timestamp)
        .sort((a, b) => a.available_at - b.available_at)
        .slice(0, limit);
      for (const o of due) {
        o.status = 'claimed';
        o.locked_by = workerId;
        o.locked_at = timestamp;
        o.lease_until = timestamp + leaseMs;
        o.attempts += 1;
      }
      return clone(due);
    },
    async markOutboxProcessed(id, timestamp, note = null) {
      const o = state.outbox.find((x) => x.id === id);
      if (!o) return null;
      Object.assign(o, { status: 'processed', processed_at: timestamp, last_error: note, locked_by: null, locked_at: null, lease_until: null });
      return clone(o);
    },
    async markOutboxFailed(id, { status = 'pending', availableAt = null, error = null, timestamp }) {
      void timestamp;
      const o = state.outbox.find((x) => x.id === id);
      if (!o) return null;
      if (availableAt != null) {
        Object.assign(o, { status: 'pending', available_at: availableAt, last_error: error, locked_by: null, locked_at: null, lease_until: null });
      } else {
        Object.assign(o, { status, last_error: error, locked_by: null, locked_at: null, lease_until: null });
      }
      return clone(o);
    },
    async listOutbox({ limit = 100, status = null } = {}) {
      return clone(
        state.outbox
          .filter((o) => !status || o.status === status)
          .sort((a, b) => b.created_at - a.created_at)
          .slice(0, limit),
      );
    },
    async saveMatchStatsSnapshot(matchId, revision, payload, timestamp) {
      state.statsSnapshots[matchId] = { match_id: matchId, revision, computed_at: timestamp, payload: clone(payload) };
      return clone(state.statsSnapshots[matchId]);
    },
    async getMatchStatsSnapshot(matchId) {
      return clone(state.statsSnapshots[matchId]) || null;
    },
    async listActiveEventsForPlayer(playerId) {
      const matchByInnings = new Map(state.innings.map((i) => [i.id, i.match_id]));
      return clone(
        state.events
          .filter(
            (e) =>
              !e.voided_at &&
              (e.batter_id === playerId || e.bowler_id === playerId || e.fielder_id === playerId),
          )
          .map((e) => ({ ...e, match_id: matchByInnings.get(e.innings_id) || null })),
      );
    },

    /* ------------------------------------------- Phase 9: broadcast */
    async getPackageBySlug(slug) {
      return clone(state.graphicsPackages.find((p) => p.slug === slug)) || null;
    },
    async insertOverlayOutput(row) {
      const full = { label: '', kind: 'graphics', token_prefix: '', created_by: null, revoked_at: null, last_accessed_at: null, ...clone(row) };
      state.overlayOutputs.push(full);
      return clone(full);
    },
    async findOverlayOutputByTokenHash(hash) {
      return clone(state.overlayOutputs.find((o) => o.token_hash === hash)) || null;
    },
    async getOverlayOutput(id) {
      return clone(state.overlayOutputs.find((o) => o.id === id)) || null;
    },
    async listOverlayOutputs(matchId) {
      return clone(state.overlayOutputs.filter((o) => o.match_id === matchId).sort((a, b) => b.created_at - a.created_at));
    },
    async revokeOverlayOutput(id, matchId, timestamp) {
      const o = state.overlayOutputs.find((x) => x.id === id && x.match_id === matchId && !x.revoked_at);
      if (!o) return false;
      o.revoked_at = timestamp;
      return true;
    },
    async touchOverlayOutput(id, timestamp) {
      const o = state.overlayOutputs.find((x) => x.id === id);
      if (o) o.last_accessed_at = timestamp;
    },
    async getMatchTheme(matchId) {
      return clone(state.matchThemes[matchId]) || null;
    },
    async upsertMatchTheme(row) {
      state.matchThemes[row.match_id] = clone({
        package_id: null,
        updated_by: null,
        ...row,
      });
      return clone(state.matchThemes[row.match_id]);
    },
    async insertThemeHistory(row) {
      const full = { slug: '', package_id: null, changed_by: null, ...clone(row) };
      state.themeHistory.push(full);
      return clone(full);
    },
    async listThemeHistory(matchId, limit = 20) {
      return clone(
        state.themeHistory
          .filter((h) => h.match_id === matchId)
          .sort((a, b) => b.changed_at - a.changed_at || String(b.id).localeCompare(String(a.id)))
          .slice(0, limit),
      );
    },
    async createPairingCode(row) {
      const full = { created_by: null, used_at: null, device_id: null, ...clone(row) };
      state.pairingCodes.push(full);
      return clone(full);
    },
    async findValidPairingCode(code, timestamp) {
      return (
        clone(
          state.pairingCodes.find((c) => c.code === code && !c.used_at && c.expires_at > timestamp),
        ) || null
      );
    },
    async markPairingCodeUsed(code, deviceId, timestamp) {
      const c = state.pairingCodes.find((x) => x.code === code && !x.used_at);
      if (!c) return null;
      c.used_at = timestamp;
      c.device_id = deviceId;
      return clone(c);
    },
    async insertBroadcastDevice(row) {
      const full = {
        user_id: null,
        name: 'ActiScore Broadcast Connect',
        platform: '',
        app_version: '',
        match_id: null,
        engine: '',
        capabilities: {},
        status: {},
        refresh_hash: '',
        connected: 0,
        revoked_at: null,
        connected_at: null,
        last_seen_at: null,
        ...clone(row),
        updated_at: row.created_at,
      };
      state.broadcastDevices.push(full);
      return clone(full);
    },
    async getBroadcastDevice(id) {
      return clone(state.broadcastDevices.find((d) => d.id === id)) || null;
    },
    async getBroadcastDeviceByRefreshHash(hash) {
      return clone(state.broadcastDevices.find((d) => d.refresh_hash === hash)) || null;
    },
    async listBroadcastDevices(matchId) {
      return clone(state.broadcastDevices.filter((d) => d.match_id === matchId).sort((a, b) => b.created_at - a.created_at));
    },
    async revokeBroadcastDevice(id, timestamp) {
      const d = state.broadcastDevices.find((x) => x.id === id && !x.revoked_at);
      if (!d) return false;
      d.revoked_at = timestamp;
      d.connected = 0;
      d.updated_at = timestamp;
      return true;
    },
    async updateBroadcastDeviceRefresh(id, refreshHash, timestamp) {
      const d = state.broadcastDevices.find((x) => x.id === id);
      if (!d) return null;
      d.refresh_hash = refreshHash;
      d.updated_at = timestamp;
      return clone(d);
    },
    async insertBroadcastAudit(row) {
      const full = { match_id: null, device_id: null, detail: {}, ...clone(row) };
      state.broadcastAudit.push(full);
      return clone(full);
    },

    /* ------------------------------------------- Phase 10: community/store */
    async listPosts({ kind = null, tag = null, cityKeys = [], offset = 0, limit = 20, at = Date.now() } = {}) {
      const author = (p) => state.users.find((u) => u.id === p.user_id);
      return clone(
        state.posts
          .filter((p) => !p.hidden && (!kind || p.kind === kind) && (!tag || p.tag === tag))
          .filter((p) => !cityKeys.length || cityKeys.includes(p.city_key))
          .filter((p) => (p.open_until == null || p.open_until >= at) && !author(p)?.deleted_at && !author(p)?.suspended_at)
          .sort((a, b) => b.created_at - a.created_at || String(b.id).localeCompare(String(a.id)))
          .slice(offset, offset + limit)
          .map((p) => ({
            ...p,
            avatar_url: author(p)?.avatar_url,
            username: author(p)?.username,
            comment_count: state.comments.filter((c) => c.post_id === p.id && !c.hidden).length,
          })),
      );
    },
    async countOpenPosts(userId, at) {
      return state.posts.filter((p) => p.user_id === userId && p.kind === 'looking' && !p.hidden && p.open_until >= at).length;
    },
    async insertPost(row) {
      const full = { details: {}, city: '', city_key: '', contact: 'message', open_until: null, kind: 'community', tag: null, likes: 0, hidden: 0, user_id: null, hidden_at: null, hidden_by: null, ...clone(row), updated_at: row.created_at };
      state.posts.push(full);
      return clone(full);
    },
    async getPost(id) {
      return clone(state.posts.find((p) => p.id === id)) || null;
    },
    async hidePost(id, hiddenBy, timestamp) {
      const p = state.posts.find((x) => x.id === id && !x.hidden);
      if (!p) return null;
      Object.assign(p, { hidden: 1, hidden_by: hiddenBy ?? null, hidden_at: timestamp, updated_at: timestamp });
      return clone(p);
    },
    async listComments(postId) {
      return clone(state.comments.filter((c) => c.post_id === postId && !c.hidden).sort((a, b) => a.created_at - b.created_at));
    },
    async getComment(id) {
      return clone(state.comments.find((c) => c.id === id)) || null;
    },
    async insertComment(row) {
      const full = { user_id: null, author_name: '', hidden: 0, ...clone(row) };
      state.comments.push(full);
      return clone(full);
    },
    async hideComment(id) {
      const c = state.comments.find((x) => x.id === id);
      if (!c) return null;
      c.hidden = 1;
      return clone(c);
    },
    async togglePostReaction(postId, userId, timestamp) {
      const index = state.reactions.findIndex((r) => r.post_id === postId && r.user_id === userId);
      let liked;
      if (index >= 0) {
        state.reactions.splice(index, 1);
        liked = false;
      } else {
        state.reactions.push({ post_id: postId, user_id: userId, kind: 'like', created_at: timestamp });
        liked = true;
      }
      const post = state.posts.find((p) => p.id === postId);
      const likes = state.reactions.filter((r) => r.post_id === postId).length;
      if (post) post.likes = likes;
      return { liked, likes };
    },
    async insertReport(row) {
      const full = { reason: '', status: 'open', resolved_by: null, resolved_at: null, reporter_user_id: null, ...clone(row) };
      state.reports.push(full);
      return clone(full);
    },
    async findOpenReport(entityType, entityId, reporterId) {
      return clone(state.reports.find((r) => r.entity_type === entityType && r.entity_id === entityId && r.reporter_user_id === reporterId && r.status === 'open')) || null;
    },
    async getReport(id) {
      return clone(state.reports.find((r) => r.id === id)) || null;
    },
    async listReports({ status = null, limit = 100 } = {}) {
      return clone(state.reports.filter((r) => !status || r.status === status).sort((a, b) => b.created_at - a.created_at).slice(0, limit));
    },
    async updateReport(id, { status, resolvedBy = null, timestamp }) {
      const r = state.reports.find((x) => x.id === id);
      if (!r) return null;
      Object.assign(r, { status, resolved_by: resolvedBy, resolved_at: timestamp });
      return clone(r);
    },
    async listProducts() {
      return clone(state.products);
    },
    async getProductsByIds(ids) {
      return clone(state.products.filter((p) => (ids || []).includes(p.id)));
    },
    async createOrderWithItems(order, items) {
      const fullOrder = { status: 'placed', payment_mode: 'demo', ...clone(order) };
      state.orders.push(fullOrder);
      const saved = items.map((item) => ({ product_id: null, name: '', unit_price: 0, quantity: 1, ...clone(item), order_id: order.id }));
      state.orderItems.push(...saved);
      return { order: clone(fullOrder), items: clone(saved) };
    },
    async listOrdersByUser(userId) {
      return clone(state.orders.filter((o) => o.user_id === userId).sort((a, b) => b.created_at - a.created_at));
    },
    async listOrderItems(orderId) {
      return clone(state.orderItems.filter((i) => i.order_id === orderId));
    },
    async grantEntitlement(row) {
      const index = state.entitlements.findIndex((e) => e.user_id === row.user_id && e.entitlement_key === row.entitlement_key);
      const full = { source: 'admin', status: 'active', order_id: null, revoked_at: null, ...clone(row) };
      if (index >= 0) state.entitlements[index] = full;
      else state.entitlements.push(full);
      return clone(full);
    },
    async listUserEntitlements(userId) {
      return clone(state.entitlements.filter((e) => e.user_id === userId && !e.revoked_at));
    },
    async listStreams({ liveOnly = false } = {}) {
      return clone(state.streams.filter((s) => !liveOnly || s.status === 'live').sort((a, b) => b.updated_at - a.updated_at));
    },
    async getStream(id) {
      return clone(state.streams.find((s) => s.id === id)) || null;
    },
    async getMatchStream(matchId, { own = false } = {}) {
      const found = state.streams
        .filter((s) => s.match_id === matchId && (s.is_match_stream || (!own && ['live', 'ended'].includes(s.status))))
        .sort((a, b) => (b.is_match_stream ? 1 : 0) - (a.is_match_stream ? 1 : 0) || (b.status === 'live') - (a.status === 'live') || b.updated_at - a.updated_at);
      return clone(found[0]) || null;
    },
    async saveMatchStream(row) {
      const known = state.streams.find((s) => s.match_id === row.matchId && s.is_match_stream);
      if (Number(known?.version || 0) !== row.expectedVersion) return null;
      const fields = { title: row.title, provider: row.provider, playback_url: row.playbackUrl, status: row.status, updated_at: row.at };
      if (known) Object.assign(known, fields, { version: known.version + 1 });
      else state.streams.push({ id: row.id, match_id: row.matchId, poster_url: '', created_by: row.userId, created_at: row.at, is_match_stream: true, version: 1, ...fields });
      return clone(known || state.streams.at(-1));
    },
    /* highlights */
    async saveMatchVideo(row) {
      state.matchVideos = state.matchVideos || [];
      let video = state.matchVideos.find((v) => v.match_id === row.matchId && v.youtube_id === row.youtubeId);
      if (video) {
        video.started_at ??= row.startedAt;
        video.kind = row.kind;
      } else {
        video = {
          id: row.id, match_id: row.matchId, youtube_id: row.youtubeId, kind: row.kind,
          started_at: row.startedAt, offset_seconds: 0, added_by: row.userId ?? null, created_at: row.at,
        };
        state.matchVideos.push(video);
      }
      for (const h of state.highlights || []) if (h.match_id === row.matchId) h.video_id ??= video.id;
      return clone(video);
    },
    async getMatchVideo(id) {
      return clone((state.matchVideos || []).find((v) => v.id === id)) || null;
    },
    async listMatchVideos(matchId) {
      return clone((state.matchVideos || []).filter((v) => v.match_id === matchId).reverse());
    },
    async latestMatchVideo(matchId) {
      const videos = (state.matchVideos || []).filter((v) => v.match_id === matchId).reverse();
      return clone(videos.find((v) => v.started_at != null) || videos[0]) || null;
    },
    async setMatchVideoTiming(id, { startedAt, offsetSeconds }) {
      const video = state.matchVideos.find((v) => v.id === id);
      Object.assign(video, { started_at: startedAt, offset_seconds: offsetSeconds });
      return clone(video);
    },
    async deleteMatchVideo(id) {
      state.matchVideos = state.matchVideos.filter((v) => v.id !== id);
      for (const h of state.highlights || []) if (h.video_id === id) h.video_id = null;
    },
    async getBallEvent(id) {
      const ball = state.events.find((e) => e.id === id);
      return ball ? { id: ball.id, created_at: ball.created_at } : null;
    },
    async findTournamentByName(name) {
      const wanted = String(name).trim().toLowerCase();
      return clone(state.tournaments.find((t) => t.name.toLowerCase() === wanted)) || null;
    },
    async matchPlayerTeam(matchId, playerId) {
      const match = state.matches.find((m) => m.id === matchId);
      const player = state.players.find((p) => p.id === playerId);
      const team = (state.matchPlayers || []).find((p) => p.match_id === matchId && p.player_id === playerId)?.team_id
        ?? player?.team_id;
      return player && [match.team_a_id, match.team_b_id].includes(team) ? { id: player.id, team_id: team } : null;
    },
    async insertHighlight(row) {
      state.highlights = state.highlights || [];
      const known = row.ball_ref && state.highlights.find(
        (h) => h.match_id === row.match_id && h.ball_ref === row.ball_ref && h.event === row.event,
      );
      if (known) return { id: known.id, created: false };
      state.highlights.push(clone(row));
      return { id: row.id, created: true };
    },
    async updateHighlight(id, fields) {
      Object.assign(state.highlights.find((h) => h.id === id), fields);
    },
    async deleteHighlight(id) {
      state.highlights = state.highlights.filter((h) => h.id !== id);
    },
    async getHighlight(id) {
      const h = (state.highlights || []).find((row) => row.id === id);
      if (!h) return null;
      const named = (list, wanted) => list.find((row) => row.id === wanted);
      const match = named(state.matches, h.match_id);
      const video = named(state.matchVideos || [], h.video_id);
      const team = named(state.teams, h.team_id);
      const ball = named(state.events, h.ball_ref);
      const innings = ball && state.innings.find((i) => i.id === ball.innings_id && i.match_id === h.match_id);
      return clone({
        ...h,
        youtube_id: video?.youtube_id ?? null,
        video_kind: video?.kind ?? null,
        started_at: video?.started_at ?? null,
        offset_seconds: video?.offset_seconds ?? null,
        player_name: named(state.players, h.player_id)?.name ?? null,
        team_name: team?.name ?? null,
        team_short_name: team?.short_name ?? null,
        team_color: team?.color ?? null,
        tournament_name: named(state.tournaments, h.tournament_id)?.name ?? null,
        team_a_name: named(state.teams, match?.team_a_id)?.name ?? null,
        team_b_name: named(state.teams, match?.team_b_id)?.name ?? null,
        result_text: match?.result_text ?? '',
        match_created_at: match?.created_at ?? null,
        innings_number: innings?.number ?? null,
        legal_before: innings
          ? state.events.filter((e) => e.innings_id === innings.id && e.seq < ball.seq && !e.voided_at &&
              !['wide', 'noBall'].includes(e.extra_type)).length
          : null,
      });
    },
    async listHighlights({ player, team, tournament, match, events, ids, playable = false, after = null, limit }) {
      state.highlightReads = (state.highlightReads || 0) + 1;
      const rows = await Promise.all((state.highlights || []).map((h) => this.getHighlight(h.id)));
      return rows
        .filter((h) =>
          (!player || h.player_id === player) &&
          (!team || h.team_id === team) &&
          (!tournament || h.tournament_id === tournament) &&
          (!match || h.match_id === match) &&
          (!events || events.includes(h.event)) &&
          (!ids || ids.includes(h.id)) &&
          (!playable || (h.youtube_id && (h.start_seconds != null || (h.happened_at != null && h.started_at != null)))) &&
          (!after || h.created_at < after[0] || (h.created_at === after[0] && h.id < after[1])))
        .sort((a, b) => b.created_at - a.created_at || (a.id < b.id ? 1 : -1))
        .slice(0, limit);
    },
    async listHighlightFilters() {
      const found = new Map();
      const add = (kind, id, name) => {
        if (!id) return;
        const key = `${kind}:${id}`;
        const row = found.get(key) || { kind, id, name, count: 0 };
        row.count += 1;
        found.set(key, row);
      };
      for (const h of await this.listHighlights({ playable: true, limit: 1000 })) {
        add('tournaments', h.tournament_id, h.tournament_name);
        add('teams', h.team_id, h.team_name);
        add('players', h.player_id, h.player_name);
        add('matches', h.match_id, `${h.team_a_name || 'Team A'} vs ${h.team_b_name || 'Team B'}`);
      }
      return [...found.values()];
    },
    async insertStream(row) {
      const full = { match_id: null, title: '', provider: 'external', poster_url: '', status: 'offline', ingest_key: '', created_by: null, last_checked_at: null, ...clone(row), updated_at: row.created_at };
      state.streams.push(full);
      return clone(full);
    },
    async updateStream(id, fields) {
      const s = state.streams.find((x) => x.id === id);
      if (!s) return null;
      const map = { title: 'title', provider: 'provider', playbackUrl: 'playback_url', posterUrl: 'poster_url', status: 'status', ingestKey: 'ingest_key', matchId: 'match_id', updatedAt: 'updated_at', lastCheckedAt: 'last_checked_at' };
      for (const [k, v] of Object.entries(fields || {})) if (map[k] && v !== undefined) s[map[k]] = v;
      return clone(s);
    },
    async deleteStream(id) {
      const index = state.streams.findIndex((s) => s.id === id);
      if (index < 0) return false;
      state.streams.splice(index, 1);
      return true;
    },
  };

  return store;
}
