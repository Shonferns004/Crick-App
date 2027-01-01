import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync } from 'node:fs';

const SOURCE = readFileSync(new URL('../public/package-runtime.js', import.meta.url), 'utf8');

const SAMPLE = {
  match: { tournament: 'Global T20 Series', officials: 'Sample umpire', pitch: 'Sample pitch', powerplay: '52/1' },
  homeXI: [{ name: 'Sample Player' }],
  event: { subtitle: 'Cracked through the gap' },
  points: [{ team: 'SAMPLE' }],
  sampleOnly: 'never on air',
};

const GRAPHICS = [
  { key: 'scoreboard', behavior: 'persistent', duration: 2 },
  { key: 'compact-scoreboard', behavior: 'persistent', duration: 2 },
  { key: 'event-four', behavior: 'one-shot', duration: 4, elements: [{ text: '{event.player}' }, { children: [{ text: 'to {event.line}', bind: 'event.stat' }] }] },
  { key: 'event-six', behavior: 'one-shot', duration: 4 },
  { key: 'event-wicket', behavior: 'one-shot', duration: 4 },
  { key: 'event-milestone', behavior: 'one-shot', duration: 4 },
  { key: 'match-result', behavior: 'one-shot', duration: 14 },
  { key: 'team-intro', behavior: 'one-shot', duration: 7, elements: [{ text: '{intro.name}' }] },
  { key: 'replay-in', behavior: 'one-shot', duration: 3.2 },
  { key: 'replay-overlay', behavior: 'persistent', duration: 2 },
  { key: 'replay-out', behavior: 'one-shot', duration: 2.6 },
];

/** Runs the real runtime in a small fake browser with its own clock. */
function overlay({ graphics = GRAPHICS, height = 1080 } = {}) {
  let clock = 1_800_000_000_000;
  let timers = [];
  let nextTimer = 1;
  const addTimer = (fn, ms, every) => {
    timers.push({ id: nextTimer, at: clock + (ms || 0), fn, every });
    return nextTimer++;
  };
  const dropTimer = (id) => { timers = timers.filter((x) => x.id !== id); };
  const element = () => ({
    style: { setProperty() {} }, classList: { add() {}, remove() {}, toggle() {} },
    appendChild() {}, setAttribute() {}, innerHTML: '', textContent: '', offsetWidth: 1,
  });
  const nodes = {};
  const document = {
    readyState: 'complete', createElement: element, documentElement: element(), head: element(), body: element(),
    getElementById: (id) => (nodes[id] ??= element()),
  };
  const streams = [];
  class EventSource {
    constructor(url) { this.url = url; this.readyState = 1; this.handlers = {}; streams.push(this); }
    addEventListener(name, fn) { (this.handlers[name] ??= []).push(fn); }
    close() { this.readyState = 2; }
    send(name, data) { (this.handlers[name] || []).forEach((fn) => fn({ data: JSON.stringify(data) })); }
  }
  EventSource.CLOSED = 2;
  const asked = [];
  const answers = {};
  const screen = [];
  const cms = {
    view: structuredClone(SAMPLE), theme: { graphics: structuredClone(graphics) },
    show: (key) => screen.push(key), settle: (key) => screen.push(`settle ${key}`), replay() {}, update() {},
  };
  const window = {
    location: { search: '?match=m1&graphic=scoreboard' }, innerWidth: 1920, innerHeight: height, CMS_RENDERER: cms, listeners: {},
    addEventListener(name, fn) { (this.listeners[name] ??= []).push(fn); }, dispatchEvent() {},
  };
  window.parent = window;
  class FakeDate extends Date { static now() { return clock; } }
  vm.runInNewContext(SOURCE, {
    window, document, EventSource, URLSearchParams, console, Date: FakeDate,
    CustomEvent: class { constructor(type, init) { Object.assign(this, { type }, init); } },
    fetch: async (url) => {
      asked.push(url);
      const body = answers[Object.keys(answers).find((k) => url.includes(k))];
      return { ok: body !== undefined, json: async () => structuredClone(body) };
    },
    setTimeout: (fn, ms) => addTimer(fn, ms), clearTimeout: dropTimer,
    setInterval: (fn, ms) => addTimer(fn, ms, ms), clearInterval: dropTimer,
  });
  return {
    api: window.BroadcastGraphics, cms, screen, streams, asked, answers, window, nodes,
    get stream() { return streams.at(-1); },
    async pass(ms) {
      const end = clock + ms;
      for (;;) {
        const due = timers.filter((x) => x.at <= end).sort((a, b) => a.at - b.at)[0];
        if (!due) break;
        clock = due.at;
        if (due.every) due.at += due.every; else dropTimer(due.id);
        due.fn();
        await new Promise((resolve) => setImmediate(resolve));
      }
      clock = end;
      await new Promise((resolve) => setImmediate(resolve));
    },
  };
}

