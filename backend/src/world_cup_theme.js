/**
 * ICC T20 World Cup-inspired broadcast theme.
 * Original design language; not an official ICC product and contains no ICC
 * logos, fonts or trademarks. Team crests are generated from short names.
 */

const WC_CSS = `
.wc { position:relative; font-family:var(--tr-font); color:#fff; }
.wc .tr-table { width:100%; border-collapse:collapse; font-size:15px; }
.wc .tr-table th { text-align:left; font-size:11px; letter-spacing:.14em; text-transform:uppercase; color:var(--tr-muted); padding:9px 10px; border-bottom:1px solid rgba(34,211,238,.3); }
.wc .tr-table td { padding:9px 10px; border-bottom:1px solid rgba(34,211,238,.12); }
.wc .tr-table td:last-child, .wc .tr-table th:last-child { text-align:right; }
.wc .tr-muted { color:var(--tr-muted); }
.wc .tr-card { height:100%; box-sizing:border-box; }
.wc .tr-panel { background:linear-gradient(145deg, rgba(3,10,25,.97), rgba(6,35,72,.95)); border:1px solid rgba(34,211,238,.38); box-shadow:0 28px 70px rgba(0,0,0,.58); }
.wc-panel { background:linear-gradient(145deg, rgba(3,10,25,.97) 0%, rgba(6,35,72,.95) 58%, rgba(8,52,96,.94) 100%); border:1px solid rgba(34,211,238,.38); box-shadow:0 28px 70px rgba(0,0,0,.58), inset 0 1px 0 rgba(255,255,255,.08); }
.wc-cut { clip-path:polygon(0 0, calc(100% - 22px) 0, 100% 22px, 100% 100%, 22px 100%, 0 calc(100% - 22px)); }
.wc-kicker { font-size:13px; letter-spacing:.24em; text-transform:uppercase; color:var(--tr-muted); font-weight:800; }
.wc-live { display:inline-flex; align-items:center; gap:6px; background:var(--tr-primary); color:#03101e; font-size:11px; font-weight:900; letter-spacing:.12em; padding:4px 9px; border-radius:3px; }
.wc-live::before { content:''; width:6px; height:6px; border-radius:50%; background:#03101e; animation:wc-pulse 1.4s infinite; }
.wc-badge { display:grid; place-items:center; width:54px; height:54px; border-radius:12px; background:linear-gradient(145deg,var(--tr-primary),var(--tr-accent)); color:#03101e; font-size:18px; font-weight:900; letter-spacing:.05em; box-shadow:0 10px 24px rgba(34,211,238,.28); }
.wc-score { display:grid; grid-template-columns: 320px 360px 1fr 300px 260px; align-items:center; gap:22px; padding:12px 30px; height:100%; box-sizing:border-box; }
.wc-team { display:flex; align-items:center; gap:12px; }
.wc-team-name b { display:block; font-size:24px; font-weight:900; letter-spacing:.02em; }
.wc-team-name span { display:block; font-size:13px; color:var(--tr-muted); margin-top:2px; }
.wc-score-main .wc-runs { font-size:58px; font-weight:900; line-height:.9; letter-spacing:-.05em; }
.wc-score-main .wc-runs span { font-size:34px; color:var(--tr-muted); }
.wc-score-main .wc-runs i { font-size:17px; font-style:normal; color:var(--tr-muted); margin-left:8px; }
.wc-score-sub { display:flex; align-items:center; gap:10px; margin-top:9px; font-size:12px; color:var(--tr-muted); font-weight:700; letter-spacing:.06em; }
.wc-batting { display:flex; flex-direction:column; gap:6px; }
.wc-batting div { display:flex; justify-content:space-between; gap:12px; border-bottom:1px solid rgba(34,211,238,.16); padding-bottom:5px; }
.wc-batting b { font-size:15px; }
.wc-batting span { font-size:14px; color:var(--tr-muted); }
.wc-bowling b { display:block; font-size:15px; }
.wc-bowling span { display:block; font-size:14px; color:var(--tr-muted); margin-top:3px; }
.wc-bowling em { display:block; font-size:11px; color:var(--tr-primary); font-style:normal; margin-top:4px; letter-spacing:.08em; }
.wc-over { text-align:right; }
.wc-over > span { font-size:10px; letter-spacing:.16em; color:var(--tr-muted); font-weight:800; }
.wc-balls { display:flex; gap:5px; justify-content:flex-end; margin-top:8px; }
.tr-ball { display:grid; place-items:center; min-width:28px; height:28px; padding:0 5px; border-radius:50%; font-size:12px; font-weight:900; background:rgba(255,255,255,.08); }
.tr-ball.four { background:var(--tr-accent); color:#03101e; }
.tr-ball.six { background:var(--tr-primary); color:#03101e; }
.tr-ball.wicket { background:#ef4444; }
.tr-ball.extra { background:#f59e0b; color:#1a0e05; }
.tr-ball.run { background:rgba(255,255,255,.18); }
.wc-target { margin-top:8px; font-size:12px; font-weight:800; letter-spacing:.08em; color:var(--tr-primary); }
.wc-topbar { display:flex; align-items:center; gap:22px; height:100%; padding:0 30px; background:linear-gradient(90deg, rgba(2,8,20,.95), rgba(6,32,66,.92)); border-bottom:1px solid rgba(34,211,238,.35); font-size:12px; letter-spacing:.12em; text-transform:uppercase; font-weight:800; }
.wc-topbar .wc-brand { font-size:15px; color:var(--tr-primary); letter-spacing:.2em; }
.wc-topbar .wc-spacer { flex:1; }
.wc-full { height:100%; padding:46px 56px; box-sizing:border-box; display:flex; flex-direction:column; }
.wc-title { font-size:64px; font-weight:900; line-height:.95; letter-spacing:-.04em; }
.wc-intro-teams { display:grid; grid-template-columns:1fr 120px 1fr; align-items:center; gap:30px; margin-top:50px; }
.wc-crest { width:150px; height:150px; border-radius:24px; display:grid; place-items:center; font-size:48px; font-weight:900; color:#03101e; background:linear-gradient(145deg,var(--tr-primary),var(--tr-accent)); box-shadow:0 24px 60px rgba(34,211,238,.28); }
.wc-intro-team { display:flex; flex-direction:column; align-items:center; gap:18px; text-align:center; }
.wc-intro-team h2 { font-size:42px; font-weight:900; margin:0; }
.wc-vs { font-size:30px; font-weight:900; color:var(--tr-muted); text-align:center; }
.wc-intro-meta { margin-top:auto; display:flex; justify-content:space-between; align-items:flex-end; font-size:15px; color:var(--tr-muted); letter-spacing:.12em; text-transform:uppercase; }
.wc-two-col { display:grid; grid-template-columns:1fr 1fr; gap:34px; margin-top:26px; }
.wc-list { display:grid; gap:6px; }
.wc-list div { display:flex; justify-content:space-between; padding:8px 0; border-bottom:1px solid rgba(34,211,238,.16); font-size:16px; }
.wc-table { width:100%; border-collapse:collapse; font-size:15px; }
.wc-table th { text-align:left; font-size:11px; letter-spacing:.14em; text-transform:uppercase; color:var(--tr-muted); padding:9px 10px; border-bottom:1px solid rgba(34,211,238,.3); }
.wc-table td { padding:9px 10px; border-bottom:1px solid rgba(34,211,238,.12); }
.wc-table td:last-child, .wc-table th:last-child { text-align:right; }
.wc-statrow { display:grid; grid-template-columns:repeat(4,1fr); gap:14px; margin-top:28px; }
.wc-statrow > div { background:rgba(34,211,238,.07); border:1px solid rgba(34,211,238,.18); padding:14px; border-radius:6px; }
.wc-statrow b { display:block; font-size:34px; font-weight:900; line-height:1; }
.wc-statrow span { display:block; margin-top:6px; font-size:10px; letter-spacing:.14em; color:var(--tr-muted); text-transform:uppercase; font-weight:800; }
.wc-avatar { width:130px; height:130px; border-radius:50%; display:grid; place-items:center; font-size:44px; font-weight:900; background:linear-gradient(145deg,var(--tr-primary),var(--tr-accent)); color:#03101e; }
.wc-event { height:100%; display:flex; flex-direction:column; align-items:center; justify-content:center; text-align:center; background:linear-gradient(145deg, rgba(4,14,32,.96), rgba(8,52,96,.94)); border:1px solid rgba(34,211,238,.45); clip-path:polygon(0 0, 92% 0, 100% 12%, 100% 100%, 8% 100%, 0 88%); box-shadow:0 30px 80px rgba(0,0,0,.6); }
.wc-event .big { font-size:128px; font-weight:900; line-height:.8; letter-spacing:-.06em; color:var(--tr-primary); text-shadow:0 0 40px rgba(34,211,238,.45); }
.wc-event .sub { margin-top:18px; font-size:20px; font-weight:800; }
.wc-event .meta { margin-top:8px; font-size:13px; color:var(--tr-muted); letter-spacing:.12em; text-transform:uppercase; }
.wc-event.wicket .big { color:#ef4444; text-shadow:0 0 40px rgba(239,68,68,.45); }
.wc-event.four .big { color:var(--tr-accent); }
.wc-glow { position:absolute; inset:-40px; background:radial-gradient(circle at 50% 40%, rgba(34,211,238,.22), transparent 65%); pointer-events:none; }
@keyframes wc-pulse { 0%,100% { opacity:1; transform:scale(1); } 50% { opacity:.45; transform:scale(.8); } }
@keyframes wc-drop { from { opacity:0; transform:translateY(-30px); } to { opacity:1; transform:translateY(0); } }
@keyframes wc-pop { 0% { opacity:0; transform:scale(.82); } 60% { opacity:1; transform:scale(1.04); } 100% { transform:scale(1); } }
@keyframes wc-sweep { from { clip-path:inset(0 100% 0 0); opacity:0; } to { clip-path:inset(0 0 0 0); opacity:1; } }
@keyframes wc-glow { 0% { filter:drop-shadow(0 0 0 rgba(34,211,238,0)); } 50% { filter:drop-shadow(0 0 26px rgba(34,211,238,.55)); } 100% { filter:drop-shadow(0 0 0 rgba(34,211,238,0)); } }
`;

