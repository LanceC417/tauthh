// TauthH 迁移导入文件格式测试（2FAS / Bitwarden / Ente；Node 直接运行）
// 运行：node tools/importFiles.test.mjs
//
// 覆盖：文件格式识别、2FAS 明文/加密（PBKDF2+AES-GCM 用 node:crypto 注入）、
//       Bitwarden JSON/CSV、Ente 明文导出与加密备份边界、
//       文件大小与条目数量上限、逐条不支持原因。全部使用合成夹具。
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createDecipheriv, pbkdf2Sync } from 'node:crypto';
import {
  IMPORT_FILE_2FAS,
  IMPORT_FILE_AEGIS,
  IMPORT_FILE_BITWARDEN_CSV,
  IMPORT_FILE_BITWARDEN_JSON,
  IMPORT_FILE_ENTE_ENCRYPTED,
  IMPORT_FILE_OTPAUTH_TEXT,
  IMPORT_FILE_UNKNOWN,
  IMPORT_MAX_FILE_CHARS,
  IMPORT_STATUS_IMPORTABLE,
  decryptTwoFasBackup,
  detectImportFileFormat,
  decryptEnteBackup,
  inspectEnteBackup,
  inspectTwoFasBackup,
  parseBitwardenCsv,
  parseBitwardenJson,
  parseEntePlaintextExport,
  parseTwoFasPlain
} from '../app/entry/src/main/ets/lib/totp.ts';

const fixture = (relativePath) => readFileSync(new URL(relativePath, import.meta.url), 'utf8');
const fullFixtures = '../research/migration-formats/2fas-bitwarden/fixtures';
const synthetic = '../research/migration-formats/fixtures';
const enteFixtures = '../research/migration-formats/ente/verify';

const twoFasPlain = fixture(synthetic + '/2fas-synthetic-v4.2fas');
const twoFasEncrypted = fixture(synthetic + '/2fas-synthetic-encrypted-v4.2fas');
const TWO_FAS_PASSWORD = '2fas-fixture-pass-2026';
const bitwardenJson = fixture(synthetic + '/bitwarden-authenticator-synthetic.json');
const bitwardenCsv = fixture(synthetic + '/bitwarden-authenticator-synthetic.csv');
const entePlaintext = fixture(enteFixtures + '/sample.plaintext.txt');
const enteEncrypted = fixture(enteFixtures + '/sample.encrypted.json');
const aegisPlain = fixture('./fixtures/migration/aegis_plain.json');

const nodeTwoFasCrypto = {
  async pbkdf2Sha256(password, salt, iterations, keySize) {
    const out = pbkdf2Sync(Buffer.from(password), Buffer.from(salt), iterations, keySize, 'sha256');
    return new Uint8Array(out);
  },
  async aesGcmDecrypt(key, iv, ctAndTag) {
    const tag = ctAndTag.subarray(ctAndTag.length - 16);
    const ct = ctAndTag.subarray(0, ctAndTag.length - 16);
    const decipher = createDecipheriv('aes-256-gcm', Buffer.from(key), Buffer.from(iv));
    decipher.setAuthTag(Buffer.from(tag));
    const out = Buffer.concat([decipher.update(Buffer.from(ct)), decipher.final()]);
    return new Uint8Array(out);
  }
};

let passed = 0;
const test = async (name, fn) => {
  try {
    await fn();
    passed++;
    console.log('  ✓ ' + name);
  } catch (err) {
    console.error('  ✗ ' + name);
    throw err;
  }
};
const rejects = async (promise, expectedText) => {
  let error = null;
  try {
    await promise;
  } catch (err) {
    error = err;
  }
  assert.ok(error instanceof Error, '应当抛出错误');
  assert.ok(error.message.includes(expectedText), '错误信息应包含「' + expectedText + '」，实际为「' + error.message + '」');
};

// --- 文件格式识别 ---
await test('detectImportFileFormat 识别 2FAS / Bitwarden / Aegis / Ente / 通用文本', () => {
  assert.equal(detectImportFileFormat(twoFasPlain), IMPORT_FILE_2FAS);
  assert.equal(detectImportFileFormat(twoFasEncrypted), IMPORT_FILE_2FAS);
  assert.equal(detectImportFileFormat(bitwardenJson), IMPORT_FILE_BITWARDEN_JSON);
  assert.equal(detectImportFileFormat(bitwardenCsv), IMPORT_FILE_BITWARDEN_CSV);
  assert.equal(detectImportFileFormat(aegisPlain), IMPORT_FILE_AEGIS);
  assert.equal(detectImportFileFormat(enteEncrypted), IMPORT_FILE_ENTE_ENCRYPTED);
  assert.equal(detectImportFileFormat(entePlaintext), IMPORT_FILE_OTPAUTH_TEXT);
});

