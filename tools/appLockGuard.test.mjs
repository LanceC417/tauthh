// 应用锁页面接线静态回归：确认全局遮蔽、后台清理、无 60 秒免验、快捷扫码先认证。
// 运行：node --test tools/appLockGuard.test.mjs
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

const PAGES = new URL('../app/entry/src/main/ets/pages/', import.meta.url);

function readPage(name) {
  return readFileSync(new URL(name + '.ets', PAGES), 'utf8');
}

function methodBody(source, signature) {
  const start = source.indexOf(signature);
  assert.notEqual(start, -1, signature + ' 必须存在');
  const end = source.indexOf('\n  }', start);
  assert.notEqual(end, -1, signature + ' 必须正常闭合');
  return source.slice(start, end);
}

test('六个页面根节点都有 AppLockCover 与 Stack', () => {
  for (const name of ['Index', 'Import', 'Settings', 'EditAccount', 'AddAccount', 'Migration']) {
    const source = readPage(name);
    assert.match(source, /AppLockCover\(\)/, name + ' 未接入 AppLockCover');
    const buildStart = source.indexOf('  build() {');
    assert.notEqual(buildStart, -1, name + ' 缺少 build()');
    assert.match(source.slice(buildStart), /Stack\(\)\s*\{/, name + ' build 根节点不是 Stack');
  }
});

test('Index 后台清理：停表、退出选择、清空账号与验证码视图', () => {
  const source = readPage('Index');
  const body = methodBody(source, 'private onAppBackgrounded(): void {');
  assert.match(body, /clearInterval\(this\.timerId\)/);
  assert.match(body, /this\.items = \[\]/);
  assert.match(body, /this\.sections = \[\]/);
  assert.match(body, /this\.records = \[\]/);
  assert.match(body, /this\.secrets = \[\]/);
  assert.match(body, /this\.homeLoaded = false/);
});

test('Index 异步加载/刷新：读取返回后若已锁定或不可见，不得把账号/验证码写回内存', () => {
  const source = readPage('Index');
  const reload = methodBody(source, 'private async reload(): Promise<void> {');
  assert.match(reload, /await loadAllAccounts\(\)/);
  assert.match(reload, /if \(this\.appLockLocked \|\| !this\.pageVisible\)/);
  const refresh = methodBody(source, 'private async refreshCodes(force: boolean): Promise<void> {');
  assert.match(refresh, /this\.codes = newCodes/);
  const guardAt = refresh.indexOf('this.appLockLocked || !this.pageVisible');
  const assignAt = refresh.indexOf('this.codes = newCodes');
  assert.notEqual(guardAt, -1);
  assert.ok(guardAt < assignAt, '必须先判断锁定/可见性，再写回验证码');
});

test('Index 快捷扫码：先 requestUnlock，成功后才消费请求并拉起扫码', () => {
  const source = readPage('Index');
  const unlockAt = source.indexOf("AppLockGate.get().requestUnlock(t('打开扫一扫'))");
  const takeAt = source.indexOf('takeLauncherScanRequest()');
  const scanAt = source.indexOf('launchNativeScanPage(');
  assert.notEqual(unlockAt, -1);
  assert.notEqual(takeAt, -1);
  assert.notEqual(scanAt, -1);
  assert.ok(unlockAt < takeAt, '必须先认证再消费快捷扫码请求');
  assert.ok(takeAt < scanAt, '取到请求后才拉起扫码页');
});

test('EditAccount 后台清理：收起二维码并清空导出链接', () => {
  const source = readPage('EditAccount');
  const body = methodBody(source, 'private handleLockedCleanup(): void {');
  assert.match(body, /hideQr\(\)/);
  const hide = methodBody(source, 'private hideQr(): void {');
  assert.match(hide, /this\.showQr = false/);
  assert.match(hide, /this\.exportUri = ''/);
});

test('Settings 后台清理：作废密码会话并关闭恢复弹窗', () => {
  const source = readPage('Settings');
  const body = methodBody(source, 'private handleLockedCleanup(): void {');
  assert.match(body, /passwordSessionToken = this\.passwordSessionToken \+ 1/);
  assert.match(body, /wipePasswordSession\(\)/);
  assert.match(body, /closeBackupDialogs\(\)/);
  assert.match(body, /resetRestorePlan\(\)/);
});

test('Import 后台清理：作废旧解密会话并清空待处理数据', () => {
  const source = readPage('Import');
  const body = methodBody(source, 'private handleLockedCleanup(): void {');
  assert.match(body, /sessionToken = this\.sessionToken \+ 1/);
  assert.match(body, /wipePasswordSession\(\)/);
  assert.match(body, /this\.plan = null/);
  assert.match(body, /this\.previewSource = ''/);
  assert.match(body, /this\.googleState = null/);
});

test('页面源码不得残留 60 秒免验窗口', () => {
  for (const name of ['Index', 'Import', 'Settings', 'EditAccount', 'AddAccount', 'Migration']) {
    const source = readPage(name);
    assert.doesNotMatch(source, /lastUnlockAt/, name + ' 残留 lastUnlockAt');
    assert.doesNotMatch(source, /Date\.now\(\)\s*-\s*[A-Za-z0-9_.]+\s*>=\s*60000/, name + ' 残留 60 秒免验');
  }
});
