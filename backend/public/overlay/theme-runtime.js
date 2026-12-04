/* CrikApp theme runtime — resolves a match's pinned broadcast theme and renders
   it over the legacy scorebar. Safe: custom components run in a sandboxed iframe. */
(() => {
  const THEME_ROOT_ID = 'theme-root';
  const STYLE_ID = 'theme-component-styles';
  const CHART_TYPES = [
    'wagon_wheel',
    'manhattan',
    'worm',
    'run_rate',
    'partnership_chart',
    'bowling_chart',
    'pitch_map',
  ];

  let root = null;
  let matchId = null;
  let assignment = null;
  let theme = null;
  let context = null;
  let source = null;
  let hiddenKeys = new Set();
  let manualShown = new Set();
  let loaded = false;

  const ensureRoot = () => {
    root = document.getElementById(THEME_ROOT_ID);
    if (!root) {
      root = document.createElement('div');
      root.id = THEME_ROOT_ID;
      document.getElementById('stage')?.appendChild(root);
    }
    root.classList.add('theme-root');
    root.classList.remove('hidden');
    return root;
  };

  const esc = (value) =>
    String(value ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  const getPath = (obj, path) =>
    String(path).split('.').reduce((acc, key) => (acc == null ? undefined : acc[key]), obj);

  const format = (value) => {
    if (value == null) return '';
    if (typeof value === 'number') return Number.isInteger(value) ? String(value) : value.toFixed(2);
    if (Array.isArray(value)) return value.join(', ');
    if (typeof value === 'object') return '';
    return String(value);
  };

  const resolve = (html, ctx) =>
    String(html ?? '')
      .replace(/\{\{\{([\w.]+)\}\}\}/g, (_, path) => format(getPath(ctx, path)))
      .replace(/\{\{([\w.]+)\}\}/g, (_, path) => esc(format(getPath(ctx, path))));

  const conditionsPass = (component, ctx) => {
    const list = component?.config?.conditions;
    if (!Array.isArray(list) || !list.length) return true;
    return list.every((rule) => {
      const left = getPath(ctx, rule.field);
      const right = rule.value;
      switch (rule.op) {
        case 'eq': return String(left) === String(right);
        case 'neq': return String(left) !== String(right);
        case 'gt': return Number(left) > Number(right);
        case 'gte': return Number(left) >= Number(right);
        case 'lt': return Number(left) < Number(right);
        case 'lte': return Number(left) <= Number(right);
        case 'truthy': return Boolean(left);
        case 'falsy': return !left;
        default: return true;
      }
    });
  };

  const deriveContext = (match) => {
    if (!match) return null;
    const batIsA = match.battingTeamId === match.teamA?.id;
    const battingTeam = batIsA ? match.teamA : match.teamB;
    const bowlingTeam = batIsA ? match.teamB : match.teamA;
    const score = match.score || {};
    const target = match.target;
    const ballsLeft = Math.max(0, Number(match.overs || 0) * 6 - Number(score.legalBalls || 0));
    const need = target ? Math.max(0, target - Number(score.runs || 0)) : 0;
    const rrr = target && ballsLeft > 0 ? (need / (ballsLeft / 6)).toFixed(2) : '—';
    const batters = Array.isArray(match.batters) ? match.batters : [];
    const bowler = match.bowler || {};
    const batter1 = batters[0] || {};
    const batter2 = batters[1] || {};
    const overBalls = Array.isArray(match.thisOver) ? match.thisOver.join(' ') : '';
    const tickerText = `${battingTeam?.shortName || '—'} ${score.runs ?? 0}/${score.wickets ?? 0} (${score.overs ?? '0.0'}) · ${batter1.name || ''} ${batter1.runs ?? 0}*`;
    const focus = {
      ...(match.focusPlayer || batter1),
      teamName: battingTeam?.name || '',
      role: 'Batter',
      strikeRate: batter1.balls ? ((batter1.runs / batter1.balls) * 100).toFixed(1) : '0.0',
      out: batter1.out || 'not out',
    };
    focus.initials = String(focus.name || '')
      .split(/\s+/)
      .filter(Boolean)
      .map((part) => part[0])
      .slice(0, 2)
      .join('')
      .toUpperCase();
    const initialsOf = (name) =>
      String(name || '')
        .split(/\s+/)
        .filter(Boolean)
        .map((part) => part[0])
        .slice(0, 2)
        .join('')
        .toUpperCase();
    const targetLine = target
      ? `NEED ${need} OFF ${ballsLeft}`
      : `PARTNERSHIP ${(match.partnership?.runs ?? 0)} (${(match.partnership?.balls ?? 0)})`;
    return {
      ...match,
      match: { ...match },
      tournament: match.tournament || { name: 'T20 WORLD CUP', short: 'T20 WC' },
      matchDate: match.matchDate || '',
      matchNumber: match.matchNumber || '',
      inningsLabel: match.inningsLabel || `${match.inningsNumber === 1 ? '1ST' : '2ND'} INNINGS`,
      projected: match.projected ?? 0,
      wicketsLeft: match.wicketsLeft ?? Math.max(0, 10 - Number(score.wickets || 0)),
      targetLine,
      playerOfMatch: match.playerOfMatch
        ? { ...match.playerOfMatch, initials: initialsOf(match.playerOfMatch.name) }
        : match.playerOfMatch,
      teamA: match.teamA || {},
      teamB: match.teamB || {},
      battingTeam: battingTeam || {},
      bowlingTeam: bowlingTeam || {},
      score,
      batter1,
      batter2,
      bowler,
      overBalls,
      partnership: match.partnership || { runs: 0, balls: 0 },
      target: target ?? '',
      need,
      ballsLeft,
      rrr,
      tickerText,
      focus,
      focusTeam: match.focusTeam || battingTeam,
      toss: match.toss || '',
      resultText: match.resultText || match.result_text || '',
      battingCardHtml: match.battingCardHtml || '',
      bowlingCardHtml: match.bowlingCardHtml || '',
      fallOfWicketsHtml: match.fallOfWicketsHtml || '',
      squadAHtml: match.squadAHtml || '',
      squadBHtml: match.squadBHtml || '',
      squadACount: match.squadA?.length ?? 0,
      squadBCount: match.squadB?.length ?? 0,
      extras: match.extras || { total: 0, detail: '' },
    };
  };

  const wrapperStyle = (wrap, component) => {
    const cfg = component.config || {};
    const styles = cfg.styles || {};
    const key = component.key;
    const visible =
      (cfg.visible !== false || manualShown.has(key)) &&
      !hiddenKeys.has(key) &&
      conditionsPass(component, context);
    const isFull = ['team_page', 'player_detail', 'team_detail', 'playing_xi', 'scorecard', 'batting_stats', 'bowling_stats', 'match_summary', 'toss', 'match_result', ...CHART_TYPES].includes(component.type);
    wrap.style.position = 'absolute';
    wrap.style.left = `${Number(cfg.x ?? 0)}px`;
    wrap.style.top = `${Number(cfg.y ?? 0)}px`;
    wrap.style.width = `${Number(cfg.w ?? 600)}px`;
    wrap.style.height = `${Number(cfg.h ?? 200)}px`;
    wrap.style.zIndex = String(Number(cfg.z ?? 10));
    wrap.style.display = visible ? 'block' : 'none';
    wrap.style.fontFamily = styles.font || 'var(--tr-font)';
    wrap.style.color = styles.color || 'var(--tr-text)';
    wrap.style.opacity = String(styles.opacity ?? 1);
    if (styles.background) wrap.style.background = styles.background;
    if (styles.border) wrap.style.border = styles.border;
    if (styles.radius != null) wrap.style.borderRadius = `${styles.radius}px`;
    if (styles.shadow) wrap.style.boxShadow = styles.shadow;
    if (styles.fontSize != null) wrap.style.fontSize = `${styles.fontSize}px`;
    if (styles.transform) wrap.style.transform = styles.transform;
    if (isFull && !styles.background) {
      wrap.style.background = 'rgba(3, 8, 16, 0.72)';
      wrap.style.borderRadius = '18px';
      wrap.style.boxShadow = '0 30px 80px rgba(0,0,0,.55)';
    }
    if (cfg.animation?.in && visible && manualShown.has(key)) {
      wrap.style.animation = `${cfg.animation.in} ${Number(cfg.animation.duration || 380)}ms ${cfg.animation.easing || 'cubic-bezier(.22,1,.36,1)'} both`;
    }
  };

  const chartSvg = (component) => {
    const cfg = component.config || {};
    const key = component.type;
    const h = Math.max(220, Number(cfg.h || 600) - 90);
    const w = Math.max(400, Number(cfg.w || 1200) - 70);
    const series = context?.oversRuns || [];
    const max = Math.max(...series.map((s) => s.runs), 1);
    if (key === 'run_rate') {
      const rr = context?.runRateSeries || [];
      if (!rr.length) return '<div class="tr-chart-empty">No run-rate data yet</div>';
      const maxRate = Math.max(...rr.map((x) => Number(x.rate) || 0), 1);
      const points = rr
        .map((x, i) => `${(i / Math.max(1, rr.length - 1)) * w},${h - (Number(x.rate) / maxRate) * (h - 40)}`)
        .join(' ');
      return `<svg viewBox="0 0 ${w} ${h}" width="100%" height="100%"><polyline fill="none" stroke="var(--tr-primary)" stroke-width="6" stroke-linecap="round" points="${points}"/><line x1="0" y1="${h}" x2="${w}" y2="${h}" stroke="var(--tr-border)"/></svg>`;
    }
    if (key === 'partnership_chart') {
      const list = context?.partnerships || [];
      if (!list.length) return '<div class="tr-chart-empty">No partnerships yet</div>';
      const maxP = Math.max(...list.map((p) => Number(p.runs) || 0), 1);
      const bw = w / list.length;
      const bars = list
        .map((p, i) => {
          const bh = (Number(p.runs) / maxP) * (h - 40);
          return `<rect x="${i * bw + 8}" y="${h - bh}" width="${Math.max(6, bw - 16)}" height="${bh}" rx="4" fill="var(--tr-accent)" opacity=".9"/><text x="${i * bw + bw / 2}" y="${h + 16}" text-anchor="middle" fill="var(--tr-muted)" font-size="12">P${i + 1}</text>`;
        })
        .join('');
      return `<svg viewBox="0 0 ${w} ${h + 26}" width="100%" height="100%">${bars}</svg>`;
    }
    if (key === 'bowling_chart') {
      const list = context?.bowlingStats || [];
      if (!list.length) return '<div class="tr-chart-empty">No bowling data yet</div>';
      const maxRuns = Math.max(...list.map((b) => Number(b.runs) || 0), 1);
      const rowH = h / Math.max(1, list.length);
      const bars = list
        .map((b, i) => {
          const bw = (Number(b.runs) / maxRuns) * (w - 260);
          return `<text x="0" y="${i * rowH + rowH / 2}" fill="var(--tr-text)" font-size="15" font-weight="700">${esc(b.name)}</text><rect x="180" y="${i * rowH + rowH / 2 - 9}" width="${Math.max(4, bw)}" height="18" rx="4" fill="var(--tr-primary)" opacity=".85"/><text x="${180 + Math.max(4, bw) + 10}" y="${i * rowH + rowH / 2 + 5}" fill="var(--tr-muted)" font-size="13">${b.runs} runs · ${b.wickets}w</text>`;
        })
        .join('');
      return `<svg viewBox="0 0 ${w} ${h}" width="100%" height="100%">${bars}</svg>`;
    }
    if (key === 'pitch_map') {
      return '<div class="tr-chart-empty">Pitch map requires ball-tracking data</div>';
    }
    if (!series.length) return '<div class="tr-chart-empty">No chart data yet</div>';
    if (key === 'manhattan') {
      const bw = w / series.length;
      const bars = series
        .map((s, i) => {
          const bh = (s.runs / max) * (h - 30);
          return `<rect x="${i * bw + 6}" y="${h - bh}" width="${Math.max(4, bw - 12)}" height="${bh}" rx="4" fill="var(--tr-primary)" opacity=".9"/><text x="${i * bw + bw / 2}" y="${h + 18}" text-anchor="middle" fill="var(--tr-muted)" font-size="13">${s.over}</text><text x="${i * bw + bw / 2}" y="${h - bh - 8}" text-anchor="middle" fill="var(--tr-text)" font-size="13" font-weight="700">${s.runs}</text>`;
        })
        .join('');
      return `<svg viewBox="0 0 ${w} ${h + 30}" width="100%" height="100%">${bars}</svg>`;
    }
    if (key === 'worm') {
      let cum = 0;
      const pts = series.map((s, i) => {
        cum += s.runs;
        return `${((i + 0.5) / series.length) * w},${h - (cum / Math.max(...series.map((x) => x.runs), 1) / series.length) * (h - 40)}`;
      });
      // normalise against total for a readable worm
      const total = Math.max(1, cum);
      const points = series.map((s, i) => {
        const acc = series.slice(0, i + 1).reduce((n, x) => n + x.runs, 0);
        return `${((i + 0.5) / series.length) * w},${h - (acc / total) * (h - 40)}`;
      });
      return `<svg viewBox="0 0 ${w} ${h}" width="100%" height="100%"><polyline fill="none" stroke="var(--tr-primary)" stroke-width="6" stroke-linecap="round" points="${points.join(' ')}"/><line x1="0" y1="${h}" x2="${w}" y2="${h}" stroke="var(--tr-border)"/></svg>`;
    }
    // wagon wheel: use shot sectors when available, otherwise boundaries.
    const shots = context?.wagon || [];
    const cx = w / 2;
    const cy = h / 2;
    const r = Math.min(w, h) / 2 - 30;
    const lines = shots.length
      ? shots
          .map((s) => {
            const a = ((Number(s.angle) || 0) * Math.PI) / 180;
            const len = r * Math.min(1, (Number(s.runs) || 1) / 6);
            return `<line x1="${cx}" y1="${cy}" x2="${cx + Math.cos(a) * len}" y2="${cy - Math.sin(a) * len}" stroke="var(--tr-primary)" stroke-width="${s.runs >= 6 ? 7 : 4}" opacity=".8"/>`;
          })
          .join('')
      : '<circle cx="50%" cy="50%" r="45%" fill="none" stroke="var(--tr-border)" stroke-dasharray="8 8"/>';
    return `<svg viewBox="0 0 ${w} ${h}" width="100%" height="100%"><circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="var(--tr-border)"/><ellipse cx="${cx}" cy="${cy}" rx="${r * 0.72}" ry="${r * 0.9}" fill="none" stroke="var(--tr-border)" opacity=".6"/>${lines}</svg>`;
  };

  const resolvePlain = (text, ctx) =>
    String(text ?? '').replace(/\{\{([\w.]+)\}\}/g, (_, path) => format(getPath(ctx, path)));

  const vEsc = (value) => esc(value);
  const vAttr = (value) => String(value ?? '').replace(/[<>"']/g, '');

  const vRadius = (x, y, w, h, radii = {}) => {
    const max = Math.min(w, h) / 2;
    const tl = Math.min(max, Math.max(0, Number(radii.tl) || 0));
    const tr = Math.min(max, Math.max(0, Number(radii.tr) || 0));
    const br = Math.min(max, Math.max(0, Number(radii.br) || 0));
    const bl = Math.min(max, Math.max(0, Number(radii.bl) || 0));
    return [
      `M ${x + tl} ${y}`,
      `H ${x + w - tr}`,
      tr ? `A ${tr} ${tr} 0 0 1 ${x + w} ${y + tr}` : `L ${x + w} ${y}`,
      `V ${y + h - br}`,
      br ? `A ${br} ${br} 0 0 1 ${x + w - br} ${y + h}` : `L ${x + w} ${y + h}`,
      `H ${x + bl}`,
      bl ? `A ${bl} ${bl} 0 0 1 ${x} ${y + h - bl}` : `L ${x} ${y + h}`,
      `V ${y + tl}`,
      tl ? `A ${tl} ${tl} 0 0 1 ${x + tl} ${y}` : `L ${x} ${y}`,
      'Z',
    ].join(' ');
  };

  const vPolygon = (type, w, h) => {
    if (type === 'triangle') return `${w / 2},0 ${w},${h} 0,${h}`;
    const sides = type === 'star' ? 10 : type === 'polygon' ? 6 : 6;
    const cx = w / 2;
    const cy = h / 2;
    const outer = Math.min(w, h) / 2;
    const inner = outer * 0.45;
    return Array.from({ length: sides }, (_, i) => {
      const angle = -Math.PI / 2 + (i * Math.PI) / (sides / 2);
      const radius = type === 'star' && i % 2 ? inner : outer;
      return `${cx + Math.cos(angle) * radius},${cy + Math.sin(angle) * radius}`;
    }).join(' ');
  };

  const vFill = (o, defs) => {
    const fill = o.fill || {};
    if (fill.type === 'linear' || fill.type === 'radial') {
      const id = `vg-${o.id}`;
      const stops = Array.isArray(fill.stops) ? fill.stops : [fill.color || '#22d3ee', '#3b82f6'];
      defs.push(
        fill.type === 'linear'
          ? `<linearGradient id="${id}" x1="0%" y1="0%" x2="100%" y2="100%"><stop offset="0%" stop-color="${vAttr(stops[0])}"/><stop offset="100%" stop-color="${vAttr(stops[1] || stops[0])}"/></linearGradient>`
          : `<radialGradient id="${id}"><stop offset="0%" stop-color="${vAttr(stops[0])}"/><stop offset="100%" stop-color="${vAttr(stops[1] || stops[0])}"/></radialGradient>`,
      );
      return `url(#${id})`;
    }
    return vAttr(fill.color || 'transparent');
  };

  const vFilter = (o, defs) => {
    const shadow = o.shadow || {};
    const blur = Number(o.blur) || 0;
    if (!shadow.enabled && !blur) return '';
    const id = `vf-${o.id}`;
    defs.push(
      `<filter id="${id}" x="-60%" y="-60%" width="220%" height="220%">${shadow.enabled ? `<feDropShadow dx="${Number(shadow.x) || 0}" dy="${Number(shadow.y) || 0}" stdDeviation="${Number(shadow.blur) || 0}" flood-color="${vAttr(shadow.color || 'rgba(0,0,0,.45)')}"/>` : ''}${blur > 0 ? `<feGaussianBlur stdDeviation="${blur}"/>` : ''}</filter>`,
    );
    return `url(#${id})`;
  };

  const vPathFromPoints = (points, closed) => {
    if (!points?.length) return '';
    const p = (pt) => `${Number(pt.x).toFixed(2)} ${Number(pt.y).toFixed(2)}`;
    const c = (pt) => `${Number(pt.outX ?? pt.x).toFixed(2)} ${Number(pt.outY ?? pt.y).toFixed(2)} ${Number(pt.inX ?? pt.x).toFixed(2)} ${Number(pt.inY ?? pt.y).toFixed(2)}`;
    let d = `M ${p(points[0])}`;
    for (let i = 0; i < points.length - 1; i++) d += ` C ${c(points[i])} ${p(points[i + 1])}`;
    if (closed) d += ` C ${c(points[points.length - 1])} ${p(points[0])} Z`;
    return d;
  };

  const vCondition = (o, ctx) => {
    const condition = o.text?.condition || {};
    if (!condition.field) return true;
    const left = getPath(ctx, condition.field);
    const right = condition.value;
    switch (condition.op) {
      case 'eq': return String(left) === String(right);
      case 'neq': return String(left) !== String(right);
      case 'gt': return Number(left) > Number(right);
      case 'lt': return Number(left) < Number(right);
      case 'falsy': return !left;
      default: return Boolean(left);
    }
  };

  const vContent = (text, ctx) => {
    const raw = text?.content || '';
    const value = resolvePlain(raw, ctx) || text?.fallback || '';
    return `${text?.prefix || ''}${value}${text?.suffix || ''}`;
  };

  const vAnimation = (o, css) => {
    const keyframes = Array.isArray(o.keyframes) ? [...o.keyframes].sort((a, b) => a.time - b.time) : [];
    if (keyframes.length) {
      const name = `vk-${o.id}`;
      const frames = keyframes.map((frame) => {
        const time = Math.max(0, Math.min(100, Number(frame.time) || 0));
        const value = Number(frame.value);
        const rule =
          frame.property === 'translateX' ? `transform:translateX(${value}px)` :
          frame.property === 'translateY' ? `transform:translateY(${value}px)` :
          frame.property === 'scale' ? `transform:scale(${value})` :
          frame.property === 'rotation' ? `transform:rotate(${value}deg)` :
          frame.property === 'opacity' ? `opacity:${value / 100}` :
          `filter:blur(${value}px)`;
        return `${time}%{${rule};animation-timing-function:${frame.easing || 'ease-out'}}`;
      }).join('');
      css.push(`@keyframes ${name}{${frames}}`);
      return `animation:${name} ${Number(o.animation?.duration) || 420}ms ${o.animation?.easing || 'ease-out'} ${Number(o.animation?.delay) || 0}ms both;`;
    }
    const preset = {
      'fade-in': 'fade-up',
      'slide-left': 'slide-in',
      'slide-right': 'slide-in',
      pop: 'zoom-in',
      glow: 'fade-up',
    }[o.animation?.in] || o.animation?.in;
    if (!preset || preset === 'none') return '';
    return `animation:${preset} ${Number(o.animation?.duration) || 420}ms ${o.animation?.easing || 'ease-out'} ${Number(o.animation?.delay) || 0}ms both;`;
  };

  const vObject = (o, ctx, defs, css) => {
    if (!o || o.hidden || !vCondition(o, ctx)) return '';
    const fill = vFill(o, defs);
    const filter = vFilter(o, defs);
    const transform = `translate(${Number(o.x) || 0} ${Number(o.y) || 0}) rotate(${Number(o.rotation) || 0} ${(Number(o.w) || 0) / 2} ${(Number(o.h) || 0) / 2})`;
    const common = `fill="${fill}" stroke="${vAttr(o.stroke?.color || 'transparent')}" stroke-width="${Number(o.stroke?.width) || 0}" opacity="${Number(o.opacity ?? 1)}" ${filter ? `filter="${filter}"` : ''} style="mix-blend-mode:${vAttr(o.blend || 'normal')};${vAnimation(o, css)}"`;
    const children = () => (o.children || []).map((child) => vObject(child, ctx, defs, css)).join('');
    if (o.type === 'group') return `<g transform="${transform}"><g style="${vAnimation(o, css)}">${children()}</g></g>`;
    if (o.type === 'text') {
      if (!vCondition(o, ctx)) return '';
      return `<g transform="${transform}" opacity="${Number(o.opacity ?? 1)}" style="mix-blend-mode:${vAttr(o.blend || 'normal')}"><g style="${vAnimation(o, css)}"><foreignObject x="0" y="0" width="${o.w}" height="${o.h}"><div xmlns="http://www.w3.org/1999/xhtml" style="width:100%;height:100%;display:flex;align-items:flex-start;justify-content:${o.text?.align === 'center' ? 'center' : o.text?.align === 'right' ? 'flex-end' : 'flex-start'};color:${vAttr(o.text?.color || '#fff')};font-family:${vAttr(o.text?.fontFamily || 'inherit')};font-size:${Number(o.text?.fontSize) || 32}px;font-weight:${Number(o.text?.weight) || 800};line-height:${Number(o.text?.lineHeight) || 1.1};letter-spacing:${Number(o.text?.letterSpacing) || 0}px;text-align:${vAttr(o.text?.align || 'left')};text-transform:${o.text?.transform === 'uppercase' ? 'uppercase' : o.text?.transform === 'lowercase' ? 'lowercase' : 'none'};white-space:pre-wrap;overflow:hidden;${filter ? `filter:${filter};` : ''}">${vEsc(vContent(o.text, ctx))}</div></foreignObject></g></g>`;
    }
    if (o.type === 'image') {
      const clip = `vc-${o.id}`;
      defs.push(`<clipPath id="${clip}"><path d="${vRadius(0, 0, o.w, o.h, o.radii)}"/></clipPath>`);
      return `<g transform="${transform}"><image href="${vAttr(o.image?.src || '')}" x="0" y="0" width="${o.w}" height="${o.h}" preserveAspectRatio="${o.image?.fit === 'contain' ? 'xMidYMid meet' : 'xMidYMid slice'}" clip-path="url(#${clip})" opacity="${Number(o.opacity ?? 1)}" ${filter ? `filter="${filter}"` : ''} style="mix-blend-mode:${vAttr(o.blend || 'normal')};${vAnimation(o, css)}"/></g>`;
    }
    if (o.type === 'ellipse') return `<g transform="${transform}"><ellipse cx="${o.w / 2}" cy="${o.h / 2}" rx="${o.w / 2}" ry="${o.h / 2}" ${common}/></g>`;
    if (o.type === 'line') return `<g transform="${transform}"><line x1="0" y1="${o.h / 2}" x2="${o.w}" y2="${o.h / 2}" stroke="${vAttr(o.stroke?.color || fill)}" stroke-width="${Math.max(1, Number(o.stroke?.width) || 2)}" opacity="${Number(o.opacity ?? 1)}" ${filter ? `filter="${filter}"` : ''} style="${vAnimation(o, css)}"/></g>`;
    if (o.type === 'arrow') {
      const id = `va-${o.id}`;
      defs.push(`<marker id="${id}" markerWidth="8" markerHeight="8" refX="7" refY="4" orient="auto"><path d="M0,0 L8,4 L0,8 z" fill="${vAttr(o.stroke?.color || '#fff')}"/></marker>`);
      return `<g transform="${transform}"><line x1="0" y1="${o.h / 2}" x2="${o.w}" y2="${o.h / 2}" stroke="${vAttr(o.stroke?.color || '#fff')}" stroke-width="${Math.max(1, Number(o.stroke?.width) || 2)}" marker-end="url(#${id})" opacity="${Number(o.opacity ?? 1)}" style="${vAnimation(o, css)}"/></g>`;
    }
    if (['triangle', 'polygon', 'star'].includes(o.type)) return `<g transform="${transform}"><polygon points="${vPolygon(o.type, o.w, o.h)}" ${common}/></g>`;
    if (o.type === 'path') {
      const d = o.path || vPathFromPoints(o.pathPoints || [], o.closed);
      return `<g transform="${transform}"><path d="${d}" ${common}/></g>`;
    }
    return `<g transform="${transform}"><path d="${vRadius(0, 0, o.w, o.h, o.radii)}" ${common}/></g>`;
  };

  const vectorSvg = (component, ctx) => {
    const cfg = component.config || {};
    const w = Number(cfg.w) || 1920;
    const h = Number(cfg.h) || 1080;
    const defs = [];
    const css = [];
    const body = (cfg.objects || []).map((o) => vObject(o, ctx || {}, defs, css)).join('');
    return `<svg viewBox="0 0 ${w} ${h}" width="100%" height="100%" preserveAspectRatio="xMidYMid meet"><defs>${defs.join('')}</defs><style>${css.join('')}</style>${body}</svg>`;
  };

  const renderCustom = (wrap, component) => {
    const cfg = component.config || {};
    const html = cfg.html || '';
    if (!html) {
      wrap.innerHTML = '<div class="tr-chart-empty">Custom component has no HTML</div>';
      return;
    }
    const iframe = document.createElement('iframe');
    iframe.setAttribute('sandbox', 'allow-scripts');
    iframe.style.width = '100%';
    iframe.style.height = '100%';
    iframe.style.border = '0';
    iframe.style.background = 'transparent';
    iframe.srcdoc = `<!doctype html><html><head><meta charset="utf-8"><style>html,body{margin:0;overflow:hidden;background:transparent;color:${getComputedStyle(root).getPropertyValue('--tr-text') || '#fff'};font-family:system-ui,sans-serif}${cfg.css || ''}</style></head><body>${html}<script>
      const send = () => parent.postMessage({ type: 'theme-custom', key: ${JSON.stringify(component.key)}, context: window.__TR_CTX__ }, '*');
      window.addEventListener('message', (e) => { if (e.data && e.data.type === 'theme-context' && e.data.key === ${JSON.stringify(component.key)}) { window.__TR_CTX__ = e.data.context; ${cfg.js || ''} send(); } });
    <\/script></body></html>`;
    wrap.appendChild(iframe);
    setTimeout(() => {
      try {
        iframe.contentWindow?.postMessage({ type: 'theme-context', key: component.key, context }, '*');
      } catch {}
    }, 0);
  };

  const render = () => {
    if (!root || !theme) return;
    root.style.background = 'transparent';
    const style = document.getElementById(STYLE_ID);
    if (style) style.remove();

    const styleEl = document.createElement('style');
    styleEl.id = STYLE_ID;
    styleEl.textContent =
      '.theme-root{position:absolute;left:0;top:0;transform-origin:top left;overflow:hidden}' +
      '.theme-root.hidden{display:none}' +
      '.theme-root .tr-component{box-sizing:border-box;overflow:hidden}' +
      '.theme-root .tr-table{width:100%;border-collapse:collapse;font-size:15px}' +
      '.theme-root .tr-table th{text-align:left;font-size:11px;letter-spacing:.14em;text-transform:uppercase;color:var(--tr-muted);padding:9px 10px;border-bottom:1px solid color-mix(in srgb, var(--tr-border) 55%, transparent)}' +
      '.theme-root .tr-table td{padding:9px 10px;border-bottom:1px solid color-mix(in srgb, var(--tr-border) 35%, transparent)}' +
      '.theme-root .tr-table td:last-child,.theme-root .tr-table th:last-child{text-align:right}' +
      '.theme-root .tr-muted{color:var(--tr-muted)}' +
      '.theme-root .tr-card{height:100%;box-sizing:border-box}' +
      '.theme-root .tr-chart-empty{height:100%;display:flex;align-items:center;justify-content:center;color:var(--tr-muted);font:600 18px var(--tr-font)}' +
      '@keyframes fade-up{from{opacity:0;transform:translateY(24px)}to{opacity:1;transform:translateY(0)}}' +
      '@keyframes fade-out{from{opacity:1;transform:translateY(0)}to{opacity:0;transform:translateY(-18px)}}' +
      '@keyframes slide-in{from{opacity:0;transform:translateX(-40px)}to{opacity:1;transform:translateX(0)}}' +
      '@keyframes zoom-in{from{opacity:0;transform:scale(.92)}to{opacity:1;transform:scale(1)}}' +
      '@keyframes wipe{from{clip-path:inset(0 100% 0 0)}to{clip-path:inset(0 0 0 0)}}' +
      '\n' +
      (theme.components || []).map((c) => c.config?.css || '').join('\n');
    document.head.appendChild(styleEl);

    const existing = new Map(
      [...root.children]
        .filter((el) => el.dataset?.key)
        .map((el) => [el.dataset.key, el]),
    );
    const keep = new Set();

    const paint = (wrap, component) => {
      const cfg = component.config || {};
      if (cfg.objects?.length) {
        wrap.innerHTML = vectorSvg(component, context);
      } else if (component.type === 'custom') {
        renderCustom(wrap, component);
      } else if (CHART_TYPES.includes(component.type)) {
        wrap.innerHTML = resolve(cfg.html || '', context);
        const chart = wrap.querySelector('.tr-chart');
        if (chart) chart.innerHTML = chartSvg(component);
      } else {
        wrap.innerHTML = resolve(cfg.html || '', context);
      }
    };

    for (const component of theme.components || []) {
      const cfg = component.config || {};
      if (cfg.visible === false && !manualShown.has(component.key)) continue;
      if (!conditionsPass(component, context)) continue;
      const persistent =
        cfg.persistent === true || ['scorebar', 'ticker', 'top_banner'].includes(component.type);
      const previous = existing.get(component.key);
      if (persistent && previous) {
        wrapperStyle(previous, component);
        paint(previous, component);
        keep.add(component.key);
        continue;
      }
      if (previous) previous.remove();
      const wrap = document.createElement('div');
      wrap.className = 'tr-component';
      wrap.dataset.key = component.key;
      wrapperStyle(wrap, component);
      paint(wrap, component);
      root.appendChild(wrap);
      keep.add(component.key);
      if (cfg.animation?.in) {
        wrap.style.animation = `${cfg.animation.in} ${Number(cfg.animation.duration || 380)}ms cubic-bezier(.22,1,.36,1) both`;
      }
    }

    for (const [key, el] of existing) {
      if (!keep.has(key)) el.remove();
    }
  };

  const setTokens = () => {
    if (!root || !theme) return;
    const tokens = theme.tokens || {};
    const map = {
      '--tr-primary': tokens.primary,
      '--tr-secondary': tokens.secondary,
      '--tr-accent': tokens.accent,
      '--tr-text': tokens.text,
      '--tr-muted': tokens.muted,
      '--tr-panel': tokens.panel,
      '--tr-border': tokens.border,
      '--tr-radius': tokens.radius != null ? `${tokens.radius}px` : undefined,
      '--tr-shadow': tokens.shadow,
      '--tr-font': tokens.font,
    };
    for (const [key, value] of Object.entries(map)) {
      if (value != null) root.style.setProperty(key, String(value));
    }
  };

  const scale = () => {
    if (!root) return;
    const w = Number(theme?.canvas?.width || 1920);
    const h = Number(theme?.canvas?.height || 1080);
    const sx = window.innerWidth / w;
    const sy = window.innerHeight / h;
    const s = Math.min(sx, sy);
    root.style.transform = `scale(${s})`;
    root.style.width = `${w}px`;
    root.style.height = `${h}px`;
  };

  const applyTheme = (payload) => {
    if (!payload || !payload.snapshot) return false;
    assignment = payload;
    theme = payload.snapshot;
    hiddenKeys = new Set();
    manualShown = new Set();
    ensureRoot();
    document.body.classList.add('theme-active');
    const hasThemeTicker = (theme.components || []).some(
      (c) => c.type === 'ticker' && c.config?.visible !== false,
    );
    document.body.classList.toggle('theme-has-ticker', hasThemeTicker);
    document.body.classList.toggle('theme-keep-legacy-ticker', !hasThemeTicker);
    setTokens();
    scale();
    render();
    loaded = true;
    return true;
  };

  const unmount = () => {
    theme = null;
    assignment = null;
    loaded = false;
    if (source) {
      source.close();
      source = null;
    }
    document.body.classList.remove('theme-active');
    document.body.classList.remove('theme-has-ticker');
    document.body.classList.remove('theme-keep-legacy-ticker');
    if (root) {
      root.classList.add('hidden');
      root.innerHTML = '';
    }
  };

  const subscribe = (id) => {
    if (!id) return;
    if (source) source.close();
    source = new EventSource(`/api/matches/${encodeURIComponent(id)}/stream`);
    source.addEventListener('ball', (event) => {
      try {
        const match = JSON.parse(event.data);
        context = deriveContext(match);
        if (theme) render();
        else window.overlayLegacyUpdate?.(match);
      } catch {}
    });
    source.addEventListener('hello', (event) => {
      try {
        const match = JSON.parse(event.data);
        context = deriveContext(match);
        if (theme) render();
        else window.overlayLegacyUpdate?.(match);
      } catch (err) {
        console.error('theme hello failed', err);
      }
    });
    source.addEventListener('theme', (event) => {
      try {
        const payload = JSON.parse(event.data);
        if (payload && payload.snapshot) applyTheme(payload);
        else unmount();
      } catch {}
    });
    source.addEventListener('theme-refresh', (event) => {
      try {
        applyTheme(JSON.parse(event.data));
      } catch {}
    });
    const toggle = (key, visible) => {
      if (visible) manualShown.add(key);
      else {
        manualShown.delete(key);
        hiddenKeys.add(key);
      }
      render();
    };
    source.addEventListener('graphic-show', (event) => {
      try {
        const payload = JSON.parse(event.data);
        hiddenKeys.delete(payload.key);
        manualShown.add(payload.key);
        render();
      } catch {}
    });
    source.addEventListener('graphic-hide', (event) => {
      try {
        const payload = JSON.parse(event.data);
        hiddenKeys.add(payload.key);
        manualShown.delete(payload.key);
        render();
      } catch {}
    });
    source.addEventListener('graphic-dismiss', (event) => {
      try {
        const payload = JSON.parse(event.data);
        hiddenKeys.add(payload.key);
        manualShown.delete(payload.key);
        render();
      } catch {}
    });
    source.addEventListener('graphic-trigger', (event) => {
      try {
        const payload = JSON.parse(event.data);
        hiddenKeys.delete(payload.key);
        manualShown.add(payload.key);
        render();
        setTimeout(() => {
          hiddenKeys.add(payload.key);
          manualShown.delete(payload.key);
          render();
        }, Number(payload.duration || 5000));
      } catch {}
    });
    source.addEventListener('broadcast:take', (event) => {
      try {
        const payload = JSON.parse(event.data);
        if (!payload?.key) return;
        hiddenKeys.delete(payload.key);
        manualShown.add(payload.key);
        render();
      } catch {}
    });
    source.addEventListener('broadcast:take-out', (event) => {
      try {
        const payload = JSON.parse(event.data);
        if (payload?.key) {
          manualShown.delete(payload.key);
          hiddenKeys.add(payload.key);
        }
        render();
      } catch {}
    });
    source.addEventListener('broadcast:clear', () => {
      manualShown.clear();
      hiddenKeys.clear();
      render();
    });
    source.onerror = () => {
      // EventSource reconnects automatically; keep the last valid theme visible.
    };
    void toggle;
  };

  const load = async (id) => {
    matchId = id;
    if (!id) {
      unmount();
      return false;
    }
    try {
      const res = await fetch(`/api/matches/${encodeURIComponent(id)}/theme`, { cache: 'no-store' });
      if (!res.ok) return false;
      const data = await res.json();
      if (!data?.snapshot) {
        unmount();
        return false;
      }
      applyTheme(data);
      subscribe(id);
      try {
        const state = await fetch(`/api/broadcast/${encodeURIComponent(id)}/state`, { cache: 'no-store' }).then((r) => (r.ok ? r.json() : null));
        if (state?.programKey) {
          manualShown.add(state.programKey);
          hiddenKeys.delete(state.programKey);
          render();
        }
      } catch {
        // The live theme still renders with its default visible graphics.
      }
      return true;
    } catch (err) {
      // Keep the previous theme/graphics on network failure.
      console.error('ThemeRuntime load failed', err);
      return loaded;
    }
  };

  const updateLive = (match) => {
    context = deriveContext(match);
    if (theme) render();
  };

  window.addEventListener('resize', scale);

  window.ThemeRuntime = {
    load,
    unmount,
    updateLive,
    applyTheme,
    get active() {
      return Boolean(theme);
    },
    get matchId() {
      return matchId;
    },
    get context() {
      return context;
    },
  };
})();
