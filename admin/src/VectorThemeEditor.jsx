import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { api, fmtDate } from './api.js';
import VectorCanvas from './VectorCanvas.jsx';
import {
  BINDINGS,
  clone,
  get,
  newObject,
  resolveText,
  SAMPLE,
  uid,
} from './themeModel.js';

const TOOLS = [
  ['select', 'Select', 'V'],
  ['frame', 'Frame', 'F'],
  ['rect', 'Rectangle', 'R'],
  ['ellipse', 'Ellipse', 'O'],
  ['line', 'Line', 'L'],
  ['arrow', 'Arrow', 'A'],
  ['triangle', 'Triangle', '△'],
  ['polygon', 'Polygon', '⬡'],
  ['star', 'Star', '★'],
  ['pen', 'Pen', 'P'],
  ['pencil', 'Pencil', '✎'],
  ['text', 'Text', 'T'],
  ['image', 'Image', '▣'],
];

const CANVASES = [
  [1920, 1080, '1920 × 1080'],
  [1280, 720, '1280 × 720'],
  [1080, 1920, '1080 × 1920'],
  [1080, 1080, '1080 × 1080'],
];

const EASINGS = ['linear', 'ease', 'ease-in', 'ease-out', 'ease-in-out', 'cubic-bezier(.22,1,.36,1)', 'cubic-bezier(.68,-.55,.27,1.55)'];

function Section({ title, children, open = true }) {
  return (
    <details className="v-section" open={open}>
      <summary>{title}</summary>
      <div className="v-section-body">{children}</div>
    </details>
  );
}

function Num({ label, value, onChange, step = 1, min, max }) {
  return (
    <label className="v-field">
      <span>{label}</span>
      <input type="number" value={value ?? 0} step={step} min={min} max={max} onChange={(e) => onChange(Number(e.target.value))} />
    </label>
  );
}

function Color({ label, value, onChange }) {
  const safe = /^#([0-9a-f]{3}|[0-9a-f]{6})$/i.test(value || '') ? value : '#22d3ee';
  return (
    <label className="v-field v-color">
      <span>{label}</span>
      <input type="color" value={safe} onChange={(e) => onChange(e.target.value)} />
      <input value={value || ''} onChange={(e) => onChange(e.target.value)} />
    </label>
  );
}

