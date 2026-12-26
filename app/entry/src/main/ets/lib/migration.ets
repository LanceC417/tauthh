/**
 * 迁移助手：站点清单 + 本地进度（preferences）。
 * 迁移是逐站重绑（Authy 无导出），这里帮助用户记录进度、防止漏迁。
 */
import { t } from './localeText';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

const STORE_NAME: string = 'tauthh_settings';
const KEY_MIGRATION_DONE: string = 'migrationDoneSites';

export interface MigrationSite {
  key: string;
  name: string;
  category: string;
  done: boolean;
}

/** 默认迁移清单：按风险/类别覆盖常见 TOTP 站点，用户可逐项勾选。 */
export function defaultMigrationSites(): MigrationSite[] {
  const sites: MigrationSite[] = [];
  sites.push({ key: 'discord', name: 'Discord / Steam / Slack', category: t('其他'), done: false });
  sites.push({ key: 'github', name: 'GitHub', category: t('开发与云'), done: false });
  sites.push({ key: 'gitlab', name: 'GitLab', category: t('开发与云'), done: false });
  sites.push({ key: 'npm', name: 'npm', category: t('开发与云'), done: false });
  sites.push({ key: 'cloudflare', name: 'Cloudflare', category: t('开发与云'), done: false });
  sites.push({ key: 'aws', name: 'AWS', category: t('开发与云'), done: false });
  sites.push({ key: 'gcp', name: 'Google Cloud', category: t('开发与云'), done: false });
  sites.push({ key: 'azure', name: 'Azure', category: t('开发与云'), done: false });
  sites.push({ key: 'domain', name: t('域名 / DNS / VPS'), category: t('开发与云'), done: false });
  sites.push({ key: 'openai', name: 'OpenAI', category: t('AI 服务'), done: false });
  sites.push({ key: 'anthropic', name: 'Anthropic / Claude', category: t('AI 服务'), done: false });
  sites.push({ key: 'google', name: t('Google 账号'), category: t('根账号'), done: false });
  sites.push({ key: 'microsoft', name: t('Microsoft 账号'), category: t('根账号'), done: false });
  sites.push({ key: 'apple', name: 'Apple ID', category: t('根账号'), done: false });
  sites.push({ key: 'huawei', name: t('华为账号'), category: t('根账号'), done: false });
  sites.push({ key: 'bank', name: t('网银 / 券商'), category: t('金融支付'), done: false });
  sites.push({ key: 'paypal', name: 'PayPal / Stripe', category: t('金融支付'), done: false });
  sites.push({ key: 'exchange', name: t('交易所'), category: t('金融支付'), done: false });
  sites.push({ key: 'sso', name: t('公司 SSO / VPN'), category: t('企业/基础设施'), done: false });
  sites.push({ key: 'server', name: t('服务器 / 运维账号'), category: t('企业/基础设施'), done: false });
  return sites;
}

/** 读取已完成站点 key（逗号分隔）；未存过返回空数组。 */
export async function loadDoneKeys(context: common.UIAbilityContext): Promise<string[]> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    const value = await store.get(KEY_MIGRATION_DONE, '');
    if (typeof value !== 'string' || value.length === 0) {
      return [];
    }
    return value.split(',');
  } catch (err) {
    throw err as Error;
  }
}

/** 保存已完成站点 key。 */
export async function saveDoneKeys(context: common.UIAbilityContext, keys: string[]): Promise<void> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    await store.put(KEY_MIGRATION_DONE, keys.join(','));
    await store.flush();
  } catch (err) {
    throw err as Error;
  }
}

// ---------------------------------------------------------------------------
// 迁移前检查清单
// ---------------------------------------------------------------------------

export interface PreflightItem {
  key: string;
  name: string;
  done: boolean;
}

/** 迁移前必须确认的事项：备份密码、恢复码、旧机可用、自动对时、已导出备份。 */
export function defaultPreflightItems(): PreflightItem[] {
  const items: PreflightItem[] = [];
  items.push({ key: 'backupPassword', name: t('已确认 Authy 备份密码并离线记录'), done: false });
  items.push({ key: 'recoveryCodes', name: t('关键站点的恢复码/备用码已离线保存'), done: false });
  items.push({ key: 'oldPhone', name: t('旧 iPhone 保持可用、未抹机、能收短信'), done: false });
  items.push({ key: 'autoTime', name: t('手机已开启自动时间校准'), done: false });
  items.push({ key: 'tauthhBackup', name: t('TauthH 已导出过一份加密备份'), done: false });
  return items;
}

const KEY_PREFLIGHT_DONE: string = 'migrationPreflightDone';

/** 读取已完成检查项 key。 */
export async function loadPreflightDoneKeys(context: common.UIAbilityContext): Promise<string[]> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    const value = await store.get(KEY_PREFLIGHT_DONE, '');
    if (typeof value !== 'string' || value.length === 0) {
      return [];
    }
    return value.split(',');
  } catch (err) {
    throw err as Error;
  }
}

