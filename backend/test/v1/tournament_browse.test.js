import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';
import { tournamentStatus } from '../../src/v1/tournamentBrowseRoutes.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);
const NOW = 1_800_000_000_000;
const DAY = 24 * 60 * 60 * 1000;

async function setup(t) {
  const store = createMemoryStore();
  for (const [id, name, username] of [
    ['u_alice', 'Alice', 'alice'],
    ['u_bob', 'Bob', 'bob'],
  ]) {
    store.seedUser({ id, name, username, email: `${username}@example.com`, password_hash: PASSWORD_HASH });
  }
  const app = await startTestApp({ store, now: () => NOW });
  t.after(() => app.close());
  const login = async (email) => {
    const res = await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } });
    assert.equal(res.status, 200, JSON.stringify(res.body));
    return res.body.accessToken;
  };
  return { store, app, login };
}

async function make(app, token, body, { publish = true, open = false } = {}) {
  const created = await app.request('POST', '/tournaments', { token, body });
  assert.equal(created.status, 201, JSON.stringify(created.body));
  const t = created.body.tournament;
  if (publish) assert.equal((await app.request('POST', `/tournaments/${t.id}/publish`, { token })).status, 200);
  if (open) {
    const opened = await app.request('POST', `/tournaments/${t.id}/registration/open`, { token });
    assert.equal(opened.status, 200, JSON.stringify(opened.body));
  }
  return t;
}

test('status comes from the dates', () => {
  assert.equal(tournamentStatus({ start_date: NOW + DAY, end_date: NOW + 5 * DAY }, NOW), 'upcoming');
  assert.equal(tournamentStatus({ start_date: NOW - DAY, end_date: NOW + DAY }, NOW), 'ongoing');
  // The end date's day is still on.
  assert.equal(tournamentStatus({ start_date: NOW - 5 * DAY, end_date: NOW - 1000 }, NOW), 'ongoing');
  assert.equal(tournamentStatus({ start_date: NOW - 5 * DAY, end_date: NOW - 2 * DAY }, NOW), 'past');
  assert.equal(tournamentStatus({ state: 'completed', start_date: NOW + DAY }, NOW), 'past');
  assert.equal(tournamentStatus({}, NOW), 'ongoing');
});

test('browse filters: all, your, following, join, near and status', async (tctx) => {
  const { app, login } = await setup(tctx);
  const alice = await login('alice@example.com');
  const bob = await login('bob@example.com');

  const live = await make(app, alice, {
    name: 'Live Cup', city: 'Mumbai', startDate: NOW - DAY, endDate: NOW + 3 * DAY,
  }, { open: true });
  const soon = await make(app, alice, {
    name: 'Soon Cup', city: 'Pune', startDate: NOW + 3 * DAY, endDate: NOW + 9 * DAY,
  });
  const old = await make(app, bob, {
    name: 'Old Cup', city: 'Mumbai', startDate: NOW - 20 * DAY, endDate: NOW - 10 * DAY,
  });
  const draft = await make(app, bob, { name: 'Draft Cup', city: 'Mumbai' }, { publish: false });

  const all = await app.request('GET', '/tournaments/browse');
  assert.equal(all.status, 200, JSON.stringify(all.body));
  // Drafts stay hidden; ongoing first, then upcoming, then past.
  assert.deepEqual(all.body.items.map((t) => t.name), ['Live Cup', 'Soon Cup', 'Old Cup']);
  assert.deepEqual(all.body.items.map((t) => t.status), ['ongoing', 'upcoming', 'past']);
  assert.ok(!all.body.items.some((t) => t.id === draft.id));

  const upcoming = await app.request('GET', '/tournaments/browse?status=upcoming');
  assert.deepEqual(upcoming.body.items.map((t) => t.id), [soon.id]);

  const join = await app.request('GET', '/tournaments/browse?filter=join');
  assert.deepEqual(join.body.items.map((t) => t.id), [live.id]);

  const near = await app.request('GET', '/tournaments/browse?filter=near&city=mumbai');
  assert.deepEqual(near.body.items.map((t) => t.id).sort(), [live.id, old.id].sort());
  const nearNoCity = await app.request('GET', '/tournaments/browse?filter=near');
  assert.equal(nearNoCity.status, 422);

  const yoursAnon = await app.request('GET', '/tournaments/browse?filter=your');
  assert.equal(yoursAnon.status, 401);
  // Bob's own list includes his draft.
  const bobs = await app.request('GET', '/tournaments/browse?filter=your', { token: bob });
  assert.deepEqual(bobs.body.items.map((t) => t.id).sort(), [old.id, draft.id].sort());
  assert.ok(bobs.body.items.every((t) => t.canManage));

  const search = await app.request('GET', '/tournaments/browse?q=soon');
  assert.deepEqual(search.body.items.map((t) => t.id), [soon.id]);

  const page = await app.request('GET', '/tournaments/browse?limit=2');
  assert.equal(page.body.items.length, 2);
  assert.equal(page.body.nextOffset, 2);
  const next = await app.request('GET', '/tournaments/browse?limit=2&offset=2');
  assert.equal(next.body.items.length, 1);
  assert.equal(next.body.nextOffset, null);
});

