import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { api, fmtDate } from './api.js';
import VectorThemeEditor from './VectorThemeEditor.jsx';

const SAMPLE = {
  match: { venue: 'Oval Maidan', overs: 20, status: 'live' },
  teamA: { id: 'a', name: 'Riverside XI', shortName: 'RXI', color: '#2f81f7' },
  teamB: { id: 'b', name: 'Green Park CC', shortName: 'GPC', color: '#1f6feb' },
  battingTeam: { name: 'Riverside XI', shortName: 'RXI' },
  bowlingTeam: { name: 'Green Park CC', shortName: 'GPC' },
  score: { runs: 87, wickets: 2, overs: '9.3', runRate: 9.16, legalBalls: 57 },
  target: 148, need: 61, ballsLeft: 63, rrr: 5.81,
  batter1: { name: 'Arjun Mehta', runs: 42, balls: 24, fours: 4, sixes: 2 },
  batter2: { name: 'Kabir Shah', runs: 27, balls: 19, fours: 3, sixes: 1 },
  bowler: { name: 'Vikram Singh', overs: '2.3', runs: 18, wickets: 1, economy: 7.2 },
  partnership: { runs: 52, balls: 31 },
  overBalls: '1 4 0 6 2 1',
  tickerText: 'RXI 87/2 (9.3) · Arjun Mehta 42*',
  extras: { total: 7, detail: '4 wides, 2 byes, 1 leg bye' },
  battingCardHtml: '<table class="tr-table"><thead><tr><th>Batter</th><th>R</th><th>B</th><th>4s</th><th>6s</th><th>SR</th></tr></thead><tbody><tr><td><b>Arjun Mehta</b><div class="tr-muted">not out</div></td><td>42</td><td>24</td><td>4</td><td>2</td><td>175.0</td></tr><tr><td><b>Kabir Shah</b><div class="tr-muted">caught</div></td><td>27</td><td>19</td><td>3</td><td>1</td><td>142.1</td></tr></tbody></table>',
  bowlingCardHtml: '<table class="tr-table"><thead><tr><th>Bowler</th><th>O</th><th>R</th><th>W</th><th>Econ</th></tr></thead><tbody><tr><td><b>Vikram Singh</b></td><td>2.3</td><td>18</td><td>1</td><td>7.20</td></tr></tbody></table>',
  fallOfWicketsHtml: '<span><b>34-1</b> Kabir Shah (4.1)</span> <span><b>61-2</b> Dev Patel (6.4)</span>',
  squadA: ['Arjun Mehta', 'Kabir Shah', 'Dev Patel', 'Rohan Iyer', 'Sameer Rao', 'Nikhil Desai'],
  squadB: ['Aditya Nair', 'Vikram Singh', 'Imran Khan', 'Yash Joshi', 'Manav Gupta', 'Rahul Verma'],
  squadAHtml: '<div>Arjun Mehta</div><div>Kabir Shah</div><div>Dev Patel</div>',
  squadBHtml: '<div>Aditya Nair</div><div>Vikram Singh</div><div>Imran Khan</div>',
  squadACount: 6, squadBCount: 6,
  toss: 'Riverside XI won the toss and chose to bat',
  resultText: 'Riverside XI won by 26 runs',
  focus: { name: 'Arjun Mehta', teamName: 'Riverside XI', role: 'Batter', runs: 42, balls: 24, strikeRate: '175.0', fours: 4, sixes: 2, out: 'not out', overs: '0.0', wickets: 0, economy: '0.00' },
  focusTeam: { name: 'Riverside XI', shortName: 'RXI', players: 6, playersHtml: '<div>Arjun Mehta</div><div>Kabir Shah</div>' },
  oversRuns: [{ over: 1, runs: 8, wickets: 0 }, { over: 2, runs: 11, wickets: 0 }, { over: 3, runs: 6, wickets: 1 }, { over: 4, runs: 14, wickets: 0 }, { over: 5, runs: 9, wickets: 0 }, { over: 6, runs: 12, wickets: 0 }, { over: 7, runs: 7, wickets: 1 }, { over: 8, runs: 13, wickets: 0 }, { over: 9, runs: 7, wickets: 0 }],
};

