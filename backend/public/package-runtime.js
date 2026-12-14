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
  const persistentBaseKey = () => {
    const found = themeGraphics().find(
      (g) => g && g.behavior === 'persistent' && g.key !== 'ticker' && !/ticker/i.test(g.key || ''),
    );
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
    '.crikapp-team-intro{position:fixed;inset:0;z-index:2147483646;display:none;align-items:center;justify-content:center;pointer-events:none;background:radial-gradient(circle at 50% 55%,rgba(0,0,0,.78),rgba(0,0,0,.28) 52%,transparent 76%);}' +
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

  function showTeamIntro(payload) {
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

  const teamView = (team, fallbackColor) => {
    const short = String(team.shortName || team.name || '—').toUpperCase();
    const color = hexColor(team.color, fallbackColor);
    let logo = team.logo || '';
    if (!logo) {
      const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 400"><path d="M200 22 340 82v134c0 92-62 144-140 168C122 360 60 308 60 216V82z" fill="${color}"/><text x="200" y="250" text-anchor="middle" font-family="Arial,sans-serif" font-size="112" font-weight="900" fill="#ffffff">${short.slice(0, 3)}</text></svg>`;
      logo = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
    }
    return {
      name: team.name || short,
      short,
      abbr: String(team.shortName || short).slice(0, 3),
      color,
      color2: color,
      logo,
    };
  };

  // Maps the ActiScore live payload into the Cricket Motion Studio view contract.
  // Imported Neon Strike graphics read these fields through {tokens}.
  function applyCms(data) {
    const cms = window.CMS_RENDERER;
    if (!cms || !cms.view) return;
    // Keep the package's static sample until the first real match payload arrives.
    if (!data.teamA && !data.teamB && !Number(data.score?.runs)) return;
    const view = cms.view;
    const teamA = data.teamA || {};
    const teamB = data.teamB || {};
    const battingId = data.battingTeamId;
    const battingIsA = battingId === teamA.id;
    const batting = battingIsA ? teamA : teamB;
    const bowling = battingIsA ? teamB : teamA;
    const batters = Array.isArray(data.batters) ? data.batters : [];
    const score = data.score || {};
    const target = data.target !== undefined ? data.target : (view.match?.target ?? null);
    const oversLimit = Number(data.overs || 20);
    const legal = Number(score.legalBalls || 0);
    const ballsRemaining = Math.max(0, oversLimit * 6 - legal);
    const required = target != null ? Math.max(0, Number(target) - Number(score.runs || 0)) : null;
    const rrr = target != null && ballsRemaining > 0 ? Number((required / (ballsRemaining / 6)).toFixed(2)) : null;
    const home = teamView(teamA, '#00e5ff');
    const away = teamView(teamB, '#ff7a1a');
    const first = data.comparison?.first || null;
    const currentScore = `${score.runs ?? 0}/${score.wickets ?? 0}`;
    const currentOvers = String(score.overs ?? '0.0');
    const currentRr = Number(score.runRate || 0).toFixed(2);
    const firstScore = first ? `${first.runs ?? 0}/${first.wickets ?? 0}` : '';
    const firstOvers = first ? String(first.overs ?? '0.0') : '';
    const firstRr = first ? Number(first.runRate || 0).toFixed(2) : '';
    home.score = battingIsA ? currentScore : firstScore;
    home.overs = battingIsA ? currentOvers : firstOvers;
    home.rr = battingIsA ? currentRr : firstRr;
    away.score = battingIsA ? firstScore : currentScore;
    away.overs = battingIsA ? firstOvers : currentOvers;
    away.rr = battingIsA ? firstRr : currentRr;
    const battingView = battingIsA ? home : away;
    const bowlingView = battingIsA ? away : home;
    const batter = batters[0] || {};
    const nonStriker = batters[1] || {};
    const bowler = data.bowler || {};
    const battersLeft = Math.max(0, 10 - Number(score.wickets || 0));
    const completed = String(data.status || '').toLowerCase() === 'completed' || Boolean(data.resultText);
    const won = required != null && required <= 0;
    const resultText = data.resultText
      || (completed ? (won ? `${battingView.short} WON` : `${bowlingView.short} WON`) : '');
    const equation = resultText
      || (required != null && ballsRemaining > 0
        ? `${battingView.short} NEED ${required} FROM ${ballsRemaining} BALLS`
        : data.status || 'LIVE');

    Object.assign(view, {
      home,
      away,
      batting: battingView,
      bowling: bowlingView,
      match: {
        ...(view.match || {}),
        tournament: data.tournament?.name || view.match?.tournament || 'CRICKET',
        format: `${oversLimit} OVERS`,
        venue: data.venue || view.match?.venue || '',
        status: data.status || view.match?.status || 'LIVE',
        target,
        required,
        ballsRemaining,
        equation,
        result: resultText,
        won,
        completed,
        rr: Number(score.runRate || 0).toFixed(2),
        rrr: rrr == null ? '' : rrr.toFixed(2),
        projected: Number(data.projected ?? view.match?.projected ?? 0),
        innings: Number(data.inningsNumber || 1),
        inningsLabel: data.inningsLabel || (Number(data.inningsNumber || 1) === 1 ? '1ST INNINGS' : '2ND INNINGS'),
      },
      batter: {
        ...(view.batter || {}),
        name: batter.name || '—',
        short: batter.name ? String(batter.name).split(/\s+/).slice(-1)[0] : '—',
        runs: batter.runs ?? 0,
        balls: batter.balls ?? 0,
        fours: batter.fours ?? 0,
        sixes: batter.sixes ?? 0,
        strikeRate: batter.balls ? ((Number(batter.runs || 0) / Number(batter.balls)) * 100).toFixed(1) : '0.0',
        onStrike: true,
      },
      nonStriker: {
        ...(view.nonStriker || {}),
        name: nonStriker.name || '—',
        short: nonStriker.name ? String(nonStriker.name).split(/\s+/).slice(-1)[0] : '—',
        runs: nonStriker.runs ?? 0,
        balls: nonStriker.balls ?? 0,
        fours: nonStriker.fours ?? 0,
        sixes: nonStriker.sixes ?? 0,
        strikeRate: nonStriker.balls ? ((Number(nonStriker.runs || 0) / Number(nonStriker.balls)) * 100).toFixed(1) : '0.0',
        onStrike: false,
      },
      bowler: {
        ...(view.bowler || {}),
        name: bowler.name || '—',
        short: bowler.name ? String(bowler.name).split(/\s+/).slice(-1)[0] : '—',
        overs: bowler.overs ?? '0.0',
        runs: bowler.runs ?? 0,
        wickets: bowler.wickets ?? 0,
        economy: bowler.overs ? (Number(bowler.runs || 0) / Number(bowler.overs || 1)).toFixed(2) : '0.00',
      },
      partnership: data.partnership || view.partnership || { runs: 0, balls: 0 },
      thisOver: Array.isArray(data.thisOver) ? data.thisOver : view.thisOver,
      rowBatters: Array.isArray(data.rowBatters) ? data.rowBatters : view.rowBatters,
      score: {
        ...(view.score || {}),
        runs: score.runs ?? 0,
        wickets: score.wickets ?? 0,
        overs: score.overs ?? '0.0',
        runRate: Number(score.runRate || 0).toFixed(2),
        target,
        required,
        ballsRemaining,
        wicketsLeft: battersLeft,
      },
      featured: {
        ...(view.featured || {}),
        name: batter.name || '—',
        short: batter.name ? String(batter.name).split(/\s+/).slice(-1)[0] : '—',
        role: 'Batter',
        team: battingView.short,
        teamName: battingView.name,
        teamColor: battingView.color,
      },
    });

    const signature = JSON.stringify([
      score.runs, score.wickets, score.overs, data.target, batters[0]?.runs, batters[0]?.balls,
      batters[0]?.onStrike, batters[1]?.runs, bowler?.overs, bowler?.runs, bowler?.wickets,
      Array.isArray(data.thisOver) ? data.thisOver.join('|') : '',
      Array.isArray(data.rowBatters) ? data.rowBatters.map((b) => `${b.id}:${b.onStrike ? 1 : 0}`).join('|') : '',
      data.resultText || '', data.status || '',
    ]);
    if (api.cmsSignature === signature) return;
    api.cmsSignature = signature;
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
      if (value === 'scoreboard' || value === 'compact-scoreboard' || value === 'ticker') {
        baseGraphic = value;
      }
      const meta = themeGraphics().find((g) => g && g.key === value);
      if (meta && meta.behavior === 'persistent') baseGraphic = value;
    }
    api.currentGraphic = value;
    api.graphic = api.graphic || value;
    try {
      if (window.CMS_RENDERER && typeof window.CMS_RENDERER.show === 'function') {
        window.CMS_RENDERER.show(value);
        if (typeof window.CMS_RENDERER.replay === 'function') window.CMS_RENDERER.replay();
      }
    } catch (err) {
      console.error('[BroadcastGraphics] graphic switch failed', err);
    }
  }

  window.addEventListener('message', (event) => {
    const data = event.data || {};
    if (data.type === 'crikapp:graphic' && data.graphic) setGraphic(data.graphic);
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
    api.data = data;
    try {
      if (typeof api.update === 'function') api.update(data);
      if (typeof window.updateScore === 'function') window.updateScore(data);
      if (typeof api.render === 'function') api.render(data);
      if (window.CMS_RENDERER) applyCms(data);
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

  function boot() {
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

    const source = new EventSource(`/api/matches/${encodeURIComponent(matchId)}/stream`);
    source.addEventListener('hello', (event) => {
      try { apply(JSON.parse(event.data)); } catch {}
    });
    source.addEventListener('ball', (event) => {
      try { apply(JSON.parse(event.data)); } catch {}
    });
    source.addEventListener('broadcast:take', (event) => {
      try { enter(JSON.parse(event.data)); } catch { enter({}); }
    });
    source.addEventListener('broadcast:take-out', (event) => {
      try { exit(JSON.parse(event.data)); } catch { exit({}); }
    });
    source.addEventListener('broadcast:clear', () => exit({}));
    source.addEventListener('graphic-show', (event) => {
      try { enter(JSON.parse(event.data)); } catch { enter({}); }
    });
    source.addEventListener('graphic-hide', (event) => {
      try { exit(JSON.parse(event.data)); } catch { exit({}); }
    });
    source.addEventListener('graphic-trigger', (event) => {
      try { const payload = JSON.parse(event.data); enter(payload); setTimeout(() => exit(payload), Number(payload.duration || 5000)); } catch { enter({}); }
    });
    const embedded = window.parent && window.parent !== window;
    if (!embedded) {
      source.addEventListener('graphic-control', (event) => {
        try {
          const data = JSON.parse(event.data);
          if (data.hide) {
            setGraphic(baseGraphic || 'scoreboard');
            return;
          }
          if (!data.key) return;
          const previous = api.currentGraphic && api.currentGraphic !== 'replay' ? api.currentGraphic : baseGraphic;
          setGraphic(data.key);
          const meta = themeGraphics().find((g) => g && g.key === data.key);
          const behavior = meta && meta.behavior;
          const label = `${data.key} ${meta && meta.name ? meta.name : ''}`;
          const transient =
            data.key !== 'replay' &&
            (behavior === 'one-shot' ||
              (behavior !== 'persistent' &&
                (data.transient ||
                  data.key.startsWith('event-') ||
                  /intro|result|break|timeout|milestone|four|six|boundary|wicket|wide|no.?ball/i.test(label))));
          if (transient) {
            const hold = Math.max(
              1500,
              Math.min(20000, Number(data.duration) || (Number(meta && meta.duration) || 0) * 1000 || 5000),
            );
            controlTimer = setTimeout(() => {
              controlTimer = null;
              setGraphic(previous || persistentBaseKey());
            }, hold);
          }
        } catch {
          /* ignore malformed control messages */
        }
      });
    }
    source.addEventListener('team-intro', (event) => {
      try { showTeamIntro(JSON.parse(event.data)); } catch { showTeamIntro({}); }
    });
    source.addEventListener('team-intro-hide', hideTeamIntro);
    source.onerror = () => {
      // EventSource reconnects automatically; the package keeps its last state.
    };
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot, { once: true });
  else boot();
})();
