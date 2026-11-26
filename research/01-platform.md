# 调研A：鸿蒙原生开发与分发可行性（AppGallery / 签名 / 合规 / Kit）

> 调研人：platform-researcher｜核查日期：2026-10-18（Asia/Shanghai）｜范围：HarmonyOS 5/6/7 原生应用（ArkTS）开发、上架、自签名侧载、TOTP 所需系统 Kit
> 来源标注规则：**【官方】**=developer.huawei.com / miit.gov.cn / 华为公告原文；**【社区】**=开发者论坛、媒体转述；**【待核实】**=未取得官方原文或存在冲突。所有链接均为核查时有效页面。

## TL;DR 关键结论（10 条）

1. **版本事实（截至 2026-10-18）**【官方】：最新开发套件为 **HarmonyOS 26.0.0 / API 26.0.0（2026-08-29 Release）**，配套 **DevEco Studio 26.0.0 Release（26.0.0.851，2026-09-23）**；HarmonyOS 6.0.0=API 20（2025-09-25）、6.0.1=API 21（2025-11-20）、6.1.1=API 24（2026-05-26）。
2. **设备 API 分布**【官方，截至 2026-10-07】：API 26.0.0 占 **18.98%**、6.1.1(24) 占 **75.02%**、6.1.0(23) 占 4.11% → **API 20+ 已覆盖 99.7%**，新工程 minSdk 取 API 20 即可吃到全部新能力。
3. **个人开发者可以上架 AppGallery**【官方】：需华为账号 + **实名认证**（官方原话"注册账号并完成实名认证后，即可发布应用"）；官方仅禁止个人开发者提交银行/金融、医疗保健等强监管类目。
4. **纯离线 TOTP 工具属于"单机应用"，可免 APP 备案**【官方】：审核 Checklist 与备案指引明确"**无需备案类型：单机应用、境外应用**"，单机定义=未通过公共互联网提供互联网信息服务；开发者中心勾选"您的 APP 为单机 APP"即可。
5. **软著不是硬门槛**【官方】：应用资质审核要求写明"APP 软件著作权证书为**非必选资质**"，但建议申请；若提供软著，应用名称需与软著名称一致。
6. **上架审核**：常规应用审核时效 **24 小时**；发布版本**不得为可调试版本**；"已有较多类似应用"（审核指南 3.7）是本类工具的主要被拒风险之一。
7. **不上架自用**：调试证书 **实名 1 年 / 未实名 14 天**，每账号最多 **3 张调试证书**；调试设备 **≤100 台**；证书过期会导致应用启动被拦截。发布证书有效期 **3 年**。
8. **"指定设备发布"（不上架分发）**：≤100 台设备、**应用版本有效期 90 天（自设备首次安装起算）**、必须开启开发者模式、**仅中国大陆**——适合小范围内测，不适合长期自用。
9. **所需 Kit 全部可用且都是原生 ArkTS 接口**：HMAC（SHA1/256/512，API 9+）、Asset Store（API 11+，≤1KB/条）、UserAuth 生物识别（API 8+/10+）、`setWindowPrivacyMode` 防截屏（API 9+）、服务卡片。唯一硬缺口：**HUKS 的 HMAC 规格只列 SHA256/384/512/SM3，未列 SHA1**（TOTP 主流算法），需实测或改用 cryptoFramework 内存计算。
10. **可行性结论**：技术上完全可行，ArkTS + cryptoFramework + Asset Store 即可覆盖 MVP，**不需要 C++/NAPI**；真正的约束在 UX（服务卡片不能秒级刷新）、备份迁移、合规与审核，而非平台能力。

---

## 1. 平台与工具链现状【官方】

### 1.1 版本 / API 对照（全部取自官方"所有 HarmonyOS 开发套件版本"清单）

