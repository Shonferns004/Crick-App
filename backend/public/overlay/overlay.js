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
  // FOUR / SIX / WICKET on screen; add ?events=0 to the link to turn it off.
  const SHOW_EVENTS = params.get('events') !== '0';

  const $ = (id) => document.getElementById(id);

  if (THEME === 'light') document.body.classList.add('theme-light');
  // Everything is drawn for a picture 1920 wide and scaled to the size of the
  // browser source, so a source of 1280 or 800 shows the same picture. A
  // &scale= in the link sets the size by hand.
  const stage = $('stage');
  function fitStage() {
    const scale = params.has('scale') && SCALE > 0 ? SCALE : window.innerWidth / 1920;
    stage.style.right = 'auto';
    stage.style.bottom = 'auto';
    stage.style.width = `${window.innerWidth / scale}px`;
    stage.style.height = `${window.innerHeight / scale}px`;
    stage.style.transform = `scale(${scale})`;
  }
  fitStage();
  window.addEventListener('resize', fitStage);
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

  const rgbOf = (hex) => {
    const n = parseInt(String(hex).replace('#', '').slice(0, 6), 16) || 0;
    return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
  };
  const farApart = (a, b) => {
    const [x, y] = [rgbOf(a), rgbOf(b)];
    return Math.hypot(x[0] - y[0], x[1] - y[1], x[2] - y[2]);
  };

  // Both sides with the colour each one has on screen. Two teams in (almost)
  // the same colour cannot be told apart: the second one gets another.
  function sides(match) {
    const a = match.teamA || {};
    const b = match.teamB || {};
    const first = teamColor(a);
    let second = teamColor(b);
    if (farApart(first, second) < 90) {
      second = ['#1f6feb', '#e5233a', '#ff8a1c', '#12a150', '#8b3ff2'].find((c) => farApart(first, c) >= 150) || '#1f6feb';
    }
    const teamA = { ...a, hex: first };
    const teamB = { ...b, hex: second };
    return match.battingTeamId === a.id ? { batting: teamA, bowling: teamB } : { batting: teamB, bowling: teamA };
  }

  // The team's logo, or its short name.
  const logos = {};
  function fillCrest(el, team) {
    if (team.logo !== undefined && team.id) logos[team.id] = team.logo;
    const logo = team.logo || (team.id && logos[team.id]) || '';
    const mark = String(team.shortName || team.name || '—').toUpperCase().slice(0, 5);
    const wanted = logo ? `logo ${logo}` : mark;
    if (el.dataset.shows === wanted) return;
    el.dataset.shows = wanted;
    el.textContent = logo ? '' : mark;
    if (!logo) return;
    const img = document.createElement('img');
    img.alt = '';
    img.onerror = () => { el.textContent = mark; };
    img.src = logo;
    el.append(img);
  }

  function renderBar(match) {
    if (!SHOW_BAR) {
      barEl.classList.add('hidden');
      return;
    }
    if (!match) {
      barEl.classList.add('hidden');
      return;
    }
    barEl.classList.remove('hidden');

    const { batting, bowling } = sides(match);
    const score = match.score || {};
    const batters = Array.isArray(match.batters) ? match.batters : [];
    const bowler = match.bowler || null;
    const partnership = match.partnership || {};

    const runs = Number(score.runs ?? 0);
    const wickets = Number(score.wickets ?? 0);
    const overs = score.overs ?? '0.0';
    const legalBalls = Number(score.legalBalls ?? 0);
    const totalBalls = Number(match.overs || 20) * 6;
    const ballsLeft = Math.max(0, totalBalls - legalBalls);
    const target = Number(match.target || 0);
    const need = target ? Math.max(0, target - runs) : 0;
    const crr = Number(score.runRate ?? (legalBalls ? runs / (legalBalls / 6) : 0));
    const rrr = target && ballsLeft > 0 ? need / (ballsLeft / 6) : 0;

    const root = document.documentElement.style;
    root.setProperty('--bat-color', batting.hex);
    root.setProperty('--bowl-color', bowling.hex);
    root.setProperty('--bat-ink', inkOn(batting.hex));
    root.setProperty('--bowl-ink', inkOn(bowling.hex));

    fillCrest($('batCrest'), batting);
    fillCrest($('bowlCrest'), bowling);
    $('batName').textContent = batting.name || batting.shortName || '—';
    $('bowlName').textContent = bowling.name || bowling.shortName || '—';

    $('runs').textContent = String(runs);
    $('wickets').textContent = String(wickets);
    $('overs').textContent = overs;
    $('crr').textContent = crr.toFixed(2);
    $('targetLabel').textContent = target ? 'Target' : 'Bowler';
    $('target').textContent = target ? String(target) : bowler ? `${bowler.wickets}-${bowler.runs}` : '—';

    $('chaseKicker').textContent = target ? 'Run chase' : 'First innings';
    if (target) {
      if (need <= 0) {
        $('chaseMain').innerHTML = `<b>${esc(String(batting.shortName || batting.name || 'TEAM').toUpperCase())}</b> WON`;
      } else if (ballsLeft <= 0) {
        $('chaseMain').innerHTML = 'MATCH COMPLETE';
      } else {
        $('chaseMain').innerHTML = `NEED <b>${need}</b> FROM <b>${ballsLeft}</b> BALL${ballsLeft === 1 ? '' : 'S'}`;
      }
      $('chaseSub').textContent = `TARGET ${target} · RRR ${rrr ? rrr.toFixed(2) : '—'}`;
    } else {
      $('chaseMain').innerHTML = `PARTNERSHIP <b>${Number(partnership.runs ?? 0)}</b> RUNS`;
      $('chaseSub').textContent = `SIXES ${Number(match.sixes ?? 0)} · CRR ${crr.toFixed(2)}`;
    }

    $('partnership').textContent = `${Number(partnership.runs ?? 0)} (${Number(partnership.balls ?? 0)})`;
    $('sixes').textContent = String(match.sixes ?? 0);

    $('b1name').textContent = batters[0]?.name || '—';
    $('b1runs').textContent = batters[0] ? `${batters[0].runs} (${batters[0].balls})` : '—';
    $('b2name').textContent = batters[1]?.name || '—';
    $('b2runs').textContent = batters[1] ? `${batters[1].runs} (${batters[1].balls})` : '—';
    $('strikerItem').classList.toggle('on-strike', Boolean(batters[0]));

    $('bowlerName').textContent = bowler?.name || '—';
    $('bowlerFig').textContent = bowler ? `${bowler.wickets}-${bowler.runs} ${bowler.overs}` : '—';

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
          return b === '•' ? '<span class="ball dot"><i></i></span>' : `<span class="ball ${cls}">${esc(b)}</span>`;
        })
        .join('');
    }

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

    // A new score only changes words: the line keeps moving where it is.
    const signature = JSON.stringify(items.map((i) => [i.id, i.kind === 'score' ? '' : i.text, i.kind]));
    if (signature === tickerSignature) {
      items.filter((i) => i.kind === 'score' && i.id !== `live:${lastMatch?.matchId}`).forEach((i) => setTickerText(i.id, i.text));
      return;
    }
    tickerSignature = signature;

    const one = items
      .map(
        (item) =>
          `<span class="tk ${esc(item.kind)}"><span class="tk-badge">${LABEL[item.kind] || 'NEWS'}</span><span data-item="${esc(item.id)}">${esc(
            item.text,
          )}</span></span><span class="tk-sep">◆</span>`,
      )
      .join('');

    const track = $('track');
    track.innerHTML = one + one;
    tickerScore(lastMatch);
    track.style.animation = 'none';
    void track.offsetWidth;

    requestAnimationFrame(() => {
      const half = track.scrollWidth / 2;
      const duration = Math.max(14, half / SPEED);
      track.style.animation = `marquee ${duration}s linear infinite`;
    });
  }

  function setTickerText(id, text) {
    for (const el of $('track').querySelectorAll('[data-item]')) {
      if (el.dataset.item === id && el.textContent !== text) el.textContent = text;
    }
  }

  /** The ticker names the same score as the bar, in the words of /api/tickers. */
  function tickerScore(match) {
    if (!match?.score) return;
    const short = (team) => String(team?.shortName || team?.name || '—').toUpperCase();
    const [batting, bowling] = match.battingTeamId === match.teamA?.id ? [match.teamA, match.teamB] : [match.teamB, match.teamA];
    const { runs = 0, wickets = 0, overs = '0.0', legalBalls = 0 } = match.score;
    let text = `${short(batting)} ${runs}/${wickets} (${overs}) vs ${short(bowling)}`;
    const ballsLeft = Number(match.overs || 0) * 6 - legalBalls;
    if (match.target && ballsLeft > 0) text += ` · need ${Math.max(0, match.target - runs)} off ${ballsLeft}`;
    setTickerText(`live:${match.matchId}`, text);
  }

  function applyMatch(match) {
    lastMatch = match;
    renderBar(match);
    tickerScore(match);
    celebrate(match);
  }

  const BURST = {
    four: { word: 'FOUR', stat: 'Fours in innings', len: 4 },
    six: { word: 'SIX', stat: 'Sixes in innings', len: 4.2 },
    wicket: { word: 'WICKET', len: 4.6 },
  };
  let ballSeen = null;
  const ballsShown = [];
  let burstTimer = null;

  // Shows FOUR, SIX or WICKET once for each new ball. The ball that was already
  // on the board when the overlay opened, an undo and a correction are never
  // shown again.
  function celebrate(match) {
    if (!match) return;
    const ball = match.lastBall || null;
    const seen = {
      matchId: match.matchId,
      innings: Number(match.inningsNumber || 1),
      number: Number((ball && ball.number) || 0),
      id: ball && ball.id ? String(ball.id) : '',
      kind: (ball && ball.kind) || '',
    };
    const before = ballSeen;
    ballSeen = seen;
    // The ball on screen was undone: take its FOUR / SIX / WICKET off at once.
    if (playing && (seen.innings < playing.innings || (seen.innings === playing.innings && seen.number < playing.number))) {
      stopBurst();
    }
    if (!SHOW_EVENTS || !before || before.matchId !== seen.matchId || !ball || !BURST[ball.kind]) return;
    // A later ball, or a new ball in the place of an undone one when the
    // undo itself never reached this screen.
    const sameInnings = seen.innings === before.innings;
    const replaced = sameInnings && seen.number === before.number && seen.id && seen.id !== before.id;
    const newer = seen.innings > before.innings || (sameInnings && seen.number > before.number) || replaced;
    if (!newer) return;
    const id = ball.id ? String(ball.id) : `${seen.innings}:${seen.number}`;
    if (ballsShown.includes(id)) return;
    ballsShown.push(id);
    if (ballsShown.length > 50) ballsShown.shift();
    playing = { innings: seen.innings, number: seen.number };
    showBurst(ball, match);
  }

  let playing = null;
  function stopBurst() {
    const el = $('eventFx');
    clearTimeout(burstTimer);
    playing = null;
    if (el) {
      el.classList.remove('play');
      el.classList.add('hidden');
    }
  }

  // Dark text on a light team colour, white on a dark one.
  function inkOn(hex) {
    const n = parseInt(String(hex).replace('#', '').slice(0, 6), 16);
    if (Number.isNaN(n)) return '#ffffff';
    const r = (n >> 16) & 255;
    const g = (n >> 8) & 255;
    const b = n & 255;
    return 0.299 * r + 0.587 * g + 0.114 * b > 165 ? '#0b0f14' : '#ffffff';
  }

  function cardText(ball, match) {
    const p = ball.player || {};
    const score = match.score || {};
    if (ball.kind === 'wicket') {
      const figures = `${p.runs ?? 0} (${p.balls ?? 0})`;
      return {
        name: p.name || ball.dismissed || ball.batter || '',
        line: [figures, ball.how].filter(Boolean).join('  ·  '),
        stat: `${score.runs ?? 0}/${score.wickets ?? 0}`,
        statLabel: `Overs ${score.overs ?? '0.0'}`,
      };
    }
    const bits = [`${p.runs ?? 0}* (${p.balls ?? 0})`];
    if (p.fours) bits.push(`4s ${p.fours}`);
    if (p.sixes) bits.push(`6s ${p.sixes}`);
    return {
      name: p.name || ball.batter || '',
      line: bits.join('  ·  '),
      stat: String(ball.kind === 'six' ? ball.inningsSixes ?? 1 : ball.inningsFours ?? 1),
      statLabel: BURST[ball.kind].stat,
    };
  }

  // The last word of a name in heavy type.
  function nameHtml(name) {
    const words = String(name || '').trim();
    const at = words.lastIndexOf(' ') + 1;
    return `${esc(words.slice(0, at))}<b>${esc(words.slice(at))}</b>`;
  }

  // Makes a line smaller until it fits its box.
  function shrink(node, room) {
    node.style.fontSize = '';
    node.style.display = 'inline-block';
    const need = node.offsetWidth;
    if (need > room) node.style.fontSize = `${Math.max(0.5, room / need).toFixed(3)}em`;
  }

  // Just above whatever stands at the bottom of the picture.
  function burstBottom() {
    const tops = [barEl, tickerEl].filter((el) => el.offsetHeight && el.offsetTop > stage.offsetHeight / 2).map((el) => el.offsetTop);
    return tops.length ? stage.offsetHeight - Math.min(...tops) + 18 : 60;
  }

  function showBurst(ball, match = lastMatch || {}) {
    const el = $('eventFx');
    if (!el) return;
    const text = BURST[ball.kind];
    const { batting, bowling } = sides(match);
    // FOUR / SIX belong to the batting side, WICKET to the bowling side.
    const teamHex = (ball.kind === 'wicket' ? bowling : batting).hex;
    const card = cardText(ball, match);

    clearTimeout(burstTimer);
    el.classList.remove('play', 'hidden', 'four', 'six', 'wicket');
    el.style.setProperty('--team', teamHex);
    el.style.setProperty('--team-ink', inkOn(teamHex));
    el.style.setProperty('--fx-len', `${text.len}s`);
    el.style.setProperty('--fx-bottom', `${burstBottom()}px`);
    $('fxWord').textContent = text.word;
    $('fxName').innerHTML = nameHtml(card.name);
    $('fxLine').textContent = card.line;
    $('fxStat').textContent = card.stat;
    $('fxStatLabel').textContent = card.statLabel;
    shrink($('fxName'), 406);
    shrink($('fxLine'), 406);

    // Restart the entrance, also when two boundaries come back to back.
    void el.offsetWidth;
    el.classList.add(ball.kind, 'play');
    burstTimer = setTimeout(stopBurst, text.len * 1000);
  }

  function teamColor(team) {
    if (!team) return '#cf4324';
    if (typeof team.color === 'number') {
      return `#${(team.color & 0xffffff).toString(16).padStart(6, '0')}`;
    }
    return String(team.color || '#cf4324');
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
  // While the live stream is open it brings every ball, so the score is only
  // asked for now and then. Each ask is a database read on the server.
  let liveOpen = false;
  let lastAsked = 0;
  let tickerSoon = null;
  let pushedAt = 0;
  let heardAt = 0;
  let hasBeats = false;
  let askedFor = '';

  // The server says every five seconds that the stream is alive. After
  // thirteen quiet ones the connection is dead, even if the browser has not
  // noticed: open a new one.
  function openAgain() {
    const matchId = liveSourceId;
    if (!matchId) return;
    if (liveSource) liveSource.close();
    liveSource = null;
    liveSourceId = null;
    liveOpen = false;
    subscribeLive(matchId);
  }
  if (!PREVIEW) {
    setInterval(() => {
      if (hasBeats && Date.now() - heardAt > 13000) openAgain();
    }, 2000);
    window.addEventListener('online', openAgain);
  }

  // The beat names the newest score. Another one on screen means that a ball
  // was missed: ask for it, once per score.
  async function catchUp(matchId, revision) {
    if (!revision || !lastMatch?.revision || revision === lastMatch.revision || askedFor === revision) return;
    askedFor = revision;
    const asked = Date.now();
    const match = await getJSON(`/api/live/${encodeURIComponent(matchId)}`);
    if (!match) askedFor = '';
    else if (pushedAt < asked && liveSourceId === matchId) applyMatch(match);
  }

  function subscribeLive(matchId) {
    if (!matchId || liveSourceId === matchId) return;
    if (liveSource) {
      liveSource.close();
      liveSource = null;
    }
    liveSourceId = matchId;
    const es = new EventSource(`/api/matches/${encodeURIComponent(matchId)}/stream`);
    liveSource = es;
    heardAt = Date.now();
    es.addEventListener('beat', (ev) => {
      heardAt = Date.now();
      hasBeats = true;
      try { catchUp(matchId, JSON.parse(ev.data).revision); } catch {}
    });
    es.addEventListener('hello', (ev) => {
      heardAt = Date.now();
      try { applyMatch(JSON.parse(ev.data)); } catch {}
    });
    es.addEventListener('ball', (ev) => {
      pushedAt = Date.now();
      heardAt = pushedAt;
      try { applyMatch(JSON.parse(ev.data)); } catch {}
      tickerAfterBall();
    });
    es.addEventListener('team-intro', (ev) => {
      try { showTeamIntro(JSON.parse(ev.data)); } catch {}
    });
    es.addEventListener('team-intro-hide', hideTeamIntro);
    es.onopen = () => {
      liveOpen = true;
    };
    es.onerror = () => {
      liveOpen = false;
      // The browser retries a dropped stream by itself, but gives up for good
      // when the server answers with an error (for example while it restarts,
      // or before the match is saved). Then open a new stream shortly, so the
      // overlay never needs a page refresh.
      if (es.readyState === EventSource.CLOSED && liveSource === es) {
        liveSource = null;
        liveSourceId = null;
        setTimeout(() => {
          if (!liveSource) subscribeLive(matchId);
        }, 2000);
      }
    };
  }

  async function refreshLive() {
    if (PREVIEW) return;
    // A pinned overlay with an open stream asks only every 30 seconds.
    if (MATCH_ID && liveOpen && Date.now() - lastAsked < 30000) return;
    lastAsked = Date.now();
    let match = null;
    const asked = Date.now();
    if (MATCH_ID) {
      subscribeLive(MATCH_ID);
      match = await getJSON(`/api/live/${encodeURIComponent(MATCH_ID)}`);
    } else {
      const data = await getJSON('/api/live');
      match = Array.isArray(data) && data.length ? data[0] : null;
      subscribeLive(match?.matchId);
    }
    // A ball that was pushed meanwhile is newer than this answer.
    if (pushedAt < asked) applyMatch(match);
  }

  // The ticker shows the live score too: refresh it shortly after a ball.
  function tickerAfterBall() {
    clearTimeout(tickerSoon);
    tickerSoon = setTimeout(refreshTickers, 1500);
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
    demo.lastBall = { id: 'demo-11', number: 11, kind: 'ball', batter: 'Sudipta' };
    setInterval(() => {
      const pick = [0, 1, 1, 2, 4, 6, 4, 6, 'W'][Math.floor(Math.random() * 9)];
      const hit = pick === 'W' ? 0 : pick;
      runs += hit;
      balls += 1;
      if (hit === 4) demo.fours = (demo.fours || 0) + 1;
      if (hit === 6) demo.sixes = (demo.sixes || 0) + 1;
      const striker = demo.batters[0];
      demo.lastBall = {
        id: `demo-${balls}`,
        number: balls,
        kind: pick === 'W' ? 'wicket' : hit === 6 ? 'six' : hit === 4 ? 'four' : 'ball',
        runs: hit,
        batter: striker.name,
        dismissed: pick === 'W' ? striker.name : '',
        how: pick === 'W' ? 'c Rahul b Rohit' : '',
        player: { name: striker.name, runs: striker.runs + hit, balls: striker.balls + 1, fours: 2, sixes: demo.sixes || 0 },
        inningsFours: demo.fours || 0,
        inningsSixes: demo.sixes || 0,
      };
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
    setInterval(refreshTickers, 15000);
  }
})();
