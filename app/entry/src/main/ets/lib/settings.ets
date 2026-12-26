/**
 * 应用设置（非敏感）：用 preferences 保存少量开关。
 *
 * 存储键：
 *   appLockEnabled / sortMode / lastBackupAt / backupPrompted
 *   screenshotBlocked / backupDirUri / onboardingDone / themeMode
 *
 * 约定：
 *   - 这里不存任何密钥/验证码，只存 UI 偏好；
 *   - 每个 getter 都做类型兜底，preferences 异常时返回安全默认值；
 *   - sortMode 统一经过 normalizeSortMode，旧值 'created' 归一成 'custom'；
 *   - 每个导出函数都把 preferences 调用包在 try 里：调用点能安全 await，
 *     同时失败仍然原样抛出，调用方现有的 catch 分支（"保存失败，请重试"等）行为不变。
 */
import { t, resolveLanguageMode } from './localeText';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

const STORE_NAME: string = 'tauthh_settings';
const KEY_APP_LOCK: string = 'appLockEnabled';
const KEY_LAST_BACKUP: string = 'lastBackupAt';
const KEY_SORT_MODE: string = 'sortMode';
const KEY_ONBOARDED: string = 'onboardingDone';
const KEY_BACKUP_PROMPTED: string = 'backupPrompted';
const KEY_SCREENSHOT_BLOCK: string = 'screenshotBlocked';
const KEY_BACKUP_DIR_URI: string = 'backupDirUri';
const KEY_THEME_MODE: string = 'themeMode';
const KEY_LANGUAGE_MODE: string = 'languageMode';

export const SORT_MODE_ISSUER: string = 'issuer';
export const SORT_MODE_NAME: string = 'name';
export const SORT_MODE_CUSTOM: string = 'custom';

export const THEME_MODE_SYSTEM: string = 'system';
export const THEME_MODE_LIGHT: string = 'light';
export const THEME_MODE_DARK: string = 'dark';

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
    return t('按名称');
  }
  if (normalized === SORT_MODE_CUSTOM) {
    return t('自定义顺序');
  }
  return t('按应用分组');
}

/** 归一化主题值：只认 system / light / dark，其它一律跟随系统。 */
export function normalizeThemeMode(value: string): string {
  if (value === THEME_MODE_LIGHT || value === THEME_MODE_DARK) {
    return value;
  }
  return THEME_MODE_SYSTEM;
}

/** 主题的中文标签，设置页分段按钮直接使用。 */
export function themeModeLabel(mode: string): string {
  const normalized: string = normalizeThemeMode(mode);
  if (normalized === THEME_MODE_LIGHT) {
    return t('浅色');
  }
  if (normalized === THEME_MODE_DARK) {
    return t('深色');
  }
  return t('跟随系统');
}

/** 同步读取应用锁开关：冷启动首帧前决定是否遮蔽，避免关闭应用锁时闪一下锁屏层。 */
export function isAppLockEnabledSync(context: common.UIAbilityContext): boolean {
  try {
    const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
    const value = store.getSync(KEY_APP_LOCK, false);
    if (typeof value !== 'boolean') {
      throw new Error('Invalid app-lock preference');
    }
    return value;
  } catch (err) {
    throw err as Error;
  }
}

export async function isAppLockEnabled(context: common.UIAbilityContext): Promise<boolean> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    const value = await store.get(KEY_APP_LOCK, false);
    if (typeof value !== 'boolean') {
      throw new Error('Invalid app-lock preference');
    }
    return value;
  } catch (err) {
    throw err as Error;
  }
}

export async function setAppLockEnabled(context: common.UIAbilityContext, enabled: boolean): Promise<void> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    await store.put(KEY_APP_LOCK, enabled);
    await store.flush();
  } catch (err) {
    throw err as Error;
  }
}

export async function getLastBackupAt(context: common.UIAbilityContext): Promise<number> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    const value = await store.get(KEY_LAST_BACKUP, 0);
    return typeof value === 'number' ? value : 0;
  } catch (err) {
    throw err as Error;
  }
}

export async function setLastBackupAt(context: common.UIAbilityContext, timestamp: number): Promise<void> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    await store.put(KEY_LAST_BACKUP, timestamp);
    await store.flush();
  } catch (err) {
    throw err as Error;
  }
}

