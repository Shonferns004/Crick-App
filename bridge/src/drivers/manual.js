import { ReplayDriver } from './base.js';
import { sleep } from '../util.js';

/**
 * Manual-assisted driver for hardware switchers and systems without an API.
 * The bridge still runs the full graphics sequence; the operator gets explicit
 * instructions and the bridge acknowledges after a short delay so the show
 * never hangs on a transition.
 */
export class ManualDriver extends ReplayDriver {
  constructor(config, log, emit) {
    super(config, log, emit);
    this.playing = false;
    this.timer = null;
    this.durationMs = config.bufferSeconds * 1000;
  }

  get id() {
    return 'manual';
  }

  get label() {
    return 'Manual-assisted video switcher';
  }

  async init() {
    this.connected = true;
    this.log.warn('manual mode: the bridge will print video-switch instructions');
  }

  async status() {
    return {
      recording: false,
      bufferSeconds: this.config.bufferSeconds,
      details: { manual: true, playing: this.playing },
    };
  }

  async prepare(options = {}) {
    this.durationMs = Math.max(1200, Number(options.bufferSeconds || this.config.bufferSeconds) * 1000);
    this.log.info(`MANUAL: load/cue the replay clip now (${Math.round(this.durationMs / 1000)}s)`);
    await sleep(this.config.manualAckMs);
    return { durationMs: this.durationMs, ready: true };
  }

  async switchReplay() {
    this.log.info('MANUAL: switch the programme to the replay video NOW');
    await sleep(this.config.manualAckMs);
  }

  async play(options = {}) {
    this.playing = true;
    this.log.info(`MANUAL: start replay playback at ${options.speed || 1}x`);
    clearTimeout(this.timer);
    this.timer = setTimeout(() => {
      this.playing = false;
      this.event({ type: 'ended', reason: 'manual-timer' });
    }, this.durationMs);
    await sleep(this.config.manualAckMs);
    return { playing: true, durationMs: this.durationMs };
  }

  async stop() {
    clearTimeout(this.timer);
    this.timer = null;
    this.playing = false;
  }

  async switchLive() {
    this.log.info('MANUAL: return the programme to the live camera NOW');
    await sleep(this.config.manualAckMs);
  }

  async saveHighlight() {
    return { path: '', durationMs: this.durationMs };
  }

  async emergencyLive() {
    this.log.warn('MANUAL: EMERGENCY return to live now');
    await this.switchLive().catch(() => {});
  }

  async close() {
    await this.stop();
  }
}
