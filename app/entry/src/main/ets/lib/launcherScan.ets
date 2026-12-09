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
