(() => {
  const params = new URLSearchParams(window.location.search);
  const matchId = params.get('match') || '';
  const preview = params.get('preview') === '1';
  const graphicKey = params.get('graphic') || '';
  const api = (window.BroadcastGraphics = window.BroadcastGraphics || {});
  api.matchId = matchId;
  api.graphic = api.graphic || graphicKey;
  api.currentGraphic = api.currentGraphic || api.graphic || 'scoreboard';
  api.data = api.data || {};
  api.ready = false;
  // The tournament points table from the server; null until it has loaded once.
  api.pointsTable = api.pointsTable || null;
  api.on = (name, fn) => window.addEventListener(`broadcast:${name}`, (event) => fn(event.detail));
  api.emit = (name, detail) => window.dispatchEvent(new CustomEvent(`broadcast:${name}`, { detail }));
  api.trigger = (name, detail) => api.emit(name, detail);
  api.get = (path) => {
    const value = String(path).split('.').reduce((acc, key) => (acc == null ? undefined : acc[key]), api.data);
    return value;
  };

  let replayTimer = null;
  let controlTimer = null;
  let sequenceTimers = [];
  let externalReplay = null;
  let baseGraphic = api.currentGraphic && api.currentGraphic !== 'replay' ? api.currentGraphic : 'scoreboard';

  const themeGraphics = () => {
    const theme = window.CMS_RENDERER && window.CMS_RENDERER.theme;
    return theme && Array.isArray(theme.graphics) ? theme.graphics : [];
  };
  /** The graphics that stay on screen: a score bar, never a replay tag. */
  const staysOnScreen = (g) => Boolean(g && g.behavior === 'persistent' && !/ticker|^replay/i.test(g.key || ''));
  const persistentBaseKey = () => {
    const all = themeGraphics();
    if (staysOnScreen(all.find((g) => g && g.key === baseGraphic))) return baseGraphic;
    const found = all.find(staysOnScreen);
    return found ? found.key : (baseGraphic || 'scoreboard');
  };

  function ensureReplayWatermark() {
    if (document.getElementById('crikappReplayWatermark')) return;
    const el = document.createElement('div');
    el.id = 'crikappReplayWatermark';
    el.style.cssText =
      'position:fixed;top:24px;right:28px;z-index:2147483647;display:none;align-items:center;gap:8px;' +
      'padding:8px 13px;border-radius:3px;background:rgba(8,11,14,.86);border:1px solid rgba(255,255,255,.2);' +
      'color:#fff;font:600 11px/1 "Barlow","Segoe UI",sans-serif;letter-spacing:.18em;text-transform:uppercase;' +
      'box-shadow:0 6px 20px rgba(0,0,0,.35);backdrop-filter:blur(6px);';
    el.innerHTML = '<span class="crikapp-replay-dot"></span><span>Replay</span>';
    document.body.appendChild(el);
  }

  function setReplayWatermark(show) {
    ensureReplayWatermark();
    const el = document.getElementById('crikappReplayWatermark');
    if (el) el.style.display = show ? 'inline-flex' : 'none';
  }

  function replayDuration() {
    const theme = window.CMS_RENDERER && window.CMS_RENDERER.theme;
    const graphic = theme && Array.isArray(theme.graphics)
      ? theme.graphics.find((entry) => entry.key === 'replay')
      : null;
    const seconds = Number(graphic && graphic.duration) || 4.2;
    return Math.max(2200, Math.min(15000, Math.round(seconds * 1000 + 700)));
  }

  function clearSequence() {
    sequenceTimers.forEach((timer) => clearTimeout(timer));
    sequenceTimers = [];
  }

  function graphicMeta(key) {
    return themeGraphics().find((entry) => entry && entry.key === key) || {};
  }

  /** Show a graphic without cancelling the sequence that scheduled it. */
  function showRaw(key) {
    if (!key) return;
    api.currentGraphic = key;
    api.graphic = api.graphic || key;
    try {
      if (window.CMS_RENDERER && typeof window.CMS_RENDERER.show === 'function') {
        window.CMS_RENDERER.show(key);
      }
    } catch (err) {
      console.error('[BroadcastGraphics] sequence graphic failed', err);
    }
  }

  function hasReplaySequence() {
    return themeGraphics().some((entry) => entry && entry.key === 'replay-in');
  }

  /**
   * Full Replay IN -> overlay -> Replay OUT sequence for packages that ship the
   * three replay graphics. Falls back to the legacy watermark otherwise.
   * The overlay hold is the operator's replay duration, not the animation length.
   */
  function startReplaySequence(holdMs) {
    clearSequence();
    setReplayWatermark(false);
    const inMs = Math.max(1200, Math.round((Number(graphicMeta('replay-in').duration) || 3.2) * 1000));
    const outMs = Math.max(1000, Math.round((Number(graphicMeta('replay-out').duration) || 2.6) * 1000));
    const hold = Math.max(1500, Math.min(120000, Number(holdMs) || 5000));
    showRaw('replay-in');
    sequenceTimers.push(setTimeout(() => showRaw('replay-overlay'), inMs));
    sequenceTimers.push(setTimeout(() => showRaw('replay-out'), inMs + hold));
    sequenceTimers.push(setTimeout(() => {
      showRaw(persistentBaseKey());
      clearSequence();
    }, inMs + hold + outMs));
  }

  const style = document.createElement('style');
  style.textContent =
    'html,body{margin:0;padding:0;width:100%;height:100%;background:transparent;overflow:hidden;}' +
    'body{position:relative;}' +
    '*,*::before,*::after{box-sizing:border-box;}' +
    'body{transition:opacity .22s ease;}' +
    'html.crikapp-booting body{opacity:0;}' +
    '.crikapp-team-intro{position:fixed;inset:0;z-index:2147483646;display:none;align-items:center;justify-content:center;pointer-events:none;}' +
    '.crikapp-team-intro.show{display:flex;}' +
    '.crikapp-ti-card{display:flex;align-items:center;gap:28px;min-width:680px;max-width:1100px;padding:28px 44px;border-radius:24px;background:linear-gradient(115deg,var(--ti-team,#e21c28),rgba(5,8,12,.94) 72%);border:1px solid rgba(255,255,255,.18);box-shadow:0 30px 90px rgba(0,0,0,.6);color:#fff;font-family:"Segoe UI",Inter,Roboto,system-ui,sans-serif;animation:crikappTiIn .6s cubic-bezier(.16,1,.3,1) both;}' +
    '.crikapp-ti-badge{width:130px;height:130px;flex:0 0 130px;display:flex;align-items:center;justify-content:center;border-radius:50%;background:rgba(255,255,255,.14);border:3px solid rgba(255,255,255,.34);font-size:34px;font-weight:900;letter-spacing:.03em;text-transform:uppercase;}' +
    '.crikapp-ti-kicker{font-size:13px;font-weight:800;letter-spacing:.24em;color:rgba(255,255,255,.64);}' +
    '.crikapp-ti-name{margin-top:8px;font-size:50px;font-weight:900;letter-spacing:-.03em;line-height:1;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;}' +
    '@keyframes crikappTiIn{from{opacity:0;transform:translateY(40px) scale(.96)}to{opacity:1;transform:translateY(0) scale(1)}}' +
    '@keyframes crikappTiOut{from{opacity:1;transform:translateY(0) scale(1)}to{opacity:0;transform:translateY(-22px) scale(.98)}}' +
    '@keyframes crikappReplayPulse{0%,100%{opacity:.55;transform:scale(1)}50%{opacity:1;transform:scale(1.2)}}' +
    '.crikapp-replay-dot{width:6px;height:6px;border-radius:50%;background:#c81d33;box-shadow:0 0 0 3px rgba(200,29,51,.18);animation:crikappReplayPulse 1.4s ease-in-out infinite;}';
  document.head.appendChild(style);
  // Hide the package's sample/demo content until the first real match payload
  // arrives, so the preview never flashes a different team.
  document.documentElement.classList.add('crikapp-booting');
  if (preview) {
    // Admin preview only: show the sample immediately so the operator can see
    // the template. OBS output stays blank until real live data arrives.
    document.documentElement.classList.remove('crikapp-booting');
  }

  let introTimer = null;
  let introHideTimer = null;

  function ensureTeamIntro() {
    if (document.getElementById('crikappTeamIntro')) return;
    const el = document.createElement('div');
    el.id = 'crikappTeamIntro';
    el.className = 'crikapp-team-intro';
    el.innerHTML =
      '<div class="crikapp-ti-card" id="crikappTiCard">' +
      '<div class="crikapp-ti-badge" id="crikappTiBadge">TEAM</div>' +
      '<div><div class="crikapp-ti-kicker">TEAM INTRO</div>' +
      '<div class="crikapp-ti-name" id="crikappTiName">Team</div></div>' +
      '</div>';
    document.body.appendChild(el);
  }

  // A theme with its own team card (it reads {intro.…}) shows that one.
  function ownTeamIntro() {
    const found = themeGraphics().find((g) => g && g.key === 'team-intro');
    return found && JSON.stringify(found.elements || []).includes('{intro.') ? found : null;
  }

  function showTeamIntro(payload) {
    const own = ownTeamIntro();
    if (own) {
      api.introTeam = payload?.team || null;
      if (api.data && api.data.teamA) applyCms(api.data);
      showForAWhile('team-intro', Math.max(2000, Math.min(15000, Number(payload?.duration) || 6500)));
      return;
    }
    ensureTeamIntro();
    const el = document.getElementById('crikappTeamIntro');
    const card = document.getElementById('crikappTiCard');
    const team = payload?.team || {};
    const color = typeof team.color === 'number'
      ? `#${(team.color & 0xffffff).toString(16).padStart(6, '0')}`
      : String(team.color || '#e21c28');

    el.style.setProperty('--ti-team', color);
    document.getElementById('crikappTiBadge').textContent = String(
      team.shortName || team.name || 'TEAM',
    ).toUpperCase();
    document.getElementById('crikappTiName').textContent = String(team.name || 'Team');
    // The card is drawn for a picture 1920 wide.
    card.style.zoom = String(Math.max(0.2, window.innerWidth / 1920));

    clearTimeout(introTimer);
    clearTimeout(introHideTimer);
    el.classList.add('show');
    card.style.animation = 'none';
    void card.offsetWidth;
    card.style.animation = '';

    const duration = Math.max(2000, Math.min(15000, Number(payload?.duration) || 6500));
    introTimer = setTimeout(() => {
      card.style.animation = 'crikappTiOut .45s ease forwards';
      introHideTimer = setTimeout(() => {
        el.classList.remove('show');
        card.style.animation = '';
      }, 480);
    }, duration);
  }

  function hideTeamIntro() {
    if (api.currentGraphic === 'team-intro') setGraphic(persistentBaseKey());
    const el = document.getElementById('crikappTeamIntro');
    const card = document.getElementById('crikappTiCard');
    if (!el || !card) return;
    clearTimeout(introTimer);
    clearTimeout(introHideTimer);
    card.style.animation = 'crikappTiOut .45s ease forwards';
    introHideTimer = setTimeout(() => {
      el.classList.remove('show');
      card.style.animation = '';
    }, 480);
  }

  function enrich(raw) {
    if (!raw || typeof raw !== 'object') return raw;
    const score = raw.score || {};
    const target = raw.target ?? null;
    const legal = Number(score.legalBalls || 0);
    const overs = Number(raw.overs || 20);
    const ballsLeft = Math.max(0, overs * 6 - legal);
    const need = target ? Math.max(0, Number(target) - Number(score.runs || 0)) : 0;
    const rrr = target && ballsLeft > 0 ? Number((need / (ballsLeft / 6)).toFixed(2)) : 0;
    const teamA = raw.teamA || {};
    const teamB = raw.teamB || {};
    const battingTeam = raw.battingTeam || (raw.battingTeamId === teamA.id ? teamA : teamB);
    const bowlingTeam = raw.bowlingTeam || (raw.battingTeamId === teamA.id ? teamB : teamA);
    const batters = Array.isArray(raw.batters) ? raw.batters : [];
    return {
      ...raw,
      match: { ...raw },
      battingTeam,
      bowlingTeam,
      batter1: raw.batter1 || batters[0] || {},
      batter2: raw.batter2 || batters[1] || {},
      inning: raw.inning || { label: raw.inningsLabel || '' },
      need,
      ballsLeft,
      rrr,
      projected: raw.projected ?? (legal ? Math.round((Number(score.runs || 0) / (legal / 6)) * overs) : 0),
      wicketsLeft: raw.wicketsLeft ?? Math.max(0, 10 - Number(score.wickets || 0)),
      targetLine: target ? `NEED ${need} OFF ${ballsLeft}` : '',
    };
  }

  const hexColor = (value, fallback) => {
    if (typeof value === 'string' && value.trim()) return value.trim();
    if (typeof value === 'number') return `#${(value & 0xffffff).toString(16).padStart(6, '0')}`;
    return fallback;
  };

  const rgbOf = (hex) => {
    const raw = String(hex || '').replace('#', '');
    const n = parseInt(raw.length === 3 ? raw.split('').map((c) => c + c).join('') : raw.slice(0, 6), 16);
    return Number.isNaN(n) ? [31, 111, 235] : [(n >> 16) & 255, (n >> 8) & 255, n & 255];
  };
  const hexOf = (rgb) => `#${rgb.map((v) => Math.round(v).toString(16).padStart(2, '0')).join('')}`;
  const mix = (a, b, amount) => a.map((v, i) => v + (b[i] - v) * amount);
  const luminance = (rgb) => {
    const [r, g, b] = rgb.map((v) => (v / 255 <= 0.03928 ? v / 255 / 12.92 : ((v / 255 + 0.055) / 1.055) ** 2.4));
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
  };
  const NIGHT = [5, 11, 28];
  /** Text colour and shades that go with a team colour. */
  const tonesOf = (color) => {
    const base = rgbOf(color);
    const light = 1.05 / (luminance(base) + 0.05) < 3;
    return {
      ink: light ? '#0a1433' : '#ffffff',
      shade: hexOf(mix(base, light ? [255, 255, 255] : NIGHT, light ? 0.24 : 0.3)),
      deep: hexOf(mix(base, NIGHT, 0.7)),
      soft: hexOf(mix(base, [255, 255, 255], 0.45)),
    };
  };
  const farApart = (a, b) => {
    const [x, y] = [rgbOf(a), rgbOf(b)];
    return Math.hypot(x[0] - y[0], x[1] - y[1], x[2] - y[2]);
  };
  const SPARE_COLORS = ['#1f6feb', '#e5233a', '#ff8a1c', '#12a150', '#8b3ff2'];
  /** Two teams in (almost) the same colour cannot be told apart: the second one gets another. */
  const secondColor = (first, second) =>
    farApart(first, second) >= 90 ? second : SPARE_COLORS.find((c) => farApart(first, c) >= 150) || '#1f6feb';

  const words = (name) => String(name || '').trim().split(/\s+/).filter(Boolean);
  /** "Rohit Kumar Sharma" becomes "R Sharma". */
  const shortName = (name) => {
    const parts = words(name);
    return parts.length < 2 ? parts[0] || '' : `${parts[0][0]} ${parts[parts.length - 1]}`;
  };
  const lastName = (name) => words(name).slice(-1)[0] || '—';
  const escapeXml = (s) => s.replace(/[<>&"']/g, (c) => `&#${c.charCodeAt(0)};`);

  // A score that came straight from the phone may not name the logo; the last one stays.
  const logos = {};
  const teamView = (team, color) => {
    const short = String(team.shortName || team.name || '—').toUpperCase();
    if (team.logo !== undefined && team.id) logos[team.id] = team.logo;
    let logo = team.logo || (team.id && logos[team.id]) || '';
    if (!logo) {
      const { ink, shade } = tonesOf(color);
      const mark = short.replace(/\s+/g, '').slice(0, 4);
      const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 400"><path d="M200 22 340 82v134c0 92-62 144-140 168C122 360 60 308 60 216V82z" fill="${shade}" stroke="${ink}" stroke-opacity=".4" stroke-width="8"/><text x="200" y="${mark.length > 3 ? 236 : 244}" text-anchor="middle" font-family="Arial Black,Arial,sans-serif" font-size="${mark.length > 3 ? 84 : 104}" font-weight="900" fill="${ink}">${escapeXml(mark)}</text></svg>`;
      logo = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
    }
    return {
      name: team.name || short,
      short,
      abbr: String(team.shortName || short).slice(0, 3),
      color,
      color2: color,
      ...tonesOf(color),
      logo,
    };
  };

  const oversToBalls = (overs) => {
    const [full, balls] = String(overs ?? '0').split('.');
    return Number(full || 0) * 6 + Number(balls || 0);
  };
  const two = (value) => (Number.isFinite(Number(value)) ? Number(value).toFixed(2) : '');

  function batterView(b, facing) {
    if (!b || !b.name) {
      return { name: '', short: '', runs: '', balls: '', fours: '', sixes: '', sr: '', strikeRate: '', line: '', onStrike: false, waiting: true };
    }
    const runs = Number(b.runs || 0);
    const balls = Number(b.balls || 0);
    const sr = balls ? ((runs / balls) * 100).toFixed(1) : '0.0';
    return {
      id: b.id,
      name: b.name,
      short: shortName(b.name),
      last: lastName(b.name),
      runs,
      balls,
      fours: b.fours ?? 0,
      sixes: b.sixes ?? 0,
      sr,
      strikeRate: sr,
      line: `${runs}* (${balls})`,
      onStrike: facing,
      waiting: !facing,
      role: 'Batter',
    };
  }

  function bowlerView(b) {
    if (!b || !b.name) return { name: '', short: '', figures: '', overs: '', maidens: '', runs: '', wickets: '', economy: '', dots: '', role: '' };
    const balls = oversToBalls(b.overs);
    return {
      name: b.name,
      short: shortName(b.name),
      last: lastName(b.name),
      figures: `${b.wickets ?? 0}-${b.runs ?? 0}`,
      overs: String(b.overs ?? '0.0'),
      maidens: b.maidens ?? '',
      runs: b.runs ?? 0,
      wickets: b.wickets ?? 0,
      economy: balls ? (Number(b.runs || 0) / (balls / 6)).toFixed(2) : '0.00',
      dots: b.dots ?? '',
      role: 'Bowler',
    };
  }

  /** One innings of the match summary: four batters next to four bowlers. */
  function inningsView(card, team) {
    const rows = [0, 1, 2, 3].map((i) => {
      const bat = card?.batting?.[i];
      const bowl = card?.bowling?.[i];
      return {
        batter: bat ? shortName(bat.name) : '',
        runs: bat ? `${bat.runs}${bat.out ? '' : '*'}` : '',
        balls: bat ? bat.balls : '',
        bowler: bowl ? shortName(bowl.name) : '',
        figures: bowl ? `${bowl.wickets}-${bowl.runs}` : '',
        bowlerOvers: bowl ? bowl.overs : '',
      };
    });
    if (!card) return { ...team, score: '', overs: '', oversLine: '', runRate: '', fours: '', sixes: '', extras: '', rows };
    return {
      ...team,
      runs: card.runs,
      wickets: card.wickets,
      score: `${card.runs}/${card.wickets}`,
      overs: card.overs,
      oversLine: `${card.overs} overs`,
      runRate: two(card.runRate),
      fours: card.fours,
      sixes: card.sixes,
      extras: card.extras,
      rows,
    };
  }

  // Puts the real points table into the view (points rows and both teams'
  // stats). A match outside a tournament gets an empty table, never the
  // package's sample teams.
  function applyPointsView(view, data) {
    // Until the table has loaded once the view is empty, never the sample teams.
    const table = api.pointsTable || {};
    const rows = Array.isArray(table.rows) ? table.rows : [];
    const teamA = data.teamA || {};
    const teamB = data.teamB || {};
    const colorFor = (id) => {
      if (id && id === teamA.id) return view.home.color;
      if (id && id === teamB.id) return view.away.color;
      return '#8a94a6';
    };
    view.points = rows.map((row, index) => ({
      position: row.position ?? index + 1,
      team: String(row.shortName || row.teamName || '—').toUpperCase(),
      fullName: row.teamName || row.shortName || '',
      color: colorFor(row.teamId),
      played: row.played ?? 0,
      won: row.won ?? 0,
      lost: row.lost ?? 0,
      noResult: row.noResult ?? 0,
      points: row.points ?? 0,
      nrr: row.nrrText ?? '+0.000',
      qualified: '',
    }));
    const statFor = (id) => {
      const row = id ? rows.find((r) => r.teamId === id) : null;
      return {
        points: row?.points ?? 0,
        won: row?.won ?? 0,
        lost: row?.lost ?? 0,
        nrr: row?.nrrText ?? '+0.000',
        played: row?.played ?? 0,
      };
    };
    view.homeStats = statFor(teamA.id);
    view.awayStats = statFor(teamB.id);
  }

  const EVENT_TEXT = {
    four: { type: 'FOUR', title: 'FOUR', kicker: 'BOUNDARY · 4 RUNS', subtitle: 'Four runs' },
    six: { type: 'SIX', title: 'SIX', kicker: 'MAXIMUM · 6 RUNS', subtitle: 'Six runs' },
    wicket: { type: 'WICKET', title: 'WICKET', kicker: 'WICKET', subtitle: 'Wicket' },
  };
  const plural = (n, word) => `${n} ${word}${Number(n) === 1 ? '' : 's'}`;

  // What a FOUR / SIX / WICKET graphic says: only the ball that was bowled.
  function ballEvent(data) {
    const ball = data.lastBall;
    const text = EVENT_TEXT[ball.kind];
    const score = data.score || {};
    const batting = data.battingTeamId === data.teamA?.id ? data.teamA : data.teamB;
    const p = ball.player || {};
    const player = p.name || (ball.kind === 'wicket' ? ball.dismissed || ball.batter : ball.batter) || '';
    const total = `${score.runs ?? 0}/${score.wickets ?? 0}`;
    const known = p.runs !== undefined;
    const event = {
      ...text,
      subtitle: ball.kind === 'wicket' && player ? `${player} is out` : text.subtitle,
      player: player || '—',
      detail: `${String(batting?.shortName || batting?.name || '').toUpperCase()} · ${total} (${score.overs ?? '0.0'})`,
      line: known ? `${plural(p.runs, 'run')} · ${plural(p.balls, 'ball')}` : '',
      mark: '',
      at: '',
    };
    if (ball.kind === 'wicket') {
      const figures = known ? `${p.runs} (${p.balls})` : '';
      return { ...event, line: [figures, ball.how].filter(Boolean).join(' · '), stat: total, statLabel: `Overs ${score.overs ?? '0.0'}` };
    }
    const six = ball.kind === 'six';
    const own = six ? p.sixes : p.fours;
    const team = six ? ball.inningsSixes : ball.inningsFours;
    return own
      ? { ...event, stat: own, statLabel: six ? (own === 1 ? 'Six' : 'Sixes') : (own === 1 ? 'Four' : 'Fours') }
      : { ...event, stat: team ?? '', statLabel: team ? 'In innings' : '' };
  }

  function milestoneEvent(batter, mark) {
    const title = mark === 50 ? 'FIFTY' : mark === 100 ? 'CENTURY' : mark === 200 ? 'DOUBLE CENTURY' : `${mark} UP`;
    return {
      type: 'MILESTONE',
      title,
      kicker: title,
      mark: String(mark),
      subtitle: `${batter.runs} runs from ${batter.balls} balls`,
      player: batter.name,
      detail: `${batter.runs} runs from ${batter.balls} balls`,
      line: `${plural(batter.fours ?? 0, 'four')} · ${batter.sixes ?? 0} ${Number(batter.sixes) === 1 ? 'six' : 'sixes'}`,
      stat: `${batter.runs}*`,
      statLabel: plural(batter.balls, 'ball'),
      at: '',
    };
  }

  // Shows the package's own event graphic once per new ball (FOUR, SIX or
  // WICKET, then a batter's fifty or hundred), then goes back to the score
  // bar. Packages without that graphic are left alone. Old balls, undo and
  // corrections are never shown again.
  let eventSeen = null;
  const eventShown = [];
  let eventTimer = null;
  let eventPlaying = null;
  let eventQueue = [];
  // Kept until the next event: the graphic may still be on when a later ball comes.
  let eventNow = null;

  function stopEvents() {
    clearTimeout(eventTimer);
    eventTimer = null;
    eventPlaying = null;
    eventQueue = [];
    if (String(api.currentGraphic || '').startsWith('event-')) setGraphic(persistentBaseKey(), { settle: true });
  }

  function playNextEvent() {
    const next = eventQueue.shift();
    if (!next) {
      stopEvents();
      return;
    }
    eventNow = next.event;
    const cms = window.CMS_RENDERER;
    if (cms && cms.view) cms.view.event = cms.view.ball = eventNow;
    setGraphic(next.key);
    eventPlaying = { innings: next.innings, number: next.number };
    clearTimeout(eventTimer);
    eventTimer = setTimeout(playNextEvent, Math.max(2500, Math.min(8000, (Number(graphicMeta(next.key).duration) || 0) * 1000 || 4000)));
  }

  function autoEvent(data) {
    const ball = data && data.lastBall;
    const batters = (data && Array.isArray(data.batters) ? data.batters : []).filter((b) => b && b.id);
    const seen = {
      matchId: data && data.matchId,
      innings: Number((data && data.inningsNumber) || 1),
      number: Number((ball && ball.number) || 0),
      id: ball && ball.id ? String(ball.id) : '',
      kind: (ball && ball.kind) || '',
      runs: Object.fromEntries(batters.map((b) => [b.id, Number(b.runs || 0)])),
    };
    const before = eventSeen;
    if (data && (data.lastBall !== undefined || data.inningsNumber !== undefined)) eventSeen = seen;
    // The ball on screen was undone: back to the score bar at once.
    if (eventPlaying && (seen.innings < eventPlaying.innings || (seen.innings === eventPlaying.innings && seen.number < eventPlaying.number))) {
      stopEvents();
    }
    if (!before || before.matchId !== seen.matchId || !ball) return;
    // A later ball, or a new ball in the place of an undone one when the
    // undo itself never reached this screen.
    const sameInnings = seen.innings === before.innings;
    const replaced = sameInnings && seen.number === before.number && seen.id && seen.id !== before.id;
    const newer = seen.innings > before.innings || (sameInnings && seen.number > before.number) || replaced;
    if (!newer) return;

    const has = (key) => themeGraphics().some((g) => g && g.key === key);
    const place = { innings: seen.innings, number: seen.number };
    const events = [];
    if (EVENT_TEXT[ball.kind] && has(`event-${ball.kind}`)) events.push({ key: `event-${ball.kind}`, event: ballEvent(data), ...place });
    if (sameInnings && has('event-milestone')) {
      for (const b of batters) {
        const mark = Math.floor(seen.runs[b.id] / 50) * 50;
        if (before.runs[b.id] !== undefined && mark > before.runs[b.id]) events.push({ key: 'event-milestone', event: milestoneEvent(b, mark), ...place });
      }
    }
    if (!events.length) return;
    const id = ball.id ? String(ball.id) : `${seen.innings}:${seen.number}`;
    if (eventShown.includes(id)) return;
    eventShown.push(id);
    if (eventShown.length > 50) eventShown.shift();
    // A replay, and a graphic that the operator just put on, are not cut short.
    if (externalReplay || replayTimer || controlTimer || sequenceTimers.length) return;
    eventQueue = events;
    playNextEvent();
  }

  let pointsLoading = false;
  let pointsAgain = false;
  // Fetches the points table again. Calls that come while one is running are
  // merged into one more fetch, so a burst of changes costs two requests.
  async function loadPoints() {
    if (!matchId) return;
    if (pointsLoading) {
      pointsAgain = true;
      return;
    }
    pointsLoading = true;
    try {
      do {
        pointsAgain = false;
        try {
          const res = await fetch(`/api/v1/matches/${encodeURIComponent(matchId)}/points-table`, { cache: 'no-store' });
          if (res.ok) {
            const body = await res.json();
            if (body && Array.isArray(body.rows)) api.pointsTable = body;
          }
        } catch {
          // Keep the last table; the next change or the timer tries again.
        }
      } while (pointsAgain);
    } finally {
      pointsLoading = false;
    }
    if (window.CMS_RENDERER) applyCms(api.data || {});
    api.emit('points', api.pointsTable);
  }

  // Everything a graphic can say, from the live answer of this match only. A
  // package brings its own example match for the preview; none of it may ever
  // go on air, so what is not known stays empty.
  function buildView(data) {
    const teamA = data.teamA || {};
    const teamB = data.teamB || {};
    const colorA = hexColor(teamA.color, '#1f6feb');
    const home = teamView(teamA, colorA);
    const away = teamView(teamB, secondColor(colorA, hexColor(teamB.color, '#ff8a1c')));
    const battingIsA = data.battingTeamId === teamA.id;
    const batting = battingIsA ? home : away;
    const bowling = battingIsA ? away : home;
    const score = data.score || {};
    const runs = Number(score.runs || 0);
    const wickets = Number(score.wickets || 0);
    const legal = Number(score.legalBalls || 0);
    const overs = String(score.overs ?? '0.0');
    const inningsNumber = Number(data.inningsNumber || 1);
    const oversLimit = Number(data.overs || 20);
    const ballsRemaining = Math.max(0, oversLimit * 6 - legal);
    const target = data.target == null ? null : Number(data.target);
    const required = target == null ? null : Math.max(0, target - runs);
    const rr = two(score.runRate || 0);
    const rrr = required != null && ballsRemaining > 0 ? (required / (ballsRemaining / 6)).toFixed(2) : '';
    const projected = Number(data.projected || 0);
    const total = `${runs}/${wickets}`;

    const cards = Array.isArray(data.cards) ? data.cards : [];
    const cardOf = (number) => cards.find((c) => Number(c.number) === number) || null;
    const first = data.comparison?.first || null;
    Object.assign(batting, { runs, wickets, score: total, overs, rr });
    Object.assign(bowling, inningsNumber > 1 && first
      ? { runs: first.runs ?? 0, wickets: first.wickets ?? 0, score: `${first.runs ?? 0}/${first.wickets ?? 0}`, overs: String(first.overs ?? '0.0'), rr: two(first.runRate || 0) }
      : { runs: '', wickets: '', score: '', overs: '', rr: '' });

    const won = required != null && required <= 0;
    const completed = String(data.status || '').toLowerCase() === 'completed' || Boolean(data.resultText);
    const resultText = data.resultText || (completed && target != null
      ? (won ? `${batting.name} won` : runs === target - 1 ? 'Match tied' : `${bowling.name} won`)
      : '');
    const winner = !completed || target == null || runs === target - 1 ? null : won ? batting : bowling;
    const balls = plural(ballsRemaining, 'ball');
    const inningsLabel = data.inningsLabel || (inningsNumber === 1 ? '1ST INNINGS' : '2ND INNINGS');
    let info;
    if (resultText) info = resultText;
    else if (won) info = `${batting.name} won`;
    else if (required != null) info = ballsRemaining ? `Need ${required} from ${balls} · RRR ${rrr}` : `Target ${target}`;
    else if (score.complete) info = `Target ${runs + 1}`;
    else if (legal) info = `Run rate ${rr} · Projected ${projected || runs}`;
    else info = `${inningsLabel} · ${plural(oversLimit, 'over')}`;
    const standing = `${batting.name} ${total} (${overs} overs)`;

    const batters = Array.isArray(data.batters) ? data.batters : [];
    const facing = batters.find((b) => b && b.onStrike) || batters[0];
    const waiting = batters.find((b) => b && b !== facing);
    const row = Array.isArray(data.rowBatters) && data.rowBatters.length ? data.rowBatters : batters;
    const batter = batterView(facing, true);
    const thisOver = Array.isArray(data.thisOver) ? data.thisOver.map(String) : [];
    const squad = (names) => (Array.isArray(names) ? names : []).slice(0, 11)
      .map((name, i) => ({ index: i + 1, name, shortName: shortName(name), role: '', jersey: '' }));
    const homeXI = squad(data.squadA);
    const awayXI = squad(data.squadB);
    const firstIsBatting = inningsNumber === 1;
    const summary = {
      first: inningsView(cardOf(1), firstIsBatting ? batting : bowling),
      second: inningsView(cardOf(2), firstIsBatting ? bowling : batting),
      targetLine: inningsNumber > 1 && target != null
        ? `${batting.name} need ${target} to win`
        : score.complete ? `${bowling.name} need ${runs + 1} to win` : standing,
    };
    const intro = api.introTeam;
    const introTeam = !intro ? home : intro.id === teamA.id ? home : intro.id === teamB.id ? away : teamView(intro, hexColor(intro.color, '#1f6feb'));

    const view = {
      home,
      away,
      batting,
      bowling,
      intro: introTeam,
      summary,
      match: {
        tournament: data.tournament?.name || `${oversLimit} over match`,
        format: `${oversLimit} OVERS`,
        venue: data.venue || '',
        city: '',
        date: data.matchDate || '',
        status: data.status || 'LIVE',
        target: target ?? '',
        required: required ?? '',
        ballsRemaining,
        equation: resultText
          || (required != null && ballsRemaining > 0 ? `${batting.short} NEED ${required} FROM ${ballsRemaining} BALL${ballsRemaining === 1 ? '' : 'S'}` : standing),
        info,
        rateLine: rrr ? `CRR ${rr} · RRR ${rrr}` : `CRR ${rr}`,
        outcome: resultText || (required != null && ballsRemaining > 0 ? `${batting.name} need ${required} from ${balls}` : standing),
        teamsLine: `${home.name} v ${away.name}`,
        result: resultText,
        winner: winner ? winner.name : '',
        won,
        completed,
        rr,
        rrr,
        projected,
        innings: inningsNumber,
        inningsLabel,
        toss: data.toss || '',
        powerplay: data.powerplay ? `${data.powerplay.runs ?? 0}/${data.powerplay.wickets ?? 0}` : '',
        powerplayOn: Boolean(data.powerplay?.active),
        officials: '',
        pitch: '',
        schedule: '',
      },
      batter,
      nonStriker: batterView(waiting, false),
      rowBatters: [0, 1].map((i) => batterView(row[i], Boolean(row[i]) && row[i].id === facing?.id)),
      bowler: bowlerView(data.bowler),
      partnership: { runs: data.partnership?.runs ?? 0, balls: data.partnership?.balls ?? 0 },
      thisOver,
      recentBalls: [...thisOver].reverse(),
      score: {
        home: home.score,
        away: away.score,
        runs,
        wickets,
        overs,
        runRate: rr,
        target: target ?? '',
        required: required ?? '',
        ballsRemaining,
        wicketsLeft: Number(data.wicketsLeft ?? Math.max(0, 10 - wickets)),
      },
      featured: { ...batter, team: batting.short, teamName: batting.name, teamColor: batting.color },
      homeXI,
      awayXI,
      battingXI: battingIsA ? homeXI : awayXI,
      bowlingXI: battingIsA ? awayXI : homeXI,
      winner: winner || { ...batting, name: '', short: '', score: '' },
      points: [],
      event: eventNow || {},
      ball: eventNow || {},
    };
    applyPointsView(view, data);
    return view;
  }
  api.buildView = buildView;

  // Example words that the first studio themes (Neon Strike and its three
  // sisters) have typed into their layers, and the fact that belongs there.
  const EXAMPLE_WORDS = {
    'GLOBAL T20 SERIES · MATCH 24 · LIVE': '{match.tournament}',
    'GROUP STAGE · MATCH 24 OF 30': '{match.tournament}',
    '14.4 · MATCH REPLAY': 'MATCH REPLAY',
    'CAM 05 · BEHIND THE STUMPS': '',
    'BROADCAST PARTNER': '',
    FORM: '',
    'W W L W W': '',
    'W L W W L': '',
    'STATISTICS FROM LEAGUE STAGE · LAST FIVE MATCHES': '',
    'SUBMITTED SQUAD · 11 PLAYERS PER SIDE · IMPACT SUBSTITUTES AVAILABLE': '',
    'TOP TWO QUALIFY FOR THE FINAL · NRR = NET RUN RATE · UPDATED AFTER EVERY MATCH': 'NRR = NET RUN RATE',
    'DECISION LOCKED · TEAMS CONFIRMED · PLAY STARTS IN 4 MINUTES': '',
    'BATTING PARADISE': '',
    PITCH: '',
    HIGH: '',
    'DEW FACTOR': '',
    'POST-MATCH PRESENTATION · PLAYER OF THE MATCH TO FOLLOW': '',
    'GOVERNING BODY': 'TOURNAMENT',
    '24': '',
    'MATCH NUMBER': '',
    '18:30 LOCAL': '',
    START: '',
    'MATCH OFFICIALS': '',
    'PITCH REPORT': '',
    'TEAM SHEETS · TOSS · PITCH · OFFICIALS · BROADCAST INFORMATION': '',
    'TEAMS RETURN IN 150 SECONDS': '',
  };
  // Packages exported before 31 Dec 2026 also write example words into the
  // {event.…} of FOUR / SIX / WICKET. Those layers read {ball.…} instead.
  let layersChecked = false;
  function dropExampleWords(theme) {
    if (layersChecked) return;
    layersChecked = true;
    const firstThemes = /^(neon-strike|royal-premier|stadium-edge|t20-arena)$/.test(theme?.slug || '');
    for (const graphic of theme?.graphics || []) {
      const event = String(graphic?.key).startsWith('event-');
      const fix = (el) => {
        if (typeof el.text === 'string') {
          const words = el.text.trim().replace(/\s+/g, ' ');
          if (firstThemes && Object.hasOwn(EXAMPLE_WORDS, words)) el.text = EXAMPLE_WORDS[words];
          if (event) el.text = el.text.replace(/\{event\./g, '{ball.');
        }
        if (event && typeof el.bind === 'string') el.bind = el.bind.replace(/^event\./, 'ball.');
        (el.children || []).forEach(fix);
      };
      (graphic?.elements || []).forEach(fix);
    }
  }

  // Puts the live score into a Cricket Motion Studio package.
  function applyCms(data) {
    const cms = window.CMS_RENDERER;
    if (!cms || !cms.view) return;
    // Keep the package's static sample until the first real match payload arrives.
    if (!data.teamA && !data.teamB && !Number(data.score?.runs)) return;
    dropExampleWords(cms.theme);
    const view = cms.view;
    const next = buildView(data);
    const signature = JSON.stringify(next);
    if (api.cmsSignature === signature) return;
    api.cmsSignature = signature;
    for (const key of Object.keys(view)) if (!(key in next)) delete view[key];
    Object.assign(view, next);
    try {
      // `show` restarts the whole timeline, so every ball would replay the
      // entrance. `update` rebuilds with the new data but keeps the current
      // timeline position; fall back for packages exported before it existed.
      if (typeof cms.update === 'function') cms.update(view);
      else cms.show(api.currentGraphic || api.graphic || 'scoreboard');
    } catch (err) {
      console.error('[BroadcastGraphics] CMS render failed', err);
    }
  }

  // Shows a graphic for a time, then puts the score bar back.
  function showForAWhile(key, hold) {
    stopEvents();
    setGraphic(key);
    controlTimer = setTimeout(() => {
      controlTimer = null;
      setGraphic(persistentBaseKey());
    }, hold);
  }

  function setGraphic(key, options) {
    const value = String(key || '').trim();
    if (!value) return;
    clearSequence();
    if (replayTimer) {
      clearTimeout(replayTimer);
      replayTimer = null;
    }
    if (controlTimer) {
      clearTimeout(controlTimer);
      controlTimer = null;
    }
    if (value === 'replay') {
      if (externalReplay) {
        setReplayWatermark(false);
        return;
      }
      if (hasReplaySequence()) {
        startReplaySequence(options && options.hold != null ? options.hold : options && options.duration);
        return;
      }
      setReplayWatermark(true);
      replayTimer = setTimeout(() => {
        replayTimer = null;
        setGraphic(persistentBaseKey());
      }, replayDuration());
    } else {
      if (!value.startsWith('replay-')) externalReplay = null;
      setReplayWatermark(false);
      if (value === 'scoreboard' || value === 'compact-scoreboard' || value === 'ticker' || staysOnScreen(graphicMeta(value))) {
        baseGraphic = value;
      }
    }
    api.currentGraphic = value;
    api.graphic = api.graphic || value;
    try {
      if (options && options.settle && typeof window.CMS_RENDERER?.settle === 'function') {
        // The score bar never left the screen, so it does not come in again.
        window.CMS_RENDERER.settle(value);
      } else if (window.CMS_RENDERER && typeof window.CMS_RENDERER.show === 'function') {
        window.CMS_RENDERER.show(value);
        if (typeof window.CMS_RENDERER.replay === 'function') window.CMS_RENDERER.replay();
      }
    } catch (err) {
      console.error('[BroadcastGraphics] graphic switch failed', err);
    }
  }

  window.addEventListener('message', (event) => {
    const data = event.data || {};
    if (data.type === 'crikapp:graphic' && data.graphic) {
      stopEvents();
      setGraphic(data.graphic);
    }
    if (data.type === 'crikapp:replay' && data.phase) {
      externalReplay = data.requestId || 'external';
      clearSequence();
      if (data.phase === 'in') setGraphic('replay-in');
      else if (data.phase === 'overlay') setGraphic('replay-overlay');
      else if (data.phase === 'out') setGraphic('replay-out');
      else if (data.phase === 'live') {
        externalReplay = null;
        setGraphic(persistentBaseKey());
      }
    }
  });

  let lastStatus = '';
  function apply(raw) {
    if (!raw || typeof raw !== 'object') return;
    const data = enrich(raw);
    const hasTeam = Boolean(
      (data.teamA && (data.teamA.id || data.teamA.name)) ||
        (data.teamB && (data.teamB.id || data.teamB.name)),
    );
    const hasScore =
      Number(data.score?.runs || 0) > 0 || Boolean(data.battingTeamId);
    if (hasTeam || hasScore) {
      document.documentElement.classList.remove('crikapp-booting');
    }
    const status = String(data.status || '').toLowerCase();
    if (lastStatus && status && status !== lastStatus && matchId) loadPoints();
    if (status) lastStatus = status;
    api.data = data;
    try {
      if (typeof api.update === 'function') api.update(data);
      if (typeof window.updateScore === 'function') window.updateScore(data);
      if (typeof api.render === 'function') api.render(data);
      if (window.CMS_RENDERER) applyCms(data);
      if (window.CMS_RENDERER) autoEvent(data);
      api.emit('update', data);
    } catch (err) {
      console.error('[BroadcastGraphics] update failed', err);
    }
  }

  function enter(payload) {
    try {
      const key = payload?.key || api.graphic;
      if (key && api.graphic && key !== api.graphic) return;
      if (typeof api.enter === 'function') api.enter(payload || {});
      if (typeof window.enter === 'function') window.enter(payload || {});
      api.emit('enter', payload || {});
    } catch (err) {
      console.error('[BroadcastGraphics] enter failed', err);
    }
  }

  function exit(payload) {
    try {
      const key = payload?.key;
      if (key && api.graphic && key !== api.graphic) return;
      if (typeof api.exit === 'function') api.exit(payload || {});
      if (typeof window.exit === 'function') window.exit(payload || {});
      api.emit('exit', payload || {});
    } catch (err) {
      console.error('[BroadcastGraphics] exit failed', err);
    }
  }

  /**
   * Packages scale their 1920 × 1080 stage by height when the browser source is
   * taller than 16:9 (OBS starts with 800 × 600), and the right side is cut off.
   * This always shows the full width, standing on the bottom edge.
   */
  function fitWholeWidth() {
    if (!window.CMS_RENDERER || !document.head) return;
    const first = themeGraphics()[0] || {};
    const width = first.width || 1920;
    const height = first.height || 1080;
    const scale = window.innerWidth / width;
    const top = window.innerHeight - height * scale;
    let style = document.getElementById('crikappFit');
    if (!style) {
      style = document.createElement('style');
      style.id = 'crikappFit';
      document.head.appendChild(style);
    }
    style.textContent = scale > 0 && top > 1
      ? `#stage{transform:scale(${scale})!important;left:0!important;top:${top}px!important}`
      : '';
  }

  function boot() {
    fitWholeWidth();
    window.addEventListener('resize', fitWholeWidth);
    try {
      if (typeof api.init === 'function') api.init({ matchId, graphic: api.graphic, data: api.data });
      if (typeof window.init === 'function') window.init({ matchId, graphic: api.graphic, data: api.data });
    } catch (err) {
      console.error('[BroadcastGraphics] init failed', err);
    }
    api.ready = true;
    api.emit('ready', { matchId, graphic: api.graphic });
    // Show the package's default/static state even before live data arrives.
    ensureReplayWatermark();
    setReplayWatermark(false);
    try { apply({}); } catch {}
    if (document.body) ensureTeamIntro();
    if (!matchId) return;

    setInterval(loadPoints, 120000);
    connect();
    watchStream();
  }

  // The live stream of this match: every ball and every on-air control.
  let stream = null;
  let heardAt = 0;
  let pushedAt = 0;
  let hasBeats = false;
  let askedFor = '';
  const QUIET_MS = 13000;

  function openAgain() {
    if (stream) stream.close();
    connect();
  }

  // The server says every five seconds that the stream is alive. A connection
  // that died without a word (a router, a proxy, a sleeping computer) is found
  // here and opened again.
  function watchStream() {
    setInterval(() => {
      if (hasBeats && Date.now() - heardAt > QUIET_MS) openAgain();
    }, 2000);
    window.addEventListener('online', openAgain);
  }

  // The beat also names the newest score. Another one on screen means that a
  // ball was missed: ask for it, once per score.
  async function catchUp(revision) {
    if (!revision || !api.data?.revision || revision === api.data.revision || askedFor === revision) return;
    askedFor = revision;
    const asked = Date.now();
    try {
      const res = await fetch(`/api/live/${encodeURIComponent(matchId)}`, { cache: 'no-store' });
      const view = res.ok ? await res.json() : null;
      if (view && pushedAt < asked) apply(view);
    } catch {
      askedFor = '';
    }
  }

  function connect() {
    const source = new EventSource(`/api/matches/${encodeURIComponent(matchId)}/stream`);
    stream = source;
    heardAt = Date.now();
    const on = (name, handler) => source.addEventListener(name, (event) => {
      if (stream !== source) return;
      heardAt = Date.now();
      let payload;
      try { payload = JSON.parse(event.data); } catch { payload = undefined; }
      try { handler(payload); } catch (err) { console.error(`[BroadcastGraphics] ${name} failed`, err); }
    });
    on('beat', (beat) => {
      hasBeats = true;
      catchUp(beat?.revision);
    });
    // The points table: on every (re)connect, whenever the server says it
    // changed, and every two minutes in case a change was missed.
    on('hello', (view) => {
      loadPoints();
      if (view) apply(view);
    });
    on('points', () => loadPoints());
    on('ball', (view) => {
      pushedAt = Date.now();
      if (view) apply(view);
    });
    on('broadcast:take', (payload) => enter(payload || {}));
    on('broadcast:take-out', (payload) => exit(payload || {}));
    on('broadcast:clear', () => exit({}));
    on('graphic-show', (payload) => enter(payload || {}));
    on('graphic-hide', (payload) => exit(payload || {}));
    on('graphic-trigger', (payload) => {
      enter(payload || {});
      if (payload) setTimeout(() => exit(payload), Number(payload.duration || 5000));
    });
    const embedded = window.parent && window.parent !== window;
    if (!embedded) {
      on('graphic-control', (data) => {
        if (!data) return;
        stopEvents();
        if (data.hide) {
          setGraphic(persistentBaseKey());
          return;
        }
        if (!data.key) return;
        const meta = graphicMeta(data.key);
        const behavior = meta.behavior;
        const label = `${data.key} ${meta.name || ''}`;
        const transient =
          data.key !== 'replay' &&
          (behavior === 'one-shot' ||
            (behavior !== 'persistent' &&
              (data.transient ||
                data.key.startsWith('event-') ||
                /intro|result|break|timeout|milestone|four|six|boundary|wicket|wide|no.?ball/i.test(label))));
        if (!transient) {
          setGraphic(data.key);
          return;
        }
        showForAWhile(
          data.key,
          Math.max(1500, Math.min(20000, Number(data.duration) || (Number(meta.duration) || 0) * 1000 || 5000)),
        );
      });
    }
    on('team-intro', (payload) => showTeamIntro(payload || {}));
    on('team-intro-hide', hideTeamIntro);
    source.onerror = () => {
      // A dropped stream is retried by the browser, but an error answer (the
      // server restarting, the match not saved yet) closes it for good. Then
      // open a new one shortly, so the package never needs a page refresh.
      if (source.readyState === EventSource.CLOSED && stream === source) {
        stream = null;
        setTimeout(() => { if (!stream) connect(); }, 2000);
      }
    };
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot, { once: true });
  else boot();
})();
