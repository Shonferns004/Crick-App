import test, { after } from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { CLIP_SECONDS, LEAD_SECONDS, clipOf } from '../../src/v1/highlightRoutes.js';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const PASSWORD = 'correct horse battery staple';
const HASH = bcrypt.hashSync(PASSWORD, 4);
const NOW = 1_800_000_000_000;
const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';

/** Every id gets [tag], so the Postgres run can be repeated on one database. */
const world = (tag) => {
  const id = (name) => `${name}${tag}`;
  return {
    id,
    users: ['org', 'raj', 'out'].map((name) => ({
      id: id(`u_${name}`), name, username: id(name), email: `${id(name)}@example.com`,
    })),
    teams: [['ta', 'Lions'], ['tb', 'Eagles'], ['tc', 'Hawks']].map(([key, name]) => ({
      id: id(key), name, short_name: name.slice(0, 3), color: 1,
    })),
    players: [['p1', 'Asha', 'ta'], ['p2', 'Bina', 'tb'], ['p3', 'Cara', 'tc']].map(([key, name, team]) => ({
      id: id(key), name, team_id: id(team),
    })),
    cup: { id: id('cup'), name: `Test Cup ${tag}`, owner_user_id: id('u_org'), created_by: id('u_org'), state: 'published' },
    matches: [
      { id: id('m1'), team_a_id: id('ta'), team_b_id: id('tb'), status: 'live', tournament: `Test Cup ${tag}`, tournament_id: id('cup'), created_by: id('u_org') },
      // Started outside the schedule: it carries only the tournament's name.
      { id: id('m2'), team_a_id: id('ta'), team_b_id: id('tb'), status: 'live', tournament: `test cup ${tag}`, tournament_id: null, created_by: id('u_out') },
      { id: id('m3'), team_a_id: id('ta'), team_b_id: id('tb'), status: 'live', tournament: `Test Cup ${tag}`, tournament_id: null, created_by: id('u_raj') },
    ],
    innings: { id: id('m1i'), match_id: id('m1'), number: 2, batting_team_id: id('ta'), bowling_team_id: id('tb') },
    // Seven good balls, a wide and one that was taken back come before the marked ball.
    before: Array.from({ length: 9 }, (_, i) => ({
      id: id(`e${i}`), innings_id: id('m1i'), seq: i + 1, batter_id: id('p1'), bowler_id: id('p2'),
      extra_type: i === 3 ? 'wide' : 'none', voided_at: i === 5 ? NOW : null, created_at: NOW,
    })),
    ball: { id: id('b9'), innings_id: id('m1i'), seq: 10, batter_id: id('p1'), non_striker_id: id('p1'), bowler_id: id('p2'), runs_bat: 4, created_at: NOW + 60_000 },
    member: { id: id('tm'), tournament_id: id('cup'), user_id: id('u_raj'), role: 'scorer', status: 'active' },
  };
};

async function memory() {
  const w = world('_m');
  const store = createMemoryStore();
  for (const user of w.users) store.seedUser({ ...user, password_hash: HASH });
  for (const team of w.teams) store.seedTeam(team);
  for (const player of w.players) store.seedPlayer(player);
  store.seedTournament(w.cup);
  for (const match of w.matches) store.seedMatch(match);
  store.__state.innings.push({ ...w.innings });
  store.__state.events.push(...w.before.map((ball) => ({ ...ball })), { ...w.ball });
  store.__state.tournamentMembers.push(w.member);
  return { w, store };
}

let tables;

async function postgres() {
  process.env.DATABASE_URL = TEST_DATABASE_URL;
  process.env.PGSSL = process.env.PGSSL ?? '0';
  const { initDb, pool } = await import('../../src/db.js');
  const { createPgStore } = await import('../../src/v1/store.js');
  await (tables ??= initDb());
  const w = world(`_${Date.now().toString(36)}`);
  const insert = (table, row) => {
    const keys = Object.keys(row);
    return pool.query(
      `INSERT INTO ${table} (${keys.join(', ')}) VALUES (${keys.map((_, i) => `$${i + 1}`).join(', ')})`,
      Object.values(row),
    );
  };
  for (const user of w.users) await insert('users', { ...user, password_hash: HASH, role: 'player', created_at: NOW });
  for (const team of w.teams) await insert('teams', { ...team, created_at: NOW });
  for (const player of w.players) await insert('players', { ...player, role: 'batter', created_at: NOW });
  await insert('tournaments', { ...w.cup, city: '', created_at: NOW });
  for (const match of w.matches) await insert('matches', { ...match, overs: 20, created_at: NOW, updated_at: NOW });
  await insert('innings', w.innings);
  for (const ball of [...w.before, w.ball]) await insert('ball_events', ball);
  await insert('tournament_members', { ...w.member, created_at: NOW, updated_at: NOW });
  return { w, store: createPgStore() };
}

