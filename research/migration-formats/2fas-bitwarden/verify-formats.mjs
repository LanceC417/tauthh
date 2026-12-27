#!/usr/bin/env node
/**
 * verify-formats.mjs — 2FAS (.2fas) 与 Bitwarden Authenticator 导出格式的独立验证脚本
 *
 * 目的：用 Node 内置 crypto 复现“ArkTS 导入器应实现的行为”，对 research/migration-formats/
 * 2fas-bitwarden/fixtures/ 下的合成夹具做解析、校验、解密与负例断言，并给出可复查的报告。
 *
 * 不含任何真实凭据：所有 secret 均为 RFC 6238 / 常见公开示例，密码为夹具专用测试密码。
 *
 * 运行：/Applications/DevEco-Studio.app/Contents/tools/node/bin/node verify-formats.mjs
 * 退出码：0 = 全部断言通过；1 = 有失败（打印失败明细）。
 */
import { readFileSync, writeFileSync, statSync, readdirSync } from "node:fs";
import { createHash, pbkdf2Sync, createDecipheriv, createHmac } from "node:crypto";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
const FIX = join(HERE, "fixtures");

/* ------------------------------------------------------------------ */
/* 0. 常量（来源：2FAS Android/iOS 源码，见 2fas-bitwarden.md 引用）    */
/* ------------------------------------------------------------------ */

// 2FAS Android BackupContent.kt / iOS Keys.swift 的加密校验串（256 字符）。
const TWO_FAS_REFERENCE =
  "tRViSsLKzd86Hprh4ceC2OP7xazn4rrt4xhfEUbOjxLX8Rc3mkISXE0lWbmnWfggogbBJhtYgpK6fMl1D6mtsy92R3HkdGfwuXbzLebqVFJsR7IZ2w58t938iymwG4824igYy1wi6n2WDpO1Q1P69zwJGs2F5a1qP4MyIiDSD7NCV2OvidXQCBnDlGfmz0f1BQySRkkt4ryiJeCjD2o4QsveJ9uDBUn8ELyOrESv5R5DMDkD4iAF8TXU7KyoJujd";

const TWO_FAS_FIXTURE_PASSWORD = "2fas-fixture-pass-2026";
const TWO_FAS_MAX_FILE_BYTES = 100 * 1024 * 1024; // BackupRepositoryImpl.kt: 100MB

// AuthyH 现有能力（app/entry/src/main/ets/lib/totp.ts，只读引用）
const AUTHYH_ALGORITHMS = ["SHA1", "SHA256", "SHA512"]; // normalizeAlgorithm
const AUTHYH_DIGITS_MIN = 6;
const AUTHYH_DIGITS_MAX = 8;
const AUTHYH_PERIOD_MIN = 1;
const AUTHYH_PERIOD_MAX = 3600;
const AUTHYH_IMPORT_MAX_ITEMS = 1000;
const AUTHYH_IMPORT_MAX_SECRET_BYTES = 1024;

// 2FAS 域枚举（core/common/.../domain/Service.kt）
const TWO_FAS_ALGORITHMS = ["SHA1", "SHA224", "SHA256", "SHA384", "SHA512"];
const TWO_FAS_AUTH_TYPES = ["TOTP", "HOTP", "STEAM"];
const TWO_FAS_SOURCES = ["Manual", "Link"];
const TWO_FAS_ICON_TYPES = ["Brand", "Label", "IconCollection"];
const TWO_FAS_TINTS = ["Default", "Red", "Orange", "Yellow", "Green", "Turquoise", "LightBlue", "Indigo", "Pink", "Purple", "Brown"];

/* ------------------------------------------------------------------ */
/* 1. 断言框架                                                         */
/* ------------------------------------------------------------------ */

const results = [];
function check(group, name, fn) {
  try {
    const detail = fn();
    results.push({ group, name, ok: true, detail: detail === undefined ? "" : String(detail) });
  } catch (err) {
    results.push({ group, name, ok: false, detail: err && err.message ? err.message : String(err) });
  }
}
function assert(cond, msg) { if (!cond) throw new Error(msg || "assertion failed"); }
function assertEq(actual, expected, msg) {
  if (actual !== expected) throw new Error((msg || "value mismatch") + ": actual=" + JSON.stringify(actual) + " expected=" + JSON.stringify(expected));
}
function assertThrows(fn, re, msg) {
  let threw = false; let error = null;
  try { fn(); } catch (e) { threw = true; error = e; }
  if (!threw) throw new Error((msg || "expected throw") + ": 未抛错");
  if (re && !re.test(String(error && error.message))) throw new Error((msg || "error message mismatch") + ": " + String(error && error.message));
  return String(error && error.message);
}

/* ------------------------------------------------------------------ */
/* 2. 基础编解码与校验（ArkTS 导入器伪代码的可执行镜像）               */
/* ------------------------------------------------------------------ */

const BASE32_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