const LIME = 0xffc8ff2e;
const score = (over = {}) => ({
  matchId: 'm1', status: 'live', overs: 20, venue: 'Oval Maidan', revision: 'r1',
  teamA: { id: 'a', name: 'Riverside XI', shortName: 'RXI', color: LIME },
  teamB: { id: 'b', name: 'Green Park CC', shortName: 'GPC', color: LIME },
  battingTeamId: 'a', inningsNumber: 1, target: null,
  score: { runs: 46, wickets: 1, legalBalls: 33, overs: '5.3', runRate: 8.36 },
  batters: [
    { id: 'p1', name: 'Sudip Kumar Roy', runs: 46, balls: 30, fours: 6, sixes: 1, onStrike: true },
    { id: 'p2', name: 'Niladri', runs: 0, balls: 3, fours: 0, sixes: 0, onStrike: false },
  ],
  rowBatters: [
    { id: 'p2', name: 'Niladri', runs: 0, balls: 3, onStrike: false },
    { id: 'p1', name: 'Sudip Kumar Roy', runs: 46, balls: 30, onStrike: true },
  ],
  bowler: { name: 'Rohit Das', runs: 21, wickets: 1, overs: '2.3' },
  thisOver: ['1', '•', '4'], partnership: { runs: 12, balls: 9 }, projected: 167,
  lastBall: { id: 'b33', number: 33, kind: 'ball', batter: 'Sudip Kumar Roy' },
  squadA: ['Sudip Kumar Roy', 'Niladri'], squadB: ['Rohit Das'], toss: 'Riverside XI won the toss and chose to bat',
  cards: [{
    number: 1, battingTeamId: 'a', runs: 46, wickets: 1, overs: '5.3', runRate: 8.36, fours: 6, sixes: 1, extras: 0,
    batting: [{ name: 'Sudip Kumar Roy', runs: 46, balls: 30, out: false }, { name: 'Amit Sen', runs: 0, balls: 1, out: true }],
    bowling: [{ name: 'Rohit Das', wickets: 1, runs: 21, overs: '2.3' }],
  }],
  ...over,
});
const four = (over = {}) => score({
  revision: 'r2',
  score: { runs: 50, wickets: 1, legalBalls: 34, overs: '5.4', runRate: 8.82 },
  batters: [{ id: 'p1', name: 'Sudip Kumar Roy', runs: 50, balls: 31, fours: 7, sixes: 1, onStrike: true }, { id: 'p2', name: 'Niladri', runs: 0, balls: 3, onStrike: false }],
  lastBall: {
    id: 'b34', number: 34, kind: 'four', runs: 4, batter: 'Sudip Kumar Roy', inningsFours: 9, inningsSixes: 1,
    player: { name: 'Sudip Kumar Roy', runs: 50, balls: 31, fours: 7, sixes: 1 },
  },
  ...over,
});

