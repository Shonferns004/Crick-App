/** Default broadcast theme library. Admins can edit everything after seeding. */

const commonCss = `
.tr-card { height:100%; box-sizing:border-box; color:var(--tr-text); font-family:var(--tr-font); }
.tr-kicker { font-size:11px; letter-spacing:.18em; text-transform:uppercase; color:var(--tr-muted); font-weight:800; }
.tr-title { font-size:26px; font-weight:900; letter-spacing:-.02em; }
.tr-row { display:flex; align-items:center; gap:16px; }
.tr-muted { color:var(--tr-muted); }
.tr-accent { color:var(--tr-accent); }
.tr-panel { background:var(--tr-panel); border:1px solid var(--tr-border); border-radius:var(--tr-radius); box-shadow:var(--tr-shadow); }
.tr-table { width:100%; border-collapse:collapse; font-size:15px; }
.tr-table th { text-align:left; font-size:11px; letter-spacing:.12em; text-transform:uppercase; color:var(--tr-muted); padding:8px 10px; border-bottom:1px solid var(--tr-border); }
.tr-table td { padding:9px 10px; border-bottom:1px solid color-mix(in srgb, var(--tr-border) 55%, transparent); }
.tr-table td:last-child, .tr-table th:last-child { text-align:right; }
.tr-chip { display:inline-flex; align-items:center; gap:6px; background:var(--tr-primary); color:#071018; font-weight:900; font-size:11px; letter-spacing:.08em; padding:4px 8px; border-radius:999px; }
.tr-list { display:grid; grid-template-columns:1fr 1fr; gap:6px 24px; font-size:15px; }
.tr-list div { display:flex; justify-content:space-between; border-bottom:1px solid color-mix(in srgb, var(--tr-border) 45%, transparent); padding:6px 0; }
.tr-big { font-size:64px; font-weight:900; letter-spacing:-.05em; line-height:1; }
`;

const scorebar = {
  key: 'score_ticker',
  name: 'Score Ticker',
  type: 'scorebar',
  x: 40, y: 36, w: 1840, h: 112, visible: true, z: 40,
  html: `
<div class="tr-card tr-panel" style="display:flex;align-items:center;padding:0 22px;gap:22px;">
  <div style="display:flex;flex-direction:column;min-width:220px;">
    <span class="tr-kicker">{{match.venue}}</span>
    <span style="font-size:15px;font-weight:800;margin-top:4px;">{{teamA.shortName}} v {{teamB.shortName}}</span>
  </div>
  <div style="width:1px;height:64px;background:var(--tr-border);"></div>
  <div style="display:flex;align-items:baseline;gap:10px;min-width:300px;">
    <span class="tr-chip">LIVE</span>
    <span class="tr-big">{{score.runs}}/{{score.wickets}}</span>
    <span style="font-size:18px;color:var(--tr-muted);">({{score.overs}})</span>
  </div>
  <div style="display:flex;flex-direction:column;gap:4px;font-size:14px;min-width:260px;">
    <span><b>{{batter1.name}}</b> {{batter1.runs}} ({{batter1.balls}})</span>
    <span class="tr-muted"><b>{{batter2.name}}</b> {{batter2.runs}} ({{batter2.balls}})</span>
  </div>
  <div style="display:flex;flex-direction:column;gap:4px;font-size:14px;min-width:230px;">
    <span><b>{{bowler.name}}</b> {{bowler.overs}}-{{bowler.runs}}-{{bowler.wickets}}</span>
    <span class="tr-muted">CRR {{score.runRate}}</span>
  </div>
  <div style="margin-left:auto;text-align:right;">
    <div class="tr-kicker">THIS OVER</div>
    <div style="font-size:20px;font-weight:900;letter-spacing:.08em;">{{overBalls}}</div>
  </div>
</div>`,
};

const ticker = {
  key: 'ticker',
  name: 'Ticker',
  type: 'ticker',
  x: 0, y: 1028, w: 1920, h: 52, visible: true, z: 30,
  html: `<div class="tr-card" style="display:flex;align-items:center;gap:14px;padding:0 26px;background:var(--tr-primary);color:#061018;font-weight:800;font-size:16px;white-space:nowrap;overflow:hidden;"><span style="font-size:11px;letter-spacing:.16em;">CRIKAPP · LIVE</span><span style="opacity:.55;">◆</span><span>{{tickerText}}</span><span style="opacity:.55;">◆</span><span>{{match.venue}}</span></div>`,
};

