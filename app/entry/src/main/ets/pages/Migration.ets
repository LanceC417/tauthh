// 迁移助手页（入口在「从其他验证器导入」页）
//
// 说明：Authy 不支持导出 TOTP，所以迁移只能逐站重绑。
// 本页不做账号迁移，只帮用户记录“哪些站点已经重绑”和迁移前检查项。
// 进度存 preferences，不上传、不联网。

/* #region 导入 */
import { t } from '../lib/localeText';
import { TextModifier, LengthMetrics } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import {
  MigrationSite,
  PreflightItem,
  defaultMigrationSites,
  defaultPreflightItems,
  loadDoneKeys,
  saveDoneKeys,
  loadPreflightDoneKeys,
  savePreflightDoneKeys,
  siteGuide
} from '../lib/migration';
import { setWindowPrivacy } from '../lib/privacy';
import { showPopupAlert, showPopupDialog, showPopupToast, titleBarMaterial } from '../lib/popupMaterial';
import { AppLockCover } from '../components/AppLockCover';
/* #endregion */

// 本地路由栈里的目标页名称：内容由 destinationBuilder 构建，不依赖系统路由表。
const DESTINATION_NAME: string = 'MigrationContent';

@Entry
@Component
struct Migration {
  /* #region 状态与生命周期 */
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  @State sites: MigrationSite[] = [];
  @State preflight: PreflightItem[] = [];
  @State doneCount: number = 0;
  @State preflightDoneCount: number = 0;
  @State ready: boolean = false;
  private categoryList: string[] = [t('开发与云'), t('AI 服务'), t('根账号'), t('金融支付'), t('企业/基础设施'), t('其他')];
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
    this.load();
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

  /* #region 数据操作 */
  // 读取本地进度并合并到默认站点/检查项；读取失败按全部未完成展示。
  private async load(): Promise<void> {
    const sites: MigrationSite[] = defaultMigrationSites();
    const preflight: PreflightItem[] = defaultPreflightItems();
    try {
      const doneKeys: string[] = await loadDoneKeys(this.appContext());
      for (let i = 0; i < sites.length; i++) {
        if (doneKeys.indexOf(sites[i].key) >= 0) {
          sites[i].done = true;
        }
      }
      const preflightKeys: string[] = await loadPreflightDoneKeys(this.appContext());
      for (let i = 0; i < preflight.length; i++) {
        if (preflightKeys.indexOf(preflight[i].key) >= 0) {
          preflight[i].done = true;
        }
      }
    } catch (err) {
      // 读取失败时按未完成展示
    }
    this.sites = sites;
    this.preflight = preflight;
    this.refreshCounts();
    this.ready = true;
  }

  // 重新统计已完成数量（站点 + 迁移前检查）。
  private refreshCounts(): void {
    let siteCount: number = 0;
    for (let i = 0; i < this.sites.length; i++) {
      if (this.sites[i].done) {
        siteCount = siteCount + 1;
      }
    }
    this.doneCount = siteCount;
    let preCount: number = 0;
    for (let i = 0; i < this.preflight.length; i++) {
      if (this.preflight[i].done) {
        preCount = preCount + 1;
      }
    }
    this.preflightDoneCount = preCount;
  }

  // 按分类过滤站点，供分组渲染。
  private sitesOf(category: string): MigrationSite[] {
    const result: MigrationSite[] = [];
    for (let i = 0; i < this.sites.length; i++) {
      if (this.sites[i].category === category) {
        result.push(this.sites[i]);
      }
    }
    return result;
  }

  // 勾选/取消某个站点；使用新数组替换，保证 ArkUI 感知状态变化。
  private async toggleSiteByKey(key: string): Promise<void> {
    const sites: MigrationSite[] = [];
    for (let i = 0; i < this.sites.length; i++) {
      const site: MigrationSite = this.sites[i];
      if (site.key === key) {
        sites.push({ key: site.key, name: site.name, category: site.category, done: !site.done });
      } else {
        sites.push({ key: site.key, name: site.name, category: site.category, done: site.done });
      }
    }
    this.sites = sites;
    this.refreshCounts();
    const doneKeys: string[] = [];
    for (let i = 0; i < sites.length; i++) {
      if (sites[i].done) {
        doneKeys.push(sites[i].key);
      }
    }
    try {
      await saveDoneKeys(this.appContext(), doneKeys);
    } catch (err) {
      showPopupToast(this.getUIContext(), t('进度保存失败'));
    }
  }