await test('detectImportFileFormat 对无法识别的文件返回 unknown', () => {
  assert.equal(detectImportFileFormat(''), IMPORT_FILE_UNKNOWN);
  assert.equal(detectImportFileFormat('{"hello":1}'), IMPORT_FILE_UNKNOWN);
  assert.equal(detectImportFileFormat('just some text'), IMPORT_FILE_UNKNOWN);
});

// 回归：旧实现只在前 4096 个字符里找关键字，条目一多、关键字段排在后面就判成 unknown。
await test('detectImportFileFormat 不受文件大小与字段顺序影响', () => {
  const template = JSON.parse(twoFasPlain);
  const services = Array.from({ length: 200 }, (_, i) => ({ ...template.services[0], name: 'Service ' + i }));
  const large = JSON.stringify({ ...template, services });
  assert.ok(large.indexOf('"schemaVersion"') > 4096, '样本必须让 schemaVersion 落在 4096 字符之后');
  assert.equal(detectImportFileFormat(large), IMPORT_FILE_2FAS);

  const folders = Array.from({ length: 200 }, (_, i) => ({ id: 'folder-' + i, name: 'Folder ' + i }));
  assert.equal(detectImportFileFormat(JSON.stringify({ encrypted: false, folders, items: [] })),
    IMPORT_FILE_BITWARDEN_JSON);

  const slots = Array.from({ length: 40 }, () => ({ type: 1, key: 'a'.repeat(64), salt: 'b'.repeat(64) }));
  assert.equal(detectImportFileFormat(JSON.stringify({ version: 1, header: { slots, params: {} }, db: 'AAAA' })),
    IMPORT_FILE_AEGIS);
});

await test('detectImportFileFormat 只看顶层字段，条目内容里的同名文字不影响判断', () => {
  const aegis = JSON.parse(aegisPlain);
  aegis.note = '"kdfParams" "encryptedData"';
  assert.equal(detectImportFileFormat(JSON.stringify({ note: { kdfParams: 1, encryptedData: 'x' }, ...aegis })),
    IMPORT_FILE_AEGIS);
  assert.equal(detectImportFileFormat('{"schemaVersion":4,"services":['), IMPORT_FILE_UNKNOWN);
  assert.equal(detectImportFileFormat('\ufeff' + twoFasPlain), IMPORT_FILE_2FAS);
});

// --- 2FAS 明文 ---
await test('2FAS 明文 v4 预览：2 条可导入，Steam/HOTP 明确不支持', () => {
  const result = parseTwoFasPlain(twoFasPlain, '2FAS 备份');
  assert.equal(result.candidates.length, 2);
  assert.equal(result.skipped.length, 2);
  const github = result.candidates[0].parsed;
  assert.equal(github.issuer, 'GitHub');
  assert.equal(github.account, 'alice@example.com');
  assert.equal(github.algorithm, 'SHA1');
  assert.equal(github.digits, 6);
  assert.equal(github.period, 30);
  const bank = result.candidates[1].parsed;
  assert.equal(bank.issuer, 'Example Bank');
  assert.equal(bank.algorithm, 'SHA256');
  assert.equal(bank.digits, 8);
  assert.equal(bank.period, 60);
  assert.ok(result.skipped.some((item) => item.reason.includes('Steam')));
  assert.ok(result.skipped.some((item) => item.reason.includes('HOTP')));
});

await test('2FAS inspectTwoFasBackup 区分明文与加密', () => {
  const plain = inspectTwoFasBackup(twoFasPlain);
  assert.equal(plain.encrypted, false);
  assert.equal(plain.schemaVersion, 4);
  assert.equal(plain.serviceCount, 4);
  const encrypted = inspectTwoFasBackup(twoFasEncrypted);
  assert.equal(encrypted.encrypted, true);
  assert.equal(encrypted.schemaVersion, 4);
  assert.equal(encrypted.serviceCount, 0);
});

await test('2FAS 加密备份解密后与明文导出结果一致', async () => {
  const encryptedResult = await decryptTwoFasBackup(twoFasEncrypted, TWO_FAS_PASSWORD, nodeTwoFasCrypto, '2FAS 加密备份');
  const plainResult = parseTwoFasPlain(twoFasPlain, '2FAS 备份');
  assert.equal(encryptedResult.candidates.length, plainResult.candidates.length);
  const keyOf = (parsed) => [parsed.issuer, parsed.account, parsed.secretBase32, parsed.algorithm, parsed.digits, parsed.period].join('|');
  assert.deepEqual(
    encryptedResult.candidates.map((item) => keyOf(item.parsed)).sort(),
    plainResult.candidates.map((item) => keyOf(item.parsed)).sort()
  );
});

