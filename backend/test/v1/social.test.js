import assert from 'node:assert/strict';
import test, { after } from 'node:test';
import bcrypt from 'bcryptjs';
import { ApiError } from '../../src/v1/http.js';
import { createMediaStorage, pictureType } from '../../src/v1/mediaStorage.js';
import { ASK_AGAIN_MS, REQUESTS_PER_DAY } from '../../src/v1/messageRoutes.js';
import { createSharedCache } from '../../src/v1/sharedCache.js';
import { startFakeStorage } from './helpers/fakeStorage.js';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';
const PASSWORD = 'password123';
const HASH = bcrypt.hashSync(PASSWORD, 4);
const NOW = 1_790_000_000_000;
const DAY = 86_400_000;
const ADMIN_KEY = 'shared-admin-key-for-tests';
const JPEG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(400, 7)]);

/** An organiser with cups, a captain whose team played, and people who did not. */
function world(tag) {
  const id = (name) => `${name}${tag}`;
  const user = (name, phone = null) => ({ id: id(name), name, email: `${name}${tag}@example.com`, username: id(name), phone_e164: phone });
  const cup = (n, extra = {}) => ({
    id: id(`cup${n}`), name: `Cup ${n}${tag}`, created_by: id('org'), owner_user_id: id('org'), state: 'published', ...extra,
  });
  const digits = String(Date.now() + Math.floor(Math.random() * 1e6)).slice(-9);
  return {
    id,
    users: [user('org', `+919${digits}`), user('raj', `+918${digits}`), user('amy'), user('pic')],
    teams: [{ id: id('ta'), name: 'Lions', short_name: 'LIO', owner_user_id: id('raj') }, { id: id('tb'), name: 'Tigers', short_name: 'TIG' }],
    cups: [cup(1), cup(2), cup(3, { state: 'draft' }), ...Array.from({ length: 10 }, (_, i) => cup(10 + i))],
    match: {
      id: id('m1'), team_a_id: id('ta'), team_b_id: id('tb'), overs: 20, status: 'live', tournament_id: id('cup1'), tournament: `Cup 1${tag}`,
    },
    registration: { id: id('reg'), tournament_id: id('cup1'), team_id: id('ta'), submitted_by: id('raj'), status: 'approved' },
    member: { id: id('mem'), tournament_id: id('cup1'), user_id: id('pic'), role: 'co_organizer', status: 'active' },
    permission: { id: id('per'), tournament_member_id: id('mem'), permission_key: 'manage_gallery', granted: true },
    innings: { id: id('i1'), match_id: id('m1'), number: 1, batting_team_id: id('ta'), bowling_team_id: id('tb') },
    ball: { id: id('b1'), innings_id: id('i1'), seq: 1, batter_id: 'x', bowler_id: 'y', runs_bat: 4, extra_runs: 0, extra_type: 'none', is_wicket: 0, created_at: NOW },
  };
}

async function memory() {
  const w = world('');
  const store = createMemoryStore();
  for (const user of w.users) store.seedUser({ ...user, password_hash: HASH });
  store.__state.teams.push(...structuredClone(w.teams));
  for (const cup of w.cups) store.seedTournament({ ...cup, created_at: NOW });
  store.seedMatch(w.match);
  store.__state.registrations.push({ ...w.registration });
  store.__state.tournamentMembers.push({ ...w.member });
  store.__state.tournamentPermissions.push({ ...w.permission });
  store.__state.innings.push({ ...w.innings });
  store.__state.events.push({ ...w.ball });
  return { w, store };
}

let tables;
async function postgres() {
  process.env.DATABASE_URL = TEST_DATABASE_URL;
  process.env.PGSSL = process.env.PGSSL ?? '0';
  const { initDb, pool } = await import('../../src/db.js');
  const { createPgStore } = await import('../../src/v1/store.js');
  await (tables ??= initDb());
  const w = world(`_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 5)}`);
  const insert = (table, row) => {
    const keys = Object.keys(row);
    return pool.query(
      `INSERT INTO ${table} (${keys.join(', ')}) VALUES (${keys.map((_, i) => `$${i + 1}`).join(', ')})`,
      Object.values(row),
    );
  };
  for (const user of w.users) await insert('users', { ...user, password_hash: HASH, role: 'player', created_at: NOW });
  for (const team of w.teams) await insert('teams', { ...team, created_at: NOW });
  for (const cup of w.cups) await insert('tournaments', { ...cup, created_at: NOW });
  await insert('matches', { ...w.match, created_at: NOW, updated_at: NOW });
  await insert('innings', w.innings);
  await insert('ball_events', w.ball);
  await insert('tournament_registrations', { ...w.registration, created_at: NOW, updated_at: NOW });
  await insert('tournament_members', { ...w.member, created_at: NOW, updated_at: NOW });
  await insert('tournament_permissions', { ...w.permission, updated_at: NOW });
  return { w, store: createPgStore() };
}

