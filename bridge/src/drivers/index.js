import { SimulatorDriver } from './simulator.js';
import { ManualDriver } from './manual.js';
import { ObsDriver } from './obs.js';
import { VMixDriver } from './vmix.js';
import { HttpDriver } from './http.js';

export function createDriverByName(name, config, log, emit) {
  switch (String(name || '').toLowerCase()) {
    case 'sim':
    case 'simulator':
      return new SimulatorDriver(config, log, emit);
    case 'manual':
      return new ManualDriver(config, log, emit);
    case 'obs':
    case 'obs-replay-source':
      return new ObsDriver(config, log, emit);
    case 'vmix':
    case 'vmix-replay':
      return new VMixDriver(config, log, emit);
    case 'http':
    case 'generic':
      return new HttpDriver(config, log, emit);
    default:
      return null;
  }
}

/**
 * Auto-detect a local video engine. OBS is tried first (the Replay Source
 * plugin is the reference implementation), then vMix, then a configured HTTP
 * controller, then manual-assisted mode.
 */
export async function createDriver(config, log, emit) {
  if (config.driver && config.driver !== 'auto') {
    const driver = createDriverByName(config.driver, config, log, emit);
    if (!driver) throw new Error(`Unknown REPLAY_DRIVER "${config.driver}"`);
    await driver.init();
    return driver;
  }

  const attempts = [];
  const tryDriver = async (name) => {
    const driver = createDriverByName(name, config, log, emit);
    if (!driver) return null;
    try {
      await driver.init();
      log.info(`auto-detected ${driver.label}`);
      return driver;
    } catch (err) {
      attempts.push(`${name}: ${err.message}`);
      log.warn(`${name} unavailable: ${err.message}`);
      await driver.close().catch(() => {});
      return null;
    }
  };

  const obs = await tryDriver('obs');
  if (obs) return obs;
  const vmix = await tryDriver('vmix');
  if (vmix) return vmix;
  if (config.http.switchReplayUrl || config.http.playUrl) {
    const http = await tryDriver('http');
    if (http) return http;
  }
  log.warn('no video engine detected; using manual-assisted mode');
  log.warn(`attempts: ${attempts.join(' | ')}`);
  const manual = new ManualDriver(config, log, emit);
  await manual.init();
  return manual;
}
