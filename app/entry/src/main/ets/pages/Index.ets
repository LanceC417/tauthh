// 首页（验证码列表 / 卡片）
//
// 页面职责：
// 1. 从 Asset Store 读取全部账号（元数据 + 种子）；
// 2. 每秒计算/复用 TOTP，交给 List/Grid 展示；
// 3. 处理搜索、列表/卡片切换、点击复制、长按编辑/删除；
// 4. 根据设置决定是否启用窗口级防截屏。
//
// 阅读提示：
// - records/secrets/codes 是“源数据”，items 是“展示数据”；
// - 排序只改变 order 数组，不移动 records，避免验证码索引错位；
// - ForEach 的 key 是账号 id，卡片实例会被复用，靠 @ObjectLink 刷新倒计时。

/* #region 导入 */
import { router, promptAction, window } from '@kit.ArkUI';
import { displaySync } from '@kit.ArkGraphics2D';
import { common } from '@kit.AbilityKit';
import { pasteboard, BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AccountRecord,
  StoredAccount,
  OtpConfig,
  generateTOTP,
  totpCounter,
  secondsRemaining,
  secondsRemainingFloat
} from '../lib/totp';
import { deviceHmac } from '../lib/hmac';
import { loadAllAccounts, deleteAccount } from '../lib/storage';
import { authenticate, isUserAuthAvailable } from '../lib/applock';
import {
  isAppLockEnabled,
  getLastBackupAt,
  getSortMode,
  isBackupPrompted,
  setBackupPrompted,
  isScreenshotBlocked,
  normalizeSortMode,
  SORT_MODE_NAME
} from '../lib/settings';
import { issuerColor, issuerInitial } from '../lib/icons';
import { BrandBadge, brandBadgeFor } from '../lib/brandIcons';
import { isAutoTimeEnabled } from '../lib/timecheck';
import { setWindowPrivacy } from '../lib/privacy';
/* #endregion */

/* #region 常量与数据模型 */
// 顶部/底部悬浮控件占用的高度：列表内容在视觉上避开它们，但页面上没有实色导航栏
const CONTENT_TOP_INSET: number = 58;
const CONTENT_BOTTOM_INSET: number = 70;

// 倒计时环的帧级状态：由 displaySync 每帧更新，避免每秒重建整张卡片。
@Observed
class RingState {
  value: number = 0;
  total: number = 30;
}

@Component
struct CountdownRingView {
  @ObjectLink ring: RingState;

  build() {
    Progress({ value: this.ring.value, total: this.ring.total, type: ProgressType.Ring })
      .width(48)
      .height(48)
      .color($r('app.color.accent'))
      .backgroundColor($r('app.color.progress_bg'))
      .style({ strokeWidth: 3 })
  }
}

// 单张账号卡片在 UI 层的状态（验证码、倒计时、品牌图标等）。
@Observed
class AccountItem {
  id: string = '';
  issuer: string = '';
  account: string = '';
  code: string = '------';
  displayCode: string = '------';
  remaining: number = 0;
  period: number = 30;
  ring: RingState = new RingState();
  badgeIcon: Resource | null = null;
  badgeColor: string = '';
  badgeTint: boolean = true;
}
/* #endregion */

/* #region 卡片组件 */
// 列表模式卡片：左侧倒计时环 + 品牌图标，右侧站点/账号 + 验证码。
@Component
struct AccountCardView {
  @ObjectLink item: AccountItem;
  onCopy: (item: AccountItem) => void = (): void => {};
  onActions: (item: AccountItem) => void = (): void => {};

