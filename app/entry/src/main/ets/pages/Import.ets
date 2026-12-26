// 从其他验证器导入页
//
// 一个入口收口所有可离线导入的来源：
// - Google Authenticator：多次扫描迁移二维码，按批次收集、允许乱序/重复，先预览再保存；
// - 2FAS / Aegis：用户主动导出的备份文件（明文直接预览，密码加密的用本机系统 crypto 解密）；
// - Bitwarden Authenticator：JSON / CSV 导出（只读 login.totp 字段）；
// - Ente / 通用 otpauth：支持所选 Ente 加密备份的本地解密、明文 .txt 和 otpauth 链接。
//
// 安全与交互约定：
// - 全程离线，不读取、不上传任何真实凭据；密码只在本轮弹窗内使用，不落盘、不打日志；
// - 预览阶段不写库；“导入”按钮才逐条 addAccount；取消 / 返回不产生任何写入；
// - 完全重复默认跳过，同名但密钥或参数不同不覆盖；无法识别的条目逐条说明原因，不静默变成默认 TOTP；
// - 导入前会用最新的已存账号重新计算去重/冲突状态，重复点击不会重复新增。

/* #region 导入 */
import { t } from '../lib/localeText';
import { LengthMetrics, TextModifier } from '@kit.ArkUI';
import { abilityAccessCtrl, common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import {
  GoogleBatchState,
  IMPORT_FILE_2FAS,
  IMPORT_FILE_AEGIS,
  IMPORT_FILE_BITWARDEN_CSV,
  IMPORT_FILE_BITWARDEN_JSON,
  IMPORT_FILE_ENTE_ENCRYPTED,
  IMPORT_FILE_OTPAUTH_TEXT,
  IMPORT_STATUS_CONFLICT,
  IMPORT_STATUS_DUPLICATE,
  IMPORT_STATUS_IMPORTABLE,
  IMPORT_STATUS_UNSUPPORTED,
  ImportCandidate,
  ImportPlan,
  ImportPlanItem,
  ImportSkip,
  ImportSourceResult,
  ParsedOtpAuth,
  StoredAccount,
  appendGoogleBatchPage,
  buildImportPlan,
  buildImportedAccount,
  createGoogleBatchState,
  decryptAegisVault,
  decryptEnteBackup,
  decryptTwoFasBackup,
  detectImportFileFormat,
  generateAccountId,
  importedName,
  inspectAegisVault,
  inspectEnteBackup,
  inspectTwoFasBackup,
  makeGoogleMigrationPage,
  parseAegisPlainVault,
  parseBitwardenCsv,
  parseBitwardenJson,
  parseEntePlaintextExport,
  parseTwoFasPlain
} from '../lib/totp';
import { addAccount, loadAllAccounts } from '../lib/storage';
import { pickImportFile } from '../lib/importFile';
import { pickPhotoQr } from '../lib/photoQr';
import {
  createDeviceAegisCrypto,
  createDeviceEnteCrypto,
  createDeviceTwoFasCrypto,
  isAegisDecryptSupported,
  isEnteDecryptSupported,
  isTwoFasDecryptSupported
} from '../lib/migrationCrypto';
import { dialogWidth, dialogMaterial, showPopupToast, titleBarMaterial } from '../lib/popupMaterial';
import { isScreenshotBlocked } from '../lib/settings';
import { setWindowPrivacy } from '../lib/privacy';
import { AppLockGate } from '../lib/appLockGate';
import { AppLockCover } from '../components/AppLockCover';
/* #endregion */

// 本地路由栈里的目标页名称：内容由 destinationBuilder 构建，不依赖系统路由表。
const DESTINATION_NAME: string = 'ImportContent';
const NATIVE_SCAN_CANCELED: number = 1000500002;

// 扫码进入时 AddAccount 传来的参数（Google 迁移二维码文本）。
interface ImportRouteParams {
  googleMigrationUri?: string;
  from?: string;
}

// 密码弹窗回传给导入页的校验结果（与设置页备份弹窗同构）。
interface ImportPasswordResult {
  message: string;
  clearInput: boolean;
}

// 密码弹窗：官方 @CustomDialog，密码只存在本页内存里，取消/返回/离开立即清空。
@CustomDialog
struct ImportPasswordDialog {
  controller: CustomDialogController
  submit: (password: string) => Promise<ImportPasswordResult> = (): Promise<ImportPasswordResult> => {
    const pass: ImportPasswordResult = { message: '', clearInput: true };
    return Promise.resolve(pass);
  }
  onCancel: () => void = () => {
  }
  @Link input: string
  @State error: string = ''
  @State submitting: boolean = false
  private attempt: number = 0

  aboutToAppear(): void {
    this.input = '';
    this.error = '';
    this.submitting = false;
  }

  aboutToDisappear(): void {
    this.attempt++;
  }

  private handleCancel(): void {
    this.attempt++;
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
    const attempt = ++this.attempt;
    try {
      const result: ImportPasswordResult = await this.submit(this.input);
      if (attempt !== this.attempt) return;
      if (result.clearInput) {
        this.input = '';
      }
      if (result.message.length > 0) {
        this.error = result.message;
        return;
      }
      this.controller.close();
    } catch (err) {
      if (attempt !== this.attempt) return;
      this.input = '';
      this.error = t('无法解密这份备份，请重试');
    } finally {
      if (attempt === this.attempt) this.submitting = false;
    }
  }

  build() {
    Column({ space: 12 }) {
      Text(t('输入备份密码'))
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      Text(t('请输入导出备份时设置的密码，不是账号登录密码。密码只在本机解密，不会保存或上传。'))
        .fontSize(12)
        .fontColor($r('app.color.text_tertiary'))
        .textAlign(TextAlign.Center)
      TextInput({ placeholder: t('备份密码'), text: this.input })
        .type(InputType.Password)
        .enabled(!this.submitting)
        .height(44)
        .fontSize(15)
        .backgroundColor($r('app.color.modal_glass_tint'))
        .fontColor($r('app.color.text_primary'))
        .onChange((value: string) => {
          this.input = value;
          // 程序清空错密码后也可能触发 onChange；必须保留反馈，直到用户重新输入。
          if (value.length > 0) {
            this.error = '';
          }
        })
      if (this.submitting) {
        Row({ space: 8 }) {
          LoadingProgress()
            .width(20)
            .height(20)
            .color($r('app.color.accent'))
          Text(t('正在本机解密，可能需要几秒…'))
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
      }
      if (this.error.length > 0) {
        Text(this.error)
          .fontSize(12)
          .fontColor($r('app.color.danger'))
          .width('100%')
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
        Button(this.submitting ? t('正在解密…') : t('确定'), { buttonStyle: ButtonStyleMode.TEXTUAL })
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

@Entry
@Component
struct Import {
  /* #region 状态与生命周期 */
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  // sources：来源选择；text：粘贴文本；google：多二维码收集；preview：导入预览；result：导入结果
  @State panel: string = 'sources';
  @State busy: boolean = false;
  @State errorText: string = '';
  @State sourceText: string = '';
  @State plan: ImportPlan | null = null;
  @State previewSource: string = '';
  @State previewNote: string = '';
  @State skippedItems: ImportSkip[] = [];
  private googleState: GoogleBatchState | null = null;
  @State googlePageCount: number = 0;
  @State googleCollectedCount: number = 0;
  @State googleBatchComplete: boolean = false;
  @State googleProgress: string = '';
  @State googleChoosingPhoto: boolean = false;
  @State importResultText: string = '';
  @State importFailures: string[] = [];
  // 本页的临时密码：只用于本轮弹窗解密，取消/返回/离开时清空。
  @State passwordInput: string = '';
  private pendingEncryptedText: string = '';
  private pendingEncryptedKind: string = '';
  private pageVisible: boolean = false;
  private closing: boolean = false;
  // 全局应用锁状态：锁定时本页先被 AppLockCover 遮蔽，再清掉待解密文本/预览/批次等敏感数据。
  @StorageProp('appLockLocked') @Watch('onGlobalLockChanged') appLockLocked: boolean = true;
  // 页面会话代际：取消、锁定、离开页面、重新选择来源都会推进；异步解密/读库回来时代际不符就整体丢弃。
  private sessionToken: number = 0;
  private lockCleanupId: number = -1;
  private pathStack: NavPathStack = new NavPathStack();
  private destinationPushed: boolean = false;
  private titleBarOptions: NavigationTitleOptions = {
    backgroundColor: $r('app.color.page_bg')
  };
  private titleTextModifier: TextModifier = new TextModifier();
  // 密码弹窗控制器：2FAS 与 Aegis 共用一个弹窗，解密逻辑按 pendingEncryptedKind 分流。
  private passwordDialog: CustomDialogController = new CustomDialogController({
    builder: ImportPasswordDialog({
      input: this.passwordInput,
      submit: (password: string): Promise<ImportPasswordResult> => {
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
      this.wipePasswordSession();
    },
    systemMaterial: dialogMaterial()
  });

  aboutToAppear(): void {
    try {
      this.lockCleanupId = AppLockGate.get().registerCleanup(() => {
        this.handleLockedCleanup();
      });
    } catch (err) {
      this.lockCleanupId = -1;
    }
    this.titleTextModifier.fontSize(18);
    this.titleTextModifier.fontWeight(FontWeight.Bold);
    this.titleTextModifier.fontColor($r('app.color.text_primary'));
    this.titleBarOptions.mainTitleModifier = this.titleTextModifier;
    this.titleBarOptions.paddingStart = LengthMetrics.vp(12);
    this.titleBarOptions.systemMaterial = titleBarMaterial();
    this.acceptGoogleMigrationUri();
  }

  onPageShow(): void {
    this.pageVisible = true;
    this.applyPrivacySetting();
    this.ensureDestination();
  }

  onPageHide(): void {
    this.pageVisible = false;
  }

  aboutToDisappear(): void {
    this.closing = true;
    this.sessionToken = this.sessionToken + 1;
    if (this.lockCleanupId >= 0) {
      try {
        AppLockGate.get().unregisterCleanup(this.lockCleanupId);
      } catch (err) {
        // 门控未安装时忽略。
      }
      this.lockCleanupId = -1;
    }
    try {
      this.passwordDialog.close();
    } catch (err) {
      // 未打开时关闭无副作用。
    }
    this.wipePasswordSession();
  }

  onBackPress(): boolean {
    this.closePage();
    return true;
  }

  // 从 AddAccount 扫到 Google 迁移二维码时直接接管：创建批次并停在扫码进度页。
  private acceptGoogleMigrationUri(): void {
    let uri: string = '';
    try {
      const params: ImportRouteParams = this.getUIContext().getRouter().getParams() as ImportRouteParams;
      if (params !== null && params !== undefined && typeof params.googleMigrationUri === 'string') {
        uri = params.googleMigrationUri.trim();
      }
    } catch (err) {
      uri = '';
    }
    if (uri.length === 0) {
      return;
    }
    try {
      const page = makeGoogleMigrationPage(uri);
      this.googleState = createGoogleBatchState(page);
      this.panel = 'google';
      this.refreshGoogleProgress();
    } catch (err) {
      this.panel = 'google';
      this.errorText = t('这个二维码无法解析：') + (err as Error).message;
    }
  }

  private ensureDestination(): void {
    if (this.destinationPushed || this.pathStack.size() > 0) {
      return;
    }
    try {
      this.pathStack.pushPath({ name: DESTINATION_NAME }, false);
      this.destinationPushed = true;
    } catch (err) {
      hilog.error(0x0000, 'tauthh', 'push import destination failed: %{public}s', (err as Error).message);
    }
  }

  private closePage(): void {
    if (this.closing) {
      return;
    }
    this.closing = true;
    // 关闭页面前作废所有在途解密/读库回调：它们返回后不得再跳转、弹窗或写入。
    this.sessionToken = this.sessionToken + 1;
    try {
      this.passwordDialog.close();
    } catch (err) {
      // 未打开时关闭无副作用。
    }
    this.wipePasswordSession();
    this.getUIContext().getRouter().back();
  }

  // 导入内容里可能出现密钥，跟随「禁止截屏」设置。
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


  /* #endregion */

  /* #region 来源解析 */
  // 清空本轮临时数据：密码、待解密文本、预览与结果都回到初始态。
  private wipePasswordSession(): void {
    this.passwordInput = '';
    this.pendingEncryptedText = '';
    this.pendingEncryptedKind = '';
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

  // 全局锁生效 / 后台清理：先遮蔽（AppLockCover），再清掉所有敏感待处理数据与弹窗。
  // 不主动跳转；未完成的异步操作由 sessionToken 作废结果。
  // 上锁时门控和 @Watch 会各调用一次，因此已写好的锁定提示不能被第二次调用清掉。
  private handleLockedCleanup(): void {
    const interrupted: boolean = this.busy || this.plan !== null || this.googleState !== null ||
      this.pendingEncryptedText.length > 0 || this.sourceText.length > 0;
    this.sessionToken = this.sessionToken + 1;
    this.wipePasswordSession();
    try {
      this.passwordDialog.close();
    } catch (err) {
      // 未打开时关闭无副作用。
    }
    this.plan = null;
    this.previewSource = '';
    this.previewNote = '';
    this.skippedItems = [];
    this.sourceText = '';
    this.googleState = null;
    this.googleChoosingPhoto = false;
    this.refreshGoogleProgress();
    this.importResultText = '';
    this.importFailures = [];
    if (interrupted) {
      this.errorText = t('应用已锁定，未完成的导入已清除，请重新选择来源。');
    } else if (this.errorText.indexOf(t('应用已锁定')) !== 0) {
      this.errorText = '';
    }
    this.panel = 'sources';
  }

  private onGlobalLockChanged(): void {
    if (this.appLockLocked) {
      this.handleLockedCleanup();
    }
  }

  private resetToSources(): void {
    this.wipePasswordSession();
    this.panel = 'sources';
    this.plan = null;
    this.previewSource = '';
    this.previewNote = '';
    this.skippedItems = [];
    this.googleState = null;
    this.refreshGoogleProgress();
    this.importResultText = '';
    this.importFailures = [];
    this.errorText = '';
    this.sourceText = '';
  }

  // 按文件内容自动识别格式并解析；所有来源都走这一条离线解析路径。
  private async ingestText(text: string, name: string): Promise<void> {
    if (this.busy) {
      return;
    }
    const trimmed: string = text.trim();
    if (trimmed.length === 0) {
      this.errorText = t('内容为空，请重新选择文件或粘贴文本');
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      const format: string = detectImportFileFormat(trimmed);
      if (format === IMPORT_FILE_ENTE_ENCRYPTED) {
        const info = inspectEnteBackup(trimmed);
        if (!info.supported) {
          this.errorText = info.reason;
          return;
        }
        if (!isEnteDecryptSupported()) {
          this.errorText = t('当前设备不能离线解密这份 Ente 备份。可在 Ente 本机导出文本（.txt）后再导入。');
          return;
        }
        this.pendingEncryptedText = trimmed;
        this.pendingEncryptedKind = 'ente';
        this.passwordInput = '';
        this.passwordDialog.open();
        return;
      }
      if (format === IMPORT_FILE_2FAS) {
        const info = inspectTwoFasBackup(trimmed);
        if (info.encrypted) {
          this.pendingEncryptedText = trimmed;
          this.pendingEncryptedKind = '2fas';
          this.passwordInput = '';
          this.passwordDialog.open();
          return;
        }
        const result: ImportSourceResult = parseTwoFasPlain(trimmed, t('2FAS 备份'));
        await this.applySourceResult(result, this.describeSource(t('2FAS 备份'), name));
        return;
      }
      if (format === IMPORT_FILE_AEGIS) {
        const info = inspectAegisVault(trimmed);
        if (info.encrypted) {
          this.pendingEncryptedText = trimmed;
          this.pendingEncryptedKind = 'aegis';
          this.passwordInput = '';
          this.passwordDialog.open();
          return;
        }
        const result: ImportSourceResult = parseAegisPlainVault(trimmed);
        await this.applySourceResult(result, this.describeSource(t('Aegis 备份'), name));
        return;
      }
      if (format === IMPORT_FILE_BITWARDEN_JSON) {
        const result: ImportSourceResult = parseBitwardenJson(trimmed, t('Bitwarden 导出'));
        await this.applySourceResult(result, this.describeSource(t('Bitwarden Authenticator 导出'), name));
        return;
      }
      if (format === IMPORT_FILE_BITWARDEN_CSV) {
        const result: ImportSourceResult = parseBitwardenCsv(trimmed, t('Bitwarden 导出'));
        await this.applySourceResult(result, this.describeSource(t('Bitwarden Authenticator 导出'), name));
        return;
      }
      if (format === IMPORT_FILE_OTPAUTH_TEXT) {
        const result: ImportSourceResult = parseEntePlaintextExport(trimmed, t('文本'));
        await this.applySourceResult(result, this.describeSource(t('otpauth 文本 / Ente 明文导出'), name));
        return;
      }
      this.errorText = t('无法识别这个文件。支持 2FAS（.2fas）、Aegis（.json）、Bitwarden（.json / .csv）、Ente 备份（.json / .txt）以及逐行 otpauth 文本。');
    } catch (err) {
      this.errorText = (err as Error).message;
    } finally {
      this.busy = false;
    }
  }

  private describeSource(formatLabel: string, name: string): string {
    if (name.length > 0) {
      return formatLabel + t('（') + name + t('）');
    }
    return formatLabel;
  }

  // 解析结果 + 当前已存账号 → 预览计划；这一步不写库。
  // 读库期间若用户取消/锁定/离开（sessionToken 变化），返回 false 且不修改任何展示状态。
  private async applySourceResult(result: ImportSourceResult, sourceLabel: string): Promise<boolean> {
    const token: number = this.sessionToken;
    let existing: StoredAccount[];
    try {
      existing = await loadAllAccounts();
    } catch (err) {
      if (token !== this.sessionToken || this.closing) {
        return false;
      }
      throw new Error(t('无法读取现有账号，暂不能检查重复或冲突。请重试，尚未写入任何账号。'));
    }
    if (token !== this.sessionToken || this.closing || this.appLockLocked) {
      return false;
    }
    this.plan = buildImportPlan(result.candidates, existing);
    this.skippedItems = result.skipped;
    this.previewSource = sourceLabel;
    this.previewNote = '';
    this.panel = 'preview';
    this.errorText = '';
    return true;
  }

  // 密码弹窗提交：只在本地解密，错误只回显给弹窗，不写任何账号。
  // 2FAS / Aegis / Ente 统一会话保护：解密前记录代际、来源类型与密文；
  // 解密/读库返回后只要代际变了、页面关闭、已锁定或待处理来源被替换，就整体丢弃：
  // 不写预览、不跳转、不弹提示，也不覆盖用户随后发起的新操作。
  private async submitImportPassword(password: string): Promise<ImportPasswordResult> {
    if (password.length === 0) {
      const empty: ImportPasswordResult = { message: t('请输入备份密码'), clearInput: false };
      return empty;
    }
    const token: number = this.sessionToken;
    const kind: string = this.pendingEncryptedKind;
    const encryptedText: string = this.pendingEncryptedText;
    const isStale = (): boolean => {
      return token !== this.sessionToken || this.closing || this.appLockLocked
        || this.pendingEncryptedKind !== kind || this.pendingEncryptedText !== encryptedText;
    };
    const discarded: ImportPasswordResult = { message: '', clearInput: true };
    if (kind === '2fas') {
      if (!isTwoFasDecryptSupported()) {
        const unsupported: ImportPasswordResult = {
          message: t('当前设备暂不支持解密 2FAS 加密备份，请在 2FAS 中关闭备份密码后重新导出。'),
          clearInput: true
        };
        return unsupported;
      }
      try {
        const result: ImportSourceResult =
          await decryptTwoFasBackup(encryptedText, password, createDeviceTwoFasCrypto(), t('2FAS 加密备份'));
        if (isStale()) {
          return discarded;
        }
        const applied: boolean = await this.applySourceResult(result, t('2FAS 加密备份'));
        if (!applied) {
          return discarded;
        }
        this.wipePasswordSession();
        return { message: '', clearInput: true };
      } catch (err) {
        if (isStale()) {
          return discarded;
        }
        return { message: (err as Error).message, clearInput: true };
      }
    }
    if (kind === 'aegis') {
      if (!isAegisDecryptSupported()) {
        const unsupported: ImportPasswordResult = {
          message: t('当前设备暂不支持解密 Aegis 加密备份。'),
          clearInput: true
        };
        return unsupported;
      }
      try {
        const result: ImportSourceResult =
          await decryptAegisVault(encryptedText, password, createDeviceAegisCrypto());
        if (isStale()) {
          return discarded;
        }
        const applied: boolean = await this.applySourceResult(result, t('Aegis 加密备份'));
        if (!applied) {
          return discarded;
        }
        this.wipePasswordSession();
        return { message: '', clearInput: true };
      } catch (err) {
        if (isStale()) {
          return discarded;
        }
        return { message: (err as Error).message, clearInput: true };
      }
    }
    if (kind === 'ente') {
      if (!isEnteDecryptSupported()) {
        return { message: t('当前设备不能离线解密 Ente 备份，可改用 .txt 导出。'), clearInput: true };
      }
      try {
        const result: ImportSourceResult =
          await decryptEnteBackup(encryptedText, password, createDeviceEnteCrypto());
        if (isStale()) {
          return discarded;
        }
        const applied: boolean = await this.applySourceResult(result, t('Ente 加密备份'));
        if (!applied) {
          return discarded;
        }
        this.wipePasswordSession();
        return { message: '', clearInput: true };
      } catch (err) {
        if (isStale()) {
          return discarded;
        }
        return { message: (err as Error).message, clearInput: true };
      }
    }
    return { message: t('没有待解密的备份，请重新选择文件'), clearInput: true };
  }

  /* #endregion */

  /* #region 文件与扫码入口 */
  private async chooseFile(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    const session: number = this.sessionToken;
    const flowToken: number = this.beginSystemFlow(t('选择导入文件'));
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const picked = await pickImportFile(context);
      // 选文件期间上过锁或离开页面：丢弃结果，提示已由 handleLockedCleanup 写好。
      if (picked === null || session !== this.sessionToken || this.closing) {
        return;
      }
      // Picker finished. Hand off the busy flag to ingestText, which owns the parsing phase.
      this.busy = false;
      await this.ingestText(picked.text, picked.name);
    } catch (err) {
      if (session === this.sessionToken) {
        this.errorText = (err as Error).message;
      }
    } finally {
      this.endSystemFlow(flowToken);
      this.busy = false;
    }
  }

  private async parsePastedText(): Promise<void> {
    await this.ingestText(this.sourceText, '');
  }

  // Google 迁移二维码：每次扫一张，追加进批次；允许乱序与重复页，缺页在进度文案里提示。
  private async scanGooglePage(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    const session: number = this.sessionToken;
    const flowToken: number = this.beginSystemFlow(t('扫描迁移二维码'));
    try {
      if (canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
        const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
        const atManager = abilityAccessCtrl.createAtManager();
        const permResult = await atManager.requestPermissionsFromUser(context, ['ohos.permission.CAMERA']);
        if (permResult.authResults.length === 0 || permResult.authResults[0] !== 0) {
          this.errorText = t('未授予相机权限，无法扫码');
          return;
        }
        if (this.closing) {
          return;
        }
        const options: scanBarcode.ScanOptions = {
          scanTypes: [scanCore.ScanType.ALL]
        };
        const scanResult: scanBarcode.ScanResult = await scanBarcode.startScanForResult(context, options);
        if (this.closing || session !== this.sessionToken) {
          return;
        }
        this.acceptGooglePage(scanResult.originalValue);
      } else {
        this.errorText = t('此设备不支持系统扫码');
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      if (error.code !== NATIVE_SCAN_CANCELED && !this.closing && session === this.sessionToken) {
        const message: string = (err as Error).message;
        this.errorText = message.length > 0 && message.toLowerCase().indexOf(t('批次').toLowerCase()) >= 0 ? message : t('扫码失败，请重试');
      }
    } finally {
      this.endSystemFlow(flowToken);
      this.busy = false;
    }
  }

  // 相机与相册共用同一批次、重复项和缺页校验；二维码不会因入口不同而写库。
  private acceptGooglePage(value: string): void {
    const uri: string = value.trim();
    if (!uri.startsWith('otpauth-migration://')) {
      this.errorText = t('这不是 Google Authenticator 的迁移二维码，请选择「导出账号」流程里显示的二维码。');
      return;
    }
    const page = makeGoogleMigrationPage(uri);
    if (this.googleState === null) {
      this.googleState = createGoogleBatchState(page);
    } else {
      this.googleState = appendGoogleBatchPage(this.googleState, page);
    }
    this.refreshGoogleProgress();
  }

  private async scanGoogleFromAlbum(): Promise<void> {
    if (this.busy || this.closing) {
      return;
    }
    this.busy = true;
    this.googleChoosingPhoto = true;
    this.errorText = '';
    const session: number = this.sessionToken;
    const flowToken: number = this.beginSystemFlow(t('从相册识别二维码'));
    try {
      const value: string | null = await pickPhotoQr(true);
      if (value !== null && !this.closing && session === this.sessionToken && this.panel === 'google') {
        this.acceptGooglePage(value);
      }
    } catch (err) {
      if (!this.closing && session === this.sessionToken) {
        this.errorText = (err as Error).message;
      }
    } finally {
      this.endSystemFlow(flowToken);
      this.googleChoosingPhoto = false;
      this.busy = false;
    }
  }

  private refreshGoogleProgress(): void {
    const state: GoogleBatchState | null = this.googleState;
    this.googlePageCount = state === null ? 0 : state.rawPageIndexes.length;
    this.googleCollectedCount = state === null ? 0 : state.accounts.length;
    this.googleBatchComplete = state !== null && state.complete;
    if (state === null) {
      this.googleProgress = '';
      return;
    }
    let text: string = t('已扫描 ') + String(state.rawPageIndexes.length) + ' / ' + String(state.batchSize) + t(' 张二维码');
    if (state.complete) {
      text = text + t('，这一批已经扫齐');
    } else if (state.missingPages.length > 0) {
      text = text + t('，还缺第 ') + this.formatPageNumbers(state.missingPages) + t(' 张');
    } else if (state.baseMode === 'unknown') {
      text = text + t('，请补扫第 1 张或第 ') + String(state.batchSize) + t(' 张以确认编号方式');
    } else {
      text = text + t('，请继续扫描剩下的二维码');
    }
    if (state.duplicatePageIndexes.length > 0) {
      text = text + t('（有 ') + String(state.duplicatePageIndexes.length) + t(' 张重复页已忽略）');
    }
    text = text + t('，共 ') + String(state.accounts.length) + t(' 个账号');
    if (state.duplicateAccounts > 0) {
      text = text + t('（批次内完全重复 ') + String(state.duplicateAccounts) + t(' 个已合并）');
    }
    if (state.skippedAccounts.length > 0) {
      text = text + t('，另有 ') + String(state.skippedAccounts.length) + t(' 个不支持导入');
    }
    this.googleProgress = text;
  }

  // 页序号按 0-based / 1-based 各自展示成用户看到的页码。
  private formatPageNumbers(pages: number[]): string {
    const state: GoogleBatchState | null = this.googleState;
    if (state === null) {
      return '';
    }
    const parts: string[] = [];
    for (let i = 0; i < pages.length; i++) {
      const raw: number = pages[i];
      const display: number = state.baseMode === 'zero' ? raw + 1 : raw;
      parts.push(String(display));
    }
    return parts.join(t('、'));
  }

  private async previewGoogleBatch(): Promise<void> {
    if (this.busy || this.closing) return;
    const state: GoogleBatchState | null = this.googleState;
    if (state === null || state.accounts.length === 0) {
      this.errorText = t('还没有扫到任何账号，请先扫描迁移二维码');
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      const candidates: ImportCandidate[] = [];
      for (let i = 0; i < state.accounts.length; i++) {
        const candidate: ImportCandidate = {
          source: t('Google Authenticator 迁移二维码'),
          parsed: state.accounts[i]
        };
        candidates.push(candidate);
      }
      const result: ImportSourceResult = { candidates: candidates, skipped: state.skippedAccounts };
      await this.applySourceResult(result, t('Google Authenticator 迁移二维码'));
      if (!state.complete) {
        let note: string = t('注意：这一批二维码还没有扫齐');
        if (state.missingPages.length > 0) {
          note = note + t('（缺第 ') + this.formatPageNumbers(state.missingPages) + t(' 张）');
        }
        this.previewNote = note + t('，下面只包含已经扫描到的账号。');
      }
    } catch (err) {
      this.errorText = (err as Error).message;
    } finally {
      this.busy = false;
    }
  }

  /* #endregion */

  /* #region 执行导入 */
  // 预览确认后才写库：按最新已存账号重新计算状态，重复导入不会重复新增。
  private async runImport(): Promise<void> {
    const current: ImportPlan | null = this.plan;
    if (this.busy || current === null) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    const token: number = this.sessionToken;
    try {
      let existing: StoredAccount[];
      try {
        existing = await loadAllAccounts();
      } catch (err) {
        throw new Error(t('无法读取现有账号，不能检查重复或冲突。请重试，尚未写入任何账号。'));
      }
      // 读库期间用户取消/锁定/离开：直接放弃，不写任何账号。
      if (token !== this.sessionToken || this.closing || this.appLockLocked) {
        return;
      }
      const candidates: ImportCandidate[] = [];
      for (let i = 0; i < current.items.length; i++) {
        const candidate: ImportCandidate = {
          source: current.items[i].source,
          parsed: current.items[i].parsed
        };
        candidates.push(candidate);
      }
      const fresh: ImportPlan = buildImportPlan(candidates, existing);
      let okCount: number = 0;
      const failures: string[] = [];
      const now: number = Date.now();
      for (let i = 0; i < fresh.items.length; i++) {
        const item: ImportPlanItem = fresh.items[i];
        if (item.status !== IMPORT_STATUS_IMPORTABLE) {
          continue;
        }
        // 多条写入期间上锁或离开：立即停止后续写入。
        if (token !== this.sessionToken || this.closing || this.appLockLocked) {
          break;
        }
        try {
          const stored: StoredAccount =
            buildImportedAccount(item.parsed, generateAccountId(now + i, Math.random()), now + i, now + i);
          await addAccount(stored);
          okCount++;
        } catch (err) {
          failures.push(importedName(item.parsed) + t('：') + (err as Error).message);
        }
      }
      if (token !== this.sessionToken || this.closing || this.appLockLocked) {
        this.errorText = t('应用已锁定，导入已中断：已写入 ') + String(okCount) + t(' 个账号。') +
          (okCount < fresh.importableCount ? t('重新导入同一来源即可补齐，已写入的会自动跳过。') : '');
        return;
      }
      this.plan = fresh;
      const skippedCount: number = fresh.duplicateCount + fresh.conflictCount;
      let text: string = okCount > 0 ? (t('成功导入 ') + String(okCount) + t(' 个账号。')) : t('没有写入任何账号。');
      if (skippedCount > 0) {
        text = text + t('跳过 ') + String(skippedCount) + t(' 个完全重复或同名冲突的条目。');
      }
      const unimportableCount: number = fresh.unsupportedCount + this.skippedItems.length;
      if (unimportableCount > 0) {
        text = text + t('另有 ') + String(unimportableCount) + t(' 条无法导入，详情见下方。');
      }
      if (failures.length > 0) {
        text = text + t('写入失败 ') + String(failures.length) + t(' 个。');
      }
      this.importResultText = text;
      this.importFailures = failures;
      this.panel = 'result';
      if (okCount > 0) {
        showPopupToast(this.getUIContext(), t('已导入 ') + String(okCount) + t(' 个账号'));
      } else if (failures.length > 0) {
        showPopupToast(this.getUIContext(), t('导入失败，请查看失败原因'));
      }
    } catch (err) {
      if (token === this.sessionToken) {
        this.errorText = t('导入失败：') + (err as Error).message;
      }
    } finally {
      this.busy = false;
    }
  }

  /* #endregion */

  /* #region 展示辅助 */
  private planItems(): ImportPlanItem[] {
    return this.plan === null ? [] : this.plan.items;
  }

  private planCount(kind: string): number {
    if (this.plan === null) {
      return 0;
    }
    if (kind === IMPORT_STATUS_IMPORTABLE) {
      return this.plan.importableCount;
    }
    if (kind === IMPORT_STATUS_DUPLICATE) {
      return this.plan.duplicateCount;
    }
    if (kind === IMPORT_STATUS_CONFLICT) {
      return this.plan.conflictCount;
    }
    return this.plan.unsupportedCount + this.skippedItems.length;
  }

  private planTotal(): number {
    if (this.plan === null) {
      return this.skippedItems.length;
    }
    return this.plan.totalCount + this.skippedItems.length;
  }

  private statusLabel(status: string): string {
    if (status === IMPORT_STATUS_IMPORTABLE) {
      return t('可导入');
    }
    if (status === IMPORT_STATUS_DUPLICATE) {
      return t('完全重复');
    }
    if (status === IMPORT_STATUS_CONFLICT) {
      return t('同名冲突');
    }
    return t('不支持');
  }

  private statusColor(status: string): ResourceColor {
    if (status === IMPORT_STATUS_IMPORTABLE) {
      return $r('app.color.accent');
    }
    if (status === IMPORT_STATUS_CONFLICT) {
      return $r('app.color.warning_text');
    }
    if (status === IMPORT_STATUS_UNSUPPORTED) {
      return $r('app.color.danger');
    }
    return $r('app.color.text_tertiary');
  }

  private itemDetail(parsed: ParsedOtpAuth): string {
    return parsed.algorithm + ' · ' + String(parsed.digits) + t(' 位 · ') + String(parsed.period) + t(' 秒');
  }

  /* #endregion */

  /* #region UI 构建器 */
  private titleBarBack(): void {
    this.closePage();
  }

  @Builder
  destinationBuilder(name: string) {
    if (name === DESTINATION_NAME) {
      NavDestination() {
        Scroll() {
          Column() {
            if (this.panel === 'sources') {
              this.sourcesPanel()
            } else if (this.panel === 'text') {
              this.textPanel()
            } else if (this.panel === 'google') {
              this.googlePanel()
            } else if (this.panel === 'preview') {
              this.previewPanel()
            } else {
              this.resultPanel()
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 20, right: 20, top: 8, bottom: this.safeBottom + 24 })
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }
      .title(t('从其他验证器导入'), this.titleBarOptions)
      .hideBackButton(false)
      .onBackPressed(() => {
        this.titleBarBack();
        return true;
      })
      .backgroundColor($r('app.color.page_bg'))
    }
  }

  @Builder
  sourceRow(title: string, subtitle: string, action: () => void) {
    Column() {
      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      Text(subtitle)
        .fontSize(12)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
        .margin({ top: 3 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 13, bottom: 13 })
    .onClick(() => {
      this.errorText = '';
      action();
    })
  }

  @Builder
  sectionLabel(text: string) {
    Text(text)
      .fontSize(13)
      .fontColor($r('app.color.text_secondary'))
      .width('100%')
      .padding({ left: 4, top: 4, bottom: 6 })
  }

  @Builder
  actionButton(text: string, primary: boolean, enabled: boolean, action: () => void) {
    Button(text)
      .width('100%')
      .height(48)
      .borderRadius(14)
      .fontSize(16)
      .backgroundColor(primary ? $r('app.color.accent') : $r('app.color.card_bg'))
      .fontColor(primary ? Color.White : $r('app.color.text_primary'))
      .enabled(enabled)
      .opacity(enabled ? 1 : 0.5)
      .onClick(() => {
        action();
      })
  }

  @Builder
  errorNotice() {
    if (this.errorText.length > 0) {
      Text(this.errorText)
        .fontSize(13)
        .fontColor($r('app.color.danger'))
        .width('100%')
        .padding(12)
        .backgroundColor($r('app.color.danger_bg'))
        .borderRadius(10)
    }
  }

  @Builder
  sourcesPanel() {
    Column({ space: 14 }) {
      Text(t('所有导入都在本机离线完成：不上传账号、不读取无关数据。导入前会先显示预览，确认后才写入。'))
        .fontSize(13)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')

      this.sectionLabel(t('选择来源'))
      Column() {
        this.sourceRow(t('选择备份文件'), t('自动识别 2FAS / Aegis / Bitwarden / Ente 备份'), () => {
          this.chooseFile();
        })
        Divider().color($r('app.color.page_bg')).strokeWidth(0.5).margin({ left: 16, right: 16 })
        this.sourceRow(t('粘贴 otpauth 链接或文本'), t('逐行 otpauth:// 链接，也支持 Ente 的 .txt 导出内容'), () => {
          this.panel = 'text';
        })
        Divider().color($r('app.color.page_bg')).strokeWidth(0.5).margin({ left: 16, right: 16 })
        this.sourceRow(t('Google Authenticator 迁移二维码'), t('需要扫多张；先扫码收集，再预览保存'), () => {
          this.panel = 'google';
          this.errorText = '';
          this.refreshGoogleProgress();
        })
      }
      .width('100%')
      .backgroundColor($r('app.color.card_bg'))
      .borderRadius(16)

      if (this.busy) {
        Row({ space: 10 }) {
          LoadingProgress().width(22).height(22).color($r('app.color.accent'))
          Text(t('正在读取备份…'))
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
      }

      this.errorNotice()

      this.sectionLabel(t('需要重新绑定'))
      Column({ space: 8 }) {
        Text(t('Authy 与 Microsoft Authenticator 没有可用的导出格式，无法一键迁移。请到原服务的安全设置添加或重新绑定验证器。确认新验证码可用前，请保留旧验证器及恢复码。'))
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
        Text(t('打开迁移指引'))
          .fontSize(14)
          .fontColor($r('app.color.accent'))
          .width('100%')
          .onClick(() => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/Migration' });
          })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(16)
      .backgroundColor($r('app.color.card_bg'))
      .borderRadius(16)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  textPanel() {
    Column({ space: 14 }) {
      Text(t('把每个账号一行 otpauth:// 链接粘贴到下面。Ente 的未加密 .txt 导出可以直接整段粘贴。'))
        .fontSize(13)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      TextArea({ placeholder: t('otpauth://totp/站点:账号?secret=...&issuer=...'), text: this.sourceText })
        .height(220)
        .fontSize(13)
        .backgroundColor($r('app.color.input_bg'))
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_quaternary'))
        .borderRadius(12)
        .onChange((value: string) => {
          this.sourceText = value;
          this.errorText = '';
        })
      this.actionButton(this.busy ? t('正在解析…') : t('解析并预览'), true, !this.busy, () => {
        this.parsePastedText();
      })
      this.errorNotice()
      Text(t('返回选择来源'))
        .fontSize(14)
        .fontColor($r('app.color.accent'))
        .width('100%')
        .textAlign(TextAlign.Center)
        .padding({ top: 4, bottom: 12 })
        .onClick(() => {
          this.resetToSources();
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  googlePanel() {
    Column({ space: 14 }) {
      Text(t('在旧手机的 Google Authenticator 打开「转移账号 → 导出账号」，然后扫描二维码。已有图片也可从相册逐张识别。'))
        .fontSize(13)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      Column({ space: 8 }) {
        Text(t('扫描进度'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .width('100%')
        Text(this.googlePageCount === 0 ? t('还没有扫描任何二维码') : this.googleProgress)
          .fontSize(14)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
        if (this.googleBatchComplete && this.googleCollectedCount > 0) {
          Text(t('已扫齐。预览时会检查已导入的账号。'))
            .fontSize(12)
            .fontColor($r('app.color.success'))
            .width('100%')
        } else if (this.googleBatchComplete) {
          Text(t('这批二维码不包含可预览的账号。'))
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 112 })
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Start)
      .padding(16)
      .backgroundColor($r('app.color.card_bg'))
      .borderRadius(16)

      // 直接读取响应式状态，不通过值传递的 Builder 参数冻结相机返回前的 enabled。
      if (!this.googleBatchComplete) {
        Button(this.busy && !this.googleChoosingPhoto ? t('正在处理…') :
          (this.googlePageCount === 0 ? t('扫描二维码') : t('扫描下一张二维码')))
          .width('100%')
          .constraintSize({ minHeight: 48 })
          .borderRadius(14)
          .fontSize(16)
          .backgroundColor($r('app.color.accent'))
          .fontColor(Color.White)
          .enabled(!this.busy)
          .opacity(this.busy ? 0.5 : 1)
          .onClick(() => {
            this.scanGooglePage();
          })
        Button(this.googleChoosingPhoto ? t('正在识别…') : t('从相册识别二维码'), { buttonStyle: ButtonStyleMode.TEXTUAL })
          .width('100%')
          .constraintSize({ minHeight: 48 })
          .fontSize(16)
          .fontColor($r('app.color.accent'))
          .enabled(!this.busy)
          .onClick(() => {
            this.scanGoogleFromAlbum();
          })
      }
      if (this.googleCollectedCount > 0) {
        Button((this.googleBatchComplete ? t('预览 ') : t('预览已扫描的 ')) + String(this.googleCollectedCount) + t(' 个账号'))
          .width('100%')
          .constraintSize({ minHeight: 48 })
          .borderRadius(14)
          .fontSize(16)
          .backgroundColor(this.googleBatchComplete ? $r('app.color.accent') : $r('app.color.card_bg'))
          .fontColor(this.googleBatchComplete ? Color.White : $r('app.color.text_primary'))
          .enabled(!this.busy)
          .opacity(this.busy ? 0.5 : 1)
          .onClick(() => {
            this.previewGoogleBatch();
          })
      }
      this.errorNotice()
      Text(t('返回选择来源'))
        .fontSize(14)
        .fontColor($r('app.color.accent'))
        .width('100%')
        .textAlign(TextAlign.Center)
        .padding({ top: 4, bottom: 12 })
        .onClick(() => {
          if (this.busy) return;
          this.resetToSources();
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  countCell(label: string, value: number, color: ResourceColor) {
    Column({ space: 4 }) {
      Text(String(value))
        .fontSize(20)
        .fontWeight(FontWeight.Medium)
        .fontColor(color)
      Text(label)
        .fontSize(11)
        .fontColor($r('app.color.text_tertiary'))
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  previewPanel() {
    Column({ space: 14 }) {
      Column({ space: 4 }) {
        Text(this.previewSource)
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
        Text(t('共 ') + String(this.planTotal()) + t(' 条，确认后才会写入本机'))
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Row() {
        this.countCell(t('可导入'), this.planCount(IMPORT_STATUS_IMPORTABLE), $r('app.color.accent'))
        this.countCell(t('完全重复'), this.planCount(IMPORT_STATUS_DUPLICATE), $r('app.color.text_tertiary'))
        this.countCell(t('同名冲突'), this.planCount(IMPORT_STATUS_CONFLICT), $r('app.color.warning_text'))
        this.countCell(t('不支持'), this.planCount(IMPORT_STATUS_UNSUPPORTED), $r('app.color.danger'))
      }
      .width('100%')
      .padding({ top: 14, bottom: 14 })
      .backgroundColor($r('app.color.card_bg'))
      .borderRadius(16)

      if (this.previewNote.length > 0) {
        Text(this.previewNote)
          .fontSize(12)
          .fontColor($r('app.color.warning_text'))
          .width('100%')
          .padding(12)
          .backgroundColor($r('app.color.warning_bg'))
          .borderRadius(10)
      }

      Column() {
        ForEach(this.planItems(), (item: ImportPlanItem, index: number) => {
          Column() {
            Row() {
              Column({ space: 3 }) {
                Text(importedName(item.parsed))
                  .fontSize(15)
                  .fontColor($r('app.color.text_primary'))
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                Text(this.itemDetail(item.parsed) + ' · ' + item.source)
                  .fontSize(11)
                  .fontColor($r('app.color.text_tertiary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              Text(this.statusLabel(item.status))
                .fontSize(12)
                .fontColor(this.statusColor(item.status))
                .margin({ left: 10 })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12, bottom: 12 })
            if (item.reason.length > 0 && item.status !== IMPORT_STATUS_IMPORTABLE) {
              Text(item.reason)
                .fontSize(11)
                .fontColor($r('app.color.text_tertiary'))
                .width('100%')
                .padding({ left: 16, right: 16, bottom: 10 })
            }
          }
          .width('100%')
          if (index < this.planItems().length - 1) {
            Divider().color($r('app.color.page_bg')).strokeWidth(0.5).margin({ left: 16, right: 16 })
          }
        }, (item: ImportPlanItem, index: number) => item.source + '#' + String(index))
      }
      .width('100%')
      .backgroundColor($r('app.color.card_bg'))
      .borderRadius(16)

      if (this.skippedItems.length > 0) {
        this.sectionLabel(t('无法导入的条目'))
        Column() {
          ForEach(this.skippedItems, (item: ImportSkip, index: number) => {
            Column({ space: 2 }) {
              Text(item.name.length > 0 ? item.name : item.source)
                .fontSize(14)
                .fontColor($r('app.color.text_primary'))
                .width('100%')
              Text(item.reason)
                .fontSize(11)
                .fontColor($r('app.color.text_tertiary'))
                .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            if (index < this.skippedItems.length - 1) {
              Divider().color($r('app.color.page_bg')).strokeWidth(0.5).margin({ left: 16, right: 16 })
            }
          }, (item: ImportSkip, index: number) => item.source + '#' + String(index))
        }
        .width('100%')
        .backgroundColor($r('app.color.card_bg'))
        .borderRadius(16)
      }

      if (this.planCount(IMPORT_STATUS_IMPORTABLE) === 0) {
        Text(t('没有可新增的账号，未写入任何数据。'))
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      } else {
        Button(this.busy ? t('正在导入…') : (t('导入 ') + String(this.planCount(IMPORT_STATUS_IMPORTABLE)) + t(' 个账号')))
          .width('100%')
          .constraintSize({ minHeight: 48 })
          .borderRadius(14)
          .fontSize(16)
          .backgroundColor($r('app.color.accent'))
          .fontColor(Color.White)
          .enabled(!this.busy)
          .opacity(this.busy ? 0.5 : 1)
          .onClick(() => {
            this.runImport();
          })
      }
      this.errorNotice()
      Text(this.planCount(IMPORT_STATUS_IMPORTABLE) === 0 ? t('返回选择来源') : t('取消导入'))
        .fontSize(14)
        .fontColor($r('app.color.accent'))
        .width('100%')
        .textAlign(TextAlign.Center)
        .padding({ top: 4, bottom: 12 })
        .onClick(() => {
          this.resetToSources();
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  resultPanel() {
    Column({ space: 14 }) {
      Text(t('导入结果'))
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      Text(this.importResultText)
        .fontSize(14)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        .padding(16)
        .backgroundColor($r('app.color.card_bg'))
        .borderRadius(16)

      if (this.importFailures.length > 0) {
        this.sectionLabel(t('写入失败的账号'))
        Column() {
          ForEach(this.importFailures, (failure: string, index: number) => {
            Text(failure)
              .fontSize(12)
              .fontColor($r('app.color.danger'))
              .width('100%')
              .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          }, (failure: string, index: number) => failure + '#' + String(index))
        }
        .width('100%')
        .backgroundColor($r('app.color.card_bg'))
        .borderRadius(16)
      }

      this.actionButton(t('完成'), true, !this.busy, () => {
        this.closePage();
      })
      this.actionButton(t('再导入一个来源'), false, !this.busy, () => {
        this.resetToSources();
      })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /* #endregion */

  /* #region build */
  build() {
    // 全局锁遮蔽必须盖住整页：导入预览、密码弹窗与结果都不得在锁定时可见。
    Stack() {
      Column() {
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
