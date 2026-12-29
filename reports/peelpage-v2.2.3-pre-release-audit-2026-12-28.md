# PeelPage v2.2.3 双端上架前全量独立审计报告

- **审计日期**：2026-12-28
- **目标版本**：`v2.2.3`（iOS Build `7` / Android `versionCode = 10` / Admin `2.2.3`）
- **仓库基准**：本地 `HEAD` 与 `origin/main` 均为 `71292e9451725b64f77d5718a8a268434ee3c0cb`（2026-12-28 11:57:59 UTC），当前工作区存在 176 项未提交变更（已暂存 128 项、未暂存已跟踪 35 项、未跟踪 81 项）。
- **审计方式**：严格只读审计。未修改任何业务代码、生产数据库、服务器配置、线上广告配置、支付配置或 Git 状态；数据库复现与回归测试全部在 `/tmp` 隔离临时 PostgreSQL（PGlite 0.6.4 / PostgreSQL 19 WASM + 原生 `pgcrypto`）实例中执行并随用随毁；线上与 GCP 检查仅读取公开端点、容器部署元数据、环境变量非空状态及公开配置表，未读取或输出任何密钥、Token、密码、私钥或用户隐私数据。
- **审计边界与未验证范围（集中说明）**：
  1. 本机无物理真机连接且无 Apple 签名证书（`security find-identity` 为 0 项），所有真机端到端行为（StoreKit 2 真机扣款/续费/退款、Sign in with Apple 真机弹窗、CloudKit 生产容器同步、TopOn/UMP/ATT 真机广告填充、Google Play 实卡订阅与 RTDN 真实回调、Android 设备端 `connectedDebugAndroidTest`、桌面小组件真机刷新、7 语种小屏与深色模式渲染）均尚未完成真机验证。
  2. Apple Developer 后台、App Store Connect、Google Play Console、TopOn 后台、Adjust 后台与 Firebase 控制台中的外部配置状态需由持有权限的运营/发行人员对照本报告第 7 节清单人工核验。

---

## 1. 上架结论

### 1.1 五项核心判定

| 评估维度 | 判定结论 | 核心依据 |
| :--- | :--- | :--- |
| **iOS 是否具备上架条件** | **不具备（阻止上线）** | 存在多项 P0 阻断项：生产 GoTrue 关闭 Apple 登录（`apple: false`）且删号无 Apple Token 撤销；生产未部署 `apple-app-store-notifications`（HTTP 404）且 Apple Server API 凭据全空；`Podfile` 存在 CocoaPods 版本死锁导致广告/UMP/Adjust SDK 均未链接进二进制；`Info.plist` 仍为 Google AdMob 测试 App ID 且缺少正式 `topon_ads.json`；`DEVELOPMENT_TEAM` 为空且本机 0 签名证书；强制更新链接 `https://apps.apple.com/app/peelpage` 返回 404；跨用户幂等冲突（P0-04）、企鹅升级礼服务端必拒（P0-05）、游客买后绑号丢权益（P0-06）、主年卡固定宣称 7 天试用（P0-08）、付费礼包/扭蛋缺概率公示（P0-09）均已确认存在。 |
| **Android 是否具备上架条件** | **不具备（阻止上线）** | 存在多项 P0 阻断项：生产开启 `ALLOW_STORE_TEST_PURCHASES=true`；跨用户幂等冲突（P0-04）与企鹅升级礼服务端必拒（P0-05）影响全服所有用户；游客买后绑 Google 丢会员/新手礼包/小鱼干（P0-06）；Pro“私有云备份”实际为绑定本机 Keystore 的无照片文本副本且 `allowBackup=false`，与“换机不丢手账/导出密码加密包”宣传矛盾（P0-07）；挽留付费墙无优惠资格时仍展示 `-33%` 并按原价 `$29.99` 下单（P0-08）；付费新手礼包与扭蛋缺少概率公示（P0-09）；法务/删号链接仍指向 `bitraode.com`（与 iOS/官网 `poyocraft.com` 运营主体分裂且 `termsOfService.html` 含 404 内链）；Google Play RTDN 预落库去重存在瞬时失败永久吞单缺陷；线上 `intro_ad_free_sessions=0` 且本地前 3 会话保护在切后台后失效；现有 `vc10` AAB 早于最新本地修改。 |
| **双端是否已经达到业务一致** | **未达到** | 手账编辑、自由画布、19 骨骼企鹅养成、市集与 1.25x/75 上限经济核心规则主体一致；但存在 8 类实质差异：Pro 备份（iOS 真 CloudKit vs Android 本机无照片副本）、AI 企鹅小记（iOS 真 Foundation Models vs Android 2 句硬编码模板且德/法/西回退英文）、语音听写（iOS 强制端侧 vs Android 低版本/无离线包回退云端）、法务域名与主体（`poyocraft.com` vs `bitraode.com`）、Firebase 项目分裂（`peelpage-penguinjournal` vs `peelpage`）、行为埋点同步（iOS 上报 Supabase vs Android `flush()` 空实现）、广告会话保护与插屏触发（Android 切后台保护失效、单心情带短记漏插屏、远端配置生效时机差异）、Deep Link 路由范围与设备族（iOS 仅 `TARGETED_DEVICE_FAMILY=1`）。 |
| **管理后台是否已经实现统一管理** | **未完全实现** | 双端与后台指向同一自建 Supabase（`https://api-peelpage.poyocraft.com`）；但线上 Cloud Run 运行 2026-12-27 旧镜像（`peelpage-admin-00011-4zp`），线上 `client_ops_config` 无 `ios`/`android` 独立节点；后台 `paywall_config` 的 `highlight_plan`、`default_trial_days` 及 `reward_rules` 的企鹅升级礼均为客户端未生效或服务端拦截的无效配置；缺少好友举报（`user_reports`）审阅处置页、订单与收据归属排查页、用户平台/登录方式识别、企鹅数据与道具调账能力；`/analytics` 缺失 Android 行为事件与版本/留存/广告收入/付费收入报表。 |
| **是否存在必须阻止上线的问题** | **存在（共确认 16 项 P0 阻断任务）** | 详见第 2 节复核表与第 9 节 P0 修复任务清单。在完成数据库幂等修复、升级礼与新手礼包退款回收修复、账号绑定合并/防丢权益方案、生产环境部署与配置纠偏（含关闭 `ALLOW_STORE_TEST_PURCHASES`、启用 Apple 登录与 ASSN V2、补齐 iOS 广告依赖与签名、统一法务域名与隐私声明、修正付费墙/备份宣传与扭蛋概率披露）之前，双端均不得提交正式上架。 |

### 1.2 六态区分总览（本地 / GitHub / 构建包 / 生产部署 / 生产配置 / 真机验证）

| 模块 / 能力 | 本地已实现 | GitHub 已同步 | 正式构建包已包含 | 生产服务器已部署 | 生产配置已生效 | 真机实际验证通过 |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| iOS Apple 登录与 Token 撤销 | 部分实现（登录缺 `linkIdentity`、无错提示、无删号撤销） | 否（改动未提交） | iOS 无签名包仅含登录 UI | 否（生产未更新） | 否（`apple: false`、Secret 空） | 否 |
| Apple ASSN V2 与 Server API 自动签 JWT | 部分实现（缺 `x5c` 验签、宽限期、`notificationUUID` 去重与礼包退款回收） | 否（未跟踪文件） | 不适用 | 否（生产返回 404 `FUNCTION_NOT_FOUND`） | 否（Issuer/Key/PrivateKey/Bearer 全空） | 否 |
| iOS TopOn / UMP / Adjust 广告集成 | 仅源码与冲突 `Podfile` | 否（未跟踪） | 否（Release 二进制 0 广告符号，缺 `topon_ads.json`，AdMob 为测试 ID） | 不适用 | 否（`poyocraft.com/app-ads.txt` 缺 9 家网络） | 否 |
| 跨用户幂等隔离（P0-04） | 否（数据库全局唯一 + 9 类客户端键缺 UID） | 否 | 否 | 否（线上实测 `UNIQUE (idempotency_key)`） | 否 | 否 |
| 企鹅升级礼服务端发奖（P0-05） | 否（`claim_reward` 硬编码拒绝 `INTERNAL_REWARD_REASON`） | 否 | 否（客户端已领标记不回滚） | 否（线上实测黑名单仍在） | 仅 `reward_rules` 有配置但被 RPC 拦截 | 否 |
| 游客购后绑号保留权益（P0-06） | 否（双端走 `grant_type=id_token` 换 UID，无合并 RPC） | 否 | 否 | 否 | 否 | 否 |
| Android Pro 加密云备份/导出（P0-07） | 否（仅本机 Keystore 无照片文本副本，`allowBackup=false`） | 否 | `vc10` AAB 仍含“私有云备份”文案与旧实现 | 不适用 | 否 | 否 |
| 双端订阅试用与挽留优惠防误导（P0-08） | 部分实现（iOS 主年卡硬编码试用、Android 挽留无资格强标 `-33%`） | 否 | `vc10` AAB 含旧缺陷 | 不适用 | 需商店后台建档核对 | 否 |
| 扭蛋与新手礼包概率公示（P0-09） | 否（双端与文案全缺概率公示） | 否 | 否 | 不适用 | 否 | 否 |
| iOS 正式签名与发布配置（P0-10） | 否（`DEVELOPMENT_TEAM=""`，本机 0 证书，`aps-environment=development`） | 否 | 否（仅通过无签名构建） | 不适用 | 否 | 否 |
| Next.js 分平台广告配置（`ios`/`android`） | 是（5 个 `admin/` 文件未提交） | 否 | `vc10` AAB（Dec 24）早于 Dec 28 Android 解析改动 | 否（Cloud Run 仍为 Dec 27 `00011-4zp`） | 否（线上 `client_ops_config` 无 `ios`/`android` 节点且 `intro_ad_free_sessions=0`） | 否 |
| Android Google Play 验单与 RTDN | 有缺陷（RTDN 预落库吞单；礼包经 `oneTimeProductNotification` 退款漏回收） | 否（未跟踪） | `vc10` AAB 已含 Billing 8 与 `verify-pro-receipt` | 是（Dec 21 版本已部署） | **生产异常**：`ALLOW_STORE_TEST_PURCHASES=true` | 否 |

---

## 2. 已识别问题逐项复核表

> 复核结论严格限定使用：`已确认存在` / `部分存在` / `已经解决` / `原审计判断有误` / `当前证据不足` / `需要真机验证` / `需要商店后台验证` / `需要生产环境验证`。

### 2.1 原审计 P0 问题逐项复核（P0-01 ～ P0-10）