test('a graphic shows this match only: nothing of the example match is left', () => {
  const o = overlay();
  o.stream.send('hello', score());
  const v = o.cms.view;
  assert.equal(v.sampleOnly, undefined);
  assert.deepEqual([v.match.officials, v.match.pitch, v.match.powerplay, v.match.tournament], ['', '', '', '20 over match']);
  assert.equal(v.points.length, 0);
  assert.deepEqual([...v.homeXI].map((p) => p.name), ['Sudip Kumar Roy', 'Niladri']);
  assert.doesNotMatch(JSON.stringify(v), /Sample|Cracked|Global T20/);

  assert.deepEqual([v.batting.short, v.batting.runs, v.batting.wickets, v.batting.overs], ['RXI', 46, 1, '5.3']);
  assert.equal(v.batter.short, 'S Roy');
  assert.deepEqual([...v.rowBatters].map((b) => [b.short, b.onStrike, b.waiting]), [['Niladri', false, true], ['S Roy', true, false]]);
  assert.deepEqual([v.bowler.figures, v.bowler.overs, v.bowler.economy], ['1-21', '2.3', '8.40'], '2.3 overs are fifteen balls');
  assert.equal(v.match.info, 'Run rate 8.36 · Projected 167');
  assert.deepEqual({ ...v.summary.first.rows[1] }, { batter: 'A Sen', runs: '0', balls: 1, bowler: '', figures: '', bowlerOvers: '' });
  assert.equal(v.summary.first.rows[0].runs, '46*');
  assert.deepEqual([v.summary.second.name, v.summary.second.score], ['Green Park CC', '']);
});

test('two teams in the same colour are told apart, and text stays readable on both', () => {
  const o = overlay();
  o.stream.send('hello', score());
  const { home, away } = o.cms.view;
  assert.equal(home.color, '#c8ff2e');
  assert.notEqual(away.color, home.color);
  assert.deepEqual([home.ink, away.ink], ['#0a1433', '#ffffff']);
  assert.match(decodeURIComponent(home.logo), /RXI/);
  o.stream.send('ball', score({ revision: 'x', teamA: { ...score().teamA, logo: '/logo.png' } }));
  o.stream.send('ball', score({ revision: 'y' }));
  assert.equal(o.cms.view.home.logo, '/logo.png', 'a score without the logo keeps the known one');
});

test('the chase, the result and a tie are worded from the score', () => {
  const o = overlay();
  const chase = (runs, legalBalls, more = {}) => score({
    revision: `c${runs}-${legalBalls}`, battingTeamId: 'b', inningsNumber: 2, target: 60, overs: 5,
    score: { runs, wickets: 2, legalBalls, overs: `${Math.floor(legalBalls / 6)}.${legalBalls % 6}`, runRate: 9 },
    comparison: { first: { runs: 59, wickets: 4, overs: '5.0', runRate: 11.8 } }, ...more,
  });
  o.stream.send('hello', chase(27, 8));
  assert.equal(o.cms.view.match.info, 'Need 33 from 22 balls · RRR 9.00');
  assert.equal(o.cms.view.match.equation, 'GPC NEED 33 FROM 22 BALLS');
  assert.equal(o.cms.view.home.score, '59/4');
  assert.equal(o.cms.view.summary.targetLine, 'Green Park CC need 60 to win');
  o.stream.send('ball', chase(59, 30, { status: 'completed' }));
  assert.equal(o.cms.view.match.outcome, 'Match tied');
  o.stream.send('ball', chase(60, 29, { status: 'completed', resultText: 'Green Park CC won by 8 wickets' }));
  assert.equal(o.cms.view.match.outcome, 'Green Park CC won by 8 wickets');
  assert.equal(o.cms.view.winner.name, 'Green Park CC');
});

test('a boundary, then the fifty it brought, then the score bar without a second entrance', async () => {
  const o = overlay();
  o.stream.send('hello', score());
  assert.deepEqual(o.screen, [], 'a ball that was there already is not celebrated');
  o.stream.send('ball', four());
  assert.equal(o.screen.at(-1), 'event-four');
  assert.deepEqual(
    [o.cms.view.event.player, o.cms.view.event.line, o.cms.view.event.stat, o.cms.view.event.statLabel],
    ['Sudip Kumar Roy', '50 runs · 31 balls', 7, 'Fours'],
  );
  await o.pass(4000);
  assert.equal(o.screen.at(-1), 'event-milestone');
  assert.deepEqual([o.cms.view.event.title, o.cms.view.event.mark, o.cms.view.event.line], ['FIFTY', '50', '7 fours · 1 six']);
  await o.pass(4000);
  assert.equal(o.screen.at(-1), 'settle scoreboard');
  const shown = o.screen.length;
  o.stream.send('ball', four());
  await o.pass(9000);
  assert.equal(o.screen.length, shown, 'the same ball is never shown twice');
});

