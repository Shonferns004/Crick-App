import { WebSocketServer } from 'ws';
import { newId, now, one } from '../db.js';
import { verifyDeviceToken } from '../auth.js';
import { replayEngine } from './engine.js';

/**
 * Outbound bridge endpoint for the local media controller.
 *
 * The bridge runs on the OBS / vMix / playout PC and connects *out* to this
 * server, so no inbound port, tunnel or port-forward is needed on the venue
 * network. One token authenticates the bridge.
 */

const PATH = '/api/replay/bridge';
const TOKEN = () => process.env.REPLAY_BRIDGE_TOKEN || 'cricket-bridge';
const HEARTBEAT_MS = 15000;
const STALE_MS = 50000;

let wss = null;
let heartbeat = null;
let upgradeHandler = null;
let serverRef = null;

function tokenFrom(req) {
  try {
    const url = new URL(req.url || '', 'http://localhost');
    return url.searchParams.get('token') || req.headers['x-bridge-token'] || '';
  } catch {
    return req.headers['x-bridge-token'] || '';
  }
}

export function startReplayBridge(httpServer) {
  if (wss) return wss;
  serverRef = httpServer;
  wss = new WebSocketServer({ noServer: true });

  upgradeHandler = (req, socket, head) => {
    let pathname = '';
    try {
      pathname = new URL(req.url || '', 'http://localhost').pathname;
    } catch {
      return;
    }
    if (pathname !== PATH) return; // leave other upgrade listeners alone
    const reject = () => {
      socket.write('HTTP/1.1 401 Unauthorized\r\n\r\n');
      socket.destroy();
    };
    // Retirement switch: set RETIRE_STATIC_BRIDGE_TOKEN=1 once every venue runs
    // a paired device (POST /api/v1/broadcast/pair) instead of the shared token.
    const staticRetired = String(process.env.RETIRE_STATIC_BRIDGE_TOKEN || '') === '1';
    if (!staticRetired && tokenFrom(req) === TOKEN()) {
      wss.handleUpgrade(req, socket, head, (ws) => wss.emit('connection', ws, req));
      return;
    }
    // Scoped paired-device tokens (from /api/v1/broadcast/pair) are also accepted.
    const authHeader = String(req.headers.authorization || '');
    const deviceToken = String(
      req.headers['x-device-token'] || (authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : ''),
    );
    if (!deviceToken) return reject();
    (async () => {
      try {
        const payload = verifyDeviceToken(deviceToken);
        const device = await one(
          'SELECT id, revoked_at, match_id FROM broadcast_devices WHERE id = $1',
          [payload.sub],
        );
        if (!device || device.revoked_at) throw new Error('device revoked');
        wss.handleUpgrade(req, socket, head, (ws) => {
          req.deviceId = device.id;
          req.deviceMatchId = device.match_id;
          wss.emit('connection', ws, req);
        });
      } catch {
        reject();
      }
    })();
  };
  httpServer.on('upgrade', upgradeHandler);

  wss.on('connection', (ws, req) => {
    const id = newId('bridge_');
    const send = (message) => {
      if (ws.readyState !== 1) return false;
      try {
        ws.send(JSON.stringify({ ...message, bridgeId: id }));
        return true;
      } catch {
        return false;
      }
    };
    const record = replayEngine.registerBridge({
      id,
      send,
      socket: ws,
      info: { engine: 'unknown', label: 'Local bridge', connectedAt: now() },
      status: { recording: false, bufferSeconds: replayEngine.settings.bufferSeconds },
    });
    record.info.remoteAddress = req.socket?.remoteAddress || '';

    send({
      type: 'welcome',
      bridgeId: id,
      serverTime: now(),
      settings: replayEngine.settings,
      heartbeatMs: HEARTBEAT_MS,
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
        replayEngine.touchBridge(id);
        send({ type: 'pong', serverTime: now() });
        return;
      }
      if (message.type === 'pong') {
        replayEngine.touchBridge(id);
        return;
      }
      replayEngine.handleBridgeMessage(id, message);
    });

    ws.on('pong', () => replayEngine.touchBridge(id));
    ws.on('error', (err) => console.error(`[replay] bridge socket error ${id}:`, err.message));
    ws.on('close', (code) => replayEngine.unregisterBridge(id, `closed ${code}`));
  });

  heartbeat = setInterval(() => {
    const stale = now() - STALE_MS;
    for (const bridge of replayEngine.bridges.values()) {
      if (bridge.lastSeenAt < stale) {
        try {
          bridge.socket?.terminate();
        } catch {
          /* ignore */
        }
        replayEngine.unregisterBridge(bridge.id, 'heartbeat timeout');
        continue;
      }
      try {
        bridge.socket?.ping();
        bridge.send?.({ type: 'ping', serverTime: now() });
      } catch {
        /* ignore */
      }
    }
  }, HEARTBEAT_MS);
  heartbeat.unref?.();

  console.log(`[replay] bridge endpoint ws://<host>${PATH} (token ${TOKEN() === 'cricket-bridge' ? 'default — change it' : 'set'})`);
  return wss;
}

export function stopReplayBridge() {
  if (heartbeat) clearInterval(heartbeat);
  heartbeat = null;
  if (serverRef && upgradeHandler) serverRef.off('upgrade', upgradeHandler);
  upgradeHandler = null;
  for (const bridge of replayEngine.bridges.values()) {
    try {
      bridge.socket?.close();
    } catch {
      /* ignore */
    }
  }
  wss?.close();
  wss = null;
  serverRef = null;
}