| 编号 | 原始问题 | 当前复核结论 | 严重等级 | 证据 | 影响 | 建议修复方案 |
| :--- | :--- | :--- | :---: | :--- | :--- | :--- |
| **P0-01** | iOS Apple 登录未真正启用、缺失败提示、匿名绑定切换 UID、删号未撤销 Apple Token | **已确认存在** | **P0** | 1. 线上实测 `GET https://api-peelpage.poyocraft.com/auth/v1/settings` 返回 `"apple":false,"google":true,"anonymous_users":true`。<br>2. 生产 VM `auth` 容器实测：`GOTRUE_EXTERNAL_APPLE_ENABLED=false`，`GOTRUE_EXTERNAL_APPLE_SECRET=EMPTY`。<br>3. `ios/PenguinJournal/PenguinJournal/ShelfView.swift:234-275` 无条件在 `appleSub.isEmpty` 时展示登录按钮，`.failure` 直接 `return` 且未展示 `shopError`。<br>4. `ios/PenguinJournal/PenguinJournal/CommerceService.swift:1006-1135` 调 `auth/v1/token?grant_type=id_token` 而非 `linkIdentity`。<br>5. `supabase/functions/delete-account/handler.ts:1-64`、`infra/gcp-supabase/volumes/functions/main/index.ts:16-20` 与 `ShelfView.swift:860-875` 未采集 `authorizationCode`、未调用 `https://appleid.apple.com/auth/revoke`。 | iOS 点击 Apple 登录必然失败且无提示；开启后现有实现还会导致匿名转绑丢权益；删号不撤销 Apple Token 违反 Apple 5.1.1(v) 导致拒审。 | 1. 在 Apple Developer 配置 Sign in with Apple Key 并写入生产 GoTrue `.env`（建立 <180 天轮换提醒）并重启 `auth`。<br>2. 改为匿名账号安全转绑（`linkIdentity` 或服务端带签名合并 RPC），登录失败显式弹窗提示。<br>3. 采集并服务端交换/保存 Apple refresh token（或删号前重新认证取 `authorizationCode`），在 `delete-account` 调用 `appleid.apple.com/auth/revoke`。 |
| **P0-02** | Apple 内购服务器通知接口未部署（404 `FUNCTION_NOT_FOUND`）及生命周期完整性缺口 | **已确认存在** | **P0** | 1. 线上实测 `GET https://api-peelpage.poyocraft.com/functions/v1/apple-app-store-notifications` 返回 `HTTP 404 {"error":"FUNCTION_NOT_FOUND"}`。<br>2. 生产 VM `/opt/peelpage/supabase/functions/`（Dec 21）不含 `apple-app-store-notifications` 目录，生产 `main/index.ts`（Dec 21）白名单仅含 5 个函数且未放行 `APPLE_APP_STORE_ISSUER_ID/KEY_ID/PRIVATE_KEY`。<br>3. 生产 `functions` 容器中 Apple 4 项 API 凭据全为 `EMPTY`。<br>4. 本地代码 `supabase/functions/apple-app-store-notifications/handler.ts:88-169` 与 `verify-pro-receipt/store.ts:29-37,54-58` 仍存在 4 处缺陷：未验 JWS `x5c` 证书链、宽限期未查 `signedRenewalInfo.gracePeriodExpiresDate`、新手礼包退款误调 `service_record_starter_pack_purchase(..., false)` 不回收资产、未建 `notificationUUID` 去重表且 `appAccountToken` 缺失时无 `originalTransactionId` 回查兜底。 | 生产环境完全无法接收 Apple 续费、取消、退款、撤销通知；即使直接部署当前本地代码，也会出现宽限期提前撤 Pro、新手礼包退款白拿资产及无验签放大出站请求风险。 | 1. 在 App Store Connect 申请 App Store Server API `.p8` 凭据并部署到生产 `.env`。<br>2. 补齐 `x5c` + Apple Root CA G3 验签、`subscriptions/{originalTransactionId}` 宽限期查询、`apple_notification_events` 幂等去重表、新手礼包退款改调 `service_deactivate_store_receipt`。<br>3. 同步部署 `apple-app-store-notifications`、新版 `verify-pro-receipt` 与 `main/index.ts`，并在 App Store Connect 配置正式与 Sandbox V2 通知 URL。 |
| **P0-03** | iOS TopOn 广告 SDK 存在 CocoaPods 冲突无法安装、Release 二进制未链接任何广告 SDK、缺正式配置与测试 AdMob ID | **已确认存在** | **P0** | 1. 在 `/tmp` 隔离执行 `pod install --no-ansi` 复现报错：`TPNMintegralSDKAdapter was resolved to 1.0.0, which depends on TPNiOS (= 1.0.0)` 与 `TPNiOS (~> 6.5)` 冲突。<br>2. 实测 `pod trunk info`：全部 10 个 `TPN*SDKAdapter` 在 CocoaPods Trunk 最高版本均为 `6.4.95 / 6.4.93.x`，无 `6.5.x` 版本。<br>3. 实测无签名 Release 构建 `PenguinJournal.app`：`otool -L` 与 `nm -gU` 中 TopOn/AnyThink/AdMob/Adjust/UMP 符号数为 **0**；`Ads/*.swift` 全量依赖 `#if canImport(...)` 静默降级。<br>4. `ios/PenguinJournal/Info.plist:7-8` 为 Google 示例测试 ID `ca-app-pub-3940256099942544~1458002511`；`Resources/` 仅含 `topon_ads.example.json` 无正式 `topon_ads.json`。<br>5. `.github/workflows/ci.yml:192-207` 直接构建 `.xcodeproj`，未执行 `pod install` 与 `.xcworkspace` 构建。 | iOS 正式包广告、UMP 同意表单与 Adjust 归因全部静默失效；测试 AdMob ID 进入正式包存在审核与出流风险。 | 1. 按 TopOn 海外版官方 SDK 下载中心获取统一兼容版本（例如将 `TPNiOS` 与全部 10 家适配器精确锁定到同系列版本并生成 `Podfile.lock`，并确认 6.5/6.4 对应的 Swift 模块名 `canImport` 真正命中）。<br>2. 替换为正式 iOS AdMob App ID 与正式 `topon_ads.json`，并从 Release Bundle 排除 `*.example.*` 与 `Products.storekit`。<br>3. 将 CI 改为 `pod install` + `-workspace PenguinJournal.xcworkspace` 构建，增加链接符号断言防止静默降级。 |
| **P0-04** | 小鱼干奖励跨用户幂等冲突（`fish_ledger.idempotency_key` 全局唯一，多类客户端键不含用户 UID） | **已确认存在** | **P0** | 1. 生产 DB 实测约束：`fish_ledger_idempotency_key_key UNIQUE (idempotency_key)`。<br>2. 隔离 PostgreSQL 两用户实测：U1 领取成功、U2 均报错 `IDEMPOTENCY_CONFLICT` 覆盖 `ad_fish_topup`、`mood_jar`、`quest`、`achievement`、`penguin_energized_bonus`、`return_gift` 及非 UID 键的 `claim_pro_monthly_perks`。<br>3. 源码全面审计 22 种操作确认 **9 类核心路径 + 1 条兜底路径** 确定性全服冲突：`quest`（`QuestViews.swift:729`, `PeelAppStore.kt:2631`）、`achievement`（`QuestViews.swift:744`, `PeelAppStore.kt:2652`）、`mood_jar`（`CalendarScreen.swift:1661`, `PeelAppStore.kt:1887`）、`penguin_level_gift[_double]`（`PenguinStore.swift:447`, `PeelAppStore.kt:1280`）、iOS `ad_fish_topup`（`PenguinStore.swift:427`）、`penguin_energized_bonus`（`PenguinStore.swift:420`, `PeelAppStore.kt:1703`）、`return_gift`（`PenguinStore.swift:499`, `PeelAppStore.kt:1298`）、`seasonal_event`（`EventViews.swift:329`, `PeelAppStore.kt:2678`）、iOS 孤立 `streak_bonus` 兜底（`CommerceService.swift:1503`），另 Android `adventure_return`（`PeelAppStore.kt:1387`）存在同秒同地标碰撞；且双端遇 400 会直接删除本地账本并静默扣回余额。 | 正式上线后，全服每天/每月/每项任务、成就、心情罐、回归礼、元气加成、季节活动及 iOS 广告补给仅第 1 名用户能领到奖励，其余几乎 100% 用户丢失小鱼干（包括看完激励视频的用户）。 | 1. 数据库迁移：保留幂等保护，将 `fish_ledger` 及相关日志表唯一约束升级为 `UNIQUE (user_id, idempotency_key)`（或在服务端 RPC 入口统一按 `v_user_id::text \|\| ':' \|\| v_idem_key` 做命名空间隔离，同时兼容老键迁移与防跨用户重放）。<br>2. 客户端所有确定性幂等键均显式包含 `user_id`。<br>3. 补充两用户并发与顺序跨用户回归测试至 `regression_suite.sql`。 |
| **P0-05** | 企鹅普通升级礼（+15）和双倍升级礼（+30）全部被服务端 `INTERNAL_REWARD_REASON` 拒绝且客户端不回滚已领标记 | **已确认存在** | **P0** | 1. 生产 DB `public.claim_reward` 定义实测：`penguin_level_gift` 与 `penguin_level_gift_double` 位于 `INTERNAL_REWARD_REASON` 拒绝分支；生产 45 个 public 函数中无专用升级发奖 RPC。<br>2. 隔离 PostgreSQL 实测：普通用户普通礼、普通用户双倍礼、Pro 用户带 UID 键双倍礼均返回 `INTERNAL_REWARD_REASON`。<br>3. 源码核实：iOS `PenguinStore.swift:395-408` + `CommerceService.swift:1640-1642`、Android `PeelAppStore.kt:1265-1292` + `PeelRemoteSyncCoordinator.kt:238-241` 先加余额并永久写入 `lastClaimedGiftLevel`，同步遭 400 后直接删本地账本行并在下次对账静默扣光余额，已领标记不回滚且无提示（`PeelRemoteSyncCoordinatorTest.kt:260` 甚至固化了该删行行为）。 | 100% 升级用户（含观看激励视频的免费用户与免广告直领的 Pro 用户）在领取升级礼后都会被静默扣回 15/30 小鱼干且永久无法重领；构成典型的“看广告不发奖”客诉事故。 | 1. 新增服务端专用 RPC `claim_penguin_level_gift(p_level, p_doubled, p_idempotency_key)`，结合 `user_penguin_level_claims (user_id, level)` 强制每级互斥单领、校验企鹅当前等级/XP、从 `reward_rules` 读取金额并带 `user_id` 幂等入账。<br>2. 客户端改为先等待服务端响应或仅在服务端确认后固化已领标记；对失败场景保留重试补偿入口。 |
| **P0-06** | 游客购买会员/永久会员/新手礼包或积累小鱼干后绑定 Apple/Google 账号丢失权益与资产，且跨平台账号割裂 | **已确认存在** | **P0** | 1. iOS `CommerceService.swift:1072-1135` 与 Android `PeelAppStore.kt:2989-3011`、`SupabaseSessionStore.kt:371-386` 均调用 `POST /auth/v1/token?grant_type=id_token`，从匿名 UID A 切换为新 UID B，未调用 `linkIdentity`。<br>2. Android `PeelAppStore.kt:2999` 主动调用 `revokeLocalStoreProEntitlement()` 且 `PeelRemoteSyncCoordinator.kt:28-49` 清空非新 UID 本地账本与库存；`RootScreen.kt:778` 丢弃 `restorePurchasesWithStatus()` 的 `ACCOUNT_CONFLICT` 仍提示成功。<br>3. 商店订单已写入匿名 UID A（`Billing.swift:179`、`BillingClientWrapper.kt:204`），客户端与 `verify-pro-receipt/store.ts:44-49,67,89` 及 SQL `service_record_store_purchase`（`20261222010000:71-84`）均因 UID 不匹配拒绝迁移。<br>4. 后端无账号合并 RPC；iOS 仅 Apple 登录、Android 仅 Google 登录，跨系统无法登录同一账号；注销重注册因 `verified_store_purchases` 保留 `user_id=NULL` 历史 `receipt_key` 导致 `RECEIPT_MISMATCH` 永久无法恢复有效订阅/买断。 | 游客先付费后绑号必然丢失 Pro/永久会员/新手礼包及已同步小鱼干，且非消耗品无法再次购买；注销重注册用户永久无法恢复仍在续费的订阅；iOS 与 Android 跨平台无法互通权益。 | 1. 在匿名会话下启用 Supabase `linkIdentity`（保持原 UID 不变，消除购买前后的 UID 漂移），仅当目标 Apple/Google 身份已存在旧账号时引导用户确认“切换到已有账号”或执行带事务审计的受控合并 RPC（校验商店凭证归属并迁移孤儿匿名记录）。<br>2. 明确处理账号冲突错误码并在 UI 给出清晰引导，不再吞掉 `ACCOUNT_CONFLICT`。<br>3. 针对注销重注册：明确说明或允许已注销（`user_id IS NULL`）且经商店实时验证有效的原购买者重新关联，同时严格拦截跨活跃用户盗用。<br>4. 如需跨平台 Pro 互通，两端均需提供至少一种共同登录方式（如双端支持 Google 登录 + iOS 同步保留 Apple 登录）。 |
| **P0-07** | Android Pro“私有云备份”实际仅为绑定本机 Keystore 的无照片文本副本，且官网与端内文案宣称“换机不丢手账/导出密码加密包” | **已确认存在** | **P0** | 1. `PrivateCloudBackupManager.kt:63-196,218,269` 仅用绑定本机安装实例的 `AndroidKeyStore` AES-GCM 密钥加密日记文本与心情罐 JSON 写入 `filesDir/private_cloud_vault/journal_appdata.enc`（上限 32 MB）；完全未备份照片附件（`journal_attachments`/`JournalPhotos`）、手账本文件夹（`journal_folders`）、自定义贴纸及软删条目；无任何云端上传或 SAF 手动导出代码。<br>2. `AndroidManifest.xml:18` 设为 `allowBackup="false"`，`backup_rules.xml` 与 `data_extraction_rules.xml` 排除全部云备份与换机传输。<br>3. `vc10` AAB 实测内含 `Private Cloud Backup` / `私有云备份`；`L10n.kt:32-40,80-97` 写明「私人云同步」「私有加密云备份，换机不丢手账」；`site/peelpage/privacy/index.html:54,170` 与 `support/index.html:59,94` 明确宣称 Android Pro 可在 `Settings > Encrypted Backup` 导出密码保护归档至自选目录。<br>4. iOS 侧 `AppModel.swift:442-466` 与 `Models.swift:114-223` 已接入真实私有 CloudKit 容器，但 SQLite 使用 `FileProtectionType.complete`（锁屏阻断后台同步）且 `aps-environment=development`。 | Android Pro 付费用户卸载重装或换机必然 100% 丢失全部日记与照片；核心付费卖点与实际功能严重不符，面临高额退款、差评及 Google Play 虚假宣传处罚风险。 | **二选一且必须与文案严格一致**：<br>方案 A（推荐）：在 Android 落地真正的用户密码派生加密（Argon2id/PBKDF2 + AES-GCM）整包导出/导入（含照片、文件夹、自定义贴纸），通过 Android SAF 允许用户存至 Google Drive / 本机自选目录，或接入 Google Drive AppData 私有云备份。<br>方案 B（若短期限期上架）：立即将 Android 端内付费墙/设置页、L10n 覆写、官网隐私/条款/支持页文案全面下架“私有云备份/换机不丢/密码导出”承诺，如实描述实际功能。同时将 iOS CloudKit SQLite 保护级别调整为 `completeUntilFirstUserAuthentication`。 |
| **P0-08** | 双端订阅试用与挽留优惠存在误导展示（iOS 主年卡不查试用资格；Android 挽留无资格仍显 `-33%` 并按全价下单） | **已确认存在** | **P0** | 1. iOS `PaywallView.swift:535,865-895,923-936` 仅对 `annualWinbackID` 检查 `isEligibleForIntroOffer`，主年卡卡片、CTA 与底部自动续费说明均无条件硬编码展示“7 天免费试用”。<br>2. Android `PaywallSheet.kt:345-363` 关闭触发挽留不检查真实优惠报价；`PaywallSheet.kt:1043-1077` 在无 intro phase（`displayPrice == renewalPrice == $29.99`）时因 `?: 33` 强行显示 `-33%` 折扣徽章与划线原价，并允许用户以 `$29.99` 全价下单；未加载商店报价时双端均展示硬编码美元参考价。 | 已用过试用的 iOS 老用户被误导点击“开启 7 天免费试用”却遭立即扣款 `$29.99`；无优惠资格的 Android 用户看到 `-33%` 折扣却被按原价 `$29.99` 扣款，违反 Apple 3.1.2 与 Google Play 订阅披露政策。 | 1. iOS `loadProducts()` 同步检测 `Billing.annualID` 的 `isEligibleForIntroOffer`，无资格时切换卡片副标题、CTA 与底部条款为直接按年扣费文案。<br>2. Android 仅当 `winbackPlayOffer != null && introPriceAmountMicros != null && introPriceAmountMicros < priceAmountMicros` 时才允许展示挽留页，移除 `?: 33` 假折扣兜底。<br>3. 未拉取到真实商店本地报价时展示加载态/不可用状态，禁止以硬编码美元价诱导点击购买。 |
| **P0-09** | 付费新手礼包（`$1.99` 含 1 枚扭蛋纪念币与 150 小鱼干）及扭蛋机缺少随机虚拟物品概率公示 | **已确认存在** | **P0** | 1. 源码三端（`Progress.swift:730-831`、`Progress.kt:345-362`、`supabase/bootstrap.sql:9021-9137`）扭蛋奖池完全一致：16 件奖品，总权重 **272**，其中普通 6 件（165/272 = **60.66%**，3×30 + 3×25）、稀有 6 件（87/272 = **31.99%**，3×15 + 3×14）、史诗 4 件（20/272 = **7.35%**，4×5），连续重复 9 次第 10 抽保底未拥有，重复返还 15/18/20 小鱼干。<br>2. 迁移 `0014` 下架了免费商店购买 `item_gacha_voucher` 的入口，`$1.99` 新手礼包直接以法币售卖扭蛋币。<br>3. 完整检查 `GachaView.swift`、`GachaSection.kt`、`ShopViews.swift`、`ShopScreen.kt` 及全部 14 份 `shared/copy/*.tsv`：**零概率公示文案与入口**。 | 直接违反 Apple App Store Review Guidelines 3.1.1（paid randomized virtual items must disclose odds prior to purchase）及 Google Play Payments Policy（in advance of and in close proximity to the purchase），属于高概率拒审项。 | 1. 在扭蛋机主界面与新手暖心礼盒购买按钮紧邻处新增“抽取概率与规则”显式入口及摘要。<br>2. 弹窗完整公示分稀有度概率（普通 60.66%、稀有 31.99%、史诗 7.35%）、全部 16 件单品概率（11.03%/9.19%/5.51%/5.15%/1.84%）、9 次连重第 10 抽保底、全拥有后行为与 15/18/20 重复返还规则（7 语种）。<br>3. 同步在 App Store 与 Google Play 内容分级/商店问卷如实申报随机付费物品。 |
| **P0-10** | iOS 正式签名、证书、Team ID、推送环境与上架配置不完整 | **已确认存在** | **P0** | 1. `ios/PenguinJournal/project.yml:68,128` 主 App 与 Widget 的 `DEVELOPMENT_TEAM` 均为空字符串 `""`。<br>2. 本机实测 `security find-identity -v -p codesigning`：`0 valid identities found`。<br>3. `PenguinJournal.entitlements:5-6` 写死 `aps-environment = development`。<br>4. `PeelPage_iOS_IAP表.xlsx` 第 3 页“待提供外部配置清单”10 项（Team ID、Capabilities/CloudKit 生产部署、App Store Server API、SIWA Key、AdMob、TopOn、app-ads.txt、Adjust）全部待填。 | 无法打正式签名 Archive 上传 App Store Connect / TestFlight，无法开展真机测试与提审。 | 在 Apple Developer 后台补齐主 App 与 Widget 的 Identifiers、Capabilities（SIWA/iCloud/App Groups/Push）、CloudKit Production Schema、Distribution 证书与描述文件，填入 `DEVELOPMENT_TEAM`，配置 Release `aps-environment=production`，完成 Archive 与 TestFlight 真机验收。 |

### 2.2 原审计其余关注项复核

| 编号 | 原始问题 | 当前复核结论 | 严重等级 | 证据 | 影响 | 建议修复方案 |
| :--- | :--- | :--- | :---: | :--- | :--- | :--- |
| **CHK-01** | 线上生产 `intro_ad_free_sessions = 0`，覆盖客户端默认 3 次保护 | **已确认存在** | **P0** | 1. 线上实测 `GET /rest/v1/app_remote_config?select=*`：`client_ops_config`（`updated_at: 2026-12-28T12:07:24Z`）中 `intro_ad_free_sessions = 0`，且无 `ios`/`android` 分平台对象。<br>2. 叠加 Android 本地实现缺陷（见 NEW-05），新用户首次使用即暴露于全屏广告之下。 | 违背“新用户前 3 个前台会话免全屏广告”的产品规范，新安装用户首日即遭开屏/插屏打断导致次留骤降。 | 生产库 `client_ops_config` 将 `intro_ad_free_sessions` 恢复为 `3`（并随新版后台拆分 `ios`/`android` 节点）；同步修复 Android 会话保护逻辑。 |
| **CHK-02** | 管理后台线上镜像为旧版、无分平台广告配置、假配置项与好友举报无处置页 | **已确认存在** | **P0** | 1. `gcloud run revisions list` 实测线上最新 revision 为 `peelpage-admin-00011-4zp`（`2026-12-27T09:31:24Z`），早于本地 Dec 28 的 5 个分平台广告配置改动。<br>2. `PaywallView.swift:23,891` 与 `PaywallSheet.kt:173,213,987-989` 未读取 `highlight_plan` 与 `default_trial_days`。<br>3. `admin/` 全目录无 `user_reports` 查询或处置页面。 | 运营无法分平台独立控量；修改推荐套餐与试用天数无效；好友举报堆积无人处理，违反双商店 UGC 审核条款。 | 1. 新增 `/reports` 好友举报审阅、忽略与违规昵称重置/封禁页。<br>2. 双端 Paywall 真实接入 `highlight_plan`（并移除或对齐 `default_trial_days` 与商店真实报价的关系）。<br>3. 提交代码并重新部署 Cloud Run 镜像，更新生产 `client_ops_config`。 |
| **CHK-03** | 双端隐私政策域名分裂（`poyocraft.com` vs `bitraode.com`）、主体不一、未覆盖 iOS 广告与 iOS 强更链接 404 | **已确认存在** | **P0** | 1. iOS `ShelfView.swift:706-748` 指向 `poyocraft.com`（主体 **PoyoCraft**）；Android `TopOnAdConfig.kt:54-58` 及 `vc10` AAB DEX 硬编码 `bitraode.com`（实测 `bitraode.com/privacyPolicy.html` 主体为 **bitraode**，且 `termsOfService.html` 站内链接 `/peelpage/privacy` 实测返回 HTTP 404）。<br>2. `site/peelpage/privacy/index.html:100-104` 仅声明 Android 广告/Crashlytics，且称 iOS 无 IDFA，未覆盖 iOS TopOn/Adjust/UMP/ATT/Crashlytics。<br>3. `ios/PenguinJournal/PenguinJournal/RootView.swift:1187` 强更链接 `https://apps.apple.com/app/peelpage` 实测 HTTP 404。<br>4. `PrivacyInfo.xcprivacy:5-8` 中 `NSPrivacyTracking = true` 但 `NSPrivacyTrackingDomains = []`。 | 触发 Apple 5.1.1/5.1.2/2.1 与 Google Play 用户数据/账号删除政策拒审；iOS 一旦启用强制更新会陷入 404 死循环。 | 1. 将 Android 全部法务/支持/删号链接统一迁移至 `https://poyocraft.com/peelpage/...`（同时更新 `TopOnAdConfigTest.kt`）。<br>2. 更新 `poyocraft.com` 隐私政策覆盖双端广告、归因、IDFA/ATT、Crashlytics 与语音听写实况。<br>3. 补齐 `site/app-ads.txt` 其余 9 家网络卖家行。<br>4. 替换 iOS 强更链接为真实 `https://apps.apple.com/app/id<AppStoreNumericID>`；按实际追踪域名填写 `NSPrivacyTrackingDomains`。 |
| **CHK-04** | 双端 AI 企鹅小记与语音听写存在实质差异及隐私/功能宣传冲突 | **已确认存在** | **P1** | 1. Android `EditorScreen.kt:808-819` 未把日记文本传入生成函数，`AnalyticsService.kt:428-443` 的 `generateLocalWarmNote` 仅按心情是否含 `rain`/`sleep` 从 2 句静态文案二选一，且 `de`/`fr`/`es` 全部回退英文；而文案 `copy_editor.tsv:19` 与 `L10n.kt:71-79` 宣称“端侧 AI”。<br>2. Android `DictationController.kt:46-63,120-125` 在 API < 31 或无离线包时回退云端 `SpeechRecognizer`，但 UI 固定显示“正在本地识别…”。 | 存在功能虚假宣传与隐私承诺违背风险（Android 日记语音内容可能发往 Google 语音服务器）。 | 1. Android 企鹅小记：要么接入真实 ML Kit GenAI / Gemini Nano 端侧推理，要么去掉“端侧 AI”表述改称“企鹅暖心回应”并补齐 7 语种模板。<br>2. Android 语音听写：当 `isOnDeviceRecognitionAvailable == false` 时明确提示将使用系统云端语音识别并请求用户确认（或禁止在无离线包时录音），并更新隐私政策说明。 |
| **CHK-05** | 购买埋点收入严重失真（免费试用报全价、首年特惠报原价、重复上报、无退款冲减） | **已确认存在** | **P1** | 1. iOS `Billing.swift:231-232` 使用标准续费价 `product.price`（非 `transaction.price`），7 天免费试用和首年 `$19.99` 挽留均上报 `$29.99`；`AnalyticsService.swift:182-205,254` 单笔触发 2 次 Firebase `purchase`；`Billing.swift:247-260` 对订阅同时调用 Adjust 订阅上报和自定义带收入事件双报。<br>2. Android `BillingClientWrapper.kt:629-650` 在免费试用期故意将 `introPriceMicros` 置空导致回退上报 `$29.99`；`PeelPageApplication.kt:270-284` 同样对 Adjust 订阅双报；`BillingClientWrapper.kt:526-567` 仅用本地 `SharedPreferences` + 32 位 `hashCode` 去重，重装/换机恢复购买会重复上报收入。<br>3. 双端与服务端均无退款冲减上报。 | Firebase、Adjust 与管理后台收入数据相互矛盾且大幅虚高（试用、首年特惠、双报、重装恢复均虚增营收），导致买量 ROAS 严重失真。 | 1. iOS 改用 StoreKit 2 `transaction.price`（试用期为 `0`、首年优惠为 `19.99`），移除 `AnalyticsService.trackPurchase` 重复 `logEvent`。<br>2. Android 免费试用明确以 `0.0` 上报（或仅发 `trial_started` 不计付费收入），区分正常新购与恢复购买，不再在 `restorePurchases` 上报新收入。<br>3. Adjust 订阅仅走标准订阅校验接口或移除自定义事件中的重复 `revenue` 参数，统一口径。 |
| **CHK-06** | Android `DeepLinkParserTest.kt:40` 失败 | **已确认存在**（测试夹具过期） | **P2** | JDK 17 实测 `90/91` 通过，唯一失败在 `DeepLinkParserTest.kt:40`（期望 `food%20salmon` 解析为 `ShopItemDetail("food salmon")`）。`DeepLinkParser.kt:27` 与 iOS `DeepLink.swift:19` 均采用 `^[A-Za-z0-9._-]{1,64}$` 安全白名单；实测生产全部 85 条 `shop_items` ID 均匹配 `^[a-z0-9_]+$`，无含空格或 `+` 的合法 ID。 | 合法商品深链不受影响，但导致 Android CI 单元测试红灯（阻塞合入）。 | 更新 `DeepLinkParserTest.kt`：将含空格/`+` 的用例改为断言安全拒绝（返回 `Tab(SHELF)`），保留合法商品 ID 解析测试；同时对齐 iOS `DeepLink.swift:14` 白名单以放行 9 个小屋弹窗路由。 |
| **CHK-07** | 数据库原始回归测试失败 | **已确认存在** | **P1** | 隔离 PostgreSQL 实测确认 3 处原始失败：<br>1. `supabase/tests/supabase_shim.sql:52-57` 缺 `file_size_limit`、`allowed_mime_types`，第 20 个迁移 `20261222020000` 报错退出。<br>2. `regression_suite.sql:617-618` Test 5e 使用 `day:retro1`/`day:retro2` 报 `INSUFFICIENT_EVENT_POINTS`。<br>3. `regression_suite.sql:1673-1681` Test 15 沿用旧 `1.5x/90` 规则（断言 115/145/190）报 `Pro check-in grants 15`。<br>内存修正上述 3 处后，17 组回归（TEST 0..TEST 16）在 `migrations` 与 `bootstrap` (2x) 均全部通过；但现有套件将 P0-04 跨用户冲突与 P0-05 `INTERNAL_REWARD_REASON` 写成了“预期通过”。 | 数据库 CI 回归无法直接跑通，且当前测试用例反而固化了 P0-04/P0-05 缺陷。 | 补齐 `supabase_shim.sql` 缺失列；更新 Test 5e 日期与 Test 15 断言至 `113/138/175`；重构 Test 2a/2h 并新增两用户真实客户端幂等键与企鹅升级礼回归用例。 |
| **CHK-08** | 本地代码、GitHub、正式构建包与生产环境严重不同步 | **已确认存在** | **P0** | 1. Git 工作区有 176 项未提交变更（含 iOS `Ads/`、`Podfile`、`PrivacyInfo.xcprivacy`、`admin/` 分平台广告、7 个 SQL 迁移、`apple-app-store-notifications/`、`site/`、`infra/`）。<br>2. `releases/2.2.3/PeelPage-v2.2.3-vc10-release.aab` 构建于 Dec 24 17:35，早于 Dec 28 Android 分平台广告配置改造。<br>3. Cloud Run 为 Dec 27 旧镜像；GCP VM Edge Functions 停留在 Dec 21。 | 任何基于 GitHub 的 CI 构建都无法复现当前候选版本，且线上服务与最新构建包不匹配。 | 统一修复完成后按单次发版流水线执行：代码评审与提交 GitHub → 数据库迁移 → VM Edge Functions 部署 → Cloud Run Admin 部署 → Cloudflare Pages 站点部署 → 重打双端正式包（同步递增版本号）并真机回归。 |

