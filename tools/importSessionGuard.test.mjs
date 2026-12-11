// 导入页「解密取消/会话过期」静态回归
//
// 说明：pages/Import.ets 是 ArkUI 页面，Node 无法直接实例化执行；本测试用源码断言
// 防止后续改动悄悄移除三条解密分支（2FAS / Aegis / Ente）的统一会话保护与锁遮蔽。
// 真正行为仍由 hvigor 编译 + 真机验收确认；这里是快速防回退护栏。

import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const here = dirname(fileURLToPath(import.meta.url));
const importPath = join(here, '..', 'app', 'entry', 'src', 'main', 'ets', 'pages', 'Import.ets');
const source = readFileSync(importPath, 'utf8');

test('导入页用全局锁遮蔽整页', () => {
  assert.match(source, /import\s*\{\s*AppLockCover\s*\}\s*from\s*'\.\.\/components\/AppLockCover'/);
  const buildIndex = source.indexOf('build()');
  assert.ok(buildIndex > 0, '应存在 build()');
  assert.ok(source.slice(buildIndex).includes('AppLockCover()'), 'build() 内应渲染 AppLockCover');
});

test('导入页注册并注销后台清理回调', () => {
  assert.ok(source.includes('registerCleanup'), '应注册 AppLockGate cleanup');
  assert.ok(source.includes('unregisterCleanup'), '应注销 AppLockGate cleanup');
  assert.ok(source.includes('handleLockedCleanup'), '应有锁定清理入口');
});

test('applySourceResult 返回成功/失效标记，过期结果不得改写展示', () => {
  assert.match(source, /applySourceResult\s*\([^)]*\)\s*:\s*Promise<boolean>/);
  assert.ok(source.includes('sessionToken'), '应使用代际 token');
});

test('三条解密分支共用 isStale 会话判断', () => {
  // 统一保护函数至少校验：代际 token、页面关闭、全局锁、待解密类型与密文未被替换。
  assert.ok(source.includes('isStale'), '应存在统一 isStale 判断');
  assert.ok(source.includes('this.closing'), 'isStale 应检查页面关闭');
  assert.ok(source.includes('this.appLockLocked'), 'isStale 应检查全局锁');
  assert.ok(source.includes("'ente'"), 'Ente 分支应存在');
  assert.ok(source.includes("'2fas'"), '2FAS 分支应存在');
  assert.ok(source.includes("'aegis'"), 'Aegis 分支应存在');
});

test('解密结果过期时不写入、不跳转：成功后仍有 isStale 复查', () => {
  const submitIndex = source.lastIndexOf('private async submitImportPassword');
  assert.ok(submitIndex > 0, '应存在 submitImportPassword');
  const body = source.slice(submitIndex, submitIndex + 9000);
  const decryptIndex = body.indexOf('await decrypt');
  const staleCheckIndex = body.indexOf('isStale()');
  assert.ok(decryptIndex > 0, '应调用 decrypt');
  assert.ok(staleCheckIndex > decryptIndex, '解密返回后必须再检查一次 isStale');
  assert.ok(body.includes('applySourceResult'), '成功路径应走 applySourceResult');
});

test('系统选择器/扫码流程登记为系统流程，避免回调内重复认证', () => {
  for (const flow of ['chooseFile', 'scanGooglePage', 'scanGoogleFromAlbum']) {
    const start = source.indexOf(flow);
    assert.ok(start > 0, `应存在 ${flow}`);
    const window = source.slice(start, start + 2600);
    assert.ok(window.includes('beginSystemFlow'), `${flow} 应登记 beginSystemFlow`);
    assert.ok(window.includes('endSystemFlow'), `${flow} 应结束 endSystemFlow`);
  }
});
