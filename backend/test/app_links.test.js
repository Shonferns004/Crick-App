import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { APP_PACKAGE, appFingerprints, assetLinks } from '../src/appLinks.js';

const OTHER = Array.from({ length: 32 }, (_, i) => i.toString(16).padStart(2, '0')).join(':');

test('the shared APK opens links without any setting on the server', () => {
  const [entry, ...more] = assetLinks('');
  assert.equal(more.length, 0);
  assert.equal(entry.target.package_name, APP_PACKAGE);
  assert.equal(entry.target.sha256_cert_fingerprints.length, 1);
  assert.match(entry.target.sha256_cert_fingerprints[0], /^([0-9A-F]{2}:){31}[0-9A-F]{2}$/);
});

test('the Play Store certificate can be added, also in quotes or small letters', () => {
  const [own] = appFingerprints('');
  assert.deepEqual(appFingerprints(`"${OTHER}"`), [own, OTHER.toUpperCase()]);
  assert.deepEqual(appFingerprints(` ${own} , ${OTHER} `), [own, OTHER.toUpperCase()]);
  assert.deepEqual(appFingerprints('not-a-fingerprint,,'), [own]);
});

test('the package name is the one the app is built with', () => {
  const gradle = readFileSync(new URL('../../sports/android/app/build.gradle.kts', import.meta.url), 'utf8');
  assert.ok(gradle.includes(`"${APP_PACKAGE}"`));
});