/** 保存已完成检查项 key。 */
export async function savePreflightDoneKeys(context: common.UIAbilityContext, keys: string[]): Promise<void> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    await store.put(KEY_PREFLIGHT_DONE, keys.join(','));
    await store.flush();
  } catch (err) {
    throw err as Error;
  }
}

// ---------------------------------------------------------------------------
// 站点迁移步骤指引（离线文案，不联网）
// ---------------------------------------------------------------------------

/** 返回某个站点的离线迁移步骤；未知 key 回退到通用流程。 */
export function siteGuide(key: string): string {
  if (key === 'discord') {
    return t('Discord：用户设置 → 我的账号 → 启用双重认证；Steam：账户明细 → 管理 Steam Guard → 重新配置。\n迁移后保存恢复码，并用新码退出重登验证。');
  }
  if (key === 'github') {
    return t('GitHub：头像 → Settings → Password and authentication → Two-factor authentication。\n若已启用：先关闭（需要验证码或恢复码）→ 重新启用 → 用 TauthH 扫码。\n务必保存新的恢复码（Recovery codes）。');
  }
  if (key === 'gitlab') {
    return t('GitLab：头像 → Edit profile → Account → Two-Factor Authentication。\n重新注册验证器并用 TauthH 扫码，保存恢复码。');
  }
  if (key === 'npm') {
    return t('npm 网站：Account Settings → Two-Factor Authentication。\n重新配置 TOTP 验证器，保存恢复码。');
  }
  if (key === 'cloudflare') {
    return t('Cloudflare Dashboard：My Profile → Authentication → Two-Factor Authentication。\n重新配置验证器，保存备用码。');
  }
  if (key === 'aws') {
    return t('AWS Console：右上角账号名 → Security credentials → MFA。\n优先"添加新验证器"，用 TauthH 扫码并验证后，再删除旧设备，降低锁号风险。');
  }
  if (key === 'gcp') {
    return t('Google Cloud 使用 Google 账号的两步验证；若为 Cloud Identity/Workspace，可能在管理后台重置 MFA。\n先确认管理员通道与备用码。');
  }
  if (key === 'azure') {
    return t('Microsoft 账号：安全 → 高级安全选项 → 添加新的登录方式；企业账号通常访问 aka.ms/mysecurityinfo。\n按公司策略操作。');
  }
  if (key === 'domain') {
    return t('域名/DNS/VPS 服务商控制台 → 账号安全 → 两步验证。\n重新绑定验证器并保存恢复码，避免影响域名解析与服务器。');
  }
  if (key === 'openai') {
    return t('OpenAI 平台：Settings → Security → Two-factor authentication。\n重新配置并保存恢复码；该账号可能绑定支付，建议先备份恢复码再操作。');
  }
  if (key === 'anthropic') {
    return t('Claude/Anthropic：Settings → Security → Two-factor authentication。\n重新配置验证器并保存恢复码。');
  }
  if (key === 'google') {
    return t('Google 账号：安全性 → 两步验证。\n操作前确认备用码与备用手机号可用；重新选择"身份验证器"并用 TauthH 扫码。');
  }
  if (key === 'microsoft') {
    return t('Microsoft 账号：安全 → 高级安全选项 → 添加新的登录方式 → 身份验证器应用。\n企业账号需按公司 IT 策略操作。');
  }
  if (key === 'apple') {
    return t('Apple ID 不使用 TOTP：它依赖受信任设备与受信任电话号码。\n换机前确认受信任号码可用，并保存 Apple ID 恢复密钥（如有）。');
  }
  if (key === 'huawei') {
    return t('华为账号：账号安全 → 两步验证。\n按页面提示重新绑定验证器，保存相关凭据。');
  }
  if (key === 'bank') {
    return t('网银/券商：安全中心 → 动态口令/验证器。\n不同银行流程差异大，建议按客服指引操作，分 2–3 天做，避免风控。');
  }
  if (key === 'paypal') {
    return t('PayPal：设置 → 安全 → 两步验证。\n重新设置验证器并保存备用码。');
  }
  if (key === 'exchange') {
    return t('交易所：安全设置 → 谷歌验证器/双重验证。\n重新绑定后可能有风控审核期；不要同一天操作多个交易平台。');
  }
  if (key === 'sso') {
    return t('公司 SSO（Entra ID / Okta 等）一般不允许自助重置 MFA。\n先联系 IT 管理员获取重新注册链接或临时访问方式。');
  }
  if (key === 'server') {
    return t('服务器/运维账号：优先使用独立认证器或硬件密钥。\n迁移前确认不会影响生产环境，并保留管理员应急通道。');
  }
  return t('通用步骤：旧 iPhone 打开 Authy 生成验证码 → 登录站点 → 安全设置 → 关闭两步验证 → 立即重新开启 → 用 TauthH 扫一扫 → 用新码完成验证 → 保存恢复码。');
}
