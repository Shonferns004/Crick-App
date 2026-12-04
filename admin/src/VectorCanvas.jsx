import { useEffect, useMemo, useRef, useState } from 'react';
import {
  clone,
  keyframesCss,
  newObject,
  radiusPath,
  resolveText,
  SAMPLE,
  uid,
  get,
} from './themeModel.js';

const HANDLES = [
  ['nw', 0, 0], ['n', 0.5, 0], ['ne', 1, 0],
  ['e', 1, 0.5], ['se', 1, 1], ['s', 0.5, 1],
  ['sw', 0, 1], ['w', 0, 0.5],
];

const rotatePoint = (x, y, cx, cy, deg) => {
  const rad = (Number(deg) * Math.PI) / 180;
  const dx = x - cx;
  const dy = y - cy;
  return { x: cx + dx * Math.cos(rad) - dy * Math.sin(rad), y: cy + dx * Math.sin(rad) + dy * Math.cos(rad) };
};

const objectCenter = (o) => ({ x: (Number(o.x) || 0) + (Number(o.w) || 0) / 2, y: (Number(o.y) || 0) + (Number(o.h) || 0) / 2 });

const pathFromPoints = (points, closed) => {
  if (!points.length) return '';
  const p = (pt) => `${Number(pt.x).toFixed(2)} ${Number(pt.y).toFixed(2)}`;
  const c = (pt) => `${Number(pt.outX ?? pt.x).toFixed(2)} ${Number(pt.outY ?? pt.y).toFixed(2)} ${Number(pt.inX ?? pt.x).toFixed(2)} ${Number(pt.inY ?? pt.y).toFixed(2)}`;
  let d = `M ${p(points[0])}`;
  for (let i = 0; i < points.length - 1; i++) {
    d += ` C ${c(points[i])} ${p(points[i + 1])}`;
  }
  if (closed) d += ` C ${c(points[points.length - 1])} ${p(points[0])} Z`;
  return d;
};

const fillOf = (o, defs) => {
  const fill = o.fill || {};
  if (fill.type === 'linear' || fill.type === 'radial') {
    const id = `grad-${o.id}`;
    const stops = Array.isArray(fill.stops) ? fill.stops : [fill.color || '#22d3ee', '#3b82f6'];
    if (fill.type === 'linear') {
      defs.push(
        <linearGradient key={id} id={id} x1="0%" y1="0%" x2="100%" y2="100%">
          <stop offset="0%" stopColor={stops[0]} />
          <stop offset="100%" stopColor={stops[1] || stops[0]} />
        </linearGradient>,
      );
    } else {
      defs.push(
        <radialGradient key={id} id={id}>
          <stop offset="0%" stopColor={stops[0]} />
          <stop offset="100%" stopColor={stops[1] || stops[0]} />
        </radialGradient>,
      );
    }
    return `url(#${id})`;
  }
  return fill.color || 'transparent';
};

const filterOf = (o, defs) => {
  const shadow = o.shadow || {};
  const blur = Number(o.blur) || 0;
  if (!shadow.enabled && !blur) return undefined;
  const id = `fx-${o.id}`;
  defs.push(
    <filter key={id} id={id} x="-60%" y="-60%" width="220%" height="220%">
      {shadow.enabled && (
        <feDropShadow
          dx={Number(shadow.x) || 0}
          dy={Number(shadow.y) || 0}
          stdDeviation={Number(shadow.blur) || 0}
          floodColor={shadow.color || 'rgba(0,0,0,.45)'}
        />
      )}
      {blur > 0 && <feGaussianBlur stdDeviation={blur} />}
    </filter>,
  );
  return `url(#${id})`;
};

const textAlign = (value) => ({ left: 'left', center: 'center', right: 'right' }[value] || 'left');

