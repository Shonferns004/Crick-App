import OBSWebSocket from 'obs-websocket-js';
import { ReplayDriver } from './base.js';
import {
  ensureDir,
  newestFile,
  normalize,
  sleep,
  waitForNewFile,
} from '../util.js';

/**
 * OBS Studio 28+ driver.
 *
 * Recommended setup: Exeldro's Replay Source plugin.
 * - async replay filter on the clean camera source
 * - replay source with the same name as the filter
 * - replay source "Next scene" = Replay End
 *
 * The driver also discovers hotkeys automatically and can optionally build the
 * scene/source skeleton (OBS_AUTO_SETUP=1).
 */
export class ObsDriver extends ReplayDriver {
  constructor(config, log, emit) {
    super(config, log, emit);
    this.obs = new OBSWebSocket();
    this.scenes = [];
    this.inputs = [];
    this.hotkeys = [];
    this.hotkeyMap = {};
    this.replayInput = null;
    this.cameraInput = null;
    this.playing = false;
    this.playStartedAt = 0;
    this.expectedDurationMs = 0;
    this.fallbackTimer = null;
    this.lastEndAt = 0;
  }

  get id() {
    return 'obs-replay-source';
  }

  get label() {
    return `OBS · ${this.replayInput?.inputName || 'Replay Source'}`;
  }

  async init() {
    this.obs.on('ConnectionClosed', () => {
      this.connected = false;
      this.log.warn('OBS WebSocket closed');
      this.event({ type: 'status', status: { connected: false } });
    });
    this.obs.on('ConnectionError', (err) => {
      this.log.error('OBS WebSocket error:', err?.message || String(err));
    });
    this.obs.on('CurrentProgramSceneChanged', ({ sceneName }) => {
      if (sceneName === this.config.obsReplayEndScene && this.playing) {
        clearTimeout(this.fallbackTimer);
        this.fallbackTimer = null;
        this.playing = false;
        this.lastEndAt = Date.now();
        this.log.info('OBS: replay source reached its Next scene → playback ended');
        this.event({ type: 'ended', reason: 'next-scene' });
      }
    });
    this.obs.on('MediaInputPlaybackEnded', ({ inputName }) => {
      if (inputName && inputName === this.replayInput?.inputName && this.playing) {
        clearTimeout(this.fallbackTimer);
        this.fallbackTimer = null;
        this.playing = false;
        this.lastEndAt = Date.now();
        this.event({ type: 'ended', reason: 'media-ended' });
      }
    });

    await this.obs.connect(this.config.obsUrl, this.config.obsPassword || undefined);
    this.connected = true;
    this.log.info(`OBS connected: ${this.config.obsUrl}`);
    await this.discover();
    if (this.config.obsAutoSetup) {
      await this.autoSetup().catch((err) => this.log.warn('OBS auto setup failed:', err.message));
    }
    this.logStatus();
  }

  async discover() {
    const version = await this.obs.call('GetVersion').catch(() => null);
    if (version) this.log.info(`OBS ${version.obsVersion} · WebSocket ${version.obsWebSocketVersion}`);
    const sceneList = await this.obs.call('GetSceneList');
    this.scenes = (sceneList.scenes || []).map((scene) => scene.sceneName);
    const inputList = await this.obs.call('GetInputList');
    this.inputs = inputList.inputs || [];
    const hotkeyList = await this.obs.call('GetHotkeyList').catch(() => ({ hotkeys: [] }));
    this.hotkeys = hotkeyList.hotkeys || [];
    if (this.config.logAllHotkeys) {
      this.log.info('OBS hotkeys:', this.hotkeys.filter((h) => /replay/i.test(h)));
    }

    this.replayInput =
      this.inputs.find((input) => input.inputName === this.config.obsReplaySource) ||
      this.inputs.find((input) => /replay/i.test(input.inputKind || '') || /replay/i.test(input.unversionedInputKind || '')) ||
      null;
    this.cameraInput =
      this.inputs.find((input) => input.inputName === this.config.obsCameraSource) ||
      this.inputs.find((input) =>
        ['dshow_input', 'v4l2_input', 'ndi_source', 'ffmpeg_source', 'decklink-input', 'screen_capture'].some((kind) =>
          String(input.inputKind || '').includes(kind),
        ),
      ) ||
      null;

    this.hotkeyMap = this.resolveHotkeys();
    if (!this.replayInput) {
      this.log.warn(`OBS: no replay source found. Set OBS_REPLAY_SOURCE (currently "${this.config.obsReplaySource}").`);
    }
    if (!this.hotkeyMap.load) {
      this.log.warn('OBS: no "Load replay" hotkey found. Bind it in OBS Settings → Hotkeys, or set OBS_LOAD_HOTKEY.');
    }
    if (!this.hotkeyMap.restart) {
      this.log.warn('OBS: no "Restart" hotkey found. The replay source may auto-play via its Visibility Action.');
    }
    if (!this.scenes.includes(this.config.obsLiveScene)) {
      this.log.warn(`OBS: live scene "${this.config.obsLiveScene}" not found. Scenes: ${this.scenes.join(', ')}`);
    }
    if (!this.scenes.includes(this.config.obsReplayScene)) {
      this.log.warn(`OBS: replay scene "${this.config.obsReplayScene}" not found.`);
    }
  }

