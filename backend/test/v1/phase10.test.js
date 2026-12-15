import test from 'node:test';
import assert from 'node:assert/strict';
import bcrypt from 'bcryptjs';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';
import { createAdminAccount } from '../../src/v1/admin.js';
import { hotp } from '../../src/v1/totp.js';

const PASSWORD = 'correct horse battery staple';
const PASSWORD_HASH = bcrypt.hashSync(PASSWORD, 4);
const ADMIN_PASSWORD = 'admin-password-12345';

async function setup(tctx) {
  const store = createMemoryStore();
  store.seedUser({ id: 'u_alice', name: 'Alice', username: 'alice', email: 'alice@example.com', password_hash: PASSWORD_HASH });
  store.seedUser({ id: 'u_bob', name: 'Bob', username: 'bob', email: 'bob@example.com', password_hash: PASSWORD_HASH });
  store.seedTeam({ id: 'ta', name: 'Alpha XI', short_name: 'ALP', owner_user_id: 'u_alice' });
  store.seedTeam({ id: 'tb', name: 'Bravo XI', short_name: 'BRV', owner_user_id: 'u_bob' });
  store.seedMatch({ id: '4821937', team_a_id: 'ta', team_b_id: 'tb', overs: 20, status: 'live', created_by: 'u_alice' });
  store.__state.products.push(
    { id: 'pr1', name: 'English Willow Bat', category: 'Bats', price: 1000, icon: 'bat' },
    { id: 'pr2', name: 'Leather Ball', category: 'Balls', price: 250, icon: 'ball' },
  );
  let clock = 1_800_000_000_000;
  const app = await startTestApp({ store, now: () => clock });
  tctx.after(() => app.close());
  const admin = await createAdminAccount({
    store,
    env: app.env,
    username: 'root_admin',
    password: ADMIN_PASSWORD,
    now: () => clock,
  });
  const login = async (email) => (await app.request('POST', '/auth/login', { body: { email, password: PASSWORD } })).body;
  const adminLogin = async () => {
    const totp = hotp(admin.totpSecret, Math.floor(clock / 30000), 6);
    const res = await app.request('POST', '/admin/auth/login', {
      body: { username: 'root_admin', password: ADMIN_PASSWORD, totp },
    });
    assert.equal(res.status, 200, JSON.stringify(res.body));
    return { token: res.body.accessToken, stepUp: () => ({ 'x-admin-totp': hotp(admin.totpSecret, Math.floor(clock / 30000), 6) }) };
  };
  return {
    store,
    app,
    advance: (ms) => {
      clock += ms;
    },
    adminLogin,
    alice: await login('alice@example.com'),
    bob: await login('bob@example.com'),
  };
}

