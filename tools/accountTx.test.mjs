// 账号更新事务（lib/accountTx.ts）故障注入测试。
// 覆盖事务四个步骤的失败/进程中断点，以及 recoverUpdateTx 的恢复与失败统计。
// 断言底线：无论断在哪里，恢复后原始 id 一定存在，值为完整旧值或完整新值，绝不出现账号彻底丢失。
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import {
  UPDATE_ALIAS_PREFIX,
  AccountOperationQueue,
  deleteAccountTx,
  isUpdateAlias,
  makeUpdateAlias,
  recoverUpdateTx,
  runUpdateTx,
  visibleAliases
} from '../app/entry/src/main/ets/lib/accountTx.ts';

/** 共享存储后端：模拟"进程重启后同一份 Asset Store 数据"。 */
function createBackend() {
  return { entries: new Map() };
}

function cloneValue(value) {
  return {
    record: { ...value.record },
    secret: new Uint8Array(value.secret)
  };
}

/**
 * 内存 TxStore：支持按 alias / 第 n 次调用注入失败，以及"进程被杀"（之后所有操作抛错）。
 * remove 不存在视为成功（与 storage.ets 适配器语义一致）。
 */
function createStore(backend) {
  const store = {
    backend,
    dead: false,
    addCount: 0,
    removeCount: 0,
    failAdd: null,
    failRemove: null,
    async add(alias, value) {
      if (store.dead) {
        throw new Error('store dead');
      }
      const index = ++store.addCount;
      const verdict = store.failAdd === null ? null : store.failAdd(alias, index);
      if (verdict === 'halt') {
        store.dead = true;
        throw new Error('模拟进程中断（add ' + alias + '）');
      }
      if (verdict === true) {
        throw new Error('注入 add 失败（' + alias + '）');
      }
      if (backend.entries.has(alias)) {
        throw new Error('alias 已存在（' + alias + '）');
      }
      backend.entries.set(alias, cloneValue(value));
    },
    async remove(alias) {
      if (store.dead) {
        throw new Error('store dead');
      }
      const index = ++store.removeCount;
      const verdict = store.failRemove === null ? null : store.failRemove(alias, index);
      if (verdict === 'halt') {
        store.dead = true;
        throw new Error('模拟进程中断（remove ' + alias + '）');
      }
      if (verdict === true) {
        throw new Error('注入 remove 失败（' + alias + '）');
      }
      backend.entries.delete(alias);
    },
    async listAliases() {
      if (store.dead) {
        throw new Error('store dead');
      }
      return [...backend.entries.keys()].sort();
    },
    async listTemp() {
      if (store.dead) {
        throw new Error('store dead');
      }
      const aliases = [...backend.entries.keys()].sort();
      const temps = [];
      for (const alias of aliases) {
        if (isUpdateAlias(alias)) {
          temps.push({ alias, value: backend.entries.get(alias) });
        }
      }
      return temps;
    }
  };
  return store;
}

const OLD_SECRET = Uint8Array.of(1, 2, 3, 4, 5, 6, 7, 8);
const NEW_SECRET = Uint8Array.of(9, 8, 7, 6, 5, 4, 3, 2, 1);

function makeRecord(overrides = {}) {
  return {
    id: 'a1',
    issuer: 'GitHub',
    account: 'alice',
    algorithm: 'SHA1',
    digits: 6,
    period: 30,
    type: 'totp',
    counter: 0,
    sortOrder: 1000,
    iconKey: '',
    createdAt: 1700000000000,
    ...overrides
  };
}

function makeStored(secret) {
  return { record: makeRecord(), secret: new Uint8Array(secret) };
}

function makeUpdatedValue() {
  return {
    record: makeRecord({ issuer: 'GitHub', account: 'alice@example.com', iconKey: 'github' }),
    secret: new Uint8Array(NEW_SECRET)
  };
}

async function seed() {
  const backend = createBackend();
  const store = createStore(backend);
  const oldValue = { record: makeRecord(), secret: new Uint8Array(OLD_SECRET) };
  await store.add('a1', oldValue);
  return { backend, store, oldValue };
}