### 2.3 本轮独立审计新发现的关键问题（NEW-01 ～ NEW-12）

| 编号 | 新发现问题 | 当前复核结论 | 严重等级 | 证据 | 影响 | 建议修复方案 |
| :--- | :--- | :--- | :---: | :--- | :--- | :--- |
| **NEW-01** | **生产环境 Edge Functions 开启了 `ALLOW_STORE_TEST_PURCHASES=true`** | **已确认存在** | **P0** | 生产 VM `functions` 容器实时环境变量检查显示 `ALLOW_STORE_TEST_PURCHASES: true`；同时本地 `verify-pro-receipt/apple.ts:76-82` 默认允许沙盒回退（`!== "false"`）未与 `ALLOW_STORE_TEST_PURCHASES` 联动。 | 生产环境下 Google Play 免费测试订单（`purchaseType=0`）会被直接承认为真实付费 Pro 会员与新手礼包；Apple 沙盒隔离同样存在放通风险。 | 立即将生产 `.env` 中 `ALLOW_STORE_TEST_PURCHASES` 改为 `false` 并重启 `functions` 容器（仅在独立测试环境开启）；Apple 沙盒回退在审核通过后显式收紧或做好沙盒与生产权益标记隔离。 |
| **NEW-02** | **Google Play RTDN 预落库去重导致瞬时失败永久吞单** | **已确认存在** | **P0** | `supabase/functions/google-play-rtdn/handler.ts:242-255,283-296` 在调用 `lookupPlayPurchase` **之前**先执行 `service_record_rtdn_event(messageId, ...)`；若 Play API 瞬时超时返回 503，Pub/Sub 重试相同 `messageId` 时命中 `duplicate` 并直接返回 HTTP 200 跳过业务处理。 | Play API 任意短暂抖动都会导致订阅续费、取消、退款或新手礼包通知被永久丢弃，引发大规模掉单或退款不撤权。 | 改为先查去重表只读判断是否已 `processed`，待 Play API 验单并落库成功后再记录/更新 `google_play_rtdn_events` 为 `processed`；处理失败时允许同一 `messageId` 重试。 |
| **NEW-03** | **Apple 及 Play 非 Voided 路径的新手礼包退款完全不回收已发资产** | **已确认存在** | **P0** | `apple-app-store-notifications/handler.ts:149-156`、`google-play-rtdn/handler.ts:122`、`verify-pro-receipt/index.ts:125` 在新手礼包退款/失活时均调用 `service_record_starter_pack_purchase(..., p_active: false)`；而 `supabase/bootstrap.sql:10158-10165` 该分支仅标记收据失效，**未回收 150 小鱼干、`outfit_head_beret`、扭蛋币**（回收逻辑仅写在 `service_deactivate_store_receipt`，且后者无条件 `DELETE` 贝雷帽会误删用户原本用鱼干买过的贝雷帽）。 | 用户购买 `$1.99` 新手礼包后申请退款可永久保留全部 150 小鱼干、贝雷帽与扭蛋币（甚至形成零成本套利漏洞）。 | 统一在 `service_record_starter_pack_purchase(p_active=false)` 与 `service_deactivate_store_receipt` 中复用同一回收逻辑，并仅在用户未通过常规商店购买过 `outfit_head_beret` 时才回收贝雷帽；同步更新 `edge_functions.test.mjs:1209`。 |
| **NEW-04** | **iOS 与 Android 绑定了两个完全不同的 Firebase 项目** | **已确认存在** | **P1** | `ios/PenguinJournal/PenguinJournal/Resources/GoogleService-Info.plist`：`PROJECT_ID = peelpage-penguinjournal`；`android/app/google-services.json`：`project_id = peelpage`（且 `PeelPage_iOS_IAP表.xlsx` 第 3 页明确要求使用项目 `peelpage`）。 | Firebase Analytics 与 Crashlytics 双端数据割裂在两个控制台，无法统一分析跨端留存、崩溃率与购买漏斗。 | 在 Firebase 项目 `peelpage` 下注册 iOS 应用并重新下载 `GoogleService-Info.plist` 替换当前文件。 |
| **NEW-05** | **Android 新用户前 3 次会话免广告保护切后台即失效且易引发闪屏** | **已确认存在** | **P0** | `PeelPageApplication.kt:336-350` 切后台调用 `onAppBackgrounded()`（`TopOnAdManager.kt:300-306`）立即清空 `sessionActive` 与 `currentSessionAdsSuppressed` 并紧接着调用 `preloadSplashAd()`；切回前台时**未调用 `beginSession()`**，导致冷却期内切回插屏保护立刻失效、超冷却期切回错误拉起 `SplashActivity` 造成闪屏。 | 即使将线上 `intro_ad_free_sessions` 改回 `3`，Android 新用户第 1 次切后台切回就会立刻弹出插屏或闪现开屏，完全破坏新用户保护机制。 | 切回前台 `onStart` 时先调用 `topOnAdManager.beginSession()` 再判断 `shouldShowHotStartSplash`；切后台在仍处于新用户免广告会话配额内时不提前预加载开屏。 |
| **NEW-06** | **Android `AnalyticsService.flush()` 为空实现导致管理后台完全丢失 Android 埋点** | **已确认存在** | **P1** | `android/core/platform/.../analytics/AnalyticsService.kt:287-294` 的 `flush()` 直接 `return 0`，本地缓冲事件从未上报至 Supabase `record_analytics_events`。 | 运营后台 `/analytics` 的行为事件统计仅含 iOS 数据，缺失全量 Android 端事件。 | 实现 Android `AnalyticsService.flush()` 批量调用 `record_analytics_events` RPC，并统一双端广告/内购事件名与参数 Schema（同时将 iOS 广告收入改为 GA4 标准 `AnalyticsEventAdImpression` + Double `value`）。 |
| **NEW-07** | **双端缺失不当广告举报入口** | **已确认存在** | **P0** | 全局源码检索确认双端仅有好友昵称举报（`friend_report`），在广告展示页与设置页均无“举报不当广告”入口或联系表单。 | 违反 Apple App Store Review Guidelines 2.5.18（must provide the ability to report inappropriate or age-inappropriate ads）。 | 在设置页与支持页新增“举报不当广告”入口（自动带出最近展示的广告网络、Placement ID、时间戳与客服支持码，通过邮件或新建服务端 `ad_reports` 表提交至后台）。 |
| **NEW-08** | **iOS Release 构建产物打包进了测试/示例文件，且 `TARGETED_DEVICE_FAMILY=1` 与 iPad 宣传不一致** | **已确认存在** | **P1** | 1. 实测无签名 Release `PenguinJournal.app` 包含 `Products.storekit`、`GoogleService-Info.example.plist`、`Supabase.example.plist`、`topon_ads.example.json`（因 `project.yml:36` `syncedFolder` 未排除）。<br>2. `project.yml:105,147` 设为 `TARGETED_DEVICE_FAMILY: "1"`（仅 iPhone），但 `README.md` 与 `site/peelpage/privacy`、`terms` 均宣传支持 iPadOS。 | 测试配置与示例文件随正式包分发；若宣传 iPadOS 却仅支持 iPhone 会引起元数据审核不一致（Apple 2.3）。 | 在 `project.yml` `excludes` 中排除 `*.example.*` 与 `Products.storekit`；确认是否支持 iPadOS（支持则改 `"1,2"` 并完成 iPad 布局真机验收，不支持则从官网与元数据移除 iPadOS 描述）。 |
| **NEW-09** | **Android 速记单心情带短记/活动漏触发 `quick_checkin_complete` 插屏，且 `interstitial_daily_cap=0` 语义反向** | **已确认存在** | **P1** | 1. `RootScreen.kt:257-258` 仅通过 `standaloneJarDrops.size` 增长判断速记完成，当 `PeelAppStore.kt:1536-1565` 生成含 `entryId` 的速记条目时 `standaloneJarDrops` 不增长，漏触发插屏。<br>2. `TopOnInterstitialAdManager.kt:79` 写 `if (dailyCap > 0 && ...)`，后台填 `0` 时反而取消日上限。 | 双端广告变现效率不一致；运营误将上限填 `0` 想关量时会造成无限弹插屏。 | Android 改为依据速记回调标志触发插屏；将后台 `0` 语义明确文档化或拆分为独立“不限”复选框，`0` 严格表示禁止展示。 |
| **NEW-10** | **iOS 切前台不刷新远端配置 + 监控熔断停机后写库竞态** | **已确认存在** | **P1** | 1. iOS `RootView.swift:267-279` 切前台仅刷新 Billing 与活跃态，不拉取 `app_remote_config`。<br>2. `admin/lib/monitor.ts:1832-1865,2088-2104` 在 `controlGcpVm("stop")` 之后才调用 `saveClientOpsConfig(maintenance_mode=true)` 与 `recordAuditLog`，而 Supabase 正运行在同一台被停机的 VM 上。 | iOS 在后台存活期间无法响应紧急停广告/维护通知；触发预算熔断自动停机时维护横幅与审计日志必然写入失败。 | iOS 切前台增加带 30s 冷却的远端配置刷新；`monitor.ts` 改为先写入维护模式与审计日志成功后再执行停机。 |
| **NEW-11** | **跨时区月度福利丢失与本地/服务端探险奖励、离线消费同步缺口** | **已确认存在** | **P1** | 1. 双端用本地时区传 `monthKey` 调 `claim_pro_monthly_perks`，服务端按 UTC 强校验抛 `BAD_MONTH`（东八区每月 1 日 00:00-07:59 必现），客户端降级纯本地发放并标已领，下次同步即被覆盖丢失。<br>2. 服务端 `claim_reward('adventure_return')` 固定发 30 鱼，忽略双端 `AdventureEngine` 免费 10-20 / Pro 20-30 规则。<br>3. 双端离线 `shop_purchase` / `item_purchase` 负向账本永不重放。<br>4. 成就 `ten_pages` 等按服务端 `fish_ledger` 条数校验，超每日鱼干上限的日记不计入导致服务端抛 `ACHIEVEMENT_NOT_MET` 删行。 | 亚太时区 Pro 用户月初丢失免费冻结卡；探险前后余额跳变；高活跃用户达标成就领奖被吞。 | `claim_pro_monthly_perks` 放宽接受 `UTC ±1 天` 所属月份或客户端统一使用 UTC 月份；对齐探险奖励计算口径；补齐离线消费重放或限制无网购买；调整成就服务端校验逻辑。 |
| **NEW-12** | **iOS Deep Link 白名单截断 9 个小屋路由 + iOS 冷启动主线程重 I/O + 软删无回收站** | **已确认存在** | **P2** | 1. `DeepLink.swift:14` `allowedSheets` 仅含 5 项，拦截了 `RootView.swift:704` 已实现的 9 个小屋弹窗路由。<br>2. `AppModel.swift:71-106` 在主线程同步打开 2 个 SwiftData 容器并全量扫描写 Widget 快照。<br>3. 双端软删除日记均无“最近删除/恢复”界面，Android 软删记录永不清理且立即删除心情罐记录。 | 部分深链失效；重度用户数据增长后 iOS 冷启动变慢存在 watchdog 风险；误删日记无法在应用内恢复。 | 补全 `DeepLink.swift` 允许列表并让 Android 支持 `paywall?winback=1`；将 iOS Widget 快照与临时清理移至后台任务；后续版本补齐“最近删除”回收站。 |

---

## 3. 双端功能完整对照矩阵

> 状态分类：`完全一致` / `业务一致但原生实现不同` / `功能存在差异` / `iOS 缺失` / `Android 缺失` / `实现不完整` / `尚需真机验证`。

