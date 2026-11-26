# 调研B：鸿蒙认证器竞品格局与市场空白验证

> 调研日期：2026-10-18（Asia/Shanghai）。方法：公开网页检索 + 厂商官方文档核对（web_search / web_fetch）。
> 标注约定：**【官方确认】**＝厂商官方文档/公告/新闻稿；**【社区信息】**＝论坛、博客、开发者自述、用户评论；**【待核实】**＝未能取得可核验的一手页面，不做推测。

## TL;DR 关键结论

1. **"大厂缺席"成立**：截至 2026-10，AppGallery 上没有 Authy、Google Authenticator、Microsoft Authenticator、1Password、Bitwarden、2FAS 等任何大厂认证器的鸿蒙原生版；现有 TOTP 产品以个人/小团队/开源为主（《离线验证器》、Kano、OHOTP、Aigis）。
2. **"空白"正被快速填补，"功能无保障"的判断已部分过时**：《离线验证器》（2026-07 上架）已具备扫码、批量导入导出、加密备份、生物识别、Logo 匹配、深色与平板适配；开源项目 OHOTP 已实现 Asset Store Kit 硬件级存储、华为云盘 E2EE 备份、DLP 防窥、桌面卡片与 PC 端。
3. **华为系统已内置"半个替代品"**：密码保险箱 + 通行密钥（Passkey）自 HarmonyOS 6 起支持跨应用/网站自动填充、多设备端到端同步、扫码跨设备验证（[华为官网](https://consumer.huawei.com/cn/support/content/zh-cn16091082/)），但它**不生成 TOTP**；GitHub/OpenAI 虽支持 passkey，GitHub 官方仍建议保留 TOTP 兜底（[GitHub Docs](https://docs.github.com/en/authentication/securing-your-account-with-two-factor-authentication-2fa/about-two-factor-authentication)）。
4. **Authy 并未停服**：官方 EOL 只涉及桌面端（2024-03-19），移动端仍在 Twilio 官方渠道；但官方明确 "The Authy app lacks an export feature"——迁移只能逐站关 2FA 再重绑，这是最真实的痛点与切入点（[Twilio 帮助中心](https://help.twilio.com/articles/22771146070299)）。
5. **大厂鸿蒙适配整体缺位**：Microsoft Authenticator 官方仅 Android/iOS（[Microsoft Learn，2025-03-04](https://learn.microsoft.com/zh-cn/entra/identity/authentication/concept-authentication-authenticator-app)）；1Password 社区仍在收集鸿蒙需求；Bitwarden 官方下载页无鸿蒙入口；Ente Auth 仅有社区非官方移植（alpha）。
6. **市场盘子足够养"小而美"**：Counterpoint 数据，2026Q1 鸿蒙占中国手机 OS 份额 19%，连续 7 个季度超 iOS；IDC 数据，2026Q2 华为手机中国份额 22.6%；官方口径鸿蒙 6/7 设备已超 9000 万台、生态应用与服务 45 万个。
7. **用户抱怨集中在三点**：换机/迁移丢 2FA、没有可靠云同步/备份、找不到可信赖的原生应用；阿里云甚至发官方公告《华为手机升级鸿蒙系统前需备份 MFA》（2025-12-23）。
8. **差异化不在"再做 TOTP 列表"，而在"迁移 + 同步 + 鸿蒙原生体验 + 安全透明"**；做好 Authy 无导出场景的迁移向导，具备先发价值。
9. **最大风险来自系统而非竞品**：若华为把 TOTP 纳入密码保险箱或推出官方验证器，独立 App 的 C 端空间会被快速压缩；其次是先行者占位与开源拉低付费意愿。
10. **三个最不确定点**：① AppGallery 竞品的真实评分/下载量；② 华为通行密钥在 Huawei 浏览器中对 GitHub/OpenAI 的实际可用性；③ Authy 移动端/API 是否进一步 EOL（无时间表）。

---

## 一、鸿蒙 AppGallery 认证器真实盘点

AppGallery 网页版搜索页与详情页均为前端动态渲染，本报告多次抓取仅得到空壳页面，接口返回 403，因此**无法取得官方评分与下载量，相关字段一律标注【待核实】**；以下条目以"能否核验到开发者自述/商店链接/代码仓库"分级。

| 产品 | 开发者/来源 | 形态与渠道 | 已核验的主要能力 | 可信度 |
|---|---|---|---|---|
| 《离线验证器》 | 爱学啊（ixuea，IT 教育小团队） | HarmonyOS NEXT 原生 App，开发者自述已上架 AppGallery | 完全离线；扫码/手动添加；GA 等单个/批量导入导出；密码加密备份恢复；生物识别应用锁；Logo 匹配/自定义；深色模式；多语言；手机+平板布局；**无云同步**；AI 辅助开发 | 【社区信息】开发者帖 2026-07-14（[V2EX](https://global.v2ex.co/t/1227168)、[博客园](https://www.cnblogs.com/ixuea/p/21446800)，带 AIGC 标识） |
| Kano 双重验证器（Kano Authenticator） | kdada（个人，MIT 开源） | AppGallery（B 站标题称"已上架 APP Gallery"）；代码在 GitHub | TOTP；其余功能【待核实】 | 【社区信息】[B 站视频](https://www.bilibili.com/video/BV1yBTu6XErj/)、[GitHub 仓库](https://github.com/kdada/Authenticator)（2024-10 创建，35★，最后提交 2025-08） |
| 《一日 MFA》 | 未公开 | AppGallery（华为隐私声明域名下存有其协议页） | 功能、评分、下载量【待核实】 | 【待核实】[隐私声明页](https://agreement-drcn.hispace.dbankcloud.cn/index.html?lang=zh&agreementId=1570292937592427456) |
| 2FA（包名 `net.const.2fa`） | 个人开发者 | AppGallery（开发者给出了商店链接） | 扫码添加；备份文件恢复；搜索；滑动删除；从 2FAS/Google Authenticator 备份导入 | 【社区信息】[开发帖](https://bbs.itying.com/topic/689c18472cb460013cc1118a)、[商店链接](https://appgallery.huawei.com/app/detail?id=net.const.2fa) |
| OHOTP / ohtotptoken | OHOTP（开源组织/小团队，MIT） | GitHub 发行；是否上架 AppGallery【待核实】 | TOTP/HOTP/Steam/Forti；Asset Store Kit（TEE 硬件级存储）；华为云盘 E2EE 备份恢复；换机迁移；DLP 防窥；桌面卡片；PC 端 | 【社区信息】[GitHub](https://github.com/OHOTP/ohtotptoken)（127★，2026-10-14 仍有提交） |
| Aigis | iamhyc（个人，AGPL-3.0） | 开源元服务；论坛称已因审核问题下架 | TOTP/HOTP/Steam；最后提交 2025-01 | 【社区信息】[GitHub](https://github.com/iamhyc/Aigis)、[论坛回复](https://bbs.itying.com/topic/689c18472cb460013cc1118a) |
| TickAuth | conradsheeran（个人，GPL-3.0） | GitHub/Gitee | TOTP/Steam；2025-01 后停更 | 【社区信息】[GitHub](https://github.com/conradsheeran/tickauth)、[Gitee 镜像](https://gitee.com/HG_TYF/TickAuth) |
| AuthNext | 未公开（知乎称"开源安全"） | 【待核实】 | 【待核实】 | 【待核实】[知乎专栏](https://zhuanlan.zhihu.com/p/2087174272473215277)（页面 403，仅标题可核） |
| 《两步验证器》/ OpenAuthenticator | 社区 | HAP 资源站（非官方商店，属侧载分发） | 【待核实】 | 【待核实】[HAP 资源站](https://www.sydxky.cn/detail.php?id=400)、[OpenAuthenticator](https://www.sydxky.cn/detail.php?id=767) |

**供应侧量化观察**：以 "totp harmonyos" 在 GitHub 全站检索，截至 2026-10-18 仅 9 个仓库（[GitHub API](https://api.github.com/search/repositories?q=totp+harmonyos)）；star 最高为 OHOTP 127★、Aigis 54★、kdada 35★，其余多为 0–4★；至少 3 个项目 2025 年后无提交，Aigis 元服务被下架。这印证"个人/小团队为主、维护持续性弱"，但也说明**并非无人区**：2026 年中已有功能完整的作品。

## 二、华为系统内置能力能否替代 TOTP（关键问题）

**官方确认的能力（[华为官网支持页](https://consumer.huawei.com/cn/support/content/zh-cn16091082/)，适用 HarmonyOS 6.0/6.1）**：密码保险箱可保存"应用或网站的账号、密码、通行密钥"，登录时自动填充；支持多设备同步（端到端加密，系统无法读取）；通行密钥（Passkey）可在支持的应用/网站上用指纹或锁屏密码验证，还能把手机作为验证设备扫码登录其他设备；2026-03 的鸿蒙 6.0.0.328 进一步强化通行密钥管理（[百度百科](https://baike.baidu.com/item/%E5%AF%86%E7%A0%81%E4%BF%9D%E9%99%A9%E7%AE%B1)，非官方）。

**结论：华为没有系统级 TOTP 生成器。** 官方密码保险箱文档只覆盖"密码 + 通行密钥"，未提及动态口令生成；"系统验证码"能力主要面向短信验证码与密码填充，不是 RFC 6238。因此 GitHub、OpenAI、AWS、阿里云等站点的 TOTP 无法由系统代答。

**对 GitHub/OpenAI 的替代程度**：两家都支持 passkey——GitHub 明确"passkey 同时满足密码与 2FA 要求"，但同时建议配置 TOTP/SMS 作为兜底，避免设备丢失导致锁号（[GitHub Docs](https://docs.github.com/en/authentication/authenticating-with-a-passkey/about-passkeys)、[GitHub 2FA 文档](https://docs.github.com/en/authentication/securing-your-account-with-two-factor-authentication-2fa/about-two-factor-authentication)）；OpenAI 也提供 passkey 保护（[OpenAI 帮助中心](https://help.openai.com/zh-hans-cn/articles/20001039-passkeys-to-secure-your-openai-account)）。即：**系统 passkey 能减少 TOTP 的日常使用，但不能消灭 TOTP**，尤其大量长尾站点、企业内部系统仍只支持 TOTP。

**两个减分项**：① 网页端 passkey 兼容性存疑——论坛存在"鸿蒙 OS 华为浏览器无法正常使用通行密钥"（[帖子](https://developer.huawei.com/consumer/cn/forum/topic/0203218211635571467)）等提问，范围【待核实】；② 缺少第三方密码管理器/认证器的系统级集成接口（[建议帖](https://developer.huawei.com/consumer/cn/forum/topic/0204203441077536038)），第三方 App 难获 iOS/Android 式自动填充地位，独立认证器"入口价值"受限。

**绕行方案**：官方支持页把"出境易"列为获取境外应用的路径（[华为官网](https://consumer.huawei.com/cn/support/content/zh-cn16057622/)）；社区常提安卓兼容容器"卓易通"，可运行未适配鸿蒙的安卓应用（[腾讯云，2026-03-26](https://cloud.tencent.cn/developer/article/2646600)）。这给"在鸿蒙用安卓版 Bitwarden/Authy"提供灰色路径，但性能、安全与政策稳定性均【待核实】。

## 三、Authy 现状与官方时间线（重点纠偏）

| 时间 | 事件 | 来源 |
|---|---|---|
| 2022-11 起 | Twilio 不再支持 Authy SMS/Voice-only 新客；Authy API 对新客关闭，未来将彻底下线 | 【官方确认】[Twilio Authy 文档](https://www.twilio.com/docs/authy)（页面 dateModified 2026-03-09） |
| 2024-03-19 | **Authy 桌面端（Windows/macOS/Linux）EOL**，安装被失效、设备从账户移除 | 【官方确认】[Twilio 帮助中心](https://help.twilio.com/articles/22771146070299)、[企业版指南](https://help.twilio.com/articles/19753631228315) |
| 2026-03-09（文档更新日） | Twilio 文档仍描述 Authy App 提供 iOS/Android/桌面版本 | 【官方确认】同上 Twilio 文档 |
| 2026-10-18（调研日） | App Store / Google Play 仍提供 Authy 下载 | 【官方确认】Twilio 帮助页给出的[App Store](https://apps.apple.com/us/app/authy/id494168017)、[Google Play](https://play.google.com/store/apps/details?id=com.authy.authy)链接仍有效 |

**准确结论**：网传"Authy 已停服/将停服"不准确。官方唯一明确 EOL 的是**桌面端**（2024-03-19），移动端仍在；不确定性在于 Authy API"未来彻底下线"（无日期）。官方同时确认 **Authy 没有导出功能**，迁移只能逐站关闭再重绑。**Authy 是否有鸿蒙版/上架 AppGallery：检索未见官方版本或商店条目【待核实】**。

## 四、大厂与主流产品鸿蒙现状

| 产品 | 鸿蒙原生版 | 在鸿蒙上的可用方式 | 依据 |
|---|---|---|---|
| Authy（Twilio） | 无 | 无官方途径；安卓容器理论可行【待核实】 | Twilio 官方 |
| Google Authenticator | 无 | 官方仅 Android/iOS | [Google 支持](https://support.google.com/accounts/answer/1066447) |
| Microsoft Authenticator | 无 | 官方仅 Android/iOS；华为设备推送受 Google 服务限制 | [MS Learn，2025-03-04](https://learn.microsoft.com/zh-cn/entra/identity/authentication/concept-authentication-authenticator-app)、[MS Q&A，2024-11-21](https://learn.microsoft.com/en-za/answers/questions/2121755/which-mobile-phone-oss-support-microsoft-authentic) |
| 1Password | 无 | 网页版/扩展可能可用；官方社区仍在收集需求 | [1Password Community](https://www.1password.community/1password-at-home-31/request-the-development-of-huawei-harmonyos-app-3157)、[华为论坛求助](https://developer.huawei.com/consumer/cn/forum/topic/0204198773189641019) |
| Bitwarden | 无 | 官方下载页无鸿蒙入口；社区用卓易通绕行 | [Bitwarden 下载](https://bitwarden.com/download/)、[Chiphell，2025-06-09](https://www.chiphell.com/forum.php?mod=viewthread&tid=2708140) |
| 2FAS | 无 | 移动 App + 浏览器扩展；官网自述 6M+ 下载、4.7 评分 | [2FAS 官网](https://2fas.com/) |
| Aegis | 无官方 | Android 开源认证器；鸿蒙侧仅有社区移植 Aigis | GitHub |
| Ente Auth | 无官方 | 仅社区非官方 ArkTS 移植（alpha，2026-09-29） | [GitHub](https://github.com/october-pig/ente-auth-harmonyos) |
| Proton Authenticator | 无 | 2025-07-31 发布，未见鸿蒙版 | [TechCrunch](https://techcrunch.com/2025/07/31/proton-releases-a-new-app-for-two-factor-authentication/) |
| 华为自家 | 无系统级 TOTP | 官方样例仓库有手表端 TOTP 样例 wrist-auth | [GitHub，2025-10](https://github.com/Explore-In-HMOS/wrist-auth) |

用户抱怨可直接核验的帖子（页面为动态渲染，仅标题/URL 可核，内容【社区信息】）：
[鸿蒙下有什么 2FA 应用推荐嘛？](https://developer.huawei.com/consumer/cn/forum/topic/0207165339119061915)、[在鸿蒙 5.0 的机器上用 Authenticator 的时候遇到问题](https://developer.huawei.com/consumer/cn/forum/topic/0202197657195239910)、[freeotp](https://developer.huawei.com/consumer/cn/forum/topic/0204157801024108303)、[一直用 1Password，现在用纯血鸿蒙手机怎么解决](https://developer.huawei.com/consumer/cn/forum/topic/0204198773189641019)、[虎扑：鸿蒙能支持 Google 验证码吗，2026-04-10](https://bbs.hupu.com/638368548.html)。需剔除信息污染：多个论坛回答声称"鸿蒙可直接装 Google Authenticator/Authy 的 APK"，与 HarmonyOS 5+ 不兼容安卓应用不符（[Yicai，2025-09-30](https://www2.yicaiglobal.com/news/huawei-devices-running-on-harmonyos-5-top-20-million)）。

## 五、鸿蒙端市场规模与目标用户

- **份额**：Counterpoint 数据，2026Q1 鸿蒙占中国手机 OS 市场 19%，连续第 7 个季度超 iOS；全球份额 5%；华为手机中国整体份额 20%（[199IT/快科技，2026-05-28](https://www.199it.com/archives/1830657.html)）。
- **出货**：IDC 数据，2026Q2 中国智能手机出货 6601 万台（同比 -4.3%），华为份额 22.6%、同比 +19.4%，苹果 18.1%（[TechWeb，2026-07-23](https://www.techweb.com.cn/tele/2026-07-23/2977674.shtml)）。
- **设备与生态**：华为 HDC 2026 公布 HarmonyOS 6 设备 6600 万台、注册开发者 1100 万、应用和服务 40 万+（[华为新闻，2026-06-12](https://www.huawei.com/cn/news/2026/6/harmonyos7-hdc)）；2026-09-07 HarmonyOS 7 正式发布，鸿蒙 6/7 设备超 8500 万台、原生应用超 10 万个，预计 Q4 破 1 亿（[科技日报，2026-09-08](https://www.stdaily.com/web/gdxw/2026-09/08/content_576864.html)）；截至 2026-10 设备超 9000 万台、生态应用与服务 45 万个（[证券日报/新浪财经，2026-10-10](https://finance.sina.com.cn/jjxw/2026-10-10/doc-iniusaix6607371.shtml)）。
- **目标用户**：①从 iPhone/安卓换到鸿蒙的技术型用户（开发者、运维/云用户、Web3、跨境）——GitHub 自 2023-03 起强制代码贡献者启用 2FA，官方建议 TOTP 且不建议只依赖 passkey；②企业员工——公司用 Entra/Google Workspace 强制 MFA，而微软/谷歌均无鸿蒙版 Authenticator（Q&A 中 2024-11、2026-03 均有用户追问）；③学生/极客/隐私敏感用户。
- **规模推算【推算，非官方】**：以官方 9000 万台鸿蒙 6/7 设备为基数，若其中 5%–10% 是需要 TOTP 的技术型用户，对应 450–900 万人；若其中 30%–50% 愿装第三方认证器，潜在安装量约 135–450 万。

## 六、竞品功能矩阵对比

| 产品 | 鸿蒙原生 | 算法支持 | 导入 | 导出/备份 | 云同步 | 图标/搜索 | 生物识别 | 卡片/手表/多端 | 价格 |
|---|---|---|---|---|---|---|---|---|---|
| Authy | ✗ | TOTP（6/7 位） | 无导入 | **官方明确无导出**；加密备份+多设备同步 | ✓（自建） | ✓ | ✓ | 桌面已 EOL | 免费 |
| Google Authenticator | ✗ | TOTP/HOTP | 扫码/手动 | 导出二维码（迁移用） | ✓（Google 账号） | 基础 | 系统层 | 无桌面端 | 免费 |
| Microsoft Authenticator | ✗ | TOTP/OATH+推送+Passkey | 扫码/手动 | 无导出（需重绑）【待核实】 | 部分 | ✓ | ✓ | 无鸿蒙 | 免费 |
| 2FAS | ✗ | TOTP | 扫码/手动/文件 | 云备份+手动备份 | ✓（云/手动） | ✓ | ✓ | 浏览器扩展、Apple Watch | 免费 |
| Aegis | ✗（有社区移植） | TOTP/HOTP/Steam | 扫码/文件 | 加密导出 | ✗ | ✓ | ✓ | 仅 Android | 免费开源 |
| Ente Auth | ✗（社区 alpha 移植） | TOTP/HOTP | 扫码/文件 | 导出+E2EE 云同步 | ✓ | ✓ | ✓ | 多端 | 免费/订阅 |
| Bitwarden | ✗ | TOTP（付费版） | 扫码/手动 | 导出 | ✓ | ✓ | ✓ | 多端 | 免费+$10/年 |
| 1Password | ✗ | TOTP | 扫码/手动 | 导出 | ✓ | ✓ | ✓ | 多端 | 订阅 |
| Proton Authenticator | ✗ | TOTP | 扫码/手动 | 导出+E2EE 同步 | ✓ | ✓ | ✓ | 多端 | 免费 |
| 《离线验证器》 | ✓ | TOTP（RFC 6238） | 扫码/手动/GA 批量 | 密码加密备份、批量导出 | ✗（明确无云同步） | ✓ | ✓ 应用锁 | 平板适配；卡片/手表【待核实】 | 免费 |
| Kano | ✓ | TOTP【待核实】 | 【待核实】 | 【待核实】 | 【待核实】 | 【待核实】 | 【待核实】 | 【待核实】 | 免费 |
| 《一日 MFA》 | ✓ | 【待核实】 | 【待核实】 | 【待核实】 | 【待核实】 | 【待核实】 | 【待核实】 | 【待核实】 | 【待核实】 |
| OHOTP/ohtotptoken | ✓（商店状态待核实） | TOTP/HOTP/Steam/Forti | 扫码/文件/Steam | 华为云盘 E2EE 备份、换机迁移 | ✓（华为云盘） | ✓【待核实】 | ✓【待核实】 | 桌面卡片、PC 端 | 免费开源 |

> 说明：大厂列基于各自官方页面与公开资料，未在一手页面核实的单元格均标【待核实】；不做评分/下载量推测。

## 七、结论：用户假设核验、差异化机会、被吞并风险

### 7.1 用户假设核验

| 用户假设 | 判定 | 关键依据 |
|---|---|---|
| "鸿蒙端还没有大厂做" | **成立** | AppGallery 无 Authy/Google/Microsoft/1Password/Bitwarden/2FAS 原生版；原因是海外大厂普遍未适配鸿蒙+认证器免费工具属性，不是华为禁止 |
| "现有产品多为个人开发" | **基本成立** | 《离线验证器》为小团队、AI 辅助；Kano/TickAuth/Aigis/OHOTP 为个人或开源组织；《一日 MFA》开发者未公开 |
| "UI 差" | **部分成立、正在改善** | V2EX 用户评《离线验证器》"东西不错…界面建议再打磨打磨"（2026-07-14）；OHOTP 已有卡片/PC 端完整设计 |
| "功能无保障" | **部分成立** | 多数鸿蒙认证器纯离线、无云同步；Aigis 元服务下架、TickAuth/Aigis 停更；但 OHOTP 已有硬件级存储与 E2EE 云备份 |
| "Authy 停服所以要替代" | **不成立** | 官方仅桌面端 EOL（2024-03-19），移动端仍可用；真正动机是"鸿蒙装不了 Authy+Authy 无法导出" |
| "系统没有替代能力" | **部分不成立** | 密码保险箱+通行密钥是系统级能力，可覆盖部分 passkey 站点；但无 TOTP 生成、网页端兼容性存疑 |

### 7.2 差异化机会（按优先级）

1. **以"迁移"为第一卖点**：Authy 无导出，是最强痛点；提供从 Authy/GA/2FAS/Aegis/Ente/1Password/Bitwarden 的批量导入、逐站迁移清单、恢复码管理与进度看板，支持华为换机迁移。阿里云都发公告提醒备份 MFA（[阿里云，2025-12-23](https://www.aliyun.com/notice/117825)），说明这是行业级未解问题。
2. **E2EE 云同步/备份**：补齐现有鸿蒙 App 最大短板——V2EX 评论反复出现"最关键的还是要能云同步"；可用华为云盘 E2EE、自建 WebDAV 或纯离线可选。
3. **鸿蒙原生体验**：服务卡片/万能卡片直显验证码、控制中心/锁屏入口、手表（华为官方有 wrist-auth 样例）、PC/平板、碰一碰、深色与无障碍——iOS/Android 竞品无法直接复制。
4. **安全透明**：Asset Store Kit/HUKS 硬件级密钥、生物识别、DLP 防截屏、默认零网络权限、开源可审计。社区舆论明确偏好开源（"这一类的还是要使用开源的"）。
5. **从"验证码列表"升级为"账号安全管家"**：passkey 覆盖率检查、迁移建议、恢复码提醒，与系统互补而非对抗。
6. **远期企业场景**：企业 MFA（Entra/飞书/钉钉等）在鸿蒙缺官方 Authenticator，B 端可能更好变现（需合规评估）。

### 7.3 被大厂或系统内置吞并的风险（高→低）

- **高｜系统能力延伸**：密码保险箱+通行密钥已在 HarmonyOS 6/7 落地并持续增强；一旦华为打通网页端 passkey 与第三方自动填充，TOTP 使用频次会下降。应对：不与系统抢"登录入口"，转做迁移、备份、多端、审计等系统不做的脏活。
- **中高｜华为官方验证器**：目前只有官方样例仓库的手表 TOTP 样例，无官方产品证据【待核实】；一旦华为把 TOTP 纳入密码保险箱或推出系统级验证器，C 端需求将被直接吞掉。
- **中｜大厂官方适配**：微软/Google 受 GMS、推送与账号体系限制，短期难做；Ente、1Password、Bitwarden 等可能先以 Web/社区方案进入（Ente 已有社区 alpha 移植）。
- **中｜先行者占位**：《离线验证器》抢到 2026-07 先发位，OHOTP 功能最全（127★、活跃）；商店排名与口碑一旦固化，后来者获客成本上升。
- **低-中｜开源拉低付费意愿**：认证器天然被认为应免费/开源，商业化更可能来自高级同步、企业版、技术支持，而非卖验证码功能。

### 7.4 最不确定的 3 点（建议后续验证）

1. **AppGallery 内各认证器的真实评分、下载量、评论**：网页端 JS 渲染+接口 403，未能获得；直接影响"谁是头部、用户满意度如何"的判断。
2. **华为通行密钥对 GitHub/OpenAI 的实际可用性**：官方称支持应用与网站，但论坛存在"华为浏览器无法正常使用通行密钥"的反馈，无官方兼容列表；这决定系统对 TOTP 的替代强度。
3. **Authy 移动端与 API 的后续 EOL 时间表**：Twilio 仅称"未来将彻底下线"，未给日期；若突然宣布移动端停服，迁移需求会短期爆发。

**其他待核实**：《一日 MFA》《AuthNext》《Kano》的功能与商店数据；OHOTP 是否上架 AppGallery；卓易通运行 Authy/Bitwarden 的可用性与合规风险；华为是否有官方验证器规划；论坛帖的发布日与正文（仅标题可核）。
