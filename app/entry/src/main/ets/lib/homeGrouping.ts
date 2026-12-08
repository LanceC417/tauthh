/**
 * 首页分组 / 排序纯逻辑（不依赖任何 HarmonyOS API）。
 *
 * 设计目标：
 * - 置顶账号始终只出现在「已置顶」分组，不会再散落到各站点分组；
 * - 站点分组顺序稳定（默认按名称，字母序；自定义顺序按组内最小 sortOrder）；
 * - 同一站点的账号始终相邻，分组顺序不会因为刷新验证码而改变；
 * - 搜索过滤后再分组，首页「全选可见账号」直接使用 items。
 *
 * 这个文件同时被 Index.ets 和 Node 测试（tools/home.test.mjs）引用。
 */

/** 分组所需的最小账号字段（AccountRecord 满足该结构）。 */
export interface HomeAccount {
  id: string;
  issuer: string;
  account: string;
  sortOrder: number;
  createdAt: number;
}

/** 首页的一个分组：置顶分组或某个站点分组。 */
export interface HomeGroup<T extends HomeAccount> {
  key: string;
  title: string;
  pinned: boolean;
  accounts: T[];
}

export const PINNED_GROUP_KEY: string = '__pinned__';
export const PINNED_GROUP_TITLE: string = '已置顶';

/** 稳定字符串比较：不依赖设备语言环境，保证不同设备/启动顺序一致。 */
export function stableTextCompare(left: string, right: string): number {
  if (left < right) {
    return -1;
  }
  if (left > right) {
    return 1;
  }
  return 0;
}

/** 分组键：站点名为空时退回账号名，避免空字符串形成不稳定的组。 */
export function issuerGroupKey(issuer: string, account: string): string {
  const name: string = issuer.trim();
  const fallback: string = name.length > 0 ? name : account.trim();
  return fallback.toLowerCase();
}

/** 分组标题：保留用户输入的原始大小写。 */
export function issuerGroupTitle(issuer: string, account: string): string {
  const name: string = issuer.trim();
  if (name.length > 0) {
    return name;
  }
  const fallback: string = account.trim();
  return fallback.length > 0 ? fallback : '未命名账号';
}

/** 站内/组内账号比较。自定义顺序使用 sortOrder；其他模式使用站点 + 账号字母序。 */
function compareAccount<T extends HomeAccount>(left: T, right: T, sortMode: string): number {
  if (sortMode === 'custom') {
    if (left.sortOrder !== right.sortOrder) {
      return left.sortOrder - right.sortOrder;
    }
    if (left.createdAt !== right.createdAt) {
      return left.createdAt - right.createdAt;
    }
  } else {
    const leftIssuer: string = issuerGroupKey(left.issuer, left.account);
    const rightIssuer: string = issuerGroupKey(right.issuer, right.account);
    const byIssuer: number = stableTextCompare(leftIssuer, rightIssuer);
    if (byIssuer !== 0) {
      return byIssuer;
    }
    const byAccount: number = stableTextCompare(left.account.toLowerCase(), right.account.toLowerCase());
    if (byAccount !== 0) {
      return byAccount;
    }
    if (left.sortOrder !== right.sortOrder) {
      return left.sortOrder - right.sortOrder;
    }
  }
  if (left.createdAt !== right.createdAt) {
    return left.createdAt - right.createdAt;
  }
  return stableTextCompare(left.id, right.id);
}

function matchesKeyword(record: HomeAccount, keyword: string): boolean {
  if (keyword.length === 0) {
    return true;
  }
  const haystack: string = (record.issuer + ' ' + record.account).toLowerCase();
  return haystack.indexOf(keyword) >= 0;
}

/**
 * 过滤 + 置顶分组 + 站点分组 + 稳定排序。
 *
 * - 置顶账号：进入唯一的「已置顶」分组，组内仍按站点相邻；
 * - 未置顶账号：按站点分组，组名使用原始 issuer（空则账号名）；
 * - 排序模式：issuer/name 走字母序；custom 走 sortOrder；
 * - 所有比较都有 id 兜底，重复调用结果完全稳定。
 */
export function groupAccountsForHome<T extends HomeAccount>(
  records: T[],
  pinnedIds: string[],
  sortMode: string,
  keyword: string
): HomeGroup<T>[] {
  const pinned: Set<string> = new Set<string>();
  for (let i = 0; i < pinnedIds.length; i++) {
    pinned.add(pinnedIds[i]);
  }

  const normalizedKeyword: string = keyword.trim().toLowerCase();
  const grouped: Map<string, HomeGroup<T>> = new Map<string, HomeGroup<T>>();

  for (let i = 0; i < records.length; i++) {
    const record: T = records[i];
    if (!matchesKeyword(record, normalizedKeyword)) {
      continue;
    }
    const isPinned: boolean = pinned.has(record.id);
    const key: string = isPinned ? PINNED_GROUP_KEY : 'issuer:' + issuerGroupKey(record.issuer, record.account);
    let group: HomeGroup<T> | undefined = grouped.get(key);
    if (group === undefined) {
      group = {
        key: key,
        title: isPinned ? PINNED_GROUP_TITLE : issuerGroupTitle(record.issuer, record.account),
        pinned: isPinned,
        accounts: []
      };
      grouped.set(key, group);
    }
    group.accounts.push(record);
  }

  const result: HomeGroup<T>[] = [];
  grouped.forEach((group: HomeGroup<T>) => {
    group.accounts.sort((left: T, right: T): number => compareAccount(left, right, sortMode));
    result.push(group);
  });

  result.sort((left: HomeGroup<T>, right: HomeGroup<T>): number => {
    if (left.pinned !== right.pinned) {
      return left.pinned ? -1 : 1;
    }
    if (sortMode === 'custom') {
      const leftOrder: number = left.accounts.length > 0 ? left.accounts[0].sortOrder : 0;
      const rightOrder: number = right.accounts.length > 0 ? right.accounts[0].sortOrder : 0;
      if (leftOrder !== rightOrder) {
        return leftOrder - rightOrder;
      }
    }
    const byTitle: number = stableTextCompare(left.title.toLowerCase(), right.title.toLowerCase());
    if (byTitle !== 0) {
      return byTitle;
    }
    return stableTextCompare(left.key, right.key);
  });

  return result;
}

/** 按分组顺序展平，用于搜索、全选可见账号、列表/卡片渲染。 */
export function flattenGroupAccounts<T extends HomeAccount>(groups: HomeGroup<T>[]): T[] {
  const flat: T[] = [];
  for (let i = 0; i < groups.length; i++) {
    const group: HomeGroup<T> = groups[i];
    for (let j = 0; j < group.accounts.length; j++) {
      flat.push(group.accounts[j]);
    }
  }
  return flat;
}
