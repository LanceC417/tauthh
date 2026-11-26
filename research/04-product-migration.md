# 调研D：产品形态、数据迁移与合规/商业化建议

> 项目：鸿蒙原生 Authy 替代品（TOTP 认证器）｜调研日期：2026-10-18
> 标注：【官方确认】= 官方文档/公告支持；【社区】= 博客/论坛/第三方文档；【待核实】= 来源缺失或冲突，需实测/问官方。

## TL;DR 关键结论

1. **Authy 无官方导出能力**：Twilio 官方明确「不允许导入或导出 token」，唯一官方方式=登录网站→关闭 2FA→重开→新 App 扫码【官方确认】。
2. **桌面端 2024-03-19 EOL**（Chrome 扩展同废弃），官方平台仅 Android/iOS/WatchOS，**无鸿蒙**；它曾是社区导出与多端使用的主要抓手【官方确认】。
3. **加密备份≠可导出**：备份密码 zero-knowledge、忘记者永久丢失；备份+多设备只服务 Authy 设备间同步；重装=新注册，无旧设备时恢复≥24h 且不重置备份密码【官方确认】。
4. **未开备份 = 设备丢失即永久丢码**——这是 Authy 最大焦虑点，也是我们的产品机会【官方确认】。
5. **非官方导出方案仍存在**（Authy API 模拟、root 安卓+Aegis、iOS 中间人抓包），但官方不背书、可能违反 ToS、明文密钥易外泄；我们不做、不教、只做风险提示【社区+研判】。
6. **GA 是唯一有官方「导出账户」二维码的主流认证器**（`otpauth-migration://offline?data=`，一次多账号）；鸿蒙 App 扫码解析即可低成本承接 GA 用户【官方帮助页+社区逆向】。
7. **iOS 26 起 Apple 密码 App 可「导出数据到另一个 App」**（FIDO CXF/CXP，含密码、通行密钥、2FA 验证码），但目标 App 须装在**同一台 iPhone**，无法直达鸿蒙——只能经跨平台密码管理器中转或逐个重绑【官方手册+第三方文档，限制为分析】。
8. **产品定位**：鸿蒙原生、无账号/不绑手机号、本地优先、可导入可导出、迁移友好；用卡片/锁屏/扫码/生物识别/防截屏/折叠屏做差异，**不承诺**控制中心入口与卡片秒级刷新。
9. **合规底线**：实名开发者 + **APP 备案（2024-04-01 强制，商店不得分发未备案应用）** + 隐私政策/权限说明 + 版权证明（工具类通常需软著/电子版权认证，待核实）；纯离线也按"最小权限、零收集"设计。
10. **商业化**：免费+捐赠起量，买断/订阅（备份与多端）变现，不做广告；核心开源换信任，品牌与服务闭源。

## 一、迁移（本次最关键）

### 1.1 Authy 官方能力边界

| 能力 | 结论 | 官方要点 |
|---|---|---|
| 导出/导入 token | ❌ 均不支持 | 替代流程：登录→关闭 2FA→重开→扫新 App【官方确认】 |
| 加密备份 | ✅ 有条件 | 需自设备份密码；仅 Authy 设备间同步，不能导出 |
| 多设备同步 | ✅ 有条件 | 需开 Allow multi-device + 已知备份密码；新设备要短信或旧设备批准 |
| 无旧设备恢复 | ⚠️ | Account Recovery 至少 24h，且不重置备份密码 |
| 换手机号 | ⚠️ | 独立流程、耗时长；旧号下 token 可能看不到 |
| 误删 token | ⚠️ 48h | 48h 内可恢复，超时须联系各网站关闭 2FA |
| 桌面端 | ❌ EOL | 2024-03-19 停服、设备被移出账户 |
| 鸿蒙支持 | ❌ | 系统要求页未列出=不支持 |

