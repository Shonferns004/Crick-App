import test from 'node:test';
import assert from 'node:assert/strict';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';
import { groundKey } from '../../src/v1/grounds.js';
import { CITIES, overpassQuery, toGrounds } from '../../src/importGrounds.js';

test('different spellings of one ground share a key', () => {
  for (const name of ['Sec 9', 'Sector-9', 'sector 09', 'SECTOR9', ' sec. 9 ']) {
    assert.equal(groundKey(name), 'sector 9', name);
  }
  assert.equal(groundKey('Secunderabad Gymkhana'), 'secunderabad gymkhana');
  assert.equal(groundKey('शिवाजी पार्क'), 'शिवाजी पार्क');
});

test('a ground added by one player is found by everyone, once', async (t) => {
  const store = createMemoryStore();
  const app = await startTestApp({ store, otpRandomInt: () => 123456 });
  t.after(() => app.close());
  const sent = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
  const { accessToken: token } = (
    await app.request('POST', '/auth/otp/verify', { body: { challengeId: sent.body.challengeId, code: '123456' } })
  ).body;
  const add = (body, auth = token) => app.request('POST', '/grounds', { token: auth, body });

  assert.equal((await add({ name: 'Sector 9 Charkop', city: 'Mumbai' }, null)).status, 401);
  const first = await add({ name: 'Sector 9  Charkop', city: 'Mumbai' });
  assert.equal(first.status, 201, JSON.stringify(first.body));
  assert.equal(first.body.ground.name, 'Sector 9 Charkop');
  const again = await add({ name: 'sec-9 charkop', city: 'mumbai' });
  assert.equal(again.status, 200);
  assert.equal(again.body.ground.id, first.body.ground.id);
  await add({ name: 'Sector 16 Ground', city: 'Chandigarh' });

  const search = async (q) => (await app.request('GET', `/grounds?${new URLSearchParams(q)}`)).body.items.map((g) => g.name);
  assert.deepEqual(await search({ city: 'Mumbai' }), ['Sector 9 Charkop']);
  assert.deepEqual(await search({ city: 'Mumbai', q: 'sec 9' }), ['Sector 9 Charkop']);
  assert.deepEqual(await search({ city: 'Mumbai', q: 'sec' }), ['Sector 9 Charkop', 'Sector 16 Ground']);
  assert.deepEqual(await search({ city: 'Mumbai', q: '%' }), ['Sector 9 Charkop']);
  assert.deepEqual((await search([['city', 'mumbai'], ['city', 'Chandigarh']])).sort(), ['Sector 16 Ground', 'Sector 9 Charkop']);
  const many = [...Array.from({ length: 60 }, (_, i) => ['city', `Town ${i}`]), ['city', 'Mumbai']];
  assert.deepEqual(await search(many), ['Sector 9 Charkop']);

  for (const name of ['ab', 'Call 98765 43210', 'www.example.com', '---']) {
    assert.equal((await add({ name, city: 'Mumbai' })).status, 422, name);
  }
});

test('OpenStreetMap results become clean ground rows', () => {
  const at = { center: { lat: 19.07, lon: 72.87 } };
  const rows = toGrounds([
    { ...at, tags: { name: 'Sector 5 Turf', sport: 'cricket', surface: 'artificial_turf' } },
    { ...at, tags: { name: 'Sec 5 Turf', leisure: 'pitch' } },
    { ...at, tags: { name: 'Cricket Ground', sport: 'cricket' } },
    { ...at, tags: { name: 'City Football Ground', leisure: 'pitch' } },
    { ...at, tags: { name: 'School Ground', sport: 'soccer' } },
    { lat: 19.22, lon: 72.98, tags: { name: 'Lake Maidan', leisure: 'recreation_ground' } },
    { tags: { name: 'No Place Ground', sport: 'cricket' } },
  ]);
  assert.deepEqual(rows.map((r) => [r.name, r.city, r.pitch]), [
    ['Sector 5 Turf', 'Mumbai', 'Astroturf'],
    ['Lake Maidan', 'Thane', ''],
  ]);
  assert.match(overpassQuery(CITIES.Mumbai), /around:25000,19\.076,72\.8777/);
});

test('the ground list shows how many matches were played at each ground', async (t) => {
  const store = createMemoryStore();
  const app = await startTestApp({ store, otpRandomInt: () => 123456 });
  t.after(() => app.close());
  const sent = await app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } });
  const { accessToken: token } = (
    await app.request('POST', '/auth/otp/verify', { body: { challengeId: sent.body.challengeId, code: '123456' } })
  ).body;
  await app.request('POST', '/grounds', { token, body: { name: 'Sector 9 Charkop', city: 'Mumbai' } });
  await app.request('POST', '/grounds', { token, body: { name: 'Lake Maidan', city: 'Mumbai' } });
  store.__state.grounds.push({
    id: 'gr_hidden', name: 'Closed Ground', name_key: 'closed ground', city: 'Mumbai',
    city_key: 'mumbai', pitch: '', source: 'user', hidden: true, created_at: 1,
  });
  let n = 0;
  const played = (venue, status = 'completed') =>
    store.__state.matches.push({ id: `m${++n}`, venue, status, overs: 20, created_at: n });
  played('Sector 9 Charkop, Mumbai');
  played('sec-9 charkop, mumbai', 'live');
  played('Sector 9 Charkop, Mumbai', 'setup'); // not played yet
  played('Sector 9 Charkop, Mumbai', 'abandoned');
  for (let i = 0; i < 4; i++) played('Wankhede Stadium, Mumbai');
  played('Call 9876543210, Mumbai');
  played('Closed Ground, Mumbai');
  played('Shivaji Park, Pune');
  played('Shivaji Park');

  const search = async (q) =>
    (await app.request('GET', `/grounds?${new URLSearchParams(q)}`)).body.items.map((g) => `${g.name}/${g.city}:${g.matches}`);
  assert.deepEqual(await search({ city: 'Mumbai' }), [
    'Wankhede Stadium/Mumbai:4',
    'Sector 9 Charkop/Mumbai:2',
    'Lake Maidan/Mumbai:0',
  ]);
  assert.deepEqual(await search({ city: 'Mumbai', q: 'wank' }), ['Wankhede Stadium/Mumbai:4']);
  assert.deepEqual(await search({ q: 'shivaji' }), ['Shivaji Park/Pune:1']);
  assert.deepEqual(await search({ city: 'Pune' }), ['Shivaji Park/Pune:1']);
});
