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
  let introTimer = null;
  let introHideTimer = null;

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

  function renderBar(match) {
    if (!SHOW_BAR) {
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
    $('bowlerFig').textContent = bowler ? `${bowler.overs}-${bowler.runs}-${bowler.wickets}` : '';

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

  const LABEL = { score: 'SCORE', promo: 'OFFER', news: 'NEWS' };

  function renderTicker(items) {
    if (!SHOW_TICKER) {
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

  function applyMatch(match) {
    lastMatch = match;
    renderBar(match);
  }

  function teamColor(team) {
    if (!team) return '#e21c28';
    if (typeof team.color === 'number') {
      return `#${(team.color & 0xffffff).toString(16).padStart(6, '0')}`;
    }
    return String(team.color || '#e21c28');
  }

  function showTeamIntro(payload) {
    const introEl = $('teamIntro');
    const cardEl = $('tiCard');
    if (!introEl || !cardEl) return;

    const side = String(payload?.side || '').toUpperCase() === 'B' ? 'B' : 'A';
    const fallbackTeam = side === 'B' ? lastMatch?.teamB : lastMatch?.teamA;
    const team = payload?.team || fallbackTeam || {};
    const name = String(team.name || 'Team');
    const short = String(team.shortName || team.name || 'TEAM').toUpperCase();

    introEl.style.setProperty('--ti-team', teamColor(team));
    $('tiBadge').textContent = short;
    $('tiName').textContent = name;

    clearTimeout(introTimer);
    clearTimeout(introHideTimer);
    introEl.classList.remove('hidden', 'out');
    cardEl.style.animation = 'none';
    void cardEl.offsetWidth;
    cardEl.style.animation = '';

    const duration = Math.max(2000, Math.min(15000, Number(payload?.duration) || 6500));
    introTimer = setTimeout(() => {
      introEl.classList.add('out');
      introHideTimer = setTimeout(() => introEl.classList.add('hidden'), 520);
    }, duration);
  }

  function hideTeamIntro() {
    const introEl = $('teamIntro');
    if (!introEl) return;
    clearTimeout(introTimer);
    clearTimeout(introHideTimer);
    introEl.classList.add('out');
    introHideTimer = setTimeout(() => introEl.classList.add('hidden'), 520);
  }

  let liveSource = null;
  let liveSourceId = null;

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
      try { applyMatch(JSON.parse(ev.data)); } catch {}
    });
    es.addEventListener('ball', (ev) => {
      try { applyMatch(JSON.parse(ev.data)); } catch {}
    });
    es.addEventListener('team-intro', (ev) => {
      try { showTeamIntro(JSON.parse(ev.data)); } catch {}
    });
    es.addEventListener('team-intro-hide', hideTeamIntro);
    es.onerror = () => {
      // EventSource reconnects automatically; polling below is the fallback.
    };
  }

  async function refreshLive() {
    if (PREVIEW) return;
    let match = null;
    if (MATCH_ID) {
      subscribeLive(MATCH_ID);
      match = await getJSON(`/api/live/${encodeURIComponent(MATCH_ID)}`);
    } else {
      const data = await getJSON('/api/live');
      match = Array.isArray(data) && data.length ? data[0] : null;
      subscribeLive(match?.matchId);
    }
    applyMatch(match);
  }

  async function refreshTickers() {
    if (PREVIEW) return;
    const suffix = MATCH_ID ? `?match=${encodeURIComponent(MATCH_ID)}` : '';
    const data = await getJSON(`/api/tickers${suffix}`);
    renderTicker(Array.isArray(data) ? data : []);
  }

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
      thisOver: ['•', '1', '2', '3', '4', '6'],
      partnership: { runs: 27, balls: 11 },
      sixes: 3,
    };

    applyMatch(demo);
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
      applyMatch(demo);
    }, 3600);
  }

  if (PREVIEW) {
    startPreview();
  } else {
    refreshLive();
    refreshTickers();
    setInterval(refreshLive, 3000);
    setInterval(refreshTickers, 5000);
  }
})();
