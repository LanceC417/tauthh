// TauthH 迁移导入测试（Node 直接运行）
// 运行：node tools/migration.test.mjs
//
// 覆盖：严格 otpauth 参数、文本批量导入、导入计划去重/冲突、
//       Google Authenticator 多页批次（乱序/重复/缺页/混批/1-based）、
//       Aegis 明文与加密官方样例（加密原语用 node:crypto 注入）。
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createDecipheriv, scryptSync } from 'node:crypto';
import {
  IMPORT_STATUS_CONFLICT,
  IMPORT_STATUS_DUPLICATE,
  IMPORT_STATUS_IMPORTABLE,
  IMPORT_STATUS_UNSUPPORTED,
  IMPORT_MAX_TEXT_CHARS,
  appendGoogleBatchPage,
  base32Decode,
  buildImportPlan,
  buildImportedAccount,
  createGoogleBatchState,
  decryptAegisVault,
  importIdentityKey,
  inspectAegisVault,
  makeGoogleMigrationPage,
  parseAegisPlainVault,
  parseOtpAuthText,
  parseOtpAuthUri,
  parseOtpAuthUriStrict,
  utf8Encode
} from '../app/entry/src/main/ets/lib/totp.ts';

const aegisPlainText = readFileSync(new URL('./fixtures/migration/aegis_plain.json', import.meta.url), 'utf8');
const aegisEncryptedText = readFileSync(new URL('./fixtures/migration/aegis_encrypted.json', import.meta.url), 'utf8');
// 官方样例 aegis_encrypted.json 的密码为 "test"（见 Aegis docs/decrypt.py）。
const AEGIS_SAMPLE_PASSWORD = 'test';