const teamPage = {
  key: 'team_page',
  name: 'Team Page',
  type: 'team_page',
  x: 160, y: 170, w: 1600, h: 720, visible: false, z: 60,
  html: `
<div class="tr-card tr-panel" style="padding:46px 54px;">
  <div class="tr-kicker">TEAM PAGE</div>
  <div class="tr-title" style="margin-top:8px;">{{teamA.name}} vs {{teamB.name}}</div>
  <div class="tr-row" style="margin-top:44px;gap:34px;">
    <div style="flex:1;background:color-mix(in srgb,var(--tr-primary) 14%,transparent);border:1px solid var(--tr-border);border-radius:var(--tr-radius);padding:30px;">
      <div class="tr-kicker">TEAM A</div>
      <div style="font-size:36px;font-weight:900;margin:10px 0 18px;">{{teamA.name}}</div>
      <div style="font-size:18px;color:var(--tr-muted);">{{teamA.shortName}} · {{squadACount}} players</div>
    </div>
    <div style="flex:1;background:color-mix(in srgb,var(--tr-secondary) 40%,transparent);border:1px solid var(--tr-border);border-radius:var(--tr-radius);padding:30px;">
      <div class="tr-kicker">TEAM B</div>
      <div style="font-size:36px;font-weight:900;margin:10px 0 18px;">{{teamB.name}}</div>
      <div style="font-size:18px;color:var(--tr-muted);">{{teamB.shortName}} · {{squadBCount}} players</div>
    </div>
  </div>
  <div style="margin-top:34px;font-size:22px;">
    <span class="tr-accent">LIVE</span> · {{score.runs}}/{{score.wickets}} ({{score.overs}}) · {{match.venue}}
  </div>
</div>`,
};

const playerDetail = {
  key: 'player_detail',
  name: 'Player Detail',
  type: 'player_detail',
  x: 550, y: 230, w: 820, h: 620, visible: false, z: 70,
  html: `
<div class="tr-card tr-panel" style="padding:44px 50px;">
  <div class="tr-kicker">PLAYER DETAIL</div>
  <div class="tr-row" style="justify-content:space-between;margin-top:14px;">
    <div>
      <div style="font-size:40px;font-weight:900;">{{focus.name}}</div>
      <div class="tr-muted" style="font-size:16px;margin-top:6px;">{{focus.teamName}} · {{focus.role}}</div>
    </div>
    <div style="text-align:right;"><div class="tr-kicker">RUNS</div><div class="tr-big">{{focus.runs}}</div></div>
  </div>
  <div class="tr-list" style="margin-top:38px;">
    <div><span>Balls</span><b>{{focus.balls}}</b></div>
    <div><span>Strike rate</span><b>{{focus.strikeRate}}</b></div>
    <div><span>Fours</span><b>{{focus.fours}}</b></div>
    <div><span>Sixes</span><b>{{focus.sixes}}</b></div>
    <div><span>Dismissal</span><b>{{focus.out}}</b></div>
    <div><span>Overs</span><b>{{focus.overs}}</b></div>
    <div><span>Wickets</span><b>{{focus.wickets}}</b></div>
    <div><span>Economy</span><b>{{focus.economy}}</b></div>
  </div>
</div>`,
};

const teamDetail = {
  key: 'team_detail',
  name: 'Team Detail',
  type: 'team_detail',
  x: 550, y: 230, w: 820, h: 620, visible: false, z: 70,
  html: `
<div class="tr-card tr-panel" style="padding:44px 50px;">
  <div class="tr-kicker">TEAM DETAIL</div>
  <div style="font-size:40px;font-weight:900;margin-top:10px;">{{focusTeam.name}}</div>
  <div class="tr-muted" style="font-size:16px;margin-top:6px;">{{focusTeam.shortName}} · {{focusTeam.players}} players</div>
  <div class="tr-table" style="margin-top:26px;">{{{focusTeam.playersHtml}}}</div>
</div>`,
};

const playingXi = {
  key: 'playing_xi',
  name: 'Playing XI',
  type: 'playing_xi',
  x: 160, y: 150, w: 1600, h: 780, visible: false, z: 65,
  html: `
<div class="tr-card tr-panel" style="padding:40px 48px;">
  <div class="tr-kicker">PLAYING XI</div>
  <div class="tr-row" style="gap:60px;margin-top:26px;align-items:flex-start;">
    <div style="flex:1;"><div style="font-size:24px;font-weight:900;margin-bottom:14px;">{{teamA.name}}</div><div class="tr-list" style="grid-template-columns:1fr;">{{{squadAHtml}}}</div></div>
    <div style="flex:1;"><div style="font-size:24px;font-weight:900;margin-bottom:14px;">{{teamB.name}}</div><div class="tr-list" style="grid-template-columns:1fr;">{{{squadBHtml}}}</div></div>
  </div>
</div>`,
};

