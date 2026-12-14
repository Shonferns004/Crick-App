import { createServer } from 'node:http';
import { config, logConfigSummary } from './config.js';
import { makeLogger, sleep } from './util.js';
import { createDriver } from './drivers/index.js';
import { BackendLink } from './backendLink.js';

const log = makeLogger('replay-bridge');
logConfigSummary(log.info);

let driver = null;
let link = null;
let currentRequestId = '';
let currentMatchId = '';
let currentPhase = 'idle';
let lastCommand = '';
let shuttingDown = false;

function driverInfo() {
  return {
    engine: driver?.id || 'unknown',
    label: driver?.label || 'Replay engine',
    capabilities: {
      prepare: true,
      switchReplay: true,
      play: true,
      switchLive: true,
      saveHighlight: true,
      endOfPlayback: true,
    },
    host: process.env.COMPUTERNAME || process.env.HOSTNAME || 'local',
    version: '1.0.0',
  };
}

async function driverStatus() {
  try {
    const status = await driver?.status();
    return status || { recording: false, bufferSeconds: config.bufferSeconds, details: {} };
  } catch (err) {
    return { recording: false, bufferSeconds: config.bufferSeconds, details: { error: err.message } };
  }
}

async function sendStatus(extra = {}) {
  const status = await driverStatus();
  link?.send({
    type: 'status',
    info: driverInfo(),
    status: { ...status, phase: currentPhase, requestId: currentRequestId, ...extra },
  });
  return status;
}

async function send(message) {
  if (!link?.send(message)) {
    log.warn('cannot send message: backend link is offline');
    return false;
  }
  return true;
}

async function handleCommand(message) {
  const type = String(message.type || '');
  const requestId = String(message.requestId || currentRequestId || '');
  if (requestId) currentRequestId = requestId;
  if (message.matchId) currentMatchId = String(message.matchId);
  lastCommand = type;
  log.info(`command ${type}${requestId ? ` (${requestId})` : ''}`);

  try {
    switch (type) {
      case 'prepare': {
        currentPhase = 'preparing';
        const result = await driver.prepare(message);
        currentPhase = 'ready';
        await send({ type: 'prepared', requestId, matchId: currentMatchId, ...result });
        await sendStatus({ phase: currentPhase });
        break;
      }
      case 'switch-replay': {
        currentPhase = 'switching';
        await driver.switchReplay(message);
        await send({ type: 'switched-replay', requestId, matchId: currentMatchId });
        await sendStatus({ phase: currentPhase });
        break;
      }
      case 'play': {
        currentPhase = 'playing';
        const result = await driver.play(message);
        await send({ type: 'playing', requestId, matchId: currentMatchId, ...result });
        await sendStatus({ phase: currentPhase });
        break;
      }
      case 'switch-live': {
        currentPhase = 'returning';
        await driver.switchLive(message);
        currentPhase = 'live';
        await send({ type: 'switched-live', requestId, matchId: currentMatchId });
        await sendStatus({ phase: currentPhase });
        break;
      }
      case 'stop': {
        await driver.stop(message);
        currentPhase = 'stopped';
        await send({ type: 'stopped', requestId, matchId: currentMatchId });
        await sendStatus({ phase: currentPhase });
        break;
      }
      case 'save-highlight': {
        const result = await driver.saveHighlight(message);
        await send({ type: 'highlight-saved', requestId, matchId: currentMatchId, ...result });
        break;
      }
      case 'cancel':
      case 'emergency-live':
      case 'return-live': {
        await driver.emergencyLive(message);
        currentPhase = 'live';
        await send({ type: 'switched-live', requestId, matchId: currentMatchId, emergency: type !== 'cancel' });
        await sendStatus({ phase: currentPhase });
        break;
      }
      case 'status': {
        await sendStatus();
        break;
      }
      default:
        log.warn(`unknown command ${type}`);
        await send({ type: 'error', requestId, code: 'UNKNOWN_COMMAND', message: `Unknown command ${type}` });
    }
  } catch (err) {
    log.error(`command ${type} failed:`, err.message);
    await send({
      type: 'error',
      requestId,
      matchId: currentMatchId,
      code: 'COMMAND_FAILED',
      message: err.message,
    });
    // Never leave the show on a transition.
    if (['switch-replay', 'play', 'prepare'].includes(type)) {
      await driver.emergencyLive(message).catch(() => {});
      await send({ type: 'switched-live', requestId, matchId: currentMatchId, emergency: true });
    }
  }
}

