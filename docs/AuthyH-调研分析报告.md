# 鸿蒙原生 Authy 替代品 · 调研分析报告

> 历史记录：当时的开发名为 AuthyH，现品牌为 TauthH。

> 项目代号：AuthyH（暂定）
> 报告日期：**2026-10-18**（Asia/Shanghai）
> 阶段：**调研 / 可行性分析阶段——本报告不包含任何项目代码，未创建工程**
> 方法：4 路并行网络调研（平台与分发 / 市场与竞品 / 算法与安全 / 产品与迁移），所有关键事实尽量取官方原文核对；每份子报告均带来源 URL、日期与可信度标注。
> 子报告：[平台与分发](../research/01-platform.md)｜[市场与竞品](../research/02-market.md)｜[算法与安全](../research/03-crypto-security.md)｜[产品与迁移](../research/04-product-migration.md)

---

## 0. 一页结论（TL;DR）

### 0.1 是否值得做

**值得做，但要修正两个前提：**

1. **"鸿蒙端没有大厂做"——成立。** 截至 2026-10，AppGallery 上没有 Authy、Google Authenticator、Microsoft Authenticator、1Password、Bitwarden、2FAS 等任何大厂 TOTP 认证器的鸿蒙原生版；微软、谷歌官方仅 Android/iOS，1Password/Bitwarden 官方仍在收集鸿蒙需求。**窗口是真的。**
2. **"只有个人做、UI 差、功能没保证"——部分成立，但正在被快速填补。** 2026-07 已有《离线验证器》上架（小团队 + AI 辅助开发）；开源项目 [OHOTP/ohtotptoken](https://github.com/OHOTP/ohtotptoken)（MIT，127★，2026-10 仍活跃）已做到 Asset Store Kit 硬件级存储、华为云盘 E2EE 备份、桌面卡片、PC 端。**这不是无人区，而是"需求明确、供给薄弱、头部缺位"的窗口期**，比拼的是产品完成度、迁移体验与信任，而不是"有没有人做"。

### 0.2 三个最关键的发现

| # | 发现 | 对你的意义 |
|---|---|---|
| 1 | **Authy 没有停服**：官方唯一明确 EOL 的是**桌面端**（2024-03-19）；移动端仍在 App Store / Google Play。但官方明确 **Authy 不能导出 token**，迁移只能"逐站关闭 2FA → 重新开启 → 新 App 扫码" | 你换华为后真正卡点不是"Authy 死了"，而是**"鸿蒙装不了 Authy + Authy 无法导出"** → 必须逐个重绑。这是你最真实的痛点，也是新 App 最强的卖点（迁移助手） |
| 2 | **华为系统内置了"半个替代品"**：密码保险箱 + 通行密钥（Passkey）已支持自动填充、多设备 E2E 同步、扫码跨设备验证，但**不生成 TOTP**，无法替 GitHub/OpenAI 的 TOTP 代答 | 不要和系统抢"登录入口"；系统 passkey 会降低 TOTP 使用频次，但长尾站点、企业系统、开发者平台仍长期需要 TOTP。差异化要做"系统不做的脏活"：迁移、备份、可导出、鸿蒙原生体验 |
| 3 | **技术完全可行，且不需要 C++**：HarmonyOS 最新开发套件 26.0.0 / API 26（2026-08-29 发布），ArkTS + `cryptoFramework` 官方支持 HMAC-SHA1（API 9+），安全存储用 Asset Store Kit（AES-256-GCM），生物识别/防截屏/剪贴板管控齐全；TOTP 核心自研约 300–500 行 | 真正的成本不在算法，而在 **UI/UX 打磨、迁移向导、加密备份、测试与上架合规**。个人 + AI 辅助，MVP 约 4–6 周（业余 6–8 周） |

### 0.3 上架比想象中简单（官方已核实）

- 个人开发者可以上架 AppGallery（仅金融/银行/医疗等强监管类目不允许个人提交）；
- **纯离线 TOTP 工具属于官方定义的"单机应用"→ 免 APP 备案**（提审时勾选"单机 APP"即可）；
- **软件著作权是"非必选资质"**（建议有，但不是硬门槛）；
- 常规应用**审核约 24 小时**；最大的拒审风险是审核指南 3.7"已有较多类似应用"→ 必须做差异化；
- 海外分发基本不可行（官方：手机/平板/PC 的 HarmonyOS 消费者服务仅中国大陆，海外仅手表）→ **市场边界=中国大陆**；
- **不建议长期侧载**：调试证书实名 1 年 / 未实名 14 天，"指定设备发布"版本有效期仅 90 天且必须开发者模式。**长期自用最省事的路径是直接免费上架。**

### 0.4 必须接受的三个体验硬约束

1. **服务卡片不能秒级刷新**：三方卡片定时刷新最小 30 分钟、每卡每天 ≤50 次、卡片内时钟回调仅分钟级 → 做不出 Authy 式"桌面 30 秒滚动验证码"。卡片只能做**入口 + 点按刷新/概要显示**。
2. **控制中心快捷入口不对三方开放**（开发者问答口径，2026 年【待核实】是否变化）→ 不要写进 MVP 承诺。
3. **无系统级 TOTP 自动填充能力**（目前仅确认账号密码保险箱 + 扫码能力）→ MVP 用"一键复制 + 返回目标 App"，不要为了自动填充申请无障碍权限（隐私代价过大）。

### 0.5 建议的定位与路线

> **一句话定位：为鸿蒙而生的"本地优先、无账号、可导出、迁移友好"的 TOTP 认证器——换机不再逐个重绑。**

- **第一卖点：迁移**（Authy 无导出 → 迁移向导 + 恢复码清单 + Google Authenticator 迁移码批量导入）；
- **第二卖点：安全与透明**（零网络权限、Asset Store 硬件级存储、加密备份、防截屏、开源核心算法）；
- **第三卖点：鸿蒙原生体验**（服务卡片入口、生物识别、深色模式、平板/折叠屏双栏、系统风格动效）；
- **V1 零联网**（规避备案、隐私与安全风险）；**V2 再做 E2EE 云备份/同步**（需 APP 备案 + 服务器 + 安全责任）；
- **路线**：阶段 0 真机 POC（1 周）→ V1.0 自用版（3–4 周全职）→ 上架（1–2 周）→ V1.1 体验版 → V2.0 多端/商业化。

### 0.6 你现在就能做的过渡方案（不等新 App）

在 iPhone 上逐个把重要账号（GitHub、OpenAI、Google、Microsoft、AWS、Cloudflare、域名/VPS、银行等）**关闭 2FA 再重新开启**，用鸿蒙上已有的认证器（如《离线验证器》或 OHOTP）先扫码接管；旧 iPhone 保留至少 7 天。等自己的 App 出来后，再用标准导出/导入或重新扫码迁移一次（TOTP 标准互通，迁移成本低）。详见 §3.3 的 SOP。

---

## 1. 背景与问题定义

### 1.1 你的场景

- 你原来是 iPhone 用户，用 Twilio Authy 管理 GitHub、OpenAI 等账号的两步验证（TOTP）；
- 换到华为鸿蒙（HarmonyOS NEXT / 5+ / 6+）后，发现：
  - Authy 没有鸿蒙版，安卓 APK 也装不了（HarmonyOS 5+ 不再兼容 AOSP）；
  - AppGallery 里认证器类应用多为个人/小团队作品，UI 与稳定性不能让你放心；
  - 你希望自己做一个**原生鸿蒙 App**，UI/UX 自己可控，内核参考 GitHub 开源实现；
  - 目标：能绑定 OpenAI、GitHub 等所有支持 TOTP 的服务。

### 1.2 本报告要回答的问题

1. 这个市场到底有没有空白？空白有多大、能持续多久？现有竞品做到什么程度？
2. Authy 的真实状态是什么？从 iPhone 迁到鸿蒙新 App，最靠谱的路径是什么？
3. 鸿蒙上做这个 App 技术上可行吗？算法、密钥存储、安全、系统能力有什么坑？
4. 个人开发者能上架吗？要备案/软著吗？不上架自己用行不行？
5. 产品应该做成什么样？MVP 范围、路线图、工时、风险是什么？
6. 需要你先拍板哪些决策？

### 1.3 调研方法与可信度说明

- 平台与合规：优先取华为开发者联盟官方文档原文（部分文档支持 `.md` 直取）、工信部原文；
- 市场：AppGallery 网页为 JS 渲染，**评分/下载量无法抓取，一律不做推测、标【待核实】**；竞品能力以开发者自述/仓库/商店链接为准；
- 算法：RFC 原文 + OpenHarmony/HarmonyOS 官方文档 + 成熟开源实现（注明 License）；
- 产品：Twilio/Authy 官方帮助中心、Google/Apple 官方文档 + 第三方迁移工具文档交叉验证；
- 所有"未取得一手来源"的结论都标注【待核实】，不把推测写成事实。

---

## 2. 市场分析：需求真实，窗口存在，但不是无人区

### 2.1 鸿蒙生态盘子（2026-10）

| 指标 | 数据 | 来源 |
|---|---|---|
| 鸿蒙 6/7 终端设备数 | **突破 9000 万台**（2026-10-01 华为发布会口径；8-20 为 8000 万，9-29 达 9000 万），Q4 预计破 1 亿 | [IT之家 2026-10-01](https://m.ithome.com/html/1009012.htm)、[TechWeb 2026-08-28](https://m.techweb.com.cn/marticle/2026-08-28/2978608.shtml) |
| 中国手机 OS 份额 | 鸿蒙 **19%**，连续 7 个季度超 iOS（2026Q1，Counterpoint）；全球约 5% | [199IT 转 Counterpoint，2026-05-28](https://www.199it.com/archives/1830657.html) |
| 原生应用/生态应用 | 原生应用超 **10 万**；可获取应用与服务超 **45 万**；注册开发者 1100 万 | 同上 + [TechWeb](https://m.techweb.com.cn/marticle/2026-08-28/2978608.shtml) |
| 设备系统版本分布 | API 26（HarmonyOS 7）：18.98%；API 24（6.1.1）：75.02%；API 23：4.11% → **API 20+ 覆盖 99.7%** | [华为官方设备 API 占比，数据截至 2026-10-07](https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/sdk-version-percentage) |

**判断**：9000 万台 ≈ 一个中等国家智能手机存量，且高端机用户与"需要 2FA 的技术型人群"重叠度高。对个人开发者而言，这是一个**足够养活小而美产品、但不足以吸引大厂专程适配**的盘子——这正是你的机会。

### 2.2 竞品地图（2026-10）

#### A. 鸿蒙原生 App（AppGallery / 开发者自述）

| 产品 | 开发者/性质 | 已验证能力 | 明显短板 |
|---|---|---|---|
| **《离线验证器》** | 爱学啊（小团队，AI 辅助开发），2026-07-14 上架 | 离线、扫码/手动、GA 等单个/批量导入导出、密码加密备份、生物识别、Logo、深色、多语言、手机+平板 | **无云同步**（开发者明确说后续才做）；UI 被 V2EX 用户评价"建议再打磨打磨" |
| **OHOTP / ohtotptoken** | 开源组织（MIT，127★，2026-10-14 仍有提交） | TOTP/HOTP/Steam/Forti；Asset Store Kit 硬件级存储；华为云盘 E2EE 备份；换机迁移；DLP 防窥；桌面卡片；PC 端 | 是否上架 AppGallery【待核实】；偏极客、产品化/品牌弱 |
| **Kano 双重验证器** | 个人（MIT，35★，2025-08 后无提交） | TOTP；B 站标题称已上架 AppGallery | 停更风险；功能细节【待核实】 |
| **《一日 MFA》** | 开发者未公开 | 功能/评分【待核实】 | 信息不透明 |
| **2FA（net.const.2fa）** | 个人开发者，2025-08 | 扫码、备份恢复、搜索、滑动删除、从 2FAS/GA 备份导入 | 个人维护、无同步 |
| **Aigis** | 个人（AGPL-3.0，54★） | TOTP/HOTP/Steam；开源元服务 | 社区称因审核问题下架；2025-01 后停更 |
| **TickAuth** | 个人（GPL-3.0） | TOTP/Steam | 2025-01 后停更 |
| **AuthNext / 两步验证器** | 未核实 | 【待核实】 | 【待核实】 |

> AppGallery 真实评分/下载量无法取得（JS 渲染 + 接口 403），**不编造数据**。GitHub 全站 "totp + harmonyos" 仅约 9 个仓库，最高 127★，多个项目已停更——供给仍薄弱，但绝非无人区。

#### B. 开源参考项目（可直接看算法/交互，注意 License）

| 项目 | License | 用途 |
|---|---|---|
| [OHOTP/ohtotptoken](https://github.com/OHOTP/ohtotptoken) | MIT | 鸿蒙原生实现（Asset Store/云备份/卡片/PC）最佳整体参考 |
| [hectorm/otpauth](https://github.com/hectorm/otpauth) | MIT | JS 生态最完整的 TOTP/URI 实现，算法与解析逻辑可移植 |
| [beemdevelopment/Aegis](https://github.com/beemdevelopment/Aegis) | GPL-3.0 | Android 端体验与加密备份最佳参考；**代码不可直接抄进闭源产品** |
| [twofas/2fas-android](https://github.com/twofas/2fas-android) | GPL-3.0 | UI/迁移流程参考（同样不可抄码） |
| [ente/ente](https://github.com/ente/ente) | AGPL-3.0 | E2EE 备份设计参考；AGPL 传染性强 |
| [libcotp](https://github.com/paolostivanin/libcotp) | Apache-2.0 | C 库，若未来走 NAPI 的首选 |
| 华为官方样例 | - | Explore-In-HMOS-Wearable/we-authenticator（手表端）、wrist-auth 等，可作为鸿蒙 API 用法参考 |

#### C. 大厂与主流产品：集体缺席

| 产品 | 鸿蒙原生版 | 当前在鸿蒙上的可用方式 |
|---|---|---|
| Authy（Twilio） | ❌ 无 | 无官方途径；安卓兼容层理论可行【待核实】 |
| Google Authenticator | ❌ 无 | 官方仅 Android/iOS/Web |
| Microsoft Authenticator | ❌ 无 | 官方仅 Android/iOS（华为无 GMS，推送也受限） |
| 1Password / Bitwarden | ❌ 无 | 社区仍在催鸿蒙版；网友用"卓易通/出境易"等安卓容器绕行【社区，风险待核实】 |
| 2FAS / Ente Auth / Proton Authenticator / Aegis | ❌ 无 | Ente 有社区非官方 ArkTS 移植 alpha；Aegis 有社区移植 Aigis |

#### D. 华为系统内置能力：能替代一半，但替代不了 TOTP

- **密码保险箱 + 通行密钥（Passkey）**：官方支持保存密码/通行密钥、自动填充、多设备 E2E 同步、手机扫码作为其他设备的验证器（[华为官网支持页](https://consumer.huawei.com/cn/support/content/zh-cn16091082/)）；
- **但它不生成 TOTP**：官方文档未提供动态口令生成能力；GitHub/OpenAI/AWS/阿里云等长尾站点的 TOTP 无法由系统代答；
- GitHub/OpenAI 都支持 passkey，但 GitHub 官方仍建议保留 TOTP/SMS 兜底（[GitHub Docs](https://docs.github.com/en/authentication/securing-your-account-with-two-factor-authentication-2fa/about-two-factor-authentication)）；
- 网页端 passkey 兼容性有负面反馈（"华为浏览器无法正常使用通行密钥"论坛帖），范围【待核实】；
- **结论**：系统 passkey 会减少 TOTP 的日常使用，但不会消灭 TOTP。至少 3–5 年内，开发者平台、企业 SSO、云厂商、长尾站点仍以 TOTP 为主。

### 2.3 大厂为什么没来（机会窗口的成因）

1. **平台边界**：HarmonyOS 手机/平板/PC 消费者服务目前只在中国大陆分发（官方明文），海外大厂投入产出比低；
2. **产品属性**：认证器免费、无广告、变现弱，大厂缺商业动力；微软/谷歌更倾向用 passkey 绑定自家账号体系；
3. **技术与生态成本**：无 GMS、推送/账号体系不同，微软/谷歌适配动力低；1Password/Bitwarden 等虽有需求但优先级低；
4. **审核与本地化**：隐私政策、备案、中文客服、支付通道都是门槛；
5. **结果**：窗口留给个人/小团队，**窗口期估计 6–18 个月**（取决于华为是否把 TOTP 纳入系统能力、以及大厂是否启动适配）。

### 2.4 用户痛点证据链

- **迁移丢码**：阿里云 2025-12-23 发布官方公告《华为手机升级鸿蒙系统前需备份 MFA》（[阿里云公告](https://www.aliyun.com/notice/117825)）——行业级未解问题；
- **找不到可信原生应用**：华为开发者论坛《鸿蒙下有什么 2FA 应用推荐嘛？》《在鸿蒙 5.0 的机器上用 Authenticator 的时候遇到问题》、虎扑 2026-04"鸿蒙能支持 Google 验证码吗"等；
- **缺云同步/备份**：V2EX《离线验证器》帖下高频评论"最关键的还是要能云同步，不然手机坏了那不得炸了"（[V2EX](https://global.v2ex.co/t/1227168)）；
- **企业用户被卡**：公司强制 Microsoft Authenticator / Entra，鸿蒙无官方客户端，论坛与微软 Q&A 持续有人追问；
- **现有产品短板**：无同步、部分停更/下架、UI 待打磨、开发者多为个人（信任与售后不足）。

### 2.5 对你原始假设的核验

| 你的假设 | 判定 | 说明 |
|---|---|---|
| "鸿蒙端还没有大厂做" | ✅ **成立** | AppGallery 无任何大厂认证器原生版（Authy/Google/Microsoft/1Password/Bitwarden/2FAS 均无） |
| "都是个人做的" | ✅ **基本成立** | 可核验产品以个人/开源组织/小团队为主；《离线验证器》是唯一有完整上架叙事的小团队 |
| "UI/交互很差" | ⚠️ **部分成立、正在改善** | V2EX 用户对《离线验证器》评价"东西不错…界面建议再打磨"；OHOTP 已有卡片/PC 完整设计，不能一概而论 |
| "功能没有保证" | ⚠️ **部分成立** | 多数鸿蒙认证器纯离线、无云同步；Aigis 元服务下架、TickAuth/Aigis 停更；但 OHOTP 已有硬件级存储与 E2EE 云备份 |
| "Authy 停服了所以要替代" | ❌ **不成立（需纠偏）** | 官方仅桌面端 EOL（2024-03-19），移动端仍运营；真正问题是"鸿蒙没有 Authy + Authy 不能导出" |
| "系统没有替代能力" | ⚠️ **部分不成立** | 密码保险箱+passkey 可覆盖部分 passkey 站点，但无 TOTP 生成 |

### 2.6 机会定位（结论）

**不要做"又一个验证码列表"，要做"换机迁移 + 本地优先 + 鸿蒙原生体验 + 安全透明"的组合：**

1. **迁移助手**（最强差异化）：Authy/GA/2FAS/1Password/Bitwarden 导入；逐站重绑向导；恢复码清单与进度看板；
2. **可导出、不锁定**：加密备份文件 + 标准 otpauth 导出；明确"验证码属于你"；
3. **鸿蒙原生体验**：服务卡片入口、锁屏卡片（待核实）、扫码添加、生物识别、防截屏、折叠屏/平板/PC 适配；
4. **安全透明**：零网络权限、Asset Store/HUKS 硬件级存储、开源核心算法、可审计；
5. **不做账号体系**：不绑手机号、不注册、不收集个人信息（对标 Authy 的反面）；
6. **远期**：E2EE 云备份/多端同步（V2，需备案与服务器）、企业版/团队版。

**目标用户画像**（按优先级）：
- ① 从 iPhone/安卓换到鸿蒙的技术型用户（开发者、云用户、跨境/Web3 用户）——GitHub 自 2023 年起强制 2FA，需求刚性；
- ② 企业员工（公司用 Entra/Google Workspace 强推 MFA，但鸿蒙无官方 Authenticator）；
- ③ 隐私敏感/极客用户（偏好开源、本地优先）。

**规模粗估（非官方，仅量级参考）**：9000 万台鸿蒙 6/7 设备中，假设 5%–10% 是需要 TOTP 的技术型用户 → 450–900 万；若 30%–50% 愿意安装第三方认证器 → 潜在安装量约 **135–450 万**。足以支撑一个个人/小团队产品，但不足以支撑重资产投入。

---

## 3. Authy 现状与迁移（你的第一道坎，也是产品最强卖点）

### 3.1 Authy 事实纠偏

| 事项 | 事实 | 来源 |
|---|---|---|
| Authy 消费者移动端 | **仍在运营**（App Store / Google Play 仍可下载，2026-10 核实） | Twilio 官方帮助页链接 |
| 桌面端 | **2024-03-19 已 EOL**（Windows/macOS/Linux 及 Chrome 扩展停服，设备被移出账户） | [Twilio Desktop EOL](https://help.twilio.com/articles/22771146070299) |
| 导出/导入 token | **官方不支持**；官方替代流程=登录网站→关闭 2FA→重新开启→扫新 App | [Twilio: Export or Import Tokens Not Supported](https://help.twilio.com/articles/19753420684059) |
| 加密备份 | 有条件：需自设备份密码（zero-knowledge，忘记不可恢复）；仅服务 Authy 设备间同步 | Twilio 帮助中心 |
| 多设备 | 需开 multi-device + 备份密码；新设备需短信或旧设备批准 | Twilio 帮助中心 |
| 无旧设备恢复 | Account Recovery ≥24 小时，且不重置备份密码 | Twilio 帮助中心 |
| 鸿蒙版 | **无**；官方支持平台未列 HarmonyOS | Twilio System Requirements |
| 安全事件 | 2024-07 Twilio 确认攻击者获取 Authy 约 3300 万用户电话号码（未获取加密种子） | [TechCrunch 2024-07-03](https://techcrunch.com/2024/07/03/twilio-says-hackers-identified-cell-phone-numbers-of-two-factor-app-authy-users/) |

> **注意**：网传"Authy 已停服"不准确，不要基于这个假设做产品叙事。真正可讲的故事是："**Authy 不让你导出，鸿蒙又没有 Authy——所以我们把迁移这件事做到极致。**"

### 3.2 迁移路径对比

| 路径 | 适用 | 优点 | 缺点/风险 | 建议 |
|---|---|---|---|---|
| **A. 恢复码 + 逐站重绑** | 所有人 | 官方支持、零第三方依赖、可控 | 耗时（20 站约 1–2 小时）；旧 iPhone 需可用 | ⭐ **主路径** |
| **B. 旧 iPhone 过渡期保留** | 所有人 | 风险最低、可回退、可双端比对 | 需两机并行一段时间 | ⭐ **必做前提** |
| **C. Google Authenticator 导出 QR 导入** | 原 GA 用户 | 官方机制、一次多账号（`otpauth-migration://`） | Authy 用户不适用 | 做成产品 P0 导入能力 |
| **D. iOS 26 Apple Passwords 跨 App 导出** | 原 iCloud 钥匙串用户 | iOS 26 起可导出密码/通行密钥/**2FA 验证码**（FIDO CXF/CXP） | **目标 App 必须在同一台 iPhone**，无法直达鸿蒙；跨平台需密码管理器中转，链路【待核实】 | P2/文档指引 |
| **E. 非官方导出工具** | 极客 | 免逐站重绑 | 可能违反 Twilio ToS；手机号/备份密码交给第三方；明文种子泄露=全部 2FA 失守；API 变更即失效 | ❌ **不推荐、不内置、不教学** |

### 3.3 给你的迁移 SOP（建议内置为产品向导）

**阶段 0：换机前 1–2 天（旧 iPhone）**
1. 盘点 Authy 里全部账号（issuer + 账号名），记下数量；不要截含验证码的图；
2. 确认 Authy **备份密码**已知、multi-device 已开；
3. 逐站准备**恢复码/备用码**（离线保存：打印或密码管理器），重点：GitHub、OpenAI、Google、Microsoft、Cloudflare、AWS、域名/VPS、网银/券商；
4. 旧 iPhone **不抹机、不退出 Authy**；新手机装好新 App、完成初始化与生物识别、校准系统时间。

**阶段 1：先用低风险账号跑通**
1. 旧 iPhone 用 Authy 登录目标站点 → 关闭 2FA → 立即重新开启 → 扫新 App 二维码；
2. 若站点允许保留多个验证器，先让双端共存，比对验证码一致后再移除旧端；
3. 保存新的恢复码，用新 App 完整登录验证一遍。

**阶段 2：关键账号逐个处理**
- 开发者/云：GitHub、GitLab、Cloudflare、AWS、GCP、Azure、npm；
- AI 服务：OpenAI、Anthropic/Claude；
- 根账号：Google、Microsoft、华为账号、iCloud/Outlook/Proton；
- 金融支付：网银、券商、PayPal、Stripe、交易所；
- 企业/基础设施：公司 SSO（Entra/Okta）、VPN、服务器、域名/DNS；
- 需要旧设备批准或人工审核的，安排在旧 iPhone 在线、网络稳定时操作；银行/企业账号分 2–3 天做，避免风控。

**阶段 3：收尾**
1. 每个账号用新 App 登录一遍（尤其"只允许一个验证器"的站点）；
2. 生成**加密备份文件**并异地保存；另存纸质恢复信息；
3. Authy 里的 token 保留 7 天观察后再删；旧 iPhone 抹除前，确认新 App 备份可还原。

> 时间预期：20 个账号约 1–2 小时；含银行/企业账号建议分 2–3 天。

### 3.4 产品化：迁移助手（最强差异化功能）

- **账号盘点向导**：让用户列出要迁移的站点，生成可勾选清单（预置 GitHub/OpenAI/Google 等常见站点 + 恢复码入口链接）；
- **逐站引导**：每个站点给出"关闭 2FA → 重开 → 扫码 → 保存恢复码"的图文步骤与进度状态；
- **恢复码管理**：本地加密保存每个站点的恢复码（可选，需明确安全提示），到期提醒；
- **批量导入**：Google Authenticator 迁移二维码、otpauth URI、Bitwarden JSON、1PUX、2FAS/Aegis/Ente JSON；
- **双端比对**：迁移期间显示二维码，支持"旧 App 与新 App 验证码一致"校验；
- **导出与灾备**：加密备份文件 + 标准 otpauth 导出二维码/文件；明确"导出即明文密钥等价物"的警告。

### 3.5 导入格式优先级

| 优先级 | 来源 | 载体 | 说明 |
|---|---|---|---|
| **P0** | 任意 TOTP 服务 | `otpauth://` 二维码 / 手动 Base32 | 通用能力，必须稳 |
| **P0** | Google Authenticator | `otpauth-migration://` 迁移二维码 | 一次多账号；注意 GA 不携带 period（固定 30s）、digits 仅 6/8、多张码按 batch 拼接 |
| **P1** | Bitwarden JSON（`login.totp`）、1PUX、2FAS/Aegis/Ente JSON | 文件导入 | 承接密码管理器用户 |
| **P2** | Apple Passwords（iOS 26 CXF） | 同设备 App 传输 | 无法直达鸿蒙，做文档指引 |
| **不做** | Authy | 无官方导出 | 只做 SOP，不做非官方提取 |

---

## 4. 技术可行性

### 4.1 平台与工具链（截至 2026-10-18）

| 项 | 事实 | 来源 |
|---|---|---|
| 最新开发套件 | **HarmonyOS 26.0.0 / API 26.0.0**（2026-08-29 Release）；版本号改为 SemVer | [官方版本清单](https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/overview-allversion) |
| 版本对照 | 6.0.0=API 20（2025-09-25）、6.0.1=API 21、6.1.1=API 24（2026-05-26）、26.0.0=API 26 | 同上 |
| DevEco Studio | 26.0.0 Release（26.0.0.851 Patch，2026-09-23）；鸿蒙电脑版 Beta1 2026-10-08 公测 | [DevEco 26.0.0 特性](https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/deveco-studio-new-features-2600) |
| 设备分布 | API 26=18.98%、API 24=75.02%、API 23=4.11% → API 20+ 覆盖 99.7% | [设备 API 占比](https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/sdk-version-percentage) |
| 建议 minSdk | `compatibleSdkVersion = 6.0.0(20)`，覆盖 99.7% 设备 | 同上 |
| 语言 | ArkTS 1.1（现行）；ArkTS 1.2 静态化在商用 SDK 的状态【待核实】，MVP 按 1.1 即可 | 官方文档/上游 PR |
| Native | Node-API 可用，但**本项目不需要 C/NAPI** | 官方文档 |
| 三方库 | ohpm 可用；已有若干 OTP 库（见 §4.3），但下载量小、无安全审计 | ohpm |

> 小纠偏：网上有"HarmonyOS 7 于 2026-09-07 发布"的说法，权威官方 Release 日期是 **2026-08-29（API 26.0.0）**；HarmonyOS 7.0.0.105 于 8 月底开始推送，9 月初为媒体发布口径，具体"正式发布日"【待核实】。不影响技术判断。

### 4.2 TOTP 内核：需要实现什么（全部有标准可依）

| 模块 | 要点 | 坑 |
|---|---|---|
| HOTP（RFC 4226） | 8 字节大端计数器；HMAC → 动态截断（offset=hash[last]&0x0f，取 4 字节、屏蔽最高位、mod 10^digits） | 计数器需持久化（HOTP 每次使用后 +1） |
| TOTP（RFC 6238） | `T = floor((UnixTime - T0)/period)`，T0=0，period 默认 30s；支持 SHA1/256/512、6/7/8 位 | 时间源只有系统时间；需提示用户开启自动对时 |
| Base32 | RFC 4648 字母表 A–Z2–7，大小写不敏感，`=` 可省略 | 非法字符/长度应拒绝；需自研（cryptoFramework 无 Base32） |
| otpauth URI | `otpauth://totp/LABEL?secret=&issuer=&algorithm=&digits=&period=` | label 前缀与 issuer 参数冲突；issuer 含冒号；URL 编码 |
| Google 迁移协议 | `otpauth-migration://offline?data=<base64(protobuf)>` | **无加密、无有效期**；不携带 period；digits 枚举仅 6/8；多张码按 batch_id/index/size 拼接，混拼会静默出错 |
| Steam Guard | 5 位、自定义字母表 `23456789BCDFGHJKMNPQRTVWXY`、SHA1、30s | issuer=Steam 特殊识别；不是标准 otpauth |
| 时钟漂移 | 校验方容忍 ±1 步；可在 UI 允许单服务偏移校准 | 手机时间被手动修改会导致全部错码 |

**正确性保障**：使用 RFC 6238 官方测试向量（如 secret=`12345678901234567890`、T=59s、SHA1、8 位 → `94287082`）做单测；再与 ohpm `@yansongda/otp`（MIT）或 hectorm/otpauth（MIT）做差分测试。

### 4.3 鸿蒙实现路线对比与推荐

| 路线 | 优点 | 缺点/风险 | 结论 |
|---|---|---|---|
| **A. ArkTS + `cryptoFramework` HMAC（自写 Base32/截断/URI）** | 官方密码库、API 9+、同步/异步接口、无额外依赖、性能足够（HMAC 亚毫秒级） | 需自写 ~300–500 行；Kit 不支持多线程并发（串行排队即可）；种子在应用内存短暂出现 | ⭐ **MVP 主路径** |
| B. 纯 ArkTS 手写 SHA1/HMAC | 零依赖、全同步、可审计 | 自研哈希易错、需大量测试向量；收益低 | 只自写 Base32/截断/URI |
| C. C/NAPI（libcotp/OpenSSL） | 复用成熟 C 实现、最快、逻辑藏 so | 构建/ABI/崩溃/升级/包体成本；GPL 库有许可风险 | 完整版可选，非必要不引入 |
| D. Web 组件跑 JS otpauth | 复用 JS 生态 | 种子进 Web 上下文（攻击面扩大）、Web Crypto 能力【待核实】、交互卡顿 | ❌ 不推荐 |
| E. HUKS HMAC（种子不出安全环境） | 安全上限最高 | **HUKS 官方 HMAC 规格只列 SHA256/384/512/SM3，不含 SHA1**；会话开销；种子无法导出做备份/换机 | 完整版高安全选项，需真机实测后定 |

**推荐**：MVP = 路线 A。TOTP 逻辑很小，正确性用 RFC 向量锁定；安全收益最大的不是"换算法"，而是**存储 + 备份 KDF + UI 防泄露**三件事。

**ohpm 现有 OTP 库**（参考/差分测试用，不作唯一信任根）：`@yansongda/otp`（MIT，2026-10-06，走系统 cryptoFramework）、`otplibrary`（Apache-2.0）、`totp-generator`（MIT）、`steam-totp`（MIT）、`@dove/hotp-generator`（Mulan PSL v2）。

**开源参考 License 注意**：hectorm/otpauth（MIT，可移植）、libcotp（Apache-2.0）、google-authenticator-android（Apache-2.0，已归档）可用；Aegis/2FAS（GPL-3.0）、Ente（AGPL-3.0）**只能参考思路，不可抄码进闭源产品**。

### 4.4 安全架构（推荐设计）

```
┌───────────────────────────────────────────────────────────┐
│                         UI 层（ArkUI）                     │
│  列表 / 详情 / 扫码添加 / 迁移向导 / 设置 / 服务卡片        │
│  防截屏(setWindowPrivacyMode) · 生物识别解锁(UserAuth)     │
└────────────────────────────┬──────────────────────────────┘
                             │
┌────────────────────────────▼──────────────────────────────┐
│                     TOTP 核心（纯 ArkTS）                  │
│  Base32 · HOTP 截断 · otpauth URI · GA 迁移 protobuf       │
│  Steam Guard · 时钟偏移校准                                │
│  ── HMAC 调用 cryptoFramework（SHA1/256/512，API 9+）      │
└────────────────────────────┬──────────────────────────────┘
                             │
┌────────────────────────────▼──────────────────────────────┐
│                     安全存储层（官方 Kit）                  │
│  Asset Store Kit（API 11+）：每个账号一条资产              │
│   SECRET=种子；DATA_LABEL_CRITICAL=元数据 JSON；≤1KB/条   │
│   AES-256-GCM，加解密在安全环境；可设"需用户认证"访问控制   │
│  卸载即清除 → 必须靠"加密备份文件"做灾备                    │
└────────────────────────────┬──────────────────────────────┘
                             │
              用户口令加密备份文件（scrypt + AES-256-GCM）
              可存本地/网盘/电脑；V2 再考虑 E2EE 云同步
```

**关键决策与理由**

1. **种子存哪里：MVP 用 Asset Store Kit**
   - 每条一个账号（SECRET ≤1KB；TOTP 种子通常 20–32 字节，完全够）；
   - AES-256-GCM、密钥在 HUKS、按应用隔离；
   - 可设访问控制（解锁状态/需用户认证，认证有效期最长 10 分钟）；
   - **卸载即清除**，不依赖系统备份/手机克隆；
   - 元数据（issuer/account/排序/图标）放 `DATA_LABEL_CRITICAL` 属性或加密数据库。
2. **为什么不用 HUKS 存种子**：HUKS 密钥不可导出，意味着**应用自己也无法导出**→ 换机/重装/丢机都无法恢复，且 HUKS HMAC 官方规格不含 SHA1（TOTP 主流）。HUKS 留到 V2 做"保险库主密钥 + 生物识别 AuthToken"更合适。
3. **加密备份（MVP 必须做）**：
   - 文件格式：`magic("AHBK1") | 版本 | kdfId | KDF 参数 | salt(16) | nonce(12) | AES-256-GCM 密文 | tag(16)`，AAD 绑定文件头防篡改；
   - KDF：**scrypt(N=2^15, r=8, p=1)**（API 16+；对齐 Aegis 公开参数）+ **AES-256-GCM**；低版本兜底 PBKDF2-HMAC-SHA256 ≥60 万次（API 11+）；Argon2 鸿蒙不可用；
   - 口令强度提示（≥12 位）+ 文件头写 KDF 参数版本（未来可升级）+ 导出即警示"等同于明文密钥"。
4. **解锁与防泄露**：
   - 生物识别（UserAuth 系统控件，禁止后台发起；无生物识别降级锁屏密码）；
   - 切后台超过 30 秒清空内存明文并重新锁定；
   - 验证码页/详情页开启 `setWindowPrivacyMode(true)`（API 9+），最近任务显示隐私蒙层；
   - 复制验证码用 `ShareOption.LOCALDEVICE`（禁止跨设备），60 秒后 `clearData`；
   - **不申请 `INTERNET` 权限**：零联网是强隐私卖点，也能规避"联网应用需备案"。
5. **威胁模型（简版）**：

| 威胁 | 影响 | 缓解 |
|---|---|---|
| 设备丢失/被盗 | 种子外泄 | 系统锁屏 + Asset 访问控制 + 生物识别 + 防截屏；用户另存加密备份 |
| 备份文件泄露 | 离线爆破 | scrypt 高成本 KDF + 强口令 + 参数版本化；禁止把种子放进系统备份 |
| 恶意应用/仿冒 | 读种子/劫持剪贴板 | 沙箱 + Asset 属主隔离 + LOCALDEVICE 剪贴板 + 不导出组件 |
| 系统被 root/调试 | 绕过沙箱 | TEE 内加解密仍有效；sysIntegrity/SafetyDetect 风险提示；不承诺绝对安全 |
| 服务端被攻破 | OTP 被绕过 | 超出 App 范围；引导恢复码/硬件密钥，TOTP 仅作第二因素 |
| 肩窥/录屏 | 验证码被看到 | 隐私模式 + 可选"默认隐藏验证码" |

### 4.5 必须接受的技术约束（会影响产品设计）

| 约束 | 事实 | 设计对策 |
|---|---|---|
| 服务卡片不能秒级刷新 | 定时刷新最小 30 分钟、每卡每天 ≤50 次；卡片内 TextClock 回调仅分钟级 | 卡片做"入口 + 点按刷新/显示账号列表"；不承诺实时倒计时 |
| 控制中心入口未开放 | 开发者问答口径（2026【待核实】是否变化） | 不做承诺 |
| 无 NTP 时间接口 | 只有系统时间；`getAutoTimeStatus`（API 21+）可查是否开启自动对时 | 检测到关闭时提示校准；允许单服务偏移校准 |
| HUKS HMAC 不含 SHA1 | 官方规格仅 SHA256/384/512/SM3 | MVP 不用 HUKS 做 HMAC；完整版真机实测再定 |
| Asset Store 单条 ≤1KB、高频读写不友好 | 官方规格 | 逐条存储、列表从元数据缓存读取，种子按需取 |
| 系统备份/克隆不保证带走 Asset 数据 | 卸载即清；TRUSTED_ACCOUNT 云同步"预埋能力、当前不支持" | 加密导出/导入必须进 MVP；文档明确"别指望手机克隆" |
| 无 TOTP 自动填充 API | 目前仅确认密码保险箱/扫码 | 复制 + 返回目标 App；不申请无障碍权限 |
| 多线程并发限制 | cryptoFramework 不支持并发 | 出码串行/队列 |

### 4.6 分发与合规（已核实，门槛比预期低）

#### 上架 AppGallery（推荐）

| 事项 | 结论 |
|---|---|
| 开发者资质 | 华为账号 + **实名认证**即可；个人开发者可上架（金融/银行/医疗等强监管类目除外） |
| APP 备案 | **单机应用免备案**（官方 Checklist 明文：无需备案类型=单机应用、境外应用；单机=未通过公共互联网提供互联网信息服务），提审勾选"单机 APP" |
| 软著 | **非必选资质**，建议申请；若提交，应用名称须与软著一致 |
| 隐私合规 | 首启隐私政策弹窗、先同意后收集、如实填隐私标签 |
| 审核周期 | 常规 **24 小时**；复杂/节假日延长 |
| 主要拒审风险 | 审核指南 3.7"已有较多类似应用"（同质化）→ 差异化命名/图标/功能/高质量 UX；3.8 发布包不得为可调试版本 |
| 费用 | 官方无"上架费/年费"条目；社区口径免费【待核实】 |
| 海外分发 | 基本不可行：HarmonyOS 手机/平板/PC 消费者服务仅中国大陆（手表除外） |

> ⚠️ **边界条件**：一旦加入云同步、在线图标库、检查更新等任何联网功能，应用即变为"互联网信息服务"→ 需 APP 备案（走接入商，选鸿蒙平台并填报鸿蒙包名），同时隐私合规要求升级。**这是 V1 保持零联网的关键原因。**

#### 不上架、仅自用

| 路径 | 有效期 | 限制 |
|---|---|---|
| DevEco 调试签名 + 真机 | 调试证书**实名 1 年 / 未实名 14 天**；每账号最多 3 张；设备 ≤100 台 | 需开发者模式 + USB 调试；证书过期应用启动被拦截 |
| "指定设备发布" | 版本有效期 **90 天**（自设备首次安装起算） | ≤100 台；必须开发者模式；仅中国大陆 |
| 上架 AppGallery | 发布证书 3 年，在架应用不受证书到期影响 | 需实名、提审（单机免备案） |

**建议**：直接免费上架，而不是长期侧载（侧载要反复签名/重装，且纯净模式增强防护可能禁止安装未过华为检测的应用）。自用阶段可先用调试签名跑，但开发完成即走发布流程。

### 4.7 技术结论

- **无硬阻塞**：HMAC-SHA1、安全存储、生物识别、防截屏、扫码、深色模式全部有官方能力；ArkTS 一门语言即可，**不需要 C++/NAPI**；
- 主要工作量在**产品层**（迁移向导、加密备份、列表/搜索/图标、平板适配）与**测试**（RFC 向量、导入导出回归、真机兼容）；
- 三个必须做真机 POC 的点：服务卡片实际刷新行为、`setWindowPrivacyMode` 覆盖范围、Asset Store 在手机克隆/卸载重装下的行为。

---

## 5. 产品方案建议

### 5.1 定位与设计原则

**定位**：为鸿蒙而生的本地优先 TOTP 认证器——**迁移友好、无账号、可导出、安全透明**。

**设计原则**：
1. **本地优先**：种子不出设备（V1 零联网），无账号、无手机号、无遥测；
2. **可迁移**：导入导出是核心功能，不是附属设置；迁移向导是一等公民；
3. **快**：冷启动 <1 秒；进首页 3 秒内可复制验证码；单手可达；
4. **克制的系统集成**：只做系统稳定开放的能力（卡片入口、扫码、生物识别、防截屏），不承诺未开放入口；
5. **安全透明**：核心算法开源、隐私政策直白、导出即警示、恢复码提醒；
6. **与系统互补**：不抢 passkey 的活，做系统不做的迁移/备份/多端。

### 5.2 MVP 功能清单（P0/P1/P2）

| 优先级 | 功能 |
|---|---|
| **P0** | TOTP 引擎（SHA1/256/512、6/7/8 位、30/60s、时钟偏移）；扫码/手动/相册添加；**Google Authenticator 迁移码批量导入**；Asset Store 加密存储；生物识别应用锁 + 防截屏 + 剪贴板自动清空；搜索（拼音/首字母）/置顶/排序/一键复制 + 倒计时环；**加密备份文件导出与恢复**；**迁移助手（Authy/GA SOP + 恢复码清单 + 进度）**；深色模式与基础无障碍；中文/英文 |
| **P1** | 服务卡片（入口 + 点按刷新）；批量导入（Bitwarden JSON、1PUX、2FAS/Aegis/Ente）；离线图标包 + 自动匹配/自定义；分组/标签/批量操作；平板/折叠屏双栏；应用锁超时与最近任务遮罩；HOTP/Steam Guard |
| **P2** | 可选 E2EE 云备份/多端同步（需备案+服务器）；锁屏卡片（待核实）；鸿蒙 PC/手表；Passkey 管理与安全体检（passkey 覆盖率检查）；恢复码高级管理；企业版/团队版 |

### 5.3 鸿蒙差异化体验（能做 vs 不能承诺）

| 能力 | 结论 | 产品化方式 |
|---|---|---|
| 服务卡片（Form Kit） | ✅ 可用，但不能秒刷 | 桌面显示"打开/最近使用账号"+ 点按刷新；不做实时倒计时 |
| 锁屏卡片 | 【待核实】开放条件 | 只做预研，不进 MVP 承诺 |
| 控制中心入口 | ❌ 未对三方开放（待核实） | 不做 |
| 统一扫码（Scan Kit） | ✅ | 扫码添加、GA 迁移码导入（P0） |
| 生物识别（UserAuth） | ✅ | 应用锁/敏感操作 |
| 防截屏（setWindowPrivacyMode） | ✅ | 验证码页默认开启，可临时关闭（截图分享场景） |
| 剪贴板管控 | ✅ | 复制 + 60s 清空 + LOCALDEVICE，不跨设备 |
| 折叠屏/平板/PC | ✅ 响应式布局 | 双栏：左列表右详情；PC 端 V2 预研 |
| 深色模式/无障碍 | ✅ | 深浅色、字体缩放、读屏、对比度 |
| 实况窗/通知 | ✅ Live View Kit | V2：验证码到期提醒（需谨慎，默认关） |
| 手表 | 官方有 TOTP 样例（wrist-auth） | V2 预研 |

**差异化排序**：迁移助手 → 服务卡片入口 → 无账号+可导出 → 安全（防截屏/剪贴板/零联网）→ 平板/折叠屏 → 未来多端。

### 5.4 信息架构与关键页面（建议）

```
底部/侧边导航（2 个主入口）
├── 验证码（首页）
│   ├── 搜索框（支持拼音/首字母）
│   ├── 分组/标签（P1）
│   ├── 账号列表：图标 + issuer + 账号 + 验证码 + 倒计时环
│   └── 长按/左滑：复制、置顶、编辑、删除
├── 设置
│   ├── 安全：应用锁、锁定超时、防截屏开关、剪贴板清理
│   ├── 备份与恢复：加密导出、导入、上次备份时间提醒
│   ├── 迁移助手：Authy/GA 引导、恢复码清单、进度
│   ├── 外观：深浅色、字体大小
│   └── 关于：隐私政策、开源许可、免责声明
└── 添加（悬浮 + / 扫码）
    ├── 扫一扫（otpauth / GA 迁移码）
    ├── 手动输入（issuer/账号/Base32/高级参数）
    ├── 从相册识别二维码
    └── 批量导入（文件）
```

**关键交互细节**：
- 首页点按验证码即复制，Toast 显示"已复制，60 秒后自动清除"；
- 验证码默认显示，倒计时环 <5 秒时变色提醒；
- 添加成功后立即提示"请保存恢复码"并展示站点入口；
- 备份未完成时首页顶部常驻提醒条（不要打扰过度，可关闭）；
- 迁移向导内嵌"验证码一致性校验"（旧 App/新 App 同时显示）。

### 5.5 视觉与交互基调（建议）

- 与 HarmonyOS 原生设计语言一致：系统字体、卡片式列表、大间距、圆角、克制动效；
- **深色优先**（工具类高频夜间使用），浅色模式完整适配；
- 验证码使用等宽数字字体 + 大字号，倒计时环/进度条为主视觉；
- 图标：内置离线图标包（按 issuer 匹配）+ 自定义（不联网抓取）；
- 动效：切页/复制/倒计时仅轻量反馈，不做花哨动画（安全工具需要"稳"的感觉）；
- 无障碍：读屏可读出"GitHub 验证码 123456，剩余 18 秒"。

### 5.6 明确不做（V1）

- ❌ Authy 非官方导出/破解（法律与安全风险，且随时失效）；
- ❌ 无障碍自动填充（隐私代价过大，且系统未开放 TOTP 填充）；
- ❌ 云同步/账号体系/社交登录（V1 零联网）；
- ❌ 广告、付费墙挡核心功能；
- ❌ 承诺"绝对安全/军工级加密"等营销话术；
- ❌ 控制中心入口、实时刷新卡片等未开放能力。

---

## 6. 路线图、工时与成本

### 6.1 阶段划分

| 阶段 | 内容 | 周期（全职） | 产出 |
|---|---|---|---|
| **0. POC + 原型** | 真机验证 3 个硬约束（卡片/防截屏/Asset Store）；交互线框图；迁移 SOP 实测 | 3–5 天 | POC 结论 + 原型 + 确认范围 |
| **1. V1.0 自用版** | P0 全部（引擎、存储、导入、备份、迁移助手、搜索、深色） | 3–4 周 | 自己 30+ 账号迁移完成，日常使用 |
| **2. 上架** | 图标/截图/隐私政策/实名/提审（单机免备案）；邀请测试 | 1–2 周 | AppGallery 上架 |
| **3. V1.1 体验版** | 服务卡片、批量导入、图标包、分组、平板双栏 | 3–4 周 | 口碑与留存提升 |
| **4. V2.0 多端/商业化** | E2EE 云备份/同步（备案+服务器）、PC/手表预研、买断/订阅 | 6–8 周 | 商业化验证 |

> 业余时间开发：周期约 ×1.5–2；AI 辅助编码可压缩 20–30%（参考《离线验证器》的做法），但安全与迁移逻辑建议人工 review。

### 6.2 工时估算（MVP，人日）

| 模块 | 人日 |
|---|---|
| 交互设计 + 视觉（可先用系统风格） | 4–6 |
| 工程/架构/存储层 | 6–8 |
| TOTP 引擎 + 导入解析（含测试向量） | 8–10 |
| UI 页面（列表/详情/添加/设置/迁移向导） | 10–14 |
| 加密备份 + 生物识别 + 防截屏 + 剪贴板 | 5–7 |
| 测试与真机兼容（含导入导出回归） | 5–8 |
| 上架合规（隐私政策/素材/提审） | 2–3 |
| **合计** | **约 40–56 人日** |

### 6.3 成本估算

| 项 | 费用 |
|---|---|
| 华为开发者账号/实名/上架 | 官方未列费用，社区口径免费【待核实】 |
| 软著（可选） | 官方登记免费（约 30–60 天）；加急/电子版权认证数百元 |
| 设计/图标/字体 | 0–1000 元（可自绘/开源资源，注意授权） |
| V2 云同步服务器 | 起步约 ¥100–300/月（轻量 E2EE 同步，不含对象存储） |
| 时间成本 | 最大成本：MVP 约 1–2 个月全职 |

### 6.4 验收标准（V1.0）

- 你自己 30+ 个账号（含 GitHub/OpenAI/Google/Microsoft/AWS/Cloudflare）全部迁移成功，连续 14 天 0 错码；
- 冷启动 <1 秒；复制验证码 ≤2 次点击；搜索响应 <200ms（100 账号）；
- 加密备份导出 → 卸载重装 → 导入恢复，100% 还原；
- GA 迁移码批量导入 20 账号成功；导入失败有可读错误提示；
- 隐私模式/防截屏/剪贴板清理生效；
- 无崩溃（DevEco Testing 自检通过），上架审核通过。

---

## 7. 风险清单与对策

| 风险 | 概率/影响 | 对策 |
|---|---|---|
| **审核同质化被拒（3.7）** | 中/中 | 差异化命名/图标；把"迁移助手"做成核心功能而非附属；首发文案强调"Authy 迁移"；准备 2–3 个备选名称 |
| **华为系统内置 TOTP 吞并市场** | 中高/高 | 差异化做迁移、备份、多端、审计；开源透明；不把"看码"当唯一价值 |
| **大厂（微软/1Password 等）启动鸿蒙适配** | 中/中 | 先发速度 + 鸿蒙原生体验 + 本土化（备案/客服/支付）；保持开源社区口碑 |
| **迁移摩擦导致用户放弃（最大流失点）** | 高/高 | 迁移向导 + 图文/视频 SOP + GA 批量导入 + 旧机过渡方案 + 恢复码清单 |
| **未备份导致丢码投诉（致命）** | 低/致命 | 强制/高频备份引导；导出文件离线保存；免责声明；恢复码提醒；V2 云备份可选 |
| **云同步带来的合规与安全责任** | 中/高 | V1 不做；V2 做 E2EE（密钥不上云）+ APP 备案 + 隐私政策更新 + 安全审计 |
| **卡片/自动填充等承诺不达预期** | 中/中 | 先真机 POC；只承诺"点按刷新/入口"；文案预期管理 |
| **安全漏洞/供应链风险** | 低/致命 | 零网络权限；自研薄核心 + RFC 向量；第三方库仅参考不盲用；开源接受审计；漏洞响应渠道 |
| **商业化困难（免费竞品多）** | 高/中 | 免费+捐赠起量；买断 ¥18–38；订阅 ¥6–12/年对应云备份/多端；长期 B2B |
| **平台政策变化（备案界定/卡片能力/自动填充 API）** | 中/中 | 持续关注华为开发者公告；保持"单机免备案"边界；卡片/锁屏能力按官方文档节奏迭代 |

---

## 8. 需要你拍板的 8 个问题

1. **目标定位**：只自己用？自用 + 上架给社区？还是想做商业化产品？（决定投入与合规深度）
2. **联网边界**：能接受 V1 零联网、无云同步吗？若必须同步，愿意自己搭服务器/付费吗？（决定是否需要 APP 备案与后端）
3. **上架意愿**：是否愿意实名 + 免费上架 AppGallery？（强烈建议：长期自用也比侧载稳）
4. **迁移来源与规模**：Authy 里大约多少账号？是否还有 Google Authenticator / iCloud 密码 / 1Password / Bitwarden 需要导入？（决定导入格式优先级）
5. **开源策略**：核心算法/格式解析是否开源？（建议开源核心 + 闭源 UI/云服务；能提升信任，但降低商业壁垒）
6. **投入强度**：独立开发还是组队？每周可投入多少小时？期望多久出 MVP？（1 个月自用 vs 3 个月精致上架）
7. **品牌**：产品名/英文名/图标风格偏好？是否要与 Authy 品牌切割（避免混淆）？
8. **底线要求**：iOS 端是否还需要保留（跨端同步）？是否要求未来支持鸿蒙 PC/手表？

---

## 9. 建议的下一步（动手前的最后一公里）

> 按你的要求，本阶段只做调研分析，**没有写任何项目代码**。确认方向后，建议按以下顺序启动：

1. **先做 3 个真机 POC（1–2 天）**：① 服务卡片实际刷新行为；② `setWindowPrivacyMode` 与最近任务快照效果；③ Asset Store Kit 在手机克隆/卸载重装下的行为。这三个点决定产品承诺边界。
2. **产出详细 PRD + 线框图**（含迁移向导流程、备份格式、页面清单）；
3. **产出技术方案设计**（模块划分、数据模型、Asset Store 表结构、备份文件格式、测试计划）；
4. **先按 §3.3 完成你自己的账号迁移**（用现有 App 过渡），同时验证迁移 SOP 的每一步——这是最好的需求输入；
5. **确认范围后**再创建鸿蒙工程，按 V1.0 清单开发、自用、上架。

我可以继续帮你做：**① PRD/交互线框；② 技术方案与数据模型；③ 迁移 SOP 陪跑清单；④ 真机 POC 验证清单；⑤ 上架材料（隐私政策/审核文案/商店截图脚本）**。你确认方向后告诉我从哪一步开始。

---

## 附录 A：四份子报告索引

| 报告 | 文件 | 内容 |
|---|---|---|
| 调研 A：平台与分发可行性 | [research/01-platform.md](../research/01-platform.md) | 版本/API/DevEco、设备分布、上架与备案、签名侧载、Kit 能力矩阵、坑点 Top5 |
| 调研 B：市场与竞品验证 | [research/02-market.md](../research/02-market.md) | AppGallery 竞品盘点、大厂现状、Authy 状态纠偏、市场规模、竞品功能矩阵、假设核验 |
| 调研 C：算法与安全 | [research/03-crypto-security.md](../research/03-crypto-security.md) | RFC 4226/6238、otpauth URI、GA 迁移协议、实现路线对比、安全设计、威胁模型 |
| 调研 D：产品与迁移 | [research/04-product-migration.md](../research/04-product-migration.md) | Authy 迁移 SOP、导入格式、Authy 功能拆解、鸿蒙 UX 机会、合规与商业化、MVP |

## 附录 B：精选来源（完整来源见子报告）

**平台/合规（华为官方）**
- 所有 HarmonyOS 开发套件版本：https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/overview-allversion
- 设备 API 占比：https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/sdk-version-percentage
- 应用审核 Checklist：https://developer.huawei.com/consumer/cn/doc/doccenter-submission/50170
- 应用审核指南（3.7 同质化/3.8 调试包）：https://developer.huawei.com/consumer/cn/doc/doccenter-submission/50104
- 应用资质审核要求（软著非必选）：https://developer.huawei.com/consumer/cn/doc/doccenter-submission/80301
- 发布国家或地区（海外限制）：https://developer.huawei.com/consumer/cn/doc/doccenter-submission/agc-help-release-app-area-0000002313510997
- 调试证书/指定设备发布：https://developer.huawei.com/consumer/cn/doc/doccenter-getting-started/agc-help-debug-cert-0000002283256797
- 工信部 APP 备案通知：https://www.miit.gov.cn/zwgk/zcwj/wjfb/tz/art/2023/art_920db564162e4312916a01bed6540ad8.html

**Kit（华为官方）**
- MAC 算法规格（HMAC-SHA1 API 9+）：https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/crypto-compute-mac-overview
- HUKS HMAC 规格（不含 SHA1）：https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/huks-hmac-overview
- Asset Store Kit：https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/asset-store-kit-overview
- User Authentication Kit：https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/user-authentication-overview
- 防截屏 FAQ：https://developer.huawei.com/consumer/cn/doc/doccenter-dev-faq/faqs-arkui-1124
- 剪贴板权限：https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/get-pastedata-permission-guidelines
- Form Kit：https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/formkit-overview
- 卡片刷新 FAQ：https://developer.huawei.com/consumer/cn/doc/doccenter-dev-faq/faqs-form-16

**Authy/Twilio 官方**
- Export/Import Not Supported：https://help.twilio.com/articles/19753420684059
- Authy 桌面端 EOL：https://help.twilio.com/articles/22771146070299
- Authy 系统要求：https://help.twilio.com/articles/19753636949275

**标准/开源**
- RFC 4226：https://www.rfc-editor.org/rfc/rfc4226 ｜ RFC 6238：https://www.rfc-editor.org/rfc/rfc6238
- Key Uri Format：https://github.com/google/google-authenticator/wiki/Key-Uri-Format
- Aegis google_auth.proto：https://github.com/beemdevelopment/Aegis/blob/master/app/src/main/proto/google_auth.proto
- hectorm/otpauth（MIT）：https://github.com/hectorm/otpauth
- OHOTP/ohtotptoken（MIT）：https://github.com/OHOTP/ohtotptoken

## 附录 C：术语表

| 术语 | 说明 |
|---|---|
| TOTP | 基于时间的一次性密码（RFC 6238），30 秒刷新，本项目核心 |
| HOTP | 基于计数器的一次性密码（RFC 4226），TOTP 的基础 |
| otpauth:// | 认证器配置 URI 标准格式，扫码添加账号用 |
| Google 迁移协议 | `otpauth-migration://offline?data=...`，GA 批量导出二维码格式 |
| Passkey | 通行密钥（FIDO2），可替代密码+2FA，但不覆盖所有站点 |
| HUKS | 鸿蒙通用密钥库，密钥不可导出 |
| Asset Store Kit | 鸿蒙关键资产存储，AES-256-GCM，适合存小体积敏感数据 |
| APP 备案 | 工信部要求的互联网信息服务备案；单机应用免备案 |
| Form Kit | 鸿蒙服务卡片（桌面小组件）框架 |

---

*本报告基于 2026-10-18 可获取的公开资料与官方文档；平台版本与政策可能变化，关键决策前建议以华为官方最新文档与真机实测为准。*
