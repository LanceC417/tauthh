// 首页（验证码列表 / 卡片）
//
// 页面职责：
// 1. 从 Asset Store 读取全部账号（元数据 + 种子）；
// 2. 每秒计算/复用 TOTP，交给 List/Grid 展示；
// 3. 顶部：左设置、中列表/卡片切换、右搜索；底部右下角是单个圆形 +；
// 4. 列表左滑编辑/删除，右滑置顶/取消置顶（原生 Spring）；
// 5. 长按进入选择模式，两视图一致；选择模式内禁止复制/滑动；
// 6. 顶部背板使用官方标题栏滚动模糊（API 26 双层守卫）；真正的 uiMaterial 只用于按钮/视图选择胶囊/Search 胶囊等控件。
//    底部添加按钮由官方 Tabs 浮动栏（barOverlap + barFloatingStyle.systemMaterial）承载，只放一个紧凑的 + 图标；
//    浮栏默认在 Tabs 内居中，用 TabsOptions.barModifier 的通用 offset 平移到右下角。
//
// 阅读提示：
// - records/secrets/codes 是“源数据”，items/sections 是“展示数据”；
// - 排序/分组只改变展示顺序，不移动 records，避免验证码索引错位；
// - ForEach 的 key 是账号 id，卡片实例会被复用，靠 @ObjectLink 刷新倒计时。

/* #region 导入 */
import { t } from '../lib/localeText';
import { CommonModifier, curves, display, uiMaterial, window } from '@kit.ArkUI';
import { accessibility } from '@kit.AccessibilityKit';
import { common } from '@kit.AbilityKit';
import { deviceInfo, BusinessError } from '@kit.BasicServicesKit';
import { copySensitiveText } from '../lib/secureClipboard';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AccountRecord,
  StoredAccount,
  OtpConfig,
  generateTOTP,
  totpCounter,
  secondsRemaining
} from '../lib/totp';
import { deviceHmac } from '../lib/hmac';
import { LAUNCHER_SCAN_ACTIVE, LauncherScanRoute, setLauncherScanHandling, takeLauncherScanRequest } from '../lib/launcherScan';
import { loadAllAccounts, deleteAccount } from '../lib/storage';
import {
  getLastBackupAt,
  isBackupPrompted,
  setBackupPrompted,
  isScreenshotBlocked
} from '../lib/settings';
import { issuerColor, issuerInitial } from '../lib/icons';
import { BrandBadge, brandBadgeByKey, brandBadgeFor } from '../lib/brandIcons';
import { isAutoTimeEnabled } from '../lib/timecheck';
import { setWindowPrivacy } from '../lib/privacy';
import { groupAccountsForHome, HomeGroup } from '../lib/homeGrouping';
import { loadPinnedIds, savePinnedIds } from '../lib/homePins';
import { togglePinnedId, removePinnedIds } from '../lib/homePinsCodec';
import { HomeSurfaceModifier, showHomeAlert, showHomeToast } from '../lib/homeSurface';
import { moreMenuOptions } from '../lib/popupMaterial';
import { AppLockGate } from '../lib/appLockGate';
import { AppLockCover } from '../components/AppLockCover';
/* #endregion */

/* #region 常量与数据模型 */
// 官方 Tabs 浮动栏的 TabBar 节点由 Tabs 内部创建，只能通过 TabsOptions.barModifier
// 以通用属性方式调整布局。这里只做水平位移，把默认居中的浮栏移到右下角。
class BottomAddBarModifier extends CommonModifier {
  private shiftX: number = 0;

  constructor(shiftX: number) {
    super();
    this.shiftX = shiftX;
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    instance.offset({ x: this.shiftX, y: 0 });
  }
}
const TITLE_CONTROL_SIZE: number = 44;
const TITLE_CONTROL_ICON_SIZE: number = 20;
// 顶部条内容高度（不含动态安全区）；Navigation 标题栏会叠加 safeTop。
const TOP_BAR_HEIGHT: number = 56;
const TOP_CONTENT_GAP: number = 8;
// 底部常驻添加按钮：Tabs 底部浮动栏里的单个自定义 action，44vp 圆形 + 图标（触摸区 >=44vp）。
const BOTTOM_ADD_BUTTON_SIZE: number = TITLE_CONTROL_SIZE;
// 圆形按钮与顶部设置、搜索使用相同的尺寸与图标字号。
const BOTTOM_ADD_SYMBOL_SIZE: number = TITLE_CONTROL_ICON_SIZE;
// 浮动栏距窗口底部安全区的间距；右侧水平边距使用 pageRight（16 + safeRight），与卡片右边对齐。
const BOTTOM_ADD_BUTTON_MARGIN: number = 16;
// 滚到末尾时，最后一张卡片与浮动按钮上缘之间的实际距离。
const BOTTOM_ADD_CONTENT_GAP: number = 20;
// 空库、加载提示不是滚动项，维持原有的居中布局。
const CENTERED_STATE_BOTTOM_PADDING: number = 12;
// 隐藏浮动栏时把系统浮层整体推出窗口底部的额外距离（实测无残影、不拦截触摸）。
const BOTTOM_ADD_HIDE_OFFSET: number = 200;
const LIST_ITEM_GAP: number = 12;
const GRID_CARD_GAP: number = 14;
const SWIPE_ACTION_SIZE: number = 44;
// 滑动动作区与卡片之间留 12vp 空气，两个动作按钮之间也留 12vp。
const SWIPE_ACTION_GAP: number = 12;
const SWIPE_END_LANE_WIDTH: number = SWIPE_ACTION_GAP + SWIPE_ACTION_SIZE + SWIPE_ACTION_GAP +
  SWIPE_ACTION_SIZE + SWIPE_ACTION_GAP;
const SWIPE_START_LANE_WIDTH: number = SWIPE_ACTION_GAP + SWIPE_ACTION_SIZE + SWIPE_ACTION_GAP;
// 轻量过渡只做透明度/颜色，不叠加缩放、模糊或阴影。
const MOTION_DURATION: number = 160;
const VIEW_SWITCH_DURATION: number = 220;
const VIEW_SWITCH_TRAVEL: number = 38;
const VIEW_PAN_DISTANCE: number = 7;
const VIEW_PAN_COMMIT: number = 20;
const VIEW_PAN_FLING_MIN: number = 11;
const VIEW_PAN_FLING_SPEED: number = 360;
const VIEW_PAN_TAP_COOLDOWN: number = 120;
const SWIPE_PIN_EXTRA_DISTANCE: number = 72;
const SWIPE_PIN_REPEAT_GUARD: number = 320;
const SWIPE_PIN_COLLAPSE_MIN: number = 180;
const SWIPE_PIN_COLLAPSE_TIMEOUT: number = 500;
const VIEW_SEGMENT_WIDTH: number = 48;
const VIEW_SEGMENT_HEIGHT: number = 38;
const VIEW_CAPSULE_INSET: number = (TITLE_CONTROL_SIZE - VIEW_SEGMENT_HEIGHT) / 2;
const VIEW_CAPSULE_WIDTH: number = VIEW_SEGMENT_WIDTH * 2 + VIEW_CAPSULE_INSET * 2;
const GRID_MORE_HIT_SIZE: number = 44;
const MATERIAL_API_VERSION: number = 26;
const GRID_CARD_HEIGHT: number = 124;
const TAP_SUPPRESS_MS: number = 600;
const ACCOUNT_LONG_PRESS_TAG: string = 'accountStationaryHold';
const ACCOUNT_LONG_PRESS_DURATION: number = 560;
const ACCOUNT_LONG_PRESS_SLOP_VP: number = 5;

// 搜索胶囊的 API 26 沉浸材质；旧版本回退到主题色，避免把「背景色」当成材质。
class SearchSurfaceModifier implements AttributeModifier<SearchAttribute> {
  private fallback: ResourceColor;

  constructor(fallback: ResourceColor) {
    this.fallback = fallback;
  }

  applyNormalAttribute(instance: SearchAttribute): void {
    if (deviceInfo.sdkApiVersion >= MATERIAL_API_VERSION) {
      // 内层字面量 apiAvailable 用于消除编译期 API 兼容性告警，同时保证只在 26+ 执行。
      if (deviceInfo.apiAvailable('26.0.0')) {
        if (uiMaterial.isImmersiveMaterialSupported()) {
          try {
            // 先把背景清成透明，让材质层真正可见；否则 Search 默认底色会盖住材质。
            instance.backgroundColor(Color.Transparent);
            instance.systemMaterial(new uiMaterial.ImmersiveMaterial({
              style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
              interactive: true,
              lightEffect: {},
              applyShadow: false
            }));
            return;
          } catch (err) {
            // 能力声明与运行时不一致时安静回退，不让首页因为材质失败而空白。
            hilog.debug(0x0000, 'tauthh', 'search material fallback: %{public}s', JSON.stringify(err));
          }
        }
      }
      // API 26 但设备/系统不支持沉浸材质：用纯色兜底，不伪造模糊。
      instance.backgroundColor(this.fallback);
      return;
    }
    // API 20~24 等老设备：不触碰任何 26 API，只用纯色兜底。
    instance.backgroundColor(this.fallback);
  }
}

// 倒计时环由每秒 tick 更新目标值，ArkUI 的绘制线程平滑补间，不在 JS 中逐帧遍历账号。
@Observed
class RingState {
  value: number = 0;
  total: number = 30;
}

@Component
struct CountdownRingView {
  @ObjectLink ring: RingState;

  build() {
    Progress({ value: this.ring.value, total: this.ring.total, type: ProgressType.Ring })
      .width(48)
      .height(48)
      .color($r('app.color.accent'))
      .backgroundColor($r('app.color.progress_bg'))
      .style({ strokeWidth: 3, enableSmoothEffect: this.ring.value < this.ring.total - 1 })
  }
}

// 单张账号卡片在 UI 层的状态（验证码、倒计时、品牌图标、置顶/选择态等）。
@Observed
class AccountItem {
  id: string = '';
  issuer: string = '';
  account: string = '';
  code: string = '------';
  displayCode: string = '------';
  remaining: number = 0;
  period: number = 30;
  ring: RingState = new RingState();
  badgeIcon: Resource | null = null;
  badgeColor: ResourceColor = '';
  badgeTint: boolean = true;
  pinned: boolean = false;
  selected: boolean = false;
}

// 首页分组：有置顶时第一组是「已置顶」，其余按站点。
class HomeSection {
  key: string = '';
  title: string = '';
  pinned: boolean = false;
  items: AccountItem[] = [];
  // ForEach 的 key：只有分组内容/顺序/选择模式变化才重建分组；
  // 验证码每秒刷新时 signature 不变，卡片靠 @ObjectLink 原位更新，避免整组闪烁。
  signature: string = '';
}
/* #endregion */

