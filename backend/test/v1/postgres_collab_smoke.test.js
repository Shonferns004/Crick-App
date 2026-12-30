import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { startTestApp } from './helpers/testApp.js';

const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';

/**
 * PostgreSQL-backed integration smoke test for migration 020 + Phase 12 routes.
 * Run with a migrated test/staging database:
 *   TEST_DATABASE_URL=postgresql://... PGSSL=0 node --test test/v1/postgres_collab_smoke.test.js
 * Skipped when TEST_DATABASE_URL is not provided.
 */
test(
  'PostgreSQL smoke: tournament collaboration end-to-end on real schema',
  { skip: !TEST_DATABASE_URL },
  async (t) => {
    process.env.DATABASE_URL = TEST_DATABASE_URL;
    process.env.PGSSL = process.env.PGSSL ?? '0';
    const { closeDb, initDb, pool } = await import('../../src/db.js');
    const { createPgStore } = await import('../../src/v1/store.js');
    await initDb();
    const store = createPgStore();
    const app = await startTestApp({ store });
    t.after(async () => {
      await app.close();
      await closeDb();
    });

    const suffix = `${Date.now().toString(36)}${Math.floor(Math.random() * 1e6).toString(36)}`;
    const PASSWORD = 'correct horse battery staple';
    const hash = bcrypt.hashSync(PASSWORD, 4);
    const users = [
      ['owner', 'Owner', 'owner'],
      ['captain', 'Captain', 'captain'],
      ['coorg', 'Coorg', 'coorg'],
      ['viewer', 'Viewer', 'viewer'],
    ];
    const accounts = {};
    for (const [key, name, username] of users) {
      const id = `u_pg_${key}_${suffix}`;
      accounts[key] = { id, name, username: `${username}_${suffix}`, email: `${username}_${suffix}@example.com` };
      await pool.query(
        `INSERT INTO users (id, name, email, password_hash, role, created_at, username, phone_e164, onboarding_completed_at, terms_version, terms_accepted_at)
         VALUES ($1,$2,$3,$4,'player',$5,$6,$7,$5,'v1',$5)`,
        [id, name, accounts[key].email, hash, Date.now(), accounts[key].username, null],
      );
    }

    const login = async (key) => {
      const res = await app.request('POST', '/auth/login', {
        body: { email: accounts[key].email, password: PASSWORD },
      });
      assert.equal(res.status, 200, JSON.stringify(res.body));
      return res.body;
    };
    const owner = await login('owner');
    const captain = await login('captain');
    const coorg = await login('coorg');
    const viewer = await login('viewer');

    const createTeam = async (token, name, shortName) => {
      const res = await app.request('POST', '/teams', { token, body: { name, shortName } });
      assert.equal(res.status, 201, JSON.stringify(res.body));
      const team = res.body.team;
      const players = [];
      for (const [playerName, role] of [
        [`${name} One`, 'batter'],
        [`${name} Two`, 'bowler'],
      ]) {
        const p = await app.request('POST', `/teams/${team.id}/players`, {
          token,
          body: { name: playerName, role },
        });
        assert.equal(p.status, 201, JSON.stringify(p.body));
        players.push(p.body.player);
      }
      return { team, players };
    };

    // 1. Tournament creation + owner permissions.
    const created = await app.request('POST', '/tournaments', {
      token: owner.accessToken,
      body: {
        name: `PG Smoke Cup ${suffix}`,
        city: 'Pune',
        ground: 'Oval',
        capacity: 2,
        matchTypes: ['Limited Overs'],
      },
    });
    assert.equal(created.status, 201, JSON.stringify(created.body));
    const tid = created.body.tournament.id;
    const ownerAccess = await app.request('GET', `/tournaments/${tid}/access`, { token: owner.accessToken });
    assert.equal(ownerAccess.status, 200);
    assert.equal(ownerAccess.body.access.role, 'owner');
    assert.equal(ownerAccess.body.access.canManageMembers, true);
    const members0 = await app.request('GET', `/tournaments/${tid}/members`, { token: owner.accessToken });
    assert.equal(members0.status, 200, JSON.stringify(members0.body));
    assert.equal(members0.body.items.length, 1);
    assert.equal(members0.body.items[0].role, 'owner');

    // Publish + open registration.
    assert.equal(
      (await app.request('POST', `/tournaments/${tid}/publish`, { token: owner.accessToken })).status,
      200,
    );
    assert.equal(
      (await app.request('POST', `/tournaments/${tid}/registration/open`, { token: owner.accessToken })).status,
      200,
    );

    // 2. Member invitations + co-organizer permissions.
    const inviteCo = await app.request('POST', `/tournaments/${tid}/invitations`, {
      token: owner.accessToken,
      body: { role: 'co_organizer', username: accounts.coorg.username, permissions: ['manage_registrations', 'manage_announcements'] },
    });
    assert.equal(inviteCo.status, 201, JSON.stringify(inviteCo.body));
    assert.ok(inviteCo.body.invitation.inviteUrl.endsWith(`/invite/tournament/${inviteCo.body.invitation.token}`));
    const tokenCo = inviteCo.body.invitation.token;
    const acceptedCo = await app.request('POST', `/tournament-invitations/${tokenCo}/accept`, {
      token: coorg.accessToken,
    });
    assert.equal(acceptedCo.status, 200, JSON.stringify(acceptedCo.body));
    assert.equal(acceptedCo.body.membership.role, 'co_organizer');
    assert.deepEqual(acceptedCo.body.membership.permissions.sort(), ['manage_announcements', 'manage_registrations']);
    assert.equal(
      (await app.request('GET', `/tournaments/${tid}/members`, { token: coorg.accessToken })).status,
      403,
    );

    // Invite captain as tournament captain (submit_announcements + team staff).
    const teamA = await createTeam(captain.accessToken, `PG Bravo ${suffix}`, 'PGB');
    const inviteCap = await app.request('POST', `/tournaments/${tid}/invitations`, {
      token: owner.accessToken,
      body: { role: 'captain', userId: accounts.captain.id, teamId: teamA.team.id },
    });
    assert.equal(inviteCap.status, 201, JSON.stringify(inviteCap.body));
    const acceptedCap = await app.request(
      'POST',
      `/tournament-invitations/${inviteCap.body.invitation.token}/accept`,
      { token: captain.accessToken },
    );
    assert.equal(acceptedCap.status, 200, JSON.stringify(acceptedCap.body));
    assert.equal(acceptedCap.body.membership.role, 'captain');

    // 3. Registration + approval + RBAC.
    assert.equal(
      (await app.request('POST', `/teams/${teamA.team.id}/players`, {
        token: viewer.accessToken,
        body: { name: 'Intruder', role: 'batter' },
      })).status,
      403,
    );
    const reg = await app.request('POST', `/tournaments/${tid}/registrations`, {
      token: captain.accessToken,
      body: { teamId: teamA.team.id, playerIds: teamA.players.map((p) => p.id) },
    });
    assert.equal(reg.status, 201, JSON.stringify(reg.body));
    const regId = reg.body.registration.id;
    assert.equal(reg.body.registration.status, 'waitlisted');
    assert.equal(reg.body.registration.waitReason, 'players');
    assert.equal(reg.body.registration.roster.length, 2);

    // Every player registers: the captain claims one, the other uses the link.
    const claimed = await app.request('POST', `/tournaments/${tid}/registrations/${regId}/players/${teamA.players[0].id}/claim`, {
      token: captain.accessToken,
    });
    assert.equal(claimed.status, 200, JSON.stringify(claimed.body));
    const joinByLink = async (playerId, token) => {
      const links = await app.request('POST', `/tournaments/${tid}/registrations/${regId}/player-links`, {
        token: captain.accessToken,
        body: { playerIds: [playerId] },
      });
      assert.equal(links.status, 200, JSON.stringify(links.body));
      const joined = await app.request('POST', `/invitations/${links.body.items[0].inviteUrl.split('/').pop()}/accept`, { token });
      assert.equal(joined.status, 200, JSON.stringify(joined.body));
    };
    await joinByLink(teamA.players[1].id, coorg.accessToken);
    const duplicate = await app.request('POST', `/tournaments/${tid}/registrations`, {
      token: captain.accessToken,
      body: { teamId: teamA.team.id },
    });
    assert.equal(duplicate.status, 409);
    assert.equal(duplicate.body.error.code, 'ALREADY_REGISTERED');

    const approved = await app.request('PATCH', `/tournaments/${tid}/registrations/${regId}`, {
      token: coorg.accessToken,
      body: { status: 'approved', feeStatus: 'paid' },
    });
    assert.equal(approved.status, 200, JSON.stringify(approved.body));
    assert.equal(approved.body.registration.status, 'approved');

    // 4. Squad update + squad lock.
    const p3 = await app.request('POST', `/teams/${teamA.team.id}/players`, {
      token: captain.accessToken,
      body: { name: `PG Bravo Three ${suffix}`, role: 'allRounder' },
    });
    assert.equal(p3.status, 201);
    await joinByLink(p3.body.player.id, owner.accessToken);
    const squadUpdate = await app.request('POST', `/tournaments/${tid}/registrations/${regId}/squad`, {
      token: captain.accessToken,
      body: { playerIds: [...teamA.players.map((p) => p.id), p3.body.player.id] },
    });
    assert.equal(squadUpdate.status, 200, JSON.stringify(squadUpdate.body));
    assert.equal(squadUpdate.body.registration.roster.length, 3);
    assert.equal(
      (await app.request('POST', `/tournaments/${tid}/registrations/${regId}/squad`, {
        token: viewer.accessToken,
        body: { playerIds: teamA.players.map((p) => p.id) },
      })).status,
      403,
    );
    const lockPatch = await app.request('PATCH', `/tournaments/${tid}`, {
      token: owner.accessToken,
      body: { squadLockAt: Date.now() - 1000 },
    });
    assert.equal(lockPatch.status, 200, JSON.stringify(lockPatch.body));
    const locked = await app.request('POST', `/tournaments/${tid}/registrations/${regId}/squad`, {
      token: captain.accessToken,
      body: { playerIds: teamA.players.map((p) => p.id) },
    });
    assert.equal(locked.status, 409);
    assert.equal(locked.body.error.code, 'SQUAD_LOCKED');

    // 5. Announcement approval + publishing + public visibility.
    const submit = await app.request('POST', `/tournaments/${tid}/announcements`, {
      token: captain.accessToken,
      body: { title: `PG Schedule Update ${suffix}`, message: 'Semi-final moved to 3 PM.', category: 'schedule_change' },
    });
    assert.equal(submit.status, 201, JSON.stringify(submit.body));
    assert.equal(submit.body.announcement.status, 'pending_approval');
    const annId = submit.body.announcement.id;
    assert.equal((await app.request('GET', `/tournaments/${tid}/announcements`)).body.items.length, 0);
    const approvedAnn = await app.request('POST', `/tournaments/${tid}/announcements/${annId}/approve`, {
      token: owner.accessToken,
    });
    assert.equal(approvedAnn.status, 200, JSON.stringify(approvedAnn.body));
    assert.equal(approvedAnn.body.announcement.status, 'approved');
    const publishedAnn = await app.request('POST', `/tournaments/${tid}/announcements/${annId}/publish`, {
      token: owner.accessToken,
    });
    assert.equal(publishedAnn.status, 200, JSON.stringify(publishedAnn.body));
    assert.equal(publishedAnn.body.announcement.status, 'published');

    // 6. Public spectator visibility without login.
    const pub = await app.request('GET', `/tournaments/${tid}`);
    assert.equal(pub.status, 200);
    assert.equal(pub.body.tournament.name, `PG Smoke Cup ${suffix}`);
    assert.ok(!JSON.stringify(pub.body).includes(accounts.owner.email));
    const pubAnn = await app.request('GET', `/tournaments/${tid}/announcements`);
    assert.equal(pubAnn.status, 200);
    assert.equal(pubAnn.body.items.length, 1);
    assert.equal(pubAnn.body.items[0].title, `PG Schedule Update ${suffix}`);
    assert.ok(!('rejectionReason' in pubAnn.body.items[0]));
    const pubTeams = await app.request('GET', `/tournaments/${tid}/teams`);
    assert.equal(pubTeams.status, 200);
    assert.equal(pubTeams.body.items.length, 1);
    assert.equal(pubTeams.body.items[0].team.id, teamA.team.id);
    assert.equal(pubTeams.body.items[0].roster.length, 3);
    assert.equal((await app.request('GET', `/tournaments/${tid}/fixtures`)).status, 200);
    assert.equal((await app.request('GET', `/tournaments/${tid}/standings`)).status, 200);

    // Viewer/scorer-style restrictions: viewer cannot manage or announce.
    assert.equal(
      (await app.request('POST', `/tournaments/${tid}/announcements`, {
        token: viewer.accessToken,
        body: { title: 'Not allowed', message: 'Nope' },
      })).status,
      403,
    );
    assert.equal(
      (await app.request('PATCH', `/tournaments/${tid}`, {
        token: coorg.accessToken,
        body: { name: 'Hijack' },
      })).status,
      403,
    );

    // Persisted PG checks: ledger contains 020, owner member row exists.
    const ledger = await pool.query(
      `SELECT filename FROM schema_migrations WHERE filename = '020_tournament_collaboration.sql'`,
    );
    assert.equal(ledger.rowCount, 1);
    const ownerRow = await pool.query(
      `SELECT role, status FROM tournament_members WHERE tournament_id = $1 AND user_id = $2`,
      [tid, accounts.owner.id],
    );
    assert.equal(ownerRow.rows[0]?.role, 'owner');
    assert.equal(ownerRow.rows[0]?.status, 'active');
  },
);
