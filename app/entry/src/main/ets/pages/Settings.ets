// 设置页
//
// 页面职责：
// 1. 账号备份 / 恢复（加密备份，默认写入 Download 下应用目录）；
// 2. 安全：禁止截屏开关、应用锁；
// 3. 排序方式：按应用分组 / 按名称 / 自定义顺序；
// 4. 清除账号、版本与设备信息。
//
// 阅读提示：
// - 备份密码只用于本次加密，不落盘；
// - “禁止截屏”只影响验证码页；设置页没有验证码，始终允许截图；
// - 备份目录只在第一次导出时创建，之后复用 preferences 里的 URI。

/* #region 导入 */
import { router, promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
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
import { loadAllAccounts, addAccount, deleteAllAccounts } from '../lib/storage';
import { encryptBackup, decryptBackup, backupMinPasswordLength } from '../lib/backup';
import { saveBackupFile, pickBackupFile } from '../lib/backupFile';
import { saveBackupToDefaultDir, backupDirLabel } from '../lib/backupDir';
import { authenticate, isUserAuthAvailable } from '../lib/applock';
import {
  isAppLockEnabled,
  setAppLockEnabled,
  setLastBackupAt,
  getLastBackupAt,
  getSortMode,
  setSortMode,
  isScreenshotBlocked,
  setScreenshotBlocked,
  getBackupDirUri,
  normalizeSortMode,
  sortModeLabel,
  SORT_MODE_ISSUER,
  SORT_MODE_NAME,
  SORT_MODE_CUSTOM
} from '../lib/settings';
import { isAutoTimeEnabled } from '../lib/timecheck';
import { setWindowPrivacy } from '../lib/privacy';
/* #endregion */

@Entry
@Component
struct Settings {
  /* #region 状态 */
  // 安全区由 EntryAbility 写入 AppStorage
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  @State busy: boolean = false;
  @State statusText: string = '';
  @State showPassword: boolean = false;
  @State passwordInput: string = '';
  @State passwordMode: string = '';
  @State appLockEnabled: boolean = false;
  // 禁止截屏：默认开启；设置页本身不拦截截图，方便反馈问题
  @State screenshotBlocked: boolean = true;
  @State sortMode: string = SORT_MODE_ISSUER;
  @State lastBackupText: string = '尚未备份';
  @State autoTimeOn: boolean = true;
  @State passwordError: string = '';
  @State backupDirText: string = '下载/AuthyH（首次备份时自动创建）';
  @State diagText: string = '正在读取设备信息…';
  private pendingBackup: Uint8Array | null = null;
  private pendingRestored: StoredAccount[] = [];
  /* #endregion */

  /* #region 初始化与基础工具 */
  aboutToAppear(): void {
    this.loadSettings();
  }

  onPageShow(): void {
    // 设置页没有验证码，始终允许截图（方便用户反馈问题）；验证码页由「禁止截屏」开关控制
    setWindowPrivacy(getContext(this), false);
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
      this.appLockEnabled = await isAppLockEnabled(this.appContext());
    } catch (err) {
      this.appLockEnabled = false;
    }
    try {
      this.sortMode = normalizeSortMode(await getSortMode(this.appContext()));
    } catch (err) {
      this.sortMode = SORT_MODE_ISSUER;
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
      const dirUri: string = await getBackupDirUri(this.appContext());
      this.backupDirText = dirUri.length > 0 ? backupDirLabel(dirUri) : '下载/AuthyH（首次备份时自动创建）';
    } catch (err) {
      this.backupDirText = '下载/AuthyH（首次备份时自动创建）';
    }
    try {
      const count: number = (await loadAllAccounts()).length;
      this.diagText = '设备：' + deviceInfo.productModel + ' · ' + deviceInfo.osFullName
        + ' · API ' + deviceInfo.sdkApiVersion + '\n账号：' + count
        + ' 个 · 应用版本 0.5.3（com.linksc.authyh）';
    } catch (err) {
      this.diagText = '设备信息读取失败：' + (err as Error).message;
    }
  }

  // 排序方式：归一化后落盘；首页下次 onPageShow 会重新读取。
  private async chooseSortMode(mode: string): Promise<void> {
    const normalized: string = normalizeSortMode(mode);
    this.sortMode = normalized;
    try {
      await setSortMode(this.appContext(), normalized);
      this.statusText = '排序已改为' + sortModeLabel(normalized);
    } catch (err) {
      this.statusText = '保存排序设置失败：' + (err as Error).message;
    }
  }

  private sortOptions(): Array<SelectOption> {
    const options: Array<SelectOption> = [];
    options.push({ value: '按应用分组' });
    options.push({ value: '按名称' });
    options.push({ value: '自定义顺序' });
    return options;
  }

  private sortIndex(): number {
    if (this.sortMode === SORT_MODE_NAME) {
      return 1;
    }
    if (this.sortMode === SORT_MODE_CUSTOM) {
      return 2;
    }
    return 0;
  }

  private sortModeAt(index: number): string {
    if (index === 1) {
      return SORT_MODE_NAME;
    }
    if (index === 2) {
      return SORT_MODE_CUSTOM;
    }
    return SORT_MODE_ISSUER;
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
    AlertDialog.show({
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
  private async persistScreenshot(enabled: boolean): Promise<void> {
    try {
      await setScreenshotBlocked(this.appContext(), enabled);
      this.screenshotBlocked = enabled;
      this.statusText = enabled ? '已开启禁止截屏（返回首页生效）' : '已关闭禁止截屏';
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
        const ok: boolean = await authenticate('开启 AuthyH 应用锁');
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
    return getContext(this) as common.UIAbilityContext;
  }

  // 用 RFC 6238 官方向量自检 HMAC/TOTP 链路（当前未在 UI 暴露，保留给调试）。
  private async runSelfTest(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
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
      this.busy = false;
    }
  }

  /* #endregion */

  /* #region 备份与恢复 */
  // 打开“设置备份密码”弹窗；真正导出在 doExport。
  private startExport(): void {
    if (this.busy) {
      return;
    }
    this.passwordInput = '';
    this.passwordError = '';
    this.passwordMode = 'export';
    this.showPassword = true;
    this.statusText = '';
  }

  // 导出流程：读取账号 → 加密 → 写入默认目录（Download 下应用目录）。
  // 默认目录不可用时回退系统“另存为”选择器，保证备份能完成。
  private async doExport(): Promise<void> {
    if (this.passwordInput.length < backupMinPasswordLength()) {
      this.passwordError = '备份密码至少 ' + backupMinPasswordLength() + ' 位';
      return;
    }
    this.passwordError = '';
    this.busy = true;
    this.showPassword = false;
    this.statusText = '正在加密备份…';
    try {
      const accounts: StoredAccount[] = await loadAllAccounts();
      const data: Uint8Array = await encryptBackup(this.passwordInput, accounts);
      let savedPath: string = '';
      try {
        // 自动选择默认目录「下载/AuthyH」；目录只在第一次导出时创建
        const result = await saveBackupToDefaultDir(this.appContext(), data);
        this.backupDirText = backupDirLabel(result.dirUri);
        savedPath = result.displayPath;
      } catch (dirErr) {
        // 默认目录不可用时退回系统文件选择器，避免备份流程完全失败
        hilog.error(0x0000, 'authyh', 'default backup dir failed: %{public}s', (dirErr as Error).message);
        await saveBackupFile(this.appContext(), data);
        savedPath = '你选择的位置';
      }
      await setLastBackupAt(this.appContext(), Date.now());
      this.lastBackupText = this.formatTime(Date.now());
      this.statusText = '备份已保存到 ' + savedPath + '。请把文件另存到电脑或网盘。';
      promptAction.showToast({ message: '备份已导出' });
    } catch (err) {
      const message: string = (err as Error).message;
      if (message.indexOf('取消') >= 0 || message.indexOf('取消保存') >= 0) {
        this.statusText = '已取消备份';
      } else {
        this.statusText = '备份失败，请重试';
      }
    } finally {
      this.busy = false;
      this.passwordInput = '';
    }
  }

  // 选择备份文件；文件读取成功后进入密码弹窗。
  private async startImport(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.statusText = '';
    this.passwordError = '';
    try {
      const bytes: Uint8Array = await pickBackupFile(this.appContext());
      this.pendingBackup = bytes;
      this.passwordInput = '';
      this.passwordMode = 'import';
      this.showPassword = true;
    } catch (err) {
      const message: string = (err as Error).message;
      if (message.indexOf('未选择') < 0) {
        this.statusText = '无法读取备份文件，请重试。';
      }
    } finally {
      this.busy = false;
    }
  }

  // 解密备份；密码错误或文件损坏时留在弹窗让用户重试。
  private async doImport(): Promise<void> {
    if (this.pendingBackup === null) {
      return;
    }
    const bytes: Uint8Array = this.pendingBackup;
    this.busy = true;
    this.showPassword = false;
    this.passwordError = '';
    this.statusText = '正在解密备份…';
    try {
      const restored: StoredAccount[] = await decryptBackup(this.passwordInput, bytes);
      if (restored.length === 0) {
        this.statusText = '备份中没有账号';
        this.pendingBackup = null;
        return;
      }
      this.pendingRestored = restored;
      this.showRestoreConfirm(restored.length);
    } catch (err) {
      this.statusText = '恢复失败，请重试';
      this.passwordError = '密码错误或文件已损坏，请重试';
      this.showPassword = true;
    } finally {
      this.busy = false;
      this.passwordInput = '';
    }
  }

  // 恢复前确认：说明会跳过已存在账号，避免重复恢复产生重复条目。
  private showRestoreConfirm(count: number): void {
    AlertDialog.show({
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

  // 清除所有账号：高风险操作，必须二次确认。
  private confirmDeleteAll(): void {
    AlertDialog.show({
      title: '清除所有账号',
      message: '将删除本机全部验证码账号，此操作不可撤销。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.deleteAll();
        }
      }
    });
  }

  // 调用存储层删除全部账号；不影响已导出的备份文件。
  private async deleteAll(): Promise<void> {
    this.busy = true;
    try {
      const removed: number = await deleteAllAccounts();
      this.statusText = '已删除 ' + removed + ' 个账号';
      promptAction.showToast({ message: '已删除 ' + removed + ' 个账号' });
    } catch (err) {
      this.statusText = '删除失败，请重试';
    } finally {
      this.busy = false;
    }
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
    this.busy = true;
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
      promptAction.showToast({ message: '已恢复 ' + imported + ' 个账号' + suffix });
    } catch (err) {
      this.statusText = '恢复失败：' + (err as Error).message;
    } finally {
      this.busy = false;
      this.pendingRestored = [];
      this.pendingBackup = null;
    }
  }

  /* #endregion */

  /* #region UI 构建器 */
  // 分组标题（账号备份 / 安全 / 排序 / 其他 / 关于）。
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

  // 备份账号行：busy 时显示“处理中…”，直接读取 this.busy 保证状态可刷新。
  @Builder
  backupActionRow() {
    Row() {
      Text(this.busy ? '处理中…' : '备份账号')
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
      this.startExport();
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

  // 默认备份目录：带文件夹图标；未导出前显示“首次备份时自动创建”。
  @Builder
  backupDirRow() {
    Row({ space: 10 }) {
      SymbolGlyph($r('sys.symbol.folder_fill'))
        .fontSize(20)
        .fontColor([$r('app.color.accent')])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      Column({ space: 2 }) {
        Text('备份目录')
          .fontSize(15)
          .fontColor($r('app.color.text_primary'))
        Text(this.backupDirText)
          .fontSize(12)
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
  }

  // 排序方式：原生 Select，三个选项与 settings.ets 的 normalizeSortMode 对应。
  @Builder
  sortRow() {
    Row() {
      Text('排序方式')
        .fontSize(15)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
      Select(this.sortOptions())
        .selected(this.sortIndex())
        .value(sortModeLabel(this.sortMode))
        .font({ size: 13 })
        .fontColor($r('app.color.text_secondary'))
        .selectedOptionFont({ size: 13 })
        .optionFont({ size: 13 })
        .onSelect((index: number, value: string) => {
          this.chooseSortMode(this.sortModeAt(index));
        })
    }
    .width('100%')
    .height(58)
    .padding({ left: 16, right: 12 })
  }

  /* #endregion */

  /* #region build */
  build() {
    Stack() {
      // 正常设置内容：顶部返回栏 + 可滚动分组
      Column() {
        Row({ space: 4 }) {
          Row() {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(22)
              .fontColor([$r('app.color.text_primary')])
              .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          }
          .width(44)
          .height(44)
          .borderRadius(22)
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            router.back();
          })
          .accessibilityText('返回')
          Text('设置')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Blank()
        }
        .width('100%')
        .height(56)
        .padding({ left: 12, right: 20 })

        Scroll() {
          Column() {
            // 账号备份：导出、恢复、默认目录、上次备份时间
            this.sectionLabel('账号备份')
            Column() {
              this.backupActionRow()
              Divider().color($r('app.color.page_bg')).strokeWidth(0.5).margin({ left: 16, right: 16 })
              this.actionRow('从备份恢复', false, () => {
                this.startImport();
              })
              Divider().color($r('app.color.page_bg')).strokeWidth(0.5).margin({ left: 16, right: 16 })
              this.backupDirRow()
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
            this.sectionLabel('安全')
            Column() {
              this.screenshotRow()
              Divider().color($r('app.color.page_bg')).strokeWidth(0.5).margin({ left: 16, right: 16 })
              this.appLockRow()
            }
            .width('100%')
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)

            // 排序：默认按应用分组；也可以按名称或保留自定义顺序
            this.sectionLabel('排序')
            Column() {
              this.sortRow()
            }
            .width('100%')
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)

            // 其他：高风险操作单独分组
            this.sectionLabel('其他')
            Column() {
              this.actionRow('清除所有账号', true, () => {
                this.confirmDeleteAll();
              })
            }
            .width('100%')
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)

            // 关于：版本与运行信息
            this.sectionLabel('关于')
            Column() {
              this.staticRow('版本', '0.5.3')
              this.staticRow('技术栈', 'ArkTS · HarmonyOS')
              this.staticRow('数据存储', '仅保存在本机')
              this.staticRow('网络', '不联网')
            }
            .width('100%')
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)

            Blank()
              .height(40)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 20, right: 20, bottom: 20 })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')

      // 密码弹窗：半透明遮罩 + 输入框；取消时清理 pending 数据
      if (this.showPassword) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#66000000')
        Column({ space: 12 }) {
          Text(this.passwordMode === 'export' ? '设置备份密码' : '输入备份密码')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
          Text('备份文件会用这个密码加密，至少 ' + backupMinPasswordLength() + ' 位。忘记密码将无法恢复备份。')
            .fontSize(12)
            .fontColor($r('app.color.text_tertiary'))
            .textAlign(TextAlign.Center)
          TextInput({ placeholder: '备份密码', text: this.passwordInput })
            .type(InputType.Password)
            .height(44)
            .fontSize(15)
            .backgroundColor($r('app.color.input_bg'))
            .fontColor($r('app.color.text_primary'))
            .onChange((value: string) => {
              this.passwordInput = value;
              this.passwordError = '';
            })
          if (this.passwordError.length > 0) {
            Text(this.passwordError)
              .fontSize(12)
              .fontColor($r('app.color.danger'))
          }
          Row({ space: 12 }) {
            Button('取消')
              .layoutWeight(1)
              .height(42)
              .backgroundColor($r('app.color.chip_bg'))
              .fontColor($r('app.color.text_primary'))
              .onClick(() => {
                this.showPassword = false;
                this.passwordInput = '';
                this.passwordError = '';
                this.pendingBackup = null;
                this.pendingRestored = [];
              })
            Button('确定')
              .layoutWeight(1)
              .height(42)
              .onClick(() => {
                if (this.passwordMode === 'export') {
                  this.doExport();
                } else {
                  this.doImport();
                }
              })
          }
          .width('100%')
        }
        .width('86%')
        .padding(20)
        .backgroundColor($r('app.color.card_bg'))
        .borderRadius(18)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_bg'))
    .padding({ top: this.safeTop, bottom: this.safeBottom })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
  /* #endregion */
}
