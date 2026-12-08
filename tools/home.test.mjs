// 首页分组 / 置顶纯逻辑测试（Node 直接运行）
// 运行：node tools/home.test.mjs
import assert from 'node:assert/strict';
import {
  groupAccountsForHome,
  flattenGroupAccounts,
  issuerGroupKey,
  issuerGroupTitle,
  PINNED_GROUP_KEY,
  PINNED_GROUP_TITLE
} from '../app/entry/src/main/ets/lib/homeGrouping.ts';
import {
  sanitizePinnedIds,
  encodePinnedIds,
  decodePinnedIds,
  togglePinnedId,
  removePinnedIds
} from '../app/entry/src/main/ets/lib/homePinsCodec.ts';

let passed = 0;
const test = (name, fn) => {
  try {
    fn();
    passed++;
    console.log('  ✓ ' + name);
  } catch (err) {
    console.error('  ✗ ' + name);
    throw err;
  }
};

const account = (id, issuer, accountName, sortOrder = 1000, createdAt = 1) => ({
  id,
  issuer,
  account: accountName,
  sortOrder,
  createdAt
});

console.log('== 分组键与标题 ==');
test('issuer 为空时退回账号名', () => {
  assert.equal(issuerGroupKey('', 'alice@example.com'), 'alice@example.com');
  assert.equal(issuerGroupTitle('  ', 'alice@example.com'), 'alice@example.com');
});
test('issuer 空白时使用“未命名账号”', () => {
  assert.equal(issuerGroupTitle('', '   '), '未命名账号');
});

console.log('== 站点分组稳定顺序 ==');
test('同一 issuer 的账号始终相邻', () => {
  const records = [
    account('g2', 'GitHub', 'work', 2000),
    account('o1', 'OpenAI', 'me', 3000),
    account('g1', 'GitHub', 'personal', 1000)
  ];
  const groups = groupAccountsForHome(records, [], 'issuer', '');
  assert.deepEqual(groups.map((g) => g.title), ['GitHub', 'OpenAI']);
  assert.deepEqual(groups[0].accounts.map((a) => a.id), ['g1', 'g2']);
});
test('issuer 大小写不同也合并，标题保留首个原始写法', () => {
  const records = [
    account('a', 'github', 'one', 1000),
    account('b', 'GitHub', 'two', 2000)
  ];
  const groups = groupAccountsForHome(records, [], 'issuer', '');
  assert.equal(groups.length, 1);
  assert.equal(groups[0].title, 'github');
  assert.deepEqual(groups[0].accounts.map((a) => a.id), ['a', 'b']);
});
test('重复调用顺序完全一致', () => {
  const records = [
    account('b', 'Beta', 'b', 2000),
    account('a', 'Alpha', 'a', 1000),
    account('c', 'Gamma', 'c', 3000)
  ];
  const first = groupAccountsForHome(records, [], 'issuer', '').map((g) => g.key).join('|');
  const second = groupAccountsForHome(records, [], 'issuer', '').map((g) => g.key).join('|');
  assert.equal(first, second);
});

console.log('== 置顶分组 ==');
test('置顶账号只进入“已置顶”分组且永远在最前', () => {
  const records = [
    account('g1', 'GitHub', 'personal', 1000),
    account('g2', 'GitHub', 'work', 2000),
    account('o1', 'OpenAI', 'me', 3000)
  ];
  const groups = groupAccountsForHome(records, ['g2', 'o1'], 'issuer', '');
  assert.equal(groups[0].key, PINNED_GROUP_KEY);
  assert.equal(groups[0].title, PINNED_GROUP_TITLE);
  assert.equal(groups[0].pinned, true);
  assert.deepEqual(groups[0].accounts.map((a) => a.id), ['g2', 'o1']);
  const github = groups.find((g) => g.title === 'GitHub');
  assert.deepEqual(github.accounts.map((a) => a.id), ['g1']);
});
test('置顶组内仍按 issuer 相邻（GitHub 两个账号在一起）', () => {
  const records = [
    account('g2', 'GitHub', 'work', 2000),
    account('o1', 'OpenAI', 'me', 1000),
    account('g1', 'GitHub', 'personal', 3000),
    account('a1', 'AWS', 'root', 4000)
  ];
  const groups = groupAccountsForHome(records, ['g2', 'o1', 'g1'], 'custom', '');
  assert.deepEqual(groups[0].accounts.map((a) => a.id), ['o1', 'g2', 'g1']);
});

console.log('== 搜索与展平 ==');
test('关键词过滤后只保留可见账号', () => {
  const records = [
    account('g1', 'GitHub', 'personal', 1000),
    account('o1', 'OpenAI', 'me', 2000),
    account('a1', 'AWS', 'root', 3000)
  ];
  const groups = groupAccountsForHome(records, ['g1'], 'issuer', 'git');
  const flat = flattenGroupAccounts(groups);
  assert.deepEqual(flat.map((a) => a.id), ['g1']);
  assert.equal(groups[0].pinned, true);
});
test('搜索同时匹配 issuer 与 account', () => {
  const records = [
    account('g1', 'GitHub', 'personal', 1000),
    account('o1', 'OpenAI', 'me', 2000)
  ];
  assert.deepEqual(flattenGroupAccounts(groupAccountsForHome(records, [], 'issuer', 'me')).map((a) => a.id), ['o1']);
});

console.log('== 自定义顺序 ==');
test('custom 模式按 sortOrder 排序并保持分组', () => {
  const records = [
    account('b2', 'Beta', 'two', 2000),
    account('a1', 'Alpha', 'one', 3000),
    account('b1', 'Beta', 'one', 1000)
  ];
  const groups = groupAccountsForHome(records, [], 'custom', '');
  assert.deepEqual(groups.map((g) => g.title), ['Beta', 'Alpha']);
  assert.deepEqual(groups[0].accounts.map((a) => a.id), ['b1', 'b2']);
});

console.log('== 置顶偏好编解码 ==');
test('置顶 id 去重、去空白并保持顺序', () => {
  assert.deepEqual(sanitizePinnedIds([' a ', 'a', '', 'b']), ['a', 'b']);
  assert.equal(encodePinnedIds(['a', 'b']), 'a\nb');
  assert.deepEqual(decodePinnedIds('a\nb\n\na'), ['a', 'b']);
  assert.deepEqual(decodePinnedIds(''), []);
});
test('toggle / remove 返回新数组', () => {
  assert.deepEqual(togglePinnedId(['a'], 'b'), ['a', 'b']);
  assert.deepEqual(togglePinnedId(['a', 'b'], 'a'), ['b']);
  assert.deepEqual(removePinnedIds(['a', 'b', 'c'], ['b']), ['a', 'c']);
});

console.log('\n全部通过：' + passed + ' 项首页分组/置顶测试');
