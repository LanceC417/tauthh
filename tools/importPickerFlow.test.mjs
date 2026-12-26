import { t } from '../app/entry/src/main/ets/lib/localeText.ts';
// Test the real Import.ets coordinator with a synthetic picker result and actual local parser.
// This does not exercise DocumentViewPicker, permissions, or native device crypto.
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import * as totp from '../app/entry/src/main/ets/lib/totp.ts';

const source = readFileSync(new URL('../app/entry/src/main/ets/pages/Import.ets', import.meta.url), 'utf8');
const methods = ['chooseFile', 'ingestText', 'describeSource', 'applySourceResult'].map((name) => {
  const match = source.match(new RegExp('^  (private (?:async )?' + name + '\\([\\s\\S]+?^  \\})$', 'm'));
  assert.ok(match, 'Could not find Import.' + name);
  return match[1];
});
const program = stripTypeScriptTypes('class Coordinator {\n' + methods.join('\n') + '\n}\n');
const text = 'otpauth://totp/Fixture%3AQA?secret=JBSWY3DPEHPK3PXP&issuer=Fixture';
const fixture = { text, name: 'fixture.txt' };

function context(picker, reader = async () => []) {
  const dependencies = { t, ...totp, pickImportFile: picker, loadAllAccounts: reader };
  const keys = Object.keys(dependencies);
  const Coordinator = new Function(...keys, program + '; return Coordinator;')(...keys.map((key) => dependencies[key]));
  return Object.assign(new Coordinator(), {
    busy: false, errorText: '', panel: 'sources', plan: null, skippedItems: [],
    getUIContext: () => ({ getHostContext: () => ({}) }),
    // 文件选择器入口现在登记系统流程（避免回调里重复认证），测试用无副作用 stub。
    beginSystemFlow: () => 1, endSystemFlow: () => {}
  });
}

test('selected file reaches the actual parser and preview instead of stopping at the busy guard', async () => {
  const controller = context(async () => fixture);
  await controller.chooseFile();
  assert.equal(controller.busy, false);
  assert.equal(controller.errorText, '');
  assert.equal(controller.panel, 'preview');
  assert.equal(controller.plan.importableCount, 1);
});

test('cancelled picker stays at source and does not read accounts', async () => {
  let reads = 0;
  const controller = context(async () => null, async () => { reads++; return []; });
  await controller.chooseFile();
  assert.equal(controller.busy, false);
  assert.equal(controller.panel, 'sources');
  assert.equal(controller.plan, null);
  assert.equal(reads, 0);
});

test('account storage unavailable does not silently preview the existing database as empty', async () => {
  const controller = context(async () => fixture, async () => { throw new Error('synthetic storage failure'); });
  await controller.chooseFile();
  assert.equal(controller.busy, false);
  assert.equal(controller.panel, 'sources');
  assert.equal(controller.plan, null);
  assert.match(controller.errorText, /暂不能检查重复或冲突/);
});
