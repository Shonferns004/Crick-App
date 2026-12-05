import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { api, fmtDate } from './api.js';

function urlFor(base, pkg, key, matchId, tick) {
  if (!pkg || !key) return '';
  const query = new URLSearchParams();
  if (matchId) query.set('match', matchId);
  query.set('v', String(tick));
  return `${base}/output/package/${encodeURIComponent(pkg.slug)}/${encodeURIComponent(key)}?${query.toString()}`;
}

export default function Overlays({ base, notify }) {
  const [overlays, setOverlays] = useState([]);
  const [matches, setMatches] = useState([]);
  const [selectedId, setSelectedId] = useState('');
  const [graphicKey, setGraphicKey] = useState('');
  const [matchId, setMatchId] = useState('');
  const [tick, setTick] = useState(0);
  const [busy, setBusy] = useState(false);
  const [dragging, setDragging] = useState(false);
  const [scale, setScale] = useState(0.25);
  const [large, setLarge] = useState(false);
  const previewRef = useRef(null);
  const fileRef = useRef(null);

  const load = useCallback(async () => {
    setBusy(true);
    try {
      const rows = await api(base, '/admin/overlays');
      setOverlays(rows || []);
      setSelectedId((prev) => prev || rows?.[0]?.id || '');
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  }, [base, notify]);

  useEffect(() => { load(); }, [load]);

  useEffect(() => {
    let cancelled = false;
    const loadMatches = async () => {
      try {
        const rows = await api(base, '/match-options');
        if (cancelled) return;
        setMatches(rows || []);
        const live = rows?.find((m) => m.status === 'live') || rows?.[0];
        if (live) setMatchId((prev) => prev || live.matchId || live.id);
      } catch {
        // Retry below.
      }
    };
    loadMatches();
    const timer = setInterval(loadMatches, 5000);
    return () => { cancelled = true; clearInterval(timer); };
  }, [base]);

  useEffect(() => {
    const el = previewRef.current;
    if (!el) return;
    const measure = () => setScale(Math.max(0.05, el.clientWidth / 1920));
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

  const selected = overlays.find((item) => item.id === selectedId) || null;
  const graphics = useMemo(() => {
    const list = Array.isArray(selected?.manifest?.graphics) ? selected.manifest.graphics : [];
    return [...list].sort((a, b) => {
      if (a.key === 'ticker') return -1;
      if (b.key === 'ticker') return 1;
      return 0;
    });
  }, [selected]);

  useEffect(() => {
    if (!graphics.length) {
      setGraphicKey('');
      return;
    }
    setGraphicKey((prev) => {
      if (prev && graphics.some((g) => g.key === prev)) return prev;
      return graphics[0].key;
    });
  }, [graphics]);

  const previewUrl = urlFor(base, selected, graphicKey, matchId, tick);

  const importZip = async (file) => {
    if (!file) return;
    if (!/\.zip$/i.test(file.name)) {
      notify('Choose a .zip overlay file');
      return;
    }
    setBusy(true);
    try {
      const dataUrl = await new Promise((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => resolve(String(reader.result));
        reader.onerror = () => reject(new Error('Could not read ZIP'));
        reader.readAsDataURL(file);
      });
      const pkg = await api(base, '/admin/overlays/import', {
        method: 'POST',
        body: JSON.stringify({ filename: file.name, dataUrl }),
      });
      notify(`${pkg.name} imported`);
      const rows = await api(base, '/admin/overlays');
      setOverlays(rows || []);
      setSelectedId(pkg.id);
      setTick((t) => t + 1);
      const list = Array.isArray(pkg.manifest?.graphics) ? pkg.manifest.graphics : [];
      const ticker = list.find((g) => g.key === 'ticker') || list[0];
      setGraphicKey(ticker?.key || '');
      if (fileRef.current) fileRef.current.value = '';
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  };

  const onDrop = (event) => {
    event.preventDefault();
    setDragging(false);
    importZip(event.dataTransfer.files?.[0]);
  };

  const remove = async (pkg) => {
    if (!window.confirm(`Delete ${pkg.name}?`)) return;
    try {
      await api(base, `/admin/overlays/${pkg.id}`, { method: 'DELETE' });
      notify('Overlay deleted');
      setSelectedId('');
      load();
    } catch (err) {
      notify(err.message);
    }
  };

  const copy = async (value) => {
    if (!value) return;
    try {
      await navigator.clipboard.writeText(value);
      notify('OBS URL copied');
    } catch {
      notify('Copy failed — select the URL manually');
    }
  };

  return (
    <div className="overlay-page">
      <div className="card">
        <div className="overlay-import-head">
          <div>
            <h3>Overlay importer</h3>
            <p className="muted small">
              Upload an OBS overlay ZIP. Neon Strike, Cricket Motion Studio exports and plain HTML/CSS/JS packages are supported.
            </p>
          </div>
          <label className="button">
            {busy ? 'Importing…' : 'Import ZIP'}
            <input
              ref={fileRef}
              type="file"
              accept=".zip,application/zip"
              onChange={(e) => importZip(e.target.files?.[0])}
              disabled={busy}
            />
          </label>
        </div>

        <div
          className={`overlay-drop ${dragging ? 'active' : ''}`}
          onDragOver={(e) => { e.preventDefault(); setDragging(true); }}
          onDragLeave={() => setDragging(false)}
          onDrop={onDrop}
          onClick={() => fileRef.current?.click()}
        >
          <strong>Drop your overlay ZIP here</strong>
          <span className="muted small">neon-strike-1.0.0.zip · ticker + graphics · 1920×1080 transparent</span>
        </div>
      </div>

      <div className="overlay-layout">
        <div className="card overlay-list-card">
          <div className="overlay-list-head">
            <h3>Imported overlays</h3>
            <button onClick={load} disabled={busy}>Refresh</button>
          </div>
          {overlays.map((pkg) => {
            const count = pkg.manifest?.graphics?.length ?? 0;
            return (
              <button
                key={pkg.id}
                className={`overlay-list-item ${pkg.id === selectedId ? 'active' : ''}`}
                onClick={() => setSelectedId(pkg.id)}
              >
                <span>
                  <strong>{pkg.name}</strong>
                  <small className="muted">{pkg.slug} · {count} graphics</small>
                </span>
                <span className={`badge ${pkg.status}`}>{pkg.status}</span>
              </button>
            );
          })}
          {!busy && overlays.length === 0 && (
            <p className="muted small">No overlays imported yet. Drop the Neon Strike ZIP above.</p>
          )}
        </div>

        <div className="card overlay-main">
          {!selected && <p className="muted">Import or select an overlay to see its graphics.</p>}
          {selected && (
            <>
              <div className="overlay-main-head">
                <div>
                  <h3>{selected.name}</h3>
                  <p className="muted small">
                    {selected.description || 'Imported overlay'} · v{selected.version} · {graphics.length} graphics
                  </p>
                </div>
                <div className="overlay-main-actions">
                  <button className="danger" onClick={() => remove(selected)}>Delete</button>
                </div>
              </div>

              <div className="overlay-controls">
                <label>
                  <span>Graphic</span>
                  <select value={graphicKey} onChange={(e) => setGraphicKey(e.target.value)}>
                    {graphics.map((g) => (
                      <option key={g.key} value={g.key}>{g.name || g.key}</option>
                    ))}
                  </select>
                </label>
                <label>
                  <span>Match</span>
                  <select value={matchId} onChange={(e) => setMatchId(e.target.value)}>
                    <option value="">Static preview</option>
                    {matches.map((m) => (
                      <option key={m.matchId || m.id} value={m.matchId || m.id}>
                        {m.teamA?.shortName || m.teamA?.name || 'Team A'} v {m.teamB?.shortName || m.teamB?.name || 'Team B'} · {m.status}
                      </option>
                    ))}
                  </select>
                </label>
                <button onClick={() => setTick((t) => t + 1)}>Reload preview</button>
                <button className="primary" onClick={() => setLarge(true)} disabled={!previewUrl}>Open large</button>
              </div>

              <div className="overlay-url-row">
                <input readOnly value={previewUrl} />
                <button className="primary" onClick={() => copy(previewUrl)}>Copy OBS URL</button>
              </div>

              <div className="overlay-preview" ref={previewRef}>
                {previewUrl ? (
                  <iframe
                    key={previewUrl}
                    title="Overlay preview"
                    src={previewUrl}
                    style={{
                      width: 1920,
                      height: 1080,
                      border: 0,
                      transform: `scale(${scale})`,
                      transformOrigin: 'top left',
                    }}
                  />
                ) : (
                  <p className="muted small">Choose a graphic.</p>
                )}
              </div>

              <div className="overlay-graphic-grid">
                {graphics.map((g) => (
                  <button
                    key={g.key}
                    className={`overlay-graphic-chip ${g.key === graphicKey ? 'active' : ''}`}
                    onClick={() => setGraphicKey(g.key)}
                  >
                    <span>{g.name || g.key}</span>
                    <small>{g.key === 'ticker' ? 'TICKER · /api/tickers' : g.key}</small>
                  </button>
                ))}
              </div>

              <p className="muted small">
                OBS: Browser source · 1920×1080 · transparent · paste the copied URL.
                Use the <strong>Ticker</strong> graphic for the scrolling Neon Strike strip; its lines come from the Tickers tab.
              </p>
              {selected.updatedAt && <p className="muted small">Updated {fmtDate(selected.updatedAt)}</p>}
            </>
          )}
        </div>
      </div>

      {large && previewUrl && (
        <div className="v-modal" onClick={() => setLarge(false)}>
          <div className="v-preview" onClick={(e) => e.stopPropagation()}>
            <div className="v-preview-head">
              <strong>{graphics.find((g) => g.key === graphicKey)?.name || graphicKey}</strong>
              <button onClick={() => setLarge(false)}>Close</button>
            </div>
            <div style={{ width: 1120, height: 630, overflow: 'hidden', background: '#060807', borderRadius: 10 }}>
              <iframe
                title="Large overlay preview"
                src={previewUrl}
                style={{ width: 1920, height: 1080, border: 0, transform: 'scale(0.5833)', transformOrigin: 'top left' }}
              />
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
