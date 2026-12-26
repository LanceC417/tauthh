/**
 * TauthH 核心算法模块（纯 TS，不依赖任何 HarmonyOS API）
 *
 * 设计目标：
 * - 可被 ArkTS 工程直接 import（.ts 文件）；
 * - 同时可被 Node 直接执行测试（Node 26 原生类型剥离）；
 * - HMAC 通过参数注入（设备侧用 cryptoFramework，测试侧用 node:crypto）。
 *
 * 覆盖：Base32 / Base64 编解码、RFC 4226 HOTP、RFC 6238 TOTP、
 *       otpauth:// URI 解析与生成、Google Authenticator 迁移二维码解析、
 *       迁移导入（otpauth 文本批量、Google 多页批次、Aegis 明文/加密保险库、
 *       2FAS 明文/加密备份、Bitwarden Authenticator JSON/CSV、Ente 明文/加密探测）。
 *
 * 模块地图（按文件内顺序）：
 *   1. 通用校验 / Base32 / Base64 / UTF-8
 *   2. HOTP / TOTP（HMAC 由调用方注入，便于 Node 测试）
 *   3. otpauth:// 解析与生成
 *   4. Google Authenticator 迁移 protobuf 解析
 *   5. 账号模型（AccountRecord / StoredAccount）
 *   6. 二进制元数据与备份载荷序列化
 *   7. 迁移导入（文本 / Google 批次 / Aegis；Aegis 加密原语由设备侧注入）
 *   8. 迁移导入：2FAS / Bitwarden / Ente（PBKDF2 / AES-GCM 原语由设备侧注入）
 *
 * 这个文件不依赖任何 HarmonyOS API，可以直接用 Node 跑测试。
 */
import { t } from './localeText.ts';

const BASE32_ALPHABET: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
const BASE64_ALPHABET: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

export interface OtpConfig {
  secret: Uint8Array;
  algorithm: string; // 'SHA1' | 'SHA256' | 'SHA512'
  digits: number;    // 6 | 7 | 8
  period: number;    // 秒，通常 30
}

export interface ParsedOtpAuth {
  type: string;      // 'totp' | 'hotp'
  issuer: string;
  account: string;
  secretBase32: string;
  secret: Uint8Array;
  algorithm: string;
  digits: number;
  period: number;
  counter: number;
}

export interface GoogleMigrationResult {
  accounts: ParsedOtpAuth[];
  /** 本页里无法导入的账号（算法 / 位数 / 类型不支持或缺少密钥）；不影响同页其余账号。 */
  skipped: ImportSkip[];
  version: number;
  batchSize: number;
  batchIndex: number;
  batchId: number;
}

interface QueryParam {
  key: string;
  value: string;
}

interface ProtoField {
  number: number;
  wire: number;
}

/* #region 通用校验与编码 */
// ---------------------------------------------------------------------------
// 通用校验
// ---------------------------------------------------------------------------

export function normalizeAlgorithm(value: string): string {
  const v: string = value.toUpperCase();
  if (v === 'SHA1' || v === 'SHA256' || v === 'SHA512') {
    return v;
  }
  throw new Error(t('不支持的算法: ') + value);
}

export function validateOtpConfig(config: OtpConfig): void {
  if (config.secret.length === 0) {
    throw new Error(t('密钥不能为空'));
  }
  normalizeAlgorithm(config.algorithm);
  if (config.digits < 6 || config.digits > 8) {
    throw new Error(t('验证码位数必须是 6/7/8'));
  }
  if (config.period < 1 || config.period > 3600) {
    throw new Error(t('周期必须是 1-3600 秒'));
  }
}

// ---------------------------------------------------------------------------
// Base32（RFC 4648，otpauth 惯例不加填充）
// ---------------------------------------------------------------------------

/** Base32 解码：忽略 =、空格、连字符和换行；遇到非法字符直接抛错。 */
export function base32Decode(input: string): Uint8Array {
  const upper: string = input.toUpperCase();
  let cleaned: string = '';
  for (let i = 0; i < upper.length; i++) {
    const c: string = upper.charAt(i);
    if (c === '=' || c === ' ' || c === '-' || c === '\t' || c === '\r' || c === '\n') {
      continue;
    }
    cleaned = cleaned + c;
  }
  const out: number[] = [];
  let buffer: number = 0;
  let bits: number = 0;
  for (let i = 0; i < cleaned.length; i++) {
    const ch: string = cleaned.charAt(i);
    const idx: number = BASE32_ALPHABET.indexOf(ch);
    if (idx < 0) {
      throw new Error(t('Base32 含非法字符: ') + ch);
    }
    buffer = ((buffer << 5) | idx) & 0x1fff;
    bits = bits + 5;
    if (bits >= 8) {
      bits = bits - 8;
      out.push((buffer >> bits) & 0xff);
    }
  }
  const result: Uint8Array = new Uint8Array(out.length);
  for (let i = 0; i < out.length; i++) {
    result[i] = out[i];
  }
  return result;
}

/** Base32 编码（RFC 4648，不带 = 填充，符合 otpauth 惯例）。 */
export function base32Encode(bytes: Uint8Array): string {
  let out: string = '';
  let buffer: number = 0;
  let bits: number = 0;
  for (let i = 0; i < bytes.length; i++) {
    buffer = ((buffer << 8) | bytes[i]) & 0xffff;
    bits = bits + 8;
    while (bits >= 5) {
      bits = bits - 5;
      out = out + BASE32_ALPHABET.charAt((buffer >> bits) & 0x1f);
    }
  }
  if (bits > 0) {
    out = out + BASE32_ALPHABET.charAt((buffer << (5 - bits)) & 0x1f);
  }
  return out;
}

// ---------------------------------------------------------------------------
// Base64（兼容标准与 URL-safe；用于 Google 迁移二维码）
// ---------------------------------------------------------------------------

/** Base64 解码：同时兼容标准 +/ 与 URL-safe -_，忽略空白和 =。 */
export function base64Decode(input: string): Uint8Array {
  let cleaned: string = '';
  for (let i = 0; i < input.length; i++) {
    const c: string = input.charAt(i);
    if (c === ' ' || c === '\t' || c === '\r' || c === '\n' || c === '=') {
      continue;
    }
    if (c === '-') {
      cleaned = cleaned + '+';
    } else if (c === '_') {
      cleaned = cleaned + '/';
    } else {
      cleaned = cleaned + c;
    }
  }
  if (cleaned.length % 4 === 1) {
    throw new Error(t('Base64 长度非法'));
  }
  const out: number[] = [];
  let buffer: number = 0;
  let bits: number = 0;
  for (let i = 0; i < cleaned.length; i++) {
    const v: number = BASE64_ALPHABET.indexOf(cleaned.charAt(i));
    if (v < 0) {
      throw new Error(t('Base64 含非法字符: ') + cleaned.charAt(i));
    }
    buffer = ((buffer << 6) | v) & 0xffff;
    bits = bits + 6;
    if (bits >= 8) {
      bits = bits - 8;
      out.push((buffer >> bits) & 0xff);
    }
  }
  const result: Uint8Array = new Uint8Array(out.length);
  for (let i = 0; i < out.length; i++) {
    result[i] = out[i];
  }
  return result;
}

// ---------------------------------------------------------------------------
// UTF-8 解码（protobuf 字符串字段用；ArkTS 中不依赖 TextDecoder）
// ---------------------------------------------------------------------------

export function utf8Decode(bytes: Uint8Array): string {
  let out: string = '';
  let i: number = 0;
  while (i < bytes.length) {
    const b: number = bytes[i];
    if (b < 0x80) {
      out = out + String.fromCharCode(b);
      i = i + 1;
    } else if (b < 0xe0) {
      out = out + String.fromCharCode(((b & 0x1f) << 6) | (bytes[i + 1] & 0x3f));
      i = i + 2;
    } else if (b < 0xf0) {
      out = out + String.fromCharCode(((b & 0x0f) << 12) | ((bytes[i + 1] & 0x3f) << 6) | (bytes[i + 2] & 0x3f));
      i = i + 3;
    } else {
      const cp: number = ((b & 0x07) << 18) | ((bytes[i + 1] & 0x3f) << 12)
        | ((bytes[i + 2] & 0x3f) << 6) | (bytes[i + 3] & 0x3f);
      const v: number = cp - 0x10000;
      out = out + String.fromCharCode(0xd800 + (v >> 10));
      out = out + String.fromCharCode(0xdc00 + (v & 0x3ff));
      i = i + 4;
    }
  }
  return out;
}

/* #endregion */

/* #region HOTP / TOTP */
// ---------------------------------------------------------------------------
// HOTP / TOTP（RFC 4226 / RFC 6238）
// hmacFn 由调用方注入，签名：(algorithm, key, message) => Promise<Uint8Array>
// ---------------------------------------------------------------------------

function padCode(value: number, digits: number): string {
  let text: string = String(value);
  while (text.length < digits) {
    text = '0' + text;
  }
  return text;
}

/**
 * RFC 4226 HOTP：HMAC → 动态截断 → mod 10^digits。
 * hmacFn 由调用方注入（设备侧 cryptoFramework，测试侧 node:crypto）。
 */
export async function generateHOTP(
  config: OtpConfig,
  counter: number,
  hmacFn: (algorithm: string, key: Uint8Array, message: Uint8Array) => Promise<Uint8Array>
): Promise<string> {
  validateOtpConfig(config);
  if (!(counter >= 0) || Math.floor(counter) !== counter) {
    throw new Error(t('HOTP 计数器必须是非负整数'));
  }
  if (counter > 9007199254740991) {
    throw new Error(t('HOTP 计数器超出安全范围'));
  }
  const message: Uint8Array = new Uint8Array(8);
  let rest: number = counter;
  for (let i = 7; i >= 0; i--) {
    message[i] = rest % 256;
    rest = Math.floor(rest / 256);
  }
  const hash: Uint8Array = await hmacFn(config.algorithm, config.secret, message);
  if (hash.length < 20) {
    throw new Error(t('HMAC 结果长度异常'));
  }
  const offset: number = hash[hash.length - 1] & 0x0f;
  if (offset + 4 > hash.length) {
    throw new Error(t('HMAC 截断越界'));
  }
  const binary: number = (hash[offset] & 0x7f) * 16777216
    + (hash[offset + 1] & 0xff) * 65536
    + (hash[offset + 2] & 0xff) * 256
    + (hash[offset + 3] & 0xff);
  const modulus: number = Math.pow(10, config.digits);
  return padCode(binary % modulus, config.digits);
}

/** 当前时间对应的 TOTP 计数器：floor(ms / 1000 / period)。 */
export function totpCounter(timeMs: number, period: number): number {
  if (!(timeMs >= 0)) {
    throw new Error(t('时间戳非法'));
  }
  if (period < 1) {
    throw new Error(t('周期非法'));
  }
  return Math.floor(timeMs / 1000 / period);
}

/** 当前周期剩余整秒数（用于卡片文字）。 */
export function secondsRemaining(timeMs: number, period: number): number {
  if (period < 1) {
    throw new Error(t('周期非法'));
  }
  const elapsed: number = Math.floor(timeMs / 1000) % period;
  return period - elapsed;
}

/** 浮点剩余秒数：倒计时环逐帧动画用，窗口边界回满整个周期。 */
export function secondsRemainingFloat(timeMs: number, period: number): number {
  if (period < 1) {
    throw new Error(t('周期非法'));
  }
  const elapsed: number = (timeMs / 1000) % period;
  return period - elapsed;
}

/** RFC 6238 TOTP：用时间计数器调用 HOTP。 */
export async function generateTOTP(
  config: OtpConfig,
  timeMs: number,
  hmacFn: (algorithm: string, key: Uint8Array, message: Uint8Array) => Promise<Uint8Array>
): Promise<string> {
  return generateHOTP(config, totpCounter(timeMs, config.period), hmacFn);
}

/* #endregion */

/* #region otpauth URI */
// ---------------------------------------------------------------------------
// otpauth:// URI
// ---------------------------------------------------------------------------

function decodePart(value: string): string {
  try {
    return decodeURIComponent(value);
  } catch (e) {
    return value;
  }
}

function decodeQueryValue(value: string): string {
  const replaced: string = value.split('+').join(' ');
  return decodePart(replaced);
}

function parseQuery(query: string): QueryParam[] {
  const params: QueryParam[] = [];
  if (query.length === 0) {
    return params;
  }
  const pairs: string[] = query.split('&');
  for (let i = 0; i < pairs.length; i++) {
    const pair: string = pairs[i];
    if (pair.length === 0) {
      continue;
    }
    const eq: number = pair.indexOf('=');
    if (eq < 0) {
      params.push({ key: decodePart(pair), value: '' });
    } else {
      params.push({
        key: decodePart(pair.substring(0, eq)),
        value: decodeQueryValue(pair.substring(eq + 1))
      });
    }
  }
  return params;
}

function findParam(params: QueryParam[], key: string): string {
  const lower: string = key.toLowerCase();
  for (let i = 0; i < params.length; i++) {
    if (params[i].key.toLowerCase() === lower) {
      return params[i].value;
    }
  }
  return '';
}

function hasParam(params: QueryParam[], key: string): boolean {
  const lower: string = key.toLowerCase();
  for (let i = 0; i < params.length; i++) {
    if (params[i].key.toLowerCase() === lower) {
      return true;
    }
  }
  return false;
}

