import test from 'node:test';
import assert from 'node:assert/strict';
import { VMixDriver } from '../src/drivers/vmix.js';

const config = {
  vmixApiUrl: 'http://mock-vmix:8088/api/',
  vmixChannel: 'A',
  vmixGfxInput: 'ActiScore Graphics',
  vmixGfxOverlay: 1,
  vmixLiveFunction: 'ReplayLive',
  vmixMarkFunction: 'ReplayMarkInOutLive',
  vmixPlayFunction: 'ReplayPlayLastEventToOutput',
  vmixExportFunction: 'ReplayExportLastEvent',
  vmixStatusPollMs: 100000,
  bufferSeconds: 30,
  preRollSeconds: 6,
  postRollSeconds: 2,
  clipsDir: '/tmp/clips',
};

const log = { info() {}, warn() {}, error() {}, debug() {} };

function installFetch() {
  const calls = [];
  const original = globalThis.fetch;
  globalThis.fetch = async (url) => {
    const parsed = new URL(String(url));
    const fn = parsed.searchParams.get('Function') || '';
    calls.push({ fn, params: Object.fromEntries(parsed.searchParams.entries()) });
    if (!fn) {
      return new Response(
        '<vmix><version>27.0.0.1</version><recording>False</recording><active>1</active><preview>2</preview>' +
          '<overlays><overlay number="1"></overlay></overlays>' +
          '<replay state="Stopped" position="0" duration="0"></replay></vmix>',
        { status: 200 },
      );
    }
    return new Response('<ok/>', { status: 200 });
  };
  return { calls, restore: () => { globalThis.fetch = original; } };
}

test('vMix driver calls the replay API functions', async () => {
  const mock = installFetch();
  const events = [];
  const driver = new VMixDriver(config, log, () => {});
  driver.onEvent((event) => events.push(event));
  await driver.init();

  const prepared = await driver.prepare({ preRollSeconds: 6, bufferSeconds: 15 });
  assert.equal(prepared.durationMs, 15000);
  assert.ok(mock.calls.some((call) => call.fn === 'ReplayMarkInOutLive' && call.params.Value === '6'));

  await driver.switchReplay();
  assert.ok(mock.calls.some((call) => call.fn === 'OverlayInput1In'));
  assert.ok(mock.calls.some((call) => call.fn === 'ReplayPlayLastEventToOutput' && call.params.Channel === 'A'));

  await driver.play({ speed: 0.5 });
  assert.ok(mock.calls.some((call) => call.fn === 'ReplayChangeSpeed' && call.params.Value === '0.5'));
  assert.equal(driver.playing, true);

  driver.finish('test');
  assert.equal(events[0]?.type, 'ended');

  await driver.switchLive();
  assert.ok(mock.calls.some((call) => call.fn === 'ReplayLive'));
  await driver.close();
  mock.restore();
});
