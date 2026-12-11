// 隐私政策页
//
// 本页是应用的隐私说明，内容与代码行为保持一致：不联网、不收集、不上传。
// 文案只说本仓库可核实的事实；联系渠道只写「应用市场页面」，
// 不编造开发者主体名称、邮箱或网址（上架前由应用市场页面承载真实联系信息）。

/* #region 导入 */
import { TextModifier, LengthMetrics } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { setWindowPrivacy } from '../lib/privacy';
import { titleBarMaterial } from '../lib/popupMaterial';
import { AppLockCover } from '../components/AppLockCover';
/* #endregion */

// 本地路由栈里的目标页名称：内容由 destinationBuilder 构建，不依赖系统路由表。
const DESTINATION_NAME: string = 'PrivacyContent';

@Entry
@Component
struct Privacy {
  /* #region 状态与生命周期 */
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  // 页面内容所在的 NavDestination 由本地路由栈承载：官方返回键才有确定性的拦截点（onBackPressed）。
  private pathStack: NavPathStack = new NavPathStack();
  private destinationPushed: boolean = false;
  private closing: boolean = false;
  private titleBarOptions: NavigationTitleOptions = {
    backgroundColor: $r('app.color.page_bg')
  };
  private titleTextModifier: TextModifier = new TextModifier();

  aboutToAppear(): void {
    this.titleTextModifier.fontSize(18);
    this.titleTextModifier.fontWeight(FontWeight.Bold);
    this.titleTextModifier.fontColor($r('app.color.text_primary'));
    this.titleBarOptions.mainTitleModifier = this.titleTextModifier;
    this.titleBarOptions.paddingStart = LengthMetrics.vp(12);
    this.titleBarOptions.systemMaterial = titleBarMaterial();
  }

  onPageShow(): void {
    setWindowPrivacy(this.appContext(), false);
    this.ensureDestination();
  }

  // 系统返回键：与官方返回键走同一出口。
  onBackPress(): boolean {
    this.closePage();
    return true;
  }

  private ensureDestination(): void {
    if (this.destinationPushed || this.pathStack.size() > 0) {
      return;
    }
    try {
      this.pathStack.pushPath({ name: DESTINATION_NAME }, false);
      this.destinationPushed = true;
    } catch (err) {
      // 压栈失败时页面保持空白但不崩溃；用户可返回重试。
    }
  }

  private closePage(): void {
    if (this.closing) {
      return;
    }
    this.closing = true;
    this.getUIContext().getRouter().back();
  }

  private appContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }
  /* #endregion */

  /* #region 页面片段 */
  // 小节标题
  @Builder
  sectionTitle(title: string) {
    Text(title)
      .fontSize(14)
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.text_primary'))
      .width('100%')
      .margin({ top: 20, bottom: 8 })
      .padding({ left: 2 })
  }

  // 小节正文卡片
  @Builder
  sectionCard(lines: string[]) {
    Column({ space: 8 }) {
      ForEach(lines, (line: string) => {
        Row() {
          Text('·')
            .fontSize(13)
            .fontColor($r('app.color.text_tertiary'))
            .margin({ right: 6 })
          Text(line)
            .fontSize(13)
            .fontColor($r('app.color.text_body'))
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }, (line: string, index: number) => index + '-' + line)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor($r('app.color.card_bg'))
    .borderRadius(14)
  }
  /* #endregion */

  /* #region build */
  @Builder
  pageContent() {
    Column() {
      Scroll() {
        Column() {
          // 顶部说明
          Column({ space: 8 }) {
            Text('TauthH 是离线验证器：不联网、不收集、不上传任何数据。')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Text('本页说明与当前版本的实际行为一致。若后续版本改变数据处理方式，会更新本页并随应用发布。')
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(14)
          .backgroundColor($r('app.color.info_bg'))
          .borderRadius(14)

          this.sectionTitle('1. 应用保存哪些数据')
          this.sectionCard([
            '账号条目（服务名、账号名、TOTP 密钥、图标、分组与排序）只保存在本机应用数据中（Asset Store），不会上传。',
            '偏好设置（主题、排序、迁移进度等）只保存在应用沙箱内。',
            '应用锁只在本机保存开关状态与是否需要验证；生物识别由系统统一认证，本应用只得到「通过 / 不通过」的结果。',
            '卸载应用或清除应用数据会删除上述本机数据，请自行妥善保存恢复码。'
          ])

          this.sectionTitle('2. 权限用途')
          this.sectionCard([
            '相机：仅在你主动点「扫一扫」时调用，用于扫描二维码导入账号；不拍照、不保存照片、不上传图像。',
            '生物识别：仅用于应用锁解锁，认证过程由系统完成，本应用不接触指纹或人脸数据，只接收验证结果。',
            '隐私窗口：在展示验证码、编辑账号、导出二维码等页面会禁止截屏与录屏，避免验证码被后台应用截取。',
            '系统图片选择器：需要从图片导入二维码时，只读取你选中的那一张图片；不申请访问整个相册，不保存副本，不上传。'
          ])

          this.sectionTitle('3. 网络与第三方')
          this.sectionCard([
            '应用未申请网络权限，无法联网，也不会发起任何网络请求。',
            '不包含统计、广告、推送、崩溃上报等 SDK，不包含任何第三方网络 SDK。',
            '解析 Ente 加密备份时使用随应用打包的 libsodium 在本机完成解密，不会把备份或密码发往任何服务器。'
          ])

          this.sectionTitle('4. 备份导出')
          this.sectionCard([
            '备份只在你主动导出时生成，保存到你在系统文件选择器里选定的位置。',
            '备份文件使用你设置的密码加密（PBKDF2-SHA256 30 万次迭代 + AES-256-CBC + HMAC-SHA256）。',
            '密码只在你输入时使用，不会被保存或上传；密码丢失后备份无法恢复，本应用无法找回。'
          ])

          this.sectionTitle('5. 剪贴板')
          this.sectionCard([
            '本应用只向剪贴板写入你主动复制的验证码或密钥，不读取剪贴板内容。'
          ])

          this.sectionTitle('6. 未成年人')
          this.sectionCard([
            '本应用不收集任何个人信息，也不针对未成年人单独收集数据。'
          ])

          this.sectionTitle('7. 政策更新')
          this.sectionCard([
            '本页内容随应用版本更新。数据处理方式发生变化时，会在新版本中更新本页说明。'
          ])

          this.sectionTitle('8. 联系方式')
          this.sectionCard([
            '隐私相关问题请通过应用市场页面联系开发者。'
          ])

          Text('适用范围：TauthH v0.5.7（build 1000057）\n更新时间：2026-12-10')
            .fontSize(11)
            .fontColor($r('app.color.text_quaternary'))
            .margin({ top: 20, bottom: 32 })
            .width('100%')
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .padding({ left: 20, right: 20 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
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
      .title('隐私政策', this.titleBarOptions)
      .hideBackButton(false)
      .onBackPressed(() => {
        this.closePage();
        return true;
      })
      .backgroundColor($r('app.color.page_bg'))
    }
  }

  build() {
    // 隐私政策页不含账号密钥，也与其他页面一样由全局锁统一遮蔽。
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
