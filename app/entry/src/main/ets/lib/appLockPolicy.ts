/**
 * 应用锁状态机（纯 TypeScript，无 @kit 依赖，可直接在 Node 中测试）。
 *
 * 设计要点：
 * - 只做状态推演，不做认证、不碰 AppStorage；所有副作用（弹认证、写 UI 状态）由 AppLockGate 负责；
 * - 不提供任何“基于时间的免验窗口”：后台回来必须重新认证（系统流程窗口除外，见下）；
 * - 系统流程（相机、文件选择器、扫码、系统认证弹窗等）窗口内：应用会先进入后台再回到前台，
 *   这段时间不得二次认证，也不得把刚解锁的界面重新锁上；
 * - generation 用于作废过期的认证结果：后台 / 重新发起认证都会推进 generation，
 *   只有与当前 generation 匹配的 auth-success 才会解锁。
 */

/** 应用锁阶段：locked=遮蔽中；authenticating=系统认证进行中；unlocked=已解锁。 */
export type AppLockPhase = 'locked' | 'unlocked' | 'authenticating';

/** 系统流程窗口上限：超过该时长仍未回到前台，则按普通后台回来处理（需要重新认证）。 */
export const SYSTEM_FLOW_MAX_MS: number = 120000;

export interface AppLockState {
  /** 是否启用了应用锁（设置项）。 */
  readonly enabled: boolean;
  readonly phase: AppLockPhase;
  /** 认证代际：后台 / 重新发起认证时递增，用于丢弃过期认证结果。 */
  readonly generation: number;
  /** 进入系统流程前的阶段；系统流程窗口内回到前台时恢复该阶段。 */
  readonly phaseBeforeSystemFlow: AppLockPhase;
  /** 当前嵌套中的系统流程数量。 */
  readonly systemFlowDepth: number;
  /** 最近一次（最外层）系统流程开始时间，毫秒时间戳。 */
  readonly systemFlowStartedAt: number;
  /** 是否已进入后台（系统流程窗口内只记录该标记，不强制锁定）。 */
  readonly backgrounded: boolean;
}

export const INITIAL_APP_LOCK_STATE: AppLockState = {
  enabled: false,
  phase: 'locked',
  generation: 0,
  phaseBeforeSystemFlow: 'locked',
  systemFlowDepth: 0,
  systemFlowStartedAt: 0,
  backgrounded: false
};

/**
 * 应用锁事件（单一接口 + 可选字段，避免 ArkTS 对“对象字面量联合类型”的限制）。
 * type 取值：
 * - initialize           { enabled }                     安装完成，读取设置初始化
 * - background           {}                              进入后台
 * - foreground           { enabled, now }                回到前台
 * - auth-start           {}                              发起系统认证（会推进 generation）
 * - auth-success         { generation }                  系统认证成功（generation 必须匹配）
 * - auth-failure         {}                              系统认证失败
 * - auth-cancel          {}                              用户取消系统认证
 * - navigation           {}                              普通页面导航（no-op）
 * - lock-setting-changed { enabled }                     用户在设置里切换应用锁开关
 * - verified-enable     {}                              当前前台会话已认证且已保存开启设置
 * - system-flow-begin    { now }                         进入系统流程（相机 / 选择器 / 系统认证弹窗…）
 * - system-flow-end      { now }                         退出系统流程
 */
export interface AppLockEvent {
  readonly type: string;
  readonly enabled?: boolean;
  readonly now?: number;
  readonly generation?: number;
}

function buildState(
  enabled: boolean,
  phase: AppLockPhase,
  generation: number,
  phaseBeforeSystemFlow: AppLockPhase,
  systemFlowDepth: number,
  systemFlowStartedAt: number,
  backgrounded: boolean
): AppLockState {
  return {
    enabled: enabled,
    phase: phase,
    generation: generation,
    phaseBeforeSystemFlow: phaseBeforeSystemFlow,
    systemFlowDepth: systemFlowDepth,
    systemFlowStartedAt: systemFlowStartedAt,
    backgrounded: backgrounded
  };
}

function eventNow(event: AppLockEvent): number {
  return event.now === undefined ? Date.now() : event.now;
}

/** 系统流程窗口是否仍然有效（有未结束的流程，且未超过上限）。 */
export function isSystemFlowActive(state: AppLockState, now: number): boolean {
  if (state.systemFlowDepth <= 0) {
    return false;
  }
  return now - state.systemFlowStartedAt <= SYSTEM_FLOW_MAX_MS;
}

function reduceForeground(state: AppLockState, enabled: boolean, now: number): AppLockState {
  if (!enabled) {
    return buildState(false, 'unlocked', state.generation, state.phaseBeforeSystemFlow,
      state.systemFlowDepth, state.systemFlowStartedAt, false);
  }
  if (isSystemFlowActive(state, now)) {
    // 系统流程窗口内回到前台：恢复进入前的阶段，且不触发认证。
    return buildState(true, state.phaseBeforeSystemFlow, state.generation, state.phaseBeforeSystemFlow,
      state.systemFlowDepth, state.systemFlowStartedAt, false);
  }
  if (state.phase === 'authenticating') {
    // 认证已经在进行中：前台不重复发起，保持 authenticating。
    return buildState(true, 'authenticating', state.generation, state.phaseBeforeSystemFlow,
      state.systemFlowDepth, state.systemFlowStartedAt, false);
  }
  // 普通后台回来：必须重新认证。
  return buildState(true, 'locked', state.generation, state.phaseBeforeSystemFlow,
    state.systemFlowDepth, state.systemFlowStartedAt, false);
}