test('HTTP: server posts, comments, likes, author-only deletes, reports and admin moderation', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, alice, bob } = ctx;

  const badTitle = await app.request('POST', '/posts', { token: alice.accessToken, body: { title: 'x', body: 'hello' } });
  assert.equal(badTitle.status, 422);

  const postA = await app.request('POST', '/posts', {
    token: alice.accessToken,
    body: { kind: 'community', title: 'Match report', body: 'Great chase at Oval Maidan.' },
  });
  assert.equal(postA.status, 201, JSON.stringify(postA.body));
  assert.equal(postA.body.post.author, 'Alice');
  assert.equal(postA.body.post.likes, 0);
  ctx.advance(1000);
  const postB = await app.request('POST', '/posts', {
    token: bob.accessToken,
    body: { kind: 'looking', title: 'Need an umpire', body: 'Sunday 10am at the ground.', tag: 'umpire' },
  });
  assert.equal(postB.status, 201);

  const all = await app.request('GET', '/posts');
  assert.equal(all.status, 200);
  assert.equal(all.body.items.length, 2);
  assert.equal(all.body.items[0].id, postB.body.post.id);
  const looking = await app.request('GET', '/posts?kind=looking');
  assert.equal(looking.body.items.length, 1);
  const badKind = await app.request('GET', '/posts?kind=nope');
  assert.equal(badKind.status, 422);

  // Comments
  const comment = await app.request('POST', `/posts/${postA.body.post.id}/comments`, {
    token: bob.accessToken,
    body: { body: 'Well played!' },
  });
  assert.equal(comment.status, 201, JSON.stringify(comment.body));
  assert.equal(comment.body.comment.authorName, 'Bob');
  let detail = await app.request('GET', `/posts/${postA.body.post.id}`);
  assert.equal(detail.body.comments.length, 1);
  assert.equal(detail.body.post.commentCount, 1);
  const delComment = await app.request('DELETE', `/comments/${comment.body.comment.id}`, { token: alice.accessToken });
  assert.equal(delComment.status, 403);
  const delOwnComment = await app.request('DELETE', `/comments/${comment.body.comment.id}`, { token: bob.accessToken });
  assert.equal(delOwnComment.status, 200);
  detail = await app.request('GET', `/posts/${postA.body.post.id}`);
  assert.equal(detail.body.comments.length, 0);

  // Likes toggle
  let like = await app.request('POST', `/posts/${postA.body.post.id}/like`, { token: bob.accessToken });
  assert.deepEqual(like.body, { liked: true, likes: 1 });
  like = await app.request('POST', `/posts/${postA.body.post.id}/like`, { token: bob.accessToken });
  assert.deepEqual(like.body, { liked: false, likes: 0 });

  // Author-only delete
  const bobDeleteAlice = await app.request('DELETE', `/posts/${postA.body.post.id}`, { token: bob.accessToken });
  assert.equal(bobDeleteAlice.status, 403);
  const delPost = await app.request('DELETE', `/posts/${postB.body.post.id}`, { token: bob.accessToken });
  assert.equal(delPost.status, 200);
  assert.equal((await app.request('GET', `/posts/${postB.body.post.id}`)).status, 404);

  // Reports + admin moderation
  const report = await app.request('POST', '/reports', {
    token: bob.accessToken,
    body: { entityType: 'post', entityId: postA.body.post.id, reason: 'Spam' },
  });
  assert.equal(report.status, 201, JSON.stringify(report.body));
  const dup = await app.request('POST', '/reports', {
    token: bob.accessToken,
    body: { entityType: 'post', entityId: postA.body.post.id, reason: 'Spam again' },
  });
  assert.equal(dup.status, 409);
  assert.equal(dup.body.error.code, 'ALREADY_REPORTED');
  const badEntity = await app.request('POST', '/reports', {
    token: bob.accessToken,
    body: { entityType: 'post', entityId: 'missing' },
  });
  assert.equal(badEntity.status, 404);
  const badType = await app.request('POST', '/reports', {
    token: bob.accessToken,
    body: { entityType: 'team', entityId: 'ta' },
  });
  assert.equal(badType.status, 422);

  const admin = await ctx.adminLogin();
  const reports = await app.request('GET', '/admin/moderation/reports?status=open', { token: admin.token });
  assert.equal(reports.status, 200);
  assert.equal(reports.body.items.length, 1);
  const reportedByUser = await app.request('GET', '/admin/moderation/reports', { token: alice.accessToken });
  assert.equal(reportedByUser.status, 401);
  const resolved = await app.request('PATCH', `/admin/moderation/reports/${report.body.report.id}`, {
    token: admin.token,
    headers: admin.stepUp(),
    body: { status: 'resolved', hideContent: true },
  });
  assert.equal(resolved.status, 200, JSON.stringify(resolved.body));
  assert.equal(resolved.body.report.status, 'resolved');
  assert.equal((await app.request('GET', `/posts/${postA.body.post.id}`)).status, 404, 'hidden post is no longer public');
  assert.equal((await app.request('GET', '/posts')).body.items.length, 0);
});

