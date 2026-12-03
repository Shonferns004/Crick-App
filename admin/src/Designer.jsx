import { useEffect, useRef, useState } from 'react';
import { api } from './api.js';

const W = 1920;
const H = 1080;

const SAMPLE = {
  teamA: 'Riverside XI', teamB: 'Green Park CC', teamAShort: 'RXI', teamBShort: 'GPC',
  battingTeam: 'Riverside XI', bowlingTeam: 'Green Park CC',
  score: '29/0', runs: 29, wickets: 0, overs: '2.2', crr: '12.43',
  target: 148, need: 119, balls: 106, rrr: '6.73',
  batter1: 'Arjun Mehta', batter1Runs: 18, batter1Balls: 7,
  batter2: 'Kabir Shah', batter2Runs: 11, batter2Balls: 7,
  bowler: 'Vikram Singh', bowlerFig: '15-0 1.1',
  partnership: 29, sixes: 2, overBalls: '1 2',
};

const fill = (text) => String(text || '').replace(/\{\{(\w+)\}\}/g, (_, k) => SAMPLE[k] ?? '');

const uid = () => `e${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;
const clone = (v) => JSON.parse(JSON.stringify(v));

const base = {
  type: 'text',
  x: 60, y: 820, w: 420, h: 64,
  text: 'Text', size: 26, weight: 800, color: '#ffffff',
  bg: 'transparent', bg2: '', angle: 180,
  radius: 8, border: 'transparent', borderWidth: 0,
  shadow: '', shadowX: 0, shadowY: 10, shadowBlur: 24,
  rotate: 0, opacity: 1, align: 'left', valign: 'center',
  pad: 0, font: '', spacing: 0, lh: 1.15,
  italic: false, upper: false, visible: true, locked: false, src: '',
};

const mk = (patch) => ({ ...base, id: uid(), ...patch });

function Templates() {
  return {
    bar: [
      mk({ id: 'a', type: 'box', x: 40, y: 946, w: 1840, h: 98, bg: '#10141c', bg2: '#0a0f14', radius: 14, visible: true }),
      mk({ id: 'b', type: 'box', x: 58, y: 958, w: 8, h: 74, bg: '#e21c28', radius: 4 }),
      mk({ id: 'c', type: 'text', x: 80, y: 956, w: 120, h: 30, text: '{{teamAShort}}', size: 20, weight: 900 }),
      mk({ id: 'd', type: 'text', x: 80, y: 982, w: 170, h: 50, text: '{{score}}', size: 38, weight: 900 }),
      mk({ id: 'e', type: 'text', x: 200, y: 996, w: 120, h: 26, text: '({{overs}})', size: 16, weight: 700, color: '#9aa1ab' }),
      mk({ id: 'f', type: 'text', x: 340, y: 956, w: 280, h: 28, text: '{{batter1}}', size: 19, weight: 800 }),
      mk({ id: 'g', type: 'text', x: 340, y: 990, w: 280, h: 28, text: '{{batter2}}', size: 17, weight: 700, color: '#9aa1ab' }),
      mk({ id: 'h', type: 'text', x: 740, y: 956, w: 220, h: 28, text: '{{bowler}}', size: 18, weight: 800 }),
      mk({ id: 'i', type: 'text', x: 740, y: 990, w: 220, h: 28, text: '{{bowlerFig}}', size: 16, weight: 700, color: '#9aa1ab' }),
      mk({ id: 'j', type: 'text', x: 1010, y: 952, w: 200, h: 22, text: 'THIS OVER', size: 11, weight: 800, color: '#9aa1ab' }),
      mk({ id: 'k', type: 'text', x: 1010, y: 974, w: 260, h: 44, text: '{{overBalls}}', size: 24, weight: 900 }),
      mk({ id: 'l', type: 'text', x: 1320, y: 952, w: 150, h: 22, text: 'RUN RATE', size: 11, weight: 800, color: '#9aa1ab' }),
      mk({ id: 'm', type: 'text', x: 1320, y: 974, w: 150, h: 44, text: '{{crr}}', size: 26, weight: 900, color: '#e21c28' }),
    ],
    lower: [
      mk({ id: 'a', type: 'box', x: 80, y: 800, w: 900, h: 150, bg2: '#0b2a4a', bg: '#0b1220', radius: 12, shadow: 'rgba(0,0,0,.45)' }),
      mk({ id: 'b', type: 'box', x: 80, y: 800, w: 10, h: 150, bg: '#ff9800', radius: 4 }),
      mk({ id: 'c', type: 'text', x: 110, y: 815, w: 520, h: 40, text: '{{teamA}} v {{teamB}}', size: 22, weight: 900, upper: true }),
      mk({ id: 'd', type: 'text', x: 110, y: 860, w: 300, h: 30, text: '{{batter1}} {{batter1Runs}} ({{batter1Balls}})', size: 18, weight: 700 }),
      mk({ id: 'e', type: 'text', x: 110, y: 895, w: 500, h: 30, text: '{{bowler}} {{bowlerFig}}', size: 16, weight: 600, color: '#9fb3d1' }),
      mk({ id: 'f', type: 'text', x: 700, y: 830, w: 240, h: 70, text: '{{score}}', size: 54, weight: 900, align: 'right' }),
    ],
    stat: [
      mk({ id: 'a', type: 'box', x: 620, y: 380, w: 680, h: 320, bg: '#0d1117', bg2: '#161d27', radius: 20, shadow: 'rgba(0,0,0,.55)' }),
      mk({ id: 'b', type: 'text', x: 660, y: 410, w: 600, h: 40, text: 'MATCH SUMMARY', size: 16, weight: 900, color: '#8b949e', spacing: 3 }),
      mk({ id: 'c', type: 'text', x: 660, y: 455, w: 600, h: 60, text: '{{teamA}} v {{teamB}}', size: 30, weight: 900 }),
      mk({ id: 'd', type: 'text', x: 660, y: 530, w: 300, h: 60, text: '{{score}}', size: 56, weight: 900 }),
      mk({ id: 'e', type: 'text', x: 660, y: 600, w: 600, h: 30, text: '{{batter1}} {{batter1Runs}} ({{batter1Balls}})', size: 18, weight: 700 }),
      mk({ id: 'f', type: 'text', x: 660, y: 635, w: 600, h: 30, text: '{{need}} needed from {{balls}} balls', size: 16, weight: 700, color: '#e8a317' }),
    ],
  };
}

export default function Designer({ base: apiBase, notify, onSaved }) {
  const [elements, setElements] = useState([]);
  const [selId, setSelId] = useState(null);
  const [name, setName] = useState('Untitled overlay');
  const [editingId, setEditingId] = useState(null);
  const [saved, setSaved] = useState([]);
  const [scale, setScale] = useState(0.46);
  const [snap, setSnap] = useState(true);
  const [guides, setGuides] = useState(true);
  const [saving, setSaving] = useState(false);

  const past = useRef([]);
  const future = useRef([]);
  const lastSnap = useRef(0);
  const drag = useRef(null);

  const selected = elements.find((e) => e.id === selId) || null;
  const templates = Templates();

  useEffect(() => {
    loadSaved();
  }, []);

  async function loadSaved() {
    try {
      const list = await api(apiBase, '/admin/graphics');
      setSaved((list || []).filter((g) => g.type === 'custom' && Array.isArray(g.config?.layout)));
    } catch (_) {
      /* ignore */
    }
  }

  function pushHistory() {
    past.current.push(clone(elements));
    if (past.current.length > 60) past.current.shift();
    future.current = [];
  }

  function undo() {
    if (!past.current.length) return;
    future.current.push(clone(elements));
    setElements(past.current.pop());
  }

  function redo() {
    if (!future.current.length) return;
    past.current.push(clone(elements));
    setElements(future.current.pop());
  }

  function edit(patch, { history = true } = {}) {
    if (!selId) return;
    const now = Date.now();
    if (history && now - lastSnap.current > 400) {
      pushHistory();
      lastSnap.current = now;
    }
    setElements((els) => els.map((e) => (e.id === selId ? { ...e, ...patch } : e)));
  }

  function addEl(el) {
    pushHistory();
    setElements((els) => [...els, el]);
    setSelId(el.id);
  }

  function addText() {
    addEl(mk({ text: 'New text', x: 120, y: 500, w: 360, h: 60 }));
  }
  function addBox() {
    addEl(mk({ type: 'box', x: 120, y: 500, w: 400, h: 160, bg: '#0b0f14', radius: 14, border: '#e21c28', borderWidth: 3 }));
  }
  function addImage() {
    const url = window.prompt('Image URL (logo, flag, sponsor)');
    if (!url) return;
    addEl(mk({ type: 'image', src: url, x: 120, y: 500, w: 220, h: 120, radius: 8, bg: 'transparent' }));
  }
  function addLine() {
    addEl(mk({ type: 'box', x: 120, y: 600, w: 500, h: 3, bg: '#e21c28', radius: 2 }));
  }

  function duplicate() {
    if (!selected) return;
    pushHistory();
    const copy = { ...clone(selected), id: uid(), x: selected.x + 24, y: selected.y + 24 };
    setElements((els) => [...els, copy]);
    setSelId(copy.id);
  }

  function removeSel() {
    if (!selId) return;
    pushHistory();
    setElements((els) => els.filter((e) => e.id !== selId));
    setSelId(null);
  }

  function moveLayer(dir) {
    if (!selId) return;
    pushHistory();
    setElements((els) => {
      const i = els.findIndex((e) => e.id === selId);
      const j = dir === 'up' ? i + 1 : i - 1;
      if (j < 0 || j >= els.length) return els;
      const next = [...els];
      [next[i], next[j]] = [next[j], next[i]];
      return next;
    });
  }

  function align(kind) {
    if (!selected) return;
    if (kind === 'h') edit({ x: Math.round((W - selected.w) / 2) });
    if (kind === 'v') edit({ y: Math.round((H - (selected.h || 40)) / 2) });
    if (kind === 'l') edit({ x: 40 });
    if (kind === 'r') edit({ x: W - selected.w - 40 });
  }

  function applyTemplate(key) {
    pushHistory();
    const list = clone(templates[key]).map((el) => ({ ...el, id: uid() }));
    setElements((els) => [...els, ...list]);
    setSelId(null);
    notify('Template added');
  }

  function loadOverlay(id) {
    const g = saved.find((x) => x.id === id);
    if (!g) return;
    setElements(clone(g.config.layout));
    setName(g.name);
    setEditingId(id);
    setSelId(null);
    past.current = [];
    future.current = [];
    notify(`Editing "${g.name}"`);
  }

  function newOverlay() {
    setElements([]);
    setName('Untitled overlay');
    setEditingId(null);
    setSelId(null);
    past.current = [];
    future.current = [];
  }

  /* ------------------------------------------------------------- dragging */

  const snapVal = (v) => (snap ? Math.round(v / 8) * 8 : Math.round(v));

  useEffect(() => {
    function onMove(event) {
      const d = drag.current;
      if (!d) return;
      const dx = (event.clientX - d.startX) / scale;
      const dy = (event.clientY - d.startY) / scale;
      if (d.mode === 'move') {
        setElements((els) =>
          els.map((e) =>
            e.id === d.id
              ? {
                  ...e,
                  x: Math.min(Math.max(0, snapVal(d.ox + dx)), W - 20),
                  y: Math.min(Math.max(0, snapVal(d.oy + dy)), H - 10),
                }
              : e,
          ),
        );
      } else {
        setElements((els) =>
          els.map((e) =>
            e.id === d.id
              ? { ...e, w: Math.max(20, snapVal(d.ow + dx)), h: Math.max(10, snapVal(d.oh + dy)) }
              : e,
          ),
        );
      }
    }
    function onUp() {
      drag.current = null;
    }
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);
    return () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
    };
  }, [scale, snap]);

  useEffect(() => {
    function onKey(event) {
      const tag = (event.target?.tagName || '').toLowerCase();
      if (['input', 'textarea', 'select'].includes(tag)) return;

      if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'z') {
        event.preventDefault();
        if (event.shiftKey) redo();
        else undo();
        return;
      }
      if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'd') {
        event.preventDefault();
        duplicate();
        return;
      }
      if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'y') {
        event.preventDefault();
        redo();
        return;
      }
      if (event.key === 'Delete' || event.key === 'Backspace') {
        removeSel();
        return;
      }
      if (!selected) return;
      const step = event.shiftKey ? 10 : 1;
      if (event.key === 'ArrowLeft') { event.preventDefault(); edit({ x: selected.x - step }, { history: false }); }
      if (event.key === 'ArrowRight') { event.preventDefault(); edit({ x: selected.x + step }, { history: false }); }
      if (event.key === 'ArrowUp') { event.preventDefault(); edit({ y: selected.y - step }, { history: false }); }
      if (event.key === 'ArrowDown') { event.preventDefault(); edit({ y: selected.y + step }, { history: false }); }
    }
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [selected, elements, selId]);

  /* ------------------------------------------------------------------ save */

  async function save() {
    if (!name.trim()) return;
    setSaving(true);
    try {
      const payload = { name: name.trim(), type: 'custom', active: true, config: { layout: elements } };
      if (editingId) {
        await api(apiBase, `/admin/graphics/${editingId}`, { method: 'PATCH', body: JSON.stringify(payload) });
        notify('Overlay updated');
      } else {
        const created = await api(apiBase, '/admin/graphics', { method: 'POST', body: JSON.stringify(payload) });
        setEditingId(created.id);
        notify('Overlay created');
      }
      await loadSaved();
      if (onSaved) onSaved();
    } catch (err) {
      notify(err.message);
    } finally {
      setSaving(false);
    }
  }

  /* ------------------------------------------------------------------- ui */

  const px = (v) => Number(v) * scale;

  const canvasStyle = (el) => ({
    left: px(el.x),
    top: px(el.y),
    width: px(el.w),
    height: px(el.h || 40),
    background: el.bg2 ? `linear-gradient(${el.angle}deg, ${el.bg || 'transparent'}, ${el.bg2})` : el.bg,
    backgroundImage: el.src ? `url('${el.src}')` : undefined,
    backgroundSize: el.src ? el.fit || 'cover' : undefined,
    backgroundPosition: el.src ? 'center' : undefined,
    backgroundRepeat: el.src ? 'no-repeat' : undefined,
    borderRadius: px(el.radius),
    border: `${px(el.borderWidth)}px solid ${el.border || 'transparent'}`,
    boxShadow: el.shadow ? `${el.shadowX}px ${el.shadowY}px ${el.shadowBlur}px ${el.shadow}` : 'none',
    transform: `rotate(${el.rotate}deg)`,
    opacity: el.opacity,
    color: el.color,
    fontSize: px(el.size),
    fontWeight: el.weight,
    fontStyle: el.italic ? 'italic' : 'normal',
    textTransform: el.upper ? 'uppercase' : 'none',
    textAlign: el.align,
    padding: px(el.pad),
    letterSpacing: px(el.spacing),
    lineHeight: el.lh,
    display: 'flex',
    alignItems: el.valign,
    justifyContent: el.align === 'center' ? 'center' : el.align === 'right' ? 'flex-end' : 'flex-start',
    overflow: 'hidden',
    whiteSpace: 'pre-wrap',
    cursor: el.locked ? 'not-allowed' : 'move',
  });

  return (
    <div className="designer">
      {/* left rail */}
      <div className="designer-left">
        <div className="card">
          <h3>Insert</h3>
          <div className="palette">
            <button onClick={addText}>+ Text</button>
            <button onClick={addBox}>+ Box</button>
            <button onClick={addImage}>+ Image</button>
            <button onClick={addLine}>+ Line</button>
          </div>

          <h3 style={{ marginTop: 14 }}>Templates</h3>
          <div className="palette">
            <button onClick={() => applyTemplate('bar')}>Score bar</button>
            <button onClick={() => applyTemplate('lower')}>Lower third</button>
            <button onClick={() => applyTemplate('stat')}>Stat card</button>
          </div>

          <h3 style={{ marginTop: 14 }}>Tokens</h3>
          <div className="token-grid">
            {Object.keys(SAMPLE).map((t) => (
              <button key={t} className="token" onClick={() => addEl(mk({ text: `{{${t}}}` }))}>
                {`{{${t}}}`}
              </button>
            ))}
          </div>
        </div>

        <div className="card" style={{ marginTop: 12 }}>
          <h3>Layers</h3>
          <div className="layers">
            {[...elements].reverse().map((el) => (
              <div key={el.id} className={`layer ${el.id === selId ? 'active' : ''}`} onClick={() => setSelId(el.id)}>
                <span className="lyr-name">{el.type} · {el.text ? fill(el.text).slice(0, 14) : el.id}</span>
                <button title="hide" onClick={(e) => { e.stopPropagation(); setElements((els) => els.map((x) => x.id === el.id ? { ...x, visible: x.visible === false } : x)); }}>{el.visible === false ? '🙈' : '👁'}</button>
                <button title="lock" onClick={(e) => { e.stopPropagation(); setElements((els) => els.map((x) => x.id === el.id ? { ...x, locked: !x.locked } : x)); }}>{el.locked ? '🔒' : '🔓'}</button>
              </div>
            ))}
            {elements.length === 0 && <p className="muted small">Nothing yet — add an element or a template.</p>}
          </div>
        </div>
      </div>

      {/* canvas */}
      <div className="designer-center">
        <div className="toolbar">
          <button onClick={undo} title="Undo (Ctrl+Z)">↶</button>
          <button onClick={redo} title="Redo (Ctrl+Y)">↷</button>
          <button onClick={duplicate} disabled={!selected} title="Duplicate (Ctrl+D)">⧉</button>
          <button onClick={() => moveLayer('up')} disabled={!selected} title="Bring forward">↑</button>
          <button onClick={() => moveLayer('down')} disabled={!selected} title="Send backward">↓</button>
          <span className="tool-sep" />
          <button onClick={() => align('l')} disabled={!selected}>L</button>
          <button onClick={() => align('h')} disabled={!selected}>H</button>
          <button onClick={() => align('r')} disabled={!selected}>R</button>
          <button onClick={() => align('v')} disabled={!selected}>V</button>
          <span className="tool-sep" />
          <label className="inline-check"><input type="checkbox" checked={snap} onChange={(e) => setSnap(e.target.checked)} /> Snap</label>
          <label className="inline-check"><input type="checkbox" checked={guides} onChange={(e) => setGuides(e.target.checked)} /> Guides</label>
          <span className="tool-sep" />
          <button onClick={newOverlay}>New</button>
        </div>

        <div className="canvas-wrap">
          <div className="canvas" style={{ width: W * scale, height: H * scale }} onPointerDown={() => setSelId(null)}>
            {guides && (
              <>
                <span className="guide v" />
                <span className="guide h" />
                <span className="safe" />
              </>
            )}
            {elements.filter((e) => e.visible !== false).map((el) => (
              <div
                key={el.id}
                className={`el ${selId === el.id ? 'selected' : ''}`}
                style={canvasStyle(el)}
                onPointerDown={(e) => {
                  e.stopPropagation();
                  if (el.locked) return;
                  pushHistory();
                  setSelId(el.id);
                  drag.current = { id: el.id, mode: 'move', startX: e.clientX, startY: e.clientY, ox: el.x, oy: el.y };
                }}
              >
                {el.type === 'text' ? fill(el.text) : ''}
                {selId === el.id && !el.locked && (
                  <span
                    className="handle"
                    onPointerDown={(e) => {
                      e.stopPropagation();
                      pushHistory();
                      drag.current = { id: el.id, mode: 'resize', startX: e.clientX, startY: e.clientY, ow: el.w, oh: el.h || 40 };
                    }}
                  />
                )}
              </div>
            ))}
          </div>
        </div>

        <div className="zoom">
          <span className="muted small">Zoom</span>
          <input type="range" min="0.25" max="0.6" step="0.02" value={scale} onChange={(e) => setScale(Number(e.target.value))} />
          <span className="muted small">{Math.round(scale * 100)}%</span>
          <span className="tool-sep" />
          <span className="muted small">{elements.length} elements</span>
        </div>
      </div>

      {/* right rail */}
      <div className="designer-right">
        <div className="card">
          <h3>{editingId ? 'Editing' : 'Save'}</h3>
          <input value={name} onChange={(e) => setName(e.target.value)} placeholder="Overlay name" />
          <div className="palette" style={{ marginTop: 8 }}>
            <button className="primary" onClick={save} disabled={saving}>{saving ? 'Saving…' : 'Save'}</button>
            <select value={editingId || ''} onChange={(e) => (e.target.value ? loadOverlay(e.target.value) : newOverlay())}>
              <option value="">Open saved…</option>
              {saved.map((g) => <option key={g.id} value={g.id}>{g.name}</option>)}
            </select>
          </div>
          <p className="muted small">Saves as a custom overlay with its own OBS URL.</p>
        </div>

        {selected ? (
          <div className="card props">
            <h3>Element</h3>
            <label>Content / tokens
              <textarea value={selected.text || ''} onChange={(e) => edit({ text: e.target.value })} rows={3} />
            </label>

            <div className="grid2">
              <label>X<input type="number" value={selected.x} onChange={(e) => edit({ x: Number(e.target.value) })} /></label>
              <label>Y<input type="number" value={selected.y} onChange={(e) => edit({ y: Number(e.target.value) })} /></label>
              <label>W<input type="number" value={selected.w} onChange={(e) => edit({ w: Number(e.target.value) })} /></label>
              <label>H<input type="number" value={selected.h || 0} onChange={(e) => edit({ h: Number(e.target.value) })} /></label>
              <label>Rotate<input type="number" value={selected.rotate} onChange={(e) => edit({ rotate: Number(e.target.value) })} /></label>
              <label>Opacity<input type="range" min="0.05" max="1" step="0.05" value={selected.opacity} onChange={(e) => edit({ opacity: Number(e.target.value) })} /></label>
            </div>

            <h3 style={{ marginTop: 10 }}>Fill</h3>
            <div className="grid2">
              <label>Colour 1<input type="color" value={selected.bg === 'transparent' ? '#0b0f14' : selected.bg} onChange={(e) => edit({ bg: e.target.value })} /></label>
              <label>Colour 2<input type="color" value={selected.bg2 || '#101822'} onChange={(e) => edit({ bg2: e.target.value })} /></label>
              <label>Angle<input type="number" value={selected.angle} onChange={(e) => edit({ angle: Number(e.target.value) })} /></label>
              <label>Radius<input type="number" value={selected.radius} onChange={(e) => edit({ radius: Number(e.target.value) })} /></label>
              <label>Border<input type="color" value={selected.border === 'transparent' ? '#e21c28' : selected.border} onChange={(e) => edit({ border: e.target.value, borderWidth: selected.borderWidth || 3 })} /></label>
              <label>Border px<input type="number" value={selected.borderWidth} onChange={(e) => edit({ borderWidth: Number(e.target.value) })} /></label>
            </div>
            <label className="inline-check"><input type="checkbox" checked={!!selected.bg2} onChange={(e) => edit({ bg2: e.target.checked ? '#101822' : '' })} /> Gradient</label>
            <button className="ghost" style={{ marginTop: 6 }} onClick={() => edit({ bg: 'transparent', bg2: '' })}>Clear fill</button>

            <h3 style={{ marginTop: 10 }}>Text</h3>
            <div className="grid2">
              <label>Size<input type="number" value={selected.size} onChange={(e) => edit({ size: Number(e.target.value) })} /></label>
              <label>Weight<input type="number" value={selected.weight} onChange={(e) => edit({ weight: Number(e.target.value) })} /></label>
              <label>Spacing<input type="number" value={selected.spacing} onChange={(e) => edit({ spacing: Number(e.target.value) })} /></label>
              <label>Line height<input type="number" step="0.05" value={selected.lh} onChange={(e) => edit({ lh: Number(e.target.value) })} /></label>
              <label>Colour<input type="color" value={selected.color} onChange={(e) => edit({ color: e.target.value })} /></label>
              <label>Align
                <select value={selected.align} onChange={(e) => edit({ align: e.target.value })}>
                  <option value="left">Left</option>
                  <option value="center">Center</option>
                  <option value="right">Right</option>
                </select>
              </label>
            </div>
            <label className="inline-check"><input type="checkbox" checked={selected.italic} onChange={(e) => edit({ italic: e.target.checked })} /> Italic</label>
            <label className="inline-check"><input type="checkbox" checked={selected.upper} onChange={(e) => edit({ upper: e.target.checked })} /> Uppercase</label>

            <h3 style={{ marginTop: 10 }}>Image</h3>
            <label>URL
              <input value={selected.src || ''} placeholder="https://…/logo.png" onChange={(e) => edit({ src: e.target.value })} />
            </label>

            <h3 style={{ marginTop: 10 }}>Shadow</h3>
            <div className="grid2">
              <label>Colour<input type="color" value={selected.shadow || '#000000'} onChange={(e) => edit({ shadow: e.target.value })} /></label>
              <label>Blur<input type="number" value={selected.shadowBlur} onChange={(e) => edit({ shadowBlur: Number(e.target.value) })} /></label>
            </div>
            <button className="ghost" onClick={() => edit({ shadow: '' })}>Remove shadow</button>

            <div className="palette" style={{ marginTop: 10 }}>
              <button className="danger" onClick={removeSel}>Delete</button>
              <button onClick={() => edit({ locked: !selected.locked })}>{selected.locked ? 'Unlock' : 'Lock'}</button>
            </div>
          </div>
        ) : (
          <div className="card">
            <p className="muted small">Select an element. Drag to move, corner handle to resize. Arrow keys nudge, Ctrl+D duplicates, Ctrl+Z undoes.</p>
          </div>
        )}
      </div>
    </div>
  );
}
