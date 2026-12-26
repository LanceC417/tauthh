// TauthH 核心算法测试（Node 直接运行，RFC 4226 / RFC 6238 官方测试向量）
// 运行：node tools/core.test.mjs
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import {
  base32Decode,
  base32Encode,
  base64Decode,
  generateHOTP,
  generateTOTP,
  totpCounter,
  secondsRemaining,
  secondsRemainingFloat,
  parseOtpAuthUri,
  buildOtpAuthUri,
  parseGoogleMigrationPayload,
  parseGoogleMigrationUri,
  utf8Encode,
  utf8Decode,
  hexEncode,
  hexDecode,
  encodeMetadata,
  decodeMetadata,
  encodeMetadataHex,
  decodeMetadataHex,
  serializeVault,
  deserializeVault,
  validateAccountRecord,
  generateAccountId
} from '../app/entry/src/main/ets/lib/totp.ts';

const hmacFn = async (algorithm, key, message) => {
  const nodeAlg = algorithm.toLowerCase(); // sha1 / sha256 / sha512
  const digest = createHmac(nodeAlg, Buffer.from(key)).update(Buffer.from(message)).digest();
  return new Uint8Array(digest);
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

const ascii = (text) => new Uint8Array(Buffer.from(text, 'utf8'));
const hex = (bytes) => Buffer.from(bytes).toString('hex');

console.log('== Base32 / Base64 ==');
await test('Base32 RFC 4648 解码向量', async () => {
  assert.equal(Buffer.from(base32Decode('MZXW6===')).toString(), 'foo');
  assert.equal(Buffer.from(base32Decode('MZXW6YTB')).toString(), 'fooba');
  assert.equal(Buffer.from(base32Decode('MZXW6YTBOI======')).toString(), 'foobar');
  assert.equal(hex(base32Decode('JBSWY3DPEHPK3PXP')), '48656c6c6f21deadbeef');
});
await test('Base32 编码与解码往返', async () => {
  const raw = Buffer.from([0x00, 0x01, 0x02, 0xfe, 0xff, 0x42]);
  const encoded = base32Encode(new Uint8Array(raw));
  assert.equal(hex(base32Decode(encoded)), '000102feff42');
});
await test('Base32 非法字符应报错', async () => {
  assert.throws(() => base32Decode('JBSWY3DP!'));
});
await test('Base64 标准/URL-safe 解码', async () => {
  assert.equal(Buffer.from(base64Decode('aGVsbG8=')).toString(), 'hello');
  assert.equal(Buffer.from(base64Decode('aGVsbG8')).toString(), 'hello');
  const urlSafe = Buffer.from(base64Decode('Pz4_Pw')).toString('hex');
  const expected = Buffer.from('Pz4_Pw', 'base64url').toString('hex');
  assert.equal(urlSafe, expected);
});

console.log('== RFC 4226 HOTP 测试向量 ==');
await test('HOTP 计数 0-9（secret=12345678901234567890）', async () => {
  const expected = ['755224', '287082', '359152', '969429', '338314',
    '254676', '287922', '162583', '399871', '520489'];
  const secret = ascii('12345678901234567890');
  const config = { secret, algorithm: 'SHA1', digits: 6, period: 30 };
  for (let counter = 0; counter < expected.length; counter++) {
    const code = await generateHOTP(config, counter, hmacFn);
    assert.equal(code, expected[counter], 'HOTP counter=' + counter);
  }
});

console.log('== RFC 6238 TOTP 测试向量（8 位）==');
const totpVectors = [
  [59, '94287082', '46119246', '90693936'],
  [1111111109, '07081804', '68084774', '25091201'],
  [1111111111, '14050471', '67062674', '99943326'],
  [1234567890, '89005924', '91819424', '93441116'],
  [2000000000, '69279037', '90698825', '38618901'],
  [20000000000, '65353130', '77737706', '47863826']
];
const secrets = {
  SHA1: ascii('12345678901234567890'),
  SHA256: ascii('12345678901234567890123456789012'),
  SHA512: ascii('1234567890123456789012345678901234567890123456789012345678901234')
};
for (const vector of totpVectors) {
  const [timeSec, sha1, sha256, sha512] = vector;
  await test('TOTP T=' + timeSec, async () => {
    const expected = { SHA1: sha1, SHA256: sha256, SHA512: sha512 };
    for (const algorithm of ['SHA1', 'SHA256', 'SHA512']) {
      const config = { secret: secrets[algorithm], algorithm, digits: 8, period: 30 };
      const code = await generateTOTP(config, timeSec * 1000, hmacFn);
      assert.equal(code, expected[algorithm], algorithm + ' @' + timeSec);
    }
  });
}
await test('TOTP 计数器与倒计时', async () => {
  assert.equal(totpCounter(59000, 30), 1);
  assert.equal(secondsRemaining(59000, 30), 1);
  assert.equal(secondsRemaining(0, 30), 30);
  assert.equal(totpCounter(1234567890000, 30), 41152263);
});

console.log('== otpauth URI ==');
await test('解析 GitHub 风格 otpauth 链接', async () => {
  const uri = 'otpauth://totp/GitHub:alice%40example.com?secret=JBSWY3DPEHPK3PXP&issuer=GitHub&algorithm=SHA1&digits=6&period=30';
  const parsed = parseOtpAuthUri(uri);
  assert.equal(parsed.type, 'totp');
  assert.equal(parsed.issuer, 'GitHub');
  assert.equal(parsed.account, 'alice@example.com');
  assert.equal(parsed.secretBase32, 'JBSWY3DPEHPK3PXP');
  assert.equal(parsed.algorithm, 'SHA1');
  assert.equal(parsed.digits, 6);
  assert.equal(parsed.period, 30);
});
await test('解析 7 位 / SHA256 / 60 秒 / issuer 参数优先', async () => {
  const uri = 'otpauth://totp/ACME%20Co:john.doe%40email.com?secret=HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ&issuer=ACME&algorithm=SHA256&digits=7&period=60';
  const parsed = parseOtpAuthUri(uri);
  assert.equal(parsed.issuer, 'ACME');
  assert.equal(parsed.account, 'john.doe@email.com');
  assert.equal(parsed.digits, 7);
  assert.equal(parsed.algorithm, 'SHA256');
  assert.equal(parsed.period, 60);
});
await test('otpauth 生成后重新解析一致', async () => {
  const parsed = parseOtpAuthUri('otpauth://totp/Steam:alice?secret=JBSWY3DPEHPK3PXP&issuer=Steam&digits=6&period=30');
  const rebuilt = parseOtpAuthUri(buildOtpAuthUri(parsed));
  assert.equal(rebuilt.issuer, 'Steam');
  assert.equal(rebuilt.account, 'alice');
  assert.equal(rebuilt.secretBase32, parsed.secretBase32);
});
await test('otpauth 非法输入应报错', async () => {
  assert.throws(() => parseOtpAuthUri('https://example.com'));
  assert.throws(() => parseOtpAuthUri('otpauth://totp/a?secret='));
  assert.throws(() => parseOtpAuthUri('otpauth://motp/a?secret=JBSWY3DP'));
});

console.log('== Google Authenticator 迁移数据 ==');
const varint = (n) => {
  const out = [];
  let value = n;
  while (value > 127) {
    out.push((value & 0x7f) | 0x80);
    value = Math.floor(value / 128);
  }
  out.push(value);
  return out;
};
const tag = (field, wire) => varint(field * 8 + wire);
const lenField = (field, bytes) => [...tag(field, 2), ...varint(bytes.length), ...bytes];
const strField = (field, text) => lenField(field, Array.from(Buffer.from(text, 'utf8')));
const buildMigrationPayload = () => {
  const secret = Array.from(Buffer.from('12345678901234567890', 'utf8'));
  const params = [
    ...lenField(1, secret),
    ...strField(2, 'alice@example.com'),
    ...strField(3, 'GitHub'),
    ...tag(4, 0), 1,           // algorithm: SHA1
    ...tag(5, 0), 1,           // digits: 6
    ...tag(6, 0), 2,           // type: TOTP
    ...tag(7, 0), 0            // counter: 0
  ];
  const payload = [
    ...lenField(1, params),
    ...tag(2, 0), 1,           // version
    ...tag(3, 0), 1,           // batch_size
    ...tag(4, 0), 0,           // batch_index
    ...tag(5, 0), ...varint(987654321) // batch_id
  ];
  return Buffer.from(payload).toString('base64');
};
const migrationBase64 = buildMigrationPayload();
await test('解析 MigrationPayload', async () => {
  const result = parseGoogleMigrationPayload(migrationBase64);
  assert.equal(result.accounts.length, 1);
  assert.equal(result.version, 1);
  assert.equal(result.batchSize, 1);
  assert.equal(result.batchId, 987654321);
  const account = result.accounts[0];
  assert.equal(account.issuer, 'GitHub');
  assert.equal(account.account, 'alice@example.com');
  assert.equal(account.secretBase32, base32Encode(ascii('12345678901234567890')));
  assert.equal(account.algorithm, 'SHA1');
  assert.equal(account.digits, 6);
  assert.equal(account.type, 'totp');
  assert.equal(account.period, 30);
});
await test('解析 Google 迁移 URI（含 URL 编码）', async () => {
  const uri = 'otpauth-migration://offline?data=' + encodeURIComponent(migrationBase64);
  const result = parseGoogleMigrationUri(uri);
  assert.equal(result.accounts.length, 1);
  assert.equal(result.accounts[0].issuer, 'GitHub');
});
await test('迁移数据异常应报错', async () => {
  const secret = Array.from(Buffer.from('12345678901234567890', 'utf8'));
  const badParams = [...lenField(1, secret), ...tag(4, 0), 9]; // 非法算法
  const badPayload = Buffer.from(lenField(1, badParams)).toString('base64');
  // 不支持的算法绝不能悄悄变成默认算法：该账号单独列为跳过，不进入可导入列表。
  const unsupported = parseGoogleMigrationPayload(badPayload);
  assert.equal(unsupported.accounts.length, 0);
  assert.match(unsupported.skipped[0].reason, /不支持的算法: 9/);
  assert.throws(() => parseGoogleMigrationPayload(Buffer.from([0x0a, 0x20, 0x0a]).toString('base64')), /越界|截断/);
  assert.throws(() => parseGoogleMigrationUri('otpauth://totp/x?secret=JBSWY3DP'));
});

console.log('== 账号模型与序列化 ==');
const makeRecord = (overrides = {}) => ({
  id: 'a123456',
  issuer: 'GitHub',
  account: 'alice@example.com',
  algorithm: 'SHA1',
  digits: 6,
  period: 30,
  type: 'totp',
  counter: 0,
  sortOrder: 1,
  iconKey: 'github',
  createdAt: 1700000000000,
  ...overrides
});
await test('UTF-8 编解码（中文/emoji）', async () => {
  const text = '账号-中文测试😀-TauthH';
  assert.equal(utf8Decode(utf8Encode(text)), text);
  assert.equal(hexEncode(utf8Encode('A')), '41');
});
await test('十六进制编解码', async () => {
  const raw = new Uint8Array([0x00, 0x0f, 0x10, 0xab, 0xff]);
  assert.equal(hexEncode(raw), '000f10abff');
  assert.equal(Buffer.from(hexDecode('000f10abff')).toString('hex'), '000f10abff');
  assert.throws(() => hexDecode('abc'));
  assert.throws(() => hexDecode('zz'));
});
await test('账号元数据编解码往返', async () => {
  const record = makeRecord({ algorithm: 'SHA256', digits: 8, period: 60, iconKey: 'icon-1' });
  const decoded = decodeMetadata(encodeMetadata(record));
  assert.deepEqual(decoded, record);
});
await test('账号元数据（HOTP / 中文 / 十六进制）往返', async () => {
  const record = makeRecord({
    issuer: '公司 VPN',
    account: '张三@example.com',
    type: 'hotp',
    counter: 42,
    sortOrder: 7
  });
  const decoded = decodeMetadataHex(encodeMetadataHex(record));
  assert.deepEqual(decoded, record);
});
await test('账号字段校验', async () => {
  assert.throws(() => validateAccountRecord(makeRecord({ digits: 5 })));
  assert.throws(() => validateAccountRecord(makeRecord({ period: 0 })));
  assert.throws(() => validateAccountRecord(makeRecord({ type: 'motp' })));
  assert.throws(() => validateAccountRecord(makeRecord({ algorithm: 'MD5' })));
  assert.throws(() => validateAccountRecord(makeRecord({ account: '', issuer: '' })));
});
await test('元数据损坏应报错', async () => {
  const good = encodeMetadata(makeRecord());
  const badMagic = new Uint8Array(good);
  badMagic[0] = 0x00;
  assert.throws(() => decodeMetadata(badMagic));
  assert.throws(() => decodeMetadata(new Uint8Array(2)));
});
await test('加密备份明文载荷往返', async () => {
  const accounts = [
    { record: makeRecord(), secret: new Uint8Array([1, 2, 3, 4, 5]) },
    {
      record: makeRecord({ id: 'a999', issuer: 'OpenAI', account: 'bob', algorithm: 'SHA512', digits: 8 }),
      secret: utf8Encode('12345678901234567890')
    }
  ];
  const raw = serializeVault(accounts);
  const decoded = deserializeVault(raw);
  assert.equal(decoded.length, 2);
  assert.deepEqual(decoded[0].record, accounts[0].record);
  assert.equal(Buffer.from(decoded[0].secret).toString('hex'), '0102030405');
  assert.deepEqual(decoded[1].record, accounts[1].record);
  assert.equal(Buffer.from(decoded[1].secret).toString('utf8'), '12345678901234567890');
});
await test('备份数据损坏应报错', async () => {
  const raw = serializeVault([{ record: makeRecord(), secret: new Uint8Array([9]) }]);
  const bad = new Uint8Array(raw);
  bad[0] = 0x00;
  assert.throws(() => deserializeVault(bad));
  assert.throws(() => deserializeVault(new Uint8Array([0x56, 0x01, 0x00])));
});
await test('账号 id 生成', async () => {
  const a = generateAccountId(1700000000000, 0.1);
  const b = generateAccountId(1700000000000, 0.9);
  assert.notEqual(a, b);
  assert.ok(a.length >= 8);
});

console.log('== 兼容性/边界用例 ==');
await test('Base32 小写/空格容错', async () => {
  assert.equal(hex(base32Decode('jbsw y3dp ehpk 3pxp')), '48656c6c6f21deadbeef');
  assert.equal(hex(base32Decode('JBSW-Y3DP-EHPK-3PXP')), '48656c6c6f21deadbeef');
});
await test('otpauth：8 位 / 60 秒 / SHA512', async () => {
  const uri = 'otpauth://totp/Bank:user?secret=JBSWY3DPEHPK3PXP&digits=8&period=60&algorithm=SHA512';
  const parsed = parseOtpAuthUri(uri);
  assert.equal(parsed.digits, 8);
  assert.equal(parsed.period, 60);
  assert.equal(parsed.algorithm, 'SHA512');
  assert.equal(parsed.issuer, 'Bank');
});
await test('otpauth：HOTP 导出保留 counter', async () => {
  const parsed = parseOtpAuthUri('otpauth://hotp/Test:acc?secret=JBSWY3DPEHPK3PXP&counter=42');
  assert.equal(parsed.type, 'hotp');
  assert.equal(parsed.counter, 42);
  const rebuilt = buildOtpAuthUri(parsed);
  assert.ok(rebuilt.indexOf('counter=42') > 0);
  assert.ok(rebuilt.indexOf('period=') < 0);
});
await test('生成验证码长度等于位数（6/7/8）', async () => {
  const secret = ascii('12345678901234567890');
  for (const digits of [6, 7, 8]) {
    const config = { secret, algorithm: 'SHA1', digits, period: 30 };
    for (const counter of [0, 1, 123456]) {
      const code = await generateHOTP(config, counter, hmacFn);
      assert.equal(code.length, digits);
      assert.ok(/^[0-9]+$/.test(code));
    }
  }
});
await test('TOTP 倒计时边界', async () => {
  assert.equal(secondsRemaining(59999, 30), 1);
  assert.equal(secondsRemaining(60000, 30), 30);
  assert.equal(secondsRemaining(0, 60), 60);
  assert.equal(secondsRemaining(61000, 60), 59);
});
await test('TOTP 浮点倒计时（逐帧动画用）', async () => {
  const near = (a, b) => assert.ok(Math.abs(a - b) < 1e-9, `${a} ≈ ${b}`);
  near(secondsRemainingFloat(0, 30), 30);
  near(secondsRemainingFloat(1500, 30), 28.5);
  near(secondsRemainingFloat(59500, 30), 0.5);
  near(secondsRemainingFloat(60000, 30), 30);
  near(secondsRemainingFloat(61250, 60), 58.75);
  // 同一窗口内随时间单调递减，跨边界回满
  const a = secondsRemainingFloat(10000, 30);
  const b = secondsRemainingFloat(10100, 30);
  assert.ok(b < a);
  near(a - b, 0.1);
  assert.throws(() => secondsRemainingFloat(0, 0));
});
await test('GA 迁移数据多账号', async () => {
  const buildParams = (name) => {
    const secret = Array.from(Buffer.from('12345678901234567890', 'utf8'));
    return [
      ...lenField(1, secret),
      ...strField(2, name),
      ...strField(3, 'Site'),
      ...tag(4, 0), 1,
      ...tag(5, 0), 1,
      ...tag(6, 0), 2,
      ...tag(7, 0), 0
    ];
  };
  const payload = [...lenField(1, buildParams('a@x')), ...lenField(1, buildParams('b@x'))];
  const result = parseGoogleMigrationPayload(Buffer.from(payload).toString('base64'));
  assert.equal(result.accounts.length, 2);
  assert.equal(result.accounts[0].account, 'a@x');
  assert.equal(result.accounts[1].account, 'b@x');
});
await test('备份载荷 50 个账号往返', async () => {
  const accounts = [];
  for (let i = 0; i < 50; i++) {
    accounts.push({
      record: makeRecord({ id: 'a' + i, issuer: '站点' + i, account: 'user' + i, sortOrder: i * 1000 }),
      secret: utf8Encode('secret-' + i)
    });
  }
  const decoded = deserializeVault(serializeVault(accounts));
  assert.equal(decoded.length, 50);
  assert.equal(decoded[49].record.issuer, '站点49');
  assert.equal(Buffer.from(decoded[49].secret).toString('utf8'), 'secret-49');
});
await test('账号字段负排序值应报错', async () => {
  assert.throws(() => validateAccountRecord(makeRecord({ sortOrder: -1 })));
});

console.log('');
console.log('全部通过：' + passed + ' 项测试');
