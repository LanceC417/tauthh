import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';

const DOMAIN = 0x0000;
const LIGHT_BG = '#F2F3F5';
const DARK_BG = '#101114';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    // 跟随系统深浅色（页面颜色均已改为 app.color.* 主题资源）
    this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
    });

    try {
      const mainWindow: window.Window = windowStage.getMainWindowSync();
      this.applyWindowStyle(mainWindow);
    } catch (error) {
      hilog.error(DOMAIN, 'testTag', 'getMainWindowSync failed: %{public}s', JSON.stringify(error));
    }
  }

  onConfigurationUpdated(config: Configuration): void {
    // 系统深浅色切换后，同步窗口背景与状态栏颜色
    window.getLastWindow(this.context).then((mainWindow: window.Window) => {
      this.applyWindowStyle(mainWindow);
    }).catch((error: BusinessError) => {
      hilog.error(DOMAIN, 'testTag', 'getLastWindow failed: %{public}s', JSON.stringify(error));
    });
  }

  private applyWindowStyle(mainWindow: window.Window): void {
    const isDark: boolean = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    const background: string = isDark ? DARK_BG : LIGHT_BG;
    const contentColor: string = isDark ? '#FFFFFF' : '#000000';

    mainWindow.setWindowSystemBarProperties({
      statusBarColor: background,
      statusBarContentColor: contentColor,
      navigationBarColor: background,
      navigationBarContentColor: contentColor
    }).catch((error: BusinessError) => {
      hilog.error(DOMAIN, 'testTag', 'setWindowSystemBarProperties failed: %{public}s', JSON.stringify(error));
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}
