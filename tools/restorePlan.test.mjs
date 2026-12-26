// 恢复备份计划（lib/totp.ts 迁移层）单元测试。
// 运行：node --test tools/restorePlan.test.mjs
// 只使用合成数据，不接触真实备份/账号。
import test from 'node:test';
import assert from 'node:assert/strict';

import {
  planRestoreBackup,
  findNameConflict,
  allocateRestoreId,
  generateAccountId,
} from '../app/entry/src/main/ets/lib/totp.ts';
import { createPage } from './pageCoordinator.mjs';

// ---------------------------------------------------------------------------
// 合成夹具
// ---------------------------------------------------------------------------

function makeRecord(overrides = {}) {
  const base = {
    id: 'id-default',
    issuer: 'GitHub',
    account: 'alice',
    algorithm: 'SHA1',
    digits: 6,
    period: 30,
    type: 'totp',
    counter: 0,
    sortOrder: 0,
    iconKey: '',
    createdAt: 1700000000000,
  };
  return { ...base, ...overrides };
}

function makeAccount(overrides = {}, secret = [1, 2, 3, 4]) {
  return { record: makeRecord(overrides), secret: new Uint8Array(secret) };
}

const SECRET_A = [1, 2, 3, 4];
const SECRET_B = [5, 6, 7, 8];
const SECRET_C = [9, 10, 11, 12];

function assertPlanInvariants(plan) {
  assert.equal(
    plan.newCount + plan.duplicateCount + plan.conflictCount + plan.invalidCount,
    plan.items.length,
    '计数恒等式 new+duplicate+conflict+invalid === items.length',
  );
  for (const item of plan.items) {
    assert.ok(['new', 'duplicate', 'conflict', 'invalid'].includes(item.decision), 'decision 必须是四种之一');
    assert.equal(typeof item.reason, 'string');
    assert.equal(typeof item.existingMatchId, 'string');
    assert.ok(item.source && item.source.record && item.source.secret instanceof Uint8Array);
  }
}

// ---------------------------------------------------------------------------
// 1. 完全重复：凭据+参数相同即 duplicate，不看名字/id/排序等
// ---------------------------------------------------------------------------

test('跨名字完全重复：issuer/account/id/createdAt/sortOrder/iconKey 全不同也按凭据跳过', () => {
  const existing = makeAccount({ id: 'ex-1', issuer: 'GitHub', account: 'alice' }, SECRET_A);
  const source = makeAccount({
    id: 'src-1',
    issuer: 'GitLab',
    account: 'bob',
    createdAt: 1800000000000,
    sortOrder: 9,
    iconKey: 'github',
  }, SECRET_A);

  const plan = planRestoreBackup([source], [existing], false);
  assertPlanInvariants(plan);
  assert.equal(plan.newCount, 0);
  assert.equal(plan.duplicateCount, 1);
  assert.equal(plan.conflictCount, 0);
  assert.equal(plan.writableCount, 0);
  assert.equal(plan.items[0].decision, 'duplicate');
  assert.equal(plan.items[0].existingMatchId, 'ex-1');
  assert.match(plan.items[0].reason, /完全重复/);
  assert.equal(plan.items[0].source, source);
});

test('完全重复优先于同名冲突：同名且凭据相同判 duplicate', () => {
  const existing = makeAccount({ id: 'ex-1', issuer: 'GitHub', account: 'alice' }, SECRET_A);
  const source = makeAccount({ id: 'src-1', issuer: 'GitHub', account: 'alice' }, SECRET_A);

  const plan = planRestoreBackup([source], [existing], true);
  assertPlanInvariants(plan);
  assert.equal(plan.items[0].decision, 'duplicate');
  assert.equal(plan.conflictCount, 0);
  assert.equal(plan.writableCount, 0);
});

test('参数不同不算完全重复：同 secret 但 digits 不同 → 同名冲突', () => {
  const existing = makeAccount({ id: 'ex-1', issuer: 'GitHub', account: 'alice', digits: 6 }, SECRET_A);
  const source = makeAccount({ id: 'src-1', issuer: 'GitHub', account: 'alice', digits: 8 }, SECRET_A);

  const plan = planRestoreBackup([source], [existing], false);
  assertPlanInvariants(plan);
  assert.equal(plan.items[0].decision, 'conflict');
  assert.equal(plan.writableCount, 0);
});

