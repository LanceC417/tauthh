import { t } from '../app/entry/src/main/ets/lib/localeText.ts';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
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

test('系统确认框不随应用锁关闭：锁定时点确认按取消处理，不执行删除等操作', () => {
  const code = stripTypeScriptTypes(body(material, 'showPopupAlert') + '\n}\n' + body(material, 'unlockedGeneration') + '\n}\n');
  let locked = false;
  let generation = 1;
  const deps = {
    t,    DialogButtonStyle: {}, Color: {}, BlurStyle: {}, $r: () => '', deviceInfo: { apiAvailable: () => false },
    dialogMaterial: () => undefined, dialogWidth: () => 0, showPopupToast: (_, text) => log.push(text),
    AppLockGate: { get: () => ({ unlockedGeneration: () => locked ? -1 : generation }) }
  };
  const log = [];
  const show = new Function(...Object.keys(deps), code + ';return showPopupAlert;')(...Object.values(deps));
  let shown = null;
  const open = () => show({ showAlertDialog: (options) => { shown = options; } }, {
    primaryButton: { value: '取消', action: () => log.push('cancel') },
    secondaryButton: { value: '删除', action: () => log.push('delete') }
  });
  open();
  shown.secondaryButton.action();
  assert.deepEqual(log.splice(0), ['delete']);
  open();
  locked = true;
  shown.secondaryButton.action();
  assert.equal(log[0], 'cancel');
  assert.match(log[1], /应用已锁定/);
  assert.equal(log.includes('delete'), false);
  log.splice(0);
  locked = false;
  open();
  generation++;
  shown.secondaryButton.action();
  assert.equal(log[0], 'cancel');
  assert.equal(log.includes('delete'), false);
});
