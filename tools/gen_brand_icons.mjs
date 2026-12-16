#!/usr/bin/env node
/**
 * 品牌图标包生成器（离线打包，不联网运行）
 *
 * 数据来源：
 *  - Simple Icons（CC0 路径数据）https://simpleicons.org
 *  - Iconify 各开源图标集（mdi / cib / arcticons / ant-design / thesvg / bi / simple-icons）
 *
 * 用法：
 *   node tools/gen_brand_icons.mjs          # 缺图标时下载并生成映射
 *   node tools/gen_brand_icons.mjs --check  # 只校验（CI/自检）
 */
import fs from 'node:fs';
import path from 'node:path';
import https from 'node:https';
import { fileURLToPath } from 'node:url';
import { brandInk, darkSvgVariant, parsePalette } from './brand_contrast.mjs';

const ROOT = path.dirname(fileURLToPath(import.meta.url));
const PROJECT = path.resolve(ROOT, '..');
const CONFIG = path.join(ROOT, 'brand-config.json');
const MEDIA = path.join(PROJECT, 'app/entry/src/main/resources/base/media');
const DARK_MEDIA = path.join(PROJECT, 'app/entry/src/main/resources/dark/media');
const BASE_INKS = path.join(MEDIA, '../element/brand_inks.json');
const DARK_INKS = path.join(DARK_MEDIA, '../element/brand_inks.json');
const OUT_ETS = path.join(PROJECT, 'app/entry/src/main/ets/lib/brandIcons.ets');
const CHECK = process.argv.includes('--check');
const FORCE = process.argv.includes('--force');

const config = JSON.parse(fs.readFileSync(CONFIG, 'utf8'));

function fetchText(url) {
  return new Promise((resolve, reject) => {
    const req = https.get(url, { timeout: 15000 }, (res) => {
      if (res.statusCode !== 200) {
        res.resume();
        reject(new Error(`HTTP ${res.statusCode} ${url}`));
        return;
      }
      let data = '';
      res.setEncoding('utf8');
      res.on('data', (chunk) => { data += chunk; });
      res.on('end', () => resolve(data));
    });
    req.on('timeout', () => { req.destroy(new Error('timeout')); });
    req.on('error', reject);
  });
}

function sourceUrl(source) {
  if (source.startsWith('simple:')) {
    return `https://cdn.simpleicons.org/${source.slice(7)}`;
  }
  if (source.startsWith('iconify:')) {
    return `https://api.iconify.design/${source.slice(8)}.svg`;
  }
  throw new Error('unknown source: ' + source);
}

function normalizeSvg(raw, color, colored) {
  const viewBoxMatch = raw.match(/viewBox="([^"]+)"/);
  const viewBox = viewBoxMatch ? viewBoxMatch[1] : '0 0 24 24';
  let inner = raw.replace(/^[\s\S]*?<svg[^>]*>/, '').replace(/<\/svg>[\s\S]*$/, '');
  inner = inner.replace(/<title>[\s\S]*?<\/title>/g, '');
  inner = inner.replace(/<!--[\s\S]*?-->/g, '');
  inner = inner.trim();
  if (inner.length === 0) {
    throw new Error('empty svg body');
  }
  // 线框图标（stroke）把颜色烤进 SVG 并加粗，否则在 22vp 下太细且无法着色
  inner = inner.replace(/stroke="currentColor"/g, `stroke="${color}" stroke-width="2.5"`);
  inner = inner.replace(/fill="currentColor"/g, `fill="${color}"`);
  if (colored) {
    // 多色品牌图标：保留原始配色，界面不再做单色 tint
    return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${viewBox}">\n${inner}\n</svg>\n`;
  }
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${viewBox}" fill="${color}">\n${inner}\n</svg>\n`;
}

function compactToken(text) {
  return String(text).toLowerCase().replace(/[^a-z0-9\u4e00-\u9fa5]/g, '');
}

