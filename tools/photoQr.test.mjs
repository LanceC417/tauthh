import { t } from '../app/entry/src/main/ets/lib/localeText.ts';
// Exercise the actual coordinator with mocked user-selected photos and Scan Kit barcode results.
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';
import assert from 'node:assert/strict';

const helper = readFileSync(new URL('../app/entry/src/main/ets/lib/photoQr.ets', import.meta.url), 'utf8');
const addPage = readFileSync(new URL('../app/entry/src/main/ets/pages/AddAccount.ets', import.meta.url), 'utf8');
const code = stripTypeScriptTypes(helper.replace(/^import .*;\n/gm, '').replace('export async', 'async'));
const testTOTP = 'otpauth://totp/Example?secret=JBSWY3DPEHPK3PXP';
const testGoogle = 'otpauth-migration://offline?data=fixture';
const photoUri = 'file://media/Photo/1/selection.png';
const photoType = Symbol('IMAGE_TYPE');
const qrType = Symbol('QR_CODE');
function create({ uris = [photoUri], values = [], invalidPicker = false, invalidDecode = false, supported = true } = {}) {
  let reads = 0;
  let selections = 0;
  const capabilityCalls = [];
  const photoAccessHelper = {
    PhotoSelectOptions: class {},
    PhotoViewMIMETypes: { IMAGE_TYPE: photoType },
    PhotoViewPicker: class {
      async select(options) {
        selections++;
        assert.equal(options.maxSelectNumber, 1);
        assert.equal(options.MIMEType, photoType);
        if (invalidPicker) throw new Error('native selection path');
        return { photoUris: uris };
      }
    }
  };
  const detectBarcode = {
    async decode({ uri }, options) {
      reads++;
      assert.equal(uri, photoUri);
      assert.deepEqual(options.scanTypes, [qrType]);
      assert.equal(options.enableMultiMode, true);
      if (invalidDecode) throw new Error('native decode path');
      return values.map((originalValue) => ({ originalValue }));
    }
  };
  const deps = { t, photoAccessHelper, detectBarcode, scanCore: { ScanType: { QR_CODE: qrType } },
    canIUse: (capability) => { capabilityCalls.push(capability); return supported; } };
  const pick = new Function(...Object.keys(deps), code + ';return pickPhotoQr;')(...Object.values(deps));
  return { pick, reads: () => reads, selections: () => selections, capabilityCalls };
}

test('cancel selects no URI and never invokes Scan Kit', async () => {
  const ctx = create({ uris: [] });
  assert.equal(await ctx.pick(false), null);
  assert.equal(ctx.selections(), 1);
  assert.equal(ctx.reads(), 0);
});

test('single QR uses user-selected URI and filters to the QR format', async () => {
  const ctx = create({ values: ['https://example.com/', testTOTP] });
  assert.equal(await ctx.pick(false), testTOTP);
  assert.equal(ctx.reads(), 1);
  assert.equal(ctx.capabilityCalls.length, 2);
});

test('migration only ignores ordinary binding codes; rejects two different matching codes', async () => {
  assert.equal(await create({ values: [testTOTP, testGoogle, testGoogle] }).pick(true), testGoogle);
  await assert.rejects(create({ values: [testTOTP] }).pick(true), /未找到 Google Authenticator/);
  await assert.rejects(create({ values: [testTOTP, testGoogle] }).pick(false), /多个可导入/);
});

test('unsupported device, unavailable picker, and malformed images have controlled messages', async () => {
  const unsupported = create({ supported: false });
  await assert.rejects(unsupported.pick(false), /此设备不支持/);
  assert.equal(unsupported.selections(), 0);
  // 选择器抛错按“用户取消/不可用”处理：返回 null，由页面静默返回，不显示错误。
  assert.equal(await create({ invalidPicker: true }).pick(false), null);
  await assert.rejects(create({ invalidDecode: true }).pick(false), /无法识别这张图片/);
  await assert.rejects(create().pick(false), /未找到账号绑定或迁移二维码/);
});

test('Add Account sends recognized QR to the same handler as camera; cancel and late callback do not act', async () => {
  const match = addPage.match(/^  (private async scanFromAlbum\([\s\S]+?^  \})$/m);
  const build = new Function('t', 'pickPhotoQr', stripTypeScriptTypes('class Coordinator {\n' + match[1] + '\n}') +
    ';return Coordinator;');
  let completion;
  const results = [];
  const pick = async (googleOnly) => {
    assert.equal(googleOnly, false);
    return new Promise((resolve) => { completion = resolve; });
  };
  const page = Object.assign(new (build(t, pick))(), {
    busy: false, closing: false, handleScanValue: async (value) => { results.push(value); },
    // 相册入口现在登记系统流程（避免选择器回调里重复认证），测试用无副作用 stub 替代门控。
    beginSystemFlow: () => 1,
    endSystemFlow: () => {}
  });
  const first = page.scanFromAlbum();
  completion(testTOTP);
  await first;
  assert.deepEqual(results, [testTOTP]);
  assert.equal(page.busy, false);
  const cancel = page.scanFromAlbum();
  completion(null);
  await cancel;
  const late = page.scanFromAlbum();
  page.closing = true;
  completion(testTOTP);
  await late;
  assert.deepEqual(results, [testTOTP]);
  assert.equal(page.busy, false);
  assert.equal(page.choosingPhoto, false);
});
