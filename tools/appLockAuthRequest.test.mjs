import { t as translate } from '../app/entry/src/main/ets/lib/localeText.ts';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';
import { createPage } from './pageCoordinator.mjs';

const path = '../app/entry/src/main/ets/lib/applock.ets';
const source = readFileSync(new URL(path, import.meta.url), 'utf8').replace(/^import .+;\r?$/gm, '');
const load = new Function('t', 'userAuth', 'cryptoFramework', 'hilog', 'canIUse',
  stripTypeScriptTypes(source.replace(/^export /gm, '')) + '\nreturn { authenticateWithFeedback };');

function mock(available, result = 12500000, startError) {
  const calls = [];
  const api = {
    UserAuthType: { PIN: 1, FINGERPRINT: 2, FACE: 4 },
    AuthTrustLevel: { ATL3: 30000 },
    UserAuthResultCode: { SUCCESS: 12500000, CANCELED: 12500003 },
    getAvailableStatus(type, trust) {
      assert.equal(trust, 30000);
      if (!available.includes(type)) throw Error('unavailable');
    },
    getUserAuthInstance(authParam, widgetParam) {
      calls.push({ authParam, widgetParam });
      let callback;
      return {
        on(_, value) { callback = value; },
        start() {
          if (startError) throw { code: startError };
          callback.onResult({ result });
        },
      };
    },
  };
  const crypto = { createRandom: () => ({ generateRandomSync: (len) => ({ data: new Uint8Array(len) }) }) };
  return { ...load(translate, api, crypto, { warn() {} }, () => true), calls };
}

test('仅使用已录入且受支持的认证方式，保留系统口令，不设置自定义导航键或复用结果', async () => {
  for (const [input, expected] of [
    [[1], [1]], [[1, 2], [1, 2]], [[1, 2, 4], [1, 2, 4]], [[4], [4]], [[2, 4], [2]],
  ]) {
    const app = mock(input);
    assert.equal((await app.authenticateWithFeedback('开启 TauthH 应用锁')).ok, true);
    assert.deepEqual(app.calls[0].authParam.authType, expected);
    assert.equal(app.calls[0].authParam.challenge.length, 32);
    assert.equal(app.calls[0].authParam.reuseUnlockResult, undefined);
    assert.deepEqual(app.calls[0].widgetParam, { title: '开启 TauthH 应用锁' });
  }
});

test('认证缺失、用户取消或系统拒绝启动时不会开启应用锁，且有对应的反馈', async () => {
  const missing = mock([]);
  assert.match((await missing.authenticateWithFeedback('开启应用锁')).feedback, /无可用/);
  assert.equal(missing.calls.length, 0);

  const cancel = await mock([1], 12500003).authenticateWithFeedback('开启应用锁');
  assert.equal(cancel.ok, false);
  assert.match(cancel.feedback, /取消/);

  const invalid = await mock([1], 12500000, 401).authenticateWithFeedback('开启应用锁');
  assert.equal(invalid.ok, false);
  assert.match(invalid.feedback, /401/);
});

test('系统控件一直没有结果时，超时会取消认证并注销回调，迟到的成功不算数', async (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const events = [];
  let callback;
  const api = {
    UserAuthType: { PIN: 1, FINGERPRINT: 2, FACE: 4 },
    AuthTrustLevel: { ATL3: 30000 },
    UserAuthResultCode: { SUCCESS: 12500000, CANCELED: 12500003 },
    getAvailableStatus() {},
    getUserAuthInstance: () => ({
      on(_, value) { callback = value; },
      off(type) { events.push('off:' + type); },
      start() { events.push('start'); },
      cancel() { events.push('cancel'); },
    }),
  };
  const crypto = { createRandom: () => ({ generateRandomSync: (len) => ({ data: new Uint8Array(len) }) }) };
  const pending = load(translate, api, crypto, { warn() {} }, () => true).authenticateWithFeedback('解锁');
  t.mock.timers.tick(120000);
  callback.onResult({ result: 12500000 });
  const outcome = await pending;
  assert.equal(outcome.ok, false);
  assert.match(outcome.feedback, /超时/);
  assert.deepEqual(events, ['start', 'off:result', 'cancel']);
});

function settingsPage(outcome, interrupted = false) {
  const calls = [];
  let generation = 1;
  const page = createPage('Settings', ['toggleAppLock'], {
    authenticateWithFeedback: async (reason) => { calls.push('auth:' + reason); if (interrupted) generation++; return outcome; },
    setAppLockEnabled: async (_, enabled) => { calls.push('save:' + enabled); },
    AppLockGate: { get: () => ({ unlockedGeneration: () => generation, applySavedSetting: (enabled) => calls.push('gate:' + enabled), onSettingWriteUncertain() {} }) },
  }, { appLockReady: true, appLockSaving: false, closing: false, appLockEnabled: true, appLockFeedback: '', appContext: () => ({}) });
  return { page, calls };
}

test('关闭应用锁也要先通过系统验证；未通过时保持开启且不写设置', async () => {
  const refused = settingsPage({ ok: false, feedback: '已取消系统验证' });
  await refused.page.toggleAppLock(false);
  assert.equal(refused.page.appLockEnabled, true);
  assert.equal(refused.page.appLockSaving, false);
  assert.match(refused.page.appLockFeedback, /已取消系统验证；应用锁仍开启/);
  assert.deepEqual(refused.calls, ['auth:关闭 TauthH 应用锁']);

  const passed = settingsPage({ ok: true, feedback: '' });
  await passed.page.toggleAppLock(false);
  assert.equal(passed.page.appLockEnabled, false);
  assert.deepEqual(passed.calls, ['auth:关闭 TauthH 应用锁', 'save:false', 'gate:false']);
});

test('关闭应用锁期间发生安全边界，即使迟来的认证成功也不关闭应用锁', async () => {
  const stale = settingsPage({ ok: true, feedback: '' }, true);
  await stale.page.toggleAppLock(false);
  assert.equal(stale.page.appLockEnabled, true);
  assert.deepEqual(stale.calls, ['auth:关闭 TauthH 应用锁']);
});