test('参数不同不算完全重复：同 secret 但 algorithm/period/counter 不同 → 判重失效', () => {
  const existing = makeAccount({ id: 'ex-1', algorithm: 'SHA1', period: 30, counter: 0 }, SECRET_A);
  const variants = [
    makeAccount({ id: 'v-1', issuer: '其他', account: 'x1', algorithm: 'SHA256' }, SECRET_A),
    makeAccount({ id: 'v-2', issuer: '其他', account: 'x2', period: 60 }, SECRET_A),
    makeAccount({ id: 'v-3', issuer: '其他', account: 'x3', counter: 5 }, SECRET_A),
  ];
  const plan = planRestoreBackup(variants, [existing], false);
  assertPlanInvariants(plan);
  assert.equal(plan.newCount, 3, '名称不同且参数不同，三条都应可新增');
  assert.equal(plan.duplicateCount, 0);
});

// ---------------------------------------------------------------------------
// 2. 同名不同：conflict 默认不写，includeConflicts 只计数并仍标 conflict
// ---------------------------------------------------------------------------

test('同名不同默认跳过：conflict 不计入 writableCount', () => {
  const existing = makeAccount({ id: 'ex-1', issuer: 'GitHub', account: 'alice' }, SECRET_A);
  const source = makeAccount({ id: 'src-1', issuer: 'GitHub', account: 'alice' }, SECRET_B);

  const plan = planRestoreBackup([source], [existing], false);
  assertPlanInvariants(plan);
  assert.equal(plan.newCount, 0);
  assert.equal(plan.conflictCount, 1);
  assert.equal(plan.duplicateCount, 0);
  assert.equal(plan.writableCount, 0);
  assert.equal(plan.items[0].decision, 'conflict');
  assert.equal(plan.items[0].existingMatchId, 'ex-1');
  assert.match(plan.items[0].reason, /同名/);
});

test('includeConflicts=true：冲突计入 writableCount 但 decision 仍为 conflict（页面写成新 id）', () => {
  const existing = makeAccount({ id: 'ex-1', issuer: 'GitHub', account: 'alice' }, SECRET_A);
  const source = makeAccount({ id: 'src-1', issuer: 'GitHub', account: 'alice' }, SECRET_B);

  const plan = planRestoreBackup([source], [existing], true);
  assertPlanInvariants(plan);
  assert.equal(plan.conflictCount, 1);
  assert.equal(plan.items[0].decision, 'conflict');
  assert.equal(plan.writableCount, 1);
  assert.equal(plan.writableCount, plan.newCount + plan.conflictCount);
});

test('同名判定按 issuer+account 去首尾空白比较', () => {
  const existing = makeAccount({ id: 'ex-1', issuer: ' GitHub ', account: ' alice ' }, SECRET_A);
  const conflictSource = makeAccount({ id: 'src-1', issuer: 'GitHub', account: 'alice' }, SECRET_B);
  const cleanSource = makeAccount({ id: 'src-2', issuer: ' GitHub', account: 'alice ' }, SECRET_A);

  const plan = planRestoreBackup([conflictSource, cleanSource], [existing], false);
  assertPlanInvariants(plan);
  assert.equal(plan.items[0].decision, 'conflict', 'trim 后同名但凭据不同 → 冲突');
  assert.equal(plan.items[1].decision, 'duplicate', 'trim 后同名且凭据相同 → 完全重复优先');
});

// ---------------------------------------------------------------------------
// 3. 批内去重：先查凭据 seen、再查名称 seen
// ---------------------------------------------------------------------------

test('批内完全重复合并为一条：第二条 duplicate 且指向批内首条 id', () => {
  const first = makeAccount({ id: 'src-1', issuer: 'A', account: 'x' }, SECRET_A);
  const second = makeAccount({ id: 'src-2', issuer: 'B', account: 'y' }, SECRET_A);

  const plan = planRestoreBackup([first, second], [], false);
  assertPlanInvariants(plan);
  assert.equal(plan.newCount, 1);
  assert.equal(plan.duplicateCount, 1);
  assert.equal(plan.writableCount, 1);
  assert.equal(plan.items[0].decision, 'new');
  assert.equal(plan.items[0].reason, '');
  assert.equal(plan.items[0].existingMatchId, '');
  assert.equal(plan.items[1].decision, 'duplicate');
  assert.equal(plan.items[1].existingMatchId, 'src-1');
  assert.match(plan.items[1].reason, /备份内/);
});

