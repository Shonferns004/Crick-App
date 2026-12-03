import { spawn } from 'node:child_process';
import { existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const root = join(__dirname, '..');
const binary = join(root, 'bin', process.platform === 'win32' ? 'mediamtx.exe' : 'mediamtx');
const config = join(root, 'streaming', 'mediamtx.yml');

let child = null;

/**
 * Runs MediaMTX as a child process so `npm start` gives you API + RTMP + HLS.
 * Disable with STREAMING=0 in .env.
 */
export function startStreaming(log = console.log) {
  if (String(process.env.STREAMING ?? '1') === '0') {
    log('streaming disabled (STREAMING=0)');
    return null;
  }
  if (!existsSync(binary)) {
    log(`streaming: ${binary} not found — API only`);
    return null;
  }

  child = spawn(binary, [config], { cwd: dirname(binary), stdio: ['ignore', 'pipe', 'pipe'] });

  const relevant = (line) => /ERR|WAR|error|fail|listener/i.test(line);
  const relay = (stream) =>
    stream.on('data', (buf) => {
      for (const line of buf.toString().split(/\r?\n/)) {
        if (line && relevant(line)) log(`[mediamtx] ${line}`);
      }
    });
  relay(child.stdout);
  relay(child.stderr);

  child.on('exit', (code) => {
    log(`[mediamtx] exited with code ${code}`);
    child = null;
  });

  const stop = () => {
    if (child) child.kill();
    child = null;
  };
  process.once('exit', stop);
  process.once('SIGINT', () => {
    stop();
    process.exit(0);
  });
  process.once('SIGTERM', () => {
    stop();
    process.exit(0);
  });

  log('RTMP     rtmp://<host>:1935/live');
  log('HLS      http://<host>:8888/live/<key>/index.m3u8');
  log('WebRTC   http://<host>:8889/live/<key>');
  return child;
}

export function stopStreaming() {
  if (child) child.kill();
  child = null;
}
