export class ReplayDriver {
  constructor(config, log, emit) {
    this.config = config;
    this.log = log;
    this.emitEvent = emit || (() => {});
    this.eventHandler = null;
    this.connected = false;
  }

  get id() {
    return 'base';
  }

  get label() {
    return 'Replay driver';
  }

  onEvent(handler) {
    this.eventHandler = handler;
  }

  event(payload) {
    try {
      this.eventHandler?.(payload);
    } catch {
      /* ignore */
    }
  }

  async init() {}
  async status() {
    return { recording: false, bufferSeconds: this.config.bufferSeconds, details: {} };
  }
  async prepare() {
    return { durationMs: this.config.bufferSeconds * 1000, ready: true };
  }
  async play() {
    return { playing: true };
  }
  async stop() {}
  async switchReplay() {}
  async switchLive() {}
  async saveHighlight() {
    return { path: '' };
  }
  async emergencyLive() {
    await this.stop().catch(() => {});
    await this.switchLive().catch(() => {});
  }
  async close() {}
}
