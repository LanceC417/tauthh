#!/usr/bin/env node
// Deterministic generator for the synthetic 2FAS password-protected fixture.
//
// This script contains NO real credentials: every secret is a published
// example value (RFC 6238 / common TOTP examples) and the password is a
// documented test password. It only exists so the encrypted fixture can be
// reproduced byte-for-byte instead of being an opaque binary blob.
//
// Format reproduced (2FAS "DataEncrypted"):
//   base64(ciphertext || 16-byte GCM tag) + ":" + base64(salt) + ":" + base64(iv)
// Key: PBKDF2-HMAC-SHA256(password, salt, 10000 iterations, 32 bytes) -> AES-256-GCM.
// The reference plaintext is the constant from 2FAS Android
// data/services/.../domain/BackupContent.kt and iOS TwoFAS/opensource/Keys.swift.
// The encrypted services payload is a JSON ARRAY of services (not a whole
// BackupContent object), matching both apps.

import { createHash, createCipheriv, pbkdf2Sync } from "node:crypto";
import { writeFileSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

export const FIXTURE_PASSWORD = "2fas-fixture-pass-2026";
export const REFERENCE = "tRViSsLKzd86Hprh4ceC2OP7xazn4rrt4xhfEUbOjxLX8Rc3mkISXE0lWbmnWfggogbBJhtYgpK6fMl1D6mtsy92R3HkdGfwuXbzLebqVFJsR7IZ2w58t938iymwG4824igYy1wi6n2WDpO1Q1P69zwJGs2F5a1qP4MyIiDSD7NCV2OvidXQCBnDlGfmz0f1BQySRkkt4ryiJeCjD2o4QsveJ9uDBUn8ELyOrESv5R5DMDkD4iAF8TXU7KyoJujd";

const here = dirname(fileURLToPath(import.meta.url));

// Deterministic, documented, synthetic key material.
function hash32(label) {
  return createHash("sha256").update("authyh-2fas-fixture/" + label).digest();
}
function salt256() {
  const parts = [];
  for (let i = 0; i < 8; i++) parts.push(hash32("salt/" + i));
  return Buffer.concat(parts); // 256 bytes, Android-style salt length
}
export const SALT = salt256();
export const IV_REFERENCE = hash32("iv/reference").subarray(0, 12);
export const IV_SERVICES = hash32("iv/services").subarray(0, 12);

export function deriveKey(password, salt) {
  return pbkdf2Sync(Buffer.from(password, "ascii"), salt, 10000, 32, "sha256");
}

export function encryptGcm(key, plaintext, iv) {
  const cipher = createCipheriv("aes-256-gcm", key, iv);
  const ct = Buffer.concat([cipher.update(plaintext), cipher.final()]);
  const tag = cipher.getAuthTag();
  return Buffer.concat([ct, tag]);
}

export function encodeDataEncrypted(ciphertextAndTag, salt, iv) {
  return [ciphertextAndTag.toString("base64"), salt.toString("base64"), iv.toString("base64")].join(":");
}

const services = [
  {
    name: "GitHub",
    secret: "JBSWY3DPEHPK3PXP",
    updatedAt: 1735689600000,
    serviceTypeID: "d0edd58d-e40a-444d-a440-e4907b0a22d6",
    otp: { account: "alice@example.com", issuer: "GitHub", digits: 6, period: 30, algorithm: "SHA1", tokenType: "TOTP", source: "Manual" },
    order: { position: 0 },
    badge: { color: "Red" },
    icon: { selected: "IconCollection", iconCollection: { id: "d0edd58d-e40a-444d-a440-e4907b0a22d6" } }
  },
  {
    name: "Example Bank",
    secret: "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ",
    updatedAt: 1735689600000,
    otp: {
      link: "otpauth://totp/Example%20Bank:bob@example.com?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&issuer=Example%20Bank&algorithm=SHA256&digits=8&period=60",
      account: "bob@example.com", issuer: "Example Bank", digits: 8, period: 60, algorithm: "SHA256", tokenType: "TOTP", source: "Link"
    },
    order: { position: 1 },
    icon: { selected: "Label", label: { text: "EB", backgroundColor: "LightBlue" }, iconCollection: { id: "a5b3fb65-4ec5-43e6-8ec1-49e24ca9e7ad" } },
    groupId: "6f1c2a9e-3b7d-4c8e-9a1f-2d5b6c7e8f90"
  }
];

const key = deriveKey(FIXTURE_PASSWORD, SALT);
const servicesPayload = JSON.stringify(services);
const referenceEnc = encryptGcm(key, Buffer.from(REFERENCE, "utf8"), IV_REFERENCE);
const servicesEnc = encryptGcm(key, Buffer.from(servicesPayload, "utf8"), IV_SERVICES);

const doc = {
  services: [],
  groups: [{ id: "6f1c2a9e-3b7d-4c8e-9a1f-2d5b6c7e8f90", name: "Work", isExpanded: true, updatedAt: 1735689600000 }],
  updatedAt: 1735689600000,
  schemaVersion: 4,
  appVersionCode: 6010000,
  appVersionName: "6.1.0",
  appOrigin: "android",
  account: "user@example.com",
  servicesEncrypted: encodeDataEncrypted(servicesEnc, SALT, IV_SERVICES),
  reference: encodeDataEncrypted(referenceEnc, SALT, IV_REFERENCE)
};

const outPath = join(here, "fixtures", "2fas", "encrypted-v4.2fas");
mkdirSync(dirname(outPath), { recursive: true });
writeFileSync(outPath, JSON.stringify(doc, null, 2) + "\n");
console.log("wrote", outPath);
console.log("password:", FIXTURE_PASSWORD);
console.log("salt bytes:", SALT.length, "iv bytes:", IV_REFERENCE.length, IV_SERVICES.length);
console.log("services payload bytes:", Buffer.byteLength(servicesPayload));
