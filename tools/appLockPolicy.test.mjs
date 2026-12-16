// 应用锁状态机纯逻辑测试（Node 原生类型剥离直接 import .ts）
// 运行：node --test tools/appLockPolicy.test.mjs
import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  INITIAL_APP_LOCK_STATE,
  SYSTEM_FLOW_MAX_MS,
  isLocked,
  reduceAppLock,
  shouldAuthenticateOnForeground
} from '../app/entry/src/main/ets/lib/appLockPolicy.ts';

function reduce(state, events) {
  return events.reduce((next, event) => reduceAppLock(next, event), state);
}

function initialize(enabled) {
  return reduceAppLock(INITIAL_APP_LOCK_STATE, { type: 'initialize', enabled });
}

// 初始化(启用) -> 发起认证 -> 成功解锁
function unlockedState() {
  const initialized = initialize(true);
  const authenticating = reduceAppLock(initialized, { type: 'auth-start' });
  return reduceAppLock(authenticating, { type: 'auth-success', generation: authenticating.generation });
}

test('initialize：开启应用锁从锁定开始，关闭应用锁直接解锁', () => {
  const enabled = initialize(true);
  assert.equal(enabled.enabled, true);
  assert.equal(enabled.phase, 'locked');
  assert.equal(isLocked(enabled), true);

  const disabled = initialize(false);
  assert.equal(disabled.enabled, false);
  assert.equal(disabled.phase, 'unlocked');
  assert.equal(isLocked(disabled), false);
});

test('初始状态默认锁定（安装完成前不会短暂露出内容）', () => {
  assert.equal(isLocked(INITIAL_APP_LOCK_STATE), true);
  assert.equal(shouldAuthenticateOnForeground(INITIAL_APP_LOCK_STATE, 0), false);
});

test('关闭应用锁：进入后台、系统流程结束都不锁定，回到前台保持解锁', () => {
  const disabled = initialize(false);
  const background = reduceAppLock(disabled, { type: 'background' });
  assert.equal(background.enabled, false);
  assert.equal(background.phase, 'unlocked');
  assert.equal(isLocked(background), false);
  assert.equal(background.backgrounded, true);
  assert.equal(background.generation, disabled.generation);

  const foreground = reduceAppLock(background, { type: 'foreground', enabled: false, now: 1000 });
  assert.equal(foreground.phase, 'unlocked');
  assert.equal(foreground.backgrounded, false);
  assert.equal(shouldAuthenticateOnForeground(foreground, 1000), false);

  const flowEnded = reduce(
    disabled,
    [
      { type: 'system-flow-begin', now: 1000 },
      { type: 'background' },
      { type: 'system-flow-end', now: 1100 }
    ]
  );
  assert.equal(flowEnded.phase, 'unlocked');
  assert.equal(isLocked(flowEnded), false);
});

test('后台必锁：解锁后进入后台立即锁定并作废在途认证', () => {
  const unlocked = unlockedState();
  assert.equal(unlocked.phase, 'unlocked');

  const background = reduceAppLock(unlocked, { type: 'background' });
  assert.equal(background.phase, 'locked');
  assert.equal(isLocked(background), true);
  assert.equal(background.backgrounded, true);
  assert.ok(background.generation > unlocked.generation);
});

test('后台回来必须重新认证：1ms / 59s 后都不会自动解锁', () => {
  const unlocked = unlockedState();
  const background = reduceAppLock(unlocked, { type: 'background' });
  for (const delay of [1, 59000]) {
    const foreground = reduceAppLock(background, { type: 'foreground', enabled: true, now: 100000 + delay });
    assert.equal(foreground.phase, 'locked', 'delay=' + delay);
    assert.equal(isLocked(foreground), true, 'delay=' + delay);
    assert.equal(shouldAuthenticateOnForeground(foreground, 100000 + delay), true, 'delay=' + delay);
  }
});

