import { t } from '../app/entry/src/main/ets/lib/localeText.ts';
// Real Import.ets coordinator and Ente packet parser, with synthetic cryptographic callback.
// Upstream ciphertext authenticity / native memory limits are verified separately.
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import * as totp from '../app/entry/src/main/ets/lib/totp.ts';

const read = (rel) => readFileSync(new URL(rel, import.meta.url), 'utf8');
const source = read('../app/entry/src/main/ets/pages/Import.ets');
const fixture = read('../research/migration-formats/ente/verify/sample.encrypted.json');
const plaintext = new TextEncoder().encode(read('../research/migration-formats/ente/verify/sample.plaintext.txt'));
const methods = ['ingestText', 'describeSource', 'submitImportPassword', 'applySourceResult', 'wipePasswordSession']
  .map((name) => {
    const match = source.match(new RegExp('^  (private (?:async )?' + name + '\\([\\s\\S]+?^  \\})$', 'm'));
    assert.ok(match, 'Missing Import.' + name);
    return match[1];
  });
const program = stripTypeScriptTypes('class Coordinator {\n' + methods.join('\n') + '\n}\n');

function context({ available = true, crypto } = {}) {
  let prompts = 0;
  let reads = 0;
  const deps = { t, ...totp, isEnteDecryptSupported: () => available,
    createDeviceEnteCrypto: () => ({ open: crypto || (async (password) => (
      new TextDecoder().decode(password) === 'synthetic-passphrase' ? plaintext.slice() : null
    )) }),
    loadAllAccounts: async () => { reads++; return []; } };
  const Coordinator = new Function(...Object.keys(deps), program + ';return Coordinator;')(...Object.values(deps));
  const page = Object.assign(new Coordinator(), { panel: 'sources', busy: false, closing: false,
    plan: null, pendingEncryptedText: '', pendingEncryptedKind: '', errorText: '',
    passwordDialog: { open: () => { prompts++; } } });
  return { page, prompts: () => prompts, reads: () => reads };
}

test('valid Ente envelope prompts for export password; wrong password does not build preview', async () => {
  const h = context();
  await h.page.ingestText(fixture, 'synthetic-ente.json');
  assert.equal(h.prompts(), 1);
  assert.equal(h.reads(), 0);
  assert.equal(h.page.pendingEncryptedKind, 'ente');
  assert.match((await h.page.submitImportPassword('wrong')).message, /不正确|已损坏/);
  assert.equal(h.page.plan, null);
  assert.equal(h.reads(), 0);
  assert.equal((await h.page.submitImportPassword('synthetic-passphrase')).message, '');
  assert.equal(h.page.panel, 'preview');
  assert.ok(h.page.plan.importableCount > 0);
  assert.equal(h.reads(), 1);
  assert.equal(h.page.pendingEncryptedText, '');
});

test('device without Ente decrypt or unsupported envelope stays outside password and preview', async () => {
  const h = context({ available: false });
  await h.page.ingestText(fixture, 'synthetic-ente.json');
  assert.equal(h.prompts(), 0);
  assert.match(h.page.errorText, /\.txt/);
  const supported = context();
  const version2 = JSON.parse(fixture);
  version2.version = 2;
  await supported.page.ingestText(JSON.stringify(version2), 'synthetic-ente.json');
  assert.equal(supported.prompts(), 0);
  assert.match(supported.page.errorText, /不支持.*版本/);
});

test('leaving the import screen during Ente decryption discards the result', async () => {
  let resume;
  const h = context({ crypto: () => new Promise((resolve) => { resume = resolve; }) });
  await h.page.ingestText(fixture, 'synthetic-ente.json');
  const pending = h.page.submitImportPassword('synthetic-passphrase');
  h.page.closing = true;
  h.page.wipePasswordSession();
  const bytes = plaintext.slice();
  resume(bytes);
  await pending;
  assert.equal(h.reads(), 0);
  assert.equal(h.page.plan, null);
  assert.ok(bytes.every((value) => value === 0));
});