test('follow and unfollow a tournament, with counts and the following filter', async (tctx) => {
  const { app, login } = await setup(tctx);
  const alice = await login('alice@example.com');
  const bob = await login('bob@example.com');
  const cup = await make(app, alice, { name: 'Follow Cup', city: 'Mumbai', organiserName: 'Ricky' });
  const draft = await make(app, alice, { name: 'Hidden Cup' }, { publish: false });

  const anon = await app.request('POST', `/tournaments/${cup.id}/follow`);
  assert.equal(anon.status, 401);
  const hidden = await app.request('POST', `/tournaments/${draft.id}/follow`, { token: bob });
  assert.equal(hidden.status, 404);

  const followed = await app.request('POST', `/tournaments/${cup.id}/follow`, { token: bob });
  assert.equal(followed.status, 200, JSON.stringify(followed.body));
  assert.deepEqual(followed.body, { following: true, followerCount: 1 });
  // Twice is still one follower.
  const again = await app.request('POST', `/tournaments/${cup.id}/follow`, { token: bob });
  assert.equal(again.body.followerCount, 1);

  const following = await app.request('GET', '/tournaments/browse?filter=following', { token: bob });
  assert.deepEqual(following.body.items.map((t) => t.id), [cup.id]);
  assert.equal(following.body.items[0].isFollowing, true);
  assert.equal(following.body.items[0].followerCount, 1);

  const summary = await app.request('GET', `/tournaments/${cup.id}/summary`, { token: bob });
  assert.equal(summary.status, 200, JSON.stringify(summary.body));
  assert.equal(summary.body.isFollowing, true);
  assert.equal(summary.body.organiser.name, 'Ricky');
  assert.equal(summary.body.organiser.tournamentsOrganised, 1);
  assert.ok(summary.body.shareUrl.endsWith(`/t/${cup.id}`));
  assert.equal(summary.body.organiser.number, undefined);

  const unfollowed = await app.request('DELETE', `/tournaments/${cup.id}/follow`, { token: bob });
  assert.deepEqual(unfollowed.body, { following: false, followerCount: 0 });
  const none = await app.request('GET', '/tournaments/browse?filter=following', { token: bob });
  assert.equal(none.body.items.length, 0);
});

test('the QR code is a PNG of the tournament link', async (tctx) => {
  const { app, login } = await setup(tctx);
  const alice = await login('alice@example.com');
  const cup = await make(app, alice, { name: 'QR Cup' });
  const res = await app.request('GET', `/tournaments/${cup.id}/qr.png`);
  assert.equal(res.status, 200);
  assert.match(res.headers.get('content-type'), /image\/png/);
  const draft = await make(app, alice, { name: 'QR Draft' }, { publish: false });
  assert.equal((await app.request('GET', `/tournaments/${draft.id}/qr.png`)).status, 404);
});