await test('2FAS 加密备份：错误密码停止并提示', async () => {
  await rejects(decryptTwoFasBackup(twoFasEncrypted, 'wrong-password', nodeTwoFasCrypto, '2FAS 加密备份'), '密码错误');
});

await test('2FAS 加密备份：非 ASCII 密码明确拒绝', async () => {
  await rejects(decryptTwoFasBackup(twoFasEncrypted, '密码-123', nodeTwoFasCrypto, '2FAS 加密备份'), 'ASCII');
});

await test('2FAS 明文解析会拒绝加密备份并提示输入密码', async () => {
  let error = null;
  try {
    parseTwoFasPlain(twoFasEncrypted, '2FAS 备份');
  } catch (err) {
    error = err;
  }
  assert.ok(error instanceof Error);
  assert.ok(error.message.includes('加密'));
});

await test('2FAS 版本 2 best-effort、版本 5 拒绝', () => {
  const legacy = parseTwoFasPlain(fixture(fullFixtures + '/2fas/schema2-legacy.2fas'), '2FAS 备份');
  assert.equal(legacy.candidates.length, 1);
  assert.equal(legacy.candidates[0].parsed.account, 'alice@example.com');
  let error = null;
  try {
    parseTwoFasPlain(fixture(fullFixtures + '/2fas/schema5-future.2fas'), '2FAS 备份');
  } catch (err) {
    error = err;
  }
  assert.ok(error instanceof Error);
  assert.ok(error.message.includes('过新'));
});

await test('2FAS v1 iOS 旧格式可导入', () => {
  const result = parseTwoFasPlain(fixture(fullFixtures + '/2fas/plain-v1-ios.2fas'), '2FAS 备份');
  assert.equal(result.candidates.length, 2);
  assert.equal(result.candidates[1].parsed.issuer, 'Email');
});

await test('2FAS 缺失密钥与未知算法逐条跳过而不是静默导入', () => {
  const missing = parseTwoFasPlain(fixture(fullFixtures + '/2fas/missing-secret.2fas'), '2FAS 备份');
  assert.equal(missing.candidates.length, 1);
  assert.equal(missing.candidates[0].parsed.issuer, 'GitHub');
  assert.equal(missing.skipped.length, 1);
  assert.ok(missing.skipped[0].reason.includes('密钥'));
  const unknown = parseTwoFasPlain(fixture(fullFixtures + '/2fas/unknown-algorithm.2fas'), '2FAS 备份');
  assert.equal(unknown.candidates.length, 0);
  assert.equal(unknown.skipped.length, 1);
  assert.ok(unknown.skipped[0].reason.includes('不支持'));
});

// --- Bitwarden ---
await test('Bitwarden Authenticator JSON：otpauth 保留参数，steam/空条目跳过', () => {
  const result = parseBitwardenJson(bitwardenJson, 'Bitwarden 导出');
  assert.equal(result.candidates.length, 4);
  assert.equal(result.skipped.length, 3);
  const bank = result.candidates[1].parsed;
  assert.equal(bank.issuer, 'Example Bank');
  assert.equal(bank.algorithm, 'SHA256');
  assert.equal(bank.digits, 8);
  assert.equal(bank.period, 60);
  const bare = result.candidates[2].parsed;
  assert.equal(bare.type, 'totp');
  assert.equal(bare.secretBase32, 'MFRGGZDFMZTWQ2LK');
  assert.equal(bare.issuer, 'Bare Secret');
  assert.ok(result.skipped.some((item) => item.reason.includes('Steam')));
  assert.ok(result.skipped.filter((item) => item.reason.includes('不含验证码')).length === 2);
});

await test('Bitwarden 密码库导出可导入（只读 totp 字段）', () => {
  const result = parseBitwardenJson(fixture(fullFixtures + '/bitwarden/authenticator-export-password-manager.json'), 'Bitwarden 导出');
  assert.ok(result.candidates.length >= 1);
  assert.ok(result.candidates.some((item) => item.parsed.issuer.includes('PM GitHub')));
});

