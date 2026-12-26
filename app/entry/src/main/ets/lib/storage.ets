/**
 * 账号存储层：Asset Store Kit 保存种子（安全环境 AES-256-GCM），
 * 元数据以二进制存在 DATA_LABEL_CRITICAL_1 属性中。
 *
 * 查询策略：列表先只取属性（RETURN_TYPE=ATTRIBUTES），再按 alias 逐条取
 * SECRET（RETURN_TYPE=ALL），避免"一次查询所有密钥"带来的兼容性与安全风险。
 * 注意：Asset Store 的 Value 只支持 boolean | number | Uint8Array，
 * 因此 ALIAS / 元数据都要转成 Uint8Array。
 *
 * 空库时 asset.query 会报 24000002（asset not found），这里统一按"空列表"处理，
 * 避免首启空库时把英文错误直接显示到首页。
 *
 * 更新事务（v0.5.6 起）：asset.update 不支持 DATA_LABEL_CRITICAL_1，旧实现是
 * "读出 → 删除 → 重新写入"，进程在删除后被杀会丢账号。现在 updateAccount 走
 * lib/accountTx.ts 的 runUpdateTx：先把新值写到临时 alias（~upd~...），再删旧
 * alias、写正式 alias、删临时 alias。任何一步失败/中断，账号要么是旧值、要么
 * 是新值，临时副本由 loadAllAccounts 之前的 recoverUpdateTx 补回/清理。
 * 临时 alias 对用户完全不可见（loadAllAccounts / countAccounts 过滤）。
 */
import { t } from './localeText';
import { asset } from '@kit.AssetStoreKit';
import { AppLockGate } from './appLockGate';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AccountRecord,
  StoredAccount,
  encodeMetadata,
  decodeMetadata,
  utf8Encode,
  utf8Decode
} from '../lib/totp';
import {
  AccountOperationQueue,
  TxAccountRecord,
  TxStore,
  TxStoredAccount,
  TxTempEntry,
  deleteAccountTx,
  isUpdateAlias,
  recoverUpdateTx,
  runUpdateTx
} from './accountTx';

const TAG: string = 'tauthh';

const ERROR_ASSET_NOT_FOUND: number = 24000002;

/** 恢复中断更新的单飞 Promise；失败时置空，下一次读取再重试。 */
let updateRecoveryTask: Promise<void> | null = null;

/** 更新事务 nonce 的进程内序号，和毫秒时间戳、随机数一起避免同一记录多次更新撞名。 */
let updateNonceSeed: number = 0;
const accountQueue: AccountOperationQueue = new AccountOperationQueue();

// 用户发起的写入若排队期间锁屏，必须重新操作，不能在新的解锁会话执行旧动作。
function requireWriteGeneration(generation: number): void {
  if (generation < 0 || AppLockGate.get().unlockedGeneration() !== generation) {
    throw new Error(t('应用已锁定，请重新操作'));
  }
}


function isAssetNotFound(err: BusinessError): boolean {
  return err.code === ERROR_ASSET_NOT_FOUND;
}

/** 包装 asset.query：空库的 24000002 统一当空数组，其他错误继续抛。 */
async function safeQuery(query: asset.AssetMap): Promise<Array<asset.AssetMap>> {
  try {
    return await asset.query(query);
  } catch (err) {
    if (isAssetNotFound(err as BusinessError)) {
      return [];
    }
    throw err as Error;
  }
}

/** 按 alias 单独取种子；列表页不会一次性把所有密钥读出来。 */
async function querySecret(alias: string): Promise<Uint8Array | null> {
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.ALIAS, utf8Encode(alias));
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
  const result: Array<asset.AssetMap> = await safeQuery(query);
  if (result.length === 0) {
    return null;
  }
  const rawSecret = result[0].get(asset.Tag.SECRET);
  if (!(rawSecret instanceof Uint8Array)) {
    return null;
  }
  return rawSecret;
}

