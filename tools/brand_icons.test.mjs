#!/usr/bin/env node
/** 品牌图标包自检：配置、资源文件、映射优先级 */
import fs from 'node:fs';
import path from 'node:path';

const ROOT = path.dirname(new URL(import.meta.url).pathname);
const PROJECT = path.resolve(ROOT, '..');
const CONFIG = path.join(ROOT, 'brand-config.json');
const MEDIA = path.join(PROJECT, 'app/entry/src/main/resources/base/media');

const config = JSON.parse(fs.readFileSync(CONFIG, 'utf8'));
let failed = 0;
function check(ok, message) {
  if (!ok) {
    failed++;
    console.error('  ✗ ' + message);
  }
}

// \u76f4\u63a5\u52a0\u8f7d\u751f\u6210\u7684 brandIcons.ets\uff08$r \u8d44\u6e90\u8c03\u7528\u66ff\u6362\u4e3a\u5b57\u7b26\u4e32\uff09\uff0c\u9a8c\u8bc1\u771f\u5b9e\u5339\u914d\u903b\u8f91\u800c\u975e\u955c\u50cf\u5b9e\u73b0
const etsPath = path.join(PROJECT, 'app/entry/src/main/ets/lib/brandIcons.ets');
const source = fs.readFileSync(etsPath, 'utf8').replace(/\$r\('([^']+)'\)/g, "'$1'");
const tmpDir = fs.mkdtempSync('/tmp/authyh-brand-');
const tmpFile = path.join(tmpDir, 'brandIcons.ts');
fs.writeFileSync(tmpFile, source);
const brandModule = await import('file://' + tmpFile);
fs.rmSync(tmpDir, { recursive: true, force: true });
const brandBadgeFor = brandModule.brandBadgeFor;

function match(issuer, account) {
  const badge = brandBadgeFor(issuer, account);
  return badge === null ? null : badge.icon.replace('app.media.ic_brand_', '');
}

console.log('== 品牌图标包自检 ==');
check(config.length >= 110, `品牌数量不足：${config.length}`);
const keys = new Set();
for (const brand of config) {
  check(!keys.has(brand.key), `重复 key：${brand.key}`);
  keys.add(brand.key);
  check(/^#[0-9A-Fa-f]{6}$/.test(brand.color), `颜色格式错误：${brand.key} ${brand.color}`);
  check(Array.isArray(brand.tokens) && brand.tokens.length > 0, `缺少 tokens：${brand.key}`);
  const file = path.join(MEDIA, `ic_brand_${brand.key}.svg`);
  check(fs.existsSync(file), `缺少图标文件：${brand.key}`);
  if (fs.existsSync(file)) {
    const svg = fs.readFileSync(file, 'utf8');
    check(svg.startsWith('<svg'), `不是 SVG：${brand.key}`);
    check(svg.includes('viewBox='), `缺少 viewBox：${brand.key}`);
    check(svg.includes('<path') || svg.includes('<g') || svg.includes('<rect'), `缺少图形：${brand.key}`);
    check(svg.length > 60, `SVG 过小：${brand.key}`);
  }
}

const samples = [
  ['GitHub', 'test@x', 'github'],
  ['GitHub Enterprise', 'ops@corp', 'github'],
  ['Google', 'me@gmail.com', 'google'],
  ['Google Cloud', 'gcp@corp', 'googlecloud'],
  ['YouTube', 'me@gmail.com', 'youtube'],
  ['Microsoft', 'me@outlook.com', 'microsoft'],
  ['Microsoft Azure', 'azure@corp', 'microsoftazure'],
  ['AWS', 'aws@corp', 'amazonwebservices'],
  ['阿里云', 'test@corp', 'alibabacloud'],
  ['腾讯云', 'test@corp', 'tencentcloud'],
  ['火山引擎', 'test@corp', 'volcengine'],
  ['七牛云', 'test@corp', 'qiniu'],
  ['Discord', 'user#1234', 'discord'],
  ['Steam', 'gamer', 'steam'],
  ['阿里云账号', 'a@b.c', 'alibabacloud'],
  ['Canva', 'me@canva.com', 'canva'],
  ['Coinbase', 'me@coinbase.com', 'coinbase'],
  ['OKX', 'me@okx.com', 'okx'],
  ['Zoom', 'me@zoom.us', 'zoom'],
  ['MetaMask', 'me@metamask.io', 'metamask'],
  ['少数派', 'me@sspai.com', 'sspai'],
  ['坚果云', 'me@nutstore.net', 'nutstore'],
  ['飞书', 'me@feishu.cn', 'feishu'],
  ['Lark', 'me@larksuite.com', 'feishu'],
  ['UCloud', 'me@ucloud.cn', 'ucloud'],
  ['青云', 'me@qingcloud.com', 'qingcloud'],
  ['金山云', 'me@ksyun.com', 'kingsoftcloud'],
  ['Trust Wallet', 'me@trustwallet.com', 'trustwallet'],
  ['Gate.io', 'me@gate.io', 'gateio'],
  ['UnknownSite', 'me@example.com', null],
  ['未知服务', 'user', null],
  // 回归：站点名优先，邮箱域名不得抢占站点图标（OpenAI + Gmail 曾误显示 Google）
  ['OpenAI', 'user@gmail.com', 'openai'],
  ['OpenAI', 'user@qq.com', 'openai'],
  ['ChatGPT', 'user@gmail.com', 'openai'],
  ['GitHub', 'dev@gmail.com', 'github'],
  ['', 'user@gmail.com', 'google'],
  ['', 'someone@outlook.com', 'microsoft'],
];
for (const [issuer, account, expected] of samples) {
  const got = match(issuer, account);
  check(got === expected, `映射错误：${issuer} -> ${got}，期望 ${expected}`);
}

if (failed === 0) {
  console.log(`  全部通过：${config.length} 个品牌图标、${samples.length} 个映射样例`);
} else {
  console.error(`  失败 ${failed} 项`);
  process.exit(1);
}