const scorecard = {
  key: 'scorecard',
  name: 'Scorecard',
  type: 'scorecard',
  x: 120, y: 120, w: 1680, h: 840, visible: false, z: 65,
  html: `
<div class="tr-card tr-panel" style="padding:34px 40px;">
  <div class="tr-row" style="justify-content:space-between;">
    <div><div class="tr-kicker">SCORECARD</div><div class="tr-title">{{battingTeam.name}}</div></div>
    <div class="tr-big" style="font-size:46px;">{{score.runs}}/{{score.wickets}} <span style="font-size:18px;color:var(--tr-muted);">({{score.overs}})</span></div>
  </div>
  <div style="display:grid;grid-template-columns:1.4fr 1fr;gap:34px;margin-top:22px;">
    <div><div class="tr-kicker" style="margin-bottom:8px;">BATTING</div><div class="tr-table">{{{battingCardHtml}}}</div></div>
    <div><div class="tr-kicker" style="margin-bottom:8px;">BOWLING</div><div class="tr-table">{{{bowlingCardHtml}}}</div></div>
  </div>
  <div class="tr-muted" style="margin-top:20px;font-size:14px;">Extras {{extras.total}} · {{extras.detail}}</div>
</div>`,
};

const battingStats = {
  key: 'batting_stats',
  name: 'Batting Statistics',
  type: 'batting_stats',
  x: 160, y: 150, w: 1600, h: 780, visible: false, z: 65,
  html: `<div class="tr-card tr-panel" style="padding:36px 44px;"><div class="tr-kicker">BATTING STATISTICS</div><div class="tr-table" style="margin-top:18px;">{{{battingCardHtml}}}</div></div>`,
};

const bowlingStats = {
  key: 'bowling_stats',
  name: 'Bowling Statistics',
  type: 'bowling_stats',
  x: 160, y: 150, w: 1600, h: 780, visible: false, z: 65,
  html: `<div class="tr-card tr-panel" style="padding:36px 44px;"><div class="tr-kicker">BOWLING STATISTICS</div><div class="tr-table" style="margin-top:18px;">{{{bowlingCardHtml}}}</div></div>`,
};

const partnership = {
  key: 'partnership',
  name: 'Partnership',
  type: 'partnership',
  x: 1270, y: 200, w: 520, h: 210, visible: false, z: 50,
  html: `<div class="tr-card tr-panel" style="padding:26px 30px;"><div class="tr-kicker">PARTNERSHIP</div><div class="tr-big" style="font-size:44px;margin-top:8px;">{{partnership.runs}} <span style="font-size:16px;color:var(--tr-muted);">({{partnership.balls}} balls)</span></div><div class="tr-muted" style="font-size:14px;margin-top:8px;">{{batter1.name}} & {{batter2.name}}</div></div>`,
};

const fallOfWickets = {
  key: 'fall_of_wickets',
  name: 'Fall of Wickets',
  type: 'fall_of_wickets',
  x: 120, y: 760, w: 1680, h: 200, visible: false, z: 55,
  html: `<div class="tr-card tr-panel" style="padding:22px 28px;"><div class="tr-kicker">FALL OF WICKETS</div><div class="tr-muted" style="font-size:16px;margin-top:12px;line-height:1.7;">{{{fallOfWicketsHtml}}}</div></div>`,
};

const matchSummary = {
  key: 'match_summary',
  name: 'Match Summary',
  type: 'match_summary',
  x: 450, y: 250, w: 1020, h: 580, visible: false, z: 70,
  html: `
<div class="tr-card tr-panel" style="padding:46px 52px;">
  <div class="tr-kicker">MATCH SUMMARY</div>
  <div class="tr-title" style="margin-top:10px;">{{teamA.name}} vs {{teamB.name}}</div>
  <div class="tr-big" style="font-size:72px;margin-top:28px;">{{score.runs}}/{{score.wickets}}</div>
  <div class="tr-muted" style="font-size:18px;">{{battingTeam.name}} · {{score.overs}} overs · CRR {{score.runRate}}</div>
  <div class="tr-row" style="margin-top:34px;gap:40px;font-size:16px;">
    <div><div class="tr-kicker">TARGET</div><div style="font-size:26px;font-weight:900;">{{target}}</div></div>
    <div><div class="tr-kicker">NEED</div><div style="font-size:26px;font-weight:900;">{{need}} off {{ballsLeft}}</div></div>
    <div><div class="tr-kicker">RRR</div><div style="font-size:26px;font-weight:900;">{{rrr}}</div></div>
  </div>
</div>`,
};