test('an undo takes the graphic off, and the queued fifty with it', async () => {
  const o = overlay();
  o.stream.send('hello', score());
  o.stream.send('ball', four());
  o.stream.send('ball', score({ revision: 'undo' }));
  assert.equal(o.screen.at(-1), 'settle scoreboard');
  await o.pass(9000);
  assert.equal(o.screen.at(-1), 'settle scoreboard');
});

test('a wicket names the batter who is out and how', () => {
  const o = overlay();
  o.stream.send('hello', score());
  o.stream.send('ball', score({
    revision: 'w', score: { runs: 46, wickets: 2, legalBalls: 34, overs: '5.4', runRate: 8.1 },
    lastBall: { id: 'b34', number: 34, kind: 'wicket', batter: 'Sudip Kumar Roy', dismissed: 'Niladri', how: 'run out (Rohit Das)', player: { name: 'Niladri', runs: 0, balls: 3 } },
  }));
  assert.equal(o.screen.at(-1), 'event-wicket');
  const { player, line, stat, statLabel } = o.cms.view.event;
  assert.deepEqual([player, line, stat, statLabel], ['Niladri', '0 (3) · run out (Rohit Das)', '46/2', 'Overs 5.4']);
});

test('older packages show the real ball in place of their example words', () => {
  const o = overlay();
  o.stream.send('hello', score());
  const [plain, group] = o.cms.theme.graphics.find((g) => g.key === 'event-four').elements;
  assert.deepEqual([plain.text, group.children[0].text, group.children[0].bind], ['{ball.player}', 'to {ball.line}', 'ball.stat']);
  o.stream.send('ball', four());
  assert.equal(o.cms.view.ball.player, 'Sudip Kumar Roy');
});

test('the operator’s graphic is not cut short, and the chosen score bar comes back', async () => {
  const o = overlay();
  o.stream.send('hello', score());
  o.stream.send('graphic-control', { key: 'compact-scoreboard' });
  o.stream.send('graphic-control', { key: 'match-result', duration: 6000 });
  o.stream.send('ball', four());
  assert.equal(o.screen.at(-1), 'match-result');
  await o.pass(6000);
  assert.equal(o.screen.at(-1), 'compact-scoreboard');
  o.stream.send('team-intro', { team: { id: 'b', name: 'Green Park CC' }, duration: 3000 });
  assert.equal(o.screen.at(-1), 'team-intro');
  assert.equal(o.cms.view.intro.name, 'Green Park CC');
  await o.pass(3000);
  assert.equal(o.screen.at(-1), 'compact-scoreboard');
});

test('a missed ball is fetched when the beat names another score', async () => {
  const o = overlay();
  o.answers['/api/live/'] = four();
  o.stream.send('hello', score());
  o.stream.send('beat', { revision: 'r1' });
  await o.pass(10);
  assert.equal(o.asked.filter((u) => u.includes('/api/live/')).length, 0);
  o.stream.send('beat', { revision: 'r2' });
  await o.pass(10);
  assert.equal(o.cms.view.batting.runs, 50);
  o.stream.send('beat', { revision: 'other' });
  o.stream.send('beat', { revision: 'other' });
  await o.pass(10);
  assert.equal(o.asked.filter((u) => u.includes('/api/live/')).length, 2, 'one question for each score');
});

test('a stream that went quiet is opened again', async () => {
  const o = overlay();
  o.stream.send('hello', score());
  o.stream.send('beat', { revision: 'r1' });
  await o.pass(9000);
  assert.equal(o.streams.length, 1);
  await o.pass(8000);
  assert.equal(o.streams.length, 2);
  assert.equal(o.streams[0].readyState, 2, 'the dead one is closed');
  o.streams[0].send('ball', four());
  assert.equal(o.cms.view.batting.runs, 46, 'and no longer listened to');
  o.stream.send('hello', four());
  assert.equal(o.cms.view.batting.runs, 50);
});

test('a source that is taller than 16:9 still shows the full width', () => {
  assert.equal(overlay().nodes.crikappFit.textContent, '');
  const o = overlay({ height: 1440 });
  assert.match(o.nodes.crikappFit.textContent, /scale\(1\).*top:360px/);
  o.window.innerWidth = 1280;
  o.window.innerHeight = 720;
  o.window.listeners.resize.forEach((fn) => fn());
  assert.equal(o.nodes.crikappFit.textContent, '', 'a 16:9 source needs no help');
});
