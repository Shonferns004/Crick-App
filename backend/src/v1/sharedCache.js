const KEEP_OLD_MS = 10 * 60_000;

/**
 * Answers many phones with one database read. A value is kept for [ttlMs], and
 * callers that ask while it is being read wait for that same read. When a read
 * fails, for example while the server is busy, the last value of the past ten
 * minutes is used instead; without one the failure is passed on and not kept.
 */
export function createSharedCache({ ttlMs, now = () => Date.now(), max = 500 }) {
  const entries = new Map();
  return {
    get(key, read) {
      const hit = entries.get(key);
      if (hit && now() - hit.at < ttlMs) return hit.value;
      if (entries.size >= max) entries.clear();
      const entry = { at: now(), good: hit?.good };
      entry.value = Promise.resolve()
        .then(read)
        .then(
          (value) => {
            entry.good = { value, at: entry.at };
            return value;
          },
          (err) => {
            const old = entry.good;
            // "Not found" is an answer; a busy or broken server is not.
            if (!old || (err?.status && err.status < 500) || now() - old.at > KEEP_OLD_MS) throw err;
            return old.value;
          },
        );
      entries.set(key, entry);
      entry.value.catch(() => {
        if (entries.get(key) === entry) entries.delete(key);
      });
      return entry.value;
    },
    /** Forgets one key, or every key that starts with [prefix]. A read that is
     * still running is not used for later callers. */
    forget(prefix = '') {
      for (const key of entries.keys()) if (key.startsWith(prefix)) entries.delete(key);
    },
  };
}