const c = (key, name, type, x, y, w, h, html, visible = false, z = 30, animation = { in: 'wc-pop', out: 'fade-out', duration: 420 }) => ({
  key,
  name,
  type,
  config: {
    x, y, w, h, z, visible,
    styles: {},
    bindings: {},
    html,
    css: WC_CSS,
    js: '',
    animation,
    conditions: [],
    persistent: ['scorebar', 'ticker', 'top_banner'].includes(type),
    duration: 5000,
  },
});

const teamBadge = '<div class="wc-badge">{{battingTeam.shortName}}</div>';

export const WORLD_CUP_THEME = {
  name: 'ICC T20 World Cup Inspired',
  description:
    'Premium international T20 tournament broadcast package. Original CrikApp design language, not an official ICC product.',
  category: 'international',
  background: 'transparent',
  tokens: {
    primary: '#22d3ee',
    secondary: '#0b2a5b',
    accent: '#3b82f6',
    text: '#ffffff',
    muted: '#9fb3d1',
    panel: 'rgba(5,15,35,0.94)',
    border: 'rgba(34,211,238,0.38)',
    radius: 8,
    shadow: '0 28px 70px rgba(0,0,0,0.58)',
    font: "'Segoe UI', 'Inter', system-ui, sans-serif",
    animation: 420,
  },
  components: [
    c('score_ticker', 'Live Scorebar', 'scorebar', 32, 58, 1856, 112, `
<div class="wc wc-score wc-panel wc-cut">
  <div class="wc-team">${teamBadge}<div class="wc-team-name"><b>{{battingTeam.shortName}}</b><span>{{battingTeam.name}}</span></div></div>
  <div class="wc-score-main">
    <div class="wc-runs">{{score.runs}}<span>/{{score.wickets}}</span><i>({{score.overs}})</i></div>
    <div class="wc-score-sub"><span class="wc-live">LIVE</span>{{inningsLabel}} · CRR {{score.runRate}}</div>
  </div>
  <div class="wc-batting">
    <div><b>{{batter1.name}}</b><span>{{batter1.runs}} ({{batter1.balls}})</span></div>
    <div><b>{{batter2.name}}</b><span>{{batter2.runs}} ({{batter2.balls}})</span></div>
  </div>
  <div class="wc-bowling">
    <b>{{bowler.name}}</b><span>{{bowler.overs}}-{{bowler.runs}}-{{bowler.wickets}}</span><em>ECON {{bowler.economy}}</em>
    <div class="wc-target">{{targetLine}}</div>
  </div>
  <div class="wc-over"><span>LAST SIX</span><div class="wc-balls">{{{lastSixHtml}}}</div><div class="wc-target">{{partnership.runs}} partnership</div></div>
</div>`, true, 55),

    c('top_banner', 'Top Score Banner', 'top_banner', 0, 0, 1920, 54, `
<div class="wc wc-topbar">
  <span class="wc-live">LIVE</span>
  <span class="wc-brand">{{tournament.name}}</span>
  <span>{{matchDate}}</span>
  <span class="wc-spacer"></span>
  <span>{{match.venue}}</span>
  <span>{{teamA.shortName}} v {{teamB.shortName}}</span>
  <span>{{inningsLabel}}</span>
</div>`, true, 50, { in: 'wc-sweep', out: 'fade-out', duration: 420 }),

    c('match_intro', 'Match Intro', 'team_page', 0, 0, 1920, 1080, `
<div class="wc wc-full">
  <div class="wc-kicker">{{tournament.name}} · {{matchDate}}</div>
  <div class="wc-title" style="margin-top:14px;">MATCH DAY</div>
  <div class="wc-intro-teams">
    <div class="wc-intro-team"><div class="wc-crest">{{teamA.shortName}}</div><h2>{{teamA.name}}</h2><div class="wc-kicker">{{teamA.shortName}}</div></div>
    <div class="wc-vs">VS</div>
    <div class="wc-intro-team"><div class="wc-crest">{{teamB.shortName}}</div><h2>{{teamB.name}}</h2><div class="wc-kicker">{{teamB.shortName}}</div></div>
  </div>
  <div class="wc-intro-meta"><span>{{match.venue}}</span><span>{{inningsLabel}}</span><span>{{matchDate}}</span></div>
</div>`, false, 80, { in: 'wc-pop', out: 'fade-out', duration: 720 }),

    c('toss', 'Toss Announcement', 'toss', 480, 280, 960, 520, `
<div class="wc wc-panel wc-cut" style="height:100%;padding:48px 54px;box-sizing:border-box;">
  <div class="wc-kicker">TOSS · {{match.venue}}</div>
  <div class="wc-title" style="font-size:46px;margin-top:18px;">{{tossWinner}}</div>
  <div style="font-size:26px;font-weight:800;color:var(--tr-primary);margin-top:10px;">{{tossDecisionText}}</div>
  <div class="wc-statrow" style="grid-template-columns:1fr 1fr;">
    <div><b>{{teamA.shortName}}</b><span>{{teamA.name}}</span></div>
    <div><b>{{teamB.shortName}}</b><span>{{teamB.name}}</span></div>
  </div>
  <div style="margin-top:auto;font-size:14px;color:var(--tr-muted);">{{toss}}</div>
</div>`, false, 78, { in: 'wc-sweep', out: 'fade-out', duration: 520 }),

    c('playing_xi', 'Playing XI', 'playing_xi', 110, 110, 1700, 860, `
<div class="wc wc-panel wc-cut" style="height:100%;padding:36px 44px;box-sizing:border-box;">
  <div class="wc-kicker">PLAYING XI</div>
  <div class="wc-two-col">
    <div><div class="wc-crest" style="width:76px;height:76px;font-size:24px;margin-bottom:14px;">{{teamA.shortName}}</div><h2 style="margin:0 0 12px;">{{teamA.name}}</h2><div class="wc-list">{{{squadAHtml}}}</div></div>
    <div><div class="wc-crest" style="width:76px;height:76px;font-size:24px;margin-bottom:14px;">{{teamB.shortName}}</div><h2 style="margin:0 0 12px;">{{teamB.name}}</h2><div class="wc-list">{{{squadBHtml}}}</div></div>
  </div>
</div>`, false, 76),

    c('player_profile', 'Player Profile', 'player_detail', 460, 220, 1000, 640, `
<div class="wc wc-panel wc-cut" style="height:100%;padding:40px 46px;box-sizing:border-box;">
  <div style="display:flex;gap:28px;align-items:center;">
    <div class="wc-avatar">{{focus.initials}}</div>
    <div><div class="wc-kicker">{{focus.role}} · {{focus.teamName}}</div><div class="wc-title" style="font-size:44px;margin-top:8px;">{{focus.name}}</div><div style="margin-top:8px;font-size:15px;color:var(--tr-muted);">{{focus.out}}</div></div>
  </div>
  <div class="wc-statrow">
    <div><b>{{focus.runs}}</b><span>Runs</span></div><div><b>{{focus.balls}}</b><span>Balls</span></div>
    <div><b>{{focus.strikeRate}}</b><span>Strike rate</span></div><div><b>{{focus.fours}}/{{focus.sixes}}</b><span>4s / 6s</span></div>
  </div>
</div>`, false, 74, { in: 'wc-pop', out: 'fade-out', duration: 480 }),

    c('batter_stats', 'Batsman Statistics', 'batting_stats', 1170, 230, 660, 400, `
<div class="wc wc-panel wc-cut" style="height:100%;padding:28px 32px;box-sizing:border-box;">
  <div class="wc-kicker">BATSMAN</div>
  <div style="font-size:32px;font-weight:900;margin-top:10px;">{{batter1.name}}</div>
  <div class="wc-statrow" style="grid-template-columns:repeat(3,1fr);">
    <div><b>{{batter1.runs}}</b><span>Runs</span></div><div><b>{{batter1.balls}}</b><span>Balls</span></div><div><b>{{batter1.strikeRate}}</b><span>SR</span></div>
  </div>
  <div class="wc-table" style="margin-top:18px;"><table class="wc-table"><tbody><tr><td>Fours</td><td>{{batter1.fours}}</td></tr><tr><td>Sixes</td><td>{{batter1.sixes}}</td></tr><tr><td>Partnership</td><td>{{partnership.runs}} ({{partnership.balls}})</td></tr></tbody></table></div>
</div>`, false, 72),

    c('bowler_stats', 'Bowler Statistics', 'bowling_stats', 1170, 650, 660, 360, `
<div class="wc wc-panel wc-cut" style="height:100%;padding:28px 32px;box-sizing:border-box;">
  <div class="wc-kicker">BOWLER</div>
  <div style="font-size:32px;font-weight:900;margin-top:10px;">{{bowler.name}}</div>
  <div class="wc-statrow" style="grid-template-columns:repeat(4,1fr);">
    <div><b>{{bowler.overs}}</b><span>Overs</span></div><div><b>{{bowler.runs}}</b><span>Runs</span></div><div><b>{{bowler.wickets}}</b><span>Wkts</span></div><div><b>{{bowler.economy}}</b><span>Econ</span></div>
  </div>
  <div class="wc-kicker" style="margin-top:18px;">THIS OVER</div><div class="wc-balls" style="justify-content:flex-start;">{{{lastSixHtml}}}</div>
</div>`, false, 72),

    c('scorecard', 'Full Scorecard', 'scorecard', 90, 90, 1740, 900, `
<div class="wc wc-panel wc-cut" style="height:100%;padding:34px 40px;box-sizing:border-box;">
  <div style="display:flex;justify-content:space-between;align-items:flex-end;">
    <div><div class="wc-kicker">SCORECARD · {{inningsLabel}}</div><div class="wc-title" style="font-size:38px;margin-top:8px;">{{battingTeam.name}}</div></div>
    <div style="font-size:54px;font-weight:900;">{{score.runs}}/{{score.wickets}} <span style="font-size:18px;color:var(--tr-muted);">({{score.overs}})</span></div>
  </div>
  <div class="wc-two-col" style="grid-template-columns:1.35fr 1fr;margin-top:18px;">
    <div><div class="wc-kicker" style="margin-bottom:8px;">BATTING</div><div class="wc-table">{{{battingCardHtml}}}</div></div>
    <div><div class="wc-kicker" style="margin-bottom:8px;">BOWLING</div><div class="wc-table">{{{bowlingCardHtml}}}</div></div>
  </div>
  <div style="margin-top:18px;font-size:14px;color:var(--tr-muted);">Extras {{extras.total}} · {{extras.detail}} · {{boundaries}} boundaries</div>
</div>`, false, 74),

    c('fall_of_wickets', 'Fall of Wickets', 'fall_of_wickets', 100, 770, 1720, 220, `
<div class="wc wc-panel wc-cut" style="height:100%;padding:24px 32px;box-sizing:border-box;">
  <div class="wc-kicker">FALL OF WICKETS</div>
  <div style="margin-top:14px;font-size:17px;line-height:1.8;color:var(--tr-muted);">{{{fallOfWicketsHtml}}}</div>
</div>`, false, 70),

    c('partnership', 'Partnership', 'partnership', 1170, 760, 660, 230, `
<div class="wc wc-panel wc-cut" style="height:100%;padding:26px 30px;box-sizing:border-box;">
  <div class="wc-kicker">PARTNERSHIP</div>
  <div style="font-size:54px;font-weight:900;margin-top:8px;">{{partnership.runs}} <span style="font-size:16px;color:var(--tr-muted);">({{partnership.balls}} balls)</span></div>
  <div style="margin-top:10px;font-size:15px;color:var(--tr-muted);">{{batter1.name}} & {{batter2.name}}</div>
</div>`, false, 70),

    c('last_six', 'Last Six Balls', 'last_six', 1170, 1000, 660, 70, `
<div class="wc wc-panel" style="height:100%;padding:0 24px;display:flex;align-items:center;gap:18px;box-sizing:border-box;">
  <span class="wc-kicker">LAST SIX</span><div class="wc-balls">{{{lastSixHtml}}}</div>
</div>`, false, 68),

    c('match_situation', 'Match Situation', 'match_summary', 1200, 250, 620, 420, `
<div class="wc wc-panel wc-cut" style="height:100%;padding:30px 34px;box-sizing:border-box;">
  <div class="wc-kicker">MATCH SITUATION</div>
  <div style="font-size:60px;font-weight:900;margin-top:10px;">{{need}} <span style="font-size:18px;color:var(--tr-muted);">runs needed</span></div>
  <div class="wc-statrow" style="grid-template-columns:repeat(3,1fr);">
    <div><b>{{ballsLeft}}</b><span>Balls</span></div><div><b>{{rrr}}</b><span>RRR</span></div><div><b>{{score.runRate}}</b><span>CRR</span></div>
  </div>
  <div class="wc-table" style="margin-top:14px;"><table class="wc-table"><tbody><tr><td>Wickets left</td><td>{{wicketsLeft}}</td></tr><tr><td>Projected</td><td>{{projected}}</td></tr><tr><td>Target</td><td>{{target}}</td></tr></tbody></table></div>
</div>`, false, 70),

    c('match_result', 'Match Result', 'match_result', 400, 280, 1120, 520, `
<div class="wc wc-panel wc-cut" style="height:100%;padding:48px 54px;box-sizing:border-box;">
  <div class="wc-kicker">RESULT · {{tournament.name}}</div>
  <div class="wc-title" style="font-size:50px;margin-top:16px;">{{resultText}}</div>
  <div class="wc-statrow" style="grid-template-columns:1fr 1fr;">
    <div><b>{{teamA.shortName}}</b><span>{{teamA.name}}</span></div><div><b>{{teamB.shortName}}</b><span>{{teamB.name}}</span></div>
  </div>
  <div style="margin-top:auto;display:flex;gap:30px;font-size:15px;color:var(--tr-muted);"><span>Best bat: {{bestBatter.name}} {{bestBatter.runs}}</span><span>Best bowl: {{bestBowler.name}} {{bestBowler.wickets}}/{{bestBowler.runs}}</span></div>
</div>`, false, 80, { in: 'wc-glow', out: 'fade-out', duration: 720 }),

    c('player_of_match', 'Player of the Match', 'player_detail', 420, 240, 1080, 600, `
<div class="wc wc-panel wc-cut" style="height:100%;padding:46px 52px;box-sizing:border-box;">
  <div class="wc-kicker">PLAYER OF THE MATCH</div>
  <div style="display:flex;gap:30px;align-items:center;margin-top:24px;">
    <div class="wc-avatar" style="width:150px;height:150px;font-size:52px;">{{playerOfMatch.initials}}</div>
    <div><div class="wc-title" style="font-size:48px;">{{playerOfMatch.name}}</div><div style="font-size:18px;color:var(--tr-muted);margin-top:8px;">{{battingTeam.name}}</div></div>
  </div>
  <div class="wc-statrow"><div><b>{{playerOfMatch.runs}}</b><span>Runs</span></div><div><b>{{playerOfMatch.balls}}</b><span>Balls</span></div><div><b>{{playerOfMatch.fours}}</b><span>Fours</span></div><div><b>{{playerOfMatch.sixes}}</b><span>Sixes</span></div></div>
</div>`, false, 82, { in: 'wc-glow', out: 'fade-out', duration: 680 }),

    c('team_comparison', 'Team Comparison', 'team_page', 260, 200, 1400, 680, `
<div class="wc wc-panel wc-cut" style="height:100%;padding:38px 44px;box-sizing:border-box;">
  <div class="wc-kicker">TEAM COMPARISON</div>
  <div class="wc-two-col" style="margin-top:18px;">
    <div><h2 style="margin:0 0 10px;">{{comparison.first.teamName}}</h2><div class="wc-table"><table class="wc-table"><tbody><tr><td>Runs</td><td>{{comparison.first.runs}}</td></tr><tr><td>Wickets</td><td>{{comparison.first.wickets}}</td></tr><tr><td>Overs</td><td>{{comparison.first.overs}}</td></tr><tr><td>Run rate</td><td>{{comparison.first.runRate}}</td></tr><tr><td>Boundaries</td><td>{{comparison.first.boundaries}}</td></tr><tr><td>Extras</td><td>{{comparison.first.extras}}</td></tr></tbody></table></div></div>
    <div><h2 style="margin:0 0 10px;">{{comparison.second.teamName}}</h2><div class="wc-table"><table class="wc-table"><tbody><tr><td>Runs</td><td>{{comparison.second.runs}}</td></tr><tr><td>Wickets</td><td>{{comparison.second.wickets}}</td></tr><tr><td>Overs</td><td>{{comparison.second.overs}}</td></tr><tr><td>Run rate</td><td>{{comparison.second.runRate}}</td></tr><tr><td>Boundaries</td><td>{{comparison.second.boundaries}}</td></tr><tr><td>Extras</td><td>{{comparison.second.extras}}</td></tr></tbody></table></div></div>
  </div>
</div>`, false, 72),

    c('powerplay', 'Powerplay', 'team_page', 1240, 320, 560, 340, `
<div class="wc wc-panel wc-cut" style="height:100%;padding:28px 32px;box-sizing:border-box;">
  <div class="wc-kicker">POWERPLAY</div>
  <div style="font-size:54px;font-weight:900;margin-top:10px;">{{powerplay.runs}}/{{powerplay.wickets}}</div>
  <div class="wc-statrow" style="grid-template-columns:1fr 1fr;"><div><b>{{powerplay.overs}}</b><span>Overs</span></div><div><b>{{powerplay.runRate}}</b><span>Run rate</span></div></div>
  <div style="font-size:13px;color:var(--tr-muted);margin-top:14px;">First 6 overs · {{teamA.shortName}} v {{teamB.shortName}}</div>
</div>`, false, 70),

    c('strategic_timeout', 'Strategic Timeout', 'match_summary', 560, 320, 800, 440, `
<div class="wc wc-event" style="animation:wc-glow 2s infinite;">
  <div class="wc-kicker" style="color:var(--tr-primary);">STRATEGIC TIMEOUT</div>
  <div class="big" style="font-size:96px;">2:30</div>
  <div class="sub">{{teamA.shortName}} v {{teamB.shortName}}</div>
  <div class="meta">{{match.venue}} · {{inningsLabel}}</div>
</div>`, false, 78, { in: 'wc-pop', out: 'fade-out', duration: 600 }),

    c('four', 'FOUR Announcement', 'match_summary', 720, 330, 480, 360, `
<div class="wc wc-event four"><div class="wc-kicker">BOUNDARY</div><div class="big">4</div><div class="sub">{{batter1.name}} · {{batter1.runs}} ({{batter1.balls}})</div><div class="meta">CRR {{score.runRate}}</div></div>`, false, 90, { in: 'wc-pop', out: 'fade-out', duration: 480 }),

    c('six', 'SIX Announcement', 'match_summary', 720, 330, 480, 360, `
<div class="wc wc-event"><div class="wc-kicker">MAXIMUM</div><div class="big">6</div><div class="sub">{{batter1.name}} · {{batter1.runs}} ({{batter1.balls}})</div><div class="meta">{{sixes}} sixes this innings</div></div>`, false, 90, { in: 'wc-glow', out: 'fade-out', duration: 520 }),

    c('wicket', 'WICKET Announcement', 'match_summary', 720, 330, 480, 360, `
<div class="wc wc-event wicket"><div class="wc-kicker">WICKET</div><div class="big">W</div><div class="sub">{{lastWicket.batter}}</div><div class="meta">{{lastWicket.score}}-{{lastWicket.wicket}} · {{lastWicket.over}}</div></div>`, false, 90, { in: 'wc-pop', out: 'fade-out', duration: 520 }),

    c('fifty', 'FIFTY Announcement', 'match_summary', 620, 300, 680, 420, `
<div class="wc wc-event"><div class="wc-kicker">FIFTY</div><div class="big">50</div><div class="sub">{{batter1.name}}</div><div class="meta">{{batter1.runs}} runs · {{batter1.balls}} balls · SR {{batter1.strikeRate}}</div></div>`, false, 92, { in: 'wc-glow', out: 'fade-out', duration: 680 }),

    c('hundred', 'HUNDRED Announcement', 'match_summary', 620, 300, 680, 420, `
<div class="wc wc-event"><div class="wc-kicker">HUNDRED</div><div class="big">100</div><div class="sub">{{batter1.name}}</div><div class="meta">{{batter1.runs}} runs · {{batter1.balls}} balls · SR {{batter1.strikeRate}}</div></div>`, false, 92, { in: 'wc-glow', out: 'fade-out', duration: 760 }),

    c('five_wicket', 'Five-Wicket Haul', 'match_summary', 620, 300, 680, 420, `
<div class="wc wc-event"><div class="wc-kicker">FIVE-WICKET HAUL</div><div class="big">5</div><div class="sub">{{bowler.name}}</div><div class="meta">{{bowler.overs}}-{{bowler.runs}}-{{bowler.wickets}} · Econ {{bowler.economy}}</div></div>`, false, 92, { in: 'wc-pop', out: 'fade-out', duration: 760 }),

    c('maiden', 'Maiden Over', 'match_summary', 680, 340, 560, 340, `
<div class="wc wc-event"><div class="wc-kicker">MAIDEN OVER</div><div class="big">0</div><div class="sub">{{bowler.name}}</div><div class="meta">{{bowler.overs}} overs · Econ {{bowler.economy}}</div></div>`, false, 90, { in: 'wc-pop', out: 'fade-out', duration: 600 }),

    c('wagon_wheel', 'Wagon Wheel', 'wagon_wheel', 260, 220, 1400, 640, '<div class="wc wc-panel wc-cut" style="height:100%;padding:26px 30px;box-sizing:border-box;"><div class="wc-kicker">WAGON WHEEL</div><div style="height:calc(100% - 28px);" class="tr-chart" data-chart="wagon_wheel"></div></div>', false, 74),
    c('manhattan', 'Manhattan Chart', 'manhattan', 260, 220, 1400, 640, '<div class="wc wc-panel wc-cut" style="height:100%;padding:26px 30px;box-sizing:border-box;"><div class="wc-kicker">MANHATTAN</div><div style="height:calc(100% - 28px);" class="tr-chart" data-chart="manhattan"></div></div>', false, 74),
    c('worm', 'Worm Chart', 'worm', 260, 220, 1400, 640, '<div class="wc wc-panel wc-cut" style="height:100%;padding:26px 30px;box-sizing:border-box;"><div class="wc-kicker">WORM</div><div style="height:calc(100% - 28px);" class="tr-chart" data-chart="worm"></div></div>', false, 74),
    c('run_rate', 'Run Rate Comparison', 'run_rate', 260, 220, 1400, 640, '<div class="wc wc-panel wc-cut" style="height:100%;padding:26px 30px;box-sizing:border-box;"><div class="wc-kicker">RUN RATE</div><div style="height:calc(100% - 28px);" class="tr-chart" data-chart="run_rate"></div></div>', false, 74),
    c('partnership_chart', 'Partnership Chart', 'partnership_chart', 260, 220, 1400, 640, '<div class="wc wc-panel wc-cut" style="height:100%;padding:26px 30px;box-sizing:border-box;"><div class="wc-kicker">PARTNERSHIPS</div><div style="height:calc(100% - 28px);" class="tr-chart" data-chart="partnership_chart"></div></div>', false, 74),
    c('bowling_chart', 'Bowling Analysis', 'bowling_chart', 260, 220, 1400, 640, '<div class="wc wc-panel wc-cut" style="height:100%;padding:26px 30px;box-sizing:border-box;"><div class="wc-kicker">BOWLING ANALYSIS</div><div style="height:calc(100% - 28px);" class="tr-chart" data-chart="bowling_chart"></div></div>', false, 74),
    c('pitch_map', 'Pitch Map', 'pitch_map', 260, 220, 1400, 640, '<div class="wc wc-panel wc-cut" style="height:100%;padding:26px 30px;box-sizing:border-box;"><div class="wc-kicker">PITCH MAP</div><div class="tr-chart-empty" style="height:calc(100% - 28px);display:flex;align-items:center;justify-content:center;color:var(--tr-muted);">Pitch map requires ball-tracking data</div></div>', false, 74),
  ],
};
