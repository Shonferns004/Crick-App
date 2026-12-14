import { WebSocket } from 'ws';
import { sleep } from './util.js';

/**
 * Outbound WebSocket link from the venue bridge to ActiScore.
 * No inbound port or tunnel is required at the venue.
 */
export class BackendLink {
  constructor(config, log) {
    this.config = config;
    this.log = log;
    this.ws = null;
    this.connected = false;
    this.closed = false;
    this.attempt = 0;
    this.heartbeat = null;
    this.onCommand = null;
    this.onOpen = null;
    this.onWelcome = null;
    this.onClose = null;
    this.lastPong = Date.now();
  }

  url() {
    const url = new URL(this.config.backendUrl);
    url.protocol = url.protocol === 'https:' ? 'wss:' : 'ws:';
    url.pathname = '/api/replay/bridge';
    url.search = '';
    return url.toString();
  }

  send(message) {
    if (!this.ws || this.ws.readyState !== WebSocket.OPEN) return false;
    try {
      this.ws.send(JSON.stringify(message));
      return true;
    } catch {
      return false;
    }
  }

  async connect() {
    this.closed = false;
    while (!this.closed) {
      try {
        await this.openOnce();
        this.attempt = 0;
        await new Promise((resolve) => {
          const check = setInterval(() => {
            if (!this.connected) {
              clearInterval(check);
              resolve();
            }
          }, 500);
        });
      } catch (err) {
        this.log.warn(`backend link failed: ${err.message}`);
      }
      if (this.closed) break;
      this.attempt += 1;
      const delay = Math.min(15000, 1000 * 2 ** Math.min(4, this.attempt));
      this.log.info(`reconnecting to ActiScore in ${Math.round(delay / 1000)}s`);
      await sleep(delay);
    }
  }

  openOnce() {
    return new Promise((resolve, reject) => {
      const url = this.url();
      this.log.info(`connecting to ${url}`);
      let settled = false;
      const ws = new WebSocket(url, {
        headers: { 'x-bridge-token': this.config.bridgeToken },
      });
      this.ws = ws;
      const fail = (err) => {
        if (settled) return;
        settled = true;
        try {
          ws.terminate();
        } catch {
          /* ignore */
        }
        reject(err);
      };
      const timer = setTimeout(() => fail(new Error('connect timeout')), 12000);
      ws.on('open', () => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        this.connected = true;
        this.lastPong = Date.now();
        this.log.info('connected to ActiScore replay bridge');
        this.heartbeat = setInterval(() => {
          if (Date.now() - this.lastPong > 45000) {
            this.log.warn('backend heartbeat lost; reconnecting');
            try {
              ws.terminate();
            } catch {
              /* ignore */
            }
            return;
          }
          this.send({ type: 'ping', at: Date.now() });
        }, 15000);
        this.heartbeat.unref?.();
        this.onOpen?.();
        resolve();
      });
      ws.on('message', (raw) => {
        let message = null;
        try {
          message = JSON.parse(String(raw));
        } catch {
          return;
        }
        if (!message || typeof message !== 'object') return;
        if (message.type === 'ping') {
          this.lastPong = Date.now();
          this.send({ type: 'pong', at: Date.now() });
          return;
        }
        if (message.type === 'pong') {
          this.lastPong = Date.now();
          return;
        }
        if (message.type === 'welcome') {
          this.onWelcome?.(message);
          return;
        }
        this.onCommand?.(message);
      });
      ws.on('error', (err) => {
        if (!settled) fail(err);
        else this.log.warn('backend socket error:', err.message);
      });
      ws.on('close', (code) => {
        this.connected = false;
        if (this.heartbeat) clearInterval(this.heartbeat);
        this.heartbeat = null;
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          reject(new Error(`closed ${code}`));
        }
        this.log.warn(`backend link closed (${code})`);
        this.onClose?.(code);
      });
    });
  }

  close() {
    this.closed = true;
    this.connected = false;
    if (this.heartbeat) clearInterval(this.heartbeat);
    this.heartbeat = null;
    try {
      this.ws?.close();
    } catch {
      /* ignore */
    }
  }
}
