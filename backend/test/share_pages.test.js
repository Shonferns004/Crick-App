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
  return async (path, agent = 'test') => {
    const res = await fetch(`http://127.0.0.1:${server.address().port}${path}`, { headers: { 'User-Agent': agent }, redirect: 'manual' });
    return { status: res.status, type: res.headers.get('content-type'), location: res.headers.get('location'), text: await res.text() };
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

const PLAY = 'https://play.google.com/store/apps/details?id=com.actiscore.acticos';
const CHROME = 'Mozilla/5.0 (Linux; Android 14; CPH2363) AppleWebKit/537.36 Chrome/143.0 Mobile Safari/537.36';
const intent = (path, fallback) =>
  `intent://cups.example${path}#Intent;scheme=https;package=com.actiscore.acticos;S.browser_fallback_url=${encodeURIComponent(fallback)};end`;

test('a phone opens shared links in the app, and Google Play without it', async (t) => {
  const get = await start(t, filledStore());
  const cases = {
    '/': intent('/p/actiscore', PLAY),
    '/invite/actiscore': intent('/invite/actiscore', PLAY),
    '/invite/team/abc_DEF-123': intent('/invite/team/abc_DEF-123', PLAY),
    '/invite/tournament/tok': intent('/invite/tournament/tok', PLAY),
    '/p/ravi': intent('/p/ravi', PLAY),
    // These have a web page of their own for people without the app.
    '/t/t1': intent('/t/t1', 'https://cups.example/t/t1?web=1'),
    '/m/m1': intent('/m/m1', 'https://cups.example/m/m1?web=1'),
    // The code of a new scorer goes to the app; anything odd is left out.
    '/m/m1?scorer=abc_DEF-123.x': intent('/m/m1?scorer=abc_DEF-123.x', 'https://cups.example/m/m1?web=1'),
    '/m/m1?scorer=a%22;end': intent('/m/m1', 'https://cups.example/m/m1?web=1'),
  };
  for (const [path, location] of Object.entries(cases)) {
    const res = await get(path, CHROME);
    assert.equal(res.status, 302, path);
    assert.equal(res.location, location, path);
  }
});

test('the page itself opens where an app cannot be opened', async (t) => {
  const get = await start(t, filledStore());
  const inWhatsApp = CHROME.replace('CPH2363)', 'CPH2363; wv)');
  for (const [path, agent] of [
    ['/t/t1?web=1', CHROME],
    ['/m/m1?web=1', CHROME],
    ['/t/t1', inWhatsApp],
    ['/t/t1', 'WhatsApp/2.25.1 Android'],
    ['/p/ravi', 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) Mobile/15E148 Safari/604.1'],
    ['/invite/team/tok', 'Mozilla/5.0 (Android 14; Mobile; rv:140.0) Gecko/140.0 Firefox/140.0'],
    ['/?web=1', CHROME],
  ]) {
    const res = await get(path, agent);
    assert.equal(res.status, 200, `${path} ${agent}`);
    assert.match(res.type, /html/);
  }
});

test('an odd address cannot change what the phone opens', async (t) => {
  const get = await start(t, filledStore());
  const res = await get('/p/x%23Intent;package=com.other;end', CHROME);
  assert.ok(res.location.startsWith('intent://cups.example/p/x%23Intent'), res.location);
  assert.equal(res.location.split('#').length, 2);
  assert.ok(res.location.includes('#Intent;scheme=https;package=com.actiscore.acticos;'));
});

test('the invite link leads to the app on Google Play', async (t) => {
  const get = await start(t, filledStore());
  const store = PLAY;
  const phone = await get('/', 'Mozilla/5.0 (Android 14; Mobile; rv:140.0) Gecko/140.0 Firefox/140.0');
  assert.equal(phone.status, 302);
  assert.equal(phone.location, store);

  const others = {
    computer: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/143.0 Safari/537.36',
    iphone: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) Mobile/15E148 Safari/604.1',
    'WhatsApp preview': 'WhatsApp/2.25.1 Android',
    'search engine': 'Mozilla/5.0 (Linux; Android 6.0.1; Nexus 5X) Chrome/143.0 (compatible; Googlebot/2.1)',
  };
  for (const [name, agent] of Object.entries(others)) {
    const page = await get('/', agent);
    assert.equal(page.status, 200, name);
    assert.match(page.type, /html/, name);
    assert.ok(page.text.includes(`href="${store}"`), name);
    assert.equal(tag(page.text, 'og:url'), 'https://cups.example/', name);
    assert.equal(tag(page.text, 'og:image'), 'https://cups.example/share-logo.png', name);
    assert.equal(page.text.match(/<title>/g).length, 1, name);
  }
});

test('other addresses are left to the other routes', async (t) => {
  const get = await start(t, filledStore());
  assert.equal((await get('/t/a%20b')).text, 'other route');
  assert.equal((await get('/m/x/y')).text, 'other route');
  assert.equal((await get('/share-logo.png')).type, 'image/png');
});