function etsString(text) {
  return "'" + String(text).replace(/\\/g, '\\\\').replace(/'/g, "\\'") + "'";
}

async function main() {
  const missing = [];
  const downloaded = [];
  for (const brand of config) {
    const file = path.join(MEDIA, `ic_brand_${brand.key}.svg`);
    const exists = fs.existsSync(file) && fs.statSync(file).size > 50;
    if (brand.source === 'local') {
      // 手绘图标：直接使用仓库里的 SVG，不联网、不重写
      if (!exists) {
        missing.push(`${brand.key} (local icon missing)`);
      }
      continue;
    }
    if (!FORCE && exists) {
      continue;
    }
    if (CHECK) {
      missing.push(brand.key);
      continue;
    }
    try {
      const raw = await fetchText(sourceUrl(brand.source));
      const svg = normalizeSvg(raw, brand.color, brand.colored === true);
      fs.writeFileSync(file, svg);
      downloaded.push(brand.key);
    } catch (err) {
      missing.push(`${brand.key} (${err.message})`);
    }
  }
  if (missing.length > 0) {
    console.error('缺少/无法生成的图标：');
    for (const item of missing) console.error('  - ' + item);
    process.exit(1);
  }
  const darkCard = parsePalette(path.join(DARK_MEDIA, '../element/color.json'), 'card_bg');
  const baseInks = [];
  const darkInks = [];
  const expectedDarkMedia = new Set();
  let invalidDarkAssets = false;
  function syncAsset(file, body) {
    const old = fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : null;
    if (old === body) return;
    if (CHECK) {
      console.error('需重新生成品牌资源：' + path.relative(PROJECT, file));
      invalidDarkAssets = true;
    } else if (body === null) {
      fs.rmSync(file);
    } else {
      fs.writeFileSync(file, body);
    }
  }
  for (const brand of config) {
    const name = 'brand_ink_' + brand.key;
    baseInks.push({ name, value: brand.color });
    if (brand.colored === true) {
      const file = 'ic_brand_' + brand.key + '.svg';
      const original = fs.readFileSync(path.join(MEDIA, file), 'utf8');
      const dark = darkSvgVariant(original, darkCard);
      if (dark !== original) {
        expectedDarkMedia.add(file);
        syncAsset(path.join(DARK_MEDIA, file), dark);
      }
    } else {
      const dark = brandInk(brand.color, darkCard);
      if (dark.toLowerCase() !== brand.color.toLowerCase()) darkInks.push({ name, value: dark });
    }
  }
  for (const file of fs.readdirSync(DARK_MEDIA)) {
    if (file.startsWith('ic_brand_') && file.endsWith('.svg') && !expectedDarkMedia.has(file)) {
      syncAsset(path.join(DARK_MEDIA, file), null);
    }
  }
  syncAsset(BASE_INKS, JSON.stringify({ color: baseInks }, null, 2) + '\n');
  syncAsset(DARK_INKS, JSON.stringify({ color: darkInks }, null, 2) + '\n');
  if (invalidDarkAssets) process.exit(1);
  if (CHECK) {
    console.log(`图标校验通过：${config.length} 个品牌资源齐全`);
    return;
  }

  // 生成 ArkTS 映射（顺序即匹配优先级：越具体越靠前）
  const lines = [];
  lines.push('// 由 tools/gen_brand_icons.mjs 生成，请勿手改。');
  lines.push('// 图标来源：Simple Icons（CC0）与 Iconify 开源图标集；品牌商标归各自所有者，仅用于服务识别。');
  lines.push('');
  lines.push('export interface BrandBadge {');
  lines.push('  icon: Resource;');
  lines.push('  color: Resource;');
  lines.push('  tint: boolean;');
  lines.push('}');
  lines.push('');
  lines.push('export interface BrandOption {');
  lines.push('  key: string;');
  lines.push('  name: string;');
  lines.push('  tokens: string[];');
  lines.push('  icon: Resource;');
  lines.push('  color: Resource;');
  lines.push('  tint: boolean;');
  lines.push('}');
  lines.push('');
  lines.push('interface BrandRule {');
  lines.push('  tokens: string[];');
  lines.push('  icon: Resource;');
  lines.push('  color: Resource;');
  lines.push('  tint: boolean;');
  lines.push('}');
  lines.push('');
  lines.push('const BRAND_RULES: BrandRule[] = [');
  for (const brand of config) {
    const tokens = [...new Set(brand.tokens.map(compactToken).filter((t) => t.length > 0))];
    const tokenList = tokens.map(etsString).join(', ');
    const tint = brand.colored === true ? 'false' : 'true';
    lines.push(`  { tokens: [${tokenList}], icon: $r('app.media.ic_brand_${brand.key}'), color: $r('app.color.brand_ink_${brand.key}'), tint: ${tint} },`);
  }
  lines.push('];');
  lines.push('');
  lines.push('const BRAND_OPTIONS: BrandOption[] = [');
  for (const brand of config) {
    const tokens = [...new Set(brand.tokens.map(compactToken).filter((t) => t.length > 0))];
    const tokenList = tokens.map(etsString).join(', ');
    const tint = brand.colored === true ? 'false' : 'true';
    lines.push(`  { key: ${etsString(brand.key)}, name: ${etsString(brand.name)}, tokens: [${tokenList}], icon: $r('app.media.ic_brand_${brand.key}'), color: $r('app.color.brand_ink_${brand.key}'), tint: ${tint} },`);
  }
  lines.push('];');
  lines.push('');
  lines.push('function compactBrandText(value: string): string {');
  lines.push('  let out: string = \'\';');
  lines.push('  const lower: string = value.toLowerCase();');
  lines.push('  for (let i = 0; i < lower.length; i++) {');
  lines.push('    const code: number = lower.charCodeAt(i);');
  lines.push('    if ((code >= 48 && code <= 57) || (code >= 97 && code <= 122) || (code >= 0x4e00 && code <= 0x9fff)) {');
  lines.push('      out = out + lower.charAt(i);');
  lines.push('    }');
  lines.push('  }');
  lines.push('  return out;');
  lines.push('}');
  lines.push('');
  lines.push('function matchBrandRule(hay: string): BrandBadge | null {');
  lines.push('  if (hay.length === 0) {');
  lines.push('    return null;');
  lines.push('  }');
  lines.push('  for (let i = 0; i < BRAND_RULES.length; i++) {');
  lines.push('    const rule: BrandRule = BRAND_RULES[i];');
  lines.push('    for (let j = 0; j < rule.tokens.length; j++) {');
  lines.push('      const token: string = rule.tokens[j];');
  lines.push('      const matched: boolean = token.length === 1 ? hay === token : hay.indexOf(token) >= 0;');
  lines.push('      if (matched) {');
  lines.push('        const badge: BrandBadge = { icon: rule.icon, color: rule.color, tint: rule.tint };');
  lines.push('        return badge;');
  lines.push('      }');
  lines.push('    }');
  lines.push('  }');
  lines.push('  return null;');
  lines.push('}');
  lines.push('');
  lines.push('/** 站点名优先匹配，账号名（含邮箱域名）兜底；匹配不到返回 null（界面回退为首字母头像）。 */');
  lines.push('export function brandBadgeFor(issuer: string, account: string): BrandBadge | null {');
  lines.push('  const byIssuer: BrandBadge | null = matchBrandRule(compactBrandText(issuer));');
  lines.push('  if (byIssuer !== null) {');
  lines.push('    return byIssuer;');
  lines.push('  }');
  lines.push('  return matchBrandRule(compactBrandText(account));');
  lines.push('}');
  lines.push('');
  lines.push('export function brandOptions(): BrandOption[] {');
  lines.push('  return BRAND_OPTIONS;');
  lines.push('}');
  lines.push('');
  lines.push('export function brandOptionByKey(key: string): BrandOption | null {');
  lines.push('  const wanted: string = key.trim().toLowerCase();');
  lines.push('  if (wanted.length === 0) {');
  lines.push('    return null;');
  lines.push('  }');
  lines.push('  for (let i = 0; i < BRAND_OPTIONS.length; i++) {');
  lines.push('    if (BRAND_OPTIONS[i].key === wanted) {');
  lines.push('      return BRAND_OPTIONS[i];');
  lines.push('    }');
  lines.push('  }');
  lines.push('  return null;');
  lines.push('}');
  lines.push('');
  lines.push('/** 按手动选择的 iconKey 精确取图标；未选择或已失效时返回 null，由调用方回退自动识别。 */');
  lines.push('export function brandBadgeByKey(key: string): BrandBadge | null {');
  lines.push('  const option: BrandOption | null = brandOptionByKey(key);');
  lines.push('  if (option === null) {');
  lines.push('    return null;');
  lines.push('  }');
  lines.push('  const badge: BrandBadge = { icon: option.icon, color: option.color, tint: option.tint };');
  lines.push('  return badge;');
  lines.push('}');
  lines.push('');
  fs.writeFileSync(OUT_ETS, lines.join('\n'));

  console.log(`已生成/更新 ${downloaded.length} 个图标，共 ${config.length} 个品牌；映射文件：${path.relative(PROJECT, OUT_ETS)}`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
