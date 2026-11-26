import { router, promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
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
import { authenticate, isUserAuthAvailable } from '../lib/applock';
import {
  isAppLockEnabled,
  setAppLockEnabled,
  setLastBackupAt,
  getLastBackupAt,
  getSortMode,
  setSortMode
} from '../lib/settings';
import { isAutoTimeEnabled } from '../lib/timecheck';
import { setWindowPrivacy } from '../lib/privacy';

@Entry
@Component
struct Settings {
  @State busy: boolean = false;
  @State statusText: string = '';
  @State showPassword: boolean = false;
  @State passwordInput: string = '';
  @State passwordMode: string = '';
  @State appLockEnabled: boolean = false;
  @State sortMode: string = 'created';
  @State lastBackupText: string = '尚未备份';
  @State autoTimeOn: boolean = true;
  @State passwordError: string = '';
  @State diagText: string = '正在读取设备信息…';
  private pendingBackup: Uint8Array | null = null;
  private pendingRestored: StoredAccount[] = [];

  aboutToAppear(): void {
    this.loadSettings();
  }

  onPageShow(): void {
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

  private async loadSettings(): Promise<void> {
    this.autoTimeOn = isAutoTimeEnabled();
    try {
      this.appLockEnabled = await isAppLockEnabled(this.appContext());
    } catch (err) {
      this.appLockEnabled = false;
    }
    try {
      this.sortMode = await getSortMode(this.appContext());
    } catch (err) {
      this.sortMode = 'created';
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
        + ' 个 · 应用版本 0.4.3（com.linksc.authyh）';
    } catch (err) {
      this.diagText = '设备信息读取失败：' + (err as Error).message;
    }
  }

  private async chooseSortMode(mode: string): Promise<void> {
    this.sortMode = mode;
    try {
      await setSortMode(this.appContext(), mode);
      this.statusText = mode === 'name' ? '排序已改为按名称' : '排序已改为自定义顺序（编辑账号里可置顶/上移/下移）';
    } catch (err) {
      this.statusText = '保存排序设置失败：' + (err as Error).message;
    }
  }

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
      const uri: string = await saveBackupFile(this.appContext(), data);
      await setLastBackupAt(this.appContext(), Date.now());
      this.lastBackupText = this.formatTime(Date.now());
      this.statusText = '备份已保存。请把文件另存到电脑或网盘。';
      promptAction.showToast({ message: '备份已导出' });
    } catch (err) {
      this.statusText = '备份失败，请重试';
    } finally {
      this.busy = false;
      this.passwordInput = '';
    }
  }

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

  @Builder
  sectionLabel(label: string) {
    Text(label)
      .fontSize(12)
      .fontColor($r('app.color.text_tertiary'))
      .width('100%')
      .textAlign(TextAlign.Start)
      .margin({ left: 6, top: 22, bottom: 8 })
  }

  @Builder
  actionRow(title: string, danger: boolean, action: () => void) {
    Row() {
      Text(title)
        .fontSize(15)
        .fontColor(danger ? $r('app.color.danger') : $r('app.color.text_primary'))
        .layoutWeight(1)
      Text('›')
        .fontSize(18)
        .fontColor($r('app.color.text_quaternary'))
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 16 })
    .onClick(action)
  }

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
    }
    .width('100%')
    .height(50)
    .padding({ left: 16, right: 16 })
  }

  build() {
    Stack() {
      Column() {
        Row() {
          Text('‹')
            .fontSize(30)
            .fontColor($r('app.color.text_primary'))
            .width(40)
            .textAlign(TextAlign.Start)
            .onClick(() => {
              router.back();
            })
          Text('设置')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Blank()
        }
        .width('100%')
        .height(64)
        .padding({ left: 16, right: 20 })

        Scroll() {
          Column() {
            this.sectionLabel('账号备份')
            Column() {
              this.actionRow(this.busy ? '处理中…' : '备份账号', false, () => {
                this.startExport();
              })
              this.actionRow('从备份恢复', false, () => {
                this.startImport();
              })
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

            this.sectionLabel('安全')
            Column() {
              Row() {
                Text('应用锁')
                  .fontSize(15)
                  .fontColor($r('app.color.text_primary'))
                  .layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.appLockEnabled })
                  .onChange((isOn: boolean) => {
                    this.toggleAppLock(isOn);
                  })
              }
              .width('100%')
              .height(56)
              .padding({ left: 16, right: 16 })
            }
            .width('100%')
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)

            this.sectionLabel('其他')
            Column() {
              this.actionRow('清除所有账号', true, () => {
                this.confirmDeleteAll();
              })
            }
            .width('100%')
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)

            this.sectionLabel('关于')
            Column() {
              this.staticRow('版本', '0.5.2')
              this.staticRow('技术栈', 'ArkTS · HarmonyOS')
              this.staticRow('数据存储', '仅保存在本机')
              this.staticRow('网络', '不联网')
            }
            .width('100%')
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)

            Blank()
              .height(90)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 20, right: 20, bottom: 20 })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }
      .width('100%')
      .height('100%')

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
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