/** 解析 otpauth://totp|hotp/...：strict 模式拒绝未知参数、重复参数、越界配置和空密钥。 */
function parseOtpAuthUriInternal(uri: string, strict: boolean): ParsedOtpAuth {
  const text: string = uri.trim();
  const prefix: string = 'otpauth://';
  if (text.indexOf(prefix) !== 0) {
    throw new Error(t('不是 otpauth:// 链接'));
  }
  const rest: string = text.substring(prefix.length);
  const queryIndex: number = rest.indexOf('?');
  const pathPart: string = queryIndex >= 0 ? rest.substring(0, queryIndex) : rest;
  const query: string = queryIndex >= 0 ? rest.substring(queryIndex + 1) : '';

  const slash: number = pathPart.indexOf('/');
  if (slash < 0) {
    throw new Error(t('otpauth 链接缺少标签'));
  }
  const type: string = decodePart(pathPart.substring(0, slash)).toLowerCase();
  if (type !== 'totp' && type !== 'hotp') {
    throw new Error(t('不支持的 OTP 类型: ') + type);
  }
  const label: string = decodePart(pathPart.substring(slash + 1));

  let issuer: string = '';
  let account: string = label;
  const colon: number = label.indexOf(':');
  if (colon >= 0) {
    issuer = label.substring(0, colon).trim();
    account = label.substring(colon + 1).trim();
  }

  const params: QueryParam[] = parseQuery(query);
  if (strict) {
    const allowedParams: string[] = ['secret', 'issuer', 'algorithm', 'digits', 'period', 'counter', 'image'];
    const seenParams: string[] = [];
    for (let i = 0; i < params.length; i++) {
      const key: string = params[i].key.toLowerCase();
      if (allowedParams.indexOf(key) < 0) {
        throw new Error(t('不支持的 otpauth 参数: ') + params[i].key);
      }
      if (seenParams.indexOf(key) >= 0) {
        throw new Error(t('otpauth 参数重复: ') + params[i].key);
      }
      seenParams.push(key);
    }
  }
  if (hasParam(params, 'issuer')) {
    const issuerParam: string = findParam(params, 'issuer').trim();
    if (issuerParam.length > 0) {
      issuer = issuerParam;
    }
  }
  const secretParam: string = findParam(params, 'secret');
  if (secretParam.length === 0) {
    throw new Error(t('otpauth 链接缺少 secret'));
  }
  if (account.length === 0) {
    account = issuer.length > 0 ? issuer : '未命名账号';
  }

  let algorithm: string = 'SHA1';
  if (hasParam(params, 'algorithm')) {
    algorithm = normalizeAlgorithm(findParam(params, 'algorithm'));
  }
  const integerPattern: RegExp = /^\d+$/;
  let digits: number = 6;
  if (hasParam(params, 'digits')) {
    const rawDigits: string = findParam(params, 'digits').trim();
    const digitsValue: number = Number(rawDigits);
    const validDigits: boolean = integerPattern.test(rawDigits) && digitsValue >= 6 && digitsValue <= 8;
    if (strict && !validDigits) {
      throw new Error(t('验证码位数不支持: ') + rawDigits + t('（仅支持 6/7/8）'));
    }
    if (validDigits) {
      digits = digitsValue;
    }
  }
  let period: number = 30;
  if (type === 'totp' && hasParam(params, 'period')) {
    const rawPeriod: string = findParam(params, 'period').trim();
    const periodValue: number = Number(rawPeriod);
    const validPeriod: boolean = integerPattern.test(rawPeriod) && periodValue >= 1 && periodValue <= 3600;
    if (strict && !validPeriod) {
      throw new Error(t('验证码周期不支持: ') + rawPeriod + t('（仅支持 1-3600 秒）'));
    }
    if (validPeriod) {
      period = periodValue;
    }
  }
  let counter: number = 0;
  if (type === 'hotp' && hasParam(params, 'counter')) {
    const rawCounter: string = findParam(params, 'counter').trim();
    const counterValue: number = Number(rawCounter);
    const validCounter: boolean = integerPattern.test(rawCounter) && counterValue <= 2147483647;
    if (strict && !validCounter) {
      throw new Error(t('HOTP 计数器不支持: ') + rawCounter);
    }
    if (validCounter) {
      counter = counterValue;
    }
  }

  const secret: Uint8Array = base32Decode(secretParam);
  if (strict) {
    if (secret.length === 0) {
      throw new Error(t('otpauth 密钥为空或不是合法的 Base32'));
    }
    if (secret.length > IMPORT_MAX_SECRET_BYTES) {
      throw new Error(t('otpauth 密钥过长（超过 ') + String(IMPORT_MAX_SECRET_BYTES) + t(' 字节）'));
    }
  }
  return {
    type: type,
    issuer: issuer,
    account: account,
    secretBase32: base32Encode(secret),
    secret: secret,
    algorithm: algorithm,
    digits: digits,
    period: period,
    counter: counter
  };
}

/** 宽松解析：保留历史行为，供已有页面使用。 */
export function parseOtpAuthUri(uri: string): ParsedOtpAuth {
  return parseOtpAuthUriInternal(uri, false);
}

/** 严格解析：供迁移导入使用，拒绝未知/重复参数和越界配置。 */
export function parseOtpAuthUriStrict(uri: string): ParsedOtpAuth {
  return parseOtpAuthUriInternal(uri, true);
}

/** 生成 otpauth:// 链接（导出二维码/剪贴板用）。 */
export function buildOtpAuthUri(parsed: ParsedOtpAuth): string {
  const label: string = parsed.issuer.length > 0
    ? parsed.issuer + ':' + parsed.account
    : parsed.account;
  let query: string = 'secret=' + encodeURIComponent(parsed.secretBase32);
  if (parsed.issuer.length > 0) {
    query = query + '&issuer=' + encodeURIComponent(parsed.issuer);
  }
  query = query + '&algorithm=' + encodeURIComponent(parsed.algorithm);
  query = query + '&digits=' + encodeURIComponent(String(parsed.digits));
  if (parsed.type === 'hotp') {
    query = query + '&counter=' + encodeURIComponent(String(parsed.counter));
  } else {
    query = query + '&period=' + encodeURIComponent(String(parsed.period));
  }
  return 'otpauth://' + parsed.type + '/' + encodeURIComponent(label) + '?' + query;
}

/* #endregion */

/* #region Google 迁移解析 */
// ---------------------------------------------------------------------------
// Protobuf 读取（只读，够用即可）
// ---------------------------------------------------------------------------

class ProtoReader {
  private data: Uint8Array;
  private pos: number;

  constructor(data: Uint8Array) {
    this.data = data;
    this.pos = 0;
  }

  hasMore(): boolean {
    return this.pos < this.data.length;
  }

  readVarint(): number {
    let result: number = 0;
    let shift: number = 0;
    while (true) {
      if (this.pos >= this.data.length) {
        throw new Error(t('protobuf 数据截断'));
      }
      const byte: number = this.data[this.pos];
      this.pos = this.pos + 1;
      result = result + (byte & 0x7f) * Math.pow(2, shift);
      if ((byte & 0x80) === 0) {
        return result;
      }
      shift = shift + 7;
      if (shift > 63) {
        throw new Error(t('protobuf varint 过长'));
      }
    }
  }

  readField(): ProtoField {
    const tag: number = this.readVarint();
    const field: ProtoField = { number: Math.floor(tag / 8), wire: tag % 8 };
    return field;
  }

  readBytes(): Uint8Array {
    const len: number = this.readVarint();
    if (this.pos + len > this.data.length) {
      throw new Error(t('protobuf 长度越界'));
    }
    const out: Uint8Array = this.data.slice(this.pos, this.pos + len);
    this.pos = this.pos + len;
    return out;
  }

  readString(): string {
    return utf8Decode(this.readBytes());
  }

  skip(wire: number): void {
    if (wire === 0) {
      this.readVarint();
    } else if (wire === 1) {
      this.pos = this.pos + 8;
    } else if (wire === 2) {
      this.readBytes();
    } else if (wire === 5) {
      this.pos = this.pos + 4;
    } else {
      throw new Error(t('不支持的 protobuf wire type: ') + String(wire));
    }
    if (this.pos > this.data.length) {
      throw new Error(t('protobuf 数据截断'));
    }
  }
}

// Google Authenticator MigrationPayload 的枚举映射
function gaAlgorithm(value: number): string {
  if (value === 0 || value === 1) {
    return 'SHA1';
  }
  if (value === 2) {
    return 'SHA256';
  }
  if (value === 3) {
    return 'SHA512';
  }
  throw new Error(t('Google 迁移数据包含不支持的算法: ') + String(value));
}

function gaDigits(value: number): number {
  if (value === 0 || value === 1) {
    return 6;
  }
  if (value === 2) {
    return 8;
  }
  throw new Error(t('Google 迁移数据包含不支持的位数: ') + String(value));
}

function gaType(value: number): string {
  if (value === 1) {
    return 'hotp';
  }
  if (value === 0 || value === 2) {
    return 'totp';
  }
  throw new Error(t('Google 迁移数据包含不支持的类型: ') + String(value));
}

/** 读取一条迁移账号：数据本身截断直接抛错；仅仅是不支持时记入 skipped。 */
function readMigrationAccount(data: Uint8Array, accounts: ParsedOtpAuth[], skipped: ImportSkip[]): void {
  const reader: ProtoReader = new ProtoReader(data);
  let secret: Uint8Array = new Uint8Array(0);
  let name: string = '';
  let issuer: string = '';
  let algorithmValue: number = 0;
  let digitsValue: number = 0;
  let typeValue: number = 0;
  let counterValue: number = 0;

  while (reader.hasMore()) {
    const field: ProtoField = reader.readField();
    if (field.number === 1 && field.wire === 2) {
      secret = reader.readBytes();
    } else if (field.number === 2 && field.wire === 2) {
      name = reader.readString();
    } else if (field.number === 3 && field.wire === 2) {
      issuer = reader.readString();
    } else if (field.number === 4 && field.wire === 0) {
      algorithmValue = reader.readVarint();
    } else if (field.number === 5 && field.wire === 0) {
      digitsValue = reader.readVarint();
    } else if (field.number === 6 && field.wire === 0) {
      typeValue = reader.readVarint();
    } else if (field.number === 7 && field.wire === 0) {
      counterValue = reader.readVarint();
    } else {
      reader.skip(field.wire);
    }
  }

  let accountName: string = name;
  if (accountName.length === 0) {
    accountName = issuer.length > 0 ? issuer : '未命名账号';
  }
  try {
    if (secret.length === 0) {
      throw new Error(t('Google 迁移账号缺少 secret'));
    }
    accounts.push({
      type: gaType(typeValue),
      issuer: issuer,
      account: accountName,
      secretBase32: base32Encode(secret),
      secret: secret,
      algorithm: gaAlgorithm(algorithmValue),
      digits: gaDigits(digitsValue),
      period: 30,
      counter: counterValue
    });
  } catch (err) {
    const label: string = issuer.length > 0 && issuer !== accountName ? issuer + ' · ' + accountName : accountName;
    skipped.push({
      source: t('Google Authenticator 迁移二维码'),
      name: sanitizeImportedName(label),
      reason: (err as Error).message
    });
  }
}

/** 解析 Google Authenticator 迁移二维码里的 protobuf（otpauth-migration://）。 */
export function parseGoogleMigrationPayload(base64Data: string): GoogleMigrationResult {
  const bytes: Uint8Array = base64Decode(base64Data);
  const reader: ProtoReader = new ProtoReader(bytes);
  const accounts: ParsedOtpAuth[] = [];
  const skipped: ImportSkip[] = [];
  let version: number = 0;
  let batchSize: number = 0;
  let batchIndex: number = 0;
  let batchId: number = 0;

  while (reader.hasMore()) {
    const field: ProtoField = reader.readField();
    if (field.number === 1 && field.wire === 2) {
      readMigrationAccount(reader.readBytes(), accounts, skipped);
    } else if (field.number === 2 && field.wire === 0) {
      version = reader.readVarint();
    } else if (field.number === 3 && field.wire === 0) {
      batchSize = reader.readVarint();
    } else if (field.number === 4 && field.wire === 0) {
      batchIndex = reader.readVarint();
    } else if (field.number === 5 && field.wire === 0) {
      batchId = reader.readVarint();
    } else {
      reader.skip(field.wire);
    }
  }

  return {
    accounts: accounts,
    skipped: skipped,
    version: version,
    batchSize: batchSize,
    batchIndex: batchIndex,
    batchId: batchId
  };
}

/** 解析完整的 otpauth-migration:// 链接，取出 data 参数再走 protobuf。 */
export function parseGoogleMigrationUri(uri: string): GoogleMigrationResult {
  const text: string = uri.trim();
  if (text.indexOf('otpauth-migration://') !== 0) {
    throw new Error(t('不是 Google Authenticator 迁移链接'));
  }
  const queryIndex: number = text.indexOf('?');
  if (queryIndex < 0) {
    throw new Error(t('迁移链接缺少参数'));
  }
  const query: string = text.substring(queryIndex + 1);
  const params: QueryParam[] = parseQuery(query);
  // parseQuery 按表单规则把加号变成空格；data 是 Base64，未转义的加号要还原，否则密钥会悄悄错位。
  const dataParam: string = findParam(params, 'data').split(' ').join('+');
  if (dataParam.length === 0) {
    throw new Error(t('迁移链接缺少 data 参数'));
  }
  return parseGoogleMigrationPayload(dataParam);
}

/* #endregion */

/* #region 编码工具 */
// ---------------------------------------------------------------------------
// UTF-8 编码（UTF-8 解码见上方 utf8Decode）
// ---------------------------------------------------------------------------

export function utf8Encode(text: string): Uint8Array {
  const out: number[] = [];
  let i: number = 0;
  while (i < text.length) {
    let cp: number = text.charCodeAt(i);
    if (cp >= 0xd800 && cp <= 0xdbff && i + 1 < text.length) {
      const low: number = text.charCodeAt(i + 1);
      if (low >= 0xdc00 && low <= 0xdfff) {
        cp = 0x10000 + ((cp - 0xd800) << 10) + (low - 0xdc00);
        i = i + 1;
      }
    }
    i = i + 1;
    if (cp < 0x80) {
      out.push(cp);
    } else if (cp < 0x800) {
      out.push(0xc0 | (cp >> 6));
      out.push(0x80 | (cp & 0x3f));
    } else if (cp < 0x10000) {
      out.push(0xe0 | (cp >> 12));
      out.push(0x80 | ((cp >> 6) & 0x3f));
      out.push(0x80 | (cp & 0x3f));
    } else {
      out.push(0xf0 | (cp >> 18));
      out.push(0x80 | ((cp >> 12) & 0x3f));
      out.push(0x80 | ((cp >> 6) & 0x3f));
      out.push(0x80 | (cp & 0x3f));
    }
  }
  return new Uint8Array(out);
}

// ---------------------------------------------------------------------------
// 十六进制（用于把二进制元数据存进 Asset Store 的字符串属性）
// ---------------------------------------------------------------------------

const HEX_DIGITS: string = '0123456789abcdef';

export function hexEncode(bytes: Uint8Array): string {
  let out: string = '';
  for (let i = 0; i < bytes.length; i++) {
    const value: number = bytes[i];
    out = out + HEX_DIGITS.charAt(value >> 4) + HEX_DIGITS.charAt(value & 0x0f);
  }
  return out;
}

export function hexDecode(text: string): Uint8Array {
  if (text.length % 2 !== 0) {
    throw new Error(t('十六进制字符串长度非法'));
  }
  const out: Uint8Array = new Uint8Array(text.length / 2);
  for (let i = 0; i < out.length; i++) {
    const high: number = HEX_DIGITS.indexOf(text.charAt(i * 2).toLowerCase());
    const low: number = HEX_DIGITS.indexOf(text.charAt(i * 2 + 1).toLowerCase());
    if (high < 0 || low < 0) {
      throw new Error(t('十六进制字符串含非法字符'));
    }
    out[i] = high * 16 + low;
  }
  return out;
}

/* #endregion */

/* #region 账号模型 */
// ---------------------------------------------------------------------------
// 账号模型
// ---------------------------------------------------------------------------

export interface AccountRecord {
  id: string;
  issuer: string;
  account: string;
  algorithm: string; // SHA1 | SHA256 | SHA512
  digits: number;    // 6 | 7 | 8
  period: number;    // 秒
  type: string;      // totp | hotp
  counter: number;
  sortOrder: number;
  iconKey: string;
  createdAt: number; // 毫秒时间戳
}

export interface StoredAccount {
  record: AccountRecord;
  secret: Uint8Array;
}

/** 生成账号 id：时间戳 + 随机数转 36 进制，够短且本机唯一。 */
export function generateAccountId(nowMs: number, random: number): string {
  return 'a' + Math.floor(nowMs).toString(36) + Math.floor(random * 100000000).toString(36);
}

