/**
 * 迁移导入的系统加密适配。
 *
 * - Aegis 加密备份：scrypt（默认 N=32768, r=8, p=1）+ AES-256-GCM；
 * - 2FAS 加密备份：PBKDF2-HMAC-SHA256（10000 次）+ AES-256-GCM（密文与 tag 拼接在一起）。
 *
 * 纯 TS 解析层（lib/totp.ts 的 decryptAegisVault / decryptTwoFasBackup）只依赖注入的接口，
 * 在设备上由本文件注入 cryptoFramework 的原语，在 Node 测试里注入等价实现。
 */
import { t } from './localeText';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { AegisCrypto, EnteCrypto, TwoFasCrypto, aegisScryptMaxMemory } from './totp';

/** 当前设备是否具备 scrypt + AES-GCM 解密 Aegis 备份所需的系统能力。 */
export function isAegisDecryptSupported(): boolean {
  return canIUse('SystemCapability.Security.CryptoFramework.Kdf') &&
    canIUse('SystemCapability.Security.CryptoFramework.Key.SymKey') &&
    canIUse('SystemCapability.Security.CryptoFramework.Cipher');
}

async function deviceScrypt(password: string, salt: Uint8Array, n: number, r: number, p: number,
  keySize: number): Promise<Uint8Array> {
  const maxMemory: number = aegisScryptMaxMemory(n, r, p);
  if (!isAegisDecryptSupported()) {
    throw new Error(t('当前设备暂不支持解密 Aegis 加密备份'));
  }
  try {
    // @SuppressWarnings syscap
    const kdf: cryptoFramework.Kdf = cryptoFramework.createKdf('SCRYPT');
    const spec: cryptoFramework.ScryptSpec = {
      algName: 'SCRYPT',
      passphrase: password,
      salt: salt,
      n: n,
      r: r,
      p: p,
      maxMemory: maxMemory,
      keySize: keySize
    };
    // @SuppressWarnings syscap
    const result: cryptoFramework.DataBlob = await kdf.generateSecret(spec);
    return result.data;
  } catch (err) {
    throw err as Error;
  }
}

async function deviceAesGcmDecrypt(key: Uint8Array, nonce: Uint8Array, ciphertext: Uint8Array,
  tag: Uint8Array): Promise<Uint8Array> {
  if (!isAegisDecryptSupported()) {
    throw new Error(t('当前设备暂不支持解密 Aegis 加密备份'));
  }
  try {
    // @SuppressWarnings syscap
    const keyGenerator: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('AES256');
    // @SuppressWarnings syscap
    const symKey: cryptoFramework.SymKey = await keyGenerator.convertKey({ data: key });
    // @SuppressWarnings syscap
    const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
    const params: cryptoFramework.GcmParamsSpec = {
      algName: 'GcmParamsSpec',
      iv: { data: nonce },
      aad: { data: new Uint8Array(0) },
      authTag: { data: tag }
    };
    // @SuppressWarnings syscap
    await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, params);
    // @SuppressWarnings syscap
    const result: cryptoFramework.DataBlob = await cipher.doFinal({ data: ciphertext });
    return result.data;
  } catch (err) {
    throw err as Error;
  }
}

/** 构建设备侧 AegisCrypto 实现（纯 TS 解析层通过依赖注入调用）。 */
export function createDeviceAegisCrypto(): AegisCrypto {
  const crypto: AegisCrypto = {
    scrypt: async (password: string, salt: Uint8Array, n: number, r: number, p: number,
      keySize: number): Promise<Uint8Array> => {
      return deviceScrypt(password, salt, n, r, p, keySize);
    },
    aesGcmDecrypt: async (key: Uint8Array, nonce: Uint8Array, ciphertext: Uint8Array,
      tag: Uint8Array): Promise<Uint8Array> => {
      return deviceAesGcmDecrypt(key, nonce, ciphertext, tag);
    }
  };
  return crypto;
}

// ---------------------------------------------------------------------------
// 2FAS：PBKDF2-HMAC-SHA256 + AES-256-GCM
// ---------------------------------------------------------------------------

/** 当前设备是否具备解密 2FAS 加密备份所需的系统能力。 */
export function isTwoFasDecryptSupported(): boolean {
  return canIUse('SystemCapability.Security.CryptoFramework.Kdf') &&
    canIUse('SystemCapability.Security.CryptoFramework.Key.SymKey') &&
    canIUse('SystemCapability.Security.CryptoFramework.Cipher');
}

// 2FAS 的迭代次数固定为 10000（官方客户端写死）；只接受这个量级，避免异常文件拖慢 UI。
const TWO_FAS_EXPECTED_ITERATIONS: number = 10000;
const TWO_FAS_KEY_BYTES: number = 32;
const TWO_FAS_GCM_TAG_BYTES: number = 16;

