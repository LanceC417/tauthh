/**
 * 应用锁：调用系统统一身份认证控件（PIN / 指纹 / 人脸），
 * 不申请后台认证、不采集任何生物特征数据。
 */
import { t } from './localeText';
import { userAuth } from '@kit.UserAuthenticationKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const AUTH_TIMEOUT_MS: number = 120000;

/** 每次认证使用新的 32 字节随机 challenge，不复用。 */
function randomChallenge(): Uint8Array {
  if (canIUse('SystemCapability.Security.CryptoFramework.Rand')) {
    try {
      // @SuppressWarnings syscap
      const random = cryptoFramework.createRandom();
      // @SuppressWarnings syscap
      return random.generateRandomSync(32).data;
    } catch (err) {
      throw err as Error;
    }
  }
  throw new Error(t('设备不支持安全随机数'));
}

/** 仅请求已录入且在当前设备上支持 ATL3 的方式。 */
function availableAuthTypes(): userAuth.UserAuthType[] {
  const candidates: userAuth.UserAuthType[] = [
    userAuth.UserAuthType.PIN,
    userAuth.UserAuthType.FINGERPRINT,
    userAuth.UserAuthType.FACE
  ];
  const available: userAuth.UserAuthType[] = [];
  for (let i = 0; i < candidates.length; i++) {
    try {
      userAuth.getAvailableStatus(candidates[i], userAuth.AuthTrustLevel.ATL3);
      available.push(candidates[i]);
    } catch (err) {
      // 某种凭据不可用时仍可使用设备已录入的其他方式。
    }
  }
  // 不带 PIN 时使用单一生物识别方式；双生物识别的独立组合需要自定义认证导航。
  if (available.length === 2 && available[0] !== userAuth.UserAuthType.PIN) {
    return [available[0]];
  }
  return available;
}

export function isUserAuthAvailable(): boolean {
  return availableAuthTypes().length > 0;
}

export interface AppAuthOutcome {
  ok: boolean;
  feedback: string;
}

/** 超时后收起仍挂着的系统验证，避免用户在旧控件里通过了却没有反应、再次验证又被占用。 */
function abandonAuth(instance: userAuth.UserAuthInstance): void {
  try {
    instance.off('result');
    instance.cancel();
  } catch (err) {
    hilog.warn(0, 'TauthHAppLock', 'UserAuth cancel error: %{public}d', (err as BusinessError).code);
  }
}

/**
 * 调用系统统一身份认证控件。
 * 用 settled + 超时兜底，保证 Promise 一定会 resolve，不会卡在锁定页。
 */
export async function authenticate(reason: string): Promise<boolean> {
  return (await authenticateWithFeedback(reason)).ok;
}

export function authenticateWithFeedback(reason: string): Promise<AppAuthOutcome> {
  return new Promise<AppAuthOutcome>((resolve: (value: AppAuthOutcome) => void) => {
    let settled: boolean = false;
    let timerId: number = -1;
    let activeInstance: userAuth.UserAuthInstance | null = null;
    const finish = (ok: boolean, feedback: string): void => {
      if (settled) {
        return;
      }
      settled = true;
      if (timerId >= 0) {
        clearTimeout(timerId);
      }
      resolve({ ok: ok, feedback: feedback });
    };
    // 系统认证控件异常时兜底，避免 Promise 永不返回导致一直卡在锁定页
    timerId = setTimeout(() => {
      finish(false, t('系统验证超时，请重试'));
      if (activeInstance !== null) {
        abandonAuth(activeInstance);
      }
    }, AUTH_TIMEOUT_MS);
    try {
      const types: userAuth.UserAuthType[] = availableAuthTypes();
      if (types.length === 0) {
        finish(false, t('无可用验证方式，请先在系统设置中配置锁屏密码或生物识别'));
        return;
      }
      const authParam: userAuth.AuthParam = {
        challenge: randomChallenge(),
        authType: types,
        authTrustLevel: userAuth.AuthTrustLevel.ATL3
      };
      const widgetParam: userAuth.WidgetParam = {
        title: reason
      };
      const instance: userAuth.UserAuthInstance = userAuth.getUserAuthInstance(authParam, widgetParam);
      const callback: userAuth.IAuthCallback = {
        onResult: (result: userAuth.UserAuthResult) => {
          if (result.result === userAuth.UserAuthResultCode.SUCCESS) {
            finish(true, '');
          } else if (result.result === userAuth.UserAuthResultCode.CANCELED) {
            finish(false, t('已取消系统验证'));
          } else {
            hilog.warn(0, 'TauthHAppLock', 'UserAuth result: %{public}d', result.result);
            finish(false, t('系统验证未通过（') + String(result.result) + t('）'));
          }
        }
      };
      activeInstance = instance;
      instance.on('result', callback);
      instance.start();
    } catch (err) {
      const code: number = (err as BusinessError).code;
      if (typeof code === 'number') {
        hilog.warn(0, 'TauthHAppLock', 'UserAuth start error: %{public}d', code);
        finish(false, t('无法打开系统验证（') + String(code) + t('）'));
      } else {
        hilog.warn(0, 'TauthHAppLock', 'UserAuth could not prepare authentication');
        finish(false, t('无法准备系统验证，请重试'));
      }
    }
  });
}
