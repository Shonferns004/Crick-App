import { useEffect, useRef, useState } from 'react';
import { api } from './api.js';

const CANVAS = { w: 1920, h: 1080 };

const SAMPLE = {
  teamA: 'Riverside XI',
  teamB: 'Green Park CC',
  teamAShort: 'RXI',
  teamBShort: 'GPC',
  battingTeam: 'Riverside XI',
  bowlingTeam: 'Green Park CC',
  score: '29/0',
  runs: 29,
  wickets: 0,
  overs: '2.2',
  crr: '12.43',
  target: 148,
  need: 119,
  balls: 106,
  rrr: '6.73',
  batter1: 'Arjun Mehta',
  batter1Runs: 18,
  batter1Balls: 7,
  batter2: 'Kabir Shah',
  batter2Runs: 11,
  batter2Balls: 7,
  bowler: 'Vikram Singh',
  bowlerFig: '15-0 1.1',
  partnership: 29,
  sixes: 2,
  overBalls: '1 2',
};

const fill = (text) =>
  String(text || '').replace(/\{\{(\w+)\}\}/g, (_, key) => (SAMPLE[key] ?? ''));

let nextId = 1;

function makeText(text, overrides = {}) {
  return {
    id: `e${nextId++}`,
    type: 'text',
    x: 60,
    y: 820,
    w: 420,
    h: 70,
    text,
    size: 28,
    weight: 800,
    color: '#ffffff',
    bg: 'transparent',
    radius: 8,
    border: 'transparent',
    borderWidth: 0,
    pad: 10,
    opacity: 1,
    align: 'left',
    spacing: 0,
    ...overrides,
  };
}