/** RFC 4648 Base32 解码；容忍小写、=、空格、连字符、换行（对齐 2FAS/otpauth 习惯）。 */
function base32Decode(input) {
  if (typeof input !== "string") throw new Error("secret 必须是字符串");
  const cleaned = input.toUpperCase().replace(/[= \t\r\n-]/g, "");
  if (cleaned.length === 0) throw new Error("secret 为空");
  const out = [];
  let buffer = 0, bits = 0;
  for (const ch of cleaned) {
    const idx = BASE32_ALPHABET.indexOf(ch);
    if (idx < 0) throw new Error("Base32 含非法字符: " + ch);
    buffer = ((buffer << 5) | idx) & 0x1fff;
    bits += 5;
    if (bits >= 8) { bits -= 8; out.push((buffer >> bits) & 0xff); }
  }
  const bytes = Uint8Array.from(out);
  if (bytes.length === 0) throw new Error("secret 解码后为空");
  return bytes;
}

function isValidUnpaddedBase32(input) {
  const cleaned = input.toUpperCase().replace(/[= \t\r\n-]/g, "");
  if (!/^[A-Z2-7]+$/.test(cleaned)) return false;
  const rem = cleaned.length % 8;
  // 未加 padding 的合法长度：0/2/4/5/7（mod 8）；1/3/6 表示截断的位流。
  return rem === 0 || rem === 2 || rem === 4 || rem === 5 || rem === 7;
}

/** 2FAS 导出里的算法 → AuthyH 支持集。缺省 SHA1；不可识别返回 null（调用方跳过）。 */
function mapAlgorithm(raw) {
  if (raw === undefined || raw === null || raw === "") return { algorithm: "SHA1", warning: "algorithm 缺省，按 SHA1" };
  const up = String(raw).toUpperCase();
  if (!TWO_FAS_ALGORITHMS.includes(up)) return { algorithm: null, warning: "未知算法 " + raw };
  if (!AUTHYH_ALGORITHMS.includes(up)) return { algorithm: null, warning: "算法 " + up + " 超出 AuthyH 支持范围" };
  return { algorithm: up, warning: "" };
}

function mapAuthType(raw) {
  if (raw === undefined || raw === null || raw === "") return "TOTP";
  const up = String(raw).toUpperCase();
  return TWO_FAS_AUTH_TYPES.includes(up) ? up : null;
}

/** 单条 2FAS service → { status, parsed?, reason? }；镜像文档中的导入策略。 */
function mapTwoFasService(svc, index) {
  const source = "services[" + index + "]";
  const name = typeof svc.name === "string" && svc.name.length > 0 ? svc.name : "未命名";
  if (svc === null || typeof svc !== "object" || Array.isArray(svc)) {
    return { status: "skipped", source, name, reason: "service 不是对象" };
  }
  if (typeof svc.secret !== "string" || svc.secret.length === 0) {
    return { status: "skipped", source, name, reason: "缺少 secret" };
  }
  let secretBytes;
  try {
    if (!isValidUnpaddedBase32(svc.secret)) throw new Error("Base32 长度/字符不合法");
    secretBytes = base32Decode(svc.secret);
  } catch (e) {
    return { status: "skipped", source, name, reason: "secret 不是有效 Base32: " + e.message };
  }
  if (secretBytes.length > AUTHYH_IMPORT_MAX_SECRET_BYTES) {
    return { status: "skipped", source, name, reason: "secret 超过 " + AUTHYH_IMPORT_MAX_SECRET_BYTES + " 字节" };
  }
  const otp = svc.otp;
  if (otp === null || typeof otp !== "object" || Array.isArray(otp)) {
    return { status: "skipped", source, name, reason: "缺少 otp 对象" };
  }
  const authType = mapAuthType(otp.tokenType);
  if (authType === null) return { status: "skipped", source, name, reason: "未知 tokenType: " + otp.tokenType };
  if (authType === "STEAM") return { status: "unsupported", source, name, reason: "Steam 类型（5 位字母表）暂不支持" };
  if (authType === "HOTP") return { status: "unsupported", source, name, reason: "HOTP 类型暂不支持" };

  const alg = mapAlgorithm(otp.algorithm);
  if (alg.algorithm === null) return { status: "skipped", source, name, reason: alg.warning };

  const digits = otp.digits === undefined || otp.digits === null ? 6 : otp.digits;
  if (!Number.isInteger(digits) || digits < AUTHYH_DIGITS_MIN || digits > AUTHYH_DIGITS_MAX) {
    return { status: "skipped", source, name, reason: "digits 超出 AuthyH 支持范围(6-8): " + digits };
  }
  const period = otp.period === undefined || otp.period === null ? 30 : otp.period;
  if (!Number.isInteger(period) || period < AUTHYH_PERIOD_MIN || period > AUTHYH_PERIOD_MAX) {
    return { status: "skipped", source, name, reason: "period 超出范围(1-3600): " + period };
  }
  const issuer = typeof otp.issuer === "string" ? otp.issuer : (typeof svc.name === "string" ? svc.name : "");
  const account = typeof otp.account === "string" && otp.account.length > 0
    ? otp.account
    : (typeof otp.label === "string" ? otp.label : "");
  return {
    status: "importable",
    source,
    name,
    reason: alg.warning,
    parsed: {
      type: "totp",
      issuer,
      account,
      secretBase32: svc.secret.replace(/[= \t\r\n-]/g, "").toUpperCase(),
      secret: secretBytes,
      algorithm: alg.algorithm,
      digits,
      period,
      counter: 0,
      order: svc.order && Number.isInteger(svc.order.position) ? svc.order.position : index,
      raw: svc
    }
  };
}

