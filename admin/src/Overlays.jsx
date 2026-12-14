import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { api, fmtDate } from './api.js';
import { Icon } from './icons.jsx';

function urlFor(base, pkg, key, matchId, tick, play = true) {
  if (!pkg || !key) return '';
  const query = new URLSearchParams();
  if (matchId) query.set('match', matchId);
  query.set('v', String(tick));
  if (!play) {
    query.set('play', '0');
    query.set('preview', '1');
  }
  return `${base}/output/package/${encodeURIComponent(pkg.slug)}/${encodeURIComponent(key)}?${query.toString()}`;
}

const DEFAULT_SETUP = {
  match: '',
  ticker: true,
  pos: 'above',
  bug: true,
  theme: 'dark',
  speed: 90,
  scale: 1,
  accent: '#cf4324',
  preview: false,
  packageSlug: '',
  graphicKey: '',
};

const FIELD_PLAYERS = [
  { x: 690, y: 560 },
  { x: 735, y: 545 },
  { x: 900, y: 545 },
  { x: 945, y: 560 },
  { x: 795, y: 690 },
  { x: 850, y: 700 },
  { x: 520, y: 640 },
  { x: 1080, y: 640 },
  { x: 400, y: 700 },
  { x: 1200, y: 700 },
];

function FieldBackdrop() {
  return (
    <div className="field-backdrop" aria-hidden="true">
      <svg viewBox="0 0 1600 900" preserveAspectRatio="xMidYMid slice">
        <defs>
          <linearGradient id="fb-sky" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor="#0a2240" />
            <stop offset="55%" stopColor="#123a5c" />
            <stop offset="100%" stopColor="#1c5c33" />
          </linearGradient>
          <linearGradient id="fb-grass" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor="#2f8a3c" />
            <stop offset="100%" stopColor="#14522a" />
          </linearGradient>
          <radialGradient id="fb-glow" cx="50%" cy="40%" r="60%">
            <stop offset="0%" stopColor="#ffffff" stopOpacity="0.16" />
            <stop offset="100%" stopColor="#ffffff" stopOpacity="0" />
          </radialGradient>
        </defs>
        <rect width="1600" height="900" fill="url(#fb-sky)" />
        <ellipse cx="800" cy="640" rx="900" ry="380" fill="url(#fb-grass)" />
        <ellipse
          cx="800"
          cy="640"
          rx="780"
          ry="320"
          fill="none"
          stroke="#eaffea"
          strokeOpacity="0.28"
          strokeWidth="5"
        />
        <ellipse cx="800" cy="640" rx="430" ry="180" fill="#1d6a33" opacity="0.55" />
        <rect x="640" y="500" width="320" height="220" rx="8" fill="#c9a86a" />
        <rect
          x="640"
          y="500"
          width="320"
          height="220"
          rx="8"
          fill="none"
          stroke="#ffffff"
          strokeOpacity="0.35"
          strokeWidth="3"
        />
        <line x1="660" y1="610" x2="940" y2="610" stroke="#ffffff" strokeOpacity="0.6" strokeWidth="3" />
        {FIELD_PLAYERS.map((p, i) => (
          <g key={i} transform={`translate(${p.x} ${p.y})`}>
            <ellipse cx="0" cy="16" rx="12" ry="4" fill="#000000" opacity="0.25" />
            <circle cx="0" cy="-12" r="7" fill="#e9eef5" />
            <rect x="-7" y="-5" width="14" height="20" rx="5" fill="#e9eef5" opacity="0.92" />
            <rect x="-8" y="14" width="5" height="12" rx="2" fill="#c7d0da" />
            <rect x="3" y="14" width="5" height="12" rx="2" fill="#c7d0da" />
          </g>
        ))}
        <rect width="1600" height="900" fill="url(#fb-glow)" />
      </svg>
    </div>
  );
}

