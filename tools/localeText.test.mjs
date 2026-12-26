import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { initializeUiLocale, resolveUiLocale, resolveLanguageMode, currentUiLanguage, hasEnglishTranslation, t } from '../app/entry/src/main/ets/lib/localeText.ts';
import * as totp from '../app/entry/src/main/ets/lib/totp.ts';
import { createPage } from './pageCoordinator.mjs';
const src = fileURLToPath(new URL('../app/entry/src/main/ets/', import.meta.url));
const file = (rel) => readFileSync(join(src, rel), 'utf8');
const synthetic = new URL('../research/migration-formats/fixtures/', import.meta.url);
const han = /[\u4e00-\u9fff]/;
const zh = () => initializeUiLocale('zh-Hans', 'en-US');
const en = () => initializeUiLocale('en', 'zh-Hans');

test('explicit language, system-follow mode, regional IDs and unsupported language fallback', () => {
  assert.equal(resolveUiLocale('en-GB', 'zh-CN'), 'en');
  assert.equal(resolveUiLocale('en_US', 'zh-CN'), 'en');
  assert.equal(resolveUiLocale('zh-Hans', 'en-US'), 'zh');
  assert.equal(resolveUiLocale('default', 'en-GB'), 'en');
  assert.equal(resolveUiLocale('', 'zh-CN'), 'zh');
  assert.equal(resolveUiLocale('default', 'fr-FR'), 'zh');
  assert.equal(resolveLanguageMode('', 'en-US', 'en-US'), 'default');
  assert.equal(resolveLanguageMode('', 'zh-Hans', 'en-US'), 'zh-Hans');
  assert.equal(resolveLanguageMode('en', 'en-US', 'en-US'), 'en');
  assert.equal(resolveLanguageMode('default', 'en-US', 'en-US'), 'default');
  en();
  assert.equal(t('添加账号'), 'Add account');
  assert.equal(t('隐私政策'), 'Privacy policy');
  assert.equal(t('简体中文'), '简体中文');
  assert.equal(t('未知用户自定义账号'), '未知用户自定义账号');
  zh();
  assert.equal(t('添加账号'), '添加账号');
});

test('every localized literal has an entry; no unlocalized app-owned Chinese copy escapes coverage', () => {
  const excluded = new Set(['brandIcons.ets', 'icons.ets', 'accountTx.ts', 'homeGrouping.ts', 'StartupWindow.ets', 'EntryAbility.ets', 'localeText.ts']);
  const allowed = new Set(['解锁 TauthH', '身份认证', '未命名账号', '（新）', '（新']); // runtime auth constants and stable account labels
  const token = /\/\/[^\n]*|\/\*[\s\S]*?\*\/|'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*"/g;
  const failures = [];
  let translated = 0;
  for (const dir of ['pages', 'components', 'lib', 'entryability']) {
    for (const name of readdirSync(join(src, dir))) {
      if (!/\.(ets|ts)$/.test(name) || excluded.has(name)) continue;
      const code = file(dir + '/' + name);
      for (const match of code.matchAll(token)) {
        const raw = match[0];
        if (!['"', "'"].includes(raw[0]) || !han.test(raw)) continue;
        const text = new Function('return ' + raw)();
        if (code.slice(Math.max(0, match.index - 2), match.index) === 't(') {
          translated++;
          if (!hasEnglishTranslation(text)) failures.push(name + ': missing English ' + text);
        } else if (!allowed.has(text)) {
          failures.push(name + ': unlocalized ' + text);
        }
      }
    }
  }
  assert.ok(translated > 700, String(translated));
  assert.deepEqual(failures, []);
  for (const match of file('lib/brandIcons.ets').matchAll(/name: '([^']+)'/g)) {
    if (han.test(match[1])) assert.ok(hasEnglishTranslation(match[1]), match[1]);
  }
});