function ObjectNode({ object, selected, onSelect, onStart, onPathHandle, ctx, defs, preview = false }) {
  const o = object;
  const fill = fillOf(o, []);
  const filter = filterOf(o, []);
  const center = objectCenter(o);
  const transform = `translate(${Number(o.x) || 0} ${Number(o.y) || 0}) rotate(${Number(o.rotation) || 0} ${(Number(o.w) || 0) / 2} ${(Number(o.h) || 0) / 2})`;
  const common = {
    fill,
    stroke: o.stroke?.color || 'transparent',
    strokeWidth: Number(o.stroke?.width) || 0,
    opacity: Number(o.opacity ?? 1),
    filter,
    style: { mixBlendMode: o.blend || 'normal', cursor: o.locked ? 'default' : 'move' },
    pointerEvents: o.locked || preview ? 'none' : 'auto',
  };
  const select = (e) => {
    e.stopPropagation();
    if (!preview) onSelect(o.id, e.shiftKey);
  };
  const start = (e) => {
    select(e);
    if (!preview && !o.locked) onStart(e, o, 'move');
  };
  const animation =
    o.animation?.in && o.animation.in !== 'none'
      ? `${o.animation.in} ${Number(o.animation.duration) || 420}ms ${o.animation.easing || 'ease-out'} ${Number(o.animation.delay) || 0}ms both`
      : undefined;
  const content = (() => {
    if (o.type === 'ellipse') return <ellipse cx={o.w / 2} cy={o.h / 2} rx={o.w / 2} ry={o.h / 2} {...common} onPointerDown={start} />;
    if (o.type === 'line') return <line x1="0" y1={o.h / 2} x2={o.w} y2={o.h / 2} stroke={o.stroke?.color || fill} strokeWidth={Math.max(1, Number(o.stroke?.width) || 2)} opacity={common.opacity} filter={filter} onPointerDown={start} />;
    if (o.type === 'arrow') {
      const id = `arrow-${o.id}`;
      return <line x1="0" y1={o.h / 2} x2={o.w} y2={o.h / 2} stroke={o.stroke?.color || '#ffffff'} strokeWidth={Math.max(1, Number(o.stroke?.width) || 2)} markerEnd={`url(#${id})`} opacity={common.opacity} onPointerDown={start} />;
    }
    if (['triangle', 'polygon', 'star'].includes(o.type)) {
      const points = o.type === 'triangle' ? `${o.w / 2},0 ${o.w},${o.h} 0,${o.h}` : o.type === 'star'
        ? (() => { const cx=o.w/2,cy=o.h/2,ro=Math.min(o.w,o.h)/2,ri=ro*.45; return Array.from({length:10},(_,i)=>{const a=-Math.PI/2+i*Math.PI/5;const r=i%2?ri:ro;return `${cx+Math.cos(a)*r},${cy+Math.sin(a)*r}`;}).join(' '); })()
        : (() => { const cx=o.w/2,cy=o.h/2,r=Math.min(o.w,o.h)/2; return Array.from({length:6},(_,i)=>{const a=-Math.PI/2+i*2*Math.PI/6;return `${cx+Math.cos(a)*r},${cy+Math.sin(a)*r}`;}).join(' '); })();
      return <polygon points={points} {...common} onPointerDown={start} />;
    }
    if (o.type === 'path') {
      const d = o.path || pathFromPoints(o.pathPoints || [], o.closed);
      return <path d={d} {...common} onPointerDown={start} />;
    }
    if (o.type === 'text') {
      const raw = o.text?.content || '';
      const value = resolveText(raw, ctx);
      const text = `${o.text?.prefix || ''}${value || o.text?.fallback || ''}${o.text?.suffix || ''}`;
      return (
        <foreignObject x="0" y="0" width={o.w} height={o.h} onPointerDown={start}>
          <div
            xmlns="http://www.w3.org/1999/xhtml"
            style={{
              width: '100%',
              height: '100%',
              display: 'flex',
              alignItems: 'flex-start',
              justifyContent: textAlign(o.text?.align) === 'center' ? 'center' : textAlign(o.text?.align) === 'right' ? 'flex-end' : 'flex-start',
              color: o.text?.color || '#ffffff',
              fontFamily: o.text?.fontFamily || 'inherit',
              fontSize: `${Number(o.text?.fontSize) || 32}px`,
              fontWeight: Number(o.text?.weight) || 800,
              lineHeight: Number(o.text?.lineHeight) || 1.1,
              letterSpacing: `${Number(o.text?.letterSpacing) || 0}px`,
              textAlign: textAlign(o.text?.align),
              textTransform: o.text?.transform === 'uppercase' ? 'uppercase' : o.text?.transform === 'lowercase' ? 'lowercase' : 'none',
              whiteSpace: 'pre-wrap',
              overflow: 'hidden',
              opacity: common.opacity,
              filter,
              mixBlendMode: o.blend || 'normal',
            }}
          >
            {text}
          </div>
        </foreignObject>
      );
    }
    if (o.type === 'image') {
      const clip = `clip-${o.id}`;
      return <image href={o.image?.src || ''} x="0" y="0" width={o.w} height={o.h} preserveAspectRatio={o.image?.fit === 'contain' ? 'xMidYMid meet' : 'xMidYMid slice'} clipPath={`url(#${clip})`} opacity={common.opacity} filter={filter} onPointerDown={start} />;
    }
    if (o.type === 'group') {
      return (
        <g transform={`translate(${o.x} ${o.y}) rotate(${Number(o.rotation) || 0} ${o.w / 2} ${o.h / 2})`} onPointerDown={start} style={{ cursor: o.locked ? 'default' : 'move' }}>
          {(o.children || []).map((child) => (
            <ObjectNode key={child.id} object={child} selected={false} onSelect={() => {}} onStart={() => {}} onPathHandle={() => {}} ctx={ctx} defs={defs} preview />
          ))}
        </g>
      );
    }
    return <path d={radiusPath(0, 0, o.w, o.h, o.radii)} {...common} onPointerDown={start} />;
  })();

  return (
    <g transform={transform} opacity={o.hidden ? 0 : 1} data-object={o.id}>
      <g style={{ animation }}>{content}</g>
      {selected && !preview && o.type === 'path' && (o.pathPoints || []).length > 0 && (
        <g>
          <path d={pathFromPoints(o.pathPoints, o.closed)} fill="none" stroke="#22d3ee" strokeWidth="1.5" strokeDasharray="4 4" pointerEvents="none" />
          {(o.pathPoints || []).map((pt, i) => (
            <g key={i}>
              <line x1={pt.x} y1={pt.y} x2={pt.outX ?? pt.x} y2={pt.outY ?? pt.y} stroke="#22d3ee" strokeWidth="1" />
              <line x1={pt.x} y1={pt.y} x2={pt.inX ?? pt.x} y2={pt.inY ?? pt.y} stroke="#22d3ee" strokeWidth="1" />
              <circle cx={pt.outX ?? pt.x} cy={pt.outY ?? pt.y} r="4" fill="#22d3ee" style={{ cursor: 'crosshair' }} onPointerDown={(e) => onPathHandle(e, o, i, 'out')} />
              <circle cx={pt.inX ?? pt.x} cy={pt.inY ?? pt.y} r="4" fill="#a78bfa" style={{ cursor: 'crosshair' }} onPointerDown={(e) => onPathHandle(e, o, i, 'in')} />
              <circle cx={pt.x} cy={pt.y} r="5" fill="#0b0d0c" stroke="#22d3ee" strokeWidth="2" style={{ cursor: 'move' }} onPointerDown={(e) => onPathHandle(e, o, i, 'point')} />
            </g>
          ))}
        </g>
      )}
    </g>
  );
}

