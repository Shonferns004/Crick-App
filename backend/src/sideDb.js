import { sidePool } from './db.js';
import { ApiError } from './v1/http.js';

/** More waiting requests than this are answered with "busy" at once. */
const MAX_WAITING = 200;

let turnedAway = 0;
let toldAt = 0;

function guard() {
  if (sidePool.waitingCount >= MAX_WAITING) {
    turnedAway += 1;
    if (Date.now() - toldAt > 10_000) {
      console.warn(`[busy] ${turnedAway} requests were turned away; the database is too far away or PG_SIDE_POOL too small`);
      toldAt = Date.now();
      turnedAway = 0;
    }
    // Already in the log, once for all of them.
    throw Object.assign(ApiError.unavailable('The server is busy. Please try again in a moment.'), { quiet: true });
  }
}

/**
 * Database access for everything that may wait: messages, gallery, highlights,
 * views and reviews. It has its own few connections, so however busy these
 * get, scoring and registration keep theirs.
 */
export const sideDb = {
  async q(text, params) {
    guard();
    return sidePool.query(text, params);
  },
  one: async (text, params) => (await sideDb.q(text, params)).rows[0] ?? null,
  many: async (text, params) => (await sideDb.q(text, params)).rows,
  /** Runs [work] with a query function inside one transaction. */
  async transaction(work) {
    guard();
    const client = await sidePool.connect();
    try {
      await client.query('BEGIN');
      const result = await work((text, params) => client.query(text, params));
      await client.query('COMMIT');
      return result;
    } catch (err) {
      await client.query('ROLLBACK').catch(() => {});
      throw err;
    } finally {
      client.release();
    }
  },
};
