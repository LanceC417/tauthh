// Launcher Wants only request a flow, never grant access. Index consumes requests after checking app lock.
export const LAUNCHER_SCAN_PARAM: string = 'authyh_entry';
export const LAUNCHER_SCAN_VALUE: string = 'scan';
export const LAUNCHER_SCAN_REQUEST: string = 'authyhLauncherScanRequest';
export const LAUNCHER_SCAN_ACTIVE: string = 'authyhLauncherScanActive';
export const LAUNCHER_SCAN_HANDLING: string = 'authyhLauncherScanHandling';
export const LAUNCHER_WINDOW_READY: string = 'authyhLauncherWindowReady';

export interface LauncherScanRoute {
  launcherScan: boolean;
}