/** 读取排序方式；新安装默认按应用分组，保证同一 App 的账号相邻。 */
export async function getSortMode(context: common.UIAbilityContext): Promise<string> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    const value = await store.get(KEY_SORT_MODE, SORT_MODE_ISSUER);
    return normalizeSortMode(typeof value === 'string' ? value : SORT_MODE_ISSUER);
  } catch (err) {
    throw err as Error;
  }
}

export async function setSortMode(context: common.UIAbilityContext, mode: string): Promise<void> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    await store.put(KEY_SORT_MODE, normalizeSortMode(mode));
    await store.flush();
  } catch (err) {
    throw err as Error;
  }
}

export async function isOnboardingDone(context: common.UIAbilityContext): Promise<boolean> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    const value = await store.get(KEY_ONBOARDED, false);
    return value === true;
  } catch (err) {
    throw err as Error;
  }
}

export async function setOnboardingDone(context: common.UIAbilityContext): Promise<void> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    await store.put(KEY_ONBOARDED, true);
    await store.flush();
  } catch (err) {
    throw err as Error;
  }
}

export async function isBackupPrompted(context: common.UIAbilityContext): Promise<boolean> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    const value = await store.get(KEY_BACKUP_PROMPTED, false);
    return value === true;
  } catch (err) {
    throw err as Error;
  }
}

export async function setBackupPrompted(context: common.UIAbilityContext): Promise<void> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    await store.put(KEY_BACKUP_PROMPTED, true);
    await store.flush();
  } catch (err) {
    throw err as Error;
  }
}

/** 默认开启：验证码页面不允许截屏/录屏；用户可在设置里关闭。 */
/** 是否禁止截屏：默认 true；设置页可关闭，验证码页/添加页读取。 */
export async function isScreenshotBlocked(context: common.UIAbilityContext): Promise<boolean> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    const value = await store.get(KEY_SCREENSHOT_BLOCK, true);
    return value === true;
  } catch (err) {
    throw err as Error;
  }
}

export async function setScreenshotBlocked(context: common.UIAbilityContext, enabled: boolean): Promise<void> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    await store.put(KEY_SCREENSHOT_BLOCK, enabled);
    await store.flush();
  } catch (err) {
    throw err as Error;
  }
}

/** 上次解析成功的默认备份目录（DOWNLOAD 模式返回的 URI 自带持久化权限）。 */
/** 上次成功解析的默认备份目录 URI；空串表示还没导出过。 */
export async function getBackupDirUri(context: common.UIAbilityContext): Promise<string> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    const value = await store.get(KEY_BACKUP_DIR_URI, '');
    return typeof value === 'string' ? value : '';
  } catch (err) {
    throw err as Error;
  }
}

export async function setBackupDirUri(context: common.UIAbilityContext, uri: string): Promise<void> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    await store.put(KEY_BACKUP_DIR_URI, uri);
    await store.flush();
  } catch (err) {
    throw err as Error;
  }
}

/** 默认跟随系统；设置页切换后由 ApplicationContext.setColorMode 立即生效。 */
export async function getThemeMode(context: common.UIAbilityContext): Promise<string> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    const value = await store.get(KEY_THEME_MODE, THEME_MODE_SYSTEM);
    return normalizeThemeMode(typeof value === 'string' ? value : THEME_MODE_SYSTEM);
  } catch (err) {
    throw err as Error;
  }
}

export async function setThemeMode(context: common.UIAbilityContext, mode: string): Promise<void> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    await store.put(KEY_THEME_MODE, normalizeThemeMode(mode));
    await store.flush();
  } catch (err) {
    throw err as Error;
  }
}


/** Preserve the selected mode separately from the native API's effective language. */
export function getLanguageModeSync(context: common.UIAbilityContext, preferred: string, system: string): string {
  try {
    const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
    const saved = store.getSync(KEY_LANGUAGE_MODE, '');
    return resolveLanguageMode(typeof saved === 'string' ? saved : '', preferred, system);
  } catch (err) {
    throw err as Error;
  }
}

export function setLanguageModeSync(context: common.UIAbilityContext, mode: string): void {
  if (mode !== 'default' && mode !== 'zh-Hans' && mode !== 'en') throw new Error('Invalid language mode');
  try {
    const store: preferences.Preferences = preferences.getPreferencesSync(context, { name: STORE_NAME });
    store.putSync(KEY_LANGUAGE_MODE, mode);
    store.flushSync();
  } catch (err) {
    throw err as Error;
  }
}