function ObjectInspector({ object, objects, setObjects, component, setComponent, base, notify, ctx, onPreviewMotion }) {
  const [tab, setTab] = useState('design');
  const [bindingQuery, setBindingQuery] = useState('');
  const update = (patch) => setObjects((prev) => prev.map((o) => (o.id === object.id ? { ...o, ...patch } : o)));
  const updateText = (patch) => update({ text: { ...object.text, ...patch } });
  const updateFill = (patch) => update({ fill: { ...object.fill, ...patch } });
  const updateStroke = (patch) => update({ stroke: { ...object.stroke, ...patch } });
  const updateRadii = (patch) => update({ radii: { ...object.radii, ...patch } });
  const updateShadow = (patch) => update({ shadow: { ...object.shadow, ...patch } });
  const updateAnimation = (patch) => update({ animation: { ...object.animation, ...patch } });
  const filteredBindings = BINDINGS.filter(([path, label]) => `${path} ${label}`.toLowerCase().includes(bindingQuery.toLowerCase()));

  const addKeyframe = () => {
    const keyframes = [...(object.keyframes || []), { id: uid('k'), time: 0, property: 'opacity', value: 0, easing: 'ease-out' }];
    update({ keyframes });
  };
  const updateKeyframe = (id, patch) => update({ keyframes: (object.keyframes || []).map((k) => (k.id === id ? { ...k, ...patch } : k)) });
  const removeKeyframe = (id) => update({ keyframes: (object.keyframes || []).filter((k) => k.id !== id) });

  return (
    <aside className="v-inspector">
      <div className="v-inspector-head">
        <div>
          <strong>{object.name}</strong>
          <div className="muted small">{object.type} · {Math.round(object.w)} × {Math.round(object.h)}</div>
        </div>
        <button className="danger" onClick={() => setObjects((prev) => prev.filter((o) => o.id !== object.id))}>Delete</button>
      </div>
      <div className="v-tabs">
        {['design', 'text', 'image', 'motion', 'code'].map((t) => (
          <button key={t} className={tab === t ? 'active' : ''} onClick={() => setTab(t)}>{t}</button>
        ))}
      </div>

      {tab === 'design' && (
        <div className="v-fields">
          <label className="v-field"><span>Layer name</span><input value={object.name} onChange={(e) => update({ name: e.target.value })} /></label>
          <div className="v-grid4">
            <Num label="X" value={object.x} onChange={(v) => update({ x: v })} />
            <Num label="Y" value={object.y} onChange={(v) => update({ y: v })} />
            <Num label="W" value={object.w} onChange={(v) => update({ w: Math.max(4, v) })} />
            <Num label="H" value={object.h} onChange={(v) => update({ h: Math.max(4, v) })} />
          </div>
          <div className="v-grid3">
            <Num label="Rotate" value={object.rotation} onChange={(v) => update({ rotation: v })} />
            <Num label="Opacity" value={Math.round((object.opacity ?? 1) * 100)} min={0} max={100} onChange={(v) => update({ opacity: Math.max(0, Math.min(1, v / 100)) })} />
            <Num label="Blur" value={object.blur} min={0} onChange={(v) => update({ blur: Math.max(0, v) })} />
          </div>
          <label className="v-field"><span>Blend</span>
            <select value={object.blend || 'normal'} onChange={(e) => update({ blend: e.target.value })}>
              {['normal', 'multiply', 'screen', 'overlay', 'lighten', 'darken', 'color-dodge', 'soft-light'].map((b) => <option key={b}>{b}</option>)}
            </select>
          </label>

          <Section title="Fill">
            <label className="v-field"><span>Type</span>
              <select value={object.fill?.type || 'solid'} onChange={(e) => updateFill({ type: e.target.value })}>
                <option value="solid">Solid</option><option value="linear">Linear gradient</option><option value="radial">Radial gradient</option>
              </select>
            </label>
            {object.fill?.type === 'solid' ? (
              <Color label="Color" value={object.fill?.color} onChange={(v) => updateFill({ color: v })} />
            ) : (
              <>
                <Color label="Stop 1" value={object.fill?.stops?.[0] || '#22d3ee'} onChange={(v) => updateFill({ stops: [v, object.fill?.stops?.[1] || '#3b82f6'] })} />
                <Color label="Stop 2" value={object.fill?.stops?.[1] || '#3b82f6'} onChange={(v) => updateFill({ stops: [object.fill?.stops?.[0] || '#22d3ee', v] })} />
                <Num label="Angle" value={object.fill?.angle || 135} onChange={(v) => updateFill({ angle: v })} />
              </>
            )}
          </Section>

          <Section title="Stroke">
            <Color label="Color" value={object.stroke?.color || 'transparent'} onChange={(v) => updateStroke({ color: v })} />
            <div className="v-grid2">
              <Num label="Width" value={object.stroke?.width || 0} min={0} onChange={(v) => updateStroke({ width: v })} />
              <label className="v-field"><span>Align</span>
                <select value={object.stroke?.align || 'center'} onChange={(e) => updateStroke({ align: e.target.value })}>
                  <option value="center">Center</option><option value="inside">Inside</option><option value="outside">Outside</option>
                </select>
              </label>
            </div>
          </Section>

          <Section title="Corner radius">
            <label className="v-check"><input type="checkbox" checked={object.radii?.linked !== false} onChange={(e) => {
              const linked = e.target.checked;
              updateRadii({ linked, tr: linked ? object.radii?.tl : object.radii?.tr, br: linked ? object.radii?.tl : object.radii?.br, bl: linked ? object.radii?.tl : object.radii?.bl });
            }} /> Link all corners</label>
            <div className="v-grid4">
              <Num label="TL" value={object.radii?.tl || 0} min={0} onChange={(v) => updateRadii({ tl: v, ...(object.radii?.linked !== false ? { tr: v, br: v, bl: v } : {}) })} />
              <Num label="TR" value={object.radii?.tr || 0} min={0} onChange={(v) => updateRadii({ tr: v, ...(object.radii?.linked !== false ? { tl: v, br: v, bl: v } : {}) })} />
              <Num label="BR" value={object.radii?.br || 0} min={0} onChange={(v) => updateRadii({ br: v, ...(object.radii?.linked !== false ? { tl: v, tr: v, bl: v } : {}) })} />
              <Num label="BL" value={object.radii?.bl || 0} min={0} onChange={(v) => updateRadii({ bl: v, ...(object.radii?.linked !== false ? { tl: v, tr: v, br: v } : {}) })} />
            </div>
          </Section>

          <Section title="Shadow & effects">
            <label className="v-check"><input type="checkbox" checked={object.shadow?.enabled} onChange={(e) => updateShadow({ enabled: e.target.checked })} /> Drop shadow</label>
            {object.shadow?.enabled && (
              <>
                <div className="v-grid3"><Num label="X" value={object.shadow?.x} onChange={(v) => updateShadow({ x: v })} /><Num label="Y" value={object.shadow?.y} onChange={(v) => updateShadow({ y: v })} /><Num label="Blur" value={object.shadow?.blur} min={0} onChange={(v) => updateShadow({ blur: v })} /></div>
                <Color label="Shadow color" value={object.shadow?.color} onChange={(v) => updateShadow({ color: v })} />
              </>
            )}
          </Section>

          <Section title="Layout">
            <div className="v-align-row">
              {['left', 'center', 'right'].map((a) => <button key={a} onClick={() => {
                const parentW = component.config.w;
                update({ x: a === 'left' ? 0 : a === 'right' ? parentW - object.w : (parentW - object.w) / 2 });
              }}>{a}</button>)}
            </div>
            <div className="v-align-row">
              {['top', 'middle', 'bottom'].map((a) => <button key={a} onClick={() => {
                const parentH = component.config.h;
                update({ y: a === 'top' ? 0 : a === 'bottom' ? parentH - object.h : (parentH - object.h) / 2 });
              }}>{a}</button>)}
            </div>
          </Section>
        </div>
      )}

      {tab === 'text' && (
        <div className="v-fields">
          <label className="v-field"><span>Content</span>
            <textarea value={object.text?.content || ''} onChange={(e) => updateText({ content: e.target.value })} />
          </label>
          <label className="v-field"><span>Search data field</span>
            <input value={bindingQuery} onChange={(e) => setBindingQuery(e.target.value)} placeholder="score.runs…" />
          </label>
          <div className="v-binding-list">
            {filteredBindings.map(([path, label]) => (
              <button key={path} onClick={() => updateText({ content: `{{${path}}}` })} title={path}>{label}</button>
            ))}
          </div>
          <div className="v-grid2">
            <label className="v-field"><span>Prefix</span><input value={object.text?.prefix || ''} onChange={(e) => updateText({ prefix: e.target.value })} /></label>
            <label className="v-field"><span>Suffix</span><input value={object.text?.suffix || ''} onChange={(e) => updateText({ suffix: e.target.value })} /></label>
          </div>
          <label className="v-field"><span>Fallback</span><input value={object.text?.fallback || ''} onChange={(e) => updateText({ fallback: e.target.value })} /></label>
          <div className="v-grid2">
            <label className="v-field"><span>If field</span><input value={object.text?.condition?.field || ''} onChange={(e) => updateText({ condition: { ...(object.text?.condition || {}), field: e.target.value } })} /></label>
            <label className="v-field"><span>Condition</span>
              <select value={object.text?.condition?.op || 'truthy'} onChange={(e) => updateText({ condition: { ...(object.text?.condition || {}), op: e.target.value } })}>
                {['truthy', 'falsy', 'eq', 'neq', 'gt', 'lt'].map((op) => <option key={op}>{op}</option>)}
              </select>
            </label>
          </div>
          <label className="v-field"><span>Value</span><input value={object.text?.condition?.value || ''} onChange={(e) => updateText({ condition: { ...(object.text?.condition || {}), value: e.target.value } })} /></label>
          <label className="v-field"><span>Font family</span><input value={object.text?.fontFamily || ''} onChange={(e) => updateText({ fontFamily: e.target.value })} /></label>
          <div className="v-grid3">
            <Num label="Size" value={object.text?.fontSize} onChange={(v) => updateText({ fontSize: v })} />
            <Num label="Weight" value={object.text?.weight} step={100} onChange={(v) => updateText({ weight: v })} />
            <Num label="Line height" value={object.text?.lineHeight} step={0.05} onChange={(v) => updateText({ lineHeight: v })} />
          </div>
          <div className="v-grid3">
            <Num label="Spacing" value={object.text?.letterSpacing} step={0.1} onChange={(v) => updateText({ letterSpacing: v })} />
            <label className="v-field"><span>Align</span><select value={object.text?.align || 'left'} onChange={(e) => updateText({ align: e.target.value })}><option>left</option><option>center</option><option>right</option></select></label>
            <label className="v-field"><span>Case</span><select value={object.text?.transform || 'none'} onChange={(e) => updateText({ transform: e.target.value })}><option>none</option><option>uppercase</option><option>lowercase</option></select></label>
          </div>
          <Color label="Text color" value={object.text?.color} onChange={(v) => updateText({ color: v })} />
        </div>
      )}

      {tab === 'image' && (
        <div className="v-fields">
          <label className="v-field"><span>Image URL / data URL</span><input value={object.image?.src || ''} onChange={(e) => update({ image: { ...object.image, src: e.target.value } })} /></label>
          <label className="v-field"><span>Fit</span><select value={object.image?.fit || 'cover'} onChange={(e) => update({ image: { ...object.image, fit: e.target.value } })}><option>cover</option><option>contain</option></select></label>
          <input type="file" accept="image/png,image/jpeg,image/webp,image/svg+xml" onChange={(e) => {
            const file = e.target.files?.[0];
            if (!file) return;
            if (file.size > 2_000_000) { notify('Image must be under 2 MB'); return; }
            const reader = new FileReader();
            reader.onload = () => update({ image: { ...object.image, src: String(reader.result) } });
            reader.readAsDataURL(file);
          }} />
        </div>
      )}

      {tab === 'motion' && (
        <div className="v-fields">
          <div className="v-grid2">
            <label className="v-field"><span>Entrance</span><select value={object.animation?.in || 'fade-up'} onChange={(e) => updateAnimation({ in: e.target.value })}>{['fade-up', 'fade-in', 'slide-in', 'slide-left', 'slide-right', 'zoom-in', 'pop', 'wipe', 'glow', 'none'].map((v) => <option key={v}>{v}</option>)}</select></label>
            <label className="v-field"><span>Exit</span><select value={object.animation?.out || 'fade-out'} onChange={(e) => updateAnimation({ out: e.target.value })}>{['fade-out', 'fade-up', 'slide-out', 'zoom-out', 'none'].map((v) => <option key={v}>{v}</option>)}</select></label>
          </div>
          <div className="v-grid3">
            <Num label="Duration" value={object.animation?.duration} min={0} onChange={(v) => updateAnimation({ duration: v })} />
            <Num label="Delay" value={object.animation?.delay} min={0} onChange={(v) => updateAnimation({ delay: v })} />
            <label className="v-field"><span>Easing</span><select value={object.animation?.easing || 'ease-out'} onChange={(e) => updateAnimation({ easing: e.target.value })}>{EASINGS.map((e) => <option key={e}>{e}</option>)}</select></label>
          </div>
          <label className="v-field"><span>Custom cubic-bezier</span><input placeholder="cubic-bezier(.22,1,.36,1)" value={object.animation?.easing?.startsWith('cubic-bezier') ? object.animation.easing : ''} onChange={(e) => updateAnimation({ easing: e.target.value })} /></label>
          <div className="v-grid4">
            {(() => {
              const match = String(object.animation?.easing || '').match(/cubic-bezier\(([^)]+)\)/);
              const values = match ? match[1].split(',').map(Number) : [0.22, 1, 0.36, 1];
              return ['x1', 'y1', 'x2', 'y2'].map((label, index) => (
                <Num key={label} label={label} value={values[index]} step={0.01} onChange={(v) => {
                  const next = [...values];
                  next[index] = v;
                  updateAnimation({ easing: `cubic-bezier(${next.join(',')})` });
                }} />
              ));
            })()}
          </div>
          <label className="v-field"><span>Event trigger</span><select value={object.trigger || ''} onChange={(e) => update({ trigger: e.target.value })}><option value="">None</option>{['four', 'six', 'wicket', 'newBatter', 'newBowler', 'partnership', 'fifty', 'hundred', 'inningsBreak', 'matchResult'].map((v) => <option key={v}>{v}</option>)}</select></label>
          <button onClick={() => onPreviewMotion(object)}>Preview animation</button>

          <Section title="Keyframes">
            <button onClick={addKeyframe}>+ Add keyframe</button>
            {(object.keyframes || []).map((k) => (
              <div className="v-keyframe" key={k.id}>
                <Num label="%" value={k.time} min={0} max={100} onChange={(v) => updateKeyframe(k.id, { time: v })} />
                <label className="v-field"><span>Property</span><select value={k.property} onChange={(e) => updateKeyframe(k.id, { property: e.target.value })}>{['opacity', 'translateX', 'translateY', 'scale', 'rotation', 'blur'].map((p) => <option key={p}>{p}</option>)}</select></label>
                <Num label="Value" value={k.value} onChange={(v) => updateKeyframe(k.id, { value: v })} />
                <label className="v-field"><span>Ease</span><select value={k.easing || 'ease-out'} onChange={(e) => updateKeyframe(k.id, { easing: e.target.value })}>{['linear', 'ease', 'ease-in', 'ease-out', 'ease-in-out'].map((p) => <option key={p}>{p}</option>)}</select></label>
                <button className="danger" onClick={() => removeKeyframe(k.id)}>×</button>
              </div>
            ))}
            {!(object.keyframes || []).length && <p className="muted small">No keyframes. The entrance preset still applies.</p>}
          </Section>
        </div>
      )}

      {tab === 'code' && (
        <div className="v-fields">
          <p className="muted small">Advanced component code. Vector objects stay as the visual source; HTML is used only when the component has no objects.</p>
          <label className="v-field"><span>HTML</span><textarea className="v-code" value={component.config.html || ''} onChange={(e) => setComponent({ ...component, config: { ...component.config, html: e.target.value } })} /></label>
          <label className="v-field"><span>CSS</span><textarea className="v-code" value={component.config.css || ''} onChange={(e) => setComponent({ ...component, config: { ...component.config, css: e.target.value } })} /></label>
          <label className="v-field"><span>JS (sandboxed)</span><textarea className="v-code" value={component.config.js || ''} onChange={(e) => setComponent({ ...component, config: { ...component.config, js: e.target.value } })} /></label>
        </div>
      )}
    </aside>
  );
}