const toss = {
  key: 'toss',
  name: 'Toss Information',
  type: 'toss',
  x: 660, y: 340, w: 600, h: 360, visible: false, z: 72,
  html: `<div class="tr-card tr-panel" style="padding:42px 46px;"><div class="tr-kicker">TOSS</div><div style="font-size:38px;font-weight:900;margin-top:14px;">{{toss}}</div><div class="tr-muted" style="font-size:16px;margin-top:10px;">{{match.venue}}</div></div>`,
};

const matchResult = {
  key: 'match_result',
  name: 'Match Result',
  type: 'match_result',
  x: 460, y: 340, w: 1000, h: 360, visible: false, z: 72,
  html: `<div class="tr-card tr-panel" style="padding:48px 54px;"><div class="tr-kicker">RESULT</div><div style="font-size:42px;font-weight:900;margin-top:14px;">{{resultText}}</div><div class="tr-muted" style="font-size:16px;margin-top:12px;">{{teamA.name}} vs {{teamB.name}}</div></div>`,
};

const chart = (key, name, type) => ({
  key, name, type,
  x: 260, y: 240, w: 1400, h: 620, visible: false, z: 65,
  html: `<div class="tr-card tr-panel" style="padding:30px 34px;"><div class="tr-kicker">${name.toUpperCase()}</div><div class="tr-chart" data-chart="${type}" style="height:calc(100% - 32px);margin-top:14px;"></div></div>`,
});

export const COMPONENT_LIBRARY = [
  scorebar, ticker, teamPage, playerDetail, teamDetail, playingXi, scorecard,
  battingStats, bowlingStats, partnership, fallOfWickets, matchSummary, toss,
  matchResult, chart('wagon_wheel', 'Wagon Wheel', 'wagon_wheel'),
  chart('manhattan', 'Manhattan Chart', 'manhattan'), chart('worm', 'Worm Chart', 'worm'),
];

export const THEME_PRESETS = [
  {
    name: 'Royal Blue',
    description: 'Broadcast navy with crisp blue highlights.',
    category: 'sport',
    tokens: {
      primary: '#2f81f7', secondary: '#0b2a4a', accent: '#7dd3fc',
      text: '#f8fbff', muted: '#9fb3c8', panel: '#0b1424', border: '#223b5e',
      radius: 12, shadow: '0 18px 45px rgba(0,0,0,.45)',
      font: 'Inter, system-ui, sans-serif', animation: 380,
    },
    background: 'linear-gradient(135deg, #06101f 0%, #0b2a4a 100%)',
  },
  {
    name: 'Neon Arena',
    description: 'Dark arena with electric lime and cyan.',
    category: 'esports',
    tokens: {
      primary: '#c8ff1f', secondary: '#152019', accent: '#4de3ff',
      text: '#ffffff', muted: '#9fb0a3', panel: '#0b110d', border: '#2a3a2f',
      radius: 10, shadow: '0 0 32px rgba(200,255,31,.18)',
      font: 'Inter, system-ui, sans-serif', animation: 300,
    },
    background: 'radial-gradient(circle at 20% 10%, #16231b 0%, #070a08 65%)',
  },
  {
    name: 'Power Play',
    description: 'Warm stadium orange with bold type.',
    category: 'sport',
    tokens: {
      primary: '#ff8a1f', secondary: '#3a1d0a', accent: '#ffd166',
      text: '#fff8ef', muted: '#d8b79a', panel: '#1a0e07', border: '#4a2a15',
      radius: 14, shadow: '0 20px 50px rgba(0,0,0,.5)',
      font: 'Inter, system-ui, sans-serif', animation: 420,
    },
    background: 'linear-gradient(120deg, #1a0e07 0%, #3a1d0a 100%)',
  },
  {
    name: 'Clean Sport',
    description: 'Light, editorial broadcast graphics.',
    category: 'clean',
    tokens: {
      primary: '#0f766e', secondary: '#dff5f1', accent: '#f59e0b',
      text: '#0f172a', muted: '#64748b', panel: '#ffffff', border: '#cbd5e1',
      radius: 14, shadow: '0 18px 40px rgba(15,23,42,.16)',
      font: 'Inter, system-ui, sans-serif', animation: 360,
    },
    background: 'linear-gradient(180deg, #f8fafc 0%, #e2e8f0 100%)',
  },
];

export function componentConfig(component) {
  return {
    x: component.x ?? 0,
    y: component.y ?? 0,
    w: component.w ?? 600,
    h: component.h ?? 200,
    z: component.z ?? 10,
    visible: component.visible !== false,
    styles: {},
    bindings: {},
    html: component.html || '',
    css: commonCss + (component.css || ''),
    js: '',
    animation: { in: 'fade-up', out: 'fade-out', duration: 380, delay: 0 },
    conditions: [],
  };
}