| HarmonyOS 开发者版本（=API） | DevEco Studio | 发布时间 | 状态 |
|---|---|---|---|
| **26.0.0** | DevEco Studio 26.0.0 Release | **2026-08-29** | 推荐使用/推荐升级 |
| 6.1.1(24) | DevEco Studio 6.1.1 Release | 2026-05-26 | 按需使用 |
| 6.1.0(23) | DevEco Studio 6.1.0 Release | 2026-04-20 | 按需使用 |
| 6.0.2(22) | DevEco Studio 6.0.2 Release | 2026-01-21 | 按需使用 |
| 6.0.1(21) | DevEco Studio 6.0.1 Release | 2025-11-20 | 按需使用 |
| 6.0.0(20) | DevEco Studio 6.0.0 Release | 2025-09-25 | 上一"推荐使用" |
| 5.0.x(12–17) | 5.0.x Release | 2024-10 ~ 2025-05 | 仅兼容维护 |

- 来源：[所有 HarmonyOS 开发套件版本](https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/overview-allversion)（页面更新 2026-09）；[26.0.0 版本概览](https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/overview-2600)（2026-08-29）。
- 从 API 26.0.0 起版本号改用 **SemVer（X.Y.Z）**，不再使用"X.Y.Z(N)"；`compileSdkVersion` 默认 26.0.0，`compatibleSdkVersion` 最低可到 4.0.0(10)。来源：[版本号格式调整说明](https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/version-number-26)。
- **对 Lead 三点疑问的核验**：6.0=API 20 ✅、6.0.1=API 21 ✅、HarmonyOS 7=API 26 ✅；但 **API 26.0.0 Release 官方发布日期是 2026-08-29**，HarmonyOS 7.0.0.105 SP6 于 2026-08-28 起推送（[IT之家 2026-08-29](https://www.ithome.com/0/996/013.htm)【社区】）。**"2026-09-07 发布"未找到任何官方或媒体来源 →【待核实】**（不影响结论）。

### 1.2 DevEco Studio 26.0.0 关键参数【官方】

| 项 | 值 |
|---|---|
| 版本 | 26.0.0 Release（26.0.0.821，2026-08-29；**26.0.0.851 Patch，2026-09-23**） |
| HarmonyOS SDK | 26.0.0 Release（Ohos_sdk_public 26.0.0.105） |
| 构建/包管理 | Hvigor 6.26.8、ohpm 26.0.0.630、Node.js 24.14.1 |
| 兼容范围 | compatibleSdkVersion 最低 4.0.0(10)，targetSdkVersion 4.0.0(10) ~ 26.0.0 |
| 新增能力 | Code Scanner 资源泄漏检查、8 断点 UI 同时预览、设备投屏调试、Crash dump 解析、ArkWeb Chromium 132→144 |
| 鸿蒙电脑版 | DevEco Studio 26.0.0 Beta1（26.0.0.201），**2026-10-08 首次公测** |

来源：[DevEco Studio 26.0.0 新增和增强特性](https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/deveco-studio-new-features-2600)。

### 1.3 设备 API 占比 → minSdk 决策【官方】

| HarmonyOS 版本 | API | 设备量占比 |
|---|---|---|
| 7.0.0 | 26.0.0 | 18.98% |
| 6.1.0 | 6.1.1(24) | **75.02%** |
| 6.1.0 | 6.1.0(23) | 4.11% |
| 6.0.0 | 6.0.2/6.0.1/6.0.0(20–22) | 1.62% |
| 5.1.0 / 5.0.0 | 12–19 | 约 0.27%（5.0.x 已接近 0） |

来源：[存量设备 API 版本使用数量参考](https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/sdk-version-percentage)（数据截至 **2026-10-07**，约 15 天更新一次）。
**结论**：`compatibleSdkVersion` 设 **6.0.0(20)** 可覆盖 99.73% 存量设备并直接用 API 20 新能力；若要覆盖全部 5.x 老设备则设 5.0.0(12)，但 TOTP 场景无必要。

### 1.4 语言 / 三方库 / 原生互操作 / 测试

- **ArkTS 1.1 为现行开发语言**；**ArkTS 1.2（静态类型版）**在 OpenHarmony 上游已有"静态语义原则 + 1.2↔1.1 互操作"文档（1.2 可 import 1.1/TS/JS，1.1 可 import 1.2，TS/JS 不可 import 1.2），但对应文档 PR 至 2026-04-27 仍为 open 状态，HarmonyOS 商用发布说明（26.0.0）未提及 ArkTS 1.2 → **ArkTS 1.2 在商用 SDK/上架链路的正式状态【待核实】**。来源：[OpenHarmony docs PR !88467](https://gitee.com/openharmony/docs/pulls/88467)、[ArkTS 迁移背景](https://gitee.com/openharmony/docs/raw/master/zh-cn/application-dev/quick-start/arkts-migration-background.md)。
- ArkTS 原生支持 **`bigint`** 类型（可安全表示 TOTP 的 64 位计数器），无需手写 64 位位运算。来源：[ArkTS 语言介绍](https://gitee.com/openharmony/docs/raw/master/zh-cn/application-dev/quick-start/introduction-to-arkts.md)。
- **三方库**：ohpm（26.0.0.630）为标准包管理器；本次检索**未发现成熟的鸿蒙原生 TOTP/OTP 库**（ohpm 站内检索接口受限，未穷尽）→【待核实】。TOTP 核心仅约百行，建议自研；CryptoArchitectureKit 已提供 HMAC，无需移植 C 库。
- **C/C++ 互操作**：Node-API 为官方推荐方式，规范见 [Node-API 开发规范](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/napi-guidelines)；本项目**不需要 Native**。
- **测试/真机调试**：DevEco Testing 本地自检 + 华为云测试/云调试（官方审核 Checklist 推荐），见 [DevEco Testing](https://developer.huawei.com/consumer/cn/doc/doccenter-testing/deveco-testing)。

### 1.5 市场规模【社区/官方口径转述】

- 2026-10-01 华为 Mate 90 发布会，余承东宣布**鸿蒙 HarmonyOS 6 | 7 终端设备数突破 9000 万**；2026-03-22 为 5000 万；2026-06 全球鸿蒙开发者超 1100 万、华为应用市场鸿蒙应用与服务超 38 万；第三方数据 2026Q1 中国智能手机 OS 份额 19%（第二大）。来源：[IT之家 2026-10-01](https://m.ithome.com/html/1009012.htm)【社区，转述华为官方口径】。
- **目标盘子足够大**：9000 万台 ≈ 一个中等国家智能手机存量，且 2FA 强需求人群（开发者/跨境/加密用户）与鸿蒙高端机用户重叠度高。

---

## 2. 分发 A：上架华为 AppGallery（中国大陆）【官方为主】

### 2.1 硬门槛逐项核验

| 门槛 | 结论 | 依据 |
|---|---|---|
| 开发者账号 | 华为开发者联盟账号，**注册+实名认证后即可发布** | [APP 备案指引](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/50130)（2026-10 更新） |
| 个人开发者 | **可以**；仅金融/银行/医疗保健等强监管类目不能由个人提交 | [应用审核指南 11.4](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/50104) |
| 软件著作权 | **非必选**；建议申请；若提交则名称须一致 | [应用资质审核要求](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/80301) |
| APP 备案（工信部） | **单机应用免备案**；联网应用必须备案（含鸿蒙包名） | [应用审核 Checklist](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/50170)、[APP 核准（APP 备案）指引](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/50130) |
| 特殊行业资质 | TOTP 工具不涉及 → **无额外资质** | 同上 80301 资质表 |
| 隐私合规 | 首启隐私政策弹窗、先同意后收集、如实填隐私标签 | 审核 Checklist |
| 审核周期 | **常规 24 小时**；复杂/节假日延长；可申请加急 | [审核指南·审核时长](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/50104) |
| 费用 | 官方文档**未列**"上架费/年费"条目；社区一致口径为注册、实名、上架不收费 → **【社区/待核实】** | 开发者论坛问答（如 [上架是否收费](https://developer.huawei.com/consumer/cn/forum/topic/0203203706770214032?fid=0109140870620153026)） |

### 2.2 纯离线 TOTP 工具的备案结论（最关键的一条）

- **官方明文**："**无需备案类型：单机应用、境外应用。单机应用定义：未通过连接公共互联网提供互联网信息服务的移动应用程序**"（审核 Checklist"开发前—APP 备案"项）。
- 提审时在开发者中心勾选"您的 APP 为单机 APP"即可，无需提交备案号；若误报为联网应用，则会因"备案校验未通过"被卡（审核 Checklist"备案信息"项）。
- 法规原文：[工信部《关于开展移动互联网应用程序备案工作的通知》](https://www.miit.gov.cn/zwgk/zcwj/wjfb/tz/art/2023/art_920db564162e4312916a01bed6540ad8.html) + 《反电信网络诈骗法》第 23 条；分发平台需校验备案，未备案应用在搜索/展示/安装环节受限。
- **衍生约束**：一旦 MVP 之后加入"云同步/在线备份/在线图标库/更新检查"等任何联网功能，应用性质即变为互联网信息服务 → 需 APP 备案（走华为云等接入商，选"鸿蒙"平台并填报鸿蒙包名），工作量与周期显著上升。**建议 MVP 保持零网络权限**。

### 2.3 上架审核风险点（与本产品强相关）

- **审核指南 3.7**："请避免继续在已有较多类似应用的类别下进行开发……除非您的应用能够提供独特、高质量的体验"——认证器虽未点名，但若 AppGallery 已有较多 TOTP 应用，同质化是潜在拒审理由，需在名称/图标/功能上做出可辨识差异。
- **3.8**：发布版本**不得为可调试版本**（需关闭 debuggable、用发布证书签名）。
- **3.13**：不得绕过审核自更新（必须走 AppGallery 更新）。
- **3.14**：需支持 IPv6（纯离线应用无网络行为，影响小）。
- **3.4/3.5**：功能必须完整可用、有实质价值，不能是"套壳/模板"。
- 另：应用名称不得含"免费"等营销词；名称/图标不得与他人相似（1.x）。

### 2.4 海外分发：基本不可行【官方】

> "当前 HarmonyOS 应用**仅为智能手表和运动手表设备提供全球地区**的消费者服务。其他设备**仅在中国大陆地区**提供服务，发布至海外暂时无法提供客户端下载。"
> ——[配置发布国家或地区](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/agc-help-release-app-area-0000002313510997)（2026-10 页面）

**结论**：手机/平板/PC 形态的鸿蒙原生 TOTP，**短期只做中国大陆市场**；"海外分发"在平台层面即被限制（选择海外国家还需勾选"应用数据出境声明"）。这直接决定了竞品分析与商业化的边界。

---

## 3. 分发 B：不上架、仅自己用（签名 / 侧载 / 有效期）【官方】

### 3.1 四种可行路径对比

| 路径 | 证书/Profile | 有效期 | 设备上限 | 关键限制 | 适用 |
|---|---|---|---|---|---|
| **A. DevEco 自动/手动调试签名 + 真机运行** | 调试证书 + 调试 Profile | **调试证书：实名 1 年 / 未实名 14 天** | 账号设备列表 ≤100 台（Profile 最多选 100 台） | 需开发者模式 + USB 调试；证书过期会"应用启动被拦截/提示应用过期" | 开发调试、短期自用 |
| **B. 指定设备发布（原内部测试）** | 发布证书 + 发布 Profile | **应用版本 90 天**（自设备首次安装起算，不按编译时间） | **100 台** | **必须开启开发者模式**；仅中国大陆；超期提示"应用已过期"需升版本号重打包 | 小范围长期分发 |
| **C. 上架 AppGallery** | 发布证书 + 发布 Profile | 发布证书 **3 年**（到期不影响在架应用） | 无 | 需实名、备案（单机免）、提审 | **长期自用最稳** |
| **D. 直接 hdc install / 文件安装 HAP** | 必须已签名（调试或发布） | 同 A/B | 同 A/B | 纯净模式会提示"非市场来源"；开启**纯净模式增强防护**后，未通过华为应用市场安全检测的应用**禁止安装** | 临时验证 |

来源：[申请调试证书](https://developer.huawei.com/consumer/cn/doc/doccenter-getting-started/agc-help-debug-cert-0000002283256797)、[注册设备](https://developer.huawei.com/consumer/cn/doc/doccenter-getting-started/agc-help-add-device-0000002283189937)、[证书 FAQ](https://developer.huawei.com/consumer/cn/doc/doccenter-getting-started/agc-help-cert-faq-0000002329508280)、[申请发布证书](https://developer.huawei.com/consumer/cn/doc/doccenter-getting-started/agc-help-release-cert-0000002283336729)、[指定设备发布业务介绍](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/agc-help-internal-test-overview-0000002253054942)、[指定设备发布 FAQ](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/agc-help-internal-test-faq-0000002295372101)、[APP 备案指引·安装环节](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/50130)。

### 3.2 重要细节（易踩坑）

- **数量**：每账号最多 **3 张调试证书**、**100 台设备**；发布 Profile 每个应用最多 100 个；证书数量达上限时可多应用共用同一证书。
- **续期**：证书到期前 3 个月开发者中心邮件提醒；调试证书过期后需重新签名并重装；发布证书过期不影响已上架应用，但**用过期证书签的新包上传会失败**。
- **更换证书**：不影响存量用户更新，但需同步更新 Profile 与公钥指纹（若集成华为开放能力）。
- **"未实名"也能拿调试证书（14 天）**：说明"先自己用、后认证"路径存在，但需每 14 天重签，不实用。
- **无 AppGallery 即无自动更新**：自签名/指定设备发布版本必须手动替换，版本管理成本高。
- **结论**：如果这个 App 最终要"自己长期用 + 将来可能分发"，**最省事的路径是直接免费上架**（单机免备案、软著非必选、审核 24h），而不是长期侧载。

---

## 4. 本应用会用到的 Kit 可用性矩阵【官方】

### 4.1 密码学与密钥

| 能力 | 结论 | API 版本 | 限制 / 备注 | 文档 |
|---|---|---|---|---|
| **HMAC（TOTP 核心）** | ✅ **完全可用**，`cryptoFramework.createMac('SHA1'/'SHA256'/'SHA512')` + `createSymKeyGenerator('HMAC').convertKey(secret)` + `Mac.update/doFinal` | HMAC-SHA1/224/256/384/512 **API 9+**；SM3 10+；SHA3-256/384/512 **26.0.0+**；MD5 12+（勿用） | 单次 `update` 无长度限制；Kit 基于 OpenSSL、**不支持多线程并发**；密钥在应用进程内存中（需自行安全存储） | [MAC 算法规格](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/crypto-compute-mac-overview)、[HMAC 开发指导](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/crypto-compute-hmac)、[Crypto Kit 简介](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/crypto-architecture-kit-intro) |
| **口令派生 KDF（加密备份用）** | ✅ PBKDF2 11+、HKDF 12+、SCRYPT | 11+/12+ | 用于"备份文件口令加密"，避免自己发明 KDF | [密钥派生](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/crypto-key-derivation-overview) |
| **安全随机数** | ✅ | 8+ | 用于导出文件的盐/IV | [安全随机数](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/crypto-generate-random-number) |
| **HUKS（密钥管理）** | ✅ 可用，但**HMAC 规格不含 SHA1** | 密钥生成/导入 **8+**；`wrapKeyItem/unwrapKeyItem` **API 20+** | 明文密钥永不出安全环境；**HMAC 仅列 SHA256(密钥 192–1024bit)、SHA384/512(256–1024)、SM3(80–1024)**；密钥导入支持 HMAC 8–1024bit；导出（wrap）类型为 `HUK_BASED`（硬件唯一密钥，跨设备不可用）；支持 AuthToken 二次访问控制（`HUKS_TAG_USER_AUTH_TYPE`、`HUKS_TAG_AUTH_TIMEOUT`） | [HUKS 简介](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/huks-overview)、[HUKS HMAC 规格](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/huks-hmac-overview)、[密钥导入](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/huks-key-import-overview)、[加密导出导入密钥](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/huks-wrap-key-arkts)、[用户认证访问控制](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/huks-identity-authentication-overview) |
| **Asset Store Kit（种子/Token 存储）** | ✅ **最合适** | **API 11+**（批量新增 26.0.0+；带用户认证查询 12+） | 安全环境内 AES256-GCM，密钥在 HUKS；按 appId 身份隔离；单条数据 **≤1KB**，**不适合大数据/高频读写**；批量查询建议每批 ≤40 条；可存 12 个 `DATA_LABEL*` 自定义属性；访问控制支持"锁屏后不可读/需锁屏密码/需用户认证（认证有效期最长 10 分钟）"；**卸载即清除**（`IS_PERSISTENT=true` 除外）；API 21+ 群组数据清除规则有变化 | [Asset Store Kit 简介](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/asset-store-kit-overview)、[API 参考](https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/js-apis-asset) |

**架构建议（结合上表）**：TOTP 种子以 **Asset Store（每条一个账户，≤1KB）** 存储、开启"需用户认证"访问控制；计算用 **cryptoFramework HMAC**（支持 SHA1）；**不要**把 TOTP 种子放进 HUKS 做 HMAC（SHA1 不在官方规格、且导出为硬件绑定）。**是否实测 HUKS-HMAC-SHA1 见【待核实】**。

### 4.2 生物识别 / 防截屏 / 剪贴板 / 备份 / 卡片

| 能力 | 结论 | API 版本 | 限制 | 文档 |
|---|---|---|---|---|
| **User Authentication Kit** | ✅ 指纹/人脸/锁屏口令 | 认证能力 API 8+；`UserAuthInstance` **10+**；结果复用 `ReuseMode` **12+**（≤5 分钟）；伴随设备 **26.0.0+** | **三方应用必须使用系统自带认证控件**；**不允许后台发起认证**；设备硬件差异需先 `userAuth.getAvailableStatus` 查询；权限 `ohos.permission.ACCESS_BIOMETRIC`（normal，system_grant，API 6+） | [UserAuth 简介](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/user-authentication-overview)、[权限列表](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/permissions-for-all) |
| **防截屏 / 防录屏** | ✅ `setWindowPrivacyMode(true)` | **API 9+**；设备：phone 12+、tablet 12+、2in1 13+、tv 19+、wearable 18+ | 需权限 `ohos.permission.PRIVACY_WINDOW`（**normal**，system_grant，API 9+；API 9–10 曾为 system_basic）；隐私窗口退后台后多任务卡片显示白色/隐私蒙层；建议"进入页面开启、离开页面关闭" | [窗口 API](https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/arkts-apis-window-window)、[官方 FAQ](https://developer.huawei.com/consumer/cn/doc/doccenter-dev-faq/faqs-arkui-1124) |
| **剪贴板（复制验证码）** | ✅ 写入无权限；读取受限 | 读取管控自 **API 12+** | 写剪贴板无需权限；**读剪贴板**需受限权限 `ohos.permission.READ_PASTEBOARD`（user_grant，且仅 PC/2in1 全部可申请、手机端限银行卡/口令复制/文档编辑等场景）**或用安全控件 `PasteButton` 免权限**；系统会弹窗/提示 | [申请访问剪贴板权限](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/get-pastedata-permission-guidelines)、[粘贴控件](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/pastebutton) |
| **备份/恢复** | ✅ 系统备份框架可接入 | BackupExtensionAbility（Stage 模型）；`onRelease` **API 20+** | 仅备份应用沙箱文件（`backup_config.json` 的 includes/excludes）；路径 ≤4095 字节；不支持相对路径/软链接；ASSET/HUKS 数据**不应依赖系统备份**（卸载清除、HUK 硬件绑定）→ 必须做**应用内加密导出/导入** | [应用接入数据备份恢复](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/app-file-backup-extension) |
| **服务卡片（验证码上桌面）** | ⚠️ 可用但**不能秒级刷新** | Form Kit 支持 Phone/Tablet/PC/TV/Wearable/Car | **三方卡片不支持秒级刷新**；定时刷新最小间隔 **30 分钟**、每卡每天 ≤50 次；定点刷新最多 24 个时间点；卡片内 `TextClock.onDateChange` 回调间隔为**分钟**；主动 `updateForm` 无次数限制但依赖交互/应用进程；`AnalogClock` 为系统组件不开放 | [Form Kit 简介](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/formkit-overview)、[卡片分钟级刷新 FAQ](https://developer.huawei.com/consumer/cn/doc/doccenter-dev-faq/faqs-form-16)、[主动刷新](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/arkts-ui-widget-active-refresh) |
| **深色模式/主题** | ✅ 资源限定词 + 反色能力 | 常规 | 审核指南把"深色模式显示异常"列为常见 UX 不通过原因 | [应用深浅色适配](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/ui-dark-light-color-adaptation) |
| **时间源** | ⚠️ 只有设备系统时间 | `systemDateTime` 基础接口 10+；`getAutoTimeStatus` **API 21+** | **Kit 无网络时间（NTP）接口**；用户手动改时间会导致 TOTP 错码，可用 `getAutoTimeStatus` 提示用户开启自动时间；如需强校验只能自建 HTTPS 时间源（需 INTERNET 权限，且会触发"联网应用"备案属性） | [@ohos.systemDateTime](https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/js-apis-date-time) |

---

## 5. 可行性结论与坑点

**结论（一句话）**：**鸿蒙原生 TOTP 认证器在平台层面 100% 可行**——ArkTS 一门语言即可完成（HMAC/KDF/随机数、安全存储、生物识别、防截屏、卡片、深色模式齐全），无需 Native；真正的风险在**体验天花板、数据迁移与审核差异化**。

**坑点 Top 5**

1. **服务卡片不能秒级刷新**：三方卡片最小定时刷新 30 分钟、卡片内时钟回调仅到分钟级 → 无法复刻 Authy/Google 小组件的"30 秒滚动验证码"体验，只能做"点按刷新/显示概要/点击进入应用"。这是产品设计必须先接受的硬约束。
2. **HUKS 的 HMAC 不含 SHA1（官方规格）**：主流 TOTP（GitHub/OpenAI 等）用 HMAC-SHA1；若把种子锁进 HUKS，需先实测 SHA1 是否可用；更稳妥是"Asset Store 存种子 + cryptoFramework 内存计算"，代价是密钥会在应用内存短暂出现。
3. **自签名/侧载有寿命**：调试证书 1 年（未实名 14 天）、指定设备发布 90 天、且都需要开发者模式；纯净模式增强防护会直接禁止安装未过华为检测的应用 → **长期自用请直接上架**。
4. **"单机免备案"是脆弱的合规边界**：任何联网功能（云同步、在线图标、检查更新）都会让应用变成需备案的互联网信息服务，还可能升级隐私合规要求；同时 ASSET/HUKS 数据卸载即清、不随系统备份跨设备，**加密导出/导入必须进 MVP**。
5. **审核同质化与个人开发者身份**：审核指南 3.7 明确"已有较多类似应用"可拒；个人开发者虽可上架，但须用真实功能、差异化命名/图标与高质量 UX 来对冲；发布包必须关闭调试（3.8）。

---

## 6. 【待核实】清单（按影响排序）

| # | 事项 | 现状 / 下一步 |
|---|---|---|
| 1 | **HarmonyOS 7 发布日** | 官方 Release=2026-08-29（API 26.0.0）；Lead 提到的 2026-09-07 无来源佐证 → 需再查华为官方发布会/公告 |
| 2 | **HUKS HMAC 是否支持 SHA1** | 官方规格表仅列 SHA256/384/512/SM3；需真机实测 `HUKS_DIGEST_SHA1 + HUKS_ALG_HMAC` |
| 3 | **上架费用 / 实名认证方式与类型细则** | 官方无"上架费"条目；实名认证文档在旧路径（[实名认证介绍](https://developer.huawei.com/consumer/cn/doc/start/itrna-0000001076878172)、[个人银行卡认证](https://developer.huawei.com/consumer/cn/doc/start/ibca-0000001062388135)）未取得正文；社区口径为免费 |
| 4 | **ArkTS 1.2 商用状态** | 上游文档 PR 仍 open（2026-04-27），HarmonyOS 26.0.0 发布说明未提；MVP 按 ArkTS 1.1 开发即可 |
| 5 | **ohpm 是否有可用 TOTP 库** | 本次检索未见，站内搜索接口参数受限；建议自研（工作量极小） |
| 6 | **ASSET/HUKS 数据是否参与华为云备份/手机克隆** | 官方文档未明示，且卸载即清 + HUK 硬件绑定 → 按"不可依赖"设计 |
| 7 | **个人开发者实际过审率/同质化驳回案例** | 社区有"个人开发者上架寒冬"讨论，但无官方统计；建议上架前用"邀请测试/上架自检"降低风险 |

---

### 附：本文核心官方来源（均于 2026-10-18 核查）
版本与工具：[全部版本](https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/overview-allversion)、[26.0.0 概览](https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/overview-2600)、[API 占比](https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/sdk-version-percentage)、[DevEco 26.0.0](https://developer.huawei.com/consumer/cn/doc/doccenter-release-notes/deveco-studio-new-features-2600)
上架与合规：[审核 Checklist](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/50170)、[APP 备案指引](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/50130)、[资质审核要求](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/80301)、[审核指南](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/50104)、[发布国家或地区](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/agc-help-release-app-area-0000002313510997)、[工信部备案通知](https://www.miit.gov.cn/zwgk/zcwj/wjfb/tz/art/2023/art_920db564162e4312916a01bed6540ad8.html)
签名与自用：[调试证书](https://developer.huawei.com/consumer/cn/doc/doccenter-getting-started/agc-help-debug-cert-0000002283256797)、[证书 FAQ](https://developer.huawei.com/consumer/cn/doc/doccenter-getting-started/agc-help-cert-faq-0000002329508280)、[注册设备](https://developer.huawei.com/consumer/cn/doc/doccenter-getting-started/agc-help-add-device-0000002283189937)、[指定设备发布](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/agc-help-internal-test-overview-0000002253054942)、[指定设备发布 FAQ](https://developer.huawei.com/consumer/cn/doc/doccenter-submission/agc-help-internal-test-faq-0000002295372101)
Kit：[MAC 规格](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/crypto-compute-mac-overview)、[HUKS](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/huks-overview)、[Asset Store](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/asset-store-kit-overview)、[UserAuth](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/user-authentication-overview)、[防截屏 FAQ](https://developer.huawei.com/consumer/cn/doc/doccenter-dev-faq/faqs-arkui-1124)、[剪贴板权限](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/get-pastedata-permission-guidelines)、[备份恢复](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/app-file-backup-extension)、[Form Kit](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/formkit-overview)、[卡片刷新 FAQ](https://developer.huawei.com/consumer/cn/doc/doccenter-dev-faq/faqs-form-16)、[深色模式](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/ui-dark-light-color-adaptation)、[系统时间 API](https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/js-apis-date-time)
