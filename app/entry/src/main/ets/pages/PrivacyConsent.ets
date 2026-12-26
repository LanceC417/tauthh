// 首次启动时只加载本页；同意持久化后才进入首页，拒绝不删除任何已有账号。
import { t } from '../lib/localeText';
import { common } from '@kit.AbilityKit';
import { PrivacyPolicyContent } from '../components/PrivacyPolicyContent';
import { acceptPrivacy, PRIVACY_ACCEPTED_EVENT } from '../lib/firstLaunchPrivacy';

@Entry
@Component
struct PrivacyConsent {
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  @State saving: boolean = false;
  @State notice: string = '';

  private appContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private async agree(): Promise<void> {
    if (this.saving) return;
    this.saving = true;
    this.notice = '';
    try {
      const context = this.appContext();
      const router = this.getUIContext().getRouter();
      await acceptPrivacy(context);
      await router.replaceUrl({ url: 'pages/Index' });
      context.eventHub.emit(PRIVACY_ACCEPTED_EVENT);
    } catch (err) {
      this.notice = t('暂时无法进入，请重试。');
    } finally {
      this.saving = false;
    }
  }

  onBackPress(): boolean {
    // 返回键可正常离开应用，但绝不跳过首启确认或进入首页。
    return false;
  }

  build() {
    Column({ space: 12 }) {
      Column({ space: 6 }) {
        Text(t('欢迎使用 TauthH'))
          .fontSize(23)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Text(t('隐私政策'))
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(t('请阅读下方完整隐私政策。TauthH 不联网、不收集、不上传数据。'))
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
          .textAlign(TextAlign.Center)
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 12 })

      Column() {
        PrivacyPolicyContent()
      }
      .width('100%')
      .layoutWeight(1)

      if (this.notice.length > 0) {
        Text(this.notice)
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
          .textAlign(TextAlign.Center)
          .padding({ left: 18, right: 18 })
      }
      Row({ space: 12 }) {
        Button(t('不同意'))
          .layoutWeight(1)
          .height(46)
          .fontSize(15)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.chip_bg'))
          .enabled(!this.saving)
          .onClick(() => {
            this.notice = t('不同意时不会进入应用，也不会删除本机已有账号。你可以退出或重新阅读。');
          })
        Button(this.saving ? t('保存中…') : t('同意并继续'))
          .layoutWeight(1)
          .height(46)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.on_accent'))
          .backgroundColor($r('app.color.accent'))
          .enabled(!this.saving)
          .onClick(() => { this.agree(); })
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 10 })
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.safeTop, bottom: this.safeBottom })
    .backgroundColor($r('app.color.page_bg'))
  }
}
