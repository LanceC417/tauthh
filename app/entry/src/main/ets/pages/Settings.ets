// 设置页
//
// 页面职责：
// 1. 备份：导出加密备份、从备份恢复、上次备份时间；
// 2. 安全：禁止截屏开关、应用锁；
// 3. 关于：版本与运行信息。
//
// 阅读提示：
// - 备份密码只用于本次加密，不落盘；
// - “禁止截屏”只影响验证码页；设置页没有验证码，始终允许截图；
// - 备份目录不在设置里展示：导出时固定写入「下载/TauthH」，第一次导出时创建，之后复用 preferences 里的 URI；
// - 排序方式已从设置移除（首页固定按应用分组）；「清除所有账号」入口已移除。

/* #region 导入 */
import { bundleManager, common, ConfigurationConstant } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AccountRecord,
  OtpConfig,
  StoredAccount,
  base32Decode,
  generateAccountId,
  generateTOTP
} from '../lib/totp';
import { deviceHmac } from '../lib/hmac';
import { loadAllAccounts, addAccount } from '../lib/storage';
import { encryptBackup, decryptBackup, backupMinPasswordLength } from '../lib/backup';
import { saveBackupFile, pickBackupFile } from '../lib/backupFile';
import { saveBackupToDefaultDir } from '../lib/backupDir';
import { authenticate, isUserAuthAvailable } from '../lib/applock';
import {
  isAppLockEnabled,
  setAppLockEnabled,
  setLastBackupAt,
  getLastBackupAt,
  isScreenshotBlocked,
  setScreenshotBlocked,
  getThemeMode,
  setThemeMode,
  normalizeThemeMode,
  themeModeLabel,
  THEME_MODE_SYSTEM,
  THEME_MODE_LIGHT,
  THEME_MODE_DARK
} from '../lib/settings';
import { isAutoTimeEnabled } from '../lib/timecheck';
import { setWindowPrivacy } from '../lib/privacy';
import { showPopupAlert, showPopupToast, dialogMaterial } from '../lib/popupMaterial';
import { HomeSurfaceModifier } from '../lib/homeSurface';
/* #endregion */

/* #region 备份密码弹窗 */
// 密码弹窗回传给设置页的校验结果：
// - message 非空：弹窗内显示这条错误文案并保持打开（文案沿用原浮层）；
// - clearInput：是否清空已输入的密码。长度不足时保留原文，解密失败时清空，与原行为一致。
interface PasswordSubmitResult {
  message: string;
  clearInput: boolean;
}

// 备份密码弹窗：官方 @CustomDialog + CustomDialogController（居中模态），替代原来的 Stack 浮层。
// - 密码用 @Link 绑定设置页的 passwordInput：取消 / 返回键 / 离开页面时设置页能确定性地清空临时密码；
// - 密码只在本轮调用里流转，不落盘、不打日志；
// - 背景交给官方容器：API 26+ 由 systemMaterial 接管，老系统走系统默认模态背景。
@CustomDialog
struct BackupPasswordDialog {
  controller: CustomDialogController
  // 'export' = 设置备份密码；'import' = 输入备份密码。打开期间不变。
  mode: string = 'export'
  // 由设置页注入：校验 / 解密后返回结果。
  submit: (password: string) => Promise<PasswordSubmitResult> = (): Promise<PasswordSubmitResult> => {
    const pass: PasswordSubmitResult = { message: '', clearInput: true };
    return Promise.resolve(pass);
  }
  // 取消按钮点击时通知设置页清理待处理数据。
  onCancel: () => void = () => {
  }
  @Link input: string
  @State error: string = ''
  @State submitting: boolean = false

  aboutToAppear(): void {
    // 每次打开都从空输入、空错误开始，绝不残留上一次输入的密码。
    this.input = '';
    this.error = '';
    this.submitting = false;
  }

  // 取消：清空临时密码 + 通知设置页清理待处理数据，再关闭弹窗。
  private handleCancel(): void {
    this.input = '';
    this.error = '';
    this.onCancel();
    this.controller.close();
  }

  private async handleConfirm(): Promise<void> {
    if (this.submitting) {
      return;
    }
    this.submitting = true;
    this.error = '';
    try {
      const result: PasswordSubmitResult = await this.submit(this.input);
      if (result.clearInput) {
        this.input = '';
      }
      if (result.message.length > 0) {
        this.error = result.message;
        return;
      }
      this.controller.close();
    } catch (err) {
      // 设置页的 submit 已兜底所有异常；这里只保证弹窗不会卡在「提交中」。
      this.input = '';
    } finally {
      this.submitting = false;
    }
  }

