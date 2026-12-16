// Generates the synthetic Ente Auth encrypted export fixture (no real user data).
import { writeFileSync } from 'node:fs';
import { encryptEnteBackup } from './ente-crypto.mjs';

const plaintext =
  [
    'otpauth://totp/GitHub:octocat@example.com?secret=JBSWY3DPEHPK3PXP&issuer=GitHub&algorithm=SHA1&digits=6&period=30',
    'otpauth://totp/Acme%20Corp:alice@example.com?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&issuer=Acme%20Corp&algorithm=SHA256&digits=8&period=60',
    'otpauth://hotp/Legacy:carol?secret=KRSXG5CTMVRXEZLU&issuer=Legacy&algorithm=SHA512&digits=6&counter=42',
  ].join('\n') + '\n';

const password = 'ente-export-demo-password';
const salt = new TextEncoder().encode('ente-sample-salt');           // 16 bytes
const header = new TextEncoder().encode('ente-sample-head-000001!'); // 24 bytes

// Small KDF parameters keep the fixture cheap to verify; real Ente exports use
// ~256 MiB / 16 ops (SENSITIVE policy with adaptive fallback), see ente.md.
const json = encryptEnteBackup(plaintext, password, { memLimit: 8192, opsLimit: 1, salt, header });
writeFileSync(new URL('./sample.encrypted.json', import.meta.url), json + '\n');
writeFileSync(new URL('./sample.plaintext.txt', import.meta.url), plaintext);
console.log('plaintext bytes:', Buffer.byteLength(plaintext));
console.log('salt:', salt.length, 'header:', header.length);
console.log('json bytes:', Buffer.byteLength(json));