| 序号 | 功能名称 | iOS 实现状态 | Android 实现状态 | 是否一致 | 是否依赖后台 | 当前差异 | 建议处理方式 |
| :-: | :--- | :--- | :--- | :---: | :---: | :--- | :--- |
| 1 | 首次启动引导 | 已实现（`OnboardingView.swift`） | 已实现（`OnboardingOverlay.kt`） | 完全一致 | 否（埋点可选） | 无核心功能差异 | 保持一致，真机走查首启流程 |
| 2 | 首页 | 已实现（`JournalHomeView.swift`） | 已实现（`JournalHomeScreen.kt`） | 完全一致 | 部分（公告/模板/额度规则） | Android 首页云备份引导文案与实际能力冲突 | 修正 Android 云同步引导文案 |
| 3 | 写手账 | 已实现（`EditorScreen.swift`） | 已实现（`EditorScreen.kt`） | 完全一致 | 部分（写作领奖 RPC） | 无核心差异 | 保持一致 |
| 4 | 富文本编辑 | UIKit `UITextView` + `NSAttributedString` | Compose `AnnotatedString` + `EditorRichTextHelper.kt` | 业务一致但原生实现不同 | 否 | 底层排版与存储格式按平台原生实现 | 保持现状，真机抽查长文粘贴/粗斜体 |
| 5 | 字体 | 随包字体 + 系统字体（`FontPolicy`） | 随包字体 + 系统字体（`FontPolicy`） | 业务一致但原生实现不同 | 否 | 原生字体回退细节略有不同 | 保持现状 |
| 6 | 字号 | 12–32pt / 文本框 10–48pt | 对齐 | 完全一致 | 否 | 无 | 保持现状 |
| 7 | 多张照片 | `PhotosPicker` + `PhotoPolicy`（免费 3 / Pro 无限） | 系统照片选择器 + `PhotoPolicy`（免费 3 / Pro 无限） | 完全一致 | 否 | Android 照片未纳入 Pro 加密备份 | 纳入 Android 完整备份方案 |
| 8 | 自定义 PNG 贴纸 | Pro 专属（`EditorCustomStickerStore.swift`） | Pro 专属（`EditorSheets.kt:883-944`） | 完全一致 | 否 | iOS CloudKit 与 Android 备份均未同步自定义贴纸文件 | 注明仅本机存储或纳入导出包 |
| 9 | 自由文本框 | 4 底衬/字体/字号/颜色/对齐/粗斜体 | 对齐 | 完全一致 | 否 | 无 | 保持现状 |
| 10 | 拼贴画布 | 长条画布、剥离贴纸、层级、撤销重做、组合 | Compose 手势画布对齐 | 业务一致但原生实现不同 | 否 | 原生手势实现不同 | 真机核验大画布流畅度 |
| 11 | 信纸 | 基础点阵 + 10 款插画信纸（`PaperPolicy`） | 对齐 | 完全一致 | 否 | 无 | 保持现状 |
| 12 | 模板 | 本地预置 + 云端 `templates` 同步 | 本地预置 + 云端 `templates` 同步 | 完全一致 | 是 | 无 | 保持现状 |
| 13 | 标签 | 增删、历史建议、筛选 | 对齐 | 完全一致 | 否 | 无 | 保持现状 |
| 14 | 搜索 | 标题+正文+文本框全文检索与组合筛选 | 对齐 | 完全一致 | 否 | 无 | 保持现状 |
| 15 | 文件夹（手账本） | 封面色/徽章/统计/筛选 | 对齐 | 完全一致 | 否 | Android 文件夹未纳入备份 | 纳入 Android 完整备份 |
| 16 | 草稿 | 自动保存防抖与当日草稿复用 | 对齐 | 完全一致 | 否 | 无 | 保持现状 |
| 17 | 删除和恢复 | 软删 + 30 天自动清理，**无回收站 UI** | 软删即删心情罐，**无回收站 UI 且无 30 天清理** | 实现不完整 | 否 | 双端均无用户恢复入口；Android 软删永不回收存储空间 | P2 补齐双端“最近删除”回收站与清理任务 |
| 18 | 心情记录 | 12 种心情贴纸，首页 7 日条与日历同步 | 对齐 | 完全一致 | 否 | 无 | 保持现状 |
| 19 | 快速打卡 | 10 秒多选心情投罐，共享每日额度 | 对齐 | 功能存在差异 | 是（`claim_journal_reward`） | Android 单心情带短记/活动时不增长 `standaloneJarDrops`，漏触发 `quick_checkin_complete` 插屏 | 修复 Android 速记完成判定标志 |
| 20 | 心情罐 | SpriteKit + CoreMotion 物理罐，月满 +50 | JBox2D + 加速度计物理罐，月满 +50 | 业务一致但原生实现不同 | 是（`claim_reward`） | 受 P0-04 跨用户幂等冲突影响（双端同名键 `reward:mood_jar:YYYY-MM`） | 修复 P0-04 幂等隔离 |
| 21 | 日历 | 三视角月历 + 年度热力图 | 对齐 | 完全一致 | 否 | 无 | 保持现状 |
| 22 | 阅读模式 | 沉浸翻页浏览，关闭触插屏 | 对齐 | 完全一致 | 否 | 无 | 保持现状 |
| 23 | 长图导出 | `ImageRenderer`/CoreGraphics 渲染 | Android `Canvas`/`Bitmap` + `MediaStore` | 业务一致但原生实现不同 | 否 | 原生渲染管线不同 | 真机核验长文/多图 OOM 边界 |
| 24 | PDF 导出 | `UIGraphicsPDFRenderer` | `android.graphics.pdf.PdfDocument` | 业务一致但原生实现不同 | 否 | 原生 PDF 生成器不同 | 真机核验多页排版与中/日/韩字形 |
| 25 | 分享 | 分享卡片与系统分享面板 | 分享卡片与 `Intent.ACTION_SEND` | 完全一致 | 否 | 无 | 保持现状 |
| 26 | 统计报告 | 月报/年报，关闭触插屏 | 对齐 | 完全一致 | 否 | 无 | 保持现状 |
| 27 | 连续写作 | 自然日连胜计算，7 天 +100 | 对齐 | 完全一致 | 是 | iOS 孤立 `streak_bonus` 兜底有跨用户冲突，Android 孤立行不重放 | 统一服务端与客户端连胜补发路径 |
| 28 | 连胜冻结卡 | 购买/Pro 月送，断签保护，max 2 | 对齐 | 完全一致 | 是 | 东八区月初 00:00-07:59 领 Pro 月送冻结卡因 UTC 校验失败丢卡 | 修复 `claim_pro_monthly_perks` 时区兼容 |
| 29 | 企鹅养成 | 19 骨骼 FK + 弹簧围巾 | 对齐 | 完全一致 | 是（`penguin_state`） | 后台 `/users` 无法查看企鹅数据 | 后台 `/users` 增补企鹅养成状态展示 |
| 30 | 饥饿度 | 4 阶饱腹度与元气加成（`85+`） | 对齐 | 完全一致 | 是（元气加成受 P0-04 影响） | 元气加成幂等键无 UID 致跨用户冲突 | 修复 P0-04 |
| 31 | 亲密度 | 写手账/喂食/抚摸累积 XP | 对齐 | 完全一致 | 是 | 无 | 保持现状 |
| 32 | 企鹅升级 | Lv.1–20 升级弹窗（普通 15 / 双倍 30） | 对齐 | 实现不完整 | 是 | **受 P0-05 影响双端服务端 100% 拒绝并扣回鱼干**；Android 已领等级未按 `userId` 隔离 | 落地专用服务端升级礼 RPC 与回滚保护，Android 键按 `userId` 隔离 |
| 33 | 企鹅装扮 | 5 槽位换装与试穿 | 对齐 | 完全一致 | 是 | 后台无法增减单件装扮 | 后台增补道具/装扮调账 |
| 34 | 小屋家具 | 分层冰屋装饰与昼夜窗景 | 对齐 | 完全一致 | 是 | 同上 | 同上 |
| 35 | 探险 | 8 地标、Pro 耗时减半 | 对齐 | 功能存在差异 | 是 | 客户端奖励 10–20/Pro 20–30 与服务端固定 30 不一致；Android 幂等键有同秒同地标碰撞 | 统一探险奖励算法与含 UID 幂等键 |
| 36 | 明信片 | Pro 双倍明信片，可贴入画布 | 对齐 | 完全一致 | 否 | 无 | 保持现状 |
| 37 | 商店 | 6 分类、双价、限时折扣、差额补给 | 对齐 | 完全一致 | 是 | 双端离线消费（`shop_purchase`/`item_purchase`）永不重放；差额补给 iOS 键受 P0-04 影响 | 修复 P0-04；补齐离线消费处理 |
| 38 | 贴纸包 | 15 套共享包 + 云端 R2 下发 + 试贴 | 对齐 | 完全一致 | 是 | `seed-items-progress.json` 中 `pro_monthly_gift_item` 可见性与 DB 不一致 | 对齐种子文件 `is_available = false` |
| 39 | 扭蛋 | 16 奖池、总权 272、9 次连重保底、60/45 鱼 | 对齐 | 实现不完整 | 是 | **双端缺失概率公示（P0-09）**；客户端离线抽遗漏服务端联动附属物品/贴纸包 | 补齐双端概率公示；对齐离线附属物品规则或要求联网抽奖 |
| 40 | 季节活动 | 14 天双轨活动与领奖 | 对齐 | 实现不完整 | 是 | **双端同键 `event:<id>:<track>:<tier>` 致 P0-04 全服冲突**；Android 离线分支误走 `claim_reward` 被拒 | 修复 `claim_event_tier` 幂等命名空间与 Android 离线路径 |
| 41 | 每日任务 | 5 任务池同步与领奖，关闭触插屏 | 对齐 | 实现不完整 | 是 | **双端键无 UID 致 P0-04 全服每日仅首人可领** | 修复 P0-04 |
| 42 | 成就系统 | 里程碑同步与领奖 | 对齐 | 实现不完整 | 是 | **双端键无 UID 致 P0-04 全服仅首人可领**；超日上限日记不计入服务端校验致误拒 `ACHIEVEMENT_NOT_MET` | 修复 P0-04 并完善成就达标计数口径 |
| 43 | 好友系统 | `PG-` 短码互加与串门（零日记暴露） | 对齐 | 完全一致 | 是 | 无 | 保持现状 |
| 44 | 好友赠礼 | 每日问候（+5 鱼，3 次/日）+ 赠贴纸包 | 对齐 | 功能存在差异 | 是 | Android 问候键使用本地时区，iOS 与服务端用 UTC | Android 改用 UTC 日期键 |
| 45 | 好友屏蔽 | 拉黑/移除双向隔离 | 对齐 | 完全一致 | 是 | 无 | 保持现状 |
| 46 | 好友举报 | 已接入 `friend_report` RPC | 已接入 `friend_report` RPC | 实现不完整 | 是 | 后台 `admin/` 无任何审阅与处理入口 | 后台新增 `/reports` 处置页 |
| 47 | 公告及邮件 | 小屋信箱与附件领奖 | 对齐 | 功能存在差异 | 是 | Android `PeelAppStore.kt:3497` 硬编码 `APP_VERSION_NUMBER = "2.2.3"` 用于过滤最低版本 | Android 改为动态读取 `BuildConfig.VERSION_NAME` |
| 48 | 个人设置 | `ShelfView.swift`（`poyocraft.com`） | `SettingsSheet.kt`（`bitraode.com`） | 功能存在差异 | 部分 | 域名主体分裂、备份与 AI 实况不同、均缺退出登录/切换账号与举报广告入口 | 统一 `poyocraft.com`、补齐举报广告入口、修正备份/AI 能力与文案 |
| 49 | 深色模式 | Asset Catalog 自适应语义色（随系统） | `shared/colors.json` 双套色值（随系统） | 完全一致（尚需真机验证） | 否 | 均随系统无端内手动切换，需真机巡检插画与文字对比度 | 真机覆盖明暗双模式截图验收 |
| 50 | 多语言 | 7 语种动态切换 | 7 语种动态切换 | 功能存在差异 | 部分（维护文案） | Android 企鹅小记 `de`/`fr`/`es` 回退英文；后台维护模式仅支持 `en`/`zh` | 补齐 7 语种企鹅回应与维护文案 |
| 51 | PIN 锁 | 4–6 位 PIN，修改/关闭需先验证 | 对齐 | 完全一致 | 否 | 无 | 保持现状 |
| 52 | 生物识别 | `LocalAuthentication` Face ID / Touch ID | `BiometricPrompt` 指纹/面容 | 业务一致但原生实现不同 | 否 | 依赖 PIN，原生接口不同 | 真机核验生物识别回退 PIN |
| 53 | 后台隐私遮罩 | `.ultraThinMaterial` 毛玻璃遮罩 | 遮罩 + 锁开启时附加 `FLAG_SECURE` | 业务一致但原生实现不同 | 否 | Android 额外禁截屏 | 保持现状 |
| 54 | 通知提醒 | `UNUserNotificationCenter` 每日提醒与探险通知 | `AlarmManager`/`WorkManager` + Android 13 权限 | 业务一致但原生实现不同 | 否 | 原生调度机制不同 | 真机核验通知权限与静默时段 |
| 55 | Widget | WidgetKit 3 款小组件（支持锁屏脱敏） | Glance 3 款小组件 | 业务一致但原生实现不同（尚需真机验证） | 否 | 原生框架不同，需真机确认刷新与隐私锁脱敏 | 真机验收 3 款小组件 |
| 56 | Deep Link | 支持 `paywall?winback=1`，但截断 9 个小屋路由 | 支持 9 个小屋路由，不支持 `winback` 参数 | 功能存在差异 | 否 | 路由白名单双端不对称 | 对齐两端全部有效路由并更新 `DeepLinkParserTest` |
| 57 | 会员购买与恢复 | StoreKit 2 + `verify-pro-receipt` | Play Billing 8 + `verify-pro-receipt` + RTDN | 功能存在差异 | 是 | iOS 线上缺 ASSN V2 与凭据、主年卡硬编码试用；Android 挽留无资格强标 `-33%`；均受 P0-06 影响 | 修复 P0-02/P0-06/P0-08 与 RTDN 吞单 |
| 58 | 账号绑定与注销 | Sign in with Apple + `delete-account` | Google Sign-In + `delete-account` | 功能存在差异 | 是 | 线上 Apple 未启用且删号无 Token 撤销；双端绑号均切换 UID 丢资产；跨平台不可互通 | 修复 P0-01 与 P0-06 |
| 59 | 隐私设置与备份 | 真 iCloud 私有同步、UMP、ATT、统计开关 | 伪云备份（本机无照片）、UMP、统计开关（`flush` 空实现） | 功能存在差异 | 部分 | 备份实质完全不同；Android 统计未上报后台；iOS 缺 UMP/TopOn 真链接 | 修复 P0-03、P0-07、NEW-06 |
| 60 | AI 企鹅小记 | 真 Apple Foundation Models（iOS 26+） | 仅检 AICore 包名，实际 2 句固定模板 | 功能存在差异 | 否 | Android 无 AI 推理且 3 语回退英文，文案称“端侧 AI” | 对齐真实能力或修正文案与 7 语种 |
| 61 | 语音听写 | 强制 `requiresOnDeviceRecognition = true` | API < 31 或无离线包回退云端 `SpeechRecognizer` | 功能存在差异 | 否 | Android 回退云端却显示“正在本地识别…” | 明确离线校验/云端弹窗告知并更新隐私政策 |
| 62 | 设备形态（iPad） | `TARGETED_DEVICE_FAMILY = 1`（仅 iPhone） | 手机/平板自适应布局 | 功能存在差异 | 否 | iOS 代码有 iPad 适配且文档宣称 iPadOS，但工程仅开启 iPhone | 明确决策改 `"1,2"` 或移除 iPadOS 宣传 |

---

## 4. 广告场景对照矩阵

| 场景 | 触发条件 | 广告类型 | iOS 状态 | Android 状态 | 频率限制 | Pro 豁免 | 新用户保护 | 后台控制 | 异常处理 | 上架风险 |
| :--- | :--- | :---: | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **冷启动开屏** | 应用首次冷启动 | 开屏（Splash） | 代码在 `RootView.task` 等待 `refreshRemote()` 后异步触发（未跳过深链）；当前无 SDK 链接与 `topon_ads.json` 静默跳过 | `SplashActivity` 独立承接，深链启动自动跳过；已接入 TopOn SDK 与 `topon_ads.json` | 每次冷启动最多 1 次；超时 8000ms | 完全免展示 | 默认前 3 会话免展示；**但线上 `intro_ad_free_sessions=0`** | `ads_enabled` + `splash_ads_enabled`（线上无分平台节点） | 加载超时自动放行，不卡死启动 | **P0**：线上新用户保护为 0；iOS 在主界面已呈现后弹窗易违背 Google/Apple 非预期遮挡体验且深链未跳过；iOS 广告未真链接 |
| **热启动开屏** | 应用从后台切回前台 | 开屏（Splash） | `scenePhase == .active` 触发，需满足后台停留与距上次开屏均 >= 冷却秒数；广告未链路 | `ProcessLifecycleOwner.onStart` 拉起 `SplashActivity` | 线上与配置均为 60s（Android 代码兜底默认 300s，iOS 60s）；看门狗 iOS 90s / Android 180s | 完全免展示 | **Android 缺陷**：切后台立即清零标记且切回未调 `beginSession()`，致第 1 会话提前预加载、2–3 会话闪屏 | `hot_start_splash_cooldown_seconds` + 开关 | 未就绪直接跳过；锁屏应用锁激活时拦截；**无应用锁时锁屏/相册/外部浏览器返回超时仍可能触发** | **P0**：Android 新用户保护逻辑失效；外部跳转/锁屏返回触发开屏易引发投诉 |
| **插屏 1：快速心情打卡完成** | 关闭速记弹窗且已完成打卡 | 插屏（Interstitial） | `RootView.swift:419-424`（`pendingCheckInFeedback != nil`） | `RootScreen.kt:257-258`（**漏触发缺陷**：仅看 `standaloneJarDrops.size` 增长，单心情带短记/活动时不触发） | 5 个插屏共用冷却（线上 60s；代码默认 iOS 60s / Android 180s）与每日上限（线上 12；Android 设 `0` 反向变无上限） | 完全免展示 | 受前 N 会话保护；**线上为 0 且 Android 切后台返回即失效** | `ads_enabled` + `interstitial_ads_enabled` + 冷却 + 上限（不支持单场景开关） | 未填充/展示中（防叠加）静默跳过；iOS 无限退避重试，Android 失败 3 次停试 | **P1**：Android 漏触发 + 上限 0 语义反向 + 新用户保护失效 |
| **插屏 2：关闭报告** | 关闭月报/年报弹窗 | 插屏（Interstitial） | `CalendarScreen.swift:136` | `RootScreen.kt:254-267`（`report_close`） | 同上共享频控与日上限 | 完全免展示 | 同上 | 同上 | 未填充静默跳过，不阻塞 UI | 受新用户保护与 iOS 未链接影响 |
| **插屏 3：关闭阅读模式** | 退出沉浸阅读态 | 插屏（Interstitial） | `JournalHomeView.swift:294` | `RootScreen.kt:254-267`（`reading_mode_close`） | 同上共享频控与日上限 | 完全免展示 | 同上 | 同上 | 同上 | 同上 |
| **插屏 4：关闭任务页面** | 关闭任务与成就面板 | 插屏（Interstitial） | `JournalHomeView.swift:289`、`ShopViews.swift:173` | `RootScreen.kt:254-267`（`quests_close`） | 同上共享频控与日上限 | 完全免展示 | 同上 | 同上 | 同上 | 同上 |
| **插屏 5：关闭心情罐** | 关闭物理心情罐 | 插屏（Interstitial） | `CalendarScreen.swift:122`、`PenguinRoomView.swift:344` | `RootScreen.kt:254-267`（`mood_jar_close`） | 同上共享频控与日上限 | 完全免展示 | 同上 | 同上 | 同上 | 同上 |
| **写作页关闭（禁止插屏项）** | 保存或退出写手账页面 | **无广告** | 确认无插屏（`EditorScreen.swift:2352-2465`、`RootView.swift:204-210`） | 确认无插屏（`EditorScreen.kt:770-820`、`RootScreen.kt:703-710`） | 不适用 | 不适用 | 不适用 | 不适用 | 不适用 | **合规通过** |
| **激励 1：每日免费加餐** | 小屋喂食抽屉点击免费爱心加餐（+12 饱腹，+8 XP / Pro +12 XP） | 激励视频（Rewarded） | `PenguinInteractionViews.swift:1985-2090`；无 SDK 时 Release 隐藏非 Pro 入口 | `PenguinRoomScreen.kt:458-476`；与其余两激励共用同一 Placement ID | 每日 1 次（本地自然日）；仅奖励确认后扣次 | 免广告直领；SDK 缺失或后台关广告仍保留入口 | 不受全屏保护限制（用户主动点） | `ads_enabled` + `rewarded_ads_enabled`（Android 开关变化未通知 UI 刷新） | 未填充/中断/提前关不发奖、不扣次；**双端播放均缺回调丢失超时续接**（SDK 丢回调会永久锁按钮） | **P1**：SDK 丢回调卡死按钮风险；Android 三激励位共用 ID 难分位核算 |
| **激励 2：小鱼干不足补给** | 余额不足补给面板领取 +15 小鱼干 | 激励视频（Rewarded） | `PenguinInteractionViews.swift:2224-2305`、`PenguinStore.swift:395-402` | `FishShortfallReplenishSheet.kt:125-210`、`PeelAppStore.kt:2844-2850`（不可用时保留禁用按钮） | 每日 1 次，每次 15 小鱼干 | 免广告直领；后台关广告仍保入口 | 用户主动触发 | 同上 | 未填充/中断不扣次；**iOS 键 `reward:ad_fish_topup:<day>:<day>_slot_1` 触发 P0-04 全服每日仅首人可领** | **P0**：iOS 免费用户看完广告 99%+ 触发 P0-04 丢奖励 |
| **激励 3：企鹅升级礼双倍领取** | 企鹅升级弹窗点击双倍领取（+30 替代 +15 小鱼干） | 激励视频（Rewarded） | `PenguinInteractionViews.swift:2415-2550`、`PenguinStore.swift:404-419` | `CottageFeedAndProfileViews.kt:1203-1340`、`PeelAppStore.kt:1265-1292` | 每等级仅 1 次（无每日上限） | 免广告直领；后台关广告仍保入口 | 用户主动触发 | 同上 | 未填充/中断不发奖；**双端同步均 100% 触发 P0-05 `INTERNAL_REWARD_REASON` 被删账本扣鱼干且已领不回滚** | **P0**：全服双端用户看完广告 100% 白看且永久丢失升级礼 |
| **广告合规附加项（举报/埋点/Preload）** | 不当广告举报、收益上传、Pro 预加载 | 全格式 | 无举报功能；GA4 未用标准 `ad_impression` + Double 金额；Pro 用户仍预加载激励广告 | 无举报功能；GA4 使用标准 `ad_impression`；`AnalyticsService.flush()` 空实现未传 Supabase | — | Pro 仅 Android 跳过全部预加载 | — | — | — | **P0**：缺 iOS 不当广告举报违反 Apple 2.5.18；双端广告埋点与收益口径割裂 |


---

## 5. 支付与会员完整性报告

### 5.1 六个内购商品全景核查表

