import { StartupWindow } from './StartupWindow';
import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { display, window } from '@kit.ArkUI';
import { BusinessError, commonEventManager, deviceInfo, screenLock } from '@kit.BasicServicesKit';
import { resourceManager, i18n } from '@kit.LocalizationKit';
import { initializeUiLocale } from '../lib/localeText';
import { getThemeMode, THEME_MODE_DARK, THEME_MODE_LIGHT } from '../lib/settings';
import { hasAcceptedPrivacy, PRIVACY_ACCEPTED_EVENT } from '../lib/firstLaunchPrivacy';
import { AppLockGate } from '../lib/appLockGate';
import {
  LAUNCHER_SCAN_ACTIVE, LAUNCHER_SCAN_HANDLING, LAUNCHER_SCAN_PARAM, LAUNCHER_SCAN_REQUEST, LAUNCHER_SCAN_VALUE, LAUNCHER_WINDOW_READY
} from '../lib/launcherScan';

const DOMAIN = 0x0000;
const THEME_MODE_CHANGED_EVENT: string = 'tauthhThemeModeChanged';

export default class EntryAbility extends UIAbility {
  private startupWindow: StartupWindow = new StartupWindow();
  private mainWindow: window.Window | null = null;
  private stage: window.WindowStage | null = null;
  private readonly onStageEvent = (event: window.WindowStageEventType): void => {
    if (this.destroyed) return;
    if (event === window.WindowStageEventType.INACTIVE || event === window.WindowStageEventType.PAUSED ||
      event === window.WindowStageEventType.HIDDEN) {
      AppLockGate.get().onWindowUnavailable();
    }
  };
  private contentReady: boolean = false;
  private privacyAccepted: boolean = false;
  private readonly onPrivacyAccepted = (): void => {
    this.privacyAccepted = hasAcceptedPrivacy(this.context);
    this.updateWindowReady();
    this.returnToHomeForScan();
  };
  private screenEvents: commonEventManager.CommonEventSubscriber | null = null;
  private destroyed: boolean = false;
  private screenLocked: boolean = false;
  private screenEventGeneration: number = 0;
  private foreground: boolean = false;
  private requestedColorMode: ConfigurationConstant.ColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
  private readonly onThemeModeChanged = (mode: ConfigurationConstant.ColorMode): void => {
    this.requestedColorMode = mode;
    if (this.mainWindow !== null) {
      this.applySystemBarStyle(this.mainWindow);
    }
  };

