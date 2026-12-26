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
import { t } from '../lib/localeText';
import { bundleManager, common, ConfigurationConstant } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { uiMaterial } from '@kit.ArkUI';
import { i18n } from '@kit.LocalizationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AccountRecord,
  StoredAccount,
  allocateRestoreId,
  planRestoreBackup,
  RestorePlan,
  utf8Decode
} from '../lib/totp';
import { loadAllAccounts, addAccount } from '../lib/storage';
import { encryptBackup, decryptBackup, backupMinPasswordLength } from '../lib/backup';
import { saveBackupFile, pickBackupFile } from '../lib/backupFile';
import { saveBackupToDefaultDir } from '../lib/backupDir';
import { AppAuthOutcome, authenticateWithFeedback } from '../lib/applock';
import {
  isAppLockEnabled,
  setAppLockEnabled,
  setLastBackupAt,
  getLastBackupAt,
  isScreenshotBlocked,
  setScreenshotBlocked,
  getThemeMode,
  setThemeMode,
  getLanguageModeSync,
  setLanguageModeSync,
  normalizeThemeMode,
  THEME_MODE_SYSTEM,
  THEME_MODE_LIGHT,
  THEME_MODE_DARK
} from '../lib/settings';
import { isAutoTimeEnabled } from '../lib/timecheck';
import { setWindowPrivacy } from '../lib/privacy';
import { dialogWidth, dialogMaterial, showPopupAlert, showPopupDialog, showPopupToast } from '../lib/popupMaterial';
import { HomeSurfaceModifier } from '../lib/homeSurface';
import { AppLockGate } from '../lib/appLockGate';
import { AppLockCover } from '../components/AppLockCover';
/* #endregion */

interface SettingsAppearanceChoice {
  key: string;
  label: ResourceStr;
}

function settingsAppearanceMenuOptions(): MenuOptions {
  const options: MenuOptions = { placement: Placement.Bottom };
  if (deviceInfo.apiAvailable('26.0.0')) {
    try {
      if (uiMaterial.isImmersiveMaterialSupported()) {
        options.systemMaterial = new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.THICK });
      }
    } catch (_) {
      // 材质不可用时保留原生菜单，选择功能不能被阻断。
    }
  }
  return options;
}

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
// - 官方容器使用原生超薄材质轻染色，不用实底盖住折射。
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
      Text(this.mode === 'export' ? t('设置备份密码') : t('输入备份密码'))
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      Text(t('备份文件会用这个密码加密，至少 ') + backupMinPasswordLength() + t(' 位。忘记密码将无法恢复备份。'))
        .fontSize(12)
        .fontColor($r('app.color.text_tertiary'))
        .textAlign(TextAlign.Center)
      TextInput({ placeholder: t('备份密码'), text: this.input })
        .type(InputType.Password)
        .height(44)
        .fontSize(15)
        .backgroundColor($r('app.color.modal_glass_tint'))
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
        Button(t('取消'), { buttonStyle: ButtonStyleMode.TEXTUAL })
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
        Button(t('确定'), { buttonStyle: ButtonStyleMode.TEXTUAL })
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

/* #region 恢复确认弹窗 */
// 恢复备份二次确认：把“完全重复（跳过）/ 同名但不同（默认不覆盖）”分开讲清楚，
// 由用户显式选择是否把同名冲突条目作为副本恢复；默认永远不覆盖已有账号。
@CustomDialog
struct RestoreConfirmDialog {
  controller: CustomDialogController
  @Link newCount: number
  @Link duplicateCount: number
  @Link conflictCount: number
  @Link invalidCount: number
  @Link includeConflicts: boolean
  confirm: () => void = () => {
  }
  onCancel: () => void = () => {
  }

  private handleCancel(): void {
    this.onCancel();
    this.controller.close();
  }

