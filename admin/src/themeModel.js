export const uid = (prefix = 'o') =>
  `${prefix}${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;

export const clone = (value) => JSON.parse(JSON.stringify(value));

export const BINDINGS = [
  ['score.runs', 'Runs'],
  ['score.wickets', 'Wickets'],
  ['score.overs', 'Overs'],
  ['score.runRate', 'Current run rate'],
  ['score.legalBalls', 'Legal balls'],
  ['inning.label', 'Innings label'],
  ['teamA.name', 'Team A name'],
  ['teamA.shortName', 'Team A short'],
  ['teamB.name', 'Team B name'],
  ['teamB.shortName', 'Team B short'],
  ['battingTeam.name', 'Batting team'],
  ['battingTeam.shortName', 'Batting team short'],
  ['bowlingTeam.name', 'Bowling team'],
  ['batter1.name', 'Striker name'],
  ['batter1.runs', 'Striker runs'],
  ['batter1.balls', 'Striker balls'],
  ['batter1.strikeRate', 'Striker SR'],
  ['batter2.name', 'Non-striker name'],
  ['batter2.runs', 'Non-striker runs'],
  ['batter2.balls', 'Non-striker balls'],
  ['bowler.name', 'Bowler name'],
  ['bowler.overs', 'Bowler overs'],
  ['bowler.runs', 'Bowler runs'],
  ['bowler.wickets', 'Bowler wickets'],
  ['bowler.economy', 'Bowler economy'],
  ['partnership.runs', 'Partnership runs'],
  ['partnership.balls', 'Partnership balls'],
  ['target', 'Target'],
  ['need', 'Runs needed'],
  ['ballsLeft', 'Balls left'],
  ['targetLine', 'Target line'],
  ['match.venue', 'Venue'],
  ['matchDate', 'Match date'],
  ['tournament.name', 'Tournament'],
  ['powerplay.runs', 'Powerplay runs'],
  ['powerplay.wickets', 'Powerplay wickets'],
  ['extras.total', 'Extras'],
  ['boundaries', 'Boundaries'],
  ['wicketsLeft', 'Wickets left'],
  ['projected', 'Projected score'],
  ['toss', 'Toss text'],
  ['resultText', 'Match result'],
  ['lastWicket.batter', 'Last wicket batter'],
  ['lastWicket.score', 'Last wicket score'],
  ['lastWicket.over', 'Last wicket over'],
  ['bestBatter.name', 'Best batter'],
  ['bestBowler.name', 'Best bowler'],
  ['playerOfMatch.name', 'Player of the match'],
];

const today = new Date().toLocaleDateString('en-GB', {
  day: '2-digit',
  month: 'short',
  year: 'numeric',
}).toUpperCase();

export const SAMPLE = {
  match: { venue: 'Oval Maidan', status: 'live', overs: 20 },
  matchDate: today,
  tournament: { name: 'T20 WORLD CUP', short: 'T20 WC' },
  teamA: { id: 'a', name: 'Riverside XI', shortName: 'RXI' },
  teamB: { id: 'b', name: 'Green Park CC', shortName: 'GPC' },
  battingTeam: { id: 'a', name: 'Riverside XI', shortName: 'RXI' },
  bowlingTeam: { id: 'b', name: 'Green Park CC', shortName: 'GPC' },
  score: { runs: 87, wickets: 2, overs: '9.3', runRate: 9.16, legalBalls: 57 },
  inning: { label: '1ST INNINGS' },
  target: 148,
  need: 61,
  ballsLeft: 63,
  rrr: 5.81,
  targetLine: 'NEED 61 OFF 63',
  batter1: { name: 'Arjun Mehta', runs: 42, balls: 24, fours: 4, sixes: 2, strikeRate: 175.0 },
  batter2: { name: 'Kabir Shah', runs: 27, balls: 19, fours: 3, sixes: 1, strikeRate: 142.1 },
  bowler: { name: 'Vikram Singh', overs: '2.3', runs: 18, wickets: 1, economy: 7.2 },
  partnership: { runs: 52, balls: 31 },
  overBalls: '1 4 0 6 2 1',
  lastSix: [1, 4, 0, 6, 2, 1],
  lastSixHtml:
    '<span class="tr-ball run">1</span><span class="tr-ball four">4</span><span class="tr-ball dot">•</span><span class="tr-ball six">6</span><span class="tr-ball run">2</span><span class="tr-ball run">1</span>',
  extras: { total: 7, detail: '4 wides, 2 byes, 1 leg bye' },
  boundaries: 14,
  wicketsLeft: 8,
  projected: 183,
  toss: 'Riverside XI won the toss and chose to bat',
  resultText: 'Riverside XI won by 26 runs',
  powerplay: { runs: 54, wickets: 1, overs: 6, runRate: 9.0 },
  lastWicket: { batter: 'Dev Patel', score: 61, wicket: 2, over: '6.4' },
  bestBatter: { name: 'Arjun Mehta', runs: 42, balls: 24, fours: 4, sixes: 2 },
  bestBowler: { name: 'Vikram Singh', runs: 18, wickets: 1, overs: '2.3' },
  playerOfMatch: { name: 'Arjun Mehta', initials: 'AM', runs: 42, balls: 24, fours: 4, sixes: 2 },
  comparison: {
    first: { teamName: 'Riverside XI', runs: 148, wickets: 7, overs: '20.0', runRate: 7.4, boundaries: 15, extras: 9 },
    second: { teamName: 'Green Park CC', runs: 87, wickets: 2, overs: '9.3', runRate: 9.16, boundaries: 14, extras: 7 },
  },
  battingCardHtml:
    '<table class="tr-table"><thead><tr><th>Batter</th><th>R</th><th>B</th><th>4s</th><th>6s</th><th>SR</th></tr></thead><tbody><tr><td><b>Arjun Mehta</b><div class="tr-muted">not out</div></td><td>42</td><td>24</td><td>4</td><td>2</td><td>175.0</td></tr><tr><td><b>Kabir Shah</b><div class="tr-muted">caught</div></td><td>27</td><td>19</td><td>3</td><td>1</td><td>142.1</td></tr></tbody></table>',
  bowlingCardHtml:
    '<table class="tr-table"><thead><tr><th>Bowler</th><th>O</th><th>R</th><th>W</th><th>Econ</th></tr></thead><tbody><tr><td><b>Vikram Singh</b></td><td>2.3</td><td>18</td><td>1</td><td>7.20</td></tr></tbody></table>',
  fallOfWicketsHtml: '<span><b>34-1</b> Kabir Shah (4.1)</span> <span><b>61-2</b> Dev Patel (6.4)</span>',
  squadAHtml: '<div><span>Arjun Mehta</span></div><div><span>Kabir Shah</span></div><div><span>Dev Patel</span></div>',
  squadBHtml: '<div><span>Aditya Nair</span></div><div><span>Vikram Singh</span></div><div><span>Imran Khan</span></div>',
  squadA: ['Arjun Mehta', 'Kabir Shah', 'Dev Patel', 'Rohan Iyer', 'Sameer Rao', 'Nikhil Desai'],
  squadB: ['Aditya Nair', 'Vikram Singh', 'Imran Khan', 'Yash Joshi', 'Manav Gupta', 'Rahul Verma'],
  oversRuns: [
    { over: 1, runs: 8, wickets: 0 }, { over: 2, runs: 11, wickets: 0 }, { over: 3, runs: 6, wickets: 1 },
    { over: 4, runs: 14, wickets: 0 }, { over: 5, runs: 9, wickets: 0 }, { over: 6, runs: 12, wickets: 0 },
    { over: 7, runs: 7, wickets: 1 }, { over: 8, runs: 13, wickets: 0 }, { over: 9, runs: 7, wickets: 0 },
  ],
  runRateSeries: [
    { over: 1, runs: 8, rate: 8 }, { over: 2, runs: 19, rate: 9.5 }, { over: 3, runs: 25, rate: 8.33 },
    { over: 4, runs: 39, rate: 9.75 }, { over: 5, runs: 48, rate: 9.6 }, { over: 6, runs: 60, rate: 10 },
    { over: 7, runs: 67, rate: 9.57 }, { over: 8, runs: 80, rate: 10 }, { over: 9, runs: 87, rate: 9.67 },
  ],
  partnerships: [
    { runs: 34, balls: 25 }, { runs: 27, balls: 15 }, { runs: 52, balls: 31 },
  ],
  bowlingStats: [
    { name: 'Vikram Singh', overs: '2.3', runs: 18, wickets: 1 },
    { name: 'Imran Khan', overs: '2.0', runs: 22, wickets: 0 },
    { name: 'Yash Joshi', overs: '2.0', runs: 19, wickets: 1 },
  ],
  wagon: [{ angle: 20, runs: 4 }, { angle: 130, runs: 6 }, { angle: 240, runs: 4 }],
};

export function get(ctx, path) {
  return String(path)
    .split('.')
    .reduce((acc, key) => (acc == null ? undefined : acc[key]), ctx);
}

export function formatValue(value) {
  if (value == null) return '';
  if (typeof value === 'number') return Number.isInteger(value) ? String(value) : value.toFixed(2);
  if (Array.isArray(value)) return value.join(', ');
  if (typeof value === 'object') return '';
  return String(value);
}

export function resolveText(text, ctx = SAMPLE) {
  return String(text ?? '')
    .replace(/\{\{\{([\w.]+)\}\}\}/g, (_, path) => formatValue(get(ctx, path)))
    .replace(/\{\{([\w.]+)\}\}/g, (_, path) => formatValue(get(ctx, path)));
}

export function radiusPath(x, y, w, h, radii = {}) {
  const max = Math.min(w, h) / 2;
  const tl = Math.min(max, Math.max(0, Number(radii.tl) || 0));
  const tr = Math.min(max, Math.max(0, Number(radii.tr) || 0));
  const br = Math.min(max, Math.max(0, Number(radii.br) || 0));
  const bl = Math.min(max, Math.max(0, Number(radii.bl) || 0));
  return [
    `M ${x + tl} ${y}`,
    `H ${x + w - tr}`,
    tr ? `A ${tr} ${tr} 0 0 1 ${x + w} ${y + tr}` : `L ${x + w} ${y}`,
    `V ${y + h - br}`,
    br ? `A ${br} ${br} 0 0 1 ${x + w - br} ${y + h}` : `L ${x + w} ${y + h}`,
    `H ${x + bl}`,
    bl ? `A ${bl} ${bl} 0 0 1 ${x} ${y + h - bl}` : `L ${x} ${y + h}`,
    `V ${y + tl}`,
    tl ? `A ${tl} ${tl} 0 0 1 ${x + tl} ${y}` : `L ${x} ${y}`,
    'Z',
  ].join(' ');
}

export function polygonPoints(type, w, h) {
  if (type === 'triangle') return `${w / 2},0 ${w},${h} 0,${h}`;
  if (type === 'star') {
    const cx = w / 2;
    const cy = h / 2;
    const outer = Math.min(w, h) / 2;
    const inner = outer * 0.45;
    return Array.from({ length: 10 }, (_, i) => {
      const angle = -Math.PI / 2 + (i * Math.PI) / 5;
      const r = i % 2 === 0 ? outer : inner;
      return `${cx + Math.cos(angle) * r},${cy + Math.sin(angle) * r}`;
    }).join(' ');
  }
  const sides = type === 'pentagon' ? 5 : type === 'hexagon' ? 6 : 6;
  const cx = w / 2;
  const cy = h / 2;
  const r = Math.min(w, h) / 2;
  return Array.from({ length: sides }, (_, i) => {
    const angle = -Math.PI / 2 + (i * 2 * Math.PI) / sides;
    return `${cx + Math.cos(angle) * r},${cy + Math.sin(angle) * r}`;
  }).join(' ');
}

const base = {
  id: '',
  type: 'rect',
  name: 'Rectangle',
  x: 60,
  y: 60,
  w: 240,
  h: 120,
  rotation: 0,
  opacity: 1,
  hidden: false,
  locked: false,
  fill: { type: 'solid', color: '#22d3ee', stops: ['#22d3ee', '#3b82f6'], angle: 135 },
  stroke: { color: 'transparent', width: 0, align: 'center' },
  radii: { tl: 12, tr: 12, br: 12, bl: 12, linked: true },
  shadow: { color: 'rgba(0,0,0,.45)', x: 0, y: 12, blur: 30, enabled: false },
  blur: 0,
  blend: 'normal',
  text: {
    content: 'Text',
    fontFamily: 'Segoe UI, Inter, system-ui, sans-serif',
    fontSize: 32,
    weight: 800,
    lineHeight: 1.1,
    letterSpacing: 0,
    align: 'left',
    transform: 'none',
    color: '#ffffff',
    binding: '',
    prefix: '',
    suffix: '',
    fallback: '',
    condition: { field: '', op: 'truthy', value: '' },
  },
  image: { src: '', fit: 'cover' },
  path: '',
  animation: { in: 'fade-up', out: 'fade-out', duration: 420, delay: 0, easing: 'ease-out' },
  keyframes: [],
  trigger: '',
  children: [],
};

export function newObject(type, x = 60, y = 60, patch = {}) {
  const names = {
    rect: 'Rectangle',
    ellipse: 'Ellipse',
    line: 'Line',
    arrow: 'Arrow',
    triangle: 'Triangle',
    polygon: 'Polygon',
    star: 'Star',
    text: 'Text',
    image: 'Image',
    path: 'Vector path',
    group: 'Group',
    frame: 'Frame',
  };
  const defaults = {
    rect: { w: 240, h: 120 },
    ellipse: { w: 180, h: 180 },
    line: { w: 260, h: 2 },
    arrow: { w: 260, h: 40 },
    triangle: { w: 180, h: 160 },
    polygon: { w: 180, h: 180 },
    star: { w: 180, h: 180 },
    text: { w: 360, h: 60 },
    image: { w: 280, h: 180 },
    path: { w: 320, h: 220 },
    group: { w: 320, h: 220 },
    frame: { w: 400, h: 240 },
  };
  return {
    ...clone(base),
    ...defaults[type],
    ...patch,
    id: uid(),
    type,
    name: names[type] || 'Object',
    x,
    y,
  };
}

export function boundsOf(objects = []) {
  const visible = objects.filter((o) => !o.hidden);
  const list = visible.length ? visible : objects;
  if (!list.length) return { x: 0, y: 0, w: 0, h: 0 };
  const minX = Math.min(...list.map((o) => Number(o.x) || 0));
  const minY = Math.min(...list.map((o) => Number(o.y) || 0));
  const maxX = Math.max(...list.map((o) => (Number(o.x) || 0) + (Number(o.w) || 0)));
  const maxY = Math.max(...list.map((o) => (Number(o.y) || 0) + (Number(o.h) || 0)));
  return { x: minX, y: minY, w: maxX - minX, h: maxY - minY };
}

export function objectBounds(objects = []) {
  return boundsOf(objects);
}

export function cssEasing(easing = 'ease-out') {
  if (easing.startsWith('cubic-bezier')) return easing;
  return {
    linear: 'linear',
    ease: 'ease',
    'ease-in': 'ease-in',
    'ease-out': 'ease-out',
    'ease-in-out': 'ease-in-out',
  }[easing] || 'ease-out';
}

export function keyframesCss(object, name) {
  const frames = Array.isArray(object.keyframes) ? [...object.keyframes].sort((a, b) => a.time - b.time) : [];
  if (!frames.length) return '';
  const props = {};
  for (const frame of frames) {
    const time = Math.max(0, Math.min(100, Number(frame.time) || 0));
    if (!props[time]) props[time] = {};
    const value = Number(frame.value);
    if (frame.property === 'translateX') props[time].transform = `${props[time].transform || ''} translateX(${value}px)`;
    else if (frame.property === 'translateY') props[time].transform = `${props[time].transform || ''} translateY(${value}px)`;
    else if (frame.property === 'scale') props[time].transform = `${props[time].transform || ''} scale(${value})`;
    else if (frame.property === 'rotation') props[time].transform = `${props[time].transform || ''} rotate(${value}deg)`;
    else props[time][frame.property] = frame.property === 'opacity' ? value / 100 : value;
  }
  const css = Object.entries(props)
    .sort(([a], [b]) => Number(a) - Number(b))
    .map(([time, values]) => `${time}%{${Object.entries(values).map(([k, v]) => `${k}:${v}`).join(';')}}`)
    .join('');
  return `@keyframes ${name}{${css}}`;
}
