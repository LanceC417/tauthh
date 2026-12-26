/**
 * 账号更新事务：用临时 alias 先落新值，再替换正式 alias，
 * 消除"先删后写"之间进程被杀导致账号彻底丢失的窗口。
 *
 * 设计约束：
 * 1. 纯 TypeScript：不 import 任何 HarmonyOS Kit，也不 import 其它相对模块，
 *    因此 Node 可以直接加载本文件做单元测试（工具函数一律确定性、不随机）。
 * 2. 事务步骤（runUpdateTx）：
 *    ① add(tempAlias, updated)
 *    ② remove(旧 id alias)
 *    ③ add(record.id, updated)
 *    ④ remove(tempAlias)
 *    失败语义：
 *    ① 失败：正式账号完全没动，直接抛错；
 *    ② 失败：删掉临时副本后抛错，正式账号仍未动；
 *    ③ 失败：重试一次，仍失败则保留临时副本并抛错；加载层会过滤临时 alias，
 *       下次 loadAllAccounts 前的 recoverUpdateTx 用临时副本恢复；
 *    ④ 失败：正式数据已就绪，只记录不抛错（下次加载时再清理）。
 * 3. 崩溃恢复（recoverUpdateTx）：对每个临时 alias，
 *    - 正式 alias 已存在 → 只删临时副本；
 *    - 正式 alias 不存在 → 用最新的临时副本写回正式 alias，再删临时副本；
 *    单项失败不中断，计入 failed，下次加载继续尝试。
 * 4. 删除（deleteAccountTx）：连同该账号的全部临时副本一起删，避免恢复流程让它重新出现。
 */

/** 事务层使用的账号元数据（字段与 totp.ts 的 AccountRecord 一一对应）。 */
export interface TxAccountRecord {
  id: string;
  issuer: string;
  account: string;
  algorithm: string;
  digits: number;
  period: number;
  type: string;
  counter: number;
  sortOrder: number;
  iconKey: string;
  createdAt: number;
}

/** 事务层读写的最小存储单元：元数据 + 原始 secret。 */
export interface TxStoredAccount {
  record: TxAccountRecord;
  secret: Uint8Array;
}

/** 一个临时 alias 条目（listTemp 的返回元素）。 */
export interface TxTempEntry<T extends TxStoredAccount> {
  alias: string;
  value: T;
}

/** 事务临时 alias 前缀；正式 alias 就是 record.id。 */
export const UPDATE_ALIAS_PREFIX: string = '~upd~';

const UPDATE_ALIAS_SEPARATOR: string = '~';

/** 存储适配器接口：Asset Store 由 storage.ets 适配，测试用内存实现。 */
export interface TxStore<T extends TxStoredAccount> {
  /** 写入 alias -> (元数据 + secret)；alias 已存在时实现应抛错。 */
  add(alias: string, value: T): Promise<void>;
  /** 删除 alias；alias 不存在视为成功。 */
  remove(alias: string): Promise<void>;
  /** 列出全部 alias（包含临时 alias）。 */
  listAliases(): Promise<string[]>;
  /** 列出全部临时 alias 对应的值（只读，按 alias 排序保证确定性）。 */
  listTemp(): Promise<Array<TxTempEntry<T>>>;
}

/** 恢复结果统计。 */
export interface UpdateRecoverySummary {
  /** 已清理/已恢复的临时条目数。 */
  recovered: number;
  /** 本轮恢复失败的临时条目数（下次加载再试）。 */
  failed: number;
}

/** 生成临时 alias；nonce 由调用方提供，保证同一条记录多次更新不互相覆盖。 */
export function makeUpdateAlias(recordId: string, nonce: string): string {
  return UPDATE_ALIAS_PREFIX + recordId + UPDATE_ALIAS_SEPARATOR + nonce;
}

/** 判断 alias 是否是事务临时 alias。 */
export function isUpdateAlias(alias: string): boolean {
  return alias.length > UPDATE_ALIAS_PREFIX.length && alias.indexOf(UPDATE_ALIAS_PREFIX) === 0;
}

/** 过滤掉临时 alias，只保留对用户可见的正式 alias。 */
export function visibleAliases(aliases: string[]): string[] {
  const visible: string[] = [];
  for (let i = 0; i < aliases.length; i++) {
    if (!isUpdateAlias(aliases[i])) {
      visible.push(aliases[i]);
    }
  }
  return visible;
}

/**
 * 更新一条账号：先写临时副本 → 删旧 alias → 写正式 alias → 删临时副本。
 * 任何一步失败都不会让旧数据彻底消失（最坏情况是数据留在临时 alias 里，恢复流程会补回）。
 */