const TYPE_LIST = ['scorebar', 'ticker', 'team_page', 'player_detail', 'team_detail', 'playing_xi', 'scorecard', 'batting_stats', 'bowling_stats', 'partnership', 'fall_of_wickets', 'match_summary', 'toss', 'match_result', 'wagon_wheel', 'manhattan', 'worm', 'custom'];

const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const get = (obj, path) => String(path).split('.').reduce((a, k) => (a == null ? undefined : a[k]), obj);
const fmt = (v) => (v == null ? '' : typeof v === 'number' ? (Number.isInteger(v) ? String(v) : v.toFixed(2)) : Array.isArray(v) ? v.join(', ') : typeof v === 'object' ? '' : String(v));
const resolve = (html, ctx = SAMPLE) =>
  String(html || '')
    .replace(/\{\{\{([\w.]+)\}\}\}/g, (_, p) => fmt(get(ctx, p)))
    .replace(/\{\{([\w.]+)\}\}/g, (_, p) => esc(fmt(get(ctx, p))));

const uid = () => `c${Date.now().toString(36)}${Math.random().toString(36).slice(2, 5)}`;

function ChartPreview({ type }) {
  const series = SAMPLE.oversRuns;
  const max = Math.max(...series.map((s) => s.runs), 1);
  if (type === 'manhattan') {
    return (
      <div style={{ display: 'flex', alignItems: 'flex-end', gap: 8, height: '100%', padding: 10 }}>
        {series.map((s) => (
          <div key={s.over} style={{ flex: 1, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 4 }}>
            <div style={{ width: '100%', height: `${(s.runs / max) * 70}%`, background: 'var(--tr-primary)', borderRadius: 4 }} />
            <span style={{ fontSize: 10, opacity: 0.7 }}>{s.over}</span>
          </div>
        ))}
      </div>
    );
  }
  if (type === 'worm') {
    const total = series.reduce((n, s) => n + s.runs, 0);
    let acc = 0;
    const pts = series.map((s, i) => {
      acc += s.runs;
      return `${(i / (series.length - 1 || 1)) * 100},${100 - (acc / total) * 90}`;
    });
    return (
      <svg viewBox="0 0 100 100" preserveAspectRatio="none" style={{ width: '100%', height: '100%' }}>
        <polyline fill="none" stroke="var(--tr-primary)" strokeWidth="2" points={pts.join(' ')} />
      </svg>
    );
  }
  return <div style={{ display: 'grid', placeItems: 'center', height: '100%', opacity: 0.55 }}>Wagon wheel preview</div>;
}