/** 读取属性查询结果里的 ALIAS（事务层需要它区分正式/临时条目）。 */
function readAlias(item: asset.AssetMap): string {
  const rawAlias = item.get(asset.Tag.ALIAS);
  if (!(rawAlias instanceof Uint8Array)) {
    return '';
  }
  return utf8Decode(rawAlias);
}

/** 按 alias 删除；不存在视为成功。 */
async function removeByAlias(alias: string): Promise<void> {
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.ALIAS, utf8Encode(alias));
  try {
    await asset.remove(query);
  } catch (err) {
    if (isAssetNotFound(err as BusinessError)) {
      return;
    }
    throw err as Error;
  }
}

/** AccountRecord → 事务层元数据（字段逐一拷贝，ArkTS 不支持对象展开）。 */
function toTxRecord(record: AccountRecord): TxAccountRecord {
  const converted: TxAccountRecord = {
    id: record.id,
    issuer: record.issuer,
    account: record.account,
    algorithm: record.algorithm,
    digits: record.digits,
    period: record.period,
    type: record.type,
    counter: record.counter,
    sortOrder: record.sortOrder,
    iconKey: record.iconKey,
    createdAt: record.createdAt
  };
  return converted;
}

/** 事务层元数据 → AccountRecord。 */
function toAccountRecord(record: TxAccountRecord): AccountRecord {
  const converted: AccountRecord = {
    id: record.id,
    issuer: record.issuer,
    account: record.account,
    algorithm: record.algorithm,
    digits: record.digits,
    period: record.period,
    type: record.type,
    counter: record.counter,
    sortOrder: record.sortOrder,
    iconKey: record.iconKey,
    createdAt: record.createdAt
  };
  return converted;
}

function toTxStoredAccount(stored: StoredAccount): TxStoredAccount {
  const converted: TxStoredAccount = {
    record: toTxRecord(stored.record),
    secret: stored.secret
  };
  return converted;
}

/** 按 alias 读取完整 StoredAccount（元数据 + 种子），更新前取旧 secret 用。 */
async function queryStoredAccount(alias: string): Promise<StoredAccount | null> {
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.ALIAS, utf8Encode(alias));
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
  const result: Array<asset.AssetMap> = await safeQuery(query);
  if (result.length === 0) {
    return null;
  }
  const rawMeta = result[0].get(asset.Tag.DATA_LABEL_CRITICAL_1);
  const rawSecret = result[0].get(asset.Tag.SECRET);
  if (!(rawMeta instanceof Uint8Array) || !(rawSecret instanceof Uint8Array)) {
    return null;
  }
  const record: AccountRecord = decodeMetadata(rawMeta);
  const stored: StoredAccount = {
    record: record,
    secret: rawSecret
  };
  return stored;
}

/**
 * Asset Store 的事务适配器：alias=record.id（正式）/ ~upd~...（临时），
 * 与旧存储格式保持一致（同一套 ALIAS / SECRET / DATA_LABEL_CRITICAL_1）。
 */
class AssetTxStore implements TxStore<TxStoredAccount> {
  async add(alias: string, value: TxStoredAccount): Promise<void> {
    const attrs: asset.AssetMap = new Map();
    attrs.set(asset.Tag.ALIAS, utf8Encode(alias));
    attrs.set(asset.Tag.SECRET, value.secret);
    attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    attrs.set(asset.Tag.DATA_LABEL_CRITICAL_1, encodeMetadata(toAccountRecord(value.record)));
    try {
      await asset.add(attrs);
    } catch (error) {
      // 原始错误交给事务层，保留错误码和回滚行为。
      throw error as Error;
    }
  }

  async remove(alias: string): Promise<void> {
    await removeByAlias(alias);
  }

