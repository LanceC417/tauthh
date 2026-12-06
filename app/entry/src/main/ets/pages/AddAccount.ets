// 添加账号页
//
// 两种入口：
// 1. 扫码：申请相机权限 → 系统扫一扫 → 解析 otpauth://；
// 2. 手动：输入站点/账号/Base32 密钥。
//
// 安全：手动密钥属于敏感内容，页面显示时跟随“禁止截屏”设置；
// 页面隐藏时用 pageVisible 丢弃延迟的隐私回调，避免覆盖其他页面。

/* #region 导入 */
import { router, promptAction } from '@kit.ArkUI';
import { abilityAccessCtrl, common } from '@kit.AbilityKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import {
  AccountRecord,
  OtpConfig,
  ParsedOtpAuth,
  StoredAccount,
  base32Decode,
  generateAccountId,
  parseOtpAuthUri,
  validateOtpConfig
} from '../lib/totp';
import { addAccount, loadAllAccounts } from '../lib/storage';
import { setWindowPrivacy } from '../lib/privacy';
import { isScreenshotBlocked } from '../lib/settings';
/* #endregion */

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
  private pageVisible: boolean = false;

  onPageShow(): void {
    this.pageVisible = true;
    this.applyPrivacySetting();
  }

  onPageHide(): void {
    this.pageVisible = false;
  }

  // 手动输入密钥属于敏感内容：跟随「禁止截屏」设置
  private async applyPrivacySetting(): Promise<void> {
    const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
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

  // 简单去重：issuer + account 完全相同视为已存在；读取失败时按“不存在”继续。
  private async existsAccount(issuer: string, account: string): Promise<boolean> {
    try {
      const accounts: StoredAccount[] = await loadAllAccounts();
      for (let i = 0; i < accounts.length; i++) {
        if (accounts[i].record.issuer === issuer && accounts[i].record.account === account) {
          return true;
        }
      }
    } catch (err) {
      return false;
    }
    return false;
  }

  // 处理扫码结果：只接受 otpauth:// + TOTP；解析成功后写入 Asset Store。
  private async handleScanValue(value: string): Promise<void> {
    const text: string = value.trim();
    if (text.indexOf('otpauth://') !== 0) {
      this.errorText = '无法识别的二维码，请扫描网站两步验证设置里的二维码';
      return;
    }
    const parsed: ParsedOtpAuth = parseOtpAuthUri(text);
    if (parsed.type !== 'totp') {
      this.errorText = '暂不支持 HOTP 类型验证码';
      return;
    }
    if (await this.existsAccount(parsed.issuer, parsed.account)) {
      this.errorText = '该账号已存在';
      return;
    }
    const record: AccountRecord = this.buildRecord(parsed.issuer, parsed.account);
    const stored: StoredAccount = {
      record: record,
      secret: parsed.secret
    };
    await addAccount(stored);
    const name: string = parsed.issuer.length > 0 ? parsed.issuer : parsed.account;
    promptAction.showToast({ message: '已添加 ' + name });
    router.back();
  }

  // 扫码入口：运行时申请相机权限，再调用系统扫一扫；用户取消不报错。
  private async scan(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const atManager = abilityAccessCtrl.createAtManager();
      const permResult = await atManager.requestPermissionsFromUser(context, ['ohos.permission.CAMERA']);
      if (permResult.authResults.length === 0 || permResult.authResults[0] !== 0) {
        this.errorText = '未授予相机权限，无法扫码';
        return;
      }
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.ALL]
      };
      const scanResult: scanBarcode.ScanResult = await scanBarcode.startScanForResult(context, options);
      await this.handleScanValue(scanResult.originalValue);
    } catch (err) {
      const message: string = (err as Error).message;
      if (message.indexOf('cancel') < 0) {
        this.errorText = '扫码失败，请重试';
      }
    } finally {
      this.busy = false;
    }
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
        this.errorText = '请填写站点名称或账号';
        return;
      }
      if (this.secretText.trim().length === 0) {
        this.errorText = '请填写密钥（Base32）';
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
      if (await this.existsAccount(issuer, account)) {
        this.errorText = '该账号已存在';
        return;
      }
      const record: AccountRecord = this.buildRecord(issuer, account);
      const stored: StoredAccount = {
        record: record,
        secret: secret
      };
      await addAccount(stored);
      promptAction.showToast({ message: '已添加' });
      router.back();
    } catch (err) {
      this.errorText = '保存失败，请检查密钥是否正确';
    } finally {
      this.busy = false;
    }
  }

  /* #endregion */

  /* #region UI 构建器 */
  // 顶部栏：左侧关闭、居中标题、右侧占位，保证标题视觉居中。
  @Builder
  header(title: string) {
    Row() {
      Row() {
        Image($r('app.media.ic_close'))
          .width(22)
          .height(22)
          .fillColor($r('app.color.text_primary'))
      }
      .width(44)
      .height(44)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        router.back();
      })
      Text(title)
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
        .textAlign(TextAlign.Center)
      Column()
        .width(44)
        .height(44)
    }
    .width('100%')
    .height(64)
    .padding({ left: 10, right: 10 })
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
    Column() {
      Text('扫描网站开启两步验证时显示的二维码')
        .fontSize(15)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .padding({ left: 22, right: 22, top: 8 })

      Blank()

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

      Text('将二维码放入取景框内即可自动识别')
        .fontSize(12)
        .fontColor($r('app.color.text_tertiary'))
        .margin({ top: 14 })

      Blank()

      if (this.errorText.length > 0) {
        Text(this.errorText)
          .fontSize(13)
          .fontColor($r('app.color.danger'))
          .width('100%')
          .textAlign(TextAlign.Center)
          .margin({ bottom: 10 })
      }

      Button(this.busy ? '正在打开相机…' : '扫描二维码')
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

      Text('没有二维码？手动输入密钥')
        .fontSize(14)
        .fontColor($r('app.color.accent'))
        .margin({ top: 16, bottom: 20 })
        .onClick(() => {
          this.errorText = '';
          this.mode = 'manual';
        })
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 20, right: 20 })
  }

  // 手动模式内容：站点、账号、Base32 密钥三个输入框。
  @Builder
  manualContent() {
    Scroll() {
      Column({ space: 14 }) {
        Column({ space: 14 }) {
          Column({ space: 6 }) {
            this.fieldLabel('站点名称')
            TextInput({ placeholder: '例如 GitHub', text: this.issuer })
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
            this.fieldLabel('账号')
            TextInput({ placeholder: '例如 you@example.com', text: this.account })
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
            this.fieldLabel('密钥')
            TextInput({ placeholder: '网站给出的那串字母和数字', text: this.secretText })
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

        Button(this.busy ? '保存中…' : '保存账号')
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

        Text('返回扫码')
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
    Column() {
      // 顶部标题 + 当前模式内容（扫码 / 手动）
      this.header('添加账号')

      if (this.mode === 'scan') {
        this.scanContent()
      } else {
        this.manualContent()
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
