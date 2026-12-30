// The script's hash must verify the way the Worker verifies it: WebCrypto
// PBKDF2-SHA256 over the stored salt and iteration count.
import assert from 'node:assert/strict';
import test from 'node:test';
import { hashPassword, ITERATIONS } from '../scripts/set-owner-password.mjs';

const FORMAT = /^pbkdf2-sha256\$(\d+)\$([A-Za-z0-9_-]+)\$([A-Za-z0-9_-]{43})$/;

async function verify(stored, password) {
  const [, iterations, salt, hash] = stored.match(FORMAT);
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(password), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits(
    { name: 'PBKDF2', hash: 'SHA-256', salt: Buffer.from(salt, 'base64url'), iterations: Number(iterations) },
    key, 256);
  return Buffer.from(bits).equals(Buffer.from(hash, 'base64url'));
}

test('hash format matches what the Worker parses', () => {
  const stored = hashPassword('correct horse battery staple');
  const [, iterations, salt] = stored.match(FORMAT);
  assert.equal(Number(iterations), ITERATIONS);
  assert.ok(ITERATIONS <= 100_000);
  assert.equal(Buffer.from(salt, 'base64url').length, 16);
});

test('WebCrypto accepts the right password and refuses others', async () => {
  const stored = hashPassword('パスワード with spaces');
  assert.equal(await verify(stored, 'パスワード with spaces'), true);
  assert.equal(await verify(stored, 'パスワード with space'), false);
});

test('each run uses a fresh salt', () => {
  assert.notEqual(hashPassword('same'), hashPassword('same'));
});
