/**
 * 加密备份：PBKDF2-SHA256（60 万次）派生 64 字节密钥，
 * AES-256-CBC/PKCS7 加密 + HMAC-SHA256 认证（encrypt-then-MAC）。
 *
 * 文件格式（全部大端）：
 *   magic "AHBK"(4) | version(1) | iterations(4) | salt(16) | iv(16) | cipherLen(4)
 *   | ciphertext | hmacTag(32)
 * HMAC 覆盖 header + ciphertext，用于防篡改与错误口令提示。
 */
import { t } from './localeText';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { StoredAccount, serializeVault, deserializeVault } from './totp';
import { deviceHmac } from './hmac';

const MAGIC_0: number = 0x41;
const MAGIC_1: number = 0x48;
const MAGIC_2: number = 0x42;
const MAGIC_3: number = 0x4b;
const FORMAT_VERSION: number = 1;
// 实际次数写进文件头，恢复时按文件头读取：旧版 30 万次的备份仍可恢复，旧版应用也能读新备份。
const PBKDF2_ITERATIONS: number = 600000;
const SALT_LENGTH: number = 16;
const IV_LENGTH: number = 16;
const TAG_LENGTH: number = 32;
const HEADER_LENGTH: number = 4 + 1 + 4 + SALT_LENGTH + IV_LENGTH + 4; // 45
const MIN_PASSWORD_LENGTH: number = 8;

export function backupMinPasswordLength(): number {
  return MIN_PASSWORD_LENGTH;
}

/** 生成密码学安全随机字节（salt / IV）。 */
function randomBytes(length: number): Uint8Array {
  if (canIUse('SystemCapability.Security.CryptoFramework.Rand')) {
    try {
      // @SuppressWarnings syscap
      const random = cryptoFramework.createRandom();
      // @SuppressWarnings syscap
      const blob: cryptoFramework.DataBlob = random.generateRandomSync(length);
      return blob.data;
    } catch (err) {
      throw err as Error;
    }
  }
  throw new Error(t('设备不支持备份加密所需的系统能力'));
}

/** 把 source 复制到 dest 的指定偏移。 */
function copyBytes(dest: Uint8Array, offset: number, source: Uint8Array): void {
  for (let i = 0; i < source.length; i++) {
    dest[offset + i] = source[i];
  }
}

/** 拼接多段字节，用于 header + ciphertext + tag。 */
function concatBytes(parts: Uint8Array[]): Uint8Array {
  let total: number = 0;
  for (let i = 0; i < parts.length; i++) {
    total = total + parts[i].length;
  }
  const out: Uint8Array = new Uint8Array(total);
  let offset: number = 0;
  for (let i = 0; i < parts.length; i++) {
    copyBytes(out, offset, parts[i]);
    offset = offset + parts[i].length;
  }
  return out;
}

/** 大端写 32 位整数（备份格式统一大端）。 */
function writeU32(target: Uint8Array, offset: number, value: number): void {
  target[offset] = Math.floor(value / 16777216) % 256;
  target[offset + 1] = Math.floor(value / 65536) % 256;
  target[offset + 2] = Math.floor(value / 256) % 256;
  target[offset + 3] = value % 256;
}

/** 大端读 32 位整数。 */
function readU32(source: Uint8Array, offset: number): number {
  return source[offset] * 16777216 + source[offset + 1] * 65536
    + source[offset + 2] * 256 + source[offset + 3];
}

/** 常数时间比较 HMAC，降低时序侧信道风险。 */
function equalBytes(left: Uint8Array, right: Uint8Array): boolean {
  if (left.length !== right.length) {
    return false;
  }
  let diff: number = 0;
  for (let i = 0; i < left.length; i++) {
    diff = diff | (left[i] ^ right[i]);
  }
  return diff === 0;
}

/** PBKDF2-SHA256 派生 64 字节：前 32 字节 AES key，后 32 字节 HMAC key。 */
async function deriveKeys(password: string, salt: Uint8Array, iterations: number): Promise<Uint8Array> {
  if (canIUse('SystemCapability.Security.CryptoFramework.Kdf')) {
    try {
      // @SuppressWarnings syscap
      const kdf: cryptoFramework.Kdf = cryptoFramework.createKdf('PBKDF2|SHA256');
      const spec: cryptoFramework.PBKDF2Spec = {
        algName: 'PBKDF2',
        password: password,
        salt: salt,
        iterations: iterations,
        keySize: 64
      };
      // @SuppressWarnings syscap
      const result: cryptoFramework.DataBlob = await kdf.generateSecret(spec);
      return result.data;
    } catch (err) {
      throw err as Error;
    }
  }
  throw new Error(t('设备不支持备份加密所需的系统能力'));
}

/** AES-256-CBC/PKCS7 加密。 */
async function aesEncrypt(key: Uint8Array, iv: Uint8Array, plaintext: Uint8Array): Promise<Uint8Array> {
  if (canIUse('SystemCapability.Security.CryptoFramework.Key.SymKey')) {
    if (canIUse('SystemCapability.Security.CryptoFramework.Cipher')) {
      try {
        // @SuppressWarnings syscap
        const keyGenerator: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('AES256');
        // @SuppressWarnings syscap
        const symKey: cryptoFramework.SymKey = await keyGenerator.convertKey({ data: key });
        // @SuppressWarnings syscap
        const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|CBC|PKCS7');
        const params: cryptoFramework.IvParamsSpec = {
          algName: 'IvParamsSpec',
          iv: { data: iv }
        };
        // @SuppressWarnings syscap
        await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, params);
        // @SuppressWarnings syscap
        const first: cryptoFramework.DataBlob = await cipher.update({ data: plaintext });
        // @SuppressWarnings syscap
        const last: cryptoFramework.DataBlob = await cipher.doFinal(null);
        return concatBytes([first.data, last.data]);
      } catch (err) {
        throw err as Error;
      }
    }
    throw new Error(t('设备不支持备份加密所需的系统能力'));
  }
  throw new Error(t('设备不支持备份加密所需的系统能力'));
}

