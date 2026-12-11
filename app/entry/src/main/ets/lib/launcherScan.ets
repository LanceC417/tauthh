// Launcher Wants only request a flow, never grant access. Index consumes requests after checking app lock.
export const LAUNCHER_SCAN_PARAM: string = 'tauthh_entry';
export const LAUNCHER_SCAN_VALUE: string = 'scan';
export const LAUNCHER_SCAN_REQUEST: string = 'tauthhLauncherScanRequest';
export const LAUNCHER_SCAN_ACTIVE: string = 'tauthhLauncherScanActive';
export const LAUNCHER_SCAN_HANDLING: string = 'tauthhLauncherScanHandling';
export const LAUNCHER_WINDOW_READY: string = 'tauthhLauncherWindowReady';

export interface LauncherScanRoute {
  launcherScan: boolean;
}

/**
 * 原子取出待处理的快捷扫码请求（桌面图标长按“扫一扫”）。
 *
 * 应用锁约定：调用方必须先在 !AppLockGate.get().isLockedNow()（或 requestUnlock 成功）后调用；
 * 锁定时不要消费请求，解锁后再处理。已有扫码流程在跑（ACTIVE / HANDLING）时不重复消费。
 * @returns 是否成功取到请求（取到后 REQUEST 置 false）。
 */
export function takeLauncherScanRequest(): boolean {
  if (AppStorage.get<boolean>(LAUNCHER_SCAN_REQUEST) !== true) {
    return false;
  }
  if (AppStorage.get<boolean>(LAUNCHER_SCAN_ACTIVE) === true) {
    return false;
  }
  if (AppStorage.get<boolean>(LAUNCHER_SCAN_HANDLING) === true) {
    return false;
  }
  AppStorage.setOrCreate<boolean>(LAUNCHER_SCAN_REQUEST, false);
  return true;
}

/** 标记本次快捷扫码请求正在下发；无论成功失败都必须复位，避免请求卡死。 */
export function setLauncherScanHandling(handling: boolean): void {
  AppStorage.setOrCreate<boolean>(LAUNCHER_SCAN_HANDLING, handling);
}