  resolveHotkeys() {
    const find = (...patterns) => {
      for (const hotkey of this.hotkeys) {
        const value = normalize(hotkey);
        if (patterns.every((pattern) => value.includes(normalize(pattern)))) return hotkey;
      }
      return '';
    };
    return {
      load: this.config.obsHotkeys.load || find('replay', 'load'),
      save: this.config.obsHotkeys.save || find('replay', 'save'),
      restart: this.config.obsHotkeys.restart || find('replay', 'restart'),
      pause: this.config.obsHotkeys.pause || find('replay', 'pause'),
      normal: this.config.obsHotkeys.normal || find('replay', 'normal'),
      half: this.config.obsHotkeys.half || find('replay', 'half'),
    };
  }

  logStatus() {
    this.log.info('OBS map:', {
      replaySource: this.replayInput?.inputName || null,
      cameraSource: this.cameraInput?.inputName || null,
      hotkeys: this.hotkeyMap,
      scenes: {
        live: this.config.obsLiveScene,
        replay: this.config.obsReplayScene,
        end: this.config.obsReplayEndScene,
      },
    });
  }

  async triggerHotkey(action, candidates = []) {
    const hotkey = this.hotkeyMap[action];
    if (hotkey) {
      await this.obs.call('TriggerHotkeyByName', { hotkeyName: hotkey });
      return true;
    }
    if (!this.replayInput) return false;
    for (const propertyName of candidates) {
      try {
        await this.obs.call('PressInputPropertiesButton', {
          inputName: this.replayInput.inputName,
          propertyName,
        });
        return true;
      } catch {
        /* try next */
      }
    }
    return false;
  }

  async status() {
    let bufferSeconds = this.config.bufferSeconds;
    let recording = Boolean(this.replayInput);
    let filter = null;
    if (this.cameraInput) {
      try {
        const list = await this.obs.call('GetSourceFilterList', { sourceName: this.cameraInput.inputName });
        filter = (list.filters || []).find(
          (entry) =>
            normalize(entry.filterName) === normalize(this.replayInput?.inputName || this.config.obsReplaySource) ||
            /replay/i.test(entry.filterKind || ''),
        ) || null;
        if (filter?.filterSettings?.duration) bufferSeconds = Number(filter.filterSettings.duration);
        if (filter) recording = Boolean(filter.filterEnabled);
      } catch {
        /* filter list may be unavailable */
      }
    }
    return {
      recording,
      bufferSeconds,
      details: {
        driver: 'obs',
        connected: this.connected,
        replaySource: this.replayInput?.inputName || null,
        cameraSource: this.cameraInput?.inputName || null,
        scenes: {
          live: this.config.obsLiveScene,
          replay: this.config.obsReplayScene,
          end: this.config.obsReplayEndScene,
        },
        hotkeys: this.hotkeyMap,
        filter: filter ? { name: filter.filterName, kind: filter.filterKind, enabled: filter.filterEnabled } : null,
        playing: this.playing,
      },
    };
  }

