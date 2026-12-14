import { ReplayDriver } from './base.js';
import { sleep } from '../util.js';

/** Deterministic driver for tests and editor previews. No real video. */
export class SimulatorDriver extends ReplayDriver {
  constructor(config, log, emit) {
    super(config, log, emit);
    this.playing = false;
    this.timer = null;
    this.startedAt = 0;
    this.durationMs = config.bufferSeconds * 1000;
  }

  get id() {
    return 'simulator';
  }

  get label() {
    return 'Simulator';
  }

  async init() {
    this.connected = true;
    this.log.info('simulator ready (no video engine)');
  }

  async status() {
    return {
      recording: true,
      bufferSeconds: this.config.bufferSeconds,
      details: { playing: this.playing, durationMs: this.durationMs },
    };
  }

  async prepare(options = {}) {
    this.durationMs = Math.max(1200, Number(options.bufferSeconds || this.config.bufferSeconds) * 1000);
    await sleep(180);
    return { durationMs: this.durationMs, clipId: `sim-${Date.now()}`, path: '', ready: true };
  }

  async switchReplay() {
    this.log.info('simulator: switch to replay');
  }

  async play(options = {}) {
    this.playing = true;
    this.startedAt = Date.now();
    this.log.info(`simulator: play ${this.durationMs}ms at ${options.speed || 1}x`);
    clearTimeout(this.timer);
    this.timer = setTimeout(() => {
      this.playing = false;
      this.event({ type: 'ended', reason: 'simulated' });
    }, this.durationMs);
    return { playing: true, durationMs: this.durationMs };
  }

  async stop() {
    clearTimeout(this.timer);
    this.timer = null;
    this.playing = false;
  }

  async switchLive() {
    this.log.info('simulator: switch to live');
  }

  async saveHighlight() {
    return { path: `simulator://${Date.now()}`, durationMs: this.durationMs };
  }

  async close() {
    await this.stop();
  }
}
