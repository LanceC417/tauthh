import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const read = (path) => readFileSync(new URL('../app/entry/src/main/ets/' + path, import.meta.url), 'utf8');
test('fresh launch uses the independent privacy page before home or launcher scan', () => {
  const a = read('entryability/EntryAbility.ets');
  assert.match(a, /this\.privacyAccepted = hasAcceptedPrivacy\(this\.context\)/);
  assert.match(a, /loadContent\(this\.privacyAccepted \? 'pages\/Index' : 'pages\/PrivacyConsent'/);
  assert.match(a, /if \(!this\.privacyAccepted \|\| !this\.contentReady/);
  assert.match(a, /setAuthenticationSurfaceReady\(this\.privacyAccepted && this\.contentReady/);
  assert.match(a, /LAUNCHER_WINDOW_READY, this\.privacyAccepted && this\.contentReady/);
});
test('policy consent persists before home route; refusal cannot route or alter accounts', () => {
  const a = read('pages/PrivacyConsent.ets');
  const persist = a.indexOf('await acceptPrivacy(context)');
  const route = a.indexOf("await router.replaceUrl({ url: 'pages/Index' })");
  const notify = a.indexOf('context.eventHub.emit(PRIVACY_ACCEPTED_EVENT)');
  assert.ok(persist >= 0 && persist < route && route < notify);
  assert.match(a, /Button\(t\('不同意'\)\)/);
  assert.equal((a.match(/router\.replaceUrl\(/g) || []).length, 1);
  assert.doesNotMatch(a, /deleteAccount|clearAccounts|requestPermissionsFromUser/);
  const storage = read('lib/firstLaunchPrivacy.ets');
  assert.match(storage,/getSync\(KEY, 0\) === POLICY_VERSION/);
  assert.match(storage,/await store\.flush\(\)/);
  assert.match(storage,/catch \(err\) \{\s*return false/);
});
test('setup and settings share the same complete local policy', () => {
  assert.match(read('pages/PrivacyConsent.ets'), /PrivacyPolicyContent\(\)/);
  assert.match(read('pages/Privacy.ets'), /PrivacyPolicyContent\(\)/);
  assert.match(read('pages/Privacy.ets'), /AppLockCover\(\)/);
  const policy = read('components/PrivacyPolicyContent.ets');
  assert.match(policy, /不联网、不收集、不上传/);
  assert.match(policy, /应用市场页面联系开发者/);
});
test('应用内、草稿、官网三份隐私政策与代码行为一致', () => {
  const root = (path) => readFileSync(new URL('../' + path, import.meta.url), 'utf8');
  const app = JSON.parse(root('app/AppScope/app.json5')).app;
  const iterations = Number(read('lib/backup.ets').match(/PBKDF2_ITERATIONS: number = (\d+)/)[1]);
  assert.ok(iterations >= 600000, '备份密码派生强度不低于 OWASP 建议');
  const policies = {
    app: read('components/PrivacyPolicyContent.ets'),
    draft: root('docs/隐私政策草稿.md'),
    website: root('website/src/pages/PrivacyPage.vue')
  };
  const dates = new Set();
  for (const [name, text] of Object.entries(policies)) {
    assert.ok(text.includes('PBKDF2-SHA256 ' + iterations / 10000 + ' 万次'), name + '：加密参数');
    assert.ok(text.includes('下载/TauthH'), name + '：默认备份位置');
    assert.ok(text.includes('v' + app.versionName) && text.includes('build ' + app.versionCode), name + '：适用版本');
    assert.ok(text.includes('应用市场页面联系开发者'), name + '：联系方式');
    assert.match(text, /禁止截屏.*可在设置里关闭.*二维码.*始终/, name + '：防截屏范围');
    for (const permission of ['相机', '生物识别', '隐私窗口']) assert.ok(text.includes(permission), name + '：' + permission);
    dates.add(text.match(/更新时间：(\d{4}-\d{2}-\d{2})/)?.[1]);
  }
  assert.equal(dates.size, 1);
  assert.ok(!dates.has(undefined));
});