  /** 应用创建：跟随系统深浅色，并给安全区默认值，避免首帧跳动。 */
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    try {
      initializeUiLocale(i18n.System.getAppPreferredLanguage(), i18n.System.getSystemLanguage());
    } catch (_) {
      initializeUiLocale('default', 'zh-Hans');
    }
    // 首帧先跟随系统深浅色（页面颜色均已改为 app.color.* 主题资源）；
    // 用户保存的主题在 loadContent 之后由 applySavedColorMode 覆盖。
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (error) {
      hilog.warn(DOMAIN, 'TauthH', 'setColorMode failed: %{public}s', JSON.stringify(error));
    }
    // 应用主动 setColorMode 时不保证有配置回调；设置页成功后显式同步当前窗口图标。
    try {
      this.context.eventHub.on(THEME_MODE_CHANGED_EVENT, this.onThemeModeChanged);
    } catch (error) {
      hilog.warn(DOMAIN, 'TauthH', 'subscribe theme event failed: %{public}s', JSON.stringify(error));
    }
    // 进入页面前先给安全区默认值，避免首帧跳动
    AppStorage.setOrCreate('safeTop', 0);
    AppStorage.setOrCreate('safeBottom', 0);
    AppStorage.setOrCreate('safeLeft', 0);
    AppStorage.setOrCreate('safeRight', 0);
    AppStorage.setOrCreate('appWindowHeightPx', 0);
    AppStorage.setOrCreate('appWindowWidthPx', 0);
    AppStorage.setOrCreate(LAUNCHER_SCAN_ACTIVE, false);
    AppStorage.setOrCreate(LAUNCHER_SCAN_HANDLING, false);
    AppStorage.setOrCreate(LAUNCHER_WINDOW_READY, false);
    // 应用锁首帧即锁定：先同步三态，再异步读取设置；install 完成前页面已经处于遮蔽状态。
    AppStorage.setOrCreate<boolean>('appLockLocked', true);
    AppStorage.setOrCreate<string>('appLockPhase', 'locked');
    AppStorage.setOrCreate<boolean>('appLockAuthInFlight', false);
    this.privacyAccepted = hasAcceptedPrivacy(this.context);
    this.context.eventHub.on(PRIVACY_ACCEPTED_EVENT, this.onPrivacyAccepted);
    AppLockGate.get().install(this.context).catch((error: BusinessError) => {
      hilog.warn(DOMAIN, 'TauthH', 'install app lock failed: %{public}s', JSON.stringify(error));
    });
    this.watchScreenLock();
    this.receiveLauncherWant(want);
    hilog.info(DOMAIN, 'TauthH', '%{public}s', 'Ability onCreate');
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.receiveLauncherWant(want);
    this.returnToHomeForScan();
  }

  private receiveLauncherWant(want: Want): void {
    const requested: boolean = want.parameters?.[LAUNCHER_SCAN_PARAM] === LAUNCHER_SCAN_VALUE;
    if (!requested) {
      AppStorage.setOrCreate(LAUNCHER_SCAN_REQUEST, false);
    } else if (AppStorage.get<boolean>(LAUNCHER_SCAN_ACTIVE) !== true &&
      AppStorage.get<boolean>(LAUNCHER_SCAN_HANDLING) !== true) {
      AppStorage.setOrCreate(LAUNCHER_SCAN_REQUEST, true);
    }
  }

  private returnToHomeForScan(): void {
    if (!this.privacyAccepted || !this.contentReady || !this.foreground || this.mainWindow === null ||
      AppStorage.get<boolean>(LAUNCHER_SCAN_REQUEST) !== true ||
      AppStorage.get<boolean>(LAUNCHER_SCAN_ACTIVE) === true) {
      return;
    }
    try {
      const appRouter = this.mainWindow.getUIContext().getRouter();
      if (appRouter.getState().index > 1) {
        appRouter.back({ url: 'pages/Index' });
      }
    } catch (error) {
      AppStorage.setOrCreate(LAUNCHER_SCAN_REQUEST, false);
      hilog.warn(DOMAIN, 'TauthH', 'Unable to dispatch launcher scan');
    }
  }

  private updateWindowReady(): void {
    AppStorage.setOrCreate(LAUNCHER_WINDOW_READY, this.privacyAccepted && this.contentReady && this.foreground);
    AppLockGate.get().setAuthenticationSurfaceReady(this.privacyAccepted && this.contentReady && !this.screenLocked);
  }

  private watchScreenLock(): void {
    commonEventManager.createSubscriber({ events: [
      commonEventManager.Support.COMMON_EVENT_SCREEN_OFF,
      commonEventManager.Support.COMMON_EVENT_SCREEN_LOCKED,
      commonEventManager.Support.COMMON_EVENT_SCREEN_UNLOCKED,
      commonEventManager.Support.COMMON_EVENT_SCREEN_ON
    ] }).then((subscriber: commonEventManager.CommonEventSubscriber): void => {
      if (this.destroyed) return;
      this.screenEvents = subscriber;
      commonEventManager.subscribe(subscriber, (error: BusinessError, data: commonEventManager.CommonEventData): void => {
        if (this.destroyed || error?.code || !data) return;
        const generation: number = ++this.screenEventGeneration;
        if (data.event === commonEventManager.Support.COMMON_EVENT_SCREEN_OFF ||
          data.event === commonEventManager.Support.COMMON_EVENT_SCREEN_LOCKED) {
          this.screenLocked = true;
          this.updateWindowReady();
          AppLockGate.get().onSecurityBoundary();
        } else if (data.event === commonEventManager.Support.COMMON_EVENT_SCREEN_UNLOCKED) {
          // 某些系统可能只派发解锁事件；不能依赖先收到锁屏事件。
          AppLockGate.get().onSecurityBoundary();
          this.finishScreenUnlock();
        } else {
          // 屏幕重新点亮也是边界，补足丢失/延迟的 SCREEN_OFF。
          this.screenLocked = true;
          this.updateWindowReady();
          AppLockGate.get().onSecurityBoundary();
          // 普通应用没有可用的新锁屏查询接口；保留旧接口与原来的代际检查，避免误判为已解锁。
          screenLock.isScreenLocked().then((locked: boolean): void => {
            if (!locked && generation === this.screenEventGeneration && !this.destroyed) this.finishScreenUnlock();
          }).catch((): void => {
            // 查不到状态时不能一直停在遮蔽页；上面已按安全边界上锁，这里只是重新请求验证。
            if (generation === this.screenEventGeneration && !this.destroyed) this.finishScreenUnlock();
          });
        }
      });
    }).catch((error: BusinessError): void => {
      hilog.warn(DOMAIN, 'TauthH', 'subscribe screen events failed: %{public}d', error.code);
    });
  }

  private finishScreenUnlock(): void {
    if (!this.screenLocked) return;
    this.screenLocked = false;
    this.updateWindowReady();
    if (this.foreground) AppLockGate.get().onForeground('解锁屏幕后验证');
  }

  onDestroy(): void {
    this.startupWindow.dispose();
    this.destroyed = true;
    AppLockGate.get().onBackground();
    AppLockGate.get().onSecurityBoundary();
    if (this.screenEvents !== null) {
      commonEventManager.unsubscribe(this.screenEvents);
      this.screenEvents = null;
    }
    try {
      this.context.eventHub.off(PRIVACY_ACCEPTED_EVENT, this.onPrivacyAccepted);
      this.context.eventHub.off(THEME_MODE_CHANGED_EVENT, this.onThemeModeChanged);
    } catch (error) {
      hilog.warn(DOMAIN, 'TauthH', 'unsubscribe theme event failed: %{public}s', JSON.stringify(error));
    }
    hilog.info(DOMAIN, 'TauthH', '%{public}s', 'Ability onDestroy');
  }

  /** 窗口创建：先配置全屏/系统栏/安全区，再加载首页。 */
  onWindowStageCreate(windowStage: window.WindowStage): void {
    this.startupWindow.begin(windowStage);
    hilog.info(DOMAIN, 'TauthH', '%{public}s', 'Ability onWindowStageCreate');
    this.stage = windowStage;
    try {
      windowStage.on('windowStageEvent', this.onStageEvent);
    } catch (error) {
      hilog.warn(DOMAIN, 'TauthH', 'window stage event subscription failed');
    }

    let mainWindow: window.Window | null = null;
    try {
      mainWindow = windowStage.getMainWindowSync();
      this.mainWindow = mainWindow;
      this.enterFullScreen(mainWindow);
    } catch (error) {
      hilog.error(DOMAIN, 'TauthH', 'getMainWindowSync failed: %{public}s', JSON.stringify(error));
    }

    windowStage.loadContent(this.privacyAccepted ? 'pages/Index' : 'pages/PrivacyConsent', (err) => {
      this.startupWindow.contentLoaded(windowStage, !err.code);
      if (err.code) {
        hilog.error(DOMAIN, 'TauthH', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      if (mainWindow !== null) {
        this.readInsets(mainWindow);
      }
      // 页面内容就绪后再套用用户保存的主题，避免首帧与目标主题不一致。
      this.applySavedColorMode();
      this.contentReady = true;
      this.updateWindowReady();
      this.returnToHomeForScan();
      hilog.info(DOMAIN, 'TauthH', 'Succeeded in loading the content.');
    });
  }

  onConfigurationUpdated(config: Configuration): void {
    // 跟随系统时使用当前回调参数，避免读取落后一轮的 context.config。
    // 强制主题则由应用选择优先，不让系统配置回调覆盖它。
    if (this.mainWindow !== null) {
      this.applySystemBarStyle(this.mainWindow, config.colorMode);
      this.readInsets(this.mainWindow);
    }
  }

  /**
   * 真全屏：内容铺到状态栏/手势条之下，系统栏透明，
   * 页面自己用 safeTop / safeBottom 让位；这样顶部/底部才是透明的悬浮控件，
   * 而不是一条实色背板把内容挤小。
   */
  private enterFullScreen(win: window.Window): void {
    if (canIUse('SystemCapability.WindowManager.WindowManager.Core')) {
      // SDK 设备矩阵：可穿戴设备从 API 23 支持此 Promise 接口。
      if (deviceInfo.deviceType !== 'wearable' || deviceInfo.sdkApiVersion >= 23) {
        try {
          win.setWindowLayoutFullScreen(true).catch((error: BusinessError) => {
            hilog.warn(DOMAIN, 'TauthH', 'setWindowLayoutFullScreen failed: %{public}s', JSON.stringify(error));
          });
        } catch (error) {
          hilog.warn(DOMAIN, 'TauthH', 'setWindowLayoutFullScreen unavailable: %{public}s',
            JSON.stringify(error));
        }
      }
    }
    this.applySystemBarStyle(win);
    this.readInsets(win);
    try {
      win.on('avoidAreaChange', () => {
        this.readInsets(win);
      });
    } catch (error) {
      hilog.warn(DOMAIN, 'TauthH', 'avoidAreaChange failed: %{public}s', JSON.stringify(error));
    }
    try {
      const bounds = win.getWindowProperties().windowRect;
      AppStorage.setOrCreate('appWindowHeightPx', bounds.height);
      AppStorage.setOrCreate('appWindowWidthPx', bounds.width);
      win.on('windowSizeChange', (size: window.Size) => {
        AppStorage.setOrCreate('appWindowHeightPx', size.height);
        AppStorage.setOrCreate('appWindowWidthPx', size.width);
      });
    } catch (error) {
      hilog.warn(DOMAIN, 'TauthH', 'windowSizeChange failed: %{public}s', JSON.stringify(error));
    }
  }

  /** 读取持久化的主题并应用；默认跟随系统。 */
  private applySavedColorMode(): void {
    getThemeMode(this.context).then((mode: string) => {
      let colorMode: ConfigurationConstant.ColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
      if (mode === THEME_MODE_DARK) {
        colorMode = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      } else if (mode === THEME_MODE_LIGHT) {
        colorMode = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
      }
      try {
        this.context.getApplicationContext().setColorMode(colorMode);
        this.requestedColorMode = colorMode;
      } catch (error) {
        hilog.warn(DOMAIN, 'TauthH', 'apply color mode failed: %{public}s', JSON.stringify(error));
      }
      // 主题变了，系统栏图标颜色要跟着重算，保证在新的页面底色上可读。
      if (this.mainWindow !== null) {
        this.applySystemBarStyle(this.mainWindow);
      }
    }).catch((error: BusinessError) => {
      hilog.warn(DOMAIN, 'TauthH', 'read theme mode failed: %{public}s', JSON.stringify(error));
    });
  }

  private systemUsesDarkColors(configuredMode?: ConfigurationConstant.ColorMode): boolean {
    if (configuredMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) {
      return true;
    }
    if (configuredMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
      return false;
    }
    // 取消应用覆盖时读系统资源而不是旧的应用配置，尤其是反向切换后立即返回跟随系统。
    try {
      const mode: resourceManager.ColorMode = resourceManager.getSysResourceManager()
        .getConfigurationSync().colorMode;
      return mode === resourceManager.ColorMode.DARK;
    } catch (error) {
      hilog.warn(DOMAIN, 'TauthH', 'read system color mode failed: %{public}s', JSON.stringify(error));
      return this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    }
  }

  /** 系统栏改为透明，内容延伸到状态栏/手势条下方；图标颜色跟随深浅色。 */
  private applySystemBarStyle(win: window.Window, configuredMode?: ConfigurationConstant.ColorMode): void {
    // SDK 不支持在 2in1 / PC 使用这项系统栏样式接口。
    if (canIUse('SystemCapability.WindowManager.WindowManager.Core')) {
      if (deviceInfo.deviceType !== '2in1') {
        try {
          const isDark: boolean = this.requestedColorMode === ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET
            ? this.systemUsesDarkColors(configuredMode)
            : this.requestedColorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
          const contentColor: string = isDark ? '#FFFFFF' : '#000000';
          win.setWindowSystemBarProperties({
            statusBarColor: '#00000000',
            statusBarContentColor: contentColor,
            navigationBarColor: '#00000000',
            navigationBarContentColor: contentColor
          }).catch((error: BusinessError) => {
            hilog.error(DOMAIN, 'TauthH', 'setWindowSystemBarProperties failed: %{public}s', JSON.stringify(error));
          });
        } catch (error) {
          hilog.warn(DOMAIN, 'TauthH', 'setWindowSystemBarProperties unavailable: %{public}s',
            JSON.stringify(error));
        }
      }
    }
  }

  /**
   * 安全区（px → vp）写进 AppStorage，页面按 insets 让位。
   *
   * 首页使用全屏 + 顶部材质背板，必须同时避开：
   * - TYPE_SYSTEM：状态栏 / 三键导航；
   * - TYPE_CUTOUT：刘海、挖孔、灵动岛；
   * - TYPE_NAVIGATION_INDICATOR：底部手势条。
   * 取各方向的并集（max），避免多个避让区重叠时重复留白。
   */
  private readInsets(win: window.Window): void {
    let density: number = 1;
    try {
      const d: display.Display = display.getDefaultDisplaySync();
      density = d.densityPixels > 0 ? d.densityPixels : 1;
    } catch (error) {
      hilog.warn(DOMAIN, 'TauthH', 'getDefaultDisplaySync failed: %{public}s', JSON.stringify(error));
    }

    let topPx: number = 0;
    let bottomPx: number = 0;
    let leftPx: number = 0;
    let rightPx: number = 0;
    let observed: boolean = false;

    try {
      const system: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      topPx = Math.max(topPx, system.topRect.height);
      bottomPx = Math.max(bottomPx, system.bottomRect.height);
      leftPx = Math.max(leftPx, system.leftRect.width);
      rightPx = Math.max(rightPx, system.rightRect.width);
      observed = true;
    } catch (error) {
      hilog.warn(DOMAIN, 'TauthH', 'system inset failed: %{public}s', JSON.stringify(error));
    }

    try {
      const cutout: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
      topPx = Math.max(topPx, cutout.topRect.height);
      bottomPx = Math.max(bottomPx, cutout.bottomRect.height);
      leftPx = Math.max(leftPx, cutout.leftRect.width);
      rightPx = Math.max(rightPx, cutout.rightRect.width);
      observed = true;
    } catch (error) {
      hilog.warn(DOMAIN, 'TauthH', 'cutout inset failed: %{public}s', JSON.stringify(error));
    }

    try {
      const indicator: window.AvoidArea =
        win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      bottomPx = Math.max(bottomPx, indicator.bottomRect.height);
      leftPx = Math.max(leftPx, indicator.leftRect.width);
      rightPx = Math.max(rightPx, indicator.rightRect.width);
      observed = true;
    } catch (error) {
      hilog.warn(DOMAIN, 'TauthH', 'navigation indicator inset failed: %{public}s', JSON.stringify(error));
    }

    if (!observed) {
      return;
    }
    AppStorage.setOrCreate('safeTop', topPx / density);
    AppStorage.setOrCreate('safeBottom', bottomPx / density);
    AppStorage.setOrCreate('safeLeft', leftPx / density);
    AppStorage.setOrCreate('safeRight', rightPx / density);
  }

  onWindowStageDestroy(): void {
    this.startupWindow.dispose();
    try { this.stage?.off('windowStageEvent', this.onStageEvent); } catch (_) {}
    this.stage = null;
    AppLockGate.get().onSecurityBoundary();
    this.contentReady = false;
    this.updateWindowReady();
    AppStorage.setOrCreate(LAUNCHER_SCAN_ACTIVE, false);
    AppStorage.setOrCreate(LAUNCHER_SCAN_HANDLING, false);
    AppStorage.setOrCreate(LAUNCHER_SCAN_REQUEST, false);
    this.mainWindow = null;
    AppStorage.setOrCreate('appWindowHeightPx', 0);
    AppStorage.setOrCreate('appWindowWidthPx', 0);
    hilog.info(DOMAIN, 'TauthH', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    this.foreground = true;
    this.updateWindowReady();
    // 应用锁：回到前台时先遮蔽，遮蔽页就绪后自动请求一次认证。
    if (!this.screenLocked) AppLockGate.get().onForeground('回到前台');
    this.returnToHomeForScan();
    if (this.mainWindow !== null) {
      this.applySystemBarStyle(this.mainWindow);
    }
    hilog.info(DOMAIN, 'TauthH', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    this.foreground = false;
    this.updateWindowReady();
    // 应用锁：先同步执行页面登记的清理回调（停表、退出选择态），再置为锁定。
    AppLockGate.get().onBackground();
    if (AppStorage.get<boolean>(LAUNCHER_SCAN_ACTIVE) !== true) {
      AppStorage.setOrCreate(LAUNCHER_SCAN_REQUEST, false);
    }
    hilog.info(DOMAIN, 'TauthH', '%{public}s', 'Ability onBackground');
  }
}