test('HTTP: products, demo orders, entitlements, admin-granted entitlement and configured streams', async (tctx) => {
  const ctx = await setup(tctx);
  const { app, alice, bob } = ctx;

  const products = await app.request('GET', '/products');
  assert.equal(products.status, 200);
  assert.equal(products.body.items.length, 2);
  assert.equal(products.body.items[0].price, 1000);

  const anonOrder = await app.request('POST', '/orders', { body: { items: [{ productId: 'pr1', quantity: 1 }] } });
  assert.equal(anonOrder.status, 401);
  const unknownProduct = await app.request('POST', '/orders', {
    token: alice.accessToken,
    body: { items: [{ productId: 'nope', quantity: 1 }] },
  });
  assert.equal(unknownProduct.status, 422);
  const emptyOrder = await app.request('POST', '/orders', { token: alice.accessToken, body: { items: [] } });
  assert.equal(emptyOrder.status, 422);

  const order = await app.request('POST', '/orders', {
    token: alice.accessToken,
    body: {
      items: [
        { productId: 'pr1', quantity: 2 },
        { productId: 'pr2', quantity: 1 },
        { productId: 'pr2', quantity: 1 },
      ],
      total: 1, // client-supplied total must be ignored
    },
  });
  assert.equal(order.status, 201, JSON.stringify(order.body));
  assert.equal(order.body.order.total, 2500); // 2*1000 + 2*250, server-computed
  assert.equal(order.body.order.paymentMode, 'demo');
  assert.equal(order.body.order.demoCheckout, true);
  assert.equal(order.body.order.items.length, 2);
  assert.match(order.body.note, /Demo checkout/);

  const myOrders = await app.request('GET', '/me/orders', { token: alice.accessToken });
  assert.equal(myOrders.body.items.length, 1);
  assert.equal(myOrders.body.items[0].total, 2500);
  assert.equal((await app.request('GET', '/me/orders', { token: bob.accessToken })).body.items.length, 0);

  // Demo checkout grants no paid entitlement automatically.
  let ents = await app.request('GET', '/me/entitlements', { token: alice.accessToken });
  assert.equal(ents.body.items.length, 0);

  const admin = await ctx.adminLogin();
  const noStep = await app.request('POST', '/admin/entitlements/grant', {
    token: admin.token,
    body: { userId: 'u_alice', entitlementKey: 'pro_pass' },
  });
  assert.equal(noStep.status, 401);
  assert.equal(noStep.body.error.code, 'STEP_UP_REQUIRED');
  const grant = await app.request('POST', '/admin/entitlements/grant', {
    token: admin.token,
    headers: admin.stepUp(),
    body: { userId: 'u_alice', entitlementKey: 'pro_pass', source: 'manual' },
  });
  assert.equal(grant.status, 201, JSON.stringify(grant.body));
  ents = await app.request('GET', '/me/entitlements', { token: alice.accessToken });
  assert.equal(ents.body.items.length, 1);
  assert.equal(ents.body.items[0].key, 'pro_pass');
  assert.equal(ents.body.items[0].source, 'manual');
  assert.equal((await app.request('GET', '/me/entitlements', { token: bob.accessToken })).body.items.length, 0);

  // Watch streams
  const noAuthStreams = await app.request('GET', '/admin/streams', { token: alice.accessToken });
  assert.equal(noAuthStreams.status, 401);
  const badUrl = await app.request('POST', '/admin/streams', {
    token: admin.token,
    headers: admin.stepUp(),
    body: { title: 'Bad', playbackUrl: 'javascript:alert(1)' },
  });
  assert.equal(badUrl.status, 422);
  const created = await app.request('POST', '/admin/streams', {
    token: admin.token,
    headers: admin.stepUp(),
    body: {
      title: 'Final — Alpha vs Bravo',
      playbackUrl: 'https://cdn.example.com/live/final.m3u8',
      posterUrl: 'https://cdn.example.com/poster.jpg',
      provider: 'hls',
      status: 'offline',
      ingestKey: 'super-secret-ingest',
      matchId: '4821937',
    },
  });
  assert.equal(created.status, 201, JSON.stringify(created.body));
  assert.equal(created.body.stream.hasIngestKey, true);
  assert.ok(!JSON.stringify(created.body).includes('super-secret-ingest'));
  const streamId = created.body.stream.id;

  assert.equal((await app.request('GET', '/streams')).body.items.length, 0, 'offline streams are not public');
  const noStepPatch = await app.request('PATCH', `/admin/streams/${streamId}`, {
    token: admin.token,
    body: { status: 'live' },
  });
  assert.equal(noStepPatch.status, 401);
  const live = await app.request('PATCH', `/admin/streams/${streamId}`, {
    token: admin.token,
    headers: admin.stepUp(),
    body: { status: 'live' },
  });
  assert.equal(live.status, 200);
  assert.equal(live.body.stream.status, 'live');

  const publicStreams = await app.request('GET', '/streams');
  assert.equal(publicStreams.status, 200);
  assert.equal(publicStreams.body.items.length, 1);
  assert.equal(publicStreams.body.items[0].playbackUrl, 'https://cdn.example.com/live/final.m3u8');
  assert.equal(publicStreams.body.items[0].matchId, '4821937');
  assert.ok(!JSON.stringify(publicStreams.body).includes('ingestKey'));
  assert.ok(!JSON.stringify(publicStreams.body).includes('super-secret-ingest'));
  const oneStream = await app.request('GET', `/streams/${streamId}`);
  assert.equal(oneStream.status, 200);

  const deleted = await app.request('DELETE', `/admin/streams/${streamId}`, {
    token: admin.token,
    headers: admin.stepUp(),
  });
  assert.equal(deleted.status, 200);
  assert.equal((await app.request('GET', '/streams')).body.items.length, 0);

  const actions = ctx.store.__state.audits.map((a) => a.action);
  assert.ok(actions.includes('order.placed'));
  assert.ok(actions.includes('entitlement.granted'));
  assert.ok(actions.includes('stream.created'));
  assert.ok(actions.includes('stream.deleted'));
});
