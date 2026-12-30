# PeelPage

> 2.2.3（iOS Build 9 / Android versionCode 12）为当前正式发布版。

![Version](https://img.shields.io/badge/version-2.2.3-8AA889) ![iOS](https://img.shields.io/badge/iOS-17%2B-D9B48B) ![Android](https://img.shields.io/badge/Android-8.0%2B%20(API%2026%2B)-6E9B87) ![Admin](https://img.shields.io/badge/admin-Next.js%2015-2E2319) ![License](https://img.shields.io/badge/license-See%20LICENSE-blue)

企鹅手账 **PeelPage**（当前版本 **`v2.2.3`** / iOS Build `9` / Android `versionCode = 12` / Admin `2.2.3`）——覆盖 iOS（iPhone）与 Android 双端的手账拼贴、2D 骨骼动态企鹅养成应用及配套运营平台。

日记正文与个人照片保存在设备本地（iOS Pro 可选同步至个人私有 CloudKit 容器；Android 手账仅保存在当前设备本地，云端账号保留 Pro 会员、小鱼干账本与已购装扮/贴纸资产）；南极市集、小鱼干账本、任务与扭蛋、好友轻互动及会员状态由 Supabase 与 Next.js 15 运营后台支撑。

---

## v2.2.3 更新摘要

- 移除 Android 写作关闭后的插屏，新用户前 3 个会话免开屏和全屏插屏；广告开关、首会话保护、冷却间隔、每日插屏上限、最低客户端版本强更与维护公告均支持通过远端 `client_ops_config` 与运营后台 `/ops` 动态下发。
- Android 精简 TopOn 聚合适配器至 10 家海外 Google Play 主流网络（移除国内与小众厂商适配器及硬编码凭证），接入 Firebase Crashlytics，落地 Google Consent Mode v2 + IAB TCF v2.2 同意解析 + Adjust DMA 归因同步及 `purchase` / 广告漏斗事件埋点。
- 新增端内云端账号永久注销（`delete-account` Edge Function + 双端设置入口 + 运营后台注销操作）、新手礼盒 `peelpage.pack.starter` 服务端验单与幂等发奖（含 RTDN 退款追踪）及好友举报（`friend_report` RPC）。
- Paywall 修复深色模式与多语言价格卡截断，支持远端 `paywall_config` 控制周卡/终身展示与挽留冷却；首页显示每日剩余小鱼干额度，修复余额不足补给弹窗实时差额刷新。
- 双端完成 7 语种文案自然化与层级精简、独立资产与奖励图标品类角标补齐、多语言卡片标题防截断适配，以及 iOS Firebase Crashlytics dSYM 自动上传脚本接入。
- Pro 奖励调整为 1.25 倍，Pro 每日写作额度调整为 75，小鱼干商品统一为约 25% 会员折扣。
- iOS、Android 与管理后台版本统一为 `2.2.3`（iOS Build `9` / Android `versionCode = 12` / Admin `2.2.3`）。

## v2.2.1 更新摘要

- 日记和快速打卡共用每日奖励额度。市集同步会员价、用券抽奖、重复保底和离线重试规则。
- Android 开启 TopOn 开屏、激励和插屏接入，支持 UMP 同意管理及 Adjust 归因。默认禁止明文 HTTP。
- 新购买关联当前账号。服务端核对商店返回的商品和归属，按订单记录权益，处理退款、过期和重复通知。
- 运营后台整合抽屉编辑、资产操作及审计日志。审计列表切换筛选条件时单独加载。

## v2.2.0 版本更新摘要

- **Android 原生客户端与跨端共享资源管线**：新增 `android/` 11 模块 Jetpack Compose 客户端（`:app`、`:widget`、`:core:domain`、`:core:data`、`:core:designsystem`、`:core:platform`、`:feature:journal`、`:feature:calendar`、`:feature:penguin`、`:feature:market`、`:feature:social`）与 `build-logic` Gradle 插件（`PeelSharedAssetsPlugin` 在构建期自动从 `shared/` 同步贴纸美术、7 语种文案、字体、音效、色板与商品种子），实现与 iOS 端一致的 19 骨骼企鹅动画、自由拼贴编辑器、JBox2D 物理心情罐、Glance 桌面小组件、Google Play Billing 7、Tink 加密与生物识别应用锁及 Ktor 远端同步。
- **iOS / iPadOS 通用架构与交互改进**：开启 iPhone + iPad 通用设备支持（`TARGETED_DEVICE_FAMILY = "1,2"`，iPad 支持全方向旋转），新增透传窗口提示层 `AppToastWindowPresenter`、心情罐物理静止休眠节电机制、RTF/RTFD 正文与画布文本联合检索索引，以及小组件 12 种心情表情绘制。
- **市集目录与信纸主题扩充（迁移 `0012`）**：贴纸/和纸胶带/拍立得相框目录扩充至 15 套，新增 9 款企鹅零食、9 件装扮、9 件冰屋家具、9 项道具与主题礼包、8 件扭蛋纪念品及 10 款插画信纸（`paper_art_*`），均配备 7 语种文案与共享美术资源。
- **双端隐私安全埋点与全链路安全加固（迁移 `0011`）**：双端接入无 IDFA 模式的 Firebase Analytics（过滤正文与图片字段，未放置配置文件时自动降级为本地静默模式）；新增 `sync_client_pro_status` RPC 保护永久买断与后台赠予权益，补齐礼包自动拆包、道具消耗与公告领奖幂等记录表、赠礼有序行锁及公告/季节活动时间窗 RLS；`revenuecat-webhook` 升级恒定时间密钥比对；Next.js 15 运营后台新增登录限流、动作幂等校验、上传图片二进制魔数检测、HTTP 安全响应头、全局错误页，并在后台侧边栏与登录页同步展示 `v2.2.0` 版本号。

---

## 目录结构

- `ios/PenguinJournal`：iOS 17+（iPhone）SwiftUI 主工程与 `PeelPageWidgets` 桌面/锁屏小组件（Bundle ID `com.peelpage.penguinjournal` / `com.peelpage.penguinjournal.widgets`），含 XcodeGen 配置文件 `project.yml` 与 CocoaPods 工作区 `PenguinJournal.xcworkspace`
  - `PenguinJournal/Resources/Assets.xcassets`：语义化明暗色板、模块化企鹅骨骼部件、分层小屋与市集场景、贴纸、插画信纸与 `AppIcon`
  - `PenguinJournal/Resources/Fonts` & `Sounds`：内置手写字体（`PatrickHand-Regular.ttf`、`Gaegu-Bold.ttf`）与 6 组 `.wav` 音效
  - `PenguinJournal/Resources/copy*.tsv`：7 语种界面文案表（8 列：`key` + `en` / `ja` / `ko` / `de` / `fr` / `es` / `zh`；`copy.txt` 与 `copy.tsv` 保持一致）
  - `PenguinJournal/AudioTapGuard.h` & `AudioTapGuard.m`（经 `PenguinJournal-Bridging-Header.h` 桥接）：`AVAudioEngine` 录音节点异常安全守卫
- `android`：Android 8.0+（`minSdk = 26`，`targetSdk = 36`）多模块 Kotlin + Jetpack Compose 原生工程
  - `app` & `widget`：应用入口、导航深链、应用锁遮罩与 3 款 Jetpack Glance 桌面小组件
  - `core`：`domain`（领域规则与 19 骨骼 FK/弹簧引擎）、`data`（Room 双库隔离、Ktor Supabase 同步、加密备份）、`designsystem`（色板、手写排版、触感控件、骨骼渲染、音效与触感反馈）、`platform`（Play Billing 7、Tink + Biometric 应用锁、语音听写、无 IDFA Firebase Analytics、激励点位服务、本地通知）
  - `feature`：`journal`、`calendar`、`penguin`、`market`、`social` 五大业务模块
  - `build-logic`：Gradle 约定插件与 `PeelSharedAssetsPlugin` 共享资源同步任务
- `Packages/PenguinCore`：Swift 领域核心包，封装奖励结算、双价商店、连胜与冻结卡、日期/探险/任务、四阶饱腹养成、画布布局、权限规则与 19 骨骼 2D 动画引擎（`SkeletonRig`），附 `PenguinCoreChecks` 自检可执行目标
- `shared`：双端共享资源源目录，包含 `artwork/`、`copy/`、`fonts/`、`seed/`、`sounds/`、`tests/` 与 `colors.json`
- `supabase`：数据库表结构、RLS 策略、奖励/经济/任务/社交/会员同步 RPC、Edge Functions 与一键初始化脚本
  - `supabase/bootstrap.sql`：整合迁移 `0001`–`20261229010000` 与 15 套贴纸包及全量商品种子的完整初始化脚本
  - `supabase/migrations/0001_init.sql` – `20261229010000_pre_release_p0_fixes.sql`：增量数据库迁移
  - `supabase/functions/claim-journal-reward`、`verify-pro-receipt`、`google-play-rtdn`、`apple-app-store-notifications`、`store-apple-token`、`delete-account` 与 `revenuecat-webhook` 分别处理日记奖励、商店验单与匿名账号迁移（含新手礼盒）、Play 实时通知、App Store Server Notifications V2、Sign in with Apple 刷新令牌托管、账号注销及会员事件
- `admin`：Next.js 15 + React 19 + Tailwind CSS 运营后台（`peelpage-admin@2.2.3`，支持 standalone Docker / GCP Cloud Run 部署）
- `site`：`poyocraft.com` 静态合规站点（隐私政策、服务条款、账号与数据删除、帮助支持与 `app-ads.txt`，托管于 Cloudflare Pages）
- `infra`：GCP 自建 Supabase（`infra/gcp-supabase`，Docker Compose + Caddy + 备份/迁移脚本）与 Cloud Run 运营后台部署脚本（`infra/gcp-admin`）
- `docs/swarm` & `reports`：设计规范、构建验证指南（`docs/swarm/BUILD.md`）、集成追踪表与功能实现审计报告（`reports/peelpage-feature-audit.md`）

---

## 核心功能

### 手账、自由画布与多维回顾
- **写作与自由拼贴画布**：支持基础点阵信纸与 10 款插画信纸主题（`paper_art_*`）、富文本、每日可换题灵感提示、待办清单、照片贴纸（免费页最多 3 张，Pro 无上限）、便签、和纸胶带、拍立得相框与**自由文本框（`text_box`）**（透明 / 纸卡 / 胶带 / 便签 4 种底衬 + 字体、字号 `10–48pt`、颜色、对齐、粗斜体）、长条画布滚动、选区控制柄、撤销/重做、拼贴组合收藏及盖章保存结算。
- **快速记录与端侧能力**：底部中央 `+` 唤起“写手账 / 记心情”菜单、10 秒多选心情独立投罐打卡、场景化手账模板（支持后台远程下发）、端侧语音听写（iOS 带 `AudioTapGuard` 硬件异常防护，Android 基于 `SpeechRecognizer`）、iOS 可选端侧 Apple Intelligence 企鹅小记（默认关闭，正文不出设备）。
- **多维回顾与导出**：支持标题 + RTF 正文 + 画布文本框全文检索，按 `#标签` / 心情 / 照片 / 贴纸筛选，提供拍立得卡片与按年月折叠时间轴、“往年今日”回忆卡、三种月历视角（默认心情贴纸视角）、年度像素热力图、重力与摇晃物理心情罐（iOS SpriteKit + `CoreMotion`，Android JBox2D + 加速度计）及月度集满奖励、月报/年报、翻页阅读态、长图与 Pro PDF 导出、手账本封面定制。

### 企鹅养成与南极世界
- **2D 骨骼动画与四阶饱腹养成**：双端内置 19 骨骼 FK 驱动与双节弹簧阻尼围巾物理，在小屋、首页探头卡、编辑器笔袋、市集柜台、Paywall 与领养流程中实时渲染眨眼、呼吸、漫步、视线跟随、轻戳、抚摸与拖拽反馈；支持领养起名、久别回归来信、四阶饱腹度（饥饿 / 有点馋 / 惬意 / 元气 `85+`）、**元气伴写加成**（饱腹 `85+` 享抚摸 `+8 XP`、写手账 `+10` 小鱼干）以及 `Lv.1–20` 亲密升级谢礼。
- **装扮与分层冰屋**：支持 5 槽位（头饰 / 颈饰 / 服饰 / 手持 / 光环）换装与实时试穿、分层冰屋装修（墙纸、地板、窗景、摆件与扭蛋纪念品槽位）以及实时昼夜与心情驱动窗景天气。
- **探险与季节活动**：南极 8 地标地图探险与明信片收集、14 天双轨季节主题活动与小屋邮箱、写作台陪伴与环境白噪音、安静模式（Quiet Mode）统一控制动效与声音。

### 南极市集、经济系统与 Pro 权益
- **市集与扭蛋机**：底部第 4 主栏**市集（Market）**包含贴纸（15 套贴纸/胶带/相框包）、零食、装扮、家具、道具/主题礼包、扭蛋 6 大分类；支持拖拽摇杆扭蛋机、扭蛋券兑换、重复抽中返还小鱼干与滑动撕袋开箱。
- **双价结算、账本与差额补给**：支持普通价 / Pro 会员价与限时折扣、礼包自动拆包入库、未购贴纸入画布试贴、离线目录缓存与离线队列重放、小鱼干收支账本，以及余额不足时的补给面板（可选激励补给 `+15` 小鱼干，每日上限 15，实际取决于远端配置、去写手账或开通 Pro）。
- **Pro 权益**：iOS 个人私有 CloudKit 同步、全部信纸/字体/灵感卡与无限照片张数、市集会员价与会员专属贴纸/装扮/家具、写作小鱼干 `1.25x` 收益、探险耗时减半与双倍明信片、每月免费连胜冻结卡、自定义 PNG 贴纸、**免广告直接领取全部激励点位奖励**，支持周/月/年订阅与永久买断（服务端自动保护买断与后台赠予权益不被覆盖）。

### 轻社交、隐私安全与平台生态
- **轻社交（零正文暴露）**：好友短码串门、每日问候（`+5` 小鱼干，`3/日`）、赠送好友贴纸包，以及拍立得 / 心情罐 / 正文可选打码分享卡。
- **隐私与统计安全**：双端 PIN 码与生物识别锁屏保护、后台防窥遮罩、过滤一切正文与媒体字段的无 IDFA 隐私安全埋点（可在 `SettingsSheet` 设置面板随时关闭）。
- **桌面小组件与提醒**：iOS `PeelPageWidgets` 与 Android Jetpack Glance 桌面小组件支持状态快照展示与桌面摸企鹅互动，配备企鹅口吻本地定时提醒与探险归来通知。
- **运营后台（`admin`）**：覆盖贴纸包管理（含作者署名与销量）、商品目录、经济数值、远程运维（`/ops`：按 Android / iOS 分端控制广告开关/频控、Paywall 开关、强更与维护公告）、举报审核（`/reports`：处理好友举报与不当广告反馈）、任务与成就、季节活动、公告与企鹅来信（支持最低客户端版本过滤与附件发放）、精选模板、数据概览、用户检索与收据/别名核查、资产调账与云端账号注销。

---

## 开发与部署

### 1. 运行 Swift 领域核心检查

```bash
swift run --package-path Packages/PenguinCore --scratch-path /tmp/peel-core-build PenguinCoreChecks
```

通过时输出 `PenguinCore checks passed`。

### 2. 构建与配置 iOS 工程

使用 Xcode 16 或更新版本先运行 `pod install`，再打开 `ios/PenguinJournal/PenguinJournal.xcworkspace`：

- 修改 `ios/PenguinJournal/project.yml` 后，在 `ios/PenguinJournal` 目录运行 `xcodegen generate` 重新生成工程文件。
- 若仓库位于外置移动磁盘（如 exFAT 卷），命令行构建请将 `SYMROOT` / `OBJROOT` / `SHARED_PRECOMPS_DIR` 指向 `/tmp`（完整命令见 `docs/swarm/BUILD.md`）。
- 签名团队（`DEVELOPMENT_TEAM`）默认留空，真机调试前需填入 Apple Developer Team；iCloud 容器为 `iCloud.com.peelpage.penguinjournal`，App Group 为 `group.com.peelpage.penguinjournal`。
- 模拟器测试内购时，Scheme 的 StoreKit 配置指向 `PenguinJournal/Products.storekit`。
- 将 `ios/PenguinJournal/PenguinJournal/Resources/Supabase.example.plist` 复制为 `Supabase.plist` 并填入项目 URL 与 `anon key`（未配置时运行于本地离线模式；该文件已由 `.gitignore` 忽略）。

### 3. 构建与配置 Android 工程

要求 JDK 17 与 Android SDK 36（构建输出默认重定向至 `/tmp/PeelPageAndroidBuild`）：

```bash
cd android
./gradlew detekt
./gradlew testDebugUnitTest
./gradlew assembleDebug
```

- 如需连接线上 Supabase，新建 `android/core/data/src/main/assets/supabase.json`（已由 `.gitignore` 忽略），写入 `{"url": "https://api-peelpage.poyocraft.com", "anonKey": "YOUR_ANON_KEY"}`；未放置时自动运行于本地离线模式。
- 请仅在隔离测试模拟器上运行 `./gradlew connectedDebugAndroidTest` 执行集成与端到端测试，测试会重置应用数据。

### 4. 可选第三方服务配置（Firebase Analytics / 内购商品 / 激励视频）

- **Firebase Analytics 与 Crashlytics**：iOS 将 `ios/PenguinJournal/PenguinJournal/Resources/GoogleService-Info.example.plist` 复制为 `GoogleService-Info.plist`，Android 将 `android/app/google-services.example.json` 复制为 `android/app/google-services.json` 并填入真实配置（Android 启用 Google Consent Mode v2 默认限制态，UMP 同意后动态解锁，并集成 Firebase Crashlytics 崩溃采集）；未放置配置文件时双端自动静默跳过初始化。
- **订阅、挽留优惠与一次性内购商品 ID（StoreKit 2 / Google Play Billing 8 / RevenueCat）**：
  - `peelpage.pro.annual`（$29.99，7 天试用；主付费墙默认推荐）
  - `peelpage.pro.annual.winback`（首年 $19.99 挽留特惠，次年起 $29.99/年）
  - `peelpage.pro.monthly`（$6.99）
  - `peelpage.pro.weekly`（$3.99，默认隐藏于主付费墙，保留老客与投放开关支持）
  - `peelpage.pro.lifetime`（$99.99）
  - `peelpage.pack.starter`（$1.99 一次性新手暖心礼盒：焦糖画家贝雷帽 + 150 小鱼干 + 1 枚黄金扭蛋纪念币）
- **Android Google 账号绑定配置**：复制 `android/core/platform/src/main/assets/google_auth.example.json` 为同目录的 `google_auth.json`（或使用含 OAuth Web Client ID 的 `google-services.json`），用于 Credential Manager Google 登录与跨设备恢复会员。
- **Android 广告配置** 复制 `android/core/platform/src/main/assets/topon_ads.example.json` 为同目录的 `topon_ads.json`，填写各广告位和 Adjust 配置。实际配置不入库。iOS 广告入口见 `RewardedAdService.swift`。

### 5. 初始化 Supabase 数据库与 Edge Functions

以下两种方式适用于新建测试库。已有数据库需要先核对迁移历史和配置，先做可恢复备份，再在隔离副本验证缺失的增量。请勿对已有库重放初始化脚本。先前的两套 0013 已整合为 0013 和 0014。

**方式一使用初始化脚本**
在 Supabase SQL Editor 或 `psql` 中执行完整引导脚本（含 `0001`–`20261222010000` 全部表结构、RPC、RLS 与 7 语种生产目录）：

```bash
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/bootstrap.sql
```

**方式二依次应用迁移和种子数据**

```bash
set -e
for f in supabase/migrations/[0-9]*.sql; do
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f "$f"
done
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/seed.sql
```

Edge Functions 的职责如下

- `supabase/functions/verify-pro-receipt` 用于服务端核验会员权益与新手礼盒 `peelpage.pack.starter`（幂等发奖）。Google Play 依赖服务端的 `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON`（支持验单后服务端自动 Acknowledge 与换档 `linkedPurchaseToken` 失效），Apple 依赖 `APPLE_APP_STORE_SERVER_API_BEARER` 和可选的 `APPLE_BUNDLE_ID`，注意轮换短期令牌。RevenueCat 查询使用 `REVENUECAT_SECRET_API_KEY` 与 `REVENUECAT_PRO_ENTITLEMENT_ID`。仅隔离沙盒环境可设置 `ALLOW_STORE_TEST_PURCHASES=true`。缺少有效凭据时禁止授予远端会员。
- `supabase/functions/delete-account`：校验用户 Bearer JWT 与 `{"confirm": true}` 后，调用 `service_prepare_account_deletion` 清理用户资料、好友与收据归属并删除 Supabase Auth 用户，支持双端端内即时删号。
- `supabase/functions/google-play-rtdn`：接收 Google Cloud Pub/Sub Push 推送的 Google Play RTDN 实时开发者通知（续费、取消、退款、撤销、买断及一次性礼包退款），通过 OIDC（`GOOGLE_PLAY_RTDN_AUDIENCE` / 可选 `GOOGLE_PLAY_RTDN_SERVICE_ACCOUNT_EMAIL`）或共享令牌（`GOOGLE_PLAY_RTDN_TOKEN`）鉴权，实时同步 `verified_store_purchases` 与 `user_profiles`。
- `supabase/functions/claim-journal-reward`：校验并发放写作与连胜小鱼干奖励。
- `supabase/functions/revenuecat-webhook`：接收 RevenueCat 订阅事件，请求头需携带 `Authorization: Bearer $REVENUECAT_WEBHOOK_SECRET`（服务端采用 SHA-256 恒定时间比对）。
- `apply_fish_delta` 与 `service_*` RPC 仅允许 `service_role` 调用。

### 6. 启动 Next.js 15 运营后台

```bash
cd admin
npm install
npm run dev
```

访问 `http://localhost:3000`。参考 `admin/.env.example` 创建 `admin/.env.local`：

```bash
# 远端模式配置 Supabase。隔离测试时清空两项并设置 ADMIN_ALLOW_LOCAL_STORE=1。
SUPABASE_URL=https://api-peelpage.poyocraft.com
SUPABASE_SERVICE_ROLE_KEY=your_service_role_key

# 后台登录与 HMAC 会话签名（生产环境必须配置 ADMIN_PASSWORD 与 ADMIN_SESSION_SECRET）
ADMIN_EMAIL=admin@poyocraft.com
ADMIN_PASSWORD=your_strong_password
ADMIN_SESSION_SECRET=your_random_session_secret

# 仅限非生产本地调试：未设置 ADMIN_PASSWORD 时设为 1 以启用默认密码 peelpage-admin
# ALLOW_DEV_DEFAULT_PASSWORD=1
```

### 7. 自建部署（GCP + Cloudflare Pages）

- **静态合规站点（`poyocraft.com`）**：通过根配置 `wrangler.jsonc` 发布 `site/` 至 Cloudflare Workers Static Assets（Pages 统一平台），执行 `npx wrangler deploy` 即可更新，详见 `docs/SITE_DEPLOY.md`。
- **自建 Supabase 后端（`api-peelpage.poyocraft.com`）**：在 GCP Cloud Shell 运行 `bash infra/gcp-supabase/scripts/provision-gcp.sh`，并在 VM 上执行 `generate-secrets.sh` 与 `bootstrap-vm.sh --init-schema`，详见 `infra/gcp-supabase/README.md`。
- **运营后台（`admin-peelpage.poyocraft.com`）**：在 GCP Cloud Shell 运行 `bash infra/gcp-admin/deploy-cloud-run.sh`，通过 Cloud Build 远程构建并部署至 Cloud Run（按需缩容至 0），详见 `infra/gcp-admin/README.md`。
- **运维监控与预算熔断（`/monitor`）**：运行 `bash infra/gcp-admin/setup-ops-monitoring.sh` 自动启用 GCP 月度预算提醒（60% / 80% / 100% / 150%）、邮件通知渠道、Uptime Checks、日志告警、Cloud Scheduler 10 分钟定时巡检与 Artifact Registry / GCS 清理策略。

---

## 设计与工程约束

1. **贴纸视觉统一**：核心入口与工具图标统一通过 `StickerImageView` / `StickerArtwork` 渲染共享贴纸美术资源。
2. **跨端资源同源**：双端共享资源维护在 `shared/` 目录，7 语种界面文案表（`copy*.tsv`）严格保持 8 列制表符分隔，`shared/` 与 iOS `Resources/` 下的文案与种子 JSON 保持字节一致。
3. **几何与无障碍**：可点击热区不小于 `44pt` / `48dp`，适配动态字体、系统“减弱动态效果”与 App 内“安静模式”。
4. **隐私与写入安全**：日记库与商业账本库物理隔离；打开编辑器时暂停心情罐物理模拟，正文防抖落盘；删除日记与清空本机日记均需二次确认且默认取消，清空日记不影响小鱼干与已购资产。

---

## 版本历史

### v2.2.1（2026-12）

- iOS、组件与 Android 统一构建号 5，后台版本 2.2.1。新增商店验单、订单归属和会员回归测试。详见[验证说明](reports/verification-2.2.1.md)。

### v2.2.0（2026-12）
- 新增 Android 原生 11 模块 Jetpack Compose 客户端（`android/`）与跨端共享资源管线（`shared/` + `PeelSharedAssetsPlugin`）。
- iOS 开启 iPhone + iPad 通用架构（`TARGETED_DEVICE_FAMILY = "1,2"`），新增透传窗口提示层 `AppToastWindowPresenter`、心情罐物理静止休眠、RTF + 画布全文检索索引与小组件 12 种心情绘制。
- 落地迁移 `0011` 全链路审计修复与 `0012` 市集目录扩充（15 套贴纸/胶带/相框包、10 款插画信纸及 44 项新增商品/礼包/扭蛋藏品，同步整合至 `supabase/bootstrap.sql`）。
- 双端接入无 IDFA 隐私安全 Firebase Analytics；加固 `revenuecat-webhook` 恒定时间鉴权与 Next.js 15 运营后台（登录限流、动作幂等、图片二进制头校验、安全响应头、全局错误页）。
- 同步升级双端应用与运营后台页面版本号至 `2.2.0`（iOS/Widgets `MARKETING_VERSION = 2.2.0`、Build `4`；Android `versionName = "2.2.0"`、`versionCode = 4`；Admin `version = 2.2.0` 并在登录页与侧边栏展示）。

### v2.1.0（2026-12）
- 底部第 4 栏升级为市集（`Market`）主导航，设置拆分为独立 `SettingsSheet`，新增底部 `+`“写手账 / 记心情”菜单与交互式 `AppToast`。
- 编辑器新增自由画布文本框（`text_box`）并与长图/PDF 导出对齐；新增 Objective-C `AudioTapGuard` 语音听写异常守卫。
- 快速打卡支持多选独立心情投罐，升级物理心情罐重力与摇晃交互。
- 新增四阶企鹅饱腹养成与元气伴写加成、亲密升级谢礼及可选激励服务 `RewardedAdService`（Pro 会员免广告直领）。

### v2.0.0（2026-12）
- 集成 P1 全套功能，完成 V2 手账视觉重构、19 骨骼 2D 剪纸动画引擎、内置手写字体与 6 组音效。
- 落地迁移 `0008`–`0010` 与 `bootstrap.sql`、XcodeGen 工程配置，移除演示假数据，加固锁屏 Keychain 与后台 HMAC 鉴权。

### v1.0.0（P0）
- 完成 PeelPage P0 基础闭环：本地手账与拼贴画布、三种月历与心情罐、PIN/Face ID、Pro iCloud 同步、7 语种本地化、贴纸商店与小鱼干账本、Sign in with Apple 及基础运营后台。