function ThemeCanvas({ theme, components, selected, onSelect, onMove, onResize, scale }) {
  const width = theme.canvas?.width || 1920;
  const height = theme.canvas?.height || 1080;
  const start = (event, component, mode) => {
    event.stopPropagation();
    onSelect(component.key);
    const info = { key: component.key, mode, sx: event.clientX, sy: event.clientY, x: component.config.x || 0, y: component.config.y || 0, w: component.config.w || 600, h: component.config.h || 200 };
    const move = (ev) => {
      const dx = (ev.clientX - info.sx) / scale;
      const dy = (ev.clientY - info.sy) / scale;
      if (info.mode === 'move') onMove(info.key, info.x + dx, info.y + dy);
      else onResize(info.key, Math.max(80, info.w + dx), Math.max(40, info.h + dy));
    };
    const up = () => {
      window.removeEventListener('pointermove', move);
      window.removeEventListener('pointerup', up);
    };
    window.addEventListener('pointermove', move);
    window.addEventListener('pointerup', up);
  };
  return (
    <div className="theme-canvas-shell" onClick={() => onSelect(null)}>
      <div className="theme-canvas" style={{ width: width * scale, height: height * scale }}>
        <div
          className="theme-canvas-inner"
          style={{
            width,
            height,
            transform: `scale(${scale})`,
            background: theme.canvas?.background || 'transparent',
            '--tr-primary': theme.tokens?.primary,
            '--tr-secondary': theme.tokens?.secondary,
            '--tr-accent': theme.tokens?.accent,
            '--tr-text': theme.tokens?.text,
            '--tr-muted': theme.tokens?.muted,
            '--tr-panel': theme.tokens?.panel,
            '--tr-border': theme.tokens?.border,
            '--tr-radius': `${theme.tokens?.radius ?? 12}px`,
            '--tr-shadow': theme.tokens?.shadow,
            '--tr-font': theme.tokens?.font,
          }}
        >
          {components.map((component) => {
            const cfg = component.config || {};
            const active = selected === component.key;
            return (
              <div
                key={component.key}
                className={`theme-el ${active ? 'active' : ''}`}
                style={{
                  left: cfg.x || 0, top: cfg.y || 0, width: cfg.w || 600, height: cfg.h || 200,
                  zIndex: cfg.z || 10, display: cfg.visible === false && !active ? 'none' : 'block',
                  opacity: cfg.visible === false ? 0.5 : 1,
                  background: cfg.styles?.background || (['team_page', 'player_detail', 'team_detail', 'playing_xi', 'scorecard', 'batting_stats', 'bowling_stats', 'match_summary', 'toss', 'match_result', 'wagon_wheel', 'manhattan', 'worm'].includes(component.type) ? 'rgba(3,8,16,.72)' : 'transparent'),
                  border: cfg.styles?.border || undefined,
                  borderRadius: cfg.styles?.radius ? `${cfg.styles.radius}px` : 0,
                  boxShadow: cfg.styles?.shadow || undefined,
                  fontFamily: 'var(--tr-font)',
                  color: 'var(--tr-text)',
                }}
                onPointerDown={(e) => start(e, component, 'move')}
                onClick={(e) => e.stopPropagation()}
              >
                {['wagon_wheel', 'manhattan', 'worm'].includes(component.type) ? (
                  <div className="tr-card tr-panel" style={{ height: '100%', padding: 18, boxSizing: 'border-box' }}>
                    <div className="tr-kicker">{component.name}</div>
                    <div style={{ height: 'calc(100% - 24px)' }}><ChartPreview type={component.type} /></div>
                  </div>
                ) : (
                  <div dangerouslySetInnerHTML={{ __html: resolve(cfg.html, SAMPLE) }} />
                )}
                {active && <span className="theme-resize" onPointerDown={(e) => start(e, component, 'resize')} />}
              </div>
            );
          })}
        </div>
      </div>
    </div>
  );
}