  // 勾选/取消某个迁移前检查项。
  private async togglePreflightByKey(key: string): Promise<void> {
    const items: PreflightItem[] = [];
    for (let i = 0; i < this.preflight.length; i++) {
      const item: PreflightItem = this.preflight[i];
      if (item.key === key) {
        items.push({ key: item.key, name: item.name, done: !item.done });
      } else {
        items.push({ key: item.key, name: item.name, done: item.done });
      }
    }
    this.preflight = items;
    this.refreshCounts();
    const keys: string[] = [];
    for (let i = 0; i < items.length; i++) {
      if (items[i].done) {
        keys.push(items[i].key);
      }
    }
    try {
      await savePreflightDoneKeys(this.appContext(), keys);
    } catch (err) {
      showPopupToast(this.getUIContext(), t('检查项保存失败'));
    }
  }

  // 展示某个站点的离线迁移步骤文案。
  private showGuide(site: MigrationSite): void {
    showPopupDialog(this.getUIContext(), {
      title: site.name + t(' · 迁移步骤'),
      message: siteGuide(site.key),
      buttons: [
        {
          text: t('知道了'),
          color: $r('app.color.accent')
        }
      ]
    }).catch(() => {
    });
  }

  // 重置勾选进度；只清迁移记录，不影响已迁移的账号。
  private resetProgress(): void {
    showPopupAlert(this.getUIContext(), {
      title: t('重置迁移进度'),
      message: t('所有勾选（含迁移前检查）将被清除，已迁移的账号不受影响。'),
      primaryButton: {
        value: t('取消'),
        action: () => {
        }
      },
      secondaryButton: {
        value: t('重置'),
        fontColor: $r('app.color.danger'),
        action: () => {
          this.resetAll();
        }
      }
    });
  }

  private async resetAll(): Promise<void> {
    const sites: MigrationSite[] = [];
    for (let i = 0; i < this.sites.length; i++) {
      sites.push({
        key: this.sites[i].key,
        name: this.sites[i].name,
        category: this.sites[i].category,
        done: false
      });
    }
    const preflight: PreflightItem[] = [];
    for (let i = 0; i < this.preflight.length; i++) {
      preflight.push({ key: this.preflight[i].key, name: this.preflight[i].name, done: false });
    }
    this.sites = sites;
    this.preflight = preflight;
    this.refreshCounts();
    try {
      await saveDoneKeys(this.appContext(), []);
      await savePreflightDoneKeys(this.appContext(), []);
    } catch (err) {
      // ignore
    }
    showPopupToast(this.getUIContext(), t('已重置'));
  }

  /* #endregion */

