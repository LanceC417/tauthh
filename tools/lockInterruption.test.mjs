// 应用锁打断导入 / 恢复 / 扫码时的真实页面流程：
// 锁定后不得打开弹窗、不得继续写入，并且解锁后能看到发生了什么。
// 运行：node --test tools/lockInterruption.test.mjs
import assert from 'node:assert/strict';
import { test } from 'node:test';
import * as totp from '../app/entry/src/main/ets/lib/totp.ts';
import { createPage, readPage } from './pageCoordinator.mjs';

const BackupOperation = { Idle: 0, Export: 1, ChooseRestoreFile: 2, Decrypt: 3, Restore: 4 };
const uri = (name) => 'otpauth://totp/' + name + ':me?secret=JBSWY3DPEHPK3PXP&issuer=' + name;
const account = (name) =>
  totp.buildImportedAccount(totp.parseOtpAuthUriStrict(uri(name)), 'id-' + name, 1, 1);
const googleUri = 'otpauth-migration://offline?data=' +
  encodeURIComponent(Buffer.from([10, 9, 10, 1, 65, 18, 0, 32, 1, 40, 1, 48, 2, 16, 1, 24, 1, 32, 0, 40, 9]).toString('base64'));

function importPage(overrides = {}) {
  const dialog = { opened: 0 };
  const toasts = [];
  const saved = [];
  const deps = {
    ...totp,
    canIUse: () => true,
    NATIVE_SCAN_CANCELED: 1000500002,
    abilityAccessCtrl: { createAtManager: () => ({ requestPermissionsFromUser: async () => ({ authResults: [0] }) }) },
    scanCore: { ScanType: { ALL: 0 } },
    scanBarcode: { startScanForResult: async () => overrides.scan(page) },
    pickPhotoQr: async () => overrides.photo(page),
    pickImportFile: async () => overrides.pick(page),
    loadAllAccounts: async () => [],
    addAccount: async (value) => { saved.push(value); if (overrides.onAdd) overrides.onAdd(page, saved.length); },
    showPopupToast: (_context, message) => toasts.push(message)
  };
  const page = createPage('Import', ['handleLockedCleanup', 'wipePasswordSession', 'refreshGoogleProgress',
    'formatPageNumbers', 'chooseFile', 'ingestText', 'describeSource', 'applySourceResult', 'scanGooglePage',
    'acceptGooglePage', 'scanGoogleFromAlbum', 'runImport'], deps, {
    busy: false, closing: false, appLockLocked: false, sessionToken: 0, panel: 'sources', plan: null,
    googleState: null, googleChoosingPhoto: false, skippedItems: [], sourceText: '', errorText: '',
    pendingEncryptedText: '', pendingEncryptedKind: '', importResultText: '', importFailures: [],
    passwordDialog: { open: () => { dialog.opened++; }, close() {} }
  });
  return { page, dialog, toasts, saved };
}

// 与真机一致：门控同步调用一次清理，@Watch('appLockLocked') 随后再调用一次。
function lock(page) {
  page.appLockLocked = true;
  page.handleLockedCleanup();
  page.handleLockedCleanup();
}
const encrypted2fas = JSON.stringify({ schemaVersion: 4, services: [], servicesEncrypted: 'AA==:AA==:AA==', reference: 'AA==:AA==:AA==' });

test('选文件期间被锁：丢弃文件、不弹密码框，解锁后有提示', async () => {
  const h = importPage({ pick: async (page) => { lock(page); return { text: encrypted2fas, name: 'a.2fas' }; } });
  await h.page.chooseFile();
  assert.equal(h.dialog.opened, 0);
  assert.equal(h.page.pendingEncryptedText, '');
  assert.equal(h.page.panel, 'sources');
  assert.equal(h.page.busy, false);
  assert.match(h.page.errorText, /应用已锁定.*重新/);
});

test('没有被锁时加密文件照常弹出密码框', async () => {
  const h = importPage({ pick: async () => ({ text: encrypted2fas, name: 'a.2fas' }) });
  await h.page.chooseFile();
  assert.equal(h.dialog.opened, 1);
  assert.equal(h.page.errorText, '');
});

test('没有进行中的导入时，锁定不留下多余提示', () => {
  const h = importPage();
  h.page.errorText = '旧错误';
  lock(h.page);
  assert.equal(h.page.errorText, '');
});