  async prepare(options = {}) {
    if (!this.replayInput) throw new Error('No OBS replay source found. Set OBS_REPLAY_SOURCE.');
    const loaded = await this.triggerHotkey('load', ['load', 'load_replay', 'trigger', 'replay']);
    if (!loaded) throw new Error('Could not trigger "Load replay". Bind the Replay Source hotkey in OBS.');
    await sleep(this.config.obsLoadDelayMs);
    const bufferSeconds = Number(options.bufferSeconds || this.config.bufferSeconds);
    return {
      durationMs: Math.max(1000, bufferSeconds * 1000),
      ready: true,
      clipId: `obs-${Date.now()}`,
    };
  }

  async switchReplay() {
    if (!this.scenes.includes(this.config.obsReplayScene)) {
      throw new Error(`OBS replay scene "${this.config.obsReplayScene}" not found.`);
    }
    await this.obs.call('SetCurrentProgramScene', { sceneName: this.config.obsReplayScene });
    await sleep(this.config.obsSceneSettleMs);
  }

  async play(options = {}) {
    const speed = Number(options.speed || 1);
    if (speed <= 0.6) await this.triggerHotkey('half', ['half']);
    else await this.triggerHotkey('normal', ['normal']);
    const restarted = await this.triggerHotkey('restart', ['restart', 'play']);
    if (!restarted) {
      this.log.warn('OBS: no Restart hotkey. Relying on the replay source Visibility Action to start playback.');
    }
    this.playing = true;
    this.playStartedAt = Date.now();
    this.expectedDurationMs = Math.max(1200, Number(options.bufferSeconds || this.config.bufferSeconds) * 1000);
    clearTimeout(this.fallbackTimer);
    this.fallbackTimer = setTimeout(() => {
      if (!this.playing) return;
      this.playing = false;
      this.log.warn('OBS: playback end not reported by OBS; using fallback timer');
      this.event({ type: 'ended', reason: 'fallback-timer' });
    }, this.expectedDurationMs + 4000);
    return { playing: true, durationMs: this.expectedDurationMs };
  }

  async stop() {
    clearTimeout(this.fallbackTimer);
    this.fallbackTimer = null;
    this.playing = false;
    await this.triggerHotkey('pause', ['pause']).catch(() => {});
  }

  async switchLive() {
    clearTimeout(this.fallbackTimer);
    this.fallbackTimer = null;
    this.playing = false;
    if (!this.scenes.includes(this.config.obsLiveScene)) {
      this.log.warn(`OBS: live scene "${this.config.obsLiveScene}" not found`);
      return;
    }
    await this.obs.call('SetCurrentProgramScene', { sceneName: this.config.obsLiveScene });
    await sleep(this.config.obsSceneSettleMs);
  }

  async saveHighlight() {
    ensureDir(this.config.clipsDir);
    const since = Date.now();
    const saved = await this.triggerHotkey('save', ['save', 'save_replay']);
    if (!saved) {
      this.log.warn('OBS: no "Save replay" hotkey. Highlight file not saved.');
      return { path: '' };
    }
    const file = await waitForNewFile(this.config.clipsDir, since, 10000);
    if (!file) {
      this.log.warn(`OBS: replay saved but no new file appeared in ${this.config.clipsDir}`);
      return { path: '' };
    }
    return { path: file.path, durationMs: this.expectedDurationMs || this.config.bufferSeconds * 1000 };
  }

  async emergencyLive() {
    await this.stop().catch(() => {});
    await this.switchLive().catch(() => {});
  }

  async close() {
    clearTimeout(this.fallbackTimer);
    try {
      this.obs.disconnect();
    } catch {
      /* ignore */
    }
  }

  // ------------------------------------------------------------- auto setup

  async ensureScene(name) {
    if (this.scenes.includes(name)) return;
    await this.obs.call('CreateScene', { sceneName: name });
    this.scenes.push(name);
    this.log.info(`OBS: created scene "${name}"`);
  }

  async sceneItems(sceneName) {
    const list = await this.obs.call('GetSceneItemList', { sceneName });
    return list.sceneItems || [];
  }

  async ensureNestedScene(parent, child) {
    if (parent === child) return;
    const items = await this.sceneItems(parent);
    if (items.some((item) => item.sourceName === child)) return;
    await this.obs.call('CreateSceneItem', { sceneName: parent, sourceName: child, sceneItemEnabled: true });
    this.log.info(`OBS: nested "${child}" inside "${parent}"`);
  }

