import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
const src = readFileSync(new URL('../app/entry/src/main/ets/lib/secureClipboard.ets', import.meta.url), 'utf8');
const body = stripTypeScriptTypes(src.replace(/^import .*;$/m, '').replace('export function', 'function'));
function harness() {
  let count = 0, source = '', value = '', timer = 0;
  const jobs = new Map();
  const board = {
    getChangeCount: () => count, getDataSource: () => source,
    setDataSync(data) { count++; source = 'TauthH'; value = data.value; assert.equal(data.property.shareOption, 1); },
    clearDataSync() { value = ''; }
  };
  const pasteboard = { getSystemPasteboard: () => board, ShareOption: { LOCALDEVICE: 1 },
    createData: (_, text) => ({ value: text, property: {}, getProperty() { return this.property; }, setProperty(p) { this.property = p; } }) };
  const copy = new Function('pasteboard','setTimeout','clearTimeout', body + ';return copySensitiveText;')(
    pasteboard, (f, delay) => { assert.equal(delay, 60000); jobs.set(++timer, f); return timer; }, id => jobs.delete(id));
  return { copy, get value() { return value; }, external(text) { count++; source = 'Other'; value = text; },
    flush() { for(const f of jobs.values()) f(); jobs.clear(); } };
}
test('同一次复制 60 秒后清除，仍为本机剪贴板', () => {
  const h = harness(); h.copy('123456'); h.flush(); assert.equal(h.value, '');
});
test('其它应用随后复制的数据不能被清除，即使内容相同', () => {
  const h = harness(); h.copy('123456'); h.external('123456'); h.flush(); assert.equal(h.value, '123456');
});
test('连续复制只保留最新一次的计时，清理新条目', () => {
  const h = harness(); h.copy('123456'); h.copy('654321'); h.flush(); assert.equal(h.value, '');
});