function Inspector({ component, onChange, onDelete }) {
  const [tab, setTab] = useState('design');
  if (!component) return <aside className="theme-inspector"><p className="muted">Select a component on the canvas.</p></aside>;
  const cfg = component.config || {};
  const set = (patch) => onChange({ ...component, config: { ...cfg, ...patch } });
  const style = (patch) => set({ styles: { ...(cfg.styles || {}), ...patch } });
  return (
    <aside className="theme-inspector">
      <div className="theme-inspector-head">
        <strong>{component.name}</strong>
        <button className="danger" onClick={onDelete}>Delete</button>
      </div>
      <div className="theme-tabs">
        {['design', 'html', 'css', 'js', 'motion'].map((t) => (
          <button key={t} className={tab === t ? 'active' : ''} onClick={() => setTab(t)}>{t}</button>
        ))}
      </div>
      {tab === 'design' && (
        <div className="theme-fields">
          <label>Name<input value={component.name} onChange={(e) => onChange({ ...component, name: e.target.value })} /></label>
          <div className="theme-grid4">
            {['x', 'y', 'w', 'h'].map((k) => (
              <label key={k}>{k.toUpperCase()}<input type="number" value={cfg[k] ?? 0} onChange={(e) => set({ [k]: Number(e.target.value) })} /></label>
            ))}
          </div>
          <div className="theme-grid2">
            <label>Visible<select value={cfg.visible === false ? '0' : '1'} onChange={(e) => set({ visible: e.target.value === '1' })}><option value="1">Yes</option><option value="0">No</option></select></label>
            <label>Layer<input type="number" value={cfg.z ?? 10} onChange={(e) => set({ z: Number(e.target.value) })} /></label>
          </div>
          <label>Background<input value={cfg.styles?.background || ''} placeholder="#0b1424 or linear-gradient(...)" onChange={(e) => style({ background: e.target.value })} /></label>
          <div className="theme-grid2">
            <label>Color<input value={cfg.styles?.color || ''} placeholder="var(--tr-text)" onChange={(e) => style({ color: e.target.value })} /></label>
            <label>Radius<input type="number" value={cfg.styles?.radius ?? ''} onChange={(e) => style({ radius: Number(e.target.value) })} /></label>
          </div>
          <label>Border<input value={cfg.styles?.border || ''} placeholder="1px solid var(--tr-border)" onChange={(e) => style({ border: e.target.value })} /></label>
          <label>Shadow<input value={cfg.styles?.shadow || ''} placeholder="0 20px 50px rgba(0,0,0,.5)" onChange={(e) => style({ shadow: e.target.value })} /></label>
        </div>
      )}
      {tab === 'html' && (
        <div className="theme-fields">
          <p className="muted small">Bindings: <code>{'{{score.runs}}'}</code> escaped, <code>{'{{{battingCardHtml}}}'}</code> raw.</p>
          <textarea className="theme-code" value={cfg.html || ''} onChange={(e) => set({ html: e.target.value })} />
          <div className="theme-binding-list">
            {['score.runs', 'score.wickets', 'score.overs', 'teamA.name', 'teamB.name', 'battingTeam.shortName', 'batter1.name', 'batter1.runs', 'bowler.name', 'partnership.runs', 'target', 'need', 'ballsLeft', 'rrr', 'toss', 'resultText'].map((b) => (
              <button key={b} onClick={() => set({ html: `${cfg.html || ''}{{${b}}}` })}>{b}</button>
            ))}
          </div>
        </div>
      )}
      {tab === 'css' && <div className="theme-fields"><textarea className="theme-code" value={cfg.css || ''} onChange={(e) => set({ css: e.target.value })} /></div>}
      {tab === 'js' && (
        <div className="theme-fields">
          <p className="muted small">Runs only inside a sandboxed iframe. Never executed in the OBS page.</p>
          <textarea className="theme-code" value={cfg.js || ''} onChange={(e) => set({ js: e.target.value })} />
        </div>
      )}
      {tab === 'motion' && (
        <div className="theme-fields">
          <label>In<select value={cfg.animation?.in || 'fade-up'} onChange={(e) => set({ animation: { ...(cfg.animation || {}), in: e.target.value } })}><option>fade-up</option><option>fade-out</option><option>slide-in</option><option>zoom-in</option><option>wipe</option><option>none</option></select></label>
          <label>Out<select value={cfg.animation?.out || 'fade-out'} onChange={(e) => set({ animation: { ...(cfg.animation || {}), out: e.target.value } })}><option>fade-out</option><option>fade-up</option><option>zoom-in</option></select></label>
          <label>Duration (ms)<input type="number" value={cfg.animation?.duration ?? 380} onChange={(e) => set({ animation: { ...(cfg.animation || {}), duration: Number(e.target.value) } })} /></label>
        </div>
      )}
    </aside>
  );
}

