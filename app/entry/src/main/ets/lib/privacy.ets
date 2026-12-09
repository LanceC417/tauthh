import { window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';

/**
 * 窗口级隐私模式（防截屏/多任务蒙层）。
 * 注意：它是整个窗口的状态，不是单页面；每个页面 onPageShow 都要显式声明，
 * 否则会沿用上一个页面的设置。
 */
export async function setWindowPrivacy(context: common.BaseContext, on: boolean): Promise<void> {
  try {
    const win: window.Window = await window.getLastWindow(context);
    await win.setWindowPrivacyMode(on);
  } catch (err) {
    const error = err as BusinessError;
    hilog.error(0x0000, 'tauthh', 'setWindowPrivacyMode failed: %{public}s', JSON.stringify(error));
  }
}