after(async () => {
  if (TEST_DATABASE_URL) await (await import('../../src/db.js')).closeDb();
});

async function start(t, make, options = {}) {
  const { w, store } = await make();
  const clock = { at: NOW };
  const app = await startTestApp({ store, now: () => clock.at, mediaStorage: null, env: { ADMIN_KEY }, ...options });
  t.after(() => app.close());
  const tokens = {};
  for (const user of w.users) {
    const login = await app.request('POST', '/auth/login', { body: { email: user.email, password: PASSWORD } });
    assert.equal(login.status, 200, JSON.stringify(login.body));
    tokens[user.name] = login.body.accessToken;
  }
  let n = 0;
  const clientId = () => `client-${String((n += 1)).padStart(6, '0')}`;
  const call = (method, path, who, body) => app.request(method, path, { token: tokens[who], body });
  return { ...w, w, store, clock, app, call, clientId };
}

/** Notifications are written after the answer; this waits for them. */
async function soon(check) {
  for (let i = 0; i < 100; i += 1) {
    if (await check()) return;
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
  assert.fail('it did not happen in time');
}

const stores = [
  ['memory', memory, {}],
  ['Postgres', postgres, { skip: !TEST_DATABASE_URL }],
];

for (const [name, make, options] of stores) {
  test(`${name}: ask, accept, chat, read, share a number`, options, async (t) => {
    const { id, call, clientId } = await start(t, make);
    const cup = `/tournaments/${id('cup1')}/messages`;
    const first = { text: 'Is there a slot left?', clientId: clientId() };

    assert.equal((await call('POST', cup, undefined, first)).status, 401);
    assert.equal((await call('POST', cup, 'org', first)).body.error.code, 'OWN_TOURNAMENT');
    assert.equal((await call('POST', `/tournaments/${id('cup3')}/messages`, 'raj', first)).status, 404, 'drafts are private');
    assert.equal((await call('POST', cup, 'raj', { ...first, text: 'See www.spam.example' })).status, 422, 'no links in a request');
    assert.equal((await call('POST', cup, 'raj', { ...first, text: '   ' })).status, 422);

    const asked = await call('POST', cup, 'raj', first);
    assert.equal(asked.status, 201, JSON.stringify(asked.body));
    const chat = `/conversations/${asked.body.conversation.id}`;
    assert.deepEqual(
      [asked.body.conversation.status, asked.body.conversation.canSend, asked.body.conversation.other.name],
      ['pending', false, 'org'],
    );
    // The phone lost the answer and sends the same request again.
    assert.equal((await call('POST', cup, 'raj', first)).status, 200);
    const second = await call('POST', cup, 'raj', { text: 'Hello?', clientId: clientId() });
    assert.deepEqual([second.status, second.body.error.code], [409, 'REQUEST_PENDING']);
    assert.equal(second.body.error.details.conversationId, asked.body.conversation.id);

    assert.equal((await call('GET', '/me/unread', 'org')).body.requests, 1);
    await soon(async () => (await call('GET', '/me/unread', 'org')).body.notifications === 1);
    const waiting = (await call('GET', '/conversations?box=requests', 'org')).body.items;
    assert.deepEqual(waiting.map((c) => [c.lastMessage, c.other.name, c.whatsapp.otherNumber]), [[first.text, 'raj', null]]);
    assert.deepEqual((await call('GET', '/conversations', 'org')).body.items, [], 'a request is not a chat yet');

    // Nobody else sees or answers it.
    assert.equal((await call('GET', chat, 'amy')).status, 404);
    assert.equal((await call('POST', `${chat}/accept`, 'raj')).status, 403);
    assert.equal((await call('POST', `${chat}/messages`, 'org', { text: 'Yes', clientId: clientId() })).body.error.code, 'REQUEST_PENDING');

    assert.equal((await call('POST', `${chat}/accept`, 'org')).body.conversation.status, 'accepted');
    assert.equal((await call('POST', `${chat}/accept`, 'org')).status, 200, 'a second tap is fine');
    await soon(async () => (await call('GET', '/me/unread', 'raj')).body.notifications === 1);

    const reply = { text: 'Yes, two slots. www.example.com', clientId: clientId() };
    const sent = await call('POST', `${chat}/messages`, 'org', reply);
    assert.deepEqual([sent.status, sent.body.message.seq], [201, 2]);
    // Sent again at the same moment from a bad connection: saved once.
    const repeated = await Promise.all([1, 2, 3].map(() => call('POST', `${chat}/messages`, 'org', reply)));
    assert.deepEqual(repeated.map((r) => [r.status, r.body.message.id]), Array(3).fill([200, sent.body.message.id]));
    const same = { text: 'At the same time', clientId: clientId() };
    const race = await Promise.all([1, 2, 3, 4].map(() => call('POST', `${chat}/messages`, 'org', same)));
    assert.equal(new Set(race.map((r) => r.body.message.id)).size, 1);

    let unread = (await call('GET', '/me/unread', 'raj')).body;
    assert.equal(unread.messages, 1, 'chats with something new are counted, not messages');
    await soon(async () => (await call('GET', '/me/unread', 'raj')).body.notifications === 2);
    const fresh = (await call('GET', `${chat}?after=1`, 'raj')).body;
    assert.deepEqual(fresh.messages.map((m) => [m.seq, m.text, m.fromMe]), [[2, reply.text, false], [3, same.text, false]]);
    assert.equal(fresh.conversation.unread, 2);
    await call('POST', `${chat}/read`, 'raj', { seq: 3 });
    unread = (await call('GET', '/me/unread', 'raj')).body;
    assert.deepEqual([unread.messages, unread.notifications], [0, 0]);
    assert.deepEqual((await call('GET', `${chat}?after=3`, 'raj')).body.messages, []);
    assert.deepEqual((await call('GET', `${chat}?limit=2`, 'raj')).body.messages.map((m) => m.seq), [2, 3]);
    assert.deepEqual((await call('GET', `${chat}?before=2`, 'raj')).body.messages.map((m) => m.seq), [1]);

    // A number is seen only after its owner shares it, and no longer when they stop.
    const numberFor = async (who) => (await call('GET', chat, who)).body.conversation.whatsapp;
    assert.deepEqual(await numberFor('raj'), { sharedByMe: false, otherNumber: null });
    assert.equal((await call('PUT', `${chat}/whatsapp`, 'org', { share: true })).status, 200);
    assert.match((await numberFor('raj')).otherNumber, /^\+91/);
    assert.deepEqual(await numberFor('org'), { sharedByMe: true, otherNumber: null }, 'one side agreeing shows one number');
    assert.equal((await call('GET', `${chat}?after=3`, 'raj')).body.messages[0].kind, 'whatsapp');
    await call('PUT', `${chat}/whatsapp`, 'org', { share: false });
    assert.equal((await numberFor('raj')).otherNumber, null);
  });

  test(`${name}: reject, block, report and the daily limit`, options, async (t) => {
    const { id, call, clock, clientId, store } = await start(t, make);
    const ask = (cup, who = 'amy', text = 'Hello') => call('POST', `/tournaments/${id(cup)}/messages`, who, { text, clientId: clientId() });
    const first = await ask('cup1');
    const chat = `/conversations/${first.body.conversation.id}`;
    assert.equal((await call('POST', `${chat}/reject`, 'org')).status, 200);
    const again = await ask('cup1');
    assert.deepEqual([again.body.error.code, again.body.error.details.askAgainAt], ['REQUEST_REJECTED', NOW + ASK_AGAIN_MS]);
    clock.at += ASK_AGAIN_MS + 1;
    assert.equal((await store.getConversation(first.body.conversation.id, id('amy'))).status, 'rejected');
    clock.at = NOW + 1000; // sign-ins are short, so the rest stays close to now

    // Two taps on two phones: one request.
    const both = await Promise.all([ask('cup2'), ask('cup2')]);
    assert.deepEqual(both.map((r) => r.status).sort(), [201, 409]);

    clock.at += 61_000;
    const statuses = [];
    for (let i = 0; i < REQUESTS_PER_DAY - 1; i += 1) {
      const row = await store.requestConversation({
        id: id(`c${i}`), messageId: id(`x${i}`), tournamentId: id(`cup${10 + i}`), tournamentName: 'Cup', requesterId: id('amy'),
        organiserId: id('org'), body: 'Hi', clientId: `bulk-${i}-000`, at: clock.at, dayLimit: REQUESTS_PER_DAY, askAgainMs: ASK_AGAIN_MS,
      });
      statuses.push(row.stopped ?? 'sent');
    }
    assert.deepEqual(statuses, [...Array(REQUESTS_PER_DAY - 2).fill('sent'), 'limit']);

    // Reported and blocked in one step; the admin sees what was written.
    const other = `/conversations/${both.find((r) => r.status === 201).body.conversation.id}`;
    const reported = await call('POST', `${other}/report`, 'org', { reason: 'Spam', block: true });
    assert.equal(reported.status, 201);
    assert.deepEqual([reported.body.conversation.blockedByMe, reported.body.conversation.canSend], [true, false]);
    assert.equal((await call('POST', `${other}/report`, 'org', { reason: 'Spam' })).status, 200, 'one open report per person');
    const report = (await store.listReports({ status: 'open', limit: 100 })).find((r) => r.entity_id === other.split('/').pop());
    assert.deepEqual(report.context.messages.map((m) => [m.from, m.text]), [['reported', 'Hello']]);
    assert.equal((await call('GET', '/me/unread', 'org')).body.requests, 0, 'a blocked person is not counted');

    await call('POST', `${other}/accept`, 'org');
    const refused = await call('POST', `${other}/messages`, 'amy', { text: 'Hi', clientId: clientId() });
    assert.equal(refused.status, 403);
    assert.doesNotMatch(refused.body.error.message, /block/i, 'they are not told why');
    assert.equal((await call('POST', `${other}/messages`, 'org', { text: 'Hi', clientId: clientId() })).body.error.code, 'BLOCKED_BY_YOU');
    await call('DELETE', `${other}/block`, 'org');
    assert.equal((await call('POST', `${other}/messages`, 'amy', { text: 'Hi', clientId: clientId() })).status, 201);
    assert.equal((await call('PUT', `${other}/whatsapp`, 'amy', { share: true })).body.error.code, 'NO_PHONE');
  });

  test(`${name}: the gallery takes real photos only, and cleans up`, options, async (t) => {
    const files = await startFakeStorage();
    t.after(() => files.close());
    const storage = createMediaStorage({ env: files.env, logger: { log() {} } });
    const { id, call, app, clock, clientId, store } = await start(t, make, { mediaStorage: storage });
    const gallery = `/tournaments/${id('cup1')}/media`;
    const photo = (extra = {}) => ({ clientId: clientId(), mime: 'image/jpeg', bytes: JPEG.length, width: 1600, height: 900, ...extra });
    const put = (url, body = JPEG, type = 'image/jpeg') => fetch(url, { method: 'PUT', body, headers: { 'content-type': type } });
    const uploads = (who, list) => call('POST', `${gallery}/uploads`, who, { files: list });

    assert.equal((await uploads('raj', [photo()])).status, 403, 'a captain cannot add photos');
    assert.equal((await uploads('org', [photo({ mime: 'image/svg+xml' })])).status, 422);
    assert.equal((await uploads('org', [photo({ bytes: 9_000_000 })])).status, 422);
    assert.equal((await uploads('org', Array.from({ length: 11 }, () => photo()))).status, 422);

    const list = [photo({ caption: 'Final' }), photo()];
    const links = await uploads('pic', list);
    assert.equal(links.status, 201, JSON.stringify(links.body));
    assert.deepEqual([files.state.bucket.public, files.state.bucket.file_size_limit], [true, 5 * 1024 * 1024]);
    // Asked again after a lost answer: the same two photos.
    const again = await uploads('pic', list);
    assert.deepEqual(new Set(again.body.items.map((i) => i.id)), new Set(links.body.items.map((i) => i.id)));

    const item = links.body.items.find((i) => i.clientId === list[0].clientId);
    const done = `${gallery}/${item.id}/complete`;
    assert.equal((await call('POST', done, 'pic')).body.error.code, 'UPLOAD_MISSING');
    assert.equal((await put(item.uploadUrl)).status, 200);
    assert.equal((await put(item.thumbUploadUrl)).status, 200);
    assert.deepEqual((await call('GET', gallery)).body.items, [], 'nothing is shown before it is checked');
    assert.equal((await call('POST', done, 'pic')).status, 200);
    assert.equal((await call('POST', done, 'pic')).status, 200, 'sending "done" twice is fine');
    const shown = (await call('GET', gallery)).body.items;
    assert.deepEqual(shown.map((p) => [p.caption, p.width, p.addedBy]), [['Final', 1600, 'pic']]);
    assert.equal((await fetch(shown[0].thumbUrl)).status, 200);

    // A page dressed up as a photo is thrown away.
    const fake = links.body.items.find((i) => i.id !== item.id);
    await put(fake.uploadUrl, Buffer.from('<html><script>alert(1)</script></html>'));
    await put(fake.thumbUploadUrl);
    assert.equal((await call('POST', `${gallery}/${fake.id}/complete`, 'pic')).status, 422);

    assert.equal((await call('GET', gallery, 'pic')).body.canEdit, true);
    assert.equal((await call('GET', gallery, 'raj')).body.canEdit, false);
    assert.equal((await call('POST', `${gallery}/${item.id}/report`, 'amy', { reason: 'Not cricket' })).status, 201);
    assert.equal((await call('DELETE', `${gallery}/${item.id}`, 'amy')).status, 403);
    assert.equal((await call('DELETE', `/tournaments/${id('cup2')}/media/${item.id}`, 'org')).status, 404);

    // An admin sees the photo that was reported and takes it down.
    const admin = (method, path, body) => app.request(method, path, { headers: { 'x-admin-key': ADMIN_KEY }, body });
    const second = photo({ caption: 'Rude' });
    const [bad] = (await uploads('pic', [second])).body.items;
    await put(bad.uploadUrl);
    await put(bad.thumbUploadUrl);
    assert.equal((await call('POST', `${gallery}/${bad.id}/complete`, 'pic')).status, 200);
    await call('POST', `${gallery}/${bad.id}/report`, 'amy', { reason: 'Rude picture' });
    const reports = (await admin('GET', '/admin/moderation/reports?status=open')).body.items;
    const report = reports.find((r) => r.entityId === bad.id);
    assert.equal(report.context.caption, 'Rude');
    assert.equal((await fetch(report.context.thumbUrl || report.context.url)).status, 200);
    assert.equal((await admin('PATCH', `/admin/moderation/reports/${report.id}`, { status: 'resolved', hideContent: true })).status, 200);
    clock.at += 60_000;
    assert.deepEqual((await call('GET', gallery)).body.items.map((p) => p.id), [item.id]);
    clock.at -= 60_000;

    // Uploads that never finish go after six hours.
    const [unfinished] = (await uploads('org', [photo()])).body.items;
    await put(unfinished.uploadUrl);
    assert.equal((await call('DELETE', `${gallery}/${item.id}`, 'org')).status, 200);
    assert.deepEqual((await call('GET', gallery)).body.items, [], 'gone at once, not after the cache');
    await soon(async () => !(await store.getMedia(item.id)));
    clock.at += 7 * 3_600_000;
    await app.background.gallery.cleanUp();
    // The files go a moment after their rows.
    await soon(() => files.files.size === 0);

    // Storage that is down is said plainly, and works again afterwards.
    clock.at = NOW + 1000;
    files.state.down = true;
    assert.equal((await uploads('org', [photo()])).status, 503);
    files.state.down = false;
    assert.equal((await uploads('org', [photo()])).status, 201);
  });

  test(`${name}: views, insights, organiser page and reviews`, options, async (t) => {
    const { id, call, app, clock } = await start(t, make);
    const cup = `/tournaments/${id('cup1')}`;
    for (const who of ['raj', 'raj', 'amy']) await call('POST', `${cup}/view`, who);
    for (const deviceId of ['phone-1', 'phone-1', 'phone-2']) await call('POST', `${cup}/view`, undefined, { deviceId });
    await call('POST', `/matches/${id('m1')}/view`, 'raj');
    await call('POST', '/tournaments/not-there/view', 'raj');
    await call('POST', `${cup}/follow`, 'amy');
    await app.background.views.flush();
    clock.at += DAY / 24;
    await call('POST', `${cup}/view`, 'raj');
    await app.background.views.flush();
    const summary = (await call('GET', `${cup}/summary`, 'raj')).body;
    assert.equal(summary.viewCount, 4, 'each person once a day');
    assert.deepEqual([summary.followerCount, summary.isFollowing, summary.canMessage], [1, false, true]);
    assert.equal((await call('GET', `${cup}/summary`, 'org')).body.canMessage, false);

    clock.at = NOW + 1000;
    assert.equal((await call('GET', `${cup}/insights`, 'raj')).status, 403);
    const insights = (await call('GET', `${cup}/insights`, 'org')).body;
    assert.equal(insights.days.length, 30);
    assert.deepEqual([insights.days.at(-1).views, insights.days.at(-1).followers], [4, 1]);
    assert.deepEqual(insights.topMatches, [{ id: id('m1'), teamA: 'Lions', teamB: 'Tigers', views: 1 }]);
    assert.deepEqual([insights.registrations.approved, insights.totals.followers], [1, 1]);

    const page = `/organisers/${id('org')}`;
    assert.equal((await call('GET', `/organisers/${id('raj')}`)).status, 404, 'only organisers have this page');
    const asRaj = (await call('GET', page, 'raj')).body;
    assert.deepEqual([asRaj.canReview, asRaj.myReview, asRaj.organiser.rating], [true, null, null]);
    assert.equal(asRaj.organiser.tournamentsOrganised, 12, 'drafts are not counted');
    assert.doesNotMatch(JSON.stringify(asRaj), /\+91|@example/, 'no number or email');
    assert.equal((await call('GET', page, 'amy')).body.canReview, false);

    assert.equal((await call('PUT', `${page}/review`, 'amy', { rating: 1 })).status, 403, 'only teams that played');
    assert.equal((await call('PUT', `${page}/review`, 'org', { rating: 5 })).status, 403);
    assert.equal((await call('PUT', `${page}/review`, 'raj', { rating: 6 })).status, 422);
    await call('PUT', `${page}/review`, 'raj', { rating: 2, text: 'Late start' });
    await call('PUT', `${page}/review`, 'raj', { rating: 4, text: 'Well run' });
    const rated = (await call('GET', page, 'raj')).body;
    assert.deepEqual([rated.organiser.rating, rated.organiser.reviewCount, rated.myReview.rating], [4, 1, 4]);
    const reviews = (await call('GET', `${page}/reviews`)).body.items;
    assert.deepEqual(reviews.map((r) => [r.rating, r.text, r.reviewer.name]), [[4, 'Well run', 'raj']]);
    assert.equal((await call('POST', `/organiser-reviews/${reviews[0].id}/report`, 'org', { reason: 'Not true' })).status, 201);
    const cups = (await call('GET', `${page}/tournaments?limit=5`)).body;
    assert.deepEqual([cups.items.length, cups.nextOffset], [5, 5]);
    await call('DELETE', `${page}/review`, 'raj');
    assert.equal((await call('GET', page)).body.organiser.reviewCount, 0);

    // Hidden by an admin: gone from the list and from the average.
    const admin = (method, path, body) => app.request(method, path, { headers: { 'x-admin-key': ADMIN_KEY }, body });
    await call('PUT', `${page}/review`, 'raj', { rating: 1, text: 'Rude words' });
    const [rude] = (await call('GET', `${page}/reviews`)).body.items;
    await call('POST', `/organiser-reviews/${rude.id}/report`, 'org', { reason: 'Rude words' });
    const report = (await admin('GET', '/admin/moderation/reports?status=open')).body.items.find((r) => r.entityId === rude.id);
    assert.deepEqual([report.context.rating, report.context.text], [1, 'Rude words']);
    assert.equal((await admin('PATCH', `/admin/moderation/reports/${report.id}`, { status: 'resolved', hideContent: true })).status, 200);
    clock.at += 2 * 60_000;
    assert.deepEqual((await call('GET', `${page}/reviews`)).body.items, []);
    assert.equal((await call('GET', page)).body.organiser.rating, null);

    const score = (await call('GET', `/matches/${id('m1')}/score`)).body;
    assert.deepEqual([score.teams, score.statusText], [[{ name: 'Lions', score: '4/0 (0.1)' }, { name: 'Tigers', score: '' }], 'Live']);
    assert.equal((await call('GET', '/matches/none/score')).status, 404);
  });
}

test('message notifications can be switched off', async (t) => {
  const { id, call, clientId, store } = await start(t, memory);
  await call('PATCH', '/me/notification-preferences', 'org', { categories: { messages: false } });
  await call('POST', `/tournaments/${id('cup1')}/messages`, 'raj', { text: 'Hello', clientId: clientId() });
  await new Promise((resolve) => setTimeout(resolve, 50));
  assert.equal(store.__state.notifications.length, 0);
  assert.equal((await call('GET', '/me/unread', 'org')).body.requests, 1, 'the request still waits');
});

test('writing too fast is stopped for one person only', async (t) => {
  const { id, call, clientId } = await start(t, memory);
  const { conversation } = (await call('POST', `/tournaments/${id('cup1')}/messages`, 'raj', { text: 'Hello', clientId: clientId() })).body;
  await call('POST', `/conversations/${conversation.id}/accept`, 'org');
  const send = (who) => call('POST', `/conversations/${conversation.id}/messages`, who, { text: 'Hi', clientId: clientId() });
  const statuses = [];
  for (let i = 0; i < 31; i += 1) statuses.push((await send('raj')).status);
  assert.deepEqual([statuses[29], statuses[30]], [201, 429]);
  assert.equal((await send('org')).status, 201);
});

test('page views are saved together, and kept while the database is away', async (t) => {
  const { id, call, app, store } = await start(t, memory);
  const add = store.addViews;
  store.addViews = async () => {
    throw new Error('away');
  };
  await Promise.all(Array.from({ length: 50 }, (_, i) => call('POST', `/tournaments/${id('cup1')}/view`, undefined, { deviceId: `p${i}` })));
  await app.background.views.flush();
  assert.equal(await store.countViews('tournament', id('cup1')), 0);
  store.addViews = add;
  await app.background.views.flush();
  assert.deepEqual([await store.countViews('tournament', id('cup1')), store.__state.viewWrites], [50, 1]);
});

test('a slow message database does not hold up a ball or a registration', async (t) => {
  const { id, call, clientId, store } = await start(t, memory);
  store.notifyMessage = () => new Promise(() => {});
  const at = Date.now();
  await call('POST', `/tournaments/${id('cup1')}/messages`, 'raj', { text: 'Hello', clientId: clientId() });
  assert.ok(Date.now() - at < 1000, 'the sender does not wait for the notification');
});

test('a shared read forgets failures and changes', async () => {
  let at = 0;
  let reads = 0;
  const cache = createSharedCache({ ttlMs: 100, now: () => at });
  const read = async () => {
    reads += 1;
    return reads;
  };
  assert.deepEqual(await Promise.all([cache.get('a b', read), cache.get('a b', read)]), [1, 1]);
  at = 99;
  assert.equal(await cache.get('a b', read), 1);
  cache.forget('a ');
  assert.equal(await cache.get('a b', read), 2);
  at = 300;
  const fails = async () => Promise.reject(new Error('no'));
  await assert.rejects(cache.get('new', fails));
  assert.equal(await cache.get('new', read), 3, 'the failure is not kept');
  assert.equal(await cache.get('a b', fails), 2, 'the last value while the server is busy');
  at = 500;
  await assert.rejects(cache.get('a b', async () => Promise.reject(ApiError.notFound())), 'what is gone is gone');
  assert.equal(await cache.get('a b', read), 4);
  at = 500 + 11 * 60_000;
  await assert.rejects(cache.get('a b', fails), 'not older than ten minutes');
});

test('a file is known by its first bytes', () => {
  assert.equal(pictureType(JPEG), 'image/jpeg');
  assert.equal(pictureType(Buffer.from('RIFF0000WEBPVP8 ')), 'image/webp');
  assert.equal(pictureType(Buffer.from('<svg xmlns=')), null);
  assert.equal(pictureType([]), null);
  assert.equal(createMediaStorage({ env: {} }), null, 'no keys, no gallery');
});
