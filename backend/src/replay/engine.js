import { newId, now } from '../db.js';

/**
 * Backend-owned replay session manager.
 *
 * The graphics sequence is already implemented in the theme packages. This
 * engine owns the *video* lifecycle: it asks a local bridge to prepare a clip,
 * coordinates the existing Replay IN / overlay / OUT graphics, switches the
 * video engine at the coverage cut point and waits for real playback end.
 *
 * It is deliberately driver-agnostic. OBS, vMix, CasparCG/Wirecast/mimoLive
 * (via the generic HTTP driver), manual-assisted control and the simulator all
 * speak the same bridge protocol.
 */

const envNumber = (name, fallback) => {
  const value = Number(process.env[name]);
  return Number.isFinite(value) ? value : fallback;
};

export const DEFAULT_SETTINGS = {
  bufferSeconds: envNumber('REPLAY_BUFFER_SECONDS', 30),
  preRollSeconds: envNumber('REPLAY_PRE_ROLL_SECONDS', 6),
  postRollSeconds: envNumber('REPLAY_POST_ROLL_SECONDS', 2),
  speed: envNumber('REPLAY_DEFAULT_SPEED', 1),
  camera: process.env.REPLAY_DEFAULT_CAMERA || 'auto',
  /** broadcast = prepare + play automatically; prepare = save clip only; off = manual only */
  autoHighlight: process.env.REPLAY_AUTO_HIGHLIGHT || 'broadcast',
  autoDelayMs: envNumber('REPLAY_AUTO_DELAY_MS', 4500),
  switchInMs: envNumber('REPLAY_SWITCH_IN_MS', 1400),
  switchOutMs: envNumber('REPLAY_SWITCH_OUT_MS', 800),
  overlayDelayMs: envNumber('REPLAY_OVERLAY_DELAY_MS', 3200),
  outCompleteDelayMs: envNumber('REPLAY_OUT_DELAY_MS', 2600),
  holdTimeoutMs: envNumber('REPLAY_HOLD_TIMEOUT_MS', 2500),
  prepareTimeoutMs: envNumber('REPLAY_PREPARE_TIMEOUT_MS', 15000),
  playTimeoutMs: envNumber('REPLAY_PLAY_TIMEOUT_MS', 12000),
  maxReplayMs: envNumber('REPLAY_MAX_MS', 180000),
  restoreGraphic: process.env.REPLAY_RESTORE_GRAPHIC || 'scoreboard',
  requireBridge: String(process.env.REPLAY_REQUIRE_BRIDGE ?? '1') !== '0',
};

export const REPLAY_PHASES = [
  'idle',
  'preparing',
  'ready',
  'replay-in',
  'switching',
  'playing',
  'replay-out',
  'returning',
  'live',
  'cancelled',
  'error',
];

const phaseLabel = {
  idle: 'Ready',
  preparing: 'Preparing replay',
  ready: 'Replay ready',
  'replay-in': 'Replay IN',
  switching: 'Switching video',
  playing: 'Playing replay',
  'replay-out': 'Replay OUT',
  returning: 'Returning to live',
  live: 'Live',
  cancelled: 'Cancelled',
  error: 'Replay error',
};

function newSession(matchId, options, settings) {
  const id = options.requestId || newId('rep_');
  return {
    id,
    requestId: id,
    rendererToken: newId('rt_'),
    matchId,
    idempotencyKey: options.idempotencyKey ? String(options.idempotencyKey) : null,
    eventType: options.eventType ? String(options.eventType) : '',
    ballId: options.ballId ? String(options.ballId) : '',
    camera: options.camera ? String(options.camera) : settings.camera,
    speed: Number(options.speed || settings.speed || 1),
    bufferSeconds: Number(options.bufferSeconds || settings.bufferSeconds),
    preRollSeconds: Number(options.preRollSeconds ?? settings.preRollSeconds),
    postRollSeconds: Number(options.postRollSeconds ?? settings.postRollSeconds),
    saveHighlight: options.saveHighlight !== false,
    phase: 'preparing',
    status: 'preparing',
    message: 'Preparing replay clip',
    bridgeId: null,
    engine: null,
    createdAt: now(),
    updatedAt: now(),
    preparedAt: null,
    switchedReplayAt: null,
    playingAt: null,
    endedAt: null,
    switchedLiveAt: null,
    videoDurationMs: 0,
    clipId: options.clipId ? String(options.clipId) : '',
    clipPath: '',
    error: null,
    switchReplaySent: false,
    switchLiveSent: false,
    prepareTimer: null,
    switchInTimer: null,
    switchOutTimer: null,
    overlayTimer: null,
    watchdogTimer: null,
    holdTimer: null,
    cleanupTimer: null,
    saveSent: false,
  };
}

