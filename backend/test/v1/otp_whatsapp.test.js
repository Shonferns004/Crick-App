import test from 'node:test';
import assert from 'node:assert/strict';
import { createMemoryStore } from './helpers/memoryStore.js';
import { startTestApp } from './helpers/testApp.js';
import { createBaileysProvider } from '../../src/whatsapp/providers/baileys.js';
import { notOnWhatsApp } from '../../src/whatsapp.js';

/** A stand-in for the scanned WhatsApp session: no socket, nothing is sent. */
function fakeWhatsApp(states, { error = null } = {}) {
  const left = [...states];
  const sent = [];
  let asked = 0;
  return {
    sent,
    asked: () => asked,
    getWhatsAppStatus: () => {
      asked += 1;
      return { state: left.length > 1 ? left.shift() : left[0] };
    },
    sendTestMessage: async ({ phone }) => {
      if (error) throw new Error(error);
      sent.push(phone);
      return { waMessageId: 'wa_1' };
    },
  };
}

async function live(legacyBaileys) {
  const store = createMemoryStore();
  const app = await startTestApp({ store, env: { APP_ENV: 'production' }, legacyBaileys });
  return { store, app, ask: () => app.request('POST', '/auth/otp/send', { body: { phone: '9876543210' } }) };
}

test('a number that the lookup does not list is not on WhatsApp', () => {
  assert.equal(notOnWhatsApp([]), true, 'the library leaves unknown numbers out');
  assert.equal(notOnWhatsApp([{ jid: 'x', exists: false }]), true);
  assert.equal(notOnWhatsApp([{ jid: 'x', exists: true }]), false);
  assert.equal(notOnWhatsApp(undefined), false, 'no answer is not a "no"');
});

test('a login code waits for a session that is coming back', async () => {
  const whatsapp = fakeWhatsApp(['disconnected', 'starting', 'connecting', 'connected']);
  const provider = createBaileysProvider({ legacy: whatsapp, waitMs: 2000, pollMs: 1 });
  const result = await provider.sendOTP({ to: '+919876543210', code: '123456' });
  assert.equal(result.status, 'accepted');
  assert.deepEqual(whatsapp.sent, ['+919876543210']);
});

test('the wait for a login code ends, and a session without a scan is not waited for', async () => {
  const offline = (err) => err.code === 'BAILEYS_OFFLINE';
  const stuck = fakeWhatsApp(['connecting']);
  await assert.rejects(
    () => createBaileysProvider({ legacy: stuck, waitMs: 30, pollMs: 1 }).sendOTP({ to: '+919876543210', code: '1' }),
    offline,
  );
  for (const state of ['logged_out', 'awaiting_scan', 'offline', 'disabled']) {
    const whatsapp = fakeWhatsApp([state]);
    await assert.rejects(
      () => createBaileysProvider({ legacy: whatsapp, waitMs: 60_000, pollMs: 1 }).sendOTP({ to: '+919876543210', code: '1' }),
      offline,
    );
    assert.equal(whatsapp.asked(), 2, `${state} fails at once`);
  }
});

test('other messages do not wait: the queue sends them later', async () => {
  const whatsapp = fakeWhatsApp(['connecting']);
  await assert.rejects(
    () => createBaileysProvider({ legacy: whatsapp, waitMs: 60_000 }).sendMessage({ to: '+919876543210', text: 'hi' }),
    (err) => err.code === 'BAILEYS_OFFLINE' && err.retryable === true,
  );
});

test('the app is told why no code was sent', async () => {
  const unlinked = await live(fakeWhatsApp(['logged_out']));
  const paused = await unlinked.ask();
  assert.equal(paused.status, 503);
  assert.equal(paused.body.error.code, 'LOGIN_CODES_OFFLINE');
  assert.match(paused.body.error.message, /try again in a few minutes/);
  assert.ok(unlinked.store.__state.otpChallenges[0].superseded_at > 0, 'the unsent code is void');
  await unlinked.app.close();

  const without = await live(fakeWhatsApp(['connected'], { error: 'That number is not on WhatsApp' }));
  const wrong = await without.ask();
  assert.equal(wrong.status, 422);
  assert.equal(wrong.body.error.code, 'NOT_ON_WHATSAPP');
  assert.equal(wrong.body.error.details.field, 'phone');
  await without.app.close();

  const other = await live(fakeWhatsApp(['connected'], { error: 'Connection Closed' }));
  const failed = await other.ask();
  assert.equal(failed.status, 503);
  assert.equal(failed.body.error.code, 'UNAVAILABLE');
  await other.app.close();

  const whatsapp = fakeWhatsApp(['starting', 'connected']);
  const back = await live(whatsapp);
  const sent = await back.ask();
  assert.equal(sent.status, 202, JSON.stringify(sent.body));
  assert.deepEqual(whatsapp.sent, ['+919876543210']);
  await back.app.close();
});