/** 校验账号元数据（写入/读取/恢复前都会调用）。 */
export function validateAccountRecord(record: AccountRecord): void {
  if (record.id.length === 0) {
    throw new Error(t('账号 id 不能为空'));
  }
  if (record.account.length === 0 && record.issuer.length === 0) {
    throw new Error(t('账号名称不能为空'));
  }
  normalizeAlgorithm(record.algorithm);
  if (record.digits < 6 || record.digits > 8) {
    throw new Error(t('验证码位数必须是 6/7/8'));
  }
  if (record.period < 1 || record.period > 3600) {
    throw new Error(t('周期必须是 1-3600 秒'));
  }
  if (record.type !== 'totp' && record.type !== 'hotp') {
    throw new Error(t('OTP 类型必须是 totp 或 hotp'));
  }
  if (!(record.counter >= 0) || Math.floor(record.counter) !== record.counter) {
    throw new Error(t('HOTP 计数器必须是非负整数'));
  }
  if (!(record.sortOrder >= 0)) {
    throw new Error(t('排序值不能为负'));
  }
}

/* #endregion */

/* #region 二进制与备份载荷 */
// ---------------------------------------------------------------------------
// 二进制读写（本地存储与加密备份共用）
// ---------------------------------------------------------------------------

class ByteWriter {
  private bytes: number[] = [];

  writeU8(value: number): void {
    this.bytes.push(value & 0xff);
  }

  writeU32(value: number): void {
    const n: number = Math.floor(value) % 4294967296;
    this.bytes.push(Math.floor(n / 16777216) % 256);
    this.bytes.push(Math.floor(n / 65536) % 256);
    this.bytes.push(Math.floor(n / 256) % 256);
    this.bytes.push(n % 256);
  }

  writeString(value: string): void {
    this.writeBytes(utf8Encode(value));
  }

  writeBytes(data: Uint8Array): void {
    this.writeU32(data.length);
    for (let i = 0; i < data.length; i++) {
      this.bytes.push(data[i]);
    }
  }

  toBytes(): Uint8Array {
    return new Uint8Array(this.bytes);
  }
}

class ByteReader {
  private data: Uint8Array;
  private pos: number = 0;

  constructor(data: Uint8Array) {
    this.data = data;
    this.pos = 0;
  }

  readU8(): number {
    if (this.pos >= this.data.length) {
      throw new Error(t('二进制数据截断'));
    }
    const value: number = this.data[this.pos];
    this.pos = this.pos + 1;
    return value;
  }

  readU32(): number {
    const a: number = this.readU8();
    const b: number = this.readU8();
    const c: number = this.readU8();
    const d: number = this.readU8();
    return a * 16777216 + b * 65536 + c * 256 + d;
  }

  readString(): string {
    return utf8Decode(this.readBytes());
  }

  readBytes(): Uint8Array {
    const len: number = this.readU32();
    if (this.pos + len > this.data.length) {
      throw new Error(t('二进制数据长度越界'));
    }
    const out: Uint8Array = this.data.slice(this.pos, this.pos + len);
    this.pos = this.pos + len;
    return out;
  }

  remaining(): number {
    return this.data.length - this.pos;
  }
}

const METADATA_MAGIC_1: number = 0x41;
const METADATA_MAGIC_2: number = 0x48;
const METADATA_VERSION: number = 1;
const VAULT_MAGIC: number = 0x56;
const VAULT_VERSION: number = 1;

// 元数据只存"非密钥"信息；种子单独放在 Asset 的 SECRET 字段。
/** 元数据二进制编码：只存非密钥字段，版本号便于以后扩展。 */
export function encodeMetadata(record: AccountRecord): Uint8Array {
  validateAccountRecord(record);
  const writer: ByteWriter = new ByteWriter();
  writer.writeU8(METADATA_MAGIC_1);
  writer.writeU8(METADATA_MAGIC_2);
  writer.writeU8(METADATA_VERSION);
  writer.writeString(record.id);
  writer.writeString(record.issuer);
  writer.writeString(record.account);
  writer.writeString(normalizeAlgorithm(record.algorithm));
  writer.writeU8(record.digits);
  writer.writeU32(record.period);
  writer.writeU8(record.type === 'hotp' ? 1 : 0);
  writer.writeU32(record.counter);
  writer.writeU32(record.sortOrder);
  writer.writeString(record.iconKey);
  writer.writeU32(Math.floor(record.createdAt / 1000));
  return writer.toBytes();
}

/** 元数据解码：校验 magic/version 后再读取字段，最后由 validateAccountRecord 兜底。 */
export function decodeMetadata(bytes: Uint8Array): AccountRecord {
  const reader: ByteReader = new ByteReader(bytes);
  if (reader.readU8() !== METADATA_MAGIC_1 || reader.readU8() !== METADATA_MAGIC_2) {
    throw new Error(t('账号元数据格式不正确'));
  }
  const version: number = reader.readU8();
  if (version !== METADATA_VERSION) {
    throw new Error(t('账号元数据版本不支持: ') + String(version));
  }
  const record: AccountRecord = {
    id: reader.readString(),
    issuer: reader.readString(),
    account: reader.readString(),
    algorithm: normalizeAlgorithm(reader.readString()),
    digits: reader.readU8(),
    period: reader.readU32(),
    type: reader.readU8() === 1 ? 'hotp' : 'totp',
    counter: reader.readU32(),
    sortOrder: reader.readU32(),
    iconKey: reader.readString(),
    createdAt: reader.readU32() * 1000
  };
  validateAccountRecord(record);
  return record;
}

export function encodeMetadataHex(record: AccountRecord): string {
  return hexEncode(encodeMetadata(record));
}

export function decodeMetadataHex(text: string): AccountRecord {
  return decodeMetadata(hexDecode(text));
}

// 加密备份的明文载荷：magic | version | count | (metadata, secret)*
/** 备份明文载荷：magic | version | count | (metadata, secret)*。 */
export function serializeVault(accounts: StoredAccount[]): Uint8Array {
  const writer: ByteWriter = new ByteWriter();
  writer.writeU8(VAULT_MAGIC);
  writer.writeU8(VAULT_VERSION);
  writer.writeU32(accounts.length);
  for (let i = 0; i < accounts.length; i++) {
    writer.writeBytes(encodeMetadata(accounts[i].record));
    writer.writeBytes(accounts[i].secret);
  }
  return writer.toBytes();
}

/** 备份明文反序列化：逐条解码元数据/种子，并检查末尾无多余内容。 */
export function deserializeVault(bytes: Uint8Array): StoredAccount[] {
  const reader: ByteReader = new ByteReader(bytes);
  if (reader.readU8() !== VAULT_MAGIC) {
    throw new Error(t('备份数据格式不正确'));
  }
  const version: number = reader.readU8();
  if (version !== VAULT_VERSION) {
    throw new Error(t('备份数据版本不支持: ') + String(version));
  }
  const count: number = reader.readU32();
  if (count > 10000) {
    throw new Error(t('备份账号数量异常'));
  }
  const accounts: StoredAccount[] = [];
  for (let i = 0; i < count; i++) {
    const record: AccountRecord = decodeMetadata(reader.readBytes());
    const secret: Uint8Array = reader.readBytes();
    if (secret.length === 0) {
      throw new Error(t('备份数据包含空密钥'));
    }
    accounts.push({ record: record, secret: secret });
  }
  if (reader.remaining() !== 0) {
    throw new Error(t('备份数据末尾存在多余内容'));
  }
  return accounts;
}
/* #endregion */

/* #region 迁移导入 */
// ---------------------------------------------------------------------------
// 迁移导入：otpauth 文本 / Google Authenticator 批次 / Aegis 明文与加密保险库
//
// 设计约束：
// - 纯 TS，不依赖 HarmonyOS API；Aegis 的 scrypt / AES-GCM 由设备侧适配器注入；
// - 不支持的来源必须显式报错或记为“跳过/不支持”，绝不静默变成默认 TOTP；
// - 所有大小、行数、条目数、密钥长度上限都在这一层兜底，UI 只负责展示与确认。
// ---------------------------------------------------------------------------

export const IMPORT_MAX_TEXT_CHARS: number = 1024 * 1024;
export const IMPORT_MAX_LINES: number = 20000;
export const IMPORT_MAX_ITEMS: number = 1000;
export const IMPORT_MAX_SECRET_BYTES: number = 1024;
export const IMPORT_MAX_NAME_CHARS: number = 256;

export const IMPORT_STATUS_IMPORTABLE: string = 'importable';
export const IMPORT_STATUS_DUPLICATE: string = 'duplicate';
export const IMPORT_STATUS_CONFLICT: string = 'conflict';
export const IMPORT_STATUS_UNSUPPORTED: string = 'unsupported';

/** 一个待导入条目：source 是给用户看的来源描述（第几行 / 第几页 / 第几个条目）。 */
export interface ImportCandidate {
  source: string;
  parsed: ParsedOtpAuth;
}

/** 一个无法导入的条目（来源、展示名与可读原因）。 */
export interface ImportSkip {
  source: string;
  name: string;
  reason: string;
}

/** 单一来源的解析结果：候选条目 + 跳过条目。 */
export interface ImportSourceResult {
  candidates: ImportCandidate[];
  skipped: ImportSkip[];
}

/** 预览计划中的一条：状态只取 IMPORT_STATUS_* 之一。 */
export interface ImportPlanItem {
  source: string;
  name: string;
  parsed: ParsedOtpAuth;
  status: string;
  reason: string;
}

/** 预览计划：计数用于页面顶部摘要，items 逐条展示。 */
export interface ImportPlan {
  items: ImportPlanItem[];
  importableCount: number;
  duplicateCount: number;
  conflictCount: number;
  unsupportedCount: number;
  totalCount: number;
}

export function importedName(parsed: ParsedOtpAuth): string {
  if (parsed.issuer.length > 0 && parsed.account.length > 0) {
    return parsed.issuer + ' · ' + parsed.account;
  }
  if (parsed.issuer.length > 0) {
    return parsed.issuer;
  }
  if (parsed.account.length > 0) {
    return parsed.account;
  }
  return t('未命名账号');
}

function sanitizeImportedName(value: string): string {
  const trimmed: string = value.trim();
  if (trimmed.length > IMPORT_MAX_NAME_CHARS) {
    return trimmed.substring(0, IMPORT_MAX_NAME_CHARS);
  }
  return trimmed;
}

/** 身份键：类型 + 站点 + 账号 + 密钥 + 算法/位数/周期/计数器，用于判断“完全重复”。 */
export function importIdentityKey(parsed: ParsedOtpAuth): string {
  return parsed.type + '\u0001' + parsed.issuer + '\u0001' + parsed.account + '\u0001' +
    parsed.secretBase32 + '\u0001' + parsed.algorithm + '\u0001' + String(parsed.digits) + '\u0001' +
    String(parsed.period) + '\u0001' + String(parsed.counter);
}

function accountNameKey(issuer: string, account: string): string {
  return issuer + '\u0001' + account;
}

function storedIdentityKey(stored: StoredAccount): string {
  const record: AccountRecord = stored.record;
  return record.type + '\u0001' + record.issuer + '\u0001' + record.account + '\u0001' +
    base32Encode(stored.secret) + '\u0001' + record.algorithm + '\u0001' + String(record.digits) + '\u0001' +
    String(record.period) + '\u0001' + String(record.counter);
}

function buildImportPlanItem(candidate: ImportCandidate, status: string, reason: string): ImportPlanItem {
  return {
    source: candidate.source,
    name: importedName(candidate.parsed),
    parsed: candidate.parsed,
    status: status,
    reason: reason
  };
}

/**
 * 生成导入预览计划：
 * 1) 非 TOTP 条目标“不支持”；
 * 2) 与已有账号身份键相同 → “完全重复”（导入时跳过，不写库）；
 * 3) 与已有账号同名但参数不同 → “冲突”（不覆盖已有账号）；
 * 4) 导入集内重复 / 同名冲突按同样规则标注。
 */
export function buildImportPlan(candidates: ImportCandidate[], existing: StoredAccount[]): ImportPlan {
  const existingIdentities: string[] = [];
  const existingNames: string[] = [];
  for (let i = 0; i < existing.length; i++) {
    existingIdentities.push(storedIdentityKey(existing[i]));
    existingNames.push(accountNameKey(existing[i].record.issuer, existing[i].record.account));
  }
  const seenIdentities: string[] = [];
  const seenNames: string[] = [];
  const items: ImportPlanItem[] = [];
  let importableCount: number = 0;
  let duplicateCount: number = 0;
  let conflictCount: number = 0;
  let unsupportedCount: number = 0;
  for (let i = 0; i < candidates.length; i++) {
    const candidate: ImportCandidate = candidates[i];
    const parsed: ParsedOtpAuth = candidate.parsed;
    let item: ImportPlanItem;
    if (parsed.type !== 'totp') {
      item = buildImportPlanItem(candidate, IMPORT_STATUS_UNSUPPORTED, t('暂不支持 HOTP 类型验证码'));
      unsupportedCount = unsupportedCount + 1;
    } else {
      const identity: string = importIdentityKey(parsed);
      const nameKey: string = accountNameKey(parsed.issuer, parsed.account);
      if (existingIdentities.indexOf(identity) >= 0) {
        item = buildImportPlanItem(candidate, IMPORT_STATUS_DUPLICATE, t('与已有账号的密钥和参数完全相同，导入时跳过'));
        duplicateCount = duplicateCount + 1;
      } else if (existingNames.indexOf(nameKey) >= 0) {
        item = buildImportPlanItem(candidate, IMPORT_STATUS_CONFLICT, t('已有同名账号但密钥或参数不同，不覆盖已有账号'));
        conflictCount = conflictCount + 1;
      } else if (seenIdentities.indexOf(identity) >= 0) {
        item = buildImportPlanItem(candidate, IMPORT_STATUS_DUPLICATE, t('导入数据内完全重复，已合并为一条'));
        duplicateCount = duplicateCount + 1;
      } else if (seenNames.indexOf(nameKey) >= 0) {
        item = buildImportPlanItem(candidate, IMPORT_STATUS_CONFLICT, t('导入数据内有同名但密钥或参数不同的条目'));
        conflictCount = conflictCount + 1;
      } else {
        item = buildImportPlanItem(candidate, IMPORT_STATUS_IMPORTABLE, '');
        importableCount = importableCount + 1;
        seenIdentities.push(identity);
        seenNames.push(nameKey);
      }
    }
    items.push(item);
  }
  return {
    items: items,
    importableCount: importableCount,
    duplicateCount: duplicateCount,
    conflictCount: conflictCount,
    unsupportedCount: unsupportedCount,
    totalCount: items.length
  };
}

/** 由解析结果生成待写入的 StoredAccount（id / sortOrder / createdAt 由调用方提供）。 */
export function buildImportedAccount(parsed: ParsedOtpAuth, id: string, sortOrder: number, createdAt: number): StoredAccount {
  const record: AccountRecord = {
    id: id,
    issuer: parsed.issuer,
    account: parsed.account,
    algorithm: parsed.algorithm,
    digits: parsed.digits,
    period: parsed.period,
    type: parsed.type,
    counter: parsed.counter,
    sortOrder: sortOrder,
    iconKey: '',
    createdAt: createdAt
  };
  return { record: record, secret: parsed.secret };
}

