// 由 tools/gen_brand_icons.mjs 生成，请勿手改。
// 图标来源：Simple Icons（CC0）与 Iconify 开源图标集；品牌商标归各自所有者，仅用于服务识别。

export interface BrandBadge {
  icon: Resource;
  color: string;
  tint: boolean;
}

interface BrandRule {
  tokens: string[];
  icon: Resource;
  color: string;
  tint: boolean;
}

const BRAND_RULES: BrandRule[] = [
  { tokens: ['googlecloud', 'gcp', '谷歌云'], icon: $r('app.media.ic_brand_googlecloud'), color: '#4285F4', tint: true },
  { tokens: ['azure', 'microsoftazure', '微软云'], icon: $r('app.media.ic_brand_microsoftazure'), color: '#0078D4', tint: true },
  { tokens: ['aws', 'amazonwebservices', '亚马逊云'], icon: $r('app.media.ic_brand_amazonwebservices'), color: '#FF9900', tint: true },
  { tokens: ['alibabacloud', 'aliyun', '阿里云', '万网'], icon: $r('app.media.ic_brand_alibabacloud'), color: '#FF6A00', tint: true },
  { tokens: ['tencentcloud', '腾讯云', 'qcloud', 'dnspod', '腾讯云dnspod'], icon: $r('app.media.ic_brand_tencentcloud'), color: '#0052D9', tint: true },
  { tokens: ['volcengine', '火山引擎', 'bytedance', '字节跳动'], icon: $r('app.media.ic_brand_volcengine'), color: '#1664FF', tint: true },
  { tokens: ['qiniu', '七牛云', '七牛'], icon: $r('app.media.ic_brand_qiniu'), color: '#06AEEF', tint: true },
  { tokens: ['microsoft', '微软', 'outlook', 'office365', 'microsoft365', 'onedrive', 'hotmail'], icon: $r('app.media.ic_brand_microsoft'), color: '#5E5E5E', tint: true },
  { tokens: ['youtube'], icon: $r('app.media.ic_brand_youtube'), color: '#FF0000', tint: true },
  { tokens: ['google', '谷歌', 'gmail', 'youtube', 'googleworkspace', '谷歌账号'], icon: $r('app.media.ic_brand_google'), color: '#4285F4', tint: true },
  { tokens: ['amazon', '亚马逊'], icon: $r('app.media.ic_brand_amazon'), color: '#FF9900', tint: true },
  { tokens: ['openai', 'chatgpt'], icon: $r('app.media.ic_brand_openai'), color: '#10A37F', tint: true },
  { tokens: ['anthropic', 'claude'], icon: $r('app.media.ic_brand_anthropic'), color: '#191919', tint: true },
  { tokens: ['github', 'githubcom'], icon: $r('app.media.ic_brand_github'), color: '#181717', tint: true },
  { tokens: ['gitlab'], icon: $r('app.media.ic_brand_gitlab'), color: '#FC6D26', tint: true },
  { tokens: ['bitbucket'], icon: $r('app.media.ic_brand_bitbucket'), color: '#0052CC', tint: true },
  { tokens: ['gitee', '码云'], icon: $r('app.media.ic_brand_gitee'), color: '#C71D23', tint: true },
  { tokens: ['docker'], icon: $r('app.media.ic_brand_docker'), color: '#2496ED', tint: true },
  { tokens: ['npm', 'nodepackagemanager'], icon: $r('app.media.ic_brand_npm'), color: '#CB3837', tint: true },
  { tokens: ['pypi', 'pythonpackageindex'], icon: $r('app.media.ic_brand_pypi'), color: '#3775A9', tint: true },
  { tokens: ['cloudflare'], icon: $r('app.media.ic_brand_cloudflare'), color: '#F38020', tint: true },
  { tokens: ['digitalocean'], icon: $r('app.media.ic_brand_digitalocean'), color: '#0080FF', tint: true },
  { tokens: ['akamai', 'linode'], icon: $r('app.media.ic_brand_akamai'), color: '#0096D6', tint: true },
  { tokens: ['vultr'], icon: $r('app.media.ic_brand_vultr'), color: '#007BFC', tint: true },
  { tokens: ['vercel'], icon: $r('app.media.ic_brand_vercel'), color: '#000000', tint: true },
  { tokens: ['netlify'], icon: $r('app.media.ic_brand_netlify'), color: '#00C7B7', tint: true },
  { tokens: ['heroku'], icon: $r('app.media.ic_brand_heroku'), color: '#430098', tint: true },
  { tokens: ['mongodb', 'mongo'], icon: $r('app.media.ic_brand_mongodb'), color: '#47A248', tint: true },
  { tokens: ['redis'], icon: $r('app.media.ic_brand_redis'), color: '#FF4438', tint: true },
  { tokens: ['grafana'], icon: $r('app.media.ic_brand_grafana'), color: '#F46800', tint: true },
  { tokens: ['portainer'], icon: $r('app.media.ic_brand_portainer'), color: '#13BEF9', tint: true },
  { tokens: ['proxmox', 'pve'], icon: $r('app.media.ic_brand_proxmox'), color: '#E57000', tint: true },
  { tokens: ['nextcloud'], icon: $r('app.media.ic_brand_nextcloud'), color: '#0082C9', tint: true },
  { tokens: ['ubiquiti', 'unifi', '优倍快'], icon: $r('app.media.ic_brand_ubiquiti'), color: '#0559C9', tint: true },
  { tokens: ['truenas', 'freenas'], icon: $r('app.media.ic_brand_truenas'), color: '#0095D5', tint: true },
  { tokens: ['jetbrains', 'intellij', 'webstorm', 'pycharm'], icon: $r('app.media.ic_brand_jetbrains'), color: '#000000', tint: true },
  { tokens: ['huggingface'], icon: $r('app.media.ic_brand_huggingface'), color: '#B8860B', tint: true },
  { tokens: ['figma'], icon: $r('app.media.ic_brand_figma'), color: '#F24E1E', tint: true },
  { tokens: ['notion'], icon: $r('app.media.ic_brand_notion'), color: '#000000', tint: true },
  { tokens: ['slack'], icon: $r('app.media.ic_brand_slack'), color: '#4A154B', tint: true },
  { tokens: ['discord'], icon: $r('app.media.ic_brand_discord'), color: '#5865F2', tint: true },
  { tokens: ['telegram'], icon: $r('app.media.ic_brand_telegram'), color: '#26A5E4', tint: true },
  { tokens: ['twitter', 'xcorp'], icon: $r('app.media.ic_brand_x'), color: '#000000', tint: true },
  { tokens: ['facebook', '脸书'], icon: $r('app.media.ic_brand_facebook'), color: '#0866FF', tint: true },
  { tokens: ['instagram'], icon: $r('app.media.ic_brand_instagram'), color: '#FF0069', tint: true },
  { tokens: ['reddit'], icon: $r('app.media.ic_brand_reddit'), color: '#FF4500', tint: true },
  { tokens: ['linkedin', '领英'], icon: $r('app.media.ic_brand_linkedin'), color: '#0A66C2', tint: true },
  { tokens: ['tiktok', 'douyin', '抖音'], icon: $r('app.media.ic_brand_tiktok'), color: '#000000', tint: true },
  { tokens: ['twitch'], icon: $r('app.media.ic_brand_twitch'), color: '#9146FF', tint: true },
  { tokens: ['dropbox'], icon: $r('app.media.ic_brand_dropbox'), color: '#0061FF', tint: true },
  { tokens: ['evernote', '印象笔记'], icon: $r('app.media.ic_brand_evernote'), color: '#00A82D', tint: true },
  { tokens: ['todoist'], icon: $r('app.media.ic_brand_todoist'), color: '#E44332', tint: true },
  { tokens: ['asana'], icon: $r('app.media.ic_brand_asana'), color: '#F06A6A', tint: true },
  { tokens: ['trello'], icon: $r('app.media.ic_brand_trello'), color: '#0052CC', tint: true },
  { tokens: ['atlassian'], icon: $r('app.media.ic_brand_atlassian'), color: '#0052CC', tint: true },
  { tokens: ['jira'], icon: $r('app.media.ic_brand_jira'), color: '#0052CC', tint: true },
  { tokens: ['zoom'], icon: $r('app.media.ic_brand_zoom'), color: '#0B5CFF', tint: false },
  { tokens: ['canva'], icon: $r('app.media.ic_brand_canva'), color: '#00C4CC', tint: false },
  { tokens: ['paypal', '贝宝'], icon: $r('app.media.ic_brand_paypal'), color: '#002991', tint: true },
  { tokens: ['stripe'], icon: $r('app.media.ic_brand_stripe'), color: '#635BFF', tint: true },
  { tokens: ['shopify'], icon: $r('app.media.ic_brand_shopify'), color: '#7AB55C', tint: true },
  { tokens: ['etsy'], icon: $r('app.media.ic_brand_etsy'), color: '#F16521', tint: true },
  { tokens: ['binance', '币安'], icon: $r('app.media.ic_brand_binance'), color: '#F0B90B', tint: true },
  { tokens: ['coinbase'], icon: $r('app.media.ic_brand_coinbase'), color: '#0052FF', tint: false },
  { tokens: ['okx', '欧易'], icon: $r('app.media.ic_brand_okx'), color: '#000000', tint: false },
  { tokens: ['kucoin'], icon: $r('app.media.ic_brand_kucoin'), color: '#01BC8D', tint: true },
  { tokens: ['kraken'], icon: $r('app.media.ic_brand_kraken'), color: '#5741D9', tint: true },
  { tokens: ['metamask', '小狐狸钱包'], icon: $r('app.media.ic_brand_metamask'), color: '#F6851B', tint: true },
  { tokens: ['wise', 'transferwise'], icon: $r('app.media.ic_brand_wise'), color: '#163300', tint: true },
  { tokens: ['revolut'], icon: $r('app.media.ic_brand_revolut'), color: '#191C1F', tint: true },
  { tokens: ['n26'], icon: $r('app.media.ic_brand_n26'), color: '#48AC98', tint: true },
  { tokens: ['monzo'], icon: $r('app.media.ic_brand_monzo'), color: '#14233C', tint: true },
  { tokens: ['proton', 'protonmail'], icon: $r('app.media.ic_brand_proton'), color: '#6D4AFF', tint: true },
  { tokens: ['fastmail'], icon: $r('app.media.ic_brand_fastmail'), color: '#1D6FF2', tint: true },
  { tokens: ['yahoo', '雅虎'], icon: $r('app.media.ic_brand_yahoo'), color: '#6001D2', tint: true },
  { tokens: ['steam'], icon: $r('app.media.ic_brand_steam'), color: '#000000', tint: true },
  { tokens: ['epicgames'], icon: $r('app.media.ic_brand_epicgames'), color: '#313131', tint: true },
  { tokens: ['playstation', 'psn'], icon: $r('app.media.ic_brand_playstation'), color: '#0070D1', tint: true },
  { tokens: ['xbox'], icon: $r('app.media.ic_brand_xbox'), color: '#107C10', tint: true },
  { tokens: ['nintendo', '任天堂', 'switch'], icon: $r('app.media.ic_brand_nintendo'), color: '#E60012', tint: true },
  { tokens: ['riotgames', '英雄联盟'], icon: $r('app.media.ic_brand_riotgames'), color: '#EB0029', tint: true },
  { tokens: ['ubisoft', '育碧'], icon: $r('app.media.ic_brand_ubisoft'), color: '#000000', tint: true },
  { tokens: ['eaapp', 'eacom', 'electronicarts', 'origin'], icon: $r('app.media.ic_brand_ea'), color: '#000000', tint: true },
  { tokens: ['battlenet', 'battledotnet', 'blizzard', '暴雪'], icon: $r('app.media.ic_brand_battledotnet'), color: '#4381C3', tint: true },
  { tokens: ['roblox', '罗布乐思'], icon: $r('app.media.ic_brand_roblox'), color: '#000000', tint: true },
  { tokens: ['nordvpn'], icon: $r('app.media.ic_brand_nordvpn'), color: '#4687FF', tint: true },
  { tokens: ['expressvpn'], icon: $r('app.media.ic_brand_expressvpn'), color: '#DA3940', tint: true },
  { tokens: ['surfshark'], icon: $r('app.media.ic_brand_surfshark'), color: '#1EBFBF', tint: true },
  { tokens: ['mullvad'], icon: $r('app.media.ic_brand_mullvad'), color: '#294D73', tint: true },
  { tokens: ['bitwarden'], icon: $r('app.media.ic_brand_bitwarden'), color: '#175DDC', tint: true },
  { tokens: ['1password', 'onepassword'], icon: $r('app.media.ic_brand_1password'), color: '#145FE4', tint: true },
  { tokens: ['lastpass'], icon: $r('app.media.ic_brand_lastpass'), color: '#D32D27', tint: true },
  { tokens: ['dashlane'], icon: $r('app.media.ic_brand_dashlane'), color: '#0E353D', tint: true },
  { tokens: ['keepassxc', 'keepass'], icon: $r('app.media.ic_brand_keepassxc'), color: '#6CAC4D', tint: true },
  { tokens: ['sspai', '少数派'], icon: $r('app.media.ic_brand_sspai'), color: '#E60012', tint: false },
  { tokens: ['nutstore', '坚果云'], icon: $r('app.media.ic_brand_nutstore'), color: '#2FB66B', tint: false },
  { tokens: ['feishu', 'lark', '飞书'], icon: $r('app.media.ic_brand_feishu'), color: '#3370FF', tint: false },
  { tokens: ['ucloud', '优刻得'], icon: $r('app.media.ic_brand_ucloud'), color: '#0066CC', tint: false },
  { tokens: ['qingcloud', '青云'], icon: $r('app.media.ic_brand_qingcloud'), color: '#00A6D6', tint: false },
  { tokens: ['kingsoftcloud', 'ksyun', '金山云'], icon: $r('app.media.ic_brand_kingsoftcloud'), color: '#1E6FFF', tint: false },
  { tokens: ['trustwallet', '信任钱包'], icon: $r('app.media.ic_brand_trustwallet'), color: '#3375BB', tint: false },
  { tokens: ['gateio', '芝麻开门'], icon: $r('app.media.ic_brand_gateio'), color: '#2354E6', tint: false },
  { tokens: ['baidu', '百度', '百度智能云', '百度云'], icon: $r('app.media.ic_brand_baidu'), color: '#2932E1', tint: true },
  { tokens: ['huaweicloud', '华为云'], icon: $r('app.media.ic_brand_huaweicloud'), color: '#C7000B', tint: true },
  { tokens: ['huawei', '华为', '华为云', 'huaweicloud', '华为账号'], icon: $r('app.media.ic_brand_huawei'), color: '#FF0000', tint: true },
  { tokens: ['xiaomi', '小米', '小米账号', 'micom'], icon: $r('app.media.ic_brand_xiaomi'), color: '#FF6900', tint: true },
  { tokens: ['bilibili', '哔哩哔哩', 'b站', 'bili'], icon: $r('app.media.ic_brand_bilibili'), color: '#00A1D6', tint: true },
  { tokens: ['weibo', '微博', '新浪微博', 'sinaweibo'], icon: $r('app.media.ic_brand_sinaweibo'), color: '#E6162D', tint: true },
  { tokens: ['zhihu', '知乎'], icon: $r('app.media.ic_brand_zhihu'), color: '#0084FF', tint: true },
  { tokens: ['douban', '豆瓣'], icon: $r('app.media.ic_brand_douban'), color: '#2D963D', tint: true },
  { tokens: ['juejin', '掘金'], icon: $r('app.media.ic_brand_juejin'), color: '#007FFF', tint: true },
  { tokens: ['v2ex'], icon: $r('app.media.ic_brand_v2ex'), color: '#1F1F1F', tint: true },
  { tokens: ['wechat', 'weixin', '微信'], icon: $r('app.media.ic_brand_wechat'), color: '#07C160', tint: true },
  { tokens: ['qq', 'qq邮箱', '腾讯qq', 'tencentqq'], icon: $r('app.media.ic_brand_qq'), color: '#1EBAFC', tint: true },
  { tokens: ['alipay', '支付宝'], icon: $r('app.media.ic_brand_alipay'), color: '#1677FF', tint: true },
  { tokens: ['taobao', '淘宝', 'tmall', '天猫', 'alibaba', '阿里巴巴'], icon: $r('app.media.ic_brand_taobao'), color: '#E94F20', tint: true },
  { tokens: ['pinduoduo', '拼多多', 'pdd'], icon: $r('app.media.ic_brand_pinduoduo'), color: '#E02E24', tint: true },
  { tokens: ['yuque', '语雀'], icon: $r('app.media.ic_brand_yuque'), color: '#25B864', tint: true },
  { tokens: ['dingtalk', '钉钉'], icon: $r('app.media.ic_brand_dingtalk'), color: '#007FFF', tint: true },
  { tokens: ['namesilo'], icon: $r('app.media.ic_brand_namesilo'), color: '#031B4E', tint: true },
  { tokens: ['hostinger'], icon: $r('app.media.ic_brand_hostinger'), color: '#673DE6', tint: true },
];

