/**
 * Creates the seven "era" broadcast bars as designer overlays.
 * Usage: node scripts/create-era-overlays.mjs
 *   API_BASE   default https://crikapp-api.onrender.com
 *   ADMIN_KEY  default admin123
 */
const BASE = process.env.API_BASE || 'https://crikapp-api.onrender.com';
const KEY = process.env.ADMIN_KEY || 'admin123';

const T = (id, x, y, w, h, text, size, weight, color, align = 'left') => ({
  id, type: 'text', x, y, w, h, text, size, weight, color, align,
  bg: 'transparent', radius: 0, border: 'transparent', borderWidth: 0, pad: 0, opacity: 1,
});

const B = (id, x, y, w, h, bg, radius = 0, border = 'transparent', bw = 0, opacity = 1) => ({
  id, type: 'box', x, y, w, h, bg, radius, border, borderWidth: bw, opacity,
  color: '#000', size: 16, weight: 700, pad: 0, align: 'left',
});

function bar({ bg, accent, ink, muted, y = 946, h = 98, r = 14, sponsor = 'CRIKAPP', sponsorBg = '#000000' }) {
  const L = 40;
  const W = 1840;
  return [
    B('bar', L, y, W, h, bg, r, 'rgba(255,255,255,0.10)', 1, 0.96),
    B('accent', L + 18, y + 12, 8, h - 24, accent, 4),
    T('team', L + 40, y + 12, 130, 32, '{{teamAShort}}', 22, 900, ink),
    T('score', L + 40, y + 40, 180, 48, '{{score}}', 40, 900, ink),
    T('ov', L + 168, y + 54, 120, 26, '({{overs}})', 16, 700, muted),
    T('b1', L + 300, y + 12, 300, 30, '{{batter1}}', 20, 800, ink),
    T('b1s', L + 600, y + 12, 110, 30, '{{batter1Runs}} ({{batter1Balls}})', 18, 800, ink, 'right'),
    T('b2', L + 300, y + 48, 300, 30, '{{batter2}}', 18, 700, muted),
    T('b2s', L + 600, y + 48, 110, 30, '{{batter2Runs}} ({{batter2Balls}})', 18, 700, muted, 'right'),
    B('div', L + 740, y + 16, 2, h - 32, accent, 1, 'transparent', 0, 0.5),
    T('bw', L + 766, y + 12, 220, 30, '{{bowler}}', 19, 800, ink),
    T('bwf', L + 766, y + 48, 220, 30, '{{bowlerFig}}', 16, 700, muted),
    T('ovl', L + 1010, y + 12, 200, 22, 'THIS OVER', 11, 800, muted),
    T('balls', L + 1010, y + 34, 260, 40, '{{overBalls}}', 24, 900, ink),
    T('rrl', L + 1300, y + 12, 160, 22, 'RUN RATE', 11, 800, muted),
    T('rr', L + 1300, y + 34, 140, 40, '{{crr}}', 26, 900, accent),
    B('spon', L + W - 210, y + 10, 196, h - 20, sponsorBg, 10),
    T('spont', L + W - 210, y + 10, 196, h - 20, sponsor, 18, 900, '#ffffff', 'center'),
  ];
}

const er = (name, opts) => ({ name, type: 'custom', active: true, config: { layout: bar(opts) } });

const graphics = [
  er('Era 2010-11', { bg: '#141414', accent: '#d4af37', ink: '#ffffff', muted: '#b8b8b8', sponsorBg: '#2b2b2b' }),
  er('Era 2012-16', { bg: '#f4f5f7', accent: '#d32f2f', ink: '#101010', muted: '#6b7280', sponsorBg: '#111111' }),
  er('Era 2016-18', { bg: '#0d1b3d', accent: '#1b9c4a', ink: '#ffffff', muted: '#9fb3d1', sponsorBg: '#16a34a' }),
  er('Era 2018-20', { bg: '#0b1416', accent: '#00bcd4', ink: '#ffffff', muted: '#8aa3a8', sponsorBg: '#00695c' }),
  er('Era 2021-22', { bg: '#1c1c1c', accent: '#ffc107', ink: '#ffffff', muted: '#a3a3a3', sponsorBg: '#3a2f00' }),
  er('Era 2022-23', { bg: '#0a0f14', accent: '#e91e63', ink: '#ffffff', muted: '#93a1ad', sponsorBg: '#1a1a1a' }),
  er('Era 2023', { bg: '#0b1b3a', accent: '#ff9800', ink: '#ffffff', muted: '#9db0cf', sponsorBg: '#0a2a5e' }),
];

async function main() {
  for (const g of graphics) {
    const res = await fetch(`${BASE}/api/admin/graphics`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-Admin-Key': KEY },
      body: JSON.stringify(g),
    });
    const body = await res.json().catch(() => ({}));
    console.log(res.status, g.name, body.id || body.error || '');
  }
}

main();