test('批内同名不同：先出现者 new，后出现者 conflict；includeConflicts 才计入', () => {
  const first = makeAccount({ id: 'src-1', issuer: 'Same', account: 'name' }, SECRET_A);
  const second = makeAccount({ id: 'src-2', issuer: 'Same', account: 'name' }, SECRET_B);

  const withoutConflicts = planRestoreBackup([first, second], [], false);
  assertPlanInvariants(withoutConflicts);
  assert.equal(withoutConflicts.newCount, 1);
  assert.equal(withoutConflicts.conflictCount, 1);
  assert.equal(withoutConflicts.writableCount, 1);
  assert.equal(withoutConflicts.items[0].decision, 'new');
  assert.equal(withoutConflicts.items[1].decision, 'conflict');
  assert.equal(withoutConflicts.items[1].existingMatchId, 'src-1');

  const withConflicts = planRestoreBackup([first, second], [], true);
  assertPlanInvariants(withConflicts);
  assert.equal(withConflicts.writableCount, 2);
});

test('批内优先级：凭据重复先于名称冲突判定', () => {
  // 第一条 new（名 A/x，凭据 S1）；第二条与第一条同名但不同凭据 → conflict；
  // 第三条与第一条凭据相同、名字不同 → duplicate（凭据判定优先于名称判定）
  const first = makeAccount({ id: 'src-1', issuer: 'A', account: 'x' }, SECRET_A);
  const sameName = makeAccount({ id: 'src-2', issuer: 'A', account: 'x' }, SECRET_B);
  const sameCred = makeAccount({ id: 'src-3', issuer: 'B', account: 'y' }, SECRET_A);

  const plan = planRestoreBackup([first, sameName, sameCred], [], false);
  assertPlanInvariants(plan);
  assert.equal(plan.items[0].decision, 'new');
  assert.equal(plan.items[1].decision, 'conflict');
  assert.equal(plan.items[2].decision, 'duplicate');
  assert.equal(plan.items[2].existingMatchId, 'src-1');
});

// ---------------------------------------------------------------------------
// 4. 无效/非 TOTP 条目：一律 invalid（始终跳过），不能算成“重复”
// ---------------------------------------------------------------------------

test('空/非法/非 TOTP 条目全部跳过并给出中文 reason', () => {
  const emptySecret = makeAccount({ id: 'bad-1', issuer: 'A', account: 'a' }, []);
  const emptyId = makeAccount({ id: '', issuer: 'B', account: 'b' }, SECRET_A);
  const emptyName = makeAccount({ id: 'bad-3', issuer: '', account: '' }, SECRET_A);
  const hotp = makeAccount({ id: 'bad-4', issuer: 'H', account: 'h', type: 'hotp', counter: 7 }, SECRET_A);
  const badAlgorithm = makeAccount({ id: 'bad-5', issuer: 'C', account: 'c', algorithm: 'MD5' }, SECRET_A);

  const sources = [emptySecret, emptyId, emptyName, hotp, badAlgorithm];
  const plan = planRestoreBackup(sources, [], true);
  assertPlanInvariants(plan);
  assert.equal(plan.newCount, 0);
  assert.equal(plan.duplicateCount, 0, '无效条目不是重复账号');
  assert.equal(plan.invalidCount, 5);
  assert.equal(plan.conflictCount, 0);
  assert.equal(plan.writableCount, 0, 'includeConflicts 也不得把非法条目计入可写');

  assert.match(plan.items[0].reason, /缺少密钥/);
  assert.match(plan.items[1].reason, /数据不完整|格式/);
  assert.match(plan.items[2].reason, /数据不完整|格式/);
  assert.match(plan.items[3].reason, /HOTP/);
  assert.match(plan.items[4].reason, /数据不完整|格式/);
  for (const item of plan.items) {
    assert.equal(item.decision, 'invalid');
    assert.equal(item.existingMatchId, '');
  }
});

