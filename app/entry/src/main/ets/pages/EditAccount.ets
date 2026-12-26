// 编辑账号页
//
// 职责：
// 1. 读取账号元数据（种子单独保存在 secret 字段，不参与普通编辑）；
// 2. 修改站点/账号并写回 Asset Store；
// 3. 导出 otpauth 链接/二维码（二维码含密钥，显示期间强制防截屏）；
// 4. 删除账号（二次确认）。

/* #region 导入 */
import { t } from '../lib/localeText';
import { TextModifier, LengthMetrics } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { copySensitiveText } from '../lib/secureClipboard';
import {
  AccountRecord,
  ParsedOtpAuth,
  StoredAccount,
  base32Encode,
  buildOtpAuthUri,
  findNameConflict
} from '../lib/totp';
import { loadAllAccounts, updateAccount, deleteAccount } from '../lib/storage';
import { setWindowPrivacy } from '../lib/privacy';
import { dialogWidth, dialogMaterial, showPopupAlert, showPopupToast, titleBarMaterial } from '../lib/popupMaterial';
import {
  BrandBadge,
  BrandOption,
  brandBadgeByKey,
  brandBadgeFor,
  brandOptionByKey,
  brandOptions
} from '../lib/brandIcons';
import { issuerColor, issuerInitial } from '../lib/icons';
import { AppLockGate } from '../lib/appLockGate';
import { AppLockCover } from '../components/AppLockCover';
/* #endregion */

// 本地路由栈里的目标页名称：内容由 destinationBuilder 构建，不依赖系统路由表。
const DESTINATION_NAME: string = 'EditAccountContent';

interface IconChoice {
  key: string;
  name: string;
  icon: Resource;
  color: Resource;
  tint: boolean;
  search: string;
}

function loadIconChoices(): IconChoice[] {
  const options: BrandOption[] = brandOptions();
  const choices: IconChoice[] = [];
  for (let i = 0; i < options.length; i++) {
    const option: BrandOption = options[i];
    const choice: IconChoice = {
      key: option.key,
      name: t(option.name),
      icon: option.icon,
      color: option.color,
      tint: option.tint,
      search: (option.key + ' ' + option.name + ' ' + t(option.name) + ' ' + option.tokens.join(' ')).toLowerCase()
    };
    choices.push(choice);
  }
  return choices;
}

@Component
struct BrandBadgePreview {
  @Prop issuer: string = '';
  @Prop account: string = '';
  @Prop iconKey: string = '';
  @Prop diameter: number = 36;
  @Prop glyph: number = 22;

  private currentBadge(): BrandBadge | null {
    if (this.iconKey.length > 0) {
      const picked: BrandBadge | null = brandBadgeByKey(this.iconKey);
      if (picked !== null) {
        return picked;
      }
    }
    return brandBadgeFor(this.issuer, this.account);
  }

  private hasBadge(): boolean {
    return this.currentBadge() !== null;
  }

  private iconRes(): Resource {
    const badge: BrandBadge | null = this.currentBadge();
    return badge !== null ? badge.icon : $r('app.media.ic_brand_x');
  }

  private iconColor(): ResourceColor {
    const badge: BrandBadge | null = this.currentBadge();
    return badge !== null ? badge.color : $r('app.color.text_secondary');
  }

  private iconTint(): boolean {
    const badge: BrandBadge | null = this.currentBadge();
    return badge === null ? true : badge.tint;
  }

  build() {
    if (this.hasBadge()) {
      Row() {
        if (this.iconTint()) {
          Image(this.iconRes())
            .width(this.glyph)
            .height(this.glyph)
            .fillColor(this.iconColor())
        } else {
          Image(this.iconRes())
            .width(this.glyph)
            .height(this.glyph)
        }
      }
      .width(this.diameter)
      .height(this.diameter)
      .borderRadius(this.diameter / 2)
      .backgroundColor($r('app.color.modal_glass_tint'))
      .justifyContent(FlexAlign.Center)
    } else {
      Text(issuerInitial(this.issuer))
        .width(this.diameter)
        .height(this.diameter)
        .borderRadius(this.diameter / 2)
        .backgroundColor($r('app.color.modal_glass_tint'))
        .fontColor(issuerColor(this.issuer))
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .textAlign(TextAlign.Center)
    }
  }
}

