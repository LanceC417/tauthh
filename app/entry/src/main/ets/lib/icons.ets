/**
 * 账号图标：按 issuer 匹配品牌色 + 首字母（离线，不联网抓取 Logo）。
 * 后续可扩展为内置图标包/自定义图标。
 */
/** 按站点名匹配品牌色；匹配不到时用名称哈希从固定调色板取色（同名稳定）。 */
export function issuerColor(issuer: string): string {
  const name: string = issuer.toLowerCase();
  if (name.indexOf('github') >= 0) {
    return '#24292F';
  }
  if (name.indexOf('gitlab') >= 0) {
    return '#FC6D26';
  }
  if (name.indexOf('google') >= 0) {
    return '#4285F4';
  }
  if (name.indexOf('openai') >= 0) {
    return '#10A37F';
  }
  if (name.indexOf('anthropic') >= 0 || name.indexOf('claude') >= 0) {
    return '#D97757';
  }
  if (name.indexOf('microsoft') >= 0 || name.indexOf('outlook') >= 0 || name.indexOf('azure') >= 0) {
    return '#0078D4';
  }
  if (name.indexOf('aws') >= 0 || name.indexOf('amazon') >= 0) {
    return '#FF9900';
  }
  if (name.indexOf('cloudflare') >= 0) {
    return '#F38020';
  }
  if (name.indexOf('apple') >= 0) {
    return '#111111';
  }
  if (name.indexOf('steam') >= 0) {
    return '#1B2838';
  }
  if (name.indexOf('discord') >= 0) {
    return '#5865F2';
  }
  if (name.indexOf('slack') >= 0) {
    return '#4A154B';
  }
  if (name.indexOf('notion') >= 0) {
    return '#191919';
  }
  if (name.indexOf('huawei') >= 0 || name.indexOf('华为') >= 0) {
    return '#C7000B';
  }
  if (name.indexOf('paypal') >= 0) {
    return '#003087';
  }
  if (name.indexOf('stripe') >= 0) {
    return '#635BFF';
  }
  if (name.indexOf('docker') >= 0) {
    return '#2496ED';
  }
  if (name.indexOf('npm') >= 0) {
    return '#CB3837';
  }
  if (name.indexOf('vultr') >= 0 || name.indexOf('digitalocean') >= 0 || name.indexOf('linode') >= 0) {
    return '#1B6AC9';
  }
  const palette: string[] = ['#3D6DFF', '#7C4DFF', '#E05A5A', '#F2994A', '#27AE60', '#13A3B5', '#8E44AD', '#C0392B'];
  let hash: number = 0;
  for (let i = 0; i < name.length; i++) {
    hash = (hash * 31 + name.charCodeAt(i)) % 100000;
  }
  return palette[hash % palette.length];
}

/** 取站点名首字符作为头像文字；空名称回退 '?'。 */
export function issuerInitial(issuer: string): string {
  const trimmed: string = issuer.trim();
  if (trimmed.length === 0) {
    return '?';
  }
  return trimmed.substring(0, 1).toUpperCase();
}
