import { sha256 } from './http.js';

const DAY = 24 * 60 * 60 * 1000;
/** Days begin at midnight in India. */
export const DAY_OFFSET = 5.5 * 60 * 60 * 1000;
export const dayOf = (at) => Math.floor((at + DAY_OFFSET) / DAY);
export const DAY_MS = DAY;

const FLUSH_MS = 5_000;
const MAX_WAITING = 20_000;

/**
 * Counts page views without a database write per visitor: views are collected
 * and saved together every few seconds. The database counts each person once
 * per page per day.
 */
export function createViewCounter({ store, now, secret = '', logger = console }) {
  let waiting = new Map();
  let timer = null;
  let saving = null;

  async function save() {
    while (waiting.size) {
      const batch = [...waiting.entries()].slice(0, 1000);
      for (const [key] of batch) waiting.delete(key);
      try {
        await store.addViews(batch.map(([, view]) => view));
      } catch (err) {
        logger.warn?.(`[views] saving later: ${err.message}`);
        for (const [key, view] of batch) if (waiting.size < MAX_WAITING) waiting.set(key, view);
        schedule();
        return;
      }
    }
  }
  const flush = () => {
    clearTimeout(timer);
    timer = null;
    saving ??= save().finally(() => {
      saving = null;
    });
    return saving;
  };
  function schedule() {
    if (timer) return;
    timer = setTimeout(flush, FLUSH_MS);
    timer.unref?.();
  }

  return {
    /** [viewer] is an account or a phone; only its hash is kept. */
    add(kind, id, viewer) {
      if (waiting.size >= MAX_WAITING) return;
      const day = dayOf(now());
      const key = sha256(`${secret}:view:${viewer}`).slice(0, 32);
      waiting.set(`${kind} ${id} ${day} ${key}`, { kind, id, day, key });
      schedule();
    },
    flush,
    /** Who looked is not needed once a day is over; only the totals stay. */
    prune: () => store.pruneViews(dayOf(now()) - 1),
  };
}