export async function runUpdateTx<T extends TxStoredAccount>(store: TxStore<T>, updated: T,
  nonce: string): Promise<void> {
  const recordId: string = updated.record.id;
  const tempAlias: string = makeUpdateAlias(recordId, nonce);

  // ① 先落临时副本。失败则正式账号完全没动，直接把错误抛给调用方。
  await store.add(tempAlias, updated);

  // ② 删除旧 alias。失败时尽量清掉临时副本后抛错；正式账号仍在。
  try {
    await store.remove(recordId);
  } catch (err) {
    try {
      await store.remove(tempAlias);
    } catch (cleanupErr) {
      // 临时副本没清掉也不影响正确性：加载层会过滤它，下次加载的恢复流程会处理。
    }
    throw err as Error;
  }

  // ③ 写正式 alias。第一次失败重试一次；两次都失败则保留临时副本并抛错，
  //    下次 loadAllAccounts 之前会从临时副本恢复，账号不会丢。
  try {
    await store.add(recordId, updated);
  } catch (firstErr) {
    await store.add(recordId, updated);
  }

  // ④ 清理临时副本。此时正式数据已就绪，失败只记录不抛错。
  try {
    await store.remove(tempAlias);
  } catch (cleanupErr) {
    // 只记录：正式数据完整，下次加载时 recoverUpdateTx 会再清理。
    console.warn('[accountTx] 清理临时账号副本失败，稍后恢复流程会再清理: '
      + makeUpdateAlias(recordId, nonce));
  }
}

/**
 * 恢复中断的更新事务：优先保留正式 alias，缺失时用临时副本补回。
 * 返回 { recovered, failed }；单项失败不中断其它条目。
 */
export async function recoverUpdateTx<T extends TxStoredAccount>(store: TxStore<T>,
  ): Promise<UpdateRecoverySummary> {
  const summary: UpdateRecoverySummary = { recovered: 0, failed: 0 };
  let temps: Array<TxTempEntry<T>>;
  try {
    temps = await store.listTemp();
  } catch (err) {
    summary.failed = summary.failed + 1;
    return summary;
  }
  if (temps.length === 0) {
    return summary;
  }
  // 按 alias 倒序：nonce 以 base36 毫秒时间戳开头，同一账号有多个副本时最新的排在前面。
  temps.sort((left: TxTempEntry<T>, right: TxTempEntry<T>): number => {
    if (left.alias < right.alias) {
      return 1;
    }
    if (left.alias > right.alias) {
      return -1;
    }
    return 0;
  });
  const aliases: string[] = await store.listAliases();
  const known: string[] = [];
  for (let i = 0; i < aliases.length; i++) {
    known.push(aliases[i]);
  }
  // 最新副本没能写回的账号：本轮不能用更旧的副本顶替，否则用户的最后一次修改会被悄悄还原。
  const unresolved: string[] = [];
  for (let i = 0; i < temps.length; i++) {
    const temp = temps[i];
    const targetId: string = temp.value.record.id;
    if (unresolved.indexOf(targetId) >= 0) {
      summary.failed = summary.failed + 1;
      continue;
    }
    try {
      if (known.indexOf(targetId) >= 0) {
        // 正式 alias 已存在（事务已走到 ③），临时副本只是残留。
        await store.remove(temp.alias);
        summary.recovered = summary.recovered + 1;
      } else {
        // 正式 alias 缺失（事务停在 ②/③），用临时副本补回。
        await store.add(targetId, temp.value);
        known.push(targetId);
        summary.recovered = summary.recovered + 1;
        try {
          await store.remove(temp.alias);
        } catch (cleanupErr) {
          // 正式数据已恢复；临时副本清不掉下次加载再删。
        }
      }
    } catch (err) {
      if (known.indexOf(targetId) < 0) {
        unresolved.push(targetId);
      }
      summary.failed = summary.failed + 1;
    }
  }
  return summary;
}

/** alias 是否为指定账号的临时副本；nonce 不含分隔符，避免误伤 id 前缀相同的其他账号。 */
function isUpdateAliasOf(alias: string, recordId: string): boolean {
  const prefix: string = UPDATE_ALIAS_PREFIX + recordId + UPDATE_ALIAS_SEPARATOR;
  return alias.indexOf(prefix) === 0 && alias.indexOf(UPDATE_ALIAS_SEPARATOR, prefix.length) < 0;
}

/**
 * 删除一条账号：先清掉它的全部临时副本，再删正式 alias。
 * 只删正式 alias 会让 recoverUpdateTx 把残留副本当成中断事务补回，已删除的账号就会重新出现。
 * 任何一步失败都抛错，且正式 alias 最后才删：失败时账号仍可见，用户能重试。
 */
export async function deleteAccountTx<T extends TxStoredAccount>(store: TxStore<T>, recordId: string): Promise<void> {
  const aliases: string[] = await store.listAliases();
  for (let i = 0; i < aliases.length; i++) {
    if (isUpdateAliasOf(aliases[i], recordId)) {
      await store.remove(aliases[i]);
    }
  }
  await store.remove(recordId);
}

/** 读写和恢复共享同一个串行队列，避免删除与更新临时副本交错导致已删账号复活。 */
export class AccountOperationQueue {
  private tail: Promise<void> = Promise.resolve();

  run<T>(action: () => Promise<T>): Promise<T> {
    const next: Promise<T> = this.tail.then(action);
    // 单项失败不能让后续事务卡死。
    this.tail = next.then((): void => {}, (): void => {});
    return next;
  }
}