/** AES-256-CBC/PKCS7 解密。 */
async function aesDecrypt(key: Uint8Array, iv: Uint8Array, ciphertext: Uint8Array): Promise<Uint8Array> {
  if (canIUse('SystemCapability.Security.CryptoFramework.Key.SymKey')) {
    if (canIUse('SystemCapability.Security.CryptoFramework.Cipher')) {
      try {
        // @SuppressWarnings syscap
        const keyGenerator: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('AES256');
        // @SuppressWarnings syscap
        const symKey: cryptoFramework.SymKey = await keyGenerator.convertKey({ data: key });
        // @SuppressWarnings syscap
        const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|CBC|PKCS7');
        const params: cryptoFramework.IvParamsSpec = {
          algName: 'IvParamsSpec',
          iv: { data: iv }
        };
        // @SuppressWarnings syscap
        await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, params);
        // @SuppressWarnings syscap
        const first: cryptoFramework.DataBlob = await cipher.update({ data: ciphertext });
        // @SuppressWarnings syscap
        const last: cryptoFramework.DataBlob = await cipher.doFinal(null);
        return concatBytes([first.data, last.data]);
      } catch (err) {
        throw err as Error;
      }
    }
    throw new Error(t('设备不支持备份加密所需的系统能力'));
  }
  throw new Error(t('设备不支持备份加密所需的系统能力'));
}

/**
 * 加密备份：明文是 serializeVault(accounts)。
 * 输出 = header + ciphertext + HMAC(header+ciphertext)，HMAC 使用派生的后 32 字节密钥。
 */
export async function encryptBackup(password: string, accounts: StoredAccount[]): Promise<Uint8Array> {
  if (password.length < MIN_PASSWORD_LENGTH) {
    throw new Error(t('备份密码至少 ') + MIN_PASSWORD_LENGTH + t(' 位'));
  }
  if (accounts.length === 0) {
    throw new Error(t('当前没有账号可备份'));
  }
  const plaintext: Uint8Array = serializeVault(accounts);
  const salt: Uint8Array = randomBytes(SALT_LENGTH);
  const iv: Uint8Array = randomBytes(IV_LENGTH);
  const keys: Uint8Array = await deriveKeys(password, salt, PBKDF2_ITERATIONS);
  const ciphertext: Uint8Array = await aesEncrypt(keys.slice(0, 32), iv, plaintext);

  const header: Uint8Array = new Uint8Array(HEADER_LENGTH);
  header[0] = MAGIC_0;
  header[1] = MAGIC_1;
  header[2] = MAGIC_2;
  header[3] = MAGIC_3;
  header[4] = FORMAT_VERSION;
  writeU32(header, 5, PBKDF2_ITERATIONS);
  copyBytes(header, 9, salt);
  copyBytes(header, 9 + SALT_LENGTH, iv);
  writeU32(header, 9 + SALT_LENGTH + IV_LENGTH, ciphertext.length);

  const tag: Uint8Array = await deviceHmac('SHA256', keys.slice(32, 64), concatBytes([header, ciphertext]));
  return concatBytes([header, ciphertext, tag]);
}

/**
 * 解密备份：先校验 magic/版本/KDF 参数/长度，再验 HMAC，最后 AES 解密。
 * HMAC 不通过统一报“密码错误或备份文件已损坏”，不区分具体原因。
 */
export async function decryptBackup(password: string, data: Uint8Array): Promise<StoredAccount[]> {
  if (data.length < HEADER_LENGTH + TAG_LENGTH + 1) {
    throw new Error(t('备份文件不完整'));
  }
  if (data[0] !== MAGIC_0 || data[1] !== MAGIC_1 || data[2] !== MAGIC_2 || data[3] !== MAGIC_3) {
    throw new Error(t('不是可识别的 .ahbk 备份文件'));
  }
  if (data[4] !== FORMAT_VERSION) {
    throw new Error(t('备份文件版本不支持'));
  }
  const iterations: number = readU32(data, 5);
  if (iterations < 10000 || iterations > 2000000) {
    throw new Error(t('备份文件 KDF 参数异常'));
  }
  const salt: Uint8Array = data.slice(9, 9 + SALT_LENGTH);
  const iv: Uint8Array = data.slice(9 + SALT_LENGTH, 9 + SALT_LENGTH + IV_LENGTH);
  const cipherLength: number = readU32(data, 9 + SALT_LENGTH + IV_LENGTH);
  const expectedLength: number = HEADER_LENGTH + cipherLength + TAG_LENGTH;
  if (data.length !== expectedLength) {
    throw new Error(t('备份文件长度异常'));
  }
  const ciphertext: Uint8Array = data.slice(HEADER_LENGTH, HEADER_LENGTH + cipherLength);
  const tag: Uint8Array = data.slice(HEADER_LENGTH + cipherLength);
  const header: Uint8Array = data.slice(0, HEADER_LENGTH);

  const keys: Uint8Array = await deriveKeys(password, salt, iterations);
  const actualTag: Uint8Array = await deviceHmac('SHA256', keys.slice(32, 64),
    concatBytes([header, ciphertext]));
  if (!equalBytes(actualTag, tag)) {
    throw new Error(t('密码错误或备份文件已损坏'));
  }
  const plaintext: Uint8Array = await aesDecrypt(keys.slice(0, 32), iv, ciphertext);
  return deserializeVault(plaintext);
}
