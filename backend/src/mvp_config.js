import { many } from './db.js';
import { DEFAULT_CONFIG } from './mvp.js';

/** Loads the admin-tunable MVP weights, falling back to the defaults. */
export async function loadMvpConfig() {
  try {
    const rows = await many('SELECT key, value FROM mvp_config');
    const config = { ...DEFAULT_CONFIG };
    for (const row of rows) {
      const value = Number(row.value);
      if (Number.isFinite(value)) config[row.key] = value;
    }
    return config;
  } catch {
    return { ...DEFAULT_CONFIG };
  }
}