await test('Bitwarden 加密导出明确拒绝', () => {
  let error = null;
  try {
    parseBitwardenJson(fixture(fullFixtures + '/bitwarden/authenticator-export-encrypted.json'), 'Bitwarden 导出');
  } catch (err) {
    error = err;
  }
  assert.ok(error instanceof Error);
  assert.ok(error.message.includes('不支持导入'));
});

await test('Bitwarden CSV 官方 11 列与 Android 6 列残缺表头均可导入', () => {
  const official = parseBitwardenCsv(bitwardenCsv, 'Bitwarden CSV');
  assert.equal(official.candidates.length, 2);
  assert.equal(official.skipped.length, 1);
  assert.equal(official.candidates[1].parsed.algorithm, 'SHA256');
  const android = parseBitwardenCsv(fixture(fullFixtures + '/bitwarden/authenticator-export-android-6col.csv'), 'Bitwarden CSV');
  assert.equal(android.candidates.length, 2);
  assert.equal(android.skipped.length, 1);
  assert.equal(android.candidates[0].parsed.secretBase32, 'JBSWY3DPEHPK3PXP');
});

await test('Bitwarden CSV 支持 RFC4180 引号字段', () => {
  const text = 'name,login_totp\n"A, Inc",otpauth://totp/Acme:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Acme&algorithm=SHA1&digits=6&period=30\n';
  const result = parseBitwardenCsv(text, 'Bitwarden CSV');
  assert.equal(result.candidates.length, 1);
  assert.equal(result.candidates[0].parsed.issuer, 'Acme');
  assert.equal(result.candidates[0].parsed.account, 'alice@example.com');
});

await test('Bitwarden CSV 缺少 login_totp 列时明确拒绝', () => {
  let error = null;
  try {
    parseBitwardenCsv('name,username\nfoo,bar\n', 'Bitwarden CSV');
  } catch (err) {
    error = err;
  }
  assert.ok(error instanceof Error);
  assert.ok(error.message.includes('login_totp'));
});

// --- Ente ---
await test('Ente 明文导出：逐行 otpauth，HOTP 明确跳过', () => {
  const result = parseEntePlaintextExport(entePlaintext, 'Ente 文本导出');
  assert.equal(result.candidates.length, 2);
  assert.equal(result.skipped.length, 1);
  assert.equal(result.candidates[0].parsed.issuer, 'GitHub');
  assert.equal(result.candidates[1].parsed.algorithm, 'SHA256');
  assert.ok(result.skipped[0].reason.includes('HOTP'));
});

await test('Ente 明文导出可去除历史 codeDisplay 参数与逗号分隔', () => {
  const lines = [
    'otpauth://totp/Acme:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Acme&codeDisplay=STEAM',
    ',otpauth://totp/Acme:bob@example.com?secret=GEZDGNBVGY3TQOJQ&issuer=Acme&codeDisplay=SHOW'
  ];
  const result = parseEntePlaintextExport(lines.join('\n'), 'Ente 文本导出');
  assert.equal(result.candidates.length, 2);
  assert.equal(result.candidates[0].parsed.secretBase32, 'JBSWY3DPEHPK3PXP');
});

await test('Ente 明文导出：名称里的逗号不截断后面的位数/周期/算法参数', () => {
  const tail = 'secret=JBSWY3DPEHPK3PXP&issuer=Foo, Inc&digits=8&period=60&algorithm=SHA256';
  const line = 'otpauth://totp/Foo, Inc:me?' + tail;
  const single = parseEntePlaintextExport(line, 'Ente 文本导出');
  assert.equal(single.candidates.length, 1);
  const parsed = single.candidates[0].parsed;
  assert.deepEqual([parsed.issuer, parsed.digits, parsed.period, parsed.algorithm], ['Foo, Inc', 8, 60, 'SHA256']);

  // 同一行用逗号连接多条时仍能分开。
  const joined = parseEntePlaintextExport(line + ', otpauth://totp/B:me?secret=GEZDGNBVGY3TQOJQ&issuer=B', 'Ente 文本导出');
  assert.deepEqual(joined.candidates.map((item) => item.parsed.issuer), ['Foo, Inc', 'B']);
  assert.equal(joined.candidates[0].parsed.digits, 8);
});

await test('Ente v1 加密备份可进入密码流程，不在预检查运行解密', () => {
  const info = inspectEnteBackup(enteEncrypted);
  assert.equal(info.encrypted, true);
  assert.equal(info.version, 1);
  assert.equal(info.supported, true);
  assert.equal(info.memLimitBytes, 8192);
  assert.equal(info.opsLimit, 1);
  assert.equal(info.reason, '');
});

