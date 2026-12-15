#!/usr/bin/env node
/**
 * Lightweight pre-release load/latency smoke (Phase 11 tooling).
 * Usage: node scripts/load-smoke.mjs <base-url> [concurrency=20] [requests=200]
 * Read-only endpoints only; never run against production during peak hours.
 */
const base = String(process.argv[2] || '').replace(/\/+$/, '');
const concurrency = Math.max(1, Number(process.argv[3]) || 20);
const total = Math.max(1, Number(process.argv[4]) || 200);
if (!base) {
  console.error('Usage: node scripts/load-smoke.mjs <base-url> [concurrency] [requests]');
  process.exit(1);
}

const endpoints = ['/api/v1/health', '/api/v1/ready', '/api/v1/tournaments', '/api/v1/posts', '/api/v1/streams'];
const latencies = [];
let failures = 0;
let next = 0;

async function worker() {
  while (next < total) {
    const index = next++;
    const path = endpoints[index % endpoints.length];
    const started = performance.now();
    try {
      const res = await fetch(`${base}${path}`, { headers: { accept: 'application/json' } });
      if (!res.ok) failures += 1;
      await res.arrayBuffer();
    } catch {
      failures += 1;
    }
    latencies.push(performance.now() - started);
  }
}

const startedAt = performance.now();
await Promise.all(Array.from({ length: concurrency }, () => worker()));
const elapsed = performance.now() - startedAt;
latencies.sort((a, b) => a - b);
const pick = (q) => latencies[Math.min(latencies.length - 1, Math.floor(q * latencies.length))] || 0;
const report = {
  base,
  requests: total,
  concurrency,
  failures,
  throughputRps: Number((total / (elapsed / 1000)).toFixed(1)),
  p50Ms: Number(pick(0.5).toFixed(1)),
  p95Ms: Number(pick(0.95).toFixed(1)),
  p99Ms: Number(pick(0.99).toFixed(1)),
  maxMs: Number((latencies[latencies.length - 1] || 0).toFixed(1)),
};
console.log(JSON.stringify(report, null, 2));
process.exit(failures > Math.max(1, Math.floor(total * 0.02)) ? 1 : 0);
