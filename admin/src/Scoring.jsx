import { useCallback, useEffect, useState } from 'react';
import { api } from './api.js';

export default function Scoring({ base, notify }) {
  const [matches, setMatches] = useState([]);
  const [matchId, setMatchId] = useState('');
  const [live, setLive] = useState(null);
  const [busy, setBusy] = useState(false);
  const [connected, setConnected] = useState(false);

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

  return (
    <div className="scoring-page">
      <div className="card">
        <div className="scoring-head">
          <div>
            <h3>Match scoring</h3>
            <p className="muted small">Score the live match here. Every ball updates the app, the SSE stream and every overlay.</p>
          </div>
          <span className={`control-status ${connected ? 'ok' : 'bad'}`}>{connected ? 'Output connected' : 'Server offline'}</span>
        </div>

        <div className="scoring-bar">
          <label>
            <span>Match</span>
            <select value={matchId} onChange={(e) => setMatchId(e.target.value)}>
              {matches.map((m) => (
                <option key={m.matchId} value={m.matchId}>
                  {m.teamA?.name ?? 'Team A'} vs {m.teamB?.name ?? 'Team B'} · {m.status}
                </option>
              ))}
            </select>
          </label>
          <div>
            <span className="muted small">Score</span>
            <strong>{scoreText}</strong>
          </div>
          <div>
            <span className="muted small">Current</span>
            <strong>{current ? `${current.teamA?.shortName ?? ''} v ${current.teamB?.shortName ?? ''}` : '—'}</strong>
          </div>
          <div className="scoring-links">
            <a className="button" href={outputObs} target="_blank" rel="noreferrer">OBS output</a>
            <a className="button" href={outputLive} target="_blank" rel="noreferrer">Browser output</a>
          </div>
        </div>
      </div>

      <div className="scoring-grid">
        <div className="card">
          <h3>Live score</h3>
          <div className="scoring-live">
            <div>
              <span className="muted small">Striker</span>
              <strong>{live?.batters?.[0]?.name ?? '—'} <em>{live?.batters?.[0] ? `${live.batters[0].runs} (${live.batters[0].balls})` : ''}</em></strong>
            </div>
            <div>
              <span className="muted small">Non-striker</span>
              <strong>{live?.batters?.[1]?.name ?? '—'} <em>{live?.batters?.[1] ? `${live.batters[1].runs} (${live.batters[1].balls})` : ''}</em></strong>
            </div>
            <div>
              <span className="muted small">Bowler</span>
              <strong>{live?.bowler?.name ?? '—'} <em>{live?.bowler ? `${live.bowler.overs}-${live.bowler.runs}-${live.bowler.wickets}` : ''}</em></strong>
            </div>
            <div>
              <span className="muted small">This over</span>
              <strong>{(live?.thisOver || []).join(' ') || '—'}</strong>
            </div>
          </div>
          <button className="danger" onClick={undo} disabled={busy || !live}>Undo last ball</button>
        </div>

        <div className="card">
          <h3>Runs</h3>
          <div className="scoring-buttons">
            {[0, 1, 2, 3, 4, 6].map((n) => (
              <button key={n} onClick={() => score({ runsBat: n })} disabled={busy}>{n}</button>
            ))}
          </div>
          <h3>Extras</h3>
          <div className="scoring-buttons">
            <button onClick={() => score({ extraType: 'wide' })} disabled={busy}>WD</button>
            <button onClick={() => score({ extraType: 'noBall' })} disabled={busy}>NB</button>
            <button onClick={() => score({ extraType: 'bye', extraRuns: 1 })} disabled={busy}>B</button>
            <button onClick={() => score({ extraType: 'legBye', extraRuns: 1 })} disabled={busy}>LB</button>
          </div>
          <h3>Wickets</h3>
          <div className="scoring-buttons wickets">
            {['bowled', 'caught', 'lbw', 'runOut', 'stumped'].map((type) => (
              <button key={type} onClick={() => score({ isWicket: true, wicketType: type })} disabled={busy}>
                W · {type}
              </button>
            ))}
          </div>
          <p className="muted small">
            Backend stays authoritative. Imported Neon Strike graphics and the built-in ticker receive this score automatically.
          </p>
        </div>
      </div>
    </div>
  );
}