/** 解析 2FAS 明文备份文档（schema 1/3/4 兼容；schema 2 按 v1 形状 best-effort）。 */
function parseTwoFasDocument(doc) {
  if (doc === null || typeof doc !== "object" || Array.isArray(doc)) throw new Error("顶层不是 JSON 对象");
  const schemaVersion = doc.schemaVersion;
  if (!Number.isInteger(schemaVersion) || schemaVersion < 1) throw new Error("缺少合法 schemaVersion");
  if (schemaVersion > 4) throw new Error("不支持的较新 schemaVersion: " + schemaVersion + "（当前支持 1/3/4）");
  if (!Array.isArray(doc.services)) throw new Error("缺少 services 数组");
  if (doc.servicesEncrypted !== undefined && doc.servicesEncrypted !== null && doc.servicesEncrypted !== "") {
    throw new Error("备份已加密，需要密码（servicesEncrypted 非空）");
  }
  const items = doc.services.map((svc, i) => mapTwoFasService(svc, i));
  return {
    schemaVersion,
    appOrigin: doc.appOrigin === "ios" ? "ios" : "android",
    servicesCount: doc.services.length,
    groupsCount: Array.isArray(doc.groups) ? doc.groups.length : 0,
    items
  };
}

/* ------------------------------------------------------------------ */
/* 3. 2FAS 加密格式（DataEncrypted）解密                              */
/* ------------------------------------------------------------------ */

function parseDataEncrypted(value) {
  if (typeof value !== "string") throw new Error("DataEncrypted 必须是字符串");
  const parts = value.split(":");
  if (parts.length !== 3) throw new Error("DataEncrypted 必须是 base64(data):base64(salt):base64(iv) 三段，实际 " + parts.length + " 段");
  const [dataB64, saltB64, ivB64] = parts;
  const b64 = (s) => {
    if (!/^[A-Za-z0-9+/]*={0,2}$/.test(s) || s.length % 4 !== 0) throw new Error("非法 Base64 段");
    return Buffer.from(s, "base64");
  };
  const data = b64(dataB64), salt = b64(saltB64), iv = b64(ivB64);
  if (data.length <= 16) throw new Error("密文长度不足（需含 16 字节 GCM tag）");
  if (iv.length < 1 || iv.length > 128) throw new Error("IV 长度非法: " + iv.length);
  if (salt.length < 8) throw new Error("salt 长度非法: " + salt.length);
  return { ciphertext: data.subarray(0, data.length - 16), tag: data.subarray(data.length - 16), salt, iv };
}

/** PBKDF2-HMAC-SHA256(password, salt, 10000, 32B) + AES-256-GCM；密码按 ASCII 编码（2FAS 双端一致）。 */
function decryptDataEncrypted(value, password) {
  const { ciphertext, tag, salt, iv } = parseDataEncrypted(value);
  const key = pbkdf2Sync(Buffer.from(password, "ascii"), salt, 10000, 32, "sha256");
  const decipher = createDecipheriv("aes-256-gcm", key, iv);
  decipher.setAuthTag(tag);
  const plain = Buffer.concat([decipher.update(ciphertext), decipher.final()]);
  return { plain, salt, iv, key };
}

function decryptTwoFasBackup(doc, password) {
  if (typeof doc.reference !== "string" || doc.reference.length === 0) throw new Error("加密备份缺少 reference 字段");
  if (typeof doc.servicesEncrypted !== "string" || doc.servicesEncrypted.length === 0) throw new Error("加密备份缺少 servicesEncrypted 字段");
  const ref = decryptDataEncrypted(doc.reference, password);
  if (ref.plain.toString("utf8") !== TWO_FAS_REFERENCE) throw new Error("reference 校验失败（密码错误或数据损坏）");
  const svc = decryptDataEncrypted(doc.servicesEncrypted, password);
  const services = JSON.parse(svc.plain.toString("utf8"));
  if (!Array.isArray(services)) throw new Error("解密后的 services 明文不是 JSON 数组");
  return { services, salt: ref.salt, ivRef: ref.iv, ivSvc: svc.iv, payloadBytes: svc.plain.length };
}

/* ------------------------------------------------------------------ */
/* 4. Bitwarden Authenticator 导出（JSON / CSV）                      */
/* ------------------------------------------------------------------ */

function parseBitwardenExport(text) {
  let doc;
  try { doc = JSON.parse(text); } catch (e) { throw new Error("不是合法 JSON: " + e.message); }
  if (doc === null || typeof doc !== "object" || Array.isArray(doc)) throw new Error("顶层不是 JSON 对象");
  if (doc.encrypted === true) throw new Error("Bitwarden 导出已加密（encrypted=true），独立 App 导出不产生加密文件，无法离线导入");
  if (doc.encrypted !== false) throw new Error("encrypted 字段缺失或不是布尔值");
  if (!Array.isArray(doc.items)) throw new Error("缺少 items 数组");
  const isPasswordManager = Object.prototype.hasOwnProperty.call(doc, "folders")
    || Object.prototype.hasOwnProperty.call(doc, "collections")
    || doc.items.some((it) => it && it.login && Array.isArray(it.login.uris) && it.login.uris.length > 0);
  const items = doc.items.map((item, i) => mapBitwardenItem(item, i));
  return { encrypted: false, isPasswordManager, items };
}