> 经核对项目根目录两份建档表 [`PeelPage_IAP表.xlsx`](file:///Volumes/T5/Migrated/Desktop-AI_Projects/PeelPage/PeelPage_IAP表.xlsx)（Google Play）与 [`PeelPage_iOS_IAP表.xlsx`](file:///Volumes/T5/Migrated/Desktop-AI_Projects/PeelPage/PeelPage_iOS_IAP表.xlsx)（App Store Connect）：6 个 Product ID、参考美元价、订阅周期、商品类型与代码白名单一致；需注意 `PeelPage_iOS_IAP表.xlsx` 第 2 页备注称“客户端已校验 `isEligibleForIntroOffer`”，但源码核查确认 iOS 仅对挽留年卡校验、**未对主年卡校验**；且第 3 页待填外部配置清单全部空白（含 Apple Team ID、Server API `.p8`、SIWA Key、AdMob、TopOn、Adjust）。

| 维度 | `peelpage.pro.annual`（年会员） | `peelpage.pro.annual.winback`（首年优惠年会员） | `peelpage.pro.monthly`（月会员） | `peelpage.pro.weekly`（周会员） | `peelpage.pro.lifetime`（永久会员） | `peelpage.pack.starter`（新手暖心礼盒） |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **商品 ID** | `peelpage.pro.annual` | `peelpage.pro.annual.winback` | `peelpage.pro.monthly` | `peelpage.pro.weekly` | `peelpage.pro.lifetime` | `peelpage.pack.starter` |
| **商店配置（本地与建档表）** | iOS `Products.storekit`: P1Y + P1W 免费试用（PROGROUP L1）；Android: SUBS 年订 Base Plan + 7 天试用 Offer；**两商店后台需人工确认已建档** | iOS `Products.storekit`: P1Y `$29.99` + 首年 `$19.99` PayUpFront Intro Offer（PROGROUP L1）；Android: SUBS 年订 `$29.99` + 首年 `$19.99` Offer | iOS `Products.storekit`: P1M 无试用（PROGROUP L2）；Android: SUBS 月订 Base Plan | iOS `Products.storekit`: P1W 无试用（PROGROUP L3）；Android: SUBS 周订 Base Plan；默认隐藏于主付费墙 | iOS `Products.storekit`: Non-Consumable；Android: INAPP 非消耗品，限购 1 次 | iOS `Products.storekit`: Non-Consumable；Android: INAPP 非消耗品（不 Consume），限购 1 次 |
| **参考价格 / 本地币种** | `$29.99/年`；拉取到商店报价时显示本地货币，未拉取时回退硬编码 `$29.99` | 首年 `$19.99`，次年 `$29.99/年`；未拉取报价时回退硬编码 `$19.99`/`$29.99` | `$6.99/月`；未拉取时回退硬编码 `$6.99` | `$3.99/周`；未拉取时回退硬编码 `$3.99` | `$99.99` 一次性；未拉取时回退硬编码 `$99.99` | `$1.99` 一次性；未拉取时回退硬编码 `$1.99` |
| **试用 / 优惠资格校验** | **iOS 缺陷**：`PaywallView.swift:535,865-895,923-936` 未查 `isEligibleForIntroOffer`，老用户仍见 7 天免费试用；Android 已查 Play 真实报价（加载中默认 7 天） | iOS 检查 `isEligibleForIntroOffer`；**Android 缺陷**：`PaywallSheet.kt:345-363,1043-1077` 不查真实优惠价，`?: 33` 强行展示 `-33%` 并按原价 `$29.99` 下单 | 无试用 | 无试用 | 无试用 | 无试用；**缺扭蛋概率公示（P0-09）** |
| **实际下单参数** | iOS `appAccountToken = UUID(currentUserId)`；Android `obfuscatedAccountId = currentUserId`（换档 `WITH_TIME_PRORATION`） | 同左；Android 按最低首期价格自动匹配 Offer | 同左 | 同左 | 同左 | 同左 |
| **服务端验单** | `verify-pro-receipt`：Google Play 生产已配 Service Account 并自动 Acknowledge + `linkedPurchaseToken` 失活旧单（**但生产误开 `ALLOW_STORE_TEST_PURCHASES=true`**）；Apple 生产缺全部 API 凭据且未部署新版 `apple.ts` | 同左 | 同左 | 同左 | 同左（`expires_at = null`） | `verify-pro-receipt` 调用 `service_record_starter_pack_purchase`；Apple 生产未部署凭据 |
| **权益发放** | `service_record_store_purchase` 写 `verified_store_purchases` 并更新 `user_profiles(is_pro=true, pro_source='subscription')` | 同左 | 同左 | 同左 | `pro_source='lifetime', pro_expires_at=null`，最高优先级，不受订阅过期覆盖（同时保护 `admin_grant`） | 幂等键 `starter_pack:<uid>` 一次性发 150 小鱼干 + `outfit_head_beret` + 1 枚 `item_gacha_voucher` |
| **恢复购买** | 双端校验订单归属 UID 匹配后重验；**游客购后绑号或注销重注册均触发 `ACCOUNT_CONFLICT` / `RECEIPT_MISMATCH` 失败**；Android 前台恢复仅补 Pro | 同左 | 同左 | 同左 | 同左；**游客买断后绑号或删号重开将永久无法恢复且无法复购** | 同左；Android `MainActivity.kt:89-95` `ON_RESUME` 恢复周期遗漏 `restoreStarterPackIfOwned()` |
| **退款撤销** | Play RTDN（**存在预落库去重瞬时 503 永久吞单缺陷**）；Apple ASSN V2 **生产未部署（404）** 且本地缺宽限期与 `x5c` 验签 | 同左 | 同左 | 同左 | 撤销后 `active=false`，重算有效收据（若另有有效订阅则回退保留订阅） | **高危漏回收**：仅 Play `voidedPurchaseNotification` 走 `service_deactivate_store_receipt` 回收资产（且无条件删贝雷帽）；Apple `REFUND`/`REVOKE` 与 Play `oneTimeProductNotification` 错调 `service_record_starter_pack_purchase(false)` **完全不回收** |
| **跨设备恢复（同平台）** | 仅购买前已绑定 Apple ID / Google 账号时可用；未绑定游客换机因 UID 变化触发冲突 | 同左 | 同左 | 同左 | 同左 | 同左 |
| **跨平台权益（iOS ↔ Android）** | **不可互通**：iOS 仅支持 Apple 登录，Android 仅支持 Google 登录，两者无法登录同一 Supabase UID | 同左 | 同左 | 同左 | 同左 | 同左 |
| **收入统计（Firebase / Adjust）** | **严重虚高**：双端 7 天试用均虚报 `$29.99`；iOS Firebase 单笔双报 `purchase`；双端 Adjust 订阅双报；Android 重装恢复重复上报；双端无退款冲减 | **严重虚高**：iOS 错报原价 `$29.99`（未取 `transaction.price`）且 Firebase/Adjust 双报；Android 报价加载后报 `$19.99` 但 Adjust 双报且重装重报 | iOS Firebase 双报 + 双端 Adjust 双报 + Android 重装重报 + 无退款冲减 | 同左 | iOS Firebase 双报 + Android 重装重报 + 无退款冲减 | iOS Firebase 双报 + Android 重装重报 + 无退款冲减 |

### 5.2 游客购买绑定账号及跨设备/跨平台 15 条路径核查摘要

| 路径 | 实际结果 | 关键代码定位 |
| :--- | :--- | :--- |
| 1. 游客买会员后绑 Apple ID | UID 从匿名 A 变为新 B；UID A 的票据验单被拒，`pullProfile` 与 `Billing.refresh` 清除本地 Pro，会员丢失 | `CommerceService.swift:1072-1135,1339-1344`、`Billing.swift:120-122,179`、`verify-pro-receipt/store.ts:44-49` |
| 2. 游客买会员后绑 Google 账号 | UID 从 A 变为新 B；立即调 `revokeLocalStoreProEntitlement()` 并清本地商业化库；`RootScreen` 丢弃 `ACCOUNT_CONFLICT` 仍提示绑定成功 | `PeelAppStore.kt:2989-3011`、`PeelRemoteSyncCoordinator.kt:28-49`、`RootScreen.kt:768-790` |
| 3. 游客买永久会员后绑账号 | UID 变化触发 `RECEIPT_MISMATCH`，永久会员失效且同商店账号无法复购 | `Billing.swift:120-129`、`BillingClientWrapper.kt:81`、`20261222010000:54-84` |
| 4. 游客买新手礼包后绑账号 | 150 小鱼干、贝雷帽、扭蛋币全部遗留在匿名 UID A；新 UID B 无法恢复且不可复购 | `CommerceService.swift:1108-1110,1685-1730`、`PeelRemoteSyncCoordinator.kt:28-49` |
| 5. 游客积累小鱼干后绑账号 | 已同步至云端的小鱼干、已购物品与企鹅状态全部丢失；Android 连离线未同步鱼干也一并清空 | `CommerceService.swift:1108-1110`、`PeelRemoteSyncCoordinator.kt:28-49` |
| 6. 已绑账号重装 | 重登原 Apple/Google 账号后可恢复云端会员与商店资产；Android 本地日记永久丢失，iOS 依赖 iCloud | `SupabaseSessionStore.kt:371-386`、`AndroidManifest.xml:18`、`data_extraction_rules.xml:3-15` |
| 7. 未绑账号重装 | Android 随卸载销毁加密会话，新匿名 UID 无法恢复资产与会员；iOS 若 Keychain 被清同样触发 `appAccountToken` 冲突 | `SupabaseSessionStore.kt:34-90`、`Billing.swift:120-122`、`BillingClientWrapper.kt:81` |
| 8. 同一用户换手机（同系统） | 已绑账号可恢复云端资产与 Pro；未绑账号因新 UID 冲突失败；Android 换机 100% 丢失手账与照片 | `PrivateCloudBackupManager.kt:152-159`、`AppModel.swift:442-466` |
| 9. 同设备切换不同账号 | 双端均无登出/切换账号 UI；本机手账库无 `user_id` 隔离，换号后仍展示前序用户本地日记 | `ShelfView.swift:253`、`SettingsSheet.kt:440-480`、`JournalDatabase.kt:24-156` |
| 10. 同商店账号对应多应用账号 | 1-to-1 订单归属拦截生效，不会将 A 的订单错误授予 B；但误伤“先游客买后绑号”和“删号重开”用户 | `verify-pro-receipt/store.ts:44-49,67,89`、`20261222010000:71-84` |
| 11. 账号注销后重新注册 | `service_prepare_account_deletion` 将 `verified_store_purchases.user_id` 置空但保留 `receipt_key` 行，重注册后 `NULL IS DISTINCT FROM new_uid` 永久触发 `RECEIPT_MISMATCH` | `20261222010000:19-45,71-84`、`delete-account/handler.ts` |
| 12. iOS 购买后登录 Android | 无法关联同一业务账号（iOS 无 Google 登录、Android 无 Apple 登录），Pro 与资产无法跨系统使用 | `ShelfView.swift:253`、`SettingsSheet.kt:440`、`GoogleAccountSignInManager.kt` |
| 13. Android 购买后登录 iOS | 同路径 12，无法互通 | 同上 |
| 14. 购买后断网/杀进程/重开 | 双端未验单前不 `finish`/`acknowledge`；冷重启时 iOS `Transaction.updates`+`refresh`、Android `onBillingSetupFinished` 可补验 | `Billing.swift:69-106,220-226`、`BillingClientWrapper.kt:361-362`、`BillingStateMachine.kt:322-342` |
| 15. 验单暂时失败后自动重试 | iOS 网络恢复仅 `flushRewards()` 不调 `Billing.refresh`；Android `ON_RESUME` 仅恢复 Pro 遗漏新手礼包 | `CommerceService.swift:247-262`、`MainActivity.kt:89-95`、`BillingClientWrapper.kt:482-510` |

### 5.3 会员权益与经济系统 10 层一致性与 22 种操作幂等审计摘要

- **核心经济数值十层核对**：普通日上限 60 / Pro 75 / Pro 倍率 1.25 / 首篇 30 / 快打卡 10 / 额外 10 / 注册 50 / 7 天连胜 100 / 扭蛋 60 & 45 / 商品约 75 折（`round(reg*0.75)`）在 iOS、Android、PenguinCore、生产 `app_remote_config`、`migrations/bootstrap.sql`、`admin` 默认值、14 份 `shared/copy/*.tsv` 中**已对齐**。
- **仍存在的跨层失配**：
  1. `supabase/bootstrap.sql:8528` 及生产 `economy_rules` 描述文字仍写 `Pro cap 90`。
  2. `supabase/tests/regression_suite.sql:1673-1681` 仍断言旧 1.5x/90 规则（115/145/190）。
  3. `shared/tests/domain-golden.json` 中 `item_streak_freeze` 仍为旧 `proPriceFish: 35`（实际 `38`），探险向量与服务端固定 30 鱼失配。
  4. `shared/seed/seed-items-progress.json:229` 中 `pro_monthly_gift_item` 为 `is_available: true`（数据库与业务要求 `false`）。
  5. `supabase/seed.sql:1-35` 先插旧 5 折再靠尾部 `UPDATE` 拉回，且 9 套新贴纸包缺 `INSERT`。
  6. Paywall 折扣百分比存在 3 种不同舍入方式（Swift `Int` 截断、Swift `.rounded()`、Kotlin `round` 银行家舍入）。
  7. 服务端全量 UTC vs 客户端本地时区，导致东八区月初 00:00–07:59 领取 Pro 月度冻结卡因 `BAD_MONTH` 丢失；双端离线消费永不重放；超日上限日记不计入服务端成就校验导致 `ACHIEVEMENT_NOT_MET` 删行。
- **22 种操作幂等审计结果**：
  - **9 类确定性全服跨用户碰撞**：每日任务、成就、心情罐、企鹅升级礼、企鹅双倍升级礼、iOS 广告补给、元气写作加成、回归奖励、季节活动奖励，另含 iOS 孤立连胜兜底路径。
  - **1 类中危碰撞**：Android 探险奖励（同秒同地标碰撞）。
  - **协议层缺 UID（目前依赖客户端随机 UUID 规避）**：首篇/额外写作、快速心情打卡、好友问候、扭蛋抽取、贴纸包/道具购买与消耗、贴纸赠送。
  - **已服务端含 `user_id` 隔离（安全）**：注册奖励、常规 7 天连胜、公告附件、扭蛋退款、新手礼包、连胜冻结卡使用。

---

## 6. 统一管理后台覆盖表

### 6.1 按落地状态分类总览

| 归类 | 包含功能 |
| :--- | :--- |
| **1. 已统一管理且实际生效** | 商品目录 (`/items`)、贴纸包与 R2 素材 (`/packs`)、经济数值基础参数 (`/economy`，不含企鹅升级礼)、每日任务与成就目录 (`/quests`)、季节活动 (`/events`)、公告/企鹅来信与附件 (`/announcements`，Android `min_app_version` 依赖硬编码版本常量)、精选模板 (`/templates`)、Paywall 周/永久展示开关与挽留冷却 (`/ops`)、维护模式与分平台最低版本强更（`/ops`，iOS 强更跳转 404 且切前台不刷新）、用户精确搜索/小鱼干调账/赠送贴纸包/赠送限时 Pro/云端账号注销 (`/users`)、操作审计日志 (`/audit`)、基础服务监控与预算预警 (`/monitor`，停机顺序存在竞态)。 |
| **2. 已有后台页面但客户端未使用或服务端拦截** | Paywall 推荐套餐 `highlight_plan`（双端硬编码年卡）、Paywall 默认试用天数 `default_trial_days`（双端未读）、经济页 `penguin_level_gift` / `penguin_level_gift_double`（服务端 `claim_reward` 硬编码拒绝）。 |
| **3. 本地已实现但生产未部署** | `/ops` 分平台独立广告配置（`android` / `ios` 独立总开关、开屏/插屏/激励开关、免广告会话数、热启动冷却、插屏冷却、每日插屏上限）——本地 5 个 `admin/` 文件未提交，Cloud Run 停留在 2026-12-27 旧版 `peelpage-admin-00011-4zp`，线上 `client_ops_config` 无分平台节点。 |
| **4. 数据库有字段或表但没有后台操作入口** | 好友举报表 `user_reports`（无审阅/处置页）、商店订单表 `verified_store_purchases` / `google_play_rtdn_events` / `revenuecat_webhook_events`（无订单与归属排查/解绑页）、`user_profiles.apple_sub` 与 `auth.identities`（无平台及 Apple/Google/匿名身份展示）、`user_profiles.penguin_state`（无企鹅养成详情展示）、`user_items`（仅只读无增减道具/家具/装扮入口）、限时 Pro 撤销/永久 Pro 授予、贴纸包撤销。 |
| **5. 两端分别实现且存在逻辑差异** | 远端配置生效时机（Android 冷启+前台 30s 刷新 vs iOS 仅冷启）、广告埋点与行为分析上报（iOS 上报 Supabase vs Android `flush()` 空实现导致 `/analytics` 缺失 Android 数据）、公告 `min_app_version` 校验（Android 硬编码版本号）、插屏日上限 `0` 语义反向。 |
| **6. 完全缺失** | 跨平台紧急一键关闭广告开关、按业务场景独立开关广告（5 插屏/3 激励）、挽留弹窗总开关、新手礼包运营配置页、维护模式 `ja/ko/de/fr/es` 文案输入、客户端版本分布统计、分平台广告收入统计、付费收入统计（GMV/ARR/ARPPU）、用户留存报表（次留/7 留/30 留）、多管理员 RBAC 权限与配置快照回滚。 |

### 6.2 核心链路 7 环节明细表

| 功能域 | 后台操作 | 数据库存储 | API 返回 | iOS 读取 | Android 读取 | 实际业务生效 | 操作日志 |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| 分平台广告管理（`ios`/`android`） | 本地已做 / **线上未部署** | **线上无分平台对象** | `app_remote_config` | 本地已读（仅冷启） | 本地已读 / **vc10 AAB 未含** | **线上未分平台生效** | 是 |
| 全局旧版广告开关与频控 | 线上可用 | 线上 `client_ops_config`（**`intro=0`**） | `app_remote_config` | 仅冷启生效（无 SDK） | 冷启+前台（**`intro` 保护失效**） | 部分异常 | 是 |
| 商业化周/永久展示与挽留冷却 | 线上可用 | `paywall_config` | `app_remote_config` | 已生效 | 已生效 | 生效 | 是 |
| 商业化 `highlight_plan` / `default_trial_days` | 线上可用 | `paywall_config` | `app_remote_config` | **未使用** | **未使用** | **无效** | 是 |
| 订单/收据归属与退款异常处置 | **缺失** | 表已建 | 无后台接口 | 验单写表 | 验单+RTDN 写表 | 后台无法介入 | 无 |
| 好友举报处置（`user_reports`） | **缺失** | 表已建 | 无后台接口 | 已写入 | 已写入 | **无人审阅处理** | 无 |
| 维护模式与最低版本强更 | 线上可用（仅中/英） | `client_ops_config` | `app_remote_config` | 仅冷启读；**强更链接 404** | 冷启+前台读；Play 链接正常 | iOS 存在 404 死循环 | 是 |
| 数据概览（`/analytics`） | 线上可用 | `service_analytics_overview()` | 仅后台调 | 上报 `analytics_events` | **`flush()` 空实现未上报** | 缺 Android 数据与收入/留存 | 无 |
| 服务监控与预算熔断（`/monitor`） | 线上可用 | `ops_*` 表 | Cron/Webhook | 间接维护横幅 | 间接维护横幅 | **停机后再写库存在竞态** | 是（停机后易丢） |

---

## 7. 应用商店审核风险清单

### 7.1 Apple App Store 审核风险

> 官方政策参考：
> - App Store Review Guidelines：https://developer.apple.com/app-store/review/guidelines/
> - Privacy Manifest Files：https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
> - Required Reason APIs：https://developer.apple.com/documentation/bundleresources/privacy_manifest_files/describing_use_of_required_reason_api
> - Revoking Sign in with Apple Tokens（TN3194）：https://developer.apple.com/documentation/technotes/tn3194-migrating-from-apple-id-sign-in-token-revocation （及 REST Revoke API：https://developer.apple.com/documentation/sign_in_with_apple/revoke_tokens）

| 条款 | 风险等级 | 现状与可能产生的拒审原因 | 修复建议 |
| :--- | :---: | :--- | :--- |
| **1.2 User-Generated Content** | **P0** | 好友系统允许自定义企鹅昵称并互相查看，客户端已做举报按钮，但管理后台无 `user_reports` 审核、处置与封禁流程，无法满足 24 小时处置与违规用户封禁要求。 | 在 `admin/` 新增 `/reports` 审核处置页（含强制重置昵称与封禁社交权限），并在审核说明中提供处置 SLA。 |
| **2.1 App Completeness** | **P0** | 1) 生产 Apple 登录关闭且点击失败无提示；2) 强更链接 `apps.apple.com/app/peelpage` 404；3) 升级礼领取后静默丢鱼干；4) 生产 ASSN V2 404 且 Apple Server API 凭据为空；5) Release 包内含示例配置与 `Products.storekit`。 | 全部 P0 项上线前清零并完成 TestFlight 全链路真机回归，准备测试账号与操作指引。 |
| **2.3 Accurate Metadata** | **P1** | `project.yml` 仅支持 iPhone（`TARGETED_DEVICE_FAMILY=1`），但官网及说明提及 iPadOS；若提审元数据与实际设备支持/功能不符会被拒。 | 统一设备族决策与元数据描述。 |
| **2.5.18 Display Advertising** | **P0** | 1) 缺失不当广告举报入口；2) `Info.plist` 为 AdMob 示例测试 ID；3) TopOn 10 家 SDK 尚未真链接进二进制；4) 冷启动在主界面出现后异步弹开屏且未跳过深链。 | 补齐举报不当广告入口，替换正式 AdMob ID 与 `topon_ads.json`，解决 Pod 冲突并真机验证关闭按钮与广告适龄分级。 |
| **3.1.1 In-App Purchase（随机虚拟物品）** | **P0** | `$1.99` 新手礼包含扭蛋纪念币与 150 小鱼干，可抽取随机虚拟奖品，但购买前与扭蛋机均无概率公示。 | 在新手礼包购买区紧邻处及扭蛋界面公示精确概率（普通 60.66%、稀有 31.99%、史诗 7.35% 及 16 件明细、9 连重保底与重复返还）。 |
| **3.1.2 Subscriptions** | **P0** | 主年卡固定宣称 7 天免费试用，未检测 `isEligibleForIntroOffer`，老用户点击“开启免费试用”却直接扣费 `$29.99`；游客买后绑号或删号重开后无法恢复购买。 | 实时按 `isEligibleForIntroOffer` 切换主年卡文案与 CTA；修复 P0-06 账号绑定与恢复逻辑。 |
| **4.8 Sign in with Apple** | **P0** | 界面展示 Sign in with Apple，但线上 GoTrue 关闭（`apple: false`）导致登录必然失败；跨平台若引入 Google 登录也必须确保 SIWA 同等可用。 | 生产启用 GoTrue Apple Provider 并完成真机登录、绑定与失败反馈验证。 |
| **5.1.1(v) Account Deletion & Privacy** | **P0** | 1) 注销账号未调用 Apple REST API 撤销用户 Token；2) 隐私政策未披露 iOS 接入的 TopOn（10 家网络）、Adjust、UMP、IDFA 与 Crashlytics。 | 在 `delete-account` 实现 `appleid.apple.com/auth/revoke`（并保留手动撤销兜底指引）；更新 `poyocraft.com/peelpage/privacy` 与 App Privacy 问卷。 |
| **5.1.2 Data Use and Sharing / ATT / Privacy Manifest** | **P0** | `PrivacyInfo.xcprivacy` 声明 `NSPrivacyTracking = true` 但 `NSPrivacyTrackingDomains = []`；TopOn/Adjust/UMP 10 家第三方 SDK 尚未通过 CocoaPods 链接，未验证各家 SDK 签名与合并后 Privacy Manifest（含 Required Reason API `ITMS-91053` 校验）。 | 成功 `pod install` 后核查全部第三方 SDK xcframework 签名与合并 Privacy Report，补全 `NSPrivacyTrackingDomains` 与 App Store Connect App Privacy 勾选（如实申报 Device ID / Advertising Data 用于追踪、User ID / Purchase History 关联用户）。 |