export class ReplayEngine {
  constructor() {
    this.broadcast = null;
    this.persistClip = null;
    this.loadSettings = null;
    this.saveSettings = null;
    this.persistDevice = null;
    this.bridges = new Map();
    this.sessions = new Map();
    this.settings = { ...DEFAULT_SETTINGS };
    this.autoTimers = new Map();
    this.autoSeen = new Set();
    this.settingsLoaded = false;
  }

  configure(deps = {}) {
    if (deps.broadcast) this.broadcast = deps.broadcast;
    if (deps.persistClip) this.persistClip = deps.persistClip;
    if (deps.loadSettings) this.loadSettings = deps.loadSettings;
    if (deps.saveSettings) this.saveSettings = deps.saveSettings;
  }

  async init() {
    if (this.settingsLoaded || !this.loadSettings) return;
    this.settingsLoaded = true;
    try {
      const stored = await this.loadSettings();
      if (stored && typeof stored === 'object') {
        this.settings = { ...this.settings, ...stored };
      }
    } catch (err) {
      console.error('[replay] settings load failed:', err.message);
    }
  }

  emit(matchId, payload, event = 'replay-status') {
    try {
      this.broadcast?.(matchId, payload, event);
    } catch (err) {
      console.error('[replay] broadcast failed:', err.message);
    }
  }

  sendToBridge(bridgeId, message) {
    const bridge = this.bridges.get(bridgeId);
    if (!bridge || bridge.socket?.readyState !== 1) return false;
    try {
      bridge.send(message);
      bridge.lastCommandAt = now();
      return true;
    } catch (err) {
      console.error('[replay] bridge send failed:', err.message);
      return false;
    }
  }

  activeBridge(preferredId) {
    if (preferredId && this.bridges.has(preferredId)) return this.bridges.get(preferredId);
    for (const bridge of this.bridges.values()) {
      if (bridge.connected) return bridge;
    }
    return null;
  }

  registerBridge(bridge) {
    const record = {
      id: bridge.id,
      send: bridge.send,
      socket: bridge.socket,
      connected: true,
      info: bridge.info || {},
      status: bridge.status || {},
      connectedAt: now(),
      lastSeenAt: now(),
      lastCommandAt: 0,
    };
    this.bridges.set(record.id, record);
    console.log(`[replay] bridge connected: ${record.id} (${record.info.engine || 'unknown'})`);
    this.emitAllStatus();
    return record;
  }

  unregisterBridge(id, reason = 'closed') {
    const bridge = this.bridges.get(id);
    if (!bridge) return;
    bridge.connected = false;
    this.bridges.delete(id);
    console.log(`[replay] bridge disconnected: ${id} (${reason})`);
    // Never leave the programme stuck in a replay transition.
    const active = [...this.sessions.values()].find((session) => session.bridgeId === id);
    if (active) {
      this.failSession(active, 'Replay engine disconnected; returning to live.', 'BRIDGE_DISCONNECTED', {
        emergency: true,
      });
    }
    this.emitAllStatus();
  }

  touchBridge(id) {
    const bridge = this.bridges.get(id);
    if (bridge) bridge.lastSeenAt = now();
  }

  bridgeStatus() {
    const bridge = this.activeBridge();
    if (!bridge) {
      return {
        connected: false,
        engine: 'offline',
        engineLabel: 'No replay engine connected',
        recording: false,
        bufferSeconds: this.settings.bufferSeconds,
        details: null,
      };
    }
    return {
      connected: true,
      engine: bridge.info.engine || 'unknown',
      engineLabel: bridge.info.label || bridge.info.engine || 'Replay engine',
      recording: Boolean(bridge.status.recording),
      bufferSeconds: Number(bridge.status.bufferSeconds || this.settings.bufferSeconds),
      capabilities: bridge.info.capabilities || {},
      details: bridge.status.details || null,
      bridgeId: bridge.id,
      lastSeenAt: bridge.lastSeenAt,
    };
  }

