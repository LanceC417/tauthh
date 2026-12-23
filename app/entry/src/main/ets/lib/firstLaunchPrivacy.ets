import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

export const PRIVACY_ACCEPTED_EVENT: string = 'tauthhPrivacyAccepted';
const STORE: string = 'tauthh_privacy';
const KEY: string = 'acceptedPolicyVersion';
const POLICY_VERSION: number = 1;

// 拒绝、读取异常、版本变化均保持未同意；不使用已有 onboarding 或账号状态推断同意。
export function hasAcceptedPrivacy(context: common.UIAbilityContext): boolean {
  try {
    const store = preferences.getPreferencesSync(context, { name: STORE });
    return store.getSync(KEY, 0) === POLICY_VERSION;
  } catch (err) {
    return false;
  }
}

export async function acceptPrivacy(context: common.UIAbilityContext): Promise<void> {
  try {
    const store = await preferences.getPreferences(context, STORE);
    await store.put(KEY, POLICY_VERSION);
    try {
      await store.flush();
    } catch (err) {
      // 未确认持久化时不得放行；还原缓存状态以便重新尝试。
      try {
        await store.put(KEY, 0);
      } catch (resetError) {
        // 即使回滚失败，也保留原始写入错误，不进入首页。
      }
      throw err as Error;
    }
  } catch (err) {
    throw err as Error;
  }
}