### 7.2 Google Play 审核风险

> 官方政策参考：
> - Google Play Developer Policy Center：https://play.google.com/about/developer-content-policy/
> - Target API Level Requirements：https://developer.android.com/google/play/requirements/target-sdk
> - Play Billing Library Deprecation & Payments Policy：https://developer.android.com/google/play/billing/deprecation-faq 及 https://support.google.com/googleplay/android-developer/answer/9858738
> - 16 KB Page Size Support：https://developer.android.com/guide/practices/page-sizes
> - Ads Policy：https://support.google.com/googleplay/android-developer/answer/9857753
> - Data Safety & Account Deletion：https://support.google.com/googleplay/android-developer/answer/13327111

| 政策领域 | 当前合规状态 | 风险等级 | 问题与可能产生的拒审/下架原因 | 修复建议 |
| :--- | :--- | :---: | :--- | :--- |
| **Target SDK（API 36）** | `targetSdk = 36`（`vc10` 实测符合 2026-08-31 Android 16 要求） | 合规 | 无阻断项 | 保持 `targetSdk = 36` |
| **Play Billing Library（v8.0.0）** | `billing-ktx:8.0.0`（符合 v7 2026-08-31 废弃后要求，有效期至 2027-08） | 合规 | 无阻断项 | 保持 v8.x |
| **16 KB 内存页兼容** | `vc10` AAB 全部 18 个 64 位 `.so` 实测 100% 满足 16384 对齐 | 合规 | 后续若升级广告适配器须在 CI 复检对齐 | 保留 16 KB ELF 对齐检查 |
| **Payments Policy — 订阅披露与防欺骗** | **不合规** | **P0** | 挽留页在无真实优惠资格时仍通过 `?: 33` 强行展示 `-33%` 折扣徽章并以原价 `$29.99` 下单；未拉报价时展示硬编码美元价；游客购后绑号丢会员。 | 仅在 Play 返回有效低价优惠阶段时展示挽留页，移除假 `-33%` 与未加载报价的下单引导；修复 P0-06。 |
| **Payments Policy — 随机付费物品概率** | **不合规** | **P0** | `$1.99` 新手礼包含扭蛋币与小鱼干，缺少购买前紧邻位置的概率披露。 | 在新手礼包与扭蛋机界面增加完整概率与保底披露，并在 Play Console 内容分级问卷如实申报。 |
| **Misleading Claims / 付费功能失实** | **不合规** | **P0** | 端内付费墙/设置与官网宣称 Android Pro 提供“私有云备份、换机不丢手账、导出密码加密包”，实际仅为绑定本机 Keystore 的无照片文本副本且 `allowBackup=false`；另宣称“端侧 AI 企鹅小记”实际为 2 句模板。 | 落地真实跨机加密导出/云备份或同步更正全部端内与官网文案；修正 AI 企鹅小记实现或文案。 |
| **User Data / Account Deletion / Data Safety** | **不合规** | **P0** | 1) Android 端内法务与删号链接全指 `bitraode.com`（主体 `bitraode`，与 `poyocraft.com` 主体 `PoyoCraft` 分裂且条款内 `/peelpage/privacy` 404）；2) 语音听写回退云端却称本地识别且未在隐私政策披露；3) 需在 Play Console Data Safety 如实申报 Firebase/Crashlytics/TopOn 10 家/Adjust/Supabase 收集与分享的 Device ID、购买记录、崩溃日志、账号标识，并勾选“数据加密传输 + 应用内及网页删号入口”。 | 统一链接至 `https://poyocraft.com/peelpage/...`；更新隐私政策与语音听写提示；确保 Play Console Data Safety 表单与网页删号 URL 一致。 |
| **Ads Policy & `app-ads.txt` & UMP** | **部分不合规** | **P0** | 1) 线上 `intro_ad_free_sessions=0` + Android 切后台保护失效致新用户首日频繁见全屏广告；2) 外部跳转/锁屏返回超时触发热启动开屏风险；3) `poyocraft.com/app-ads.txt` 缺少其余 9 家 TopOn 聚合网络授权行（而旧域名 `bitraode.com/app-ads.txt` 有多行）；4) 已声明 `AD_ID` 与 UMP Consent Mode v2，需真机核验 EEA 同意流。 | 修复线上 `intro=3` 与 Android 会话保护；将 Play 开发者网站统一为 `https://poyocraft.com` 并补齐全部 10 家网络 `app-ads.txt` 卖家行。 |
| **User-Generated Content（UGC）** | **不合规** | **P0** | 好友昵称举报无后台审阅与处置页面。 | 补齐后台 `/reports` 处置页并留存处置机制说明。 |
| **Permissions / Families / Target Audience** | **需后台核对** | **P1** | Manifest 声明 `RECORD_AUDIO`、`POST_NOTIFICATIONS`、`AD_ID`、`ACCESS_ADSERVICES_*`、`BILLING`、`USE_BIOMETRIC`、`FOREGROUND_SERVICE` 等（均对应业务或广告 SDK）。**切勿勾选 13 岁以下儿童目标受众**（否则 TopOn 10 家广告网络大部分不符合 Families Self-Certified 要求且禁止 GAID 追踪，将直接拒审）。 | Play Console 目标受众设为 13+（建议 13–15/16–17/18+ 或 18+，结合手账与扭蛋/社交内容分级填写）；确保 Play App Signing 已启用并核对上传密钥 SHA-1。 |

### 7.3 需人工在外部商店及平台后台完成的配置清单（含 P0-10）

1. **Apple Developer 后台**：确认 Team ID（10 位）并填入 `project.yml`；为主 App（`com.peelpage.penguinjournal`）开通 Sign in with Apple、iCloud（CloudKit `iCloud.com.peelpage.penguinjournal`）、App Groups（`group.com.peelpage.penguinjournal`）、Push Notifications；为 Widget（`com.peelpage.penguinjournal.widgets`）开通 App Groups；生成 Apple Distribution 证书与 Provisioning Profiles；创建 Sign in with Apple Key（`.p8`）生成 GoTrue Client Secret；部署 CloudKit Schema 至 Production 环境。
2. **App Store Connect 后台**：创建应用获取真实数字 App ID（替换 iOS 强更链接）；建档全部 6 个内购商品（订阅组 `PROGROUP` 及 2 个非消耗品）及本地化描述、审核截图与首次提审关联；在“App Store 服务器通知”中将生产与沙盒 V2 URL 均设为 `https://api-peelpage.poyocraft.com/functions/v1/apple-app-store-notifications`；申请 App Store Server API `.p8` 密钥（Issuer ID / Key ID / Private Key）；填写 App Privacy 营养标签、年龄分级（含随机付费物品与轻社交 UGC）及审核测试账号说明。
3. **Google Play Console 后台**：确认 6 个内购商品（4 订阅 Base Plan/Offer + 2 非消耗品 INAPP）与代码 ID 一致；配置 RTDN Pub/Sub 推送至 `https://api-peelpage.poyocraft.com/functions/v1/google-play-rtdn` 并核对 OIDC 鉴权；将开发者网站、隐私政策、账号删除 URL 统一更新为 `https://poyocraft.com/peelpage/...`；核对 Data Safety、Ads 声明、目标受众（非儿童 13+）、内容分级（含随机付费物品）与 Play App Signing。
4. **第三方商业化与监控平台**：在 Firebase 项目 `peelpage` 中注册 iOS 应用并替换 `GoogleService-Info.plist`；在 AdMob 创建 iOS 正式 App ID 替换 `Info.plist`；在 TopOn 海外版创建 iOS 应用及独立开屏/插屏/激励位（并建议 Android 拆分 3 个激励 Placement ID）导出 10 家网络 `app-ads.txt` 行；在 Adjust 配置 iOS App Token 与事件 Token 填入正式 `topon_ads.json`。


---

## 8. 自动化及实际测试结果

### 8.1 本轮实际执行的测试与验证命令汇总

| 序号 | 测试项 | 实际执行命令 | 通过数 | 失败数 | 执行结论与失败原因 |
| :-: | :--- | :--- | :---: | :---: | :--- |
| 1 | 跨端共享合约校验 | `python3 scripts/verify-contracts.py --strict-dead-keys` | 9 | 0 | **通过（9/9）**：copy_tsv（14 文件/836 键/0 死键）、seed 一致性（15 包/62 贴纸/84 商品）、美术资源（269 PNG/268 imagesets）、色板（27 tokens）、bootstrap 同步（23 迁移）、golden（91 向量）、Android 安全卫生。 |
| 2 | Swift 核心领域检查 | `swift run --package-path Packages/PenguinCore --scratch-path /tmp/peel-core-build PenguinCoreChecks` | 1 | 0 | **通过**：输出 `PenguinCore checks passed`。 |
| 3 | Swift 核心 XCTest | `swift test --package-path Packages/PenguinCore --scratch-path /tmp/peel-core-build` | 10 | 0 | **通过（10/10）**。 |
| 4 | Edge Functions 单元测试 | `node --test supabase/tests/edge_functions.test.mjs` | 23 | 0 | **通过（23/23）**。注：第 23 项测试将 `peelpage.pack.starter` 退款调 `service_record_starter_pack_purchase(active=false)` 的漏回收行为写成了断言。 |
| 5 | Next.js 管理后台静态与单元测试 | `cd admin && npm run typecheck && npm run lint && npm test` | 66（+tsc/eslint） | 0 | **通过**：`tsc --noEmit` 0 错、`eslint --max-warnings 0` 0 告警、Vitest 6 文件 **66/66** 通过。 |
| 6 | Android Detekt 静态分析 | `JAVA_HOME=~/.local/jdks/jdk-17.0.21.1+2/Contents/Home ./gradlew detekt --rerun-tasks --no-daemon` | 15 模块任务 | 0 | **通过（0 违规）**。 |
| 7 | Android 全量单元测试 | `JAVA_HOME=~/.local/jdks/jdk-17.0.21.1+2/Contents/Home ./gradlew :core:domain:testDebugUnitTest testDebugUnitTest --rerun-tasks --continue --no-daemon` | 90 | 1 | **失败（90/91）**：唯一失败在 `DeepLinkParserTest.parsesShopAndItemPathsQueriesAndUrlEncoding`（`DeepLinkParserTest.kt:40`），原因为测试用例仍断言带空格的 `food%20salmon` 可解析，而代码已启用 `^[A-Za-z0-9._-]{1,64}$` 白名单（合法商品 ID 不受影响）。 |
| 8 | iOS 无签名 Release 构建与符号核查 | `xcodebuild -project ios/PenguinJournal/PenguinJournal.xcodeproj -scheme PenguinJournal -destination 'generic/platform=iOS' -configuration Release ... CODE_SIGNING_ALLOWED=NO build` + `otool -L` / `nm -gU` | 构建成功 | 链接缺失 | **编译通过，但广告集成失败**：二进制中 TopOn/AnyThink/AdMob/Adjust/UMP 符号数为 0；Bundle 仅含 `topon_ads.example.json` 且夹带了 `Products.storekit`、`*.example.plist`。 |
| 9 | iOS 隔离 CocoaPods 依赖解析 | 在 `/tmp/peel-pod-audit-*` 复制 `Podfile` 与 `.xcodeproj` 执行 `pod install --no-ansi` | 0 | 1 | **失败**：`TPNMintegralSDKAdapter was resolved to 1.0.0, which depends on TPNiOS (= 1.0.0)` 与 `TPNiOS (~> 6.5)` 冲突；`pod trunk info` 证实所有 10 个 `TPN*SDKAdapter` 最高版本为 `6.4.95/6.4.93.x`。 |
| 10 | Android vc10 正式包验签、Badging 与 16 KB 对齐 | `apksigner verify`、`jarsigner -verify`、`aapt2 dump badging`、ELF `PT_LOAD p_align` 扫描 | 全部通过 | 0 | **包完整性通过，但版本过旧**：`vc10`（Dec 24 17:35）v2 签名有效、`targetSdk=36`、`minSdk=26`、18 个 64 位 `.so` 100% 满足 16 KB 对齐；但 DEX 含 `bitraode.com`、`private_cloud_vault` 且早于 Dec 28 本地改动。 |
| 11 | 隔离 PostgreSQL：原始 `supabase_shim.sql` + 23 迁移 | `/tmp` 隔离 PGlite（PostgreSQL 19 WASM + 原生 `pgcrypto`）顺序执行 `supabase_shim.sql` 与 23 个迁移 | 19/23 迁移 | 1 | **失败**：在第 20 个迁移 `20261222020000_security_anti_abuse_hardening.sql` 报错 `column "file_size_limit" of relation "buckets" does not exist`。 |
| 12 | 隔离 PostgreSQL：两用户 P0-04 / P0-05 真实回归复现 | 同上隔离库建独立用户 `U1`/`U2` 实测调用 `claim_reward` / `claim_pro_monthly_perks` | U1 7/7 共享键通过 | U2 7/7 冲突；升级礼 3/3 被拒 | **100% 复现 P0-04 与 P0-05**：U2 在 `ad_fish_topup`、`mood_jar`、`quest`、`achievement`、`penguin_energized_bonus`、`return_gift`、`pro_monthly` 均报 `IDEMPOTENCY_CONFLICT`（最终余额 U1=220 vs U2=80）；普通/双倍/Pro 双倍升级礼 3/3 报 `INTERNAL_REWARD_REASON`。 |
| 13 | 隔离 PostgreSQL：原始 `regression_suite.sql` 与内存修补对照 | 在隔离 `migrations` 与 `bootstrap` (2x) 库先后运行原始版与内存修补版 `regression_suite.sql` | 原始 0；修补后 17/17 × 2 库 | 原始 2 处失败 | **原始版失败**：Test 5e (`day:retro1/retro2`) 报 `INSUFFICIENT_EVENT_POINTS`；Test 15 (`1.5x/90` 旧规则) 报 `Pro check-in grants 15`。内存修补这两处测试夹具后，`migrations` 与 `bootstrap` (2x) 上全部 17 组（TEST 0..TEST 16）均通过。 |
| 14 | 线上公开端点、GCP VM 与 Cloud Run 只读核查 | `urllib` 探测公开 URL + `gcloud run revisions list` + `gcloud compute ssh peelpage-api` 只读查容器/环境变量存在性/DB 约束与函数定义 | 全部完成 | 多项生产异常 | 确认：线上 `apple: false`、`apple-app-store-notifications` HTTP 404、`ALLOW_STORE_TEST_PURCHASES: true`、`intro_ad_free_sessions: 0`、无分平台 `client_ops_config`、Cloud Run 为 Dec 27 旧版、`apps.apple.com/app/peelpage` 404、`poyocraft.com/app-ads.txt` 缺 9 家网络。 |