  activeSession(matchId) {
    for (const session of this.sessions.values()) {
      if (session.matchId === matchId && !['live', 'cancelled', 'error'].includes(session.phase)) {
        return session;
      }
    }
    return null;
  }

  status(matchId) {
    const bridge = this.bridgeStatus();
    const session = matchId ? this.activeSession(String(matchId)) : [...this.sessions.values()].find((s) => !['live', 'cancelled', 'error'].includes(s.phase));
    return {
      ok: true,
      connected: bridge.connected,
      engine: bridge.engine,
      engineLabel: bridge.engineLabel,
      recording: bridge.recording,
      bufferSeconds: bridge.bufferSeconds,
      capabilities: bridge.capabilities || {},
      details: bridge.details || null,
      phase: session?.phase || (bridge.connected ? 'idle' : 'idle'),
      status: session?.status || (bridge.connected ? 'idle' : 'disconnected'),
      message: session?.message || (bridge.connected ? 'Replay engine ready' : 'No replay engine connected'),
      requestId: session?.id || null,
      matchId: session?.matchId || matchId || null,
      eventType: session?.eventType || '',
      ballId: session?.ballId || '',
      speed: session?.speed ?? this.settings.speed,
      camera: session?.camera ?? this.settings.camera,
      clipDurationMs: session?.videoDurationMs || 0,
      clipPath: session?.clipPath || '',
      error: session?.error || null,
      settings: { ...this.settings },
      bridges: [...this.bridges.values()].map((b) => ({
        id: b.id,
        engine: b.info.engine || 'unknown',
        label: b.info.label || '',
        connected: b.connected,
        lastSeenAt: b.lastSeenAt,
      })),
      updatedAt: now(),
    };
  }

  emitAllStatus() {
    const bridge = this.bridgeStatus();
    const payload = {
      ...this.status(null),
      connected: bridge.connected,
      engine: bridge.engine,
      engineLabel: bridge.engineLabel,
      recording: bridge.recording,
    };
    this.emit(null, payload, 'replay-status');
  }

  emitSession(session) {
    session.updatedAt = now();
    const payload = {
      ok: true,
      connected: true,
      engine: session.engine,
      phase: session.phase,
      status: session.status,
      message: session.message,
      requestId: session.id,
      matchId: session.matchId,
      eventType: session.eventType,
      ballId: session.ballId,
      speed: session.speed,
      camera: session.camera,
      clipDurationMs: session.videoDurationMs,
      clipPath: session.clipPath,
      error: session.error,
      settings: { ...this.settings },
      updatedAt: session.updatedAt,
    };
    this.emit(session.matchId, payload, 'replay-status');
    return payload;
  }

  control(session, phase, graphic, extra = {}) {
    this.emit(
      session.matchId,
      {
        requestId: session.id,
        rendererToken: session.rendererToken,
        matchId: session.matchId,
        phase,
        graphic,
        speed: session.speed,
        camera: session.camera,
        clipDurationMs: session.videoDurationMs,
        ...extra,
      },
      'replay-control',
    );
  }

  clearTimers(session) {
    for (const key of ['prepareTimer', 'switchInTimer', 'switchOutTimer', 'overlayTimer', 'watchdogTimer', 'holdTimer', 'cleanupTimer']) {
      if (session[key]) clearTimeout(session[key]);
      session[key] = null;
    }
  }

  async updateSettings(patch = {}) {
    const next = { ...this.settings };
    for (const [key, value] of Object.entries(patch)) {
      if (!(key in DEFAULT_SETTINGS)) continue;
      if (key === 'autoHighlight') {
        next[key] = ['broadcast', 'prepare', 'off'].includes(String(value)) ? String(value) : next[key];
      } else if (typeof DEFAULT_SETTINGS[key] === 'number') {
        const numeric = Number(value);
        if (Number.isFinite(numeric)) next[key] = numeric;
      } else {
        next[key] = value;
      }
    }
    this.settings = next;
    try {
      await this.saveSettings?.(next);
    } catch (err) {
      console.error('[replay] settings save failed:', err.message);
    }
    this.emitAllStatus();
    return { ...this.settings };
  }

