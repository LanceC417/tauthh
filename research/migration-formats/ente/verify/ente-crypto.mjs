// Reference implementation of the Ente Auth encrypted export format (version 1).
//
// Wire format: JSON { version, kdfParams: { memLimit, opsLimit, salt }, encryptedData, encryptionNonce }
// KDF:   Argon2id v0x13, p = 1, m = memLimit / 1024 KiB, t = opsLimit, dkLen = 32
// Cipher: libsodium crypto_secretstream_xchacha20poly1305, exactly one message tagged TAG_FINAL
//         (24-byte header stored separately as "encryptionNonce", ciphertext = 1 tag byte + 16-byte MAC + payload)
//
// This file only uses Uint32Array math for ChaCha20/HChaCha20 and BigInt for Poly1305; the
// Argon2id dependency is @noble/hashes (pure TypeScript, portable to ArkTS).
// Sources: github.com/ente-io/ente rust/crates/core/src/crypto/{argon,blob,stream,types}.rs,
//          rust/crates/auth/src/backup.rs and libsodium secretstream_xchacha20poly1305.c.

import { argon2id } from '@noble/hashes/argon2.js';

export const HEADER_BYTES = 24;
export const KEY_BYTES = 32;
export const SALT_BYTES = 16;
export const ABYTES = 17; // 1 tag byte + 16 Poly1305 bytes
export const TAG_MESSAGE = 0;
export const TAG_PUSH = 1;
export const TAG_REKEY = 2;
export const TAG_FINAL = 3;

const SIGMA = Uint32Array.from([0x61707865, 0x3320646e, 0x79622d32, 0x6b206574]);

function rotl(v, n) {
  return ((v << n) | (v >>> (32 - n))) >>> 0;
}

function u32le(bytes, offset) {
  return (bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16) | (bytes[offset + 3] << 24)) >>> 0;
}

function quarterRound(x, a, b, c, d) {
  x[a] = (x[a] + x[b]) >>> 0; x[d] = rotl(x[d] ^ x[a], 16);
  x[c] = (x[c] + x[d]) >>> 0; x[b] = rotl(x[b] ^ x[c], 12);
  x[a] = (x[a] + x[b]) >>> 0; x[d] = rotl(x[d] ^ x[a], 8);
  x[c] = (x[c] + x[d]) >>> 0; x[b] = rotl(x[b] ^ x[c], 7);
}

function doubleRounds(x) {
  for (let i = 0; i < 10; i++) {
    quarterRound(x, 0, 4, 8, 12); quarterRound(x, 1, 5, 9, 13);
    quarterRound(x, 2, 6, 10, 14); quarterRound(x, 3, 7, 11, 15);
    quarterRound(x, 0, 5, 10, 15); quarterRound(x, 1, 6, 11, 12);
    quarterRound(x, 2, 7, 8, 13); quarterRound(x, 3, 4, 9, 14);
  }
}

function wordsToBytesLE(words) {
  const out = new Uint8Array(words.length * 4);
  for (let i = 0; i < words.length; i++) {
    out[4 * i] = words[i] & 0xff;
    out[4 * i + 1] = (words[i] >>> 8) & 0xff;
    out[4 * i + 2] = (words[i] >>> 16) & 0xff;
    out[4 * i + 3] = (words[i] >>> 24) & 0xff;
  }
  return out;
}

// RFC 8439 ChaCha20 block: state = constants | key | counter | nonce12.
export function chacha20Block(key, counter, nonce12) {
  const st = new Uint32Array(16);
  st.set(SIGMA, 0);
  for (let i = 0; i < 8; i++) st[4 + i] = u32le(key, 4 * i);
  st[12] = counter >>> 0;
  for (let i = 0; i < 3; i++) st[13 + i] = u32le(nonce12, 4 * i);
  const x = st.slice();
  doubleRounds(x);
  for (let i = 0; i < 16; i++) x[i] = (x[i] + st[i]) >>> 0;
  return wordsToBytesLE(x);
}

// crypto_core_hchacha20: 16-byte input nonce, 32-byte output, no feed-forward.
export function hchacha20(key, nonce16) {
  const st = new Uint32Array(16);
  st.set(SIGMA, 0);
  for (let i = 0; i < 8; i++) st[4 + i] = u32le(key, 4 * i);
  for (let i = 0; i < 4; i++) st[12 + i] = u32le(nonce16, 4 * i);
  const x = st.slice();
  doubleRounds(x);
  const words = new Uint32Array([x[0], x[1], x[2], x[3], x[12], x[13], x[14], x[15]]);
  return wordsToBytesLE(words);
}

function xorBytes(a, b) {
  const out = new Uint8Array(a.length);
  for (let i = 0; i < a.length; i++) out[i] = a[i] ^ b[i];
  return out;
}