### 8.2 尚未执行的测试与无法验证的原因

| 未执行测试 | 无法验证的原因 |
| :--- | :--- |
| iOS `.xcworkspace` 正式带广告 Release 构建与 Archive 签名校验 | 1) `Podfile` 存在 CocoaPods 版本冲突无法完成 `pod install`；2) `DEVELOPMENT_TEAM` 为空且本机可用签名身份为 0。 |
| iOS 真机全链路验证（Sign in with Apple、StoreKit 2 购买/恢复/试用资格、TopOn/UMP/ATT 广告加载展示、CloudKit 生产容器同步、Widget、Foundation Models） | 无已连接物理 iOS 设备、无正式签名证书、缺少 iOS 正式 `topon_ads.json` 与线上 Apple 凭据。 |
| Android 设备端集成与 E2E 测试（`./gradlew connectedDebugAndroidTest`）及真机 Play Billing/RTDN/TopOn/UMP 实测 | 未连接隔离测试物理机/已启动测试模拟器，且本轮为只读审计阶段（文档注明该命令会重置设备应用数据）。 |
| 多连接真实并发 PostgreSQL 竞态测试（`supabase/tests/run_tests.py` Step 4） | 本机未安装 `docker` 与原生 `psql`（PGlite WASM 为单连接嵌入式引擎，无法模拟多 TCP 并发锁等待）。 |
| Next.js `admin` 生产构建（`npm run build`）及线上已登录态后台页面巡检 | 本轮严格只读避免改动 `.next` 构建目录，且不持有/不使用生产管理员口令操作线上后台。 |
| App Store Connect、Apple Developer、Google Play Console、TopOn、Adjust、Firebase 后台人工核对 | 外部第三方商业化与商店控制台需持有对应管理员权限账号登录核验。 |

---

## 9. 最终修复任务清单

### P0 级修复任务（上架前必须全部解决）

#### P0-T01：关闭生产 `ALLOW_STORE_TEST_PURCHASES` 并加固 Apple 沙盒隔离
- **问题描述**：生产 VM `functions` 容器当前配置 `ALLOW_STORE_TEST_PURCHASES=true`，且本地 `verify-pro-receipt/apple.ts` 默认允许沙盒回退未与测试开关联动。
- **根本原因**：联调期测试开关残留在生产 `.env` 中，且 Apple 沙盒回退采用 `!== "false"` 默认放通。
- **涉及文件**：`infra/gcp-supabase/.env`（生产机）、`supabase/functions/verify-pro-receipt/apple.ts`、`infra/gcp-supabase/docker-compose.yml`
- **涉及平台**：后端（GCP Supabase）
- **是否需要数据库迁移**：否
- **是否需要服务器部署**：是（修改生产 `.env` 并重建/重启 `functions` 容器）
- **是否需要重新构建客户端**：否
- **是否需要商店后台操作**：否
- **推荐修复方案**：立即将生产 `.env` 的 `ALLOW_STORE_TEST_PURCHASES` 改为 `false`；对 Apple 沙盒回退在数据库记录 `environment` 字段隔离沙盒与生产统计，并在过审后按策略控制沙盒放行。
- **修复后的验收标准**：生产容器 `ALLOW_STORE_TEST_PURCHASES=false`；向生产 `verify-pro-receipt` 提交 Google Play 测试订单返回拒绝且不授予 Pro。
- **预计影响范围**：生产内购防白嫖与财务营收准确性。

#### P0-T02：彻底修复 P0-04 全项目跨用户幂等冲突
- **问题描述**：`fish_ledger.idempotency_key` 及多张日志表存在全局唯一约束，9 类客户端奖励幂等键（每日任务、成就、心情罐、企鹅升级礼/双倍、iOS 广告补给、元气加成、回归礼、季节活动、iOS 孤立连胜兜底）不含 `user_id`，导致全服第 2 名起全部报 `IDEMPOTENCY_CONFLICT` 并丢失奖励。
- **根本原因**：数据库采用全局单列唯一约束，且 `claim_reward` / `claim_event_tier` 直接使用未包含 `user_id` 的客户端幂等键。
- **涉及文件**：新建 Supabase 迁移 + `supabase/bootstrap.sql`、`QuestViews.swift`、`CalendarScreen.swift`、`PenguinStore.swift`、`CommerceService.swift`、`EventViews.swift`、`AdventureService.swift`、`PeelAppStore.kt`、`PeelRemoteSyncCoordinator.kt`、`supabase/tests/regression_suite.sql`
- **涉及平台**：后端、iOS、Android
- **是否需要数据库迁移**：是
- **是否需要服务器部署**：是（执行数据库迁移）
- **是否需要重新构建客户端**：是（双端）
- **是否需要商店后台操作**：否
- **推荐修复方案**：1) 数据库迁移将 `fish_ledger` 等幂等唯一约束调整为按 `(user_id, idempotency_key)` 联合唯一，同时在 `claim_reward` / `claim_event_tier` / `claim_journal_reward` 入口做 `v_user_id` 命名空间归一化（保留同用户严格防重发与历史键兼容）；2) 客户端所有幂等键统一带上 `user_id` 前缀；3) 补充两用户并发与顺序跨用户测试。
- **修复后的验收标准**：隔离库两用户同日/同月领取全部 22 类操作均互不影响；同用户重放及并发请求严格仅发奖 1 次；既有与新增回归测试全绿。
- **预计影响范围**：全服全部用户的任务、成就、心情罐、广告补给、元气加成、回归礼、季节活动及探险小鱼干发放。

#### P0-T03：修复 P0-05 企鹅普通与双倍升级礼服务端拒绝及客户端不回滚问题
- **问题描述**：`claim_reward` 硬编码将 `penguin_level_gift` / `penguin_level_gift_double` 纳入 `INTERNAL_REWARD_REASON` 拒绝列表，客户端提前标记已领并在收到 400 后静默删账本扣回鱼干。
- **根本原因**：早期安全加固封禁了通用 `claim_reward` 对升级礼的访问，但未补建专用升级礼 RPC，客户端亦未按服务端确认更新已领状态。
- **涉及文件**：新建 Supabase 迁移 + `supabase/bootstrap.sql`、`PenguinStore.swift`、`PenguinInteractionViews.swift`、`CommerceService.swift`、`PeelAppStore.kt`、`PeelRemoteSyncCoordinator.kt`、`CottageFeedAndProfileViews.kt`、`PeelRemoteSyncCoordinatorTest.kt`、`regression_suite.sql`
- **涉及平台**：后端、iOS、Android
- **是否需要数据库迁移**：是
- **是否需要服务器部署**：是
- **是否需要重新构建客户端**：是（双端）
- **是否需要商店后台操作**：否
- **推荐修复方案**：新建 `user_penguin_level_claims (user_id, level)` 与专用 RPC `claim_penguin_level_gift(p_level, p_doubled, p_idempotency_key)`，校验企鹅等级/XP、保证每级普通与双倍互斥单领、读 `reward_rules` 按 `user_id` 幂等入账；客户端仅在服务端确认或可重试离线排队状态下维持待领，对网络失败与业务拒绝分流并在失败时提供补偿重试；Android `lastClaimedGiftLevel` 改为按 `userId` 隔离。
- **修复后的验收标准**：隔离库实测免费用户普通领 +15、看广告双倍领 +30、Pro 免广告双倍领 +30 均成功入账且同级二次领取返回 `replay`；两用户同等级领取互不冲突；客户端重拉 profile 后余额不回退。
- **预计影响范围**：双端全部企鹅升级激励与付费/广告变现口碑。

#### P0-T04：修复 P0-01 启用生产 Apple 登录、补齐失败提示与删号 Apple Token 撤销
- **问题描述**：生产 GoTrue 关闭 Apple 登录；客户端登录失败静默无提示；注销账号未撤销 Apple Token。
- **根本原因**：生产 `.env` 未配 Apple OAuth 密钥；客户端未采集 `authorizationCode` 并在 UI 展示错误；`delete-account` 未调用 `appleid.apple.com/auth/revoke`。
- **涉及文件**：`infra/gcp-supabase/.env`（生产机）、`infra/gcp-supabase/volumes/functions/main/index.ts`、`supabase/functions/delete-account/handler.ts`、`ios/PenguinJournal/PenguinJournal/ShelfView.swift`、`CommerceService.swift`
- **涉及平台**：后端、iOS
- **是否需要数据库迁移**：视方案而定（若持久化加密 Apple `refresh_token` 需加内部私有表，不暴露客户端）
- **是否需要服务器部署**：是（更新 `auth` 环境变量与部署 `delete-account`）
- **是否需要重新构建客户端**：是（iOS）
- **是否需要商店后台操作**：是（Apple Developer 创建 Sign in with Apple Key 并定期轮换）
- **推荐修复方案**：在 Apple Developer 签发 SIWA 密钥启用生产 GoTrue Apple Provider；登录时换取并加密保存 Apple `refresh_token`（或删号前重新授权获取 `authorizationCode`），在 `delete-account` 调用 `POST https://appleid.apple.com/auth/revoke`；客户端显式展示登录失败原因。
- **修复后的验收标准**：`GET /auth/v1/settings` 返回 `apple: true`；iOS 真机完成 Apple 登录、失败错误提示与删号后在 iOS 系统“使用 Apple 账号的 App”列表中自动解除授权。
- **预计影响范围**：iOS 账号体系与 App Store 4.8 / 5.1.1(v) 审核。

#### P0-T05：修复 P0-02 补齐并生产部署 Apple ASSN V2 与 App Store Server API 凭据
- **问题描述**：生产环境访问 `apple-app-store-notifications` 返回 404，Apple API 4 项凭据全空；本地代码缺失 JWS `x5c` 验签、宽限期 `gracePeriodExpiresDate` 查询与 `notificationUUID` 去重表。
- **根本原因**：生产 VM Edge Functions 自 Dec 21 后未同步，且本地函数尚未补全验签与宽限期处理。
- **涉及文件**：`supabase/functions/apple-app-store-notifications/handler.ts`、`supabase/functions/verify-pro-receipt/apple.ts`、`store.ts`、`infra/gcp-supabase/volumes/functions/main/index.ts`、`infra/gcp-supabase/docker-compose.yml`、新建迁移（`apple_notification_events` 去重表）
- **涉及平台**：后端
- **是否需要数据库迁移**：是
- **是否需要服务器部署**：是（同步函数目录、更新 `main/index.ts` 与 `.env` Apple `.p8` 凭据并重启 `functions`）
- **是否需要重新构建客户端**：否
- **是否需要商店后台操作**：是（App Store Connect 申请 Server API `.p8` 并配置生产/沙盒 V2 通知 URL）
- **推荐修复方案**：补齐 Apple Root CA G3 `x5c` JWS 验签、在 `DID_FAIL_TO_RENEW` 查询 `/inApps/v1/subscriptions/{originalTransactionId}` 校验宽限期、持久化 `notificationUUID` 去重并支持按 `originalTransactionId` 查归属，部署至生产 VM。
- **修复后的验收标准**：生产 `GET .../apple-app-store-notifications` 返回 HTTP 405；App Store Connect 发送 `TEST` 通知收到 200 并验签通过；沙盒续费、取消、宽限期、到期、退款全事件正确同步 `user_profiles`。
- **预计影响范围**：iOS 订阅与买断完整服务端生命周期管理。

#### P0-T06：修复 NEW-02（Google Play RTDN 吞单）与 NEW-03（新手礼包退款漏回收）
- **问题描述**：Google Play RTDN 在调用 Play API 前写入去重表导致瞬时 503 重试时永久丢弃通知；Apple 退款、Play `oneTimeProductNotification` 与 `verify-pro-receipt` 调用 `service_record_starter_pack_purchase(active=false)` 不回收新手礼包已发鱼干/贝雷帽/扭蛋币。
- **根本原因**：去重表落库时机过早；新手礼包回收逻辑仅写在 `service_deactivate_store_receipt`，未复用在 `service_record_starter_pack_purchase` 且无条件删除贝雷帽。
- **涉及文件**：`supabase/functions/google-play-rtdn/handler.ts`、`supabase/functions/apple-app-store-notifications/handler.ts`、`supabase/functions/verify-pro-receipt/index.ts`、新建 SQL 迁移 + `supabase/bootstrap.sql`、`supabase/tests/edge_functions.test.mjs`
- **涉及平台**：后端
- **是否需要数据库迁移**：是
- **是否需要服务器部署**：是
- **是否需要重新构建客户端**：否
- **是否需要商店后台操作**：否
- **推荐修复方案**：RTDN 仅在查验与数据库更新成功后落库 `processed` 状态；统一新手礼包退款路径均调用共用回收函数，且回收 `outfit_head_beret` 前核查 `item_purchase_log` 避免误删用户原本用鱼干单独购买的贝雷帽。
- **修复后的验收标准**：单元测试覆盖 Play API 首次 503 后同 `messageId` 二次重试成功处理；Apple 与 Play 全部新手礼包退款路径均正确扣回小鱼干/扭蛋币/未单购的贝雷帽并记录审计日志。
- **预计影响范围**：双端内购财务防损与订阅状态准确性。

#### P0-T07：修复 P0-06 游客购买后绑定账号丢失会员/新手礼包/小鱼干及注销重注册锁死
- **问题描述**：游客先购买再绑定 Apple/Google 时调用 `grant_type=id_token` 切换 UID，导致商店订单、永久会员、新手礼包与已同步小鱼干丢失；注销后原 `receipt_key` 留在表内（`user_id=NULL`）导致重注册后永久 `RECEIPT_MISMATCH`。
- **根本原因**：客户端未在匿名会话内调用 Supabase `linkIdentity` 保持 UID 不变；缺少安全合并机制与已注销收据重关联规则。
- **涉及文件**：`CommerceService.swift`、`Billing.swift`、`ShelfView.swift`、`PeelAppStore.kt`、`SupabaseSessionStore.kt`、`PeelRemoteSyncCoordinator.kt`、`BillingClientWrapper.kt`、`RootScreen.kt`、`verify-pro-receipt/store.ts`、新建 SQL 迁移 + `supabase/bootstrap.sql`
- **涉及平台**：后端、iOS、Android
- **是否需要数据库迁移**：是
- **是否需要服务器部署**：是
- **是否需要重新构建客户端**：是（双端）
- **是否需要商店后台操作**：视跨平台需求（若需双端互通，需在 iOS 增加 Google 登录并配置 OAuth Client ID）
- **推荐修复方案**：1) 游客首次绑定使用 GoTrue `linkIdentity` 原地升级匿名 UID（UID 不变，商店 `appAccountToken`/`obfuscatedAccountId` 与所有资产零流失）；2) 当该 Apple/Google 已绑定历史老账号时，先向用户弹窗确认“切换至已有账号”并提供事务级安全合并 RPC（校验原游客为当前会话持有者且凭证未属第三人后迁移资产与订单归属）；3) 修复 `RootScreen.kt` 不吞掉 `ACCOUNT_CONFLICT`；4) 在不削弱活跃跨用户防盗用的前提下，明确处理注销后重注册（`user_id IS NULL`）与商店实时有效凭证的重关联规则。
- **修复后的验收标准**：15 条路径中游客买订阅/买永久/买礼包/积鱼干后绑定均 100% 保留权益与余额；不同活跃账号仍严格拦截跨账号盗用；注销后重注册按设计规则明确可恢复或引导退订。
- **预计影响范围**：所有先体验后登录付费用户的留存、营收与客诉。

#### P0-T08：修复 P0-03 & P0-10 iOS TopOn CocoaPods 冲突、广告配置、签名与发布准备
- **问题描述**：`Podfile` 依赖 `TPNiOS ~> 6.5` 与全部 10 家 `6.4.x` 适配器冲突无法 `pod install`；Release 包 0 广告符号；`Info.plist` 为测试 AdMob ID；缺正式 `topon_ads.json`；`DEVELOPMENT_TEAM=""` 且本机 0 签名证书；Release 包混入示例与 `.storekit` 文件。
- **根本原因**：TopOn Pod 版本不匹配、CI 未走 CocoaPods、外部 iOS 发行凭据尚未注入。
- **涉及文件**：`ios/PenguinJournal/Podfile`、`Podfile.lock`（新增）、`ios/PenguinJournal/Info.plist`、`project.yml`、`PenguinJournal.entitlements`、`Resources/topon_ads.json`（本地非入库）、`.github/workflows/ci.yml`
- **涉及平台**：iOS、CI
- **是否需要数据库迁移**：否
- **是否需要服务器部署**：否
- **是否需要重新构建客户端**：是（iOS，通过 `.xcworkspace`）
- **是否需要商店后台操作**：是（Apple Developer / AdMob / TopOn / Adjust）
- **推荐修复方案**：从 TopOn 海外版官方 SDK 下载中心锁定兼容版本的 `TPNiOS` 与 10 家适配器并提交 `Podfile.lock`；核实 `#if canImport(...)` 模块名在真实 Pod 下命中编译；填入正式 iOS AdMob App ID、正式 `topon_ads.json` 与 `DEVELOPMENT_TEAM`，配置 Release `aps-environment=production`，在 `project.yml` 排除 `*.example.*` 与 `Products.storekit`，将 CI 切换为 `pod install` + `.xcworkspace` 构建。
- **修复后的验收标准**：`pod install` 0 报错；`xcodebuild -workspace PenguinJournal.xcworkspace` Release Archive 签名通过；`nm`/`otool` 确认 TopOn/UMP/Adjust 符号已链接；真机 TestFlight 可展示真实测试广告、UMP 表单与 ATT 弹窗。
- **预计影响范围**：iOS 商业化广告变现与上架提审。