  async listAliases(): Promise<string[]> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ATTRIBUTES);
    const result: Array<asset.AssetMap> = await safeQuery(query);
    const aliases: string[] = [];
    for (let i = 0; i < result.length; i++) {
      const alias: string = readAlias(result[i]);
      if (alias.length > 0) {
        aliases.push(alias);
      }
    }
    if (result.length > 0 && aliases.length === 0) {
      // 属性查询没返回 ALIAS 时无法识别事务临时副本；只告警，不影响正常读写。
      hilog.warn(0x0000, TAG, 'asset attribute query returned no ALIAS; update recovery unavailable');
    }
    return aliases;
  }

  async listTemp(): Promise<Array<TxTempEntry<TxStoredAccount>>> {
    const aliases: string[] = await this.listAliases();
    const temps: Array<TxTempEntry<TxStoredAccount>> = [];
    for (let i = 0; i < aliases.length; i++) {
      const alias: string = aliases[i];
      if (!isUpdateAlias(alias)) {
        continue;
      }
      const stored: StoredAccount | null = await queryStoredAccount(alias);
      if (stored === null) {
        continue;
      }
      const entry: TxTempEntry<TxStoredAccount> = {
        alias: alias,
        value: toTxStoredAccount(stored)
      };
      temps.push(entry);
    }
    return temps;
  }
}

/** 恢复一次中断的更新事务；失败只打日志，不抛给页面。 */
async function runUpdateRecoveryOnce(): Promise<void> {
  try {
    const summary = await recoverUpdateTx<TxStoredAccount>(new AssetTxStore());
    if (summary.failed > 0) {
      // 有临时副本没恢复成功：清掉单飞标记，下一次读取/更新再试，避免账号一直不可见。
      updateRecoveryTask = null;
      hilog.warn(0x0000, TAG, 'account update recovery incomplete: recovered=%{public}d failed=%{public}d',
        summary.recovered, summary.failed);
    } else if (summary.recovered > 0) {
      hilog.info(0x0000, TAG, 'account update recovery done: recovered=%{public}d', summary.recovered);
    }
  } catch (err) {
    // 恢复失败不能阻塞读取；置空单飞 Promise，下一次 loadAllAccounts 再试。
    updateRecoveryTask = null;
    hilog.error(0x0000, TAG, 'account update recovery failed: %{public}s', (err as Error).message);
  }
}

/** 单飞：同一次启动里只跑一次恢复，除非上一次失败。 */
function ensureUpdateRecovery(): Promise<void> {
  if (updateRecoveryTask === null) {
    updateRecoveryTask = runUpdateRecoveryOnce();
  }
  return updateRecoveryTask;
}

/** 生成一次更新事务的 nonce（调用方传入，accountTx 本身保持确定性）。 */
function nextUpdateNonce(): string {
  updateNonceSeed = updateNonceSeed + 1;
  return Date.now().toString(36) + '-' + Math.floor(Math.random() * 100000000).toString(36)
    + '-' + updateNonceSeed.toString(36);
}

/**
 * 读取全部账号：先补完中断的更新事务，再只取属性中的元数据，按 id 逐条取种子。
 * 临时 alias（事务副本）对用户不可见。单条元数据损坏/种子缺失会跳过，不阻塞其他账号。
 * 最后按 sortOrder 排序。
 */
export async function loadAllAccounts(): Promise<StoredAccount[]> {
  return accountQueue.run<StoredAccount[]>(async (): Promise<StoredAccount[]> => {
    await ensureUpdateRecovery();
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ATTRIBUTES);
    const result: Array<asset.AssetMap> = await safeQuery(query);
    const accounts: StoredAccount[] = [];
    for (let i = 0; i < result.length; i++) {
      const item: asset.AssetMap = result[i];
      const alias: string = readAlias(item);
      if (alias.length > 0 && isUpdateAlias(alias)) {
        // 事务临时副本：只由恢复流程处理，绝不能出现在账号列表里。
        continue;
      }
      const rawMeta = item.get(asset.Tag.DATA_LABEL_CRITICAL_1);
      if (!(rawMeta instanceof Uint8Array)) {
        continue;
      }
      let record: AccountRecord;
      try {
        record = decodeMetadata(rawMeta);
      } catch (err) {
        // 单条元数据损坏时跳过，不影响其它账号
        continue;
      }
      const secret: Uint8Array | null = await querySecret(record.id);
      if (secret === null) {
        continue;
      }
      const stored: StoredAccount = {
        record: record,
        secret: secret
      };
      accounts.push(stored);
    }
    accounts.sort((left: StoredAccount, right: StoredAccount): number => {
      return left.record.sortOrder - right.record.sortOrder;
    });
    return accounts;
  });
}

