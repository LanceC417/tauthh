import { router, promptAction } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import {
  AccountRecord,
  ParsedOtpAuth,
  StoredAccount,
  base32Encode,
  buildOtpAuthUri
} from '../lib/totp';
import { loadAllAccounts, updateAccount, deleteAccount } from '../lib/storage';
import { moveAccountToTop, moveAccountUp, moveAccountDown } from '../lib/reorder';
import { setWindowPrivacy } from '../lib/privacy';

@Entry
@Component
struct EditAccount {
  @State issuer: string = '';
  @State account: string = '';
  @State infoText: string = '';
  @State errorText: string = '';
  @State loaded: boolean = false;
  @State busy: boolean = false;
  @State @Watch('onQrVisibilityChange') showQr: boolean = false;
  @State exportUri: string = '';
  private editingId: string = '';
  private secret: Uint8Array = new Uint8Array(0);
  private algorithm: string = 'SHA1';
  private digits: number = 6;
  private period: number = 30;
  private type: string = 'totp';
  private counter: number = 0;
  private sortOrder: number = 0;
  private iconKey: string = '';
  private createdAt: number = 0;

  aboutToAppear(): void {
    this.load();
  }

  onPageShow(): void {
    setWindowPrivacy(getContext(this), this.showQr);
  }

  // 二维码含密钥：显示期间整页防截屏，收起即恢复（隐私模式是窗口级开关，无法只遮局部）
  onQrVisibilityChange(): void {
    setWindowPrivacy(getContext(this), this.showQr);
  }

  private async load(): Promise<void> {
    const storedId: string | undefined = AppStorage.get<string>('authyh_editing_id');
    this.editingId = storedId !== undefined ? storedId : '';
    if (this.editingId.length === 0) {
      this.errorText = '未找到要编辑的账号';
      this.loaded = true;
      return;
    }
    try {
      const accounts: StoredAccount[] = await loadAllAccounts();
      let found: boolean = false;
      for (let i = 0; i < accounts.length; i++) {
        if (accounts[i].record.id === this.editingId) {
          const record: AccountRecord = accounts[i].record;
          this.secret = accounts[i].secret;
          this.issuer = record.issuer;
          this.account = record.account;
          this.algorithm = record.algorithm;
          this.digits = record.digits;
          this.period = record.period;
          this.type = record.type;
          this.counter = record.counter;
          this.sortOrder = record.sortOrder;
          this.iconKey = record.iconKey;
          this.createdAt = record.createdAt;
          this.infoText = record.algorithm + ' · ' + record.digits + ' 位 · ' + record.period + ' 秒 · ' + record.type.toUpperCase();
          found = true;
          break;
        }
      }
      if (!found) {
        this.errorText = '账号不存在或已删除';
      }
    } catch (err) {
      this.errorText = (err as Error).message;
    }
    this.loaded = true;
  }

  private async save(): Promise<void> {
    if (this.editingId.length === 0 || this.busy) {
      return;
    }
    const issuer: string = this.issuer.trim();
    const account: string = this.account.trim();
    if (issuer.length === 0 && account.length === 0) {
      this.errorText = '站点名称和账号不能都为空';
      return;
    }
    this.busy = true;
    this.errorText = '';
    try {
      const record: AccountRecord = {
        id: this.editingId,
        issuer: issuer,
        account: account,
        algorithm: this.algorithm,
        digits: this.digits,
        period: this.period,
        type: this.type,
        counter: this.counter,
        sortOrder: this.sortOrder,
        iconKey: this.iconKey,
        createdAt: this.createdAt
      };
      await updateAccount(record);
      promptAction.showToast({ message: '已保存' });
      router.back();
    } catch (err) {
      this.errorText = '保存失败，请重试';
    } finally {
      this.busy = false;
    }
  }

  private buildExportUri(): string {
    const parsed: ParsedOtpAuth = {
      type: this.type,
      issuer: this.issuer.trim(),
      account: this.account.trim(),
      secretBase32: base32Encode(this.secret),
      secret: this.secret,
      algorithm: this.algorithm,
      digits: this.digits,
      period: this.period,
      counter: this.counter
    };
    return buildOtpAuthUri(parsed);
  }

