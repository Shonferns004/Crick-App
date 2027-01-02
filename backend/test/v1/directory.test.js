import assert from 'node:assert/strict';
import test, { after } from 'node:test';
import bcrypt from 'bcryptjs';
import { searchWords } from '../../src/v1/directoryRoutes.js';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';

const TEST_DATABASE_URL = process.env.TEST_DATABASE_URL || '';
const PASSWORD = 'password123';
const HASH = bcrypt.hashSync(PASSWORD, 4);
const NOW = 1_790_000_000_000;
const ADMIN_KEY = 'shared-admin-key-for-tests';

/** Sana scored two finished matches, Umar was umpire in one of them. */
function world(tag) {
  const id = (name) => `${name}${tag}`;
  const user = (name, shown) => ({ id: id(name), name: shown, email: `${name}${tag}@example.com`, username: id(name).toLowerCase() });
  const match = (n, status) => ({
    id: id(`m${n}`), team_a_id: id('ta'), team_b_id: id('tb'), overs: 20, status, created_at: NOW, updated_at: NOW + n,
  });
  return {
    id,
    city: `Town${tag}`,
    users: [user('sana', 'Sana Khan'), user('umar', 'Umar Shaikh'), user('raj', 'Raj Patil'), user('org', 'Omkar Desai')],
    teams: [{ id: id('ta'), name: 'Lions', short_name: 'LIO' }, { id: id('tb'), name: 'Tigers', short_name: 'TIG' }],
    matches: [match(1, 'completed'), match(2, 'completed'), match(3, 'live')],
    leases: [1, 2, 3].map((n) => ({
      match_id: id(`m${n}`), scorer_user_id: id('sana'), epoch: 1, lease_expires_at: 0, created_at: NOW, updated_at: NOW,
    })),
    officials: [
      { id: id('o1'), match_id: id('m1'), role: 'umpire', name: 'Umar', phone: '+910', status: 'accepted', user_id: id('umar'), assigned_at: NOW },
      { id: id('o2'), match_id: id('m2'), role: 'umpire', name: 'Umar', phone: '+910', status: 'declined', user_id: id('umar'), assigned_at: NOW },
    ],
    cups: [
      { id: id('cup1'), name: `Cup 1${tag}`, city: `Town${tag}`, state: 'published' },
      { id: id('cup2'), name: `Cup 2${tag}`, city: 'Elsewhere', state: 'published' },
      { id: id('cup3'), name: `Cup 3${tag}`, city: 'Elsewhere', state: 'draft' },
    ].map((cup) => ({ ...cup, created_by: id('org'), owner_user_id: id('org') })),
  };
}

async function memory() {
  const w = world('');
  const store = createMemoryStore();
  for (const user of w.users) store.seedUser({ ...user, password_hash: HASH });
  for (const cup of w.cups) store.seedTournament({ ...cup, created_at: NOW });
  for (const match of w.matches) store.seedMatch(match);
  for (const lease of w.leases) store.__state.scoreLeases[lease.match_id] = lease;
  store.__state.matchOfficials.push(...w.officials);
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
  const insert = async (table, rows) => {
    for (const row of rows) {
      const keys = Object.keys(row);
      await pool.query(
        `INSERT INTO ${table} (${keys.join(', ')}) VALUES (${keys.map((_, i) => `$${i + 1}`).join(', ')})`,
        Object.values(row),
      );
    }
  };
  await insert('users', w.users.map((user) => ({ ...user, password_hash: HASH, role: 'player', created_at: NOW })));
  await insert('teams', w.teams.map((team) => ({ ...team, created_at: NOW })));
  await insert('tournaments', w.cups.map((cup) => ({ ...cup, created_at: NOW })));
  await insert('matches', w.matches);
  await insert('scorer_leases', w.leases);
  await insert('match_officials', w.officials);
  return { w, store: createPgStore() };
}

after(async () => {
  if (TEST_DATABASE_URL) await (await import('../../src/db.js')).closeDb();
});