/**
 * 逐行解析 otpauth:// 文本（粘贴的多行 URI）。
 * - 空行忽略；BOM 忽略；
 * - 非 otpauth:// 行记为跳过；
 * - HOTP 记为跳过（导入先只支持 TOTP）；
 * - 单行错误不中断整批，错误原因写进 skipped。
 */
export function parseOtpAuthText(text: string, sourceLabel: string): ImportSourceResult {
  if (text.length === 0) {
    throw new Error(t('粘贴的内容为空'));
  }
  if (text.length > IMPORT_MAX_TEXT_CHARS) {
    throw new Error(t('文本过大（超过 ') + String(IMPORT_MAX_TEXT_CHARS) + t(' 字符）'));
  }
  const lines: string[] = text.split('\n');
  if (lines.length > IMPORT_MAX_LINES) {
    throw new Error(t('文本行数过多（超过 ') + String(IMPORT_MAX_LINES) + t(' 行）'));
  }
  const candidates: ImportCandidate[] = [];
  const skipped: ImportSkip[] = [];
  for (let i = 0; i < lines.length; i++) {
    let line: string = lines[i].trim();
    if (line.length === 0) {
      continue;
    }
    if (line.charCodeAt(0) === 0xfeff) {
      line = line.substring(1).trim();
      if (line.length === 0) {
        continue;
      }
    }
    const lineLabel: string = sourceLabel + t('第 ') + String(i + 1) + t(' 行');
    if (line.indexOf('otpauth://') !== 0) {
      skipped.push({ source: lineLabel, name: '', reason: t('不是 otpauth:// 链接') });
      continue;
    }
    try {
      const parsed: ParsedOtpAuth = parseOtpAuthUriStrict(line);
      if (parsed.type !== 'totp') {
        skipped.push({ source: lineLabel, name: importedName(parsed), reason: t('HOTP 类型验证码暂不支持') });
        continue;
      }
      parsed.issuer = sanitizeImportedName(parsed.issuer);
      parsed.account = sanitizeImportedName(parsed.account);
      candidates.push({ source: lineLabel, parsed: parsed });
    } catch (err) {
      skipped.push({ source: lineLabel, name: '', reason: (err as Error).message });
    }
    if (candidates.length > IMPORT_MAX_ITEMS) {
      throw new Error(t('导入条目超过上限（') + String(IMPORT_MAX_ITEMS) + t(' 条）'));
    }
  }
  if (candidates.length === 0 && skipped.length === 0) {
    throw new Error(t('文本里没有 otpauth:// 链接'));
  }
  return { candidates: candidates, skipped: skipped };
}

/* endregion 迁移导入（文本部分） */

// ---------------------------------------------------------------------------
// Google Authenticator 多页迁移二维码：按批次收集，支持乱序/重复/缺页
// ---------------------------------------------------------------------------

export interface GoogleMigrationPage {
  uri: string;
  result: GoogleMigrationResult;
}

/** 批次聚合状态：baseMode 未知时无法判断缺页（0-based 与 1-based 的页序号都允许）。 */
export interface GoogleBatchState {
  version: number;
  batchId: number;
  batchSize: number;
  rawPageIndexes: number[];
  pageUris: string[];
  pageAccounts: ParsedOtpAuth[][];
  pageSkipped: ImportSkip[][];
  baseMode: string; // 'unknown' | 'zero' | 'one'
  missingPages: number[];
  duplicatePageIndexes: number[];
  complete: boolean;
  accounts: ParsedOtpAuth[];
  duplicateAccounts: number;
  skippedAccounts: ImportSkip[];
}

function emptyGoogleBatchState(): GoogleBatchState {
  return {
    version: 0,
    batchId: 0,
    batchSize: 0,
    rawPageIndexes: [],
    pageUris: [],
    pageAccounts: [],
    pageSkipped: [],
    baseMode: 'unknown',
    missingPages: [],
    duplicatePageIndexes: [],
    complete: false,
    accounts: [],
    duplicateAccounts: 0,
    skippedAccounts: []
  };
}

function validateGoogleMigrationResult(result: GoogleMigrationResult): void {
  if (result.version !== 1) {
    throw new Error(t('不支持的 Google 迁移数据版本: ') + String(result.version));
  }
  if (!(result.batchSize >= 1 && result.batchSize <= 50)) {
    throw new Error(t('Google 迁移二维码的批次页数异常: ') + String(result.batchSize));
  }
  if (!(result.batchIndex >= 0 && result.batchIndex <= result.batchSize)) {
    throw new Error(t('Google 迁移二维码的页序号异常: ') + String(result.batchIndex));
  }
  if (result.accounts.length > IMPORT_MAX_ITEMS) {
    throw new Error(t('单张迁移二维码的账号数超过上限'));
  }
}

function normalizeGoogleAccount(parsed: ParsedOtpAuth): ParsedOtpAuth {
  if (parsed.secret.length === 0) {
    throw new Error(t('Google 迁移二维码里存在空密钥账号'));
  }
  if (parsed.secret.length > IMPORT_MAX_SECRET_BYTES) {
    throw new Error(t('Google 迁移二维码里存在超长密钥账号'));
  }
  let account: string = parsed.account;
  if (account.length === 0) {
    account = parsed.issuer.length > 0 ? parsed.issuer : '未命名账号';
  }
  return {
    type: parsed.type,
    issuer: sanitizeImportedName(parsed.issuer),
    account: sanitizeImportedName(account),
    secretBase32: parsed.secretBase32,
    secret: parsed.secret,
    algorithm: parsed.algorithm,
    digits: parsed.digits,
    period: parsed.period,
    counter: parsed.counter
  };
}

function normalizeGooglePageAccounts(accounts: ParsedOtpAuth[]): ParsedOtpAuth[] {
  const out: ParsedOtpAuth[] = [];
  for (let i = 0; i < accounts.length; i++) {
    out.push(normalizeGoogleAccount(accounts[i]));
  }
  return out;
}

function googlePageContentKey(accounts: ParsedOtpAuth[], skipped: ImportSkip[]): string {
  const parts: string[] = [];
  for (let i = 0; i < accounts.length; i++) {
    parts.push(importIdentityKey(accounts[i]));
  }
  for (let i = 0; i < skipped.length; i++) {
    parts.push('skipped:' + skipped[i].name + ':' + skipped[i].reason);
  }
  return parts.join('\n');
}

function finalizeGoogleBatchState(state: GoogleBatchState): GoogleBatchState {
  let baseMode: string = 'unknown';
  let hasZero: boolean = false;
  let hasBatchSize: boolean = false;
  for (let i = 0; i < state.rawPageIndexes.length; i++) {
    const index: number = state.rawPageIndexes[i];
    if (index === 0) {
      hasZero = true;
    }
    if (index === state.batchSize) {
      hasBatchSize = true;
    }
  }
  if (hasZero) {
    baseMode = 'zero';
  } else if (hasBatchSize) {
    baseMode = 'one';
  }
  if (baseMode === 'zero' && state.batchSize > 0) {
    for (let i = 0; i < state.rawPageIndexes.length; i++) {
      if (state.rawPageIndexes[i] === state.batchSize) {
        throw new Error(t('页序号不一致（有的二维码从 0 开始编号，有的从 1 开始），请重新从第一张开始'));
      }
    }
  }
  const missing: number[] = [];
  if (baseMode === 'zero') {
    for (let i = 0; i < state.batchSize; i++) {
      if (state.rawPageIndexes.indexOf(i) < 0) {
        missing.push(i);
      }
    }
  } else if (baseMode === 'one') {
    for (let i = 1; i <= state.batchSize; i++) {
      if (state.rawPageIndexes.indexOf(i) < 0) {
        missing.push(i);
      }
    }
  }
  const accounts: ParsedOtpAuth[] = [];
  const identities: string[] = [];
  let duplicateAccounts: number = 0;
  for (let i = 0; i < state.pageAccounts.length; i++) {
    for (let j = 0; j < state.pageAccounts[i].length; j++) {
      const account: ParsedOtpAuth = state.pageAccounts[i][j];
      const identity: string = importIdentityKey(account);
      if (identities.indexOf(identity) >= 0) {
        duplicateAccounts = duplicateAccounts + 1;
      } else {
        identities.push(identity);
        accounts.push(account);
      }
    }
  }
  const skippedAccounts: ImportSkip[] = [];
  for (let i = 0; i < state.pageSkipped.length; i++) {
    for (let j = 0; j < state.pageSkipped[i].length; j++) {
      skippedAccounts.push(state.pageSkipped[i][j]);
    }
  }
  return {
    version: state.version,
    batchId: state.batchId,
    batchSize: state.batchSize,
    rawPageIndexes: state.rawPageIndexes,
    pageUris: state.pageUris,
    pageAccounts: state.pageAccounts,
    pageSkipped: state.pageSkipped,
    baseMode: baseMode,
    missingPages: missing,
    duplicatePageIndexes: state.duplicatePageIndexes,
    complete: baseMode !== 'unknown' && missing.length === 0,
    accounts: accounts,
    duplicateAccounts: duplicateAccounts,
    skippedAccounts: skippedAccounts
  };
}

/** 新建批次状态（第一张二维码）。 */
export function createGoogleBatchState(page: GoogleMigrationPage): GoogleBatchState {
  return appendGoogleBatchPage(emptyGoogleBatchState(), page);
}

/**
 * 追加一张迁移二维码：
 * - 批次 ID / 页数不一致直接报错；
 * - 同一页重复扫描：内容一致记为重复页，内容不一致报错；
 * - 越过边界（0-based 出现 batchSize、1-based 出现 0）报错；
 * - 返回新对象，不修改传入的 state。
 */
export function appendGoogleBatchPage(state: GoogleBatchState, page: GoogleMigrationPage): GoogleBatchState {
  const result: GoogleMigrationResult = page.result;
  validateGoogleMigrationResult(result);
  const pageAccounts: ParsedOtpAuth[] = normalizeGooglePageAccounts(result.accounts);
  const isEmptyState: boolean = state.batchSize === 0;
  if (!isEmptyState) {
    if (result.batchId !== state.batchId) {
      throw new Error(t('这批二维码不属于同一迁移批次（批次 ID 不一致），请重新从第一张开始'));
    }
    if (result.batchSize !== state.batchSize) {
      throw new Error(t('这批二维码的页数不一致，请重新从第一张开始'));
    }
  }
  let duplicatePage: boolean = false;
  let previousPageAccounts: ParsedOtpAuth[] = [];
  let previousPageSkipped: ImportSkip[] = [];
  let previousPageIndex: number = -1;
  for (let i = 0; i < state.rawPageIndexes.length; i++) {
    if (state.rawPageIndexes[i] === result.batchIndex) {
      previousPageIndex = i;
      previousPageAccounts = state.pageAccounts[i];
      previousPageSkipped = state.pageSkipped[i];
      break;
    }
  }
  if (previousPageIndex >= 0) {
    if (googlePageContentKey(previousPageAccounts, previousPageSkipped) ===
      googlePageContentKey(pageAccounts, result.skipped)) {
      duplicatePage = true;
    } else {
      throw new Error(t('同一页二维码的内容不一致，请重新扫描这一页'));
    }
  }
  const next: GoogleBatchState = {
    version: result.version,
    batchId: isEmptyState ? result.batchId : state.batchId,
    batchSize: isEmptyState ? result.batchSize : state.batchSize,
    rawPageIndexes: state.rawPageIndexes.slice(),
    pageUris: state.pageUris.slice(),
    pageAccounts: state.pageAccounts.slice(),
    pageSkipped: state.pageSkipped.slice(),
    baseMode: state.baseMode,
    missingPages: state.missingPages.slice(),
    duplicatePageIndexes: state.duplicatePageIndexes.slice(),
    complete: state.complete,
    accounts: state.accounts.slice(),
    duplicateAccounts: state.duplicateAccounts,
    skippedAccounts: state.skippedAccounts.slice()
  };
  if (duplicatePage) {
    if (next.duplicatePageIndexes.indexOf(result.batchIndex) < 0) {
      next.duplicatePageIndexes.push(result.batchIndex);
    }
  } else {
    next.rawPageIndexes.push(result.batchIndex);
    next.pageUris.push(page.uri);
    next.pageAccounts.push(pageAccounts);
    next.pageSkipped.push(result.skipped);
  }
  return finalizeGoogleBatchState(next);
}

/** 解析 otpauth-migration:// 链接并包装成一张迁移页。 */
export function makeGoogleMigrationPage(uri: string): GoogleMigrationPage {
  return { uri: uri, result: parseGoogleMigrationUri(uri) };
}

// ---------------------------------------------------------------------------
// Aegis 保险库：明文 JSON 与密码加密（scrypt + AES-256-GCM）
// 加密原语由设备侧注入，纯 TS 层只做格式解析、参数校验与条目转换。
// ---------------------------------------------------------------------------

export interface AegisCrypto {
  scrypt(password: string, salt: Uint8Array, n: number, r: number, p: number, keySize: number): Promise<Uint8Array>;
  aesGcmDecrypt(key: Uint8Array, nonce: Uint8Array, ciphertext: Uint8Array, tag: Uint8Array): Promise<Uint8Array>;
}

export interface AegisVaultInfo {
  encrypted: boolean;
  version: number;
  slotTypes: number[];
}

interface AegisKeyParams {
  nonce: string;
  tag: string;
}

interface AegisSlot {
  type: number;
  uuid: string;
  key: string;
  key_params: AegisKeyParams;
  n: number;
  r: number;
  p: number;
  salt: string;
}

interface AegisHeader {
  slots: AegisSlot[] | null;
  params: AegisKeyParams | null;
}

interface AegisVaultFile {
  version: number;
  header: AegisHeader;
  db: Object | string;
}

interface AegisEntryInfo {
  secret: string;
  algo: string;
  digits: number;
  period: number;
  counter: number;
}

interface AegisEntry {
  type: string;
  name: string;
  issuer: string;
  info: AegisEntryInfo;
}

interface AegisContent {
  version: number;
  entries: AegisEntry[];
}

const AEGIS_MAX_VAULT_CHARS: number = 5 * 1024 * 1024;
const AEGIS_MAX_ENTRIES: number = 5000;
const AEGIS_SLOT_TYPE_PASSWORD: number = 1;
const AEGIS_SLOT_TYPE_BIOMETRIC: number = 2;

function parseAegisVaultFile(text: string): AegisVaultFile {
  if (text.length === 0) {
    throw new Error(t('Aegis 备份文件为空'));
  }
  if (text.length > AEGIS_MAX_VAULT_CHARS) {
    throw new Error(t('Aegis 备份文件过大（超过 5 MB）'));
  }
  let raw: AegisVaultFile;
  try {
    raw = JSON.parse(text) as AegisVaultFile;
  } catch (err) {
    throw new Error(t('不是有效的 Aegis 备份文件（JSON 解析失败）'));
  }
  if (raw === null || typeof raw !== 'object') {
    throw new Error(t('不是有效的 Aegis 备份文件'));
  }
  if (raw.version !== 1) {
    throw new Error(t('不支持的 Aegis 备份版本: ') + String(raw.version));
  }
  if (raw.header === null || raw.header === undefined || typeof raw.header !== 'object') {
    throw new Error(t('Aegis 备份缺少 header'));
  }
  return raw;
}