@CustomDialog
struct IconPickerDialog {
  controller: CustomDialogController
  @Link selectedKey: string
  @Link issuer: string
  @Link account: string
  @State query: string = ''
  @State draftKey: string = ''
  choices: IconChoice[] = []

  aboutToAppear(): void {
    this.query = '';
    this.draftKey = this.selectedKey;
  }

  private filteredChoices(): IconChoice[] {
    const q: string = this.query.trim().toLowerCase();
    if (q.length === 0) {
      return this.choices;
    }
    const result: IconChoice[] = [];
    for (let i = 0; i < this.choices.length; i++) {
      if (this.choices[i].search.indexOf(q) >= 0) {
        result.push(this.choices[i]);
      }
    }
    return result;
  }

  private choose(key: string): void {
    this.draftKey = key;
  }

  private confirm(): void {
    this.selectedKey = this.draftKey;
    this.controller.close();
  }

  build() {
    Column({ space: 12 }) {
      Text(t('选择图标'))
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      Text(t('手动选择后会固定显示，修改站点名称也不会改变。'))
        .fontSize(12)
        .fontColor($r('app.color.text_tertiary'))
        .textAlign(TextAlign.Center)
      TextInput({ placeholder: t('搜索品牌，如 X、Forgejo'), text: this.query })
        .height(40)
        .fontSize(14)
        .backgroundColor($r('app.color.modal_glass_tint'))
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_quaternary'))
        .borderRadius(10)
        .onChange((value: string) => {
          this.query = value;
        })
      Row({ space: 10 }) {
        BrandBadgePreview({
          issuer: this.issuer,
          account: this.account,
          iconKey: '',
          diameter: 30,
          glyph: 18
        })
        Text(t('自动识别（按站点名称匹配）'))
          .fontSize(14)
          .fontColor($r('app.color.text_primary'))
          .layoutWeight(1)
        if (this.draftKey.length === 0) {
          Text(t('已选'))
            .fontSize(12)
            .fontColor($r('app.color.accent'))
        } else if (this.selectedKey.length === 0) {
          Text(t('当前'))
            .fontSize(12)
            .fontColor($r('app.color.text_tertiary'))
        }
      }
      .width('100%')
      .padding(10)
      .borderRadius(10)
      .backgroundColor(this.draftKey.length === 0
        ? $r('app.color.chip_bg')
        : $r('app.color.modal_glass_tint'))
      .border({
        width: 1.5,
        color: this.draftKey.length === 0 ? $r('app.color.accent') : $r('app.color.glass_border')
      })
      .onClick(() => {
        this.choose('');
      })
      Grid() {
        ForEach(this.filteredChoices(), (item: IconChoice) => {
          GridItem() {
            Column({ space: 4 }) {
              Row() {
                if (item.tint) {
                  Image(item.icon)
                    .width(22)
                    .height(22)
                    .fillColor(item.color)
                } else {
                  Image(item.icon)
                    .width(22)
                    .height(22)
                }
              }
              .width(36)
              .height(36)
              .borderRadius(18)
              .backgroundColor($r('app.color.modal_glass_tint'))
              .justifyContent(FlexAlign.Center)
              Text(item.name)
                .fontSize(11)
                .fontColor($r('app.color.text_secondary'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .padding({ top: 6, bottom: 6 })
            .borderRadius(10)
            .backgroundColor(item.key === this.draftKey
              ? $r('app.color.chip_bg')
              : $r('app.color.modal_glass_tint'))
            .border({
              width: 1.5,
              color: item.key === this.draftKey ? $r('app.color.accent') : $r('app.color.glass_border')
            })
            .onClick(() => {
              this.choose(item.key);
            })
          }
        }, (item: IconChoice) => item.key)
      }
      .columnsTemplate('1fr 1fr 1fr')
      .columnsGap(8)
      .rowsGap(8)
      .width('100%')
      .height(360)
      .scrollBar(BarState.Off)
      Row() {
        Button(t('取消'), { buttonStyle: ButtonStyleMode.TEXTUAL })
          .layoutWeight(1)
          .constraintSize({ minHeight: 48 })
          .fontColor($r('app.color.text_primary'))
          .onClick(() => {
            this.controller.close();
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
          .onClick(() => {
            this.confirm();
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
struct EditAccount {
  /* #region 状态与生命周期 */
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  @State issuer: string = '';
  @State account: string = '';
  @State infoText: string = '';
  // 表单内的错误（校验/保存/删除失败）：显示在保存按钮上方，保留已输入内容。
  @State errorText: string = '';
  // 页面加载失败：没有可编辑的账号，整页换成错误提示。
  @State loadError: string = '';
  @State loaded: boolean = false;
  @State busy: boolean = false;
  @State @Watch('onQrVisibilityChange') showQr: boolean = false;
  @State exportUri: string = '';
  @State iconKey: string = '';
  // 全局应用锁状态：锁定时先遮蔽；后台清理会立刻收起含密钥的二维码并恢复窗口防截屏状态。
  @StorageProp('appLockLocked') @Watch('onGlobalLockChanged') appLockLocked: boolean = true;
  private lockCleanupId: number = -1;
  private editingId: string = '';
  private secret: Uint8Array = new Uint8Array(0);
  private algorithm: string = 'SHA1';
  private digits: number = 6;
  private period: number = 30;
  private type: string = 'totp';
  private counter: number = 0;
  private sortOrder: number = 0;
  private createdAt: number = 0;
  // 页面内容所在的 NavDestination 由本地路由栈承载：官方返回键才有确定性的拦截点（onBackPressed）。
  private pathStack: NavPathStack = new NavPathStack();
  private destinationPushed: boolean = false;
  private closing: boolean = false;
  private titleBarOptions: NavigationTitleOptions = {
    backgroundColor: $r('app.color.page_bg')
  };
  private titleTextModifier: TextModifier = new TextModifier();
  private iconChoices: IconChoice[] = loadIconChoices();
  private iconDialog: CustomDialogController = new CustomDialogController({
    builder: IconPickerDialog({
      selectedKey: this.iconKey,
      issuer: this.issuer,
      account: this.account,
      choices: this.iconChoices
    }),
    alignment: DialogAlignment.Center,
    width: dialogWidth(),
    maskColor: '#66000000',
    autoCancel: true,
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
    this.load();
  }

  onPageShow(): void {
    setWindowPrivacy(this.appContext(), this.showQr);
    this.ensureDestination();
  }

  aboutToDisappear(): void {
    if (this.lockCleanupId >= 0) {
      try {
        AppLockGate.get().unregisterCleanup(this.lockCleanupId);
      } catch (err) {
        // 门控未安装时忽略。
      }
      this.lockCleanupId = -1;
    }
    // 二维码含密钥：离开页面必须收起并恢复窗口防截屏状态。
    this.hideQr();
    this.secret = new Uint8Array(0);
  }

  // 全局锁生效 / 后台清理：先遮蔽，再收起二维码并清掉导出链接（含密钥的 UI 数据）。
  // 不主动跳转，解锁后用户可继续编辑；种子仍保留在当前页面内存中用于保存。
  private lockRevision: number = 0;

  private handleLockedCleanup(): void {
    this.lockRevision++;
    try {
      this.iconDialog.close();
    } catch (_) {}
    this.hideQr();
  }

  private onGlobalLockChanged(): void {
    if (this.appLockLocked) {
      this.handleLockedCleanup();
    }
  }

  private hideQr(): void {
    this.showQr = false;
    this.exportUri = '';
  }

  // 系统返回键：与官方返回键走同一出口。
  onBackPress(): boolean {
    this.closePage();
    return true;
  }

  private appContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private ensureDestination(): void {
    if (this.destinationPushed || this.pathStack.size() > 0) {
      return;
    }
    try {
      this.pathStack.pushPath({ name: DESTINATION_NAME }, false);
      this.destinationPushed = true;
    } catch (err) {
      this.loadError = t('页面初始化失败，请返回重试');
      this.loaded = true;
    }
  }

  private closePage(): void {
    if (this.closing) {
      return;
    }
    this.closing = true;
    this.hideQr();
    this.getUIContext().getRouter().back();
  }

  // 二维码含密钥：显示期间整页防截屏，收起即恢复（隐私模式是窗口级开关，无法只遮局部）
  onQrVisibilityChange(): void {
    setWindowPrivacy(this.appContext(), this.showQr);
  }

  /* #endregion */

  /* #region 数据操作 */
  // 通过 AppStorage 里的 tauthh_editing_id 找到账号，填充表单和只读参数。
  private async load(): Promise<void> {
    const storedId: string | undefined = AppStorage.get<string>('tauthh_editing_id');
    this.editingId = storedId !== undefined ? storedId : '';
    if (this.editingId.length === 0) {
      this.loadError = t('未找到要编辑的账号');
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
          this.infoText = record.algorithm + ' · ' + record.digits + t(' 位 · ') + record.period + t(' 秒 · ') + record.type.toUpperCase();
          found = true;
          break;
        }
      }
      if (!found) {
        this.loadError = t('账号不存在或已删除');
      }
    } catch (err) {
      this.loadError = (err as Error).message;
    }
    this.loaded = true;
  }

  // 保存：只更新元数据，sortOrder/createdAt 原样带回，避免覆盖排序和创建时间。
  // 保存前按与恢复备份一致的规则检查同名账号（issuer+account，排除自己）：
  // 同名不会覆盖任何账号，但会产生无法区分的两个条目，所以默认不保存，由用户显式选择是否仍然保存。
  private async save(): Promise<void> {
    if (this.editingId.length === 0 || this.busy || this.closing || this.appLockLocked) {
      return;
    }
    const issuer: string = this.issuer.trim();
    const account: string = this.account.trim();
    if (issuer.length === 0 && account.length === 0) {
      this.errorText = t('站点名称和账号不能都为空');
      return;
    }
    this.busy = true;
    this.errorText = '';
    const revision: number = this.lockRevision;
    let conflict: StoredAccount | null = null;
    try {
      const existing: StoredAccount[] = await loadAllAccounts();
      conflict = findNameConflict(existing, issuer, account, this.editingId);
    } catch (err) {
      this.errorText = t('无法读取现有账号，请重试');
      this.busy = false;
      return;
    }
    this.busy = false;
    // 查重期间上锁：确认框会盖在遮罩上并露出账号名，不弹也不保存。
    if (this.appLockLocked || this.closing || revision !== this.lockRevision) {
      this.errorText = t('应用已锁定，修改尚未保存，请解锁后重试');
      return;
    }
    if (conflict !== null) {
      showPopupAlert(this.getUIContext(), {
        title: t('存在同名账号'),
        message: t('已有同名账号。保存后会出现两个无法区分的同名条目，已有账号不会被覆盖。是否仍然保存？'),
        primaryButton: {
          value: t('取消'),
          action: () => {
            // 默认不保存：保持原账号不变。
          }
        },
        secondaryButton: {
          value: t('仍然保存'),
          action: () => {
            if (revision === this.lockRevision && !this.appLockLocked) this.persistSave(issuer, account);
          }
        }
      });
      return;
    }
    await this.persistSave(issuer, account);
  }

  // 实际写入：与旧实现一致，只更新元数据字段。
  private async persistSave(issuer: string, account: string): Promise<void> {
    if (this.busy || this.closing || this.appLockLocked) {
      return;
    }
    const revision: number = this.lockRevision;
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
      if (this.appLockLocked || this.closing || revision !== this.lockRevision) return;
      showPopupToast(this.getUIContext(), t('已保存'));
      this.getUIContext().getRouter().back();
    } catch (err) {
      this.errorText = t('保存失败，请重试');
    } finally {
      this.busy = false;
    }
  }

  // 用当前表单 + 原始种子拼出 otpauth:// 链接，供二维码/剪贴板使用。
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

  // 复制 otpauth 链接（含密钥），提示用户谨慎分享。
  private async copyExportUri(): Promise<void> {
    if (this.appLockLocked || this.closing) return;
    try {
      const uri: string = this.buildExportUri();
      copySensitiveText(uri);
      showPopupToast(this.getUIContext(), t('已复制 otpauth 链接（含密钥，谨慎分享）'));
    } catch (err) {
      showPopupToast(this.getUIContext(), t('复制失败'));
    }
  }

  // 显示/收起二维码；@Watch 会同步切换窗口防截屏。
  private toggleQr(): void {
    if (this.appLockLocked || this.closing) return;
    this.exportUri = this.buildExportUri();
    this.showQr = !this.showQr;
  }

  // 删除前确认；删除成功后返回首页并刷新。
  private confirmDelete(): void {
    if (this.editingId.length === 0 || this.appLockLocked || this.closing || this.busy) {
      return;
    }
    const id: string = this.editingId;
    showPopupAlert(this.getUIContext(), {
      title: t('删除账号'),
      message: t('确认删除该账号？删除后需重新扫码或从备份恢复。'),
      primaryButton: {
        value: t('取消'),
        action: () => {
        }
      },
      secondaryButton: {
        value: t('删除'),
        fontColor: $r('app.color.danger'),
        action: () => {
          this.remove(id);
        }
      }
    });
  }

  private async remove(id: string): Promise<void> {
    if (this.appLockLocked || this.closing || this.busy) return;
    const revision: number = this.lockRevision;
    this.busy = true;
    try {
      await deleteAccount(id);
      if (this.appLockLocked || this.closing || revision !== this.lockRevision) return;
      showPopupToast(this.getUIContext(), t('已删除'));
      this.getUIContext().getRouter().back();
    } catch (err) {
      this.errorText = t('删除失败，请重试');
    } finally {
      this.busy = false;
    }
  }

  /* #endregion */

  /* #region UI 构建器 */
  private iconLabel(): string {
    if (this.iconKey.length > 0) {
      const option: BrandOption | null = brandOptionByKey(this.iconKey);
      if (option !== null) {
        return t('已固定：') + t(option.name);
      }
    }
    const auto: BrandBadge | null = brandBadgeFor(this.issuer, this.account);
    return auto !== null ? t('按站点名称自动识别') : t('未匹配到品牌，使用首字母头像');
  }

  // 输入框上方的小标题。
  @Builder
  fieldLabel(text: string) {
    Text(text)
      .fontSize(13)
      .fontColor($r('app.color.text_secondary'))
      .width('100%')
      .textAlign(TextAlign.Start)
  }

  /* #endregion */

  /* #region build */
  // 页面正文：原来自绘的「X + 标题」顶栏整条删除，改由 NavDestination 渲染官方返回键与标题。
  @Builder
  pageContent() {
    Column() {
      if (this.loaded && this.loadError.length > 0) {
        Column({ space: 12 }) {
          Text(this.loadError)
            .fontSize(14)
            .fontColor($r('app.color.danger'))
          Button(t('返回'))
            .onClick(() => {
              this.getUIContext().getRouter().back();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        // 可编辑区域：基础信息 → 保存 → 导出二维码 → 删除
        Scroll() {
          Column({ space: 12 }) {
            Column({ space: 14 }) {
              Column({ space: 6 }) {
                this.fieldLabel(t('图标'))
                Row({ space: 12 }) {
                  BrandBadgePreview({
                    issuer: this.issuer,
                    account: this.account,
                    iconKey: this.iconKey,
                    diameter: 36,
                    glyph: 22
                  })
                  Text(this.iconLabel())
                    .fontSize(13)
                    .fontColor($r('app.color.text_secondary'))
                    .layoutWeight(1)
                  Button(t('选择图标'))
                    .height(34)
                    .fontSize(13)
                    .fontColor($r('app.color.text_primary'))
                    .backgroundColor($r('app.color.chip_bg'))
                    .onClick(() => {
                      this.iconDialog.open();
                    })
                }
                .width('100%')
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)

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

            Button(this.busy ? t('保存中…') : t('保存'))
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

            // 二维码/otpauth：含密钥，显示时整页强制防截屏
            Column({ space: 12 }) {
              Row() {
                Column({ space: 2 }) {
                  Text(t('导出二维码'))
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.text_primary'))
                  Text(t('otpauth 链接，可导入其他验证器'))
                    .fontSize(12)
                    .fontColor($r('app.color.text_tertiary'))
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Button(this.showQr ? t('收起') : t('显示'))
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
                Text(t('二维码包含密钥，显示期间已禁止截屏'))
                  .fontSize(12)
                  .fontColor($r('app.color.text_tertiary'))
                Button(t('复制 otpauth 链接'))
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

            // 删除入口单独放底部，避免误触
            Text(t('删除账号'))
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
  }

  // 页面内容放进 NavDestination：官方返回键（左箭头 + 沉浸光感背板）才有确定性的拦截点。
  @Builder
  destinationBuilder(name: string) {
    if (name === DESTINATION_NAME) {
      NavDestination() {
        this.pageContent()
      }
      .title(t('编辑账号'), this.titleBarOptions)
      .hideBackButton(false)
      .onBackPressed(() => {
        this.closePage();
        return true;
      })
      .backgroundColor($r('app.color.page_bg'))
    }
  }

  build() {
    // 全局锁遮蔽必须盖住编辑表单与含密钥的导出二维码。
    Stack() {
      Column() {
        // 根 Navigation 不设标题 + 隐藏返回键 → 不显示根标题栏，整页只有 NavDestination 上的官方返回键。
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
