import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';
import * as policy from '../app/entry/src/main/ets/lib/appLockPolicy.ts';

const read = (name) => readFileSync(new URL('../app/entry/src/main/ets/' + name, import.meta.url), 'utf8');
const source = read('lib/appLockGate.ets').replace(/^import\s+\{[^}]+\}\s+from\s+['"][^'"]+['"];\s*/gm, '').replace(/^export /gm, '');
const makeGate = new Function(...Object.keys(policy),
  'AppStorage', 'isAppLockEnabled', 'authenticateWithFeedback', 'hilog', 'setTimeout', 'clearTimeout',
  stripTypeScriptTypes(source) + '\nreturn new AppLockGate();');

function harness() {
  const storage = new Map();
  const jobs = new Map();
  let count = 0;
  let resolveAuth;
  let sequence = 0;
  const gate = makeGate(...Object.values(policy),
    { setOrCreate: (key, value) => storage.set(key, value) },
    async () => true,
    () => { count++; return new Promise(resolve => { resolveAuth = resolve; }); },
    { info() {}, debug() {}, warn() {}, error() {} },
    (callback) => { jobs.set(++sequence, callback); return sequence; },
    (id) => jobs.delete(id));
  return {
    gate, storage, jobs,
    launches: () => count,
    flush: async () => {
      for (const [id, run] of jobs) { jobs.delete(id); run(); }
      await Promise.resolve();
    },
    finish: async (ok, feedback = '') => {
      resolveAuth({ok, feedback});
      await Promise.resolve();
      await Promise.resolve();
    },
  };
}

test('封面拦住下层但允许自身解锁按钮接收点击', () => {
  const cover = read('components/AppLockCover.ets');
  assert.match(cover, /hitTestBehavior\(this\.appLockLocked \? HitTestMode\.Default : HitTestMode\.None\)/);
  assert.match(cover, /\.onClick\(\(\) => \{\s*this\.requestUnlock\(\)/);
});

test('冷启动只在前台且窗口就绪时自动认证一次；取消不解锁、不连弹；手动可重试', async () => {
  const h = harness();
  await h.gate.install({});
  h.gate.onForeground('cold');
  await h.flush();
  assert.equal(h.launches(), 0);
  h.gate.setAuthenticationSurfaceReady(true);
  await h.flush();
  assert.equal(h.launches(), 1);
  assert.equal(h.storage.get('appLockLocked'), true);
  h.gate.onBackground(); // 系统验证窗口切走
  await h.finish(false, '已取消系统验证');
  h.gate.onForeground('system-auth returned');
  await h.flush();
  assert.equal(h.launches(), 1);
  assert.equal(h.storage.get('appLockLocked'), true);
  assert.equal(h.storage.get('appLockFeedback'), '已取消系统验证');
  const manual = h.gate.requestUnlock('手动解锁');
  assert.equal(h.launches(), 2);
  await h.finish(true);
  assert.equal(await manual, true);
  assert.equal(h.storage.get('appLockLocked'), false);
  h.gate.onBackground();
  h.gate.onForeground('actual resume');
  await h.flush();
  assert.equal(h.launches(), 3);
});

test('系统锁屏取消未启动的自动弹窗，且不会沿用之前的成功结果', async () => {
  const h = harness();
  await h.gate.install({});
  h.gate.onForeground('cold');
  h.gate.setAuthenticationSurfaceReady(true);
  await h.flush();
  assert.equal(h.launches(), 1);
  h.gate.setAuthenticationSurfaceReady(false);
  h.gate.onSecurityBoundary();
  await h.finish(true);
  assert.equal(h.storage.get('appLockLocked'), true);
  await h.flush();
  assert.equal(h.launches(), 1);
  h.gate.setAuthenticationSurfaceReady(true);
  await h.flush();
  assert.equal(h.launches(), 2);
});