  build() {
    Row({ space: 14 }) {
      Stack() {
        CountdownRingView({ ring: this.item.ring })
        if (this.item.badgeIcon !== null) {
          Row() {
            if (this.item.badgeTint) {
              Image(this.item.badgeIcon)
                .width(22)
                .height(22)
                .fillColor(this.item.badgeColor)
            } else {
              Image(this.item.badgeIcon)
                .width(22)
                .height(22)
            }
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor($r('app.color.card_bg'))
          .justifyContent(FlexAlign.Center)
        } else {
          Text(issuerInitial(this.item.issuer))
            .width(36)
            .height(36)
            .borderRadius(18)
            .backgroundColor($r('app.color.card_bg'))
            .fontColor(issuerColor(this.item.issuer))
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .textAlign(TextAlign.Center)
        }
      }
      .width(48)
      .height(48)

      Column({ space: 4 }) {
        Row({ space: 4 }) {
          Text(this.item.issuer)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
          Text(this.item.account.length > 0 ? '(' + this.item.account + ')' : '')
            .fontSize(12)
            .fontColor($r('app.color.text_tertiary'))
            .maxLines(1)
            .layoutWeight(1)
        }
        .width('100%')

        Text(this.item.displayCode)
          .fontSize(30)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .letterSpacing(0.5)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .backgroundColor($r('app.color.card_bg'))
    .borderRadius(22)
    .onClick(() => {
      this.onCopy(this.item);
    })
    .gesture(
      LongPressGesture()
        .onAction(() => {
          this.onActions(this.item);
        })
    )
  }
}

// 卡片模式：更紧凑的 2 列布局，底部显示账号和剩余秒数。
@Component
struct GridCardView {
  @ObjectLink item: AccountItem;
  onCopy: (item: AccountItem) => void = (): void => {};
  onActions: (item: AccountItem) => void = (): void => {};

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        if (this.item.badgeIcon !== null) {
          Row() {
            if (this.item.badgeTint) {
              Image(this.item.badgeIcon)
                .width(17)
                .height(17)
                .fillColor(this.item.badgeColor)
            } else {
              Image(this.item.badgeIcon)
                .width(17)
                .height(17)
            }
          }
          .width(28)
          .height(28)
          .borderRadius(14)
          .backgroundColor($r('app.color.card_bg'))
          .justifyContent(FlexAlign.Center)
        } else {
          Text(issuerInitial(this.item.issuer))
            .width(28)
            .height(28)
            .borderRadius(14)
            .backgroundColor($r('app.color.card_bg'))
            .fontColor(issuerColor(this.item.issuer))
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .textAlign(TextAlign.Center)
        }
        Text(this.item.issuer)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .layoutWeight(1)
      }
      .width('100%')

      Text(this.item.displayCode)
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .letterSpacing(0.5)

      Row() {
        Text(this.item.account)
          .fontSize(11)
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .layoutWeight(1)
        Text(this.item.remaining + 's')
          .fontSize(11)
          .fontColor($r('app.color.text_tertiary'))
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor($r('app.color.card_bg'))
    .borderRadius(20)
    .onClick(() => {
      this.onCopy(this.item);
    })
    .gesture(
      LongPressGesture()
        .onAction(() => {
          this.onActions(this.item);
        })
    )
  }
}
/* #endregion */

@Entry
@Component
struct Index {
  /* #region 状态 */
  // 安全区由 EntryAbility 计算后写入 AppStorage；页面只负责让位
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  // 展示数据（排序/过滤后的卡片）
  @State items: AccountItem[] = [];
  @State keyword: string = '';
  @State showSearch: boolean = false;
  @State viewMode: string = 'list';
  @State loading: boolean = true;
  @State errorText: string = '';
  @State locked: boolean = false;
  @State timeWarning: boolean = false;
  @State accountCount: number = 0;
  @State screenshotBlocked: boolean = true;
  // 源数据：records/secrets/codes 一一对应；排序不会改变这里的顺序
  private records: AccountRecord[] = [];
  private secrets: Uint8Array[] = [];
  private codes: string[] = [];
  private lastCounters: number[] = [];
  private timerId: number = -1;
  private refreshing: boolean = false;
  private appLockEnabled: boolean = false;
  private lastUnlockAt: number = 0;
  private sortMode: string = 'issuer';
  private windowObj: window.Window | null = null;
  private pageVisible: boolean = false;
  private ringSync: displaySync.DisplaySync | null = null;
  /* #endregion */

  /* #region 生命周期与隐私 */
  // 页面创建：启动 1 秒定时器、倒计时帧同步、应用锁检查和截屏监听。
  aboutToAppear(): void {
    this.timeWarning = !isAutoTimeEnabled();
    this.timerId = setInterval(() => {
      this.tick();
    }, 1000);
    this.startRingSync();
    this.checkAppLockOnce();
    this.registerScreenshotGuard();
  }

  // 监听系统截屏事件：仅在“禁止截屏”开启且页面可见时提示用户。
  private async registerScreenshotGuard(): Promise<void> {
    try {
      const win: window.Window = await window.getLastWindow(getContext(this));
      this.windowObj = win;
      win.on('screenshot', () => {
        if (!this.pageVisible || !this.screenshotBlocked) {
          return;
        }
        hilog.info(0x0000, 'authyh', 'screenshot event received');
        promptAction.showToast({ message: '已禁止截屏，验证码不会出现在截图里' });
      });
    } catch (err) {
      hilog.error(0x0000, 'authyh', 'register screenshot guard failed: %{public}s', JSON.stringify(err));
    }
  }

  // 每次回到首页：重新读取账号/排序/截图设置，并处理应用锁超时重锁。
  onPageShow(): void {
    this.pageVisible = true;
    this.applyScreenshotSetting();
    this.reload();
    this.maybeRelock();
    this.startRingSync();
  }

  // 页面不可见时停止帧同步，避免后台继续刷新倒计时环。
  onPageHide(): void {
    this.pageVisible = false;
    this.stopRingSync();
  }

  // 页面销毁：清理定时器、帧同步和截屏监听，防止泄漏。
  aboutToDisappear(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
    if (this.ringSync !== null) {
      this.ringSync.off('frame');
      this.ringSync.stop();
      this.ringSync = null;
    }
    if (this.windowObj !== null) {
      try {
        this.windowObj.off('screenshot');
      } catch (err) {
        // ignore
      }
      this.windowObj = null;
    }
  }
  /* #endregion */

  /* #region 应用锁与截图 */
  private appContext(): common.UIAbilityContext {
    return getContext(this) as common.UIAbilityContext;
  }

  // 禁止截屏是用户可选项；设置页开关关闭后立即恢复系统截图能力。
  // 注意：preferences 读取是异步的，读完要再检查 pageVisible，
  // 否则用户已经跳到设置页时，首页的延迟结果会把窗口隐私又打开。
  private async applyScreenshotSetting(): Promise<void> {
    let blocked: boolean = true;
    try {
      blocked = await isScreenshotBlocked(this.appContext());
    } catch (err) {
      blocked = true;
    }
    // 异步读取设置期间可能已经跳到设置页/编辑页：
    // 那些页面有自己的隐私策略，不能被首页的延迟结果覆盖。
    if (!this.pageVisible) {
      return;
    }
    this.screenshotBlocked = blocked;
    await setWindowPrivacy(this.appContext(), blocked);
  }

  // 首次进入时检查应用锁；设备没有可用的 PIN/指纹/人脸时直接放行，避免把用户锁在门外。
  private async checkAppLockOnce(): Promise<void> {
    try {
      const enabled: boolean = await isAppLockEnabled(this.appContext());
      this.appLockEnabled = enabled;
      if (!enabled) {
        this.locked = false;
        return;
      }
      if (!isUserAuthAvailable()) {
        // 设备未设置指纹/人脸/锁屏密码时，避免把用户锁在门外
        this.locked = false;
        return;
      }
      const ok: boolean = await authenticate('解锁 AuthyH');
      if (ok) {
        this.locked = false;
        this.lastUnlockAt = Date.now();
      } else {
        this.locked = true;
      }
    } catch (err) {
      this.locked = false;
    }
  }

  // 从后台回来时重锁：解锁后 60 秒内不重复验证，减少频繁打扰。
  private async maybeRelock(): Promise<void> {
    if (!this.appLockEnabled || this.locked) {
      return;
    }
    if (Date.now() - this.lastUnlockAt < 60000) {
      return;
    }
    const ok: boolean = await authenticate('解锁 AuthyH');
    if (ok) {
      this.lastUnlockAt = Date.now();
      this.locked = false;
    } else {
      this.locked = true;
    }
  }

  private async unlock(): Promise<void> {
    const ok: boolean = await authenticate('解锁 AuthyH');
    if (ok) {
      this.locked = false;
      this.lastUnlockAt = Date.now();
    }
  }

  /* #endregion */

  /* #region 数据加载与验证码 */
  // 重新加载账号：Asset Store → records/secrets → 读取排序设置 → 生成首轮验证码。
  // 失败时保留页面并显示“读取账号失败”，不把用户数据清空。
  private async reload(): Promise<void> {
    try {
      const accounts: StoredAccount[] = await loadAllAccounts();
      const records: AccountRecord[] = [];
      const secrets: Uint8Array[] = [];
      for (let i = 0; i < accounts.length; i++) {
        records.push(accounts[i].record);
        secrets.push(accounts[i].secret);
      }
      this.records = records;
      this.secrets = secrets;
      this.accountCount = records.length;
      try {
        this.sortMode = normalizeSortMode(await getSortMode(this.appContext()));
      } catch (err) {
        this.sortMode = 'issuer';
      }
      const codes: string[] = [];
      const counters: number[] = [];
      for (let i = 0; i < records.length; i++) {
        codes.push('------');
        counters.push(-1);
      }
      this.codes = codes;
      this.lastCounters = counters;
      this.errorText = '';
      await this.refreshCodes(true);
    } catch (err) {
      const error = err as BusinessError;
      this.errorText = '读取账号失败，请重试';
    }
    this.loading = false;
    this.maybePromptBackup();
  }

  // 首次有账号且从未备份时提醒一次；用户选择“稍后”后不再反复弹。
  private async maybePromptBackup(): Promise<void> {
    if (this.records.length === 0) {
      return;
    }
    try {
      const prompted: boolean = await isBackupPrompted(this.appContext());
      if (prompted) {
        return;
      }
      const last: number = await getLastBackupAt(this.appContext());
      if (last > 0) {
        return;
      }
      await setBackupPrompted(this.appContext());
      AlertDialog.show({
        title: '备份提醒',
        message: '验证码只存在本机，手机丢失或重装将无法恢复。建议现在导出一份加密备份。',
        primaryButton: {
          value: '稍后',
          action: () => {
          }
        },
        secondaryButton: {
          value: '去备份',
          fontColor: $r('app.color.accent'),
          action: () => {
            router.pushUrl({ url: 'pages/Settings' });
          }
        }
      });
    } catch (err) {
      // 提醒失败不影响使用
    }
  }

  // 1 秒定时器入口：只有存在账号且当前没有刷新时才计算。
  private async tick(): Promise<void> {
    if (this.refreshing || this.records.length === 0) {
      return;
    }
    await this.refreshCodes(false);
  }

  // 启动 60fps 的倒计时环刷新；displaySync 比 setInterval 更平滑，也不会触发整页重建。
  private startRingSync(): void {
    if (this.ringSync === null) {
      const sync: displaySync.DisplaySync = displaySync.create();
      sync.setExpectedFrameRateRange({ min: 30, max: 120, expected: 60 });
      sync.on('frame', (): void => {
        this.updateRings();
      });
      this.ringSync = sync;
    }
    this.ringSync.start();
  }

  private stopRingSync(): void {
    if (this.ringSync !== null) {
      this.ringSync.stop();
    }
  }

  private updateRings(): void {
    if (this.locked || this.items.length === 0) {
      return;
    }
    const now: number = Date.now();
    for (let i = 0; i < this.items.length; i++) {
      const item: AccountItem = this.items[i];
      item.ring.value = secondsRemainingFloat(now, item.period);
    }
  }

  // 刷新验证码。
  // - force=true：账号列表变化/页面首次加载，全部重算；
  // - force=false：每秒 tick，同一 TOTP 周期内直接复用旧码，减少 HMAC 计算。
  // 计算完成后再 rebuild，保证 records 与 codes 的索引一致。
  private async refreshCodes(force: boolean): Promise<void> {
    if (this.refreshing) {
      return;
    }
    this.refreshing = true;
    try {
      const now: number = Date.now();
      const newCodes: string[] = [];
      const newCounters: number[] = [];
      for (let i = 0; i < this.records.length; i++) {
        const record: AccountRecord = this.records[i];
        const counter: number = totpCounter(now, record.period);
        newCounters.push(counter);
        if (!force && this.lastCounters[i] === counter && this.codes[i] !== undefined) {
          newCodes.push(this.codes[i]);
        } else {
          const config: OtpConfig = {
            secret: this.secrets[i],
            algorithm: record.algorithm,
            digits: record.digits,
            period: record.period
          };
          newCodes.push(await generateTOTP(config, now, deviceHmac));
        }
      }
      this.codes = newCodes;
      this.lastCounters = newCounters;
      this.rebuild(now);
    } catch (err) {
      this.errorText = '生成验证码失败，请检查系统时间';
    } finally {
      this.refreshing = false;
    }
  }

  /* #endregion */

  /* #region 排序与列表重建 */
  // 把 6/7 位验证码显示成 3+3，8 位显示成 4+4，方便阅读。
  private formatCode(code: string): string {
    if (code.length === 6) {
      return code.substring(0, 3) + ' ' + code.substring(3);
    }
    if (code.length === 7) {
      return code.substring(0, 3) + ' ' + code.substring(3);
    }
    if (code.length === 8) {
      return code.substring(0, 4) + ' ' + code.substring(4);
    }
    return code;
  }

  // 排序用的站点键：issuer 为空时退回账号名，避免空字符串全部排在最前。
  private issuerKey(record: AccountRecord): string {
    return (record.issuer.length > 0 ? record.issuer : record.account).toLowerCase();
  }

  private accountKey(record: AccountRecord): string {
    return record.account.toLowerCase();
  }

  // 默认排序：先站点、再账号、最后 sortOrder/id。
  // 这样同一个 App 的不同账号一定相邻；比较的是 records 的下标，不移动源数组。
  private compareByIssuer(left: number, right: number): number {
    const a: AccountRecord = this.records[left];
    const b: AccountRecord = this.records[right];
    const ai: string = this.issuerKey(a);
    const bi: string = this.issuerKey(b);
    if (ai < bi) {
      return -1;
    }
    if (ai > bi) {
      return 1;
    }
    const aa: string = this.accountKey(a);
    const ba: string = this.accountKey(b);
    if (aa < ba) {
      return -1;
    }
    if (aa > ba) {
      return 1;
    }
    if (a.sortOrder !== b.sortOrder) {
      return a.sortOrder - b.sortOrder;
    }
    return a.id < b.id ? -1 : (a.id > b.id ? 1 : 0);
  }

  // 按名称排序：把“站点 + 账号”拼成一个字符串比较，适合想按字母顺序浏览的用户。
  private compareByName(left: number, right: number): number {
    const a: AccountRecord = this.records[left];
    const b: AccountRecord = this.records[right];
    const an: string = this.issuerKey(a) + ' ' + this.accountKey(a);
    const bn: string = this.issuerKey(b) + ' ' + this.accountKey(b);
    if (an < bn) {
      return -1;
    }
    if (an > bn) {
      return 1;
    }
    if (a.sortOrder !== b.sortOrder) {
      return a.sortOrder - b.sortOrder;
    }
    return a.id < b.id ? -1 : (a.id > b.id ? 1 : 0);
  }

  // 生成展示列表：排序 → 搜索过滤 → 复用 AccountItem → 更新验证码/倒计时/品牌图标。
  // 复用实例是为了让 @ObjectLink 继续工作，避免每秒重建整张卡片导致倒计时闪烁。
  private rebuild(now: number): void {
    const list: AccountItem[] = [];
    // 复用已有实例：ForEach 键稳定为 id，卡片靠 @ObjectLink 观测原位属性变化刷新倒计时
    const existing: Map<string, AccountItem> = new Map<string, AccountItem>();
    for (let i = 0; i < this.items.length; i++) {
      existing.set(this.items[i].id, this.items[i]);
    }
    const keyword: string = this.keyword.trim().toLowerCase();
    const order: number[] = [];
    for (let i = 0; i < this.records.length; i++) {
      order.push(i);
    }
    // 默认「按应用分组」：同一个 App 的不同账号必须相邻，不能按添加顺序散开
    if (this.sortMode === 'issuer') {
      order.sort((left: number, right: number): number => this.compareByIssuer(left, right));
    } else if (this.sortMode === SORT_MODE_NAME) {
      order.sort((left: number, right: number): number => this.compareByName(left, right));
    }
    for (let k = 0; k < order.length; k++) {
      const i: number = order[k];
      const record: AccountRecord = this.records[i];
      const haystack: string = (record.issuer + ' ' + record.account).toLowerCase();
      if (keyword.length > 0 && haystack.indexOf(keyword) < 0) {
        continue;
      }
      const found: AccountItem | undefined = existing.get(record.id);
      const item: AccountItem = found !== undefined ? found : new AccountItem();
      item.id = record.id;
      item.issuer = record.issuer.length > 0 ? record.issuer : record.account;
      item.account = record.issuer.length > 0 ? record.account : '';
      item.code = this.codes[i];
      item.displayCode = this.formatCode(this.codes[i]);
      item.period = record.period;
      item.remaining = secondsRemaining(now, record.period);
      item.ring.total = record.period;
      item.ring.value = secondsRemainingFloat(now, record.period);
      const badge: BrandBadge | null = brandBadgeFor(record.issuer, record.account);
      if (badge !== null) {
        item.badgeIcon = badge.icon;
        item.badgeColor = badge.color;
        item.badgeTint = badge.tint;
      } else {
        item.badgeIcon = null;
        item.badgeColor = '';
        item.badgeTint = true;
      }
      list.push(item);
    }
    this.items = list;
  }

  /* #endregion */

  /* #region 账号操作 */
  // 复制验证码到系统剪贴板；标记 LOCALDEVICE，避免被跨设备同步。
  private async copyCode(item: AccountItem): Promise<void> {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, item.code);
      const property: pasteboard.PasteDataProperty = data.getProperty();
      property.shareOption = pasteboard.ShareOption.LOCALDEVICE;
      data.setProperty(property);
      const board: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      await board.setData(data);
      promptAction.showToast({ message: '已复制 ' + item.displayCode });
    } catch (err) {
      promptAction.showToast({ message: '复制失败' });
    }
  }

