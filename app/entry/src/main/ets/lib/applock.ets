/**
 * 应用锁：调用系统统一身份认证控件（PIN / 指纹 / 人脸），
 * 不申请后台认证、不采集任何生物特征数据。
 */
import { userAuth } from '@kit.UserAuthenticationKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';

const AUTH_TIMEOUT_MS: number = 120000;

/** 每次认证使用新的 32 字节随机 challenge，不复用。 */
function randomChallenge(): Uint8Array {
  if (canIUse('SystemCapability.Security.CryptoFramework.Rand')) {
    try {
      const random = cryptoFramework.createRandom();
      return random.generateRandomSync(32).data;
    } catch (err) {
      throw err as Error;
    }
  }
  throw new Error('设备不支持安全随机数');
}

/** 设备是否至少有一种可用的 ATL3 认证方式（指纹/人脸/PIN）。 */
export function isUserAuthAvailable(): boolean {
  const types: userAuth.UserAuthType[] = [
    userAuth.UserAuthType.FINGERPRINT,
    userAuth.UserAuthType.FACE,
    userAuth.UserAuthType.PIN
  ];
  for (let i = 0; i < types.length; i++) {
    try {
      userAuth.getAvailableStatus(types[i], userAuth.AuthTrustLevel.ATL3);
      return true;
    } catch (err) {
      // 继续尝试下一种认证方式
    }
  }
  return false;
}

/**
 * 调用系统统一身份认证控件。
 * 用 settled + 超时兜底，保证 Promise 一定会 resolve，不会卡在锁定页。
 */
export function authenticate(reason: string): Promise<boolean> {
  return new Promise<boolean>((resolve: (value: boolean) => void) => {
    let settled: boolean = false;
    let timerId: number = -1;
    const finish = (value: boolean): void => {
      if (settled) {
        return;
      }
      settled = true;
      if (timerId >= 0) {
        clearTimeout(timerId);
      }
      resolve(value);
    };
    // 系统认证控件异常时兜底，避免 Promise 永不返回导致一直卡在锁定页
    timerId = setTimeout(() => {
      finish(false);
    }, AUTH_TIMEOUT_MS);
    try {
      const authParam: userAuth.AuthParam = {
        challenge: randomChallenge(),
        authType: [userAuth.UserAuthType.PIN, userAuth.UserAuthType.FINGERPRINT, userAuth.UserAuthType.FACE],
        authTrustLevel: userAuth.AuthTrustLevel.ATL3
      };
      const widgetParam: userAuth.WidgetParam = {
        title: reason,
        navigationButtonText: '取消'
      };
      const instance: userAuth.UserAuthInstance = userAuth.getUserAuthInstance(authParam, widgetParam);
      const callback: userAuth.IAuthCallback = {
        onResult: (result: userAuth.UserAuthResult) => {
          finish(result.result === userAuth.UserAuthResultCode.SUCCESS);
        }
      };
      instance.on('result', callback);
      instance.start();
    } catch (err) {
      finish(false);
    }
  });
}
