import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { api, fmtDate } from './api.js';
import VectorCanvas from './VectorCanvas.jsx';
import { resolveText, SAMPLE } from './themeModel.js';

function Monitor({ title, src, children, live }) {
  return (
    <div className={`control-monitor ${live ? 'live' : ''}`}>
      <div className="control-monitor-head">
        <span>{title}</span>
        {live && <span className="badge live">PROGRAM</span>}
      </div>
      <div className="control-monitor-body">
        {src ? <iframe title={title} src={src} /> : children}
      </div>
    </div>
  );
}

function GraphicPreview({ component, ctx, base }) {
  if (!component) {
    return <div className="control-empty">Select a graphic to preview</div>;
  }
  const width = Number(component.config?.w) || 1920;
  const height = Number(component.config?.h) || 1080;
  const scale = Math.min(1, 760 / width, 420 / height);
  if (component.config?.objects?.length) {
    return (
      <div className="control-preview" style={{ width: width * scale, height: height * scale }}>
        <div style={{ width, height, transform: `scale(${scale})`, transformOrigin: 'top left', position: 'relative' }}>
          <VectorCanvas
            component={component}
            objects={component.config.objects}
            setObjects={() => {}}
            selectedIds={[]}
            setSelectedIds={() => {}}
            tool="select"
            zoom={1}
            grid={false}
            snap={false}
            ctx={ctx}
            preview
          />
        </div>
      </div>
    );
  }
  return (
    <div className="control-preview" style={{ width: width * scale, height: height * scale }}>
      <div
        style={{ width, height, transform: `scale(${scale})`, transformOrigin: 'top left', overflow: 'hidden' }}
        dangerouslySetInnerHTML={{ __html: `<style>${component.config?.css || ''}</style>${resolveText(component.config?.html || '', ctx)}` }}
      />
    </div>
  );
}

