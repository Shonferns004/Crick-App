import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';
import { MAX_OPEN, readLooking } from '../../src/v1/lookingRoutes.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);
// 15 January 2027, 13:30 in India.
const START = 1_800_000_000_000;
const DAY = 24 * 60 * 60 * 1000;

async function setup(tctx) {
  const store = createMemoryStore();
  for (const name of ['Alice', 'Bob', 'Cara']) {
    const id = name.toLowerCase();
    store.seedUser({ id: `u_${id}`, name, username: id, email: `${id}@example.com`, password_hash: PASSWORD_HASH });
  }
  const user = (id) => store.__state.users.find((u) => u.id === id);
  user('u_alice').phone_e164 = '+910000000001';
  user('u_bob').phone_e164 = null;
  let clock = START;
  const app = await startTestApp({ store, now: () => clock });
  tctx.after(() => app.close());
  const login = async (id) =>
    (await app.request('POST', '/auth/login', { body: { email: `${id}@example.com`, password: PASSWORD } })).body.accessToken;
  const tokens = { alice: await login('alice'), bob: await login('bob'), cara: await login('cara') };
  const post = (who, body = {}) =>
    app.request('POST', '/posts', {
      token: tokens[who],
      body: {
        kind: 'looking',
        tag: 'players',
        title: 'Alpha XI is looking for a bowler to join their team.',
        body: '• 20 Jan\n• Bowler',
        city: 'Mumbai',
        contact: 'message',
        ...body,
        details: { team: 'Alpha XI', role: 'bowler', date: '2027-01-20', time: '07:30', ...body.details },
      },
    });
  return { store, app, user, post, ...tokens, advance: (ms) => { clock += ms; } };
}

const ask = (app, token, id, text = 'Hey! I saw your post.') =>
  app.request('POST', `/posts/${id}/messages`, { token, body: { text, clientId: `c_${Math.random().toString(36).slice(2, 12)}` } });

test('a post keeps its fields, and the list filters by tag and city', async (tctx) => {
  const { app, post, alice } = await setup(tctx);
  const made = await post('alice');
  assert.equal(made.status, 201, JSON.stringify(made.body));
  assert.deepEqual(made.body.post.details, { team: 'Alpha XI', role: 'bowler', date: '2027-01-20', time: '07:30' });
  assert.equal(made.body.post.city, 'Mumbai');
  assert.equal(made.body.post.username, 'alice');
  assert.equal((await post('bob', { tag: 'ground', city: 'Pune', details: { ground: 'turf' } })).status, 201);

  const list = async (query, token) => (await app.request('GET', `/posts?kind=looking${query}`, { token })).body;
  assert.equal((await list('')).items.length, 2);
  assert.deepEqual((await list('&tag=ground')).items.map((p) => p.tag), ['ground']);
  assert.deepEqual((await list('&city=mumbai')).items.map((p) => p.city), ['Mumbai']);
  assert.equal((await list('&city=Mumbai&city=Pune', alice)).items.length, 2);
  assert.equal((await list('&city=Delhi')).items.length, 0);

  const first = await list('&limit=1');
  assert.equal(first.items.length, 1);
  assert.equal(first.nextOffset, 1);
  const second = await list('&limit=1&offset=1');
  assert.equal(second.nextOffset, null);
  assert.notEqual(second.items[0].id, first.items[0].id);
  assert.ok(!JSON.stringify(await list('')).includes('0000000001'), 'no phone number in the list');
});

test('a post goes away when its day is over, or after 30 days', async (tctx) => {
  const { app, post, bob, advance } = await setup(tctx);
  const dated = (await post('alice')).body.post;
  const open = (await post('alice', { details: { date: undefined } })).body.post;
  const ids = async () => (await app.request('GET', '/posts?kind=looking')).body.items.map((p) => p.id);
  advance(Date.parse('2027-01-20T23:00:00+05:30') - START);
  assert.deepEqual((await ids()).sort(), [dated.id, open.id].sort());
  advance(2 * 60 * 60 * 1000);
  assert.deepEqual(await ids(), [open.id]);
  assert.equal((await ask(app, bob, dated.id)).status, 404);
  advance(30 * DAY);
  assert.deepEqual(await ids(), []);
});

test('wrong fields, numbers and links are refused', () => {
  const read = (details, more = {}) => readLooking({ details, ...more }, START);
  for (const details of [
    { role: 'captain' }, { ball: 'rubber' }, { date: '2027-02-30' }, { date: '2027-01-14' }, { date: '2029-01-01' },
    { date: 'tomorrow' }, { time: '25:00' }, { overs: 0 }, { overs: 1000 }, { totalTeams: 'many' },
    { team: 'Call 98765 43210' }, { groundName: 'see www.example.com' }, 'text', ['team'],
  ]) {
    assert.throws(() => read(details), (err) => err.status === 422, JSON.stringify(details));
  }
  assert.throws(() => read({}, { contact: 'email' }), (err) => err.status === 422);
  assert.deepEqual(read({ unknown: 'x', overs: 20, date: '2027-01-15' }).details, { overs: 20, date: '2027-01-15' });
  assert.deepEqual(readLooking({}, START), {}, 'an older app sends no fields');
});