/** 模拟进程重启：新 store 共享同一后端。 */
function restart(backend) {
  return createStore(backend);
}

function canonicalValue(backend, id) {
  return backend.entries.get(id);
}

function assertValueIs(backend, id, expected) {
  const actual = canonicalValue(backend, id);
  assert.ok(actual, '账号 ' + id + ' 必须存在');
  assert.deepEqual(actual.record, expected.record);
  assert.deepEqual(actual.secret, expected.secret);
}

function assertValueIsOldOrNew(backend, id, oldValue, newValue) {
  const actual = canonicalValue(backend, id);
  assert.ok(actual, '账号 ' + id + ' 必须存在（绝不能彻底丢失）');
  const matchesOld = JSON.stringify(actual.record) === JSON.stringify(oldValue.record) &&
    Buffer.from(actual.secret).equals(Buffer.from(oldValue.secret));
  const matchesNew = JSON.stringify(actual.record) === JSON.stringify(newValue.record) &&
    Buffer.from(actual.secret).equals(Buffer.from(newValue.secret));
  assert.ok(matchesOld || matchesNew, '账号 ' + id + ' 的值必须是完整旧值或完整新值');
}

test('事务工具函数：临时 alias 前缀 / 过滤 / 确定性', () => {
  const alias = makeUpdateAlias('a1', 'n1');
  assert.equal(alias, UPDATE_ALIAS_PREFIX + 'a1~n1');
  assert.equal(isUpdateAlias(alias), true);
  assert.equal(isUpdateAlias('a1'), false);
  assert.equal(isUpdateAlias(UPDATE_ALIAS_PREFIX), false);
  assert.equal(makeUpdateAlias('a1', 'n2') !== alias, true);
  assert.deepEqual(visibleAliases(['a1', alias, 'a2']), ['a1', 'a2']);
});

test('正常路径：更新后只剩一条正式账号，无临时别名', async () => {
  const { backend, store, oldValue } = await seed();
  const updated = makeUpdatedValue();
  await runUpdateTx(store, updated, 'n1');
  const aliases = await restart(backend).listAliases();
  assert.deepEqual(aliases, ['a1']);
  assertValueIs(backend, 'a1', updated);
  assert.notDeepEqual(canonicalValue(backend, 'a1').record, oldValue.record);
});

test('故障点①：写临时副本失败 → 抛错且原账号不动、无临时别名', async () => {
  const { backend, store, oldValue } = await seed();
  store.failAdd = (alias) => (isUpdateAlias(alias) ? true : null);
  await assert.rejects(runUpdateTx(store, makeUpdatedValue(), 'n1'), /注入 add 失败/);
  const after = restart(backend);
  assert.deepEqual(await after.listAliases(), ['a1']);
  assertValueIs(backend, 'a1', oldValue);
  const recovery = await recoverUpdateTx(after);
  assert.deepEqual(recovery, { recovered: 0, failed: 0 });
});

test('故障点①（进程中断）：临时副本未写入就崩溃，恢复后保留旧值', async () => {
  const { backend, store, oldValue } = await seed();
  store.failAdd = (alias) => (isUpdateAlias(alias) ? 'halt' : null);
  await assert.rejects(runUpdateTx(store, makeUpdatedValue(), 'n1'));
  const after = restart(backend);
  const recovery = await recoverUpdateTx(after);
  assert.equal(recovery.failed, 0);
  assertValueIs(backend, 'a1', oldValue);
  assert.deepEqual(await after.listAliases(), ['a1']);
});

test('故障点②：删除旧 alias 失败 → 清理临时副本后抛错，原账号仍为旧值', async () => {
  const { backend, store, oldValue } = await seed();
  store.failRemove = (alias) => (alias === 'a1' ? true : null);
  await assert.rejects(runUpdateTx(store, makeUpdatedValue(), 'n1'), /注入 remove 失败/);
  const after = restart(backend);
  assert.deepEqual(await after.listAliases(), ['a1']);
  assertValueIs(backend, 'a1', oldValue);
  const recovery = await recoverUpdateTx(after);
  assert.equal(recovery.recovered, 0);
});

