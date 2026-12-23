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
  assert.match(a, /Button\('不同意'\)/);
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
