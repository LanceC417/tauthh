import { t } from '../app/entry/src/main/ets/lib/localeText.ts';
// Exercise ImportPasswordDialog's real invocation lifecycle, without loading ArkUI.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const source = readFileSync(new URL('../app/entry/src/main/ets/pages/Import.ets', import.meta.url), 'utf8');
const dialog = source.slice(source.indexOf('struct ImportPasswordDialog'), source.indexOf('\n@Entry'));
const methods = ['aboutToAppear', 'aboutToDisappear', 'handleCancel', 'handleConfirm'].map((name) => {
  const found = dialog.match(new RegExp('^  ((?:private )?(?:async )?' + name + '\\([\\s\\S]+?^  \\})$', 'm'));
  assert.ok(found, name);
  return found[1];
});
const program = stripTypeScriptTypes('class Password {\n' + methods.join('\n') + '\n}');
const Password = new Function('t', program + '; return Password;')(t);
function setup() {
  let calls = 0;
  let closes = 0;
  let canceled = 0;
  let resolve;
  const password = Object.assign(new Password(), {
    attempt: 0, input: 'synthetic-passphrase',
    submit: () => { calls++; return new Promise((done) => { resolve = done; }); },
    controller: { close() { closes++; } },
    onCancel: () => { canceled++; }
  });
  return { password, calls: () => calls, closes: () => closes, canceled: () => canceled, finish: (v) => resolve(v) };
}

test('pending decrypt disables a second submit; wrong password clears input and keeps error visible', async () => {
  const h = setup();
  const pending = h.password.handleConfirm();
  assert.equal(h.password.submitting, true);
  await h.password.handleConfirm();
  assert.equal(h.calls(), 1);
  h.finish({ message: '密码不正确', clearInput: true });
  await pending;
  assert.equal(h.password.submitting, false);
  assert.equal(h.password.input, '');
  assert.equal(h.password.error, '密码不正确');
  assert.equal(h.closes(), 0);
});
test('cancel closes once; late background result cannot close a different dialog', async () => {
  const h = setup();
  const pending = h.password.handleConfirm();
  h.password.handleCancel();
  h.password.aboutToDisappear();
  h.finish({ message: '', clearInput: true });
  await pending;
  assert.equal(h.canceled(), 1);
  assert.equal(h.closes(), 1);
  assert.equal(h.password.input, '');
});