function ThemeEditor({ base, theme, onBack, notify }) {
  const [name, setName] = useState(theme.name);
  const [description, setDescription] = useState(theme.description || '');
  const [tokens, setTokens] = useState(theme.tokens || {});
  const [canvas, setCanvas] = useState(theme.canvas || { width: 1920, height: 1080, background: 'transparent' });
  const [components, setComponents] = useState(theme.components || []);
  const [selectedKey, setSelectedKey] = useState(theme.components?.[0]?.key || null);
  const [scale, setScale] = useState(0.45);
  const [versions, setVersions] = useState(null);
  const [preview, setPreview] = useState(false);
  const shellRef = useRef(null);
  const past = useRef([]);
  const future = useRef([]);
  const dirty = useRef(false);
  const saveTimer = useRef(null);

  const selected = components.find((c) => c.key === selectedKey) || null;

  useEffect(() => {
    const el = shellRef.current;
    if (!el) return;
    const measure = () => {
      const width = el.clientWidth - 48;
      setScale(Math.max(0.15, Math.min(width / (canvas.width || 1920), 0.9)));
    };
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(el);
    return () => ro.disconnect();
  }, [canvas.width]);

  const push = useCallback((next) => {
    past.current.push(JSON.parse(JSON.stringify(components)));
    if (past.current.length > 50) past.current.shift();
    future.current = [];
    setComponents(next);
    dirty.current = true;
  }, [components]);

  useEffect(() => {
    if (!dirty.current) return;
    clearTimeout(saveTimer.current);
    saveTimer.current = setTimeout(() => save().catch(() => {}), 900);
    return () => clearTimeout(saveTimer.current);
  }, [components, name, description, tokens, canvas]);

  const save = useCallback(async () => {
    await api(base, `/admin/themes/${theme.id}/components`, {
      method: 'PUT',
      body: JSON.stringify({ components: components.map((c, i) => ({ key: c.key, name: c.name, type: c.type, config: c.config, sortOrder: i })) }),
    });
    await api(base, `/admin/themes/${theme.id}`, {
      method: 'PATCH',
      body: JSON.stringify({ name, description, tokens, canvas }),
    });
    const fresh = await api(base, `/admin/themes/${theme.id}`);
    setComponents(fresh.components || []);
    dirty.current = false;
    notify('Theme saved');
    return fresh;
  }, [base, theme.id, components, name, description, tokens, canvas, notify]);

  const updateComponent = (next) => {
    push(components.map((c) => (c.key === next.key ? next : c)));
  };
  const patchComponent = (key, patch) => {
    setComponents((prev) =>
      prev.map((c) => (c.key === key ? { ...c, config: { ...c.config, ...patch } } : c)),
    );
    dirty.current = true;
  };
  const move = (key, x, y) => patchComponent(key, { x: Math.round(x), y: Math.round(y) });
  const resize = (key, w, h) => patchComponent(key, { w: Math.round(w), h: Math.round(h) });

  const addComponent = (type) => {
    const key = `${type}_${Date.now().toString(36)}`;
    const figures = { scorebar: [40, 36, 1840, 112], ticker: [0, 1028, 1920, 52], scorecard: [120, 120, 1680, 840] };
    const [x, y, w, h] = figures[type] || [520, 260, 880, 480];
    push([...components, {
      key, name: type.replace(/_/g, ' ').replace(/\b\w/g, (m) => m.toUpperCase()), type,
      config: { x, y, w, h, z: 20, visible: true, styles: {}, html: type === 'custom' ? '<div>Custom graphic</div>' : '<div class="tr-card tr-panel" style="padding:24px"><div class="tr-kicker">' + type.replace(/_/g, ' ').toUpperCase() + '</div><div style="font-size:30px;font-weight:900;margin-top:10px">{{teamA.name}} vs {{teamB.name}}</div></div>', css: '', js: '', animation: { in: 'fade-up', duration: 380 }, conditions: [] },
    }]);
    setSelectedKey(key);
  };

  const removeComponent = () => {
    if (!selected) return;
    push(components.filter((c) => c.key !== selected.key));
    setSelectedKey(null);
  };

  const publish = async () => {
    await save();
    await api(base, `/admin/themes/${theme.id}/publish`, { method: 'POST' });
    notify('Theme published — new version created');
    onBack();
  };

  const duplicate = async () => {
    await api(base, `/admin/themes/${theme.id}/duplicate`, { method: 'POST' });
    notify('Theme duplicated');
    onBack();
  };

  const archive = async () => {
    await api(base, `/admin/themes/${theme.id}/archive`, { method: 'POST' });
    notify('Theme archived');
    onBack();
  };

  const removeDraft = async () => {
    if (!window.confirm('Delete this draft theme?')) return;
    await api(base, `/admin/themes/${theme.id}`, { method: 'DELETE' });
    notify('Draft deleted');
    onBack();
  };

  const openVersions = async () => {
    try {
      const rows = await api(base, `/admin/themes/${theme.id}/versions`);
      setVersions(rows);
    } catch (err) {
      notify(err.message);
    }
  };

  const restore = async (version) => {
    try {
      await api(base, `/admin/themes/${theme.id}/versions/${version.id}/restore`, { method: 'POST' });
      notify(`Restored version ${version.version}`);
      setVersions(null);
      onBack();
    } catch (err) {
      notify(err.message);
    }
  };

  return (
    <div className="theme-editor">
      <div className="theme-topbar">
        <button onClick={onBack}>← Themes</button>
        <input className="theme-name" value={name} onChange={(e) => { dirty.current = true; setName(e.target.value); }} />
        <span className={`badge ${theme.status}`}>{theme.status}</span>
        <span className="muted small">{components.length} components · {canvas.width}×{canvas.height}</span>
        <select
          value={`${canvas.width}x${canvas.height}`}
          onChange={(e) => {
            const [w, h] = e.target.value.split('x').map(Number);
            dirty.current = true;
            setCanvas({ ...canvas, width: w, height: h });
          }}
        >
          <option value="1920x1080">1920×1080</option>
          <option value="1280x720">1280×720</option>
        </select>
        <div style={{ marginLeft: 'auto', display: 'flex', gap: 8 }}>
          <button onClick={() => setPreview(true)}>Preview</button>
          <button onClick={openVersions}>Versions</button>
          <button onClick={duplicate}>Duplicate</button>
          {theme.status === 'published' && <button onClick={archive}>Archive</button>}
          {theme.status === 'draft' && <button className="danger" onClick={removeDraft}>Delete</button>}
          <button onClick={save}>Save</button>
          <button className="primary" onClick={publish}>Publish</button>
        </div>
      </div>
      <div className="theme-body">
        <aside className="theme-layers">
          <div className="theme-layers-head">
            <strong>Components</strong>
            <button onClick={() => addComponent('custom')}>+</button>
          </div>
          {components.map((c) => (
            <button key={c.key} className={`theme-layer ${c.key === selectedKey ? 'active' : ''}`} onClick={() => setSelectedKey(c.key)}>
              <span>{c.name}</span>
              <small>{c.type}</small>
            </button>
          ))}
          <div className="theme-palette">
            <strong>Add graphic</strong>
            <div className="theme-palette-grid">
              {TYPE_LIST.filter((t) => !['custom'].includes(t)).map((t) => (
                <button key={t} onClick={() => addComponent(t)}>{t.replace(/_/g, ' ')}</button>
              ))}
            </div>
          </div>
          <div className="theme-tokens">
            <strong>Global tokens</strong>
            <label>Description<input value={description} onChange={(e) => { dirty.current = true; setDescription(e.target.value); }} /></label>
            {['primary', 'secondary', 'accent', 'text', 'muted', 'panel', 'border'].map((k) => (
              <label key={k}>{k}<input value={tokens[k] || ''} onChange={(e) => { dirty.current = true; setTokens({ ...tokens, [k]: e.target.value }); }} /></label>
            ))}
            <label>Radius<input type="number" value={tokens.radius ?? 12} onChange={(e) => setTokens({ ...tokens, radius: Number(e.target.value) })} /></label>
          </div>
        </aside>
        <main className="theme-stage" ref={shellRef}>
          <ThemeCanvas theme={{ ...theme, canvas }} components={components} selected={selectedKey} onSelect={setSelectedKey} onMove={move} onResize={resize} scale={scale} />
        </main>
        <Inspector component={selected} onChange={updateComponent} onDelete={removeComponent} />
      </div>
      {preview && (
        <div className="theme-modal" onClick={() => setPreview(false)}>
          <div className="theme-preview" onClick={(e) => e.stopPropagation()}>
            <div style={{ display: 'flex', justifyContent: 'space-between', marginBottom: 10 }}>
              <strong>Preview · {name}</strong>
              <button onClick={() => setPreview(false)}>Close</button>
            </div>
            <div style={{ width: '100%', aspectRatio: `${canvas.width}/${canvas.height}`, background: canvas.background, position: 'relative', overflow: 'hidden' }}>
              <div style={{ width: canvas.width, height: canvas.height, transform: `scale(${0.55})`, transformOrigin: 'top left', position: 'relative', '--tr-primary': tokens.primary, '--tr-secondary': tokens.secondary, '--tr-accent': tokens.accent, '--tr-text': tokens.text, '--tr-muted': tokens.muted, '--tr-panel': tokens.panel, '--tr-border': tokens.border, '--tr-radius': `${tokens.radius ?? 12}px`, '--tr-font': tokens.font }}>
                {components.filter((c) => c.config?.visible !== false).map((c) => (
                  <div key={c.key} style={{ position: 'absolute', left: c.config.x, top: c.config.y, width: c.config.w, height: c.config.h, zIndex: c.config.z, color: 'var(--tr-text)' }}>
                    <div dangerouslySetInnerHTML={{ __html: resolve(c.config.html, SAMPLE) }} />
                  </div>
                ))}
              </div>
            </div>
          </div>
        </div>
      )}
      {versions && (
        <div className="theme-modal" onClick={() => setVersions(null)}>
          <div className="theme-preview" onClick={(e) => e.stopPropagation()}>
            <div style={{ display: 'flex', justifyContent: 'space-between', marginBottom: 10 }}>
              <strong>Version history</strong>
              <button onClick={() => setVersions(null)}>Close</button>
            </div>
            {versions.length === 0 && <p className="muted">No published versions yet.</p>}
            {versions.map((v) => (
              <div className="list-row" key={v.id}>
                <span>v{v.version} · {fmtDate(v.created_at)}</span>
                <span className={`badge ${v.status}`}>{v.status}</span>
                <button onClick={() => restore(v)}>Restore as draft</button>
              </div>
            ))}
          </div>
        </div>
      )}
    </div>
  );
}