export default function ControlRoom({ base, notify }) {
  const [matches, setMatches] = useState([]);
  const [matchId, setMatchId] = useState('');
  const [assignment, setAssignment] = useState(null);
  const [live, setLive] = useState(null);
  const [state, setState] = useState(null);
  const [selectedKey, setSelectedKey] = useState('');
  const [connected, setConnected] = useState(false);
  const [busy, setBusy] = useState(false);
  const [tick, setTick] = useState(0);
  const timer = useRef(null);

  const loadMatches = useCallback(async () => {
    try {
      const rows = await api(base, '/matches');
      setMatches(rows || []);
      if (!matchId && rows?.length) {
        const liveMatch = rows.find((m) => m.status === 'live') || rows[0];
        setMatchId(liveMatch.matchId || liveMatch.id);
      }
    } catch (err) {
      notify(err.message);
    }
  }, [base, matchId, notify]);

  const loadMatch = useCallback(async () => {
    if (!matchId) return;
    try {
      const [theme, liveRows, broadcast] = await Promise.all([
        api(base, `/matches/${matchId}/theme`),
        fetch(`${base}/api/live/${matchId}`).then((r) => (r.ok ? r.json() : null)).catch(() => null),
        api(base, `/broadcast/${matchId}/state`),
      ]);
      setAssignment(theme);
      setLive(liveRows);
      setState(broadcast);
      setSelectedKey((prev) => prev || theme?.snapshot?.components?.[0]?.key || '');
    } catch (err) {
      notify(err.message);
    }
  }, [base, matchId, notify]);

  useEffect(() => { loadMatches(); }, []);
  useEffect(() => {
    if (!matchId) return;
    setSelectedKey('');
    setAssignment(null);
    setLive(null);
    loadMatch();
    clearInterval(timer.current);
    timer.current = setInterval(loadMatch, 8000);
    return () => clearInterval(timer.current);
  }, [matchId, loadMatch]);

  useEffect(() => {
    let cancelled = false;
    const check = async () => {
      try {
        const res = await fetch(`${base}/api/health`);
        if (!cancelled) setConnected(res.ok);
      } catch {
        if (!cancelled) setConnected(false);
      }
    };
    check();
    const id = setInterval(check, 15000);
    return () => { cancelled = true; clearInterval(id); };
  }, [base]);

  const components = assignment?.snapshot?.components || [];
  const selected = components.find((c) => c.key === selectedKey) || null;
  const ctx = useMemo(() => {
    if (!live) return SAMPLE;
    return {
      ...SAMPLE,
      ...live,
      match: { ...SAMPLE.match, ...live, venue: live.venue || SAMPLE.match.venue },
      inning: { label: live.inningsLabel || SAMPLE.inning.label },
      battingTeam: live.battingTeamId === live.teamA?.id ? live.teamA : live.teamB,
      bowlingTeam: live.battingTeamId === live.teamA?.id ? live.teamB : live.teamA,
      score: { ...SAMPLE.score, ...(live.score || {}) },
    };
  }, [live]);

  const take = async (key) => {
    if (!key) return;
    setBusy(true);
    try {
      await api(base, `/broadcast/${matchId}/take`, { method: 'POST', body: JSON.stringify({ key }) });
      setTick((t) => t + 1);
      notify(`TAKE ${key}`);
      loadMatch();
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  };

  const takeOut = async () => {
    setBusy(true);
    try {
      await api(base, `/broadcast/${matchId}/take-out`, { method: 'POST' });
      notify('TAKE OUT');
      loadMatch();
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  };

  const clear = async () => {
    setBusy(true);
    try {
      await api(base, `/broadcast/${matchId}/clear`, { method: 'POST' });
      notify('Broadcast cleared');
      loadMatch();
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  };

  const preview = async (key) => {
    if (!key) return;
    setSelectedKey(key);
    try {
      await api(base, `/broadcast/${matchId}/preview`, { method: 'POST', body: JSON.stringify({ key }) });
      loadMatch();
    } catch (err) {
      notify(err.message);
    }
  };

  const quick = (key) => {
    api(base, `/matches/${matchId}/graphics/${key}/trigger`, { method: 'POST' })
      .then(() => notify(`Triggered ${key}`))
      .catch((err) => notify(err.message));
  };

  const score = async (payload) => {
    if (!matchId) return;
    setBusy(true);
    try {
      await api(base, `/broadcast/${matchId}/score`, {
        method: 'POST',
        body: JSON.stringify(payload),
      });
      notify('Score updated');
      loadMatch();
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  };

  const undoBall = async () => {
    if (!matchId) return;
    setBusy(true);
    try {
      await api(base, `/broadcast/${matchId}/undo`, { method: 'POST' });
      notify('Last ball undone');
      loadMatch();
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  };

  const programUrl = matchId ? `${base}/overlay/?match=${matchId}&v=${tick}` : '';
  const outputObs = matchId ? `${base}/output/obs/${matchId}` : '';
  const outputLive = matchId ? `${base}/output/live/${matchId}` : '';
  const programKey = state?.programKey;
  const previewKey = selectedKey || state?.previewKey;
  const currentMatch = matches.find((m) => (m.matchId || m.id) === matchId);

  return (
    <div className="control-room">
      <div className="control-head">
        <div>
          <h3>Broadcast Control Room</h3>
          <p className="muted small">Preview, TAKE and clear graphics without touching the editor.</p>
        </div>
        <div className="control-actions">
          <span className={`control-status ${connected ? 'ok' : 'bad'}`}>{connected ? 'Output connected' : 'Server offline'}</span>
          <a className="button" href={outputObs} target="_blank" rel="noreferrer">OBS output</a>
          <a className="button" href={outputLive} target="_blank" rel="noreferrer">Browser output</a>
          <button className="danger" onClick={clear} disabled={busy}>EMERGENCY CLEAR</button>
        </div>
      </div>

      <div className="control-bar">
        <label className="control-field">
          <span>Match</span>
          <select value={matchId} onChange={(e) => setMatchId(e.target.value)}>
            {matches.map((m) => (
              <option key={m.matchId || m.id} value={m.matchId || m.id}>
                {m.teamA?.name ?? 'Team A'} vs {m.teamB?.name ?? 'Team B'} · {m.status} · {m.matchId || m.id}
              </option>
            ))}
          </select>
        </label>
        <div className="control-score">
          <span className="muted small">{currentMatch ? `${currentMatch.teamA?.shortName ?? ''} v ${currentMatch.teamB?.shortName ?? ''}` : '—'}</span>
          <strong>{live ? `${live.score?.runs ?? 0}/${live.score?.wickets ?? 0} (${live.score?.overs ?? '0.0'})` : 'No live innings'}</strong>
        </div>
        <div className="control-state">
          <span className="muted small">Program</span>
          <strong>{programKey || 'Clear'}</strong>
        </div>
        <div className="control-state">
          <span className="muted small">Preview</span>
          <strong>{previewKey || 'None'}</strong>
        </div>
        <div className="control-state">
          <span className="muted small">Sequence</span>
          <strong>{state?.sequence ?? 0}</strong>
        </div>
      </div>

      <div className="control-monitors">
        <Monitor title="Preview" src={null}>
          <GraphicPreview component={selected} ctx={ctx} base={base} />
        </Monitor>
        <Monitor title="Program" src={programUrl} live />
      </div>

      <div className="control-bottom">
        <div className="control-graphics">
          <div className="control-graphics-head">
            <strong>Graphics</strong>
            <span className="muted small">{components.length} in theme</span>
          </div>
          {components.map((component) => (
            <div className={`control-graphic ${programKey === component.key ? 'program' : ''}`} key={component.key}>
              <button className="control-name" onClick={() => preview(component.key)}>
                <span>{component.name}</span>
                <small>{component.type}</small>
              </button>
              {programKey === component.key && <span className="badge live">LIVE</span>}
              <button onClick={() => preview(component.key)}>Preview</button>
              <button className="primary" onClick={() => take(component.key)} disabled={busy}>TAKE</button>
            </div>
          ))}
          {!components.length && <p className="muted">No theme assigned to this match.</p>}
        </div>

        <div className="control-side">
          <div className="control-panel">
            <strong>Score control</strong>
            <div className="control-batters">
              <div><span>Striker</span><b>{live?.batters?.[0]?.name ?? '—'} {live?.batters?.[0] ? `${live.batters[0].runs} (${live.batters[0].balls})` : ''}</b></div>
              <div><span>Non-striker</span><b>{live?.batters?.[1]?.name ?? '—'} {live?.batters?.[1] ? `${live.batters[1].runs} (${live.batters[1].balls})` : ''}</b></div>
              <div><span>Bowler</span><b>{live?.bowler?.name ?? '—'} {live?.bowler ? `${live.bowler.overs}-${live.bowler.runs}-${live.bowler.wickets}` : ''}</b></div>
            </div>
            <div className="control-quick">
              {[0, 1, 2, 3, 4, 6].map((n) => (
                <button key={n} onClick={() => score({ runsBat: n })} disabled={busy}>{n}</button>
              ))}
            </div>
            <div className="control-quick">
              <button onClick={() => score({ extraType: 'wide' })} disabled={busy}>WD</button>
              <button onClick={() => score({ extraType: 'noBall' })} disabled={busy}>NB</button>
              <button onClick={() => score({ extraType: 'bye', extraRuns: 1 })} disabled={busy}>B</button>
              <button onClick={() => score({ extraType: 'legBye', extraRuns: 1 })} disabled={busy}>LB</button>
            </div>
            <div className="control-quick">
              {['bowled', 'caught', 'lbw', 'runOut', 'stumped'].map((type) => (
                <button key={type} onClick={() => score({ isWicket: true, wicketType: type })} disabled={busy}>W · {type}</button>
              ))}
            </div>
            <button className="danger" onClick={undoBall} disabled={busy || !live}>Undo last ball</button>
            <p className="muted small">Backend stays authoritative; every ball broadcasts the updated score and triggers the matching graphics.</p>
          </div>
          <div className="control-panel">
            <strong>Quick triggers</strong>
            <div className="control-quick">
              {['four', 'six', 'wicket', 'fifty', 'hundred', 'five_wicket', 'maiden', 'scorecard', 'playing_xi'].filter((k) => components.some((c) => c.key === k)).map((key) => (
                <button key={key} onClick={() => quick(key)}>{key.replace(/_/g, ' ')}</button>
              ))}
              {!components.some((c) => ['four', 'six', 'wicket'].includes(c.key)) && <span className="muted small">No event graphics in this theme.</span>}
            </div>
          </div>
          <div className="control-panel">
            <strong>Transition</strong>
            <div className="control-actions">
              <button onClick={() => take(selectedKey)} disabled={busy || !selectedKey}>TAKE</button>
              <button className="danger" onClick={takeOut} disabled={busy || !programKey}>TAKE OUT</button>
              <button onClick={clear} disabled={busy}>CLEAR</button>
            </div>
            <p className="muted small">Preview never changes output. TAKE sends the selected graphic to program.</p>
          </div>
          <div className="control-panel">
            <strong>Active graphics</strong>
            <div className="list-row"><span>Program</span><b>{programKey || 'None'}</b></div>
            <div className="list-row"><span>Preview</span><b>{previewKey || 'None'}</b></div>
            <div className="list-row"><span>Last update</span><b>{fmtDate(state?.updatedAt)}</b></div>
          </div>
        </div>
      </div>
    </div>
  );
}