  /** Start one replay. One request id makes retries idempotent. */
  async start(matchId, options = {}) {
    await this.init();
    const id = String(matchId || '').trim();
    if (!id) throw Object.assign(new Error('matchId is required'), { status: 400, code: 'REPLAY_MATCH_REQUIRED' });

    const idempotencyKey = options.idempotencyKey ? String(options.idempotencyKey) : null;
    if (idempotencyKey) {
      const existing = [...this.sessions.values()].find(
        (session) => session.matchId === id && session.idempotencyKey === idempotencyKey,
      );
      if (existing) return this.status(id);
    }

    const current = this.activeSession(id);
    if (current) {
      throw Object.assign(new Error(`Replay already ${current.phase} for this match`), {
        status: 409,
        code: 'REPLAY_BUSY',
        requestId: current.id,
      });
    }

    const bridge = this.activeBridge(options.bridgeId);
    if (!bridge && this.settings.requireBridge) {
      throw Object.assign(new Error('No replay engine connected. Start the local media bridge.'), {
        status: 503,
        code: 'REPLAY_ENGINE_OFFLINE',
      });
    }

    const session = newSession(id, options, this.settings);
    session.bridgeId = bridge?.id || 'simulator';
    session.engine = bridge?.info?.engine || 'simulator';
    this.sessions.set(session.id, session);
    console.log(`[replay] start ${session.id} match=${id} event=${session.eventType || '-'}`);

    if (!bridge) {
      // Simulator: keep the graphics sequence testable without a video engine.
      session.videoDurationMs = Number(options.clipDurationMs || options.bufferSeconds * 1000 || 8000);
      session.prepareTimer = setTimeout(() => this.handlePrepared(session, { durationMs: session.videoDurationMs }), 350);
    } else {
      const sent = this.sendToBridge(bridge.id, {
        type: 'prepare',
        requestId: session.id,
        matchId: session.matchId,
        eventType: session.eventType,
        ballId: session.ballId,
        camera: session.camera,
        speed: session.speed,
        bufferSeconds: session.bufferSeconds,
        preRollSeconds: session.preRollSeconds,
        postRollSeconds: session.postRollSeconds,
        clipId: session.clipId,
      });
      if (!sent) {
        this.failSession(session, 'Could not reach the replay engine.', 'BRIDGE_SEND_FAILED', { emergency: true });
      } else {
        session.prepareTimer = setTimeout(() => {
          if (session.phase !== 'preparing') return;
          this.failSession(session, 'Replay engine did not prepare a clip in time.', 'PREPARE_TIMEOUT', {
            emergency: true,
          });
        }, this.settings.prepareTimeoutMs);
      }
    }

    this.emitSession(session);
    return this.status(id);
  }

  handlePrepared(session, payload = {}) {
    if (!session || session.phase !== 'preparing') return;
    if (session.prepareTimer) clearTimeout(session.prepareTimer);
    session.prepareTimer = null;
    session.phase = 'replay-in';
    session.status = 'replay-in';
    session.message = 'Replay IN';
    session.preparedAt = now();
    session.videoDurationMs = Math.max(500, Number(payload.durationMs || payload.duration || 0) || session.bufferSeconds * 1000);
    session.clipPath = String(payload.path || session.clipPath || '');
    session.clipId = String(payload.clipId || session.clipId || '');
    this.emitSession(session);
    this.control(session, 'in', 'replay-in', {
      coverage: { start: 0.95, end: 2.45, switchAt: this.settings.switchInMs / 1000 },
    });

    // The renderer also emits cms:replay-switch. This timer is the safety net.
    session.switchInTimer = setTimeout(() => {
      this.sendSwitchReplay(session, 'timer');
    }, this.settings.switchInMs);

    session.holdTimer = setTimeout(() => {
      if (!session.switchedReplayAt && session.phase === 'replay-in') {
        this.sendSwitchReplay(session, 'hold-timeout');
      }
    }, this.settings.switchInMs + this.settings.holdTimeoutMs);
  }

