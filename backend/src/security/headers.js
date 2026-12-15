/**
 * Security headers for user-imported overlay packages.
 *
 * ZIP packages contain HTML/CSS/JS that runs inside OBS Browser Sources (and in
 * the controller iframes). These headers harden them without breaking existing
 * packages: inline scripts/styles and remote https assets stay allowed, while
 * plugins/objects are blocked and referrers are suppressed. Full origin
 * isolation (sandbox hostname) remains a separate hardening task.
 */
export const PACKAGE_CSP = [
  "default-src 'self' data: blob:",
  "script-src 'self' 'unsafe-inline' 'unsafe-eval' https:",
  "style-src 'self' 'unsafe-inline' https:",
  "img-src 'self' data: blob: https:",
  "media-src 'self' data: blob: https:",
  "connect-src 'self' https:",
  "font-src 'self' data: https:",
  "frame-ancestors *",
  "base-uri 'self'",
  "object-src 'none'",
].join('; ');

export function packageSecurityHeaders() {
  return {
    'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'no-referrer',
    'Content-Security-Policy': PACKAGE_CSP,
  };
}
