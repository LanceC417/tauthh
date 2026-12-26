// 隐私政策页
//
// 本页是应用的隐私说明，内容与代码行为保持一致：不联网、不收集、不上传。
// 文案只说本仓库可核实的事实；联系渠道只写「应用市场页面」，
// 不编造开发者主体名称、邮箱或网址（上架前由应用市场页面承载真实联系信息）。

/* #region 导入 */
import { t } from '../lib/localeText';
import { TextModifier, LengthMetrics } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { setWindowPrivacy } from '../lib/privacy';
import { titleBarMaterial } from '../lib/popupMaterial';
import { PrivacyPolicyContent } from '../components/PrivacyPolicyContent';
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
  /* #endregion */

  /* #region build */
  @Builder
  pageContent() {
    PrivacyPolicyContent()
  }

  // 页面内容放进 NavDestination：官方返回键（左箭头 + 沉浸光感背板）才有确定性的拦截点。
  @Builder
  destinationBuilder(name: string) {
    if (name === DESTINATION_NAME) {
      NavDestination() {
        this.pageContent()
      }
      .title(t('隐私政策'), this.titleBarOptions)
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