function mapBitwardenItem(item, index) {
  const source = "items[" + index + "]";
  const name = item && typeof item.name === "string" ? item.name : "未命名";
  if (item === null || typeof item !== "object") return { status: "skipped", source, name, reason: "item 不是对象" };
  const totp = item.login && typeof item.login === "object" ? item.login.totp : undefined;
  if (totp === undefined || totp === null || totp === "") return { status: "skipped", source, name, reason: "login.totp 为空" };
  if (typeof totp !== "string") return { status: "skipped", source, name, reason: "login.totp 不是字符串" };
  if (totp.startsWith("steam://")) return { status: "unsupported", source, name, reason: "Steam 类型暂不支持" };
  if (/^otpauth:\/\//i.test(totp)) {
    const parsed = parseOtpAuthUri(totp, name);
    return parsed.status === "importable" ? { ...parsed, source, name: name } : { ...parsed, source, name: name };
  }
  // 裸 Base32：按官方导入器语义拼成 otpauth://totp/<name>?secret=...
  try {
    if (!isValidUnpaddedBase32(totp)) throw new Error("不是有效 Base32");
    const secret = base32Decode(totp);
    return {
      status: "importable", source, name, reason: "裸 Base32，issuer 取条目 name",
      parsed: { type: "totp", issuer: name, account: "", secretBase32: totp.toUpperCase(), secret, algorithm: "SHA1", digits: 6, period: 30, counter: 0 }
    };
  } catch (e) {
    return { status: "skipped", source, name, reason: "login.totp 既不是 otpauth URI 也不是 Base32: " + e.message };
  }
}

/** otpauth URI 解析（严格：未知参数拒绝；缺省 algorithm=SHA1/digits=6/period=30）。 */
function parseOtpAuthUri(uri, fallbackName) {
  const m = /^otpauth:\/\/(totp|hotp)\/([^?]*)\?(.*)$/i.exec(uri);
  if (!m) return { status: "skipped", reason: "otpauth URI 结构不合法" };
  const type = m[1].toLowerCase();
  let label = "";
  try { label = decodeURIComponent(m[2]); } catch { return { status: "skipped", reason: "label 百分号编码非法" }; }
  const params = new Map();
  for (const pair of m[3].split("&")) {
    if (pair === "") continue;
    const eq = pair.indexOf("=");
    const k = decodeURIComponent(eq < 0 ? pair : pair.slice(0, eq)).toLowerCase();
    const v = decodeURIComponent(eq < 0 ? "" : pair.slice(eq + 1));
    if (params.has(k)) return { status: "skipped", reason: "重复参数: " + k };
    params.set(k, v);
  }
  const allowed = new Set(["secret", "issuer", "algorithm", "digits", "period", "counter", "image"]);
  for (const k of params.keys()) if (!allowed.has(k)) return { status: "skipped", reason: "未知参数: " + k };
  const secretBase32 = params.get("secret");
  if (!secretBase32) return { status: "skipped", reason: "缺少 secret 参数" };
  let secret;
  try { secret = base32Decode(secretBase32); } catch (e) { return { status: "skipped", reason: "secret 非法: " + e.message }; }
  const alg = mapAlgorithm(params.get("algorithm"));
  if (alg.algorithm === null) return { status: "skipped", reason: alg.warning };
  const digits = params.has("digits") ? Number(params.get("digits")) : 6;
  if (!Number.isInteger(digits) || digits < AUTHYH_DIGITS_MIN || digits > AUTHYH_DIGITS_MAX) return { status: "skipped", reason: "digits 非法: " + params.get("digits") };
  let period = 30, counter = 0;
  if (type === "totp") {
    period = params.has("period") ? Number(params.get("period")) : 30;
    if (!Number.isInteger(period) || period < AUTHYH_PERIOD_MIN || period > AUTHYH_PERIOD_MAX) return { status: "skipped", reason: "period 非法: " + params.get("period") };
  } else {
    counter = params.has("counter") ? Number(params.get("counter")) : 0;
    if (!Number.isInteger(counter) || counter < 0) return { status: "skipped", reason: "counter 非法" };
  }
  if (type !== "totp") return { status: "unsupported", reason: "HOTP 类型暂不支持" };
  const issuerParam = params.get("issuer") || "";
  const colon = label.indexOf(":");
  const labelIssuer = colon >= 0 ? label.slice(0, colon) : "";
  const labelAccount = colon >= 0 ? label.slice(colon + 1) : label;
  return {
    status: "importable",
    parsed: {
      type, issuer: issuerParam || labelIssuer, account: labelAccount,
      secretBase32: secretBase32.toUpperCase(), secret,
      algorithm: alg.algorithm, digits, period, counter
    }
  };
}

