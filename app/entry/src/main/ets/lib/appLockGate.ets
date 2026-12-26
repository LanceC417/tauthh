/**
 * 全局应用锁门控（单例）。
 *
 * 职责：
 * - 持有 AppLockState（纯逻辑见 lib/appLockPolicy.ts），并把锁定/阶段/认证中状态同步到 AppStorage，
 *   供全局 AppLockCover 遮蔽层与各页面 @StorageProp 使用；
 * - 统一发起系统认证（复用 lib/applock.ets 的 authenticate），单飞复用、失败/取消保持锁定；
 * - 管理后台清理回调：进入后台时先同步执行各页面注册的清理（暂停定时代码、清空选择态等），再锁定；
 * - 管理系统流程窗口（相机 / 文件选择器 / 系统认证弹窗等会顶起后台的流程）：
 *   窗口内回到前台不重复认证、不把刚解锁的界面锁回去。
 *
 * 页面接线约定（lead 已在 Settings/Import 接入）：
 * - Settings/Import/Index 等页面在 aboutToAppear 里 registerCleanup、aboutToDisappear 里 unregisterCleanup；
 * - 页面自行在根节点放 AppLockCover()，由 AppStorage 'appLockLocked' 驱动遮蔽。
 */
import { t } from './localeText';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppAuthOutcome, authenticateWithFeedback } from './applock';
import { isAppLockEnabled, isAppLockEnabledSync } from './settings';
import {
  AppLockEvent,
  AppLockState,
  INITIAL_APP_LOCK_STATE,
  isLocked,
  isSystemFlowActive,
  reduceAppLock,
  shouldAuthenticateOnForeground
} from './appLockPolicy';

const DOMAIN: number = 0x0000;
const TAG: string = 'appLockGate';

/** AppStorage 键：是否处于锁定/遮蔽状态（true 时全局遮蔽）。 */
const STORAGE_LOCKED: string = 'appLockLocked';
/** AppStorage 键：当前阶段（'locked' | 'unlocked' | 'authenticating'）。 */
const STORAGE_PHASE: string = 'appLockPhase';
/** AppStorage 键：系统认证是否进行中（用于禁用解锁按钮、显示“正在验证”）。 */
const STORAGE_AUTH_IN_FLIGHT: string = 'appLockAuthInFlight';

const UNLOCK_REASON: string = '解锁 TauthH';
const AUTH_SYSTEM_FLOW_REASON: string = '身份认证';

let gateInstance: AppLockGate | null = null;

function eventInitialize(enabled: boolean): AppLockEvent {
  const event: AppLockEvent = { type: 'initialize', enabled: enabled };
  return event;
}

function eventBackground(): AppLockEvent {
  const event: AppLockEvent = { type: 'background' };
  return event;
}

function eventForeground(enabled: boolean, now: number): AppLockEvent {
  const event: AppLockEvent = { type: 'foreground', enabled: enabled, now: now };
  return event;
}

function eventAuthStart(): AppLockEvent {
  const event: AppLockEvent = { type: 'auth-start' };
  return event;
}

function eventAuthSuccess(generation: number): AppLockEvent {
  const event: AppLockEvent = { type: 'auth-success', generation: generation };
  return event;
}

function eventAuthFailure(): AppLockEvent {
  const event: AppLockEvent = { type: 'auth-failure' };
  return event;
}

function eventLockSettingChanged(enabled: boolean): AppLockEvent {
  const event: AppLockEvent = { type: 'lock-setting-changed', enabled: enabled };
  return event;
}

function eventVerifiedEnable(): AppLockEvent {
  const event: AppLockEvent = { type: 'verified-enable' };
  return event;
}

function eventSystemFlowBegin(now: number): AppLockEvent {
  const event: AppLockEvent = { type: 'system-flow-begin', now: now };
  return event;
}

