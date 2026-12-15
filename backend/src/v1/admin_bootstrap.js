import '../env.js';
import { pathToFileURL } from 'node:url';
import { createPgStore } from './store.js';
import { createAdminAccount } from './admin.js';
import { initDb } from '../db.js';

/**
 * Create the first individual admin account (password + TOTP MFA).
 * Usage: npm run admin:create -- <username> <password> [role]
 * Prints the TOTP secret / otpauth URI once; the operator must add it to an
 * authenticator app. The secret is stored encrypted (CREDENTIAL_ENCRYPTION_KEY).
 */
async function main() {
  const [username, password, role = 'admin'] = process.argv.slice(2);
  if (!username || !password) {
    console.error('Usage: npm run admin:create -- <username> <password> [admin|superadmin|ops]');
    process.exit(1);
  }
  await initDb();
  const store = createPgStore();
  const result = await createAdminAccount({ store, env: process.env, username, password, role });
  console.log(`Admin created: ${result.admin.username} (${result.admin.role})`);
  console.log(`TOTP secret: ${result.totpSecret}`);
  console.log(`otpauth URI: ${result.otpauthUri}`);
  console.log('Add this secret to an authenticator app now. It will not be shown again.');
  process.exit(0);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch((err) => {
    console.error('Admin bootstrap failed:', err.message);
    process.exit(1);
  });
}