function aegisSlots(vault: AegisVaultFile): AegisSlot[] {
  const slots: AegisSlot[] | null = vault.header.slots;
  if (slots === null || slots === undefined) {
    return [];
  }
  return slots;
}

/** 只看格式，不尝试解密：给页面决定“要密码”还是直接预览。 */
export function inspectAegisVault(text: string): AegisVaultInfo {
  const vault: AegisVaultFile = parseAegisVaultFile(text);
  const slots: AegisSlot[] = aegisSlots(vault);
  const slotTypes: number[] = [];
  for (let i = 0; i < slots.length; i++) {
    if (typeof slots[i].type === 'number') {
      slotTypes.push(slots[i].type);
    }
  }
  return {
    encrypted: slots.length > 0,
    version: vault.version,
    slotTypes: slotTypes
  };
}

function aegisEntryToCandidate(entry: AegisEntry, index: number, sourceLabel: string): ImportCandidate {
  const entryLabel: string = sourceLabel + t('第 ') + String(index + 1) + t(' 条');
  const secret: Uint8Array = base32Decode(entry.info.secret);
  if (secret.length === 0) {
    throw new Error(t('密钥为空或不是合法的 Base32'));
  }
  if (secret.length > IMPORT_MAX_SECRET_BYTES) {
    throw new Error(t('密钥过长'));
  }
  const algorithm: string = normalizeAlgorithm(entry.info.algo);
  const digits: number = entry.info.digits;
  if (!(Math.floor(digits) === digits && digits >= 6 && digits <= 8)) {
    throw new Error(t('验证码位数不支持: ') + String(entry.info.digits) + t('（仅支持 6/7/8）'));
  }
  const period: number = entry.info.period;
  if (!(Math.floor(period) === period && period >= 1 && period <= 3600)) {
    throw new Error(t('验证码周期不支持: ') + String(entry.info.period) + t('（仅支持 1-3600 秒）'));
  }
  const issuer: string = sanitizeImportedName(typeof entry.issuer === 'string' ? entry.issuer : '');
  let account: string = sanitizeImportedName(typeof entry.name === 'string' ? entry.name : '');
  if (account.length === 0) {
    account = issuer.length > 0 ? issuer : '未命名账号';
  }
  return {
    source: entryLabel,
    parsed: {
      type: 'totp',
      issuer: issuer,
      account: account,
      secretBase32: base32Encode(secret),
      secret: secret,
      algorithm: algorithm,
      digits: digits,
      period: period,
      counter: 0
    }
  };
}

function aegisResultFromContent(content: AegisContent, sourceLabel: string): ImportSourceResult {
  if (content === null || content === undefined || typeof content !== 'object') {
    throw new Error(t('Aegis 备份内容不是有效对象'));
  }
  if (typeof content.version === 'number' && (content.version < 1 || content.version > 3)) {
    throw new Error(t('暂不支持该 Aegis 备份内容版本: ') + String(content.version));
  }
  const entries: AegisEntry[] = content.entries;
  if (!Array.isArray(entries)) {
    throw new Error(t('Aegis 备份内容缺少条目列表'));
  }
  if (entries.length > AEGIS_MAX_ENTRIES) {
    throw new Error(t('Aegis 备份条目过多（超过 ') + String(AEGIS_MAX_ENTRIES) + t(' 条）'));
  }
  const candidates: ImportCandidate[] = [];
  const skipped: ImportSkip[] = [];
  for (let i = 0; i < entries.length; i++) {
    const entry: AegisEntry = entries[i];
    const entryType: string = typeof entry.type === 'string' ? entry.type : '';
    let displayName: string = '';
    if (typeof entry.issuer === 'string' && entry.issuer.length > 0) {
      displayName = entry.issuer;
    }
    if (typeof entry.name === 'string' && entry.name.length > 0) {
      displayName = displayName.length > 0 ? displayName + ' · ' + entry.name : entry.name;
    }
    if (entryType !== 'totp') {
      const typeLabel: string = entryType.length > 0 ? entryType : t('未知');
      skipped.push({
        source: sourceLabel + t('第 ') + String(i + 1) + t(' 条'),
        name: displayName,
        reason: t('Aegis 的 ') + typeLabel + t(' 类型验证码暂不支持')
      });
      continue;
    }
    try {
      candidates.push(aegisEntryToCandidate(entry, i, sourceLabel));
    } catch (err) {
      skipped.push({
        source: sourceLabel + t('第 ') + String(i + 1) + t(' 条'),
        name: displayName,
        reason: (err as Error).message
      });
    }
  }
  return { candidates: candidates, skipped: skipped };
}

/** 解析明文 Aegis 保险库（header.slots 为空）。 */
export function parseAegisPlainVault(text: string): ImportSourceResult {
  const vault: AegisVaultFile = parseAegisVaultFile(text);
  const slots: AegisSlot[] = aegisSlots(vault);
  if (slots.length > 0) {
    throw new Error(t('这是加密的 Aegis 备份，请输入密码后导入'));
  }
  if (typeof vault.db === 'string') {
    throw new Error(t('Aegis 备份内容格式异常（明文备份的 db 应为 JSON 对象）'));
  }
  let content: AegisContent;
  try {
    content = JSON.parse(JSON.stringify(vault.db)) as AegisContent;
  } catch (err) {
    throw new Error(t('Aegis 备份内容不是有效 JSON'));
  }
  return aegisResultFromContent(content, t('Aegis 备份'));
}

// Aegis defaults use 32 MiB at N=32768, r=8, p=1. Cap both memory and
// total work on mobile; validating each input independently is not enough.
export function aegisScryptMaxMemory(n: number, r: number, p: number): number {
  if (!Number.isInteger(n) || n < 2 || n > 1048576 || (n & (n - 1)) !== 0 ||
    !Number.isInteger(r) || r < 1 || r > 16 || !Number.isInteger(p) || p < 1 || p > 4) {
    throw new Error(t('Aegis 备份的 scrypt 参数异常'));
  }
  const budgetBytes: number = 128 * 1024 * 1024;
  const workingBytes: number = 128 * n * r;
  const maxMemory: number = workingBytes + 1024 * 1024;
  if (maxMemory > budgetBytes || workingBytes * p > budgetBytes) {
    throw new Error(t('此 Aegis 备份的 scrypt 参数超出移动设备支持范围，请从 Aegis 导出明文备份后重试'));
  }
  return maxMemory;
}

function aegisCheckKdf(slot: AegisSlot): void {
  aegisScryptMaxMemory(slot.n, slot.r, slot.p);
  if (hexDecode(slot.salt).length < 8) {
    throw new Error(t('Aegis 备份的 scrypt 盐值异常'));
  }
}

/** 用用户密码在本地打开加密 Aegis 保险库；密码错误时抛错且不产生任何写入。 */
export async function decryptAegisVault(text: string, password: string, crypto: AegisCrypto): Promise<ImportSourceResult> {
  const vault: AegisVaultFile = parseAegisVaultFile(text);
  const slots: AegisSlot[] = aegisSlots(vault);
  if (slots.length === 0) {
    throw new Error(t('这是明文的 Aegis 备份，无需密码'));
  }
  if (password.length === 0) {
    throw new Error(t('请输入 Aegis 备份密码'));
  }
  if (typeof vault.db !== 'string') {
    throw new Error(t('Aegis 备份内容格式异常（加密备份的 db 应为 Base64 字符串）'));
  }
  const params: AegisKeyParams | null = vault.header.params;
  if (params === null || params === undefined || typeof params.nonce !== 'string' || typeof params.tag !== 'string') {
    throw new Error(t('Aegis 备份缺少解密参数'));
  }
  const passwordSlots: AegisSlot[] = [];
  let hasBiometricSlot: boolean = false;
  for (let i = 0; i < slots.length; i++) {
    if (slots[i].type === AEGIS_SLOT_TYPE_PASSWORD) {
      passwordSlots.push(slots[i]);
    } else if (slots[i].type === AEGIS_SLOT_TYPE_BIOMETRIC) {
      hasBiometricSlot = true;
    }
  }
  if (passwordSlots.length === 0) {
    if (hasBiometricSlot) {
      throw new Error(t('该 Aegis 备份只能用系统生物识别解锁，TauthH 无法导入'));
    }
    throw new Error(t('该 Aegis 备份没有可用的密码解锁方式'));
  }
  const contentNonce: Uint8Array = hexDecode(params.nonce);
  const contentTag: Uint8Array = hexDecode(params.tag);
  const contentCiphertext: Uint8Array = base64Decode(vault.db);
  // 只有“主密钥校验不通过”才算密码错误；参数、设备能力和内容损坏各自如实报错。
  let slotError: string = '';
  for (let i = 0; i < passwordSlots.length; i++) {
    const slot: AegisSlot = passwordSlots[i];
    let wrappingKey: Uint8Array;
    let slotNonce: Uint8Array;
    let slotTag: Uint8Array;
    let slotCiphertext: Uint8Array;
    try {
      aegisCheckKdf(slot);
      slotNonce = hexDecode(slot.key_params.nonce);
      slotTag = hexDecode(slot.key_params.tag);
      slotCiphertext = hexDecode(slot.key);
      wrappingKey = await crypto.scrypt(password, hexDecode(slot.salt), slot.n, slot.r, slot.p, 32);
    } catch (err) {
      slotError = t('无法计算 Aegis 备份密钥：') + (err as Error).message;
      continue;
    }
    let masterKey: Uint8Array;
    try {
      masterKey = await crypto.aesGcmDecrypt(wrappingKey, slotNonce, slotCiphertext, slotTag);
    } catch (err) {
      continue;
    }
    let content: AegisContent;
    try {
      const plaintext: Uint8Array = await crypto.aesGcmDecrypt(masterKey, contentNonce, contentCiphertext, contentTag);
      content = JSON.parse(utf8Decode(plaintext)) as AegisContent;
    } catch (err) {
      throw new Error(t('密码正确，但 Aegis 备份内容已损坏，请重新导出'));
    }
    return aegisResultFromContent(content, t('Aegis 备份'));
  }
  throw new Error(slotError.length > 0 ? slotError : t('密码错误，无法解密 Aegis 备份'));
}


/* #region 迁移导入：2FAS / Bitwarden / Ente */
// ---------------------------------------------------------------------------
// 文件类迁移导入：2FAS（明文 + 密码加密）、Bitwarden Authenticator（JSON/CSV）、
// Ente 明文导出与加密格式探测。
//
// 纯 TS 实现：密码学原语（PBKDF2 / AES-GCM）由设备侧注入，Node 测试时用 node:crypto。
// 所有条目最终都转成 ImportCandidate，交给 buildImportPlan 统一去重/冲突分类。
// ---------------------------------------------------------------------------

/** 文件类导入的文本上限（字符数，约 16MB UTF-8 文本）。 */
export const IMPORT_MAX_FILE_CHARS: number = 16 * 1024 * 1024;
/** 文件类导入的条目上限（2FAS / Bitwarden / Aegis 共用）。 */
export const IMPORT_MAX_FILE_ITEMS: number = 5000;

export const IMPORT_FILE_2FAS: string = '2fas';
export const IMPORT_FILE_BITWARDEN_JSON: string = 'bitwarden-json';
export const IMPORT_FILE_BITWARDEN_CSV: string = 'bitwarden-csv';
export const IMPORT_FILE_AEGIS: string = 'aegis';
export const IMPORT_FILE_ENTE_ENCRYPTED: string = 'ente-encrypted';
export const IMPORT_FILE_OTPAUTH_TEXT: string = 'otpauth-text';
export const IMPORT_FILE_UNKNOWN: string = 'unknown';

const TWO_FAS_MAX_SCHEMA: number = 4;
const TWO_FAS_REFERENCE_CHARS: number = 256;
const TWO_FAS_PBKDF2_ITERATIONS: number = 10000;
const TWO_FAS_KEY_BYTES: number = 32;
const TWO_FAS_IV_BYTES: number = 12;
const TWO_FAS_TAG_BYTES: number = 16;

/** 2FAS 加密字段的三段结构：base64(ct||tag):base64(salt):base64(iv)。 */
export interface TwoFasDataEncrypted {
  ctAndTag: Uint8Array;
  salt: Uint8Array;
  iv: Uint8Array;
}

/** 2FAS 加密备份解密所需的设备原语（注入以便 Node 测试）。 */
export interface TwoFasCrypto {
  pbkdf2Sha256(password: Uint8Array, salt: Uint8Array, iterations: number, keySize: number): Promise<Uint8Array>;
  aesGcmDecrypt(key: Uint8Array, iv: Uint8Array, ctAndTag: Uint8Array): Promise<Uint8Array>;
}

/** 2FAS 备份概览：UI 用它决定是否需要密码、是否明文可直接解析。 */
export interface TwoFasBackupInfo {
  encrypted: boolean;
  schemaVersion: number;
  serviceCount: number;
  groupCount: number;
}

interface TwoFasOtpJson {
  link?: string;
  label?: string;
  account?: string;
  issuer?: string;
  digits?: number;
  period?: number;
  algorithm?: string;
  counter?: number;
  tokenType?: string;
  source?: string;
}

interface TwoFasOrderJson {
  position?: number;
}

interface TwoFasServiceJson {
  name?: string;
  secret?: string;
  updatedAt?: number;
  type?: string;
  serviceTypeID?: string;
  otp?: TwoFasOtpJson;
  order?: TwoFasOrderJson;
  groupId?: string;
}

interface TwoFasGroupJson {
  id?: string;
  name?: string;
}

interface TwoFasDocumentJson {
  schemaVersion?: number;
  appOrigin?: string;
  appVersionCode?: number;
  appVersionName?: string;
  updatedAt?: number;
  account?: string;
  services?: TwoFasServiceJson[];
  groups?: TwoFasGroupJson[];
  servicesEncrypted?: string;
  reference?: string;
}

interface BitwardenLoginJson {
  totp?: string;
  username?: string;
}

interface BitwardenItemJson {
  id?: string;
  name?: string;
  type?: number;
  favorite?: boolean;
  login?: BitwardenLoginJson;
}

interface BitwardenDocumentJson {
  encrypted?: boolean;
  items?: BitwardenItemJson[];
}

interface EnteKdfParamsJson {
  memLimit?: number;
  opsLimit?: number;
  salt?: string;
}

interface EnteDocumentJson {
  version?: number;
  kdfParams?: EnteKdfParamsJson;
  encryptedData?: string;
  encryptionNonce?: string;
}

/** Ente 加密导出探测结果：仅做格式校验，不解密。 */
export interface EnteBackupInfo {
  encrypted: boolean;
  version: number;
  memLimitBytes: number;
  opsLimit: number;
  supported: boolean;
  reason: string;
}

function checkImportFileText(text: string, what: string): void {
  if (text.length > IMPORT_MAX_FILE_CHARS) {
    throw new Error(what + t('过大（超过 ') + String(IMPORT_MAX_FILE_CHARS) + t(' 字符）'));
  }
}