/** 状态迁移：纯函数，输入旧状态与事件，返回新状态（不修改入参）。 */
export function reduceAppLock(state: AppLockState, event: AppLockEvent): AppLockState {
  switch (event.type) {
    case 'initialize': {
      const enabled: boolean = event.enabled === true;
      return buildState(enabled, enabled ? 'locked' : 'unlocked', state.generation + 1,
        'locked', 0, 0, false);
    }
    case 'background': {
      if (!state.enabled) {
        // 未启用应用锁：普通应用行为，进入后台不锁定、不推进 generation。
        return buildState(false, 'unlocked', state.generation, state.phaseBeforeSystemFlow,
          state.systemFlowDepth, state.systemFlowStartedAt, true);
      }
      if (state.systemFlowDepth > 0) {
        // 系统流程窗口内（例如系统相机 / 文件选择器 / 认证弹窗顶起）：只标记后台，不强制锁定。
        return buildState(state.enabled, state.phase, state.generation, state.phaseBeforeSystemFlow,
          state.systemFlowDepth, state.systemFlowStartedAt, true);
      }
      // 真正进入后台：立刻锁定并作废在途认证。
      return buildState(state.enabled, 'locked', state.generation + 1, state.phaseBeforeSystemFlow,
        state.systemFlowDepth, state.systemFlowStartedAt, true);
    }
    case 'foreground': {
      return reduceForeground(state, event.enabled === true, eventNow(event));
    }
    case 'auth-start': {
      return buildState(state.enabled, 'authenticating', state.generation + 1,
        state.phaseBeforeSystemFlow, state.systemFlowDepth, state.systemFlowStartedAt, state.backgrounded);
    }
    case 'auth-success': {
      if (state.phase !== 'authenticating' || event.generation === undefined || event.generation !== state.generation) {
        // 过期认证结果（期间已进入后台 / 重新发起过认证）：不得解锁。
        return state;
      }
      return buildState(state.enabled, 'unlocked', state.generation, state.phaseBeforeSystemFlow,
        state.systemFlowDepth, state.systemFlowStartedAt, state.backgrounded);
    }
    case 'auth-failure':
    case 'auth-cancel': {
      return buildState(state.enabled, 'locked', state.generation + 1, state.phaseBeforeSystemFlow,
        state.systemFlowDepth, state.systemFlowStartedAt, state.backgrounded);
    }
    case 'navigation': {
      return state;
    }
    case 'lock-setting-changed': {
      const enabled: boolean = event.enabled === true;
      return buildState(enabled, enabled ? 'locked' : 'unlocked', state.generation + 1,
        state.phaseBeforeSystemFlow, state.systemFlowDepth, state.systemFlowStartedAt, state.backgrounded);
    }
    case 'verified-enable': {
      return buildState(true, state.backgrounded ? 'locked' : state.phase, state.generation + 1,
        state.phaseBeforeSystemFlow, state.systemFlowDepth, state.systemFlowStartedAt, state.backgrounded);
    }
    case 'system-flow-begin': {
      if (state.systemFlowDepth > 0) {
        return buildState(state.enabled, state.phase, state.generation, state.phaseBeforeSystemFlow,
          state.systemFlowDepth + 1, state.systemFlowStartedAt, state.backgrounded);
      }
      return buildState(state.enabled, state.phase, state.generation, state.phase,
        1, eventNow(event), state.backgrounded);
    }
    case 'system-flow-end': {
      if (state.systemFlowDepth <= 0) {
        return state;
      }
      const depth: number = state.systemFlowDepth - 1;
      if (depth > 0) {
        return buildState(state.enabled, state.phase, state.generation, state.phaseBeforeSystemFlow,
          depth, state.systemFlowStartedAt, state.backgrounded);
      }
      if (!state.enabled) {
        return buildState(false, 'unlocked', state.generation, 'locked', 0, 0, state.backgrounded);
      }
      if (state.backgrounded) {
        // 系统流程结束时仍在后台：按正常后台规则锁定。
        return buildState(state.enabled, 'locked', state.generation + 1, 'locked',
          0, 0, true);
      }
      return buildState(state.enabled, state.phase, state.generation, 'locked', 0, 0, false);
    }
    default: {
      return state;
    }
  }
}

/** 是否处于需要遮蔽的状态：只有完全解锁才算“未锁定”。 */
export function isLocked(state: AppLockState): boolean {
  return state.phase !== 'unlocked';
}

/**
 * 回到前台时是否需要发起认证：
 * 启用、处于 locked（不是 authenticating、也不是系统流程窗口内恢复出的解锁态）。
 */
export function shouldAuthenticateOnForeground(state: AppLockState, now: number): boolean {
  if (!state.enabled) {
    return false;
  }
  if (state.phase !== 'locked') {
    return false;
  }
  if (isSystemFlowActive(state, now)) {
    return false;
  }
  return true;
}
