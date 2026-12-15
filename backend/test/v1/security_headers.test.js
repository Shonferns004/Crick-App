import test from 'node:test';
import assert from 'node:assert/strict';
import { PACKAGE_CSP, packageSecurityHeaders } from '../../src/security/headers.js';

test('imported overlay packages get hardened response headers without breaking inline packages', () => {
  const headers = packageSecurityHeaders();
  assert.equal(headers['X-Content-Type-Options'], 'nosniff');
  assert.equal(headers['Referrer-Policy'], 'no-referrer');
  const csp = headers['Content-Security-Policy'];
  assert.equal(csp, PACKAGE_CSP);
  // OBS Browser Sources embed the page in a scene / controller iframe.
  assert.match(csp, /frame-ancestors \*/);
  // Plugin/object embedding is blocked.
  assert.match(csp, /object-src 'none'/);
  assert.match(csp, /base-uri 'self'/);
  // Existing ZIP packages rely on inline scripts/styles and https assets.
  assert.match(csp, /script-src 'self' 'unsafe-inline' 'unsafe-eval' https:/);
  assert.match(csp, /style-src 'self' 'unsafe-inline' https:/);
  assert.match(csp, /img-src 'self' data: blob: https:/);
  assert.match(csp, /connect-src 'self' https:/);
  assert.match(csp, /default-src 'self' data: blob:/);
});