function stripLeadingBom(text: string): string {
  if (text.length > 0 && text.charCodeAt(0) === 0xfeff) {
    return text.substring(1);
  }
  return text;
}

function parseJsonObject(text: string, label: string): object {
  let value: object;
  try {
    value = JSON.parse(text) as object;
  } catch (err) {
    throw new Error(t('不是有效的') + label + t('文件（JSON 解析失败）'));
  }
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    throw new Error(t('不是有效的') + label + t('文件（顶层应为 JSON 对象）'));
  }
  return value;
}

/** 2FAS 密码按 ASCII 语义编码（与 Android PBEKeySpec / iOS .ascii 一致）。 */
function twoFasAsciiPassword(password: string): Uint8Array {
  const bytes: Uint8Array = new Uint8Array(password.length);
  for (let i = 0; i < password.length; i++) {
    const code: number = password.charCodeAt(i);
    if (code >= 0x80) {
      throw new Error(t('2FAS 加密备份的密码只支持 ASCII 字符，请改用无特殊字符的密码重试'));
    }
    bytes[i] = code;
  }
  return bytes;
}

/** 解析 base64(ct||tag):base64(salt):base64(iv) 三段结构。 */
function parseTwoFasEncryptedField(value: string, label: string): TwoFasDataEncrypted {
  const parts: string[] = value.split(':');
  if (parts.length !== 3) {
    throw new Error(t('2FAS 加密备份格式异常（') + label + t(' 应为冒号分隔的 3 段）'));
  }
  let ctAndTag: Uint8Array;
  let salt: Uint8Array;
  let iv: Uint8Array;
  try {
    ctAndTag = base64Decode(parts[0].trim());
    salt = base64Decode(parts[1].trim());
    iv = base64Decode(parts[2].trim());
  } catch (err) {
    throw new Error(t('2FAS 加密备份格式异常（') + label + t(' 不是合法 Base64）'));
  }
  if (ctAndTag.length <= TWO_FAS_TAG_BYTES) {
    throw new Error(t('2FAS 加密备份密文过短（') + label + t('）'));
  }
  if (salt.length < 16 || salt.length > 1024) {
    throw new Error(t('2FAS 加密备份的盐长度异常（') + label + t('）'));
  }
  if (iv.length !== TWO_FAS_IV_BYTES) {
    throw new Error(t('2FAS 加密备份的 IV 长度异常（') + label + t('）'));
  }
  return { ctAndTag: ctAndTag, salt: salt, iv: iv };
}

function readTwoFasDocument(text: string): TwoFasDocumentJson {
  checkImportFileText(text, t('2FAS 备份'));
  const raw: object = parseJsonObject(stripLeadingBom(text), t(' 2FAS 备份'));
  const doc: TwoFasDocumentJson = raw as TwoFasDocumentJson;
  const schema: number = typeof doc.schemaVersion === 'number' ? doc.schemaVersion : 0;
  if (!Number.isInteger(schema) || schema < 1) {
    throw new Error(t('2FAS 备份缺少版本信息'));
  }
  if (schema > TWO_FAS_MAX_SCHEMA) {
    throw new Error(t('2FAS 备份版本过新（schemaVersion=') + String(schema) + t('），请升级 TauthH'));
  }
  return doc;
}

/** 识别 2FAS 备份：是否需要密码、schema 版本与条目数。 */
export function inspectTwoFasBackup(text: string): TwoFasBackupInfo {
  const doc: TwoFasDocumentJson = readTwoFasDocument(text);
  const servicesEncrypted: string = typeof doc.servicesEncrypted === 'string' ? doc.servicesEncrypted.trim() : '';
  const reference: string = typeof doc.reference === 'string' ? doc.reference.trim() : '';
  const hasEncryptedField: boolean = servicesEncrypted.length > 0 || reference.length > 0;
  if (hasEncryptedField && (servicesEncrypted.length === 0 || reference.length === 0)) {
    throw new Error(t('2FAS 加密备份不完整（缺少 servicesEncrypted 或 reference）'));
  }
  const services: TwoFasServiceJson[] = Array.isArray(doc.services) ? doc.services : [];
  const groups: TwoFasGroupJson[] = Array.isArray(doc.groups) ? doc.groups : [];
  return {
    encrypted: hasEncryptedField,
    schemaVersion: typeof doc.schemaVersion === 'number' ? doc.schemaVersion : 0,
    serviceCount: services.length,
    groupCount: groups.length
  };
}

function twoFasServiceName(service: TwoFasServiceJson): string {
  if (typeof service.name === 'string' && service.name.trim().length > 0) {
    return service.name.trim().substring(0, IMPORT_MAX_NAME_CHARS);
  }
  if (service.otp !== undefined && service.otp !== null && typeof service.otp === 'object') {
    const otp: TwoFasOtpJson = service.otp;
    if (typeof otp.issuer === 'string' && otp.issuer.trim().length > 0) {
      return otp.issuer.trim().substring(0, IMPORT_MAX_NAME_CHARS);
    }
  }
  return '未命名账号';
}

function mapTwoFasService(service: TwoFasServiceJson): ParsedOtpAuth {
  const otpValue: TwoFasOtpJson | undefined = service.otp;
  if (otpValue === undefined || otpValue === null || typeof otpValue !== 'object') {
    throw new Error(t('缺少 OTP 参数'));
  }
  const otp: TwoFasOtpJson = otpValue;

  const tokenType: string = typeof otp.tokenType === 'string' ? otp.tokenType.toUpperCase() : 'TOTP';
  if (tokenType === 'STEAM') {
    throw new Error(t('Steam 验证码暂不支持'));
  }
  if (tokenType === 'HOTP') {
    throw new Error(t('HOTP 计数器验证码暂不支持'));
  }
  if (tokenType !== 'TOTP') {
    throw new Error(t('未知验证码类型: ') + tokenType);
  }

  const rawSecret: string = typeof service.secret === 'string' ? service.secret.trim() : '';
  if (rawSecret.length === 0) {
    throw new Error(t('缺少密钥'));
  }
  let secret: Uint8Array;
  try {
    secret = base32Decode(rawSecret);
  } catch (err) {
    throw new Error(t('密钥不是合法的 Base32: ') + (err as Error).message);
  }
  if (secret.length === 0) {
    throw new Error(t('密钥为空'));
  }
  if (secret.length > IMPORT_MAX_SECRET_BYTES) {
    throw new Error(t('密钥过长（超过 ') + String(IMPORT_MAX_SECRET_BYTES) + t(' 字节）'));
  }

  let algorithm: string = 'SHA1';
  if (typeof otp.algorithm === 'string' && otp.algorithm.trim().length > 0) {
    algorithm = normalizeAlgorithm(otp.algorithm.trim());
  }
  let digits: number = 6;
  if (otp.digits !== undefined && otp.digits !== null) {
    const digitsValue: number = otp.digits;
    if (!Number.isInteger(digitsValue) || digitsValue < 6 || digitsValue > 8) {
      throw new Error(t('验证码位数不支持: ') + String(digitsValue) + t('（仅支持 6/7/8）'));
    }
    digits = digitsValue;
  }
  let period: number = 30;
  if (otp.period !== undefined && otp.period !== null) {
    const periodValue: number = otp.period;
    if (!Number.isInteger(periodValue) || periodValue < 1 || periodValue > 3600) {
      throw new Error(t('验证码周期不支持: ') + String(periodValue) + t('（仅支持 1-3600 秒）'));
    }
    period = periodValue;
  }

  let issuer: string = '';
  if (typeof otp.issuer === 'string') {
    issuer = otp.issuer.trim();
  }
  if (issuer.length === 0 && typeof service.name === 'string') {
    issuer = service.name.trim();
  }
  let account: string = '';
  if (typeof otp.account === 'string') {
    account = otp.account.trim();
  }
  if (account.length === 0 && typeof otp.label === 'string') {
    account = otp.label.trim();
  }
  if (issuer.length === 0 && account.length === 0) {
    throw new Error(t('缺少账号名称'));
  }
  return {
    type: 'totp',
    issuer: sanitizeImportedName(issuer),
    account: sanitizeImportedName(account.length > 0 ? account : issuer),
    secretBase32: base32Encode(secret),
    secret: secret,
    algorithm: algorithm,
    digits: digits,
    period: period,
    counter: 0
  };
}

function twoFasServicesToResult(services: TwoFasServiceJson[], sourceLabel: string): ImportSourceResult {
  if (services.length > IMPORT_MAX_FILE_ITEMS) {
    throw new Error(t('2FAS 备份条目过多（') + String(services.length) + t(' 条，最多支持 ') + String(IMPORT_MAX_FILE_ITEMS) + t(' 条）'));
  }
  const ordered: TwoFasServiceJson[] = services.slice();
  ordered.sort((a: TwoFasServiceJson, b: TwoFasServiceJson): number => {
    const posA: number = a.order !== undefined && a.order !== null && typeof a.order.position === 'number' ? a.order.position : Number.MAX_SAFE_INTEGER;
    const posB: number = b.order !== undefined && b.order !== null && typeof b.order.position === 'number' ? b.order.position : Number.MAX_SAFE_INTEGER;
    return posA - posB;
  });
  const candidates: ImportCandidate[] = [];
  const skipped: ImportSkip[] = [];
  for (let i = 0; i < ordered.length; i++) {
    const source: string = sourceLabel + t(' 第 ') + String(i + 1) + t(' 条');
    const name: string = twoFasServiceName(ordered[i]);
    try {
      candidates.push({ source: source, parsed: mapTwoFasService(ordered[i]) });
    } catch (err) {
      skipped.push({ source: source, name: name, reason: (err as Error).message });
    }
  }
  return { candidates: candidates, skipped: skipped };
}

/** 解析 2FAS 明文备份（schemaVersion 1/3/4；v2 按旧形状 best-effort）。 */
export function parseTwoFasPlain(text: string, sourceLabel: string): ImportSourceResult {
  const doc: TwoFasDocumentJson = readTwoFasDocument(text);
  const servicesEncrypted: string = typeof doc.servicesEncrypted === 'string' ? doc.servicesEncrypted.trim() : '';
  const reference: string = typeof doc.reference === 'string' ? doc.reference.trim() : '';
  if (servicesEncrypted.length > 0 || reference.length > 0) {
    throw new Error(t('这是加密的 2FAS 备份，请输入备份密码'));
  }
  const services: TwoFasServiceJson[] = Array.isArray(doc.services) ? doc.services : [];
  return twoFasServicesToResult(services, sourceLabel);
}

/**
 * 解密 2FAS 密码加密备份（PBKDF2-HMAC-SHA256 10000 次 + AES-256-GCM，无 AAD）。
 * 先用 reference 校验密码，再解密 services；失败统一提示“密码错误或备份已损坏”。
 */
export async function decryptTwoFasBackup(text: string, password: string, crypto: TwoFasCrypto,
  sourceLabel: string): Promise<ImportSourceResult> {
  const doc: TwoFasDocumentJson = readTwoFasDocument(text);
  const servicesEncrypted: string = typeof doc.servicesEncrypted === 'string' ? doc.servicesEncrypted.trim() : '';
  const reference: string = typeof doc.reference === 'string' ? doc.reference.trim() : '';
  if (servicesEncrypted.length === 0 || reference.length === 0) {
    throw new Error(t('2FAS 加密备份不完整（缺少 servicesEncrypted 或 reference）'));
  }
  if (password.length === 0) {
    throw new Error(t('请输入 2FAS 备份密码'));
  }
  const passwordBytes: Uint8Array = twoFasAsciiPassword(password);
  const referenceParts: TwoFasDataEncrypted = parseTwoFasEncryptedField(reference, 'reference');
  const servicesParts: TwoFasDataEncrypted = parseTwoFasEncryptedField(servicesEncrypted, 'services');

  let referencePlain: Uint8Array;
  try {
    const referenceKey: Uint8Array = await crypto.pbkdf2Sha256(passwordBytes, referenceParts.salt, TWO_FAS_PBKDF2_ITERATIONS, TWO_FAS_KEY_BYTES);
    referencePlain = await crypto.aesGcmDecrypt(referenceKey, referenceParts.iv, referenceParts.ctAndTag);
  } catch (err) {
    throw new Error(t('密码错误或备份已损坏'));
  }
  if (utf8Decode(referencePlain).length !== TWO_FAS_REFERENCE_CHARS) {
    throw new Error(t('密码错误或备份已损坏'));
  }

  let plain: Uint8Array;
  try {
    const servicesKey: Uint8Array = await crypto.pbkdf2Sha256(passwordBytes, servicesParts.salt, TWO_FAS_PBKDF2_ITERATIONS, TWO_FAS_KEY_BYTES);
    plain = await crypto.aesGcmDecrypt(servicesKey, servicesParts.iv, servicesParts.ctAndTag);
  } catch (err) {
    throw new Error(t('密码错误或备份已损坏'));
  }
  let list: TwoFasServiceJson[];
  try {
    const parsed: object = JSON.parse(utf8Decode(plain)) as object;
    if (!Array.isArray(parsed)) {
      throw new Error('not array');
    }
    list = parsed as TwoFasServiceJson[];
  } catch (err) {
    throw new Error(t('2FAS 加密备份内容损坏（解密后不是服务列表）'));
  }
  return twoFasServicesToResult(list, sourceLabel);
}

// ---------------------------------------------------------------------------
// Bitwarden Authenticator：JSON / CSV 导出
// ---------------------------------------------------------------------------

function parseBitwardenTotp(totp: string, name: string): ParsedOtpAuth {
  const value: string = totp.trim();
  if (value.length === 0) {
    throw new Error(t('不含验证码'));
  }
  if (value.indexOf('steam://') === 0) {
    throw new Error(t('Steam 验证码暂不支持'));
  }
  if (value.indexOf('otpauth://') === 0) {
    const parsed: ParsedOtpAuth = parseOtpAuthUriStrict(value);
    if (parsed.type !== 'totp') {
      throw new Error(t('HOTP 计数器验证码暂不支持'));
    }
    parsed.issuer = sanitizeImportedName(parsed.issuer);
    parsed.account = sanitizeImportedName(parsed.account);
    return parsed;
  }
  let secret: Uint8Array;
  try {
    secret = base32Decode(value);
  } catch (err) {
    throw new Error(t('验证码既不是 otpauth:// 链接也不是合法 Base32 密钥'));
  }
  if (secret.length === 0) {
    throw new Error(t('验证码密钥为空'));
  }
  if (secret.length > IMPORT_MAX_SECRET_BYTES) {
    throw new Error(t('验证码密钥过长（超过 ') + String(IMPORT_MAX_SECRET_BYTES) + t(' 字节）'));
  }
  const issuer: string = sanitizeImportedName(name);
  return {
    type: 'totp',
    issuer: issuer,
    account: issuer.length > 0 ? issuer : '未命名账号',
    secretBase32: base32Encode(secret),
    secret: secret,
    algorithm: 'SHA1',
    digits: 6,
    period: 30,
    counter: 0
  };
}

