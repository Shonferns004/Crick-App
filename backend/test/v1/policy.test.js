import test from 'node:test';
import assert from 'node:assert/strict';
import {
  assertCanManageTeam,
  assertCanManageTournament,
  canManageMatch,
  canManageTeam,
  canManageTournament,
  isAdmin,
} from '../../src/v1/policy.js';
import {
  managerTeam,
  managerTournament,
  publicMatch,
  publicPlayer,
  publicSession,
  publicTeam,
  publicTournament,
  publicUser,
  selfUser,
} from '../../src/v1/projections.js';

const own = { sub: 'u_a', role: 'player' };
const other = { sub: 'u_b', role: 'player' };
const admin = { sub: 'u_admin', role: 'admin' };

test('team policy: owner and admin only; legacy NULL owner is admin-only', () => {
  const team = { id: 't1', owner_user_id: 'u_a' };
  assert.equal(canManageTeam(own, team), true);
  assert.equal(canManageTeam(other, team), false);
  assert.equal(canManageTeam(admin, team), true);
  assert.equal(canManageTeam(own, { id: 't_legacy', owner_user_id: null }), false);
  assert.equal(canManageTeam(admin, { id: 't_legacy', owner_user_id: null }), true);
  assert.equal(canManageTeam(null, team), false);
  assert.throws(() => assertCanManageTeam(other, team), /Only the team owner/);
  assert.throws(() => assertCanManageTeam(own, null), /Team not found/);
});

test('tournament policy: organiser or admin; legacy rows without created_by are admin-only', () => {
  const tournament = { id: 'tr1', created_by: 'u_a' };
  assert.equal(canManageTournament(own, tournament), true);
  assert.equal(canManageTournament(other, tournament), false);
  assert.equal(canManageTournament(admin, tournament), true);
  assert.equal(canManageTournament(other, { id: 'tr_legacy', created_by: null }), false);
  assert.equal(canManageTournament(admin, { id: 'tr_legacy', created_by: null }), true);
  assert.throws(() => assertCanManageTournament(other, tournament), /Only the tournament organiser/);
});

test('match policy and role check', () => {
  assert.equal(canManageMatch(own, { created_by: 'u_a' }), true);
  assert.equal(canManageMatch(other, { created_by: 'u_a' }), false);
  assert.equal(canManageMatch(admin, { created_by: null }), true);
  assert.equal(isAdmin({ role: 'SUPERADMIN' }), true);
  assert.equal(isAdmin({ role: 'player' }), false);
  assert.equal(isAdmin(undefined), false);
});

test('public projections never leak private fields', () => {
  const rawUser = {
    id: 'u_a',
    name: 'Alice',
    username: 'alice',
    email: 'alice@example.com',
    phone_e164: '+919999999999',
    password_hash: '$2a$hash',
    bio: 'hi',
    city: 'Pune',
    avatar_url: '',
    account_type: 'player',
    role: 'player',
    suspended_at: null,
    deleted_at: null,
    created_at: 123,
    terms_version: 'v1',
  };
  const pub = publicUser(rawUser);
  assert.deepEqual(Object.keys(pub).sort(), [
    'accountType',
    'avatarUrl',
    'bio',
    'city',
    'createdAt',
    'id',
    'name',
    'username',
  ]);
  for (const leaked of ['email', 'phoneE164', 'phone_e164', 'password_hash', 'passwordHash']) {
    assert.ok(!(leaked in pub), `publicUser leaked ${leaked}`);
  }

  const self = selfUser(rawUser);
  assert.equal(self.email, 'alice@example.com');
  assert.equal(self.phoneE164, '+919999999999');
  assert.ok(!('password_hash' in self));
  assert.ok(!('passwordHash' in self));
  assert.ok(!('suspended_at' in self));
});

test('tournament public projection hides organiser contact; manager projection includes it', () => {
  const row = {
    id: 'tr1',
    name: 'Monsoon Cup',
    city: 'Pune',
    ground: 'Oval',
    organiser_name: 'Raj',
    organiser_number: '919888888888',
    organiser_email: 'raj@example.com',
    category: 'OPEN',
    ball_type: 'Tennis',
    pitch_type: 'Turf',
    match_types: [],
    banner_url: '',
    logo_url: '',
    team_target: 8,
    needs_officials: true,
    rounds: [],
    groups: [],
    heroes: {},
    sponsors: [],
    created_by: 'u_a',
    created_at: 456,
  };
  const pub = publicTournament(row, { matchCount: 3 });
  assert.equal(pub.matchCount, 3);
  for (const leaked of ['organiserEmail', 'organiserNumber', 'organiserName', 'organiser_email', 'createdBy']) {
    assert.ok(!(leaked in pub), `publicTournament leaked ${leaked}`);
  }
  const mgr = managerTournament(row);
  assert.equal(mgr.organiserEmail, 'raj@example.com');
  assert.equal(mgr.organiserNumber, '919888888888');
  assert.equal(mgr.createdBy, 'u_a');
});

test('team, player, match and session projections are allowlisted', () => {
  const team = publicTeam(
    { id: 't1', name: 'XI', short_name: 'XI', color: 123, owner_user_id: 'u_a', created_at: 1 },
    [{ id: 'p1', name: 'A', role: 'batter', team_id: 't1', extra: 'x' }],
  );
  assert.ok(!('owner_user_id' in team));
  assert.ok(!('ownerUserId' in team));
  assert.deepEqual(team.players, [{ id: 'p1', name: 'A', role: 'batter', teamId: 't1' }]);

  assert.equal(managerTeam({ id: 't1', name: 'XI', short_name: 'XI', color: 0, owner_user_id: 'u_a' }).ownerUserId, 'u_a');
  assert.deepEqual(publicPlayer({ id: 'p', name: 'P', role: 'bowler', team_id: 't', secret: 'x' }), {
    id: 'p',
    name: 'P',
    role: 'bowler',
    teamId: 't',
  });

  const match = publicMatch(
    {
      id: '1234567',
      status: 'live',
      overs: 20,
      venue: 'Ground',
      tournament: 'Cup',
      overlay_slug: 'theme',
      overlay_name: 'Theme',
      result_text: '',
      team_a_id: 't1',
      team_b_id: 't2',
      created_by: 'u_a',
      created_at: 1,
      updated_at: 2,
    },
    { teamA: { id: 't1', name: 'A' }, teamB: { id: 't2', name: 'B' } },
  );
  assert.equal(match.matchId, '1234567');
  assert.ok(!('created_by' in match));
  assert.ok(!('team_a_id' in match));
  assert.equal(match.teamA.name, 'A');

  const session = publicSession(
    { id: 'sess_1', created_at: 1, last_used_at: 2, expires_at: 3, revoked_at: null, user_agent: 'a'.repeat(500), user_id: 'u_a', refresh_hash: 'secret' },
    'sess_1',
  );
  assert.equal(session.current, true);
  assert.equal(session.userAgent.length, 160);
  assert.ok(!('refresh_hash' in session));
  assert.ok(!('user_id' in session));
});