  sendSwitchReplay(session, reason = 'renderer') {
    if (!session || session.switchReplaySent) return;
    session.switchReplaySent = true;
    session.phase = 'switching';
    session.status = 'switching';
    session.message = 'Switching to replay video';
    this.emitSession(session);
    const sent = this.sendToBridge(session.bridgeId, {
      type: 'switch-replay',
      requestId: session.id,
      matchId: session.matchId,
      reason,
    });
    if (!sent || session.bridgeId === 'simulator') {
      setTimeout(() => this.handleSwitchedReplay(session, {}), 120);
    } else {
      session.holdTimer = setTimeout(() => {
        if (!session.switchedReplayAt) this.failSession(session, 'Video engine did not acknowledge the replay cut.', 'SWITCH_TIMEOUT', { emergency: true });
      }, this.settings.holdTimeoutMs);
    }
  }

  handleSwitchedReplay(session, payload = {}) {
    if (!session || !['replay-in', 'switching'].includes(session.phase)) return;
    if (session.holdTimer) clearTimeout(session.holdTimer);
    session.holdTimer = null;
    session.switchedReplayAt = now();
    session.phase = 'switching';
    session.status = 'switching';
    session.message = 'Video switched; starting playback';
    this.emitSession(session);
    const sent = this.sendToBridge(session.bridgeId, {
      type: 'play',
      requestId: session.id,
      matchId: session.matchId,
      speed: session.speed,
      camera: session.camera,
    });
    if (!sent || session.bridgeId === 'simulator') {
      setTimeout(() => this.handlePlaying(session, { durationMs: session.videoDurationMs }), 150);
    } else {
      session.watchdogTimer = setTimeout(() => {
        if (session.phase !== 'playing') {
          this.failSession(session, 'Video engine did not start playback.', 'PLAY_TIMEOUT', { emergency: true });
        }
      }, this.settings.playTimeoutMs);
    }
  }

  handlePlaying(session, payload = {}) {
    if (!session || !['switching', 'replay-in'].includes(session.phase)) return;
    if (session.watchdogTimer) clearTimeout(session.watchdogTimer);
    session.watchdogTimer = null;
    session.phase = 'playing';
    session.status = 'playing';
    session.message = 'Playing replay';
    session.playingAt = now();
    if (payload.durationMs) session.videoDurationMs = Math.max(500, Number(payload.durationMs));
    this.emitSession(session);
    // The overlay is transparent; the video is already underneath. Wait for the
    // Replay IN stinger to finish so its exit wipe is not cut short.
    const overlayAt = (session.preparedAt || now()) + this.settings.overlayDelayMs;
    const overlayIn = Math.max(0, overlayAt - now());
    if (session.overlayTimer) clearTimeout(session.overlayTimer);
    session.overlayTimer = setTimeout(() => {
      session.overlayTimer = null;
      if (session.phase === 'playing') this.control(session, 'overlay', 'replay-overlay');
    }, overlayIn);

    // Persist the clip for later highlights if requested.
    if (session.saveHighlight && !session.saveSent) {
      session.saveSent = true;
      this.sendToBridge(session.bridgeId, {
        type: 'save-highlight',
        requestId: session.id,
        matchId: session.matchId,
        eventType: session.eventType,
        ballId: session.ballId,
      });
    }

    const maxMs = Math.min(
      this.settings.maxReplayMs,
      Math.max(5000, session.videoDurationMs + 15000),
    );
    session.watchdogTimer = setTimeout(() => {
      if (session.phase === 'playing') {
        this.handleEnded(session, { reason: 'watchdog' });
      }
    }, maxMs);
  }

  handleEnded(session, payload = {}) {
    if (!session || !['playing', 'switching', 'replay-in'].includes(session.phase)) return;
    if (session.watchdogTimer) clearTimeout(session.watchdogTimer);
    session.watchdogTimer = null;
    if (session.overlayTimer) clearTimeout(session.overlayTimer);
    session.overlayTimer = null;
    session.endedAt = now();
    session.phase = 'replay-out';
    session.status = 'replay-out';
    session.message = 'Replay OUT';
    this.emitSession(session);
    this.control(session, 'out', 'replay-out', {
      coverage: { start: 0.3, end: 1.55, switchAt: this.settings.switchOutMs / 1000 },
    });
    session.switchOutTimer = setTimeout(() => this.sendSwitchLive(session, 'timer'), this.settings.switchOutMs);
    session.holdTimer = setTimeout(() => {
      if (!session.switchedLiveAt) this.sendSwitchLive(session, 'hold-timeout');
    }, this.settings.switchOutMs + this.settings.holdTimeoutMs);
  }