test('English and Chinese produce byte-identical OTP configuration, account identities and backup payloads', () => {
  const uri = 'otpauth://totp/%E6%B5%8B%E8%AF%95:fixture?secret=JBSWY3DPEHPK3PXP&issuer=%E6%B5%8B%E8%AF%95&digits=8&period=60';
  const inputs = [uri, 'otpauth://totp/:?secret=JBSWY3DPEHPK3PXP'];
  function snapshot() {
    const parsed = inputs.map(x => totp.parseOtpAuthUriStrict(x));
    const accounts = parsed.map((p, i) => totp.buildImportedAccount(p, 'fixture-' + i, i, 1));
    const plan = totp.buildImportPlan(parsed.map(p => ({source:'fixture', parsed:p})), accounts);
    return { keys: parsed.map(totp.importIdentityKey), accounts, states: plan.items.map(i => i.status), bytes: totp.serializeVault(accounts), name: totp.distinctAccountName(accounts, accounts[0].record.issuer, accounts[0].record.account) };
  }
  zh();
  const before = snapshot();
  try { en(); assert.deepEqual(snapshot(), before); }
  finally { zh(); }
});

test('import file detection and parsed account fields remain identical across both languages', () => {
  const fixture = readFileSync(new URL('2fas-synthetic-v4.2fas', synthetic), 'utf8');
  function snapshot() {
    const result = totp.parseTwoFasPlain(fixture, t('2FAS 备份'));
    const accounts = result.candidates.map(x => x.parsed);
    return { format: totp.detectImportFileFormat(fixture), accounts, skipped: result.skipped.length };
  }
  zh(); const before = snapshot();
  try { en(); assert.deepEqual(snapshot(), before); }
  finally { zh(); }
});

test('real English import and restore coordinators report localized errors without changing write guards', async () => {
  en();
  try {
    const page = createPage('Import', ['ingestText'], {...totp}, {busy:false, closing:false, errorText:'', sourceText:''});
    await page.ingestText(' ', '');
    assert.equal(page.errorText, 'No content. Choose another file or paste text.');
    assert.throws(() => totp.parseOtpAuthUriStrict('not-a-link'), /Not an otpauth/i);
    const restore = createPage('Settings', ['nothingToRestoreText'], {}, {});
    assert.match(restore.nothingToRestoreText({invalidCount:1, duplicateCount:0}), /unsupported/);
    const fmt = createPage('Import', ['formatPageNumbers'], {}, {googleState:{baseMode:'zero'}});
    assert.equal(fmt.formatPageNumbers([0,1,4]),'1, 2, 5');
  } finally { zh(); }
});

test('native English resources cover every base string and generic English matches en-US', () => {
  const res = new URL('../app/entry/src/main/resources/', import.meta.url);
  const read = (path) => JSON.parse(readFileSync(new URL(path + '/element/string.json',res),'utf8')).string;
  const base = read('base'), us = read('en_US'), generic = read('en');
  assert.deepEqual(generic, us);
  assert.deepEqual(us.map(x=>x.name).sort(),base.map(x=>x.name).sort());
  for (const x of us) assert.ok(!han.test(x.value), x.name);
});

test('localization startup is set before app-lock initialization and language changes require cold reopening', () => {
  const ability = file('entryability/EntryAbility.ets');
  const onCreate = ability.slice(ability.indexOf('onCreate('));
  assert.ok(onCreate.indexOf('initializeUiLocale(') < onCreate.indexOf('AppLockGate.get().install('));
  const settings = file('pages/Settings.ets');
  assert.match(settings,/i18n\.System\.setAppPreferredLanguage\(language\)/);
  assert.match(settings,/t\('语言设置将在重新打开应用后生效'\)/);
  assert.doesNotMatch(settings,/initializeUiLocale\(/);
});


test('language selection persists explicit mode, calls the native language setter, and rolls back failed changes', () => {
  en();
  try {
    const calls = [];
    let fail = false;
    const page = createPage('Settings', ['selectLanguage'], {
      setLanguageModeSync: (_, value) => calls.push('save:' + value),
      i18n: {System:{setAppPreferredLanguage(value) { calls.push('native:' + value); if (fail) throw Error('native'); }}},
      showPopupToast: (_, text) => calls.push('toast:' + text),
      $r: () => ''
    }, { languageMode:'default', appContext:()=>({}), appearanceAccessibleName:()=>'' });
    page.selectLanguage('en'); assert.equal(page.languageMode,'en');
    assert.deepEqual(calls.slice(0,2), ['save:en','native:en']);
    fail = true; calls.splice(0);
    page.selectLanguage('zh-Hans'); assert.equal(page.languageMode,'en');
    assert.deepEqual(calls.slice(0,3), ['save:zh-Hans','native:zh-Hans','save:en']);
    assert.match(calls.at(-1),/Could not change language/);
  } finally { zh(); }
});