async function startLocalHttp() {
  if (!config.localHttpPort) return null;
  const server = createServer(async (req, res) => {
    const url = new URL(req.url || '/', 'http://localhost');
    res.setHeader('Content-Type', 'application/json');
    if (req.method === 'GET' && url.pathname === '/health') {
      res.end(JSON.stringify({ ok: true, driver: driverInfo(), phase: currentPhase, status: await driverStatus() }));
      return;
    }
    if (req.method === 'POST' && (url.pathname === '/event/ended' || url.pathname === '/ended')) {
      // vMix / custom playout can POST here when the clip finishes.
      if (typeof driver.finish === 'function') driver.finish('webhook');
      else {
        await send({ type: 'ended', requestId: currentRequestId, matchId: currentMatchId, reason: 'webhook' });
      }
      res.end(JSON.stringify({ ok: true }));
      return;
    }
    if (req.method === 'POST' && url.pathname === '/command') {
      let body = '';
      for await (const chunk of req) body += chunk;
      try {
        const message = JSON.parse(body || '{}');
        await handleCommand(message);
        res.end(JSON.stringify({ ok: true }));
      } catch (err) {
        res.statusCode = 400;
        res.end(JSON.stringify({ error: err.message }));
      }
      return;
    }
    res.statusCode = 404;
    res.end(JSON.stringify({ error: 'not found' }));
  });
  server.listen(config.localHttpPort, '127.0.0.1', () => {
    log.info(`local control http://127.0.0.1:${config.localHttpPort} (POST /event/ended for vMix)`);
  });
  return server;
}

async function main() {
  const onDriverEvent = (event) => {
    if (event.type === 'ended') {
      currentPhase = 'ended';
      log.info(`playback ended (${event.reason || 'driver'})`);
      void send({
        type: 'ended',
        requestId: currentRequestId,
        matchId: currentMatchId,
        reason: event.reason || 'driver',
        durationMs: event.durationMs,
      });
      void sendStatus({ phase: currentPhase });
    } else if (event.type === 'error') {
      log.error('driver error:', event.message || 'unknown');
      void send({
        type: 'error',
        requestId: currentRequestId,
        matchId: currentMatchId,
        code: event.code || 'DRIVER_ERROR',
        message: event.message || 'Driver error',
      });
    } else if (event.type === 'status') {
      void sendStatus(event.status || {});
    }
  };

  driver = await createDriver(config, log, () => {});
  driver.onEvent(onDriverEvent);

  link = new BackendLink(config, log);
  link.onOpen = async () => {
    await send({
      type: 'hello',
      info: driverInfo(),
      status: await driverStatus(),
    });
    log.info(`bridge ready: ${driver.label}`);
  };
  link.onCommand = (message) => {
    void handleCommand(message);
  };
  link.onWelcome = (message) => {
    log.info(`welcome from ActiScore; heartbeat ${message.heartbeatMs || 15000}ms`);
  };
  link.onClose = () => {
    log.warn('ActiScore link closed; commands will resume on reconnect');
  };

  await startLocalHttp();
  await link.connect();

  const statusTimer = setInterval(() => {
    if (link?.connected) void sendStatus();
  }, 5000);
  statusTimer.unref?.();

  const shutdown = async () => {
    if (shuttingDown) return;
    shuttingDown = true;
    log.info('shutting down');
    clearInterval(statusTimer);
    link?.close();
    await driver?.close().catch(() => {});
    await sleep(150);
    process.exit(0);
  };
  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}

main().catch((err) => {
  log.error('bridge failed to start:', err.message);
  process.exit(1);
});
