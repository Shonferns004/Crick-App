import assert from 'node:assert/strict';
import test, { after } from 'node:test';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startFakeStorage } from './helpers/fakeStorage.js';
import { startTestApp } from './helpers/testApp.js';
import { MAX_STORIES } from '../../src/v1/storyRoutes.js';
import { yearInnings, yearSpan, yearToShow } from '../../src/v1/yearInnings.js';

const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';
const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);
const HOUR = 60 * 60 * 1000;
const START = Date.parse('2027-01-01T10:00:00+05:30');
const JPEG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(400, 7)]);

/** Puts rows into the store in memory, as into the tables of the database. */
function memory() {
  const store = createMemoryStore();
  const state = store.__state;
  const pair = (list, by, who) => (row) => list.push({ by: row[by], who: row[who] });
  const into = {
    users: (row) => store.seedUser(row),
    follows: pair(state.follows, 'follower_id', 'following_id'),
    user_mutes: pair(state.mutes, 'muter_id', 'muted_id'),
    user_blocks: pair(state.userBlocks, 'blocker_id', 'blocked_id'),
    teams: (row) => state.teams.push(row),
    players: (row) => state.players.push(row),
    match_players: (row) => state.matchPlayers.push(row),
    team_memberships: (row) => store.seedMembership(row),
    matches: (row) => store.seedMatch(row),
    innings: (row) => store.seedInnings(row),
    ball_events: (row) => store.seedEvent(row),
  };
  return {
    store,
    tag: '',
    insert: async (table, row) => into[table](row),
    empty: async (table) => { ({ user_mutes: state.mutes, user_blocks: state.userBlocks })[table].length = 0; },
    setUser: async (id, fields) => Object.assign(state.users.find((u) => u.id === id), fields),
    left: async (owner) => [state.stories.filter((s) => s.user_id === owner).length, state.pictures.filter((p) => p.owner_user_id === owner).length],
    report: async (id) => state.reports.find((r) => r.entity_id === id),
  };
}

let tables;
/** The same with a real database: TEST_DATABASE_URL=postgres://... PGSSL=0 */
async function postgres() {
  process.env.DATABASE_URL = TEST_DATABASE_URL;
  process.env.PGSSL = process.env.PGSSL ?? '0';
  const { initDb, pool } = await import('../../src/db.js');
  const { createPgStore } = await import('../../src/v1/store.js');
  await (tables ??= initDb());
  const tag = `_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 5)}`;
  return {
    store: createPgStore(),
    tag,
    insert: (table, row) => {
      const keys = Object.keys(row);
      return pool.query(
        `INSERT INTO ${table} (${keys.join(', ')}) VALUES (${keys.map((_, i) => `$${i + 1}`).join(', ')})`,
        Object.values(row),
      );
    },
    empty: (table) => pool.query(`DELETE FROM ${table}`),
    setUser: (id, fields) =>
      pool.query(`UPDATE users SET ${Object.keys(fields).map((key, i) => `${key} = $${i + 2}`).join(', ')} WHERE id = $1`, [id, ...Object.values(fields)]),
    left: async (owner) => {
      const { rows } = await pool.query(
        'SELECT (SELECT count(*)::int FROM stories WHERE user_id = $1) AS s, (SELECT count(*)::int FROM pictures WHERE owner_user_id = $1) AS p',
        [owner],
      );
      return [rows[0].s, rows[0].p];
    },
    report: async (id) => (await pool.query('SELECT * FROM content_reports WHERE entity_id = $1', [id])).rows[0],
  };
}
after(async () => {
  if (TEST_DATABASE_URL) await (await import('../../src/db.js')).closeDb();
});