test('认证失败 / 取消后保持锁定，且旧 generation 不会再被误用', () => {
  const initialized = initialize(true);
  const started = reduceAppLock(initialized, { type: 'auth-start' });
  const gen = started.generation;
  assert.equal(started.phase, 'authenticating');

  const failed = reduceAppLock(started, { type: 'auth-failure' });
  assert.equal(failed.phase, 'locked');
  assert.equal(isLocked(failed), true);
  assert.equal(failed.generation, gen + 1);

  const canceled = reduceAppLock(started, { type: 'auth-cancel' });
  assert.equal(canceled.phase, 'locked');
  assert.equal(canceled.generation, gen + 1);

  // 过期成功结果（旧 generation）不得解锁。
  const staleSuccess = reduceAppLock(failed, { type: 'auth-success', generation: gen });
  assert.equal(staleSuccess.phase, 'locked');
  assert.equal(isLocked(staleSuccess), true);
});

test('认证进行中回到前台不重复认证，成功后解锁', () => {
  const initialized = initialize(true);
  const started = reduceAppLock(initialized, { type: 'auth-start' });
  const gen = started.generation;

  const foreground = reduceAppLock(started, { type: 'foreground', enabled: true, now: 1000 });
  assert.equal(foreground.phase, 'authenticating');
  assert.equal(foreground.generation, gen);
  assert.equal(shouldAuthenticateOnForeground(foreground, 1000), false);

  const success = reduceAppLock(foreground, { type: 'auth-success', generation: gen });
  assert.equal(success.phase, 'unlocked');
  assert.equal(isLocked(success), false);
});

test('系统流程窗口：begin -> background -> foreground 不重复认证且保持解锁', () => {
  const unlocked = unlockedState();
  const gen = unlocked.generation;

  const begun = reduceAppLock(unlocked, { type: 'system-flow-begin', now: 1000 });
  assert.equal(begun.systemFlowDepth, 1);
  assert.equal(begun.phaseBeforeSystemFlow, 'unlocked');

  const background = reduceAppLock(begun, { type: 'background' });
  assert.equal(background.phase, 'unlocked', '系统流程窗口内后台不得强制锁定');
  assert.equal(background.backgrounded, true);
  assert.equal(background.generation, gen);

  const foreground = reduceAppLock(background, { type: 'foreground', enabled: true, now: 1500 });
  assert.equal(foreground.phase, 'unlocked');
  assert.equal(foreground.backgrounded, false);
  assert.equal(foreground.generation, gen);
  assert.equal(shouldAuthenticateOnForeground(foreground, 1500), false);

  const ended = reduceAppLock(foreground, { type: 'system-flow-end', now: 1600 });
  assert.equal(ended.systemFlowDepth, 0);
  assert.equal(ended.phase, 'unlocked');
  assert.equal(shouldAuthenticateOnForeground(ended, 1600), false);
});

test('系统流程窗口：嵌套流程只记录最外层开始时间，逐层退出才生效', () => {
  const unlocked = unlockedState();
  const first = reduceAppLock(unlocked, { type: 'system-flow-begin', now: 1000 });
  const second = reduceAppLock(first, { type: 'system-flow-begin', now: 5000 });
  assert.equal(second.systemFlowDepth, 2);
  assert.equal(second.systemFlowStartedAt, 1000);

  const background = reduceAppLock(second, { type: 'background' });
  const foreground = reduceAppLock(background, { type: 'foreground', enabled: true, now: 2000 });
  assert.equal(foreground.phase, 'unlocked');

  const oneLeft = reduceAppLock(foreground, { type: 'system-flow-end', now: 2100 });
  assert.equal(oneLeft.systemFlowDepth, 1);
  assert.equal(oneLeft.phase, 'unlocked');

  const allLeft = reduceAppLock(oneLeft, { type: 'system-flow-end', now: 2200 });
  assert.equal(allLeft.systemFlowDepth, 0);
  assert.equal(allLeft.phase, 'unlocked');
});

test('系统流程窗口超过 120s：回到前台必须重新认证', () => {
  const unlocked = unlockedState();
  const begun = reduceAppLock(unlocked, { type: 'system-flow-begin', now: 1000 });
  const background = reduceAppLock(begun, { type: 'background' });

  // 边界：正好 120000ms 仍算窗口内。
  const boundary = reduceAppLock(background, { type: 'foreground', enabled: true, now: 1000 + SYSTEM_FLOW_MAX_MS });
  assert.equal(boundary.phase, 'unlocked');
  assert.equal(shouldAuthenticateOnForeground(boundary, 1000 + SYSTEM_FLOW_MAX_MS), false);

  const expired = reduceAppLock(background, { type: 'foreground', enabled: true, now: 1001 + SYSTEM_FLOW_MAX_MS });
  assert.equal(expired.phase, 'locked');
  assert.equal(isLocked(expired), true);
  assert.equal(shouldAuthenticateOnForeground(expired, 1001 + SYSTEM_FLOW_MAX_MS), true);
});

