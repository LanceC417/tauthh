import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const path = '../app/entry/src/main/ets/lib/applock.ets';
const source = readFileSync(new URL(path, import.meta.url), 'utf8').replace(/^import .+;\r?$/gm, '');
const load = new Function('userAuth', 'cryptoFramework', 'hilog', 'canIUse',
  stripTypeScriptTypes(source.replace(/^export /gm, '')) + '\nreturn { authenticateWithFeedback };');

function mock(available, result = 12500000, startError) {
  const calls = [];
  const api = {
    UserAuthType: { PIN: 1, FINGERPRINT: 2, FACE: 4 },
    AuthTrustLevel: { ATL3: 30000 },
    UserAuthResultCode: { SUCCESS: 12500000, CANCELED: 12500003 },
    getAvailableStatus(type, trust) {
      assert.equal(trust, 30000);
      if (!available.includes(type)) throw Error('unavailable');
    },
    getUserAuthInstance(authParam, widgetParam) {
      calls.push({ authParam, widgetParam });
      let callback;
      return {
        on(_, value) { callback = value; },
        start() {
          if (startError) throw { code: startError };
          callback.onResult({ result });
        },
      };
    },
  };
  const crypto = { createRandom: () => ({ generateRandomSync: (len) => ({ data: new Uint8Array(len) }) }) };
  return { ...load(api, crypto, { warn() {} }, () => true), calls };
}

test('仅使用已录入且受支持的认证方式，保留系统口令，不设置自定义导航键或复用结果', async () => {
  for (const [input, expected] of [
    [[1], [1]], [[1, 2], [1, 2]], [[1, 2, 4], [1, 2, 4]], [[4], [4]], [[2, 4], [2]],
  ]) {
    const app = mock(input);
    assert.equal((await app.authenticateWithFeedback('开启 TauthH 应用锁')).ok, true);
    assert.deepEqual(app.calls[0].authParam.authType, expected);
    assert.equal(app.calls[0].authParam.challenge.length, 32);
    assert.equal(app.calls[0].authParam.reuseUnlockResult, undefined);
    assert.deepEqual(app.calls[0].widgetParam, { title: '开启 TauthH 应用锁' });
  }
});

test('认证缺失、用户取消或系统拒绝启动时不会开启应用锁，且有对应的反馈', async () => {
  const missing = mock([]);
  assert.match((await missing.authenticateWithFeedback('开启应用锁')).feedback, /无可用/);
  assert.equal(missing.calls.length, 0);

  const cancel = await mock([1], 12500003).authenticateWithFeedback('开启应用锁');
  assert.equal(cancel.ok, false);
  assert.match(cancel.feedback, /取消/);

  const invalid = await mock([1], 12500000, 401).authenticateWithFeedback('开启应用锁');
  assert.equal(invalid.ok, false);
  assert.match(invalid.feedback, /401/);
});
