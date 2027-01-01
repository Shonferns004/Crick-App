import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';

// db.js wants an address when it loads; nothing here connects to it.
process.env.DATABASE_URL ||= 'postgres://test:test@127.0.0.1:1/test';
const { sameMigrationText } = await import('../src/db.js');

const sha = (t) => createHash('sha256').update(t).digest('hex');

test('a migration with only different line endings counts as the same file', () => {
  const lf = 'CREATE TABLE a (id TEXT);\nALTER TABLE a ADD COLUMN b INT;\n';
  const crlf = lf.replace(/\n/g, '\r\n');
  assert.equal(sameMigrationText(sha(lf), crlf), true, 'applied with LF, now CRLF after git pull');
  assert.equal(sameMigrationText(sha(crlf), lf), true, 'applied with CRLF, now LF');
  assert.equal(sameMigrationText(sha(lf), lf.replace('INT', 'TEXT')), false, 'a real edit is still caught');
});