export default function ThemeStudio({ base, notify }) {
  const [themes, setThemes] = useState([]);
  const [query, setQuery] = useState('');
  const [status, setStatus] = useState('');
  const [editing, setEditing] = useState(null);
  const [busy, setBusy] = useState(false);
  const [name, setName] = useState('');

  const load = useCallback(async () => {
    setBusy(true);
    try {
      const rows = await api(base, `/admin/themes${status ? `?status=${status}` : ''}`);
      setThemes(rows || []);
    } catch (err) {
      notify(err.message);
    } finally {
      setBusy(false);
    }
  }, [base, status, notify]);

  useEffect(() => { load(); }, [load]);

  const filtered = useMemo(
    () => themes.filter((t) => !query || `${t.name} ${t.description} ${t.category}`.toLowerCase().includes(query.toLowerCase())),
    [themes, query],
  );

  const open = async (theme) => {
    try {
      const full = await api(base, `/admin/themes/${theme.id}`);
      setEditing(full);
    } catch (err) {
      notify(err.message);
    }
  };

  const create = async () => {
    if (!name.trim()) return;
    try {
      const theme = await api(base, '/admin/themes', { method: 'POST', body: JSON.stringify({ name: name.trim() }) });
      setName('');
      setEditing(theme);
      notify('Theme created');
    } catch (err) {
      notify(err.message);
    }
  };

  if (editing) {
    return <VectorThemeEditor base={base} theme={editing} notify={notify} onBack={() => { setEditing(null); load(); }} />;
  }

  return (
    <div>
      <div className="card">
        <div className="theme-dash-head">
          <div>
            <h3>Broadcast Theme Studio</h3>
            <p className="muted small">Create, version and assign a complete broadcast identity to a match.</p>
          </div>
          <div style={{ display: 'flex', gap: 8 }}>
            <input placeholder="Search themes" value={query} onChange={(e) => setQuery(e.target.value)} />
            <select value={status} onChange={(e) => setStatus(e.target.value)}>
              <option value="">All statuses</option>
              <option value="draft">Drafts</option>
              <option value="published">Published</option>
              <option value="archived">Archived</option>
            </select>
            <input placeholder="New theme name" value={name} onChange={(e) => setName(e.target.value)} />
            <button className="primary" onClick={create}>Create theme</button>
          </div>
        </div>
        {busy && <p className="muted">Loading…</p>}
        <div className="theme-grid">
          {filtered.map((theme) => (
            <button className="theme-card" key={theme.id} onClick={() => open(theme)}>
              <div className="theme-swatch" style={{ background: theme.canvas?.background || 'var(--tr-primary)' }}>
                <span style={{ background: theme.tokens?.primary || '#2f81f7' }} />
                <span style={{ background: theme.tokens?.accent || '#7dd3fc' }} />
                <span style={{ background: theme.tokens?.text || '#fff' }} />
              </div>
              <div className="theme-card-body">
                <div className="theme-card-title">{theme.name}</div>
                <div className="muted small">{theme.description || theme.category}</div>
                <div className="theme-card-meta">
                  <span className={`badge ${theme.status}`}>{theme.status}</span>
                  <span>v{theme.version}</span>
                  <span>{theme.componentCount} graphics</span>
                  <span>{theme.assignedMatches} matches</span>
                </div>
              </div>
            </button>
          ))}
        </div>
        {!busy && filtered.length === 0 && <p className="muted">No themes yet. Create one above.</p>}
      </div>
    </div>
  );
}
