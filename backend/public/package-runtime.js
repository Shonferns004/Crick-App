(() => {
  const params = new URLSearchParams(window.location.search);
  const matchId = params.get('match') || '';
  const graphicKey = params.get('graphic') || '';
  const api = (window.BroadcastGraphics = window.BroadcastGraphics || {});
  api.matchId = matchId;
  api.graphic = api.graphic || graphicKey;
  api.data = api.data || {};
  api.ready = false;
  api.on = (name, fn) => window.addEventListener(`broadcast:${name}`, (event) => fn(event.detail));
  api.emit = (name, detail) => window.dispatchEvent(new CustomEvent(`broadcast:${name}`, { detail }));
  api.trigger = (name, detail) => api.emit(name, detail);
  api.get = (path) => {
    const value = String(path).split('.').reduce((acc, key) => (acc == null ? undefined : acc[key]), api.data);
    return value;
  };

  const style = document.createElement('style');
  style.textContent =
    'html,body{margin:0;padding:0;width:100%;height:100%;background:transparent;overflow:hidden;}' +
    'body{position:relative;}' +
    '*,*::before,*::after{box-sizing:border-box;}';
  document.head.appendChild(style);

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

  function apply(raw) {
    if (!raw || typeof raw !== 'object') return;
    const data = enrich(raw);
    api.data = data;
    try {
      if (typeof api.update === 'function') api.update(data);
      if (typeof window.updateScore === 'function') window.updateScore(data);
      if (typeof api.render === 'function') api.render(data);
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
    try { apply({}); } catch {}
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
    source.onerror = () => {
      // EventSource reconnects automatically; the package keeps its last state.
    };
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot, { once: true });
  else boot();
})();
