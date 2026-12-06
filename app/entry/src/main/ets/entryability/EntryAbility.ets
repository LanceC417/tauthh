import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { display, window } from '@kit.ArkUI';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;

  /** 应用创建：跟随系统深浅色，并给安全区默认值，避免首帧跳动。 */
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    // 跟随系统深浅色（页面颜色均已改为 app.color.* 主题资源）
    this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    // 进入页面前先给安全区默认值，避免首帧跳动
    AppStorage.setOrCreate('safeTop', 0);
    AppStorage.setOrCreate('safeBottom', 0);
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  /** 窗口创建：先配置全屏/系统栏/安全区，再加载首页。 */
  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    let mainWindow: window.Window | null = null;
    try {
      mainWindow = windowStage.getMainWindowSync();
      this.mainWindow = mainWindow;
      this.enterFullScreen(mainWindow);
    } catch (error) {
      hilog.error(DOMAIN, 'testTag', 'getMainWindowSync failed: %{public}s', JSON.stringify(error));
    }

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      if (mainWindow !== null) {
        this.readInsets(mainWindow);
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
    });
  }

  onConfigurationUpdated(config: Configuration): void {
    // 系统深浅色切换后，同步系统栏图标颜色与安全区
    if (this.mainWindow !== null) {
      this.applySystemBarStyle(this.mainWindow);
      this.readInsets(this.mainWindow);
      return;
    }
    window.getLastWindow(this.context).then((mainWindow: window.Window) => {
      this.mainWindow = mainWindow;
      this.applySystemBarStyle(mainWindow);
      this.readInsets(mainWindow);
    }).catch((error: BusinessError) => {
      hilog.error(DOMAIN, 'testTag', 'getLastWindow failed: %{public}s', JSON.stringify(error));
    });
  }

  /**
   * 真全屏：内容铺到状态栏/手势条之下，系统栏透明，
   * 页面自己用 safeTop / safeBottom 让位；这样顶部/底部才是透明的悬浮控件，
   * 而不是一条实色背板把内容挤小。
   */
  private enterFullScreen(win: window.Window): void {
    win.setWindowLayoutFullScreen(true).catch((error: BusinessError) => {
      hilog.warn(DOMAIN, 'testTag', 'setWindowLayoutFullScreen failed: %{public}s', JSON.stringify(error));
    });
    this.applySystemBarStyle(win);
    this.readInsets(win);
    try {
      win.on('avoidAreaChange', () => {
        this.readInsets(win);
      });
    } catch (error) {
      hilog.warn(DOMAIN, 'testTag', 'avoidAreaChange failed: %{public}s', JSON.stringify(error));
    }
  }

  /** 系统栏改为透明，内容延伸到状态栏/手势条下方；图标颜色跟随深浅色。 */
  private applySystemBarStyle(win: window.Window): void {
    // 2in1 / PC 形态没有系统状态栏，直接跳过
    if (deviceInfo.deviceType === deviceInfo.DeviceTypes.TYPE_2IN1) {
      return;
    }
    const isDark: boolean = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    const contentColor: string = isDark ? '#FFFFFF' : '#000000';
    win.setWindowSystemBarProperties({
      statusBarColor: '#00000000',
      statusBarContentColor: contentColor,
      navigationBarColor: '#00000000',
      navigationBarContentColor: contentColor
    }).catch((error: BusinessError) => {
      hilog.error(DOMAIN, 'testTag', 'setWindowSystemBarProperties failed: %{public}s', JSON.stringify(error));
    });
  }

  /** 安全区（px → vp）写进 AppStorage，页面按 insets 让位。 */
  private readInsets(win: window.Window): void {
    let density: number = 1;
    try {
      const d: display.Display = display.getDefaultDisplaySync();
      density = d.densityPixels > 0 ? d.densityPixels : 1;
    } catch (error) {
      hilog.warn(DOMAIN, 'testTag', 'getDefaultDisplaySync failed: %{public}s', JSON.stringify(error));
    }
    try {
      const top: number = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height;
      AppStorage.setOrCreate('safeTop', top / density);
    } catch (error) {
      hilog.warn(DOMAIN, 'testTag', 'top inset failed: %{public}s', JSON.stringify(error));
    }
    try {
      const bottom: number =
        win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height;
      AppStorage.setOrCreate('safeBottom', bottom / density);
    } catch (error) {
      hilog.warn(DOMAIN, 'testTag', 'bottom inset failed: %{public}s', JSON.stringify(error));
    }
  }

  onWindowStageDestroy(): void {
    this.mainWindow = null;
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}
