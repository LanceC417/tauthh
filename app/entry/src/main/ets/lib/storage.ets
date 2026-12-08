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
 */
import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  AccountRecord,
  StoredAccount,
  encodeMetadata,
  decodeMetadata,
  utf8Encode
} from '../lib/totp';

const ERROR_ASSET_NOT_FOUND: number = 24000002;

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

/**
 * 读取全部账号：先只取属性中的元数据，再按 id 逐条取种子。
 * 单条元数据损坏/种子缺失会跳过，不阻塞其他账号。最后按 sortOrder 排序。
 */
export async function loadAllAccounts(): Promise<StoredAccount[]> {
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ATTRIBUTES);
  const result: Array<asset.AssetMap> = await safeQuery(query);
  const accounts: StoredAccount[] = [];
  for (let i = 0; i < result.length; i++) {
    const item: asset.AssetMap = result[i];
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
}

/** 新增账号：种子 + 元数据一起写入 Asset Store。 */
export async function addAccount(account: StoredAccount): Promise<void> {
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
}

/** 删除单个账号；不存在时视为成功。 */
export async function deleteAccount(id: string): Promise<void> {
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.ALIAS, utf8Encode(id));
  try {
    await asset.remove(query);
  } catch (err) {
    if (isAssetNotFound(err as BusinessError)) {
      return;
    }
    throw err as Error;
  }
}

/** 按 alias 读取完整 StoredAccount（元数据 + 种子），更新/回滚时用。 */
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
 * 更新账号元数据（站点名/账号名等）。
 * 说明：asset.update 不支持 DATA_LABEL_CRITICAL_1，因此采用"读出旧数据 → 删除 → 重新写入"，
 * 失败时用旧数据回滚，避免账号丢失。
 */
export async function updateAccount(record: AccountRecord): Promise<void> {
  const old: StoredAccount | null = await queryStoredAccount(record.id);
  if (old === null) {
    throw new Error('账号不存在，请重新打开');
  }
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.ALIAS, utf8Encode(record.id));
  try {
    await asset.remove(query);
  } catch (err) {
    throw err as Error;
  }
  const updated: StoredAccount = {
    record: record,
    secret: old.secret
  };
  try {
    await addAccount(updated);
  } catch (err) {
    try {
      await addAccount(old);
    } catch (rollbackErr) {
      // 回滚也失败时，把原始错误抛出
    }
    throw err as Error;
  }
}

/** 统计账号数量（只查属性，不读种子）。 */
export async function countAccounts(): Promise<number> {
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ATTRIBUTES);
  const result: Array<asset.AssetMap> = await safeQuery(query);
  return result.length;
}

/** 删除全部账号（仅清本机安全存储，不影响已导出的备份文件）。单条失败继续删下一条。 */
export async function deleteAllAccounts(): Promise<number> {
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ATTRIBUTES);
  const result: Array<asset.AssetMap> = await safeQuery(query);
  let removed: number = 0;
  for (let i = 0; i < result.length; i++) {
    const rawMeta = result[i].get(asset.Tag.DATA_LABEL_CRITICAL_1);
    if (!(rawMeta instanceof Uint8Array)) {
      continue;
    }
    try {
      const record: AccountRecord = decodeMetadata(rawMeta);
      const removeQuery: asset.AssetMap = new Map();
      removeQuery.set(asset.Tag.ALIAS, utf8Encode(record.id));
      await asset.remove(removeQuery);
      removed = removed + 1;
    } catch (err) {
      // 单条删除失败不影响其它账号
      continue;
    }
  }
  return removed;
}
