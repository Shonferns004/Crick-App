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
  console.error('DATABASE_URL is missing. Put your Supabase connection string in backend/.env');
  process.exit(1);
}

export const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  ssl: String(process.env.PGSSL ?? '1') === '0' ? false : { rejectUnauthorized: false },
  max: Number(process.env.PG_POOL ?? 5),
  idleTimeoutMillis: 30_000,
  connectionTimeoutMillis: 10_000,
});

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

    -- Supabase Realtime (Postgres Changes) needs the tables in the publication.
    ALTER TABLE matches REPLICA IDENTITY FULL;
    ALTER TABLE ball_events REPLICA IDENTITY FULL;
    GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
    GRANT SELECT ON ALL TABLES IN SCHEMA public TO anon, authenticated, service_role;
    DO $$
    BEGIN
      IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        IF NOT EXISTS (
          SELECT 1 FROM pg_publication_tables
          WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'matches'
        ) THEN
          ALTER PUBLICATION supabase_realtime ADD TABLE public.matches;
        END IF;
        IF NOT EXISTS (
          SELECT 1 FROM pg_publication_tables
          WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'ball_events'
        ) THEN
          ALTER PUBLICATION supabase_realtime ADD TABLE public.ball_events;
        END IF;
      END IF;
    END $$;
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
    const checksum = createHash('sha256').update(sql).digest('hex');
    if (appliedMap.has(file)) {
      if (appliedMap.get(file) !== checksum) {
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
