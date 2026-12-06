/**
 * 手动排序：置顶 / 上移 / 下移。
 * 以 sortOrder 为准（每次按 1000 递增重排），只更新顺序发生变化的账号。
 */
import { AccountRecord, StoredAccount } from './totp';
import { loadAllAccounts, updateAccount } from './storage';

/** 复制 record 并替换 sortOrder（不改 id/seed）。 */
function renumberRecord(record: AccountRecord, sortOrder: number): AccountRecord {
  const updated: AccountRecord = {
    id: record.id,
    issuer: record.issuer,
    account: record.account,
    algorithm: record.algorithm,
    digits: record.digits,
    period: record.period,
    type: record.type,
    counter: record.counter,
    sortOrder: sortOrder,
    iconKey: record.iconKey,
    createdAt: record.createdAt
  };
  return updated;
}

/** 把新顺序按 1000 递增写回；只更新 sortOrder 变化的账号。 */
async function persistOrder(reordered: StoredAccount[]): Promise<void> {
  for (let i = 0; i < reordered.length; i++) {
    const record: AccountRecord = reordered[i].record;
    const newSort: number = (i + 1) * 1000;
    if (record.sortOrder !== newSort) {
      await updateAccount(renumberRecord(record, newSort));
    }
  }
}

/** 把 id 移到 targetIndex；越界自动夹到首尾，from==to 直接返回。 */
async function moveTo(id: string, targetIndex: number): Promise<void> {
  const accounts: StoredAccount[] = await loadAllAccounts();
  let from: number = -1;
  for (let i = 0; i < accounts.length; i++) {
    if (accounts[i].record.id === id) {
      from = i;
      break;
    }
  }
  if (from < 0) {
    return;
  }
  let to: number = targetIndex;
  if (to < 0) {
    to = 0;
  }
  if (to > accounts.length - 1) {
    to = accounts.length - 1;
  }
  if (to === from) {
    return;
  }
  const moved: StoredAccount = accounts[from];
  const reordered: StoredAccount[] = [];
  for (let i = 0; i < accounts.length; i++) {
    if (i === from) {
      continue;
    }
    if (reordered.length === to) {
      reordered.push(moved);
    }
    reordered.push(accounts[i]);
  }
  if (reordered.length < accounts.length) {
    reordered.push(moved);
  }
  await persistOrder(reordered);
}

export async function moveAccountToTop(id: string): Promise<void> {
  await moveTo(id, 0);
}

export async function moveAccountUp(id: string): Promise<void> {
  const accounts: StoredAccount[] = await loadAllAccounts();
  for (let i = 0; i < accounts.length; i++) {
    if (accounts[i].record.id === id) {
      if (i > 0) {
        await moveTo(id, i - 1);
      }
      return;
    }
  }
}

export async function moveAccountDown(id: string): Promise<void> {
  const accounts: StoredAccount[] = await loadAllAccounts();
  for (let i = 0; i < accounts.length; i++) {
    if (accounts[i].record.id === id) {
      if (i < accounts.length - 1) {
        await moveTo(id, i + 1);
      }
      return;
    }
  }
}