function normalizeTwoFasIterations(iterations: number): void {
  if (!Number.isInteger(iterations) || iterations < 1 || iterations > TWO_FAS_EXPECTED_ITERATIONS) {
    throw new Error(t('2FAS 备份的 PBKDF2 参数不受支持'));
  }
}

async function devicePbkdf2Sha256(password: Uint8Array, salt: Uint8Array, iterations: number,
  keySize: number): Promise<Uint8Array> {
  normalizeTwoFasIterations(iterations);
  if (!isTwoFasDecryptSupported()) {
    throw new Error(t('当前设备暂不支持解密 2FAS 加密备份'));
  }
  if (keySize !== TWO_FAS_KEY_BYTES) {
    throw new Error(t('2FAS 备份的密钥长度不受支持'));
  }
  try {
    // @SuppressWarnings syscap
    const kdf: cryptoFramework.Kdf = cryptoFramework.createKdf('PBKDF2|SHA256');
    const spec: cryptoFramework.PBKDF2Spec = {
      algName: 'PBKDF2',
      password: password,
      salt: salt,
      iterations: iterations,
      keySize: keySize
    };
    // @SuppressWarnings syscap
    const result: cryptoFramework.DataBlob = await kdf.generateSecret(spec);
    return result.data;
  } catch (err) {
    throw err as Error;
  }
}

// 2FAS 把 GCM tag 直接拼在密文末尾，这里拆出 tag 后复用同一套 AES-GCM 解密。
async function deviceTwoFasAesGcmDecrypt(key: Uint8Array, nonce: Uint8Array,
  ciphertextAndTag: Uint8Array): Promise<Uint8Array> {
  if (ciphertextAndTag.length < TWO_FAS_GCM_TAG_BYTES) {
    throw new Error(t('2FAS 加密备份密文过短'));
  }
  const ciphertext: Uint8Array = ciphertextAndTag.subarray(0, ciphertextAndTag.length - TWO_FAS_GCM_TAG_BYTES);
  const tag: Uint8Array = ciphertextAndTag.subarray(ciphertextAndTag.length - TWO_FAS_GCM_TAG_BYTES);
  return deviceAesGcmDecrypt(key, nonce, ciphertext, tag);
}

/** 构建设备侧 2FAS 解密实现（纯 TS 解析层通过依赖注入调用）。 */
export function createDeviceTwoFasCrypto(): TwoFasCrypto {
  const crypto: TwoFasCrypto = {
    pbkdf2Sha256: async (password: Uint8Array, salt: Uint8Array, iterations: number,
      keySize: number): Promise<Uint8Array> => {
      return devicePbkdf2Sha256(password, salt, iterations, keySize);
    },
    aesGcmDecrypt: async (key: Uint8Array, nonce: Uint8Array,
      ciphertextAndTag: Uint8Array): Promise<Uint8Array> => {
      return deviceTwoFasAesGcmDecrypt(key, nonce, ciphertextAndTag);
    }
  };
  return crypto;
}

/** Native code loads only when Ente decryption is requested. */
interface NativeEnteCrypto {
  open(password: Uint8Array, salt: Uint8Array, header: Uint8Array, ciphertext: Uint8Array,
    memLimitBytes: number, opsLimit: number): Promise<Uint8Array | null>;
}

let nativeEntePromise: Promise<NativeEnteCrypto> | undefined;

export function isEnteDecryptSupported(): boolean {
  return canIUse('SystemCapability.HiviewDFX.HiProfiler.HiDebug');
}

async function loadNativeEnte(): Promise<NativeEnteCrypto> {
  if (!nativeEntePromise) {
    // ArkTS 禁止隐式 any：动态 import 的回调参数必须显式标注类型。
    // 原生模块的 Index.d.ts 以命名导出 open，因此直接返回 module 本身（而非 module.default）。
    nativeEntePromise = import('libtauthh_ente.so').then((module: NativeEnteCrypto) => {
      return module;
    }).catch((_err: Error) => {
      nativeEntePromise = undefined;
      throw new Error(t('此设备无法加载 Ente 解密组件，请改用 Ente 的文本 (.txt) 导出'));
    });
  }
  return nativeEntePromise;
}

export function createDeviceEnteCrypto(): EnteCrypto {
  const crypto: EnteCrypto = {
    open: async (password: Uint8Array, salt: Uint8Array, header: Uint8Array, ciphertext: Uint8Array,
      memLimitBytes: number, opsLimit: number): Promise<Uint8Array | null> => {
      if (!isEnteDecryptSupported()) {
        throw new Error(t('此设备暂不支持检查 Ente 解密内存，请改用 Ente 的文本 (.txt) 导出'));
      }
      const native: NativeEnteCrypto = await loadNativeEnte();
      return await native.open(password, salt, header, ciphertext, memLimitBytes, opsLimit);
    }
  };
  return crypto;
}
