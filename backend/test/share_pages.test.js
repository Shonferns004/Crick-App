import assert from 'node:assert/strict';
import test from 'node:test';
import express from 'express';
import { createSharePages } from '../src/sharePages.js';
import { createMemoryStore } from './v1/helpers/memoryStore.js';

async function start(t, store, options = {}) {
  const app = express();
  app.use(createSharePages({ store, publicBase: 'https://cups.example', logger: {}, ...options }));
  app.use((_req, res) => res.status(404).send('other route'));
  const server = await new Promise((resolve) => {
    const s = app.listen(0, '127.0.0.1', () => resolve(s));
  });
  t.after(() => new Promise((resolve) => server.close(resolve)));
  return async (path) => {
    const res = await fetch(`http://127.0.0.1:${server.address().port}${path}`);
    return { status: res.status, type: res.headers.get('content-type'), text: await res.text() };
  };
}

function filledStore() {
  const store = createMemoryStore();
  store.seedTournament({
    id: 't1', name: 'Lions & "Tigers" <Cup>', city: 'Pune', state: 'published',
    start_date: Date.UTC(2026, 11, 1, 6), end_date: Date.UTC(2026, 11, 3, 6), banner_url: 'https://files.example/banner.jpg',
  });
  store.seedTournament({ id: 't2', name: 'Secret plans', state: 'draft', banner_url: 'https://files.example/secret.jpg' });
  store.seedTournament({ id: 't3', name: 'Old Cup', state: 'published', banner_url: 'javascript:alert(1)', logo_url: '' });
  store.__state.teams.push({ id: 'a', name: 'Lions' }, { id: 'b', name: '</title><script>x</script>' });
  store.seedMatch({ id: 'm1', team_a_id: 'a', team_b_id: 'b', status: 'live', tournament: 'Old Cup' });
  return store;
}

const tag = (html, property) => html.match(new RegExp(`<meta (?:property|name)="${property}" content="([^"]*)"`))?.[1];

test('a shared tournament link shows its name, dates and picture', async (t) => {
  const get = await start(t, filledStore());
  const page = await get('/t/t1');
  assert.equal(page.status, 200);
  assert.match(page.type, /html/);
  assert.equal(tag(page.text, 'og:title'), 'Lions &amp; &quot;Tigers&quot; &lt;Cup&gt; — ActiScore');
  assert.match(tag(page.text, 'og:description'), /^Pune · 1 Dec 2026 – 3 Dec 2026 · /);
  assert.equal(tag(page.text, 'og:image'), 'https://files.example/banner.jpg');
  assert.equal(tag(page.text, 'og:url'), 'https://cups.example/t/t1');
  assert.equal(page.text.match(/<title>/g).length, 1);
  assert.equal(page.text.match(/<meta name="description"/g).length, 1);
  assert.match(page.text, /register-card/, 'the page itself is still the registration page');
  assert.equal(tag((await get('/t/t3')).text, 'og:image'), 'https://cups.example/share-logo.png', 'only web pictures');
});

test('a draft gives nothing away', async (t) => {
  const get = await start(t, filledStore());
  const [draft, missing] = [await get('/t/t2'), await get('/t/nope')];
  assert.doesNotMatch(draft.text, /Secret|secret\.jpg/);
  assert.equal(draft.text.replaceAll('t2', 'nope'), missing.text, 'the same page as for an unknown id');
});

test('a shared match link shows both teams, and names cannot add markup', async (t) => {
  const get = await start(t, filledStore());
  const page = await get('/m/m1');
  assert.equal(tag(page.text, 'og:title'), 'Lions vs &lt;/title&gt;&lt;script&gt;x&lt;/script&gt; — ActiScore');
  assert.match(tag(page.text, 'og:description'), /Old Cup · Live now/);
  assert.doesNotMatch(page.text, /<script>x/);
});

test('the page opens without a preview while the database is away', async (t) => {
  const store = filledStore();
  store.getTournament = async () => { throw new Error('database away'); };
  const get = await start(t, store);
  const page = await get('/t/t1');
  assert.equal(page.status, 200);
  assert.match(page.text, /register-card/);
});

test('other addresses are left to the other routes', async (t) => {
  const get = await start(t, filledStore());
  assert.equal((await get('/t/a%20b')).text, 'other route');
  assert.equal((await get('/m/x/y')).text, 'other route');
  assert.equal((await get('/share-logo.png')).type, 'image/png');
});
