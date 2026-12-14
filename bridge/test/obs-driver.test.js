import test from 'node:test';
import assert from 'node:assert/strict';
import { ObsDriver } from '../src/drivers/obs.js';

class FakeObs {
  constructor() {
    this.handlers = new Map();
    this.calls = [];
    this.connected = false;
  }
  on(name, handler) {
    this.handlers.set(name, handler);
  }
  async connect() {
    this.connected = true;
  }
  disconnect() {
    this.connected = false;
  }
  emit(name, payload) {
    this.handlers.get(name)?.(payload);
  }
  async call(method, params = {}) {
    this.calls.push({ method, params });
    switch (method) {
      case 'GetVersion':
        return { obsVersion: '30.0.0', obsWebSocketVersion: '5.5.0' };
      case 'GetSceneList':
        return {
          currentProgramSceneName: 'Live',
          scenes: ['Live', 'Replay', 'Replay End'].map((sceneName, index) => ({ sceneName, sceneIndex: index })),
        };
      case 'GetInputList':
        return {
          inputs: [
            { inputName: 'Camera', inputKind: 'dshow_input', unversionedInputKind: 'dshow_input' },
            { inputName: 'Replay Source', inputKind: 'replay_source', unversionedInputKind: 'replay_source' },
          ],
        };
      case 'GetHotkeyList':
        return {
          hotkeys: [
            'Replay Source Load replay',
            'Replay Source Save replay',
            'Replay Source Restart',
            'Replay Source Normal speed',
            'Replay Source Half speed',
          ],
        };
      case 'GetSourceFilterList':
        return {
          filters: [
            {
              filterName: 'Replay Source',
              filterKind: 'replay_filter_async',
              filterEnabled: true,
              filterSettings: { duration: 30 },
            },
          ],
        };
      case 'GetInputSettings':
        return { inputSettings: { duration: 30, next_scene: 'Replay End' } };
      case 'TriggerHotkeyByName':
      case 'SetCurrentProgramScene':
      case 'SetInputSettings':
      case 'SetSourceFilterSettings':
      case 'SetSceneItemEnabled':
      case 'PressInputPropertiesButton':
        return {};
      default:
        return {};
    }
  }
}

const config = {
  obsUrl: 'ws://fake',
  obsPassword: '',
  obsLiveScene: 'Live',
  obsReplayScene: 'Replay',
  obsReplayEndScene: 'Replay End',
  obsReplaySource: 'Replay Source',
  obsCameraSource: 'Camera',
  obsGfxScene: 'ActiScore GFX',
  obsGfxUrl: '',
  obsAutoSetup: false,
  obsLoadDelayMs: 1,
  obsSceneSettleMs: 1,
  obsHotkeys: {},
  bufferSeconds: 30,
  preRollSeconds: 6,
  postRollSeconds: 2,
  clipsDir: '/tmp/clips',
  logAllHotkeys: false,
};

const log = { info() {}, warn() {}, error() {}, debug() {} };

test('OBS driver discovers the replay source and hotkeys', async () => {
  const driver = new ObsDriver(config, log, () => {});
  driver.obs = new FakeObs();
  await driver.init();
  assert.equal(driver.replayInput.inputName, 'Replay Source');
  assert.equal(driver.cameraInput.inputName, 'Camera');
  assert.match(driver.hotkeyMap.load, /Load replay/i);
  assert.match(driver.hotkeyMap.restart, /Restart/i);
});

test('OBS driver runs the replay sequence API calls', async () => {
  const events = [];
  const driver = new ObsDriver(config, log, () => {});
  const fake = new FakeObs();
  driver.obs = fake;
  driver.onEvent((event) => events.push(event));
  await driver.init();

  await driver.prepare({ bufferSeconds: 15 });
  assert.ok(fake.calls.some((call) => call.method === 'TriggerHotkeyByName' && /Load replay/i.test(call.params.hotkeyName)));

  await driver.switchReplay();
  assert.ok(fake.calls.some((call) => call.method === 'SetCurrentProgramScene' && call.params.sceneName === 'Replay'));

  await driver.play({ speed: 0.5 });
  assert.ok(fake.calls.some((call) => call.method === 'TriggerHotkeyByName' && /Half speed/i.test(call.params.hotkeyName)));
  assert.ok(fake.calls.some((call) => call.method === 'TriggerHotkeyByName' && /Restart/i.test(call.params.hotkeyName)));
  assert.equal(driver.playing, true);

  fake.emit('CurrentProgramSceneChanged', { sceneName: 'Replay End' });
  assert.equal(events[0]?.type, 'ended');
  assert.equal(events[0]?.reason, 'next-scene');

  await driver.switchLive();
  assert.ok(fake.calls.some((call) => call.method === 'SetCurrentProgramScene' && call.params.sceneName === 'Live'));
  await driver.close();
});