function bitwardenItemsToResult(items: BitwardenItemJson[], sourceLabel: string): ImportSourceResult {
  if (items.length > IMPORT_MAX_FILE_ITEMS) {
    throw new Error(t('Bitwarden 导出条目过多（') + String(items.length) + t(' 条，最多支持 ') + String(IMPORT_MAX_FILE_ITEMS) + t(' 条）'));
  }
  const candidates: ImportCandidate[] = [];
  const skipped: ImportSkip[] = [];
  for (let i = 0; i < items.length; i++) {
    const item: BitwardenItemJson = items[i];
    const source: string = sourceLabel + t(' 第 ') + String(i + 1) + t(' 条');
    const name: string = typeof item.name === 'string' ? item.name.trim().substring(0, IMPORT_MAX_NAME_CHARS) : '';
    let totp: string = '';
    if (item.login !== undefined && item.login !== null && typeof item.login === 'object') {
      const login: BitwardenLoginJson = item.login;
      if (typeof login.totp === 'string') {
        totp = login.totp;
      }
    }
    if (totp.trim().length === 0) {
      skipped.push({ source: source, name: name, reason: t('不含验证码') });
      continue;
    }
    try {
      candidates.push({ source: source, parsed: parseBitwardenTotp(totp, name) });
    } catch (err) {
      skipped.push({ source: source, name: name, reason: (err as Error).message });
    }
  }
  return { candidates: candidates, skipped: skipped };
}

/** 解析 Bitwarden Authenticator JSON 导出（encrypted:false；密码库加密导出明确拒绝）。 */
export function parseBitwardenJson(text: string, sourceLabel: string): ImportSourceResult {
  checkImportFileText(text, t('Bitwarden 导出文件'));
  const raw: object = parseJsonObject(stripLeadingBom(text), t(' Bitwarden 导出'));
  const doc: BitwardenDocumentJson = raw as BitwardenDocumentJson;
  if (doc.encrypted === true) {
    throw new Error(t('这是 Bitwarden 密码库的加密导出，不支持导入；请改用 Bitwarden Authenticator 的未加密导出文件'));
  }
  if (doc.encrypted !== false) {
    throw new Error(t('Bitwarden 导出文件缺少 encrypted 标记'));
  }
  if (!Array.isArray(doc.items)) {
    throw new Error(t('Bitwarden 导出文件缺少 items 列表'));
  }
  return bitwardenItemsToResult(doc.items, sourceLabel);
}

/** RFC 4180 CSV 解析（支持双引号转义、CRLF、BOM）。 */
function parseCsvRecords(text: string): string[][] {
  const records: string[][] = [];
  let record: string[] = [];
  let field: string = '';
  let inQuotes: boolean = false;
  let i: number = 0;
  if (text.length > 0 && text.charCodeAt(0) === 0xfeff) {
    i = 1;
  }
  while (i < text.length) {
    const ch: string = text.charAt(i);
    if (inQuotes) {
      if (ch === '"') {
        if (i + 1 < text.length && text.charAt(i + 1) === '"') {
          field = field + '"';
          i = i + 2;
          continue;
        }
        inQuotes = false;
        i = i + 1;
        continue;
      }
      field = field + ch;
      i = i + 1;
      continue;
    }
    if (ch === '"') {
      inQuotes = true;
      i = i + 1;
      continue;
    }
    if (ch === ',') {
      record.push(field);
      field = '';
      i = i + 1;
      continue;
    }
    if (ch === '\n') {
      record.push(field);
      records.push(record);
      record = [];
      field = '';
      i = i + 1;
      continue;
    }
    if (ch === '\r') {
      i = i + 1;
      continue;
    }
    field = field + ch;
    i = i + 1;
  }
  if (field.length > 0 || record.length > 0) {
    record.push(field);
    records.push(record);
  }
  return records;
}

/** 解析 Bitwarden CSV 导出（官方 11 列与 Android 6 列表头缺陷均容忍）。 */
export function parseBitwardenCsv(text: string, sourceLabel: string): ImportSourceResult {
  checkImportFileText(text, t('Bitwarden CSV 导出文件'));
  const records: string[][] = parseCsvRecords(text);
  if (records.length === 0) {
    throw new Error(t('CSV 文件为空'));
  }
  const header: string[] = records[0].map((value: string): string => value.trim().toLowerCase());
  const totpIndex: number = header.indexOf('login_totp');
  if (totpIndex < 0) {
    throw new Error(t('CSV 缺少 login_totp 列，请改用 Bitwarden Authenticator 的 JSON 导出'));
  }
  const nameIndex: number = header.indexOf('name');
  if (records.length - 1 > IMPORT_MAX_FILE_ITEMS) {
    throw new Error(t('Bitwarden CSV 行数过多（最多支持 ') + String(IMPORT_MAX_FILE_ITEMS) + t(' 条）'));
  }
  const candidates: ImportCandidate[] = [];
  const skipped: ImportSkip[] = [];
  for (let i = 1; i < records.length; i++) {
    const row: string[] = records[i];
    if (row.length === 1 && row[0].trim().length === 0) {
      continue;
    }
    const source: string = sourceLabel + t(' 第 ') + String(i) + t(' 行');
    let name: string = '';
    if (nameIndex >= 0 && nameIndex < row.length) {
      name = row[nameIndex].trim().substring(0, IMPORT_MAX_NAME_CHARS);
    }
    const totp: string = totpIndex < row.length ? row[totpIndex].trim() : '';
    if (totp.length === 0) {
      skipped.push({ source: source, name: name, reason: t('不含验证码') });
      continue;
    }
    try {
      candidates.push({ source: source, parsed: parseBitwardenTotp(totp, name) });
    } catch (err) {
      skipped.push({ source: source, name: name, reason: (err as Error).message });
    }
  }
  return { candidates: candidates, skipped: skipped };
}

// ---------------------------------------------------------------------------
// Ente Auth：明文 .txt 导出解析 + 加密导出探测
// ---------------------------------------------------------------------------

/** 从 otpauth URI 中剔除 Ente 历史展示参数 codeDisplay。 */
function stripCodeDisplayParam(uri: string): string {
  const queryIndex: number = uri.indexOf('?');
  if (queryIndex < 0) {
    return uri;
  }
  const base: string = uri.substring(0, queryIndex);
  const query: string = uri.substring(queryIndex + 1);
  const segments: string[] = query.split('&');
  const kept: string[] = [];
  for (let i = 0; i < segments.length; i++) {
    const segment: string = segments[i];
    const eq: number = segment.indexOf('=');
    const key: string = (eq >= 0 ? segment.substring(0, eq) : segment).toLowerCase();
    if (key === 'codedisplay') {
      continue;
    }
    if (segment.length > 0) {
      kept.push(segment);
    }
  }
  if (kept.length === 0) {
    return base;
  }
  return base + '?' + kept.join('&');
}

/**
 * 历史备份中可能用逗号连接多条 otpauth URI。只有逗号后面紧跟 otpauth:// 才是分隔符，
 * 其余逗号属于站点名等内容（例如 issuer=Foo, Inc），必须原样保留，否则后面的参数会丢失。
 */
function splitJoinedOtpAuthUris(line: string): string[] {
  const parts: string[] = line.split(',');
  const uris: string[] = [];
  for (let i = 0; i < parts.length; i++) {
    if (parts[i].trim().indexOf('otpauth://') === 0) {
      uris.push(parts[i].trim());
    } else if (uris.length > 0 && parts[i].trim().length > 0) {
      uris[uris.length - 1] = uris[uris.length - 1] + ',' + parts[i];
    }
  }
  return uris;
}

/**
 * 解析 Ente Auth 的明文 .txt 导出：逐行 otpauth URI，去掉历史 codeDisplay 参数，
 * 兼容历史“逗号分隔”与带 BOM/双引号的备份行；非 otpauth 行记为跳过。
 */
export function parseEntePlaintextExport(text: string, sourceLabel: string): ImportSourceResult {
  checkImportFileText(text, t('Ente 明文导出文件'));
  const rawLines: string[] = stripLeadingBom(text).split('\n');
  const cleanedLines: string[] = [];
  for (let i = 0; i < rawLines.length; i++) {
    let line: string = rawLines[i].trim();
    if (line.length === 0) {
      continue;
    }
    if (line.charAt(0) === '"' && line.charAt(line.length - 1) === '"' && line.length >= 2) {
      line = line.substring(1, line.length - 1).trim();
      if (line.length === 0) {
        continue;
      }
    }
    const uris: string[] = splitJoinedOtpAuthUris(line);
    if (uris.length > 0) {
      for (let j = 0; j < uris.length; j++) {
        cleanedLines.push(stripCodeDisplayParam(uris[j]));
      }
      continue;
    }
    if (line.indexOf('otpauth://') === 0) {
      cleanedLines.push(stripCodeDisplayParam(line));
    } else {
      cleanedLines.push(line);
    }
  }
  if (cleanedLines.length === 0) {
    throw new Error(t('Ente 明文导出文件里没有内容'));
  }
  return parseOtpAuthText(cleanedLines.join('\n'), sourceLabel);
}

// Ente mobile default is 1 GiB / 4; CLI commonly uses 256 MiB / 16.
const ENTE_MAX_MEMORY: number = 1024 * 1024 * 1024;
const ENTE_MAX_OPS: number = 32;
const ENTE_MAX_WORK: number = 4 * ENTE_MAX_MEMORY;
const ENTE_MAX_CIPHERTEXT: number = 4 * IMPORT_MAX_TEXT_CHARS + 17;
const ENTE_MAX_PASSWORD_BYTES: number = 1024;

interface EnteEnvelope {
  info: EnteBackupInfo;
  salt: Uint8Array;
  header: Uint8Array;
  ciphertext: Uint8Array;
}

/** Open an authenticated secretstream blob in one operation; null means authentication failed. */
export interface EnteCrypto {
  open(password: Uint8Array, salt: Uint8Array, header: Uint8Array, ciphertext: Uint8Array,
    memLimitBytes: number, opsLimit: number): Promise<Uint8Array | null>;
}

function readEnteEnvelope(text: string): EnteEnvelope {
  checkImportFileText(text, t('Ente 备份'));
  const doc: EnteDocumentJson = parseJsonObject(stripLeadingBom(text), t(' Ente 加密备份')) as EnteDocumentJson;
  const version: number = typeof doc.version === 'number' ? doc.version : -1;
  if (!Number.isInteger(version) || version < 1) {
    throw new Error(t('Ente 加密备份缺少有效版本'));
  }
  if (version !== 1) {
    const info: EnteBackupInfo = { encrypted: true, version: version, memLimitBytes: 0, opsLimit: 0,
      supported: false, reason: t('不支持的 Ente 备份版本（version=') + String(version) + t('）') };
    return { info: info, salt: new Uint8Array(0), header: new Uint8Array(0), ciphertext: new Uint8Array(0) };
  }
  const kdf: EnteKdfParamsJson | undefined = doc.kdfParams;
  if (kdf === undefined || kdf === null || typeof kdf !== 'object' || Array.isArray(kdf)) {
    throw new Error(t('Ente 加密备份缺少 kdfParams'));
  }
  const memLimit: number = typeof kdf.memLimit === 'number' ? kdf.memLimit : 0;
  const opsLimit: number = typeof kdf.opsLimit === 'number' ? kdf.opsLimit : 0;
  if (!Number.isSafeInteger(memLimit) || memLimit < 8192 || memLimit % 1024 !== 0) {
    throw new Error(t('Ente 加密备份的 KDF 内存参数无效'));
  }
  if (!Number.isSafeInteger(opsLimit) || opsLimit < 1) {
    throw new Error(t('Ente 加密备份的 KDF 迭代参数无效'));
  }
  if (typeof kdf.salt !== 'string' || kdf.salt.length !== 24) {
    throw new Error(t('Ente 加密备份的 salt 不是 16 字节 Base64'));
  }
  const salt: Uint8Array = base64Decode(kdf.salt);
  if (salt.length !== 16) {
    throw new Error(t('Ente 加密备份的 salt 不是 16 字节 Base64'));
  }
  if (typeof doc.encryptionNonce !== 'string' || doc.encryptionNonce.length !== 32) {
    throw new Error(t('Ente 加密备份的 encryptionNonce 不是 24 字节 Base64'));
  }
  const header: Uint8Array = base64Decode(doc.encryptionNonce);
  if (header.length !== 24) {
    throw new Error(t('Ente 加密备份的 encryptionNonce 不是 24 字节 Base64'));
  }
  if (typeof doc.encryptedData !== 'string' || doc.encryptedData.length < 24) {
    throw new Error(t('Ente 加密备份的 encryptedData 过短'));
  }
  const maxEncoded: number = Math.ceil(ENTE_MAX_CIPHERTEXT / 3) * 4;
  if (doc.encryptedData.length > maxEncoded) {
    throw new Error(t('Ente 加密备份的密文过大'));
  }
  const ciphertext: Uint8Array = base64Decode(doc.encryptedData);
  if (ciphertext.length < 17 || ciphertext.length > ENTE_MAX_CIPHERTEXT) {
    throw new Error(t('Ente 加密备份的密文大小无效'));
  }
  const supported: boolean = memLimit <= ENTE_MAX_MEMORY && opsLimit <= ENTE_MAX_OPS &&
    memLimit * opsLimit <= ENTE_MAX_WORK;
  const info: EnteBackupInfo = { encrypted: true, version: version, memLimitBytes: memLimit, opsLimit: opsLimit,
    supported: supported, reason: supported ? '' : t('Ente 加密备份的解密参数超出本机安全上限；请在 Ente Auth 中改用「导出文本 (.txt)」。') };
  return { info: info, salt: salt, header: header, ciphertext: ciphertext };
}

/** Check syntax and safe bounds without running Argon2id. */
export function inspectEnteBackup(text: string): EnteBackupInfo {
  return readEnteEnvelope(text).info;
}

/** Authenticate first, then parse into the existing read-only import plan. */
export async function decryptEnteBackup(text: string, password: string, crypto: EnteCrypto): Promise<ImportSourceResult> {
  const envelope: EnteEnvelope = readEnteEnvelope(text);
  if (!envelope.info.supported) {
    throw new Error(envelope.info.reason);
  }
  if (password.length === 0 || password.length > ENTE_MAX_PASSWORD_BYTES) {
    throw new Error(t('请输入有效的 Ente 导出密码'));
  }
  const passwordBytes: Uint8Array = utf8Encode(password);
  let plaintext: Uint8Array | null = null;
  try {
    if (passwordBytes.length > ENTE_MAX_PASSWORD_BYTES) {
      throw new Error(t('Ente 导出密码过长'));
    }
    plaintext = await crypto.open(passwordBytes, envelope.salt, envelope.header, envelope.ciphertext,
      envelope.info.memLimitBytes, envelope.info.opsLimit);
    if (plaintext === null) {
      throw new Error(t('Ente 导出密码不正确，或备份已损坏'));
    }
    if (plaintext.length + 17 !== envelope.ciphertext.length) {
      throw new Error(t('Ente 备份解密结果大小无效'));
    }
    return parseEntePlaintextExport(utf8Decode(plaintext), t('Ente 加密备份'));
  } finally {
    passwordBytes.fill(0);
    if (plaintext !== null) {
      plaintext.fill(0);
    }
  }
}

