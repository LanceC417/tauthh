import { window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';

// 隐私模式是窗口级开关：每个页面显示时都要显式声明，否则沿用上一个页面的状态
export async function setWindowPrivacy(context: common.BaseContext, on: boolean): Promise<void> {
  try {
    const win: window.Window = await window.getLastWindow(context);
    await win.setWindowPrivacyMode(on);
  } catch (err) {
    const error = err as BusinessError;
    hilog.error(0x0000, 'authyh', 'setWindowPrivacyMode failed: %{public}s', JSON.stringify(error));
  }
}