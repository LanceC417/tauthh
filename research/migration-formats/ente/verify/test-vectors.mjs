// Prints the deterministic test vectors documented in ../ente.md and checks a
// full encrypt -> decrypt round trip. No real user data is involved.
import { readFileSync } from 'node:fs';

import {
  ABYTES,
  HEADER_BYTES,
  SALT_BYTES,
  TAG_FINAL,
  base64ToBytes,
  bytesToBase64,
  decryptEnteBackup,
  deriveKey,
  encryptEnteBackup,
  hchacha20,
  secretstreamDecrypt,
} from './ente-crypto.mjs';

const PASSWORD = 'ente-export-demo-password';
const SALT = new TextEncoder().encode('ente-sample-salt'); // 16 bytes
const HEADER = new TextEncoder().encode('ente-sample-head-000001!'); // 24 bytes
const KDF = { memLimit: 8192, opsLimit: 1 };
const EXPECTED_KEY_HEX =
  '31db8e9882387e205bcdd4f0210603fee3f1e4f42c8ad2f9751083dd6e18e47f';
const EXPECTED_SUBKEY_HEX =
  '84695916d19f43006d3fa8a3b82e955d82da4f1d140d52ec1d2c9a92c209d4d5';

const hex = (bytes) => Buffer.from(bytes).toString('hex');
function assert(condition, message) {
  if (!condition) throw new Error('ASSERTION FAILED: ' + message);
}

assert(SALT.length === SALT_BYTES, 'salt must be 16 bytes');
assert(HEADER.length === HEADER_BYTES, 'header must be 24 bytes');

// 1. Argon2id(password, salt, t=opsLimit, m=memLimit/1024 KiB, p=1, dkLen=32)
const key = deriveKey(PASSWORD, SALT, KDF);
console.log('argon2id key      =', hex(key));
assert(hex(key) === EXPECTED_KEY_HEX, 'Argon2id vector mismatch');

// 2. HChaCha20(key, header[0..16]) is the secretstream subkey.
const subkey = hchacha20(key, HEADER.subarray(0, 16));
console.log('hchacha20 subkey  =', hex(subkey));
assert(hex(subkey) === EXPECTED_SUBKEY_HEX, 'HChaCha20 vector mismatch');

// 3. Fixture decryption (same bytes as sample.encrypted.json).
const fixture = readFileSync(new URL('./sample.encrypted.json', import.meta.url), 'utf8');
const expected = readFileSync(new URL('./sample.plaintext.txt', import.meta.url), 'utf8');
const parsed = JSON.parse(fixture);
assert(parsed.version === 1, 'fixture version');
assert(base64ToBytes(parsed.kdfParams.salt, SALT_BYTES).length === SALT_BYTES, 'fixture salt');
assert(base64ToBytes(parsed.encryptionNonce, HEADER_BYTES).length === HEADER_BYTES, 'fixture header');
const decrypted = decryptEnteBackup(fixture, PASSWORD, { requireFinal: true });
assert(decrypted.plaintextText === expected, 'fixture plaintext mismatch');
assert(decrypted.tag === TAG_FINAL, 'fixture tag must be FINAL');
const encryptedLength = base64ToBytes(parsed.encryptedData).length;
console.log('fixture tag       =', decrypted.tag, '(TAG_FINAL)');
console.log('plaintext bytes   =', Buffer.byteLength(expected));
console.log('encryptedData     =', encryptedLength, 'bytes (= plaintext + ' + ABYTES + ')');
assert(encryptedLength === Buffer.byteLength(expected) + ABYTES, 'ciphertext length mismatch');

// 4. Round trip with random salt/header and the same parameters.
const json = encryptEnteBackup(expected, PASSWORD, {
  ...KDF,
  salt: crypto.getRandomValues(new Uint8Array(SALT_BYTES)),
  header: crypto.getRandomValues(new Uint8Array(HEADER_BYTES)),
});
assert(decryptEnteBackup(json, PASSWORD).plaintextText === expected, 'round trip mismatch');
const roundTrip = JSON.parse(json);
assert(bytesToBase64(base64ToBytes(roundTrip.encryptedData)) === roundTrip.encryptedData, 'base64 round trip');
console.log('round trip        = OK');

console.log('ALL TEST VECTORS PASSED');