/** Alice, Bob and Cara; Bob follows Alice. */
async function setup(tctx, open, { photos = true } = {}) {
  const db = await open();
  const fake = photos ? await startFakeStorage() : null;
  const id = (name) => `u_${name}${db.tag}`;
  const email = (name) => `${name}${db.tag}@example.com`;
  for (const name of ['Alice', 'Bob', 'Cara']) {
    const low = name.toLowerCase();
    await db.insert('users', {
      id: id(low), name, username: `${low}${db.tag}`, email: email(low), password_hash: PASSWORD_HASH, role: 'player', created_at: START,
    });
  }
  const follow = (by, who) =>
    db.insert('follows', { id: `fol_${by}_${who}${db.tag}`, follower_id: id(by), following_id: id(who), created_at: START });
  await follow('bob', 'alice');
  let clock = START;
  const app = await startTestApp({ store: db.store, now: () => clock, env: fake?.env ?? {} });
  tctx.after(async () => {
    await app.close();
    await fake?.close();
  });
  const login = async (name) =>
    (await app.request('POST', '/auth/login', { body: { email: email(name), password: PASSWORD } })).body.accessToken;
  let tokens = { alice: await login('alice'), bob: await login('bob'), cara: await login('cara') };
  const as = (who) => (method, path, body) => app.request(method, path, { token: tokens[who], body });
  const people = async (who) => (await as(who)('GET', '/stories')).body.people;
  const photo = async (who) => {
    const made = await as(who)('POST', '/pictures', { kind: 'story', mime: 'image/jpeg', bytes: JPEG.length });
    assert.equal(made.status, 201, JSON.stringify(made.body));
    const sent = await fetch(made.body.uploadUrl, { method: 'PUT', body: JPEG, headers: { 'content-type': 'image/jpeg' } });
    assert.equal(sent.status, 200);
    assert.equal((await as(who)('POST', `/pictures/${made.body.id}/complete`)).status, 200);
    return made.body.id;
  };
  return {
    db, app, fake, people, photo, follow, id,
    play: (match) => playMatch(db, id, match),
    alice: as('alice'), bob: as('bob'), cara: as('cara'),
    async advance(ms) {
      clock += ms;
      tokens = { alice: await login('alice'), bob: await login('bob'), cara: await login('cara') };
    },
  };
}

const line = () => `c_${Math.random().toString(36).slice(2, 12)}`;

/** Alice's side: she makes 36 and takes three in three; her side wins by 30. */
async function playMatch(db, user, { id = 'm_1', at = Date.parse('2026-06-10T12:00:00+05:30'), status = 'completed', venue = 'Azad Maidan' } = {}) {
  const t = (name) => `${name}${db.tag}`;
  const first = !db.played;
  db.played = true;
  for (const [team, players] of [['t_a', ['p_alice', 'p_mate']], ['t_b', ['p_bob', 'p_two', 'p_three']]]) {
    if (first) await db.insert('teams', { id: t(team), name: team, short_name: team, created_at: at });
    for (const player of players) {
      if (first) await db.insert('players', { id: t(player), name: `Name ${player.slice(2)}`, team_id: t(team), role: 'batter', created_at: at });
      await db.insert('match_players', { match_id: t(id), team_id: t(team), player_id: t(player) });
    }
  }
  if (first) {
    for (const [name, team] of [['alice', 't_a'], ['bob', 't_b']]) {
      await db.insert('team_memberships', {
        id: t(`tm_${name}`), team_id: t(team), user_id: user(name), player_id: t(`p_${name}`), role: 'player', state: 'active', created_at: at, updated_at: at,
      });
    }
  }
  await db.insert('matches', { id: t(id), team_a_id: t('t_a'), team_b_id: t('t_b'), overs: 20, status, venue, created_at: at, completed_at: at });
  const sides = { match_id: t(id), target: null };
  await db.insert('innings', { ...sides, id: t(`${id}_1`), number: 1, batting_team_id: t('t_a'), bowling_team_id: t('t_b') });
  await db.insert('innings', { ...sides, id: t(`${id}_2`), number: 2, batting_team_id: t('t_b'), bowling_team_id: t('t_a'), target: 37 });
  let seq = 0;
  const ball = (innings, { batter_id, bowler_id, fielder_id = null, ...event }) => {
    seq += 1;
    return db.insert('ball_events', {
      id: t(`${id}_e${seq}`), seq, innings_id: t(`${id}_${innings}`), runs_bat: 0, extra_runs: 0, extra_type: 'none', is_wicket: 0,
      wicket_type: null, batter_id: t(batter_id), bowler_id: t(bowler_id), fielder_id: fielder_id && t(fielder_id),
      dismissed_player_id: event.is_wicket ? t(batter_id) : null, voided_at: null, created_at: at, ...event,
    });
  };
  for (let i = 0; i < 6; i += 1) await ball(1, { batter_id: 'p_alice', bowler_id: 'p_bob', runs_bat: 6 });
  await ball(2, { batter_id: 'p_bob', bowler_id: 'p_alice', runs_bat: 4 });
  await ball(2, { batter_id: 'p_bob', bowler_id: 'p_alice', extra_runs: 1, extra_type: 'wide' });
  await ball(2, { batter_id: 'p_bob', bowler_id: 'p_alice', runs_bat: 1 });
  for (const [batter, how, fielder] of [['p_two', 'bowled'], ['p_three', 'caught', 'p_alice'], ['p_bob', 'lbw']]) {
    await ball(2, { batter_id: batter, bowler_id: 'p_alice', is_wicket: 1, wicket_type: how, fielder_id: fielder ?? null });
  }
  await ball(2, { batter_id: 'p_bob', bowler_id: 'p_mate', is_wicket: 1, wicket_type: 'runOut', fielder_id: 'p_alice' });
  // Taken back by the scorer: counts nowhere.
  await ball(2, { batter_id: 'p_bob', bowler_id: 'p_alice', is_wicket: 1, wicket_type: 'bowled', voided_at: at });
}

