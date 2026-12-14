import { ReplayDriver } from './base.js';
import { ensureDir, fetchJson, newestFile, sleep, waitForNewFile } from '../util.js';

/**
 * Generic HTTP adapter.
 *
 * Use this for CasparCG, Wirecast, mimoLive, a hardware playout controller or
 * any custom player. Configure one URL per action. Every request is POST JSON:
 *
 *   { action, requestId, matchId, eventType, ballId, speed, camera,
 *     bufferSeconds, preRollSeconds, postRollSeconds, clipsDir }
 *
 * Responses may include:
 *   { ready, durationMs, path, playing, ended, message }
 *
 * The adapter also polls HTTP_STATUS_URL. If it returns { ended: true } the
 * bridge finishes the replay immediately; otherwise a duration fallback is used.
 */
export class HttpDriver extends ReplayDriver {
  constructor(config, log, emit) {
    super(config, log, emit);
    this.playing = false;
    this.playStartedAt = 0;
    this.expectedDurationMs = 0;
    this.pollTimer = null;
    this.fallbackTimer = null;
    this.lastStatus = null;
  }

  get id() {
    return 'generic-http';
  }

  get label() {
    return 'Generic HTTP video controller';
  }

  async init() {
    if (!this.config.http.switchReplayUrl && !this.config.http.playUrl) {
      throw new Error('HTTP_SWITCH_REPLAY_URL or HTTP_PLAY_URL is required for the HTTP driver');
    }
    this.connected = true;
    if (this.config.http.statusUrl) {
      this.pollTimer = setInterval(() => this.poll().catch(() => {}), 1000);
      this.pollTimer.unref?.();
    }
    this.log.info('HTTP video controller ready');
  }

  async post(url, action, payload = {}) {
    if (!url) throw new Error(`No URL configured for ${action}`);
    return fetchJson(
      url,
      {
        method: 'POST',
        headers: this.config.http.headers,
        body: JSON.stringify({
          action,
          clipsDir: this.config.clipsDir,
          ...payload,
        }),
      },
      12000,
    );
  }

  async status() {
    let live = this.lastStatus;
    if (this.config.http.statusUrl) {
      try {
        live = await fetchJson(this.config.http.statusUrl, { headers: this.config.http.headers });
        this.lastStatus = live;
      } catch {
        /* keep last */
      }
    }
    return {
      recording: Boolean(live?.recording ?? true),
      bufferSeconds: Number(live?.bufferSeconds || this.config.bufferSeconds),
      details: { driver: 'http', playing: this.playing, last: live },
    };
  }

  async prepare(options = {}) {
    const res = await this.post(this.config.http.prepareUrl, 'prepare', options);
    const durationMs = Math.max(
      1200,
      Number(res?.durationMs || Number(options.bufferSeconds || this.config.bufferSeconds) * 1000),
    );
    this.expectedDurationMs = durationMs;
    if (res?.ready === false) throw new Error(res?.message || 'Video controller is not ready');
    return { ...res, durationMs, ready: true };
  }

  async switchReplay(options = {}) {
    await this.post(this.config.http.switchReplayUrl, 'switch-replay', options);
  }

  async play(options = {}) {
    const res = await this.post(this.config.http.playUrl, 'play', options);
    this.playing = true;
    this.playStartedAt = Date.now();
    this.expectedDurationMs = Math.max(
      1200,
      Number(res?.durationMs || this.expectedDurationMs || this.config.bufferSeconds * 1000),
    );
    clearTimeout(this.fallbackTimer);
    this.fallbackTimer = setTimeout(() => this.finish('fallback-timer'), this.expectedDurationMs + 6000);
    return { playing: true, durationMs: this.expectedDurationMs };
  }

  async poll() {
    if (!this.playing || !this.config.http.statusUrl) return;
    const status = await this.status();
    const live = status.details?.last;
    if (live?.ended === true || (live?.playing === false && Date.now() - this.playStartedAt > 1200)) {
      this.finish('status');
    }
  }

  finish(reason) {
    if (!this.playing) return;
    this.playing = false;
    clearTimeout(this.fallbackTimer);
    this.fallbackTimer = null;
    this.event({ type: 'ended', reason });
  }

  async stop() {
    clearTimeout(this.fallbackTimer);
    this.fallbackTimer = null;
    this.playing = false;
    if (this.config.http.stopUrl) await this.post(this.config.http.stopUrl, 'stop').catch(() => {});
  }

  async switchLive() {
    clearTimeout(this.fallbackTimer);
    this.fallbackTimer = null;
    this.playing = false;
    await this.post(this.config.http.switchLiveUrl, 'switch-live').catch((err) =>
      this.log.warn('HTTP: switch-live failed:', err.message),
    );
  }

  async saveHighlight() {
    ensureDir(this.config.clipsDir);
    const since = Date.now();
    const res = await this.post(this.config.http.saveUrl, 'save-highlight').catch(() => null);
    if (res?.path) return { path: res.path, durationMs: res.durationMs || this.expectedDurationMs };
    const file = await waitForNewFile(this.config.clipsDir, since, 15000);
    return { path: file?.path || '', durationMs: this.expectedDurationMs };
  }

  async emergencyLive() {
    await this.switchLive().catch(() => {});
  }

  async close() {
    clearInterval(this.pollTimer);
    clearTimeout(this.fallbackTimer);
  }
}