test('扫迁移码 / 选相册期间被锁：不保留锁定后才返回的账号', async () => {
  const scan = importPage({ scan: async (page) => { lock(page); return { originalValue: googleUri }; } });
  scan.page.panel = 'google';
  await scan.page.scanGooglePage();
  assert.equal(scan.page.googleState, null);
  assert.match(scan.page.errorText, /应用已锁定/);

  const album = importPage({ photo: async (page) => { lock(page); return googleUri; } });
  album.page.panel = 'google';
  await album.page.scanGoogleFromAlbum();
  assert.equal(album.page.googleState, null);
  assert.match(album.page.errorText, /应用已锁定/);
});

test('写入中途被锁：立即停止后续写入，并说明已写入多少', async () => {
  const h = importPage({ onAdd: (page, count) => { if (count === 2) lock(page); } });
  const candidates = ['A', 'B', 'C', 'D'].map((name) => ({ source: 't', parsed: totp.parseOtpAuthUriStrict(uri(name)) }));
  h.page.plan = totp.buildImportPlan(candidates, []);
  h.page.panel = 'preview';
  await h.page.runImport();
  assert.equal(h.saved.length, 2);
  assert.equal(h.page.panel, 'sources');
  assert.equal(h.page.plan, null);
  assert.equal(h.page.busy, false);
  assert.deepEqual(h.toasts, []);
  assert.match(h.page.errorText, /应用已锁定.*已写入 2 个/);
});

function settingsPage(overrides = {}) {
  const dialogs = { import: 0, restore: 0 };
  const saved = [];
  const toasts = [];
  const deps = {
    ...totp,
    BackupOperation,
    pickBackupFile: async () => overrides.pick(page),
    loadAllAccounts: async () => [],
    addAccount: async (value) => { saved.push(value); if (overrides.onAdd) overrides.onAdd(page, saved.length); },
    showPopupToast: (_context, message) => toasts.push(message)
  };
  const page = createPage('Settings', ['handleLockedCleanup', 'wipePasswordSession', 'closeBackupDialogs',
    'resetRestorePlan', 'startImport', 'confirmRestore'], deps, {
    appContext: () => ({}), closing: false, appLockLocked: false, passwordSessionToken: 0, statusText: '',
    backupOperation: BackupOperation.Idle, pendingBackup: null, pendingRestored: [], passwordInput: '',
    passwordAccepted: false, restoreIncludeConflicts: false,
    exportDialog: { close() {} },
    importDialog: { open: () => { dialogs.import++; }, close() {} },
    restoreDialog: { open: () => { dialogs.restore++; }, close() {} }
  });
  return { page, dialogs, saved, toasts };
}

test('选备份文件期间被锁：不弹密码框、不保留备份内容，解锁后有提示', async () => {
  const h = settingsPage({ pick: async (page) => { lock(page); return new Uint8Array([1]); } });
  await h.page.startImport();
  assert.equal(h.dialogs.import, 0);
  assert.equal(h.page.pendingBackup, null);
  assert.equal(h.page.backupOperation, BackupOperation.Idle);
  assert.match(h.page.statusText, /应用已锁定.*重新/);

  const normal = settingsPage({ pick: async () => new Uint8Array([1]) });
  await normal.page.startImport();
  assert.equal(normal.dialogs.import, 1);
  assert.equal(normal.page.statusText, '');
});

test('恢复中途被锁：立即停止，并说明已恢复多少', async () => {
  const h = settingsPage({ onAdd: (page, count) => { if (count === 1) lock(page); } });
  h.page.pendingRestored = ['A', 'B', 'C'].map(account);
  await h.page.confirmRestore();
  assert.equal(h.saved.length, 1);
  assert.deepEqual(h.toasts, []);
  assert.deepEqual(h.page.pendingRestored, []);
  assert.equal(h.page.backupOperation, BackupOperation.Idle);
  assert.match(h.page.statusText, /应用已锁定.*已恢复 1 个/);
});