function eventSystemFlowEnd(now: number): AppLockEvent {
  const event: AppLockEvent = { type: 'system-flow-end', now: now };
  return event;
}

export class AppLockGate {
  static get(): AppLockGate {
    if (gateInstance === null) {
      gateInstance = new AppLockGate();
    }
    return gateInstance;
  }

  private state: AppLockState = INITIAL_APP_LOCK_STATE;
  private context: common.UIAbilityContext | null = null;
  private installed: boolean = false;
  private installing: Promise<void> | null = null;
  private foreground: boolean = false;
  private authSurfaceReady: boolean = false;
  private autoPromptArmed: boolean = true;
  private autoPromptTimer: number = -1;
  private feedback: string = '';
  private authPromise: Promise<boolean> | null = null;
  /** 系统认证成功但应用仍在后台时挂起的结果，等回到前台再落地。 */
  private pendingSuccessGeneration: number = -1;
  private pendingSuccessToken: number = -1;
  private cleanups: Map<number, () => void> = new Map<number, () => void>();
  private nextCleanupId: number = 1;
  private systemFlowTokens: number[] = [];
  private nextSystemFlowToken: number = 1;

  constructor() {
    this.syncStorage();
  }

  // ---------------------------------------------------------------------------
  // 安装 / 生命周期
  // ---------------------------------------------------------------------------

  /**
   * 安装门控：读取应用锁设置并初始化状态。每次 Ability 冷建都重新遮蔽后读取。
   * 读取设置失败时按“已启用”保守处理，避免锁失效。
   */
  install(context: common.UIAbilityContext): Promise<void> {
    this.context = context;
    if (this.installing !== null) {
      return this.installing;
    }
    this.installed = false;
    this.authSurfaceReady = false;
    this.rearmAutoPrompt();
    this.foreground = false;
    this.runCleanups();
    this.pendingSuccessGeneration = -1;
    this.pendingSuccessToken = -1;
    this.systemFlowTokens = [];
    let enabled: boolean | null = null;
    try {
      enabled = isAppLockEnabledSync(context);
    } catch (err) {
      enabled = null;
    }
    if (enabled !== null) {
      // 设置已知：关闭时首帧直接是正常页面；开启时仍从遮蔽态开始。
      this.apply(eventInitialize(enabled));
      hilog.info(DOMAIN, TAG, 'startup preference enabled=%{public}s', String(enabled));
      if (this.foreground) {
        this.applyForeground();
      }
      this.installed = true;
      this.installing = null;
      this.scheduleAutoPrompt();
      return Promise.resolve();
    }
    this.apply(eventInitialize(true));
    this.installing = this.doInstall();
    return this.installing;
  }