test('故障点②（进程中断）：删旧 alias 前崩溃，恢复删除临时副本并保留旧值', async () => {
  const { backend, store, oldValue } = await seed();
  store.failRemove = (alias) => (alias === 'a1' ? 'halt' : null);
  await assert.rejects(runUpdateTx(store, makeUpdatedValue(), 'n1'));
  // 此时临时副本在、正式账号也在
  assert.ok([...backend.entries.keys()].some((alias) => isUpdateAlias(alias)));
  const after = restart(backend);
  const recovery = await recoverUpdateTx(after);
  assert.equal(recovery.recovered, 1);
  assert.equal(recovery.failed, 0);
  assertValueIs(backend, 'a1', oldValue);
  assert.deepEqual(await after.listAliases(), ['a1']);
});

test('故障点③：删旧后写正式 alias 中断，恢复用临时副本写回新值', async () => {
  const { backend, store } = await seed();
  const updated = makeUpdatedValue();
  store.failAdd = (alias) => (alias === 'a1' ? 'halt' : null);
  await assert.rejects(runUpdateTx(store, updated, 'n1'));
  // 旧 alias 已删除、正式 alias 缺失，只有临时副本
  assert.equal(backend.entries.has('a1'), false);
  const after = restart(backend);
  const recovery = await recoverUpdateTx(after);
  assert.equal(recovery.recovered, 1);
  assert.equal(recovery.failed, 0);
  assertValueIs(backend, 'a1', updated);
  assert.deepEqual(await after.listAliases(), ['a1']);
});

test('故障点③：正式写入两次都失败 → 抛错并保留临时副本，恢复后新值不丢', async () => {
  const { backend, store } = await seed();
  const updated = makeUpdatedValue();
  store.failAdd = (alias) => (alias === 'a1' ? true : null);
  await assert.rejects(runUpdateTx(store, updated, 'n1'), /注入 add 失败/);
  assert.equal(backend.entries.has('a1'), false);
  const after = restart(backend);
  const recovery = await recoverUpdateTx(after);
  assert.equal(recovery.recovered, 1);
  assert.equal(recovery.failed, 0);
  assertValueIs(backend, 'a1', updated);
});

test('故障点③：第一次写正式 alias 失败、重试成功 → 不抛错且数据完整', async () => {
  const { backend, store } = await seed();
  const updated = makeUpdatedValue();
  let canonicalAttempts = 0;
  store.failAdd = (alias) => {
    if (alias !== 'a1') {
      return null;
    }
    canonicalAttempts++;
    return canonicalAttempts === 1 ? true : null;
  };
  await runUpdateTx(store, updated, 'n1');
  assert.equal(canonicalAttempts, 2);
  assertValueIs(backend, 'a1', updated);
  assert.deepEqual(await restart(backend).listAliases(), ['a1']);
});

test('故障点④：清理临时副本失败 → 不抛错，恢复后只删残留临时副本', async () => {
  const { backend, store } = await seed();
  const updated = makeUpdatedValue();
  const tempAlias = makeUpdateAlias('a1', 'n1');
  store.failRemove = (alias) => (alias === tempAlias ? true : null);
  await runUpdateTx(store, updated, 'n1');
  // 正式数据已就绪，临时副本残留
  assertValueIs(backend, 'a1', updated);
  assert.ok(backend.entries.has(tempAlias));
  const after = restart(backend);
  const before = await after.listTemp();
  assert.equal(before.length, 1);
  const recovery = await recoverUpdateTx(after);
  assert.equal(recovery.recovered, 1);
  assert.equal(recovery.failed, 0);
  assert.deepEqual(await after.listAliases(), ['a1']);
  assertValueIs(backend, 'a1', updated);
});

