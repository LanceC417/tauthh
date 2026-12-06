/**
 * 系统时间是否开启自动校准（TOTP 依赖正确时间）。
 * getAutoTimeStatus 为 API 21+，低版本或异常时按"已开启"处理，避免误报。
 */
import { systemDateTime } from '@kit.BasicServicesKit';

/** 返回系统自动对时是否开启；API 不支持或异常时按“已开启”处理。 */
export function isAutoTimeEnabled(): boolean {
  try {
    return systemDateTime.getAutoTimeStatus();
  } catch (err) {
    return true;
  }
}
