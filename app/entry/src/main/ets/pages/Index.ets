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
import { isAppLockEnabled, getLastBackupAt, getSortMode, isBackupPrompted, setBackupPrompted } from '../lib/settings';
import { issuerColor, issuerInitial } from '../lib/icons';
import { BrandBadge, brandBadgeFor } from '../lib/brandIcons';
import { isAutoTimeEnabled } from '../lib/timecheck';
import { setWindowPrivacy } from '../lib/privacy';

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

@Entry
@Component
struct Index {
  @State items: AccountItem[] = [];
  @State keyword: string = '';
  @State showSearch: boolean = false;
  @State viewMode: string = 'list';
  @State loading: boolean = true;
  @State errorText: string = '';
  @State locked: boolean = false;
  @State timeWarning: boolean = false;
  @State accountCount: number = 0;
  private records: AccountRecord[] = [];
  private secrets: Uint8Array[] = [];
  private codes: string[] = [];
  private lastCounters: number[] = [];
  private timerId: number = -1;
  private refreshing: boolean = false;
  private appLockEnabled: boolean = false;
  private lastUnlockAt: number = 0;
  private sortMode: string = 'created';
  private windowObj: window.Window | null = null;
  private pageVisible: boolean = false;
  private ringSync: displaySync.DisplaySync | null = null;

  aboutToAppear(): void {
    this.timeWarning = !isAutoTimeEnabled();
    this.timerId = setInterval(() => {
      this.tick();
    }, 1000);
    this.startRingSync();
    this.checkAppLockOnce();
    this.registerScreenshotGuard();
  }

  private async registerScreenshotGuard(): Promise<void> {
    try {
      const win: window.Window = await window.getLastWindow(getContext(this));
      this.windowObj = win;
      win.on('screenshot', () => {
        if (!this.pageVisible) {
          return;
        }
        hilog.info(0x0000, 'authyh', 'screenshot event received');
        promptAction.showToast({ message: '已禁止截屏，验证码不会出现在截图里' });
      });
    } catch (err) {
      hilog.error(0x0000, 'authyh', 'register screenshot guard failed: %{public}s', JSON.stringify(err));
    }
  }

  onPageShow(): void {
    this.pageVisible = true;
    // 仅验证码页防截屏；退后台时保持开启，多任务卡片才有隐私蒙层
    setWindowPrivacy(getContext(this), true);
    this.reload();
    this.maybeRelock();
    this.startRingSync();
  }

  onPageHide(): void {
    this.pageVisible = false;
    this.stopRingSync();
  }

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

  private appContext(): common.UIAbilityContext {
    return getContext(this) as common.UIAbilityContext;
  }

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
        this.sortMode = await getSortMode(this.appContext());
      } catch (err) {
        this.sortMode = 'created';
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

  private async tick(): Promise<void> {
    if (this.refreshing || this.records.length === 0) {
      return;
    }
    await this.refreshCodes(false);
  }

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
    if (this.sortMode === 'name') {
      order.sort((left: number, right: number): number => {
        const a: string = (this.records[left].issuer + ' ' + this.records[left].account).toLowerCase();
        const b: string = (this.records[right].issuer + ' ' + this.records[right].account).toLowerCase();
        if (a < b) {
          return -1;
        }
        if (a > b) {
          return 1;
        }
        return 0;
      });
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

  private openEdit(id: string): void {
    AppStorage.setOrCreate<string>('authyh_editing_id', id);
    router.pushUrl({ url: 'pages/EditAccount' });
  }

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

  @Builder
  topIcon(icon: Resource, action: () => void) {
    Row() {
      Image(icon)
        .width(22)
        .height(22)
        .fillColor($r('app.color.text_primary'))
    }
    .width(44)
    .height(44)
    .justifyContent(FlexAlign.Center)
    .onClick(action)
  }

  @Builder
  segment(icon: Resource, mode: string) {
    Row() {
      Image(icon)
        .width(18)
        .height(18)
        .fillColor(this.viewMode === mode ? Color.White : $r('app.color.text_secondary'))
    }
    .width(58)
    .height(32)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.viewMode === mode ? $r('app.color.fab_bg') : Color.Transparent)
    .borderRadius(10)
    .onClick(() => {
      this.viewMode = mode;
    })
  }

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

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column() {
        Row() {
          this.topIcon($r('app.media.ic_search'), () => {
            this.showSearch = !this.showSearch;
          })
          Blank()
          Row({ space: 0 }) {
            this.segment($r('app.media.ic_list'), 'list')
            this.segment($r('app.media.ic_grid'), 'grid')
          }
          .padding(3)
          .backgroundColor($r('app.color.chip_bg'))
          .borderRadius(13)
          Blank()
          this.topIcon($r('app.media.ic_settings'), () => {
            router.pushUrl({ url: 'pages/Settings' });
          })
        }
        .width('100%')
        .height(64)
        .padding({ left: 8, right: 8, top: 6 })

        if (this.showSearch) {
          TextInput({ placeholder: '搜索站点或账号', text: this.keyword })
            .height(42)
            .fontSize(14)
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(12)
            .margin({ left: 20, right: 20, top: 2, bottom: 4 })
            .onChange((value: string) => {
              this.keyword = value;
              this.rebuild(Date.now());
            })
        }

        if (this.timeWarning && !this.locked) {
          Row() {
            Text('系统未开启自动时间校准，验证码可能不正确')
              .fontSize(12)
              .fontColor($r('app.color.danger_text'))
              .layoutWeight(1)
          }
          .width('100%')
          .padding(10)
          .margin({ left: 20, right: 20, top: 6 })
          .backgroundColor($r('app.color.danger_bg'))
          .borderRadius(12)
        }

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(12)
            .fontColor($r('app.color.danger'))
            .padding({ left: 22, right: 22, top: 8 })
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
          .padding({ left: 20, right: 20, top: 32, bottom: 96 })
          .scrollBar(BarState.Off)
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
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
          .padding({ left: 20, right: 20, top: 32, bottom: 96 })
          .scrollBar(BarState.Off)
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.page_bg'))

      Row() {
        Image($r('app.media.ic_plus'))
          .width(26)
          .height(26)
          .fillColor(Color.White)
      }
      .width(58)
      .height(58)
      .justifyContent(FlexAlign.Center)
      .backgroundColor($r('app.color.fab_bg'))
      .borderRadius(29)
      .margin({ right: 22, bottom: 34 })
      .onClick(() => {
        router.pushUrl({ url: 'pages/AddAccount' });
      })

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
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_bg'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