test('崩溃后任意时刻恢复：原 id 存在且值为完整旧值或完整新值（覆盖全部故障点）', async () => {
  const faultPoints = ['add-temp', 'remove-old', 'add-canonical', 'remove-temp'];
  for (const point of faultPoints) {
    const { backend, store, oldValue } = await seed();
    const updated = makeUpdatedValue();
    const tempAlias = makeUpdateAlias('a1', 'n1');
    if (point === 'add-temp') {
      store.failAdd = (alias) => (alias === tempAlias ? 'halt' : null);
    } else if (point === 'remove-old') {
      store.failRemove = (alias) => (alias === 'a1' ? 'halt' : null);
    } else if (point === 'add-canonical') {
      store.failAdd = (alias) => (alias === 'a1' ? 'halt' : null);
    } else {
      store.failRemove = (alias) => (alias === tempAlias ? 'halt' : null);
    }
    if (point === 'remove-temp') {
      // 第 ④ 步失败被事务吞掉（正式数据已就绪），不抛错但会残留临时副本
      await runUpdateTx(store, updated, 'n1');
    } else {
      await assert.rejects(runUpdateTx(store, updated, 'n1'));
    }
    const after = restart(backend);
    await recoverUpdateTx(after);
    assertValueIsOldOrNew(backend, 'a1', oldValue, updated);
    assert.deepEqual(await after.listAliases(), ['a1'], '故障点 ' + point + ' 恢复后不应残留临时别名');
  }
});

test('恢复流程：单个条目失败不中断，后续条目继续恢复，失败项下次重试', async () => {
  const { backend } = await seed();
  // 手工制造两个中断事务：a1 停在删旧后、a2 停在删旧后
  const v1 = { record: makeRecord({ id: 'a1', account: 'alice-new' }), secret: new Uint8Array(NEW_SECRET) };
  const v2 = { record: makeRecord({ id: 'a2', account: 'bob' }), secret: new Uint8Array([7, 7, 7]) };
  const broken = createStore(backend);
  await broken.add(makeUpdateAlias('a1', 'n1'), v1);
  await broken.remove('a1');
  await broken.add(makeUpdateAlias('a2', 'n2'), v2);
  await broken.add('a2', { record: makeRecord({ id: 'a2' }), secret: Uint8Array.of(6) });
  // a2 的正式 alias 存在 → 恢复时只删临时副本；a1 恢复时注入一次失败
  let failedOnce = false;
  const after = restart(backend);
  after.failAdd = (alias) => {
    if (alias === 'a1' && !failedOnce) {
      failedOnce = true;
      return true;
    }
    return null;
  };
  const first = await recoverUpdateTx(after);
  assert.equal(first.failed, 1);
  assert.equal(first.recovered, 1);
  assert.equal(backend.entries.has('a1'), false);
  assertValueIs(backend, 'a2', { record: makeRecord({ id: 'a2' }), secret: Uint8Array.of(6) });

  const retry = await recoverUpdateTx(restart(backend));
  assert.deepEqual(retry, { recovered: 1, failed: 0 });
  assertValueIs(backend, 'a1', v1);
  assert.equal((await restart(backend).listTemp()).length, 0);
});

test('恢复流程：listTemp/listAliases 读取失败也不抛，返回 failed 统计', async () => {
  const { backend } = await seed();
  const store = restart(backend);
  store.listTemp = async () => {
    throw new Error('读取失败');
  };
  const summary = await recoverUpdateTx(store);
  assert.deepEqual(summary, { recovered: 0, failed: 1 });
});

test('删除账号：残留的临时副本一并清除，之后恢复流程不会让账号复活', async () => {
  const backend = createBackend();
  const store = createStore(backend);
  await store.add('a1', makeStored(OLD_SECRET));
  await store.add(makeUpdateAlias('a1', 'n1'), makeStored(OLD_SECRET));
  await store.add(makeUpdateAlias('a1', 'n2'), makeStored(NEW_SECRET));
  await deleteAccountTx(store, 'a1');
  assert.deepEqual([...backend.entries.keys()], []);
  await recoverUpdateTx(createStore(backend));
  assert.deepEqual([...backend.entries.keys()], []);
});