await test('Ente 允许手机默认和 CLI 常见参数，超限不调用设备解密', async () => {
  const doc = JSON.parse(enteEncrypted);
  for (const [memLimit, opsLimit] of [[1024 ** 3, 4], [256 * 1024 ** 2, 16], [128 * 1024 ** 2, 32]]) {
    Object.assign(doc.kdfParams, { memLimit, opsLimit });
    assert.equal(inspectEnteBackup(JSON.stringify(doc)).supported, true);
  }
  for (const [memLimit, opsLimit] of [[2 * 1024 ** 3, 1], [256 * 1024 ** 2, 32], [8192, 33]]) {
    Object.assign(doc.kdfParams, { memLimit, opsLimit });
    const value = JSON.stringify(doc);
    const info = inspectEnteBackup(value);
    assert.equal(info.supported, false);
    assert.ok(info.reason.includes('.txt'));
    let called = false;
    await assert.rejects(() => decryptEnteBackup(value, 'only-fixture', { open: async () => { called = true; return null; } }), /超出/);
    assert.equal(called, false);
  }
});

await test('Ente 仅在密文认证后解析；错误密码或改动密文无预览结果，并清理密码字节', async () => {
  let capturedPassword;
  await assert.rejects(() => decryptEnteBackup(enteEncrypted, 'only-fixture', {
    open: async (password, salt, header, ciphertext, mem, ops) => {
      capturedPassword = password;
      assert.equal(salt.length, 16);
      assert.equal(header.length, 24);
      assert.equal(ciphertext.length, Buffer.byteLength(entePlaintext) + 17);
      assert.equal(mem, 8192);
      assert.equal(ops, 1);
      return null;
    }
  }), /密码不正确，或备份已损坏/);
  assert.ok(capturedPassword.every(byte => byte === 0));
  const plain = Uint8Array.from(Buffer.from(entePlaintext));
  const result = await decryptEnteBackup(enteEncrypted, 'only-fixture', { open: async () => plain });
  assert.equal(result.candidates.length, 2);
  assert.equal(result.skipped.length, 1);
  assert.ok(plain.every(byte => byte === 0));
});

await test('Ente 加密备份版本不符时明确报告', () => {
  const info = inspectEnteBackup(JSON.stringify({ version: 2, kdfParams: {}, encryptedData: '', encryptionNonce: '' }));
  assert.equal(info.supported, false);
  assert.ok(info.reason.includes('version=2'));
});

await test('Ente 加密备份字段非法时报告格式问题', () => {
  let error = null;
  try {
    inspectEnteBackup(JSON.stringify({ version: 1, kdfParams: { memLimit: 8192, opsLimit: 1, salt: 'AAAA' }, encryptedData: 'AAAA', encryptionNonce: 'AAAA' }));
  } catch (err) {
    error = err;
  }
  assert.ok(error instanceof Error);
  assert.ok(error.message.includes('salt'));
});

// --- 上限 ---
await test('超过文件大小上限时明确拒绝', async () => {
  const oversized = 'x'.repeat(IMPORT_MAX_FILE_CHARS + 1);
  await rejects(Promise.resolve().then(() => parseTwoFasPlain(oversized, '2FAS 备份')), '过大');
  await rejects(Promise.resolve().then(() => parseBitwardenJson(oversized, 'Bitwarden 导出')), '过大');
});

await test('超过条目数量上限时明确拒绝', () => {
  const many = JSON.stringify({ encrypted: false, items: new Array(5001).fill({}) });
  let error = null;
  try {
    parseBitwardenJson(many, 'Bitwarden 导出');
  } catch (err) {
    error = err;
  }
  assert.ok(error instanceof Error);
  assert.ok(error.message.includes('条目过多'));
});

await test('2FAS 空文件与非法 JSON 明确报错', async () => {
  await rejects(Promise.resolve().then(() => parseTwoFasPlain('', '2FAS 备份')), '不是有效的');
  await rejects(Promise.resolve().then(() => parseTwoFasPlain('{', '2FAS 备份')), 'JSON');
});

await test('导入成功条目的状态均为 importable', () => {
  const result = parseTwoFasPlain(twoFasPlain, '2FAS 备份');
  // parse 结果不直接带 plan 状态，这里通过 buildImportPlan 的上游约定检查候选结构
  for (const item of result.candidates) {
    assert.equal(item.parsed.type, 'totp');
    assert.ok(item.parsed.secretBase32.length > 0);
    assert.ok(item.source.length > 0);
  }
  assert.equal(IMPORT_STATUS_IMPORTABLE, 'importable');
});

console.log('');
console.log('全部通过：' + passed + ' 项');
