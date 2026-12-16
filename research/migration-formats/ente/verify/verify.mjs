// Verifies the synthetic Ente Auth encrypted export fixture:
//  - decrypts it with the reference implementation and compares plaintext byte-for-byte
//  - checks that a wrong password, tampered ciphertext and unsupported version fail
// Usage:
//   node verify.mjs                     # run the self-checks against the fixture
//   node verify.mjs <file.json> <password>   # decrypt an arbitrary (synthetic) export
import { readFileSync } from 'node:fs';

import { decryptEnteBackup } from './ente-crypto.mjs';

const fixtureUrl = new URL('./sample.encrypted.json', import.meta.url);
const plaintextUrl = new URL('./sample.plaintext.txt', import.meta.url);

function assert(condition, message) {
  if (!condition) throw new Error('ASSERTION FAILED: ' + message);
}

function expectFailure(fn, label) {
  try {
    fn();
  } catch (error) {
    console.log('OK  expected failure:', label, '->', error.message);
    return;
  }
  throw new Error('ASSERTION FAILED: ' + label + ' should have failed');
}

// Optional: decrypt an arbitrary (synthetic) export instead of running the self-checks.
const [argFile, argPassword] = process.argv.slice(2);
if (argFile) {
  const decrypted = decryptEnteBackup(readFileSync(argFile, 'utf8'), argPassword ?? '');
  const lines = decrypted.plaintextText.split('\n').filter(Boolean).length;
  console.log('OK  decrypted ' + argFile + ': ' + lines + ' URI lines, tag=' + decrypted.tag);
  console.log(decrypted.plaintextText);
  process.exit(0);
}

const json = readFileSync(fixtureUrl, 'utf8');
const expectedPlaintext = readFileSync(plaintextUrl, 'utf8');
const password = 'ente-export-demo-password';

const result = decryptEnteBackup(json, password, { requireFinal: true });
assert(result.plaintextText === expectedPlaintext, 'decrypted plaintext must match fixture');
assert(result.tag === 3, 'stream tag must be TAG_FINAL (3)');
console.log('OK  decrypted fixture: ' + result.plaintextText.split('\n').filter(Boolean).length + ' URI lines, tag=' + result.tag);

expectFailure(() => decryptEnteBackup(json, 'wrong-password'), 'wrong password');
expectFailure(() => decryptEnteBackup(json, ''), 'empty password');

const tampered = JSON.parse(json);
const ciphertext = Buffer.from(tampered.encryptedData, 'base64');
ciphertext[10] ^= 0x01;
tampered.encryptedData = ciphertext.toString('base64');
expectFailure(() => decryptEnteBackup(JSON.stringify(tampered), password), 'tampered ciphertext');

const badMac = JSON.parse(json);
const macBytes = Buffer.from(badMac.encryptedData, 'base64');
macBytes[macBytes.length - 1] ^= 0x01;
badMac.encryptedData = macBytes.toString('base64');
expectFailure(() => decryptEnteBackup(JSON.stringify(badMac), password), 'tampered MAC');

const badVersion = JSON.parse(json);
badVersion.version = 2;
expectFailure(() => decryptEnteBackup(JSON.stringify(badVersion), password), 'unsupported version 2');

const badNonce = JSON.parse(json);
badNonce.encryptionNonce = Buffer.alloc(23).toString('base64');
expectFailure(() => decryptEnteBackup(JSON.stringify(badNonce), password), '24-byte header required');

const badParams = JSON.parse(json);
badParams.kdfParams.memLimit = 4096;
expectFailure(() => decryptEnteBackup(JSON.stringify(badParams), password), 'memLimit below 8192');

console.log('ALL CHECKS PASSED');