async function start(t, make) {
  const { w, store } = await make();
  const clock = { at: NOW };
  const app = await startTestApp({ store, now: () => clock.at, mediaStorage: null, env: { ADMIN_KEY } });
  t.after(() => app.close());
  const tokens = {};
  for (const user of w.users) {
    tokens[user.email.split(/[_@]/)[0]] = (await app.request('POST', '/auth/login', { body: { email: user.email, password: PASSWORD } })).body.accessToken;
  }
  let n = 0;
  return {
    ...w,
    store,
    clock,
    app,
    clientId: () => `client-${String((n += 1)).padStart(6, '0')}`,
    call: (method, path, who, body) => app.request(method, path, { token: tokens[who], body }),
    admin: (method, path, body) => app.request(method, `/admin${path}`, { headers: { 'x-admin-key': ADMIN_KEY }, body }),
  };
}

const names = (res) => res.body.items.map((item) => item.name);

for (const [name, make, options] of [['memory', memory, {}], ['Postgres', postgres, { skip: !TEST_DATABASE_URL }]]) {
  test(`${name}: people list themselves and are found`, options, async (t) => {
    const { id, city, call, admin, clock } = await start(t, make);
    const inCity = `city=${encodeURIComponent(city)}`;

    assert.equal((await call('GET', '/me/community')).status, 401);
    const before = (await call('GET', '/me/community', 'sana')).body;
    assert.deepEqual([before.person, before.suggested, before.places], [null, [{ role: 'scorer', matches: 2 }], []], 'the live match does not count');
    assert.deepEqual((await call('GET', '/me/community', 'umar')).body.suggested, [{ role: 'umpire', matches: 1 }], 'the declined job does not count');

    const listing = { roles: ['umpire', 'scorer'], city, days: [7, 6], times: ['morning'], experienceYears: 5, about: 'Weekend scorer.' };
    assert.equal((await call('PUT', '/me/community', 'sana', { ...listing, roles: [] })).status, 422);
    assert.equal((await call('PUT', '/me/community', 'sana', { ...listing, roles: ['captain'] })).status, 422);
    assert.equal((await call('PUT', '/me/community', 'sana', { ...listing, days: [8] })).status, 422);
    assert.equal((await call('PUT', '/me/community', 'sana', { ...listing, about: 'Call 98765 43210' })).status, 422, 'numbers stay private');
    assert.equal((await call('PUT', '/me/community', 'sana', { ...listing, about: 'www.example.com' })).status, 422);
    const saved = (await call('PUT', '/me/community', 'sana', listing)).body.person;
    assert.deepEqual([saved.roles, saved.days, saved.matches, saved.verified, saved.visible], [['scorer', 'umpire'], [6, 7], { scorer: 2 }, false, true]);
    assert.equal(saved.lastActiveAt, NOW + 2);
    assert.equal((await call('PUT', '/me/community', 'umar', { roles: ['umpire'], city })).status, 200);

    assert.equal((await call('GET', '/community/people')).status, 422, 'a role is needed');
    assert.deepEqual(names(await call('GET', `/community/people?role=scorer&${inCity}`)), ['Sana Khan'], 'without a login too');
    const umpires = `/community/people?role=umpire&${inCity}`;
    assert.deepEqual(names(await call('GET', umpires)), ['Umar Shaikh', 'Sana Khan'], 'more matches as umpire first');
    assert.deepEqual(names(await call('GET', `${umpires}&q=shaikh%20um`)), ['Umar Shaikh']);
    assert.deepEqual(names(await call('GET', `${umpires}&q=${id('sana')}`)), ['Sana Khan'], 'by username too');
    assert.deepEqual(names(await call('GET', `${umpires}&day=1`)), ['Umar Shaikh'], 'who named no days can be asked for any');
    assert.deepEqual(names(await call('GET', '/community/people?role=umpire&city=Nowhere')), []);
    const first = await call('GET', `${umpires}&limit=1`);
    assert.deepEqual([names(first), first.body.nextOffset], [['Umar Shaikh'], 1]);
    const second = await call('GET', `${umpires}&limit=1&offset=1`);
    assert.deepEqual([names(second), second.body.nextOffset], [['Sana Khan'], null]);

    assert.deepEqual(names(await call('GET', `${umpires}&sort=name`)), ['Sana Khan', 'Umar Shaikh']);
    assert.deepEqual(names(await call('GET', `${umpires}&sort=name_desc`)), ['Umar Shaikh', 'Sana Khan']);
    assert.equal((await call('GET', `${umpires}&sort=price`)).status, 422);
    assert.deepEqual(names(await call('GET', `${umpires}&city=Nowhere`)), ['Umar Shaikh', 'Sana Khan'], 'one of several cities');

    // What they ask for, in rupees.
    assert.equal((await call('PUT', '/me/community', 'sana', { ...listing, rateMatch: 0 })).status, 422);
    const priced = (await call('PUT', '/me/community', 'sana', { ...listing, rateMatch: 1000, rateDay: '1600' })).body.person;
    assert.deepEqual([priced.rateMatch, priced.rateDay], [1000, 1600]);
    assert.deepEqual([saved.rateMatch, saved.rateDay], [null, null]);
    assert.equal((await call('PUT', '/me/community', 'sana', listing)).body.person.rateDay, null, 'and take back');

    // An admin's tick and a suspension show at once.
    assert.equal((await call('PATCH', `/admin/community/people/${id('sana')}`, 'raj', { verified: true })).status, 401);
    assert.equal((await admin('PATCH', `/community/people/${id('sana')}`, { verified: true })).body.person.verified, true);
    assert.deepEqual(names(await call('GET', umpires)), ['Umar Shaikh', 'Sana Khan'], 'a tick does not change the rank');
    assert.equal((await call('PUT', '/me/community', 'sana', { ...listing, about: 'New text' })).body.person.verified, true);
    assert.equal((await call('PUT', '/me/community', 'sana', { ...listing, roles: ['scorer', 'streamer'] })).body.person.verified, false, 'a new job is not checked yet');
    assert.equal((await admin('GET', `/community/people?q=${encodeURIComponent(`sana ${city}`)}`)).body.items.length, 1);
    await admin('PATCH', `/community/people/${id('sana')}`, { status: 'suspended' });
    assert.deepEqual(names(await call('GET', `/community/people?role=scorer&${inCity}`)), []);
    assert.equal((await call('GET', `/community/people/${id('sana')}`, 'raj')).status, 404);
    assert.equal((await call('PUT', '/me/community', 'sana', listing)).body.person.status, 'suspended', 'saving does not lift it');
    await admin('PATCH', `/community/people/${id('sana')}`, { status: 'listed' });

    // Hidden by the person themselves.
    await call('PUT', '/me/community', 'sana', { ...listing, visible: false });
    assert.equal((await call('GET', `/community/people/${id('sana')}`, 'raj')).status, 404);
    assert.equal((await call('GET', `/community/people/${id('sana')}`, 'sana')).status, 200);
    clock.at += 60_000;
    assert.deepEqual(names(await call('GET', umpires)), ['Umar Shaikh']);
  });

  test(`${name}: a request to an umpire becomes a chat`, options, async (t) => {
    const { id, city, call, clientId, clock } = await start(t, make);
    await call('PUT', '/me/community', 'umar', { roles: ['umpire'], city });
    const path = `/community/people/${id('umar')}`;
    const ask = { role: 'umpire', text: 'Sat 3 Oct, Central Park. Can you come?', clientId: clientId() };

    assert.equal((await call('GET', path)).body.conversationId, null);
    assert.equal((await call('POST', `${path}/messages`, undefined, ask)).status, 401);
    assert.equal((await call('POST', `${path}/messages`, 'umar', ask)).body.error.code, 'OWN_LISTING');
    assert.equal((await call('POST', `${path}/messages`, 'raj', { ...ask, role: 'scorer' })).status, 422);
    assert.equal((await call('POST', `/community/people/${id('org')}/messages`, 'raj', ask)).status, 404, 'only listed people');
    const sent = await call('POST', `${path}/messages`, 'raj', ask);
    assert.equal(sent.status, 201);
    const chat = sent.body.conversation;
    assert.deepEqual([chat.status, chat.about, chat.tournament, chat.role], ['pending', 'person', { id: null, name: 'Umpire request' }, 'requester']);
    assert.equal((await call('POST', `${path}/messages`, 'raj', ask)).body.conversation.id, chat.id, 'sent again after a lost answer');
    const second = await call('POST', `${path}/messages`, 'raj', { ...ask, clientId: clientId() });
    assert.deepEqual([second.body.error.code, second.body.error.details.conversationId], ['REQUEST_PENDING', chat.id]);
    assert.equal(second.body.error.message, 'Your request is waiting for this person.');
    assert.equal((await call('GET', path, 'raj')).body.conversationId, chat.id);
    assert.equal((await call('GET', '/conversations?box=requests', 'umar')).body.items[0].lastMessage, ask.text);

    assert.equal((await call('POST', `/conversations/${chat.id}/accept`, 'umar')).body.conversation.canSend, true);
    assert.equal((await call('POST', `/conversations/${chat.id}/messages`, 'umar', { text: 'Yes', clientId: clientId() })).status, 201);

    // The same two people about a tournament: another chat.
    await call('PUT', '/me/community', 'org', { roles: ['scorer'], city });
    const cup = await call('POST', `/tournaments/${id('cup1')}/messages`, 'raj', { text: 'Slot?', clientId: clientId() });
    const job = await call('POST', `/community/people/${id('org')}/messages`, 'raj', { role: 'scorer', text: 'Score?', clientId: clientId() });
    assert.deepEqual([cup.status, job.status, cup.body.conversation.about], [201, 201, null]);
    assert.notEqual(cup.body.conversation.id, job.body.conversation.id);

    // Blocked people do not see each other.
    await call('POST', `/conversations/${chat.id}/block`, 'umar');
    clock.at += 60_000;
    assert.equal((await call('GET', path, 'raj')).status, 404);
    const list = `/community/people?role=umpire&city=${encodeURIComponent(city)}`;
    assert.deepEqual([names(await call('GET', list, 'raj')), names(await call('GET', list, 'org'))], [[], ['Umar Shaikh']]);
  });

  test(`${name}: academies wait for an admin, organisers come from tournaments`, options, async (t) => {
    const { id, city, call, admin, clientId, clock } = await start(t, make);
    const inCity = `city=${encodeURIComponent(city)}`;
    const place = { kind: 'academy', name: 'Champions Academy', city, address: 'Plot 12, Sector 9 400067', phone: '98765 43210', about: 'Ages 6 to 19.' };

    assert.equal((await call('POST', '/community/places', undefined, place)).status, 401);
    assert.equal((await call('POST', '/community/places', 'raj', { ...place, kind: 'shop' })).status, 422);
    assert.equal((await call('POST', '/community/places', 'raj', { ...place, phone: '12' })).status, 422);
    const added = await call('POST', '/community/places', 'raj', place);
    assert.deepEqual([added.status, added.body.place.status, added.body.place.phone], [201, 'pending', '+919876543210']);
    const placeId = added.body.place.id;
    assert.equal((await call('POST', '/community/places', 'raj', place)).body.place.id, placeId, 'sent twice, added once');
    const list = `/community/places?kind=academy&${inCity}`;
    assert.deepEqual(names(await call('GET', list)), []);
    assert.equal((await call('GET', `/community/places/${placeId}`, 'umar')).status, 404);
    assert.equal((await call('GET', '/me/community', 'raj')).body.places[0].status, 'pending');

    const waiting = (await admin('GET', `/community/places?status=pending&q=${encodeURIComponent(city)}`)).body.items;
    assert.deepEqual(waiting.map((p) => [p.name, p.sameName]), [['Champions Academy', 0]]);
    assert.equal((await admin('PATCH', `/community/places/${placeId}`, { status: 'maybe' })).status, 422);
    assert.equal((await admin('PATCH', `/community/places/${placeId}`, { status: 'approved' })).body.place.status, 'approved');
    assert.deepEqual(names(await call('GET', `${list}&q=sector`)), ['Champions Academy']);
    const asked = await call('POST', `/community/places/${placeId}/messages`, 'umar', { text: 'Fees?', clientId: clientId() });
    assert.deepEqual([asked.status, asked.body.conversation.tournament.name], [201, 'Champions Academy']);
    assert.equal((await call('GET', `/community/places/${placeId}`, 'umar')).body.conversationId, asked.body.conversation.id);

    assert.equal((await call('PUT', `/community/places/${placeId}`, 'umar', place)).status, 403);
    assert.equal((await call('PUT', `/community/places/${placeId}`, 'raj', { ...place, about: 'All ages.' })).body.place.status, 'approved');
    const fee = (await call('PUT', `/community/places/${placeId}`, 'raj', { ...place, price: 2500 })).body.place;
    assert.deepEqual([fee.price, fee.status, added.body.place.price], [2500, 'approved', null], 'a new fee needs no second check');
    assert.equal((await call('GET', `${list}&sort=name_desc`)).body.items[0].price, 2500);
    assert.equal((await call('PUT', `/community/places/${placeId}`, 'raj', { ...place, name: 'Other Academy' })).body.place.status, 'pending', 'a new name is checked again');
    assert.equal((await call('DELETE', `/community/places/${placeId}`, 'raj')).status, 200);
    assert.deepEqual((await call('GET', '/me/community', 'raj')).body.places, []);

    clock.at += 60_000;
    const organisers = await call('GET', `/community/organisers?${inCity}`);
    assert.deepEqual(
      organisers.body.items.map((o) => [o.id, o.name, o.tournamentsOrganised, o.rating, o.reviewCount]),
      [[id('org'), 'Omkar Desai', 2, null, 0]],
      'drafts do not count',
    );
    assert.deepEqual(names(await call('GET', `/community/organisers?${inCity}&q=raj`)), []);
    for (const sort of ['rating', 'name', 'name_desc']) {
      assert.deepEqual(names(await call('GET', `/community/organisers?${inCity}&city=Nowhere&sort=${sort}`)), ['Omkar Desai'], sort);
    }
  });

  test(`${name}: clubs and associations, with a photo that is checked`, options, async (t) => {
    const { city, call, admin, clock } = await start(t, make);
    const photo = (n) => `https://ticker.acticossportsandevents.com/designs/banner-${n}.webp`;
    const club = { kind: 'club', name: 'Harbour Cricket Club', city, address: 'Gate 2', phone: '9876543210', photoUrl: photo('pitch') };
    assert.equal((await call('POST', '/community/places', 'raj', { ...club, photoUrl: 'javascript:alert(1)' })).status, 422);
    const added = (await call('POST', '/community/places', 'raj', club)).body.place;
    assert.deepEqual([added.kind, added.status, added.photoUrl], ['club', 'pending', photo('pitch')]);
    const path = `/community/places/${added.id}`;
    await admin('PATCH', path, { status: 'approved' });
    const list = (kind) => call('GET', `/community/places?kind=${kind}&city=${encodeURIComponent(city)}`);
    assert.deepEqual(names(await list('club')), ['Harbour Cricket Club']);
    assert.deepEqual(names(await list('association')), []);

    // An older app sends no photo at all: it stays. A new one is looked at again.
    const { photoUrl, ...older } = club;
    const kept = (await call('PUT', path, 'raj', { ...older, about: 'Since 1990.' })).body.place;
    assert.deepEqual([kept.photoUrl, kept.status], [photoUrl, 'approved']);
    assert.deepEqual((await call('PUT', path, 'raj', { ...club, photoUrl: '' })).body.place.status, 'approved', 'taken away');
    const changed = (await call('PUT', path, 'raj', { ...club, photoUrl: photo('stumps') })).body.place;
    assert.deepEqual([changed.photoUrl, changed.status], [photo('stumps'), 'pending']);
    clock.at += 60_000;
    assert.deepEqual(names(await list('club')), []);

    const other = await call('POST', '/community/places', 'umar', { kind: 'association', name: 'Coast Cricket Association', city, address: 'Main road', phone: '9876543210' });
    assert.deepEqual([other.status, other.body.place.photoUrl], [201, '']);
  });

  test(`${name}: the daily count reaches everybody who is listed`, options, async (t) => {
    const { id, city, call, app, store } = await start(t, make);
    await call('PUT', '/me/community', 'umar', { roles: ['umpire'], city });
    const official = { id: id('o9'), match_id: id('m2'), role: 'umpire', name: 'Umar', phone: '+911', status: 'accepted', user_id: id('umar'), assigned_at: NOW };
    if (store.__state) store.__state.matchOfficials.push(official);
    else await store.insertMatchOfficial(official);
    await app.background.sweep();
    assert.deepEqual((await call('GET', `/community/people/${id('umar')}`)).body.person.matches, { umpire: 2 });
  });
}

test('a search is split into plain words', () => {
  assert.deepEqual(searchWords("  O'Brien, Jr. 50% _x "), ['o', 'brien', 'jr', '50', 'x']);
  assert.deepEqual(searchWords(undefined), []);
});
