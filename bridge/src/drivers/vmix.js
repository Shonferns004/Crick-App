import { ReplayDriver } from './base.js';
import {
  ensureDir,
  newestFile,
  sleep,
  waitForNewFile,
  xmlAttributes,
  xmlText,
} from '../util.js';

/**
 * vMix 4K/Pro Replay driver.
 *
 * vMix Replay continuously records the configured camera inputs. The bridge
 * marks the last N seconds as an event, plays the last event to output, changes
 * speed, and returns to live. Exact playback end is read from the vMix status
 * XML when available, with a duration fallback and an optional webhook.
 */
export class VMixDriver extends ReplayDriver {
  constructor(config, log, emit) {
    super(config, log, emit);
    this.playing = false;
    this.started = false;
    this.playStartedAt = 0;
    this.expectedDurationMs = 0;
    this.pollTimer = null;
    this.fallbackTimer = null;
    this.lastEndAt = 0;
    this.lastStatusXml = '';
    this.webhookEndHandler = null;
  }

  get id() {
    return 'vmix-replay';
  }

  get label() {
    return 'vMix Replay';
  }

  async init() {
    await this.ping();
    this.connected = true;
    this.pollTimer = setInterval(() => {
      this.poll().catch(() => {});
    }, this.config.vmixStatusPollMs);
    this.pollTimer.unref?.();
    this.log.info(`vMix connected: ${this.config.vmixApiUrl}`);
  }

  async ping() {
    const res = await fetch(this.config.vmixApiUrl, { signal: AbortSignal.timeout(5000) });
    if (!res.ok) throw new Error(`vMix API ${res.status}`);
    this.lastStatusXml = await res.text();
    return this.lastStatusXml;
  }

  async api(functionName, params = {}) {
    const url = new URL(this.config.vmixApiUrl);
    url.searchParams.set('Function', functionName);
    for (const [key, value] of Object.entries(params)) {
      if (value !== undefined && value !== null && value !== '') url.searchParams.set(key, String(value));
    }
    const res = await fetch(url, { signal: AbortSignal.timeout(8000) });
    if (!res.ok) throw new Error(`vMix ${functionName} failed (${res.status})`);
    return res.text();
  }

  parseReplay(xml) {
    const innerMatch = /<replay[^>]*>([\s\S]*?)<\/replay>/i.exec(xml || '');
    const attrs = xmlAttributes(xml, 'replay');
    const inner = innerMatch ? innerMatch[1] : '';
    const state = attrs.state || xmlText(inner, 'state') || '';
    const position = Number(attrs.position ?? xmlText(inner, 'position') ?? 0);
    const duration = Number(attrs.duration ?? xmlText(inner, 'duration') ?? 0);
    if (!state && !position && !duration) return null;
    return { state, position, duration };
  }

  async status() {
    let xml = this.lastStatusXml;
    try {
      const res = await fetch(this.config.vmixApiUrl, { signal: AbortSignal.timeout(3000) });
      if (res.ok) {
        xml = await res.text();
        this.lastStatusXml = xml;
      }
    } catch {
      /* keep last */
    }
    const replay = this.parseReplay(xml);
    const inputs = [...(xml || '').matchAll(/<input\s+([^>]*?)>/gi)].map((match) => {
      const attrs = {};
      for (const piece of match[1].matchAll(/([A-Za-z0-9_:.-]+)="([^"]*)"/g)) attrs[piece[1]] = piece[2];
      return { title: attrs.title || '', type: attrs.type || '', state: attrs.state || '', number: attrs.number || '' };
    });
    return {
      recording: Boolean(replay) || this.connected,
      bufferSeconds: this.config.bufferSeconds,
      details: {
        driver: 'vmix',
        connected: this.connected,
        recording: xmlText(xml, 'recording'),
        active: xmlText(xml, 'active'),
        preview: xmlText(xml, 'preview'),
        replay,
        inputs: inputs.slice(0, 30),
        channel: this.config.vmixChannel,
        gfxInput: this.config.vmixGfxInput,
      },
    };
  }

  async poll() {
    if (!this.playing) return;
    const status = await this.status();
    const replay = status.details?.replay;
    if (!replay) {
      if (this.expectedDurationMs && Date.now() - this.playStartedAt > this.expectedDurationMs + 4000) {
        this.finish('fallback-timer');
      }
      return;
    }
    const state = String(replay.state || '').toLowerCase();
    const ended =
      state.includes('stop') ||
      (replay.duration > 0 && replay.position >= replay.duration - 250) ||
      (state.includes('pause') && Date.now() - this.playStartedAt > 1500);
    if (ended) this.finish('vmix-status');
    else if (this.expectedDurationMs && Date.now() - this.playStartedAt > this.expectedDurationMs + 5000) {
      this.finish('fallback-timer');
    }
  }