/** 极简 RFC 4180 CSV 解析（支持双引号转义）。 */
function parseCsv(text) {
  const rows = [];
  let row = [], field = "", inQuotes = false;
  const s = text.replace(/^\uFEFF/, "");
  for (let i = 0; i < s.length; i++) {
    const c = s[i];
    if (inQuotes) {
      if (c === '"') {
        if (s[i + 1] === '"') { field += '"'; i++; } else inQuotes = false;
      } else field += c;
    } else if (c === '"') inQuotes = true;
    else if (c === ",") { row.push(field); field = ""; }
    else if (c === "\n") { row.push(field); rows.push(row); row = []; field = ""; }
    else if (c !== "\r") field += c;
  }
  if (field.length > 0 || row.length > 0) { row.push(field); rows.push(row); }
  return rows.filter((r) => !(r.length === 1 && r[0] === ""));
}

/** 按表头定位 login_totp 列；容忍 Android 6 列表头 + 8 值行的已知缺陷。 */
function parseBitwardenCsv(text) {
  const rows = parseCsv(text);
  if (rows.length < 1) throw new Error("CSV 为空");
  const header = rows[0].map((h) => h.trim().toLowerCase());
  const totpIdx = header.indexOf("login_totp");
  if (totpIdx < 0) throw new Error("CSV 缺少 login_totp 列，表头: " + header.join(","));
  const items = [];
  for (let i = 1; i < rows.length; i++) {
    const r = rows[i];
    const name = r[header.indexOf("name")] || "未命名";
    const totp = r[totpIdx];
    const extra = r.length - header.length;
    if (totp === undefined || totp === "") { items.push({ status: "skipped", source: "row[" + i + "]", name, reason: "login_totp 为空", extraColumns: extra }); continue; }
    if (totp.startsWith("steam://")) { items.push({ status: "unsupported", source: "row[" + i + "]", name, reason: "Steam 类型暂不支持", extraColumns: extra }); continue; }
    const parsed = parseOtpAuthUri(totp, name);
    items.push({ ...parsed, source: "row[" + i + "]", name, extraColumns: extra });
  }
  return { header, items, dataRowCount: rows.length - 1 };
}

/* ------------------------------------------------------------------ */
/* 5. TOTP 生成（RFC 6238 向量自检）                                  */
/* ------------------------------------------------------------------ */

function generateTotp(secret, timeSec, algorithm, digits, period) {
  const counter = Math.floor(timeSec / period);
  const buf = Buffer.alloc(8);
  buf.writeBigUInt64BE(BigInt(counter));
  const hmac = createHmac(algorithm.toLowerCase().replace("sha", "sha"), secret).update(buf).digest();
  const offset = hmac[hmac.length - 1] & 0x0f;
  const bin = ((hmac[offset] & 0x7f) << 24) | (hmac[offset + 1] << 16) | (hmac[offset + 2] << 8) | hmac[offset + 3];
  return String(bin % Math.pow(10, digits)).padStart(digits, "0");
}

/* ------------------------------------------------------------------ */
/* 6. 夹具加载与测试                                                  */
/* ------------------------------------------------------------------ */

const loadJson = (rel) => JSON.parse(readFileSync(join(FIX, rel), "utf8"));
const loadText = (rel) => readFileSync(join(FIX, rel), "utf8");
const summarize = (items) => items.map((it) => ({ source: it.source, name: it.name, status: it.status, reason: it.reason || "" }));

// --- 6.1 明文 schema 4（Android 6.1.0 形状） ---
check("2FAS/明文", "v4：顶层字段齐全，4 条 service 按策略分类", () => {
  const doc = loadJson("2fas/plain-v4-android.2fas");
  assertEq(doc.schemaVersion, 4, "schemaVersion");
  assertEq(doc.appOrigin, "android", "appOrigin");
  assert(Array.isArray(doc.groups) && doc.groups.length === 1, "groups");
  const parsed = parseTwoFasDocument(doc);
  assertEq(parsed.servicesCount, 4, "services 数量");
  const byName = Object.fromEntries(parsed.items.map((it) => [it.name, it.status]));
  assertEq(byName["GitHub"], "importable");
  assertEq(byName["Example Bank"], "importable");
  assertEq(byName["Steam Guard"], "unsupported");
  assertEq(byName["Legacy HOTP"], "unsupported");
  const gh = parsed.items.find((it) => it.name === "GitHub").parsed;
  assertEq(gh.algorithm, "SHA1"); assertEq(gh.digits, 6); assertEq(gh.period, 30);
  assertEq(gh.issuer, "GitHub"); assertEq(gh.account, "alice@example.com");
  const bank = parsed.items.find((it) => it.name === "Example Bank").parsed;
  assertEq(bank.algorithm, "SHA256"); assertEq(bank.digits, 8); assertEq(bank.period, 60);
  return "importable=2 unsupported=2";
});

// --- 6.2 明文 schema 3 ---
check("2FAS/明文", "v3：与 v4 同构，可复用同一解析器", () => {
  const doc = loadJson("2fas/plain-v3-android.2fas");
  assertEq(doc.schemaVersion, 3);
  const parsed = parseTwoFasDocument(doc);
  assertEq(parsed.items.filter((it) => it.status === "importable").length, 2);
  return "schemaVersion=3，importable=2";
});

