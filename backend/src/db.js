import './env.js';
import pg from 'pg';
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const { Pool, types } = pg;

// BIGINT/COUNT come back as strings by default; the app wants numbers.
types.setTypeParser(20, (value) => Number(value));

if (!process.env.DATABASE_URL) {
  console.error('DATABASE_URL is missing. Put your PostgreSQL connection string in backend/.env');
  process.exit(1);
}

/** Server answers such as "wrong password"; trying again cannot help. */
const isServerAnswer = (err) => /^[0-9A-Z]{5}$/.test(String(err?.code || '')) && Boolean(err?.severity);

/**
 * A slow or dropped network must not fail a request at the first try. Only
 * opening the connection is repeated; no query has been sent at that point, so
 * nothing can run twice.
 */
class SteadyPool extends Pool {
  connect(cb, attemptsLeft = 2) {
    if (!cb) {
      return new Promise((resolve, reject) => {
        this.connect((err, client) => (err ? reject(err) : resolve(client)));
      });
    }
    super.connect((err, client, release) => {
      if (!err || !attemptsLeft || isServerAnswer(err) || this.ending) return cb(err, client, release);
      console.warn(`[db] connection was slow or dropped, trying again (${err.message})`);
      setTimeout(() => this.connect(cb, attemptsLeft - 1), 300);
    });
    return undefined;
  }
}

function createPool(max) {
  const created = new SteadyPool({
    connectionString: process.env.DATABASE_URL,
    ssl: String(process.env.PGSSL ?? '1') === '0' ? false : { rejectUnauthorized: false },
    max,
    // Opening a connection is the slow part, so ready ones are kept.
    idleTimeoutMillis: 10 * 60_000,
    keepAlive: true,
    // Give up on a stuck connection early and open another one.
    connectionTimeoutMillis: 5_000,
  });
  // A connection that drops while idle is replaced on the next request. Without
  // this listener Node would stop the whole server.
  created.on('error', (err) => console.warn('[db] idle connection closed:', err.message));
  return created;
}

// Supabase's transaction pooler (port 6543) shares its database connections
// between many clients. On port 5432 every connection opened here takes one of
// about 15, also those of a second server on the same database.
const sharedPooler = /:6543(\/|$|\?)/.test(process.env.DATABASE_URL);

/** Scoring, registration and sign-in. */
export const pool = createPool(Number(process.env.PG_POOL || (sharedPooler ? 15 : 8)));

/** Messages, gallery, highlights and views; see sideDb.js. Opened when first used. */
export const sidePool = createPool(Number(process.env.PG_SIDE_POOL || (sharedPooler ? 40 : 4)));

export const closeDb = () => Promise.all([pool.end(), sidePool.end()]);

export const q = (text, params) => pool.query(text, params);
export const one = async (text, params) => (await pool.query(text, params)).rows[0] ?? null;
export const many = async (text, params) => (await pool.query(text, params)).rows;

export const now = () => Date.now();

export function newId(prefix = '') {
  const random = Math.random().toString(36).slice(2, 10);
  return `${prefix}${Date.now().toString(36)}${random}`;
}

/**
 * 7-digit numeric match id, e.g. 4821937. Keeps the short overlay link tiny:
 * /<slug>/<matchId>
 */
export function newMatchId() {
  return String(1000000 + Math.floor(Math.random() * 9000000));
}