  private async copyExportUri(): Promise<void> {
    try {
      const uri: string = this.buildExportUri();
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, uri);
      const property: pasteboard.PasteDataProperty = data.getProperty();
      property.shareOption = pasteboard.ShareOption.LOCALDEVICE;
      data.setProperty(property);
      await pasteboard.getSystemPasteboard().setData(data);
      promptAction.showToast({ message: '已复制 otpauth 链接（含密钥，谨慎分享）' });
    } catch (err) {
      promptAction.showToast({ message: '复制失败' });
    }
  }

  private toggleQr(): void {
    this.exportUri = this.buildExportUri();
    this.showQr = !this.showQr;
  }

  private async doMove(action: string): Promise<void> {
    if (this.editingId.length === 0 || this.busy) {
      return;
    }
    this.busy = true;
    try {
      if (action === 'top') {
        await moveAccountToTop(this.editingId);
      } else if (action === 'up') {
        await moveAccountUp(this.editingId);
      } else {
        await moveAccountDown(this.editingId);
      }
      // 重新读取，避免之后"保存"把旧 sortOrder 写回去覆盖刚调整的顺序
      await this.load();
      promptAction.showToast({ message: '顺序已调整（列表需为「自定义顺序」排序）' });
    } catch (err) {
      this.errorText = '调整顺序失败：' + (err as Error).message;
    } finally {
      this.busy = false;
    }
  }

  private confirmDelete(): void {
    if (this.editingId.length === 0) {
      return;
    }
    const id: string = this.editingId;
    AlertDialog.show({
      title: '删除账号',
      message: '确认删除该账号？删除后需重新扫码或从备份恢复。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: $r('app.color.danger'),
        action: () => {
          this.remove(id);
        }
      }
    });
  }

  private async remove(id: string): Promise<void> {
    try {
      await deleteAccount(id);
      promptAction.showToast({ message: '已删除' });
      router.back();
    } catch (err) {
      this.errorText = '删除失败，请重试';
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

  build() {
    Column() {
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
        Text('编辑账号')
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

      if (this.loaded && this.errorText.length > 0) {
        Column({ space: 12 }) {
          Text(this.errorText)
            .fontSize(14)
            .fontColor($r('app.color.danger'))
          Button('返回')
            .onClick(() => {
              router.back();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Scroll() {
          Column({ space: 12 }) {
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

            Button(this.busy ? '保存中…' : '保存')
              .width('100%')
              .height(52)
              .borderRadius(14)
              .backgroundColor($r('app.color.accent'))
              .fontColor(Color.White)
              .fontSize(16)
              .enabled(!this.busy)
              .onClick(() => {
                this.save();
              })

            Column({ space: 12 }) {
              Row() {
                Column({ space: 2 }) {
                  Text('导出二维码')
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.text_primary'))
                  Text('otpauth 链接，可导入其他验证器')
                    .fontSize(12)
                    .fontColor($r('app.color.text_tertiary'))
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button(this.showQr ? '收起' : '显示')
                  .height(34)
                  .fontSize(13)
                  .fontColor($r('app.color.text_primary'))
                  .backgroundColor($r('app.color.chip_bg'))
                  .onClick(() => {
                    this.toggleQr();
                  })
              }
              .width('100%')

              if (this.showQr) {
                QRCode(this.exportUri)
                  .width(200)
                  .height(200)
                Text('二维码包含密钥，显示期间已禁止截屏')
                  .fontSize(12)
                  .fontColor($r('app.color.text_tertiary'))
                Button('复制 otpauth 链接')
                  .width('100%')
                  .height(40)
                  .fontSize(14)
                  .fontColor($r('app.color.text_primary'))
                  .backgroundColor($r('app.color.chip_bg'))
                  .onClick(() => {
                    this.copyExportUri();
                  })
              }
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)

            Text('删除账号')
              .fontSize(14)
              .fontColor($r('app.color.danger'))
              .width('100%')
              .textAlign(TextAlign.Center)
              .margin({ top: 10, bottom: 90 })
              .onClick(() => {
                this.confirmDelete();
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
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_bg'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
