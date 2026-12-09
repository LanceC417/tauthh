import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

const src = (file) => readFileSync(new URL('../app/entry/src/main/ets/' + file + '.ets', import.meta.url), 'utf8');
const material = src('lib/popupMaterial');
function body(code, name) {
  const i = code.indexOf('function ' + name + '(');
  assert.ok(i >= 0, name);
  const end = code.indexOf('\n}', i);
  assert.ok(end > i, name);
  return code.slice(i, end);
}

test('native modal material shields background; transient UI keeps its own light material', () => {
  const modal = body(material, 'dialogMaterial');
  assert.match(modal, /style: uiMaterial\.ImmersiveStyle\.ULTRA_THICK/);
  assert.doesNotMatch(modal, /ULTRA_THIN/);
  for (const name of ['toastMaterial', 'titleBarMaterial', 'moreMenuOptions']) {
    assert.match(body(material, name), /style: uiMaterial\.ImmersiveStyle\.ULTRA_THIN/);
  }
});
test('native confirmations, backup/restore and migration password dialogs use the same modal policy', () => {
  for (const name of ['showPopupAlert', 'showPopupDialog']) {
    assert.match(body(material, name), /dialogMaterial\(\)/);
  }
  for (const [page, count] of [['Settings', 2], ['Import', 1]]) {
    const source = src('pages/' + page);
    assert.equal((source.match(/= new CustomDialogController\(/g) ?? []).length, count);
    assert.equal((source.match(/systemMaterial: this\.passwordDialogMaterial\(\)/g) ?? []).length, count);
    assert.match(source, /passwordDialogMaterial\(\): SystemUiMaterial \| undefined \{\s*return dialogMaterial\(\);/);
  }
});