test('the year people look back on, in Indian time', () => {
  assert.equal(yearToShow(Date.parse('2026-12-31T23:59:00+05:30')), 2026);
  assert.equal(yearToShow(Date.parse('2027-01-01T00:01:00+05:30')), 2026);
  assert.equal(yearToShow(Date.parse('2027-02-28T23:59:00+05:30')), 2026);
  assert.equal(yearToShow(Date.parse('2027-03-01T00:01:00+05:30')), 2027);
  const [from, to] = yearSpan(2026);
  assert.equal(from, Date.parse('2026-01-01T00:00:00+05:30'));
  assert.equal(to, Date.parse('2027-01-01T00:00:00+05:30') - 1);
});

test('a wide between two wickets ends a hat-trick, and being hurt is not out', () => {
  const ball = (seq, more) => ({
    seq, innings_id: 'i', batter_id: 'x', bowler_id: 'me', runs_bat: 0, extra_runs: 0, extra_type: 'none', is_wicket: 0, ...more,
  });
  const out = { is_wicket: 1, wicket_type: 'bowled' };
  const match = { id: 'm', venue: '' };
  const squads = [{ match_id: 'm', team_id: 'a', player_id: 'me', name: 'Me' }, { match_id: 'm', team_id: 'b', player_id: 'x', name: 'X' }];
  const count = (events, side = 'b') =>
    yearInnings({ playerIds: ['me'], matches: [match], innings: [{ id: 'i', match_id: 'm', number: 1, batting_team_id: side, runs: 0 }], events, squads }).cards;
  const bowling = (events) => count(events).find((c) => c.type === 'bowling');
  assert.equal(bowling([ball(1, out), ball(2, out), ball(3, { extra_type: 'wide', extra_runs: 1 }), ball(4, out)]).hatTricks, 0);
  assert.equal(bowling([1, 2, 3, 4, 5, 6].map((n) => ball(n, out))).hatTricks, 2);
  assert.equal(bowling([1, 2, 3, 4, 5, 6].map((n) => ball(n, out))).fives, 1);
  const hurt = count([{ ...ball(1, { runs_bat: 4, is_wicket: 1, wicket_type: 'retiredHurt' }), batter_id: 'me', bowler_id: 'x', dismissed_player_id: 'me' }], 'a');
  const batting = hurt.find((c) => c.type === 'batting');
  assert.deepEqual([batting.highest, batting.notOut, batting.wins], [4, true, null]);
  assert.ok(!hurt.some((c) => c.type === 'ground'), 'no card without a ground');
});