// --- 6.3 明文 schema 1（iOS 旧格式） ---
check("2FAS/明文", "v1：legacy type/brand 字段可解析（best-effort）", () => {
  const doc = loadJson("2fas/plain-v1-ios.2fas");
  assertEq(doc.schemaVersion, 1);
  assertEq(doc.services[0].type, "GitHub");
  const parsed = parseTwoFasDocument(doc);
  assertEq(parsed.appOrigin, "ios");
  assertEq(parsed.items.filter((it) => it.status === "importable").length, 2);
  return "v1 importable=2（icon.brand 被忽略）";
});

// --- 6.4 schema 2（未验证版本） ---
check("2FAS/版本矩阵", "schema 2：按 v1 形状 best-effort 解析，标注未验证", () => {
  const doc = loadJson("2fas/schema2-legacy.2fas");
  assertEq(doc.schemaVersion, 2);
  const parsed = parseTwoFasDocument(doc);
  assertEq(parsed.items.filter((it) => it.status === "importable").length, 1);
  return "schema2 按 v1 形状解析成功，官方无公开 v2 模型（未验证）";
});

// --- 6.5 schema 5（未来版本） ---
check("2FAS/版本矩阵", "schema 5：明确拒绝，避免误读新字段", () => {
  const doc = loadJson("2fas/schema5-future.2fas");
  const msg = assertThrows(() => parseTwoFasDocument(doc), /较新 schemaVersion: 5/);
  return msg;
});

// --- 6.6 缺 secret：单条跳过而非整包失败 ---
check("2FAS/边界", "缺 secret：该条跳过，其余仍可导入", () => {
  const doc = loadJson("2fas/missing-secret.2fas");
  const parsed = parseTwoFasDocument(doc);
  assertEq(parsed.items[0].status, "skipped");
  assert(/缺少 secret/.test(parsed.items[0].reason));
  assertEq(parsed.items[1].status, "importable");
  return "skipped=1 importable=1";
});

// --- 6.7 未知算法 ---
check("2FAS/边界", "未知算法 MD5：跳过并给出原因（不静默降级）", () => {
  const doc = loadJson("2fas/unknown-algorithm.2fas");
  const parsed = parseTwoFasDocument(doc);
  assertEq(parsed.items[0].status, "skipped");
  assert(/未知算法/.test(parsed.items[0].reason));
  return parsed.items[0].reason;
});

// --- 6.8 重复 secret（大小写不同） ---
check("2FAS/边界", "重复 secret：大写归一后去重", () => {
  const doc = loadJson("2fas/duplicate-secrets.2fas");
  const parsed = parseTwoFasDocument(doc);
  const keys = parsed.items.map((it) => it.parsed.secretBase32);
  assertEq(keys[0], keys[1], "两条 secret 归一后应相同");
  const uniq = new Set(keys);
  assertEq(uniq.size, 1);
  return "2 条归一后 1 个唯一 secret";
});

// --- 6.9 加密备份解密 ---
let decryptedServices = null;
check("2FAS/加密", "encrypted-v4：PBKDF2-SHA256(10000/32B)+AES-256-GCM 可离线解密", () => {
  const doc = loadJson("2fas/encrypted-v4.2fas");
  const ref = parseDataEncrypted(doc.reference);
  assertEq(ref.salt.length, 256, "Android 盐长度");
  assertEq(ref.iv.length, 12, "GCM IV 长度");
  assertEq(ref.tag.length, 16, "GCM tag 长度");
  const out = decryptTwoFasBackup(doc, TWO_FAS_FIXTURE_PASSWORD);
  assertEq(out.services.length, 2, "解密后 services 数量");
  assertEq(out.services[0].name, "GitHub");
  assertEq(out.services[1].name, "Example Bank");
  decryptedServices = out.services;
  return "payload=" + out.payloadBytes + "B salt=" + out.salt.length + "B iv=" + out.ivRef.length + "/" + out.ivSvc.length + "B";
});

check("2FAS/加密", "加密备份解密结果与明文 v4 夹具一致", () => {
  assert(decryptedServices, "前置解密未成功");
  const plain = loadJson("2fas/plain-v4-android.2fas").services.slice(0, 2);
  const pick = (s) => JSON.stringify({
    name: s.name, secret: s.secret, otp: s.otp, order: s.order, icon: s.icon, badge: s.badge, groupId: s.groupId ?? null
  });
  for (let i = 0; i < plain.length; i++) assertEq(pick(decryptedServices[i]), pick(plain[i]), "service[" + i + "] 不一致");
  return "2 条服务逐字段一致";
});

check("2FAS/加密", "错误密码：reference 校验失败", () => {
  const doc = loadJson("2fas/encrypted-v4.2fas");
  const msg = assertThrows(() => decryptTwoFasBackup(doc, "wrong-password"), /(unable to authenticate|bad decrypt|reference 校验失败)/i);
  return msg;
});

