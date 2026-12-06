/**
 * 应用设置（非敏感）：用 preferences 保存少量开关。
 *
 * 存储键：
 *   appLockEnabled / sortMode / lastBackupAt / backupPrompted
 *   screenshotBlocked / backupDirUri / onboardingDone
 *
 * 约定：
 *   - 这里不存任何密钥/验证码，只存 UI 偏好；
 *   - 每个 getter 都做类型兜底，preferences 异常时返回安全默认值；
 *   - sortMode 统一经过 normalizeSortMode，旧值 'created' 归一成 'custom'。
 */
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

const STORE_NAME: string = 'authyh_settings';
const KEY_APP_LOCK: string = 'appLockEnabled';
const KEY_LAST_BACKUP: string = 'lastBackupAt';
const KEY_SORT_MODE: string = 'sortMode';
const KEY_ONBOARDED: string = 'onboardingDone';
const KEY_BACKUP_PROMPTED: string = 'backupPrompted';
const KEY_SCREENSHOT_BLOCK: string = 'screenshotBlocked';
const KEY_BACKUP_DIR_URI: string = 'backupDirUri';

export const SORT_MODE_ISSUER: string = 'issuer';
export const SORT_MODE_NAME: string = 'name';
export const SORT_MODE_CUSTOM: string = 'custom';

/** 默认按应用分组：同一 App 的不同账号相邻，而不是按添加顺序。 */
/** 归一化排序值：只认 name/custom/issuer；旧版本 'created' 视为自定义顺序。 */
export function normalizeSortMode(value: string): string {
  if (value === SORT_MODE_NAME) {
    return SORT_MODE_NAME;
  }
  if (value === SORT_MODE_CUSTOM || value === 'created') {
    return SORT_MODE_CUSTOM;
  }
  return SORT_MODE_ISSUER;
}

/** 排序方式的中文标签，设置页 Select 直接使用。 */
export function sortModeLabel(mode: string): string {
  const normalized: string = normalizeSortMode(mode);
  if (normalized === SORT_MODE_NAME) {
    return '按名称';
  }
  if (normalized === SORT_MODE_CUSTOM) {
    return '自定义顺序';
  }
  return '按应用分组';
}

export async function isAppLockEnabled(context: common.UIAbilityContext): Promise<boolean> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  const value = await store.get(KEY_APP_LOCK, false);
  return value === true;
}

export async function setAppLockEnabled(context: common.UIAbilityContext, enabled: boolean): Promise<void> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  await store.put(KEY_APP_LOCK, enabled);
  await store.flush();
}

export async function getLastBackupAt(context: common.UIAbilityContext): Promise<number> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  const value = await store.get(KEY_LAST_BACKUP, 0);
  return typeof value === 'number' ? value : 0;
}

export async function setLastBackupAt(context: common.UIAbilityContext, timestamp: number): Promise<void> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  await store.put(KEY_LAST_BACKUP, timestamp);
  await store.flush();
}

/** 读取排序方式；新安装默认按应用分组，保证同一 App 的账号相邻。 */
export async function getSortMode(context: common.UIAbilityContext): Promise<string> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  const value = await store.get(KEY_SORT_MODE, SORT_MODE_ISSUER);
  return normalizeSortMode(typeof value === 'string' ? value : SORT_MODE_ISSUER);
}

export async function setSortMode(context: common.UIAbilityContext, mode: string): Promise<void> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  await store.put(KEY_SORT_MODE, normalizeSortMode(mode));
  await store.flush();
}

export async function isOnboardingDone(context: common.UIAbilityContext): Promise<boolean> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  const value = await store.get(KEY_ONBOARDED, false);
  return value === true;
}

export async function setOnboardingDone(context: common.UIAbilityContext): Promise<void> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  await store.put(KEY_ONBOARDED, true);
  await store.flush();
}

export async function isBackupPrompted(context: common.UIAbilityContext): Promise<boolean> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  const value = await store.get(KEY_BACKUP_PROMPTED, false);
  return value === true;
}

export async function setBackupPrompted(context: common.UIAbilityContext): Promise<void> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  await store.put(KEY_BACKUP_PROMPTED, true);
  await store.flush();
}

/** 默认开启：验证码页面不允许截屏/录屏；用户可在设置里关闭。 */
/** 是否禁止截屏：默认 true；设置页可关闭，验证码页/添加页读取。 */
export async function isScreenshotBlocked(context: common.UIAbilityContext): Promise<boolean> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  const value = await store.get(KEY_SCREENSHOT_BLOCK, true);
  return value === true;
}

export async function setScreenshotBlocked(context: common.UIAbilityContext, enabled: boolean): Promise<void> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  await store.put(KEY_SCREENSHOT_BLOCK, enabled);
  await store.flush();
}

/** 上次解析成功的默认备份目录（DOWNLOAD 模式返回的 URI 自带持久化权限）。 */
/** 上次成功解析的默认备份目录 URI；空串表示还没导出过。 */
export async function getBackupDirUri(context: common.UIAbilityContext): Promise<string> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  const value = await store.get(KEY_BACKUP_DIR_URI, '');
  return typeof value === 'string' ? value : '';
}

export async function setBackupDirUri(context: common.UIAbilityContext, uri: string): Promise<void> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  await store.put(KEY_BACKUP_DIR_URI, uri);
  await store.flush();
}