test('删除账号：只清自己的副本，不误伤 id 前缀相同的其他账号', async () => {
  const backend = createBackend();
  const store = createStore(backend);
  const others = ['a10', makeUpdateAlias('a10', 'n1'), makeUpdateAlias('a1~x', 'n1')];
  for (const alias of ['a1', ...others]) {
    await store.add(alias, makeStored(OLD_SECRET));
  }
  await deleteAccountTx(store, 'a1');
  assert.deepEqual([...backend.entries.keys()].sort(), [...others].sort());
});

test('删除账号：副本清不掉就报错并保留正式账号，不能让用户以为已删除', async () => {
  const backend = createBackend();
  const store = createStore(backend);
  await store.add('a1', makeStored(OLD_SECRET));
  await store.add(makeUpdateAlias('a1', 'n1'), makeStored(OLD_SECRET));
  store.failRemove = (alias) => isUpdateAlias(alias);
  await assert.rejects(deleteAccountTx(store, 'a1'));
  assert.ok(backend.entries.has('a1'));
});

test('恢复流程：同一账号有多个副本且正式条目缺失时，取最新一次的值', async () => {
  const backend = createBackend();
  const store = createStore(backend);
  // nonce 以 base36 毫秒时间戳开头，字典序即时间序。
  await store.add(makeUpdateAlias('a1', (1700000000000).toString(36) + '-z-1'), makeStored(OLD_SECRET));
  await store.add(makeUpdateAlias('a1', (1700000005000).toString(36) + '-a-2'), makeStored(NEW_SECRET));
  const summary = await recoverUpdateTx(store);
  assert.deepEqual([...backend.entries.keys()], ['a1']);
  assert.deepEqual([...backend.entries.get('a1').secret], [...NEW_SECRET]);
  assert.equal(summary.failed, 0);
});

test('恢复流程：最新副本写回失败时不退回旧副本，留待下次重试', async () => {
  const backend = createBackend();
  const store = createStore(backend);
  const older = makeUpdateAlias('a1', (1700000000000).toString(36) + '-z-1');
  const newer = makeUpdateAlias('a1', (1700000005000).toString(36) + '-a-2');
  await store.add(older, makeStored(OLD_SECRET));
  await store.add(newer, makeStored(NEW_SECRET));
  const base = store.addCount;
  store.failAdd = (alias, index) => alias === 'a1' && index === base + 1;
  const first = await recoverUpdateTx(store);
  assert.ok(first.failed > 0);
  assert.equal(backend.entries.has('a1'), false);
  assert.ok(backend.entries.has(newer));
  await recoverUpdateTx(createStore(backend));
  assert.deepEqual([...backend.entries.keys()], ['a1']);
  assert.deepEqual([...backend.entries.get('a1').secret], [...NEW_SECRET]);
});

test('存储层的删除走事务清理，并先等中断更新恢复完成', () => {
  const storage = readFileSync(new URL('../app/entry/src/main/ets/lib/storage.ets', import.meta.url), 'utf8');
  const body = storage.slice(storage.indexOf('export async function deleteAccount('));
  const method = body.slice(0, body.indexOf('\n}'));
  assert.match(method, /await ensureUpdateRecovery\(\);[\s\S]*await deleteAccountTx/);
});


test('串行事务：更新未完成时删除不得插入旧 alias 清理；失败不能卡死后续操作', async () => {
  const queue = new AccountOperationQueue();
  const order = [];
  let release;
  const updating = queue.run(async () => {
    order.push('update:start');
    await new Promise(resolve => { release = resolve; });
    order.push('update:end');
    throw new Error('simulated partial update');
  });
  const deleting = queue.run(async () => { order.push('delete'); });
  const reading = queue.run(async () => { order.push('read'); });
  await Promise.resolve();
  assert.deepEqual(order, ['update:start']);
  release();
  await assert.rejects(updating);
  await Promise.all([deleting, reading]);
  assert.deepEqual(order, ['update:start', 'update:end', 'delete', 'read']);
});