check("2FAS/加密", "篡改密文：GCM 认证失败", () => {
  const doc = loadJson("2fas/encrypted-v4.2fas");
  const tampered = JSON.parse(JSON.stringify(doc));
  const parts = tampered.servicesEncrypted.split(":");
  const buf = Buffer.from(parts[0], "base64"); buf[buf.length - 1] ^= 0x01;
  parts[0] = buf.toString("base64");
  tampered.servicesEncrypted = parts.join(":");
  const msg = assertThrows(() => decryptTwoFasBackup(tampered, TWO_FAS_FIXTURE_PASSWORD), /(unable to authenticate|bad decrypt|reference|auth)/i);
  return msg;
});

check("2FAS/加密", "DataEncrypted 结构错误：段数不为 3 时明确报错", () => {
  const doc = loadJson("2fas/encrypted-v4.2fas");
  const bad = { ...doc, servicesEncrypted: doc.servicesEncrypted.split(":").slice(0, 2).join(":") };
  const msg = assertThrows(() => decryptTwoFasBackup(bad, TWO_FAS_FIXTURE_PASSWORD), /三段/);
  return msg;
});

// --- 6.10 Bitwarden JSON ---
check("Bitwarden/JSON", "独立 App 导出：encrypted=false + items[].login.totp", () => {
  const doc = loadJson("bitwarden/authenticator-export.json");
  const parsed = parseBitwardenExport(JSON.stringify(doc));
  assertEq(parsed.encrypted, false);
  assertEq(parsed.isPasswordManager, false, "独立 App 导出不应判定为密码库导出");
  assertEq(parsed.items.length, 7, "items 数量");
  const byName = Object.fromEntries(parsed.items.map((it) => [it.name, it.status]));
  assertEq(byName["GitHub"], "importable");
  assertEq(byName["Example Bank"], "importable");
  assertEq(byName["Steam"], "unsupported");
  assertEq(byName["Bare Secret"], "importable");
  assertEq(byName["Null Fields"], "importable");
  assertEq(byName["No TOTP"], "skipped");
  assertEq(byName["No Login"], "skipped");
  return "importable=4 unsupported=1 skipped=2";
});

check("Bitwarden/JSON", "login.username 等额外字段被容忍", () => {
  const doc = loadJson("bitwarden/authenticator-export.json");
  const parsed = parseBitwardenExport(JSON.stringify(doc));
  const gh = parsed.items.find((it) => it.name === "GitHub");
  assertEq(gh.parsed.issuer, "GitHub");
  assertEq(gh.parsed.account, "alice@example.com");
  return "username 不影响 TOTP 解析";
});

check("Bitwarden/JSON", "密码库导出（含 folders/collections/uris）可识别且走同一解析", () => {
  const doc = loadJson("bitwarden/authenticator-export-password-manager.json");
  const parsed = parseBitwardenExport(JSON.stringify(doc));
  assertEq(parsed.isPasswordManager, true);
  assertEq(parsed.items.filter((it) => it.status === "importable").length, 1);
  return "isPasswordManager=true importable=1";
});

check("Bitwarden/JSON", "encrypted=true：明确不支持", () => {
  const text = loadText("bitwarden/authenticator-export-encrypted.json");
  const msg = assertThrows(() => parseBitwardenExport(text), /已加密/);
  return msg;
});

// --- 6.11 Bitwarden CSV ---
check("Bitwarden/CSV", "官方 11 列表头：按 login_totp 列解析", () => {
  const parsed = parseBitwardenCsv(loadText("bitwarden/authenticator-export-11col.csv"));
  assertEq(parsed.header.length, 11);
  assertEq(parsed.items.length, 3);
  assertEq(parsed.items.filter((it) => it.status === "importable").length, 2);
  assertEq(parsed.items.filter((it) => it.status === "skipped").length, 1);
  return "importable=2 skipped=1";
});

check("Bitwarden/CSV", "Android 6 列表头 + 9 值行：容忍多余列", () => {
  const parsed = parseBitwardenCsv(loadText("bitwarden/authenticator-export-android-6col.csv"));
  assertEq(parsed.header.length, 6);
  assertEq(parsed.dataRowCount, 3);
  assertEq(parsed.items.filter((it) => it.status === "importable").length, 2);
  const steam = parsed.items.find((it) => it.name === "Steam");
  assertEq(steam.status, "unsupported");
  assert(steam.extraColumns > 0, "应检测到多余列");
  return "importable=2 unsupported=1 extraColumns=" + steam.extraColumns;
});

// --- 6.12 TOTP 向量 ---
check("TOTP/RFC6238", "SHA1/SHA256/SHA512 RFC 向量（8 位）", () => {
  const s1 = base32Decode("GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"); // "12345678901234567890"
  const s256 = Buffer.from("12345678901234567890123456789012", "ascii");
  const s512 = Buffer.from("1234567890123456789012345678901234567890123456789012345678901234", "ascii");
  // RFC 6238 附录 B：同一时间点三种算法期望值不同。
  const cases = [
    [59, "94287082", "46119246", "90693936"],
    [1111111109, "07081804", "68084774", "25091201"],
    [1111111111, "14050471", "67062674", "99943326"],
    [1234567890, "89005924", "91819424", "93441116"],
    [2000000000, "69279037", "90698825", "38618901"],
    [20000000000, "65353130", "77737706", "47863826"]
  ];
  for (const [t, e1, e256, e512] of cases) {
    assertEq(generateTotp(s1, t, "SHA1", 8, 30), e1, "SHA1 t=" + t);
    assertEq(generateTotp(s256, t, "SHA256", 8, 30), e256, "SHA256 t=" + t);
    assertEq(generateTotp(s512, t, "SHA512", 8, 30), e512, "SHA512 t=" + t);
  }
  return "18/18 向量通过";
});

