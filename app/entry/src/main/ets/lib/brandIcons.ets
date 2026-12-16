// 由 tools/gen_brand_icons.mjs 生成，请勿手改。
// 图标来源：Simple Icons（CC0）与 Iconify 开源图标集；品牌商标归各自所有者，仅用于服务识别。

export interface BrandBadge {
  icon: Resource;
  color: Resource;
  tint: boolean;
}

export interface BrandOption {
  key: string;
  name: string;
  tokens: string[];
  icon: Resource;
  color: Resource;
  tint: boolean;
}

interface BrandRule {
  tokens: string[];
  icon: Resource;
  color: Resource;
  tint: boolean;
}

const BRAND_RULES: BrandRule[] = [
  { tokens: ['googlecloud', 'gcp', '谷歌云'], icon: $r('app.media.ic_brand_googlecloud'), color: $r('app.color.brand_ink_googlecloud'), tint: true },
  { tokens: ['azure', 'microsoftazure', '微软云'], icon: $r('app.media.ic_brand_microsoftazure'), color: $r('app.color.brand_ink_microsoftazure'), tint: true },
  { tokens: ['aws', 'amazonwebservices', '亚马逊云'], icon: $r('app.media.ic_brand_amazonwebservices'), color: $r('app.color.brand_ink_amazonwebservices'), tint: true },
  { tokens: ['alibabacloud', 'aliyun', '阿里云', '万网'], icon: $r('app.media.ic_brand_alibabacloud'), color: $r('app.color.brand_ink_alibabacloud'), tint: true },
  { tokens: ['tencentcloud', '腾讯云', 'qcloud', 'dnspod', '腾讯云dnspod'], icon: $r('app.media.ic_brand_tencentcloud'), color: $r('app.color.brand_ink_tencentcloud'), tint: true },
  { tokens: ['volcengine', '火山引擎', 'bytedance', '字节跳动'], icon: $r('app.media.ic_brand_volcengine'), color: $r('app.color.brand_ink_volcengine'), tint: true },
  { tokens: ['qiniu', '七牛云', '七牛'], icon: $r('app.media.ic_brand_qiniu'), color: $r('app.color.brand_ink_qiniu'), tint: true },
  { tokens: ['microsoft', '微软', 'outlook', 'office365', 'microsoft365', 'onedrive', 'hotmail'], icon: $r('app.media.ic_brand_microsoft'), color: $r('app.color.brand_ink_microsoft'), tint: true },
  { tokens: ['youtube'], icon: $r('app.media.ic_brand_youtube'), color: $r('app.color.brand_ink_youtube'), tint: true },
  { tokens: ['google', '谷歌', 'gmail', 'youtube', 'googleworkspace', '谷歌账号'], icon: $r('app.media.ic_brand_google'), color: $r('app.color.brand_ink_google'), tint: true },
  { tokens: ['amazon', '亚马逊'], icon: $r('app.media.ic_brand_amazon'), color: $r('app.color.brand_ink_amazon'), tint: true },
  { tokens: ['openai', 'chatgpt'], icon: $r('app.media.ic_brand_openai'), color: $r('app.color.brand_ink_openai'), tint: true },
  { tokens: ['anthropic', 'claude'], icon: $r('app.media.ic_brand_anthropic'), color: $r('app.color.brand_ink_anthropic'), tint: true },
  { tokens: ['github', 'githubcom'], icon: $r('app.media.ic_brand_github'), color: $r('app.color.brand_ink_github'), tint: true },
  { tokens: ['gitlab', 'gitlabcom'], icon: $r('app.media.ic_brand_gitlab'), color: $r('app.color.brand_ink_gitlab'), tint: true },
  { tokens: ['bitbucket'], icon: $r('app.media.ic_brand_bitbucket'), color: $r('app.color.brand_ink_bitbucket'), tint: true },
  { tokens: ['gitee', '码云', 'giteecom'], icon: $r('app.media.ic_brand_gitee'), color: $r('app.color.brand_ink_gitee'), tint: true },
  { tokens: ['forgejo', 'forgejoorg'], icon: $r('app.media.ic_brand_forgejo'), color: $r('app.color.brand_ink_forgejo'), tint: true },
  { tokens: ['docker'], icon: $r('app.media.ic_brand_docker'), color: $r('app.color.brand_ink_docker'), tint: true },
  { tokens: ['npm', 'nodepackagemanager'], icon: $r('app.media.ic_brand_npm'), color: $r('app.color.brand_ink_npm'), tint: true },
  { tokens: ['pypi', 'pythonpackageindex'], icon: $r('app.media.ic_brand_pypi'), color: $r('app.color.brand_ink_pypi'), tint: true },
  { tokens: ['cloudflare'], icon: $r('app.media.ic_brand_cloudflare'), color: $r('app.color.brand_ink_cloudflare'), tint: true },
  { tokens: ['digitalocean'], icon: $r('app.media.ic_brand_digitalocean'), color: $r('app.color.brand_ink_digitalocean'), tint: true },
  { tokens: ['akamai', 'linode'], icon: $r('app.media.ic_brand_akamai'), color: $r('app.color.brand_ink_akamai'), tint: true },
  { tokens: ['vultr'], icon: $r('app.media.ic_brand_vultr'), color: $r('app.color.brand_ink_vultr'), tint: true },
  { tokens: ['vercel'], icon: $r('app.media.ic_brand_vercel'), color: $r('app.color.brand_ink_vercel'), tint: true },
  { tokens: ['netlify'], icon: $r('app.media.ic_brand_netlify'), color: $r('app.color.brand_ink_netlify'), tint: true },
  { tokens: ['heroku'], icon: $r('app.media.ic_brand_heroku'), color: $r('app.color.brand_ink_heroku'), tint: true },
  { tokens: ['mongodb', 'mongo'], icon: $r('app.media.ic_brand_mongodb'), color: $r('app.color.brand_ink_mongodb'), tint: true },
  { tokens: ['redis'], icon: $r('app.media.ic_brand_redis'), color: $r('app.color.brand_ink_redis'), tint: true },
  { tokens: ['grafana'], icon: $r('app.media.ic_brand_grafana'), color: $r('app.color.brand_ink_grafana'), tint: true },
  { tokens: ['portainer'], icon: $r('app.media.ic_brand_portainer'), color: $r('app.color.brand_ink_portainer'), tint: true },
  { tokens: ['proxmox', 'pve'], icon: $r('app.media.ic_brand_proxmox'), color: $r('app.color.brand_ink_proxmox'), tint: true },
  { tokens: ['nextcloud'], icon: $r('app.media.ic_brand_nextcloud'), color: $r('app.color.brand_ink_nextcloud'), tint: true },
  { tokens: ['ubiquiti', 'unifi', '优倍快'], icon: $r('app.media.ic_brand_ubiquiti'), color: $r('app.color.brand_ink_ubiquiti'), tint: true },
  { tokens: ['truenas', 'freenas'], icon: $r('app.media.ic_brand_truenas'), color: $r('app.color.brand_ink_truenas'), tint: true },
  { tokens: ['jetbrains', 'intellij', 'webstorm', 'pycharm'], icon: $r('app.media.ic_brand_jetbrains'), color: $r('app.color.brand_ink_jetbrains'), tint: true },
  { tokens: ['huggingface'], icon: $r('app.media.ic_brand_huggingface'), color: $r('app.color.brand_ink_huggingface'), tint: true },
  { tokens: ['figma'], icon: $r('app.media.ic_brand_figma'), color: $r('app.color.brand_ink_figma'), tint: true },
  { tokens: ['notion'], icon: $r('app.media.ic_brand_notion'), color: $r('app.color.brand_ink_notion'), tint: true },
  { tokens: ['slack'], icon: $r('app.media.ic_brand_slack'), color: $r('app.color.brand_ink_slack'), tint: true },
  { tokens: ['discord'], icon: $r('app.media.ic_brand_discord'), color: $r('app.color.brand_ink_discord'), tint: true },
  { tokens: ['telegram'], icon: $r('app.media.ic_brand_telegram'), color: $r('app.color.brand_ink_telegram'), tint: true },
  { tokens: ['x', 'twitter', '推特', 'xcorp'], icon: $r('app.media.ic_brand_x'), color: $r('app.color.brand_ink_x'), tint: true },
  { tokens: ['facebook', '脸书'], icon: $r('app.media.ic_brand_facebook'), color: $r('app.color.brand_ink_facebook'), tint: true },
  { tokens: ['instagram'], icon: $r('app.media.ic_brand_instagram'), color: $r('app.color.brand_ink_instagram'), tint: true },
  { tokens: ['reddit'], icon: $r('app.media.ic_brand_reddit'), color: $r('app.color.brand_ink_reddit'), tint: true },
  { tokens: ['linkedin', '领英'], icon: $r('app.media.ic_brand_linkedin'), color: $r('app.color.brand_ink_linkedin'), tint: true },
  { tokens: ['tiktok', 'douyin', '抖音'], icon: $r('app.media.ic_brand_tiktok'), color: $r('app.color.brand_ink_tiktok'), tint: true },
  { tokens: ['twitch'], icon: $r('app.media.ic_brand_twitch'), color: $r('app.color.brand_ink_twitch'), tint: true },
  { tokens: ['dropbox'], icon: $r('app.media.ic_brand_dropbox'), color: $r('app.color.brand_ink_dropbox'), tint: true },
  { tokens: ['evernote', '印象笔记'], icon: $r('app.media.ic_brand_evernote'), color: $r('app.color.brand_ink_evernote'), tint: true },
  { tokens: ['todoist'], icon: $r('app.media.ic_brand_todoist'), color: $r('app.color.brand_ink_todoist'), tint: true },
  { tokens: ['asana'], icon: $r('app.media.ic_brand_asana'), color: $r('app.color.brand_ink_asana'), tint: true },
  { tokens: ['trello'], icon: $r('app.media.ic_brand_trello'), color: $r('app.color.brand_ink_trello'), tint: true },
  { tokens: ['atlassian'], icon: $r('app.media.ic_brand_atlassian'), color: $r('app.color.brand_ink_atlassian'), tint: true },
  { tokens: ['jira'], icon: $r('app.media.ic_brand_jira'), color: $r('app.color.brand_ink_jira'), tint: true },
  { tokens: ['zoom'], icon: $r('app.media.ic_brand_zoom'), color: $r('app.color.brand_ink_zoom'), tint: false },
  { tokens: ['canva'], icon: $r('app.media.ic_brand_canva'), color: $r('app.color.brand_ink_canva'), tint: false },
  { tokens: ['paypal', '贝宝'], icon: $r('app.media.ic_brand_paypal'), color: $r('app.color.brand_ink_paypal'), tint: true },
  { tokens: ['stripe'], icon: $r('app.media.ic_brand_stripe'), color: $r('app.color.brand_ink_stripe'), tint: true },
  { tokens: ['shopify'], icon: $r('app.media.ic_brand_shopify'), color: $r('app.color.brand_ink_shopify'), tint: true },
  { tokens: ['etsy'], icon: $r('app.media.ic_brand_etsy'), color: $r('app.color.brand_ink_etsy'), tint: true },
  { tokens: ['binance', '币安'], icon: $r('app.media.ic_brand_binance'), color: $r('app.color.brand_ink_binance'), tint: true },
  { tokens: ['coinbase'], icon: $r('app.media.ic_brand_coinbase'), color: $r('app.color.brand_ink_coinbase'), tint: false },
  { tokens: ['okx', '欧易'], icon: $r('app.media.ic_brand_okx'), color: $r('app.color.brand_ink_okx'), tint: false },
  { tokens: ['kucoin'], icon: $r('app.media.ic_brand_kucoin'), color: $r('app.color.brand_ink_kucoin'), tint: true },
  { tokens: ['kraken'], icon: $r('app.media.ic_brand_kraken'), color: $r('app.color.brand_ink_kraken'), tint: true },
  { tokens: ['metamask', '小狐狸钱包'], icon: $r('app.media.ic_brand_metamask'), color: $r('app.color.brand_ink_metamask'), tint: true },
  { tokens: ['wise', 'transferwise'], icon: $r('app.media.ic_brand_wise'), color: $r('app.color.brand_ink_wise'), tint: true },
  { tokens: ['revolut'], icon: $r('app.media.ic_brand_revolut'), color: $r('app.color.brand_ink_revolut'), tint: true },
  { tokens: ['n26'], icon: $r('app.media.ic_brand_n26'), color: $r('app.color.brand_ink_n26'), tint: true },
  { tokens: ['monzo'], icon: $r('app.media.ic_brand_monzo'), color: $r('app.color.brand_ink_monzo'), tint: true },
  { tokens: ['proton', 'protonmail'], icon: $r('app.media.ic_brand_proton'), color: $r('app.color.brand_ink_proton'), tint: true },
  { tokens: ['fastmail'], icon: $r('app.media.ic_brand_fastmail'), color: $r('app.color.brand_ink_fastmail'), tint: true },
  { tokens: ['yahoo', '雅虎'], icon: $r('app.media.ic_brand_yahoo'), color: $r('app.color.brand_ink_yahoo'), tint: true },
  { tokens: ['steam'], icon: $r('app.media.ic_brand_steam'), color: $r('app.color.brand_ink_steam'), tint: true },
  { tokens: ['epicgames'], icon: $r('app.media.ic_brand_epicgames'), color: $r('app.color.brand_ink_epicgames'), tint: true },
  { tokens: ['playstation', 'psn'], icon: $r('app.media.ic_brand_playstation'), color: $r('app.color.brand_ink_playstation'), tint: true },
  { tokens: ['xbox'], icon: $r('app.media.ic_brand_xbox'), color: $r('app.color.brand_ink_xbox'), tint: true },
  { tokens: ['nintendo', '任天堂', 'switch'], icon: $r('app.media.ic_brand_nintendo'), color: $r('app.color.brand_ink_nintendo'), tint: true },
  { tokens: ['riotgames', '英雄联盟'], icon: $r('app.media.ic_brand_riotgames'), color: $r('app.color.brand_ink_riotgames'), tint: true },
  { tokens: ['ubisoft', '育碧'], icon: $r('app.media.ic_brand_ubisoft'), color: $r('app.color.brand_ink_ubisoft'), tint: true },
  { tokens: ['eaapp', 'eacom', 'electronicarts', 'origin'], icon: $r('app.media.ic_brand_ea'), color: $r('app.color.brand_ink_ea'), tint: true },
  { tokens: ['battlenet', 'battledotnet', 'blizzard', '暴雪'], icon: $r('app.media.ic_brand_battledotnet'), color: $r('app.color.brand_ink_battledotnet'), tint: true },
  { tokens: ['roblox', '罗布乐思'], icon: $r('app.media.ic_brand_roblox'), color: $r('app.color.brand_ink_roblox'), tint: true },
  { tokens: ['nordvpn'], icon: $r('app.media.ic_brand_nordvpn'), color: $r('app.color.brand_ink_nordvpn'), tint: true },
  { tokens: ['expressvpn'], icon: $r('app.media.ic_brand_expressvpn'), color: $r('app.color.brand_ink_expressvpn'), tint: true },
  { tokens: ['surfshark'], icon: $r('app.media.ic_brand_surfshark'), color: $r('app.color.brand_ink_surfshark'), tint: true },
  { tokens: ['mullvad'], icon: $r('app.media.ic_brand_mullvad'), color: $r('app.color.brand_ink_mullvad'), tint: true },
  { tokens: ['bitwarden'], icon: $r('app.media.ic_brand_bitwarden'), color: $r('app.color.brand_ink_bitwarden'), tint: true },
  { tokens: ['1password', 'onepassword'], icon: $r('app.media.ic_brand_1password'), color: $r('app.color.brand_ink_1password'), tint: true },
  { tokens: ['lastpass'], icon: $r('app.media.ic_brand_lastpass'), color: $r('app.color.brand_ink_lastpass'), tint: true },
  { tokens: ['dashlane'], icon: $r('app.media.ic_brand_dashlane'), color: $r('app.color.brand_ink_dashlane'), tint: true },
  { tokens: ['keepassxc', 'keepass'], icon: $r('app.media.ic_brand_keepassxc'), color: $r('app.color.brand_ink_keepassxc'), tint: true },
  { tokens: ['sspai', '少数派'], icon: $r('app.media.ic_brand_sspai'), color: $r('app.color.brand_ink_sspai'), tint: false },
  { tokens: ['nutstore', '坚果云'], icon: $r('app.media.ic_brand_nutstore'), color: $r('app.color.brand_ink_nutstore'), tint: false },
  { tokens: ['feishu', 'lark', '飞书'], icon: $r('app.media.ic_brand_feishu'), color: $r('app.color.brand_ink_feishu'), tint: false },
  { tokens: ['ucloud', '优刻得'], icon: $r('app.media.ic_brand_ucloud'), color: $r('app.color.brand_ink_ucloud'), tint: false },
  { tokens: ['qingcloud', '青云'], icon: $r('app.media.ic_brand_qingcloud'), color: $r('app.color.brand_ink_qingcloud'), tint: false },
  { tokens: ['kingsoftcloud', 'ksyun', '金山云'], icon: $r('app.media.ic_brand_kingsoftcloud'), color: $r('app.color.brand_ink_kingsoftcloud'), tint: false },
  { tokens: ['trustwallet', '信任钱包'], icon: $r('app.media.ic_brand_trustwallet'), color: $r('app.color.brand_ink_trustwallet'), tint: false },
  { tokens: ['gateio', '芝麻开门'], icon: $r('app.media.ic_brand_gateio'), color: $r('app.color.brand_ink_gateio'), tint: false },
  { tokens: ['baidu', '百度', '百度智能云', '百度云'], icon: $r('app.media.ic_brand_baidu'), color: $r('app.color.brand_ink_baidu'), tint: true },
  { tokens: ['huaweicloud', '华为云'], icon: $r('app.media.ic_brand_huaweicloud'), color: $r('app.color.brand_ink_huaweicloud'), tint: true },
  { tokens: ['huawei', '华为', '华为云', 'huaweicloud', '华为账号'], icon: $r('app.media.ic_brand_huawei'), color: $r('app.color.brand_ink_huawei'), tint: true },
  { tokens: ['xiaomi', '小米', '小米账号', 'micom'], icon: $r('app.media.ic_brand_xiaomi'), color: $r('app.color.brand_ink_xiaomi'), tint: true },
  { tokens: ['bilibili', '哔哩哔哩', 'b站', 'bili'], icon: $r('app.media.ic_brand_bilibili'), color: $r('app.color.brand_ink_bilibili'), tint: true },
  { tokens: ['weibo', '微博', '新浪微博', 'sinaweibo'], icon: $r('app.media.ic_brand_sinaweibo'), color: $r('app.color.brand_ink_sinaweibo'), tint: true },
  { tokens: ['zhihu', '知乎'], icon: $r('app.media.ic_brand_zhihu'), color: $r('app.color.brand_ink_zhihu'), tint: true },
  { tokens: ['douban', '豆瓣'], icon: $r('app.media.ic_brand_douban'), color: $r('app.color.brand_ink_douban'), tint: true },
  { tokens: ['juejin', '掘金'], icon: $r('app.media.ic_brand_juejin'), color: $r('app.color.brand_ink_juejin'), tint: true },
  { tokens: ['v2ex'], icon: $r('app.media.ic_brand_v2ex'), color: $r('app.color.brand_ink_v2ex'), tint: true },
  { tokens: ['wechat', 'weixin', '微信'], icon: $r('app.media.ic_brand_wechat'), color: $r('app.color.brand_ink_wechat'), tint: true },
  { tokens: ['qq', 'qq邮箱', '腾讯qq', 'tencentqq'], icon: $r('app.media.ic_brand_qq'), color: $r('app.color.brand_ink_qq'), tint: true },
  { tokens: ['alipay', '支付宝'], icon: $r('app.media.ic_brand_alipay'), color: $r('app.color.brand_ink_alipay'), tint: true },
  { tokens: ['taobao', '淘宝', 'tmall', '天猫', 'alibaba', '阿里巴巴'], icon: $r('app.media.ic_brand_taobao'), color: $r('app.color.brand_ink_taobao'), tint: true },
  { tokens: ['pinduoduo', '拼多多', 'pdd'], icon: $r('app.media.ic_brand_pinduoduo'), color: $r('app.color.brand_ink_pinduoduo'), tint: true },
  { tokens: ['yuque', '语雀'], icon: $r('app.media.ic_brand_yuque'), color: $r('app.color.brand_ink_yuque'), tint: true },
  { tokens: ['dingtalk', '钉钉'], icon: $r('app.media.ic_brand_dingtalk'), color: $r('app.color.brand_ink_dingtalk'), tint: true },
  { tokens: ['namesilo'], icon: $r('app.media.ic_brand_namesilo'), color: $r('app.color.brand_ink_namesilo'), tint: true },
  { tokens: ['hostinger'], icon: $r('app.media.ic_brand_hostinger'), color: $r('app.color.brand_ink_hostinger'), tint: true },
];

