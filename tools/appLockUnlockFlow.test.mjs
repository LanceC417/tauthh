import { t } from '../app/entry/src/main/ets/lib/localeText.ts';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';
import { createPage } from './pageCoordinator.mjs';
import * as policy from '../app/entry/src/main/ets/lib/appLockPolicy.ts';

const read = (name) => readFileSync(new URL('../app/entry/src/main/ets/' + name, import.meta.url), 'utf8');
const source = read('lib/appLockGate.ets').replace(/^import\s+\{[^}]+\}\s+from\s+['"][^'"]+['"];\s*/gm, '').replace(/^export /gm, '');
const makeGate = new Function('t', ...Object.keys(policy),
  'AppStorage', 'isAppLockEnabled', 'isAppLockEnabledSync', 'authenticateWithFeedback', 'hilog',
  'setTimeout', 'clearTimeout',
  stripTypeScriptTypes(source) + '\nreturn new AppLockGate();');

function harness(options = {}) {
  const storage = new Map();
  const jobs = new Map();
  let count = 0;
  let resolveAuth;
  let sequence = 0;
  const gate = makeGate(t, ...Object.values(policy),
    { setOrCreate: (key, value) => storage.set(key, value) },
    async () => options.enabled !== false,
    () => {
      if (options.syncThrows) throw new Error('sync unavailable');
      return options.enabled !== false;
    },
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

test('关闭应用锁：冷启动直接解锁，后台退出/锁屏不清空页面也不弹认证', async () => {
  const h = harness({ enabled: false });
  await h.gate.install({});
  assert.equal(h.storage.get('appLockLocked'), false);
  let cleaned = 0;
  h.gate.registerCleanup(() => { cleaned++; });
  h.gate.setAuthenticationSurfaceReady(true);
  h.gate.onForeground('cold');
  await h.flush();
  assert.equal(h.launches(), 0);

  // 上滑退出：页面保持原样，不锁、不清理、不触发认证。
  h.gate.onBackground();
  h.gate.onWindowUnavailable();
  assert.equal(h.storage.get('appLockLocked'), false);
  assert.equal(cleaned, 0);
  assert.equal(h.gate.isLockedNow(), false);
  h.gate.onSecurityBoundary();
  assert.equal(h.storage.get('appLockLocked'), false);
  assert.equal(cleaned, 0);
  await h.flush();
  assert.equal(h.launches(), 0);

  // 再次打开：仍是未锁定状态，无需认证。
  h.gate.onForeground('resume');
  assert.equal(h.storage.get('appLockLocked'), false);
  assert.equal(await h.gate.requestUnlock('test'), true);
  assert.equal(h.launches(), 0);
});

test('同步读取应用锁设置失败时回退异步读取，启用时仍先遮蔽', async () => {
  const h = harness({ enabled: true, syncThrows: true });
  const installing = h.gate.install({});
  assert.equal(h.storage.get('appLockLocked'), true);
  await installing;
  assert.equal(h.storage.get('appLockLocked'), true);
  h.gate.onForeground('cold');
  h.gate.setAuthenticationSurfaceReady(true);
  await h.flush();
  assert.equal(h.launches(), 1);
});

// --- 系统流程（文件选择器 / 扫码 / 相册）期间的窗口事件 ---

async function unlockedHarness() {
  const h = harness();
  await h.gate.install({});
  h.gate.setAuthenticationSurfaceReady(true);
  h.gate.onForeground('cold');
  await h.flush();
  await h.finish(true);
  assert.equal(h.storage.get('appLockLocked'), false);
  h.cleaned = 0;
  h.gate.registerCleanup(() => { h.cleaned++; });
  return h;
}

test('选文件期间窗口失焦、切后台再返回：不上锁、不清页面、不二次认证', async () => {
  const h = await unlockedHarness();
  const token = h.gate.beginSystemFlow('选择导入文件');
  h.gate.onWindowUnavailable();
  h.gate.onBackground();
  h.gate.onWindowUnavailable();
  assert.equal(h.storage.get('appLockLocked'), false);
  assert.equal(h.cleaned, 0);
  h.gate.onForeground('picker returned');
  h.gate.endSystemFlow(token);
  await h.flush();
  assert.equal(h.storage.get('appLockLocked'), false);
  assert.equal(h.cleaned, 0);
  assert.equal(h.launches(), 1);

  // 流程结束后恢复普通规则：失焦立即上锁。
  h.gate.onWindowUnavailable();
  assert.equal(h.storage.get('appLockLocked'), true);
  assert.equal(h.cleaned, 1);
});

test('选文件期间熄屏仍是安全边界：立即上锁并清理', async () => {
  const h = await unlockedHarness();
  const token = h.gate.beginSystemFlow('选择导入文件');
  h.gate.onSecurityBoundary();
  assert.equal(h.storage.get('appLockLocked'), true);
  assert.equal(h.cleaned, 1);
  h.gate.endSystemFlow(token);
  assert.equal(h.storage.get('appLockLocked'), true);
});

test('系统流程超过时限后不再豁免：失焦上锁，回前台上锁并清理', async (t) => {
  t.mock.timers.enable({ apis: ['Date'], now: 1_000_000 });
  const lateBlur = await unlockedHarness();
  lateBlur.gate.beginSystemFlow('选择导入文件');
  t.mock.timers.tick(policy.SYSTEM_FLOW_MAX_MS + 1);
  lateBlur.gate.onWindowUnavailable();
  assert.equal(lateBlur.storage.get('appLockLocked'), true);
  assert.equal(lateBlur.cleaned, 1);

  const lateReturn = await unlockedHarness();
  lateReturn.gate.beginSystemFlow('选择导入文件');
  lateReturn.gate.onBackground();
  assert.equal(lateReturn.cleaned, 0);
  t.mock.timers.tick(policy.SYSTEM_FLOW_MAX_MS + 1);
  lateReturn.gate.onForeground('late return');
  assert.equal(lateReturn.storage.get('appLockLocked'), true);
  assert.equal(lateReturn.cleaned, 1);
});

test('系统流程在后台结束：按普通后台规则上锁并清理一次', async () => {
  const h = await unlockedHarness();
  const token = h.gate.beginSystemFlow('选择导入文件');
  h.gate.onBackground();
  h.gate.endSystemFlow(token);
  assert.equal(h.storage.get('appLockLocked'), true);
  assert.equal(h.cleaned, 1);
});

test('窗口销毁走完整安全边界，不受系统流程豁免', () => {
  const ability = read('entryability/EntryAbility.ets');
  const body = ability.slice(ability.indexOf('onWindowStageDestroy(): void {'), ability.indexOf('onForeground(): void {'));
  assert.match(body, /AppLockGate\.get\(\)\.onSecurityBoundary\(\)/);
});

async function screenOn(isScreenLocked) {
  const events = [];
  let notify;
  const Support = { COMMON_EVENT_SCREEN_OFF: 'off', COMMON_EVENT_SCREEN_LOCKED: 'locked',
    COMMON_EVENT_SCREEN_UNLOCKED: 'unlocked', COMMON_EVENT_SCREEN_ON: 'on' };
  const ability = createPage('../entryability/EntryAbility', ['watchScreenLock', 'finishScreenUnlock'], {
    commonEventManager: { Support, createSubscriber: async () => ({}), subscribe: (_, listener) => { notify = listener; } },
    screenLock: { isScreenLocked },
    AppLockGate: { get: () => ({ onSecurityBoundary: () => events.push('boundary'), onForeground: () => events.push('auth') }) },
    hilog: { warn() {} }, DOMAIN: 0,
  }, { destroyed: false, screenEventGeneration: 0, screenLocked: false, foreground: true, screenEvents: null,
    updateWindowReady() {} });
  ability.watchScreenLock();
  await new Promise(setImmediate);
  notify(undefined, { event: 'on' });
  await new Promise(setImmediate);
  return { ability, events };
}

test('亮屏后查不到锁屏状态时不会卡在遮蔽页：仍视为安全边界，并重新请求验证', async () => {
  const failed = await screenOn(async () => { throw new Error('unavailable'); });
  assert.equal(failed.ability.screenLocked, false);
  assert.deepEqual(failed.events, ['boundary', 'auth']);

  const locked = await screenOn(async () => true);
  assert.equal(locked.ability.screenLocked, true);
  assert.deepEqual(locked.events, ['boundary']);
});


test('系统流程超时后直接再次进入后台或收到迟来的结束回调，不能保留旧解锁会话', async (t) => {
  t.mock.timers.enable({ apis: ['Date'], now: 1_000_000 });
  const h = await unlockedHarness();
  const tok = h.gate.beginSystemFlow('选择导入文件');
  t.mock.timers.tick(policy.SYSTEM_FLOW_MAX_MS + 1);
  h.gate.onBackground();
  assert.equal(h.gate.isLockedNow(), true);
  assert.equal(h.gate.unlockedGeneration(), -1);
  h.gate.endSystemFlow(tok);
  assert.equal(h.gate.isLockedNow(), true);
  const h2 = await unlockedHarness();
  const tok2 = h2.gate.beginSystemFlow('选择导入文件');
  t.mock.timers.tick(policy.SYSTEM_FLOW_MAX_MS + 1);
  h2.gate.endSystemFlow(tok2);
  assert.equal(h2.gate.isLockedNow(), true);
});