  // 长按卡片：只提供“编辑/删除”两个动作，避免首页堆太多入口。
  private showActions(item: AccountItem): void {
    AlertDialog.show({
      title: item.issuer,
      message: '选择要执行的操作',
      primaryButton: {
        value: '编辑',
        action: () => {
          this.openEdit(item.id);
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.confirmDelete(item);
        }
      }
    });
  }

  // 通过全局 AppStorage 把账号 id 传给 EditAccount 页面（路由参数保持简单）。
  private openEdit(id: string): void {
    AppStorage.setOrCreate<string>('authyh_editing_id', id);
    router.pushUrl({ url: 'pages/EditAccount' });
  }

  // 删除前二次确认；删除后重新加载，避免界面残留。
  private confirmDelete(item: AccountItem): void {
    AlertDialog.show({
      title: '删除账号',
      message: '确认删除「' + item.issuer + '」？删除后需重新扫码或手动添加。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.removeAccount(item.id);
        }
      }
    });
  }

  private async removeAccount(id: string): Promise<void> {
    try {
      await deleteAccount(id);
      await this.reload();
      promptAction.showToast({ message: '已删除' });
    } catch (err) {
      promptAction.showToast({ message: '删除失败' });
    }
  }

  /* #endregion */

  /* #region 视图切换与 UI 构建器 */
  // 搜索按钮：展开原生 Search 栏；关闭时清空关键词并恢复完整列表。
  private toggleSearch(): void {
    this.showSearch = !this.showSearch;
    if (!this.showSearch && this.keyword.length > 0) {
      this.keyword = '';
      this.rebuild(Date.now());
    }
  }

  // 列表/卡片切换。
  private toggleView(): void {
    this.viewMode = this.viewMode === 'list' ? 'grid' : 'list';
  }

  private glassGradient(): Array<[ResourceColor, number]> {
    return [
      [$r('app.color.glass_top'), 0],
      [$r('app.color.glass_mid'), 0.55],
      [$r('app.color.glass_bottom'), 1]
    ];
  }

  // 原生毛玻璃圆形按钮：系统背景模糊 + 白色渐变高光 + 细边 + 柔阴影，无实色背板。
  @Builder
  glassIconButton(symbol: Resource, label: string, action: () => void, size: number, iconSize: number) {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
        .linearGradient({ angle: 180, colors: this.glassGradient() })
      SymbolGlyph(symbol)
        .fontSize(iconSize)
        .fontColor([$r('app.color.text_primary')])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
    }
    .width(size)
    .height(size)
    .borderRadius(size / 2)
    .clip(true)
    .border({ width: 0.5, color: $r('app.color.glass_border') })
    .shadow({ radius: 12, color: $r('app.color.glass_shadow'), offsetX: 0, offsetY: 4 })
    .onClick(action)
    .accessibilityText(label)
  }

  // 右下角主操作：添加账号。使用实色 FAB，和悬浮工具栏的毛玻璃按钮区分主次。
  @Builder
  addButton() {
    Stack() {
      SymbolGlyph($r('sys.symbol.plus'))
        .fontSize(24)
        .fontColor([Color.White])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
    }
    .width(52)
    .height(52)
    .borderRadius(26)
    .backgroundColor($r('app.color.fab_bg'))
    .shadow({ radius: 14, color: $r('app.color.glass_shadow'), offsetX: 0, offsetY: 5 })
    .onClick(() => {
      router.pushUrl({ url: 'pages/AddAccount' });
    })
    .accessibilityText('添加账号')
  }

  // 顶部两角：左上搜索、右上设置；中间留空，让页面看起来是悬浮图标而不是标题栏。
  @Builder
  topBar() {
    Row() {
      this.glassIconButton($r('sys.symbol.magnifyingglass'), '搜索', () => {
        this.toggleSearch();
      }, 44, 20)
      Blank()
      this.glassIconButton($r('sys.symbol.gearshape'), '设置', () => {
        router.pushUrl({ url: 'pages/Settings' });
      }, 44, 20)
    }
    .width('100%')
    .height(44)
    .padding({ left: 20, right: 20 })
    .margin({ top: 8 })
  }

  // 搜索态：用原生 Search 替换顶部按钮，右侧保留关闭按钮。
  @Builder
  searchBar() {
    Row({ space: 10 }) {
      Search({ value: this.keyword, placeholder: '搜索站点或账号' })
        .layoutWeight(1)
        .height(44)
        .borderRadius(22)
        .backgroundColor($r('app.color.search_bg'))
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary'))
        .placeholderFont({ size: 14 })
        .textFont({ size: 14 })
        .defaultFocus(true)
        .onChange((value: string) => {
          this.keyword = value;
          this.rebuild(Date.now());
        })
      this.glassIconButton($r('sys.symbol.xmark'), '关闭搜索', () => {
        this.toggleSearch();
      }, 44, 18)
    }
    .width('100%')
    .height(44)
    .padding({ left: 20, right: 20 })
    .margin({ top: 8 })
  }

  // 底部两角：左下切换列表/卡片，右下添加。图标显示的是“点下去会切到的视图”。
  @Builder
  bottomBar() {
    Row() {
      if (this.viewMode === 'list') {
        this.glassIconButton($r('sys.symbol.square_grid_2x2'), '切换到卡片视图', () => {
          this.toggleView();
        }, 52, 22)
      } else {
        this.glassIconButton($r('sys.symbol.list_bullet'), '切换到列表视图', () => {
          this.toggleView();
        }, 52, 22)
      }
      Blank()
      this.addButton()
    }
    .width('100%')
    .height(52)
    .padding({ left: 20, right: 20 })
    .margin({ bottom: 12 })
  }

  // 空库提示。
  @Builder
  emptyState() {
    Column({ space: 10 }) {
      Text('还没有账号')
        .fontSize(18)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      Text('点右下角 + 添加第一个验证码')
        .fontSize(13)
        .fontColor($r('app.color.text_tertiary'))
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  /* #endregion */

  /* #region build */
  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 内容层：顶部/底部只留 padding，不放实色导航栏；列表自身滚动
      Column() {
        if (this.timeWarning && !this.locked) {
          Row() {
            Text('系统未开启自动时间校准，验证码可能不正确')
              .fontSize(12)
              .fontColor($r('app.color.danger_text'))
              .layoutWeight(1)
          }
          .width('100%')
          .padding(10)
          .margin({ left: 20, right: 20, bottom: 6 })
          .backgroundColor($r('app.color.danger_bg'))
          .borderRadius(12)
        }

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(12)
            .fontColor($r('app.color.danger'))
            .padding({ left: 22, right: 22, top: 4, bottom: 4 })
        }

        if (this.loading) {
          Column() {
            LoadingProgress()
              .width(40)
              .height(40)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.accountCount === 0) {
          this.emptyState()
        } else if (this.items.length === 0) {
          Text('没有匹配的账号')
            .fontSize(14)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
        } else if (this.viewMode === 'list') {
          List({ space: 12 }) {
            ForEach(this.items, (item: AccountItem) => {
              ListItem() {
                AccountCardView({
                  item: item,
                  onCopy: (target: AccountItem): void => {
                    this.copyCode(target);
                  },
                  onActions: (target: AccountItem): void => {
                    this.showActions(target);
                  }
                })
              }
            }, (item: AccountItem) => item.id)
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 20, right: 20 })
          .scrollBar(BarState.Off)
        } else {
          Grid() {
            ForEach(this.items, (item: AccountItem) => {
              GridItem() {
                GridCardView({
                  item: item,
                  onCopy: (target: AccountItem): void => {
                    this.copyCode(target);
                  },
                  onActions: (target: AccountItem): void => {
                    this.showActions(target);
                  }
                })
              }
              .height(112)
            }, (item: AccountItem) => item.id)
          }
          .columnsTemplate('1fr 1fr')
          .columnsGap(12)
          .rowsGap(12)
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 20, right: 20 })
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .padding({ top: CONTENT_TOP_INSET, bottom: CONTENT_BOTTOM_INSET })

      // 悬浮控件层：独立圆形按钮，没有整条背板；内容区域不会被遮挡
      Column() {
        if (this.showSearch) {
          this.searchBar()
        } else {
          this.topBar()
        }
        Blank()
        this.bottomBar()
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)

      // 锁定层：盖住账号内容，仍保留页面背景；解锁按钮走系统认证
      if (this.locked) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor($r('app.color.page_bg'))
        Column({ space: 14 }) {
          Text('AuthyH')
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text('已锁定')
            .fontSize(14)
            .fontColor($r('app.color.text_secondary'))
          Button('解锁')
            .width(150)
            .height(42)
            .margin({ top: 8 })
            .onClick(() => {
              this.unlock();
            })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
      }
    }
    // .width('100%')
    // .height('100%')
    // .backgroundColor($r('app.color.page_bg'))
    // .padding({ top: this.safeTop, bottom: this.safeBottom })
    // .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
  /* #endregion */
}