async function start(t, make) {
  const { w, store } = await make();
  const clock = { at: NOW };
  const app = await startTestApp({ store, now: () => clock.at });
  t.after(() => app.close());
  const tokens = {};
  for (const user of w.users) {
    const login = await app.request('POST', '/auth/login', { body: { email: user.email, password: PASSWORD } });
    assert.equal(login.status, 200, JSON.stringify(login.body));
    tokens[user.name] = login.body.accessToken;
  }
  const call = (method, path, who, body) => app.request(method, path, { token: tokens[who], body });
  return { ...w, w, store, clock, app, call };
}

// Open connections would keep the test process alive.
after(async () => {
  if (TEST_DATABASE_URL) await (await import('../../src/db.js')).closeDb();
});

test('the clip starts a little before the ball was entered', () => {
  const row = { happened_at: NOW + 100_000, started_at: NOW, offset_seconds: 5 };
  assert.deepEqual(clipOf(row), {
    start: 100 - LEAD_SECONDS + 5,
    end: 100 - LEAD_SECONDS + 5 + CLIP_SECONDS,
    automatic: true,
  });
  // A ball of the first seconds does not start before the video does.
  assert.equal(clipOf({ happened_at: NOW + 3000, started_at: NOW, offset_seconds: 0 }).start, 0);
  assert.deepEqual(clipOf({ happened_at: NOW, started_at: null }), { start: null, end: null, automatic: true });
  // Beginning and length chosen while scoring.
  assert.deepEqual(clipOf({ ...row, lead_seconds: 30, clip_seconds: 45 }), { start: 75, end: 120, automatic: true });
  assert.deepEqual(clipOf({ ...row, happened_at: NOW + 10_000, lead_seconds: 30, clip_seconds: 45 }), { start: 0, end: 30, automatic: true });
  assert.deepEqual(clipOf({ ...row, happened_at: NOW, lead_seconds: 90, clip_seconds: 20 }), { start: 0, end: 1, automatic: true });
  // A time someone set does not move with the video's correction.
  assert.deepEqual(clipOf({ ...row, start_seconds: 40, end_seconds: 55 }), { start: 40, end: 55, automatic: false });
});

const kinds = [
  ['memory', memory, {}],
  ['Postgres', postgres, { skip: !TEST_DATABASE_URL }],
];