  finish(reason) {
    if (!this.playing) return;
    this.playing = false;
    this.started = false;
    this.lastEndAt = Date.now();
    clearTimeout(this.fallbackTimer);
    this.fallbackTimer = null;
    this.log.info(`vMix: replay ended (${reason})`);
    this.event({ type: 'ended', reason });
  }

  async prepare(options = {}) {
    const seconds = Math.max(3, Number(options.preRollSeconds ?? this.config.preRollSeconds));
    await this.api(this.config.vmixMarkFunction, { Value: seconds });
    this.expectedDurationMs = Math.max(
      1200,
      Number(options.bufferSeconds || this.config.bufferSeconds) * 1000,
    );
    this.log.info(`vMix: marked last ${seconds}s as replay event`);
    await sleep(150);
    return { durationMs: this.expectedDurationMs, ready: true, clipId: `vmix-${Date.now()}` };
  }

  async ensureGfxOverlay() {
    if (!this.config.vmixGfxInput) return;
    const n = Math.max(1, Math.min(4, Number(this.config.vmixGfxOverlay) || 1));
    const xml = this.lastStatusXml || '';
    const overlayMatch = new RegExp(`<overlay number="${n}">([\\s\\S]*?)</overlay>`, 'i').exec(xml);
    const current = overlayMatch ? overlayMatch[1].replace(/<[^>]+>/g, '').trim() : '';
    if (current) return;
    await this.api(`OverlayInput${n}In`, { Input: this.config.vmixGfxInput }).catch((err) =>
      this.log.warn('vMix: could not show graphics overlay:', err.message),
    );
  }

  async switchReplay() {
    await this.ensureGfxOverlay();
    if (!this.started) {
      await this.api(this.config.vmixPlayFunction, { Channel: this.config.vmixChannel });
      this.started = true;
    }
    await sleep(120);
  }

  async play(options = {}) {
    const speed = Number(options.speed || 1);
    await this.ensureGfxOverlay();
    if (!this.started) {
      await this.api(this.config.vmixPlayFunction, { Channel: this.config.vmixChannel });
      this.started = true;
    }
    await this.api('ReplayChangeSpeed', { Value: speed <= 0.6 ? 0.5 : speed, Channel: this.config.vmixChannel }).catch(
      (err) => this.log.warn('vMix: could not set replay speed:', err.message),
    );
    this.playing = true;
    this.playStartedAt = Date.now();
    this.expectedDurationMs = Math.max(1200, this.expectedDurationMs || this.config.bufferSeconds * 1000);
    clearTimeout(this.fallbackTimer);
    this.fallbackTimer = setTimeout(() => this.finish('fallback-timer'), this.expectedDurationMs + 6000);
    return { playing: true, durationMs: this.expectedDurationMs };
  }

  async stop() {
    clearTimeout(this.fallbackTimer);
    this.fallbackTimer = null;
    this.playing = false;
    this.started = false;
    await this.api('ReplayPause', { Channel: this.config.vmixChannel }).catch(() => {});
  }

  async switchLive() {
    clearTimeout(this.fallbackTimer);
    this.fallbackTimer = null;
    this.playing = false;
    this.started = false;
    await this.api(this.config.vmixLiveFunction).catch((err) =>
      this.log.warn(`vMix: ${this.config.vmixLiveFunction} failed:`, err.message),
    );
  }

  async saveHighlight() {
    ensureDir(this.config.clipsDir);
    const since = Date.now();
    await this.api(this.config.vmixExportFunction, { Value: this.config.clipsDir }).catch((err) =>
      this.log.warn('vMix: export failed:', err.message),
    );
    const file = await waitForNewFile(this.config.clipsDir, since, 15000);
    return { path: file?.path || '', durationMs: this.expectedDurationMs };
  }

  /** vMix can call the bridge webhook when its replay finishes. */
  onWebhookEnded(handler) {
    this.webhookEndHandler = handler;
  }

  async emergencyLive() {
    await this.switchLive().catch(() => {});
  }

  async close() {
    clearInterval(this.pollTimer);
    clearTimeout(this.fallbackTimer);
  }
}