  sendSwitchLive(session, reason = 'renderer') {
    if (!session || session.switchLiveSent) return;
    session.switchLiveSent = true;
    session.phase = 'returning';
    session.status = 'returning';
    session.message = 'Returning to live';
    this.emitSession(session);
    const sent = this.sendToBridge(session.bridgeId, {
      type: 'switch-live',
      requestId: session.id,
      matchId: session.matchId,
      reason,
    });
    if (!sent || session.bridgeId === 'simulator') {
      setTimeout(() => this.handleSwitchedLive(session, {}), 120);
    } else {
      session.holdTimer = setTimeout(() => {
        if (!session.switchedLiveAt) this.handleSwitchedLive(session, { forced: true });
      }, this.settings.holdTimeoutMs);
    }
  }

  handleSwitchedLive(session, payload = {}) {
    if (!session) return;
    if (session.holdTimer) clearTimeout(session.holdTimer);
    session.holdTimer = null;
    session.switchedLiveAt = now();
    session.phase = 'returning';
    session.status = 'returning';
    session.message = 'Returning to live';
    this.emitSession(session);

    // Keep the Replay OUT stinger on screen until its own animation completes.
    const liveAt = (session.endedAt || now()) + this.settings.outCompleteDelayMs;
    const wait = Math.max(0, liveAt - now());
    session.cleanupTimer = setTimeout(() => {
      session.phase = 'live';
      session.status = 'live';
      session.message = 'Live';
      this.emitSession(session);
      this.control(session, 'live', this.settings.restoreGraphic);
      session.cleanupTimer = setTimeout(() => {
        this.sessions.delete(session.id);
        this.emitAllStatus();
      }, 1800);
    }, wait);
  }

  failSession(session, message, code = 'REPLAY_ERROR', options = {}) {
    if (!session) return;
    this.clearTimers(session);
    session.phase = 'error';
    session.status = 'error';
    session.message = message;
    session.error = { code, message };
    this.emitSession(session);
    // Emergency return to live: never leave the broadcast on a transition.
    this.sendToBridge(session.bridgeId, {
      type: 'emergency-live',
      requestId: session.id,
      matchId: session.matchId,
      error: code,
    });
    this.control(session, 'live', this.settings.restoreGraphic, { error: message });
    session.cleanupTimer = setTimeout(() => {
      this.sessions.delete(session.id);
      this.emitAllStatus();
    }, 3500);
  }

  async cancel(matchId, requestId) {
    await this.init();
    const session = requestId
      ? this.sessions.get(String(requestId))
      : this.activeSession(String(matchId));
    if (!session) {
      return { ...this.status(matchId), message: 'No replay in progress' };
    }
    this.clearTimers(session);
    session.phase = 'cancelled';
    session.status = 'cancelled';
    session.message = 'Replay cancelled';
    this.emitSession(session);
    this.sendToBridge(session.bridgeId, {
      type: 'cancel',
      requestId: session.id,
      matchId: session.matchId,
    });
    this.sendToBridge(session.bridgeId, {
      type: 'switch-live',
      requestId: session.id,
      matchId: session.matchId,
      reason: 'cancel',
    });
    this.control(session, 'live', this.settings.restoreGraphic);
    session.cleanupTimer = setTimeout(() => {
      this.sessions.delete(session.id);
      this.emitAllStatus();
    }, 1500);
    return this.status(matchId);
  }

  async returnLive(matchId, requestId) {
    return this.cancel(matchId, requestId);
  }

