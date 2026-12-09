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

  const score = async (payload) => {
    if (!matchId) return;
    setBusy(true);
    try {
      const next = await api(base, `/broadcast/${matchId}/score`, {
        method: 'POST',
        body: JSON.stringify(payload),
      });
      setLive(next);
      notify('Score updated');
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  };

  const undo = async () => {
    if (!matchId) return;
    setBusy(true);
    try {
      const next = await api(base, `/broadcast/${matchId}/undo`, { method: 'POST' });
      setLive(next);
      notify('Last ball undone');
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  };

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
    setBusy(true);
    try {
      const next = await api(base, `/broadcast/${matchId}/end-innings`, { method: 'POST' });
      setLive(next);
      notify('Second innings started');
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  }

  async function replay() {
    if (!matchId) return;
    setReplayBusy(true);
    try {
      await api(base, `/matches/${matchId}/graphic`, {
        method: 'POST',
        body: JSON.stringify({ graphic: 'replay', transient: true, hold: false, duration: 5000 }),
      });
      notify('Replay overlay sent', 'The replay clears after 5 seconds.');
    } catch (err) {
      notify(err.message);
    } finally {
      setReplayBusy(false);
    }
  }

  const striker = live?.batters?.[0];
  const nonStriker = live?.batters?.[1];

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
              <button className="btn btn-sm" onClick={() => void replay()} disabled={!matchId || replayBusy}>
                <Icon name="play" />
                Replay
              </button>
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
    </div>
  );
}
