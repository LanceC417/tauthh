import { t } from '../app/entry/src/main/ets/lib/localeText.ts';
// Exercise the real scan coordinator with fake ScanKit responses and no account writes.
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import * as totp from '../app/entry/src/main/ets/lib/totp.ts';

const source = readFileSync(new URL('../app/entry/src/main/ets/pages/Import.ets', import.meta.url), 'utf8');
const methods = ['scanGooglePage', 'acceptGooglePage', 'scanGoogleFromAlbum', 'refreshGoogleProgress', 'formatPageNumbers', 'previewGoogleBatch',
  'applySourceResult', 'resetToSources', 'wipePasswordSession'].map((name) => {
  const match = source.match(new RegExp('^  (private (?:async )?' + name + '\\([\\s\\S]+?^  \\})$', 'm'));
  assert.ok(match, 'Missing Import.' + name);
  return match[1];
});
const program = stripTypeScriptTypes('class Coordinator {\n' + methods.join('\n') + '\n}\n');
const field = (n, bytes) => [(n << 3) | 2, bytes.length, ...bytes];
function qr(index) {
  const item = [...field(1, Buffer.from('fixture-key-' + index)), ...field(2, Buffer.from('test-' + index)),
    ...field(3, Buffer.from('Demo')), 32, 1, 40, 1, 48, 2];
  const msg = Buffer.from([...field(1, item), 16, 1, 24, 2, 32, index, 40, 23]);
  return 'otpauth-migration://offline?data=' + encodeURIComponent(msg.toString('base64'));
}
function create() {
  let scan = async () => { throw new Error('Missing synthetic scan result'); };
  let photo = null;
  let accounts = [];
  let reads = 0;
  const deps = { t, ...totp, canIUse: () => true,
    abilityAccessCtrl: { createAtManager: () => ({ requestPermissionsFromUser: async () => ({ authResults: [0] }) }) },
    scanBarcode: { startScanForResult: () => scan() }, scanCore: { ScanType: { ALL: 0 } },
    loadAllAccounts: async () => { reads++; return accounts; }, NATIVE_SCAN_CANCELED: 1000500002,
    pickPhotoQr: async (googleOnly) => { assert.equal(googleOnly, true); return photo; } };
  const Coordinator = new Function(...Object.keys(deps), program + ';return Coordinator;')(...Object.values(deps));
  const page = Object.assign(new Coordinator(), { googleState: null, panel: 'google', busy: false,
    closing: false, getUIContext: () => ({ getHostContext: () => ({}) }),
    // 扫码入口现在登记系统流程（避免回调里重复认证），测试用无副作用 stub。
    beginSystemFlow: () => 1, endSystemFlow: () => {} });
  page.refreshGoogleProgress();
  return { page, capture: async (index) => { scan = async () => ({ originalValue: qr(index) }); await page.scanGooglePage(); },
    cancel: async () => { scan = async () => { throw { code: 1000500002 }; }; await page.scanGooglePage(); },
    setAccounts: (value) => { accounts = value; }, countReads: () => reads,
    album: async (index) => { photo = index === null ? null : qr(index); await page.scanGoogleFromAlbum(); } };
}

test('first and repeated two-page scan reach preview without duplicate inserts', async () => {
  const h = create();
  const p = h.page;
  assert.equal(p.googlePageCount, 0);
  assert.equal(p.googleCollectedCount, 0);
  assert.equal(p.googleBatchComplete, false);
  await h.capture(0);
  await h.capture(0);
  assert.equal(p.googlePageCount, 1);
  assert.equal(p.googleCollectedCount, 1);
  assert.equal(p.googleBatchComplete, false);
  await h.capture(1);
  assert.equal(p.googlePageCount, 2);
  assert.equal(p.googleCollectedCount, 2);
  assert.equal(p.googleBatchComplete, true);
  assert.equal(p.busy, false);
  await p.previewGoogleBatch();
  assert.equal(p.panel, 'preview');
  assert.equal(p.plan.importableCount, 2);
  const existing = p.plan.items.map((entry, i) => totp.buildImportedAccount(entry.parsed, 'test-' + i, i, 1));
  h.setAccounts(existing);
  p.resetToSources();
  assert.equal(p.googlePageCount, 0);
  assert.equal(p.googleCollectedCount, 0);
  assert.equal(p.googleBatchComplete, false);
  p.panel = 'google';
  await h.capture(1);
  await h.capture(0);
  assert.equal(p.googleBatchComplete, true);
  assert.equal(p.busy, false);
  await p.previewGoogleBatch();
  assert.equal(p.panel, 'preview');
  assert.equal(p.plan.importableCount, 0);
  assert.equal(p.plan.duplicateCount, 2);
  assert.equal(h.countReads(), 2);
});

test('camera cancellation restores idle state without discarding the previous page', async () => {
  const h = create();
  await h.capture(0);
  await h.cancel();
  assert.equal(h.page.busy, false);
  assert.equal(h.page.googlePageCount, 1);
  assert.equal(h.page.errorText, '');
  await h.capture(1);
  assert.equal(h.page.googleBatchComplete, true);
});

test('Google batch accepts camera and album pages in the same preview without writing', async () => {
  const h = create();
  await h.capture(1);
  await h.album(null);
  assert.equal(h.page.googlePageCount, 1);
  assert.equal(h.page.busy, false);
  await h.album(0);
  assert.equal(h.page.googlePageCount, 2);
  assert.equal(h.page.googleBatchComplete, true);
  assert.equal(h.page.busy, false);
  assert.equal(h.page.googleChoosingPhoto, false);
  assert.equal(h.countReads(), 0);
  await h.page.previewGoogleBatch();
  assert.equal(h.page.panel, 'preview');
  assert.equal(h.page.plan.importableCount, 2);
  assert.equal(h.countReads(), 1);
});
