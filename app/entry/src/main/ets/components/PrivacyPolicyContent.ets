import { t } from '../lib/localeText';
// 首启与设置共用同一完整本地隐私政策，避免文案分叉。
@Component
export struct PrivacyPolicyContent {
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
  build() {
    Column() {
      Scroll() {
        Column() {
          // 顶部说明
          Column({ space: 8 }) {
            Text(t('TauthH 是离线验证器：不联网、不收集、不上传任何数据。'))
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Text(t('本页说明与当前版本的实际行为一致。若后续版本改变数据处理方式，会更新本页并随应用发布。'))
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(14)
          .backgroundColor($r('app.color.info_bg'))
          .borderRadius(14)

          this.sectionTitle(t('1. 应用保存哪些数据'))
          this.sectionCard([
            t('账号条目（服务名、账号名、TOTP 密钥、图标、分组与排序）只保存在本机应用数据中（Asset Store），不会上传。'),
            t('偏好设置（主题、排序、迁移进度等）只保存在应用沙箱内。'),
            t('应用锁只在本机保存开关状态与是否需要验证；生物识别由系统统一认证，本应用只得到「通过 / 不通过」的结果。'),
            t('卸载应用或清除应用数据会删除上述本机数据，请自行妥善保存恢复码。')
          ])

          this.sectionTitle(t('2. 权限用途'))
          this.sectionCard([
            t('相机：仅在你主动点「扫一扫」时调用，用于扫描二维码导入账号；不拍照、不保存照片、不上传图像。'),
            t('生物识别：仅用于应用锁解锁，认证过程由系统完成，本应用不接触指纹或人脸数据，只接收验证结果。'),
            t('隐私窗口：首页、添加账号与导入页面默认禁止截屏与录屏，可在设置里关闭；导出二维码显示期间始终禁止，避免验证码与密钥被截取。'),
            t('系统图片选择器：需要从图片导入二维码时，只读取你选中的那一张图片；不申请访问整个相册，不保存副本，不上传。')
          ])

          this.sectionTitle(t('3. 网络与第三方'))
          this.sectionCard([
            t('应用未申请网络权限，无法联网，也不会发起任何网络请求。'),
            t('不包含统计、广告、推送、崩溃上报等 SDK，不包含任何第三方网络 SDK。'),
            t('解析 Ente 加密备份时使用随应用打包的 libsodium 在本机完成解密，不会把备份或密码发往任何服务器。')
          ])

          this.sectionTitle(t('4. 备份导出'))
          this.sectionCard([
            t('备份只在你主动导出时生成，默认保存到「下载/TauthH」；该目录不可用时，由你在系统文件选择器里选择位置。'),
            t('备份文件使用你设置的密码加密（PBKDF2-SHA256 60 万次迭代 + AES-256-CBC + HMAC-SHA256）。'),
            t('密码只在你输入时使用，不会被保存或上传；密码丢失后备份无法恢复，本应用无法找回。')
          ])

          this.sectionTitle(t('5. 剪贴板'))
          this.sectionCard([
            t('本应用只向剪贴板写入你主动复制的验证码或 otpauth 链接（链接含密钥），仅限本机粘贴，不读取剪贴板内容；应用会在约 60 秒后尽力清除仍属于本次复制的内容，不读取剪贴板正文、不清除后续复制的其他内容；后台限制可能导致清理失败，用完请及时覆盖。')
          ])

          this.sectionTitle(t('6. 未成年人'))
          this.sectionCard([
            t('本应用不收集任何个人信息，也不针对未成年人单独收集数据。')
          ])

          this.sectionTitle(t('7. 政策更新'))
          this.sectionCard([
            t('本页内容随应用版本更新。数据处理方式发生变化时，会在新版本中更新本页说明。')
          ])

          this.sectionTitle(t('8. 联系方式'))
          this.sectionCard([
            t('隐私相关问题请通过应用市场页面联系开发者。')
          ])

          Text(t('适用范围：TauthH v0.5.8（build 1000059）\n更新时间：2026-12-26'))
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
    }
    .width('100%')
    .height('100%')
  }

}
