// 服务卡片（静态）：只做“打开 App”的入口，不展示实时验证码。
// 三方卡片不支持秒级刷新，实时验证码仍在首页查看。
@Entry
@Component
struct AuthyCard {
  readonly ACTION_TYPE: string = 'router';
  readonly ABILITY_NAME: string = 'EntryAbility';
  readonly FULL_WIDTH_PERCENT: string = '100%';
  readonly FULL_HEIGHT_PERCENT: string = '100%';

  build() {
    FormLink({
      action: this.ACTION_TYPE,
      abilityName: this.ABILITY_NAME,
      params: {
        message: 'open-authyh'
      }
    }) {
      Column({ space: 6 }) {
        Text('AuthyH')
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
        Text('点按查看验证码')
          .fontSize(12)
          .fontColor('#AFC0E0')
        Text('本地存储 · 零联网')
          .fontSize(10)
          .fontColor('#7C8DB0')
          .margin({ top: 4 })
      }
      .width(this.FULL_WIDTH_PERCENT)
      .height(this.FULL_HEIGHT_PERCENT)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .backgroundColor('#0D1930')
      .borderRadius(16)
    }
  }
}