export default function VectorThemeEditor({ base, theme, onBack, notify }) {
  const [components, setComponents] = useState(theme.components || []);
  const [name, setName] = useState(theme.name);
  const [tokens, setTokens] = useState(theme.tokens || {});
  const [canvas, setCanvas] = useState(theme.canvas || { width: 1920, height: 1080, background: 'transparent' });
  const [selectedKey, setSelectedKey] = useState(theme.components?.[0]?.key || null);
  const [selectedIds, setSelectedIds] = useState([]);
  const [tool, setTool] = useState('select');
  const [zoom, setZoom] = useState(0.4);
  const [grid, setGrid] = useState(true);
  const [snap, setSnap] = useState(true);
  const [leftTab, setLeftTab] = useState('components');
  const [assets, setAssets] = useState([]);
  const [clipboard, setClipboard] = useState([]);
  const [preview, setPreview] = useState(null);
  const [previewMotion, setPreviewMotion] = useState(null);
  const [versions, setVersions] = useState(null);
  const [liveCtx, setLiveCtx] = useState(null);
  const [saving, setSaving] = useState(false);
  const past = useRef([]);
  const future = useRef([]);
  const dirty = useRef(false);
  const saveTimer = useRef(null);
  const savingRef = useRef(false);
  const componentsRef = useRef(components);
  useEffect(() => { componentsRef.current = components; }, [components]);

  const selectedComponent = components.find((c) => c.key === selectedKey) || null;
  const objects = selectedComponent?.config?.objects || [];
  const selectedObject = objects.find((o) => o.id === selectedIds[0]) || null;
  const ctx = liveCtx || SAMPLE;

  const pushHistory = useCallback(() => {
    past.current.push(clone(components));
    if (past.current.length > 60) past.current.shift();
    future.current = [];
  }, [components]);

  const undo = () => {
    if (!past.current.length) return;
    future.current.push(clone(components));
    setComponents(past.current.pop());
    setSelectedIds([]);
  };
  const redo = () => {
    if (!future.current.length) return;
    past.current.push(clone(components));
    setComponents(future.current.pop());
    setSelectedIds([]);
  };

  const setObjects = useCallback((updater) => {
    if (!selectedComponent) return;
    setComponents((prev) => prev.map((c) => {
      if (c.key !== selectedComponent.key) return c;
      const current = c.config?.objects || [];
      const next = typeof updater === 'function' ? updater(current) : updater;
      return { ...c, config: { ...c.config, objects: next } };
    }));
    dirty.current = true;
  }, [selectedComponent]);

  const setComponent = (next) => {
    setComponents((prev) => prev.map((c) => (c.key === selectedComponent?.key ? next : c)));
    dirty.current = true;
  };

  const addObject = (type) => {
    const object = newObject(type, 80, 80);
    if (type === 'text') object.text = { ...object.text, content: 'Live score {{score.runs}}' };
    if (type === 'image') object.image = { ...object.image, src: '' };
    pushHistory();
    setObjects((prev) => [...prev, object]);
    setSelectedIds([object.id]);
    setTool('select');
  };

  const duplicateObjects = () => {
    if (!selectedIds.length) return;
    pushHistory();
    const copies = objects.filter((o) => selectedIds.includes(o.id)).map((o) => ({ ...clone(o), id: uid(), x: o.x + 24, y: o.y + 24 }));
    setObjects((prev) => [...prev, ...copies]);
    setSelectedIds(copies.map((o) => o.id));
  };

  const deleteObjects = () => {
    if (!selectedIds.length) return;
    pushHistory();
    setObjects((prev) => prev.filter((o) => !selectedIds.includes(o.id)));
    setSelectedIds([]);
  };

  const moveLayer = (id, direction) => {
    pushHistory();
    setObjects((prev) => {
      const index = prev.findIndex((o) => o.id === id);
      const target = index + direction;
      if (index < 0 || target < 0 || target >= prev.length) return prev;
      const next = [...prev];
      [next[index], next[target]] = [next[target], next[index]];
      return next;
    });
  };

  const groupObjects = () => {
    if (selectedIds.length < 2) return;
    const kids = objects.filter((o) => selectedIds.includes(o.id));
    const minX = Math.min(...kids.map((o) => o.x));
    const minY = Math.min(...kids.map((o) => o.y));
    const maxX = Math.max(...kids.map((o) => o.x + o.w));
    const maxY = Math.max(...kids.map((o) => o.y + o.h));
    const group = newObject('group', minX, minY, {
      w: maxX - minX,
      h: maxY - minY,
      children: kids.map((o) => ({ ...clone(o), x: o.x - minX, y: o.y - minY })),
    });
    pushHistory();
    setObjects((prev) => [...prev.filter((o) => !selectedIds.includes(o.id)), group]);
    setSelectedIds([group.id]);
  };

  const ungroup = () => {
    const group = objects.find((o) => o.id === selectedIds[0] && o.type === 'group');
    if (!group) return;
    pushHistory();
    const kids = group.children.map((o) => ({ ...clone(o), x: o.x + group.x, y: o.y + group.y }));
    setObjects((prev) => [...prev.filter((o) => o.id !== group.id), ...kids]);
    setSelectedIds(kids.map((o) => o.id));
  };

  const copy = () => setClipboard(clone(objects.filter((o) => selectedIds.includes(o.id))));
  const paste = () => {
    if (!clipboard.length) return;
    pushHistory();
    const copies = clipboard.map((o) => ({ ...clone(o), id: uid(), x: o.x + 24, y: o.y + 24 }));
    setObjects((prev) => [...prev, ...copies]);
    setSelectedIds(copies.map((o) => o.id));
  };

  const save = useCallback(async () => {
    if (savingRef.current) {
      dirty.current = true;
      return;
    }
    savingRef.current = true;
    setSaving(true);
    dirty.current = false;
    try {
      const payload = componentsRef.current;
      await api(base, `/admin/themes/${theme.id}/components`, {
        method: 'PUT',
        body: JSON.stringify({
          components: payload.map((c, i) => ({ key: c.key, name: c.name, type: c.type, config: c.config, sortOrder: i })),
        }),
      });
      await api(base, `/admin/themes/${theme.id}`, {
        method: 'PATCH',
        body: JSON.stringify({ name, tokens, canvas }),
      });
      notify('Theme saved');
    } catch (err) {
      notify(err.message);
    } finally {
      savingRef.current = false;
      setSaving(false);
      if (dirty.current) {
        saveTimer.current = setTimeout(() => save(), 700);
      }
    }
  }, [base, theme.id, name, tokens, canvas, notify]);

  useEffect(() => {
    if (!dirty.current) return;
    clearTimeout(saveTimer.current);
    saveTimer.current = setTimeout(() => { save().catch(() => {}); }, 1400);
    return () => clearTimeout(saveTimer.current);
  }, [components, name, tokens, canvas, save]);

  useEffect(() => {
    const onKey = (e) => {
      const tag = e.target?.tagName;
      if (['INPUT', 'TEXTAREA', 'SELECT'].includes(tag)) return;
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'z') { e.preventDefault(); undo(); }
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'y') { e.preventDefault(); redo(); }
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'c') { e.preventDefault(); copy(); }
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'v') { e.preventDefault(); paste(); }
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'd') { e.preventDefault(); duplicateObjects(); }
      if (e.key === 'Delete' || e.key === 'Backspace') { e.preventDefault(); deleteObjects(); }
      if (['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'].includes(e.key) && selectedIds.length) {
        e.preventDefault();
        const d = e.shiftKey ? 10 : 1;
        pushHistory();
        setObjects((prev) => prev.map((o) => selectedIds.includes(o.id) ? { ...o, x: o.x + (e.key === 'ArrowLeft' ? -d : e.key === 'ArrowRight' ? d : 0), y: o.y + (e.key === 'ArrowUp' ? -d : e.key === 'ArrowDown' ? d : 0) } : o));
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  });

  const loadAssets = useCallback(async () => {
    try {
      const list = await api(base, `/admin/themes/${theme.id}/assets`);
      setAssets(list || []);
    } catch (err) {
      notify(err.message);
    }
  }, [base, theme.id, notify]);

  useEffect(() => { if (leftTab === 'assets') loadAssets(); }, [leftTab, loadAssets]);

  const addImageAt = (point) => {
    const object = newObject('image', point.x, point.y);
    pushHistory();
    setObjects((prev) => [...prev, object]);
    setSelectedIds([object.id]);
  };

  const previewLive = async () => {
    try {
      const res = await fetch(`${base}/api/live`);
      const list = await res.json();
      const m = Array.isArray(list) && list[0];
      if (!m) { notify('No live matches yet'); return; }
      setLiveCtx({
        ...SAMPLE,
        ...m,
        match: { ...SAMPLE.match, ...m, venue: m.venue || SAMPLE.match.venue },
        inning: { label: m.inningsLabel || '1ST INNINGS' },
        battingTeam: m.battingTeamId === m.teamA?.id ? m.teamA : m.teamB,
        bowlingTeam: m.battingTeamId === m.teamA?.id ? m.teamB : m.teamA,
      });
      notify('Live match preview loaded');
    } catch (err) {
      notify(err.message);
    }
  };

  const changeCanvas = (width, height) => {
    setCanvas({ ...canvas, width, height });
    if (selectedComponent) {
      setComponent({ ...selectedComponent, config: { ...selectedComponent.config, w: width, h: height } });
    }
  };

  return (
    <div className="v-editor">
      <div className="v-topbar">
        <button onClick={onBack}>← Themes</button>
        <input className="v-name" value={name} onChange={(e) => { dirty.current = true; setName(e.target.value); }} />
        <span className={`badge ${theme.status}`}>{theme.status}</span>
        <select value={`${canvas.width}x${canvas.height}`} onChange={(e) => {
          const [w, h] = e.target.value.split('x').map(Number);
          changeCanvas(w, h);
        }}>
          {CANVASES.map(([w, h, label]) => <option key={label} value={`${w}x${h}`}>{label}</option>)}
        </select>
        <button onClick={undo} title="Undo">↶</button>
        <button onClick={redo} title="Redo">↷</button>
        <span className="v-zoom">{Math.round(zoom * 100)}%</span>
        <select value={zoom} onChange={(e) => setZoom(Number(e.target.value))}>
          {[0.15, 0.25, 0.4, 0.5, 0.75, 1].map((z) => <option key={z} value={z}>{Math.round(z * 100)}%</option>)}
        </select>
        <label className="v-check"><input type="checkbox" checked={grid} onChange={(e) => setGrid(e.target.checked)} /> Grid</label>
        <label className="v-check"><input type="checkbox" checked={snap} onChange={(e) => setSnap(e.target.checked)} /> Snap</label>
        <div style={{ marginLeft: 'auto', display: 'flex', gap: 6 }}>
          <button onClick={previewLive}>Live data</button>
          <button onClick={() => setPreview({ vector: true })}>Preview</button>
          <button onClick={async () => { try { setVersions(await api(base, `/admin/themes/${theme.id}/versions`)); } catch (err) { notify(err.message); } }}>Versions</button>
          <button onClick={async () => { try { await save(); await api(base, `/admin/themes/${theme.id}/publish`, { method: 'POST' }); notify('Published'); onBack(); } catch (err) { notify(err.message); } }} className="primary" disabled={saving}>Publish</button>
          <button onClick={save} disabled={saving}>{saving ? 'Saving…' : 'Save'}</button>
        </div>
      </div>

      <div className="v-toolstrip">
        {TOOLS.map(([id, label, glyph]) => (
          <button key={id} className={tool === id ? 'active' : ''} onClick={() => { setTool(id); if (id === 'image') addImageAt({ x: 100, y: 100 }); }} title={label}>{glyph}</button>
        ))}
        <span className="v-divider" />
        <button onClick={duplicateObjects} title="Duplicate">Duplicate</button>
        <button onClick={deleteObjects} title="Delete">Delete</button>
        <button onClick={groupObjects} title="Group">Group</button>
        <button onClick={ungroup} title="Ungroup">Ungroup</button>
        <button onClick={() => { if (selectedIds.length) setObjects((prev) => prev.map((o) => selectedIds.includes(o.id) ? { ...o, locked: !o.locked } : o)); }}>Lock</button>
      </div>

      <div className="v-main">
        <aside className="v-left">
          <div className="v-left-tabs">
            {['components', 'layers', 'assets', 'tokens'].map((t) => <button key={t} className={leftTab === t ? 'active' : ''} onClick={() => setLeftTab(t)}>{t}</button>)}
          </div>

          {leftTab === 'components' && (
            <div className="v-list">
              {components.map((c) => (
                <button key={c.key} className={`v-list-item ${c.key === selectedKey ? 'active' : ''}`} onClick={() => { setSelectedKey(c.key); setSelectedIds([]); }}>
                  <span>{c.name}</span><small>{c.type}</small>
                </button>
              ))}
              <button className="v-add" onClick={async () => {
                const key = `graphic_${Date.now().toString(36)}`;
                const component = { id: `new_${key}`, key, name: 'New graphic', type: 'custom', sortOrder: components.length, config: { x: 80, y: 80, w: canvas.width, h: canvas.height, z: 20, visible: true, objects: [], html: '', css: '', js: '' } };
                setComponents((prev) => [...prev, component]);
                setSelectedKey(key);
                dirty.current = true;
              }}>+ New component</button>
            </div>
          )}

          {leftTab === 'layers' && (
            <div className="v-list">
              {objects.slice().reverse().map((o) => (
                <div key={o.id} className={`v-layer ${selectedIds.includes(o.id) ? 'active' : ''}`} onClick={(e) => setSelectedIds(e.shiftKey ? [...new Set([...selectedIds, o.id])] : [o.id])}>
                  <button onClick={(e) => { e.stopPropagation(); setObjects((prev) => prev.map((x) => x.id === o.id ? { ...x, hidden: !x.hidden } : x)); }}>{o.hidden ? '◌' : '◉'}</button>
                  <span
                    title="Double-click to rename"
                    onDoubleClick={(e) => {
                      e.stopPropagation();
                      const name = window.prompt('Layer name', o.name);
                      if (name) setObjects((prev) => prev.map((x) => x.id === o.id ? { ...x, name } : x));
                    }}
                  >{o.name}</span>
                  <small>{o.type}</small>
                  <button title="Bring forward" onClick={(e) => { e.stopPropagation(); moveLayer(o.id, 1); }}>↑</button>
                  <button title="Send backward" onClick={(e) => { e.stopPropagation(); moveLayer(o.id, -1); }}>↓</button>
                  <button onClick={(e) => { e.stopPropagation(); setObjects((prev) => prev.map((x) => x.id === o.id ? { ...x, locked: !x.locked } : x)); }}>{o.locked ? '🔒' : '🔓'}</button>
                </div>
              ))}
              {!objects.length && <p className="muted small">No layers yet. Pick a shape tool.</p>}
            </div>
          )}

          {leftTab === 'assets' && (
            <div className="v-list">
              <input type="file" accept="image/png,image/jpeg,image/webp,image/svg+xml" onChange={async (e) => {
                const file = e.target.files?.[0];
                if (!file) return;
                if (file.size > 2_000_000) { notify('Asset must be under 2 MB'); return; }
                const reader = new FileReader();
                reader.onload = async () => {
                  try {
                    await api(base, `/admin/themes/${theme.id}/assets`, { method: 'POST', body: JSON.stringify({ name: file.name, mime: file.type, dataUrl: String(reader.result) }) });
                    notify('Asset uploaded');
                    loadAssets();
                  } catch (err) { notify(err.message); }
                };
                reader.readAsDataURL(file);
              }} />
              {assets.map((asset) => (
                <button key={asset.id} className="v-asset" onClick={() => {
                  const object = newObject('image', 100, 100, { image: { src: asset.dataUrl, fit: 'cover' }, name: asset.name });
                  pushHistory();
                  setObjects((prev) => [...prev, object]);
                  setSelectedIds([object.id]);
                }}>
                  <img src={asset.dataUrl} alt="" />
                  <span>{asset.name}</span>
                </button>
              ))}
              {!assets.length && <p className="muted small">Upload PNG, JPG, WebP or SVG up to 2 MB.</p>}
            </div>
          )}

          {leftTab === 'tokens' && (
            <div className="v-list">
              <p className="muted small">Global tokens inherit into HTML components and can be referenced as <code>var(--tr-primary)</code>.</p>
              {[
                ['primary', 'Primary'], ['secondary', 'Secondary'], ['accent', 'Accent'],
                ['text', 'Text'], ['muted', 'Muted'], ['panel', 'Panel'], ['border', 'Border'],
              ].map(([key, label]) => (
                <label className="v-field" key={key}>
                  <span>{label}</span>
                  <div className="v-token">
                    <input type="color" value={/^#([0-9a-f]{6})$/i.test(tokens[key] || '') ? tokens[key] : '#22d3ee'} onChange={(e) => { dirty.current = true; setTokens({ ...tokens, [key]: e.target.value }); }} />
                    <input value={tokens[key] || ''} onChange={(e) => { dirty.current = true; setTokens({ ...tokens, [key]: e.target.value }); }} />
                  </div>
                </label>
              ))}
              <Num label="Radius" value={tokens.radius ?? 12} onChange={(v) => { dirty.current = true; setTokens({ ...tokens, radius: v }); }} />
              <label className="v-field"><span>Font family</span><input value={tokens.font || ''} onChange={(e) => { dirty.current = true; setTokens({ ...tokens, font: e.target.value }); }} /></label>
              <label className="v-field"><span>Shadow</span><input value={tokens.shadow || ''} onChange={(e) => { dirty.current = true; setTokens({ ...tokens, shadow: e.target.value }); }} /></label>
              <label className="v-field"><span>Spacing</span><input value={tokens.spacing || ''} onChange={(e) => { dirty.current = true; setTokens({ ...tokens, spacing: e.target.value }); }} /></label>
            </div>
          )}
        </aside>

        <main className="v-canvas-wrap">
          {selectedComponent ? (
            <>
              {objects.length === 0 && selectedComponent.config?.html && (
                <div className="v-html-note">HTML graphic preview · add a shape to start vector editing, or edit HTML/CSS in the inspector.</div>
              )}
              <VectorCanvas
              component={selectedComponent}
              objects={objects}
              setObjects={setObjects}
              selectedIds={selectedIds}
              setSelectedIds={setSelectedIds}
              tool={tool}
              setTool={setTool}
              zoom={zoom}
              grid={grid}
              snap={snap}
              ctx={ctx}
              onHistory={pushHistory}
              onImageRequest={addImageAt}
            />
            </>
          ) : (
            <p className="muted">Select a component.</p>
          )}
        </main>

        {selectedObject ? (
          <ObjectInspector
            object={selectedObject}
            objects={objects}
            setObjects={setObjects}
            component={selectedComponent}
            setComponent={setComponent}
            base={base}
            notify={notify}
            ctx={ctx}
            onPreviewMotion={setPreviewMotion}
          />
        ) : (
          <aside className="v-inspector">
            <div className="v-inspector-head"><strong>Component</strong></div>
            <div className="v-fields">
              <label className="v-field"><span>Name</span><input value={selectedComponent?.name || ''} onChange={(e) => setComponent({ ...selectedComponent, name: e.target.value })} /></label>
              <div className="v-grid2"><Num label="W" value={selectedComponent?.config?.w} onChange={(v) => setComponent({ ...selectedComponent, config: { ...selectedComponent.config, w: v } })} /><Num label="H" value={selectedComponent?.config?.h} onChange={(v) => setComponent({ ...selectedComponent, config: { ...selectedComponent.config, h: v } })} /></div>
              <div className="v-grid2"><Num label="X" value={selectedComponent?.config?.x} onChange={(v) => setComponent({ ...selectedComponent, config: { ...selectedComponent.config, x: v } })} /><Num label="Y" value={selectedComponent?.config?.y} onChange={(v) => setComponent({ ...selectedComponent, config: { ...selectedComponent.config, y: v } })} /></div>
              <label className="v-check"><input type="checkbox" checked={selectedComponent?.config?.visible !== false} onChange={(e) => setComponent({ ...selectedComponent, config: { ...selectedComponent.config, visible: e.target.checked } })} /> Visible on broadcast</label>
              <p className="muted small">Select an object to edit its design, text, image, motion and data binding.</p>
              <Section title="Component HTML / CSS / JS">
                <label className="v-field"><span>HTML</span><textarea className="v-code" value={selectedComponent?.config?.html || ''} onChange={(e) => setComponent({ ...selectedComponent, config: { ...selectedComponent.config, html: e.target.value } })} /></label>
                <label className="v-field"><span>CSS</span><textarea className="v-code" value={selectedComponent?.config?.css || ''} onChange={(e) => setComponent({ ...selectedComponent, config: { ...selectedComponent.config, css: e.target.value } })} /></label>
                <label className="v-field"><span>JS (sandboxed)</span><textarea className="v-code" value={selectedComponent?.config?.js || ''} onChange={(e) => setComponent({ ...selectedComponent, config: { ...selectedComponent.config, js: e.target.value } })} /></label>
              </Section>
            </div>
          </aside>
        )}
      </div>

      {preview && (
        <div className="v-modal" onClick={() => setPreview(null)}>
          <div className="v-preview" onClick={(e) => e.stopPropagation()}>
            <div className="v-preview-head"><strong>Preview · {name}</strong><button onClick={() => setPreview(null)}>Close</button></div>
            <div className="v-preview-stage">
              {selectedComponent && (
                <VectorCanvas component={selectedComponent} objects={objects} setObjects={() => {}} selectedIds={[]} setSelectedIds={() => {}} tool="select" zoom={0.6} grid={false} snap={false} ctx={ctx} preview />
              )}
            </div>
          </div>
        </div>
      )}

      {previewMotion && (
        <div className="v-modal" onClick={() => setPreviewMotion(null)}>
          <div className="v-preview" onClick={(e) => e.stopPropagation()}>
            <div className="v-preview-head"><strong>Motion preview · {previewMotion.name}</strong><button onClick={() => setPreviewMotion(null)}>Close</button></div>
            <div className="v-preview-stage">
              <VectorCanvas component={selectedComponent} objects={objects.map((o) => o.id === previewMotion.id ? { ...o, animation: previewMotion.animation } : o)} setObjects={() => {}} selectedIds={[]} setSelectedIds={() => {}} tool="select" zoom={0.6} grid={false} snap={false} ctx={ctx} preview />
            </div>
          </div>
        </div>
      )}

      {versions && (
        <div className="v-modal" onClick={() => setVersions(null)}>
          <div className="v-preview" onClick={(e) => e.stopPropagation()}>
            <div className="v-preview-head"><strong>Version history</strong><button onClick={() => setVersions(null)}>Close</button></div>
            {versions.map((v) => (
              <div className="list-row" key={v.id}><span>v{v.version} · {fmtDate(v.created_at)}</span><span className={`badge ${v.status}`}>{v.status}</span></div>
            ))}
          </div>
        </div>
      )}
    </div>
  );
}