#### P0-T09：解决 P0-07 Android Pro 私有云备份名实不符并修复 iOS CloudKit 后台保护冲突
- **问题描述**：Android Pro“私有云备份”仅为绑定本机 Keystore 的无照片文本副本且 `allowBackup=false`，但端内付费墙/设置与官网承诺“换机不丢手账/导出密码保护加密包”；iOS CloudKit 数据库文件用 `FileProtectionType.complete` 阻断锁屏后台同步。
- **根本原因**：Android 未落地跨机导出或云盘上传能力，文案直接沿用云备份宣传；iOS 文件保护级别过于严格。
- **涉及文件**：`PrivateCloudBackupManager.kt`、`PeelAppStore.kt`、`SettingsSheet.kt`、`PaywallSheet.kt`、`L10n.kt`、`shared/copy/copy_platform_fixes.tsv`、`copy_shop_v2.tsv`、`site/peelpage/{privacy,terms,support}/index.html`、`ios/PenguinJournal/PenguinJournal/AppModel.swift`
- **涉及平台**：Android、iOS、官网
- **是否需要数据库迁移**：否
- **是否需要服务器部署**：是（Cloudflare Pages 更新 `site/`）
- **是否需要重新构建客户端**：是（双端）
- **是否需要商店后台操作**：否
- **推荐修复方案**：在 Android 实现基于用户口令派生的加密压缩包（含日记、文件夹、照片原图/缩略图、自定义贴纸与心情罐），通过 SAF 导出/导入至自选位置或接入 Google Drive AppData 私有空间；若首版暂不开发跨机备份，则同步将全部 Android 端内、TSV、`L10n.kt` 与官网文案改为真实描述，杜绝任何“云备份/换机不丢/导出密码包”不实表述。iOS 将 `AppModel.swift:491,505` 改为 `FileProtectionType.completeUntilFirstUserAuthentication`。
- **修复后的验收标准**：Android 换机/卸载重装后按方案 A 可 100% 恢复日记与照片，或按方案 B 端内与官网文案 0 处夸大；iOS 真机锁屏态 CloudKit 同步正常。
- **预计影响范围**：Android Pro 核心权益与 Google Play 政策合规。

#### P0-T10：修复 P0-08 双端订阅试用与挽留优惠误导展示
- **问题描述**：iOS 主年卡不检测 `isEligibleForIntroOffer` 固定展示 7 天免费试用；Android 挽留页无真实优惠资格时 `?: 33` 强标 `-33%` 并按原价 `$29.99` 下单；未获取商店报价时双端展示硬编码美元价。
- **根本原因**：资格判断遗漏与兜底逻辑错误。
- **涉及文件**：`ios/PenguinJournal/PenguinJournal/PaywallView.swift`、`android/feature/market/.../PaywallSheet.kt`、`PaywallWinbackContent.kt`
- **涉及平台**：iOS、Android
- **是否需要数据库迁移**：否
- **是否需要服务器部署**：否
- **是否需要重新构建客户端**：是（双端）
- **是否需要商店后台操作**：是（确认双商店年卡 7 天试用 Offer 与挽留首年 `$19.99` Offer 生效）
- **推荐修复方案**：iOS 对主年卡同步检查 `isEligibleForIntroOffer` 动态切换文案与 CTA；Android 仅当拉取到真实低价首年 Offer 时才弹出挽留页，删除 `?: 33` 兜底；未加载真实商店报价时禁用购买按钮并提示重试。
- **修复后的验收标准**：已用过试用的老账号在 iOS 不见免费试用字样；无首年优惠资格的 Android 账号不弹挽留页；所有展示价格与商店弹窗 100% 一致。
- **预计影响范围**：双端付费转化合规与 Apple 3.1.2 / Google Play 订阅审核。

#### P0-T11：修复 P0-09 补齐新手礼包与扭蛋随机虚拟物品概率公示
- **问题描述**：`$1.99` 新手礼包含扭蛋币与小鱼干，双端购买卡片与扭蛋机均无抽取概率公示。
- **根本原因**：UI 与文案表未设计概率公示组件。
- **涉及文件**：`GachaView.swift`、`ShopViews.swift`、`GachaSection.kt`、`ShopScreen.kt`、`shared/copy/copy_shop_v2.tsv`、`copy_progress.tsv`
- **涉及平台**：iOS、Android
- **是否需要数据库迁移**：否
- **是否需要服务器部署**：否
- **是否需要重新构建客户端**：是（双端）
- **是否需要商店后台操作**：是（双商店内容分级如实申报随机付费物品）
- **推荐修复方案**：在扭蛋界面与新手礼包购买按钮旁新增显式“概率与规则”按钮，弹窗展示分稀有度概率（普通 60.66%、稀有 31.99%、史诗 7.35%）、16 件单品概率（总权 272）、连续重复 9 次第 10 抽保底未拥有、全拥有后规则及 15/18/20 小鱼干返还（7 语种完整覆盖）。
- **修复后的验收标准**：用户点击购买新手礼包或抽扭蛋前 1 次点击即可看到与 `pull_gacha` 一致的精确概率表。
- **预计影响范围**：Apple 3.1.1 与 Google Play Payments Policy 强制审核项。

#### P0-T12：统一法务域名与主体、更新隐私政策与 `app-ads.txt`、修复 iOS 强更 404 及补齐广告举报入口
- **问题描述**：Android 硬编码旧域名 `bitraode.com`（与 iOS/官网 `poyocraft.com` 主体分裂且条款内含 404 链接）；隐私政策未披露 iOS TopOn/Adjust/UMP/IDFA/Crashlytics 与 Android 云端语音回退；`poyocraft.com/app-ads.txt` 缺 9 家网络；iOS 强更链接 404；双端缺不当广告举报；`PrivacyInfo.xcprivacy` 跟踪域名为空。
- **根本原因**：域名迁移未同步 Android；iOS 商业化接入后未同步更新合规文档与清单；App Store 数字 ID 尚未填入。
- **涉及文件**：`android/.../TopOnAdConfig.kt`、`TopOnAdConfigTest.kt`、`site/peelpage/{privacy,terms,support,account-deletion}/index.html`、`site/app-ads.txt`、`ios/.../RootView.swift`、`ShelfView.swift`、`PrivacyInfo.xcprivacy`、`android/.../SettingsSheet.kt`
- **涉及平台**：Android、iOS、官网
- **是否需要数据库迁移**：可选（若建 `ad_reports` 表）
- **是否需要服务器部署**：是（部署 Cloudflare Pages 站点）
- **是否需要重新构建客户端**：是（双端）
- **是否需要商店后台操作**：是（Play Console 开发者网站/隐私/删号链接统一至 `poyocraft.com`，App Store Connect 取得数字 ID）
- **推荐修复方案**：Android 法务链接全量切回 `https://poyocraft.com/peelpage/...`；更新隐私政策与双端 Paywall 摘要覆盖双端广告/归因/IDFA/崩溃与语音识别实况；从 TopOn 导出并补齐 10 家网络 `app-ads.txt`；填入真实 `https://apps.apple.com/app/id<NumericID>`；补齐双端“举报不当广告”入口与 `NSPrivacyTrackingDomains`。
- **修复后的验收标准**：全站及双端全部法务/支持/删号/强更链接返回 HTTP 200 且主体统一为 PoyoCraft；隐私声明与 SDK 实况 100% 一致。
- **预计影响范围**：双商店法务隐私过审、广告填充变现与强更可用性。

#### P0-T13：在管理后台新增好友举报（`user_reports`）审核处置页并部署新版后台与生产 `client_ops_config`
- **问题描述**：双端已接 `friend_report` 写库但 `admin/` 零处置页；Cloud Run 仍跑 Dec 27 旧版镜像，线上 `client_ops_config` 无 `ios`/`android` 分平台节点且 `intro_ad_free_sessions=0`；Android 本地前 3 会话保护切后台即失效。
- **根本原因**：UGC 后台管理页尚未开发；本地后台改动未提交与部署；线上运营值被改成 0；Android `PeelPageApplication.kt` 前后台生命周期遗漏 `beginSession()`。
- **涉及文件**：`admin/app/reports/page.tsx`（新增）、`admin/app/actions.ts`、`admin/lib/backend.ts`、`admin/components/Shell.tsx`、`android/app/.../PeelPageApplication.kt`、`TopOnAdManager.kt`
- **涉及平台**：管理后台、Android、后端配置
- **是否需要数据库迁移**：可选（`user_reports` 增加 `status`/`handled_by`/`handled_at`/`resolution_note` 列）
- **是否需要服务器部署**：是（部署新版 Cloud Run Admin 并通过后台更新生产 `client_ops_config` 为 `intro_ad_free_sessions=3` 及分平台节点）
- **是否需要重新构建客户端**：是（Android 含分平台解析与会话保护修复）
- **是否需要商店后台操作**：否
- **推荐修复方案**：开发 `/reports` 举报列表与处置动作（标记处理、重置违规企鹅昵称、记录审计日志）；修复 Android 切回前台调用 `beginSession()` 且保护期内不预加载开屏；部署新版 Cloud Run 并保存分平台 `client_ops_config`（双端 `intro_ad_free_sessions = 3`）。
- **修复后的验收标准**：在后台可查看并处理测试举报记录并留审计日志；生产 `GET /rest/v1/app_remote_config` 返回独立 `ios`/`android` 节点且 `intro_ad_free_sessions=3`；Android 真机前 3 次前后台切换全程无开屏与插屏。
- **预计影响范围**：双商店 UGC 审核合规、新用户留存与分平台精细化控量。

---

### P1 级修复任务（强烈建议上架前解决）

#### P1-T01：统一双端 Firebase 项目并打通 Android 行为埋点与广告/内购准确统计
- **问题描述**：iOS 连 Firebase `peelpage-penguinjournal` 而 Android 连 `peelpage`；Android `AnalyticsService.flush()` 为空实现致后台 `/analytics` 缺失全量 Android 行为；双端购买埋点在 7 天试用虚报 `$29.99`、iOS 首年优惠报原价且 Firebase `purchase` 单笔双报、双端 Adjust 订阅双报、Android 重装恢复重报；iOS 广告收益未走 GA4 标准 `ad_impression` + Double 金额。
- **根本原因**：iOS 误配不同 Firebase 项目；Android Supabase 埋点未完工；收入埋点直接取商品标价且客户端重复触发。
- **涉及文件**：`ios/.../Resources/GoogleService-Info.plist`、`Billing.swift`、`AnalyticsService.swift`、`android/.../BillingClientWrapper.kt`、`PeelPageApplication.kt`、`AnalyticsService.kt`
- **涉及平台**：iOS、Android
- **是否需要数据库迁移**：否
- **是否需要服务器部署**：否
- **是否需要重新构建客户端**：是（双端）
- **是否需要商店后台操作**：是（Firebase `peelpage` 项目添加 iOS 应用）
- **推荐修复方案**：iOS 切换至 Firebase `peelpage` 项目；实现 Android `AnalyticsService.flush()` 批量写入 `record_analytics_events`；iOS 购买取 `transaction.price` 并消除 Firebase 双报；Android 免费试用记 `0.0`（或独立 `trial_started`）且恢复购买不重复计营收；双端 Adjust 订阅去双报并统一广告事件名与 GA4 标准收入格式。
- **修复后的验收标准**：Firebase 同一项目下可同时查看双端事件与标准广告/付费营收；单笔订单 Firebase 与 Adjust 均精确记录 1 次实付金额；后台 `/analytics` 正常呈现 Android 事件。
- **预计影响范围**：商业化 ROAS 核算、崩溃监控与运营决策准确性。

#### P1-T02：消除管理后台假配置项并补齐运营排查与监控熔断可靠性
- **问题描述**：后台 `paywall_config` 的 `highlight_plan`、`default_trial_days` 双端未生效；iOS 切前台不刷新 `app_remote_config`；Android 插屏上限 `0` 语义反向；监控自动熔断在停机后才写维护横幅与审计日志；`/users` 缺平台/登录方式/企鹅数据/道具调账/订单归属查询与 Pro 撤销。
- **根本原因**：客户端硬编码覆盖远端配置；后台页面滞后于数据库能力；停机顺序错误。
- **涉及文件**：`PaywallView.swift`、`PaywallSheet.kt`、`RootView.swift`、`TopOnInterstitialAdManager.kt`、`admin/lib/monitor.ts`、`admin/app/users/page.tsx`、`admin/lib/backend.ts`、`admin/app/actions.ts`
- **涉及平台**：iOS、Android、管理后台
- **是否需要数据库迁移**：否（或新增订单查询只读视图/RPC）
- **是否需要服务器部署**：是（Cloud Run）
- **是否需要重新构建客户端**：是（双端）
- **是否需要商店后台操作**：否
- **推荐修复方案**：双端 Paywall 真实读取 `highlight_plan`（对 `default_trial_days` 明确标注仅作为离线/无报价提示或移除）；iOS 切前台加 30s 冷却刷新远端配置；修正 `monitor.ts` 先写维护模式与审计日志再停机；在后台 `/users` 补齐平台与身份展示、企鹅摘要、订单收据只读查询与限时 Pro 撤销。
- **修复后的验收标准**：修改 `highlight_plan` 双端默认选中实时变化；iOS 切前台可及时生效紧急关广告/维护模式；熔断测试日志与维护模式落库无丢失。
- **预计影响范围**：日常运营效率、紧急止损响应与客诉排查能力。

#### P1-T03：对齐 Android AI 企鹅小记、语音听写隐私提示与广告体验细节
- **问题描述**：Android AI 企鹅小记为 2 句硬编码模板且德/法/西回退英文却宣称“端侧 AI”；Android 语音听写回退云端却显示“正在本地识别”；Android 单心情带短记漏触发 `quick_checkin_complete` 插屏、三激励位共用 ID、远端关闭激励未刷新 UI；双端激励视频挂起缺超时续接；iOS Pro 仍预加载激励视频。
- **根本原因**：Android 占位实现未替换为真实端侧能力与精细状态管理；激励广告异步等待缺超时看门狗。
- **涉及文件**：`android/.../AnalyticsService.kt`、`EditorScreen.kt`、`DictationController.kt`、`RootScreen.kt`、`TopOnAdManager.kt`、`TopOnRewardedAdProvider.kt`、`ios/.../TopOnAdManager.swift`、`shared/copy/copy_editor.tsv`
- **涉及平台**：Android、iOS
- **是否需要数据库迁移**：否
- **是否需要服务器部署**：否
- **是否需要重新构建客户端**：是（双端）
- **是否需要商店后台操作**：可选（TopOn Android 拆 3 个激励 Placement ID）
- **推荐修复方案**：Android 企鹅小记接入真端侧推理或改称“企鹅暖心回应”并补齐 7 语种；语音听写检测 `isOnDeviceRecognitionAvailable == false` 时明确弹窗提示将使用系统语音服务或限制纯端侧；修复 `quick_checkin_complete` 触发标志与激励广告 60s 回调超时续接；iOS Pro 跳过激励预加载。
- **修复后的验收标准**：德/法/西语无英文回退；无离线语音包设备不误报“本地识别”；Android 全部速记分支正确触插屏；模拟 SDK 丢回调不卡死 UI。
- **预计影响范围**：双端体验一致性、隐私透明与广告稳定性。

#### P1-T04：修复跨时区月度福利丢失、探险奖励口径差、离线消费同步与数据库回归套件
- **问题描述**：东八区月初 00:00–07:59 领 Pro 月度冻结卡因 UTC 校验抛 `BAD_MONTH` 丢卡；服务端探险固定发 30 鱼与客户端 10–20/20–30 失配；双端离线消费永不重放；超日上限日记不计入成就校验；`supabase_shim.sql` 与 `regression_suite.sql` 原始运行失败。
- **根本原因**：UTC 与本地时区边界未容错；规则变更后回归夹具与种子未同步。
- **涉及文件**：新建 SQL 迁移 + `supabase/bootstrap.sql`、`supabase/seed.sql`、`shared/seed/seed-items-progress.json`、`shared/tests/domain-golden.json`、`supabase/tests/supabase_shim.sql`、`regression_suite.sql`、`CommerceService.swift`、`PeelAppStore.kt`、`FriendsSocialRepository.kt`
- **涉及平台**：后端、iOS、Android
- **是否需要数据库迁移**：是
- **是否需要服务器部署**：是
- **是否需要重新构建客户端**：是（双端）
- **是否需要商店后台操作**：否
- **推荐修复方案**：`claim_pro_monthly_perks` 接受当前 UTC ±1 天所属月份（仍按每自然月单领）；统一探险奖励计算口径；对齐 `seed-items-progress.json`（`pro_monthly_gift_item.is_available=false`）与 `domain-golden.json`；修补 `supabase_shim.sql` 和 `regression_suite.sql` 并纳入 CI 强制校验；Android 好友问候改用 UTC 日期键。
- **修复后的验收标准**：原始 `supabase_shim.sql` + 迁移 + `regression_suite.sql` 零手工修补 100% 通过；UTC±14 时区月初领月度福利均成功；探险前后本地与远端余额零跳变。
- **预计影响范围**：全球跨时区用户经济准确度与数据库 CI 门禁。

---

### P2 级修复任务（可在后续版本迭代优化）

#### P2-T01：更新 `DeepLinkParserTest`、对齐双端 Deep Link 路由与版本常量管理
- **问题描述**：`DeepLinkParserTest.kt:40` 用例过期致 Android 单元测试 90/91 失败；iOS `DeepLink.swift:14` 白名单截断 9 个小屋路由；Android `PeelAppStore.kt:3497` 硬编码 `APP_VERSION_NUMBER = "2.2.3"` 且不支持 `paywall?winback=1`。
- **根本原因**：安全加固与路由扩展后未同步测试及双端白名单。
- **涉及文件**：`DeepLinkParserTest.kt`、`DeepLinkParser.kt`、`DeepLink.swift`、`PeelAppStore.kt`
- **涉及平台**：Android、iOS
- **是否需要数据库迁移 / 服务器部署 / 客户端重编 / 商店后台**：否 / 否 / 是（双端） / 否
- **推荐修复方案**：更新过期测试为断言非法字符安全回退；补全 iOS 9 个小屋路由与 Android `winback` 参数；Android 改为读取 `BuildConfig.VERSION_NAME`。
- **修复后的验收标准**：Android 单元测试 100% 全绿；双端全部深链路由一致可用。
- **预计影响范围**：小组件/推送跳转体验与 CI 绿灯。

#### P2-T02：明确 iPad 支持策略、优化 iOS 冷启动主线程 I/O 与清理遗留配置卫生
- **问题描述**：iOS `project.yml` 仅开启 iPhone（`TARGETED_DEVICE_FAMILY=1`）却在代码与文档中宣称 iPadOS；`AppModel.init()` 主线程同步扫描写 Widget 快照；双端无“最近删除”回收站且 Android 软删不自动清理；`ops_monitor_config` 默认邮箱硬编码个人 QQ 邮箱；后台缺多管理员 RBAC、配置快照回滚与版本/留存/收入报表；Paywall 折扣百分比双端存在 3 种舍入方式。
- **根本原因**：工程演进期遗留的适配与运维治理债。
- **涉及文件**：`ios/PenguinJournal/project.yml`、`AppModel.swift`、`Pricing.swift`、`Pricing.kt`、`JournalStore.swift`、`PeelAppStore.kt`、`admin/`、`supabase/migrations/`
- **涉及平台**：iOS、Android、管理后台、后端
- **是否需要数据库迁移 / 服务器部署 / 客户端重编 / 商店后台**：按需 / 按需 / 是 / 否
- **推荐修复方案**：统一确定是否支持 iPadOS 并同步元数据；将 iOS 非关键启动 I/O 移出主线程；后续版本迭代回收站、后台 RBAC/版本分布/营收留存大盘、多语种维护文案及统一折扣舍入函数，替换硬编码个人邮箱。
- **修复后的验收标准**：冷启动无主线程阻塞警告，设备族与元数据一致，运维与数据看板覆盖完整。
- **预计影响范围**：中长期稳定性、可维护性与精细化运营能力。
