// 添加账号页
//
// 三种入口：
// 1. 扫码：申请相机权限 → 系统扫一扫 → 解析 otpauth://；
// 2. 相册：系统选择一张图片，本机识别账号绑定或迁移二维码；
// 3. 手动：输入站点/账号/Base32 密钥。
//
// 顶部关闭（官方控件，不是自绘按钮）：
// - 页面内容放在 NavDestination 里，标题栏由系统渲染，关闭控件就是官方返回键，图标换成 X；
// - API 26 起通过 NavigationTitleOptions.systemMaterial 给返回键背板挂沉浸光感；
//   API 20~25 或设备不支持时保持系统默认标题栏，不调用任何 26 API；
// - 官方返回键（onBackPressed）与系统返回键（onBackPress）都收口到 closePage()，整页只有一个关闭控件；
// - 根 Navigation 不设标题且 hideBackButton(true)：官方文档明确此时不显示标题栏，不会出现第二个返回键。
//
// 安全：手动密钥属于敏感内容，页面显示时跟随“禁止截屏”设置；
// 页面隐藏时用 pageVisible 丢弃延迟的隐私回调，避免覆盖其他页面。

/* #region 导入 */
import { t } from '../lib/localeText';
import { TextModifier, LengthMetrics } from '@kit.ArkUI';
import { abilityAccessCtrl, common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { LAUNCHER_SCAN_ACTIVE, LauncherScanRoute } from '../lib/launcherScan';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import {
  AccountRecord,
  NewAccountCheck,
  OtpConfig,
  ParsedOtpAuth,
  StoredAccount,
  base32Decode,
  buildImportedAccount,
  checkNewAccount,
  distinctAccountName,
  generateAccountId,
  parseOtpAuthUriStrict,
  validateOtpConfig
} from '../lib/totp';
import { addAccount, loadAllAccounts } from '../lib/storage';
import { pickPhotoQr } from '../lib/photoQr';
import { setWindowPrivacy } from '../lib/privacy';
import { isScreenshotBlocked } from '../lib/settings';
import { showPopupAlert, showPopupToast, titleBarMaterial } from '../lib/popupMaterial';
import { AppLockGate } from '../lib/appLockGate';
import { AppLockCover } from '../components/AppLockCover';
/* #endregion */

// 本地路由栈里的目标页名称：内容由 destinationBuilder 构建，不依赖系统路由表。
const DESTINATION_NAME: string = 'AddAccountContent';
const NATIVE_SCAN_CANCELED: number = 1000500002;

@Entry
@Component
struct AddAccount {
  /* #region 状态与生命周期 */
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  @State mode: string = 'scan';
  @State issuer: string = '';
  @State account: string = '';
  @State secretText: string = '';
  @State errorText: string = '';
  @State busy: boolean = false;
  @State choosingPhoto: boolean = false;
  @State quickScanOpening: boolean = false;
  private fromLauncher: boolean = false;
  private autoScanStarted: boolean = false;
  private pageVisible: boolean = false;
  // 全局应用锁：锁定时先遮蔽；桌面快捷扫码的自动扫码必须等解锁后再触发。
  @StorageProp('appLockLocked') @Watch('onGlobalLockChanged') appLockLocked: boolean = true;
  private lockCleanupId: number = -1;
  private lockRevision: number = 0;
  // 页面内容所在的 NavDestination 由本地路由栈承载：官方返回键才有确定性的拦截点（onBackPressed）。
  private pathStack: NavPathStack = new NavPathStack();
  private destinationPushed: boolean = false;
  // 关闭只执行一次：官方返回键、系统返回键、保存成功可能同时触发，避免连退两层。
  private closing: boolean = false;
  // 标题栏选项只构建一次：材质参数重复创建会触发系统重算。
  private titleBarOptions: NavigationTitleOptions = {
    backgroundColor: $r('app.color.page_bg')
  };
  // 标题文字样式：沿用原页面标题（18fp 加粗、主题主色），只改字体不改布局。
  // 属性在 aboutToAppear 里逐项设置：链式调用的返回类型是 Attribute 基类，直接赋给 Modifier 字段会类型不匹配。
  private titleTextModifier: TextModifier = new TextModifier();

  aboutToAppear(): void {
    try {
      this.lockCleanupId = AppLockGate.get().registerCleanup(() => {
        this.handleLockedCleanup();
      });
    } catch (err) {
      this.lockCleanupId = -1;
    }
    try {
      const params: LauncherScanRoute = this.getUIContext().getRouter().getParams() as LauncherScanRoute;
      this.fromLauncher = AppStorage.get<boolean>(LAUNCHER_SCAN_ACTIVE) === true && params?.launcherScan === true;
      this.quickScanOpening = this.fromLauncher;
    } catch (err) {
      this.fromLauncher = false;
    }
    this.titleTextModifier.fontSize(18);
    this.titleTextModifier.fontWeight(FontWeight.Bold);
    this.titleTextModifier.fontColor($r('app.color.text_primary'));
    this.titleBarOptions.mainTitleModifier = this.titleTextModifier;
    // 标题栏起始内边距 12vp：与设置页标题栏左内边距保持一致（官方 paddingStart 仅在显示返回键 + 非自定义标题时生效）。
    this.titleBarOptions.paddingStart = LengthMetrics.vp(12);
    this.applyTitleMaterial();
  }

  onPageShow(): void {
    this.pageVisible = true;
    this.applyPrivacySetting();
    this.ensureDestination();
  }

  aboutToDisappear(): void {
    this.closing = true;
    if (this.lockCleanupId >= 0) {
      try {
        AppLockGate.get().unregisterCleanup(this.lockCleanupId);
      } catch (err) {
        // 门控未安装时忽略。
      }
      this.lockCleanupId = -1;
    }
    this.secretText = '';
    if (this.fromLauncher) {
      AppStorage.setOrCreate(LAUNCHER_SCAN_ACTIVE, false);
    }
  }

  // 全局锁生效 / 后台清理：先遮蔽，再清掉手动输入的密钥等敏感输入。
  // 不主动关闭页面；桌面快捷扫码等解锁后再自动继续，取消/失败都不会绕过锁。
  private handleLockedCleanup(): void {
    this.lockRevision++;
    this.secretText = '';
    this.errorText = '';
  }

  private onGlobalLockChanged(): void {
    if (this.appLockLocked) {
      this.handleLockedCleanup();
    } else {
      // 从桌面快捷方式进入且尚未开始扫码：解锁后才自动拉起扫码。
      this.startLauncherScanOnce();
    }
  }

  onPageHide(): void {
    this.pageVisible = false;
  }

  // 系统返回键：与官方返回键走同一出口，直接关闭整个页面。
  onBackPress(): boolean {
    this.closePage();
    return true;
  }

  // 手动输入密钥属于敏感内容：跟随「禁止截屏」设置
  private async applyPrivacySetting(): Promise<void> {
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    let blocked: boolean = true;
    try {
      blocked = await isScreenshotBlocked(context);
    } catch (err) {
      blocked = true;
    }
    if (!this.pageVisible) {
      return;
    }
    await setWindowPrivacy(context, blocked);
  }

  // API 26+：给官方返回键背板挂沉浸光感（标题栏材质生效范围＝返回键背板、menu 背板）。
  // API 20~25 / 设备不支持：保持系统默认标题栏，绝不因为装饰效果影响添加账号主流程。
  private applyTitleMaterial(): void {
    this.titleBarOptions.systemMaterial = titleBarMaterial();
  }

  // 把页面内容压入本地路由栈（幂等）。
  // 官方文档不建议在 aboutToAppear 里做栈操作（页面尚未构建完成），所以放在 onPageShow。
  private ensureDestination(): void {
    if (this.destinationPushed || this.pathStack.size() > 0) {
      return;
    }
    try {
      this.pathStack.pushPath({ name: DESTINATION_NAME }, false);
      this.destinationPushed = true;
    } catch (err) {
      hilog.error(0x0000, 'tauthh', 'push add-account destination failed: %{public}s', (err as Error).message);
    }
  }

  // 统一关闭出口：官方返回键、系统返回键、扫码/保存成功都走这里。
  private closePage(): void {
    if (this.closing) {
      return;
    }
    this.closing = true;
    this.secretText = '';
    this.getUIContext().getRouter().back();
  }

  private beginSystemFlow(reason: string): number {
    try {
      return AppLockGate.get().beginSystemFlow(reason);
    } catch (err) {
      return -1;
    }
  }

  private endSystemFlow(token: number): void {
    if (token < 0) {
      return;
    }
    try {
      AppLockGate.get().endSystemFlow(token);
    } catch (err) {
      // 系统流程登记失败不影响主流程。
    }
  }

  /* #endregion */

  /* #region 数据操作 */
  // 新建账号的默认参数：SHA1 / 6 位 / 30 秒 / TOTP；排序值用当前时间。
  private buildRecord(issuer: string, account: string): AccountRecord {
    const now: number = Date.now();
    const record: AccountRecord = {
      id: generateAccountId(now, Math.random()),
      issuer: issuer,
      account: account,
      algorithm: 'SHA1',
      digits: 6,
      period: 30,
      type: 'totp',
      counter: 0,
      sortOrder: now,
      iconKey: '',
      createdAt: now
    };
    return record;
  }

  // 用协议参数（算法/位数/周期）完整构造记录，避免扫码保存时被默认值覆盖。
  private buildRecordFromParsed(parsed: ParsedOtpAuth): AccountRecord {
    const now: number = Date.now();
    const stored: StoredAccount = buildImportedAccount(parsed, generateAccountId(now, Math.random()), now, now);
    return stored.record;
  }

  // 新增账号统一入口（扫码 / 手动）：先与本机账号比对，读不到现有账号时不写入，避免重复。
  private async saveNew(stored: StoredAccount): Promise<void> {
    const revision: number = this.lockRevision;
    let existing: StoredAccount[];
    try {
      existing = await loadAllAccounts();
    } catch (err) {
      this.errorText = t('无法读取现有账号，尚未添加，请重试');
      return;
    }
    if (this.closing) {
      return;
    }
    if (this.appLockLocked || revision !== this.lockRevision) {
      this.errorText = t('应用已锁定，尚未添加，请解锁后重试');
      return;
    }
    const check: NewAccountCheck = checkNewAccount(existing, stored);
    if (check === 'exists') {
      this.errorText = t('该账号已存在');
      return;
    }
    if (check === 'conflict') {
      this.confirmAddCopy(stored, distinctAccountName(existing, stored.record.issuer, stored.record.account));
      return;
    }
    await this.persistNew(stored);
  }

  // 同名但密钥不同（常见于网站重置两步验证）：由用户确认后另存一份，绝不覆盖旧密钥。
  private confirmAddCopy(stored: StoredAccount, copyName: string): void {
    const record: AccountRecord = stored.record;
    const revision: number = this.lockRevision;
    showPopupAlert(this.getUIContext(), {
      title: t('存在同名账号'),
      message: t('已有同名账号，但密钥或参数不同，常见于网站重新设置了两步验证。')
        + t('继续会另存一份带新标记的账号，原账号不会被覆盖。请确认新验证码可用后，再删除旧的。'),
      primaryButton: {
        value: t('取消'),
        action: () => {
        }
      },
      secondaryButton: {
        value: t('另存'),
        action: () => {
          if (this.appLockLocked || this.lockRevision !== revision) return;
          record.account = copyName;
          this.addCopy(stored);
        }
      }
    });
  }

  private async addCopy(stored: StoredAccount): Promise<void> {
    if (this.busy || this.closing || this.appLockLocked) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    await this.persistNew(stored);
    this.busy = false;
  }

  private async persistNew(stored: StoredAccount): Promise<void> {
    if (this.appLockLocked || this.closing) return;
    const revision: number = this.lockRevision;
    try {
      await addAccount(stored);
    } catch (err) {
      this.errorText = t('保存失败，请重试');
      return;
    }
    if (this.appLockLocked || this.closing || revision !== this.lockRevision) return;
    const record: AccountRecord = stored.record;
    showPopupToast(this.getUIContext(), t('已添加 ') + (record.issuer.length > 0 ? record.issuer : record.account));
    this.closePage();
  }

  // 处理扫码结果：Google 迁移二维码转交导入页；普通 otpauth 严格解析并保留协议参数。
  // 扫码期间上过锁（例如熄屏）且尚未解锁：不解析、不写入。
  private async handleScanValue(value: string): Promise<void> {
    if (this.appLockLocked) {
      this.errorText = t('应用已锁定，请解锁后重新扫描');
      return;
    }
    const text: string = value.trim();
    if (text.indexOf('otpauth-migration://') === 0) {
      this.errorText = '';
      try {
        await this.getUIContext().getRouter().replaceUrl({
          url: 'pages/Import',
          params: { googleMigrationUri: text, from: 'scan' }
        });
      } catch (err) {
        this.errorText = t('打开迁移导入失败，请稍后重试');
      }
      return;
    }
    if (text.indexOf('otpauth://') !== 0) {
      this.errorText = t('无法识别的二维码，请扫描网站两步验证设置里的二维码');
      return;
    }
    let parsed: ParsedOtpAuth;
    try {
      parsed = parseOtpAuthUriStrict(text);
    } catch (err) {
      this.errorText = t('二维码内容无法导入：') + (err as Error).message;
      return;
    }
    if (parsed.type !== 'totp') {
      this.errorText = t('暂不支持 HOTP 类型验证码');
      return;
    }
    const record: AccountRecord = this.buildRecordFromParsed(parsed);
    const stored: StoredAccount = {
      record: record,
      secret: parsed.secret
    };
    await this.saveNew(stored);
  }

  // 扫码入口：运行时申请相机权限，再调用系统扫一扫；用户取消不报错。
  private async scan(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    const revision: number = this.lockRevision;
    const flowToken: number = this.beginSystemFlow(t('添加账号扫码'));
    try {
      if (canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
        const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
        const atManager = abilityAccessCtrl.createAtManager();
        const permResult = await atManager.requestPermissionsFromUser(context, ['ohos.permission.CAMERA']);
        if (permResult.authResults.length === 0 || permResult.authResults[0] !== 0) {
          this.errorText = t('未授予相机权限，无法扫码');
          return;
        }
        if (this.closing || this.appLockLocked || revision !== this.lockRevision) {
          return;
        }
        const options: scanBarcode.ScanOptions = {
          scanTypes: [scanCore.ScanType.ALL]
        };
        const scanResult: scanBarcode.ScanResult = await scanBarcode.startScanForResult(context, options);
        if (!this.closing && revision === this.lockRevision && !this.appLockLocked) {
          await this.handleScanValue(scanResult.originalValue);
        }
      } else {
        this.errorText = t('此设备不支持系统扫码，请手动添加');
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      if (error.code === NATIVE_SCAN_CANCELED) {
        if (this.fromLauncher) {
          this.closePage();
        }
      } else if (!this.closing) {
        this.errorText = t('扫码失败，请重试');
      }
    } finally {
      this.endSystemFlow(flowToken);
      this.busy = false;
      this.quickScanOpening = false;
    }
  }

  private async scanFromAlbum(): Promise<void> {
    if (this.busy || this.closing) {
      return;
    }
    this.busy = true;
    this.choosingPhoto = true;
    this.errorText = '';
    const revision: number = this.lockRevision;
    const flowToken: number = this.beginSystemFlow(t('从相册识别二维码'));
    try {
      const value: string | null = await pickPhotoQr(false);
      if (value !== null && !this.closing && revision === this.lockRevision && !this.appLockLocked) {
        await this.handleScanValue(value);
      }
    } catch (err) {
      if (!this.closing) {
        this.errorText = (err as Error).message;
      }
    } finally {
      this.endSystemFlow(flowToken);
      this.choosingPhoto = false;
      this.busy = false;
    }
  }

  private startLauncherScanOnce(): void {
    if (!this.fromLauncher || this.autoScanStarted || this.closing || !this.pageVisible) {
      return;
    }
    // 桌面快捷扫码只是请求：锁定时不得拉起相机，等解锁回调（onGlobalLockChanged）再继续。
    let locked: boolean = true;
    try {
      locked = AppLockGate.get().isLockedNow();
    } catch (err) {
      locked = true;
    }
    if (locked) {
      return;
    }
    this.autoScanStarted = true;
    this.scan();
  }

  // 手动保存：校验名称/密钥 → Base32 解码 → 校验 OTP 参数 → 去重 → 写入。
  private async saveManual(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      const issuer: string = this.issuer.trim();
      const account: string = this.account.trim();
      if (issuer.length === 0 && account.length === 0) {
        this.errorText = t('请填写站点名称或账号');
        return;
      }
      if (this.secretText.trim().length === 0) {
        this.errorText = t('请填写密钥（Base32）');
        return;
      }
      const secret: Uint8Array = base32Decode(this.secretText);
      const config: OtpConfig = {
        secret: secret,
        algorithm: 'SHA1',
        digits: 6,
        period: 30
      };
      validateOtpConfig(config);
      const record: AccountRecord = this.buildRecord(issuer, account);
      const stored: StoredAccount = {
        record: record,
        secret: secret
      };
      await this.saveNew(stored);
    } catch (err) {
      this.errorText = t('保存失败，请检查密钥是否正确');
    } finally {
      this.busy = false;
    }
  }

  /* #endregion */

  /* #region UI 构建器 */
  // 页面内容 + 官方标题栏：关闭控件是系统渲染的返回键（图标 X，无障碍播报「关闭」）。
  // 只接 name：navDestination 的回调类型是 (name, param)，少参数函数可赋值；ArkTS 不支持 unknown 类型声明。
  @Builder
  destinationBuilder(name: string) {
    if (name === DESTINATION_NAME) {
      NavDestination() {
        Column() {
          // 当前模式内容（扫码 / 手动）；外层固定高度，内部 layoutWeight 才能撑开
          if (this.quickScanOpening) {
            Column({ space: 10 }) {
              LoadingProgress()
                .width(32)
                .height(32)
                .color($r('app.color.accent'))
              Text(t('正在打开扫一扫…'))
                .fontSize(14)
                .fontColor($r('app.color.text_secondary'))
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
          } else if (this.mode === 'scan') {
            this.scanContent()
          } else {
            this.manualContent()
          }
        }
        .width('100%')
        .height('100%')
      }
      .title(this.quickScanOpening ? t('扫一扫') : t('添加账号'), this.titleBarOptions)
      .onShown(() => {
        this.startLauncherScanOnce();
      })
      .hideBackButton(false)
      .onBackPressed(() => {
        // 返回 true：接管官方返回键，改为关闭整个页面，避免弹出后露出空的根页面。
        this.closePage();
        return true;
      })
      .backgroundColor($r('app.color.page_bg'))
    }
  }

  @Builder
  fieldLabel(text: string) {
    Text(text)
      .fontSize(13)
      .fontColor($r('app.color.text_secondary'))
      .width('100%')
      .textAlign(TextAlign.Start)
  }

  // 扫码模式内容：说明 + 扫码按钮 + 切换手动输入。
  @Builder
  scanContent() {
    Scroll() {
      Column() {
        Text(t('扫描网站两步验证二维码，也可从相册选图识别'))
          .fontSize(15)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ left: 22, right: 22, top: 8 })

        Blank(24)

        Column() {
          Image($r('app.media.ic_scan'))
            .width(76)
            .height(76)
            .fillColor($r('app.color.accent'))
        }
        .width(190)
        .height(190)
        .borderRadius(95)
        .backgroundColor($r('app.color.card_bg'))
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        Text(t('将二维码放入取景框内即可自动识别'))
          .fontSize(12)
          .fontColor($r('app.color.text_tertiary'))
          .margin({ top: 14 })

        Blank(24)

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(13)
            .fontColor($r('app.color.danger'))
            .width('100%')
            .textAlign(TextAlign.Center)
            .margin({ bottom: 10 })
        }

        Button(this.busy && !this.choosingPhoto ? t('正在打开相机…') : t('扫描二维码'))
          .width('100%')
          .height(52)
          .borderRadius(14)
          .backgroundColor($r('app.color.accent'))
          .fontColor(Color.White)
          .fontSize(16)
          .enabled(!this.busy)
          .onClick(() => {
            this.scan();
          })

        Button(this.choosingPhoto ? t('正在识别…') : t('从相册识别二维码'), { buttonStyle: ButtonStyleMode.TEXTUAL })
          .width('100%')
          .constraintSize({ minHeight: 48 })
          .fontSize(16)
          .fontColor($r('app.color.accent'))
          .enabled(!this.busy)
          .margin({ top: 4 })
          .onClick(() => {
            this.scanFromAlbum();
          })

        Text(t('没有二维码？手动输入密钥'))
          .fontSize(14)
          .fontColor($r('app.color.accent'))
          .margin({ top: 16, bottom: 8 })
          .onClick(() => {
            if (this.busy) return;
            this.errorText = '';
            this.mode = 'manual';
          })

        Text(t('从其他验证器导入（Google / 2FAS / Aegis 等）'))
          .fontSize(14)
          .fontColor($r('app.color.accent'))
          .margin({ top: 8, bottom: 20 })
          .onClick(() => {
            if (this.busy) return;
            this.errorText = '';
            this.getUIContext().getRouter().pushUrl({ url: 'pages/Import' });
          })
      }
      .width('100%')
      .padding({ left: 20, right: 20 })
    }
    .width('100%')
    .layoutWeight(1)
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
  }

  // 手动模式内容：站点、账号、Base32 密钥三个输入框。
  @Builder
  manualContent() {
    Scroll() {
      Column({ space: 14 }) {
        Column({ space: 14 }) {
          Column({ space: 6 }) {
            this.fieldLabel(t('站点名称'))
            TextInput({ placeholder: t('例如 GitHub'), text: this.issuer })
              .height(44)
              .fontSize(14)
              .backgroundColor($r('app.color.input_bg'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_quaternary'))
              .borderRadius(10)
              .onChange((value: string) => {
                this.issuer = value;
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          Column({ space: 6 }) {
            this.fieldLabel(t('账号'))
            TextInput({ placeholder: t('例如 you@example.com'), text: this.account })
              .height(44)
              .fontSize(14)
              .backgroundColor($r('app.color.input_bg'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_quaternary'))
              .borderRadius(10)
              .onChange((value: string) => {
                this.account = value;
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          Column({ space: 6 }) {
            this.fieldLabel(t('密钥'))
            TextInput({ placeholder: t('网站给出的那串字母和数字'), text: this.secretText })
              .height(44)
              .fontSize(14)
              .backgroundColor($r('app.color.input_bg'))
              .fontColor($r('app.color.text_primary'))
              .placeholderColor($r('app.color.text_quaternary'))
              .borderRadius(10)
              .onChange((value: string) => {
                this.secretText = value;
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding(16)
        .backgroundColor($r('app.color.card_bg'))
        .borderRadius(16)

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(13)
            .fontColor($r('app.color.danger'))
            .width('100%')
            .padding({ left: 6 })
        }

        Button(this.busy ? t('保存中…') : t('保存账号'))
          .width('100%')
          .height(52)
          .borderRadius(14)
          .backgroundColor($r('app.color.accent'))
          .fontColor(Color.White)
          .fontSize(16)
          .enabled(!this.busy)
          .onClick(() => {
            this.saveManual();
          })

        Text(t('返回扫码'))
          .fontSize(14)
          .fontColor($r('app.color.accent'))
          .width('100%')
          .textAlign(TextAlign.Center)
          .margin({ top: 6, bottom: 36 })
          .onClick(() => {
            this.errorText = '';
            this.mode = 'scan';
          })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 20, right: 20, top: 8 })
    }
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  /* #endregion */

  /* #region build */
  build() {
    // 全局锁遮蔽必须盖住扫码/手动密钥表单。
    Stack() {
      Column() {
        // 根 Navigation：不设标题 + 隐藏返回键 → 官方文档明确此时不显示标题栏；
        // 页面唯一的关闭控件是 NavDestination 标题栏上的官方返回键（X）。
        Navigation(this.pathStack) {
          Column()
            .width('100%')
            .height('100%')
        }
        .navDestination(this.destinationBuilder)
        .hideBackButton(true)
        .hideToolBar(true)
        .mode(NavigationMode.Stack)
        .width('100%')
        .height('100%')
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.page_bg'))
      .padding({ top: this.safeTop, bottom: this.safeBottom })
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      AppLockCover()
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_bg'))
  }
  /* #endregion */
}