/** 新增账号：种子 + 元数据一起写入 Asset Store。 */
export async function addAccount(account: StoredAccount): Promise<void> {
  const generation: number = AppLockGate.get().unlockedGeneration();
  return accountQueue.run<void>(async (): Promise<void> => {
    requireWriteGeneration(generation);
    const attrs: asset.AssetMap = new Map();
    attrs.set(asset.Tag.ALIAS, utf8Encode(account.record.id));
    attrs.set(asset.Tag.SECRET, account.secret);
    attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    attrs.set(asset.Tag.DATA_LABEL_CRITICAL_1, encodeMetadata(account.record));
    try {
      await asset.add(attrs);
    } catch (err) {
      throw err as Error;
    }
  });
}

/**
 * 删除单个账号及其更新事务残留的临时副本；不存在时视为成功。
 * 先等恢复流程跑完，避免它在删除之后又把临时副本写回正式条目。
 */
export async function deleteAccount(id: string): Promise<void> {
  const generation: number = AppLockGate.get().unlockedGeneration();
  return accountQueue.run<void>(async (): Promise<void> => {
    requireWriteGeneration(generation);
    await ensureUpdateRecovery();
    requireWriteGeneration(generation);
    await deleteAccountTx<TxStoredAccount>(new AssetTxStore(), id);
  });
}

/**
 * 更新账号元数据（站点名/账号名等）。
 * 改用临时 alias 事务（runUpdateTx）：保留旧 seed，任何一步失败都不会丢账号，
 * 中断残留由 loadAllAccounts 前的 recoverUpdateTx 处理。
 */
export async function updateAccount(record: AccountRecord): Promise<void> {
  const generation: number = AppLockGate.get().unlockedGeneration();
  return accountQueue.run<void>(async (): Promise<void> => {
    requireWriteGeneration(generation);
    await ensureUpdateRecovery();
    let old: StoredAccount | null = await queryStoredAccount(record.id);
    if (old === null) {
      // 上一次事务中断且恢复失败时，正式 alias 可能暂时缺失：再恢复一次再读。
      await runUpdateRecoveryOnce();
      old = await queryStoredAccount(record.id);
    }
    if (old === null) {
      throw new Error(t('账号不存在，请重新打开'));
    }
    const updated: StoredAccount = {
      record: record,
      secret: old.secret
    };
    const store: TxStore<TxStoredAccount> = new AssetTxStore();
    try {
      requireWriteGeneration(generation);
      await runUpdateTx<TxStoredAccount>(store, toTxStoredAccount(updated), nextUpdateNonce());
    } catch (err) {
      // 事务失败会留下临时副本：清掉单飞标记，让下一次读取先恢复它。
      updateRecoveryTask = null;
      throw err as Error;
    }
  });
}

/** 统计账号数量（只查属性，不读种子；事务临时副本不计入）。 */
export async function countAccounts(): Promise<number> {
  return accountQueue.run<number>(async (): Promise<number> => {
    await ensureUpdateRecovery();
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ATTRIBUTES);
    const result: Array<asset.AssetMap> = await safeQuery(query);
    let count: number = 0;
    for (let i = 0; i < result.length; i++) {
      const alias: string = readAlias(result[i]);
      if (alias.length > 0 && isUpdateAlias(alias)) {
        continue;
      }
      count = count + 1;
    }
    return count;
  });
}