export default function VectorCanvas({
  component,
  objects,
  setObjects,
  selectedIds,
  setSelectedIds,
  tool,
  setTool,
  zoom,
  grid,
  snap,
  ctx = SAMPLE,
  onHistory,
  onImageRequest,
  preview = false,
}) {
  const w = Number(component?.config?.w) || 1920;
  const h = Number(component?.config?.h) || 1080;
  const svgRef = useRef(null);
  const wrapRef = useRef(null);
  const [drag, setDrag] = useState(null);
  const [guides, setGuides] = useState({ x: [], y: [] });
  const [pen, setPen] = useState(null);
  const [penHover, setPenHover] = useState(null);
  const [freehand, setFreehand] = useState(null);
  const [pan, setPan] = useState({ x: 0, y: 0 });
  const [space, setSpace] = useState(false);

  const selected = useMemo(() => objects.filter((o) => selectedIds.includes(o.id)), [objects, selectedIds]);
  const defs = [];
  const collectDefs = (list) => {
    for (const o of list) {
      fillOf(o, defs);
      filterOf(o, defs);
      if (o.type === 'image') {
        defs.push(<clipPath key={`clip-${o.id}`} id={`clip-${o.id}`}><path d={radiusPath(0, 0, o.w, o.h, o.radii)} /></clipPath>);
      }
      if (o.type === 'arrow') {
        defs.push(<marker key={`arrow-${o.id}`} id={`arrow-${o.id}`} markerWidth="8" markerHeight="8" refX="7" refY="4" orient="auto"><path d="M0,0 L8,4 L0,8 z" fill={o.stroke?.color || '#ffffff'} /></marker>);
      }
      if (o.type === 'group') collectDefs(o.children || []);
    }
  };
  collectDefs(objects);

  const toCanvas = (event) => {
    const rect = svgRef.current.getBoundingClientRect();
    return { x: (event.clientX - rect.left) / zoom, y: (event.clientY - rect.top) / zoom };
  };

  const snapValue = (value) => (snap ? Math.round(value / 8) * 8 : Math.round(value));

  const begin = (event, object, mode, handle = '') => {
    if (event.button !== 0) return;
    event.preventDefault();
    event.stopPropagation();
    const point = toCanvas(event);
    onHistory?.();
    setDrag({
      mode,
      handle,
      ids: mode === 'move' && selectedIds.includes(object.id) ? selectedIds : [object.id],
      start: point,
      originals: objects.map((o) => clone(o)),
      center: objectCenter(object),
      startAngle: Math.atan2(point.y - objectCenter(object).y, point.x - objectCenter(object).x),
    });
  };

  const onObjectStart = (event, object, mode) => begin(event, object, mode);
  const onHandleStart = (event, object, handle) => begin(event, object, 'resize', handle);
  const onRotateStart = (event, object) => begin(event, object, 'rotate');

  useEffect(() => {
    if (!drag) return;
    const move = (event) => {
      const point = toCanvas(event);
      const dx = point.x - drag.start.x;
      const dy = point.y - drag.start.y;
      setObjects((prev) =>
        prev.map((object) => {
          if (!drag.ids.includes(object.id)) return object;
          const original = drag.originals.find((o) => o.id === object.id) || object;
          if (drag.mode === 'move') {
            let x = (Number(original.x) || 0) + dx;
            let y = (Number(original.y) || 0) + dy;
            x = snapValue(x);
            y = snapValue(y);
            return { ...object, x, y };
          }
          if (drag.mode === 'rotate') {
            const center = objectCenter(original);
            const angle = Math.atan2(point.y - center.y, point.x - center.x);
            const deg = (Number(original.rotation) || 0) + ((angle - drag.startAngle) * 180) / Math.PI;
            return { ...object, rotation: Math.round(deg) };
          }
          if (drag.mode === 'resize') {
            const hd = drag.handle;
            let x = Number(original.x) || 0;
            let y = Number(original.y) || 0;
            let width = Number(original.w) || 10;
            let height = Number(original.h) || 10;
            if (hd.includes('e')) width = Math.max(10, width + dx);
            if (hd.includes('s')) height = Math.max(10, height + dy);
            if (hd.includes('w')) { x += dx; width = Math.max(10, width - dx); }
            if (hd.includes('n')) { y += dy; height = Math.max(10, height - dy); }
            if (event.shiftKey) {
              if (hd === 'se' || hd === 'nw' || hd === 'ne' || hd === 'sw') {
                const ratio = (Number(original.w) || 1) / (Number(original.h) || 1);
                height = Math.max(10, width / ratio);
              }
            }
            return { ...object, x: snapValue(x), y: snapValue(y), w: Math.max(10, snapValue(width)), h: Math.max(10, snapValue(height)) };
          }
          return object;
        }),
      );
    };
    const up = () => setDrag(null);
    window.addEventListener('pointermove', move);
    window.addEventListener('pointerup', up, { once: true });
    return () => {
      window.removeEventListener('pointermove', move);
      window.removeEventListener('pointerup', up);
    };
  }, [drag, snap, setObjects]);

  useEffect(() => {
    const keyDown = (e) => {
      if (e.code === 'Space') setSpace(true);
      if (e.key === 'Escape') { setPen(null); setTool?.('select'); }
    };
    const keyUp = (e) => { if (e.code === 'Space') setSpace(false); };
    window.addEventListener('keydown', keyDown);
    window.addEventListener('keyup', keyUp);
    return () => { window.removeEventListener('keydown', keyDown); window.removeEventListener('keyup', keyUp); };
  }, [setTool]);

  const addPath = (closed) => {
    if (!pen || pen.length < 2) { setPen(null); return; }
    const minX = Math.min(...pen.map((p) => p.x));
    const minY = Math.min(...pen.map((p) => p.y));
    const maxX = Math.max(...pen.map((p) => p.x));
    const maxY = Math.max(...pen.map((p) => p.y));
    const points = pen.map((p) => ({
      x: p.x - minX,
      y: p.y - minY,
      inX: (p.inX ?? p.x) - minX,
      inY: (p.inY ?? p.y) - minY,
      outX: (p.outX ?? p.x) - minX,
      outY: (p.outY ?? p.y) - minY,
    }));
    const object = newObject('path', minX, minY, {
      w: Math.max(20, maxX - minX),
      h: Math.max(20, maxY - minY),
      pathPoints: points,
      closed,
      name: 'Vector path',
      fill: { type: 'solid', color: 'rgba(34,211,238,.22)', stops: ['#22d3ee', '#3b82f6'] },
      stroke: { color: '#22d3ee', width: 2, align: 'center' },
    });
    onHistory?.();
    setObjects((prev) => [...prev, object]);
    setSelectedIds([object.id]);
    setPen(null);
    setTool?.('select');
  };

  const onCanvasDown = (event) => {
    if (space) return;
    const point = toCanvas(event);
    if (event.button === 1) return;
    if (tool === 'pen') {
      if (pen && pen.length > 1) {
        const first = pen[0];
        if (Math.hypot(point.x - first.x, point.y - first.y) < 12) { addPath(true); return; }
      }
      const next = { x: point.x, y: point.y, inX: point.x, inY: point.y, outX: point.x, outY: point.y };
      setPen((prev) => [...(prev || []), next]);
      setDrag({ mode: 'pen', index: (pen?.length || 0), start: point, originals: [] });
      return;
    }
    if (tool === 'select' || !tool) {
      if (!event.shiftKey) setSelectedIds([]);
      return;
    }
    if (tool === 'image') {
      onImageRequest?.(point);
      setTool?.('select');
      return;
    }
    if (tool === 'pencil') {
      setFreehand([point]);
      return;
    }
    if (tool === 'text') {
      const object = newObject('text', snapValue(point.x), snapValue(point.y), {
        w: 420,
        h: 90,
        text: { ...newObject('text').text, content: 'New text' },
      });
      onHistory?.();
      setObjects((prev) => [...prev, object]);
      setSelectedIds([object.id]);
      setTool?.('select');
      return;
    }
    if (['rect', 'ellipse', 'line', 'arrow', 'triangle', 'polygon', 'star', 'frame'].includes(tool)) {
      const type = tool === 'frame' ? 'rect' : tool;
      const object = newObject(type, snapValue(point.x), snapValue(point.y), tool === 'frame' ? { name: 'Frame', fill: { type: 'solid', color: 'rgba(255,255,255,.04)' }, stroke: { color: 'rgba(255,255,255,.2)', width: 1 } } : {});
      onHistory?.();
      setObjects((prev) => [...prev, object]);
      setSelectedIds([object.id]);
      setTool?.('select');
    }
  };

  const finishFreehand = () => {
    if (!freehand || freehand.length < 2) { setFreehand(null); return; }
    const minX = Math.min(...freehand.map((p) => p.x));
    const minY = Math.min(...freehand.map((p) => p.y));
    const maxX = Math.max(...freehand.map((p) => p.x));
    const maxY = Math.max(...freehand.map((p) => p.y));
    const points = freehand.map((p) => ({ x: p.x - minX, y: p.y - minY }));
    const object = newObject('path', minX, minY, {
      w: Math.max(10, maxX - minX),
      h: Math.max(10, maxY - minY),
      pathPoints: points,
      closed: false,
      name: 'Freehand',
      fill: { type: 'solid', color: 'transparent' },
      stroke: { color: '#22d3ee', width: 3, align: 'center' },
      animation: { in: 'none', out: 'none', duration: 0, delay: 0, easing: 'linear' },
    });
    onHistory?.();
    setObjects((prev) => [...prev, object]);
    setSelectedIds([object.id]);
    setFreehand(null);
    setTool?.('select');
  };

  const selectionBox = selected.length === 1 ? selected[0] : null;
  const bounds = (() => {
    if (!selected.length) return null;
    const minX = Math.min(...selected.map((o) => Number(o.x) || 0));
    const minY = Math.min(...selected.map((o) => Number(o.y) || 0));
    const maxX = Math.max(...selected.map((o) => (Number(o.x) || 0) + (Number(o.w) || 0)));
    const maxY = Math.max(...selected.map((o) => (Number(o.y) || 0) + (Number(o.h) || 0)));
    return { x: minX, y: minY, w: maxX - minX, h: maxY - minY };
  })();

  return (
    <div className={`vector-shell ${space ? 'panning' : ''}`} ref={wrapRef}>
      <div className="vector-ruler-h" style={{ width: w * zoom, left: 26 }}>
        {Array.from({ length: Math.ceil(w / 100) + 1 }, (_, i) => (
          <span key={i} style={{ left: i * 100 * zoom }}>{i * 100}</span>
        ))}
      </div>
      <div className="vector-ruler-v" style={{ height: h * zoom, top: 26 }}>
        {Array.from({ length: Math.ceil(h / 100) + 1 }, (_, i) => (
          <span key={i} style={{ top: i * 100 * zoom }}>{i * 100}</span>
        ))}
      </div>
      <div className="vector-scroll" onWheel={(e) => { if (e.ctrlKey) e.preventDefault(); }}>
        <svg
          ref={svgRef}
          width={w * zoom}
          height={h * zoom}
          viewBox={`0 0 ${w} ${h}`}
          onPointerDown={onCanvasDown}
          onPointerMove={(e) => {
            if (tool === 'pencil' && freehand) {
              const point = toCanvas(e);
              setFreehand((prev) => {
                if (!prev) return prev;
                const last = prev[prev.length - 1];
                if (Math.hypot(point.x - last.x, point.y - last.y) < 3) return prev;
                return [...prev, point];
              });
            } else if (drag?.mode === 'pen') {
              const point = toCanvas(e);
              setPen((prev) => (prev || []).map((p, i) => i === drag.index ? { ...p, outX: point.x, outY: point.y, inX: 2 * p.x - point.x, inY: 2 * p.y - point.y } : p));
            } else if (tool === 'pen' && pen) {
              setPenHover(toCanvas(e));
            }
          }}
          onDoubleClick={() => { if (tool === 'pen') addPath(false); }}
          onPointerUp={() => { if (tool === 'pencil' && freehand) finishFreehand(); }}
          style={{ cursor: space ? 'grab' : tool === 'pen' || tool === 'pencil' ? 'crosshair' : tool && tool !== 'select' ? 'crosshair' : 'default', background: 'transparent' }}
        >
          <defs>
            <pattern id="editor-grid" width={grid ? 20 : 0} height={grid ? 20 : 0} patternUnits="userSpaceOnUse">
              <path d="M 20 0 L 0 0 0 20" fill="none" stroke="rgba(255,255,255,.06)" strokeWidth="1" />
            </pattern>
            {defs}
          </defs>
          <rect x="0" y="0" width={w} height={h} fill={component?.config?.canvasBackground || 'rgba(5,10,20,.35)'} />
          {grid && <rect x="0" y="0" width={w} height={h} fill="url(#editor-grid)" />}
          {objects.length === 0 && component?.config?.html && (
            <foreignObject x="0" y="0" width={w} height={h} pointerEvents="none">
              <div
                xmlns="http://www.w3.org/1999/xhtml"
                style={{ width: '100%', height: '100%', overflow: 'hidden' }}
                dangerouslySetInnerHTML={{ __html: `<style>${component.config.css || ''}</style>${resolveText(component.config.html, ctx)}` }}
              />
            </foreignObject>
          )}
          {objects.map((object) => (
            <ObjectNode
              key={object.id}
              object={object}
              selected={selectedIds.includes(object.id)}
              onSelect={(id, shift) => {
                if (shift) setSelectedIds((prev) => prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]);
                else setSelectedIds([id]);
              }}
              onStart={onObjectStart}
              onPathHandle={(e, o, index, part) => {
                const point = toCanvas(e);
                onHistory?.();
                setObjects((prev) => prev.map((obj) => {
                  if (obj.id !== o.id) return obj;
                  const pts = (obj.pathPoints || []).map((pp, i) => i === index ? {
                    ...pp,
                    ...(part === 'point' ? { x: point.x - obj.x, y: point.y - obj.y } : {}),
                    ...(part === 'out' ? { outX: point.x - obj.x, outY: point.y - obj.y } : {}),
                    ...(part === 'in' ? { inX: point.x - obj.x, inY: point.y - obj.y } : {}),
                  } : pp);
                  return { ...obj, pathPoints: pts };
                }));
              }}
              ctx={ctx}
              defs={defs}
              preview={preview}
            />
          ))}
          {freehand && (
            <polyline points={freehand.map((p) => `${p.x},${p.y}`).join(' ')} fill="none" stroke="#22d3ee" strokeWidth="2" pointerEvents="none" />
          )}
          {pen && (
            <g pointerEvents="none">
              <path d={pathFromPoints(pen, false)} fill="rgba(34,211,238,.12)" stroke="#22d3ee" strokeWidth="2" />
              {pen.map((p, i) => <circle key={i} cx={p.x} cy={p.y} r="5" fill="#0b0d0c" stroke="#22d3ee" strokeWidth="2" />)}
              {penHover && <line x1={pen[pen.length - 1].x} y1={pen[pen.length - 1].y} x2={penHover.x} y2={penHover.y} stroke="#22d3ee" strokeDasharray="4 4" />}
            </g>
          )}
          {bounds && !preview && (
            <g pointerEvents="none">
              <rect x={bounds.x} y={bounds.y} width={bounds.w} height={bounds.h} fill="none" stroke="#22d3ee" strokeWidth={1.5 / zoom} strokeDasharray={`${6 / zoom} ${4 / zoom}`} />
            </g>
          )}
          {selectionBox && !preview && (
            <g transform={`translate(${selectionBox.x} ${selectionBox.y}) rotate(${Number(selectionBox.rotation) || 0} ${selectionBox.w / 2} ${selectionBox.h / 2})`}>
              {HANDLES.map(([name, fx, fy]) => (
                <rect
                  key={name}
                  x={selectionBox.w * fx - 5 / zoom}
                  y={selectionBox.h * fy - 5 / zoom}
                  width={10 / zoom}
                  height={10 / zoom}
                  fill="#0b0d0c"
                  stroke="#22d3ee"
                  strokeWidth={1.5 / zoom}
                  style={{ cursor: `${name}-resize` }}
                  onPointerDown={(e) => { e.stopPropagation(); onHandleStart(e, selectionBox, name); }}
                />
              ))}
              <line x1={selectionBox.w / 2} y1={0} x2={selectionBox.w / 2} y2={-30 / zoom} stroke="#22d3ee" strokeWidth={1.5 / zoom} />
              <circle
                cx={selectionBox.w / 2}
                cy={-38 / zoom}
                r={7 / zoom}
                fill="#22d3ee"
                stroke="#0b0d0c"
                strokeWidth={1.5 / zoom}
                style={{ cursor: 'grab' }}
                onPointerDown={(e) => { e.stopPropagation(); onRotateStart(e, selectionBox); }}
              />
            </g>
          )}
        </svg>
      </div>
    </div>
  );
}