test('备份内两条完全相同的同名冲突只写一条副本', () => {
  const existing = makeAccount({ id: 'ex-1' }, SECRET_A);
  const first = makeAccount({ id: 'src-1' }, SECRET_B);
  const again = makeAccount({ id: 'src-2' }, SECRET_B);
  const plan = planRestoreBackup([first, again], [existing], true);
  assertPlanInvariants(plan);
  assert.deepEqual(plan.items.map((item) => item.decision), ['conflict', 'duplicate']);
  assert.equal(plan.items[1].existingMatchId, 'src-1');
  assert.equal(plan.writableCount, 1);

  // 冲突只存在于备份内部时同理。
  const inBatch = planRestoreBackup([makeAccount({ id: 'src-0' }, SECRET_A), first, again], [], true);
  assert.deepEqual(inBatch.items.map((item) => item.decision), ['new', 'conflict', 'duplicate']);
});

test('与被跳过的冲突条目凭据相同但名字不同：仍可恢复，不能跟着丢掉', () => {
  const existing = makeAccount({ id: 'ex-1' }, SECRET_A);
  const conflict = makeAccount({ id: 'src-1' }, SECRET_B);
  const renamed = makeAccount({ id: 'src-2', issuer: 'Other' }, SECRET_B);
  const plan = planRestoreBackup([conflict, renamed], [existing], false);
  assert.deepEqual(plan.items.map((item) => item.decision), ['conflict', 'new']);
});

// ---------------------------------------------------------------------------
// 5. 写前复算：两次 plan 之间本机新增账号 → duplicate/conflict 增多，writableCount 下降
// ---------------------------------------------------------------------------

test('两次加载间本机新增完全重复/同名账号：第二次复算改判且 writableCount 下降', () => {
  const x = makeAccount({ id: 'bak-x', issuer: 'A', account: 'x' }, SECRET_A);
  const y = makeAccount({ id: 'bak-y', issuer: 'B', account: 'y' }, SECRET_B);
  const sources = [x, y];

  const plan1 = planRestoreBackup(sources, [], false);
  assertPlanInvariants(plan1);
  assert.equal(plan1.newCount, 2);
  assert.equal(plan1.writableCount, 2);

  // 模拟确认框展示后，本机又出现了：x 的完全重复（换名字不同 id）+ y 的同名不同凭据
  const duplicateOfX = makeAccount({ id: 'local-1', issuer: 'Other', account: 'z' }, SECRET_A);
  const conflictOfY = makeAccount({ id: 'local-2', issuer: 'B', account: 'y' }, SECRET_C);
  const existing2 = [duplicateOfX, conflictOfY];

  const plan2 = planRestoreBackup(sources, existing2, false);
  assertPlanInvariants(plan2);
  assert.equal(plan2.newCount, 0);
  assert.equal(plan2.duplicateCount, 1);
  assert.equal(plan2.conflictCount, 1);
  assert.equal(plan2.writableCount, 0);
  assert.ok(plan2.writableCount < plan1.writableCount, '复算后 writableCount 必须下降');

  const plan2WithConflicts = planRestoreBackup(sources, existing2, true);
  assertPlanInvariants(plan2WithConflicts);
  assert.equal(plan2WithConflicts.writableCount, 1, '仅冲突可按用户选择写入，重复依旧跳过');
  assert.ok(plan2WithConflicts.writableCount < plan1.writableCount);

  // 顺序与来源保持一致，页面按下标替换 id 才安全
  assert.equal(plan2.items[0].source, x);
  assert.equal(plan2.items[1].source, y);
});

test('复算时本机已有同 id 但内容不同：不按 id 判重（只看凭据/名称）', () => {
  const source = makeAccount({ id: 'same-id', issuer: 'A', account: 'x' }, SECRET_A);
  const existing = makeAccount({ id: 'same-id', issuer: 'A', account: 'x' }, SECRET_B);
  const plan = planRestoreBackup([source], [existing], false);
  assertPlanInvariants(plan);
  assert.equal(plan.items[0].decision, 'conflict', 'id 相同但凭据不同 → 冲突');
});

// ---------------------------------------------------------------------------
// 6. findNameConflict
// ---------------------------------------------------------------------------

test('findNameConflict 支持 trim、可排除自身、返回命中账号', () => {
  const a = makeAccount({ id: 'id-a', issuer: 'GitHub', account: 'alice' }, SECRET_A);
  const b = makeAccount({ id: 'id-b', issuer: 'GitLab', account: 'bob' }, SECRET_B);
  const existing = [a, b];

  assert.equal(findNameConflict(existing, 'GitHub', 'alice', 'id-a'), null, '排除自身');
  assert.equal(findNameConflict(existing, 'GitHub', 'alice', 'id-b'), a);
  assert.equal(findNameConflict(existing, ' GitLab ', ' bob ', 'id-a'), b, 'trim 后匹配');
  assert.equal(findNameConflict(existing, 'GitHub', 'bob', ''), null);
  assert.equal(findNameConflict([], 'GitHub', 'alice', ''), null);
});

