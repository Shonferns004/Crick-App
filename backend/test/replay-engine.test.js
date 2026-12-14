import test from 'node:test';
import assert from 'node:assert/strict';

process.env.DATABASE_URL = process.env.DATABASE_URL || 'postgres://test:test@127.0.0.1:5432/test';
process.env.REPLAY_REQUIRE_BRIDGE = '1';

const { ReplayEngine } = await import('../src/replay/engine.js');

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function makeEngine() {
  const events = [];
  const sent = [];
  const engine = new ReplayEngine();
  engine.configure({
    broadcast: (matchId, payload, event) => events.push({ matchId, payload, event }),
  });
  engine.settings = {
    ...engine.settings,
    bufferSeconds: 2,
    switchInMs: 5,
    switchOutMs: 5,
    overlayDelayMs: 5,
    outCompleteDelayMs: 5,
    holdTimeoutMs: 200,
    prepareTimeoutMs: 1000,
    playTimeoutMs: 1000,
    autoHighlight: 'prepare',
  };
  engine.registerBridge({
    id: 'test-bridge',
    send: (message) => sent.push(message),
    socket: { readyState: 1 },
    info: { engine: 'mock', label: 'Mock engine' },
    status: { recording: true, bufferSeconds: 2 },
  });
  return { engine, events, sent };
}

test('replay engine runs the full cut-point sequence', async () => {
  const { engine, events, sent } = makeEngine();
  const status = await engine.start('match-1', { bufferSeconds: 2, eventType: 'four' });
  const requestId = status.requestId;
  assert.ok(requestId);
  assert.equal(status.phase, 'preparing');
  assert.equal(sent[0].type, 'prepare');
  assert.equal(sent[0].requestId, requestId);

  engine.handleBridgeMessage('test-bridge', { type: 'prepared', requestId, durationMs: 2000 });
  await sleep(15);
  assert.ok(sent.some((message) => message.type === 'switch-replay'));
  assert.ok(events.some((entry) => entry.event === 'replay-control' && entry.payload.phase === 'in'));

  engine.handleBridgeMessage('test-bridge', { type: 'switched-replay', requestId });
  assert.ok(sent.some((message) => message.type === 'play'));

  engine.handleBridgeMessage('test-bridge', { type: 'playing', requestId, durationMs: 2000 });
  await sleep(15);
  assert.ok(events.some((entry) => entry.event === 'replay-control' && entry.payload.phase === 'overlay'));

  engine.handleBridgeMessage('test-bridge', { type: 'ended', requestId });
  await sleep(15);
  assert.ok(sent.some((message) => message.type === 'switch-live'));
  assert.ok(events.some((entry) => entry.event === 'replay-control' && entry.payload.phase === 'out'));

  engine.handleBridgeMessage('test-bridge', { type: 'switched-live', requestId });
  await sleep(15);
  assert.ok(events.some((entry) => entry.event === 'replay-control' && entry.payload.phase === 'live'));

  const session = engine.sessions.get(requestId);
  engine.clearTimers(session);
  engine.sessions.delete(requestId);
});

test('replay engine prevents duplicate replays and dedupes idempotency keys', async () => {
  const { engine } = makeEngine();
  const first = await engine.start('match-2', { bufferSeconds: 2, idempotencyKey: 'ball-1' });
  const again = await engine.start('match-2', { bufferSeconds: 2, idempotencyKey: 'ball-1' });
  assert.equal(first.requestId, again.requestId);

  await assert.rejects(
    () => engine.start('match-2', { bufferSeconds: 2, idempotencyKey: 'ball-2' }),
    (err) => err.code === 'REPLAY_BUSY',
  );

  const session = engine.sessions.get(first.requestId);
  engine.clearTimers(session);
  engine.sessions.delete(first.requestId);
});

test('renderer cut events are relayed to the bridge', async () => {
  const { engine, sent } = makeEngine();
  const status = await engine.start('match-3', { bufferSeconds: 2 });
  const requestId = status.requestId;
  engine.handleBridgeMessage('test-bridge', { type: 'prepared', requestId, durationMs: 2000 });
  const session = engine.sessions.get(requestId);
  session.switchReplaySent = false; // emulate the renderer arriving first
  const result = engine.rendererEvent('match-3', { event: 'cms:replay-switch', requestId });
  assert.equal(result.ok, true);
  assert.ok(sent.some((message) => message.type === 'switch-replay'));
  engine.clearTimers(session);
  engine.sessions.delete(requestId);
});