  build() {
    Column({ space: 12 }) {
      Text(t('恢复备份'))
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      Text(t('备份包含 ') + String(this.newCount + this.duplicateCount + this.conflictCount + this.invalidCount) + t(' 个账号。'))
        .fontSize(13)
        .fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Center)
      Text(t('可新增 ') + String(this.newCount) + t(' 个；密钥和参数完全重复的 ')
        + String(this.duplicateCount) + t(' 个将跳过。')
        + (this.invalidCount > 0 ? t('另有 ') + String(this.invalidCount) + t(' 个数据不完整或类型不支持，无法恢复。') : ''))
        .fontSize(12)
        .fontColor($r('app.color.text_tertiary'))
        .textAlign(TextAlign.Center)
      if (this.conflictCount > 0) {
        Column({ space: 6 }) {
          Row() {
            Text(t('同名但密钥/参数不同：') + String(this.conflictCount) + t(' 个'))
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
              .layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.includeConflicts })
              .onChange((value: boolean) => {
                this.includeConflicts = value;
              })
          }
          .width('100%')
          Text(this.includeConflicts
            ? t('这些条目会作为新账号副本写入，已有账号不会被覆盖。')
            : t('默认不覆盖已有账号，这些条目将跳过。'))
            .fontSize(12)
            .fontColor($r('app.color.text_tertiary'))
            .width('100%')
        }
        .width('100%')
        .padding(10)
        .backgroundColor($r('app.color.modal_glass_tint'))
        .borderRadius(10)
      }
      Row() {
        Button(t('取消'), { buttonStyle: ButtonStyleMode.TEXTUAL })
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
        Button(t('恢复'), { buttonStyle: ButtonStyleMode.TEXTUAL })
          .layoutWeight(1)
          .constraintSize({ minHeight: 48 })
          .fontColor($r('app.color.accent'))
          .onClick(() => {
            this.confirm();
            this.controller.close();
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
  @State appLockReady: boolean = false;
  @State appLockSaving: boolean = false;
  @State appLockFeedback: string = t('正在读取应用锁状态…');
  // 禁止截屏：默认开启；设置页本身不拦截截图，方便反馈问题
  @State screenshotBlocked: boolean = true;
  // 全局应用锁状态：锁定时本页先被 AppLockCover 遮蔽，同时清空待处理的备份文件/已解密账号/临时密码。
  @StorageProp('appLockLocked') @Watch('onGlobalLockChanged') appLockLocked: boolean = true;
  // 恢复确认弹窗展示的计划计数（只用于展示，真正写入前会重新加载并复算）。
  @State restoreNewCount: number = 0;
  @State restoreDuplicateCount: number = 0;
  @State restoreConflictCount: number = 0;
  @State restoreInvalidCount: number = 0;
  @State restoreIncludeConflicts: boolean = false;
  // Fallback is checked against the manifest by tools/check_project.py.
  @State appVersion: string = 'v0.5.8';
  private appBuild: number = 1000059;
  @State lastBackupText: string = t('尚未备份');
  @State autoTimeOn: boolean = true;
  @State themeMode: string = THEME_MODE_SYSTEM;
  @State languageMode: string = 'default';
  @State themeSaving: boolean = false;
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
  // 会话代际：取消 / 锁定 / 离开页面都会推进；异步解密或确认回调返回时若代际已变，一律丢弃结果。
  private passwordSessionToken: number = 0;
  // 全局锁后台清理回调的注册 id（-1 表示未注册）。
  private lockCleanupId: number = -1;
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
    width: dialogWidth(),
    maskColor: '#66000000',
    autoCancel: false,
    // 返回键 / 点遮罩 / Esc 关闭时：清空临时密码与待处理数据。
    // 已通过校验的关闭（提交成功）不能清，否则待确认的恢复数据会丢，二次确认弹不出来。
    cancel: () => {
      if (this.passwordAccepted) {
        return;
      }
      this.wipePasswordSession();
    },
    // 只有解密成功才会留下待恢复数据：等密码弹窗完全消失再检查冲突并弹二次确认，避免两个弹窗叠在一起。
    onDidDisappear: () => {
      this.passwordAccepted = false;
      this.prepareRestoreConfirm();
    },
    // API 26+ 官方沉浸式材质；老系统 / 不支持材质的设备返回 undefined，退化为系统普通模态弹窗。
    systemMaterial: dialogMaterial()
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
    width: dialogWidth(),
    maskColor: '#66000000',
    autoCancel: false,
    cancel: () => {
      if (this.passwordAccepted) {
        return;
      }
      this.wipePasswordSession();
    },
    onDidDisappear: () => {
      this.passwordAccepted = false;
      this.prepareRestoreConfirm();
    },
    systemMaterial: dialogMaterial()
  });
  // 恢复确认弹窗：计数与「是否恢复同名冲突」都通过 @Link 绑定页面状态，避免 CustomDialog 构造参数快照过期。
  private restoreDialog: CustomDialogController = new CustomDialogController({
    builder: RestoreConfirmDialog({
      newCount: this.restoreNewCount,
      duplicateCount: this.restoreDuplicateCount,
      conflictCount: this.restoreConflictCount,
      invalidCount: this.restoreInvalidCount,
      includeConflicts: this.restoreIncludeConflicts,
      confirm: () => {
        this.confirmRestore();
      },
      onCancel: () => {
        this.clearRestoreSession();
      }
    }),
    alignment: DialogAlignment.Center,
    width: dialogWidth(),
    maskColor: '#66000000',
    autoCancel: false,
    cancel: () => {
      this.clearRestoreSession();
    },
    systemMaterial: dialogMaterial()
  });
  /* #endregion */

  /* #region 初始化与基础工具 */
  aboutToAppear(): void {
    this.applyTitleBlur();
    // 注册全局锁后台清理：即便设置页不在前台（例如压着导入页），后台时也要清掉待处理备份数据。
    try {
      this.lockCleanupId = AppLockGate.get().registerCleanup(() => {
        this.handleLockedCleanup();
      });
    } catch (err) {
      this.lockCleanupId = -1;
    }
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
    this.loadAppLockSetting();
    this.loadSettings();
  }

  onPageShow(): void {
    try {
      this.languageMode = getLanguageModeSync(this.appContext(),
        i18n.System.getAppPreferredLanguage(), i18n.System.getSystemLanguage());
    } catch (err) {
      hilog.warn(0x0000, 'tauthh', 'app language unavailable');
    }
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
    if (deviceInfo.apiAvailable('26.0.0')) {
      this.titleBarOptions.scrollEffectOptions = { scrollEffectType: ScrollEffectType.GRADUAL_BLUR };
    } else {
      this.titleBarOptions.backgroundColor = $r('app.color.surface_fallback_top');
    }
  }

  aboutToDisappear(): void {
    if (this.lockCleanupId >= 0) {
      try {
        AppLockGate.get().unregisterCleanup(this.lockCleanupId);
      } catch (err) {
        // 门控未安装时忽略；页面销毁不依赖注销结果。
      }
      this.lockCleanupId = -1;
    }
    // 官方弹窗不会随页面自动关闭：离开页面时手动收起，并清空临时密码与待处理数据。
    this.closeBackupDialogs();
    // 离开即作废所有在途会话：异步回调回来不得再写入或弹窗。
    this.invalidatePasswordSession();
    this.resetRestorePlan();
  }

  private pad2(value: number): string {
    return value < 10 ? '0' + String(value) : String(value);
  }

  private formatTime(timestamp: number): string {
    if (timestamp <= 0) {
      return t('尚未备份');
    }
    const date: Date = new Date(timestamp);
    return date.getFullYear() + '-' + this.pad2(date.getMonth() + 1) + '-' + this.pad2(date.getDate())
      + ' ' + this.pad2(date.getHours()) + ':' + this.pad2(date.getMinutes());
  }

  // 安全开关不能依赖其他设置初始化成功。
  private async loadAppLockSetting(): Promise<void> {
    try {
      this.appLockEnabled = await isAppLockEnabled(this.appContext());
      this.appLockReady = true;
      this.appLockFeedback = '';
    } catch (err) {
      this.appLockFeedback = t('无法读取应用锁状态，请重新打开设置');
    }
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
      this.screenshotBlocked = await isScreenshotBlocked(this.appContext());
    } catch (err) {
      this.screenshotBlocked = true;
    }
    try {
      const last: number = await getLastBackupAt(this.appContext());
      this.lastBackupText = this.formatTime(last);
    } catch (err) {
      this.lastBackupText = t('尚未备份');
    }
  }

  /* #endregion */

  /* #region 安全与工具 */
  // 作废当前密码/恢复会话：推进代际 + 清空临时密码与待处理数据。
  // 之后任何已发出的解密/确认回调回来时都会因代际不一致被丢弃，不会覆盖新操作。
  private invalidatePasswordSession(): void {
    this.passwordSessionToken = this.passwordSessionToken + 1;
    this.wipePasswordSession();
  }

  private closeBackupDialogs(): void {
    try {
      this.exportDialog.close();
    } catch (err) {
      // 未打开时关闭无副作用。
    }
    try {
      this.importDialog.close();
    } catch (err) {
      // 同上。
    }
    try {
      this.restoreDialog.close();
    } catch (err) {
      // 同上。
    }
  }

  private resetRestorePlan(): void {
    this.restoreNewCount = 0;
    this.restoreDuplicateCount = 0;
    this.restoreConflictCount = 0;
    this.restoreInvalidCount = 0;
    this.restoreIncludeConflicts = false;
  }

  // 取消恢复确认：清空待恢复数据并重置计数。
  private clearRestoreSession(): void {
    this.invalidatePasswordSession();
    this.resetRestorePlan();
  }

  // 全局锁生效 / 后台清理：先遮蔽（由 AppLockCover 负责）再清掉本页所有敏感待处理数据与弹窗。
  // 上锁时门控和 @Watch 会各调用一次，因此已写好的锁定提示不能被第二次调用清掉。
  private handleLockedCleanup(): void {
    const exportInterrupted: boolean = this.backupOperation === BackupOperation.Export;
    const interrupted: boolean = this.pendingBackup !== null ||
      this.backupOperation === BackupOperation.ChooseRestoreFile ||
      this.backupOperation === BackupOperation.Restore;
    this.passwordSessionToken = this.passwordSessionToken + 1;
    this.wipePasswordSession();
    this.closeBackupDialogs();
    this.resetRestorePlan();
    this.backupOperation = BackupOperation.Idle;
    if (exportInterrupted) {
      this.statusText = t('应用已锁定，未完成的备份已取消，请重新操作。');
    } else if (interrupted) {
      this.statusText = t('应用已锁定，未完成的恢复已取消，请重新选择备份文件。');
    } else if (this.statusText.indexOf(t('应用已锁定')) !== 0) {
      this.statusText = '';
    }
  }

  private onGlobalLockChanged(): void {
    if (this.appLockLocked) {
      this.handleLockedCleanup();
    }
  }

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
      title: t('开启禁止截屏？'),
      message: t('开启后，验证码页面会拦截截屏和录屏，防止验证码被截图泄露。二维码页面始终强制禁止截屏。'),
      primaryButton: {
        value: t('取消'),
        action: () => {
          this.screenshotBlocked = false;
        }
      },
      secondaryButton: {
        value: t('开启'),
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
      this.statusText = t('保存设置失败，请重试');
    }
  }

  // 应用锁：开启和关闭都要先完成一次系统验证，拿到已解锁手机的人不能直接关掉它。
  // 任一步失败都必须回滚到操作前的值（尤其是“关锁”失败时不能把开关留在关闭态）。
  private async toggleAppLock(enabled: boolean): Promise<void> {
    if (!this.appLockReady || this.appLockSaving || this.closing || enabled === this.appLockEnabled) {
      return;
    }
    const previous: boolean = this.appLockEnabled;
    this.appLockSaving = true;
    this.appLockFeedback = enabled ? t('正在验证，尚未开启…') : t('正在验证，尚未关闭…');
    let writeStarted: boolean = false;
    try {
      const reason: string = enabled ? t('开启 TauthH 应用锁') : t('关闭 TauthH 应用锁');
      const unchanged: string = enabled ? t('应用锁未开启') : t('应用锁仍开启');
      const generation: number = AppLockGate.get().unlockedGeneration();
      if (generation < 0) return;
      const authFlowToken: number = this.beginSystemFlow(reason);
      let outcome: AppAuthOutcome = { ok: false, feedback: t('无法打开系统验证') };
      try {
        outcome = await authenticateWithFeedback(reason);
      } finally {
        this.endSystemFlow(authFlowToken);
      }
      if (!outcome.ok || this.closing || generation !== AppLockGate.get().unlockedGeneration()) {
        this.appLockFeedback = this.closing || outcome.ok ? t('会话已变更，') + unchanged : outcome.feedback + t('；') + unchanged;
        return;
      }
      this.appLockFeedback = t('正在保存应用锁设置…');
      writeStarted = true;
      await setAppLockEnabled(this.appContext(), enabled);
      if (generation !== AppLockGate.get().unlockedGeneration()) {
        // 偏好写入期间锁屏，不能让旧系统认证结果关闭新会话的应用锁。
        await setAppLockEnabled(this.appContext(), previous);
        this.appLockFeedback = t('会话已变更，') + unchanged;
        return;
      }
      AppLockGate.get().applySavedSetting(enabled);
      this.appLockEnabled = enabled;
      this.appLockFeedback = enabled ? t('应用锁已开启') : t('应用锁已关闭');
    } catch (err) {
      this.appLockFeedback = t('设置应用锁失败，请重试');
      if (writeStarted) {
        try {
          await setAppLockEnabled(this.appContext(), previous);
        } catch (rollbackErr) {
          this.appLockReady = false;
          this.appLockFeedback = t('无法确认应用锁的保存状态，请重新打开应用');
          AppLockGate.get().onSettingWriteUncertain();
        }
      }
    } finally {
      this.appLockSaving = false;
    }
  }

  // 开源许可：直接展示随包的许可文件，避免界面文案与实际授权说明分叉。
  private showLicenses(): void {
    let message: string = '';
    try {
      const files: string[] = ['licenses/icons.txt', 'licenses/libsodium.txt'];
      const parts: string[] = [];
      for (let i = 0; i < files.length; i++) {
        parts.push(utf8Decode(this.appContext().resourceManager.getRawFileContentSync(files[i])));
      }
      message = parts.join('\n');
    } catch (err) {
      message = t('无法读取许可文件，请重试。');
    }
    showPopupDialog(this.getUIContext(), {
      title: t('开源许可'),
      message: message,
      buttons: [{ text: t('知道了'), color: $r('app.color.accent') }]
    }).catch(() => {
    });
  }

  private appContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  // 系统选择器/扫码等外部 UI 流程：登记后回到前台不在其回调里重复认证。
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

  /* #region 备份与恢复 */
  // 打开“设置备份密码”弹窗；真正导出在 doExport。
  private startExport(): void {
    if (this.appLockLocked || this.closing || this.backupOperation !== BackupOperation.Idle) {
      return;
    }
    this.wipePasswordSession();
    this.statusText = '';
    this.exportDialog.open();
  }

  // 密码弹窗材质：API 26+ 返回官方沉浸式材质；老系统 / 不支持材质的设备返回 undefined。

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
        message: t('备份密码至少 ') + backupMinPasswordLength() + t(' 位'),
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
    if (this.appLockLocked || this.closing) return;
    const session: number = this.passwordSessionToken;
    this.backupOperation = BackupOperation.Export;
    this.statusText = t('正在加密备份…');
    try {
      const accounts: StoredAccount[] = await loadAllAccounts();
      if (session !== this.passwordSessionToken || this.appLockLocked || this.closing) return;
      const data: Uint8Array = await encryptBackup(password, accounts);
      if (session !== this.passwordSessionToken || this.appLockLocked || this.closing) return;
      let savedPath: string = '';
      try {
        // 自动选择默认目录「下载/TauthH」；目录只在第一次导出时创建
        const result = await saveBackupToDefaultDir(this.appContext(), data,
          (): boolean => session === this.passwordSessionToken && !this.appLockLocked && !this.closing);
        savedPath = result.displayPath;
      } catch (dirErr) {
        if (session !== this.passwordSessionToken || this.appLockLocked || this.closing) return;
        // 默认目录不可用时退回系统文件选择器，避免备份流程完全失败。
        // 文件选择器属于系统 UI：登记系统流程，返回前台时不在选择器回调里重复认证。
        hilog.error(0x0000, 'tauthh', 'default backup dir failed: %{public}s', (dirErr as Error).message);
        const flowToken: number = this.beginSystemFlow(t('选择备份保存位置'));
        try {
          await saveBackupFile(this.appContext(), data,
            (): boolean => session === this.passwordSessionToken && !this.appLockLocked && !this.closing);
        } finally {
          this.endSystemFlow(flowToken);
        }
        savedPath = t('你选择的位置');
      }
      await setLastBackupAt(this.appContext(), Date.now());
      if (session !== this.passwordSessionToken || this.appLockLocked || this.closing) return;
      this.lastBackupText = this.formatTime(Date.now());
      this.statusText = t('备份已保存到 ') + savedPath + t('。请把文件另存到电脑或网盘。');
      showPopupToast(this.getUIContext(), t('备份已导出'));
    } catch (err) {
      if (session !== this.passwordSessionToken || this.appLockLocked || this.closing) return;
      const message: string = (err as Error).message;
      if (message.toLowerCase().indexOf(t('取消').toLowerCase()) >= 0 || message.toLowerCase().indexOf(t('取消保存').toLowerCase()) >= 0) {
        this.statusText = t('已取消备份');
      } else {
        this.statusText = t('备份失败，请重试');
      }
    } finally {
      if (session === this.passwordSessionToken) {
        this.backupOperation = BackupOperation.Idle;
        this.passwordInput = '';
      }
    }
  }

  // 选择备份文件；文件读取成功后进入密码弹窗。
  private async startImport(): Promise<void> {
    if (this.appLockLocked || this.closing || this.backupOperation !== BackupOperation.Idle) {
      return;
    }
    this.backupOperation = BackupOperation.ChooseRestoreFile;
    this.statusText = '';
    this.wipePasswordSession();
    const session: number = this.passwordSessionToken;
    const flowToken: number = this.beginSystemFlow(t('选择备份文件'));
    try {
      const bytes: Uint8Array = await pickBackupFile(this.appContext());
      // 选文件期间上过锁或离开页面：丢弃结果，提示已由 handleLockedCleanup 写好。
      if (session !== this.passwordSessionToken || this.closing) {
        return;
      }
      this.pendingBackup = bytes;
      this.importDialog.open();
    } catch (err) {
      const message: string = (err as Error).message;
      if (session === this.passwordSessionToken && message.indexOf(t('未选择')) < 0) {
        this.statusText = t('无法读取备份文件，请重试。');
      }
    } finally {
      this.endSystemFlow(flowToken);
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
    const token: number = this.passwordSessionToken;
    this.backupOperation = BackupOperation.Decrypt;
    this.statusText = t('正在解密备份…');
    try {
      const restored: StoredAccount[] = await decryptBackup(password, bytes);
      // 解密期间用户取消 / 页面锁定 / 离开：结果整体作废，不写待恢复数据、不弹确认、
      // 不覆盖用户随后发起的新操作。
      if (token !== this.passwordSessionToken || this.closing || this.appLockLocked
        || this.pendingBackup !== bytes) {
        return { message: '', clearInput: true };
      }
      if (restored.length === 0) {
        this.statusText = t('备份中没有账号');
        this.pendingBackup = null;
        this.passwordAccepted = true;
        const empty: PasswordSubmitResult = { message: '', clearInput: true };
        return empty;
      }
      // 解密成功：保留 pendingBackup / pendingRestored，交给冲突检查后的二次确认弹窗。
      this.pendingRestored = restored;
      this.passwordAccepted = true;
      const ok: PasswordSubmitResult = { message: '', clearInput: true };
      return ok;
    } catch (err) {
      if (token !== this.passwordSessionToken) {
        return { message: '', clearInput: true };
      }
      this.statusText = t('恢复失败，请重试');
      const failed: PasswordSubmitResult = {
        message: t('密码错误或文件已损坏，请重试'),
        clearInput: true
      };
      return failed;
    } finally {
      if (token === this.passwordSessionToken) {
        this.backupOperation = BackupOperation.Idle;
        this.passwordInput = '';
      }
    }
  }

  // 解密完成、密码弹窗消失后：先重新加载本机账号并算出恢复计划，再弹确认。
  // 确认框只展示计划；真正写入前 confirmRestore 会再次加载并复算，避免展示与写入之间本机数据变化。
  private async prepareRestoreConfirm(): Promise<void> {
    if (this.appLockLocked || this.closing) {
      this.clearRestoreSession();
      return;
    }
    if (this.pendingRestored.length === 0) {
      return;
    }
    const sources: StoredAccount[] = this.pendingRestored;
    const token: number = this.passwordSessionToken;
    let existing: StoredAccount[];
    try {
      existing = await loadAllAccounts();
    } catch (err) {
      if (token !== this.passwordSessionToken || this.closing) {
        return;
      }
      this.statusText = t('无法读取现有账号，尚未写入任何账号。请重试。');
      this.clearRestoreSession();
      return;
    }
    if (token !== this.passwordSessionToken || this.appLockLocked || this.closing) {
      return;
    }
    const plan: RestorePlan = planRestoreBackup(sources, existing, false);
    this.restoreNewCount = plan.newCount;
    this.restoreDuplicateCount = plan.duplicateCount;
    this.restoreConflictCount = plan.conflictCount;
    this.restoreInvalidCount = plan.invalidCount;
    this.restoreIncludeConflicts = false;
    if (plan.newCount === 0 && plan.conflictCount === 0) {
      this.statusText = this.nothingToRestoreText(plan);
      this.clearRestoreSession();
      return;
    }
    this.restoreDialog.open();
  }

  // 没有可写入条目时的说明：已存在与无法恢复要分开讲，不能把坏条目说成“已存在”。
  private nothingToRestoreText(plan: RestorePlan): string {
    if (plan.invalidCount === 0) {
      return plan.duplicateCount > 0 ? t('备份中的账号都已存在，无需恢复。') : t('备份中没有可恢复的账号。');
    }
    const invalid: string = String(plan.invalidCount) + t(' 个条目数据不完整或类型不支持，无法恢复。');
    return plan.duplicateCount > 0
      ? t('备份中有 ') + String(plan.duplicateCount) + t(' 个账号已存在；另有 ') + invalid
      : t('备份中有 ') + invalid;
  }

  // 真正恢复：写入前重新加载本机账号并复算计划（防止确认框展示后本机新增了账号）。
  // - 完全重复（密钥+参数相同，无论名字）→ 始终跳过；
  // - 同名但密钥/参数不同 → 默认跳过不覆盖；用户显式开启后作为新 id 副本写入；
  // - 同 id 已存在 → allocateRestoreId 生成唯一新 id，绝不覆盖本机其它账号；
  // - 单条失败不影响其它账号。
  private async confirmRestore(): Promise<void> {
    const sources: StoredAccount[] = this.pendingRestored;
    if (sources.length === 0) {
      return;
    }
    const includeConflicts: boolean = this.restoreIncludeConflicts;
    const token: number = this.passwordSessionToken;
    this.backupOperation = BackupOperation.Restore;
    this.statusText = t('正在恢复账号…');
    try {
      const existing: StoredAccount[] = await loadAllAccounts();
      if (token !== this.passwordSessionToken || this.closing) {
        return;
      }
      const plan: RestorePlan = planRestoreBackup(sources, existing, includeConflicts);
      const usedIds: string[] = [];
      for (let i = 0; i < existing.length; i++) {
        usedIds.push(existing[i].record.id);
      }
      const now: number = Date.now();
      let imported: number = 0;
      let skippedDuplicates: number = 0;
      let skippedConflicts: number = 0;
      let skippedInvalid: number = 0;
      let failed: number = 0;
      for (let i = 0; i < plan.items.length; i++) {
        const item = plan.items[i];
        if (item.decision === 'duplicate') {
          skippedDuplicates = skippedDuplicates + 1;
          continue;
        }
        if (item.decision === 'invalid') {
          skippedInvalid = skippedInvalid + 1;
          continue;
        }
        if (item.decision === 'conflict' && !includeConflicts) {
          skippedConflicts = skippedConflicts + 1;
          continue;
        }
        // 恢复是多条写入：期间若被取消 / 全局锁生效 / 会话已过期，立即停止后续写入。
        if (token !== this.passwordSessionToken || this.closing || this.appLockLocked) {
          break;
        }
        try {
          const source: AccountRecord = item.source.record;
          const newId: string = allocateRestoreId(usedIds, i, now, Math.random());
          const record: AccountRecord = {
            id: newId,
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
          const stored: StoredAccount = {
            record: record,
            secret: item.source.secret
          };
          await addAccount(stored);
          usedIds.push(newId);
          imported = imported + 1;
        } catch (err) {
          // 单个账号失败不影响其它账号恢复
          failed = failed + 1;
        }
      }
      let suffix: string = '';
      if (skippedDuplicates > 0) {
        suffix = suffix + t('，跳过 ') + skippedDuplicates + t(' 个重复条目');
      }
      if (skippedInvalid > 0) {
        suffix = suffix + t('，') + skippedInvalid + t(' 个无法恢复');
      }
      if (skippedConflicts > 0) {
        suffix = suffix + t('，未覆盖 ') + skippedConflicts + t(' 个同名账号');
      }
      if (failed > 0) {
        suffix = suffix + t('，失败 ') + failed + t(' 个');
      }
      if (token !== this.passwordSessionToken || this.closing || this.appLockLocked) {
        this.statusText = t('应用已锁定，恢复已中断：已恢复 ') + imported + t(' 个账号') +
          (imported < plan.writableCount
            ? t('。重新恢复同一份备份即可补齐，已恢复的会自动跳过。') : t('。'));
        return;
      }
      this.statusText = t('已恢复 ') + imported + t(' 个账号') + suffix;
      showPopupToast(this.getUIContext(), t('已恢复 ') + imported + t(' 个账号') + suffix);
    } catch (err) {
      if (token === this.passwordSessionToken) {
        this.statusText = t('恢复失败：') + (err as Error).message;
      }
    } finally {
      if (token === this.passwordSessionToken) {
        this.backupOperation = BackupOperation.Idle;
        this.pendingRestored = [];
        this.pendingBackup = null;
        this.resetRestorePlan();
      }
    }
  }

  /* #endregion */

  /* #region UI 构建器 */
  // 分组标题（备份 / 安全 / 关于）。
  @Builder
  sectionLabel(label: ResourceStr) {
    Text(label)
      .fontSize(12)
      .fontColor($r('app.color.text_tertiary'))
      .width('100%')
      .textAlign(TextAlign.Start)
      .margin({ left: 6, top: 22, bottom: 8 })
  }

  // 普通可点击行：左侧标题 + 右侧箭头；danger=true 用于删除类操作。
  @Builder
  actionRow(title: ResourceStr, danger: boolean, action: () => void) {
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
    .constraintSize({ minHeight: 52 })
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .onClick(action)
  }

  // 直接读取操作状态，只在执行该操作的行上显示进度。
  @Builder
  backupActionRow(isRestore: boolean) {
    Row() {
      Text(isRestore
        ? (this.backupOperation === BackupOperation.ChooseRestoreFile ? t('正在选择备份文件…')
          : this.backupOperation === BackupOperation.Decrypt ? t('正在解密备份…')
          : this.backupOperation === BackupOperation.Restore ? t('正在恢复账号…') : t('从备份恢复'))
        : (this.backupOperation === BackupOperation.Export ? t('正在备份账号…') : t('备份账号')))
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

  private appearanceLabel(options: SettingsAppearanceChoice[], selected: string): ResourceStr {
    return options.find((item: SettingsAppearanceChoice): boolean => item.key === selected)?.label ??
      $r('app.string.appearance_system');
  }

  private appearanceAccessibleName(label: ResourceStr): string {
    if (typeof label === 'string') return label;
    try {
      return this.appContext().resourceManager.getStringSync(label.id);
    } catch (_) {
      // 文案资源暂不可读时仍保留可点击的原生菜单。
      return '';
    }
  }

  @Builder
  private appearanceMenu(options: SettingsAppearanceChoice[], selected: string, isTheme: boolean) {
    Menu() {
      ForEach(options, (item: SettingsAppearanceChoice) => {
        MenuItem({ content: item.label }).selected(selected === item.key).selectIcon(true)
          .onClick(() => {
            if (isTheme) {
              if (!this.themeSaving) {
                this.themeSaving = true;
                this.selectTheme(item.key).finally(() => { this.themeSaving = false; });
              }
            } else {
              this.selectLanguage(item.key);
            }
          })
      }, (item: SettingsAppearanceChoice): string => item.key)
    }
  }

  @Builder
  private appearanceRow(label: ResourceStr, options: SettingsAppearanceChoice[], selected: string, isTheme: boolean) {
    Row({ space: 12 }) {
      Text(label).fontSize(15).fontColor($r('sys.color.font_primary'))
      Blank()
      Row({ space: 6 }) {
        Text(this.appearanceLabel(options, selected)).fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.accent')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        SymbolGlyph($r('sys.symbol.arrowtriangle_down_fill')).fontSize(8)
          .fontColor([$r('app.color.accent')]).renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .height(44).padding({ left: 8, right: 8 }).enabled(!isTheme || !this.themeSaving)
      .bindMenu(this.appearanceMenu(options, selected, isTheme), settingsAppearanceMenuOptions())
      .focusable(true).accessibilityGroup(true).accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(this.appearanceAccessibleName(label) + ': ' +
        this.appearanceAccessibleName(this.appearanceLabel(options, selected)))
    }.width('100%').constraintSize({ minHeight: 56 }).padding({ left: 16, right: 8 })
  }

  @Builder
  appearanceRows() {
    this.appearanceRow($r('app.string.appearance_theme'), [
      { key: THEME_MODE_SYSTEM, label: $r('app.string.appearance_system') },
      { key: THEME_MODE_LIGHT, label: $r('app.string.appearance_light') },
      { key: THEME_MODE_DARK, label: $r('app.string.appearance_dark') }
    ], this.themeMode, true)
    Divider().color($r('sys.color.comp_divider')).strokeWidth(0.5).margin({ left: 16, right: 16 })
    this.appearanceRow($r('app.string.appearance_language'), [
      { key: 'default', label: $r('app.string.appearance_system') },
      { key: 'zh-Hans', label: t('简体中文') },
      { key: 'en', label: 'English' }
    ], this.languageMode, false)
  }

  private selectLanguage(language: string): void {
    if (language === this.languageMode) {
      return;
    }
    const previous: string = this.languageMode;
    let saved: boolean = false;
    try {
      setLanguageModeSync(this.appContext(), language);
      saved = true;
      i18n.System.setAppPreferredLanguage(language);
    } catch (err) {
      if (saved) {
        try { setLanguageModeSync(this.appContext(), previous); } catch (_) {}
      }
      showPopupToast(this.getUIContext(),
        this.appearanceAccessibleName($r('app.string.appearance_language_failed')) || t('切换语言失败，请重试'));
      return;
    }
    this.languageMode = language;
    showPopupToast(this.getUIContext(), t('语言设置将在重新打开应用后生效'));
  }

  private themeColorMode(mode: string): ConfigurationConstant.ColorMode {
    if (mode === THEME_MODE_DARK) {
      return ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    }
    if (mode === THEME_MODE_LIGHT) {
      return ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    }
    return ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
  }

  private applyColorMode(colorMode: ConfigurationConstant.ColorMode): void {
    try {
      this.appContext().getApplicationContext().setColorMode(colorMode);
      this.appContext().eventHub.emit('tauthhThemeModeChanged', colorMode);
    } catch (error) {
      // 调用方执行原有主题与持久化回滚。
      throw error as Error;
    }
  }

  // 切换主题：先落盘，再通过官方 ApplicationContext.setColorMode 立即生效（不需要重启）。
  // 任一步失败都回滚到原主题（UI + 持久化 + 系统颜色模式），不允许出现“界面显示新主题、实际没保存”的状态。
  private async selectTheme(mode: string): Promise<void> {
    const normalized: string = normalizeThemeMode(mode);
    if (normalized === this.themeMode) {
      return;
    }
    const previous: string = this.themeMode;
    this.themeMode = normalized;
    try {
      await setThemeMode(this.appContext(), normalized);
    } catch (err) {
      this.themeMode = previous;
      this.statusText = t('保存主题设置失败，请重试');
      return;
    }
    try {
      this.applyColorMode(this.themeColorMode(normalized));
    } catch (err) {
      this.themeMode = previous;
      try {
        await setThemeMode(this.appContext(), previous);
      } catch (rollbackErr) {
        // 回滚持久化失败时保持 UI 为原值，避免继续显示未生效的主题。
      }
      try {
        this.applyColorMode(this.themeColorMode(previous));
      } catch (rollbackErr) {
        // 回滚应用颜色失败时至少 UI 已回到原值。
      }
      this.statusText = t('切换主题失败，请重试');
    }
  }

  // 禁止截屏行：直接读取 screenshotBlocked，取消确认时开关能回滚。
  @Builder
  screenshotRow() {
    Row() {
      Column({ space: 3 }) {
        Text(t('禁止截屏'))
          .fontSize(15)
          .fontColor($r('app.color.text_primary'))
        Text(t('验证码页面不允许截屏和录屏；关闭后即可截图。'))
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
        Text(t('应用锁'))
          .fontSize(15)
          .fontColor($r('app.color.text_primary'))
        Text(this.appLockFeedback.length > 0 ? this.appLockFeedback :
          t('打开应用或回到前台时验证指纹 / 人脸 / 锁屏密码。'))
          .fontSize(12)
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(2)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.appLockEnabled })
        .enabled(this.appLockReady && !this.appLockSaving)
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
      Text(t('上次备份'))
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
      .accessibilityText(t('返回'))
      .accessibilityLevel('yes')
      Text(t('设置'))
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
            // 外观：主题和语言统一使用原生下拉。
            this.sectionLabel($r('app.string.appearance_title'))
            Column() {
              this.appearanceRows()
            }
            .width('100%')
            .backgroundColor($r('sys.color.comp_background_primary'))
            .borderRadius(16)

            // 备份：导出、恢复、上次备份时间（备份目录不展示，导出时固定写入「下载/TauthH」）
            this.sectionLabel($r('app.string.settings_migration_backup'))
            Column() {
              this.actionRow($r('app.string.settings_import_authenticator'), false, () => {
                this.getUIContext().getRouter().pushUrl({ url: 'pages/Import' });
              })
              Divider().color($r('app.color.page_bg')).strokeWidth(0.5).margin({ left: 16, right: 16 })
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

            // 安全：防截屏、应用锁
            this.sectionLabel(t('安全'))
            Column() {
              this.screenshotRow()
              Divider().color($r('app.color.page_bg')).strokeWidth(0.5).margin({ left: 16, right: 16 })
              this.appLockRow()
            }
            .width('100%')
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)

            // 关于：版本、隐私政策与运行信息
            this.sectionLabel(t('关于'))
            Column() {
              this.staticRow(t('版本号'), this.appVersion)
              this.staticRow(t('技术栈'), 'ArkTS · ArkUI')
              this.staticRow(t('数据与网络'), t('仅本机不联网'))
              Divider().color($r('app.color.page_bg')).strokeWidth(0.5).margin({ left: 16, right: 16 })
              this.actionRow(t('隐私政策'), false, () => {
                this.getUIContext().getRouter().pushUrl({ url: 'pages/Privacy' });
              })
              this.actionRow(t('开源许可'), false, () => {
                this.showLicenses();
              })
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
    // 全局应用锁遮蔽必须覆盖整页（含弹窗之后的页面内容）：盖在导航之上、不透明、阻断点击。
    Stack() {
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
      AppLockCover()
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_bg'))
  }
  /* #endregion */
}