test('系统流程结束时若已回到前台则保持解锁；若仍在后台则锁定', () => {
  const unlocked = unlockedState();

  const foregroundEnd = reduce(
    unlocked,
    [
      { type: 'system-flow-begin', now: 1000 },
      { type: 'background' },
      { type: 'foreground', enabled: true, now: 1200 },
      { type: 'system-flow-end', now: 1300 }
    ]
  );
  assert.equal(foregroundEnd.phase, 'unlocked');

  const backgroundEnd = reduce(
    unlocked,
    [
      { type: 'system-flow-begin', now: 1000 },
      { type: 'background' },
      { type: 'system-flow-end', now: 1100 }
    ]
  );
  assert.equal(backgroundEnd.phase, 'locked');
  assert.equal(isLocked(backgroundEnd), true);
});

test('navigation 是 no-op：同一状态引用、不推进 generation', () => {
  const unlocked = unlockedState();
  const after = reduceAppLock(unlocked, { type: 'navigation' });
  assert.equal(after, unlocked);
  assert.equal(after.generation, unlocked.generation);
  assert.equal(after.phase, 'unlocked');
});

test('开关切换：关闭立即解锁，开启立即锁定', () => {
  const locked = initialize(true);
  const off = reduceAppLock(locked, { type: 'lock-setting-changed', enabled: false });
  assert.equal(off.enabled, false);
  assert.equal(off.phase, 'unlocked');
  assert.equal(isLocked(off), false);

  const on = reduceAppLock(off, { type: 'lock-setting-changed', enabled: true });
  assert.equal(on.enabled, true);
  assert.equal(on.phase, 'locked');
  assert.equal(isLocked(on), true);
});

test('设置完成认证并保存：只保留当前前台的解锁状态，下次进入前台重新锁定', () => {
  const unlocked = initialize(false);
  const refreshed = reduceAppLock(unlocked, { type: 'verified-enable' });
  assert.equal(refreshed.enabled, true);
  assert.equal(refreshed.phase, 'unlocked');
  assert.equal(isLocked(refreshed), false);

  const background = reduceAppLock(refreshed, { type: 'background' });
  assert.equal(background.phase, 'locked');
  const foreground = reduceAppLock(background, { type: 'foreground', enabled: true, now: 10 });
  assert.equal(foreground.phase, 'locked');
  assert.equal(shouldAuthenticateOnForeground(foreground, 10), true);
});

test('stale generation success 不解锁：认证期间进入后台后再成功无效', () => {
  const initialized = initialize(true);
  const started = reduceAppLock(initialized, { type: 'auth-start' });
  const gen = started.generation;
  const background = reduceAppLock(started, { type: 'background' });
  assert.equal(background.phase, 'locked');

  const staleSuccess = reduceAppLock(background, { type: 'auth-success', generation: gen });
  assert.equal(staleSuccess.phase, 'locked');
  assert.equal(isLocked(staleSuccess), true);

  // 缺少 generation 的成功事件也视为无效。
  const noGen = reduceAppLock(background, { type: 'auth-success' });
  assert.equal(noGen.phase, 'locked');
});


test('启用时若真实后台打断，保存成功不能解除遮蔽', () => {
  const backgrounded = reduceAppLock(initialize(false), { type: 'background' });
  const saved = reduceAppLock(backgrounded, { type: 'verified-enable' });
  assert.equal(saved.enabled, true);
  assert.equal(isLocked(saved), true);
  assert.equal(isLocked(reduceAppLock(saved, { type: 'foreground', enabled: true, now: 1 })), true);
});

test('同一进程重建 Ability / 锁屏唤醒：启用后重新初始化作废旧的成功回调', () => {
  const started = reduceAppLock(initialize(true), { type: 'auth-start' });
  const boundary = reduceAppLock(started, { type: 'initialize', enabled: true });
  assert.equal(isLocked(reduceAppLock(boundary, { type: 'auth-success', generation: started.generation })), true);
  assert.equal(isLocked(reduceAppLock(boundary, { type: 'auth-success', generation: boundary.generation })), true);
});
