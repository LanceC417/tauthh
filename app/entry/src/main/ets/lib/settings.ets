/**
 * 应用设置（非敏感）：用 preferences 保存少量开关。
 */
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

const STORE_NAME: string = 'authyh_settings';
const KEY_APP_LOCK: string = 'appLockEnabled';
const KEY_LAST_BACKUP: string = 'lastBackupAt';
const KEY_SORT_MODE: string = 'sortMode';
const KEY_ONBOARDED: string = 'onboardingDone';
const KEY_BACKUP_PROMPTED: string = 'backupPrompted';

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

export async function getSortMode(context: common.UIAbilityContext): Promise<string> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  const value = await store.get(KEY_SORT_MODE, 'created');
  return typeof value === 'string' ? value : 'created';
}

export async function setSortMode(context: common.UIAbilityContext, mode: string): Promise<void> {
  const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
  await store.put(KEY_SORT_MODE, mode);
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