/* #region 卡片组件 */
// 只观察原始触点，不阻止父列表原生滑动；私有字段不触发重绘。
class StationaryAccountHold {
  private touchId: number = -1;
  private startX: number = 0;
  private startY: number = 0;
  private active: boolean = false;

  observe(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.active = event.touches.length === 1;
      this.touchId = -1;
      if (this.active) {
        const first: TouchObject = event.touches[0];
        this.touchId = first.id;
        this.startX = first.windowX;
        this.startY = first.windowY;
      }
      return;
    }
    if (event.type === TouchType.Cancel || event.type === TouchType.Up || event.touches.length > 1) {
      this.active = false;
      return;
    }
    if (event.type === TouchType.Move && this.active) {
      for (const touch of event.changedTouches) {
        if (touch.id === this.touchId) {
          // 用窗口坐标，不让 ListItem 位移影响移动距离判断。
          if (Math.abs(touch.windowX - this.startX) > ACCOUNT_LONG_PRESS_SLOP_VP ||
            Math.abs(touch.windowY - this.startY) > ACCOUNT_LONG_PRESS_SLOP_VP) {
            this.active = false;
          }
          break;
        }
      }
    }
  }

  allowsHold(info: GestureInfo): GestureJudgeResult {
    return info.tag === ACCOUNT_LONG_PRESS_TAG && !this.active ?
      GestureJudgeResult.REJECT : GestureJudgeResult.CONTINUE;
  }

  consume(): boolean {
    const allowed: boolean = this.active;
    this.active = false;
    return allowed;
  }
}
// 列表模式卡片：左侧倒计时环 + 品牌图标，右侧站点/账号 + 验证码。
@Component
struct AccountCardView {
  @ObjectLink item: AccountItem;
  @Prop selectionActive: boolean = false;
  onTap: (item: AccountItem) => void = (): void => {};
  onLongPress: (item: AccountItem) => void = (): void => {};

  private hold: StationaryAccountHold = new StationaryAccountHold();