  build() {
    Column({ space: 12 }) {
      Text(this.mode === 'export' ? '设置备份密码' : '输入备份密码')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      Text('备份文件会用这个密码加密，至少 ' + backupMinPasswordLength() + ' 位。忘记密码将无法恢复备份。')
        .fontSize(12)
        .fontColor($r('app.color.text_tertiary'))
        .textAlign(TextAlign.Center)
      TextInput({ placeholder: '备份密码', text: this.input })
        .type(InputType.Password)
        .height(44)
        .fontSize(15)
        .backgroundColor($r('app.color.input_bg'))
        .fontColor($r('app.color.text_primary'))
        .onChange((value: string) => {
          this.input = value;
          this.error = '';
        })
      if (this.error.length > 0) {
        Text(this.error)
          .fontSize(12)
          .fontColor($r('app.color.danger'))
      }
      Row() {
        Button('取消', { buttonStyle: ButtonStyleMode.TEXTUAL })
          .layoutWeight(1)
          .constraintSize({ minHeight: 48 })
          .fontColor($r('app.color.text_primary'))
          .onClick(() => {
            this.handleCancel();
          })
        Divider()
          .vertical(true)
          .strokeWidth(0.5)
          .height(20)
          .color($r('app.color.text_tertiary'))
          .opacity(0.35)
          .hitTestBehavior(HitTestMode.None)
        Button('确定', { buttonStyle: ButtonStyleMode.TEXTUAL })
          .layoutWeight(1)
          .constraintSize({ minHeight: 48 })
          .fontColor($r('app.color.accent'))
          .enabled(!this.submitting)
          .onClick(() => {
            this.handleConfirm();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(20)
  }
}
/* #endregion */

// 本地路由栈里的目标页名称：内容由 destinationBuilder 构建，不依赖系统路由表。
const DESTINATION_NAME: string = 'SettingsContent';

enum BackupOperation {
  Idle,
  SelfTest,
  Export,
  ChooseRestoreFile,
  Decrypt,
  Restore
}

// NavDestination 原生单行标题栏（不含状态栏安全区）。
const SETTINGS_TITLE_BAR_HEIGHT: number = 56;
const SETTINGS_BACK_SIZE: number = 40;

@Entry
@Component
struct Settings {
  /* #region 状态 */
  // 安全区由 EntryAbility 写入 AppStorage
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  @State backupOperation: BackupOperation = BackupOperation.Idle;
  @State statusText: string = '';
  // 临时备份密码：只存在于本次弹窗会话，取消 / 返回键 / 离开页面时一律清空。
  @State passwordInput: string = '';
  @State appLockEnabled: boolean = false;
  // 禁止截屏：默认开启；设置页本身不拦截截图，方便反馈问题
  @State screenshotBlocked: boolean = true;
  // Fallback is checked against the manifest by tools/check_project.py.
  @State appVersion: string = 'v0.5.6';
  private appBuild: number = 1000056;
  @State lastBackupText: string = '尚未备份';
  @State autoTimeOn: boolean = true;
  @State themeMode: string = THEME_MODE_SYSTEM;
  @State diagText: string = '正在读取设备信息…';
  // 页面内容所在的 NavDestination 由本地路由栈承载：官方返回键才有确定性的拦截点（onBackPressed）。
  private pathStack: NavPathStack = new NavPathStack();
  private destinationPushed: boolean = false;
  // 关闭只执行一次：官方返回键与系统返回键可能同时触发，避免连退两层。
  private closing: boolean = false;
  // 标题栏选项只构建一次：材质参数重复创建会触发系统重算。
  private titleBarOptions: NavigationTitleOptions = { barStyle: BarStyle.STACK };
  private backSurface: HomeSurfaceModifier =
    new HomeSurfaceModifier($r('app.color.surface_fallback_button'), true);
  private pendingBackup: Uint8Array | null = null;
  private pendingRestored: StoredAccount[] = [];
  // 密码已通过校验、正在走后续流程（导出 / 二次确认）：此时关闭弹窗不能清掉待确认数据。
  private passwordAccepted: boolean = false;
  // 备份密码弹窗控制器：导出 / 导入各一个。CustomDialog 的构造参数不支持动态更新，
  // 所以模式（标题与提交逻辑）必须固定在构造时，不能靠一个控制器切换。
  // 注意：builder 必须直接写在 new CustomDialogController({...}) 里。
  // 官方编译期只在这个规范位置把 @CustomDialog 结构体调用改写成 new；一旦挪进辅助函数，
  // 就退化成裸类调用，运行时直接抛 “class constructor cannot be called without new”。
  private exportDialog: CustomDialogController = new CustomDialogController({
    builder: BackupPasswordDialog({
      mode: 'export',
      input: this.passwordInput,
      submit: (password: string): Promise<PasswordSubmitResult> => {
        return this.submitExportPassword(password);
      },
      onCancel: () => {
        this.wipePasswordSession();
      }
    }),
    alignment: DialogAlignment.Center,
    width: '86%',
    maskColor: '#66000000',
    autoCancel: true,
    // 返回键 / 点遮罩 / Esc 关闭时：清空临时密码与待处理数据。
    // 已通过校验的关闭（提交成功）不能清，否则待确认的恢复数据会丢，二次确认弹不出来。
    cancel: () => {
      if (this.passwordAccepted) {
        return;
      }
      this.wipePasswordSession();
    },
    // 只有解密成功才会留下待恢复数据：等密码弹窗完全消失再弹二次确认，避免两个弹窗叠在一起。
    onDidDisappear: () => {
      this.passwordAccepted = false;
      if (this.pendingRestored.length > 0) {
        this.showRestoreConfirm(this.pendingRestored.length);
      }
    },
    // API 26+ 官方沉浸式材质；老系统 / 不支持材质的设备返回 undefined，退化为系统普通模态弹窗。
    systemMaterial: this.passwordDialogMaterial()
  });
  private importDialog: CustomDialogController = new CustomDialogController({
    builder: BackupPasswordDialog({
      mode: 'import',
      input: this.passwordInput,
      submit: (password: string): Promise<PasswordSubmitResult> => {
        return this.submitImportPassword(password);
      },
      onCancel: () => {
        this.wipePasswordSession();
      }
    }),
    alignment: DialogAlignment.Center,
    width: '86%',
    maskColor: '#66000000',
    autoCancel: true,
    cancel: () => {
      if (this.passwordAccepted) {
        return;
      }
      this.wipePasswordSession();
    },
    onDidDisappear: () => {
      this.passwordAccepted = false;
      if (this.pendingRestored.length > 0) {
        this.showRestoreConfirm(this.pendingRestored.length);
      }
    },
    systemMaterial: this.passwordDialogMaterial()
  });
  /* #endregion */

  /* #region 初始化与基础工具 */
  aboutToAppear(): void {
    this.applyTitleBlur();
    try {
      const info: bundleManager.BundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION
      );
      if (info.versionName.length > 0) {
        this.appVersion = 'v' + info.versionName;
        this.appBuild = info.versionCode;
      }
    } catch (err) {
      hilog.warn(0x0000, 'tauthh', 'current bundle version unavailable');
    }
    this.loadSettings();
  }

  onPageShow(): void {
    // 设置页没有验证码，始终允许截图（方便用户反馈问题）；验证码页由「禁止截屏」开关控制
    setWindowPrivacy(this.appContext(), false);
    this.ensureDestination();
  }

  // 系统返回键：与标题栏返回键走同一出口。
  onBackPress(): boolean {
    this.closePage();
    return true;
  }

  // 把页面内容压入本地路由栈（幂等）。官方文档不建议在 aboutToAppear 里做栈操作。
  private ensureDestination(): void {
    if (this.destinationPushed || this.pathStack.size() > 0) {
      return;
    }
    try {
      this.pathStack.pushPath({ name: DESTINATION_NAME }, false);
      this.destinationPushed = true;
    } catch (err) {
      hilog.error(0x0000, 'tauthh', 'push settings destination failed: %{public}s', (err as Error).message);
    }
  }

  // 统一关闭出口：标题栏返回键与系统返回键都走这里。
  private closePage(): void {
    if (this.closing) {
      return;
    }
    this.closing = true;
    this.getUIContext().getRouter().back();
  }

  // 与首页相同：滚动内容经过标题栏背后，不能同时配置会覆盖模糊的背景色。
  // 返回控件继续使用与首页同款的原生光感材质，老系统仅回退标题栏背景。
  private applyTitleBlur(): void {
    if (deviceInfo.sdkApiVersion >= 26 && deviceInfo.apiAvailable('26.0.0')) {
      this.titleBarOptions.scrollEffectOptions = { scrollEffectType: ScrollEffectType.GRADUAL_BLUR };
    } else {
      this.titleBarOptions.backgroundColor = $r('app.color.surface_fallback_top');
    }
  }

  aboutToDisappear(): void {
    // 官方弹窗不会随页面自动关闭：离开页面时手动收起，并清空临时密码与待处理数据。
    try {
      this.exportDialog.close();
    } catch (err) {
      // 未打开时关闭无副作用；异常不影响页面销毁。
    }
    try {
      this.importDialog.close();
    } catch (err) {
      // 同上。
    }
    this.wipePasswordSession();
  }

  private pad2(value: number): string {
    return value < 10 ? '0' + String(value) : String(value);
  }

  private formatTime(timestamp: number): string {
    if (timestamp <= 0) {
      return '尚未备份';
    }
    const date: Date = new Date(timestamp);
    return date.getFullYear() + '-' + this.pad2(date.getMonth() + 1) + '-' + this.pad2(date.getDate())
      + ' ' + this.pad2(date.getHours()) + ':' + this.pad2(date.getMinutes());
  }

  // 读取全部设置；单项失败时用安全默认值，不影响其它项展示。
  private async loadSettings(): Promise<void> {
    this.autoTimeOn = isAutoTimeEnabled();
    try {
      this.themeMode = await getThemeMode(this.appContext());
    } catch (err) {
      this.themeMode = THEME_MODE_SYSTEM;
    }
    try {
      this.appLockEnabled = await isAppLockEnabled(this.appContext());
    } catch (err) {
      this.appLockEnabled = false;
    }
    try {
      this.screenshotBlocked = await isScreenshotBlocked(this.appContext());
    } catch (err) {
      this.screenshotBlocked = true;
    }
    try {
      const last: number = await getLastBackupAt(this.appContext());
      this.lastBackupText = this.formatTime(last);
    } catch (err) {
      this.lastBackupText = '尚未备份';
    }
    try {
      const count: number = (await loadAllAccounts()).length;
      this.diagText = '设备：' + deviceInfo.productModel + ' · ' + deviceInfo.osFullName
        + ' · API ' + deviceInfo.sdkApiVersion + '\n账号：' + count
        + ' 个 · 应用版本 ' + this.appVersion + '（构建 ' + this.appBuild + '）';
    } catch (err) {
      this.diagText = '设备信息读取失败：' + (err as Error).message;
    }
  }

  /* #endregion */

  /* #region 安全与工具 */
  // 禁止截屏开关。
  // 开启前二次确认；取消时把开关状态回滚，避免 UI 与 preferences 不一致。
  private toggleScreenshot(isOn: boolean): void {
    if (!isOn) {
      this.screenshotBlocked = false;
      this.persistScreenshot(false);
      return;
    }
    this.screenshotBlocked = true;
    showPopupAlert(this.getUIContext(), {
      title: '开启禁止截屏？',
      message: '开启后，验证码页面会拦截截屏和录屏，防止验证码被截图泄露。二维码页面始终强制禁止截屏。',
      primaryButton: {
        value: '取消',
        action: () => {
          this.screenshotBlocked = false;
        }
      },
      secondaryButton: {
        value: '开启',
        fontColor: $r('app.color.accent'),
        action: () => {
          this.persistScreenshot(true);
        }
      }
    });
  }

  // 落盘禁止截屏设置；失败时回滚 UI 状态。
  // 成功后不再写状态提示（开关本身就是反馈），只保留失败提示。
  private async persistScreenshot(enabled: boolean): Promise<void> {
    try {
      await setScreenshotBlocked(this.appContext(), enabled);
      this.screenshotBlocked = enabled;
    } catch (err) {
      this.screenshotBlocked = !enabled;
      this.statusText = '保存设置失败，请重试';
    }
  }

  // 应用锁：开启前先确认设备有可用认证方式并完成一次验证。
  private async toggleAppLock(enabled: boolean): Promise<void> {
    try {
      if (enabled) {
        if (!isUserAuthAvailable()) {
          this.appLockEnabled = false;
          this.statusText = '当前设备未设置指纹/人脸/锁屏密码，无法开启应用锁';
          return;
        }
        const ok: boolean = await authenticate('开启 TauthH 应用锁');
        if (!ok) {
          this.appLockEnabled = false;
          this.statusText = '验证未通过，应用锁未开启';
          return;
        }
      }
      await setAppLockEnabled(this.appContext(), enabled);
      this.appLockEnabled = enabled;
      this.statusText = enabled ? '应用锁已开启（下次启动生效）' : '应用锁已关闭';
    } catch (err) {
      this.appLockEnabled = false;
      this.statusText = '设置应用锁失败，请重试';
    }
  }

  private appContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  // 用 RFC 6238 官方向量自检 HMAC/TOTP 链路（当前未在 UI 暴露，保留给调试）。
  private async runSelfTest(): Promise<void> {
    if (this.backupOperation !== BackupOperation.Idle) {
      return;
    }
    this.backupOperation = BackupOperation.SelfTest;
    this.statusText = '正在自检…';
    try {
      const secret: Uint8Array = base32Decode('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ');
      const config: OtpConfig = {
        secret: secret,
        algorithm: 'SHA1',
        digits: 8,
        period: 30
      };
      const code: string = await generateTOTP(config, 59000, deviceHmac);
      if (code === '94287082') {
        this.statusText = '自检通过：HMAC 与 RFC 6238 测试向量一致';
      } else {
        this.statusText = '自检失败：期望 94287082，实际 ' + code;
      }
    } catch (err) {
      this.statusText = '自检异常：' + (err as Error).message;
    } finally {
      this.backupOperation = BackupOperation.Idle;
    }
  }

  /* #endregion */

  /* #region 备份与恢复 */
  // 打开“设置备份密码”弹窗；真正导出在 doExport。
  private startExport(): void {
    if (this.backupOperation !== BackupOperation.Idle) {
      return;
    }
    this.wipePasswordSession();
    this.statusText = '';
    this.exportDialog.open();
  }

  // 密码弹窗材质：API 26+ 返回官方沉浸式材质；老系统 / 不支持材质的设备返回 undefined。
  private passwordDialogMaterial(): SystemUiMaterial | undefined {
    return dialogMaterial();
  }

  // 清空本次密码会话：临时密码 + 待处理的备份文件与已解密账号。
  // 取消、返回键 / 遮罩、离开页面都会走这里；解密成功后的正常流程不调用，保留待确认数据。
  private wipePasswordSession(): void {
    this.passwordInput = '';
    this.pendingBackup = null;
    this.pendingRestored = [];
    this.passwordAccepted = false;
  }

  // 导出密码提交：先做长度校验（不过关就把文案交回弹窗，弹窗保持打开），通过后立即开始导出。
  private submitExportPassword(password: string): Promise<PasswordSubmitResult> {
    if (password.length < backupMinPasswordLength()) {
      const invalid: PasswordSubmitResult = {
        message: '备份密码至少 ' + backupMinPasswordLength() + ' 位',
        clearInput: false
      };
      return Promise.resolve(invalid);
    }
    this.passwordAccepted = true;
    this.doExport(password);
    const accepted: PasswordSubmitResult = { message: '', clearInput: true };
    return Promise.resolve(accepted);
  }

  // 导出流程：读取账号 → 加密 → 写入默认目录（Download 下应用目录）。
  // 默认目录不可用时回退系统“另存为”选择器，保证备份能完成。
  private async doExport(password: string): Promise<void> {
    this.backupOperation = BackupOperation.Export;
    this.statusText = '正在加密备份…';
    try {
      const accounts: StoredAccount[] = await loadAllAccounts();
      const data: Uint8Array = await encryptBackup(password, accounts);
      let savedPath: string = '';
      try {
        // 自动选择默认目录「下载/TauthH」；目录只在第一次导出时创建
        const result = await saveBackupToDefaultDir(this.appContext(), data);
        savedPath = result.displayPath;
      } catch (dirErr) {
        // 默认目录不可用时退回系统文件选择器，避免备份流程完全失败
        hilog.error(0x0000, 'tauthh', 'default backup dir failed: %{public}s', (dirErr as Error).message);
        await saveBackupFile(this.appContext(), data);
        savedPath = '你选择的位置';
      }
      await setLastBackupAt(this.appContext(), Date.now());
      this.lastBackupText = this.formatTime(Date.now());
      this.statusText = '备份已保存到 ' + savedPath + '。请把文件另存到电脑或网盘。';
      showPopupToast(this.getUIContext(), '备份已导出');
    } catch (err) {
      const message: string = (err as Error).message;
      if (message.indexOf('取消') >= 0 || message.indexOf('取消保存') >= 0) {
        this.statusText = '已取消备份';
      } else {
        this.statusText = '备份失败，请重试';
      }
    } finally {
      this.backupOperation = BackupOperation.Idle;
      this.passwordInput = '';
    }
  }

  // 选择备份文件；文件读取成功后进入密码弹窗。
  private async startImport(): Promise<void> {
    if (this.backupOperation !== BackupOperation.Idle) {
      return;
    }
    this.backupOperation = BackupOperation.ChooseRestoreFile;
    this.statusText = '';
    this.wipePasswordSession();
    try {
      const bytes: Uint8Array = await pickBackupFile(this.appContext());
      this.pendingBackup = bytes;
      this.importDialog.open();
    } catch (err) {
      const message: string = (err as Error).message;
      if (message.indexOf('未选择') < 0) {
        this.statusText = '无法读取备份文件，请重试。';
      }
    } finally {
      this.backupOperation = BackupOperation.Idle;
    }
  }

  // 导入密码提交：解密成功才关闭弹窗并保留待确认数据；失败时把文案交回弹窗，弹窗保持打开让用户重试。
  private async submitImportPassword(password: string): Promise<PasswordSubmitResult> {
    if (this.pendingBackup === null) {
      this.passwordAccepted = true;
      const nothing: PasswordSubmitResult = { message: '', clearInput: true };
      return nothing;
    }
    const bytes: Uint8Array = this.pendingBackup;
    this.backupOperation = BackupOperation.Decrypt;
    this.statusText = '正在解密备份…';
    try {
      const restored: StoredAccount[] = await decryptBackup(password, bytes);
      if (restored.length === 0) {
        this.statusText = '备份中没有账号';
        this.pendingBackup = null;
        this.passwordAccepted = true;
        const empty: PasswordSubmitResult = { message: '', clearInput: true };
        return empty;
      }
      // 解密成功：保留 pendingBackup / pendingRestored，交给已有的二次确认弹窗。
      this.pendingRestored = restored;
      this.passwordAccepted = true;
      const ok: PasswordSubmitResult = { message: '', clearInput: true };
      return ok;
    } catch (err) {
      this.statusText = '恢复失败，请重试';
      const failed: PasswordSubmitResult = {
        message: '密码错误或文件已损坏，请重试',
        clearInput: true
      };
      return failed;
    } finally {
      this.backupOperation = BackupOperation.Idle;
      this.passwordInput = '';
    }
  }

  // 恢复前确认：说明会跳过已存在账号，避免重复恢复产生重复条目。
  private showRestoreConfirm(count: number): void {
    showPopupAlert(this.getUIContext(), {
      title: '恢复备份',
      message: '备份包含 ' + count + ' 个账号。确认恢复到本机？已存在的账号会自动跳过。',
      primaryButton: {
        value: '取消',
        action: () => {
          this.pendingRestored = [];
          this.pendingBackup = null;
        }
      },
      secondaryButton: {
        value: '恢复',
        action: () => {
          this.confirmRestore();
        }
      }
    });
  }

  // 真正恢复：逐条 addAccount。
  // - 同 issuer+account 已存在 → 跳过；
  // - 同 id 已存在 → 生成新 id，避免覆盖本机其他账号；
  // - 单条失败不影响其它账号。
  private async confirmRestore(): Promise<void> {
    if (this.pendingRestored.length === 0) {
      return;
    }
    const restored: StoredAccount[] = this.pendingRestored;
    this.backupOperation = BackupOperation.Restore;
    this.statusText = '正在恢复账号…';
    try {
      const existing: StoredAccount[] = await loadAllAccounts();
      const existingIds: string[] = [];
      const existingKeys: string[] = [];
      for (let i = 0; i < existing.length; i++) {
        existingIds.push(existing[i].record.id);
        existingKeys.push(existing[i].record.issuer + '\u0000' + existing[i].record.account);
      }
      let imported: number = 0;
      let failed: number = 0;
      let skipped: number = 0;
      for (let i = 0; i < restored.length; i++) {
        try {
          const source: AccountRecord = restored[i].record;
          const accountKey: string = source.issuer + '\u0000' + source.account;
          if (existingKeys.indexOf(accountKey) >= 0) {
            // 已存在同名账号（例如重复恢复同一份备份），跳过避免重复
            skipped = skipped + 1;
            continue;
          }
          let record: AccountRecord = source;
          if (existingIds.indexOf(source.id) >= 0) {
            const now: number = Date.now();
            record = {
              id: generateAccountId(now + i, Math.random()),
              issuer: source.issuer,
              account: source.account,
              algorithm: source.algorithm,
              digits: source.digits,
              period: source.period,
              type: source.type,
              counter: source.counter,
              sortOrder: now + i,
              iconKey: source.iconKey,
              createdAt: source.createdAt
            };
          }
          const stored: StoredAccount = {
            record: record,
            secret: restored[i].secret
          };
          await addAccount(stored);
          existingKeys.push(accountKey);
          imported = imported + 1;
        } catch (err) {
          // 单个账号失败不影响其它账号恢复
          failed = failed + 1;
        }
      }
      let suffix: string = '';
      if (skipped > 0) {
        suffix = suffix + '，跳过 ' + skipped + ' 个已存在';
      }
      if (failed > 0) {
        suffix = suffix + '，失败 ' + failed + ' 个';
      }
      this.statusText = '已恢复 ' + imported + ' 个账号' + suffix;
      showPopupToast(this.getUIContext(), '已恢复 ' + imported + ' 个账号' + suffix);
    } catch (err) {
      this.statusText = '恢复失败：' + (err as Error).message;
    } finally {
      this.backupOperation = BackupOperation.Idle;
      this.pendingRestored = [];
      this.pendingBackup = null;
    }
  }

  /* #endregion */

  /* #region UI 构建器 */
  // 分组标题（备份 / 安全 / 关于）。
  @Builder
  sectionLabel(label: string) {
    Text(label)
      .fontSize(12)
      .fontColor($r('app.color.text_tertiary'))
      .width('100%')
      .textAlign(TextAlign.Start)
      .margin({ left: 6, top: 22, bottom: 8 })
  }

  // 普通可点击行：左侧标题 + 右侧箭头；danger=true 用于删除类操作。
  @Builder
  actionRow(title: string, danger: boolean, action: () => void) {
    Row() {
      Text(title)
        .fontSize(15)
        .fontColor(danger ? $r('app.color.danger') : $r('app.color.text_primary'))
        .layoutWeight(1)
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16)
        .fontColor([$r('app.color.text_quaternary')])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 16 })
    .onClick(action)
  }

  // 直接读取操作状态，只在执行该操作的行上显示进度。
  @Builder
  backupActionRow(isRestore: boolean) {
    Row() {
      Text(isRestore
        ? (this.backupOperation === BackupOperation.ChooseRestoreFile ? '正在选择备份文件…'
          : this.backupOperation === BackupOperation.Decrypt ? '正在解密备份…'
          : this.backupOperation === BackupOperation.Restore ? '正在恢复账号…' : '从备份恢复')
        : (this.backupOperation === BackupOperation.Export ? '正在备份账号…' : '备份账号'))
        .fontSize(15)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16)
        .fontColor([$r('app.color.text_quaternary')])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 16 })
    .onClick(() => {
      if (isRestore) {
        this.startImport();
      } else {
        this.startExport();
      }
    })
  }

  // 只读信息行（版本、技术栈、网络状态等），value 为常量时使用。
  @Builder
  staticRow(title: string, value: string) {
    Row() {
      Text(title)
        .fontSize(15)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
      Text(value)
        .fontSize(13)
        .fontColor($r('app.color.text_secondary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(50)
    .padding({ left: 16, right: 16 })
  }

  // 主题行：跟随系统 / 浅色 / 深色三选一；点选后立即落盘并通过官方 setColorMode 生效。
  @Builder
  themeRow() {
    Column({ space: 8 }) {
      Text('主题')
        .fontSize(15)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      Text('默认跟随系统；切换后立即生效并记住选择。')
        .fontSize(12)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
      Row({ space: 8 }) {
        this.themeChip(THEME_MODE_SYSTEM, themeModeLabel(THEME_MODE_SYSTEM))
        this.themeChip(THEME_MODE_LIGHT, themeModeLabel(THEME_MODE_LIGHT))
        this.themeChip(THEME_MODE_DARK, themeModeLabel(THEME_MODE_DARK))
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
  }

  @Builder
  themeChip(mode: string, label: string) {
    Text(label)
      .fontSize(13)
      .fontColor(this.themeMode === mode ? $r('app.color.on_accent') : $r('app.color.text_primary'))
      .backgroundColor(this.themeMode === mode ? $r('app.color.accent') : $r('app.color.chip_bg'))
      .borderRadius(16)
      .padding({ left: 10, right: 10, top: 7, bottom: 7 })
      .layoutWeight(1)
      .textAlign(TextAlign.Center)
      .onClick(() => {
        this.selectTheme(mode);
      })
  }

  // 切换主题：先落盘，再通过官方 ApplicationContext.setColorMode 立即生效（不需要重启）。
  private async selectTheme(mode: string): Promise<void> {
    const normalized: string = normalizeThemeMode(mode);
    if (normalized === this.themeMode) {
      return;
    }
    this.themeMode = normalized;
    try {
      await setThemeMode(this.appContext(), normalized);
    } catch (err) {
      this.statusText = '保存主题设置失败，请重试';
    }
    let colorMode: ConfigurationConstant.ColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    if (normalized === THEME_MODE_DARK) {
      colorMode = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    } else if (normalized === THEME_MODE_LIGHT) {
      colorMode = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    }
    try {
      this.appContext().getApplicationContext().setColorMode(colorMode);
      this.appContext().eventHub.emit('tauthhThemeModeChanged', colorMode);
    } catch (err) {
      this.statusText = '切换主题失败，请重试';
    }
  }

  // 禁止截屏行：直接读取 screenshotBlocked，取消确认时开关能回滚。
  @Builder
  screenshotRow() {
    Row() {
      Column({ space: 3 }) {
        Text('禁止截屏')
          .fontSize(15)
          .fontColor($r('app.color.text_primary'))
        Text('验证码页面不允许截屏和录屏；关闭后即可截图。')
          .fontSize(12)
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(2)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.screenshotBlocked })
        .onChange((value: boolean) => {
          this.toggleScreenshot(value);
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
  }

  // 应用锁行：认证成功后写入 preferences，下次启动生效。
  @Builder
  appLockRow() {
    Row() {
      Column({ space: 3 }) {
        Text('应用锁')
          .fontSize(15)
          .fontColor($r('app.color.text_primary'))
        Text('打开应用或回到前台时验证指纹 / 人脸 / 锁屏密码。')
          .fontSize(12)
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(2)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.appLockEnabled })
        .onChange((value: boolean) => {
          this.toggleAppLock(value);
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
  }

  // 上次备份时间：直接读取 lastBackupText，导出成功后能立即刷新。
  @Builder
  lastBackupRow() {
    Row() {
      Text('上次备份')
        .fontSize(15)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
      Text(this.lastBackupText)
        .fontSize(13)
        .fontColor($r('app.color.text_secondary'))
    }
    .width('100%')
    .height(50)
    .padding({ left: 16, right: 16 })
  }

  /* #endregion */

  /* #region build */
  private titleBarHeight(): number {
    return this.safeTop + SETTINGS_TITLE_BAR_HEIGHT;
  }

  // 原生 Navigation 仍绘制滚动模糊；标题布局像首页一样单独避让状态栏，
  // 内容和模糊层不整体下移，返回键也不会压在时间与信号上。
  @LocalBuilder
  settingsTitleBar() {
    Row({ space: 12 }) {
      Row() {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(20)
          .fontColor([$r('app.color.text_primary')])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .accessibilityLevel('no')
      }
      .width(SETTINGS_BACK_SIZE)
      .height(SETTINGS_BACK_SIZE)
      .borderRadius(SETTINGS_BACK_SIZE / 2)
      .clip(true)
      .justifyContent(FlexAlign.Center)
      .attributeModifier(this.backSurface)
      .focusable(true)
      .onClick(() => {
        this.closePage();
      })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText('返回')
      .accessibilityLevel('yes')
      Text('设置')
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
    }
    .width('100%')
    .height(this.titleBarHeight())
    .padding({ left: 12, right: 12, top: this.safeTop })
    .alignItems(VerticalAlign.Center)
  }

  // 保留 NavDestination 的系统返回事件和单一路由出口。
  // 只接 name：navDestination 的回调类型是 (name, param)，少参数函数可赋值。
  @Builder
  destinationBuilder(name: string) {
    if (name === DESTINATION_NAME) {
      NavDestination() {
        Scroll() {
          Column() {
            // 备份：导出、恢复、上次备份时间（备份目录不展示，导出时固定写入「下载/TauthH」）
            this.sectionLabel('备份')
            Column() {
              this.backupActionRow(false)
              Divider().color($r('app.color.page_bg')).strokeWidth(0.5).margin({ left: 16, right: 16 })
              this.backupActionRow(true)
              Divider().color($r('app.color.page_bg')).strokeWidth(0.5).margin({ left: 16, right: 16 })
              this.lastBackupRow()
            }
            .width('100%')
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)

            if (this.statusText.length > 0) {
              Text(this.statusText)
                .fontSize(12)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
                .padding({ left: 6, top: 8 })
            }

            // 迁移：从其他验证器导入（Google / 2FAS / Aegis / Bitwarden / Ente 文本）
            this.sectionLabel('迁移')
            Column() {
              this.actionRow('从其他验证器导入', false, () => {
                this.getUIContext().getRouter().pushUrl({ url: 'pages/Import' });
              })
            }
            .width('100%')
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)

            // 安全：防截屏、应用锁
            this.sectionLabel('安全')
            Column() {
              this.screenshotRow()
              Divider().color($r('app.color.page_bg')).strokeWidth(0.5).margin({ left: 16, right: 16 })
              this.appLockRow()
            }
            .width('100%')
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)

            // 外观：主题（跟随系统 / 浅色 / 深色）
            this.sectionLabel('外观')
            Column() {
              this.themeRow()
            }
            .width('100%')
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)

            // 关于：版本与运行信息
            this.sectionLabel('关于')
            Column() {
              this.staticRow('版本号', this.appVersion)
              this.staticRow('技术栈', 'ArkTS · ArkUI')
              this.staticRow('数据与网络', '仅本机不联网')
            }
            .width('100%')
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)

          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          // 标题栏覆盖 Scroll 而不是挤压它；首行初始避开标题，滚动后可以经过标题栏后方。
          // 顶部让位放在 Scroll 的内容里，而不是固定占住状态栏的背景。
          .padding({ left: 20, right: 20, top: this.titleBarHeight(),
            bottom: this.safeBottom + 12 })
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
      }
      .title({ builder: this.settingsTitleBar, height: this.titleBarHeight() }, this.titleBarOptions)
      .hideBackButton(true)
      .onBackPressed(() => {
        this.closePage();
        return true;
      })
      .backgroundColor($r('app.color.page_bg'))
    }
  }

  build() {
    Column() {
      // 根 Navigation 不设标题 + 隐藏返回键；可见标题由 NavDestination 承载。
      Navigation(this.pathStack) {
        Column()
          .width('100%')
          .height('100%')
      }
      .navDestination(this.destinationBuilder)
      .hideBackButton(true)
      .hideToolBar(true)
      .mode(NavigationMode.Stack)
      .ignoreLayoutSafeArea()
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_bg'))
  }
  /* #endregion */
}
