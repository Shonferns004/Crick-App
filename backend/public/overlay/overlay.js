(() => {
  const params = new URLSearchParams(location.search);
  const PREVIEW = params.get('preview') === '1';
  const SPEED = Number(params.get('speed') || 90);
  const SCALE = Number(params.get('scale') || 1);
  const THEME = params.get('theme') || 'dark';
  const TICKER_POS = params.get('tickerPos') || 'above';
  const BAR_POS = params.get('barPos') || 'bottom';
  const SHOW_BAR = params.get('bar') !== '0' && params.get('bug') !== '0';
  const SHOW_TICKER = params.get('ticker') !== '0';
  const ACCENT = params.get('accent');
  const GRAPHIC_ID = params.get('graphic') || '';
  const MATCH_ID = (params.get('match') || '').trim();

  const $ = (id) => document.getElementById(id);

  if (THEME === 'light') document.body.classList.add('theme-light');
  if (SCALE !== 1) document.documentElement.style.zoom = String(SCALE);
  if (ACCENT) {
    const accent = ACCENT.startsWith('#') ? ACCENT : `#${ACCENT}`;
    document.documentElement.style.setProperty('--accent', accent);
  }

  const barEl = $('scorebar');
  const tickerEl = $('ticker');
  const bannerEl = $('banner');
  const summaryEl = $('summary');
  const customEl = $('custom');
  const customStyleEl = $('customStyle');

  if (!SHOW_BAR) {
    barEl.classList.add('hidden');
    tickerEl.style.bottom = '0';
  }
  if (!SHOW_TICKER) tickerEl.classList.add('hidden');
  if (BAR_POS === 'top') barEl.classList.add('top');
  if (TICKER_POS === 'top') tickerEl.classList.add('top');
  if (TICKER_POS === 'above') tickerEl.classList.add('above');

  let last = null;
  let lastMatch = null;
  let tickerSignature = '';
  let lastOverSignature = '';
  let graphic = null;

  /* --------------------------------------------------------------- helpers */

  const esc = (s) =>
    String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  async function getJSON(path) {
    try {
      const res = await fetch(path, { cache: 'no-store' });
      return res.ok ? await res.json() : null;
    } catch {
      return null;
    }
  }

  function shade(hex, factor) {
    const n = parseInt(hex.replace('#', ''), 16);
    const r = Math.min(255, Math.round(((n >> 16) & 255) * factor));
    const g = Math.min(255, Math.round(((n >> 8) & 255) * factor));
    const b = Math.min(255, Math.round((n & 255) * factor));
    return `#${((r << 16) | (g << 8) | b).toString(16).padStart(6, '0')}`;
  }

  const barAllowed = () => SHOW_BAR && (!graphic || graphic.type === 'scorebar');
  const tickerAllowed = () =>
    SHOW_TICKER && (!graphic || graphic.type === 'scorebar' || graphic.type === 'ticker');

  /* ------------------------------------------------------------ score bar */

  function renderBar(match) {
    if (!barAllowed()) {
      barEl.classList.add('hidden');
      return;
    }
    if (!match) {
      barEl.classList.add('hidden');
      last = null;
      return;
    }
    barEl.classList.remove('hidden');

    const batIsA = match.battingTeamId === match.teamA?.id;
    const batting = (batIsA ? match.teamA : match.teamB) || {};
    const bowling = (batIsA ? match.teamB : match.teamA) || {};
    const score = match.score || {};
    const batters = Array.isArray(match.batters) ? match.batters : [];
    const bowler = match.bowler || null;

    if (typeof batting.color === 'number') {
      const bright = `#${(batting.color & 0xffffff).toString(16).padStart(6, '0')}`;
      document.documentElement.style.setProperty('--team-2', bright);
      document.documentElement.style.setProperty('--team', shade(bright, 0.68));
    }

    $('batShort').textContent = (batting.shortName || '—').toUpperCase();
    $('bowlShort').textContent = (bowling.shortName || '—').toUpperCase();

    $('b1name').textContent = batters[0]?.name || '—';
    $('b1runs').textContent = batters[0] ? `${batters[0].runs} (${batters[0].balls})` : '';
    $('b2name').textContent = batters[1]?.name || '—';
    $('b2runs').textContent = batters[1] ? `${batters[1].runs} (${batters[1].balls})` : '';
    $('tri1').style.visibility = batters[0] ? 'visible' : 'hidden';

    $('runs').textContent = String(score.runs ?? 0);
    $('wickets').textContent = String(score.wickets ?? 0);
    $('overs').textContent = score.overs ?? '0.0';
    $('crr').textContent = Number(score.runRate ?? 0).toFixed(2);
    $('partnership').textContent = String(match.partnership?.runs ?? 0);
    $('sixes').textContent = String(match.sixes ?? 0);

    $('bowlerName').textContent = bowler?.name || '—';
    $('bowlerFig').textContent = bowler ? `${bowler.runs}-${bowler.wickets} ${bowler.overs}` : '';

    const balls = Array.isArray(match.thisOver) ? match.thisOver.slice(-8) : [];
    const overSignature = balls.join('|');
    if (overSignature !== lastOverSignature) {
      lastOverSignature = overSignature;
      $('thisOver').innerHTML = balls
        .map((b) => {
          const cls = /^W$/.test(b)
            ? 'wicket'
            : /^[46]$/.test(b)
              ? b === '6' ? 'six' : 'four'
              : /wd|nb|b$|lb/.test(b)
                ? 'extra'
                : b === '•'
                  ? 'dot'
                  : '';
          return b === '•' ? `<span class="ball dot"><i></i></span>` : `<span class="ball ${cls}">${esc(b)}</span>`;
        })
        .join('');
    }

    if (last) {
      const runs = Number(score.runs ?? 0);
      const wickets = Number(score.wickets ?? 0);
      if (runs !== last.runs) {
        const el = document.querySelector('.sb-score');
        el.classList.remove('pop');
        void el.offsetWidth;
        el.classList.add('pop');
      }
      if (wickets > last.wickets) {
        barEl.classList.remove('flash-wicket');
        void barEl.offsetWidth;
        barEl.classList.add('flash-wicket');
        setTimeout(() => barEl.classList.remove('flash-wicket'), 900);
      }
      if (runs - last.runs >= 4) {
        barEl.classList.remove('flash-boundary');
        void barEl.offsetWidth;
        barEl.classList.add('flash-boundary');
        setTimeout(() => barEl.classList.remove('flash-boundary'), 900);
      }
    }
    last = { runs: Number(score.runs ?? 0), wickets: Number(score.wickets ?? 0) };
  }

  /* ---------------------------------------------------------------- ticker */

  const LABEL = { score: 'SCORE', promo: 'OFFER', news: 'NEWS' };

  function renderTicker(items) {
    if (!tickerAllowed()) {
      tickerEl.classList.add('hidden');
      return;
    }
    if (!items || items.length === 0) {
      tickerEl.classList.add('hidden');
      return;
    }
    tickerEl.classList.remove('hidden');

    const signature = JSON.stringify(items.map((i) => [i.id, i.text, i.kind]));
    if (signature === tickerSignature) return;
    tickerSignature = signature;

    const one = items
      .map(
        (item) =>
          `<span class="tk ${esc(item.kind)}"><span class="tk-badge">${LABEL[item.kind] || 'NEWS'}</span>${esc(
            item.text,
          )}</span><span class="tk-sep">◆</span>`,
      )
      .join('');

    const track = $('track');
    track.innerHTML = one + one;
    track.style.animation = 'none';
    void track.offsetWidth;

    requestAnimationFrame(() => {
      const half = track.scrollWidth / 2;
      const duration = Math.max(14, half / SPEED);
      track.style.animation = `marquee ${duration}s linear infinite`;
    });
  }

  /* --------------------------------------------------------------- banner */

  function renderBanner(config = {}) {
    $('bannerText').textContent = config.text || 'OUT';
    $('bannerSub').textContent = config.subtext || '';
    if (config.accent) {
      const accent = String(config.accent).startsWith('#') ? config.accent : `#${config.accent}`;
      document.documentElement.style.setProperty('--accent', accent);
    }
    bannerEl.classList.remove('hidden');
  }

  /* -------------------------------------------------------------- summary */

  function fill(template, ctx) {
    return String(template || '').replace(/\{(\w+)\}/g, (_, key) => (ctx[key] ?? ''));
  }

  function renderSummary(match, config = {}) {
    if (!match) {
      summaryEl.classList.add('hidden');
      return;
    }
    const batIsA = match.battingTeamId === match.teamA?.id;
    const batting = (batIsA ? match.teamA : match.teamB) || {};
    const bowling = (batIsA ? match.teamB : match.teamA) || {};
    const score = match.score || {};
    const target = match.target;
    const ballsLeft = Math.max(0, Number(match.overs || 0) * 6 - Number(score.legalBalls || 0));
    const need = target ? Math.max(0, target - Number(score.runs || 0)) : 0;

    $('smTitle').textContent = config.title || 'MATCH SUMMARY';
    $('smMatch').textContent = config.subtitle || `${batting.name || ''} vs ${bowling.name || ''}`;
    $('smBatTeam').textContent = batting.name || '—';
    $('smOvers').textContent = `${score.overs ?? '0.0'} OVERS`;
    $('smBatScore').textContent = `${score.runs ?? 0}-${score.wickets ?? 0}`;

    const batters = (match.batters || []).slice(0, 5);
    $('smBatList').innerHTML = batters
      .map(
        (b) => `<div class="sm-row"><span class="n">${esc(b.name)}</span>
          <span class="v">${b.runs} <span class="sub">(${b.balls})</span></span></div>`,
      )
      .join('');

    const bowlers = (match.bowlers || []).slice(0, 5);
    $('smBowlList').innerHTML = bowlers
      .map(
        (b) => `<div class="sm-row"><span class="n">${esc(b.name)}</span>
          <span class="v">${b.wickets}-${b.runs} <span class="sub">(${b.overs})</span></span></div>`,
      )
      .join('');

    const ctx = {
      need,
      balls: ballsLeft,
      target: target ?? '',
      rrr: target && ballsLeft > 0 ? (need / (ballsLeft / 6)).toFixed(2) : '',
      crr: Number(score.runRate ?? 0).toFixed(2),
      teamA: match.teamA?.name || '',
      teamB: match.teamB?.name || '',
      batting: batting.name || '',
      bowling: bowling.name || '',
    };
    $('smFooter').textContent = fill(config.footer || '{batting} need {need} runs', ctx);

    summaryEl.classList.remove('hidden');
  }

  /* ---------------------------------------------------------------- custom */

  function buildCtx(match) {
    const batIsA = match?.battingTeamId === match?.teamA?.id;
    const batting = (batIsA ? match?.teamA : match?.teamB) || {};
    const bowling = (batIsA ? match?.teamB : match?.teamA) || {};
    const score = match?.score || {};
    const target = match?.target;
    const ballsLeft = Math.max(0, Number(match?.overs || 0) * 6 - Number(score.legalBalls || 0));
    const need = target ? Math.max(0, target - Number(score.runs || 0)) : 0;
    const b1 = match?.batters?.[0] || {};
    const b2 = match?.batters?.[1] || {};
    const bowler = match?.bowler || {};

    return {
      teamA: esc(match?.teamA?.name || ''),
      teamB: esc(match?.teamB?.name || ''),
      teamAShort: esc(match?.teamA?.shortName || ''),
      teamBShort: esc(match?.teamB?.shortName || ''),
      battingTeam: esc(batting.name || ''),
      bowlingTeam: esc(bowling.name || ''),
      runs: score.runs ?? 0,
      wickets: score.wickets ?? 0,
      score: `${score.runs ?? 0}/${score.wickets ?? 0}`,
      overs: score.overs ?? '0.0',
      crr: Number(score.runRate ?? 0).toFixed(2),
      target: target ?? '',
      need,
      balls: ballsLeft,
      rrr: target && ballsLeft > 0 ? (need / (ballsLeft / 6)).toFixed(2) : '',
      batter1: esc(b1.name || ''),
      batter1Runs: b1.runs ?? 0,
      batter1Balls: b1.balls ?? 0,
      batter2: esc(b2.name || ''),
      batter2Runs: b2.runs ?? 0,
      batter2Balls: b2.balls ?? 0,
      bowler: esc(bowler.name || ''),
      bowlerFig: bowler.overs ? `${bowler.runs}-${bowler.wickets} ${bowler.overs}` : '',
      partnership: match?.partnership?.runs ?? 0,
      sixes: match?.sixes ?? 0,
      overBalls: (match?.thisOver || []).join(' '),
    };
  }

  function fillTokens(text, ctx) {
    return String(text || '').replace(/\{\{(\w+)\}\}/g, (_, key) => (ctx[key] ?? ''));
  }

  function renderCustom(match, config = {}) {
    if (Array.isArray(config.layout)) {
      renderLayout(match, config);
      return;
    }
    const html = config.html || '';
    if (!html) {
      customEl.classList.add('hidden');
      return;
    }
    customEl.innerHTML = fillTokens(html, buildCtx(match));
    customStyleEl.textContent = config.css || '';
    customEl.classList.remove('hidden');
  }

  /** Visual designer output: absolutely positioned elements on a 1920x1080 canvas. */
  function renderLayout(match, config) {
    const ctx = buildCtx(match);
    const els = (config.layout || []).filter((el) => el.visible !== false);
    customStyleEl.textContent = '';

    const escAttr = (v) => String(v ?? '').replace(/["'\\<>]/g, '');

    customEl.innerHTML = els
      .map((el) => {
        const pad = Number(el.pad ?? 0);
        const border = Number(el.borderWidth ?? 0);
        const justify =
          el.align === 'center' ? 'center' : el.align === 'right' ? 'flex-end' : 'flex-start';

        const background = el.bg2
          ? `linear-gradient(${Number(el.angle ?? 180)}deg, ${el.bg || 'transparent'}, ${el.bg2})`
          : el.bg || 'transparent';

        const shadow = el.shadow
          ? `${Number(el.shadowX ?? 0)}px ${Number(el.shadowY ?? 10)}px ${Number(el.shadowBlur ?? 24)}px ${el.shadow}`
          : 'none';

        const style = [
          'position:absolute',
          `left:${Number(el.x ?? 0)}px`,
          `top:${Number(el.y ?? 0)}px`,
          `width:${Number(el.w ?? 300)}px`,
          `height:${el.h ? `${Number(el.h)}px` : 'auto'}`,
          `background:${background}`,
          el.src ? `background-image:url('${escAttr(el.src)}')` : '',
          el.src ? `background-size:${el.fit || 'cover'}` : '',
          el.src ? 'background-position:center' : '',
          el.src ? 'background-repeat:no-repeat' : '',
          `border-radius:${Number(el.radius ?? 0)}px`,
          `border:${border}px solid ${el.border || 'transparent'}`,
          `box-shadow:${shadow}`,
          `transform:rotate(${Number(el.rotate ?? 0)}deg)`,
          `opacity:${el.opacity ?? 1}`,
          `color:${el.color || '#ffffff'}`,
          `font-size:${Number(el.size ?? 16)}px`,
          `font-weight:${Number(el.weight ?? 700)}`,
          el.italic ? 'font-style:italic' : '',
          el.upper ? 'text-transform:uppercase' : '',
          `text-align:${el.align || 'left'}`,
          'display:flex',
          `align-items:${el.valign || 'center'}`,
          `justify-content:${justify}`,
          `padding:${pad}px`,
          'box-sizing:border-box',
          `font-family:${el.font || 'system-ui, sans-serif'}`,
          `letter-spacing:${Number(el.spacing ?? 0)}px`,
          `line-height:${el.lh ?? 1.15}`,
          'white-space:pre-wrap',
        ]
          .filter(Boolean)
          .join(';');

        const content = el.type === 'box' || el.type === 'image' ? '' : fillTokens(el.text, ctx);
        return `<div style="${style}">${content}</div>`;
      })
      .join('');

    customEl.classList.remove('hidden');
  }

  /* ------------------------------------------------------------------ mode */

  function applyMode() {
    const type = graphic?.type;
    const cfg = graphic?.config || {};

    // Per-graphic styling (also settable from the URL for quick tests)
    const layout = cfg.layout || params.get('layout') || 'broadcast';
    const sponsor = cfg.sponsor || params.get('sponsor') || 'CRIKAPP';
    const tag = cfg.tag || params.get('tag') || 'LIVE';
    const showMeta = cfg.showMeta !== false && params.get('meta') !== '0';
    const showSponsor = cfg.showSponsor !== false && params.get('sponsor') !== '0';

    $('sponsorName').textContent = sponsor;
    $('tickerTag').textContent = tag;
    barEl.classList.toggle('compact', layout === 'compact');
    barEl.classList.toggle('no-meta', !showMeta);
    barEl.classList.toggle('no-sponsor', !showSponsor);
    if (cfg.accent) {
      const accent = String(cfg.accent).startsWith('#') ? cfg.accent : `#${cfg.accent}`;
      document.documentElement.style.setProperty('--accent', accent);
    }

    bannerEl.classList.toggle('hidden', type !== 'banner');
    summaryEl.classList.toggle('hidden', type !== 'summary');
    customEl.classList.toggle('hidden', type !== 'custom');

    if (type === 'banner') renderBanner(graphic.config);
    if (type === 'summary') renderSummary(lastMatch, graphic.config);
    if (type === 'custom') renderCustom(lastMatch, graphic.config);

    if (!barAllowed()) barEl.classList.add('hidden');
    if (!tickerAllowed()) tickerEl.classList.add('hidden');
  }

  async function loadGraphic() {
    if (!GRAPHIC_ID) {
      applyMode();
      return;
    }
    // Preview shorthand: ?graphic=summary / banner / scorebar / ticker / custom
    if (GRAPHIC_ID === 'custom') {
      graphic = {
        id: 'custom',
        type: 'custom',
        config: {
          html:
            '<div class="ov">\n  <div class="teams">{{teamAShort}} v {{teamBShort}}</div>\n  <div class="score">{{score}} <span>({{overs}})</span></div>\n  <div class="bat">{{batter1}} {{batter1Runs}} ({{batter1Balls}})</div>\n  <div class="foot">{{battingTeam}} need {{need}} in {{balls}} balls</div>\n</div>',
          css:
            '.ov{position:absolute;left:48px;bottom:48px;padding:16px 22px;background:rgba(10,12,14,.92);border-left:5px solid #e21c28;border-radius:8px;color:#fff;font-family:system-ui}\n.ov .teams{font-size:11px;letter-spacing:.14em;color:#8b949e}\n.ov .score{font-size:40px;font-weight:900}\n.ov .score span{font-size:14px;color:#8b949e}\n.ov .bat{font-size:13px;font-weight:700}\n.ov .foot{margin-top:8px;font-size:11px;color:#e8a317}',
        },
      };
      applyMode();
      return;
    }
    if (['summary', 'banner', 'scorebar', 'ticker'].includes(GRAPHIC_ID)) {
      graphic = { id: GRAPHIC_ID, type: GRAPHIC_ID, config: {} };
      applyMode();
      return;
    }
    const list = await getJSON('/api/graphics');
    graphic = (Array.isArray(list) ? list : []).find((g) => g.id === GRAPHIC_ID) || null;
    applyMode();
  }

  /* ------------------------------------------------------------------ poll */

  function applyMatch(match) {
    lastMatch = match;
    if (window.ThemeRuntime) window.ThemeRuntime.updateLive(match);
    renderBar(match);
    if (graphic?.type === 'summary') renderSummary(match, graphic.config);
    if (graphic?.type === 'custom') renderCustom(match, graphic.config);
  }

  let liveSource = null;
  let liveSourceId = null;
  let themeMatchId = null;

  function subscribeLive(matchId) {
    if (!matchId || liveSourceId === matchId) return;
    if (liveSource) {
      liveSource.close();
      liveSource = null;
    }
    liveSourceId = matchId;
    const es = new EventSource(`/api/matches/${encodeURIComponent(matchId)}/stream`);
    liveSource = es;
    es.addEventListener('hello', (ev) => {
      try {
        applyMatch(JSON.parse(ev.data));
      } catch {}
    });
    es.addEventListener('ball', (ev) => {
      try {
        applyMatch(JSON.parse(ev.data));
      } catch {}
    });
    es.onerror = () => {
      // The browser reconnects automatically; polling below is the fallback.
    };
  }

  function syncTheme(matchId) {
    if (!window.ThemeRuntime) return;
    if (!matchId) {
      window.ThemeRuntime.unmount();
      themeMatchId = null;
      return;
    }
    if (themeMatchId === matchId && window.ThemeRuntime.active) return;
    themeMatchId = matchId;
    window.ThemeRuntime.load(matchId);
  }

  async function refreshLive() {
    if (PREVIEW) return;
    let match = null;
    if (MATCH_ID) {
      // Pinned: always show this exact match (?match=<id>), whatever else is live.
      subscribeLive(MATCH_ID);
      match = await getJSON(`/api/live/${encodeURIComponent(MATCH_ID)}`);
    } else {
      const data = await getJSON('/api/live');
      match = Array.isArray(data) && data.length ? data[0] : null;
      subscribeLive(match?.matchId);
    }
    syncTheme(match?.matchId || null);
    applyMatch(match);
  }

  async function refreshTickers() {
    if (PREVIEW) return;
    const data = await getJSON('/api/tickers');
    renderTicker(Array.isArray(data) ? data : []);
  }

  /* --------------------------------------------------------------- preview */

  function startPreview() {
    const demo = {
      matchId: 'demo',
      overs: 20,
      venue: 'Oval Maidan',
      teamA: { id: 'a', name: 'Riverside XI', shortName: 'RXI', color: 0xb3141e },
      teamB: { id: 'b', name: 'Green Park CC', shortName: 'GPC', color: 0x1f6feb },
      battingTeamId: 'a',
      target: 148,
      score: { runs: 27, wickets: 0, overs: '1.5', legalBalls: 11, runRate: 14.73 },
      batters: [
        { name: 'Sudipta', runs: 18, balls: 7, onStrike: true },
        { name: 'Niladri', runs: 9, balls: 4, onStrike: false },
      ],
      bowler: { name: 'Rohit', runs: 27, wickets: 0, overs: '1.5' },
      bowlers: [{ name: 'Rohit', runs: 27, wickets: 0, overs: '1.5' }],
      thisOver: ['•', '1', '2', '3', '4', '6'],
      partnership: { runs: 27, balls: 11 },
      sixes: 3,
    };

    lastMatch = demo;
    applyMode();
    renderBar(demo);
    renderTicker([
      { id: 'p1', kind: 'score', text: 'Riverside XI 27/0 (1.5) — Sudipta 18*' },
      { id: 'p2', kind: 'news', text: 'Monsoon T20 league registration is open' },
      { id: 'p3', kind: 'promo', text: 'Pro members get free delivery in the store' },
    ]);

    let runs = 27;
    let balls = 11;
    setInterval(() => {
      runs += [0, 1, 1, 2, 4, 6][Math.floor(Math.random() * 6)];
      balls += 1;
      demo.score = {
        runs,
        wickets: 0,
        overs: `${Math.floor(balls / 6)}.${balls % 6}`,
        legalBalls: balls,
        runRate: runs / (balls / 6),
      };
      demo.batters[0].runs += 1;
      demo.batters[0].balls += 1;
      demo.partnership.runs = runs;
      renderBar(demo);
      if (graphic?.type === 'summary') renderSummary(demo, graphic.config || {});
    }, 3600);
  }

  /* ------------------------------------------------------------------ boot */

  if (PREVIEW) {
    loadGraphic();
    startPreview();
  } else {
    loadGraphic();
    refreshLive();
    refreshTickers();
    setInterval(refreshLive, 3000);
    setInterval(refreshTickers, 5000);
  }
})();