  /* #region UI 构建器 */
  // 迁移前检查项行：点文字或圆圈都能切换。
  @Builder
  preflightRow(item: PreflightItem) {
    Row({ space: 10 }) {
      Text(item.done ? '✓' : '○')
        .fontSize(17)
        .fontColor(item.done ? $r('app.color.success') : $r('app.color.text_quaternary'))
        .width(22)
        .textAlign(TextAlign.Center)
        .onClick(() => {
          this.togglePreflightByKey(item.key);
        })
      Text(item.name)
        .fontSize(14)
        .fontColor(item.done ? $r('app.color.text_tertiary') : $r('app.color.text_body'))
        .decoration({ type: item.done ? TextDecorationType.LineThrough : TextDecorationType.None })
        .layoutWeight(1)
        .onClick(() => {
          this.togglePreflightByKey(item.key);
        })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
    .backgroundColor($r('app.color.card_bg'))
    .borderRadius(12)
  }

  // 站点行：勾选完成状态 + “步骤”查看离线指引。
  @Builder
  siteRow(site: MigrationSite) {
    Row({ space: 10 }) {
      Text(site.done ? '✓' : '○')
        .fontSize(18)
        .fontWeight(FontWeight.Medium)
        .fontColor(site.done ? $r('app.color.success') : $r('app.color.text_quaternary'))
        .width(24)
        .textAlign(TextAlign.Center)
        .onClick(() => {
          this.toggleSiteByKey(site.key);
        })
      Text(site.name)
        .fontSize(15)
        .fontColor(site.done ? $r('app.color.text_tertiary') : $r('app.color.text_primary'))
        .decoration({ type: site.done ? TextDecorationType.LineThrough : TextDecorationType.None })
        .layoutWeight(1)
        .onClick(() => {
          this.toggleSiteByKey(site.key);
        })
      Text(t('步骤'))
        .fontSize(12)
        .fontColor($r('app.color.accent'))
        .padding({ left: 8, right: 4, top: 4, bottom: 4 })
        .onClick(() => {
          this.showGuide(site);
        })
    }
    .width('100%')
    .padding({ left: 14, right: 10, top: 12, bottom: 12 })
    .backgroundColor($r('app.color.card_bg'))
    .borderRadius(12)
  }

  /* #endregion */

  /* #region build */
  // 页面正文：原来自绘的「← 返回 + 标题」顶栏整条删除，改由 NavDestination 渲染官方返回键与标题。
  @Builder
  pageContent() {
    Column() {
      Scroll() {
        Column() {
          // 说明卡片
          Column({ space: 8 }) {
            Text(t('Authy 不支持导出，迁移需要逐站重绑：'))
              .fontSize(13)
              .fontColor($r('app.color.text_secondary'))
            Text(t('旧 iPhone 打开 Authy → 登录站点 → 关闭 2FA → 重新开启 → 用 TauthH 扫一扫 → 用新码登录验证 → 保存恢复码。'))
              .fontSize(13)
              .fontColor($r('app.color.text_secondary'))
            Text(t('建议先拿一个低风险账号走完整流程，确认双端验证码一致后，再迁移 GitHub / OpenAI / 银行等关键账号。点「步骤」可看每个站点的操作路径。'))
              .fontSize(12)
              .fontColor($r('app.color.text_tertiary'))
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(14)
          .backgroundColor($r('app.color.info_bg'))
          .borderRadius(14)

          // 迁移前检查清单
          Row() {
            Text(t('迁移前检查 ') + this.preflightDoneCount + ' / ' + this.preflight.length)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_body'))
              .layoutWeight(1)
            Text(t('重置'))
              .fontSize(13)
              .fontColor($r('app.color.accent'))
              .onClick(() => {
                this.resetProgress();
              })
          }
          .width('100%')
          .margin({ top: 18, bottom: 6 })

          if (this.preflightDoneCount < this.preflight.length) {
            Text(t('建议全部确认后再迁移关键账号（恢复码是最后的保险）'))
              .fontSize(11)
              .fontColor($r('app.color.warning_text'))
              .width('100%')
              .margin({ bottom: 6 })
          }

          ForEach(this.preflight, (item: PreflightItem) => {
            this.preflightRow(item);
          }, (item: PreflightItem) => item.key)

          // 站点迁移清单 + 总进度条
          Row() {
            Text(t('站点迁移清单 ') + this.doneCount + ' / ' + this.sites.length)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_body'))
              .layoutWeight(1)
          }
          .width('100%')
          .margin({ top: 20, bottom: 6 })

          Progress({ value: this.doneCount, total: this.sites.length, type: ProgressType.Linear })
            .width('100%')
            .height(8)
            .color($r('app.color.accent'))
            .backgroundColor($r('app.color.progress_bg'))

          ForEach(this.categoryList, (category: string) => {
            Column({ space: 6 }) {
              Text(category)
                .fontSize(13)
                .fontColor($r('app.color.text_tertiary'))
                .width('100%')
                .margin({ top: 16, bottom: 2 })
                .padding({ left: 4 })
              ForEach(this.sitesOf(category), (site: MigrationSite) => {
                this.siteRow(site);
              }, (site: MigrationSite) => site.key)
            }
            .width('100%')
          }, (category: string) => category)

          // 复用添加账号页的扫码入口处理 Google Authenticator 迁移码
          Button(t('扫码导入 Google Authenticator 迁移码'))
            .width('100%')
            .height(44)
            .margin({ top: 24 })
            .backgroundColor($r('app.color.chip_bg'))
            .fontColor($r('app.color.text_body'))
            .onClick(() => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/AddAccount' }).catch(() => {
                // 跳转失败不影响当前页；用户可重试。
              });
            })

          Text(t('勾选进度与检查项只存在本机，用于记录迁移状态；TauthH 不上传任何数据。'))
            .fontSize(11)
            .fontColor($r('app.color.text_quaternary'))
            .margin({ top: 16, bottom: 32 })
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
      .title(t('迁移助手'), this.titleBarOptions)
      .hideBackButton(false)
      .onBackPressed(() => {
        this.closePage();
        return true;
      })
      .backgroundColor($r('app.color.page_bg'))
    }
  }

  build() {
    // 迁移助手虽不含账号密钥，也与其他页面一样由全局锁统一遮蔽。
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
