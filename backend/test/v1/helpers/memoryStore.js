/**
 * In-memory implementation of the v1 store contract for HTTP/service tests.
 * Mirrors the snake_case row shapes returned by the PostgreSQL store.
 */

const clone = (value) => (value == null ? value : JSON.parse(JSON.stringify(value)));

const USER_FIELDS = {
  name: 'name',
  username: 'username',
  bio: 'bio',
  city: 'city',
  avatarUrl: 'avatar_url',
  phoneE164: 'phone_e164',
  onboardingCompletedAt: 'onboarding_completed_at',
  termsVersion: 'terms_version',
  termsAcceptedAt: 'terms_accepted_at',
};

const TEAM_FIELDS = { name: 'name', shortName: 'short_name', color: 'color' };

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
    teamInvitations: [],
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

    /* players */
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
    async claimDueJobs({ workerId, timestamp, leaseMs = 60_000, limit = 10, categories = null }) {
      const due = state.jobs
        .filter(
          (j) =>
            j.status === 'queued' &&
            j.available_at <= timestamp &&
            (!categories || categories.includes(j.category)),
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
      const full = { phone_e164: null, role: 'player', invited_by: null, accepted_by: null, accepted_at: null, revoked_at: null, ...clone(row) };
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
      return clone(state.teamInvitations.filter((i) => i.team_id === teamId));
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
          return p ? { player_id: p.id, batting_order: index + 1, name: p.name, role: p.role } : null;
        })
        .filter(Boolean);
    },
    async countApprovedRegistrations(tournamentId) {
      return state.registrations.filter(
        (r) => r.tournament_id === tournamentId && r.status === 'approved',
      ).length;
    },
    async setRegistrationStatus(id, { status, feeStatus = null, note = null, reviewedBy = null, timestamp }) {
      const row = state.registrations.find((r) => r.id === id);
      if (!row) return null;
      row.status = status;
      if (feeStatus !== null) row.fee_status = feeStatus;
      if (note !== null) row.note = note;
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
      const cap = Number(tournament.capacity || 0) || Number(tournament.team_target || 0) || 0;
      const approved = state.registrations.filter(
        (r) => r.tournament_id === tournamentId && r.status === 'approved',
      ).length;
      if (cap > 0 && approved >= cap) return { full: true, capacity: cap, approved };
      reg.status = 'approved';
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
    async upsertTournamentRules(row) {
      const index = state.tournamentRules.findIndex((r) => r.tournament_id === row.tournament_id);
      if (index >= 0) {
        const existing = state.tournamentRules[index];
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
    async acquireScorerLease({ matchId, userId, ttlMs, timestamp }) {
      const match = state.matches.find((m) => m.id === matchId);
      if (!match) return { error: 'MATCH_NOT_FOUND' };
      const revision = Number(match.revision || 0);
      const existing = state.scoreLeases[matchId];
      if (!existing) {
        state.scoreLeases[matchId] = {
          match_id: matchId,
          scorer_user_id: userId,
          epoch: 1,
          lease_expires_at: timestamp + ttlMs,
          created_at: timestamp,
          updated_at: timestamp,
        };
      } else if (existing.scorer_user_id === userId && existing.lease_expires_at > timestamp) {
        existing.lease_expires_at = timestamp + ttlMs;
        existing.updated_at = timestamp;
      } else if (existing.scorer_user_id !== userId && existing.lease_expires_at > timestamp) {
        return {
          held: true,
          scorerUserId: existing.scorer_user_id,
          epoch: existing.epoch,
          leaseExpiresAt: existing.lease_expires_at,
        };
      } else {
        existing.scorer_user_id = userId;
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
    async listPosts({ kind = null, limit = 20 } = {}) {
      return clone(
        state.posts
          .filter((p) => !p.hidden && (!kind || p.kind === kind))
          .sort((a, b) => b.created_at - a.created_at || String(b.id).localeCompare(String(a.id)))
          .slice(0, limit)
          .map((p) => ({
            ...p,
            comment_count: state.comments.filter((c) => c.post_id === p.id && !c.hidden).length,
          })),
      );
    },
    async insertPost(row) {
      const full = { kind: 'community', tag: null, likes: 0, hidden: 0, user_id: null, hidden_at: null, hidden_by: null, ...clone(row), updated_at: row.created_at };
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