// XOR data with the ChaCha20 IETF keystream starting at block counter `counter`.
export function chacha20Xor(key, nonce12, counter, data) {
  const out = new Uint8Array(data.length);
  for (let offset = 0, blockIndex = 0; offset < data.length; offset += 64, blockIndex++) {
    const ks = chacha20Block(key, counter + blockIndex, nonce12);
    const n = Math.min(64, data.length - offset);
    for (let i = 0; i < n; i++) out[offset + i] = data[offset + i] ^ ks[i];
  }
  return out;
}

// ---- Poly1305 (BigInt reference; limb math recommended for ArkTS) ----

function leToBigInt(bytes) {
  let value = 0n;
  for (let i = bytes.length - 1; i >= 0; i--) value = (value << 8n) | BigInt(bytes[i]);
  return value;
}

function bigIntToLE(value, length) {
  const out = new Uint8Array(length);
  for (let i = 0; i < length; i++) {
    out[i] = Number(value & 0xffn);
    value >>= 8n;
  }
  return out;
}

const POLY1305_R_MASK = 0x0ffffffc0ffffffc0ffffffc0fffffffn;
const POLY1305_P = (1n << 130n) - 5n;
const POLY1305_MOD_128 = 1n << 128n;

export function poly1305(key, message) {
  const r = leToBigInt(key.subarray(0, 16)) & POLY1305_R_MASK;
  const s = leToBigInt(key.subarray(16, 32));
  let acc = 0n;
  for (let offset = 0; offset < message.length; offset += 16) {
    const chunk = message.subarray(offset, Math.min(offset + 16, message.length));
    // Append the "1" bit above the chunk: hibit = 2^(8 * chunkLen).
    const n = leToBigInt(chunk) + (1n << BigInt(chunk.length * 8));
    acc = ((acc + n) * r) % POLY1305_P;
  }
  acc = (acc + s) % POLY1305_MOD_128;
  return bigIntToLE(acc, 16);
}

function concatBytes(...arrays) {
  const total = arrays.reduce((n, a) => n + a.length, 0);
  const out = new Uint8Array(total);
  let offset = 0;
  for (const a of arrays) { out.set(a, offset); offset += a.length; }
  return out;
}

function le64(value) {
  const out = new Uint8Array(8);
  let v = BigInt(value);
  for (let i = 0; i < 8; i++) { out[i] = Number(v & 0xffn); v >>= 8n; }
  return out;
}

// Per-message derived state, matching crypto_secretstream_xchacha20poly1305_init_push.
function initState(key, header) {
  if (header.length !== HEADER_BYTES) throw new Error('stream header must be 24 bytes');
  const inonce = header.subarray(16, 24);
  const nonce = new Uint8Array(12); // STATE_COUNTER (4) || STATE_INONCE (8)
  nonce[0] = 1;                      // counter reset: counter[0] = 1
  nonce.set(inonce, 4);
  const k = hchacha20(key, header.subarray(0, 16));
  return { k, nonce };
}

function poly1305Message(encryptedTagBlock, ciphertext) {
  const mlen = ciphertext.length;
  // NOTE: libsodium secretstream pads with (0x10 - 64 + mlen) & 0xf == mlen & 0xf,
  // not the RFC 8439 (16 - mlen % 16) % 16. Both sides must replicate this quirk.
  const pad = new Uint8Array(mlen & 0xf);
  return concatBytes(encryptedTagBlock, ciphertext, pad, le64(0), le64(64 + mlen));
}

/**
 * Encrypt a single final message (as Ente's blob::encrypt does).
 * @returns {{ ciphertext: Uint8Array, header: Uint8Array }}
 */
export function secretstreamEncrypt(key, header, plaintext, tag = TAG_FINAL) {
  const { k, nonce } = initState(key, header);
  const polyKey = chacha20Block(k, 0, nonce).subarray(0, 32);
  const tagBlock = new Uint8Array(64);
  tagBlock[0] = tag;
  const encryptedTagBlock = xorBytes(tagBlock, chacha20Block(k, 1, nonce));
  const ciphertext = chacha20Xor(k, nonce, 2, plaintext);
  const mac = poly1305(polyKey, poly1305Message(encryptedTagBlock, ciphertext));
  const out = new Uint8Array(1 + ciphertext.length + 16);
  out[0] = encryptedTagBlock[0];
  out.set(ciphertext, 1);
  out.set(mac, 1 + ciphertext.length);
  return { ciphertext: out, header };
}

/**
 * Decrypt a single secretstream message. Accepts TAG_MESSAGE/PUSH as well as TAG_FINAL,
 * matching Ente's blob::decrypt_legacy (pre-November-2025 exports may omit the final tag).
 */