export async function initDb() {
  await pool.query(`
    CREATE TABLE IF NOT EXISTS users (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      email TEXT NOT NULL UNIQUE,
      password_hash TEXT NOT NULL,
      role TEXT NOT NULL DEFAULT 'player',
      created_at BIGINT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS teams (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      short_name TEXT NOT NULL,
      color BIGINT NOT NULL DEFAULT 3879746,
      created_at BIGINT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS players (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      team_id TEXT,
      role TEXT NOT NULL DEFAULT 'batter',
      created_at BIGINT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS matches (
      id TEXT PRIMARY KEY,
      team_a_id TEXT NOT NULL,
      team_b_id TEXT NOT NULL,
      overs INTEGER NOT NULL,
      venue TEXT NOT NULL DEFAULT '',
      tournament TEXT NOT NULL DEFAULT 'ActiScore League',
      overlay_slug TEXT NOT NULL DEFAULT '',
      overlay_name TEXT NOT NULL DEFAULT '',
      status TEXT NOT NULL DEFAULT 'setup',
      result_text TEXT NOT NULL DEFAULT '',
      created_at BIGINT NOT NULL,
      updated_at BIGINT
    );

    CREATE TABLE IF NOT EXISTS innings (
      id TEXT PRIMARY KEY,
      match_id TEXT NOT NULL,
      number INTEGER NOT NULL,
      batting_team_id TEXT NOT NULL,
      bowling_team_id TEXT NOT NULL,
      target INTEGER
    );

    CREATE TABLE IF NOT EXISTS ball_events (
      id TEXT PRIMARY KEY,
      innings_id TEXT NOT NULL,
      seq INTEGER NOT NULL,
      batter_id TEXT NOT NULL,
      non_striker_id TEXT,
      bowler_id TEXT NOT NULL,
      runs_bat INTEGER NOT NULL DEFAULT 0,
      extra_runs INTEGER NOT NULL DEFAULT 0,
      extra_type TEXT NOT NULL DEFAULT 'none',
      is_wicket INTEGER NOT NULL DEFAULT 0,
      wicket_type TEXT,
      created_at BIGINT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS posts (
      id TEXT PRIMARY KEY,
      kind TEXT NOT NULL DEFAULT 'community',
      author TEXT NOT NULL,
      title TEXT NOT NULL,
      body TEXT NOT NULL,
      tag TEXT,
      likes INTEGER NOT NULL DEFAULT 0,
      hidden INTEGER NOT NULL DEFAULT 0,
      created_at BIGINT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS products (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      category TEXT NOT NULL,
      price INTEGER NOT NULL,
      icon TEXT NOT NULL DEFAULT '🏏'
    );

    CREATE TABLE IF NOT EXISTS orders (
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      total INTEGER NOT NULL,
      items_json TEXT NOT NULL,
      created_at BIGINT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS tickers (
      id TEXT PRIMARY KEY,
      text TEXT NOT NULL,
      kind TEXT NOT NULL DEFAULT 'news',
      active INTEGER NOT NULL DEFAULT 1,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at BIGINT NOT NULL
    );

    CREATE INDEX IF NOT EXISTS idx_events_innings ON ball_events(innings_id, seq);
    CREATE INDEX IF NOT EXISTS idx_matches_status ON matches(status);
    CREATE INDEX IF NOT EXISTS idx_posts_kind ON posts(kind);

    -- Added later: lets the overlay follow the match that was scored last.
    ALTER TABLE matches ADD COLUMN IF NOT EXISTS updated_at BIGINT;

    -- Added later: groups matches into a tournament for the OBS operator list.
    ALTER TABLE matches ADD COLUMN IF NOT EXISTS tournament TEXT NOT NULL DEFAULT 'ActiScore League';

    -- Added later: the Pro scorer's selected OBS overlay theme.
    ALTER TABLE matches ADD COLUMN IF NOT EXISTS overlay_slug TEXT NOT NULL DEFAULT '';
    ALTER TABLE matches ADD COLUMN IF NOT EXISTS overlay_name TEXT NOT NULL DEFAULT '';

    -- Flutter colours are 32-bit ARGB (0xFF...), which overflows INTEGER.
    ALTER TABLE teams ALTER COLUMN color TYPE BIGINT;
  `);

  await runMigrations();
}

/**
 * Single ordered migration runner with a ledger, checksums and a transaction-
 * scoped advisory lock. Every `migrations/NNN_*.sql` file is applied exactly
 * once; a changed checksum for an already-applied file fails fast instead of
 * silently drifting. Existing 001–010 files are idempotent, so the first V2
 * boot records them in the ledger safely.
 */
const MIGRATION_LOCK_KEY = 74319021;

const sha256 = (text) => createHash('sha256').update(text).digest('hex');

/**
 * True when a recorded checksum belongs to the same SQL with other line
 * endings. Git on Windows (core.autocrlf) rewrites migration files with CRLF
 * after a pull, which changes the bytes but not the SQL.
 */
