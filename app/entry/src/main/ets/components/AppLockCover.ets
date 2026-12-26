/**
 * 全局应用锁遮蔽层。
 *
 * 用法：放在页面根 Stack 的最后一个子节点（盖住页面内容）：
 *
 *   Stack() {
 *     Column() { ...页面内容... }
 *     AppLockCover()
 *   }.width('100%').height('100%')
 *
 * 行为：AppStorage 'appLockLocked' 为 true 时全屏不透明遮蔽并阻断命中；解锁后自身不占位、不拦截触摸。
 */
import { t } from '../lib/localeText';
import { AppLockGate } from '../lib/appLockGate';

const UNLOCK_REASON: string = '解锁 TauthH';

@Component
export struct AppLockCover {
  @StorageProp('appLockLocked') appLockLocked: boolean = true;
  @StorageProp('appLockPhase') appLockPhase: string = 'locked';
  @StorageProp('appLockAuthInFlight') appLockAuthInFlight: boolean = false;
  @StorageProp('appLockFeedback') appLockFeedback: string = '';

  private verifying(): boolean {
    return this.appLockAuthInFlight || this.appLockPhase === 'authenticating';
  }

  private requestUnlock(): void {
    if (this.appLockAuthInFlight) {
      return;
    }
    try {
      AppLockGate.get().requestUnlock(t(UNLOCK_REASON)).catch((err: Error): void => {
        // 认证失败 / 取消 / 认证不可用：保持遮蔽，用户可以再次点击解锁。
      });
    } catch (err) {
      // 门控尚未就绪等异常：保持遮蔽。
    }
  }

  build() {
    Stack() {
      if (this.appLockLocked) {
        Column({ space: 12 }) {
          Text('TauthH')
            .fontSize(30)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text(this.verifying() ? t('正在验证…') : t('已锁定'))
            .fontSize(15)
            .fontColor($r('app.color.text_secondary'))
          if (this.appLockFeedback.length > 0) {
            Text(this.appLockFeedback)
              .fontSize(13)
              .fontColor($r('app.color.text_secondary'))
              .textAlign(TextAlign.Center)
          }
          Button(this.verifying() ? t('验证中…') : t('解锁'))
            .width(160)
            .height(42)
            .margin({ top: 10 })
            .fontSize(16)
            .fontColor($r('app.color.on_accent'))
            .backgroundColor($r('app.color.accent'))
            .enabled(!this.appLockAuthInFlight)
            .onClick(() => {
              this.requestUnlock();
            })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .padding({ left: 24, right: 24 })
        .backgroundColor($r('app.color.page_bg'))
      }
    }
    .width('100%')
    .height('100%')
    .alignContent(Alignment.Center)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .hitTestBehavior(this.appLockLocked ? HitTestMode.Default : HitTestMode.None)
  }
}