// ---------------------------------------------------------------------------
// 文件格式探测：一个入口决定交给哪个解析器
// ---------------------------------------------------------------------------

/** 各来源 JSON 导出用于识别格式的顶层字段；只判断有没有，不校验内容。 */
interface ImportJsonProbe {
  kdfParams?: object;
  encryptedData?: string;
  schemaVersion?: number;
  services?: object;
  servicesEncrypted?: string;
  encrypted?: boolean;
  items?: object;
  header?: object;
  db?: object | string;
}

/**
 * 按顶层字段识别 JSON 导出格式。必须解析整份 JSON：真实导出里关键字段可能排在账号列表之后
 * （2FAS Android 的 schemaVersion 就在 services 后面），只看文件开头会漏判。
 */
function detectJsonImportFormat(text: string): string {
  let probe: ImportJsonProbe;
  try {
    probe = JSON.parse(text) as ImportJsonProbe;
  } catch (err) {
    return IMPORT_FILE_UNKNOWN;
  }
  if (probe.kdfParams !== undefined && probe.encryptedData !== undefined) {
    return IMPORT_FILE_ENTE_ENCRYPTED;
  }
  if (probe.schemaVersion !== undefined &&
    (probe.services !== undefined || probe.servicesEncrypted !== undefined)) {
    return IMPORT_FILE_2FAS;
  }
  if (probe.encrypted !== undefined && probe.items !== undefined) {
    return IMPORT_FILE_BITWARDEN_JSON;
  }
  if (probe.header !== undefined && probe.db !== undefined) {
    return IMPORT_FILE_AEGIS;
  }
  return IMPORT_FILE_UNKNOWN;
}

/** 根据内容粗判迁移文件格式（用于文件选择后的分发）。 */
export function detectImportFileFormat(text: string): string {
  const trimmed: string = stripLeadingBom(text).trim();
  if (trimmed.length === 0) {
    return IMPORT_FILE_UNKNOWN;
  }
  if (trimmed.charAt(0) === '{') {
    return detectJsonImportFormat(trimmed);
  }
  const lines: string[] = trimmed.split('\n');
  let firstNonEmpty: string = '';
  let hasOtpAuthLine: boolean = false;
  for (let i = 0; i < lines.length; i++) {
    const line: string = lines[i].trim();
    if (line.length === 0) {
      continue;
    }
    if (firstNonEmpty.length === 0) {
      firstNonEmpty = line;
    }
    if (line.indexOf('otpauth://') === 0 || line.indexOf(',otpauth://') >= 0) {
      hasOtpAuthLine = true;
    }
  }
  // Bitwarden CSV 的 login_totp 单元格本身就是 otpauth:// 链接，必须先按表头判定 CSV。
  const headerLower: string = firstNonEmpty.toLowerCase();
  if (headerLower.indexOf('login_totp') >= 0 && headerLower.indexOf(',') >= 0) {
    return IMPORT_FILE_BITWARDEN_CSV;
  }
  if (hasOtpAuthLine) {
    return IMPORT_FILE_OTPAUTH_TEXT;
  }
  return IMPORT_FILE_UNKNOWN;
}

/* endregion 迁移导入：2FAS / Bitwarden / Ente */

/* #region 恢复备份计划 */
// ---------------------------------------------------------------------------
// 恢复备份计划
//
// 恢复 = 把备份文件里的账号合并进本机，绝不覆盖已有账号：
// 1. 完全重复：凭据 + 参数（type / secret 的 Base32 大写无 padding / algorithm /
//    digits / period / counter）完全相同 → 始终跳过（duplicate），名字不同也跳过；
// 2. 同名不同：issuer + account（trim 后）相同但凭据或参数不同 → conflict，
//    默认跳过不覆盖；用户显式 includeConflicts=true 时作为新 id 副本写入；
// 3. 其余 → new（可写入）。
// 无效条目（缺 id/密钥/名称、字段非法、非 TOTP）单独归入 invalid，始终跳过，
// 保证无论 includeConflicts 如何都不会把非法条目写进存储，也不会被说成“已存在”。
// 批内同样先按凭据判重、再按名称判冲突；先出现的条目优先。
// 计数恒等式：newCount + duplicateCount + conflictCount + invalidCount === items.length，
// writableCount = newCount + (includeConflicts ? conflictCount : 0)。
// 页面在真正写入前必须重新加载本机账号并重新调用本函数复算，避免确认框展示后
// 本机数据变化导致误判。
// ---------------------------------------------------------------------------

/** 恢复决策：new=可写入；duplicate=完全重复，始终跳过；conflict=同名不同，默认跳过；invalid=无法恢复，始终跳过。 */
export type RestoreDecision = 'new' | 'duplicate' | 'conflict' | 'invalid';

/** 单条恢复条目的判定结果。 */
export interface RestoreItem {
  /** 备份文件里的原条目（页面写回时使用其 record 与 secret）。 */
  source: StoredAccount;
  decision: RestoreDecision;
  /** 中文可读文案（可直接展示给用户）。 */
  reason: string;
  /** 命中的已有账号（或批内更早条目）id；未命中为空字符串。 */
  existingMatchId: string;
}

/** 恢复计划：计数恒等式 new+duplicate+conflict+invalid === items.length。 */
export interface RestorePlan {
  items: RestoreItem[];
  newCount: number;
  duplicateCount: number;
  conflictCount: number;
  /** 数据不完整或类型不支持、无法恢复的条数。 */
  invalidCount: number;
  /** 实际可写入条数：newCount + (includeConflicts ? conflictCount : 0)。 */
  writableCount: number;
}

const RESTORE_NAME_SEPARATOR: string = '\u0000';
const RESTORE_ID_MAX_ATTEMPTS: number = 1000;

/** 完全重复判定键：凭据 + 参数，不含 issuer/account/id/createdAt/sortOrder/iconKey。 */
function restoreCredentialKey(record: AccountRecord, secret: Uint8Array): string {
  return record.type + '|' + base32Encode(secret) + '|' + record.algorithm + '|'
    + String(record.digits) + '|' + String(record.period) + '|' + String(record.counter);
}

/** 同名判定键：issuer + account 去首尾空白后比较（大小写敏感）。 */
function restoreNameKey(record: AccountRecord): string {
  return record.issuer.trim() + RESTORE_NAME_SEPARATOR + record.account.trim();
}

/** 不可恢复条目的中文原因；可恢复返回空字符串。 */
function restoreSkipReason(source: StoredAccount): string {
  const record: AccountRecord = source.record;
  try {
    validateAccountRecord(record);
  } catch (err) {
    return t('备份条目数据不完整或格式不支持，已跳过');
  }
  if (source.secret.length === 0) {
    return t('备份条目缺少密钥，已跳过');
  }
  if (record.type !== 'totp') {
    return t('暂不支持恢复 ') + record.type.toUpperCase() + t(' 类型账号，已跳过');
  }
  return '';
}

/**
 * 在本机已有账号里按 issuer+account（trim 后）找同名账号；excludeId 用于排除自身。
 * 用于页面写入前二次确认是否同名冲突。
 */
export function findNameConflict(existing: StoredAccount[], issuer: string, account: string,
  excludeId: string): StoredAccount | null {
  const targetIssuer: string = issuer.trim();
  const targetAccount: string = account.trim();
  for (let i = 0; i < existing.length; i++) {
    const record: AccountRecord = existing[i].record;
    if (record.id === excludeId) {
      continue;
    }
    if (record.issuer.trim() === targetIssuer && record.account.trim() === targetAccount) {
      return existing[i];
    }
  }
  return null;
}

/** 新增单个账号前与本机账号比对：new=可直接写入；exists=已存在；conflict=同名但密钥或参数不同。 */
export type NewAccountCheck = 'new' | 'exists' | 'conflict';

/** 没有同名账号就是 new；有同名时，凭据已在本机任一账号中存在算 exists，否则算 conflict。 */
export function checkNewAccount(existing: StoredAccount[], target: StoredAccount): NewAccountCheck {
  if (findNameConflict(existing, target.record.issuer, target.record.account, '') === null) {
    return 'new';
  }
  const targetKey: string = restoreCredentialKey(target.record, target.secret);
  for (let i = 0; i < existing.length; i++) {
    if (restoreCredentialKey(existing[i].record, existing[i].secret) === targetKey) {
      return 'exists';
    }
  }
  return 'conflict';
}

/** 同名账号另存时使用的账号名：追加「（新）」，仍重名则编号，避免两份无法区分而误删。 */
export function distinctAccountName(existing: StoredAccount[], issuer: string, account: string): string {
  const base: string = account.trim();
  let candidate: string = base + '（新）';
  let index: number = 2;
  while (findNameConflict(existing, issuer, candidate, '') !== null) {
    candidate = base + '（新' + String(index) + '）';
    index = index + 1;
  }
  return candidate;
}

/**
 * 计算恢复计划（纯函数，不读写存储）。
 * existing 是"本机已有账号"，sources 是"备份文件里的账号"，二者都是当前时刻快照。
 */
export function planRestoreBackup(sources: StoredAccount[], existing: StoredAccount[],
  includeConflicts: boolean): RestorePlan {
  const existingCredentials: Map<string, StoredAccount> = new Map<string, StoredAccount>();
  const existingNames: Map<string, StoredAccount> = new Map<string, StoredAccount>();
  for (let i = 0; i < existing.length; i++) {
    const existingItem: StoredAccount = existing[i];
    const credentialKey: string = restoreCredentialKey(existingItem.record, existingItem.secret);
    if (!existingCredentials.has(credentialKey)) {
      existingCredentials.set(credentialKey, existingItem);
    }
    const nameKey: string = restoreNameKey(existingItem.record);
    if (!existingNames.has(nameKey)) {
      existingNames.set(nameKey, existingItem);
    }
  }

  // 批内已出现过的条目：先看凭据（完全重复合并），再看名称（同名不同判冲突）。
  const batchCredentials: Map<string, StoredAccount> = new Map<string, StoredAccount>();
  const batchNames: Map<string, StoredAccount> = new Map<string, StoredAccount>();
  // 已判为冲突的条目：名称与凭据都相同的后续条目才算重复。名字不同的不能并入，
  // 因为冲突条目默认不写入，并进去会让这份凭据整个丢掉。
  const batchConflicts: Map<string, StoredAccount> = new Map<string, StoredAccount>();

  const items: RestoreItem[] = [];
  let newCount: number = 0;
  let duplicateCount: number = 0;
  let conflictCount: number = 0;
  let invalidCount: number = 0;

  for (let i = 0; i < sources.length; i++) {
    const source: StoredAccount = sources[i];
    const skipReason: string = restoreSkipReason(source);
    if (skipReason.length > 0) {
      const skipped: RestoreItem = {
        source: source,
        decision: 'invalid',
        reason: skipReason,
        existingMatchId: ''
      };
      items.push(skipped);
      invalidCount = invalidCount + 1;
      continue;
    }
    const credentialKey: string = restoreCredentialKey(source.record, source.secret);
    const nameKey: string = restoreNameKey(source.record);

    const existingDuplicate: StoredAccount | undefined = existingCredentials.get(credentialKey);
    if (existingDuplicate !== undefined) {
      const duplicate: RestoreItem = {
        source: source,
        decision: 'duplicate',
        reason: t('与本机已有账号的密钥和参数完全重复，已跳过'),
        existingMatchId: existingDuplicate.record.id
      };
      items.push(duplicate);
      duplicateCount = duplicateCount + 1;
      continue;
    }
    const conflictKey: string = nameKey + RESTORE_NAME_SEPARATOR + credentialKey;
    const conflictDuplicate: StoredAccount | undefined = batchConflicts.get(conflictKey);
    if (conflictDuplicate !== undefined) {
      const duplicate: RestoreItem = {
        source: source,
        decision: 'duplicate',
        reason: t('与备份内前一条账号的名称、密钥和参数完全重复，已合并为一条'),
        existingMatchId: conflictDuplicate.record.id
      };
      items.push(duplicate);
      duplicateCount = duplicateCount + 1;
      continue;
    }
    const existingConflict: StoredAccount | undefined = existingNames.get(nameKey);
    if (existingConflict !== undefined) {
      const conflict: RestoreItem = {
        source: source,
        decision: 'conflict',
        reason: t('本机已有同名账号但密钥或参数不同，默认不覆盖'),
        existingMatchId: existingConflict.record.id
      };
      items.push(conflict);
      batchConflicts.set(conflictKey, source);
      conflictCount = conflictCount + 1;
      continue;
    }
    const batchDuplicate: StoredAccount | undefined = batchCredentials.get(credentialKey);
    if (batchDuplicate !== undefined) {
      const duplicate: RestoreItem = {
        source: source,
        decision: 'duplicate',
        reason: t('与备份内前一条账号的密钥和参数完全重复，已合并为一条'),
        existingMatchId: batchDuplicate.record.id
      };
      items.push(duplicate);
      duplicateCount = duplicateCount + 1;
      continue;
    }
    const batchConflict: StoredAccount | undefined = batchNames.get(nameKey);
    if (batchConflict !== undefined) {
      const conflict: RestoreItem = {
        source: source,
        decision: 'conflict',
        reason: t('备份内存在同名但密钥或参数不同的账号，默认不覆盖'),
        existingMatchId: batchConflict.record.id
      };
      items.push(conflict);
      batchConflicts.set(conflictKey, source);
      conflictCount = conflictCount + 1;
      continue;
    }

    const fresh: RestoreItem = {
      source: source,
      decision: 'new',
      reason: '',
      existingMatchId: ''
    };
    items.push(fresh);
    batchCredentials.set(credentialKey, source);
    batchNames.set(nameKey, source);
    newCount = newCount + 1;
  }

  const writableCount: number = newCount + (includeConflicts ? conflictCount : 0);
  const plan: RestorePlan = {
    items: items,
    newCount: newCount,
    duplicateCount: duplicateCount,
    conflictCount: conflictCount,
    invalidCount: invalidCount,
    writableCount: writableCount
  };
  return plan;
}

/** 由种子确定性派生下一轮的伪随机数（不调用 Math.random，保证可测）。 */
function deriveRestoreSeed(seed: number, attempt: number): number {
  const mixed: number = seed + attempt * 0.6180339887498949;
  return mixed - Math.floor(mixed);
}

/**
 * 为恢复条目分配一个不与 existingIds 冲突的新 id：
 * 先复用 generateAccountId(now+index, random)；冲突时用确定性派生序列继续尝试。
 * 同参数多次调用结果一致；绝不返回 existingIds 中已有的 id。
 */
export function allocateRestoreId(existingIds: string[], index: number, now: number,
  random: number): string {
  let candidate: string = generateAccountId(now + index, random);
  let attempt: number = 0;
  while (existingIds.indexOf(candidate) >= 0 && attempt < RESTORE_ID_MAX_ATTEMPTS) {
    attempt = attempt + 1;
    const derivedSeed: number = deriveRestoreSeed(random, attempt);
    candidate = generateAccountId(now + index + attempt, derivedSeed);
  }
  if (existingIds.indexOf(candidate) >= 0) {
    throw new Error(t('无法生成不冲突的账号 ID，请重试'));
  }
  return candidate;
}
/* endregion 恢复备份计划 */