export function secretstreamDecrypt(key, header, ciphertext, { requireFinal = false } = {}) {
  if (ciphertext.length < ABYTES) throw new Error(`ciphertext too short: ${ciphertext.length} < ${ABYTES}`);
  const { k, nonce } = initState(key, header);
  const polyKey = chacha20Block(k, 0, nonce).subarray(0, 32);
  const mlen = ciphertext.length - ABYTES;
  const encryptedTagBlock = new Uint8Array(64);
  encryptedTagBlock[0] = ciphertext[0];
  const tagStream = chacha20Block(k, 1, nonce);
  encryptedTagBlock.set(tagStream.subarray(1), 1);
  const payload = ciphertext.subarray(1, 1 + mlen);
  const expectedMac = poly1305(polyKey, poly1305Message(encryptedTagBlock, payload));
  const storedMac = ciphertext.subarray(1 + mlen);
  let diff = 0;
  for (let i = 0; i < 16; i++) diff |= expectedMac[i] ^ storedMac[i];
  if (diff !== 0) throw new Error('Poly1305 authentication failed (wrong password or corrupted file)');
  const tag = encryptedTagBlock[0] ^ tagStream[0];
  if (tag > TAG_FINAL) throw new Error(`invalid stream tag ${tag}`);
  if (requireFinal && tag !== TAG_FINAL) throw new Error('missing final stream tag');
  return { plaintext: chacha20Xor(k, nonce, 2, payload), tag };
}

// ---- Ente Auth encrypted export (version 1) ----

export function validateKdfParams({ memLimit, opsLimit }) {
  if (!Number.isSafeInteger(memLimit) || memLimit < 8192) throw new Error(`memory limit ${memLimit} below minimum 8192`);
  if (memLimit % 1024 !== 0) throw new Error(`memory limit ${memLimit} must be a multiple of 1024`);
  if (!Number.isSafeInteger(opsLimit) || opsLimit < 1) throw new Error(`operations limit ${opsLimit} below minimum 1`);
  const maxMemory = 4 * 1073741824;
  if (memLimit > maxMemory || memLimit * opsLimit > maxMemory * 4) {
    throw new Error('password derivation exceeds supported resource limits');
  }
}

export function base64ToBytes(value, expectedLength) {
  const bytes = Uint8Array.from(Buffer.from(value, 'base64'));
  if (expectedLength !== undefined && bytes.length !== expectedLength) {
    throw new Error(`expected ${expectedLength} bytes, got ${bytes.length}`);
  }
  return bytes;
}

export function bytesToBase64(bytes) {
  return Buffer.from(bytes).toString('base64');
}

export function deriveKey(password, salt, { memLimit, opsLimit }) {
  validateKdfParams({ memLimit, opsLimit });
  // ente_core::crypto::argon::derive_key: Argon2id v0x13, p=1, dkLen=32.
  return argon2id(new TextEncoder().encode(password), salt, {
    t: opsLimit,
    m: Math.floor(memLimit / 1024),
    p: 1,
    dkLen: KEY_BYTES,
  });
}

/** Decrypt an Ente Auth encrypted export JSON string. */
export function decryptEnteBackup(jsonText, password, options = {}) {
  const backup = JSON.parse(jsonText);
  if (backup.version !== 1) throw new Error(`unsupported backup version ${backup.version}`);
  const salt = base64ToBytes(backup.kdfParams.salt, SALT_BYTES);
  const header = base64ToBytes(backup.encryptionNonce, HEADER_BYTES);
  const encrypted = base64ToBytes(backup.encryptedData);
  if (encrypted.length < ABYTES) throw new Error('encryptedData too short');
  const key = deriveKey(password, salt, backup.kdfParams);
  const { plaintext, tag } = secretstreamDecrypt(key, header, encrypted, options);
  return { plaintext, tag, plaintextText: new TextDecoder().decode(plaintext) };
}

/** Encrypt plaintext into an Ente Auth encrypted export JSON string (fixture generation). */
export function encryptEnteBackup(plaintextText, password, { memLimit = 8192, opsLimit = 1, salt, header } = {}) {
  const plaintext = new TextEncoder().encode(plaintextText);
  const derivedKey = deriveKey(password, salt, { memLimit, opsLimit });
  const { ciphertext } = secretstreamEncrypt(derivedKey, header, plaintext, TAG_FINAL);
  return JSON.stringify({
    version: 1,
    kdfParams: { memLimit, opsLimit, salt: bytesToBase64(salt) },
    encryptedData: bytesToBase64(ciphertext),
    encryptionNonce: bytesToBase64(header),
  });
}