export function sameMigrationText(recorded, sql) {
  const lf = sql.replace(/\r\n/g, '\n');
  return recorded === sha256(lf) || recorded === sha256(lf.replace(/\n/g, '\r\n'));
}

export async function runMigrations({ log = console } = {}) {
  await pool.query(`
    CREATE TABLE IF NOT EXISTS schema_migrations (
      filename TEXT PRIMARY KEY,
      checksum TEXT NOT NULL,
      applied_at BIGINT NOT NULL
    )
  `);

  const migrationsDir = join(
    dirname(fileURLToPath(import.meta.url)),
    '..',
    'migrations',
  );
  const files = readdirSync(migrationsDir)
    .filter((name) => /^\d+.*\.sql$/.test(name))
    .sort();

  // Read the ledger once so already-applied files cost no round trips (boot is
  // fast even on high-latency hosted Postgres). New files still run inside a
  // transaction-scoped advisory lock with a reconnect-safe re-check.
  const appliedRows = await pool.query('SELECT filename, checksum FROM schema_migrations');
  const appliedMap = new Map(appliedRows.rows.map((r) => [r.filename, r.checksum]));

  // Legacy 001-010 files predate the ledger (they are idempotent boot
  // migrations that were edited during V2 work). If a pre-ledger deploy
  // recorded an older checksum, adopt the current file checksum with a log
  // line instead of bricking boot. V2 migrations (011+) stay strict.
  const legacyRepairable = (file) => {
    const n = Number(file.slice(0, 3));
    return n >= 1 && n <= 10;
  };

  const pending = [];
  for (const file of files) {
    const sql = readFileSync(join(migrationsDir, file), 'utf8');
    const checksum = sha256(sql);
    if (appliedMap.has(file)) {
      if (appliedMap.get(file) !== checksum) {
        // Only the line endings differ (for example after a git pull on
        // Windows): the SQL is the same, so nothing needs to run again.
        if (sameMigrationText(appliedMap.get(file), sql)) continue;
        if (legacyRepairable(file)) {
          log.warn?.(`[db] updating recorded checksum for legacy migration ${file}`);
          await pool.query('UPDATE schema_migrations SET checksum = $1 WHERE filename = $2', [
            checksum,
            file,
          ]);
          continue;
        }
        throw new Error(
          `Migration ${file} changed after it was applied (checksum mismatch). ` +
            'Add a new migration instead of editing an applied file.',
        );
      }
      continue;
    }
    pending.push({ file, sql, checksum });
  }
  if (!pending.length) return;

  const client = await pool.connect();
  try {
    for (const { file, sql, checksum } of pending) {
      await client.query('BEGIN');
      try {
        // Never hang forever behind a stuck DDL lock: fail with a clear error
        // that shows which migration was running.
        await client.query("SET LOCAL lock_timeout = '30s'");
        await client.query("SET LOCAL statement_timeout = '120s'");
        await client.query('SELECT pg_advisory_xact_lock($1)', [MIGRATION_LOCK_KEY]);
        const applied = await client.query(
          'SELECT checksum FROM schema_migrations WHERE filename = $1',
          [file],
        );
        if (applied.rowCount) {
          if (applied.rows[0].checksum !== checksum) {
            if (legacyRepairable(file)) {
              await client.query('UPDATE schema_migrations SET checksum = $1 WHERE filename = $2', [
                checksum,
                file,
              ]);
              await client.query('COMMIT');
              log.warn?.(`[db] updated recorded checksum for legacy migration ${file}`);
              continue;
            }
            throw new Error(
              `Migration ${file} changed after it was applied (checksum mismatch). ` +
                'Add a new migration instead of editing an applied file.',
            );
          }
          await client.query('COMMIT');
          continue;
        }
        log.log?.(`[db] applying migration ${file}`);
        await client.query(sql);
        await client.query(
          'INSERT INTO schema_migrations (filename, checksum, applied_at) VALUES ($1, $2, $3)',
          [file, checksum, Date.now()],
        );
        await client.query('COMMIT');
        log.log?.(`[db] applied migration ${file}`);
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        throw new Error(`Migration ${file} failed: ${err.message}`);
      }
    }
  } finally {
    client.release();
  }
}
