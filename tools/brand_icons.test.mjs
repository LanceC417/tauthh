#!/usr/bin/env node
/** 品牌图标包自检：配置、资源文件、映射优先级 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { contrast, MIN_DARK_BRAND_CONTRAST, parsePalette, svgPaints } from './brand_contrast.mjs';

const ROOT = path.dirname(fileURLToPath(import.meta.url));
const PROJECT = path.resolve(ROOT, '..');
const CONFIG = path.join(ROOT, 'brand-config.json');
const MEDIA = path.join(PROJECT, 'app/entry/src/main/resources/base/media');

const config = JSON.parse(fs.readFileSync(CONFIG, 'utf8'));
const DARK_MEDIA = path.join(MEDIA, '../../dark/media');
const darkPalette = path.join(DARK_MEDIA, '../element/color.json');
const darkBg = parsePalette(darkPalette, 'card_bg');
const darkSelectedBg = parsePalette(darkPalette, 'selection_bg');
function inks(media) {
  return new Map(JSON.parse(fs.readFileSync(path.join(media, '../element/brand_inks.json'), 'utf8')).color
    .map(({ name, value }) => [name, value]));
}
const baseInks = inks(MEDIA);
const darkInks = inks(DARK_MEDIA);
let failed = 0;
let minRatio = Number.POSITIVE_INFINITY;
let minSelectedRatio = Number.POSITIVE_INFINITY;
let auditedColors = 0;
function check(ok, message) {
  if (!ok) {
    failed++;
    console.error('  ✗ ' + message);
  }
}

// \u76f4\u63a5\u52a0\u8f7d\u751f\u6210\u7684 brandIcons.ets\uff08$r \u8d44\u6e90\u8c03\u7528\u66ff\u6362\u4e3a\u5b57\u7b26\u4e32\uff09\uff0c\u9a8c\u8bc1\u771f\u5b9e\u5339\u914d\u903b\u8f91\u800c\u975e\u955c\u50cf\u5b9e\u73b0
const etsPath = path.join(PROJECT, 'app/entry/src/main/ets/lib/brandIcons.ets');
const source = fs.readFileSync(etsPath, 'utf8').replace(/\$r\('([^']+)'\)/g, "'$1'");
const tmpDir = fs.mkdtempSync('/tmp/tauthh-brand-');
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
    const key = 'brand_ink_' + brand.key;
    check(baseInks.get(key) === brand.color, `浅色图标颜色不应变化：${brand.key}`);
    const darkFile = path.join(DARK_MEDIA, path.basename(file));
    const hasDarkAsset = fs.existsSync(darkFile);
    const dark = hasDarkAsset ? fs.readFileSync(darkFile, 'utf8') : svg;
    const colors = brand.colored === true ? svgPaints(dark) : [darkInks.get(key) ?? brand.color];
    for (const paint of colors) {
      const ratio = contrast(paint, darkBg);
      minRatio = Math.min(ratio, minRatio);
      const selectedRatio = contrast(paint, darkSelectedBg);
      minSelectedRatio = Math.min(selectedRatio, minSelectedRatio);
      check(selectedRatio >= 3, `深色选中背景对比不足：${brand.key} ${paint} ${selectedRatio.toFixed(2)}:1`);
      auditedColors++;
      check(ratio >= MIN_DARK_BRAND_CONTRAST, `深色对比不足：${brand.key} ${paint} ${ratio.toFixed(2)}:1`);
    }
    if (hasDarkAsset) {
      // A variant may change paint only; no path, layout or dimensions should move.
      const withoutPaint = (asset) => asset
        .replace(/<svg fill="[^"]+"/, '<svg')
        .replace(/\b(fill|stroke)="(?!none")[^"]+"/g, '$1="paint"');
      check(brand.colored === true && withoutPaint(svg) === withoutPaint(dark), `深色资源改变了图案：${brand.key}`);
      if (svgPaints(svg).length > 1) {
        check(new Set(svgPaints(dark)).size >= new Set(svgPaints(svg)).size,
          `多色图标不应被压成单色：${brand.key}`);
      }
    }
    if (darkInks.has(key)) {
      check(brand.colored !== true && contrast(brand.color, darkBg) < MIN_DARK_BRAND_CONTRAST,
        `本来足够清晰的图标不应有深色墨水覆盖：${brand.key}`);
    }
  }
}

const samples = [
  ['GitHub', 'test@x', 'github'],
  ['Notion', 'test@x', 'notion'],
  ['Slack', 'test@x', 'slack'],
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
  // 新旧名称都要认：X 改名后既要认旧称 Twitter，也要认新称 X，且单字母规则不误伤 Xbox
  ['X', 'me@x.com', 'x'],
  ['X (Twitter)', 'me@x.com', 'x'],
  ['Twitter', 'me@twitter.com', 'x'],
  ['推特', 'me@x.com', 'x'],
  ['X Corp', 'me@x.com', 'x'],
  ['Xbox', 'me@xbox.com', 'xbox'],
  ['Netflix', 'me@netflix.com', null],
  // 代码托管平台
  ['Forgejo', 'me@forgejo.org', 'forgejo'],
  ['GitLab', 'me@gitlab.com', 'gitlab'],
  ['GitLab Enterprise', 'me@gitlab.com', 'gitlab'],
  ['Gitee', 'me@gitee.com', 'gitee'],
  ['码云', 'me@gitee.com', 'gitee'],
];
for (const [issuer, account, expected] of samples) {
  const got = match(issuer, account);
  check(got === expected, `映射错误：${issuer} -> ${got}，期望 ${expected}`);
}

// 手动选择的图标按 key 精确取，不受站点名称影响；未选中时回退自动识别
const byKey = brandModule.brandBadgeByKey;
function matchKey(key) {
  const badge = byKey(key);
  return badge === null ? null : badge.icon.replace('app.media.ic_brand_', '');
}
check(matchKey('x') === 'x', `手动图标 key 错误：x -> ${matchKey('x')}`);
check(matchKey('forgejo') === 'forgejo', `手动图标 key 错误：forgejo -> ${matchKey('forgejo')}`);
check(matchKey(' X ') === 'x', `手动图标 key 应忽略大小写与空白：${matchKey(' X ')}`);
check(matchKey('') === null, '空 key 不应匹配图标');
check(matchKey('not-a-brand') === null, '未知 key 不应匹配图标');
const options = brandModule.brandOptions();
check(options.length === config.length, `可选品牌数量不一致：${options.length} != ${config.length}`);
check(options.every((item) => typeof item.key === 'string' && item.key.length > 0 && item.name.length > 0),
  '可选品牌缺少 key/name');
check(new Set(options.map((item) => item.key)).size === options.length, '可选品牌 key 重复');

// 署名：每个取自 Iconify 图标集的品牌，都要在随包的许可文件里列在对应图标集与许可证下面，应用内也要能打开。
const LICENSES = {
  arcticons: 'CC BY-SA 4.0', selfhst: 'CC BY 4.0', mdi: 'Apache-2.0', 'ant-design': 'MIT', bi: 'MIT', devicon: 'MIT',
  thesvg: 'MIT', 'token-branded': 'MIT', cib: 'CC0 1.0', 'simple-icons': 'CC0 1.0'
};
const noticePath = path.join(PROJECT, 'app/entry/src/main/resources/rawfile/licenses/icons.txt');
const notice = fs.existsSync(noticePath) ? fs.readFileSync(noticePath, 'utf8') : '';
for (const item of config.filter((entry) => entry.source.startsWith('iconify:'))) {
  const set = item.source.split(':')[1];
  const section = notice.split('\n\n').find((block) => block.includes(`[${set}]`)) ?? '';
  check(LICENSES[set] !== undefined && section.includes(LICENSES[set]), `图标集 ${set} 缺少许可说明`);
  check(section.includes(item.name), `许可文件未列出 ${item.name}（${set}）`);
}
const settingsPage = fs.readFileSync(path.join(PROJECT, 'app/entry/src/main/ets/pages/Settings.ets'), 'utf8');
for (const file of fs.readdirSync(path.dirname(noticePath))) {
  check(settingsPage.includes(`licenses/${file}`), `设置页的开源许可没有展示 ${file}`);
}

if (failed === 0) {
  console.log(`  全部通过：${config.length} 个品牌图标、${samples.length} 个映射样例`);
  console.log(`  审核 ${auditedColors} 个颜色：深色卡片最低 ${minRatio.toFixed(2)}:1，深色选中底最低 ${minSelectedRatio.toFixed(2)}:1`);
} else {
  console.error(`  失败 ${failed} 项`);
  process.exit(1);
}