const BRAND_OPTIONS: BrandOption[] = [
  { key: 'googlecloud', name: 'Google Cloud', tokens: ['googlecloud', 'gcp', '谷歌云'], icon: $r('app.media.ic_brand_googlecloud'), color: $r('app.color.brand_ink_googlecloud'), tint: true },
  { key: 'microsoftazure', name: 'Microsoft Azure', tokens: ['azure', 'microsoftazure', '微软云'], icon: $r('app.media.ic_brand_microsoftazure'), color: $r('app.color.brand_ink_microsoftazure'), tint: true },
  { key: 'amazonwebservices', name: 'AWS', tokens: ['aws', 'amazonwebservices', '亚马逊云'], icon: $r('app.media.ic_brand_amazonwebservices'), color: $r('app.color.brand_ink_amazonwebservices'), tint: true },
  { key: 'alibabacloud', name: '阿里云', tokens: ['alibabacloud', 'aliyun', '阿里云', '万网'], icon: $r('app.media.ic_brand_alibabacloud'), color: $r('app.color.brand_ink_alibabacloud'), tint: true },
  { key: 'tencentcloud', name: '腾讯云', tokens: ['tencentcloud', '腾讯云', 'qcloud', 'dnspod', '腾讯云dnspod'], icon: $r('app.media.ic_brand_tencentcloud'), color: $r('app.color.brand_ink_tencentcloud'), tint: true },
  { key: 'volcengine', name: '火山引擎', tokens: ['volcengine', '火山引擎', 'bytedance', '字节跳动'], icon: $r('app.media.ic_brand_volcengine'), color: $r('app.color.brand_ink_volcengine'), tint: true },
  { key: 'qiniu', name: '七牛云', tokens: ['qiniu', '七牛云', '七牛'], icon: $r('app.media.ic_brand_qiniu'), color: $r('app.color.brand_ink_qiniu'), tint: true },
  { key: 'microsoft', name: 'Microsoft', tokens: ['microsoft', '微软', 'outlook', 'office365', 'microsoft365', 'onedrive', 'hotmail'], icon: $r('app.media.ic_brand_microsoft'), color: $r('app.color.brand_ink_microsoft'), tint: true },
  { key: 'youtube', name: 'YouTube', tokens: ['youtube'], icon: $r('app.media.ic_brand_youtube'), color: $r('app.color.brand_ink_youtube'), tint: true },
  { key: 'google', name: 'Google', tokens: ['google', '谷歌', 'gmail', 'youtube', 'googleworkspace', '谷歌账号'], icon: $r('app.media.ic_brand_google'), color: $r('app.color.brand_ink_google'), tint: true },
  { key: 'amazon', name: 'Amazon', tokens: ['amazon', '亚马逊'], icon: $r('app.media.ic_brand_amazon'), color: $r('app.color.brand_ink_amazon'), tint: true },
  { key: 'openai', name: 'OpenAI', tokens: ['openai', 'chatgpt'], icon: $r('app.media.ic_brand_openai'), color: $r('app.color.brand_ink_openai'), tint: true },
  { key: 'anthropic', name: 'Anthropic', tokens: ['anthropic', 'claude'], icon: $r('app.media.ic_brand_anthropic'), color: $r('app.color.brand_ink_anthropic'), tint: true },
  { key: 'github', name: 'GitHub', tokens: ['github', 'githubcom'], icon: $r('app.media.ic_brand_github'), color: $r('app.color.brand_ink_github'), tint: true },
  { key: 'gitlab', name: 'GitLab', tokens: ['gitlab', 'gitlabcom'], icon: $r('app.media.ic_brand_gitlab'), color: $r('app.color.brand_ink_gitlab'), tint: true },
  { key: 'bitbucket', name: 'Bitbucket', tokens: ['bitbucket'], icon: $r('app.media.ic_brand_bitbucket'), color: $r('app.color.brand_ink_bitbucket'), tint: true },
  { key: 'gitee', name: 'Gitee', tokens: ['gitee', '码云', 'giteecom'], icon: $r('app.media.ic_brand_gitee'), color: $r('app.color.brand_ink_gitee'), tint: true },
  { key: 'forgejo', name: 'Forgejo', tokens: ['forgejo', 'forgejoorg'], icon: $r('app.media.ic_brand_forgejo'), color: $r('app.color.brand_ink_forgejo'), tint: true },
  { key: 'docker', name: 'Docker', tokens: ['docker'], icon: $r('app.media.ic_brand_docker'), color: $r('app.color.brand_ink_docker'), tint: true },
  { key: 'npm', name: 'npm', tokens: ['npm', 'nodepackagemanager'], icon: $r('app.media.ic_brand_npm'), color: $r('app.color.brand_ink_npm'), tint: true },
  { key: 'pypi', name: 'PyPI', tokens: ['pypi', 'pythonpackageindex'], icon: $r('app.media.ic_brand_pypi'), color: $r('app.color.brand_ink_pypi'), tint: true },
  { key: 'cloudflare', name: 'Cloudflare', tokens: ['cloudflare'], icon: $r('app.media.ic_brand_cloudflare'), color: $r('app.color.brand_ink_cloudflare'), tint: true },
  { key: 'digitalocean', name: 'DigitalOcean', tokens: ['digitalocean'], icon: $r('app.media.ic_brand_digitalocean'), color: $r('app.color.brand_ink_digitalocean'), tint: true },
  { key: 'akamai', name: 'Akamai / Linode', tokens: ['akamai', 'linode'], icon: $r('app.media.ic_brand_akamai'), color: $r('app.color.brand_ink_akamai'), tint: true },
  { key: 'vultr', name: 'Vultr', tokens: ['vultr'], icon: $r('app.media.ic_brand_vultr'), color: $r('app.color.brand_ink_vultr'), tint: true },
  { key: 'vercel', name: 'Vercel', tokens: ['vercel'], icon: $r('app.media.ic_brand_vercel'), color: $r('app.color.brand_ink_vercel'), tint: true },
  { key: 'netlify', name: 'Netlify', tokens: ['netlify'], icon: $r('app.media.ic_brand_netlify'), color: $r('app.color.brand_ink_netlify'), tint: true },
  { key: 'heroku', name: 'Heroku', tokens: ['heroku'], icon: $r('app.media.ic_brand_heroku'), color: $r('app.color.brand_ink_heroku'), tint: true },
  { key: 'mongodb', name: 'MongoDB', tokens: ['mongodb', 'mongo'], icon: $r('app.media.ic_brand_mongodb'), color: $r('app.color.brand_ink_mongodb'), tint: true },
  { key: 'redis', name: 'Redis', tokens: ['redis'], icon: $r('app.media.ic_brand_redis'), color: $r('app.color.brand_ink_redis'), tint: true },
  { key: 'grafana', name: 'Grafana', tokens: ['grafana'], icon: $r('app.media.ic_brand_grafana'), color: $r('app.color.brand_ink_grafana'), tint: true },
  { key: 'portainer', name: 'Portainer', tokens: ['portainer'], icon: $r('app.media.ic_brand_portainer'), color: $r('app.color.brand_ink_portainer'), tint: true },
  { key: 'proxmox', name: 'Proxmox VE', tokens: ['proxmox', 'pve'], icon: $r('app.media.ic_brand_proxmox'), color: $r('app.color.brand_ink_proxmox'), tint: true },
  { key: 'nextcloud', name: 'Nextcloud', tokens: ['nextcloud'], icon: $r('app.media.ic_brand_nextcloud'), color: $r('app.color.brand_ink_nextcloud'), tint: true },
  { key: 'ubiquiti', name: 'Ubiquiti / UniFi', tokens: ['ubiquiti', 'unifi', '优倍快'], icon: $r('app.media.ic_brand_ubiquiti'), color: $r('app.color.brand_ink_ubiquiti'), tint: true },
  { key: 'truenas', name: 'TrueNAS', tokens: ['truenas', 'freenas'], icon: $r('app.media.ic_brand_truenas'), color: $r('app.color.brand_ink_truenas'), tint: true },
  { key: 'jetbrains', name: 'JetBrains', tokens: ['jetbrains', 'intellij', 'webstorm', 'pycharm'], icon: $r('app.media.ic_brand_jetbrains'), color: $r('app.color.brand_ink_jetbrains'), tint: true },
  { key: 'huggingface', name: 'Hugging Face', tokens: ['huggingface'], icon: $r('app.media.ic_brand_huggingface'), color: $r('app.color.brand_ink_huggingface'), tint: true },
  { key: 'figma', name: 'Figma', tokens: ['figma'], icon: $r('app.media.ic_brand_figma'), color: $r('app.color.brand_ink_figma'), tint: true },
  { key: 'notion', name: 'Notion', tokens: ['notion'], icon: $r('app.media.ic_brand_notion'), color: $r('app.color.brand_ink_notion'), tint: true },
  { key: 'slack', name: 'Slack', tokens: ['slack'], icon: $r('app.media.ic_brand_slack'), color: $r('app.color.brand_ink_slack'), tint: true },
  { key: 'discord', name: 'Discord', tokens: ['discord'], icon: $r('app.media.ic_brand_discord'), color: $r('app.color.brand_ink_discord'), tint: true },
  { key: 'telegram', name: 'Telegram', tokens: ['telegram'], icon: $r('app.media.ic_brand_telegram'), color: $r('app.color.brand_ink_telegram'), tint: true },
  { key: 'x', name: 'X (Twitter)', tokens: ['x', 'twitter', '推特', 'xcorp'], icon: $r('app.media.ic_brand_x'), color: $r('app.color.brand_ink_x'), tint: true },
  { key: 'facebook', name: 'Facebook', tokens: ['facebook', '脸书'], icon: $r('app.media.ic_brand_facebook'), color: $r('app.color.brand_ink_facebook'), tint: true },
  { key: 'instagram', name: 'Instagram', tokens: ['instagram'], icon: $r('app.media.ic_brand_instagram'), color: $r('app.color.brand_ink_instagram'), tint: true },
  { key: 'reddit', name: 'Reddit', tokens: ['reddit'], icon: $r('app.media.ic_brand_reddit'), color: $r('app.color.brand_ink_reddit'), tint: true },
  { key: 'linkedin', name: 'LinkedIn', tokens: ['linkedin', '领英'], icon: $r('app.media.ic_brand_linkedin'), color: $r('app.color.brand_ink_linkedin'), tint: true },
  { key: 'tiktok', name: 'TikTok / 抖音', tokens: ['tiktok', 'douyin', '抖音'], icon: $r('app.media.ic_brand_tiktok'), color: $r('app.color.brand_ink_tiktok'), tint: true },
  { key: 'twitch', name: 'Twitch', tokens: ['twitch'], icon: $r('app.media.ic_brand_twitch'), color: $r('app.color.brand_ink_twitch'), tint: true },
  { key: 'dropbox', name: 'Dropbox', tokens: ['dropbox'], icon: $r('app.media.ic_brand_dropbox'), color: $r('app.color.brand_ink_dropbox'), tint: true },
  { key: 'evernote', name: 'Evernote / 印象笔记', tokens: ['evernote', '印象笔记'], icon: $r('app.media.ic_brand_evernote'), color: $r('app.color.brand_ink_evernote'), tint: true },
  { key: 'todoist', name: 'Todoist', tokens: ['todoist'], icon: $r('app.media.ic_brand_todoist'), color: $r('app.color.brand_ink_todoist'), tint: true },
  { key: 'asana', name: 'Asana', tokens: ['asana'], icon: $r('app.media.ic_brand_asana'), color: $r('app.color.brand_ink_asana'), tint: true },
  { key: 'trello', name: 'Trello', tokens: ['trello'], icon: $r('app.media.ic_brand_trello'), color: $r('app.color.brand_ink_trello'), tint: true },
  { key: 'atlassian', name: 'Atlassian', tokens: ['atlassian'], icon: $r('app.media.ic_brand_atlassian'), color: $r('app.color.brand_ink_atlassian'), tint: true },
  { key: 'jira', name: 'Jira', tokens: ['jira'], icon: $r('app.media.ic_brand_jira'), color: $r('app.color.brand_ink_jira'), tint: true },
  { key: 'zoom', name: 'Zoom', tokens: ['zoom'], icon: $r('app.media.ic_brand_zoom'), color: $r('app.color.brand_ink_zoom'), tint: false },
  { key: 'canva', name: 'Canva', tokens: ['canva'], icon: $r('app.media.ic_brand_canva'), color: $r('app.color.brand_ink_canva'), tint: false },
  { key: 'paypal', name: 'PayPal', tokens: ['paypal', '贝宝'], icon: $r('app.media.ic_brand_paypal'), color: $r('app.color.brand_ink_paypal'), tint: true },
  { key: 'stripe', name: 'Stripe', tokens: ['stripe'], icon: $r('app.media.ic_brand_stripe'), color: $r('app.color.brand_ink_stripe'), tint: true },
  { key: 'shopify', name: 'Shopify', tokens: ['shopify'], icon: $r('app.media.ic_brand_shopify'), color: $r('app.color.brand_ink_shopify'), tint: true },
  { key: 'etsy', name: 'Etsy', tokens: ['etsy'], icon: $r('app.media.ic_brand_etsy'), color: $r('app.color.brand_ink_etsy'), tint: true },
  { key: 'binance', name: 'Binance', tokens: ['binance', '币安'], icon: $r('app.media.ic_brand_binance'), color: $r('app.color.brand_ink_binance'), tint: true },
  { key: 'coinbase', name: 'Coinbase', tokens: ['coinbase'], icon: $r('app.media.ic_brand_coinbase'), color: $r('app.color.brand_ink_coinbase'), tint: false },
  { key: 'okx', name: 'OKX', tokens: ['okx', '欧易'], icon: $r('app.media.ic_brand_okx'), color: $r('app.color.brand_ink_okx'), tint: false },
  { key: 'kucoin', name: 'KuCoin', tokens: ['kucoin'], icon: $r('app.media.ic_brand_kucoin'), color: $r('app.color.brand_ink_kucoin'), tint: true },
  { key: 'kraken', name: 'Kraken', tokens: ['kraken'], icon: $r('app.media.ic_brand_kraken'), color: $r('app.color.brand_ink_kraken'), tint: true },
  { key: 'metamask', name: 'MetaMask', tokens: ['metamask', '小狐狸钱包'], icon: $r('app.media.ic_brand_metamask'), color: $r('app.color.brand_ink_metamask'), tint: true },
  { key: 'wise', name: 'Wise', tokens: ['wise', 'transferwise'], icon: $r('app.media.ic_brand_wise'), color: $r('app.color.brand_ink_wise'), tint: true },
  { key: 'revolut', name: 'Revolut', tokens: ['revolut'], icon: $r('app.media.ic_brand_revolut'), color: $r('app.color.brand_ink_revolut'), tint: true },
  { key: 'n26', name: 'N26', tokens: ['n26'], icon: $r('app.media.ic_brand_n26'), color: $r('app.color.brand_ink_n26'), tint: true },
  { key: 'monzo', name: 'Monzo', tokens: ['monzo'], icon: $r('app.media.ic_brand_monzo'), color: $r('app.color.brand_ink_monzo'), tint: true },
  { key: 'proton', name: 'Proton Mail', tokens: ['proton', 'protonmail'], icon: $r('app.media.ic_brand_proton'), color: $r('app.color.brand_ink_proton'), tint: true },
  { key: 'fastmail', name: 'Fastmail', tokens: ['fastmail'], icon: $r('app.media.ic_brand_fastmail'), color: $r('app.color.brand_ink_fastmail'), tint: true },
  { key: 'yahoo', name: 'Yahoo', tokens: ['yahoo', '雅虎'], icon: $r('app.media.ic_brand_yahoo'), color: $r('app.color.brand_ink_yahoo'), tint: true },
  { key: 'steam', name: 'Steam', tokens: ['steam'], icon: $r('app.media.ic_brand_steam'), color: $r('app.color.brand_ink_steam'), tint: true },
  { key: 'epicgames', name: 'Epic Games', tokens: ['epicgames'], icon: $r('app.media.ic_brand_epicgames'), color: $r('app.color.brand_ink_epicgames'), tint: true },
  { key: 'playstation', name: 'PlayStation', tokens: ['playstation', 'psn'], icon: $r('app.media.ic_brand_playstation'), color: $r('app.color.brand_ink_playstation'), tint: true },
  { key: 'xbox', name: 'Xbox', tokens: ['xbox'], icon: $r('app.media.ic_brand_xbox'), color: $r('app.color.brand_ink_xbox'), tint: true },
  { key: 'nintendo', name: 'Nintendo', tokens: ['nintendo', '任天堂', 'switch'], icon: $r('app.media.ic_brand_nintendo'), color: $r('app.color.brand_ink_nintendo'), tint: true },
  { key: 'riotgames', name: 'Riot Games', tokens: ['riotgames', '英雄联盟'], icon: $r('app.media.ic_brand_riotgames'), color: $r('app.color.brand_ink_riotgames'), tint: true },
  { key: 'ubisoft', name: 'Ubisoft', tokens: ['ubisoft', '育碧'], icon: $r('app.media.ic_brand_ubisoft'), color: $r('app.color.brand_ink_ubisoft'), tint: true },
  { key: 'ea', name: 'EA', tokens: ['eaapp', 'eacom', 'electronicarts', 'origin'], icon: $r('app.media.ic_brand_ea'), color: $r('app.color.brand_ink_ea'), tint: true },
  { key: 'battledotnet', name: 'Battle.net', tokens: ['battlenet', 'battledotnet', 'blizzard', '暴雪'], icon: $r('app.media.ic_brand_battledotnet'), color: $r('app.color.brand_ink_battledotnet'), tint: true },
  { key: 'roblox', name: 'Roblox', tokens: ['roblox', '罗布乐思'], icon: $r('app.media.ic_brand_roblox'), color: $r('app.color.brand_ink_roblox'), tint: true },
  { key: 'nordvpn', name: 'NordVPN', tokens: ['nordvpn'], icon: $r('app.media.ic_brand_nordvpn'), color: $r('app.color.brand_ink_nordvpn'), tint: true },
  { key: 'expressvpn', name: 'ExpressVPN', tokens: ['expressvpn'], icon: $r('app.media.ic_brand_expressvpn'), color: $r('app.color.brand_ink_expressvpn'), tint: true },
  { key: 'surfshark', name: 'Surfshark', tokens: ['surfshark'], icon: $r('app.media.ic_brand_surfshark'), color: $r('app.color.brand_ink_surfshark'), tint: true },
  { key: 'mullvad', name: 'Mullvad', tokens: ['mullvad'], icon: $r('app.media.ic_brand_mullvad'), color: $r('app.color.brand_ink_mullvad'), tint: true },
  { key: 'bitwarden', name: 'Bitwarden', tokens: ['bitwarden'], icon: $r('app.media.ic_brand_bitwarden'), color: $r('app.color.brand_ink_bitwarden'), tint: true },
  { key: '1password', name: '1Password', tokens: ['1password', 'onepassword'], icon: $r('app.media.ic_brand_1password'), color: $r('app.color.brand_ink_1password'), tint: true },
  { key: 'lastpass', name: 'LastPass', tokens: ['lastpass'], icon: $r('app.media.ic_brand_lastpass'), color: $r('app.color.brand_ink_lastpass'), tint: true },
  { key: 'dashlane', name: 'Dashlane', tokens: ['dashlane'], icon: $r('app.media.ic_brand_dashlane'), color: $r('app.color.brand_ink_dashlane'), tint: true },
  { key: 'keepassxc', name: 'KeePassXC', tokens: ['keepassxc', 'keepass'], icon: $r('app.media.ic_brand_keepassxc'), color: $r('app.color.brand_ink_keepassxc'), tint: true },
  { key: 'sspai', name: '少数派', tokens: ['sspai', '少数派'], icon: $r('app.media.ic_brand_sspai'), color: $r('app.color.brand_ink_sspai'), tint: false },
  { key: 'nutstore', name: '坚果云', tokens: ['nutstore', '坚果云'], icon: $r('app.media.ic_brand_nutstore'), color: $r('app.color.brand_ink_nutstore'), tint: false },
  { key: 'feishu', name: '飞书', tokens: ['feishu', 'lark', '飞书'], icon: $r('app.media.ic_brand_feishu'), color: $r('app.color.brand_ink_feishu'), tint: false },
  { key: 'ucloud', name: 'UCloud', tokens: ['ucloud', '优刻得'], icon: $r('app.media.ic_brand_ucloud'), color: $r('app.color.brand_ink_ucloud'), tint: false },
  { key: 'qingcloud', name: '青云', tokens: ['qingcloud', '青云'], icon: $r('app.media.ic_brand_qingcloud'), color: $r('app.color.brand_ink_qingcloud'), tint: false },
  { key: 'kingsoftcloud', name: '金山云', tokens: ['kingsoftcloud', 'ksyun', '金山云'], icon: $r('app.media.ic_brand_kingsoftcloud'), color: $r('app.color.brand_ink_kingsoftcloud'), tint: false },
  { key: 'trustwallet', name: 'Trust Wallet', tokens: ['trustwallet', '信任钱包'], icon: $r('app.media.ic_brand_trustwallet'), color: $r('app.color.brand_ink_trustwallet'), tint: false },
  { key: 'gateio', name: 'Gate.io', tokens: ['gateio', '芝麻开门'], icon: $r('app.media.ic_brand_gateio'), color: $r('app.color.brand_ink_gateio'), tint: false },
  { key: 'baidu', name: '百度', tokens: ['baidu', '百度', '百度智能云', '百度云'], icon: $r('app.media.ic_brand_baidu'), color: $r('app.color.brand_ink_baidu'), tint: true },
  { key: 'huaweicloud', name: '华为云', tokens: ['huaweicloud', '华为云'], icon: $r('app.media.ic_brand_huaweicloud'), color: $r('app.color.brand_ink_huaweicloud'), tint: true },
  { key: 'huawei', name: '华为', tokens: ['huawei', '华为', '华为云', 'huaweicloud', '华为账号'], icon: $r('app.media.ic_brand_huawei'), color: $r('app.color.brand_ink_huawei'), tint: true },
  { key: 'xiaomi', name: '小米', tokens: ['xiaomi', '小米', '小米账号', 'micom'], icon: $r('app.media.ic_brand_xiaomi'), color: $r('app.color.brand_ink_xiaomi'), tint: true },
  { key: 'bilibili', name: '哔哩哔哩', tokens: ['bilibili', '哔哩哔哩', 'b站', 'bili'], icon: $r('app.media.ic_brand_bilibili'), color: $r('app.color.brand_ink_bilibili'), tint: true },
  { key: 'sinaweibo', name: '微博', tokens: ['weibo', '微博', '新浪微博', 'sinaweibo'], icon: $r('app.media.ic_brand_sinaweibo'), color: $r('app.color.brand_ink_sinaweibo'), tint: true },
  { key: 'zhihu', name: '知乎', tokens: ['zhihu', '知乎'], icon: $r('app.media.ic_brand_zhihu'), color: $r('app.color.brand_ink_zhihu'), tint: true },
  { key: 'douban', name: '豆瓣', tokens: ['douban', '豆瓣'], icon: $r('app.media.ic_brand_douban'), color: $r('app.color.brand_ink_douban'), tint: true },
  { key: 'juejin', name: '掘金', tokens: ['juejin', '掘金'], icon: $r('app.media.ic_brand_juejin'), color: $r('app.color.brand_ink_juejin'), tint: true },
  { key: 'v2ex', name: 'V2EX', tokens: ['v2ex'], icon: $r('app.media.ic_brand_v2ex'), color: $r('app.color.brand_ink_v2ex'), tint: true },
  { key: 'wechat', name: '微信', tokens: ['wechat', 'weixin', '微信'], icon: $r('app.media.ic_brand_wechat'), color: $r('app.color.brand_ink_wechat'), tint: true },
  { key: 'qq', name: 'QQ', tokens: ['qq', 'qq邮箱', '腾讯qq', 'tencentqq'], icon: $r('app.media.ic_brand_qq'), color: $r('app.color.brand_ink_qq'), tint: true },
  { key: 'alipay', name: '支付宝', tokens: ['alipay', '支付宝'], icon: $r('app.media.ic_brand_alipay'), color: $r('app.color.brand_ink_alipay'), tint: true },
  { key: 'taobao', name: '淘宝 / 天猫', tokens: ['taobao', '淘宝', 'tmall', '天猫', 'alibaba', '阿里巴巴'], icon: $r('app.media.ic_brand_taobao'), color: $r('app.color.brand_ink_taobao'), tint: true },
  { key: 'pinduoduo', name: '拼多多', tokens: ['pinduoduo', '拼多多', 'pdd'], icon: $r('app.media.ic_brand_pinduoduo'), color: $r('app.color.brand_ink_pinduoduo'), tint: true },
  { key: 'yuque', name: '语雀', tokens: ['yuque', '语雀'], icon: $r('app.media.ic_brand_yuque'), color: $r('app.color.brand_ink_yuque'), tint: true },
  { key: 'dingtalk', name: '钉钉', tokens: ['dingtalk', '钉钉'], icon: $r('app.media.ic_brand_dingtalk'), color: $r('app.color.brand_ink_dingtalk'), tint: true },
  { key: 'namesilo', name: 'NameSilo', tokens: ['namesilo'], icon: $r('app.media.ic_brand_namesilo'), color: $r('app.color.brand_ink_namesilo'), tint: true },
  { key: 'hostinger', name: 'Hostinger', tokens: ['hostinger'], icon: $r('app.media.ic_brand_hostinger'), color: $r('app.color.brand_ink_hostinger'), tint: true },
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
      const token: string = rule.tokens[j];
      const matched: boolean = token.length === 1 ? hay === token : hay.indexOf(token) >= 0;
      if (matched) {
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

export function brandOptions(): BrandOption[] {
  return BRAND_OPTIONS;
}

export function brandOptionByKey(key: string): BrandOption | null {
  const wanted: string = key.trim().toLowerCase();
  if (wanted.length === 0) {
    return null;
  }
  for (let i = 0; i < BRAND_OPTIONS.length; i++) {
    if (BRAND_OPTIONS[i].key === wanted) {
      return BRAND_OPTIONS[i];
    }
  }
  return null;
}

/** 按手动选择的 iconKey 精确取图标；未选择或已失效时返回 null，由调用方回退自动识别。 */
export function brandBadgeByKey(key: string): BrandBadge | null {
  const option: BrandOption | null = brandOptionByKey(key);
  if (option === null) {
    return null;
  }
  const badge: BrandBadge = { icon: option.icon, color: option.color, tint: option.tint };
  return badge;
}