  private async doInstall(): Promise<void> {
    try {
      let enabled: boolean = true;
      const context: common.UIAbilityContext | null = this.context;
      if (context !== null) {
        try {
          enabled = await isAppLockEnabled(context);
        } catch (err) {
          enabled = true;
          hilog.warn(DOMAIN, TAG, 'read app lock setting failed: %{public}s', JSON.stringify(err));
        }
      }
      this.apply(eventInitialize(enabled));
      hilog.info(DOMAIN, TAG, 'startup preference enabled=%{public}s', String(enabled));
      if (this.foreground) {
        this.applyForeground();
      }
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'install failed: %{public}s', JSON.stringify(err));
    } finally {
      this.installed = true;
      this.installing = null;
      this.scheduleAutoPrompt();
    }
  }

  /** 前台且遮蔽页已就绪时自动发起一次，取消后保留手动重试。 */
  onForeground(_reason: string): void {
    this.foreground = true;
    if (!this.installed) return;
    this.applyForeground();
  }

  private applyForeground(): void {
    if (this.state.enabled && this.state.systemFlowDepth > 0 && !isSystemFlowActive(this.state, Date.now())) {
      this.onSecurityBoundary();
    }
    this.applyAndCleanIfLocked(eventForeground(this.state.enabled, Date.now()));
    // 仅接受用户点过解锁后、系统认证回调确认的在途结果。
    this.finishPendingAuthFlow();
    this.scheduleAutoPrompt();
  }

  setAuthenticationSurfaceReady(ready: boolean): void {
    this.authSurfaceReady = ready;
    if (ready) {
      this.scheduleAutoPrompt();
    } else {
      this.cancelAutoPrompt();
    }
  }

  private canAutoPrompt(): boolean {
    return this.installed && this.foreground && this.authSurfaceReady && this.autoPromptArmed &&
      this.authPromise === null && this.pendingSuccessGeneration < 0 &&
      shouldAuthenticateOnForeground(this.state, Date.now());
  }

  private scheduleAutoPrompt(): void {
    if (!this.canAutoPrompt() || this.autoPromptTimer >= 0) return;
    this.autoPromptTimer = setTimeout((): void => {
      this.autoPromptTimer = -1;
      if (!this.canAutoPrompt()) return;
      this.requestUnlock(t(UNLOCK_REASON)).catch((): void => {});
    }, 200);
  }

  private cancelAutoPrompt(): void {
    if (this.autoPromptTimer < 0) return;
    clearTimeout(this.autoPromptTimer);
    this.autoPromptTimer = -1;
  }

  private rearmAutoPrompt(): void {
    this.cancelAutoPrompt();
    this.autoPromptArmed = true;
    this.feedback = '';
  }

  /**
   * 窗口离开可交互状态时先锁。两种情况除外：
   * - 应用内认证的系统浮层，不打断已遮蔽的认证；
   * - 未超时的系统流程（文件选择器、扫码、相册），窗口必然失焦，此时上锁会丢掉用户选好的结果。
   * 熄屏、锁屏和窗口销毁不走这里，直接走 onSecurityBoundary()，始终上锁。
   */
  onWindowUnavailable(): void {
    if (!this.state.enabled || this.state.phase === 'authenticating' ||
      isSystemFlowActive(this.state, Date.now())) {
      return;
    }
    this.onSecurityBoundary();
  }

  /** 落地“认证成功但当时在后台”的挂起结果。 */
  private finishPendingAuthFlow(): void {
    if (this.pendingSuccessGeneration < 0) {
      return;
    }
    const generation: number = this.pendingSuccessGeneration;
    const token: number = this.pendingSuccessToken;
    this.pendingSuccessGeneration = -1;
    this.pendingSuccessToken = -1;
    this.apply(eventAuthSuccess(generation));
    if (token >= 0) {
      this.endSystemFlow(token);
    }
  }

  /**
   * 进入后台：启用应用锁时先同步清理页面再锁定；未启用时保持原页面与数据不变。
   * 系统流程窗口内不锁定，也就不清理；之后若因超时或流程在后台结束而上锁，由 applyAndCleanIfLocked 补清理。
   */
  onBackground(): void {
    this.foreground = false;
    this.cancelAutoPrompt();
    if (this.state.systemFlowDepth === 0 && this.authPromise === null) this.rearmAutoPrompt();
    if (!this.state.enabled) {
      this.apply(eventBackground());
      return;
    }
    if (this.state.systemFlowDepth > 0 && !isSystemFlowActive(this.state, Date.now())) {
      this.onSecurityBoundary();
      return;
    }
    if (!isSystemFlowActive(this.state, Date.now())) {
      this.runCleanups();
    }
    this.apply(eventBackground());
  }

  /** 系统锁屏和 Ability 销毁是独立的安全边界，不能沿用选择器的临时会话；未启用时不做处理。 */
  onSecurityBoundary(): void {
    this.rearmAutoPrompt();
    if (!this.state.enabled) {
      return;
    }
    this.runCleanups();
    this.pendingSuccessGeneration = -1;
    this.pendingSuccessToken = -1;
    this.systemFlowTokens = [];
    this.apply(eventInitialize(this.state.enabled));
    hilog.info(DOMAIN, TAG, 'security boundary enabled=%{public}s', String(this.state.enabled));
  }

  private runCleanups(): void {
    const handlers: (() => void)[] = [];
    this.cleanups.forEach((handler: () => void): void => {
      handlers.push(handler);
    });
    for (let i = 0; i < handlers.length; i++) {
      try {
        handlers[i]();
      } catch (err) {
        // 单个页面清理失败不能影响其它回调，更不能影响锁定。
        hilog.warn(DOMAIN, TAG, 'cleanup handler failed: %{public}s', JSON.stringify(err));
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 解锁 / 设置刷新
  // ---------------------------------------------------------------------------

  /**
   * 请求解锁：已解锁直接 true；未启用应用锁立即 true；认证不可用返回 false（保持遮蔽）；
   * 系统认证成功 true，失败/取消 false。进行中的认证单飞复用。
   */
  requestUnlock(reason: string): Promise<boolean> {
    return this.doRequestUnlock(reason);
  }

  private async doRequestUnlock(reason: string): Promise<boolean> {
    if (!isLocked(this.state)) {
      return true;
    }
    if (this.authPromise !== null) {
      return this.authPromise;
    }
    if (this.installing !== null) {
      try {
        await this.installing;
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'wait install failed: %{public}s', JSON.stringify(err));
      }
    }
    if (!isLocked(this.state)) {
      return true;
    }
    if (this.authPromise !== null) {
      return this.authPromise;
    }
    if (this.pendingSuccessGeneration >= 0) {
      // 上一次认证已成功，但当时应用在后台；等回到前台落地，避免重复认证。
      return false;
    }
    if (!this.installed) {
      // 设置尚未初始化：保持遮蔽，避免绕过应用锁。
      return false;
    }
    if (!this.state.enabled) {
      // 未启用应用锁：直接放行。
      this.apply(eventLockSettingChanged(false));
      return true;
    }
    this.cancelAutoPrompt();
    this.autoPromptArmed = false;
    this.feedback = '';
    const promise: Promise<boolean> = this.runUnlock(reason);
    this.authPromise = promise;
    return promise;
  }

  private async runUnlock(reason: string): Promise<boolean> {
    try {
      this.apply(eventAuthStart());
      const generation: number = this.state.generation;
      const token: number = this.beginSystemFlow(t(AUTH_SYSTEM_FLOW_REASON));
      let outcome: AppAuthOutcome = { ok: false, feedback: t('无法打开系统验证，请重试') };
      try {
        outcome = await authenticateWithFeedback(reason);
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'could not start unlock authentication');
      }
      if (generation !== this.state.generation) {
        this.endSystemFlow(token);
        return false;
      }
      if (outcome.ok && this.state.backgrounded && this.state.systemFlowDepth > 0) {
        // 系统认证弹窗把应用顶到了后台：先挂起成功结果，回到前台时再落地并结束流程，
        // 避免“解锁 → 流程结束因仍在后台立刻重新锁定 → 回到前台又弹一次认证”的循环。
        this.pendingSuccessGeneration = generation;
        this.pendingSuccessToken = token;
        return false;
      }
      if (outcome.ok) {
        this.apply(eventAuthSuccess(generation));
      } else {
        this.feedback = outcome.feedback;
        this.apply(eventAuthFailure());
      }
      this.endSystemFlow(token);
      if (this.state.phase === 'authenticating') {
        // 兜底：认证结果没有落地（例如 generation 已过期）时不要卡在 authenticating。
        this.apply(eventAuthFailure());
      }
      return !isLocked(this.state);
    } finally {
      this.authPromise = null;
      this.scheduleAutoPrompt();
    }
  }

  /** 仅设置页完成认证（启用时）且持久化成功后调用；不进行第二次异步读取。 */
  applySavedSetting(enabled: boolean): void {
    if (!enabled) {
      this.apply(eventLockSettingChanged(false));
    } else if (this.foreground && !this.state.backgrounded && !isLocked(this.state)) {
      this.apply(eventVerifiedEnable());
    } else {
      // 在真实后台或安全边界之后完成写入，绝不把旧认证当成新会话的授权。
      this.apply(eventLockSettingChanged(true));
    }
    hilog.info(DOMAIN, TAG, 'committed preference enabled=%{public}s', String(enabled));
  }

  /** 写入结果不确定时保守锁定；不得根据猜测把会话标记为已解锁。 */
  onSettingWriteUncertain(): void {
    this.runCleanups();
    this.apply(eventLockSettingChanged(true));
  }

  /** 当前是否处于锁定/遮蔽状态。 */
  isLockedNow(): boolean {
    return isLocked(this.state);
  }

  /** 仅代表当前已解锁会话；锁定、重新认证或改变设置后，旧确认框失效。 */
  unlockedGeneration(): number {
    return isLocked(this.state) ? -1 : this.state.generation;
  }

  // ---------------------------------------------------------------------------
  // 后台清理回调注册
  // ---------------------------------------------------------------------------

  /** 注册进入后台时的同步清理回调（停定时器、退出选择态等），返回注销 id。 */
  registerCleanup(handler: () => void): number {
    const id: number = this.nextCleanupId;
    this.nextCleanupId = this.nextCleanupId + 1;
    this.cleanups.set(id, handler);
    return id;
  }

  unregisterCleanup(id: number): void {
    this.cleanups.delete(id);
  }

  // ---------------------------------------------------------------------------
  // 系统流程窗口
  // ---------------------------------------------------------------------------

  /**
   * 声明进入一个系统流程（相机 / 文件选择器 / 扫码 / 系统认证弹窗等）。
   * 返回的 token 必须传给 endSystemFlow。
   */
  beginSystemFlow(reason: string): number {
    const token: number = this.nextSystemFlowToken;
    this.nextSystemFlowToken = this.nextSystemFlowToken + 1;
    this.systemFlowTokens.push(token);
    this.apply(eventSystemFlowBegin(Date.now()));
    hilog.debug(DOMAIN, TAG, 'system flow begin: %{public}s', reason);
    return token;
  }

  /** 结束系统流程；只有合法 token 才会生效，重复调用 / 非法 token 直接忽略。 */
  endSystemFlow(token: number): void {
    const index: number = this.systemFlowTokens.indexOf(token);
    if (index < 0) {
      return;
    }
    if (this.state.enabled && !isSystemFlowActive(this.state, Date.now())) {
      this.onSecurityBoundary();
      return;
    }
    this.systemFlowTokens.splice(index, 1);
    this.applyAndCleanIfLocked(eventSystemFlowEnd(Date.now()));
  }

  // ---------------------------------------------------------------------------
  // 内部
  // ---------------------------------------------------------------------------

  private apply(event: AppLockEvent): void {
    this.state = reduceAppLock(this.state, event);
    this.syncStorage();
  }

  /** 事件把已解锁会话变为锁定时，同步清理各页面；原本就锁着的不重复清理。 */
  private applyAndCleanIfLocked(event: AppLockEvent): void {
    const wasLocked: boolean = isLocked(this.state);
    this.apply(event);
    if (!wasLocked && isLocked(this.state)) {
      this.runCleanups();
    }
  }

  private syncStorage(): void {
    AppStorage.setOrCreate<string>('appLockFeedback', this.feedback);
    AppStorage.setOrCreate<boolean>(STORAGE_LOCKED, isLocked(this.state));
    AppStorage.setOrCreate<string>(STORAGE_PHASE, this.state.phase);
    AppStorage.setOrCreate<boolean>(STORAGE_AUTH_IN_FLIGHT, this.state.phase === 'authenticating');
  }
}