function addPage({ existing = [], load, onLoad, locked = false, secretText = '', issuer = '', account: name = '' } = {}) {
  const saved = [];
  const alerts = [];
  const toasts = [];
  const page = createPage('AddAccount', ['handleScanValue', 'buildRecordFromParsed', 'buildRecord', 'handleLockedCleanup',
    'saveManual', 'saveNew', 'confirmAddCopy', 'addCopy', 'persistNew'], {
    ...totp,
    addAccount: async (value) => saved.push(value),
    loadAllAccounts: load ?? (async () => { if (onLoad) onLoad(page); return existing; }),
    showPopupToast: (_, text) => toasts.push(text),
    showPopupAlert: (_, options) => alerts.push(options)
  }, { appLockLocked: locked, lockRevision: 0, closing: false, busy: false, errorText: '', secretText, issuer, account: name, closed: 0,
    closePage() { this.closed++; } });
  return { page, saved, alerts, toasts };
}
const NEW_SECRET = 'GEZDGNBVGY3TQOJQ';
const resetUri = 'otpauth://totp/A:me?secret=' + NEW_SECRET + '&issuer=A&digits=8';

test('添加页扫码期间被锁：锁定后返回的二维码不写入', async () => {
  const h = addPage({ locked: true });
  await h.page.handleScanValue(uri('A'));
  assert.equal(h.saved.length, 0);
  assert.match(h.page.errorText, /应用已锁定.*重新扫描/);

  // 查重读库期间才上锁，同样不写入、不弹窗。
  const during = addPage({ onLoad: (page) => lock(page), existing: [account('A')] });
  await during.page.handleScanValue(resetUri);
  assert.equal(during.saved.length, 0);
  assert.equal(during.alerts.length, 0);
  assert.match(during.page.errorText, /应用已锁定/);
});

test('添加：读不到现有账号时不写入，并说明原因', async () => {
  const load = async () => { throw new Error('asset'); };
  const scan = addPage({ load });
  await scan.page.handleScanValue(uri('A'));
  const manual = addPage({ load, issuer: 'A', account: 'me', secretText: NEW_SECRET });
  await manual.page.saveManual();
  for (const h of [scan, manual]) {
    assert.equal(h.saved.length, 0);
    assert.match(h.page.errorText, /无法读取现有账号/);
    assert.equal(h.page.busy, false);
  }
});

test('添加：完全重复仍拦下，全新账号直接保存', async () => {
  const dup = addPage({ existing: [account('A')] });
  await dup.page.handleScanValue(uri('A'));
  assert.equal(dup.saved.length, 0);
  assert.equal(dup.alerts.length, 0);
  assert.equal(dup.page.errorText, '该账号已存在');

  const fresh = addPage({ existing: [account('A')] });
  await fresh.page.handleScanValue(uri('B'));
  assert.equal(fresh.saved.length, 1);
  assert.equal(fresh.page.closed, 1);
});

test('添加：同名但密钥不同（网站重置两步验证）可确认后另存，旧账号不动且能区分', async () => {
  const existing = [account('A')];
  const h = addPage({ existing });
  await h.page.handleScanValue(resetUri);
  assert.equal(h.saved.length, 0, '确认前不写入');
  assert.equal(h.alerts.length, 1);
  assert.match(h.alerts[0].message, /不会被覆盖/);
  h.alerts[0].primaryButton.action();
  assert.equal(h.saved.length, 0, '取消不写入');
  await h.alerts[0].secondaryButton.action();
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(h.saved.length, 1);
  assert.deepEqual([h.saved[0].record.issuer, h.saved[0].record.account, h.saved[0].record.digits], ['A', 'me（新）', 8]);
  assert.equal(totp.base32Encode(h.saved[0].secret), NEW_SECRET);
  assert.equal(h.page.closed, 1);

  // 再扫同一个新二维码：已经另存过，按已存在处理。
  const again = addPage({ existing: [...existing, h.saved[0]] });
  await again.page.handleScanValue(resetUri);
  assert.equal(again.alerts.length, 0);
  assert.equal(again.page.errorText, '该账号已存在');

  // 又重置一次：名称继续编号，不与上一份混淆。
  const third = addPage({ existing: [...existing, h.saved[0]], issuer: 'A', account: 'me', secretText: 'MFRGGZDFMZTWQ2LK' });
  await third.page.saveManual();
  assert.equal(third.alerts.length, 1);
  await third.alerts[0].secondaryButton.action();
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(third.saved[0].record.account, 'me（新2）');
});