// ---------------------------------------------------------------------------
// 7. allocateRestoreId
// ---------------------------------------------------------------------------

test('allocateRestoreId 生成不冲突 id，且同参数确定性', () => {
  const now = 1700000000000;
  const id1 = allocateRestoreId([], 0, now, 0.42);
  const id2 = allocateRestoreId([], 0, now, 0.42);
  assert.equal(typeof id1, 'string');
  assert.ok(id1.length > 1);
  assert.equal(id1, id2, '同参数多次调用结果一致');
  assert.equal(id1, generateAccountId(now, 0.42), '无冲突时复用 generateAccountId(now+index, random)');
});

test('allocateRestoreId 命中冲突时按确定性派生序列重试并避开已有 id', () => {
  const now = 1700000000000;
  const first = allocateRestoreId([], 0, now, 0.5);
  const second = allocateRestoreId([first], 0, now, 0.5);
  const third = allocateRestoreId([first, second], 0, now, 0.5);

  assert.notEqual(second, first);
  assert.notEqual(third, first);
  assert.notEqual(third, second);
  assert.equal(second, allocateRestoreId([first], 0, now, 0.5), '冲突重试确定性');
  assert.equal(third, allocateRestoreId([first, second], 0, now, 0.5));
});

test('allocateRestoreId 批量分配始终唯一', () => {
  const now = 1700000000000;
  const used = [];
  for (let i = 0; i < 300; i++) {
    const id = allocateRestoreId(used, i, now, 0.42);
    assert.equal(used.includes(id), false, '不得与已分配 id 冲突: ' + id);
    used.push(id);
  }
  assert.equal(new Set(used).size, 300);
});

// ---------------------------------------------------------------------------
// 8. 空输入与整体 invariants
// ---------------------------------------------------------------------------

test('空备份计划与空 existing 均合法', () => {
  const empty = planRestoreBackup([], [], false);
  assertPlanInvariants(empty);
  assert.deepEqual(empty.items, []);
  assert.equal(empty.newCount, 0);
  assert.equal(empty.writableCount, 0);

  const one = makeAccount({ id: 'only' }, SECRET_A);
  const plan = planRestoreBackup([one], [], true);
  assertPlanInvariants(plan);
  assert.equal(plan.newCount, 1);
  assert.equal(plan.writableCount, 1);
  assert.equal(plan.items[0].source, one);
});

// ---------------------------------------------------------------------------
// 9. 设置页提示：无可恢复条目时说清楚原因
// ---------------------------------------------------------------------------

async function restoreStatus(sources, existing) {
  let opened = 0;
  const page = createPage('Settings', ['prepareRestoreConfirm', 'nothingToRestoreText'], {
    planRestoreBackup, loadAllAccounts: async () => existing
  }, {
    appLockLocked: false, closing: false, passwordSessionToken: 0, statusText: '', pendingRestored: sources,
    clearRestoreSession() {}, restoreDialog: { open: () => { opened++; } }
  });
  await page.prepareRestoreConfirm();
  return { text: page.statusText, opened, invalid: page.restoreInvalidCount };
}

test('全是无效条目时不能说“都已存在”；确认框拿到无效数量', async () => {
  const hotp = makeAccount({ id: 'h', type: 'hotp', counter: 1 }, SECRET_A);
  const ok = makeAccount({ id: 'ok' }, SECRET_B);

  const invalidOnly = await restoreStatus([hotp], []);
  assert.equal(invalidOnly.opened, 0);
  assert.doesNotMatch(invalidOnly.text, /已存在/);
  assert.match(invalidOnly.text, /1 个.*无法恢复/);

  const mixed = await restoreStatus([hotp, ok], [ok]);
  assert.match(mixed.text, /1 个.*已存在.*1 个.*无法恢复/);

  const duplicates = await restoreStatus([ok], [ok]);
  assert.equal(duplicates.text, '备份中的账号都已存在，无需恢复。');

  const partial = await restoreStatus([hotp, ok], []);
  assert.equal(partial.opened, 1);
  assert.equal(partial.invalid, 1);
});