function compactBrandText(value: string): string {
  let out: string = '';
  const lower: string = value.toLowerCase();
  for (let i = 0; i < lower.length; i++) {
    const code: number = lower.charCodeAt(i);
    if ((code >= 48 && code <= 57) || (code >= 97 && code <= 122) || (code >= 0x4e00 && code <= 0x9fff)) {
      out = out + lower.charAt(i);
    }
  }
  return out;
}

function matchBrandRule(hay: string): BrandBadge | null {
  if (hay.length === 0) {
    return null;
  }
  for (let i = 0; i < BRAND_RULES.length; i++) {
    const rule: BrandRule = BRAND_RULES[i];
    for (let j = 0; j < rule.tokens.length; j++) {
      if (hay.indexOf(rule.tokens[j]) >= 0) {
        const badge: BrandBadge = { icon: rule.icon, color: rule.color, tint: rule.tint };
        return badge;
      }
    }
  }
  return null;
}

/** 站点名优先匹配，账号名（含邮箱域名）兜底；匹配不到返回 null（界面回退为首字母头像）。 */
export function brandBadgeFor(issuer: string, account: string): BrandBadge | null {
  const byIssuer: BrandBadge | null = matchBrandRule(compactBrandText(issuer));
  if (byIssuer !== null) {
    return byIssuer;
  }
  return matchBrandRule(compactBrandText(account));
}