function editPage({ accounts = [account('A')], onLoad, update = async () => {} } = {}) {
  const alerts = [];
  AppStorageStub.id = 'id-A';
  const page = createPage('EditAccount', ['load', 'save', 'persistSave', 'remove', 'hideQr', 'handleLockedCleanup'], {
    ...totp, AppStorage: { get: () => AppStorageStub.id },
    loadAllAccounts: async () => { if (onLoad) onLoad(page); return accounts; },
    updateAccount: update, deleteAccount: async () => { throw new Error('asset'); },
    showPopupToast() {}, showPopupAlert: (_, options) => alerts.push(options)
  }, { appLockLocked: false, lockRevision: 0, closing: false, busy: false, loaded: false, errorText: '', loadError: '', editingId: 'id-A',
    issuer: 'A', account: 'me', iconDialog: { close() {} }, getUIContext: () => ({ getRouter: () => ({ back() {} }) }) });
  return { page, alerts };
}
const AppStorageStub = { id: '' };

test('编辑页：表单内错误不换掉整个表单，只有加载失败才显示错误页', async () => {
  const missing = editPage({ accounts: [] });
  await missing.page.load();
  assert.match(missing.page.loadError, /不存在或已删除/);

  const h = editPage({ update: async () => { throw new Error('asset'); } });
  await h.page.load();
  h.page.issuer = ' ';
  h.page.account = '';
  await h.page.save();
  assert.match(h.page.errorText, /不能都为空/);
  h.page.issuer = 'Renamed';
  await h.page.save();
  assert.match(h.page.errorText, /保存失败/);
  await h.page.remove('id-A');
  assert.match(h.page.errorText, /删除失败/);
  assert.equal(h.page.loadError, '');
  assert.equal(h.page.issuer, 'Renamed', '已输入的内容保留');
  assert.match(readPage('EditAccount'), /if \(this\.loaded && this\.loadError\.length > 0\)/);
});

test('编辑页：查重期间被锁不弹出含账号名的确认框，也不保存', async () => {
  let updates = 0;
  const h = editPage({ accounts: [account('A'), account('B')], onLoad: (page) => lock(page), update: async () => { updates++; } });
  h.page.issuer = 'B';
  await h.page.save();
  assert.equal(h.alerts.length, 0);
  assert.equal(updates, 0);
  assert.equal(h.page.busy, false);
  assert.match(h.page.errorText, /应用已锁定/);
});


test('添加：旧同名确认回调在锁屏再解锁后不能保存', async () => {
  const h = addPage({ existing: [account('A')] });
  await h.page.handleScanValue(resetUri);
  assert.equal(h.alerts.length, 1);
  lock(h.page);
  h.page.appLockLocked = false;
  h.alerts[0].secondaryButton.action();
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(h.saved.length, 0);
});

test('编辑：锁定时保存和删除的最终写入入口不可执行', async () => {
  let updates = 0;
  const h = editPage({ update: async () => { updates++; } });
  await h.page.load();
  lock(h.page);
  await h.page.persistSave('New', 'me');
  await h.page.remove('id-A');
  assert.equal(updates, 0);
  assert.notEqual(h.page.errorText, '删除失败，请重试');
});

test('首页批量删除中途锁屏并再次解锁，不得删除剩余条目', async () => {
  const deleted = [];
  const page = createPage('Index', ['removeAccounts'], {
    deleteAccount: async (id) => {
      deleted.push(id);
      if (deleted.length === 1) { page.lockRevision++; page.appLockLocked = true; page.appLockLocked = false; }
    },
    removePinnedIds: (pins, removed) => pins.filter(id => !removed.includes(id)),
    savePinnedIds: async () => {}, hilog: { warn() {} }
  }, { deleting: false, appLockLocked: false, pageVisible: true, lockRevision: 0, pinnedIds: [],
    exitSelection() { throw new Error('stale UI'); }, reload() { throw new Error('stale UI'); } });
  await page.removeAccounts(['a','b','c']);
  assert.deepEqual(deleted, ['a']);
  assert.equal(page.deleting, false);
});


test('备份加密期间发生锁定并再次解锁：不得发起文件选择或写出旧备份', async () => {
  let saves = 0;
  const page = createPage('Settings', ['doExport'], {
    BackupOperation, loadAllAccounts: async () => [],
    encryptBackup: async () => { page.passwordSessionToken++; page.appLockLocked = true; page.appLockLocked = false; page.backupOperation = BackupOperation.Idle; return new Uint8Array([1]); },
    saveBackupToDefaultDir: async () => { saves++; },
    saveBackupFile: async () => { saves++; },
  }, { appLockLocked: false, closing: false, passwordSessionToken: 0, backupOperation: BackupOperation.Idle, statusText: '', passwordInput: '' });
  await page.doExport('test-passphrase-only');
  assert.equal(saves, 0);
  assert.equal(page.backupOperation, BackupOperation.Idle);
});