const nodeCrypto = {
  async scrypt(password, salt, n, r, p, keySize) {
    const out = scryptSync(password, Buffer.from(salt), keySize, { N: n, r: r, p: p, maxmem: 256 * 1024 * 1024 });
    return new Uint8Array(out);
  },
  async aesGcmDecrypt(key, nonce, ciphertext, tag) {
    const decipher = createDecipheriv('aes-256-gcm', Buffer.from(key), Buffer.from(nonce));
    decipher.setAuthTag(Buffer.from(tag));
    const out = Buffer.concat([decipher.update(Buffer.from(ciphertext)), decipher.final()]);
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

// --- Google 迁移 protobuf 编码（测试侧最小实现） ---
const varint = (value) => {
  const out = [];
  let v = value;
  while (v >= 0x80) {
    out.push((v & 0x7f) | 0x80);
    v = Math.floor(v / 128);
  }
  out.push(v);
  return out;
};
const tag = (field, wire) => varint(field * 8 + wire);
const lenField = (field, bytes) => [...tag(field, 2), ...varint(bytes.length), ...bytes];
const varintField = (field, value) => [...tag(field, 0), ...varint(value)];
const buildOtpParameters = (account) => [
  ...lenField(1, utf8Encode(account.secret)),
  ...lenField(2, utf8Encode(account.name || '')),
  ...lenField(3, utf8Encode(account.issuer || '')),
  ...varintField(4, account.algorithm === undefined ? 0 : account.algorithm),
  ...varintField(5, account.digits === undefined ? 0 : account.digits),
  ...varintField(6, account.type === undefined ? 0 : account.type),
  ...varintField(7, account.counter || 0)
];
const buildMigrationUri = (options) => {
  const accounts = options.accounts;
  const payload = [];
  for (let i = 0; i < accounts.length; i++) {
    payload.push(...lenField(1, buildOtpParameters(accounts[i])));
  }
  payload.push(...varintField(2, options.version === undefined ? 1 : options.version));
  payload.push(...varintField(3, options.batchSize === undefined ? 1 : options.batchSize));
  payload.push(...varintField(4, options.batchIndex === undefined ? 0 : options.batchIndex));
  payload.push(...varintField(5, options.batchId === undefined ? 0 : options.batchId));
  return 'otpauth-migration://offline?data=' + encodeURIComponent(Buffer.from(payload).toString('base64'));
};
const googlePage = (options) => makeGoogleMigrationPage(buildMigrationUri(options));
const makeStored = (record, secretBase32) => ({
  record: Object.assign({
    id: 'existing-' + record.account,
    issuer: record.issuer,
    account: record.account,
    algorithm: 'SHA1',
    digits: 6,
    period: 30,
    type: 'totp',
    counter: 0,
    sortOrder: 1,
    iconKey: '',
    createdAt: 1
  }, record),
  secret: base32Decode(secretBase32)
});

console.log('== 严格 otpauth 解析 ==');
await test('严格解析保留算法/位数/周期参数', () => {
  const parsed = parseOtpAuthUriStrict(
    'otpauth://totp/ACME:user%40example.com?secret=JBSWY3DPEHPK3PXP&issuer=ACME&algorithm=SHA256&digits=8&period=60'
  );
  assert.equal(parsed.issuer, 'ACME');
  assert.equal(parsed.account, 'user@example.com');
  assert.equal(parsed.algorithm, 'SHA256');
  assert.equal(parsed.digits, 8);
  assert.equal(parsed.period, 60);
});
await test('严格解析拒绝未知参数', () => {
  assert.throws(
    () => parseOtpAuthUriStrict('otpauth://totp/A:b?secret=JBSWY3DPEHPK3PXP&foo=1'),
    /不支持的 otpauth 参数: foo/
  );
});
await test('严格解析拒绝重复参数', () => {
  assert.throws(
    () => parseOtpAuthUriStrict('otpauth://totp/A:b?secret=JBSWY3DPEHPK3PXP&digits=6&digits=8'),
    /参数重复: digits/
  );
});
await test('严格解析拒绝越界位数/周期', () => {
  assert.throws(() => parseOtpAuthUriStrict('otpauth://totp/A:b?secret=JBSWY3DPEHPK3PXP&digits=9'), /验证码位数不支持/);
  assert.throws(() => parseOtpAuthUriStrict('otpauth://totp/A:b?secret=JBSWY3DPEHPK3PXP&digits=6.0'), /验证码位数不支持/);
  assert.throws(() => parseOtpAuthUriStrict('otpauth://totp/A:b?secret=JBSWY3DPEHPK3PXP&period=0'), /验证码周期不支持/);
  assert.throws(() => parseOtpAuthUriStrict('otpauth://totp/A:b?secret=JBSWY3DPEHPK3PXP&period=3601'), /验证码周期不支持/);
});
await test('严格解析拒绝空密钥与未知算法', () => {
  assert.throws(() => parseOtpAuthUriStrict('otpauth://totp/A:b?secret='), /缺少 secret|密钥为空/);
  assert.throws(
    () => parseOtpAuthUriStrict('otpauth://totp/A:b?secret=JBSWY3DPEHPK3PXP&algorithm=MD5'),
    /不支持的算法: MD5/
  );
});
await test('宽松解析保持历史行为（越界参数回落默认值）', () => {
  const parsed = parseOtpAuthUri('otpauth://totp/A:b?secret=JBSWY3DPEHPK3PXP&digits=9&period=99999&foo=1');
  assert.equal(parsed.digits, 6);
  assert.equal(parsed.period, 30);
});

console.log('== otpauth 文本批量导入 ==');
await test('逐行解析：候选/跳过计数与原因', () => {
  const text = [
    'otpauth://totp/One:a?secret=JBSWY3DPEHPK3PXP&digits=7',
    '',
    '   ',
    'not a uri',
    'otpauth://hotp/H:c?secret=JBSWY3DPEHPK3PXP&counter=5',
    'otpauth://totp/B:d?secret=JBSWY3DPEHPK3PXP&algorithm=MD5',
    'otpauth://totp/C:e?secret=JBSWY3DPEHPK3PXP&digits=9',
    'otpauth://totp/F:f?secret=JBSWY3DPEHPK3PXP&issuer=F&period=45'
  ].join('\n');
  const result = parseOtpAuthText(text, '粘贴文本');
  assert.equal(result.candidates.length, 2);
  assert.equal(result.skipped.length, 4);
  assert.equal(result.candidates[0].parsed.digits, 7);
  assert.equal(result.candidates[0].source, '粘贴文本第 1 行');
  assert.equal(result.candidates[1].parsed.period, 45);
  assert.equal(result.skipped[0].reason, '不是 otpauth:// 链接');
  assert.match(result.skipped[1].reason, /HOTP/);
  assert.match(result.skipped[2].reason, /不支持的算法/);
  assert.match(result.skipped[3].reason, /验证码位数不支持/);
});
await test('文本超限报错', () => {
  assert.throws(() => parseOtpAuthText('x'.repeat(IMPORT_MAX_TEXT_CHARS + 1), '文本'), /文本过大/);
  const tooManyLines = [];
  for (let i = 0; i < 20001; i++) {
    tooManyLines.push('line' + i);
  }
  assert.throws(() => parseOtpAuthText(tooManyLines.join('\n'), '文本'), /行数过多/);
});

console.log('== 导入计划 ==');
await test('生成预览计划：可导入/重复/冲突/不支持', () => {
  const existing = [makeStored({ issuer: 'ACME', account: 'a' }, 'JBSWY3DPEHPK3PXP')];
  const candidates = [
    { source: 's1', parsed: parseOtpAuthUriStrict('otpauth://totp/ACME:a?secret=JBSWY3DPEHPK3PXP') },
    { source: 's2', parsed: parseOtpAuthUriStrict('otpauth://totp/ACME:a?secret=MZXW6YTBOI======') },
    { source: 's3', parsed: parseOtpAuthUriStrict('otpauth://totp/Other:b?secret=JBSWY3DPEHPK3PXP') },
    { source: 's4', parsed: parseOtpAuthUriStrict('otpauth://totp/Other:b?secret=JBSWY3DPEHPK3PXP') },
    { source: 's5', parsed: parseOtpAuthUriStrict('otpauth://hotp/H:c?secret=JBSWY3DPEHPK3PXP&counter=1') }
  ];
  const plan = buildImportPlan(candidates, existing);
  assert.equal(plan.totalCount, 5);
  assert.equal(plan.importableCount, 1);
  assert.equal(plan.duplicateCount, 2);
  assert.equal(plan.conflictCount, 1);
  assert.equal(plan.unsupportedCount, 1);
  assert.equal(plan.items[0].status, IMPORT_STATUS_DUPLICATE);
  assert.equal(plan.items[1].status, IMPORT_STATUS_CONFLICT);
  assert.equal(plan.items[2].status, IMPORT_STATUS_IMPORTABLE);
  assert.equal(plan.items[3].status, IMPORT_STATUS_DUPLICATE);
  assert.equal(plan.items[4].status, IMPORT_STATUS_UNSUPPORTED);
});
await test('buildImportedAccount 保留参数/密钥', () => {
  const parsed = parseOtpAuthUriStrict('otpauth://totp/A:b?secret=JBSWY3DPEHPK3PXP&algorithm=SHA512&digits=8&period=60');
  const stored = buildImportedAccount(parsed, 'id-1', 123, 456);
  assert.equal(stored.record.id, 'id-1');
  assert.equal(stored.record.algorithm, 'SHA512');
  assert.equal(stored.record.digits, 8);
  assert.equal(stored.record.period, 60);
  assert.equal(stored.record.sortOrder, 123);
  assert.equal(stored.record.createdAt, 456);
  assert.equal(importIdentityKey(parsed), importIdentityKey(Object.assign({}, parsed)));
});

console.log('== Google Authenticator 多页批次 ==');
await test('两页 0-based：乱序扫描到齐', () => {
  const page1 = googlePage({
    batchSize: 2,
    batchIndex: 1,
    batchId: 7,
    accounts: [
      { secret: 'JBSWY3DPEHPK3PXP', name: 'b1', issuer: 'B' },
      { secret: 'MZXW6YTBOI', name: 'b2', issuer: 'B', algorithm: 2, digits: 2 }
    ]
  });
  const page0 = googlePage({
    batchSize: 2,
    batchIndex: 0,
    batchId: 7,
    accounts: [{ secret: 'JBSWY3DPEHPK3PXP', name: 'a1', issuer: 'A' }]
  });
  let state = createGoogleBatchState(page1);
  assert.equal(state.complete, false);
  assert.equal(state.baseMode, 'unknown');
  assert.deepEqual(state.missingPages, []);
  state = appendGoogleBatchPage(state, page0);
  assert.equal(state.complete, true);
  assert.equal(state.baseMode, 'zero');
  assert.deepEqual(state.missingPages, []);
  assert.equal(state.accounts.length, 3);
  assert.equal(state.accounts[1].algorithm, 'SHA256');
  assert.equal(state.accounts[1].digits, 8);
});
await test('同一页重复扫描：内容一致记为重复页，不一致报错', () => {
  const page0 = googlePage({ batchSize: 2, batchIndex: 0, batchId: 3, accounts: [{ secret: 'JBSWY3DPEHPK3PXP', name: 'a', issuer: 'A' }] });
  let state = createGoogleBatchState(page0);
  state = appendGoogleBatchPage(state, page0);
  assert.deepEqual(state.duplicatePageIndexes, [0]);
  assert.equal(state.accounts.length, 1);
  const other = googlePage({ batchSize: 2, batchIndex: 0, batchId: 3, accounts: [{ secret: 'JBSWY3DPEHPK3PXP', name: 'changed', issuer: 'A' }] });
  assert.throws(() => appendGoogleBatchPage(state, other), /同一页二维码的内容不一致/);
});
await test('批次 ID / 页数不一致报错', () => {
  const page0 = googlePage({ batchSize: 2, batchIndex: 0, batchId: 3, accounts: [{ secret: 'JBSWY3DPEHPK3PXP', name: 'a', issuer: 'A' }] });
  const state = createGoogleBatchState(page0);
  const otherBatch = googlePage({ batchSize: 2, batchIndex: 1, batchId: 4, accounts: [{ secret: 'JBSWY3DPEHPK3PXP', name: 'b', issuer: 'B' }] });
  assert.throws(() => appendGoogleBatchPage(state, otherBatch), /不属于同一迁移批次/);
  const otherSize = googlePage({ batchSize: 3, batchIndex: 1, batchId: 3, accounts: [{ secret: 'JBSWY3DPEHPK3PXP', name: 'b', issuer: 'B' }] });
  assert.throws(() => appendGoogleBatchPage(state, otherSize), /页数不一致/);
});
await test('同一批次混用 0/1 页序号报错', () => {
  const page0 = googlePage({ batchSize: 2, batchIndex: 0, batchId: 5, accounts: [{ secret: 'JBSWY3DPEHPK3PXP', name: 'a', issuer: 'A' }] });
  const page2 = googlePage({ batchSize: 2, batchIndex: 2, batchId: 5, accounts: [{ secret: 'JBSWY3DPEHPK3PXP', name: 'c', issuer: 'C' }] });
  const state = createGoogleBatchState(page0);
  assert.throws(() => appendGoogleBatchPage(state, page2), /页序号不一致/);
});
await test('1-based 批次：按 1..n 收集', () => {
  let state = createGoogleBatchState(
    googlePage({ batchSize: 2, batchIndex: 2, batchId: 9, accounts: [{ secret: 'JBSWY3DPEHPK3PXP', name: 'b', issuer: 'B' }] })
  );
  assert.equal(state.baseMode, 'one');
  assert.deepEqual(state.missingPages, [1]);
  state = appendGoogleBatchPage(
    state,
    googlePage({ batchSize: 2, batchIndex: 1, batchId: 9, accounts: [{ secret: 'MZXW6YTBOI', name: 'a', issuer: 'A' }] })
  );
  assert.equal(state.complete, true);
  assert.equal(state.accounts.length, 2);
});
await test('跨页重复账号计 duplicateAccounts，计划里标重复', () => {
  let state = createGoogleBatchState(
    googlePage({ batchSize: 2, batchIndex: 0, batchId: 11, accounts: [{ secret: 'JBSWY3DPEHPK3PXP', name: 'a', issuer: 'A' }] })
  );
  state = appendGoogleBatchPage(
    state,
    googlePage({ batchSize: 2, batchIndex: 1, batchId: 11, accounts: [{ secret: 'JBSWY3DPEHPK3PXP', name: 'a', issuer: 'A' }] })
  );
  assert.equal(state.duplicateAccounts, 1);
  assert.equal(state.accounts.length, 1);
  const plan = buildImportPlan(state.accounts.map((parsed, i) => ({ source: 'Google 第' + i + '条', parsed })), []);
  assert.equal(plan.importableCount, 1);
});
await test('单张迁移二维码（batchSize=1）直接完成', () => {
  const state = createGoogleBatchState(
    googlePage({ accounts: [{ secret: 'JBSWY3DPEHPK3PXP', name: 'a', issuer: 'A' }, { secret: 'MZXW6YTBOI', name: 'b', issuer: 'B' }] })
  );
  assert.equal(state.complete, true);
  assert.equal(state.accounts.length, 2);
});
await test('Google 批次里的 HOTP 在计划中标记不支持', () => {
  const state = createGoogleBatchState(
    googlePage({ accounts: [{ secret: 'JBSWY3DPEHPK3PXP', name: 'h', issuer: 'H', type: 1, counter: 3 }] })
  );
  assert.equal(state.accounts[0].type, 'hotp');
  const plan = buildImportPlan(state.accounts.map((parsed) => ({ source: 's', parsed })), []);
  assert.equal(plan.unsupportedCount, 1);
});

await test('一页里有不支持的账号：其余账号照常导入，不支持的单独列出', () => {
  const state = createGoogleBatchState(googlePage({ accounts: [
    { secret: 'JBSWY3DPEHPK3PXP', name: 'ok', issuer: 'A' },
    { secret: 'MZXW6YTBOI', name: 'md5', issuer: 'B', algorithm: 4 },
    { secret: '', name: 'empty', issuer: 'C' }
  ] }));
  assert.equal(state.complete, true);
  assert.deepEqual(state.accounts.map((item) => item.account), ['ok']);
  assert.deepEqual(state.skippedAccounts.map((item) => item.name), ['B · md5', 'C · empty']);
  assert.match(state.skippedAccounts[0].reason, /不支持的算法/);
  assert.match(state.skippedAccounts[1].reason, /secret/);
});
await test('重复扫描同一页不会把不支持的账号数两遍；不支持的账号变了也算内容不一致', () => {
  const make = (name) => googlePage({ batchSize: 2, batchIndex: 0, batchId: 3, accounts: [
    { secret: 'JBSWY3DPEHPK3PXP', name: 'ok', issuer: 'A' }, { secret: 'MZXW6YTBOI', name, issuer: 'B', algorithm: 4 }] });
  const state = appendGoogleBatchPage(createGoogleBatchState(make('md5')), make('md5'));
  assert.equal(state.skippedAccounts.length, 1);
  assert.throws(() => appendGoogleBatchPage(state, make('other')), /同一页二维码的内容不一致/);
});
await test('迁移链接的 data 里未转义的加号按 Base64 处理，不会被当成空格丢掉', () => {
  const page = googlePage({ accounts: [{ secret: '>>>>>>>>>>', name: 'plus', issuer: 'A' }] });
  const data = decodeURIComponent(page.uri.slice(page.uri.indexOf('data=') + 5));
  assert.ok(data.includes('+'), '样例必须含加号：' + data);
  const parsed = makeGoogleMigrationPage('otpauth-migration://offline?data=' + data);
  assert.equal(parsed.result.accounts[0].secretBase32, page.result.accounts[0].secretBase32);
});

console.log('== Aegis 保险库 ==');
await test('明文保险库：格式检查与条目解析', () => {
  const info = inspectAegisVault(aegisPlainText);
  assert.equal(info.encrypted, false);
  assert.equal(info.version, 1);
  assert.deepEqual(info.slotTypes, []);
  const result = parseAegisPlainVault(aegisPlainText);
  assert.equal(result.candidates.length, 3);
  assert.equal(result.skipped.length, 4);
  assert.equal(result.candidates[0].parsed.issuer, 'Deno');
  assert.equal(result.candidates[0].parsed.account, 'Mason');
  assert.equal(result.candidates[1].parsed.algorithm, 'SHA256');
  assert.equal(result.candidates[1].parsed.digits, 7);
  assert.equal(result.candidates[1].parsed.period, 20);
  assert.equal(result.candidates[2].parsed.algorithm, 'SHA512');
  assert.equal(result.candidates[2].parsed.digits, 8);
  assert.equal(result.candidates[2].parsed.period, 50);
  for (let i = 0; i < result.skipped.length; i++) {
    assert.match(result.skipped[i].reason, /暂不支持/);
  }
  const plan = buildImportPlan(result.candidates, []);
  assert.equal(plan.importableCount, 3);
});
await test('加密保险库：正确密码可解密出与明文相同的条目', async () => {
  const info = inspectAegisVault(aegisEncryptedText);
  assert.equal(info.encrypted, true);
  assert.deepEqual(info.slotTypes, [1]);
  const plain = parseAegisPlainVault(aegisPlainText);
  const decrypted = await decryptAegisVault(aegisEncryptedText, AEGIS_SAMPLE_PASSWORD, nodeCrypto);
  assert.equal(decrypted.candidates.length, plain.candidates.length);
  for (let i = 0; i < decrypted.candidates.length; i++) {
    assert.equal(decrypted.candidates[i].parsed.secretBase32, plain.candidates[i].parsed.secretBase32);
    assert.equal(decrypted.candidates[i].parsed.algorithm, plain.candidates[i].parsed.algorithm);
    assert.equal(decrypted.candidates[i].parsed.digits, plain.candidates[i].parsed.digits);
    assert.equal(decrypted.candidates[i].parsed.period, plain.candidates[i].parsed.period);
  }
});
await test('加密保险库：异常 KDF 内存及计算参数在调用原语前被拒绝', async () => {
  for (const [n, r, p] of [[1048576, 16, 4], [32768, 16, 4], [32768, 8.5, 1]]) {
    const edited = JSON.parse(aegisEncryptedText);
    Object.assign(edited.header.slots[0], { n, r, p });
    let calls = 0;
    const forbiddenCrypto = {
      async scrypt() { calls++; throw new Error('unexpected scrypt'); },
      async aesGcmDecrypt() { calls++; throw new Error('unexpected GCM'); }
    };
    await assert.rejects(
      () => decryptAegisVault(JSON.stringify(edited), 'test', forbiddenCrypto),
      /超出移动设备|参数异常/
    );
    assert.equal(calls, 0);
  }
});
await test('加密保险库：错误密码停止且不产生结果', async () => {
  await assert.rejects(
    () => decryptAegisVault(aegisEncryptedText, 'definitely-wrong', nodeCrypto),
    /密码错误，无法解密 Aegis 备份/
  );
});
await test('加密保险库：空密码与明文/密文误用都报错', async () => {
  await assert.rejects(() => decryptAegisVault(aegisEncryptedText, '', nodeCrypto), /请输入 Aegis 备份密码/);
  assert.throws(() => parseAegisPlainVault(aegisEncryptedText), /加密的 Aegis 备份/);
  await assert.rejects(() => decryptAegisVault(aegisPlainText, 'test', nodeCrypto), /明文的 Aegis 备份/);
});
await test('加密保险库：缺解密适配器时由调用方处理（此处用坏适配器验证失败路径）', async () => {
  const badCrypto = {
    async scrypt() {
      throw new Error('当前设备不支持 scrypt');
    },
    async aesGcmDecrypt() {
      throw new Error('unreachable');
    }
  };
  await assert.rejects(
    () => decryptAegisVault(aegisEncryptedText, 'test', badCrypto),
    /当前设备不支持 scrypt/
  );
});
await test('加密保险库：密码正确但内容损坏时说明文件损坏，不误报密码错误', async () => {
  const damaged = JSON.parse(aegisEncryptedText);
  const db = Buffer.from(damaged.db, 'base64');
  db[10] ^= 0xff;
  damaged.db = db.toString('base64');
  await assert.rejects(() => decryptAegisVault(JSON.stringify(damaged), 'test', nodeCrypto), /损坏/);
});
await test('加密保险库：设备侧密钥派生失败时如实报错，不误报密码错误', async () => {
  const lowMemory = { ...nodeCrypto, async scrypt() { throw new Error('内存不足'); } };
  await assert.rejects(() => decryptAegisVault(aegisEncryptedText, 'test', lowMemory), /内存不足/);
});
await test('损坏的 Aegis 文件明确报错', () => {
  assert.throws(() => inspectAegisVault('{}'), /不支持的 Aegis 备份版本/);
  assert.throws(() => inspectAegisVault('not json'), /JSON 解析失败/);
  const damaged = JSON.parse(aegisPlainText);
  damaged.db.entries[0].info.secret = 'BAD!SECRET';
  const damagedResult = parseAegisPlainVault(JSON.stringify(damaged));
  assert.equal(damagedResult.candidates.length, 2);
  assert.match(damagedResult.skipped[0].reason, /Base32|非法字符/);
});

console.log('');
console.log('全部通过：' + passed + ' 项测试');