来源：[Export/Import Not Supported](https://help.twilio.com/articles/19753420684059)、[Desktop EOL](https://help.twilio.com/articles/22771146070299)、[System Requirements](https://help.twilio.com/articles/19753636949275)、[Reinstalling/Moving Device](https://help.twilio.com/articles/19752864972955)（访问 2026-10-18）。

### 1.2 备份/多设备机制对迁移意味着什么

- 备份密码加密 token 后同步到其他 Authy 设备，密码不上服务器（zero-knowledge）；**对第三方 App 完全无效**。
- 桌面 EOL 后，依赖桌面端的提取路径失效；Ente 迁移帮助页（截至该来源日期）明确「方法 1、2 已无法导出」，只剩 iOS+电脑抓包或 root 安卓【社区/第三方文档】。
- 2024 年 7 月多家媒体报道 Authy/Twilio API 被滥用、约 3300 万用户手机号泄露（Twilio 确认未授权访问）；属**媒体信息**，未核实原文【社区/媒体】。

### 1.3 合规迁移路径对比

| 路径 | 适用 | 优点 | 缺点 | 结论 |
|---|---|---|---|---|
| **A. 恢复码+逐站重绑** | 所有人 | 官方支持、零第三方依赖 | 耗时约 1–2h、旧 iPhone 须可用 | ⭐ 主路径 |
| B. 旧 iPhone 过渡 | 旧机保留 | 风险最低、可回退 | 两机并行 | ⭐ 必做前提 |
| C. GA 导出 QR 导入 | 原 GA 用户 | 官方机制、一次多账号 | Authy 用户不适用 | 做成导入功能 |
| D. Apple Passwords 导出 | 原 Apple 密码用户 | 官方机制、含 2FA | 无法直达鸿蒙，需中转 | 文档指引（待核实） |
| E. 非官方工具 | 极客/无法重绑 | 免逐站重绑 | ToS/安全风险 | ❌ 不推荐 |

### 1.4 非官方导出工具（客观描述，非教程）

| 类型 | 代表项目 | 原理 | 风险 |
|---|---|---|---|
| Authy API 模拟/桌面提取 | alexzorin/authy、ua741/authy-export 等 | 用手机号+备份密码注册"设备"，拉取加密 token 本地解密出明文 TOTP | 手机号/备份密码交第三方；明文泄露即 2FA 全失守；API 变更失效；可能违反 ToS |
| root 安卓提取 | Android OTP Extractor、Aegis「从其他 App 导入」 | 读 Authy 本地数据库再导出 JSON | 需 root；鸿蒙机无法执行；root 本身高风险 |
| iOS 中间人 | Authy-iOS-MiTM 等 | MITM 截获首次登录下发的加密 token，用备份密码解密 | 装证书/代理，复杂；截获即全量密钥；App 更新易失效 |

Ente 官方迁移页警告：无保证导出全部、导出文件是**未加密**密钥、绝不可分享。**立场：不内置、不推荐、不教流程。**

### 1.5 Google Authenticator 导出 QR（最高价值导入能力）

- 流程：GA → 右上菜单 → Transfer accounts → **Export accounts** → 选账号 → 生成二维码 → 新设备/新 App 扫码。2Stable/Splashtop/Keeper 文档一致；Google 官方帮助页存在（正文抓取受限）【官方+第三方】。
- 格式：`otpauth-migration://offline?data=<protobuf>`，一个 QR 可含多账号（issuer/name/secret/algorithm/digits/period）；社区解码器长期维护该格式【社区，稳定多年】。
- 注意：原生导出是屏幕二维码而非文件；截图导入需目的 App 支持；格式稳定性需回归测试。GA 虽支持 Google 账号云同步，但鸿蒙无 GA 客户端，最终仍要迁移【待核实】。
- **产品动作：P0 支持扫描 GA 迁移 QR。**

### 1.6 iOS 密码 App / iCloud 钥匙串（截至 iOS 26）

| 事实 | 说明 | 可信度 |
|---|---|---|
| iOS 26「导出数据到另一个 App」 | Apple iPhone 使用手册（iOS 26）已列「导出密码到其他密码管理程序」：密码 App→三点→Export Data to Another App→选目标 App | 【官方，正文抓取受限】 |
| 支持内容 | FIDO CXF/CXP 交换，含密码、通行密钥、**2FA 验证码**；Keeper/2Stable 文档确认可导入密码、通行密钥与 2FA 验证码 | 【官方+第三方】 |
| 关键限制 | 目标 App 须装在**同一台 iPhone** 且实现该机制；非 CSV/明文导出 | 【分析】 |
| 到鸿蒙 | **不能直达**；可尝试 iPhone 装支持 CXF 导入、能导出 TOTP 的跨平台管理器（Keeper/1Password/Bitwarden）→ 导出 1PUX/JSON → 传鸿蒙导入 | 【待核实】 |
| CSV 是否含 TOTP | 旧版「导出所有密码」通常不含验证码密钥，勿向用户承诺 | 【待核实】 |

### 1.7 其他可导入来源

| 来源 | 载体 | 含 TOTP | 建议 |
|---|---|---|---|
| 手动/网页二维码（otpauth://、Base32） | QR/文本 | ✅ | P0 |
| Google Authenticator | otpauth-migration 二维码 | ✅ | **P0 批量导入** |
| Apple Passwords（iOS 26） | 同设备 App 传输（CXF） | ✅ | P2/文档指引 |
| 1Password | .1pux（含 OTP；KeePassXC 解析有问题） | ✅ | P1 |
| Bitwarden | JSON（login.totp）；CSV 不含 TOTP（社区反馈） | ✅ JSON | P1 |
| Ente / 2FAS / Aegis / andOTP | JSON/明文 | ✅ | P1 通用适配 |
| Authy | 无官方导出 | — | ❌ 仅 SOP 引导 |
| 华为手机克隆 | 系统换机 | ❌ | 别指望 |

### 1.8 iPhone→鸿蒙迁移 SOP（可内置为向导）

**阶段 0：换机前 1–2 天（旧 iPhone）**
- 盘点 Authy 账号（issuer+账号名，别截图验证码画面）；确认备份密码已知、multi-device 已开。
- 逐站备好恢复码并离线保存；标记"只允许单一 TOTP"的站点（GitHub、Google、OpenAI、Cloudflare）与支持多 MFA 设备的站点（如 AWS）。
- 旧 iPhone 不抹机、不退出 Authy；鸿蒙机装好新 App、完成加密初始化与生物识别。

**阶段 1：低风险账号跑通**
1. 旧 iPhone 用 Authy 登录 → 关闭 2FA（需验证码/恢复码）→ 立即重开 → 扫新 App 二维码；
2. 若二维码可复用/可多设备，先让双端持有同一 seed，比对验证码一致后再移除旧端；
3. 保存新恢复码，用新 App 完整登录验证。

**阶段 2：关键账号逐个处理**：Google、Microsoft、Apple ID（非 TOTP 但换机需处理）、GitHub、OpenAI、Cloudflare、AWS/GCP/Azure、域名/VPS、网银/券商、公司 VPN/SSO；需旧设备批准或人工审核的在旧 iPhone 在线时操作。

**阶段 3：收尾**
- 每个账号用新 App 登录一遍（尤其"只许一个验证器"的站点）；
- 生成加密备份并异地保存，另抄纸质恢复信息；
- Authy token 观察 7 天再删；旧 iPhone 抹除前验证备份可还原。

**节奏**：20 账号约 1–2 小时；含银行/企业账号分 2–3 天，避免风控。

### 1.9 提前准备恢复码的站点清单

| 类别 | 站点 | 准备 |
|---|---|---|
| 开发者/云 | GitHub、GitLab、Cloudflare、AWS、GCP、Azure、npm | 恢复码+备用邮箱/手机（多为唯一验证器） |
| AI 服务 | OpenAI、Anthropic/Claude | 恢复码+备用登录（绑支付、重建贵） |
| 根账号 | Google、Microsoft、华为账号、iCloud/Outlook/Proton | 备用码+可信设备+辅助号码 |
| 金融支付 | 网银、券商、支付宝、PayPal、Stripe、交易所 | 恢复码+U 盾/短信+客服电话（风控严） |
| 企业/基础设施 | 公司 SSO/Okta/Azure AD、VPN、服务器、域名/DNS | 恢复码+管理员通道（权限高） |

## 二、Authy 功能拆解与体验基准

| 功能 | Authy 现状 | 吐槽点 | 我们的机会 |
|---|---|---|---|
| 多设备同步 | 开备份+multi-device；新设备需短信/旧设备批准 | 换号/无旧设备卡死；无鸿蒙端即失联 | 无手机号、文件/云备份、恢复码 |
| 加密备份 | zero-knowledge 密码，忘记不可恢复 | 数据被扣为人质 | 可导出、双重恢复 |
| 账号体系 | 手机号即账户，换号繁琐 | 长期隐患 | 本地优先、不建账号 |
| 图标 | Google 图片搜索换 logo；**不跨设备同步** | 图标错、逐台改 | 离线图标包+自定义+同步 |
| 搜索/排序 | 有搜索、可拖排序；**排序不同步** | 多设备体验割裂 | 拼音搜索+分组标签+同步 |
| 分组 | 官方功能页未见文件夹/标签 | 账号多难管理 | 分组、标签、置顶、批量 |
| 快速复制 | 点按复制 | 无自动清理 | 复制+倒计时+自动清空 |
| 生物识别 | PIN/FaceID/TouchID，可禁用新装 | 尚可 | 生物识别+防截屏+快照遮蔽 |
| 桌面/Chrome | 全部 EOL/废弃 | 多端办公被砍 | 未来鸿蒙平板/PC 原生 |
| 手表/小组件 | 均 beta | 不稳定 | 服务卡片/锁屏卡片 |

**基准结论**：Authy 赢在早期心智与多设备同步，输在不可导出、绑手机号、桌面已死、同步不完整。叙事：**"验证码属于你：本地优先、无账号、可导出、鸿蒙原生体验最好。"**

## 三、鸿蒙原生 UX 差异化机会

| 能力 | 依据 | 产品化 | 优先级/可行性 |
|---|---|---|---|
| 服务卡片 Form Kit | 官方 Form Kit 简介 | 桌面显示当前码+倒计时，点按复制 | P1；刷新受系统调度限制（社区问答称限流），先做点按+倒计时 |
| 锁屏卡片 | 官方《锁屏卡片开发指导》 | 锁屏直接看码 | P1/P2；开放条件待核实 |
| 负一屏/智慧助手 | 待核实（三方卡片支持情况不明） | 卡片看码 | 待核实，不承诺 |
| 控制中心入口 | 华为开发者问答：快捷方式"不提供给开发者" | 一键弹出验证码面板 | ❌ 未开放（待核实 6/7 是否变化） |
| 统一扫码 Scan Kit | 官方 Scan Kit 简介 | 扫码添加、GA 迁移码导入 | **P0** |
| 生物识别 | User Authentication Kit（调研A） | 解锁/敏感操作 | P0 |
| 防截屏 | 官方 FAQ（不允许截图/录屏） | 一键防截屏+后台快照遮蔽 | P0（允许临时关闭） |
| 剪贴板 | 系统能力 | 复制+30s 自动清空+提示 | P0 |
| 深色/无障碍 | 官方设计规范 | 深浅色、字体缩放、读屏 | P0/P1 |
| 平板/折叠屏/PC | 官方多设备布局最佳实践 | 双栏、展开态并排、PC 预研 | P1/P2 |

**卖点排序**：迁移助手（SOP+GA 导入）→ 卡片/锁屏 → 无账号+可导出 → 防截屏/剪贴板 → 折叠屏/平板/PC。

## 四、合规与商业化

### 4.1 中国大陆 AppGallery 上架要点

| 事项 | 要求 | 依据 |
|---|---|---|
| 开发者认证 | 华为开发者账号实名（个人/企业） | 官方（调研A） |
| **APP 备案** | 2024-04-01 起未备案 APP 下架/关停；分发平台"先备案后服务"、不得分发未备案应用 | 【官方确认】[工信部通知转载（2024-02-26）](https://nxca.miit.gov.cn/zwgk/tzgg/art/2024/art_9c2773a0965a4e55bcbf9868c7250a7c.html) |
| 软著/版权 | 《应用资质审核要求》按类目提交；工具类通常需软著或电子版权认证 | 【官方页面，正文未抓取】[资质要求](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/80301)；社区经验【待核实】 |
| 隐私政策 | 必须提供可公开访问链接，内容符合华为规范 FAQ | 【官方】[50128](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/50128) |
| 审核标准 | 《应用审核指南》《终端质量检测和安全审查标准》 | 【官方】[50104](https://developer.huawei.com/consumer/cn/doc/app/50104)、[50113](https://developer.huawei.com/consumer/cn/doc/doccenter-distribution/50113) |
| 纯离线单机备案 | 社区说法不一（需备案 vs 可简化） | 【待核实】 |
| 审核周期 | 齐全约 1–2 周；含补件/备案留 3–4 周 | 【社区，待核实】 |

### 4.2 隐私与合规设计（产品内置）

- **零收集**：种子只在本地；不采手机号/通讯录/位置；无广告 SDK；第三方统计默认关闭。
- **权限最小化**：相机仅扫码、生物识别本地、通知可选；隐私政策与权限说明写清用途。
- **PIPL 与免责**：若做云备份，TOTP 密钥属高敏感信息，需单独同意、端到端加密、密钥不上服务器、境内存储；V1 不做云。声明不联网保管密钥、丢失不担赔偿责任。
- **措辞**：不自称"密码管理器/保险箱/军工级安全"（易触发更严资质），用"身份验证器/TOTP"；不宣传"绕过 2FA"能力。

### 4.3 开源与商业化

- **开源**：核心算法与格式解析开源（MIT/Apache-2.0）建立信任，UI/品牌/云服务闭源；提供可复现构建、审计报告与漏洞响应。
- **变现**：免费+捐赠起量；**买断 ¥18–38** 为主（依赖付费下载，鸿蒙 5+ 可用性待核实，见[华为说明](https://consumer.huawei.com/cn/support/content/zh-cn00445321/)）；**订阅 ¥6–12/年** 对应云备份/多端同步（华为 IAP 支持单次+订阅，HarmonyOS 5.0+，见[应用内支付](https://consumer.huawei.com/cn/support/content/zh-cn16010480/)）；不做广告；长期 B2B。
- **多端**：手机首发 → 平板/折叠屏 → 鸿蒙 PC 预研 → 暂不做 iOS/Android（差异化定位）。

## 五、MVP 功能清单

| 优先级 | 功能 |
|---|---|
| **P0** | TOTP 引擎（SHA1/256/512、6/7/8 位、30/60s、时钟偏移）；扫码/手动/相册添加；**GA 迁移 QR 批量导入**；本地加密存储（HUKS/Asset Store）；生物识别+防截屏+剪贴板自动清空；搜索（拼音）/置顶/排序/一键复制/倒计时环；**加密备份文件导出与恢复**；迁移助手；深色与基础无障碍 |
| **P1** | 服务卡片（当前码+倒计时+点按刷新）；批量导入（Bitwarden JSON、1PUX、2FAS/Aegis/Ente）；离线图标包+自定义；分组/标签/批量；应用锁超时与隐私遮罩；平板/折叠屏响应式 |
| **P2** | 可选 E2EE 云备份/多端同步；锁屏卡片；鸿蒙 PC/手表；Passkey/硬件密钥 |
| **明确不做** | Authy 非官方导出、控制中心快捷入口（未开放）、广告、手机号账号体系 |

## 六、三版本迭代建议

| 版本 | 主题 | 范围 | 周期 | 验收指标 |
|---|---|---|---|---|
| V1.0 | 迁移友好版 | P0 全部+迁移助手+加密备份 | 4–6 周 | Authy/GA 迁移成功率≥90%、首周留存 |
| V1.1 | 鸿蒙体验版 | P1：卡片、批量导入、图标/分组、平板适配 | 6–8 周 | 卡片周活跃、导入成功率、好评率 |
| V2.0 | 多端与商业化 | P2：E2EE 云备份/同步、PC 预研、买断/订阅 | 8–12 周 | 付费转化、多端占比、恢复成功率 |

## 七、主要风险与应对

| 风险 | 概率/影响 | 应对 |
|---|---|---|
| 迁移摩擦让用户放弃（最大风险） | 高/高 | 迁移助手+SOP+GA 导入+旧 iPhone 过渡 |
| 华为系统内置 TOTP 吞并市场 | 中/高 | 迁移工具、卡片/锁屏、无账号、可导出、开源可审计 |
| 大厂/竞品推出鸿蒙版 | 中/中 | 先发+鸿蒙原生+本地化（备案/支付/客服） |
| 备案/软著/审核超预期 | 中/中 | 立项即启动，预留 4 周缓冲 |
| 安全事件或"未备份丢码"投诉 | 低/致命 | 强引导备份+双重恢复+免责声明+漏洞响应 |
| 卡片刷新等承诺不达预期 | 中/中 | P1 前真机 PoC，只承诺点按/倒计时 |
| 商业化困难（免费竞品多） | 高/中 | 开源核心+买断+云订阅，长期 B2B |

## 八、最不确定的 3 点（决策前补验）

1. **AppGallery 是否强制软著/电子版权认证，纯离线单机是否必须 APP 备案**：官方《应用资质审核要求》正文未抓取，社区说法不一；以后台类目资质清单/华为审核客服为准。
2. **鸿蒙服务卡片/锁屏卡片真实刷新能力与上架门槛、控制中心是否开放三方**：文档仅取得标题，开发者问答显示"未开放/刷新受限"；决定卡片能否作核心卖点，需真机 PoC。
3. **iOS 26 Apple Passwords 的 CXF 导出覆盖范围，以及"Apple→跨平台密码管理器→鸿蒙"链路可行性；GA 迁移 QR 格式稳定性**：Keeper/2Stable 支持"含 2FA"，但完整链路未实测。

其他待核实：Authy 消费者 App 是否有官方 EOL 时间表（截至 2026-10 authy.com 仍运营；桌面端 EOL、Authy API 已关闭新客户）；华为付费下载在 HarmonyOS 5+ 的可用性；iCloud 钥匙串在鸿蒙的可用性。

## 九、核心来源（访问 2026-10-18）

**官方（Twilio/Authy）**：[Export/Import Not Supported](https://help.twilio.com/articles/19753420684059)｜[Desktop EOL](https://help.twilio.com/articles/22771146070299)｜[System Requirements](https://help.twilio.com/articles/19753636949275)｜[Reinstall/Move Device](https://help.twilio.com/articles/19752864972955)｜[Backups & Sync](https://help.twilio.com/articles/19753577267355)｜[Backup Password](https://help.twilio.com/articles/19753631509019)｜[Tokens Missing](https://help.twilio.com/articles/19752893953051)｜[Search & Sort](https://help.twilio.com/articles/19753662429979)｜[Custom Logos](https://help.twilio.com/articles/19753405130523)

**迁移机制**：[Ente Help: Migrating from Authy](https://ente.com/help/auth/migration/authy/)（第三方官方文档）｜[Frantik 迁移博客 2025-12-02](https://frantik-web.co.uk/franblog/?p=1020)｜[Google 账号帮助（GA，正文抓取受限）](https://support.google.com/accounts/answer/1066447)｜[2Stable: 从 GA 导入](https://authenticator.2stable.com/help/import-accounts-from-google-authenticator/)｜[2Stable: 从 Apple Passwords 导入](https://authenticator.2stable.com/help/import-accounts-from-apple-passwords/)｜[Keeper: iOS 26+ 导入](https://docs.keeper.io/user-guides/jp/import-records-1/import-from-mobile-apps.md)｜[Apple 手册（iOS 26 导出，正文抓取受限）](https://support.apple.com/zh-tw/guide/iphone/iphf28f2e93e/26/ios)｜[Lifehacker 2026-05-21](https://au.lifehacker.com/apple/118579/i-refused-to-use-passkeys-until-apple-added-this-feature-to-its-passwords-app)｜[Corbado: CXP/CXF](https://www.corbado.com/blog/credential-exchange-protocol-cxp-credential-exchange-format-cxf)｜[KeePassXC #10368（1PUX OTP）](https://github.com/keepassxreboot/keepassxc/issues/10368)｜[Bitwarden 社区（CSV 无 TOTP）](https://community.bitwarden.com/t/ios-not-importing-totp-codes-from-a-bitwarden-vault-csv-export/98217/4)

**合规/鸿蒙**：[工信部备案通知转载（2024-02-26）](https://nxca.miit.gov.cn/zwgk/tzgg/art/2024/art_9c2773a0965a4e55bcbf9868c7250a7c.html)｜[华为应用审核指南](https://developer.huawei.com/consumer/cn/doc/app/50104)｜[应用资质审核要求](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/80301)｜[隐私政策 FAQ](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/50128)｜[安全审查标准](https://developer.huawei.com/consumer/cn/doc/doccenter-distribution/50113)｜[付费应用说明](https://consumer.huawei.com/cn/support/content/zh-cn00445321/)｜[应用内支付](https://consumer.huawei.com/cn/support/content/zh-cn16010480/)｜[Form Kit 简介](https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/formkit-overview)｜[锁屏卡片开发指导](https://device.harmonyos.com/cn/docs/apiref/harmonyos-guides/arkts-ui-lockscreen-form-development)｜[Scan Kit 简介](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/scan-introduction)｜[多设备页面布局](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-multi-device-page-layout)｜控制中心[问答1](https://developer.huawei.com/consumer/cn/forum/topic/0201202923434091911?fid=0109140870620153026)/[问答2](https://developer.huawei.com/consumer/cn/forum/topic/0201219687384275303?fid=0104164651529951067)｜卡片刷新[问答3](https://developer.huawei.com.cn/consumer/cn/forum/topic/0204224352070020487?fid=0109140870620153026)/[问答4](https://developer.huawei.com/consumer/cn/forum/topic/0202203187453766849?fid=0109140870620153026)（社区问答，待核实）｜[2026 鸿蒙上架避坑指南](https://developer.huawei.com/consumer/cn/forum/topic/0201221147113494505?fid=0109140870620153026)（社区）

> 注：华为 developer.huawei.com 文档/论坛为 JS 渲染，本次仅取得标题与 URL；相关结论已按"官方页面存在"与"社区线索"分别标注，未把标题外推为确定政策。