  build() {
    Row({ space: 14 }) {
      Stack() {
        CountdownRingView({ ring: this.item.ring })
        if (this.item.badgeIcon !== null) {
          Row() {
            if (this.item.badgeTint) {
              Image(this.item.badgeIcon)
                .width(22)
                .height(22)
                .fillColor(this.item.badgeColor)
            } else {
              Image(this.item.badgeIcon)
                .width(22)
                .height(22)
            }
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor($r('app.color.card_bg'))
          .justifyContent(FlexAlign.Center)
        } else {
          Text(issuerInitial(this.item.issuer))
            .width(36)
            .height(36)
            .borderRadius(18)
            .backgroundColor($r('app.color.card_bg'))
            .fontColor(issuerColor(this.item.issuer))
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .textAlign(TextAlign.Center)
        }
      }
      .width(48)
      .height(48)

      Column({ space: 4 }) {
        Row({ space: 4 }) {
          if (this.item.pinned) {
            SymbolGlyph($r('sys.symbol.pin_fill'))
              .fontSize(11)
              .fontColor([$r('app.color.accent')])
              .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          }
          Text(this.item.issuer)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.item.account.length > 0 ? '(' + this.item.account + ')' : '')
            .fontSize(12)
            .fontColor($r('app.color.text_tertiary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')

        Text(this.item.displayCode)
          .fontSize(30)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .letterSpacing(0.5)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.selectionActive) {
        SymbolGlyph(this.item.selected ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle'))
          .fontSize(20)
          .fontColor([this.item.selected ? $r('app.color.accent') : $r('app.color.text_quaternary')])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .backgroundColor(this.item.selected ? $r('app.color.selection_bg') : $r('app.color.card_bg'))
    .borderRadius(22)
    .borderWidth(this.item.selected ? 1.5 : 0)
    .borderColor($r('app.color.accent'))
    .onClick(() => {
      this.onTap(this.item);
    })
    .onTouch((event: TouchEvent) => {
      this.hold.observe(event);
    })
    .onGestureJudgeBegin((info: GestureInfo): GestureJudgeResult => {
      return this.hold.allowsHold(info);
    })
    .gesture(
      LongPressGesture({ fingers: 1, repeat: false, duration: ACCOUNT_LONG_PRESS_DURATION })
        .tag(ACCOUNT_LONG_PRESS_TAG)
        .onAction(() => {
          // 达到系统长按确认阈值立即选中，不等松手；滑动已在原始触点阶段淘汰。
          if (this.hold.consume()) {
            this.onLongPress(this.item);
          }
        })
    )
    .accessibilityText(this.item.issuer + (this.item.account.length > 0 ? ' ' + this.item.account : ''))
    .accessibilityDescription(this.item.selected ? t('已选择') : '')
  }
}

// 卡片模式：更紧凑的 2 列布局，底部显示账号和剩余秒数。
@Component
struct GridCardView {
  @ObjectLink item: AccountItem;
  @Prop selectionActive: boolean = false;
  @Prop reserveMore: boolean = false;
  onTap: (item: AccountItem) => void = (): void => {};
  onLongPress: (item: AccountItem) => void = (): void => {};
  private hold: StationaryAccountHold = new StationaryAccountHold();

  build() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        if (this.item.badgeIcon !== null) {
          Row() {
            if (this.item.badgeTint) {
              Image(this.item.badgeIcon)
                .width(17)
                .height(17)
                .fillColor(this.item.badgeColor)
            } else {
              Image(this.item.badgeIcon)
                .width(17)
                .height(17)
            }
          }
          .width(28)
          .height(28)
          .borderRadius(14)
          .backgroundColor($r('app.color.card_bg'))
          .justifyContent(FlexAlign.Center)
        } else {
          Text(issuerInitial(this.item.issuer))
            .width(28)
            .height(28)
            .borderRadius(14)
            .backgroundColor($r('app.color.card_bg'))
            .fontColor(issuerColor(this.item.issuer))
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .textAlign(TextAlign.Center)
        }
        if (this.item.pinned) {
          SymbolGlyph($r('sys.symbol.pin_fill'))
            .fontSize(10)
            .fontColor([$r('app.color.accent')])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        Text(this.item.issuer)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.selectionActive) {
          SymbolGlyph(this.item.selected ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle'))
            .fontSize(18)
            .fontColor([this.item.selected ? $r('app.color.accent') : $r('app.color.text_quaternary')])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
      }
      .width('100%')
      .padding({ right: this.reserveMore ? 36 : 0 })

      Text(this.item.displayCode)
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .letterSpacing(0.5)
        .maxLines(1)

      Row() {
        Text(this.item.account)
          .fontSize(11)
          .fontColor($r('app.color.text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(this.item.remaining + 's')
          .fontSize(11)
          .fontColor($r('app.color.text_tertiary'))
      }
      .width('100%')
    }
    .width('100%')
    // 卡片背景填满固定高度的 GridItem；否则剩余高度会和 rowsGap 叠加。
    .height('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(this.item.selected ? $r('app.color.selection_bg') : $r('app.color.card_bg'))
    .borderRadius(20)
    .borderWidth(this.item.selected ? 1.5 : 0)
    .borderColor($r('app.color.accent'))
    .onClick(() => {
      this.onTap(this.item);
    })
    .onTouch((event: TouchEvent) => {
      this.hold.observe(event);
    })
    .onGestureJudgeBegin((info: GestureInfo): GestureJudgeResult => {
      return this.hold.allowsHold(info);
    })
    .gesture(
      LongPressGesture({ fingers: 1, repeat: false, duration: ACCOUNT_LONG_PRESS_DURATION })
        .tag(ACCOUNT_LONG_PRESS_TAG)
        .onAction(() => {
          // 达到系统长按确认阈值立即选中，不等松手；滑动已在原始触点阶段淘汰。
          if (this.hold.consume()) {
            this.onLongPress(this.item);
          }
        })
    )
    .accessibilityText(this.item.issuer + (this.item.account.length > 0 ? ' ' + this.item.account : ''))
    .accessibilityDescription(this.item.selected ? t('已选择') : '')
  }
}
// 卡片模式的「更多」：原生 Menu，动作与列表滑动一致；作为卡片同级覆盖层，避免点击穿透到复制。
@Component
struct GridMoreButton {
  @ObjectLink item: AccountItem;
  onEdit: (item: AccountItem) => void = (): void => {};
  onTogglePin: (item: AccountItem) => void = (): void => {};
  onDelete: (item: AccountItem) => void = (): void => {};

  private menu(): MenuElement[] {
    return [
      {
        value: t('编辑'),
        action: (): void => {
          this.onEdit(this.item);
        }
      },
      {
        value: this.item.pinned ? t('取消置顶') : t('置顶'),
        action: (): void => {
          this.onTogglePin(this.item);
        }
      },
      {
        value: t('删除'),
        action: (): void => {
          this.onDelete(this.item);
        }
      }
    ];
  }

  build() {
    Row() {
      SymbolGlyph($r('sys.symbol.more'))
        .fontSize(16)
        .fontColor([$r('app.color.text_secondary')])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
    }
    .width(GRID_MORE_HIT_SIZE)
    .height(GRID_MORE_HIT_SIZE)
    .justifyContent(FlexAlign.Center)
    .margin({ top: 6, right: 4 })
    .hitTestBehavior(HitTestMode.Block)
    .bindMenu(this.menu(), moreMenuOptions())
    .accessibilityText(t('更多操作：') + this.item.issuer)
  }
}
/* #endregion */

@Entry
@Component
struct Index {
  /* #region 状态 */
  // 安全区由 EntryAbility 计算后写入 AppStorage；页面只负责让位。
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  @StorageLink('safeLeft') safeLeft: number = 0;
  @StorageLink('safeRight') safeRight: number = 0;
  // Tabs 浮栏宿主的实际宽度（vp）：barModifier 用它把官方浮栏平移到右下角。
  @State barHostWidthVp: number = 0;
  private screenWidthVp: number = 0;
  @StorageLink('tauthhLauncherScanRequest') @Watch('onLauncherWindowOrRequest') scanRequest: boolean = false;
  @StorageLink('tauthhLauncherWindowReady') @Watch('onLauncherWindowOrRequest') windowReady: boolean = false;
  // 展示数据（排序/过滤/分组后的卡片）
  @State items: AccountItem[] = [];
  @State sections: HomeSection[] = [];
  @State keyword: string = '';
  @State showSearch: boolean = false;
  @State viewMode: string = 'list';
  @State selectorDragX: number = 0;
  @State loading: boolean = true;
  @State openingAddAccount: boolean = false;
  @State errorText: string = '';
  // 应用锁状态由 AppLockGate 统一维护：锁定时不构建验证码视图，由 AppLockCover 全屏遮蔽。
  @StorageProp('appLockLocked') @Watch('onAppLockChanged') appLockLocked: boolean = true;
  @State timeWarning: boolean = false;
  @State accountCount: number = 0;
  @State screenshotBlocked: boolean = true;
  @State selectionMode: boolean = false;
  @State selectedIds: string[] = [];
  // 源数据：records/secrets/codes 一一对应；排序不会改变这里的顺序。
  private records: AccountRecord[] = [];
  private secrets: Uint8Array[] = [];
  private codes: string[] = [];
  private lastCounters: number[] = [];
  private pinnedIds: string[] = [];
  private timerId: number = -1;
  private refreshing: boolean = false;
  private activeReloads: number = 0;
  private lockCleanupId: number = -1;
  private homeLoaded: boolean = false;
  private windowObj: window.Window | null = null;
  private pageVisible: boolean = false;
  private viewMotionUntil: number = 0;
  private selectorDragStartMode: string = '';
  private selectorDragReduced: boolean = false;
  private skipSegmentTapUntil: number = 0;
  private pinMutationInFlight: boolean = false;
  private lastPinActionId: string = '';
  private lastPinActionTime: number = 0;
  private tapSuppressId: string = '';
  private tapSuppressUntil: number = 0;
  // 原生 List 的滑动控制器：用于在进入编辑/删除确认/置顶重排前收起已展开的滑动项。
  private listScroller: ListScroller = new ListScroller();
  @Builder
  viewSegment(icon: Resource, label: string, mode: string) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(19)
        .fontColor([this.viewMode === mode ? $r('app.color.text_primary') : $r('app.color.text_secondary')])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
    }
    .width(VIEW_SEGMENT_WIDTH)
    .height(VIEW_SEGMENT_HEIGHT)
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      if (Date.now() >= this.skipSegmentTapUntil) {
        this.switchView(mode);
      }
    })
    .accessibilityText(label)
    .accessibilitySelected(this.viewMode === mode)
  }

  private shouldReduceMotion(): boolean {
    if (deviceInfo.sdkApiVersion >= 23) {
      try {
        return accessibility.isAnimationReduceEnabledSync();
      } catch (err) {
        return false;
      }
    }
    return false;
  }

  private beginSelectorDrag(): void {
    this.selectorDragStartMode = this.viewMode;
    this.selectorDragReduced = this.shouldReduceMotion();
  }

  private updateSelectorDrag(event: GestureEvent): void {
    if (this.selectorDragStartMode.length === 0 || this.selectorDragReduced) {
      return;
    }
    // 只移动高亮块的 transform，不变更胶囊、标题或列表布局。
    const offset: number = Math.round(event.offsetX);
    this.selectorDragX = this.selectorDragStartMode === 'list'
      ? Math.max(0, Math.min(VIEW_SEGMENT_WIDTH, offset))
      : Math.min(0, Math.max(-VIEW_SEGMENT_WIDTH, offset));
  }

  private finishSelectorDrag(event?: GestureEvent): void {
    if (this.selectorDragStartMode.length === 0) {
      return;
    }
    const from: string = this.selectorDragStartMode;
    const reduced: boolean = this.selectorDragReduced;
    this.selectorDragStartMode = '';
    this.skipSegmentTapUntil = Date.now() + VIEW_PAN_TAP_COOLDOWN;
    if (event !== undefined && this.viewMode === from) {
      const direction: number = from === 'list' ? 1 : -1;
      const travel: number = event.offsetX * direction;
      const deliberate: boolean = travel >= VIEW_PAN_COMMIT ||
        (travel >= VIEW_PAN_FLING_MIN && event.velocityX * direction >= VIEW_PAN_FLING_SPEED);
      if (deliberate) {
        this.switchView(from === 'list' ? 'grid' : 'list');
        return;
      }
    }
    if (reduced) {
      this.selectorDragX = 0;
      return;
    }
    this.getUIContext().animateTo({ curve: curves.springMotion(0.30, 0.92) }, () => {
      this.selectorDragX = 0;
    });
  }

  private switchView(mode: string): void {
    if (this.viewMode === mode) {
      return;
    }
    this.closeSwipeActions();
    if (this.shouldReduceMotion()) {
      this.viewMotionUntil = 0;
      this.selectorDragX = 0;
      this.viewMode = mode;
      return;
    }
    this.viewMotionUntil = Date.now() + VIEW_SWITCH_DURATION;
    this.getUIContext().animateTo({ curve: curves.springMotion(0.30, 0.92) }, () => {
      this.selectorDragX = 0;
      this.viewMode = mode;
    });
  }

  private viewEntrance(mode: string): TransitionEffect {
    if (Date.now() >= this.viewMotionUntil) {
      return TransitionEffect.IDENTITY;
    }
    // 仅新视图入场。旧 List/Grid 即时释放，不会在过渡期双挂一套账号卡片。
    return TransitionEffect.asymmetric(
      TransitionEffect.translate({ x: mode === 'grid' ? VIEW_SWITCH_TRAVEL : -VIEW_SWITCH_TRAVEL })
        .combine(TransitionEffect.opacity(0.55))
        .animation({ duration: VIEW_SWITCH_DURATION, curve: Curve.EaseOut }),
      TransitionEffect.IDENTITY.animation({ duration: 0 })
    );
  }

  // 背板使用官方标题栏滚动模糊；真正的 uiMaterial 只放在按钮/视图选择胶囊/Search 胶囊等控件上。
  private buttonSurface: HomeSurfaceModifier =
    new HomeSurfaceModifier($r('app.color.surface_fallback_button'), true);
  private searchSurface: SearchSurfaceModifier =
    new SearchSurfaceModifier($r('app.color.search_bg'));
  /* #endregion */

  /* #region 生命周期与隐私 */
  // 页面创建：登记应用锁清理回调并监听截屏；定时器由解锁状态与页面可见性共同控制。
  aboutToAppear(): void {
    this.initScreenWidth();
    this.timeWarning = !isAutoTimeEnabled();
    this.lockCleanupId = AppLockGate.get().registerCleanup(() => {
      this.onAppBackgrounded();
    });
    this.registerScreenshotGuard();
    this.syncRefreshTimer();
  }

  // gate.onBackground() 在主线程同步调用：先停表、退出选择态，再清空内存中的账号/验证码视图。
  // AppLockCover 会遮蔽画面，但清空展示数据可以保证后台快照与内存里不残留可识别的验证码。
  private lockRevision: number = 0;
  private deleting: boolean = false;

  private onAppBackgrounded(): void {
    this.lockRevision++;
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
    if (this.selectionMode) {
      this.exitSelection();
    }
    this.items = [];
    this.sections = [];
    this.records = [];
    this.secrets = [];
    this.codes = [];
    this.lastCounters = [];
    this.accountCount = 0;
    this.errorText = '';
    this.homeLoaded = false;
  }

  // 解锁且页面可见时才跑 1 秒定时器；锁定、后台、离开页面都停表。
  private syncRefreshTimer(): void {
    const shouldRun: boolean = !this.appLockLocked && this.pageVisible;
    if (shouldRun && this.timerId < 0) {
      this.timerId = setInterval(() => {
        this.tick();
      }, 1000);
    } else if (!shouldRun && this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  // 监听系统截屏事件：仅在“禁止截屏”开启且页面可见时提示用户。
  private async registerScreenshotGuard(): Promise<void> {
    try {
      const win: window.Window = await window.getLastWindow(this.appContext());
      this.windowObj = win;
      win.on('screenshot', () => {
        if (!this.pageVisible || !this.screenshotBlocked) {
          return;
        }
        hilog.info(0x0000, 'tauthh', 'screenshot event received');
        this.showToast(t('已禁止截屏，验证码不会出现在截图里'));
      });
    } catch (err) {
      hilog.error(0x0000, 'tauthh', 'register screenshot guard failed: %{public}s', JSON.stringify(err));
    }
  }

  // 每次回到首页：重读截图设置与账号数据（新增/编辑/导入后立即反映）；普通导航不触发认证。
  onPageShow(): void {
    this.pageVisible = true;
    this.openingAddAccount = false;
    // 从编辑页返回时，确保任何残留的滑开状态先收起，避免卡片停留在偏移位置。
    this.closeSwipeActions();
    this.applyScreenshotSetting();
    this.syncRefreshTimer();
    if (!this.appLockLocked) {
      // 每次回到首页都重读账号（新增/编辑/导入后要立即反映）；锁定时不加载，解锁由 @Watch 补。
      this.homeLoaded = true;
      this.reload();
    }
    this.onLauncherWindowOrRequest();
  }

  // 页面不可见后停表并退出选择模式。
  onPageHide(): void {
    this.pageVisible = false;
    this.syncRefreshTimer();
    if (this.selectionMode) {
      this.exitSelection();
    }
  }

  // 页面销毁：注销应用锁回调，清理定时器和截屏监听，防止泄漏。
  aboutToDisappear(): void {
    if (this.lockCleanupId >= 0) {
      AppLockGate.get().unregisterCleanup(this.lockCleanupId);
      this.lockCleanupId = -1;
    }
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
    if (this.windowObj !== null) {
      try {
        this.windowObj.off('screenshot');
      } catch (err) {
        // ignore
      }
      this.windowObj = null;
    }
  }

  // 选择模式下先退出选择，避免系统返回键直接退出应用；搜索模式下先关搜索。
  onBackPress(): boolean {
    if (this.selectionMode) {
      this.exitSelection();
      return true;
    }
    if (this.showSearch) {
      this.closeSearch();
      return true;
    }
    return false;
  }
  /* #endregion */

  /* #region 应用锁与截图 */
  private appContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  // 禁止截屏是用户可选项；设置页开关关闭后立即恢复系统截图能力。
  // 注意：preferences 读取是异步的，读完要再检查 pageVisible，
  // 否则用户已经跳到设置页时，首页的延迟结果会把窗口隐私又打开。
  private async applyScreenshotSetting(): Promise<void> {
    let blocked: boolean = true;
    try {
      blocked = await isScreenshotBlocked(this.appContext());
    } catch (err) {
      blocked = true;
    }
    if (!this.pageVisible) {
      return;
    }
    this.screenshotBlocked = blocked;
    await setWindowPrivacy(this.appContext(), blocked);
  }

  // 应用锁是唯一的前台门控：锁定时不加载账号、不消费扫码请求，由 AppLockCover 全屏遮蔽。
  private onLauncherWindowOrRequest(): void {
    if (this.appLockLocked) {
      return;
    }
    this.ensureHomeLoaded();
    if (this.windowReady && this.scanRequest) {
      this.requestLauncherScan();
    }
  }

  // 解锁后补加载首页数据并处理等待中的扫码请求；再次锁定则停表、退出选择态。
  private onAppLockChanged(): void {
    this.syncRefreshTimer();
    if (this.appLockLocked) {
      if (this.selectionMode) {
        this.exitSelection();
      }
      return;
    }
    if (!this.pageVisible) {
      return;
    }
    this.ensureHomeLoaded();
    if (this.windowReady && this.scanRequest) {
      this.requestLauncherScan();
    }
  }

  // 首页数据只在解锁后加载一次；再次回到前台不会重复全量读取。
  private ensureHomeLoaded(): void {
    if (this.homeLoaded) {
      return;
    }
    this.homeLoaded = true;
    this.reload();
  }

  // 扫码请求的异步入口：失败只记录日志，不影响页面状态。
  private requestLauncherScan(): void {
    this.handleLauncherScanRequest().catch((err: BusinessError) => {
      hilog.warn(0x0000, 'tauthh', 'launcher scan unlock failed: %{public}s', JSON.stringify(err));
    });
  }

  // 静态快捷方式扫码：只有未锁定或 requestUnlock 成功后才消费并下发；
  // 取消/失败保持遮蔽，请求留在 AppStorage，等下次解锁再处理。
  private async handleLauncherScanRequest(): Promise<void> {
    if (!this.scanRequest || this.appLockLocked || !this.pageVisible || !this.windowReady) {
      return;
    }
    this.ensureHomeLoaded();
    let allowed: boolean = !AppLockGate.get().isLockedNow();
    if (!allowed) {
      allowed = await AppLockGate.get().requestUnlock(t('打开扫一扫'));
    }
    if (!allowed || this.appLockLocked || !this.pageVisible || !this.windowReady) {
      return;
    }
    if (!takeLauncherScanRequest()) {
      return;
    }
    setLauncherScanHandling(true);
    try {
      this.launchNativeScanPage();
    } finally {
      setLauncherScanHandling(false);
    }
  }

  private launchNativeScanPage(): void {
    if (AppStorage.get<boolean>(LAUNCHER_SCAN_ACTIVE) === true ||
      AppLockGate.get().isLockedNow() || !this.windowReady) {
      return;
    }
    const params: LauncherScanRoute = { launcherScan: true };
    AppStorage.setOrCreate(LAUNCHER_SCAN_ACTIVE, true);
    try {
      this.getUIContext().getRouter().pushUrl({ url: 'pages/AddAccount', params: params })
        .catch((err: BusinessError) => {
          AppStorage.setOrCreate(LAUNCHER_SCAN_ACTIVE, false);
          this.showToast(t('无法打开扫一扫，请重试'));
        });
    } catch (err) {
      AppStorage.setOrCreate(LAUNCHER_SCAN_ACTIVE, false);
      this.showToast(t('无法打开扫一扫，请重试'));
    }
  }

  /* #endregion */

  /* #region 数据加载与验证码 */
  // 重新加载账号：Asset Store → records/secrets → 读取排序/置顶设置 → 生成首轮验证码。
  // 失败时保留页面并显示“读取账号失败”，不把用户数据清空。
  private async reload(): Promise<void> {
    this.activeReloads++;
    try {
      const accounts: StoredAccount[] = await loadAllAccounts();
      // 读取期间可能已进入后台/锁定：清理回调已清空展示数据，这里不能再把账号写回内存。
      if (this.appLockLocked || !this.pageVisible) {
        this.homeLoaded = false;
        return;
      }
      const records: AccountRecord[] = [];
      const secrets: Uint8Array[] = [];
      for (let i = 0; i < accounts.length; i++) {
        records.push(accounts[i].record);
        secrets.push(accounts[i].secret);
      }
      this.records = records;
      this.secrets = secrets;
      this.accountCount = records.length;
      await this.loadPinned();
      if (this.appLockLocked || !this.pageVisible) {
        this.homeLoaded = false;
        return;
      }
      const codes: string[] = [];
      const counters: number[] = [];
      for (let i = 0; i < records.length; i++) {
        codes.push('------');
        counters.push(-1);
      }
      this.codes = codes;
      this.lastCounters = counters;
      this.errorText = '';
      await this.refreshCodes(true);
    } catch (err) {
      const error = err as BusinessError;
      this.errorText = t('读取账号失败，请重试');
      // 允许下次回到前台/解锁时重试，而不是永久停在空列表。
      this.homeLoaded = false;
    } finally {
      this.activeReloads--;
    }
    this.loading = false;
    this.maybePromptBackup();
  }

  // 读取置顶偏好，并清理已不存在账号的置顶记录（不阻塞页面）。
  private async loadPinned(): Promise<void> {
    try {
      this.pinnedIds = await loadPinnedIds(this.appContext());
    } catch (err) {
      this.pinnedIds = [];
      return;
    }
    const valid: string[] = [];
    for (let i = 0; i < this.pinnedIds.length; i++) {
      const id: string = this.pinnedIds[i];
      for (let j = 0; j < this.records.length; j++) {
        if (this.records[j].id === id) {
          valid.push(id);
          break;
        }
      }
    }
    if (valid.length !== this.pinnedIds.length) {
      this.pinnedIds = valid;
      try {
        await savePinnedIds(this.appContext(), this.pinnedIds);
      } catch (err) {
        hilog.warn(0x0000, 'tauthh', 'save pruned pins failed');
      }
    }
  }

  // 首次有账号且从未备份时提醒一次；用户选择“稍后”后不再反复弹。
  private async maybePromptBackup(): Promise<void> {
    if (this.records.length === 0 || this.appLockLocked || !this.pageVisible) {
      return;
    }
    try {
      const prompted: boolean = await isBackupPrompted(this.appContext());
      if (prompted) {
        return;
      }
      const last: number = await getLastBackupAt(this.appContext());
      if (last > 0) {
        return;
      }
      await setBackupPrompted(this.appContext());
      const options: AlertDialogParamWithButtons = {
        title: t('备份提醒'),
        message: t('验证码只存在本机，手机丢失或重装将无法恢复。建议现在导出一份加密备份。'),
        autoCancel: true,
        primaryButton: {
          value: t('稍后'),
          action: () => {
          }
        },
        secondaryButton: {
          value: t('去备份'),
          fontColor: $r('app.color.accent'),
          action: () => {
            this.pushPage('pages/Settings');
          }
        }
      };
      showHomeAlert(this.getUIContext(), options);
    } catch (err) {
      // 提醒失败不影响使用
    }
  }

  // 1 秒定时器入口：只有存在账号且当前没有刷新时才计算。
  private async tick(): Promise<void> {
    // 页面不可见时不做 OTP 刷新/分组重建，回到首页时由 onPageShow 的 reload 统一补算。
    if (this.refreshing || this.activeReloads > 0 || this.openingAddAccount ||
      this.records.length === 0 || !this.pageVisible || this.appLockLocked) {
      return;
    }
    await this.refreshCodes(false);
  }

  // 刷新验证码。
  // - force=true：账号列表变化/页面首次加载，全部重算；
  // - force=false：每秒 tick，同一 TOTP 周期内直接复用旧码，减少 HMAC 计算。
  private async refreshCodes(force: boolean): Promise<void> {
    if (this.refreshing) {
      return;
    }
    this.refreshing = true;
    try {
      const now: number = Date.now();
      const newCodes: string[] = [];
      const newCounters: number[] = [];
      const updatedCodes: Map<string, string> = new Map<string, string>();
      for (let i = 0; i < this.records.length; i++) {
        const record: AccountRecord = this.records[i];
        const counter: number = totpCounter(now, record.period);
        newCounters.push(counter);
        if (!force && this.lastCounters[i] === counter && this.codes[i] !== undefined) {
          newCodes.push(this.codes[i]);
        } else {
          const config: OtpConfig = {
            secret: this.secrets[i],
            algorithm: record.algorithm,
            digits: record.digits,
            period: record.period
          };
          const code: string = await generateTOTP(config, now, deviceHmac);
          newCodes.push(code);
          if (!force && this.codes[i] !== code) {
            updatedCodes.set(record.id, code);
          }
        }
      }
      // 计算期间可能已进入后台/锁定：清理回调已清空验证码，不能再用旧循环结果写回。
      if (this.appLockLocked || !this.pageVisible) {
        return;
      }
      this.codes = newCodes;
      this.lastCounters = newCounters;
      if (force) {
        this.rebuild(now);
      } else {
        // 换码只改变已有卡片的字段，不重新做分组和索引，也就不会重置滑动行。
        this.updateCountdown(now, updatedCodes);
      }
    } catch (err) {
      this.errorText = t('生成验证码失败，请检查系统时间');
    } finally {
      this.refreshing = false;
    }
  }
  /* #endregion */

  /* #region 排序、分组与列表重建 */
  // 把 6/7 位验证码显示成 3+3，8 位显示成 4+4，方便阅读。
  private formatCode(code: string): string {
    if (code.length === 6) {
      return code.substring(0, 3) + ' ' + code.substring(3);
    }
    if (code.length === 7) {
      return code.substring(0, 3) + ' ' + code.substring(3);
    }
    if (code.length === 8) {
      return code.substring(0, 4) + ' ' + code.substring(4);
    }
    return code;
  }

  // 生成展示列表：过滤 → 置顶/站点分组 → 稳定排序 → 复用 AccountItem → 更新验证码/倒计时/品牌图标。
  // 复用实例是为了让 @ObjectLink 继续工作，避免每秒重建整张卡片导致倒计时闪烁。
  private rebuild(now: number): void {
    const existing: Map<string, AccountItem> = new Map<string, AccountItem>();
    for (let i = 0; i < this.items.length; i++) {
      existing.set(this.items[i].id, this.items[i]);
    }
    const codeIndex: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < this.records.length; i++) {
      codeIndex.set(this.records[i].id, i);
    }

    const groups: HomeGroup<AccountRecord>[] = groupAccountsForHome(
      this.records,
      this.pinnedIds,
      'issuer',
      this.keyword
    );
    const flat: AccountItem[] = [];
    const sections: HomeSection[] = [];

    for (let g = 0; g < groups.length; g++) {
      const group: HomeGroup<AccountRecord> = groups[g];
      const section: HomeSection = new HomeSection();
      section.key = group.key;
      section.title = group.pinned ? t('已置顶') : group.title;
      section.pinned = group.pinned;

      for (let k = 0; k < group.accounts.length; k++) {
        const record: AccountRecord = group.accounts[k];
        const found: AccountItem | undefined = existing.get(record.id);
        const item: AccountItem = found !== undefined ? found : new AccountItem();
        const index: number | undefined = codeIndex.get(record.id);
        const sourceIndex: number = index !== undefined ? index : -1;
        const code: string = sourceIndex >= 0 && this.codes[sourceIndex] !== undefined
          ? this.codes[sourceIndex] : '------';
        item.id = record.id;
        item.issuer = record.issuer.length > 0 ? record.issuer : record.account;
        item.account = record.issuer.length > 0 ? record.account : '';
        item.code = code;
        item.displayCode = this.formatCode(code);
        item.period = record.period;
        item.remaining = secondsRemaining(now, record.period);
        item.ring.total = record.period;
        item.ring.value = item.remaining;
        item.pinned = group.pinned;
        item.selected = this.selectionMode && this.isSelectedId(record.id);
        let badge: BrandBadge | null = brandBadgeByKey(record.iconKey);
        if (badge === null) {
          badge = brandBadgeFor(record.issuer, record.account);
        }
        if (badge !== null) {
          item.badgeIcon = badge.icon;
          item.badgeColor = badge.color;
          item.badgeTint = badge.tint;
        } else {
          item.badgeIcon = null;
          item.badgeColor = '';
          item.badgeTint = true;
        }
        section.items.push(item);
        flat.push(item);
      }
      let signature: string = section.key + '|' + section.title + '|' +
        (section.pinned ? '1' : '0') + '|' + (this.selectionMode ? '1' : '0');
      for (let s = 0; s < section.items.length; s++) {
        signature = signature + '|' + section.items[s].id;
      }
      section.signature = signature;
      sections.push(section);
    }

    this.items = flat;
    this.sections = sections;
    this.pruneSelection();
  }

  // 每秒只更新变化的字段：环由原生 Progress 补间，换码也无需重排 items/sections。
  private updateCountdown(now: number, updatedCodes: Map<string, string>): void {
    for (let i = 0; i < this.items.length; i++) {
      const item: AccountItem = this.items[i];
      const updated: string | undefined = updatedCodes.get(item.id);
      if (updated !== undefined) {
        item.code = updated;
        item.displayCode = this.formatCode(updated);
      }
      const remaining: number = secondsRemaining(now, item.period);
      if (item.remaining !== remaining) {
        item.remaining = remaining;
        item.ring.value = remaining;
      }
    }
  }

  private isSelectedId(id: string): boolean {
    return this.selectedIds.indexOf(id) >= 0;
  }

  // 搜索/刷新后，选中集合里已经不可见的 id 要丢弃，避免“删除隐藏账号”。
  private pruneSelection(): void {
    if (!this.selectionMode) {
      if (this.selectedIds.length > 0) {
        this.selectedIds = [];
      }
      return;
    }
    const visible: Set<string> = new Set<string>();
    for (let i = 0; i < this.items.length; i++) {
      visible.add(this.items[i].id);
    }
    const kept: string[] = [];
    for (let i = 0; i < this.selectedIds.length; i++) {
      if (visible.has(this.selectedIds[i])) {
        kept.push(this.selectedIds[i]);
      }
    }
    if (kept.length !== this.selectedIds.length) {
      this.selectedIds = kept;
    }
  }

  private applySelectionFlags(): void {
    // 选中边框/背景做短过渡；不改变布局尺寸。
    this.getUIContext().animateTo({ duration: MOTION_DURATION, curve: Curve.EaseOut }, () => {
      for (let i = 0; i < this.items.length; i++) {
        this.items[i].selected = this.selectionMode && this.isSelectedId(this.items[i].id);
      }
    });
  }
  /* #endregion */

  /* #region 选择模式 */
  private handleTap(item: AccountItem): void {
    if (this.appLockLocked) {
      return;
    }
    // 即时长按选中后，若原生端再派发同一触点的 click，不能撤销刚才的选中。
    if (this.tapSuppressId === item.id && Date.now() < this.tapSuppressUntil) {
      this.tapSuppressId = '';
      return;
    }
    if (this.selectionMode) {
      this.toggleSelected(item.id);
      return;
    }
    this.copyCode(item);
  }

  // 长按：两个视图都进入选择模式；已经在选择模式时切换该项。
  private handleLongPress(item: AccountItem): void {
    if (this.appLockLocked) {
      return;
    }
    this.tapSuppressId = item.id;
    this.tapSuppressUntil = Date.now() + TAP_SUPPRESS_MS;
    if (!this.selectionMode) {
      // 进入选择模式前先收起列表滑动项，避免旧偏移在重建后残留。
      this.closeSwipeActions();
      this.selectionMode = true;
      if (!this.isSelectedId(item.id)) {
        this.selectedIds = this.selectedIds.concat([item.id]);
      }
      // 选择模式会改变列表的滑动分支与卡片选择态，重建分组以更新 ForEach key。
      this.rebuild(Date.now());
      return;
    }
    this.toggleSelected(item.id);
  }

  private toggleSelected(id: string): void {
    if (!this.selectionMode) {
      return;
    }
    const index: number = this.selectedIds.indexOf(id);
    const next: string[] = [];
    if (index >= 0) {
      for (let i = 0; i < this.selectedIds.length; i++) {
        if (i !== index) {
          next.push(this.selectedIds[i]);
        }
      }
    } else {
      for (let i = 0; i < this.selectedIds.length; i++) {
        next.push(this.selectedIds[i]);
      }
      next.push(id);
    }
    this.selectedIds = next;
    this.applySelectionFlags();
  }

  private allVisibleSelected(): boolean {
    if (this.items.length === 0) {
      return false;
    }
    for (let i = 0; i < this.items.length; i++) {
      if (!this.isSelectedId(this.items[i].id)) {
        return false;
      }
    }
    return true;
  }

  // 只全选当前过滤后可见的账号；已经全选时再点一次取消全选。
  private selectAllVisible(): void {
    if (this.items.length === 0) {
      return;
    }
    if (this.allVisibleSelected()) {
      this.selectedIds = [];
    } else {
      const next: string[] = [];
      for (let i = 0; i < this.items.length; i++) {
        next.push(this.items[i].id);
      }
      this.selectedIds = next;
    }
    this.applySelectionFlags();
  }

  private exitSelection(): void {
    this.selectionMode = false;
    this.selectedIds = [];
    // 让分组 key 变回非选择态，恢复列表滑动与卡片布局。
    this.rebuild(Date.now());
  }
  /* #endregion */

  /* #region 账号操作 */
  // 复制验证码到系统剪贴板；标记 LOCALDEVICE，避免被跨设备同步。
  private async copyCode(item: AccountItem): Promise<void> {
    if (this.selectionMode || this.appLockLocked) {
      return;
    }
    try {
      copySensitiveText(item.code);
      // 统一文案：不把验证码本身显示在任何提示里。
      this.showToast(t('已复制验证码'));
    } catch (err) {
      this.showToast(t('复制失败'));
    }
  }

  // 原生 ListScroller 收起所有展开的滑动项。编辑/删除确认/置顶重排前调用，
  // 让 ListItem 的滑动状态在页面切换或重新分组前回到关闭态。
  private closeSwipeActions(): void {
    try {
      this.listScroller.closeAllSwipeActions();
    } catch (err) {
      // 当前可能是卡片视图或列表尚未绑定控制器；这里只是尽力恢复布局，不影响后续操作。
      const error = err as BusinessError;
      hilog.debug(0x0000, 'tauthh', 'close swipe actions skipped: %{public}s', JSON.stringify(error));
    }
  }

  // 通过全局 AppStorage 把账号 id 传给 EditAccount 页面（路由参数保持简单）。
  private openEdit(id: string): void {
    this.closeSwipeActions();
    AppStorage.setOrCreate<string>('tauthh_editing_id', id);
    this.pushPage('pages/EditAccount');
  }

  private displayName(item: AccountItem): string {
    return item.account.length > 0 ? item.issuer + ' (' + item.account + ')' : item.issuer;
  }

  // 删除前二次确认；单账号与批量删除都走这里。
  private confirmDeleteAccount(item: AccountItem): void {
    if (this.appLockLocked || this.deleting) return;
    // 先收起滑动项：无论用户确认还是取消，返回时卡片都应恢复完整宽度。
    this.closeSwipeActions();
    const ids: string[] = [item.id];
    const options: AlertDialogParamWithButtons = {
      title: t('删除账号'),
      message: t('确认删除该账号？删除后需重新扫码或手动添加。'),
      autoCancel: true,
      primaryButton: {
        value: t('取消'),
        action: () => {
        }
      },
      secondaryButton: {
        value: t('删除'),
        fontColor: $r('app.color.danger'),
        action: () => {
          this.removeAccounts(ids);
        }
      }
    };
    showHomeAlert(this.getUIContext(), options);
  }

  // 选择模式右上角删除：确认后批量删除；0 个选中时不弹窗。
  private confirmDeleteSelected(): void {
    if (this.selectedIds.length === 0 || this.appLockLocked || this.deleting) {
      return;
    }
    const ids: string[] = [];
    for (let i = 0; i < this.selectedIds.length; i++) {
      ids.push(this.selectedIds[i]);
    }
    const options: AlertDialogParamWithButtons = {
      title: t('删除账号'),
      message: t('确认删除选中的 ') + ids.length + t(' 个账号？删除后需重新扫码或手动添加。'),
      autoCancel: true,
      primaryButton: {
        value: t('取消'),
        action: () => {
        }
      },
      secondaryButton: {
        value: t('删除'),
        fontColor: $r('app.color.danger'),
        action: () => {
          this.removeAccounts(ids);
        }
      }
    };
    showHomeAlert(this.getUIContext(), options);
  }

  // 删除账号：单条失败不阻塞其它账号；随后清理置顶记录并重新加载。
  private async removeAccounts(ids: string[]): Promise<void> {
    if (this.appLockLocked || this.deleting || !this.pageVisible) return;
    const revision: number = this.lockRevision;
    this.deleting = true;
    try {
      let removed: number = 0;
      let failed: number = 0;
      const removedIds: string[] = [];
      for (let i = 0; i < ids.length; i++) {
        if (this.appLockLocked || !this.pageVisible || revision !== this.lockRevision) break;
        try {
          await deleteAccount(ids[i]);
          removed = removed + 1;
          removedIds.push(ids[i]);
        } catch (err) {
          failed = failed + 1;
        }
      }
      const nextPins: string[] = removePinnedIds(this.pinnedIds, removedIds);
      if (nextPins.length !== this.pinnedIds.length) {
        this.pinnedIds = nextPins;
        try {
          await savePinnedIds(this.appContext(), this.pinnedIds);
        } catch (err) {
          hilog.warn(0x0000, 'tauthh', 'save pins after delete failed');
        }
      }
      if (this.appLockLocked || !this.pageVisible || revision !== this.lockRevision) return;
      this.exitSelection();
      await this.reload();
      if (this.appLockLocked || revision !== this.lockRevision) return;
      if (failed === 0) {
        this.showToast(removed > 1 ? t('已删除 ') + removed + t(' 个账号') : t('已删除'));
      } else {
        this.showToast(t('有 ') + failed + t(' 个账号删除失败'));
      }
    } finally {
      this.deleting = false;
    }
  }

  // 等原生滑出车道先收回，再改变分组；同步重建会立刻销毁仍在回弹的 ListItem。
  private waitForPinSwipeCollapse(): Promise<void> {
    const minDuration: number = this.shouldReduceMotion() ? 0 : SWIPE_PIN_COLLAPSE_MIN;
    const startedAt: number = Date.now();
    return new Promise<void>((resolve: () => void) => {
      let finished: boolean = false;
      let deadline: number = -1;
      const finish = (): void => {
        if (finished) {
          return;
        }
        finished = true;
        if (deadline >= 0) {
          clearTimeout(deadline);
        }
        const remaining: number = minDuration - (Date.now() - startedAt);
        if (remaining > 0) {
          setTimeout(resolve, remaining);
        } else {
          resolve();
        }
      };
      // 完整长滑的 onAction 可能仍在手势结束回调里：先让 ArkUI 完成本次状态提交。
      deadline = setTimeout(finish, SWIPE_PIN_COLLAPSE_TIMEOUT);
      setTimeout(() => {
        try {
          this.listScroller.closeAllSwipeActions({ onFinish: finish });
        } catch (_) {
          finish();
        }
      }, 0);
    });
  }

  // 置顶/取消置顶：收回后乐观更新，保存失败则回滚。
  private async togglePin(item: AccountItem, fromSwipe: boolean = false): Promise<void> {
    const now: number = Date.now();
    if (this.selectionMode || this.pinMutationInFlight ||
      (this.lastPinActionId === item.id && now - this.lastPinActionTime < SWIPE_PIN_REPEAT_GUARD)) {
      return;
    }
    this.pinMutationInFlight = true;
    this.lastPinActionId = item.id;
    this.lastPinActionTime = now;
    if (fromSwipe) {
      await this.waitForPinSwipeCollapse();
    }
    const wasPinned: boolean = this.pinnedIds.indexOf(item.id) >= 0;
    const previous: string[] = [];
    for (let i = 0; i < this.pinnedIds.length; i++) {
      previous.push(this.pinnedIds[i]);
    }
    this.pinnedIds = togglePinnedId(this.pinnedIds, item.id);
    this.rebuild(Date.now());
    try {
      await savePinnedIds(this.appContext(), this.pinnedIds);
    } catch (err) {
      this.pinnedIds = previous;
      this.rebuild(Date.now());
      this.showToast(t('保存置顶状态失败'));
      return;
    } finally {
      this.pinMutationInFlight = false;
    }
    this.showToast(wasPinned ? t('已取消置顶') : t('已置顶'));
  }
  /* #endregion */

  /* #region 视图切换与 UI 构建器 */
  // 搜索按钮：展开原生 Search 栏；关闭时清空关键词并恢复完整列表。
  private toggleSearch(): void {
    if (this.selectionMode) {
      return;
    }
    this.showSearch = !this.showSearch;
    if (!this.showSearch && this.keyword.length > 0) {
      this.keyword = '';
      this.rebuild(Date.now());
    }
  }

  private closeSearch(): void {
    this.showSearch = false;
    if (this.keyword.length > 0) {
      this.keyword = '';
      this.rebuild(Date.now());
    }
  }

  private titleOptions(): NavigationTitleOptions {
    // Navigation 标题栏滚动模糊仅 API 26+ 存在；外层 sdkApiVersion 保证旧设备不执行。
    if (deviceInfo.sdkApiVersion >= 26) {
      // 内层字面量 apiAvailable 用于消除编译期 API 兼容性告警。
      if (deviceInfo.apiAvailable('26.0.0')) {
        // 注意：NavigationTitleOptions 一旦设置 backgroundColor 会覆盖 scroll blur，
        // 因此 API 26 分支不设置 backgroundColor，让标题栏滚动模糊生效。
        return {
          barStyle: BarStyle.STACK,
          // 延用真机上已验证的系统渐进预设，内容仍从 STACK 标题栏背面滚过。
          scrollEffectOptions: { scrollEffectType: ScrollEffectType.GRADUAL_BLUR }
        };
      }
    }
    // API 20~25 无标题栏滚动模糊：标题栏使用半透明纯色 fallback；控件仍有各自纯色 fallback。
    return {
      barStyle: BarStyle.STACK,
      backgroundColor: $r('app.color.surface_fallback_top')
    };
  }

  private pageLeft(): number {
    return 16 + (this.safeLeft > 0 ? this.safeLeft : 0);
  }

  private pageRight(): number {
    return 16 + (this.safeRight > 0 ? this.safeRight : 0);
  }

  // 页面创建时先取整窗宽度（vp），让首帧浮栏就在右侧；Tabs 首次布局后由 onAreaChange 校正。
  private initScreenWidth(): void {
    try {
      const d = display.getDefaultDisplaySync();
      if (d.densityPixels > 0) {
        this.screenWidthVp = d.width / d.densityPixels;
        this.barHostWidthVp = this.screenWidthVp;
      }
    } catch (err) {
      hilog.debug(0x0000, 'tauthh', 'read display width failed: %{public}s', JSON.stringify(err));
    }
  }

  private titleBarHeight(): number {
    return TOP_BAR_HEIGHT + (this.safeTop > 0 ? this.safeTop : 0);
  }

  private contentTopInset(): number {
    return this.titleBarHeight() + TOP_CONTENT_GAP;
  }

  // 底部添加按钮只在正常浏览态出现；选择态、搜索态、锁屏态都不留它的空档。
  private isBottomAddVisible(): boolean {
    return !this.appLockLocked && !this.selectionMode && !this.showSearch;
  }

  private bottomSafeInset(): number {
    return Math.max(0, this.safeBottom);
  }

  private bottomAddMargin(): number {
    return this.bottomSafeInset() + BOTTOM_ADD_BUTTON_MARGIN;
  }

  private scrollFooterHeight(siblingGap: number): number {
    if (!this.isBottomAddVisible()) {
      // 选择态、搜索态原有安全区不变，不留浮动按钮的额外空间。
      return this.bottomSafeInset() + TOP_CONTENT_GAP;
    }
    // List 与 Grid 会在最后一张卡片和占位项之间自动加间距，扣掉它才是实际 20vp。
    return this.bottomAddMargin() + BOTTOM_ADD_BUTTON_SIZE + BOTTOM_ADD_CONTENT_GAP - siblingGap;
  }

  private centeredStateBottomInset(): number {
    return this.isBottomAddVisible()
      ? this.bottomAddMargin() + BOTTOM_ADD_BUTTON_SIZE + CENTERED_STATE_BOTTOM_PADDING
      : this.bottomSafeInset() + TOP_CONTENT_GAP;
  }

  // 顶部提示条会占用列表起始位置；列表本身仍然铺满全屏，滚动内容从材质栏下方开始。
  private bannerHeight(): number {
    let height: number = 0;
    if (this.timeWarning && !this.appLockLocked) {
      height = height + 44;
    }
    if (this.errorText.length > 0) {
      height = height + 26;
    }
    return height;
  }

  private showToast(message: string): void {
    showHomeToast(this.getUIContext().getPromptAction(), message);
  }

  // 通过 UIContext 路由，避免旧的全局 router（API 26 已提示废弃）。
  private pushPage(url: string): void {
    try {
      this.getUIContext().getRouter().pushUrl({ url: url }).catch((err: BusinessError) => {
        hilog.warn(0x0000, 'tauthh', 'push page failed: %{public}s', JSON.stringify(err));
      });
    } catch (err) {
      hilog.warn(0x0000, 'tauthh', 'push page threw: %{public}s', JSON.stringify(err));
    }
  }

  // 圆形图标按钮：尺寸/图标大小可变；材质由 HomeSurfaceModifier 统一处理。
  @Builder
  glassIconButton(icon: Resource, label: string, action: () => void, size: number, iconSize: number,
    iconColor: ResourceColor) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(iconSize)
        .fontColor([iconColor])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
    }
    .width(size)
    .height(size)
    .borderRadius(size / 2)
    .justifyContent(FlexAlign.Center)
    .clip(true)
    .attributeModifier(this.buttonSurface)
    .onClick(action)
    .accessibilityText(label)
  }

  // 顶部栏：背板由 Navigation 滚动模糊负责；设置（左）/ 视图切换（中）/ 搜索（右）控件各自使用 uiMaterial。
  @LocalBuilder
  normalTopBar() {
    Row() {
      this.glassIconButton($r('sys.symbol.gearshape'), t('设置'), () => {
        this.pushPage('pages/Settings');
      }, TITLE_CONTROL_SIZE, TITLE_CONTROL_ICON_SIZE, $r('app.color.text_primary'))
      Blank()
      Row() {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(VIEW_SEGMENT_WIDTH)
            .height(VIEW_SEGMENT_HEIGHT)
            .borderRadius(VIEW_SEGMENT_HEIGHT / 2)
            .backgroundColor($r('app.color.view_segment_selected'))
            .translate({ x: (this.viewMode === 'grid' ? 1 : -1) * VIEW_SEGMENT_WIDTH / 2 +
              this.selectorDragX })
            .hitTestBehavior(HitTestMode.None)
          Row() {
            // 只显示图标；动作名称保留给屏幕朗读，不绘制视图标题。
            this.viewSegment($r('sys.symbol.list_bullet'), t('切换到列表'), 'list')
            this.viewSegment($r('sys.symbol.square_grid_2x2'), t('切换到卡片'), 'grid')
          }
          .width(VIEW_SEGMENT_WIDTH * 2)
          .height(VIEW_SEGMENT_HEIGHT)
          .alignItems(VerticalAlign.Center)
        }
        .width(VIEW_SEGMENT_WIDTH * 2)
        .height(VIEW_SEGMENT_HEIGHT)
      }
      .width(VIEW_CAPSULE_WIDTH)
      .height(TITLE_CONTROL_SIZE)
      .alignItems(VerticalAlign.Center)
      .justifyContent(FlexAlign.Center)
      .borderRadius(TITLE_CONTROL_SIZE / 2)
      .clip(true)
      .attributeModifier(this.buttonSurface)
      .accessibilityGroup(false)
      .gesture(
        PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: VIEW_PAN_DISTANCE })
          .onActionStart(() => { this.beginSelectorDrag(); })
          .onActionUpdate((event: GestureEvent) => { this.updateSelectorDrag(event); })
          .onActionEnd((event: GestureEvent) => { this.finishSelectorDrag(event); })
          .onActionCancel(() => { this.finishSelectorDrag(); })
      )
      Blank()
      this.glassIconButton($r('sys.symbol.magnifyingglass'), t('搜索'), () => {
        this.toggleSearch();
      }, TITLE_CONTROL_SIZE, TITLE_CONTROL_ICON_SIZE, $r('app.color.text_primary'))
    }
    .width('100%')
    .height(this.titleBarHeight())
    .padding({ top: this.safeTop, left: this.pageLeft(), right: this.pageRight() })
    .alignItems(VerticalAlign.Center)
    .transition(TransitionEffect.OPACITY.animation({ duration: MOTION_DURATION, curve: Curve.EaseOut }))
  }

  // 搜索态：隐藏设置，用原生 Search；右侧关闭。
  @LocalBuilder
  searchTopBar() {
    Row({ space: 8 }) {
      Search({ value: this.keyword, placeholder: t('搜索站点或账号') })
        .layoutWeight(1)
        .height(40)
        .borderRadius(20)
        .clip(true)
        // 原生 Search 自己承载 API 26 沉浸材质；旧版本由 modifier 回退到 search_bg。
        .attributeModifier(this.searchSurface)
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary'))
        .placeholderFont({ size: 14 })
        .textFont({ size: 14 })
        .defaultFocus(true)
        .onChange((value: string) => {
          this.keyword = value;
          this.rebuild(Date.now());
        })
      this.glassIconButton($r('sys.symbol.xmark'), t('关闭搜索'), () => {
        this.closeSearch();
      }, 44, 18, $r('app.color.text_primary'))
    }
    .width('100%')
    .height(this.titleBarHeight())
    .padding({ top: this.safeTop, left: this.pageLeft(), right: this.pageRight() })
    .alignItems(VerticalAlign.Center)
    .transition(TransitionEffect.OPACITY.animation({ duration: MOTION_DURATION, curve: Curve.EaseOut }))
  }

  // 和两侧图标控件用同一 Row 材质，不叠 Button 的系统灰色背板。
  @Builder
  selectAllChip() {
    Row() {
      Text(this.allVisibleSelected() ? t('取消全选') : t('全选'))
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .maxLines(1)
        .hitTestBehavior(HitTestMode.None)
        .accessibilityLevel('no')
    }
    .height(TITLE_CONTROL_SIZE)
    .constraintSize({ minWidth: TITLE_CONTROL_SIZE })
    .padding({ left: 14, right: 14 })
    .alignItems(VerticalAlign.Center)
    .justifyContent(FlexAlign.Center)
    .borderRadius(TITLE_CONTROL_SIZE / 2)
    .clip(true)
    .attributeModifier(this.buttonSurface)
    .enabled(this.items.length > 0)
    .focusable(true)
    .onClick(() => {
      this.selectAllVisible();
    })
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.allVisibleSelected() ? t('取消全选') : t('全选'))
  }

  // 左侧退出，居中显示数量，右侧并列全选/取消全选与删除。
  @LocalBuilder
  selectionTopBar() {
    Row() {
      Stack({ alignContent: Alignment.Center }) {
        Text(t('已选 ') + this.selectedIds.length + t(' 项'))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .hitTestBehavior(HitTestMode.None)
        Row({ space: 8 }) {
          this.glassIconButton($r('sys.symbol.xmark'), t('退出选择'), () => {
            this.exitSelection();
          }, 44, 18, $r('app.color.text_primary'))
          Blank()
          this.selectAllChip()
          this.glassIconButton(
            $r('sys.symbol.trash'), t('删除已选账号'),
            () => { this.confirmDeleteSelected(); },
            44, 20, this.selectedIds.length > 0 ? $r('app.color.danger') : $r('app.color.text_quaternary')
          )
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height(this.titleBarHeight())
    .padding({ top: this.safeTop, left: this.pageLeft(), right: this.pageRight() })
    .transition(TransitionEffect.OPACITY.animation({ duration: MOTION_DURATION, curve: Curve.EaseOut }))
  }

  // NavigationCustomTitle 的 builder 必须使用 @LocalBuilder，保证 this 仍指向页面组件。
  @LocalBuilder
  topBar() {
    if (this.selectionMode) {
      this.selectionTopBar();
    } else if (this.showSearch) {
      this.searchTopBar();
    } else {
      this.normalTopBar();
    }
  }

  // 官方浮栏默认在 Tabs 内水平居中；barModifier 的通用 offset 把它平移到右侧：
  // 位移 = 宿主宽度/2 - 按钮宽度/2 - 右侧实际安全边距（与卡片右边对齐）。
  private addButtonShiftX(): number {
    const hostWidth: number = this.barHostWidthVp > 0 ? this.barHostWidthVp : this.screenWidthVp;
    if (hostWidth <= 0) {
      return 0;
    }
    return hostWidth / 2 - BOTTOM_ADD_BUTTON_SIZE / 2 - this.pageRight();
  }

  private bottomAddBarModifier(): BottomAddBarModifier {
    return new BottomAddBarModifier(this.addButtonShiftX());
  }

  // 官方沉浸宿主：Tabs 底部浮动栏 + 自定义 action builder，只放一个紧凑的 + 图标。
  // 正常浏览态挂栏；选择态/搜索态把栏整体推出屏幕，不残留、不拦截触摸。
  private bottomBarStyle(): FloatingTabBarStyle {
    const bottomSafe: number = this.bottomSafeInset();
    if (!this.isBottomAddVisible()) {
      const hiddenWidth: FloatingTabBarWidth = {
        smallBarWidth: 0,
        mediumBarWidth: 0,
        largeBarWidth: 0
      };
      return {
        barWidth: hiddenWidth,
        barBottomMargin: -(bottomSafe + BOTTOM_ADD_HIDE_OFFSET),
        maskColor: '#00000000'
      };
    }
    const barWidth: FloatingTabBarWidth = {
      smallBarWidth: BOTTOM_ADD_BUTTON_SIZE,
      mediumBarWidth: BOTTOM_ADD_BUTTON_SIZE,
      largeBarWidth: BOTTOM_ADD_BUTTON_SIZE
    };
    const barBottomMargin: number = this.bottomAddMargin();
    // 沉浸材质只在 API 26+ 且设备支持时挂载；旧设备用系统默认浮层，不伪造模糊。
    if (deviceInfo.sdkApiVersion >= MATERIAL_API_VERSION) {
      // 内层字面量 apiAvailable 用于消除编译期 API 兼容性告警，同时保证只在 26+ 执行。
      if (deviceInfo.apiAvailable('26.0.0')) {
        if (uiMaterial.isImmersiveMaterialSupported()) {
          try {
            return {
              barWidth: barWidth,
              barBottomMargin: barBottomMargin,
              maskColor: '#00000000',
              systemMaterial: new uiMaterial.ImmersiveMaterial({
                // 与顶部 HomeSurfaceModifier 的设置/搜索按钮保持同款原生材质。
                style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
                interactive: true,
                lightEffect: {},
                applyShadow: false
              })
            };
          } catch (err) {
            hilog.debug(0x0000, 'tauthh', 'bottom bar material fallback: %{public}s', JSON.stringify(err));
          }
        }
      }
    }
    return {
      barWidth: barWidth,
      barBottomMargin: barBottomMargin,
      maskColor: '#00000000'
    };
  }

  // 加号本身是原生按钮，按下即有系统反馈；不等待首页刷新，也不重复压入路由。
  private async openAddAccount(): Promise<void> {
    if (this.openingAddAccount || !this.pageVisible || !this.isBottomAddVisible()) {
      return;
    }
    this.openingAddAccount = true;
    const startedAt: number = Date.now();
    try {
      await this.getUIContext().getRouter().pushUrl({ url: 'pages/AddAccount' });
      hilog.debug(0x0000, 'tauthh', 'add-account route completed in %{public}d ms', Date.now() - startedAt);
      // 成功后等首页再次 onPageShow 解开按键，避免转场期间叠加第二个添加页。
    } catch (err) {
      this.openingAddAccount = false;
      hilog.warn(0x0000, 'tauthh', 'add-account route failed: %{public}d', (err as BusinessError).code);
      if (this.pageVisible && this.isBottomAddVisible()) {
        this.showToast(t('无法打开添加账号，请重试'));
      }
    }
  }

  @Builder
  addAccountButtonContent() {
    if (this.openingAddAccount) {
      LoadingProgress()
        .width(BOTTOM_ADD_SYMBOL_SIZE)
        .height(BOTTOM_ADD_SYMBOL_SIZE)
        .accessibilityLevel('no')
    } else {
      SymbolGlyph($r('sys.symbol.plus'))
        .fontSize(BOTTOM_ADD_SYMBOL_SIZE)
        .fontColor([$r('app.color.text_primary')])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        .accessibilityLevel('no')
    }
  }

  @Builder
  bottomAddTab() {
    if (this.isBottomAddVisible()) {
      Column() {
        this.addAccountButtonContent()
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .accessibilityLevel('no-hide-descendants')
    }
  }

  @Builder
  accountCard(item: AccountItem) {
    AccountCardView({
      item: item,
      selectionActive: this.selectionMode,
      onTap: (target: AccountItem): void => {
        this.handleTap(target);
      },
      onLongPress: (target: AccountItem): void => {
        this.handleLongPress(target);
      }
    })
  }

  @Builder
  gridCard(item: AccountItem) {
    GridCardView({
      item: item,
      selectionActive: this.selectionMode,
      reserveMore: !this.selectionMode,
      onTap: (target: AccountItem): void => {
        this.handleTap(target);
      },
      onLongPress: (target: AccountItem): void => {
        this.handleLongPress(target);
      }
    })
  }

  // 左滑：末尾独立动作车道，两个圆形图标按钮，绝不复用卡片内容区域。
  @Builder
  editDeleteSwipeAction(item: AccountItem) {
    Row({ space: SWIPE_ACTION_GAP }) {
      Row() {
        SymbolGlyph($r('sys.symbol.square_and_pencil'))
          .fontSize(18)
          .fontColor([$r('app.color.text_primary')])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .width(SWIPE_ACTION_SIZE)
      .height(SWIPE_ACTION_SIZE)
      .borderRadius(SWIPE_ACTION_SIZE / 2)
      .justifyContent(FlexAlign.Center)
      .backgroundColor($r('app.color.chip_bg'))
      .onClick(() => {
        this.openEdit(item.id);
      })
      .accessibilityText(t('编辑账号'))

      Row() {
        SymbolGlyph($r('sys.symbol.trash'))
          .fontSize(18)
          .fontColor([$r('app.color.on_accent')])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .width(SWIPE_ACTION_SIZE)
      .height(SWIPE_ACTION_SIZE)
      .borderRadius(SWIPE_ACTION_SIZE / 2)
      .justifyContent(FlexAlign.Center)
      .backgroundColor($r('app.color.danger'))
      .onClick(() => {
        this.confirmDeleteAccount(item);
      })
      .accessibilityText(t('删除账号'))
    }
    .width(SWIPE_END_LANE_WIDTH)
    .height('100%')
    .alignItems(VerticalAlign.Center)
    .justifyContent(FlexAlign.End)
    .padding({ right: SWIPE_ACTION_GAP })
  }

  // 右滑：起始车道只有一个圆形 Pin/Unpin 图标按钮；正常右滑保持展开可点。
  @Builder
  pinSwipeAction(item: AccountItem) {
    Row() {
      Row() {
        SymbolGlyph(item.pinned ? $r('sys.symbol.pin_slash') : $r('sys.symbol.pin'))
          .fontSize(18)
          .fontColor([$r('app.color.on_accent')])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .width(SWIPE_ACTION_SIZE)
      .height(SWIPE_ACTION_SIZE)
      .borderRadius(SWIPE_ACTION_SIZE / 2)
      .justifyContent(FlexAlign.Center)
      .backgroundColor($r('app.color.accent'))
      .clip(true)
      .onClick(() => {
        this.togglePin(item, true);
      })
      .accessibilityText(item.pinned ? t('取消置顶') : t('置顶账号'))
    }
    .width(SWIPE_START_LANE_WIDTH)
    .height('100%')
    .alignItems(VerticalAlign.Center)
    .justifyContent(FlexAlign.Start)
    .padding({ left: SWIPE_ACTION_GAP })
  }

  // 原生 ListItem 滑动：Spring 回弹；选择模式不挂这个属性（完全禁用滑动）。
  private swipeOptions(item: AccountItem): SwipeActionOptions {
    // 按 ArkUI 原生手势：普通右滑只露按钮，继续拖过独立长滑区且松手才置顶。
    const startAction: SwipeActionItem = {
      builder: (): void => {
        this.pinSwipeAction(item);
      },
      actionAreaDistance: SWIPE_PIN_EXTRA_DISTANCE,
      onAction: () => {
        this.togglePin(item, true);
      }
    };
    const endAction: SwipeActionItem = {
      builder: (): void => {
        this.editDeleteSwipeAction(item);
      },
      actionAreaDistance: 56,
      onAction: () => {
        // 整条滑到底只弹确认，绝不直接删除。
        this.confirmDeleteAccount(item);
      }
    };
    const options: SwipeActionOptions = {
      edgeEffect: SwipeEdgeEffect.Spring,
      start: startAction,
      end: endAction
    };
    return options;
  }

  // 列表模式：沿用按应用分组后的顺序，不绘制分组标题行。
  @Builder
  listView() {
    List({ space: LIST_ITEM_GAP, scroller: this.listScroller }) {
      // 顶部/底部占位项：等价于 contentStartOffset/contentEndOffset，
      // 但 API 20 也可用，并让滚动内容从材质栏后面经过。
      ListItem() {
        Row()
      }
      .height(this.contentTopInset() + this.bannerHeight())

      // items 已按应用分组并将置顶项排在前面。列表直接渲染展平结果，
      // 只让 List.space 管理间距，避免分组边界再次叠加间距。
      ForEach(this.items, (item: AccountItem) => {
        if (this.selectionMode) {
          ListItem() {
            this.accountCard(item)
          }
        } else {
          ListItem() {
            this.accountCard(item)
          }
          .swipeAction(this.swipeOptions(item))
        }
      }, (item: AccountItem) => item.id + (this.selectionMode ? '|select' : '|browse'))

      ListItem() {
        Row()
      }
      .height(this.scrollFooterHeight(LIST_ITEM_GAP))
    }
    .width('100%')
    .height('100%')
    .padding({ left: this.pageLeft(), right: this.pageRight() })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .transition(this.viewEntrance('list'))
  }

  // 卡片模式：2 列 Grid，维持分组排序，不额外占一行绘制标题。
  @Builder
  gridView() {
    Grid() {
      GridItem() {
        Row()
      }
      .columnStart(0)
      .columnEnd(1)
      .height(this.contentTopInset() + this.bannerHeight())

      ForEach(this.sections, (section: HomeSection) => {
        ForEach(section.items, (item: AccountItem) => {
          GridItem() {
            Stack({ alignContent: Alignment.TopEnd }) {
              this.gridCard(item)
              if (!this.selectionMode) {
                GridMoreButton({
                  item: item,
                  onEdit: (target: AccountItem): void => {
                    this.openEdit(target.id);
                  },
                  onTogglePin: (target: AccountItem): void => {
                    this.togglePin(target);
                  },
                  onDelete: (target: AccountItem): void => {
                    this.confirmDeleteAccount(target);
                  }
                })
              }
            }
            .width('100%')
            .height('100%')
          }
          .height(GRID_CARD_HEIGHT)
        }, (item: AccountItem) => item.id)
      }, (section: HomeSection) => section.signature)

      GridItem() {
        Row()
      }
      .columnStart(0)
      .columnEnd(1)
      .height(this.scrollFooterHeight(GRID_CARD_GAP))
    }
    .columnsTemplate('1fr 1fr')
    .columnsGap(GRID_CARD_GAP)
    .rowsGap(GRID_CARD_GAP)
    .width('100%')
    .height('100%')
    .padding({ left: this.pageLeft(), right: this.pageRight() })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .cachedCount(4)
    .transition(this.viewEntrance('grid'))
  }

  @Builder
  timeWarningBanner() {
    Row() {
      Row() {
        Text(t('系统未开启自动时间校准，验证码可能不正确'))
          .fontSize(12)
          .fontColor($r('app.color.danger_text'))
          .layoutWeight(1)
      }
      .width('100%')
      .padding(10)
      .backgroundColor($r('app.color.danger_bg'))
      .borderRadius(12)
    }
    .width('100%')
    .padding({ left: this.pageLeft(), right: this.pageRight(), bottom: 6 })
  }

  // 空库提示。
  @Builder
  emptyState() {
    Column({ space: 10 }) {
      Text(t('还没有账号'))
        .fontSize(18)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      Text(t('点底部“添加账号”开始'))
        .fontSize(13)
        .fontColor($r('app.color.text_tertiary'))
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.contentTopInset(), bottom: this.centeredStateBottomInset() })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  noMatchState() {
    Column({ space: 10 }) {
      Text(t('没有匹配的账号'))
        .fontSize(15)
        .fontColor($r('app.color.text_secondary'))
      Text(t('换个关键词试试'))
        .fontSize(12)
        .fontColor($r('app.color.text_tertiary'))
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.contentTopInset(), bottom: this.centeredStateBottomInset() })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  loadingView() {
    Column() {
      LoadingProgress()
        .width(40)
        .height(40)
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.contentTopInset(), bottom: this.centeredStateBottomInset() })
    .justifyContent(FlexAlign.Center)
  }

  // 顶部提示条覆盖在列表上（列表内容通过顶部占位项让位），
  // 这样滚动内容仍能从顶部材质栏下方开始、并继续滚到材质栏后面。
  @Builder
  bannerOverlay() {
    Column() {
      if (this.timeWarning && !this.appLockLocked) {
        this.timeWarningBanner()
      }
      if (this.errorText.length > 0) {
        Text(this.errorText)
          .fontSize(12)
          .fontColor($r('app.color.danger'))
          .padding({ left: this.pageLeft(), right: this.pageRight(), top: 4, bottom: 4 })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.contentTopInset() })
    .justifyContent(FlexAlign.Start)
    .hitTestBehavior(HitTestMode.None)
  }

  // 首页内容主体：铺满全屏，顶部/底部占位项让出系统栏，滚动时内容仍从底部浮动栏后面经过。
  @Builder
  homeViewport() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.appLockLocked) {
        Column().width('100%').height('100%').backgroundColor($r('app.color.page_bg'))
      } else if (this.loading) {
        this.loadingView()
      } else if (this.accountCount === 0) {
        this.emptyState()
      } else if (this.items.length === 0) {
        this.noMatchState()
      } else if (this.viewMode === 'list') {
        this.listView()
      } else {
        this.gridView()
      }

      if (!this.appLockLocked && (this.timeWarning || this.errorText.length > 0)) {
        this.bannerOverlay()
      }
    }
    .width('100%')
    .height('100%')
  }

  // Tabs 会限制自定义页签的触控宽度；用同尺寸的按钮覆盖完整材质圆。
  // 旧 API 则由按钮自身绘制图标和主题兜底色。
  @Builder
  bottomAddButton(useFloatingMaterial: boolean) {
    Button({ type: ButtonType.Circle }) {
      if (useFloatingMaterial) {
        Row()
          .width('100%')
          .height('100%')
      } else {
        this.addAccountButtonContent()
      }
    }
    .width(BOTTOM_ADD_BUTTON_SIZE)
    .height(BOTTOM_ADD_BUTTON_SIZE)
    .padding(0)
    .backgroundColor(useFloatingMaterial ? Color.Transparent : $r('app.color.surface_fallback_button'))
    .margin({
      bottom: this.bottomAddMargin(),
      right: this.pageRight()
    })
    .enabled(!this.openingAddAccount)
    .onClick(() => {
      this.openAddAccount();
    })
    .accessibilityText(this.openingAddAccount ? t('正在打开添加账号') : t('添加账号'))
    .accessibilityLevel('yes')
  }
  /* #endregion */

  /* #region build */
  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 首页常驻渲染；应用锁由 AppLockCover 覆盖在上层，锁定时全屏不透明并阻断命中。
      Navigation() {
        if (deviceInfo.apiAvailable('26.0.0')) {
          // 底部「+」由官方 Tabs 浮动栏承载：内容从浮动栏后面滚过，系统沉浸材质才能真正作用到列表。
          // 只有一个页签放首页内容，不产生第二个可见页签，也不额外接管手势（scrollable(false)）。
          Stack({ alignContent: Alignment.BottomEnd }) {
            Tabs({ barPosition: BarPosition.End, barModifier: this.bottomAddBarModifier() }) {
              TabContent() {
                this.homeViewport()
              }
              .tabBar(this.bottomAddTab)
            }
            .width('100%')
            .height('100%')
            .barMode(BarMode.Fixed)
            .barOverlap(this.isBottomAddVisible())
            .barHeight(this.isBottomAddVisible() ? BOTTOM_ADD_BUTTON_SIZE : 0)
            .barFloatingStyle(this.bottomBarStyle())
            .onAreaChange((_oldValue: Area, newValue: Area) => {
              const width: number = Number(newValue.width);
              if (width > 0 && Math.abs(width - this.barHostWidthVp) > 0.5) {
                this.barHostWidthVp = width;
              }
            })
            .scrollable(false)
            if (this.isBottomAddVisible()) {
              this.bottomAddButton(true)
            }
          }
          .width('100%')
          .height('100%')
        } else {
          // API 26 以下没有 Tabs 浮动栏：内容照常滚动，底部用一个同尺寸的单个 + 按钮兜底。
          // 这是降级形态（与顶部相同的主题兜底色），不是官方沉浸宿主，不冒充材质效果。
          Stack({ alignContent: Alignment.BottomEnd }) {
            this.homeViewport()
            if (this.isBottomAddVisible()) {
              this.bottomAddButton(false)
            }
          }
          .width('100%')
          .height('100%')
        }
      }
      .title({ builder: this.topBar, height: this.titleBarHeight() }, this.titleOptions())
      .titleMode(NavigationTitleMode.Mini)
      .hideBackButton(true)
      .hideToolBar(true)
      .mode(NavigationMode.Stack)
      .ignoreLayoutSafeArea()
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