for (const [where, open, options] of [['memory', memory, {}], ['Postgres', postgres, { skip: !TEST_DATABASE_URL }]]) {
  test(`${where}: the innings of a year are counted from the finished matches`, options, async (tctx) => {
    const { alice, cara, play } = await setup(tctx, open);
    await play();
    await play({ id: 'm_live', status: 'live' });
    await play({ id: 'm_old', at: Date.parse('2025-12-31T23:00:00+05:30') });
    const found = (await alice('GET', '/me/innings')).body;
    assert.equal(found.year, 2026);
    assert.equal(found.matches, 1);
    const card = (type) => found.cards.find((c) => c.type === type);
    assert.deepEqual(found.cards.map((c) => c.type), ['batting', 'bowling', 'fielding', 'ground', 'people']);
    assert.deepEqual(card('batting'), {
      type: 'batting', innings: 1, runs: 36, balls: 6, fours: 0, sixes: 6, thirties: 1, fifties: 0, hundreds: 0,
      highest: 36, notOut: true, wins: { won: 1, of: 1 },
    });
    assert.deepEqual(card('bowling'), {
      type: 'bowling', innings: 1, balls: 5, runs: 6, wickets: 3, dots: 3, threes: 1, fives: 0, hatTricks: 1,
      best: { wickets: 3, runs: 6 }, economy: 7.2, wins: { won: 1, of: 1 },
    });
    assert.deepEqual(card('fielding'), { type: 'fielding', catches: 0, caughtAndBowled: 1, runOuts: 1, stumpings: 0 });
    assert.deepEqual(card('ground'), { type: 'ground', name: 'Azad Maidan', matches: 1, grounds: 1 });
    assert.deepEqual(card('people'), {
      type: 'people', beside: 1, facing: 3,
      partner: { name: 'Name mate', n: 1 }, runsAgainst: { name: 'Name bob', n: 36 }, wicketsOf: { name: 'Name three', n: 1 },
    });
    assert.equal((await alice('GET', '/me/innings?year=2025')).body.matches, 1);
    assert.deepEqual((await alice('GET', '/me/innings?year=2024')).body.cards, []);
    assert.equal((await alice('GET', '/me/innings?year=1999')).status, 422);
    assert.deepEqual((await cara('GET', '/me/innings')).body, { year: 2027, matches: 0, cards: [] });
  });

  test(`${where}: innings are shared with the people who follow, for 24 hours`, options, async (tctx) => {
    const { db, id: user, alice, bob, cara, people, play, advance } = await setup(tctx, open);
    assert.equal((await alice('POST', '/stories', { kind: 'innings' })).body.error.code, 'NO_INNINGS');
    await play();
    const made = await alice('POST', '/stories', { kind: 'innings', cards: [{ type: 'batting', runs: 9999 }] });
    assert.equal(made.status, 201, JSON.stringify(made.body));
    assert.equal(made.body.story.cards[0].runs, 36, 'numbers from the phone are not used');
    const id = made.body.story.id;
    assert.equal(made.body.story.expiresAt - made.body.story.createdAt, 24 * HOUR);

    const [seenByBob] = await people('bob');
    assert.deepEqual([seenByBob.name, seenByBob.me, seenByBob.stories[0].seen], ['Alice', false, false]);
    assert.ok(!('views' in seenByBob.stories[0]), 'only the author sees how many looked');
    assert.deepEqual(await people('cara'), [], 'Cara does not follow Alice');
    assert.equal((await cara('POST', `/stories/${id}/seen`)).status, 404);

    assert.equal((await bob('POST', `/stories/${id}/seen`)).status, 200);
    assert.equal((await bob('PUT', `/stories/${id}/like`)).body.liked, true);
    assert.equal((await alice('PUT', `/stories/${id}/like`)).status, 409);
    const own = (await people('alice'))[0];
    assert.deepEqual([own.me, own.stories[0].views, own.stories[0].likes, own.stories[0].seen], [true, 1, 1, true]);
    assert.equal((await people('bob'))[0].stories[0].liked, true);
    await bob('DELETE', `/stories/${id}/like`);
    assert.deepEqual([(await people('alice'))[0].stories[0].views, (await people('alice'))[0].stories[0].likes], [1, 0]);

    // Sharing them again renews the one story.
    const again = (await alice('POST', '/stories', { kind: 'innings' })).body.story.id;
    assert.deepEqual((await people('alice'))[0].stories.map((s) => s.id), [again]);

    await advance(24 * HOUR - 1);
    assert.equal((await people('bob')).length, 1);
    await advance(2);
    assert.deepEqual(await people('bob'), []);
    assert.deepEqual(await db.left(user('alice')), [1, 0], 'the next clean-up removes it');
  });

  test(`${where}: blocked, muted, private and removed accounts are left out`, options, async (tctx) => {
    const { db, id, follow, alice, people, play } = await setup(tctx, open);
    await play();
    await alice('POST', '/stories', { kind: 'innings' });
    assert.equal((await people('bob')).length, 1);

    await db.insert('user_mutes', { muter_id: id('bob'), muted_id: id('alice'), created_at: START });
    assert.equal((await people('bob')).length, 0);
    await db.empty('user_mutes');
    await db.insert('user_blocks', { blocker_id: id('alice'), blocked_id: id('bob'), created_at: START });
    assert.equal((await people('bob')).length, 0);
    await db.empty('user_blocks');
    await db.setUser(id('alice'), { is_private: 1 });
    assert.equal((await people('bob')).length, 0, 'a private account shows it only to people it follows');
    await follow('alice', 'bob');
    assert.equal((await people('bob')).length, 1);
    await db.setUser(id('alice'), { suspended_at: START });
    assert.equal((await people('bob')).length, 0);
  });

  test(`${where}: a photo is shared once, can be deleted, and leaves the storage`, options, async (tctx) => {
    const { db, app, fake, id: user, alice, bob, cara, people, photo, advance } = await setup(tctx, open);
    const picture = await photo('alice');
    assert.equal((await bob('POST', '/stories', { kind: 'photo', pictureId: picture })).status, 422, 'somebody else’s photo');
    assert.equal((await alice('POST', '/stories', { kind: 'photo', pictureId: picture, caption: 'Call 98765 43210' })).status, 422);
    const made = await alice('POST', '/stories', { kind: 'photo', pictureId: picture, caption: 'Match day' });
    assert.equal(made.status, 201, JSON.stringify(made.body));
    assert.match(made.body.story.pictureUrl, /\/pictures\/pic_[0-9a-f]+\.jpg$/);
    assert.equal(made.body.story.caption, 'Match day');
    assert.equal((await alice('POST', '/stories', { kind: 'photo', pictureId: picture })).status, 409);
    const id = made.body.story.id;
    assert.equal((await bob('DELETE', `/stories/${id}`)).status, 403);
    assert.equal((await cara('DELETE', `/stories/${id}`)).status, 404);

    // An uploaded photo that was never shared.
    await photo('alice');
    assert.equal(fake.state.files.size, 2);
    assert.equal((await alice('DELETE', `/stories/${id}`)).status, 200);
    assert.deepEqual(await people('bob'), []);
    await advance(2 * HOUR);
    await app.background.sweep();
    assert.equal(fake.state.files.size, 0);
    assert.deepEqual(await db.left(user('alice')), [0, 0]);
  });

  test(`${where}: one person has at most ten photos in a story, the first one first`, options, async (tctx) => {
    const { alice, people, photo, advance } = await setup(tctx, open);
    const ids = [];
    for (let i = 0; i < MAX_STORIES; i += 1) {
      if (i === 5) await advance(61_000);
      ids.push((await alice('POST', '/stories', { kind: 'photo', pictureId: await photo('alice') })).body.story.id);
    }
    assert.equal((await alice('POST', '/stories', { kind: 'photo', pictureId: await photo('alice') })).body.error.code, 'TOO_MANY_STORIES');
    const shown = (await people('alice'))[0].stories;
    assert.equal(shown.length, MAX_STORIES);
    assert.ok(shown.every((s, i) => i === 0 || s.createdAt >= shown[i - 1].createdAt));
    assert.ok(shown.slice(0, 5).every((s) => ids.slice(0, 5).includes(s.id)));
  });

  test(`${where}: people with something new come first, and your own before them`, options, async (tctx) => {
    const { follow, people, alice, bob, cara, photo, advance } = await setup(tctx, open);
    await follow('bob', 'cara');
    const share = async (who, call) => (await call('POST', '/stories', { kind: 'photo', pictureId: await photo(who) })).body.story.id;
    await share('alice', alice);
    await advance(1000);
    const newest = await share('cara', cara);
    assert.deepEqual((await people('bob')).map((p) => p.name), ['Cara', 'Alice']);
    await bob('POST', `/stories/${newest}/seen`);
    assert.deepEqual((await people('bob')).map((p) => p.name), ['Alice', 'Cara']);
    await share('bob', bob);
    assert.deepEqual((await people('bob')).map((p) => p.name), ['Bob', 'Alice', 'Cara']);
  });

  test(`${where}: an answer starts a request, and later goes into the chat`, options, async (tctx) => {
    const { alice, bob, play } = await setup(tctx, open);
    await play();
    const { id } = (await alice('POST', '/stories', { kind: 'innings' })).body.story;
    const answer = (text) => bob('POST', `/stories/${id}/messages`, { text, clientId: line() });
    const asked = await answer('Well played!');
    assert.equal(asked.status, 201, JSON.stringify(asked.body));
    assert.equal(asked.body.conversation.tournament.name, 'Story');
    const chat = asked.body.conversation.id;
    assert.equal((await answer('Hello?')).body.error.code, 'REQUEST_PENDING');
    assert.equal((await alice('POST', `/conversations/${chat}/accept`)).status, 200);
    const next = await answer('What a year');
    assert.equal(next.status, 201, JSON.stringify(next.body));
    assert.equal(next.body.message.text, 'Story: What a year');
    const read = (await alice('GET', `/conversations/${chat}`)).body;
    assert.deepEqual(read.messages.map((m) => m.text), ['Well played!', 'Story: What a year']);
    assert.equal((await alice('POST', `/stories/${id}/messages`, { text: 'Me', clientId: line() })).status, 409);
  });

  test(`${where}: a reported story reaches the admin and can be taken down`, options, async (tctx) => {
    const { db, alice, bob, people, play } = await setup(tctx, open);
    await play();
    const { id } = (await alice('POST', '/stories', { kind: 'innings' })).body.story;
    assert.equal((await bob('POST', `/stories/${id}/report`, { reason: 'Not nice' })).status, 201);
    assert.equal((await bob('POST', `/stories/${id}/report`, { reason: 'Not nice' })).status, 200);
    const report = await db.report(id);
    assert.deepEqual([report.entity_type, report.context.reportedName, report.context.caption], ['story', 'Alice', 'Cricket year 2026']);
    await db.store.endStory(id, START);
    assert.deepEqual(await people('bob'), []);
  });

  test(`${where}: a server without photo storage still shares innings`, options, async (tctx) => {
    const { alice, bob, play } = await setup(tctx, open, { photos: false });
    await play();
    assert.equal((await alice('GET', '/stories')).body.canUpload, false);
    assert.equal((await alice('POST', '/stories', { kind: 'photo', pictureId: 'pic_1' })).status, 503);
    assert.equal((await alice('POST', '/stories', { kind: 'innings' })).status, 201);
    assert.equal((await bob('GET', '/stories')).body.people.length, 1);
    assert.equal((await alice('POST', '/stories', { kind: 'film' })).status, 422);
  });
}