export default function Designer({ base, notify, onSaved }) {
  const [elements, setElements] = useState([
    makeText('{{teamAShort}} v {{teamBShort}}', { x: 60, y: 760, w: 260, h: 40, size: 16, color: '#8b949e' }),
    makeText('{{score}}', { x: 60, y: 800, w: 220, h: 90, size: 56, weight: 900 }),
    makeText('({{overs}})', { x: 280, y: 840, w: 120, h: 40, size: 18, color: '#8b949e' }),
    makeText('{{batter1}}  {{batter1Runs}} ({{batter1Balls}})', { x: 60, y: 900, w: 380, h: 40, size: 18 }),
  ]);
  const [selectedId, setSelectedId] = useState(null);
  const [name, setName] = useState('My overlay');
  const [saving, setSaving] = useState(false);
  const [scale, setScale] = useState(0.46);
  const drag = useRef(null);
  const canvasRef = useRef(null);

  const selected = elements.find((e) => e.id === selectedId) || null;

  function update(id, patch) {
    setElements((els) => els.map((e) => (e.id === id ? { ...e, ...patch } : e)));
  }

  function addText() {
    const el = makeText('New text');
    setElements((els) => [...els, el]);
    setSelectedId(el.id);
  }

  function addBox() {
    const el = makeText('', {
      type: 'box',
      bg: '#0b0f14',
      border: '#e21c28',
      borderWidth: 4,
      radius: 14,
      x: 60,
      y: 760,
      w: 460,
      h: 180,
    });
    setElements((els) => [el, ...els]);
    setSelectedId(el.id);
  }

  function addToken(token) {
    const el = makeText(`{{${token}}}`, { x: 700, y: 500, w: 320, h: 60, size: 34 });
    setElements((els) => [...els, el]);
    setSelectedId(el.id);
  }

  function removeSelected() {
    if (!selectedId) return;
    setElements((els) => els.filter((e) => e.id !== selectedId));
    setSelectedId(null);
  }

  /* ------------------------------------------------------------- dragging */

  useEffect(() => {
    function onMove(event) {
      const d = drag.current;
      if (!d) return;
      const dx = (event.clientX - d.startX) / scale;
      const dy = (event.clientY - d.startY) / scale;
      if (d.mode === 'move') {
        update(d.id, {
          x: Math.round(Math.min(Math.max(0, d.ox + dx), CANVAS.w - 40)),
          y: Math.round(Math.min(Math.max(0, d.oy + dy), CANVAS.h - 20)),
        });
      } else {
        update(d.id, {
          w: Math.round(Math.max(40, d.ow + dx)),
          h: Math.round(Math.max(24, d.oh + dy)),
        });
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
  }, [scale]);

  function startMove(event, el) {
    event.stopPropagation();
    event.preventDefault();
    setSelectedId(el.id);
    drag.current = {
      id: el.id,
      mode: 'move',
      startX: event.clientX,
      startY: event.clientY,
      ox: el.x,
      oy: el.y,
    };
  }

  function startResize(event, el) {
    event.stopPropagation();
    event.preventDefault();
    drag.current = {
      id: el.id,
      mode: 'resize',
      startX: event.clientX,
      startY: event.clientY,
      ow: el.w,
      oh: el.h || 40,
    };
  }

  /* ---------------------------------------------------------------- save */

  async function save() {
    if (!name.trim()) return;
    setSaving(true);
    try {
      await api(base, '/admin/graphics', {
        method: 'POST',
        body: JSON.stringify({
          name: name.trim(),
          type: 'custom',
          active: true,
          config: { layout: elements },
        }),
      });
      notify('Overlay saved — open it from Graphics');
      if (onSaved) onSaved();
    } catch (err) {
      notify(err.message);
    } finally {
      setSaving(false);
    }
  }

  const tokens = [
    'teamA', 'teamB', 'teamAShort', 'teamBShort', 'battingTeam', 'bowlingTeam',
    'score', 'runs', 'wickets', 'overs', 'crr', 'target', 'need', 'balls', 'rrr',
    'batter1', 'batter1Runs', 'batter1Balls', 'batter2', 'batter2Runs', 'batter2Balls',
    'bowler', 'bowlerFig', 'partnership', 'sixes', 'overBalls',
  ];

  return (
    <div className="designer">
      <div className="designer-left">
        <div className="card">
          <h3>Add</h3>
          <div className="palette">
            <button onClick={addText}>+ Text</button>
            <button onClick={addBox}>+ Box</button>
            <button className="danger" onClick={removeSelected} disabled={!selected}>
              Delete
            </button>
          </div>
          <h3 style={{ marginTop: 14 }}>Live tokens</h3>
          <div className="token-grid">
            {tokens.map((t) => (
              <button key={t} className="token" onClick={() => addToken(t)}>
                {`{{${t}}}`}
              </button>
            ))}
          </div>
        </div>
      </div>

      <div className="designer-center">
        <div className="canvas-wrap">
          <div
            className="canvas"
            ref={canvasRef}
            style={{ width: CANVAS.w * scale, height: CANVAS.h * scale }}
            onPointerDown={() => setSelectedId(null)}
          >
            {elements.map((el) => (
              <div
                key={el.id}
                className={`el ${selectedId === el.id ? 'selected' : ''}`}
                style={{
                  left: el.x * scale,
                  top: el.y * scale,
                  width: el.w * scale,
                  height: (el.h || 40) * scale,
                  background: el.bg,
                  borderRadius: el.radius * scale,
                  border: `${(el.borderWidth || 0) * scale}px solid ${el.border || 'transparent'}`,
                  opacity: el.opacity ?? 1,
                  color: el.color,
                  fontSize: el.size * scale,
                  fontWeight: el.weight,
                  textAlign: el.align,
                  padding: (el.pad || 0) * scale,
                  letterSpacing: (el.spacing || 0) * scale,
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent:
                    el.align === 'center' ? 'center' : el.align === 'right' ? 'flex-end' : 'flex-start',
                  overflow: 'hidden',
                  whiteSpace: 'pre-wrap',
                  lineHeight: 1.15,
                }}
                onPointerDown={(e) => startMove(e, el)}
              >
                {el.type === 'box' ? '' : fill(el.text)}
                {selectedId === el.id && (
                  <span className="handle" onPointerDown={(e) => startResize(e, el)} />
                )}
              </div>
            ))}
          </div>
        </div>
        <div className="zoom">
          <span className="muted small">Zoom</span>
          <input
            type="range"
            min="0.25"
            max="0.6"
            step="0.02"
            value={scale}
            onChange={(e) => setScale(Number(e.target.value))}
          />
          <span className="muted small">{Math.round(scale * 100)}%</span>
        </div>
      </div>

      <div className="designer-right">
        <div className="card">
          <h3>Save</h3>
          <input value={name} onChange={(e) => setName(e.target.value)} placeholder="Overlay name" />
          <button className="primary" style={{ marginTop: 10, width: '100%' }} onClick={save} disabled={saving}>
            {saving ? 'Saving…' : 'Save overlay'}
          </button>
          <p className="muted small">Saved overlays appear in Graphics with their own OBS URL.</p>
        </div>

        {selected ? (
          <div className="card props">
            <h3>Element</h3>
            <label>Text / tokens
              <textarea value={selected.text} onChange={(e) => update(selected.id, { text: e.target.value })} rows={3} />
            </label>
            <div className="grid2">
              <label>X<input type="number" value={selected.x} onChange={(e) => update(selected.id, { x: Number(e.target.value) })} /></label>
              <label>Y<input type="number" value={selected.y} onChange={(e) => update(selected.id, { y: Number(e.target.value) })} /></label>
              <label>W<input type="number" value={selected.w} onChange={(e) => update(selected.id, { w: Number(e.target.value) })} /></label>
              <label>H<input type="number" value={selected.h || 0} onChange={(e) => update(selected.id, { h: Number(e.target.value) })} /></label>
            </div>
            <div className="grid2">
              <label>Size<input type="number" value={selected.size} onChange={(e) => update(selected.id, { size: Number(e.target.value) })} /></label>
              <label>Weight<input type="number" value={selected.weight} onChange={(e) => update(selected.id, { weight: Number(e.target.value) })} /></label>
              <label>Radius<input type="number" value={selected.radius} onChange={(e) => update(selected.id, { radius: Number(e.target.value) })} /></label>
              <label>Padding<input type="number" value={selected.pad} onChange={(e) => update(selected.id, { pad: Number(e.target.value) })} /></label>
            </div>
            <div className="grid2">
              <label>Text colour<input type="color" value={selected.color} onChange={(e) => update(selected.id, { color: e.target.value })} /></label>
              <label>Background<input type="color" value={selected.bg === 'transparent' ? '#0b0f14' : selected.bg} onChange={(e) => update(selected.id, { bg: e.target.value })} /></label>
              <label>Border<input type="color" value={selected.border === 'transparent' ? '#e21c28' : selected.border} onChange={(e) => update(selected.id, { border: e.target.value, borderWidth: selected.borderWidth || 3 })} /></label>
              <label>Border px<input type="number" value={selected.borderWidth} onChange={(e) => update(selected.id, { borderWidth: Number(e.target.value) })} /></label>
            </div>
            <div className="grid2">
              <label>Align
                <select value={selected.align} onChange={(e) => update(selected.id, { align: e.target.value })}>
                  <option value="left">Left</option>
                  <option value="center">Center</option>
                  <option value="right">Right</option>
                </select>
              </label>
              <label>Opacity<input type="range" min="0.1" max="1" step="0.05" value={selected.opacity ?? 1} onChange={(e) => update(selected.id, { opacity: Number(e.target.value) })} /></label>
            </div>
            <button className="danger" style={{ width: '100%', marginTop: 8 }} onClick={removeSelected}>Delete element</button>
          </div>
        ) : (
          <div className="card">
            <p className="muted small">Select an element to edit it, or add one from the left.</p>
          </div>
        )}
      </div>
    </div>
  );
}