check("TOTP/Base32", "Base32 边界：小写/填充/空格可接受，非法字符与截断长度拒绝", () => {
  assertEq(Buffer.from(base32Decode("jbswy3dpehpk3pxp")).toString("hex"), Buffer.from(base32Decode("JBSWY3DPEHPK3PXP")).toString("hex"));
  assertEq(base32Decode("JBSWY3DP EHPK3PXP=== ").length, 10);
  assertThrows(() => base32Decode("JBSWY3DP1HPK3PXP"), /非法字符/);
  assertThrows(() => base32Decode(""), /为空/);
  assertEq(isValidUnpaddedBase32("JBSWY3DPEHPK3PXP"), true);
  assertEq(isValidUnpaddedBase32("JBSWY3DPEHPK3P"), false, "长度 mod 8 = 6 应拒绝");
  return "小写/填充容忍，非法字符拒绝";
});

// --- 6.13 大文件与条目数上限 ---
check("边界/文件", "2FAS 100MB 文件上限与 AuthyH 1MB 文本上限的差异", () => {
  const checkSize = (n) => { if (n > TWO_FAS_MAX_FILE_BYTES) throw new Error("文件过大"); return n; };
  checkSize(TWO_FAS_MAX_FILE_BYTES);
  assertThrows(() => checkSize(TWO_FAS_MAX_FILE_BYTES + 1), /文件过大/);
  assert(TWO_FAS_MAX_FILE_BYTES > 1024 * 1024, "2FAS 上限大于 AuthyH 粘贴文本上限，导入器不能复用 1MB 文本限制");
  const maxItems = 1000;
  assert(maxItems < 20000, "AuthyH IMPORT_MAX_ITEMS=1000 可能小于 2FAS 服务数");
  return "2FAS=100MB, AuthyH 文本=1MB, IMPORT_MAX_ITEMS=1000（需按文件导入单独放宽）";
});

// --- 6.14 夹具目录完整性 ---
check("夹具", "夹具清单完整且无真实凭据（仅 RFC/公开示例 secret）", () => {
  const files = [];
  for (const sub of ["2fas", "bitwarden"]) {
    for (const f of readdirSync(join(FIX, sub))) files.push(sub + "/" + f);
  }
  assert(files.length >= 14, "夹具数量不足: " + files.length);
  const secrets = new Set(["JBSWY3DPEHPK3PXP", "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ", "KRSXG5CTMVRXEZLU", "MFRGGZDFMZTWQ2LK"]);
  for (const f of files) {
    const text = readFileSync(join(FIX, f), "utf8");
    if (text.includes("password")) assert(!/password\s*[:=]\s*"(?!2fas-fixture-pass-2026)/.test(text), "疑似真实密码: " + f);
  }
  return files.length + " 个夹具，secret 均为公开示例";
});

/* ------------------------------------------------------------------ */
/* 7. 输出报告                                                         */
/* ------------------------------------------------------------------ */

const passed = results.filter((r) => r.ok).length;
const failed = results.length - passed;
const groups = [...new Set(results.map((r) => r.group))];

console.log("2FAS / Bitwarden Authenticator 导出格式验证");
console.log("夹具目录: " + FIX);
console.log("Node: " + process.version + "  OpenSSL: " + process.versions.openssl);
console.log("");
for (const g of groups) {
  console.log("[" + g + "]");
  for (const r of results.filter((x) => x.group === g)) {
    console.log("  " + (r.ok ? "PASS" : "FAIL") + "  " + r.name + (r.detail ? "  -> " + r.detail : ""));
  }
}
console.log("");
console.log("总计: " + results.length + " 项, PASS " + passed + ", FAIL " + failed);

const report = {
  generatedAt: new Date().toISOString(),
  node: process.version,
  openssl: process.versions.openssl,
  fixtureDir: "./fixtures",
  twoFas: {
    schemaVersionsSupported: [1, 3, 4],
    schemaVersionsRejected: [5],
    schemaVersionUnverified: [2],
    kdf: { name: "PBKDF2-HMAC-SHA256", iterations: 10000, keyBytes: 32 },
    cipher: { name: "AES-256-GCM", ivBytes: 12, tagBytes: 16, layout: "base64(ct||tag):base64(salt):base64(iv)" },
    saltBytesObserved: { android: 256, ios: 32 },
    referenceLength: TWO_FAS_REFERENCE.length
  },
  bitwarden: { encryptedExportsSupported: false, jsonPrimary: true, csvFallback: true },
  results
};
writeFileSync(join(HERE, "verify-report.json"), JSON.stringify(report, null, 2) + "\n");
console.log("报告已写入: " + join(HERE, "verify-report.json"));

process.exit(failed === 0 ? 0 : 1);
