/**
 * TauthH 核心算法模块（纯 TS，不依赖任何 HarmonyOS API）
 *
 * 设计目标：
 * - 可被 ArkTS 工程直接 import（.ts 文件）；
 * - 同时可被 Node 直接执行测试（Node 26 原生类型剥离）；
 * - HMAC 通过参数注入（设备侧用 cryptoFramework，测试侧用 node:crypto）。
 *
 * 覆盖：Base32 / Base64 编解码、RFC 4226 HOTP、RFC 6238 TOTP、
 *       otpauth:// URI 解析与生成、Google Authenticator 迁移二维码解析。
 *
 * 模块地图（按文件内顺序）：
 *   1. 通用校验 / Base32 / Base64 / UTF-8
 *   2. HOTP / TOTP（HMAC 由调用方注入，便于 Node 测试）
 *   3. otpauth:// 解析与生成
 *   4. Google Authenticator 迁移 protobuf 解析
 *   5. 账号模型（AccountRecord / StoredAccount）
 *   6. 二进制元数据与备份载荷序列化
 *
 * 这个文件不依赖任何 HarmonyOS API，可以直接用 Node 跑测试。
 */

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
  throw new Error('不支持的算法: ' + value);
}

export function validateOtpConfig(config: OtpConfig): void {
  if (config.secret.length === 0) {
    throw new Error('密钥不能为空');
  }
  normalizeAlgorithm(config.algorithm);
  if (config.digits < 6 || config.digits > 8) {
    throw new Error('验证码位数必须是 6/7/8');
  }
  if (config.period < 1 || config.period > 3600) {
    throw new Error('周期必须是 1-3600 秒');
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
      throw new Error('Base32 含非法字符: ' + ch);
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
    throw new Error('Base64 长度非法');
  }
  const out: number[] = [];
  let buffer: number = 0;
  let bits: number = 0;
  for (let i = 0; i < cleaned.length; i++) {
    const v: number = BASE64_ALPHABET.indexOf(cleaned.charAt(i));
    if (v < 0) {
      throw new Error('Base64 含非法字符: ' + cleaned.charAt(i));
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
    throw new Error('HOTP 计数器必须是非负整数');
  }
  if (counter > 9007199254740991) {
    throw new Error('HOTP 计数器超出安全范围');
  }
  const message: Uint8Array = new Uint8Array(8);
  let rest: number = counter;
  for (let i = 7; i >= 0; i--) {
    message[i] = rest % 256;
    rest = Math.floor(rest / 256);
  }
  const hash: Uint8Array = await hmacFn(config.algorithm, config.secret, message);
  if (hash.length < 20) {
    throw new Error('HMAC 结果长度异常');
  }
  const offset: number = hash[hash.length - 1] & 0x0f;
  if (offset + 4 > hash.length) {
    throw new Error('HMAC 截断越界');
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
    throw new Error('时间戳非法');
  }
  if (period < 1) {
    throw new Error('周期非法');
  }
  return Math.floor(timeMs / 1000 / period);
}

/** 当前周期剩余整秒数（用于卡片文字）。 */
export function secondsRemaining(timeMs: number, period: number): number {
  if (period < 1) {
    throw new Error('周期非法');
  }
  const elapsed: number = Math.floor(timeMs / 1000) % period;
  return period - elapsed;
}

/** 浮点剩余秒数：倒计时环逐帧动画用，窗口边界回满整个周期。 */
export function secondsRemainingFloat(timeMs: number, period: number): number {
  if (period < 1) {
    throw new Error('周期非法');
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

/** 解析 otpauth://totp|hotp/...：兼容 label 里的 issuer:account 和 ?issuer= 参数。 */
export function parseOtpAuthUri(uri: string): ParsedOtpAuth {
  const text: string = uri.trim();
  const prefix: string = 'otpauth://';
  if (text.indexOf(prefix) !== 0) {
    throw new Error('不是 otpauth:// 链接');
  }
  const rest: string = text.substring(prefix.length);
  const queryIndex: number = rest.indexOf('?');
  const pathPart: string = queryIndex >= 0 ? rest.substring(0, queryIndex) : rest;
  const query: string = queryIndex >= 0 ? rest.substring(queryIndex + 1) : '';

  const slash: number = pathPart.indexOf('/');
  if (slash < 0) {
    throw new Error('otpauth 链接缺少标签');
  }
  const type: string = decodePart(pathPart.substring(0, slash)).toLowerCase();
  if (type !== 'totp' && type !== 'hotp') {
    throw new Error('不支持的 OTP 类型: ' + type);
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
  if (hasParam(params, 'issuer')) {
    const issuerParam: string = findParam(params, 'issuer').trim();
    if (issuerParam.length > 0) {
      issuer = issuerParam;
    }
  }
  const secretParam: string = findParam(params, 'secret');
  if (secretParam.length === 0) {
    throw new Error('otpauth 链接缺少 secret');
  }
  if (account.length === 0) {
    account = issuer.length > 0 ? issuer : '未命名账号';
  }

  let algorithm: string = 'SHA1';
  if (hasParam(params, 'algorithm')) {
    algorithm = normalizeAlgorithm(findParam(params, 'algorithm'));
  }
  let digits: number = 6;
  if (hasParam(params, 'digits')) {
    const digitsValue: number = Number(findParam(params, 'digits'));
    if (digitsValue >= 6 && digitsValue <= 8) {
      digits = digitsValue;
    }
  }
  let period: number = 30;
  if (type === 'totp' && hasParam(params, 'period')) {
    const periodValue: number = Number(findParam(params, 'period'));
    if (periodValue >= 1 && periodValue <= 3600) {
      period = periodValue;
    }
  }
  let counter: number = 0;
  if (type === 'hotp' && hasParam(params, 'counter')) {
    const counterValue: number = Number(findParam(params, 'counter'));
    if (counterValue >= 0 && Math.floor(counterValue) === counterValue) {
      counter = counterValue;
    }
  }

  const secret: Uint8Array = base32Decode(secretParam);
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
        throw new Error('protobuf 数据截断');
      }
      const byte: number = this.data[this.pos];
      this.pos = this.pos + 1;
      result = result + (byte & 0x7f) * Math.pow(2, shift);
      if ((byte & 0x80) === 0) {
        return result;
      }
      shift = shift + 7;
      if (shift > 63) {
        throw new Error('protobuf varint 过长');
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
      throw new Error('protobuf 长度越界');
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
      throw new Error('不支持的 protobuf wire type: ' + String(wire));
    }
    if (this.pos > this.data.length) {
      throw new Error('protobuf 数据截断');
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
  throw new Error('Google 迁移数据包含不支持的算法: ' + String(value));
}

function gaDigits(value: number): number {
  if (value === 0 || value === 1) {
    return 6;
  }
  if (value === 2) {
    return 8;
  }
  throw new Error('Google 迁移数据包含不支持的位数: ' + String(value));
}

function gaType(value: number): string {
  if (value === 1) {
    return 'hotp';
  }
  if (value === 0 || value === 2) {
    return 'totp';
  }
  throw new Error('Google 迁移数据包含不支持的类型: ' + String(value));
}

function readMigrationAccount(data: Uint8Array): ParsedOtpAuth {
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

  if (secret.length === 0) {
    throw new Error('Google 迁移账号缺少 secret');
  }
  let accountName: string = name;
  if (accountName.length === 0) {
    accountName = issuer.length > 0 ? issuer : '未命名账号';
  }
  return {
    type: gaType(typeValue),
    issuer: issuer,
    account: accountName,
    secretBase32: base32Encode(secret),
    secret: secret,
    algorithm: gaAlgorithm(algorithmValue),
    digits: gaDigits(digitsValue),
    period: 30,
    counter: counterValue
  };
}

/** 解析 Google Authenticator 迁移二维码里的 protobuf（otpauth-migration://）。 */
export function parseGoogleMigrationPayload(base64Data: string): GoogleMigrationResult {
  const bytes: Uint8Array = base64Decode(base64Data);
  const reader: ProtoReader = new ProtoReader(bytes);
  const accounts: ParsedOtpAuth[] = [];
  let version: number = 0;
  let batchSize: number = 0;
  let batchIndex: number = 0;
  let batchId: number = 0;

  while (reader.hasMore()) {
    const field: ProtoField = reader.readField();
    if (field.number === 1 && field.wire === 2) {
      accounts.push(readMigrationAccount(reader.readBytes()));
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
    throw new Error('不是 Google Authenticator 迁移链接');
  }
  const queryIndex: number = text.indexOf('?');
  if (queryIndex < 0) {
    throw new Error('迁移链接缺少参数');
  }
  const query: string = text.substring(queryIndex + 1);
  const params: QueryParam[] = parseQuery(query);
  const dataParam: string = findParam(params, 'data');
  if (dataParam.length === 0) {
    throw new Error('迁移链接缺少 data 参数');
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
    throw new Error('十六进制字符串长度非法');
  }
  const out: Uint8Array = new Uint8Array(text.length / 2);
  for (let i = 0; i < out.length; i++) {
    const high: number = HEX_DIGITS.indexOf(text.charAt(i * 2).toLowerCase());
    const low: number = HEX_DIGITS.indexOf(text.charAt(i * 2 + 1).toLowerCase());
    if (high < 0 || low < 0) {
      throw new Error('十六进制字符串含非法字符');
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
    throw new Error('账号 id 不能为空');
  }
  if (record.account.length === 0 && record.issuer.length === 0) {
    throw new Error('账号名称不能为空');
  }
  normalizeAlgorithm(record.algorithm);
  if (record.digits < 6 || record.digits > 8) {
    throw new Error('验证码位数必须是 6/7/8');
  }
  if (record.period < 1 || record.period > 3600) {
    throw new Error('周期必须是 1-3600 秒');
  }
  if (record.type !== 'totp' && record.type !== 'hotp') {
    throw new Error('OTP 类型必须是 totp 或 hotp');
  }
  if (!(record.counter >= 0) || Math.floor(record.counter) !== record.counter) {
    throw new Error('HOTP 计数器必须是非负整数');
  }
  if (!(record.sortOrder >= 0)) {
    throw new Error('排序值不能为负');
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
      throw new Error('二进制数据截断');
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
      throw new Error('二进制数据长度越界');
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
    throw new Error('账号元数据格式不正确');
  }
  const version: number = reader.readU8();
  if (version !== METADATA_VERSION) {
    throw new Error('账号元数据版本不支持: ' + String(version));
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
    throw new Error('备份数据格式不正确');
  }
  const version: number = reader.readU8();
  if (version !== VAULT_VERSION) {
    throw new Error('备份数据版本不支持: ' + String(version));
  }
  const count: number = reader.readU32();
  if (count > 10000) {
    throw new Error('备份账号数量异常');
  }
  const accounts: StoredAccount[] = [];
  for (let i = 0; i < count; i++) {
    const record: AccountRecord = decodeMetadata(reader.readBytes());
    const secret: Uint8Array = reader.readBytes();
    if (secret.length === 0) {
      throw new Error('备份数据包含空密钥');
    }
    accounts.push({ record: record, secret: secret });
  }
  if (reader.remaining() !== 0) {
    throw new Error('备份数据末尾存在多余内容');
  }
  return accounts;
}
/* #endregion */
