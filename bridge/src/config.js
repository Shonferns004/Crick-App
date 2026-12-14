import { existsSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, '..');

function loadEnv() {
  const file = join(root, '.env');
  if (!existsSync(file)) return;
  for (const raw of readFileSync(file, 'utf8').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const match = line.match(/^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$/);
    if (!match) continue;
    if (process.env[match[1]] !== undefined) continue;
    process.env[match[1]] = match[2].replace(/^["']|["']$/g, '');
  }
}
loadEnv();

const num = (name, fallback) => {
  const value = Number(process.env[name]);
  return Number.isFinite(value) ? value : fallback;
};
const bool = (name, fallback = false) => {
  const value = process.env[name];
  if (value == null) return fallback;
  return String(value).toLowerCase() === '1' || String(value).toLowerCase() === 'true';
};

export const config = {
  backendUrl: process.env.BACKEND_URL || 'http://localhost:4000',
  bridgeToken: process.env.REPLAY_BRIDGE_TOKEN || 'cricket-bridge',
  bridgeName: process.env.BRIDGE_NAME || 'ActiScore media bridge',
  driver: String(process.env.REPLAY_DRIVER || 'auto').toLowerCase(),

  bufferSeconds: num('REPLAY_BUFFER_SECONDS', 30),
  preRollSeconds: num('REPLAY_PRE_ROLL_SECONDS', 6),
  postRollSeconds: num('REPLAY_POST_ROLL_SECONDS', 2),
  defaultSpeed: num('REPLAY_DEFAULT_SPEED', 1),
  clipsDir: resolve(root, process.env.REPLAY_CLIPS_DIR || 'clips'),

  // OBS
  obsUrl: process.env.OBS_WS_URL || 'ws://127.0.0.1:4455',
  obsPassword: process.env.OBS_WS_PASSWORD || '',
  obsLiveScene: process.env.OBS_LIVE_SCENE || 'Live',
  obsReplayScene: process.env.OBS_REPLAY_SCENE || 'Replay',
  obsReplayEndScene: process.env.OBS_REPLAY_END_SCENE || 'Replay End',
  obsReplaySource: process.env.OBS_REPLAY_SOURCE || 'Replay Source',
  obsCameraSource: process.env.OBS_CAMERA_SOURCE || '',
  obsGfxScene: process.env.OBS_GFX_SCENE || 'ActiScore GFX',
  obsGfxUrl: process.env.OBS_GFX_URL || '',
  obsAutoSetup: bool('OBS_AUTO_SETUP', false),
  obsLoadDelayMs: num('OBS_LOAD_DELAY_MS', 450),
  obsSceneSettleMs: num('OBS_SCENE_SETTLE_MS', 350),
  obsHotkeys: {
    load: process.env.OBS_LOAD_HOTKEY || '',
    save: process.env.OBS_SAVE_HOTKEY || '',
    restart: process.env.OBS_RESTART_HOTKEY || '',
    pause: process.env.OBS_PAUSE_HOTKEY || '',
    normal: process.env.OBS_NORMAL_HOTKEY || '',
    half: process.env.OBS_HALF_HOTKEY || '',
  },

  // vMix
  vmixApiUrl: process.env.VMIX_API_URL || 'http://127.0.0.1:8088/api/',
  vmixChannel: process.env.VMIX_REPLAY_CHANNEL || 'A',
  vmixGfxInput: process.env.VMIX_GFX_INPUT || 'ActiScore Graphics',
  vmixGfxOverlay: num('VMIX_GFX_OVERLAY', 1),
  vmixLiveFunction: process.env.VMIX_LIVE_FUNCTION || 'ReplayLive',
  vmixMarkFunction: process.env.VMIX_MARK_FUNCTION || 'ReplayMarkInOutLive',
  vmixPlayFunction: process.env.VMIX_PLAY_FUNCTION || 'ReplayPlayLastEventToOutput',
  vmixExportFunction: process.env.VMIX_EXPORT_FUNCTION || 'ReplayExportLastEvent',
  vmixStatusPollMs: num('VMIX_STATUS_POLL_MS', 1000),
  vmixEndFallback: bool('VMIX_END_FALLBACK', true),

  // Generic HTTP driver
  http: {
    prepareUrl: process.env.HTTP_PREPARE_URL || '',
    playUrl: process.env.HTTP_PLAY_URL || '',
    stopUrl: process.env.HTTP_STOP_URL || '',
    switchReplayUrl: process.env.HTTP_SWITCH_REPLAY_URL || '',
    switchLiveUrl: process.env.HTTP_SWITCH_LIVE_URL || '',
    saveUrl: process.env.HTTP_SAVE_URL || '',
    statusUrl: process.env.HTTP_STATUS_URL || '',
    headers: (() => {
      try {
        return process.env.HTTP_HEADERS_JSON ? JSON.parse(process.env.HTTP_HEADERS_JSON) : {};
      } catch {
        return {};
      }
    })(),
  },

  // Manual / simulator
  manualAckMs: num('MANUAL_ACK_MS', 1500),
  localHttpPort: num('BRIDGE_HTTP_PORT', 0),
  logAllHotkeys: bool('OBS_LOG_HOTKEYS', false),
};

export function logConfigSummary(log) {
  log('ActiScore media bridge');
  log(`  backend       ${config.backendUrl}`);
  log(`  driver        ${config.driver}`);
  log(`  buffer        ${config.bufferSeconds}s`);
  log(`  clips         ${config.clipsDir}`);
  if (config.driver === 'obs' || config.driver === 'auto') {
    log(`  OBS           ${config.obsUrl}`);
    log(`  scenes        live="${config.obsLiveScene}" replay="${config.obsReplayScene}" end="${config.obsReplayEndScene}"`);
    log(`  replay source ${config.obsReplaySource}`);
  }
  if (config.driver === 'vmix' || config.driver === 'auto') {
    log(`  vMix          ${config.vmixApiUrl}`);
  }
}