export default function Overlays({ base, notify, mode, onModeChange }) {
  const setMode = onModeChange;
  const [overlays, setOverlays] = useState([]);
  const [matches, setMatches] = useState([]);
  const [selectedId, setSelectedId] = useState('');
  const [graphicKey, setGraphicKey] = useState('');
  const [matchId, setMatchId] = useState('');
  const [tick, setTick] = useState(0);
  const [busy, setBusy] = useState(false);
  const [replayBusy, setReplayBusy] = useState(false);
  const [dragging, setDragging] = useState(false);
  const [scale, setScale] = useState(0.25);
  const [large, setLarge] = useState(false);
  const [largeScale, setLargeScale] = useState(0.58);
  const [setup, setSetup] = useState(DEFAULT_SETUP);
  const [builtinScale, setBuiltinScale] = useState(0.5);
  const [builtinTick, setBuiltinTick] = useState(0);
  const [importProgress, setImportProgress] = useState(null);
  const previewRef = useRef(null);
  const previewFrameRef = useRef(null);
  const largeFrameRef = useRef(null);
  const largeRef = useRef(null);
  const builtinRef = useRef(null);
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
      } catch {
        // Retry below.
      }
    };
    loadMatches();
    const timer = setInterval(loadMatches, 5000);
    return () => { cancelled = true; clearInterval(timer); };
  }, [base]);

  useLayoutEffect(() => {
    const el = previewRef.current;
    if (!el) return;
    const measure = () => setScale(Math.max(0.05, el.clientWidth / 1920));
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  }, [selectedId, mode]);

  useLayoutEffect(() => {
    if (!large) return;
    const el = largeRef.current;
    if (!el) return;
    const measure = () => setLargeScale(Math.max(0.05, el.clientWidth / 1920));
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  }, [large]);

  useLayoutEffect(() => {
    if (mode !== 'builtin') return;
    const el = builtinRef.current;
    if (!el) return;
    const measure = () => setBuiltinScale(Math.max(0.05, Math.min(1, el.clientWidth / 1920)));
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  }, [mode]);

  const mergedGraphics = useMemo(() => {
    const pkg = overlays.find((item) => item.slug === setup.packageSlug);
    const list = Array.isArray(pkg?.manifest?.graphics) ? pkg.manifest.graphics : [];
    return list;
  }, [overlays, setup.packageSlug]);

  const selected = overlays.find((item) => item.id === selectedId) || null;
  const hasReplaySequence = Array.isArray(selected?.manifest?.graphics)
    && selected.manifest.graphics.some((graphic) => graphic && graphic.key === 'replay-in');
  const graphics = useMemo(() => {
    const list = Array.isArray(selected?.manifest?.graphics) ? selected.manifest.graphics : [];
    const rank = (g) => {
      if (/scoreboard/i.test(`${g.key || ''} ${g.name || ''}`)) return 0;
      if (g.behavior === 'persistent') return 1;
      if (g.key === 'ticker') return 3;
      return 2;
    };
    return [...list].sort((a, b) => rank(a) - rank(b));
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

  const patchSetup = (key, value) => setSetup((prev) => ({ ...prev, [key]: value }));

  const setupUrl = useCallback((fit, graphicOverride) => {
    const merged = setup.packageSlug
      ? overlays.find((pkg) => pkg.slug === setup.packageSlug) || null
      : null;
    if (merged) {
      const query = new URLSearchParams();
      if (setup.match) query.set('match', setup.match);
      const key = graphicOverride ?? setup.graphicKey;
      if (key && fit) {
        query.set('v', String(builtinTick));
        query.set('preview', '1');
        return `${base}/output/package/${merged.slug}/${key}?${query.toString()}`;
      }
      if (key) {
        const persistent = (merged.manifest?.graphics || []).find(
          (g) => g.behavior === 'persistent' && g.key !== 'ticker',
        );
        const control = new URLSearchParams();
        if (setup.match) control.set('match', setup.match);
        control.set('slug', merged.slug);
        control.set('base', persistent?.key || 'scoreboard');
        return `${base}/overlay/controller.html?${control.toString()}`;
      }
      if (!setup.ticker) query.set('ticker', '0');
      if (setup.preview) query.set('preview', '1');
      if (fit) query.set('preview', '1');
      query.set('slug', merged.slug);
      query.set('base', 'scoreboard');
      return `${base}/overlay/controller.html?${query.toString()}`;
    }
    const query = new URLSearchParams();
    if (setup.match) query.set('match', setup.match);
    if (!setup.ticker) query.set('ticker', '0');
    if (!setup.bug) query.set('bug', '0');
    if (setup.pos === 'top') query.set('tickerPos', 'top');
    if (setup.theme === 'light') query.set('theme', 'light');
    if (Number(setup.speed) !== 90) query.set('speed', String(setup.speed));
    const scaleValue = fit ? builtinScale : Number(setup.scale);
    if (scaleValue !== 1) query.set('scale', String(Number(scaleValue.toFixed(3))));
    if (setup.accent && setup.accent.toLowerCase() !== '#cf4324') {
      query.set('accent', setup.accent.replace('#', ''));
    }
    if (setup.preview) query.set('preview', '1');
    if (fit) query.set('preview', '1');
    const qs = query.toString();
    return `${base}/overlay/${qs ? `?${qs}` : ''}`;
  }, [base, setup, builtinScale, overlays, builtinTick]);

  const builtinPreview = useMemo(() => {
    const merged = setup.packageSlug
      ? overlays.find((pkg) => pkg.slug === setup.packageSlug) || null
      : null;
    const firstKey = merged?.manifest?.graphics?.[0]?.key || '';
    const overrideKey = setup.graphicKey ? firstKey : '';
    const url = new URL(setupUrl(true, overrideKey));
    url.searchParams.set('v', String(builtinTick));
    if (merged && setup.graphicKey && firstKey) url.searchParams.set('play', '0');
    return url.toString();
  }, [setupUrl, builtinTick, setup.packageSlug, overlays]);

  const builtinFrameRef = useRef(null);
  const postBuiltin = useCallback(() => {
    if (!setup.graphicKey) return;
    const frame = builtinFrameRef.current;
    try {
      frame?.contentWindow?.postMessage({ type: 'cms:show', graphic: setup.graphicKey }, '*');
      frame?.contentWindow?.postMessage({ type: 'cms:still', graphic: setup.graphicKey }, '*');
    } catch {
      /* iframe not ready yet; onLoad retries */
    }
  }, [setup.graphicKey]);

  useEffect(() => {
    postBuiltin();
  }, [postBuiltin, builtinPreview]);

  const persistentKey = graphics.find((g) => g.behavior === 'persistent' && g.key !== 'ticker')?.key || 'scoreboard';
  const outputUrl = selected
    ? matchId
      ? `${base}/${encodeURIComponent(selected.slug)}/${encodeURIComponent(matchId)}`
      : `${base}/overlay/controller.html?${new URLSearchParams({
        slug: selected.slug,
        base: persistentKey,
      }).toString()}`
    : '';
  const firstGraphicKey = selected?.manifest?.graphics?.[0]?.key || graphicKey;
  const previewUrl = urlFor(base, selected, firstGraphicKey, matchId, tick, false);

  const postStill = useCallback(() => {
    const show = { type: 'cms:show', graphic: graphicKey };
    const still = { type: 'cms:still', graphic: graphicKey };
    [previewFrameRef.current, largeFrameRef.current].forEach((frame) => {
      try {
        // Old packages only understand cms:show; new packages then hold the
        // finished frame instead of replaying the entrance on every click.
        frame?.contentWindow?.postMessage(show, '*');
        frame?.contentWindow?.postMessage(still, '*');
      } catch {
        /* iframe not ready yet; onLoad retries */
      }
    });
  }, [graphicKey]);

  useEffect(() => {
    postStill();
  }, [postStill, previewUrl]);

  const importZip = async (file) => {
    if (!file) return;
    if (!/\.zip$/i.test(file.name)) {
      notify('Choose a .zip overlay file');
      return;
    }
    setBusy(true);
    setImportProgress({ label: 'Reading ZIP', percent: 6 });
    try {
      const dataUrl = await new Promise((resolve, reject) => {
        const reader = new FileReader();
        reader.onprogress = (event) => {
          if (!event.lengthComputable) return;
          const pct = 6 + Math.round((event.loaded / event.total) * 26);
          setImportProgress({
            label: 'Reading ZIP',
            percent: Math.min(32, pct),
          });
        };
        reader.onload = () => resolve(String(reader.result));
        reader.onerror = () => reject(new Error('Could not read ZIP'));
        reader.readAsDataURL(file);
      });
      setImportProgress({ label: 'Uploading to the server', percent: 55 });
      const pkg = await api(base, '/admin/overlays/import', {
        method: 'POST',
        body: JSON.stringify({ filename: file.name, dataUrl }),
      });
      setImportProgress({ label: 'Extracting graphics', percent: 88 });
      notify(`${pkg.name} imported`);
      const rows = await api(base, '/admin/overlays');
      setOverlays(rows || []);
      setSelectedId(pkg.id);
      setTick((t) => t + 1);
      const list = Array.isArray(pkg.manifest?.graphics) ? pkg.manifest.graphics : [];
      const preferred =
        list.find((g) => /scoreboard/i.test(`${g.key || ''} ${g.name || ''}`)) ||
        list.find((g) => g.behavior === 'persistent') ||
        list.find((g) => g.key === 'ticker') ||
        list[0];
      setGraphicKey(preferred?.key || '');
      if (fileRef.current) fileRef.current.value = '';
      setImportProgress({ label: 'Done', percent: 100 });
      setTimeout(() => setImportProgress(null), 1400);
    } catch (err) {
      setImportProgress(null);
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

  const sendReplay = async () => {
    if (!matchId) {
      notify('Pick a match before sending replay');
      return;
    }
    setReplayBusy(true);
    try {
      await api(base, `/matches/${matchId}/graphic`, {
        method: 'POST',
        body: JSON.stringify({ graphic: 'replay', transient: true, hold: false, duration: 5000 }),
      });
      notify('Replay sequence sent', 'Replay IN, overlay and return to live run on the graphics package.');
    } catch (err) {
      notify(err.message);
    } finally {
      setReplayBusy(false);
    }
  };

  const sendReplayStage = async (graphic) => {
    if (!matchId) {
      notify('Pick a match before cueing replay');
      return;
    }
    setReplayBusy(true);
    try {
      const hold = graphic === 'replay-overlay';
      await api(base, `/matches/${matchId}/graphic`, {
        method: 'POST',
        body: JSON.stringify({
          graphic,
          transient: !hold,
          hold,
          duration: hold ? 6500 : graphic === 'replay-in' ? 3200 : 2600,
        }),
      });
      notify(
        graphic === 'replay-in'
          ? 'Replay IN cued'
          : graphic === 'replay-overlay'
            ? 'Replay overlay is live'
            : 'Replay OUT cued',
        graphic === 'replay-overlay'
          ? 'The overlay holds until you cue Replay OUT.'
          : 'The graphics package runs its transition and cut point.',
      );
    } catch (err) {
      notify(err.message);
    } finally {
      setReplayBusy(false);
    }
  };

  return (
    <div className="stack">
      <div className="segmented" role="tablist" aria-label="Overlay source">
        <button
          role="tab"
          aria-selected={mode === 'imported'}
          className={mode === 'imported' ? 'active' : ''}
          onClick={() => setMode('imported')}
        >
          Imported packages
        </button>
        <button
          role="tab"
          aria-selected={mode === 'builtin'}
          className={mode === 'builtin' ? 'active' : ''}
          onClick={() => setMode('builtin')}
        >
          Built-in scorebar
        </button>
      </div>

      {mode === 'imported' && (
        <>
          <section className="panel">
            <div className="panel-head">
              <div>
                <h2 className="panel-title">Overlay importer</h2>
                <p className="panel-sub">Upload an OBS overlay ZIP. Neon Strike, Cricket Motion Studio exports and plain HTML/CSS/JS packages are supported.</p>
              </div>
              <div className="panel-actions">
                <label className="button">
                  <Icon name="upload" />
                  {importProgress ? 'Importing…' : 'Import ZIP'}
                  <input
                    ref={fileRef}
                    type="file"
                    accept=".zip,application/zip"
                    onChange={(e) => importZip(e.target.files?.[0])}
                    disabled={busy}
                  />
                </label>
              </div>
            </div>
            <div className="panel-body">
              {!importProgress && (
              <div
                className={`dropzone${dragging ? ' active' : ''}`}
                onDragOver={(e) => { e.preventDefault(); setDragging(true); }}
                onDragLeave={() => setDragging(false)}
                onDrop={onDrop}
                onClick={() => fileRef.current?.click()}
                role="button"
                tabIndex={0}
                onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') fileRef.current?.click(); }}
              >
                <span className="drop-icon"><Icon name="upload" size={20} /></span>
                <strong>Drop your overlay ZIP here</strong>
                <span className="muted small">neon-strike-1.0.0.zip · ticker + graphics · 1920×1080 transparent</span>
              </div>
              )}
              {importProgress && (
                <div
                  className={`import-progress${importProgress.percent >= 75 && importProgress.percent < 100 ? ' pending' : ''}`}
                  role="status"
                  aria-live="polite"
                >
                  <div className="import-progress-top">
                    <span>{importProgress.label}</span>
                    <span>{importProgress.percent}%</span>
                  </div>
                  <div className="import-progress-track">
                    <span style={{ width: `${importProgress.percent}%` }} />
                  </div>
                </div>
              )}
            </div>
          </section>

          <div className="overlay-layout">
            <section className="panel">
              <div className="overlay-list-head">
                <h3>Imported overlays</h3>
                <button className="btn btn-sm btn-icon" onClick={load} disabled={busy} title="Refresh overlays">
                  <Icon name="refresh" />
                  <span className="sr-only">Refresh</span>
                </button>
              </div>
              {overlays.map((pkg) => {
                const count = pkg.manifest?.graphics?.length ?? 0;
                return (
                  <button
                    key={pkg.id}
                    className={`overlay-list-item${pkg.id === selectedId ? ' active' : ''}`}
                    onClick={() => setSelectedId(pkg.id)}
                  >
                    <span>
                      <strong>{pkg.name}</strong>
                      <small>{pkg.slug} · {count} graphics</small>
                    </span>
                    <span className={`badge ${pkg.status}`}>{pkg.status}</span>
                  </button>
                );
              })}
              {!busy && overlays.length === 0 && (
                <div className="empty">
                  <span className="empty-icon"><Icon name="overlays" size={16} /></span>
                  <strong>No overlays imported</strong>
                  <p>Drop the Neon Strike ZIP above to get a ticker and graphics on air.</p>
                </div>
              )}
            </section>

            <section className="panel overlay-main">
              {!selected && (
                <div className="empty">
                  <span className="empty-icon"><Icon name="overlays" size={16} /></span>
                  <strong>Nothing selected</strong>
                  <p>Import or pick an overlay on the left to preview its graphics and copy the OBS URL.</p>
                </div>
              )}
              {selected && (
                <>
                  <div className="overlay-main-head">
                    <div>
                      <h3>{selected.name}</h3>
                      <p className="muted small">
                        {selected.description || 'Imported overlay'} · v{selected.version} · {graphics.length} graphics
                      </p>
                    </div>
                    <div className="panel-actions">
                      <button className="btn btn-sm btn-danger" onClick={() => remove(selected)}>
                        <Icon name="trash" />
                        Delete
                      </button>
                    </div>
                  </div>

                  <div className="overlay-controls">
                    <label className="field">
                      <span className="field-label">Graphic</span>
                      <select value={graphicKey} onChange={(e) => setGraphicKey(e.target.value)}>
                        {graphics.map((g) => (
                          <option key={g.key} value={g.key}>{g.name || g.key}</option>
                        ))}
                      </select>
                    </label>
                    <label className="field">
                      <span className="field-label">Match</span>
                      <select value={matchId} onChange={(e) => setMatchId(e.target.value)}>
                        <option value="">Static preview</option>
                        {matches.map((m) => (
                          <option key={m.matchId || m.id} value={m.matchId || m.id}>
                            {m.teamA?.shortName || m.teamA?.name || 'Team A'} v {m.teamB?.shortName || m.teamB?.name || 'Team B'} · {m.status}
                          </option>
                        ))}
                      </select>
                    </label>
                    <button className="btn" onClick={() => setTick((t) => t + 1)}>
                      <Icon name="refresh" />
                      Reload preview
                    </button>
                    <button className="btn" onClick={() => void sendReplay()} disabled={!matchId || replayBusy}>
                      <Icon name="play" />
                      Replay
                    </button>
                    {hasReplaySequence && (
                      <>
                        <button className="btn" onClick={() => void sendReplayStage('replay-in')} disabled={!matchId || replayBusy} title="Run the Replay IN stinger">
                          Replay IN
                        </button>
                        <button className="btn" onClick={() => void sendReplayStage('replay-overlay')} disabled={!matchId || replayBusy} title="Show the transparent replay overlay">
                          Overlay
                        </button>
                        <button className="btn" onClick={() => void sendReplayStage('replay-out')} disabled={!matchId || replayBusy} title="Return to the live camera">
                          Replay OUT
                        </button>
                      </>
                    )}
                    <button className="btn btn-primary" onClick={() => setLarge(true)} disabled={!previewUrl}>
                      <Icon name="external" />
                      Open large
                    </button>
                  </div>

                  <div className="overlay-url-row">
                    <input readOnly value={outputUrl} aria-label="OBS browser source URL" />
                    <button className="btn btn-primary" onClick={() => copy(outputUrl)}>
                      <Icon name="copy" />
                      Copy OBS URL
                    </button>
                  </div>

                  <div className="overlay-preview" ref={previewRef}>
                    <FieldBackdrop />
                    {previewUrl ? (
                      <iframe
                        key={previewUrl}
                        ref={previewFrameRef}
                        onLoad={postStill}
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
                      <p className="muted small" style={{ padding: 14 }}>Choose a graphic.</p>
                    )}
                  </div>

                  <div className="overlay-graphic-grid">
                    {graphics.map((g) => (
                      <button
                        key={g.key}
                        className={`graphic-chip${g.key === graphicKey ? ' active' : ''}`}
                        onClick={() => setGraphicKey(g.key)}
                      >
                        <span>{g.name || g.key}</span>
                        <small>{g.key === 'ticker' ? 'TICKER · /api/tickers' : g.key}</small>
                      </button>
                    ))}
                  </div>

                  <p className="overlay-note">
                    OBS: Browser source · 1920×1080 · transparent · paste the copied URL.
                    Use the <strong>Ticker</strong> graphic for the scrolling Neon Strike strip; its lines come from the Tickers tab.
                  </p>
                  {selected.updatedAt && <p className="overlay-note">Updated {fmtDate(selected.updatedAt)}</p>}
                </>
              )}
            </section>
          </div>
        </>
      )}

      {mode === 'builtin' && (
        <>
          <div className="setup-layout">
            <div className="stack">
              <section className="panel">
                <div className="panel-head">
                  <div>
                    <h2 className="panel-title">Scorebar setup</h2>
                    <p className="panel-sub">Configure the built-in scorebar and ticker, then copy the URL.</p>
                  </div>
                </div>
                <div className="panel-body">
                  <label className="field">
                    <span className="field-label">Match</span>
                    <select value={setup.match} onChange={(e) => patchSetup('match', e.target.value)}>
                      <option value="">Auto — most recently scored</option>
                      {matches.map((m) => (
                        <option key={m.matchId || m.id} value={m.matchId || m.id}>
                          {m.teamA?.shortName || m.teamA?.name || 'Team A'} v {m.teamB?.shortName || m.teamB?.name || 'Team B'}
                          {m.score ? ` ${m.score.runs}/${m.score.wickets} (${m.score.overs})` : ''}
                        </option>
                      ))}
                    </select>
                  </label>
                  <p className="hint" style={{ marginTop: 6 }}>Leave Auto to follow whichever match is being scored, or pin this overlay to one fixture.</p>

                  <div className="control-list" style={{ marginTop: 10 }}>
                    <div className="control-row">
                      <span>Imported overlay</span>
                      <select
                        value={setup.packageSlug}
                        onChange={(e) => {
                          patchSetup('packageSlug', e.target.value);
                          patchSetup('graphicKey', '');
                        }}
                        aria-label="Merge imported overlay"
                      >
                        <option value="">None — built-in theme</option>
                        {overlays.map((pkg) => (
                          <option key={pkg.id} value={pkg.slug}>{pkg.name}</option>
                        ))}
                      </select>
                    </div>
                    {setup.packageSlug && (
                      <div className="control-row">
                        <span>Template</span>
                        <select
                          value={setup.graphicKey}
                          onChange={(e) => patchSetup('graphicKey', e.target.value)}
                          aria-label="Overlay template"
                        >
                          <option value="">Merged scorebar + ticker</option>
                          {mergedGraphics.map((g) => (
                            <option key={g.key} value={g.key}>{g.name || g.key}</option>
                          ))}
                        </select>
                      </div>
                    )}
                  </div>
                </div>
                <div className="panel-foot setup-url">
                  <input readOnly value={setupUrl(false)} aria-label="Built-in overlay URL" />
                  <button className="btn btn-sm btn-icon" onClick={() => setBuiltinTick((t) => t + 1)} title="Reload preview">
                    <Icon name="refresh" />
                    <span className="sr-only">Reload preview</span>
                  </button>
                  <button className="btn btn-sm btn-primary" onClick={() => copy(setupUrl(false))}>
                    <Icon name="copy" />
                    Copy URL
                  </button>
                </div>
              </section>

            </div>

            <div className="stack">
              <section className="panel">
                <div className="panel-head">
                  <div>
                    <h2 className="panel-title">Preview</h2>
                    <p className="panel-sub">Live data from the selected match; transparent in OBS.</p>
                  </div>
                  <div className="panel-actions">
                    <span className="badge setup">16:9</span>
                    <span className="badge setup">alpha</span>
                  </div>
                </div>
                <div className="panel-body tight">
                  <div className="overlay-preview builtin-preview" ref={builtinRef}>
                    <FieldBackdrop />
                    <iframe
                      key={builtinPreview}
                      ref={builtinFrameRef}
                      onLoad={postBuiltin}
                      title="Built-in scorebar preview"
                      src={builtinPreview}
                      style={{ width: '100%', height: '100%', border: 0 }}
                    />
                  </div>
                </div>
                <div className="panel-foot">
                  <span className="signal-dot" />
                  <span>
                    {setup.preview
                      ? 'Preview data on — the overlay shows sample values.'
                      : 'Live data — the overlay follows the match being scored.'}
                  </span>
                </div>
              </section>

            </div>
          </div>
        </>
      )}

      {large && previewUrl && (
        <div className="modal-backdrop" onClick={() => setLarge(false)}>
          <div className="modal" role="dialog" aria-modal="true" aria-label="Large overlay preview" onClick={(e) => e.stopPropagation()}>
            <div className="modal-head">
              <strong>{graphics.find((g) => g.key === graphicKey)?.name || graphicKey}</strong>
              <button className="btn btn-sm" onClick={() => setLarge(false)}>
                <Icon name="close" />
                Close
              </button>
            </div>
            <div className="modal-stage" ref={largeRef}>
              <iframe
                title="Large overlay preview"
                ref={largeFrameRef}
                onLoad={postStill}
                src={previewUrl}
                style={{
                  width: 1920,
                  height: 1080,
                  border: 0,
                  transform: `scale(${largeScale})`,
                  transformOrigin: 'top left',
                }}
              />
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