  async ensureGfxSource() {
    await this.ensureScene(this.config.obsGfxScene);
    const items = await this.sceneItems(this.config.obsGfxScene);
    let browser = items.find((item) => /browser|actiscore|gfx/i.test(item.sourceName || ''));
    if (!browser && this.config.obsGfxUrl) {
      try {
        await this.obs.call('CreateInput', {
          sceneName: this.config.obsGfxScene,
          inputName: 'ActiScore GFX Browser',
          inputKind: 'browser_source',
          inputSettings: {
            url: this.config.obsGfxUrl,
            width: 1920,
            height: 1080,
            shutdown: false,
            restart_when_active: false,
          },
          sceneItemEnabled: true,
        });
        this.log.info('OBS: created ActiScore browser source');
      } catch (err) {
        this.log.warn('OBS: could not create browser source:', err.message);
      }
    }
    for (const scene of [this.config.obsLiveScene, this.config.obsReplayScene, this.config.obsReplayEndScene]) {
      await this.ensureScene(scene);
      await this.ensureNestedScene(scene, this.config.obsGfxScene).catch((err) =>
        this.log.warn(`OBS: could not nest GFX in ${scene}:`, err.message),
      );
    }
  }

  async ensureReplaySourceInScene() {
    if (!this.replayInput) return;
    const items = await this.sceneItems(this.config.obsReplayScene);
    if (items.some((item) => item.sourceName === this.replayInput.inputName)) return;
    await this.obs.call('CreateSceneItem', {
      sceneName: this.config.obsReplayScene,
      sourceName: this.replayInput.inputName,
      sceneItemEnabled: true,
    }).catch((err) => this.log.warn('OBS: could not add replay source to scene:', err.message));
  }

  async ensureReplayFilter() {
    if (!this.cameraInput || !this.replayInput) return;
    const list = await this.obs.call('GetSourceFilterList', { sourceName: this.cameraInput.inputName }).catch(() => ({ filters: [] }));
    const filters = list.filters || [];
    const existing = filters.find(
      (entry) =>
        normalize(entry.filterName) === normalize(this.replayInput.inputName) ||
        /replay/i.test(entry.filterKind || ''),
    );
    if (existing) {
      await this.obs.call('SetSourceFilterSettings', {
        sourceName: this.cameraInput.inputName,
        filterName: existing.filterName,
        filterSettings: { ...(existing.filterSettings || {}), duration: this.config.bufferSeconds },
        overlay: true,
      }).catch(() => {});
      return;
    }
    for (const kind of ['replay_filter_async', 'replay_filter']) {
      try {
        await this.obs.call('AddSourceFilter', {
          sourceName: this.cameraInput.inputName,
          filterName: this.replayInput.inputName,
          filterKind: kind,
          filterSettings: { duration: this.config.bufferSeconds },
        });
        this.log.info(`OBS: added ${kind} on ${this.cameraInput.inputName}`);
        return;
      } catch {
        /* try next kind */
      }
    }
    this.log.warn('OBS: could not add the replay filter. Add it manually to the clean camera source.');
  }

  async ensureNextScene() {
    if (!this.replayInput) return;
    const settings = (await this.obs.call('GetInputSettings', { inputName: this.replayInput.inputName }).catch(() => ({}))).inputSettings || {};
    const nextKey = Object.keys(settings).find((key) => /next.*scene|scene.*next/i.test(key));
    const endKey = Object.keys(settings).find((key) => /end.*action|action.*end/i.test(key));
    const patch = {};
    if (nextKey) patch[nextKey] = this.config.obsReplayEndScene;
    if (endKey) patch[endKey] = 'pause';
    if (Object.keys(patch).length) {
      await this.obs.call('SetInputSettings', {
        inputName: this.replayInput.inputName,
        inputSettings: patch,
        overlay: true,
      }).catch((err) => this.log.warn('OBS: could not set next scene:', err.message));
      this.log.info('OBS: replay next scene =', this.config.obsReplayEndScene);
    } else {
      this.log.warn('OBS: could not find a "Next scene" setting on the replay source. Set it manually in the source properties.');
    }
  }

  async autoSetup() {
    this.log.info('OBS auto setup enabled');
    await this.ensureGfxSource();
    await this.ensureReplaySourceInScene();
    await this.ensureReplayFilter();
    await this.ensureNextScene();
    await this.discover();
  }
}
