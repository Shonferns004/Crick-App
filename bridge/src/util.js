import { createWriteStream, mkdirSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';

export const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

export function makeLogger(prefix = 'bridge') {
  const stamp = () => new Date().toISOString().slice(11, 23);
  const write = (level, args) => {
    const line = `[${stamp()}] ${prefix} ${level} ${args.map((a) => (typeof a === 'string' ? a : JSON.stringify(a))).join(' ')}`;
    if (level === 'ERROR') console.error(line);
    else console.log(line);
  };
  return {
    info: (...args) => write('INFO', args),
    warn: (...args) => write('WARN', args),
    error: (...args) => write('ERROR', args),
    debug: (...args) => {
      if (String(process.env.LOG_LEVEL || 'info').toLowerCase() === 'debug') write('DEBUG', args);
    },
  };
}

export function ensureDir(path) {
  try {
    mkdirSync(path, { recursive: true });
  } catch {
    /* ignore */
  }
  return path;
}

/** Newest file in a directory, optionally filtered by extension. */
export function newestFile(dir, extensions = ['.mkv', '.mp4', '.mov', '.flv', '.avi', '.webm']) {
  try {
    const files = readdirSync(dir)
      .map((name) => {
        const path = join(dir, name);
        let stat;
        try {
          stat = statSync(path);
        } catch {
          return null;
        }
        if (!stat.isFile()) return null;
        if (extensions.length && !extensions.some((ext) => name.toLowerCase().endsWith(ext))) return null;
        return { path, name, mtimeMs: stat.mtimeMs, size: stat.size };
      })
      .filter(Boolean)
      .sort((a, b) => b.mtimeMs - a.mtimeMs);
    return files[0] || null;
  } catch {
    return null;
  }
}

/** Wait for a file newer than `sinceMs`, used after a Replay Source save. */
export async function waitForNewFile(dir, sinceMs, timeoutMs = 8000) {
  const started = Date.now();
  while (Date.now() - started < timeoutMs) {
    const file = newestFile(dir);
    if (file && file.mtimeMs >= sinceMs - 1000 && file.size > 0) return file;
    await sleep(250);
  }
  return null;
}

export function xmlText(xml, tag) {
  const match = new RegExp(`<${tag}[^>]*>([\\s\\S]*?)</${tag}>`, 'i').exec(xml || '');
  return match ? match[1].trim() : '';
}

export function xmlAttributes(xml, tag) {
  const match = new RegExp(`<${tag}\\s+([^>]*?)/?>`, 'i').exec(xml || '');
  if (!match) return {};
  const attrs = {};
  for (const piece of match[1].matchAll(/([A-Za-z0-9_:.-]+)="([^"]*)"/g)) {
    attrs[piece[1]] = piece[2];
  }
  return attrs;
}

export function normalize(value) {
  return String(value || '').toLowerCase().replace(/[^a-z0-9]/g, '');
}

export function writeStub(path, text) {
  return new Promise((resolve) => {
    const stream = createWriteStream(path);
    stream.end(text, resolve);
  });
}

export async function fetchJson(url, options = {}, timeoutMs = 8000) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(url, {
      ...options,
      signal: controller.signal,
      headers: { 'Content-Type': 'application/json', ...(options.headers || {}) },
    });
    const text = await res.text();
    let body = null;
    try {
      body = text ? JSON.parse(text) : null;
    } catch {
      body = text;
    }
    if (!res.ok) {
      throw new Error(`HTTP ${res.status} ${res.statusText}${body ? `: ${typeof body === 'string' ? body.slice(0, 200) : JSON.stringify(body).slice(0, 200)}` : ''}`);
    }
    return body;
  } finally {
    clearTimeout(timer);
  }
}
