/**
 * Which Android apps may open this website's links by themselves (Android App
 * Links). These are fingerprints of signing certificates, which are public:
 * Android reads them from /.well-known/assetlinks.json.
 */
export const APP_PACKAGE = 'com.actiscore.acticos';

/** The certificate the shared APK is signed with. */
const APK_CERTIFICATE =
  '54:EF:68:7D:97:96:09:EC:DC:60:62:EA:1C:F0:BD:33:F8:3F:E8:14:32:76:A8:A0:8F:B3:51:38:EE:6F:5B:3A';

const FINGERPRINT = /^([0-9A-F]{2}:){31}[0-9A-F]{2}$/;

/**
 * The APK's own certificate, plus any in ANDROID_ASSETLINKS_SHA256 (comma
 * separated), for example the one Google Play signs the Store version with.
 * Quotes, spaces and small letters are forgiven; anything else is left out.
 */
export function appFingerprints(setting = process.env.ANDROID_ASSETLINKS_SHA256) {
  const extra = String(setting || '')
    .split(',')
    .map((value) => value.replace(/["'\s]/g, '').toUpperCase())
    .filter((value) => FINGERPRINT.test(value));
  return [...new Set([APK_CERTIFICATE, ...extra])];
}

export const assetLinks = (setting) => [
  {
    relation: ['delegate_permission/common.handle_all_urls'],
    target: {
      namespace: 'android_app',
      package_name: APP_PACKAGE,
      sha256_cert_fingerprints: appFingerprints(setting),
    },
  },
];
