/**
 * cryptoFramework HMAC 适配器（仅设备侧使用）。
 * 核心算法在 core/totp.ts 中，通过注入本函数实现真正的 HMAC-SHA1/256/512。
 */
import { t } from './localeText';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';

/** 设备侧 HMAC：把算法名、key、message 交给 cryptoFramework，返回原始摘要。 */
export const deviceHmac = async (
  algorithm: string,
  key: Uint8Array,
  message: Uint8Array
): Promise<Uint8Array> => {
  if (canIUse('SystemCapability.Security.CryptoFramework.Key.SymKey')) {
    if (canIUse('SystemCapability.Security.CryptoFramework.Mac')) {
      // @SuppressWarnings syscap
      const mac = cryptoFramework.createMac(algorithm);
      // @SuppressWarnings syscap
      const keyGenerator = cryptoFramework.createSymKeyGenerator('HMAC');
      // @SuppressWarnings syscap
      const symKey = await keyGenerator.convertKey({ data: key });
      // @SuppressWarnings syscap
      await mac.init(symKey);
      // @SuppressWarnings syscap
      await mac.update({ data: message });
      // @SuppressWarnings syscap
      const output = await mac.doFinal();
      return output.data;
    }
    throw new Error(t('设备不支持生成验证码所需的系统能力'));
  }
  throw new Error(t('设备不支持生成验证码所需的系统能力'));
};
