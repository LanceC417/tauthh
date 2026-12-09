/**
 * 首页置顶状态（非敏感 UI 偏好）的持久化。
 *
 * 为什么不写进 AccountRecord：
 * - 账号元数据由 Asset Store 保存，修改格式会影响备份/迁移与其它页面；
 * - 置顶只是首页展示偏好，用 preferences 单独保存即可，删除账号时同步清理。
 *
 * 纯编解码在 homePinsCodec.ts，Node 测试不依赖 HarmonyOS。
 */
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { decodePinnedIds, encodePinnedIds } from './homePinsCodec';

const STORE_NAME: string = 'tauthh_home';
const KEY_PINNED_IDS: string = 'pinnedIds';

export async function loadPinnedIds(context: common.UIAbilityContext): Promise<string[]> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    const value = await store.get(KEY_PINNED_IDS, '');
    if (typeof value !== 'string') {
      return [];
    }
    return decodePinnedIds(value);
  } catch (err) {
    // 读取失败时按“无置顶”处理，不影响首页加载。
    return [];
  }
}

export async function savePinnedIds(context: common.UIAbilityContext, ids: string[]): Promise<void> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    await store.put(KEY_PINNED_IDS, encodePinnedIds(ids));
    await store.flush();
  } catch (err) {
    // 保存失败必须让调用方知道，以便回滚置顶状态。
    throw err as Error;
  }
}