test('a post with fields needs a known tag; an older app may still post without them', async (tctx) => {
  const { app, post, bob } = await setup(tctx);
  assert.equal((await post('alice', { tag: 'sponsor' })).status, 422);
  const old = await app.request('POST', '/posts', {
    token: bob,
    body: { kind: 'looking', title: 'Need an umpire', body: 'Sunday 10am.', tag: 'umpire' },
  });
  assert.equal(old.status, 201);
  assert.deepEqual(old.body.post.details, {});
  assert.equal(old.body.post.contact, 'message');
});

test('no numbers in the note, and only the organiser links a tournament', async (tctx) => {
  const { post, store } = await setup(tctx);
  assert.equal((await post('alice', { body: '• Bowler\nCall 98765 43210' })).status, 422);
  store.__state.tournaments.push({ id: 't1', name: 'City Cup', owner_user_id: 'u_alice', created_by: 'u_alice' });
  const link = { tag: 'tournament_teams', details: { tournamentId: 't1', tournamentName: 'City Cup' } };
  assert.equal((await post('bob', link)).status, 403);
  assert.equal((await post('alice', { ...link, details: { tournamentId: 't9' } })).status, 403);
  const made = await post('alice', link);
  assert.equal(made.status, 201, JSON.stringify(made.body));
  assert.equal(made.body.post.details.tournamentId, 't1');
});

test('at most ten posts are open at a time', async (tctx) => {
  const { post, app, alice } = await setup(tctx);
  let last;
  for (let i = 0; i < MAX_OPEN; i++) last = await post('alice');
  assert.equal(last.status, 201);
  const more = await post('alice');
  assert.equal(more.status, 409);
  assert.equal(more.body.error.code, 'TOO_MANY_POSTS');
  await app.request('DELETE', `/posts/${last.body.post.id}`, { token: alice });
  assert.equal((await post('alice')).status, 201);
});

test('a message about a post starts one request to its author', async (tctx) => {
  const { app, post, alice, bob } = await setup(tctx);
  const { id } = (await post('alice')).body.post;
  assert.equal((await ask(app, undefined, id)).status, 401);
  assert.equal((await ask(app, alice, id)).status, 409, 'not to yourself');
  const sent = await ask(app, bob, id);
  assert.equal(sent.status, 201, JSON.stringify(sent.body));
  const shown = await app.request('GET', `/posts/${id}`, { token: bob });
  assert.ok(shown.body.conversationId);
  assert.equal((await app.request('GET', `/posts/${id}`)).body.conversationId, null);
  const box = await app.request('GET', '/conversations?box=requests', { token: alice });
  assert.equal(box.body.items.length, 1);
  assert.match(JSON.stringify(box.body.items[0]), /Looking for a player/);
  assert.equal((await ask(app, bob, 'p_missing')).status, 404);
});

test('a number is shown only when its owner chose WhatsApp, and only to signed-in people', async (tctx) => {
  const { app, post, store, alice, bob, cara } = await setup(tctx);
  const contact = (token, id) => app.request('POST', `/posts/${id}/contact`, { token });
  const byMessage = (await post('alice')).body.post.id;
  const byWhatsApp = (await post('alice', { contact: 'whatsapp' })).body.post.id;
  assert.equal((await contact(bob, byMessage)).body.error.code, 'NO_NUMBER');
  assert.equal((await contact(undefined, byWhatsApp)).status, 401);
  const shown = await contact(bob, byWhatsApp);
  assert.deepEqual(shown.body, { phone: '+910000000001' });
  assert.equal((await contact(alice, byWhatsApp)).status, 409);
  assert.equal((await post('bob', { contact: 'whatsapp' })).body.error.code, 'NO_PHONE');

  await store.setUserBlock('u_alice', 'u_cara', true, START);
  assert.equal((await contact(cara, byWhatsApp)).status, 404);
  assert.equal((await ask(app, cara, byMessage)).status, 404);
  assert.equal((await app.request('GET', '/posts?kind=looking', { token: cara })).body.items.length, 0);
  assert.equal((await app.request('GET', '/posts?kind=looking', { token: bob })).body.items.length, 2);
});

test('posts of a suspended account are not listed', async (tctx) => {
  const { app, post, user, bob } = await setup(tctx);
  const { id } = (await post('alice')).body.post;
  user('u_alice').suspended_at = START;
  assert.equal((await app.request('GET', '/posts?kind=looking')).body.items.length, 0);
  assert.equal((await ask(app, bob, id)).status, 404);
});
