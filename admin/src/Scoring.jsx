import { useCallback, useEffect, useState } from 'react';
import { api } from './api.js';
import { Icon } from './icons.jsx';

export default function Scoring({ base, notify }) {
  const [matches, setMatches] = useState([]);
  const [matchId, setMatchId] = useState('');
  const [live, setLive] = useState(null);
  const [busy, setBusy] = useState(false);
  const [connected, setConnected] = useState(false);
  const [replayBusy, setReplayBusy] = useState(false);
  const [replay, setReplay] = useState(null);
  const [replaySettings, setReplaySettings] = useState(null);
  const [replaySpeed, setReplaySpeed] = useState(1);

  const loadMatches = useCallback(async () => {
    try {
      const rows = await api(base, '/match-options');
      setMatches(rows || []);
      setMatchId((prev) => prev || rows?.find((m) => m.status === 'live')?.matchId || rows?.[0]?.matchId || '');
    } catch (err) {
      notify(err.message);
    }
  }, [base, notify]);

  const loadLive = useCallback(async () => {
    if (!matchId) return;
    try {
      const res = await fetch(`${base}/api/live/${encodeURIComponent(matchId)}`, { cache: 'no-store' });
      setLive(res.ok ? await res.json() : null);
    } catch {
      setLive(null);
    }
  }, [base, matchId]);

  useEffect(() => { loadMatches(); }, [loadMatches]);
  useEffect(() => { loadLive(); }, [loadLive]);

  useEffect(() => {
    if (!matchId) return undefined;
    const timer = setInterval(loadLive, 3000);
    return () => clearInterval(timer);
  }, [matchId, loadLive]);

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
    const timer = setInterval(check, 15000);
    return () => { cancelled = true; clearInterval(timer); };
  }, [base]);

  useEffect(() => {
    let cancelled = false;
    const load = async () => {
      try {
        const status = await api(base, `/replay/status?matchId=${encodeURIComponent(matchId || '')}`);
        if (!cancelled) setReplay(status);
      } catch (err) {
        if (!cancelled) setReplay((prev) => ({ ...(prev || {}), connected: false, error: err.message }));
      }
    };
    load();
    const timer = setInterval(load, 2000);
    return () => { cancelled = true; clearInterval(timer); };
  }, [base, matchId]);

  useEffect(() => {
    let cancelled = false;
    api(base, '/replay/settings')
      .then((res) => { if (!cancelled) setReplaySettings(res.settings); })
      .catch(() => {});
    return () => { cancelled = true; };
  }, [base]);

  // While a phone scores the match, the server asks before this page takes over.
  const change = async (action, payload, done) => {
    if (!matchId) return;
    const send = (body) => api(base, `/broadcast/${matchId}/${action}`, {
      method: 'POST',
      body: JSON.stringify(body),
    });
    setBusy(true);
    try {
      let next;
      try {
        next = await send(payload);
      } catch (err) {
        if (err.code !== 'SCORING_ON_PHONE') throw err;
        const sure = window.confirm(
          `${err.message}\n\nScore it here instead? Scoring stops on the phone, and a ball it has not saved yet has to be entered again.`,
        );
        if (!sure) return;
        next = await send({ ...payload, takeOver: true });
      }
      setLive(next);
      notify(done);
      if (next?.status !== current?.status) void loadMatches();
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  };

  const score = (payload) => change('score', payload, 'Score updated');
  const undo = () => change('undo', {}, 'Last ball undone');

  const current = matches.find((m) => m.matchId === matchId);
  const scoreText = live ? `${live.score?.runs ?? 0}/${live.score?.wickets ?? 0} (${live.score?.overs ?? '0.0'})` : '—';
  const outputObs = matchId ? `${base}/output/obs/${matchId}` : '';
  const outputLive = matchId ? `${base}/output/live/${matchId}` : '';
  const inningsNumber = Number(live?.inningsNumber || 1);
  const target = Number(live?.target || 0);
  const oversLimit = Number(live?.overs || 20);
  const legalBalls = Number(live?.score?.legalBalls || 0);
  const overComplete = legalBalls > 0 && legalBalls % 6 === 0;
  const ballsRemaining = Math.max(0, oversLimit * 6 - legalBalls);
  const required = target ? Math.max(0, target - Number(live?.score?.runs || 0)) : 0;
  const requiredRate = target && ballsRemaining ? required / (ballsRemaining / 6) : 0;
  const runRate = Number(live?.score?.runRate || 0);
  const canEndInnings = Boolean(live) && inningsNumber === 1 && legalBalls > 0;

  async function endInnings() {
    if (!matchId || !canEndInnings) return;
    if (!window.confirm('End the first innings now and start the chase? The target is set from the current total.')) return;
    await change('end-innings', {}, 'Second innings started');
  }

  async function startReplay(eventType = '', speed = replaySpeed) {
    if (!matchId) return;
    setReplayBusy(true);
    try {
      const status = await api(base, '/replay/start', {
        method: 'POST',
        body: JSON.stringify({
          matchId,
          eventType,
          speed,
          camera: replay?.camera || replaySettings?.camera || 'auto',
          bufferSeconds: replaySettings?.bufferSeconds || replay?.bufferSeconds || 30,
          saveHighlight: true,
        }),
      });
      setReplay(status);
      notify(
        'Replay started',
        status?.connected
          ? `${status.engineLabel || status.engine} · ${status.phase}`
          : 'Waiting for the local video bridge.',
      );
    } catch (err) {
      notify('Replay failed', err.message);
    } finally {
      setReplayBusy(false);
    }
  }

  async function cancelReplay() {
    if (!matchId) return;
    setReplayBusy(true);
    try {
      const status = await api(base, '/replay/cancel', {
        method: 'POST',
        body: JSON.stringify({ matchId, requestId: replay?.requestId }),
      });
      setReplay(status);
      notify('Replay cancelled', 'Returning to live.');
    } catch (err) {
      notify(err.message);
    } finally {
      setReplayBusy(false);
    }
  }

  async function updateReplaySettings(patch) {
    try {
      const res = await api(base, '/replay/settings', {
        method: 'PATCH',
        body: JSON.stringify(patch),
      });
      setReplaySettings(res.settings);
      notify('Replay settings saved');
    } catch (err) {
      notify(err.message);
    }
  }

  const striker = live?.batters?.find((b) => b.onStrike);
  const nonStriker = live?.batters?.find((b) => !b.onStrike);

  return (
    <div className="stack">
      <section className="panel">
        <div className="panel-head">
          <div>
            <h2 className="panel-title">Match console</h2>
            <p className="panel-sub">Pick the fixture you are scoring. Every key writes through the backend.</p>
          </div>
          <div className="panel-actions">
            <span className={`status-pill ${connected ? 'ok' : 'bad'}`}>
              {connected ? 'Output connected' : 'Server offline'}
            </span>
          </div>
        </div>
        <div className="panel-body">
          <div className="scoring-top">
            <label className="field">
              <span className="field-label">Match</span>
              <select value={matchId} onChange={(e) => setMatchId(e.target.value)}>
                {matches.map((m) => (
                  <option key={m.matchId} value={m.matchId}>
                    {m.teamA?.name ?? 'Team A'} vs {m.teamB?.name ?? 'Team B'} · {m.status}
                  </option>
                ))}
              </select>
            </label>
            <div className="field">
              <span className="field-label">Score</span>
              <span className="score-inline">{scoreText}</span>
            </div>
            <div className="field">
              <span className="field-label">Current</span>
              <span className="score-inline sub">
                {current ? `${current.teamA?.shortName ?? ''} v ${current.teamB?.shortName ?? ''}` : '—'}
              </span>
            </div>
            <div className="page-actions">
              <a className="btn btn-sm" href={outputObs} target="_blank" rel="noreferrer">
                <Icon name="external" />
                OBS output
              </a>
              <a className="btn btn-sm" href={outputLive} target="_blank" rel="noreferrer">
                <Icon name="external" />
                Browser output
              </a>
            </div>
          </div>

          <div className="chase-strip">
            <div className="chase-item">
              <span className="chase-label">Innings</span>
              <b>{inningsNumber === 1 ? '1st innings' : '2nd innings'}</b>
            </div>
            {target > 0 ? (
              <>
                <div className="chase-item">
                  <span className="chase-label">Target</span>
                  <b>{target}</b>
                </div>
                <div className="chase-item">
                  <span className="chase-label">Need</span>
                  <b>{required}</b>
                  <span className="chase-note">from {ballsRemaining} balls</span>
                </div>
                <div className="chase-item">
                  <span className="chase-label">RRR</span>
                  <b>{requiredRate ? requiredRate.toFixed(2) : '—'}</b>
                </div>
              </>
            ) : (
              <>
                <div className="chase-item">
                  <span className="chase-label">CRR</span>
                  <b>{runRate.toFixed(2)}</b>
                </div>
                <div className="chase-item">
                  <span className="chase-label">Partnership</span>
                  <b>{live?.partnership?.runs ?? 0}</b>
                  <span className="chase-note">({live?.partnership?.balls ?? 0} balls)</span>
                </div>
                <div className="chase-item">
                  <span className="chase-label">Balls left</span>
                  <b>{ballsRemaining}</b>
                </div>
              </>
            )}
          </div>
        </div>
      </section>

      <div className="score-grid">
        <section className="panel">
          <div className="panel-head">
            <h2 className="panel-title">Live score</h2>
            <div className="panel-actions">
              {live && <span className="count-chip">{inningsNumber === 1 ? '1st innings' : '2nd innings'}</span>}
              <span className={`badge ${live ? 'live' : 'setup'}`}>{live ? 'on air' : 'no feed'}</span>
            </div>
          </div>
          <div className="panel-body">
            <div className="score-cells">
              <div className="score-cell">
                <span className="score-cell-label">Striker</span>
                <span className="score-cell-value">{striker?.name ?? '—'}</span>
                <span className="score-cell-meta">{striker ? `${striker.runs} (${striker.balls})` : '—'}</span>
              </div>
              <div className="score-cell">
                <span className="score-cell-label">Non-striker</span>
                <span className="score-cell-value">{nonStriker?.name ?? '—'}</span>
                <span className="score-cell-meta">{nonStriker ? `${nonStriker.runs} (${nonStriker.balls})` : '—'}</span>
              </div>
              <div className="score-cell">
                <span className="score-cell-label">Bowler</span>
                <span className="score-cell-value">{live?.bowler?.name ?? '—'}</span>
                <span className="score-cell-meta">
                  {live?.bowler ? `${live.bowler.overs}-${live.bowler.runs}-${live.bowler.wickets}` : '—'}
                </span>
              </div>
              <div className="score-cell">
                <span className="score-cell-label">This over</span>
                <span className="score-cell-value">{(overComplete ? [] : (live?.thisOver || [])).join(' ') || '-'}</span>
                <span className="score-cell-meta">ball by ball</span>
              </div>
            </div>
          </div>
          <div className="panel-foot">
            <button className="btn btn-sm btn-danger" onClick={undo} disabled={busy || !live}>
              <Icon name="refresh" />
              Undo last ball
            </button>
            {canEndInnings && (
              <button className="btn btn-sm" onClick={() => void endInnings()} disabled={busy}>
                <Icon name="arrowRight" />
                End 1st innings
              </button>
            )}
            <span>Polling live state every 3s.</span>
          </div>
        </section>

        <section className="panel">
          <div className="panel-head">
            <h2 className="panel-title">Scoring console</h2>
            <div className="panel-actions">
              {current && <span className={`badge ${current.status}`}>{current.status}</span>}
            </div>
          </div>

          <div className="console-section">
            <h3 className="console-title">Runs</h3>
            <div className="key-grid">
              {[0, 1, 2, 3, 4, 6].map((n) => (
                <button
                  key={n}
                  className={`key${n === 4 || n === 6 ? ' boundary' : ''}`}
                  onClick={() => score({ runsBat: n })}
                  disabled={busy}
                  aria-label={`${n} run${n === 1 ? '' : 's'}`}
                >
                  {n}
                </button>
              ))}
            </div>
          </div>

          <div className="console-section">
            <h3 className="console-title">Extras</h3>
            <div className="key-grid keys-4">
              <button className="key text" onClick={() => score({ extraType: 'wide' })} disabled={busy}>Wide</button>
              <button className="key text" onClick={() => score({ extraType: 'noBall' })} disabled={busy}>No ball</button>
              <button className="key text" onClick={() => score({ extraType: 'bye', extraRuns: 1 })} disabled={busy}>Bye</button>
              <button className="key text" onClick={() => score({ extraType: 'legBye', extraRuns: 1 })} disabled={busy}>Leg bye</button>
            </div>
          </div>

          <div className="console-section">
            <h3 className="console-title">Wickets</h3>
            <div className="key-grid keys-5">
              {['bowled', 'caught', 'lbw', 'runOut', 'stumped'].map((type) => (
                <button key={type} className="key wicket" onClick={() => score({ isWicket: true, wicketType: type })} disabled={busy}>
                  {type === 'runOut' ? 'run out' : type}
                </button>
              ))}
            </div>
            <p className="hint" style={{ marginTop: 10 }}>
              Backend stays authoritative. Imported Neon Strike graphics and the built-in ticker receive this score automatically.
            </p>
          </div>
        </section>
      </div>

      <section className="panel" style={{ marginTop: 18 }}>
        <div className="panel-head">
          <div>
            <h2 className="panel-title">Automatic video replay</h2>
            <p className="panel-sub">
              One click runs Replay IN, the recorded clip with the transparent overlay, then Replay OUT and the live camera.
            </p>
          </div>
          <div className="panel-actions">
            <span className={`status-pill ${replay?.connected ? 'ok' : 'bad'}`}>
              {replay?.connected ? (replay.engineLabel || replay.engine || 'Video engine ready') : 'No video engine'}
            </span>
            <span className={`badge ${replay?.phase === 'playing' ? 'live' : replay?.phase === 'error' ? 'setup' : ''}`}>
              {replay?.phase || 'idle'}
            </span>
          </div>
        </div>
        <div className="panel-body">
          <div className="scoring-top">
            <div className="field">
              <span className="field-label">Replay last ball</span>
              <div className="page-actions">
                <button className="btn btn-sm btn-primary" onClick={() => void startReplay('')} disabled={!matchId || replayBusy || !replay?.connected}>
                  <Icon name="play" /> Replay
                </button>
                <button className="btn btn-sm" onClick={() => void startReplay('four')} disabled={!matchId || replayBusy || !replay?.connected}>Boundary</button>
                <button className="btn btn-sm" onClick={() => void startReplay('wicket')} disabled={!matchId || replayBusy || !replay?.connected}>Wicket</button>
              </div>
            </div>
            <div className="field">
              <span className="field-label">Playback</span>
              <div className="page-actions">
                <button className={`btn btn-sm ${replaySpeed === 1 ? 'btn-primary' : ''}`} onClick={() => setReplaySpeed(1)}>Normal</button>
                <button className={`btn btn-sm ${replaySpeed === 0.5 ? 'btn-primary' : ''}`} onClick={() => setReplaySpeed(0.5)}>Slow motion</button>
              </div>
            </div>
            <div className="field">
              <span className="field-label">Safety</span>
              <div className="page-actions">
                <button className="btn btn-sm btn-danger" onClick={() => void cancelReplay()} disabled={!matchId || replayBusy}>
                  Cancel replay
                </button>
                <button className="btn btn-sm" onClick={() => void cancelReplay()} disabled={!matchId || replayBusy}>
                  Return to live
                </button>
              </div>
            </div>
          </div>

          <div className="chase-strip">
            <div className="chase-item">
              <span className="chase-label">Clip</span>
              <b>{replay?.clipDurationMs ? `${(replay.clipDurationMs / 1000).toFixed(1)}s` : '—'}</b>
            </div>
            <div className="chase-item">
              <span className="chase-label">Buffer</span>
              <b>{replaySettings?.bufferSeconds ?? replay?.bufferSeconds ?? 30}s</b>
            </div>
            <div className="chase-item">
              <span className="chase-label">Speed</span>
              <b>{replaySpeed === 0.5 ? '0.5×' : '1×'}</b>
            </div>
            <div className="chase-item">
              <span className="chase-label">Auto highlight</span>
              <b>{replaySettings?.autoHighlight || 'broadcast'}</b>
            </div>
          </div>

          {replay?.error && (
            <p className="hint" style={{ color: '#a41e32', marginTop: 10 }}>
              {replay.error.message || replay.error}
            </p>
          )}
          {!replay?.connected && (
            <p className="hint" style={{ marginTop: 10 }}>
              Start the local bridge on the OBS/vMix PC, then confirm <code>BACKEND_URL</code> and <code>REPLAY_BRIDGE_TOKEN</code>.
              Replay is disabled until the video engine reports ready.
            </p>
          )}

          <div className="console-section" style={{ marginTop: 14 }}>
            <h3 className="console-title">Replay settings</h3>
            <div className="key-grid keys-4">
              <label className="field">
                <span className="field-label">Buffer</span>
                <select
                  value={replaySettings?.bufferSeconds ?? 30}
                  onChange={(e) => void updateReplaySettings({ bufferSeconds: Number(e.target.value) })}
                >
                  {[15, 30, 60, 120].map((value) => <option key={value} value={value}>{value}s</option>)}
                </select>
              </label>
              <label className="field">
                <span className="field-label">Auto highlight</span>
                <select
                  value={replaySettings?.autoHighlight ?? 'broadcast'}
                  onChange={(e) => void updateReplaySettings({ autoHighlight: e.target.value })}
                >
                  <option value="broadcast">Prepare + auto-broadcast</option>
                  <option value="prepare">Prepare only</option>
                  <option value="off">Off</option>
                </select>
              </label>
              <label className="field">
                <span className="field-label">Auto delay (ms)</span>
                <input
                  type="number"
                  min="0"
                  max="15000"
                  step="500"
                  value={replaySettings?.autoDelayMs ?? 4500}
                  onChange={(e) => setReplaySettings((prev) => ({ ...(prev || {}), autoDelayMs: Number(e.target.value) }))}
                  onBlur={(e) => void updateReplaySettings({ autoDelayMs: Number(e.target.value) })}
                />
              </label>
              <label className="field">
                <span className="field-label">Cut-in / cut-out (ms)</span>
                <div style={{ display: 'flex', gap: 6 }}>
                  <input
                    type="number"
                    min="100"
                    step="100"
                    value={replaySettings?.switchInMs ?? 1400}
                    onChange={(e) => setReplaySettings((prev) => ({ ...(prev || {}), switchInMs: Number(e.target.value) }))}
                    onBlur={(e) => void updateReplaySettings({ switchInMs: Number(e.target.value) })}
                  />
                  <input
                    type="number"
                    min="100"
                    step="100"
                    value={replaySettings?.switchOutMs ?? 800}
                    onChange={(e) => setReplaySettings((prev) => ({ ...(prev || {}), switchOutMs: Number(e.target.value) }))}
                    onBlur={(e) => void updateReplaySettings({ switchOutMs: Number(e.target.value) })}
                  />
                </div>
              </label>
            </div>
          </div>
        </div>
      </section>
    </div>
  );
}