for (const [name, make, options] of kinds) {
  test(`${name}: mark, link, correct and delete`, options, async (t) => {
    const { id, w, clock, call } = await start(t, make);
    const m1 = `/matches/${id('m1')}`;
    const list = async (query = `match=${id('m1')}`) => (await call('GET', `/highlights?${query}`)).body.items;

    // Only the organiser and the scorers.
    const mark = { ballRef: id('b1'), event: 'six', playerId: id('p1'), agoSeconds: 4 };
    assert.equal((await call('POST', `${m1}/highlights`, undefined, mark)).status, 401);
    assert.equal((await call('POST', `${m1}/highlights`, 'out', mark)).status, 403);
    assert.equal((await call('POST', `${m1}/videos`, 'out', { url: 'https://youtu.be/aaaaaaaaaaa' })).status, 403);

    // A ball can be marked before there is a video, also one not saved yet.
    const first = await call('POST', `${m1}/highlights`, 'raj', mark);
    assert.equal(first.status, 201, JSON.stringify(first.body));
    const six = first.body.highlight;
    assert.deepEqual(
      [six.event, six.player.name, six.team.name, six.tournament.id, six.match.teamB, six.video, six.startSeconds],
      ['six', 'Asha', 'Lions', id('cup'), 'Eagles', null, null],
    );
    const again = await call('POST', `${m1}/highlights`, 'org', mark);
    assert.deepEqual([again.status, again.body.highlight.id], [200, six.id], 'the same ball is marked once');
    assert.deepEqual(await list(), [], 'nothing to play yet');
    const own = await call('GET', `${m1}/highlights`, 'raj');
    assert.deepEqual([own.body.canEdit, own.body.items.length, own.body.videos.length], [true, 1, 0]);
    const guest = await call('GET', `${m1}/highlights`);
    assert.deepEqual([guest.body.canEdit, guest.body.items.length], [false, 0]);

    // The stream began 5 minutes before the ball: the waiting one gets its place.
    const added = await call('POST', `${m1}/videos`, 'raj', {
      url: 'https://www.youtube.com/live/aaaaaaaaaaa?si=x', kind: 'live', startedAt: NOW - 304_000,
    });
    assert.equal(added.status, 201, JSON.stringify(added.body));
    const video = added.body.video;
    let [shown] = await list();
    assert.deepEqual(
      [shown.video.youtubeId, shown.startSeconds, shown.endSeconds, shown.automaticTime],
      ['aaaaaaaaaaa', 300 - LEAD_SECONDS, 300 - LEAD_SECONDS + CLIP_SECONDS, true],
    );

    // Without the phone's word the ball's own time in the database is used.
    clock.at = NOW + 120_000;
    const four = (await call('POST', `${m1}/highlights`, 'org', { ballRef: w.ball.id, event: 'four', playerId: id('p1') })).body.highlight;
    assert.equal(four.startSeconds, 364 - LEAD_SECONDS);
    assert.deepEqual([four.over, four.innings], ['1.2', 2], 'wides and balls taken back are not counted');
    assert.deepEqual([six.over, six.innings], [null, null], 'a ball that is not saved has no number yet');
    assert.equal((await call('GET', `${m1}/highlights`, 'raj')).body.now, NOW + 120_000);

    // The stream runs 7 seconds late.
    const late = await call('PATCH', `${m1}/videos/${video.id}`, 'raj', { offsetSeconds: 7 });
    assert.equal(late.body.video.offsetSeconds, 7);
    assert.deepEqual((await list()).map((h) => h.startSeconds), [371 - LEAD_SECONDS, 307 - LEAD_SECONDS]);

    // One ball set by hand; the others stay, or follow when asked.
    const set = await call('PATCH', `/highlights/${six.id}`, 'raj', { startSeconds: 310, endSeconds: 322 });
    assert.deepEqual([set.body.highlight.startSeconds, set.body.highlight.endSeconds, set.body.highlight.automaticTime], [310, 322, false]);
    assert.equal((await list())[0].startSeconds, 371 - LEAD_SECONDS);
    await call('PATCH', `/highlights/${six.id}`, 'raj', { startSeconds: 310, endSeconds: 322, applyToVideo: true });
    assert.equal((await list())[0].startSeconds, 310 + 64, 'four was 64 seconds after the six');

    // Bad input.
    assert.equal((await call('PATCH', `/highlights/${six.id}`, 'raj', { startSeconds: 310, endSeconds: 300 })).status, 422);
    assert.equal((await call('POST', `${m1}/highlights`, 'raj', { event: 'dance', ballRef: 'x' })).status, 422);
    assert.equal((await call('POST', `${m1}/highlights`, 'raj', { event: 'four' })).status, 422);
    assert.equal((await call('POST', `${m1}/highlights`, 'raj', { event: 'four', ballRef: 'x', playerId: id('p3') })).status, 422, 'not in this match');
    assert.equal((await call('POST', `${m1}/videos`, 'raj', { url: 'https://evil.com/watch?v=aaaaaaaaaaa' })).status, 422);
    assert.equal((await call('PATCH', `/highlights/${six.id}`, 'out', { startSeconds: 1 })).status, 403);
    assert.equal((await call('DELETE', `/highlights/${six.id}`, 'out')).status, 403);

    // By hand, without a ball.
    const wicket = await call('POST', `${m1}/highlights`, 'org', { event: 'wicket', playerId: id('p2'), videoId: video.id, startSeconds: 900 });
    assert.deepEqual([wicket.status, wicket.body.highlight.startSeconds, wicket.body.highlight.endSeconds], [201, 900, 900 + CLIP_SECONDS]);

    // A ball with its own beginning and end keeps them, also before the times are worked out.
    const exact = await call('POST', `${m1}/highlights`, 'raj', {
      ballRef: id('e6'), event: 'catch', playerId: id('p2'), startSeconds: 700, endSeconds: 745, agoSeconds: 3,
    });
    assert.deepEqual(
      [exact.status, exact.body.highlight.startSeconds, exact.body.highlight.endSeconds, exact.body.highlight.over],
      [201, 700, 745, '0.5'],
    );
    const long = { ballRef: id('e7'), event: 'four', startSeconds: 10 };
    assert.equal((await call('POST', `${m1}/highlights`, 'raj', { ...long, endSeconds: 10 })).status, 422);
    assert.equal((await call('POST', `${m1}/highlights`, 'raj', { ...long, endSeconds: 311 })).status, 422, 'five minutes at most');
    assert.deepEqual((await list(`match=${id('m1')}&event=wicket,catch`)).map((h) => h.event).sort(), ['catch', 'wicket']);
    assert.deepEqual(await list(`match=${id('m1')}&event=dance`), []);
    assert.deepEqual((await list(`ids=${six.id},hl_gone`)).map((h) => h.id), [six.id]);
    assert.equal((await call('DELETE', `/highlights/${exact.body.highlight.id}`, 'raj')).status, 200);

    // Filters and pages.
    assert.deepEqual((await list(`player=${id('p2')}`)).map((h) => h.event), ['wicket']);
    assert.deepEqual((await list(`team=${id('ta')}`)).map((h) => h.event), ['four', 'six']);
    assert.equal((await list(`tournament=${id('cup')}`)).length, 3);
    const page = (await call('GET', `/highlights?tournament=${id('cup')}&limit=2`)).body;
    assert.equal(page.items.length, 2);
    const next = (await call('GET', `/highlights?tournament=${id('cup')}&limit=2&cursor=${page.nextCursor}`)).body;
    assert.deepEqual([next.items.map((h) => h.id), next.nextCursor], [[six.id], null]);
    const filters = (await call('GET', '/highlights/filters')).body;
    assert.deepEqual(filters.players.filter((p) => p.id === id('p1')), [{ id: id('p1'), name: 'Asha', count: 2 }]);
    assert.ok(filters.tournaments.some((c) => c.id === id('cup') && c.count === 3));
    assert.ok(filters.matches.some((m) => m.id === id('m1') && m.name === 'Lions vs Eagles'));

    // Deleting a highlight, then the video: the rest waits for a new video.
    assert.equal((await call('DELETE', `/highlights/${wicket.body.highlight.id}`, 'raj')).status, 200);
    assert.equal((await list()).length, 2);
    assert.equal((await call('DELETE', `${m1}/videos/${video.id}`, 'raj')).status, 200);
    assert.deepEqual(await list(), []);
    assert.equal((await call('GET', `${m1}/highlights`, 'raj')).body.items.length, 2);
  });

  test(`${name}: the video link on the match page is the highlight video too`, options, async (t) => {
    const { id, clock, call } = await start(t, make);
    const m1 = `/matches/${id('m1')}`;
    const saved = await call('PATCH', `${m1}/video`, 'org', { url: 'https://youtu.be/bbbbbbbbbbb', expectedVersion: 0 });
    assert.equal(saved.status, 200, JSON.stringify(saved.body));
    clock.at = NOW + 10_000;
    await call('PATCH', `${m1}/video`, 'org', { state: 'live', expectedVersion: 1 });
    clock.at = NOW + 70_000;
    const marked = await call('POST', `${m1}/highlights`, 'raj', { ballRef: id('b1'), event: 'four', playerId: id('p1'), agoSeconds: 0 });
    assert.deepEqual(
      [marked.body.highlight.video?.youtubeId, marked.body.highlight.startSeconds],
      ['bbbbbbbbbbb', 60 - LEAD_SECONDS],
    );
    // Ending and going live again keeps the first beginning.
    await call('PATCH', `${m1}/video`, 'org', { state: 'ended', expectedVersion: 2 });
    await call('PATCH', `${m1}/video`, 'org', { state: 'live', expectedVersion: 3 });
    const { videos } = (await call('GET', `${m1}/highlights`, 'raj')).body;
    assert.deepEqual(videos.map((v) => v.startedAt), [NOW + 10_000]);
  });

  test(`${name}: start and end can be chosen before there is a video`, options, async (t) => {
    const { id, call } = await start(t, make);
    const m1 = `/matches/${id('m1')}`;
    const ball = { ballRef: id('b1'), event: 'six', playerId: id('p1'), agoSeconds: 4 };
    const mark = async (clip) => call('POST', `${m1}/highlights`, 'raj', { ...ball, ...clip });
    for (const wrong of [{ leadSeconds: -1 }, { leadSeconds: 301 }, { clipSeconds: 0 }, { clipSeconds: 301 }, { clipSeconds: 'x' }]) {
      assert.equal((await mark(wrong)).status, 422, JSON.stringify(wrong));
    }
    const first = await mark({ leadSeconds: 20, clipSeconds: 35 });
    assert.deepEqual([first.status, first.body.highlight.leadSeconds, first.body.highlight.clipSeconds], [201, 20, 35]);
    // Marked again: the same highlight, with the new clip.
    const again = await mark({ leadSeconds: 15, clipSeconds: 25 });
    assert.deepEqual([again.status, again.body.highlight.id, again.body.highlight.clipSeconds], [200, first.body.highlight.id, 25]);
    await call('POST', `${m1}/videos`, 'raj', { url: 'https://youtu.be/aaaaaaaaaaa', kind: 'live', startedAt: NOW - 304_000 });
    const shown = async () => (await call('GET', `/highlights?match=${id('m1')}`)).body.items[0];
    let clip = await shown();
    assert.deepEqual([clip.startSeconds, clip.endSeconds, clip.automaticTime], [285, 310, true]);
    // Putting this ball right moves the video by its own clip, not the usual one.
    await call('PATCH', `/highlights/${first.body.highlight.id}`, 'raj', { startSeconds: 290, endSeconds: 315, applyToVideo: true });
    clip = await shown();
    assert.deepEqual([clip.startSeconds, clip.endSeconds], [290, 315]);
    const { videos } = (await call('GET', `${m1}/highlights`, 'raj')).body;
    assert.equal(videos[0].offsetSeconds, 5);
  });

  test(`${name}: a recorded video gets its place from one ball`, options, async (t) => {
    const { id, call } = await start(t, make);
    const m1 = `/matches/${id('m1')}`;
    for (const [ball, ago] of [['b1', 600], ['b2', 60]]) {
      await call('POST', `${m1}/highlights`, 'raj', { ballRef: id(ball), event: 'four', playerId: id('p1'), agoSeconds: ago });
    }
    await call('POST', `${m1}/videos`, 'raj', { url: 'https://youtu.be/ccccccccccc', kind: 'recorded' });
    assert.deepEqual((await call('GET', `/highlights?match=${id('m1')}`)).body.items, [], 'its beginning is not known');
    const { items } = (await call('GET', `${m1}/highlights`, 'raj')).body;
    const earlier = items.find((h) => h.ballRef === id('b1'));
    await call('PATCH', `/highlights/${earlier.id}`, 'raj', { startSeconds: 100, applyToVideo: true });
    const shown = (await call('GET', `/highlights?match=${id('m1')}`)).body.items;
    assert.deepEqual(shown.map((h) => h.startSeconds).sort((a, b) => a - b), [100, 640]);
  });

  test(`${name}: a match that only names the tournament counts for its scorers`, options, async (t) => {
    const { id, call } = await start(t, make);
    const body = { ballRef: 'x', event: 'four' };
    const raj = await call('POST', `/matches/${id('m3')}/highlights`, 'raj', body);
    assert.equal(raj.body.highlight.tournament?.id, id('cup'));
    // Anyone can type a tournament's name; that does not put them on its page.
    const out = await call('POST', `/matches/${id('m2')}/highlights`, 'out', body);
    assert.deepEqual([out.status, out.body.highlight.tournament], [201, null]);
  });
}

test('phones that ask at the same time share one read for 30 seconds', async (t) => {
  const { call, clock, store } = await start(t, memory);
  const read = () => call('GET', '/highlights');
  await Promise.all(Array.from({ length: 20 }, read));
  assert.equal(store.__state.highlightReads, 1);
  clock.at += 29_000;
  await read();
  assert.equal(store.__state.highlightReads, 1);
  clock.at += 2_000;
  await read();
  assert.equal(store.__state.highlightReads, 2);
});
