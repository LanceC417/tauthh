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

test('transient UI keeps its own native light material', () => {
  for (const name of ['toastMaterial', 'titleBarMaterial', 'moreMenuOptions']) {
    assert.match(body(material, name), /style: uiMaterial\.ImmersiveStyle\.ULTRA_THIN/);
  }
});
test('modal material uses lightly tinted ultra-thin style with native light', () => {
  const modal = body(material, 'dialogMaterial');
  assert.match(modal, /ImmersiveStyle\.ULTRA_THIN/);
  assert.match(modal, /materialColor: \$r\('app.color.modal_glass_tint'\)/);
  assert.match(modal, /lightEffect: \{\}/);
});
test('native confirmations, backup/restore and migration password dialogs use the same modal policy', () => {
  const alert = body(material, 'showPopupAlert');
  assert.match(alert, /options\.systemMaterial = material/);
  assert.match(alert, /options\.autoCancel = false/);
  assert.match(alert, /options\.width = dialogWidth\(\)/);
  const dialog = body(material, 'showPopupDialog');
  assert.match(dialog, /dialog\.systemMaterial = material/);
  assert.match(dialog, /autoCancel: false/);
  assert.match(dialog, /width: dialogWidth\(\)/);
  // Settings 三个弹窗：导出口令、导入口令、恢复确认；Import 一个口令弹窗。
  for (const [page, count] of [['Settings', 3], ['Import', 1]]) {
    const source = src('pages/' + page);
    assert.equal((source.match(/= new CustomDialogController\(/g) ?? []).length, count);
    assert.equal((source.match(/autoCancel: false/g) ?? []).length, count);
    assert.equal((source.match(/systemMaterial: dialogMaterial\(\)/g) ?? []).length, count);
  }
});