  /** Exact cut acknowledgement from the graphics renderer (browser -> backend). */
  rendererEvent(matchId, payload = {}) {
    const requestId = payload.requestId ? String(payload.requestId) : '';
    const session = requestId
      ? this.sessions.get(requestId)
      : this.activeSession(String(matchId || ''));
    if (!session) return { ok: true, ignored: true };
    if (payload.event === 'cms:replay-switch' && !session.switchReplaySent) {
      this.sendSwitchReplay(session, 'renderer');
    }
    if (payload.event === 'cms:live-switch' && !session.switchLiveSent) {
      this.sendSwitchLive(session, 'renderer');
    }
    return { ok: true, phase: session.phase };
  }

  handleBridgeMessage(bridgeId, message = {}) {
    const bridge = this.bridges.get(bridgeId);
    if (bridge) {
      bridge.lastSeenAt = now();
      if (message.type === 'hello') {
        bridge.info = { ...bridge.info, ...(message.info || {}) };
        bridge.status = { ...bridge.status, ...(message.status || {}) };
        this.emitAllStatus();
        return;
      }
      if (message.type === 'status') {
        bridge.status = { ...bridge.status, ...(message.status || {}) };
        this.emitAllStatus();
        return;
      }
    }

    const session = message.requestId ? this.sessions.get(String(message.requestId)) : null;
    switch (message.type) {
      case 'prepared':
        this.handlePrepared(session, message);
        break;
      case 'switched-replay':
        this.handleSwitchedReplay(session, message);
        break;
      case 'playing':
        this.handlePlaying(session, message);
        break;
      case 'ended':
        this.handleEnded(session, message);
        break;
      case 'switched-live':
        this.handleSwitchedLive(session, message);
        break;
      case 'highlight-saved':
        if (session) {
          session.clipPath = String(message.path || session.clipPath || '');
          session.clipId = String(message.clipId || session.clipId || '');
          this.persistClip?.({
            id: newId('clip_'),
            matchId: session.matchId,
            ballEventId: session.ballId || null,
            eventType: session.eventType || '',
            camera: session.camera,
            speed: session.speed,
            path: session.clipPath,
            durationMs: Number(message.durationMs || session.videoDurationMs || 0),
            engine: session.engine,
            createdAt: now(),
          });
          this.emitSession(session);
        }
        break;
      case 'error':
        if (session) this.failSession(session, message.message || 'Replay engine error', message.code || 'BRIDGE_ERROR');
        break;
      case 'pong':
        break;
      default:
        break;
    }
  }

  /**
   * Called from the scoring write path. Auto-prepare/auto-broadcast a highlight
   * for a boundary or wicket, guarded against duplicate deliveries.
   */
  autoHighlight(matchId, payload = {}) {
    const eventType = String(payload.eventType || '').toLowerCase();
    if (!['four', 'six', 'wicket'].includes(eventType)) return null;
    if (this.settings.autoHighlight === 'off') return null;
    const ballId = String(payload.ballId || '');
    const key = `${matchId}:${ballId || payload.seq || payload.at || ''}`;
    if (!ballId || this.autoSeen.has(key)) return null;
    this.autoSeen.add(key);
    if (this.autoSeen.size > 500) this.autoSeen = new Set([...this.autoSeen].slice(-200));

    if (this.settings.autoHighlight === 'prepare') {
      const bridge = this.activeBridge();
      if (!bridge) return null;
      this.sendToBridge(bridge.id, {
        type: 'save-highlight',
        matchId,
        eventType,
        ballId,
        camera: this.settings.camera,
      });
      return { preparedOnly: true };
    }

    // broadcast
    const timer = setTimeout(() => {
      this.autoTimers.delete(key);
      this.start(matchId, {
        eventType,
        ballId,
        camera: this.settings.camera,
        speed: this.settings.speed,
        bufferSeconds: this.settings.bufferSeconds,
        idempotencyKey: `auto:${key}`,
        saveHighlight: true,
      }).catch((err) => {
        console.error('[replay] auto highlight failed:', err.message);
      });
    }, this.settings.autoDelayMs);
    this.autoTimers.set(key, timer);
    return { scheduled: true, delayMs: this.settings.autoDelayMs };
  }

  /** Called by the scoring path before a new ball is written. */
  noteDelivery(matchId, payload = {}) {
    return this.autoHighlight(matchId, payload);
  }
}

export const replayEngine = new ReplayEngine();
