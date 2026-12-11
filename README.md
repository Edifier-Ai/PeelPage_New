# PeelPage

![Version](https://img.shields.io/badge/version-2.1.0-8AA889) ![Platform](https://img.shields.io/badge/platform-iOS%2017%2B-D9B48B) ![Admin](https://img.shields.io/badge/admin-Next.js%2015-2E2319) ![License](https://img.shields.io/badge/license-See%20LICENSE-blue)

企鹅手账 **PeelPage**（当前版本 **`v2.1.0`** / iOS Build `3`）——一款以手账质感、2D 剪纸骨骼动态企鹅与隐私优先为核心的 iOS 日记应用及配套运营平台。

日记正文与个人照片始终留在设备本地（开启 Pro 后可选同步至个人 iCloud 私有库）；南极市集、小鱼干账本、任务与扭蛋、好友轻互动及会员状态由 Supabase 与 Next.js 运营后台支撑。

---

## v2.1.0 版本亮点

- **市集（Market）主导航与独立设置面板**：底部第 4 栏升级为手绘木摊市集（贴纸、零食、装扮、家具、道具、扭蛋 6 大分类一站直达），设置抽离为独立模态页 `SettingsSheet`（支持 `peelpage://market` 与 `peelpage://settings` 深链）；底部中央 `+` 升级为“写手账 / 记心情”扇形快捷菜单，全局支持带贴纸图标与快捷动作的富交互提示条（`AppToast`），并焕新 iOS 与运营后台高清品牌图标。
- **自由画布文本框（`text_box`）与拼贴排版升级**：编辑器笔袋新增自由文字工具，点按纸面任意处即可放置可拖拽、缩放、旋转的文字块，支持透明 / 纸卡 / 胶带 / 便签 4 种底衬及多款字体、字号（`10–48pt`）、墨水色、对齐与粗斜体，完整联动撤销/重做栈、首页摘要检索、字数统计及长图/PDF 导出。
- **多选独立心情打卡与拟真物理心情罐**：快速打卡支持一次多选心情（`1+`）直接投入心情罐（无需强制生成空白日记页），独立心情记录自动联动每日微任务、桌面小组件、心情分布统计与小屋天气；升级 SpriteKit 异形贴纸碰撞体与 `CoreMotion` 真机倾斜/摇晃脉冲物理反馈。
- **四阶饱腹养成、元气伴写加成与亲密升级礼**：细化企鹅饱腹四阶状态（饥饿 / 有点馋 / 惬意 / 元气满满 `85+`），元气状态下抚摸获 `+8 亲密 XP`、写手账额外获 `+5 小鱼干`；升级触发庆祝弹窗、新装扮解锁预览与 `+15 小鱼干`（可翻倍至 `+30`）亲密升级谢礼。
- **克制激励点位架构与 Pro 免广告直领**：保持零横幅、零插屏干扰与零鱼干内购包，新增可选激励服务 `RewardedAdService`（每日免费爱心加餐 `2/日`、鱼干差额 `+20` 补给 `3/日`、亲密升级谢礼双倍，预留第三方激励视频 SDK 接入钩子）；Pro 会员专享**免广告一键直领**全部激励福利。
- **端侧语音听写异常防护加固**：新增 Objective-C `AudioTapGuard` 异常捕获桥接层，在无可用麦克风或音频路由切换时安全拦截 `AVAudioEngine` 底层 `NSException` 并优雅回退，彻底避免录音启动与销毁崩溃。

---

## 目录结构

- `ios/PenguinJournal`：iOS 17+ SwiftUI 主工程与 `PeelPageWidgets` 桌面/锁屏小组件（Bundle ID `com.peelpage.penguinjournal` / `com.peelpage.penguinjournal.widgets`），含 XcodeGen 配置文件 `project.yml`
  - `PenguinJournal/Resources/Assets.xcassets`：语义化明暗色板、模块化企鹅骨骼部件、分层小屋/市集木摊场景、贴纸、文具素材与高清 `AppIcon`
  - `PenguinJournal/Resources/Fonts`：内置手写展示字体（`PatrickHand-Regular.ttf`、`Gaegu-Bold.ttf`）
  - `PenguinJournal/Resources/Sounds`：6 组触感 `.wav` 音效（翻页撕纸、落贴、盖章、鱼干咀嚼、扭蛋棘轮、轻响提示音）
  - `PenguinJournal/Resources/copy*.tsv`：7 语种界面文案表（8 列：`key` + `en` / `ja` / `ko` / `de` / `fr` / `es` / `zh`；`copy.txt` 与 `copy.tsv` 保持镜像同步）
  - `PenguinJournal/AudioTapGuard.h` & `AudioTapGuard.m`（经 `PenguinJournal-Bridging-Header.h` 桥接）：`AVAudioEngine` 录音节点异常安全守卫
- `Packages/PenguinCore`：Swift 领域核心包，封装奖励结算、双价商店、连胜与冻结卡、日期/探险/任务、四阶饱腹养成、画布布局（含自由文本排版约束）、权限规则与 19 骨骼 2D 正向运动学动画引擎（`SkeletonRig`），附 `PenguinCoreChecks` 自检可执行目标
- `supabase`：数据库表结构、RLS 策略、奖励/经济/任务/社交 RPC、Edge Functions 与一键启动脚本
  - `supabase/bootstrap.sql`：整合迁移 `0001`–`0010` 与 7 语种生产目录种子的完整初始化脚本
  - `supabase/migrations/0001_init.sql` – `0010_audit_fixes_and_sync.sql`：增量数据库迁移
  - `supabase/functions/claim-journal-reward` & `revenuecat-webhook`：日记奖励发放与 RevenueCat 订阅 Webhook
- `shared/seed-catalog.json`：6 个基础贴纸包的种子数据（iOS 端在 `ios/PenguinJournal/PenguinJournal/Resources/seed-catalog.json` 保留同步副本，修改后需保持两端一致）
- `admin`：Next.js 15 + React 19 + Tailwind CSS 运营后台（`peelpage-admin@2.1.0`）
- `docs/swarm` & `reports`：设计规范、构建验证指南（`BUILD.md`）、集成追踪表与全量功能实现审计报告（`reports/peelpage-feature-audit.md`）

---

## 核心功能

### 手账、自由画布与多维回顾
- **写作与自由拼贴画布**：奶油点阵信纸与多款纸张主题、轻量富文本、可换题每日灵感提示、待办清单、照片贴纸（免费页最多 3 张，Pro 不限）、便签、和纸胶带与**自由文本框**（透明/纸卡/胶带/便签 4 种底衬 + 字体/字号/墨水色/对齐/粗斜体）、长条画布滚动、选区控制柄、撤销/重做、常用拼贴组合、保存盖章结算仪式与缝线帆布笔袋工具栏。
- **快速记录与端侧智能**：底部 `+` 一键唤起写手账或记心情、10 秒多选独立心情投罐打卡、场景化手账模板（支持运营后台远程下发）、带硬件异常防护的端侧语音听写、可选端侧 Apple Intelligence 企鹅小记（默认关闭，日记正文不出设备）。
- **多维回顾与导出**：按 `#标签` / 心情 / 图文筛选、拍立得卡片与按年月折叠时间轴、“往年今日”回忆卡、三种月历视图（默认心情贴纸视图）、年度像素热力图、支持 `CoreMotion` 倾斜与摇晃的物理玻璃心情罐与月度完成奖励、月报/年报、翻页阅读态、长图与 Pro PDF 导出、手账本封面自定义。

### 企鹅养成与南极世界
- **2D 骨骼陪伴与四阶养成**：内置层级 FK 骨骼驱动与 2 节弹簧阻尼围巾物理，全场景（小屋、首页探头卡、编辑器笔袋、市集柜台、Paywall、领养仪式）实时渲染呼吸、眨眼、漫步、视线跟随、轻戳、抚摸呼噜与拎起晃动；支持领养起名、久别回归来信、四阶饱腹养成与**元气伴写加成**（饱腹 `85+` 享抚摸 `+8 XP`、写手账 `+5 小鱼干`）以及 `Lv.1–20` 亲密升级庆祝谢礼。
- **装扮与分层冰屋**：5 部位贴纸化换装与实时试穿、可装修分层手绘冰屋（墙纸、地板、窗景、摆件与扭蛋纪念品槽位）以及实时昼夜与心情驱动窗景天气。
- **探险与活动**：南极 8 地标地图探险与明信片收集、季节主题活动与小屋邮箱、写作台陪伴与环境白噪音、安静模式（Quiet Mode）统一降噪。

### 南极市集、经济系统与 Pro 权益
- **市集与盲盒扭蛋**：底部主栏**市集（Market）**整合贴纸、零食、装扮、家具、道具、扭蛋 6 大货架；提供拖拽摇杆盲盒扭蛋机、重复抽中鱼干返还与手撕牛皮贴纸袋开箱体验。
- **双价结算、账本与差额补给**：支持普通价 / Pro 会员价与限时小鱼干折扣、未购贴纸入画布试贴、离线目录缓存、小鱼干收支账本，以及鱼干不足时的快捷补给抽屉（可选激励补给 `+20` 鱼干、去写手账或解锁 Pro）。
- **Pro 权益**：个人 iCloud 私有库同步、全部信纸/字体/灵感卡与不限照片张数、商店会员折扣与月度限定装扮/家具、小鱼干 `1.5x` 写作收益、探险耗时减半与双倍明信片、每月免费连胜冻结卡、本地自定义 PNG 贴纸、**免广告一键直领全部激励奖励**，提供周/月/年订阅与一次性买断。

### 轻社交、隐私安全与平台生态
- **轻社交（零正文暴露）**：好友短码串门、每日小鱼干问候（`+5` 鱼干，`3/日`）、赠送好友贴纸包，以及拍立得/心情罐/正文可选打码分享卡。
- **隐私与安全**：PIN 码（Keychain 加盐哈希）与 Face ID 锁屏保护、后台防窥遮罩、不含日记正文的隐私友好埋点（可在 `SettingsSheet` 设置面板随时关闭）。
- **桌面小组件与提醒**：`PeelPageWidgets` 桌面/锁屏小组件及交互式摸企鹅 AppIntent（通过 App Group `group.com.peelpage.penguinjournal` 共享只读快照，同时聚合手账与独立心情投罐记录；未签名模拟器环境自动平滑降级）、企鹅口吻本地定时提醒与探险归来通知。
- **运营后台（`admin`）**：覆盖贴纸包管理（含创作者署名与销量）、道具商店、任务与成就、手账模板、季节活动、应用内公告、用户与小鱼干调账、经济与奖励规则、隐私埋点数据看板。

---

## 开发与部署

### 1. 运行领域核心检查

```bash
swift run --package-path Packages/PenguinCore PenguinCoreChecks
```

通过时会输出 `PenguinCore checks passed`。

### 2. 打开与构建 iOS 工程

使用 Xcode 16 或更新版本打开 `ios/PenguinJournal/PenguinJournal.xcodeproj`：

- 如修改了 `ios/PenguinJournal/project.yml`，可在 `ios/PenguinJournal` 目录运行 `xcodegen generate` 重新生成工程文件。
- 若仓库位于外置移动硬盘（如 exFAT 卷），命令行构建建议将 `SYMROOT` / `OBJROOT` / `SHARED_PRECOMPS_DIR` 指向 `/tmp`（详见 `docs/swarm/BUILD.md`）。
- 签名团队（`DEVELOPMENT_TEAM`）默认留空，真机调试前请填入自己的 Apple Developer Team。
- 模拟器测试内购前，请确认 Scheme 的 StoreKit 配置指向 `PenguinJournal/Products.storekit`。
- 将 `ios/PenguinJournal/PenguinJournal/Resources/Supabase.example.plist` 复制为 `Supabase.plist` 并填入项目 URL 与 anon key（带有 `YOUR_` 占位符的配置会被忽略，此时市集与账本运行在纯本地模式；`Supabase.plist` 已被 `.gitignore` 忽略，请勿提交）。
- 如需接入正式激励视频广告，在 `ios/PenguinJournal/PenguinJournal/RewardedAdService.swift` 的 `presentPlatformRewardedAd(for:)` 中绑定对应广告 SDK 回调即可。
- iCloud 容器为 `iCloud.com.peelpage.penguinjournal`，App Group 为 `group.com.peelpage.penguinjournal`。

RevenueCat / StoreKit 商品配置：
- `peelpage.pro.annual`（$29.99，7 天试用）
- `peelpage.pro.monthly`（$4.99）
- `peelpage.pro.weekly`（$1.99）
- `peelpage.pro.lifetime`（$79.99）

### 3. 初始化 Supabase 数据库与 Edge Functions

**方式一（推荐，全新或已有项目一键同步）：**
在 Supabase SQL Editor 或 `psql` 中直接执行完整引导脚本（含 `0001`–`0010` 全部表结构、RPC、RLS 与 7 语种生产目录）：

```bash
psql "$DATABASE_URL" -f supabase/bootstrap.sql
```

**方式二（按序执行增量迁移）：**

```bash
for f in supabase/migrations/00*.sql; do
  psql "$DATABASE_URL" -f "$f"
done
psql "$DATABASE_URL" -f supabase/seed.sql
```

Edge Functions 说明：
- `supabase/functions/claim-journal-reward`：校验并发放写作/连胜小鱼干奖励。
- `supabase/functions/revenuecat-webhook`：接收 RevenueCat 订阅事件，请求头需携带 `Authorization: Bearer $REVENUECAT_WEBHOOK_SECRET`。
- `apply_fish_delta` 与 `service_*` RPC 仅允许 `service_role` 调用。

### 4. 启动 Next.js 运营后台

```bash
cd admin
npm install
npm run dev
```

访问 `http://localhost:3000`。在 `admin/.env.local` 中配置环境变量：

```bash
# 连接 Supabase 正式库（不配置时自动回退到本地 admin/data/store.json）
SUPABASE_URL=https://YOUR_PROJECT.supabase.co
SUPABASE_SERVICE_ROLE_KEY=your_service_role_key

# 后台登录与 HMAC 会话签名（生产环境必须配置 ADMIN_PASSWORD）
ADMIN_EMAIL=admin@peelpage.app
ADMIN_PASSWORD=your_strong_password
ADMIN_SESSION_SECRET=your_random_session_secret

# 仅限非生产本地调试：未设置 ADMIN_PASSWORD 时设为 1 以启用默认密码 peelpage-admin
# ALLOW_DEV_DEFAULT_PASSWORD=1
```

---

## 设计与质量约束

1. **Sticker-First**：核心视觉与工具图标统一走 `StickerImageView` / `StickerArtwork`，避免主界面混用生硬的黑色系统图标。
2. **色彩与文案解耦**：明暗色值全部定义在 `Assets.xcassets` colorset 中；7 语种界面文案统一维护在 `Resources/copy*.tsv`（严格 8 列制表符分隔，`copy.txt` 与 `copy.tsv` 保持同步）。
3. **几何与无障碍**：可点击区域不小于 `44pt`，遵循 `4pt` 间距网格，适配动态字体、系统“减弱动态效果”与 App 内“安静模式”。
4. **隐私与写入安全**：打开编辑器时暂停心情罐物理模拟，正文防抖落盘；删除日记与清空本机日记均需二次确认且默认取消，清空日记不影响小鱼干与已购道具。

---

## 版本历史

### v2.1.0（2026-12）
- 底部第 4 栏升级为**市集（Market）**主导航，设置抽离为独立 `SettingsSheet`，新增底部 `+`“写手账 / 记心情”扇形快捷菜单、富交互 `AppToast` 及高清品牌图标。
- 编辑器新增**自由画布文本框（`text_box`）**（4 种底衬 + 字体/字号/墨水色/对齐/粗斜体）并与长图/PDF 导出、摘要索引及字数统计完整对齐；新增 Objective-C `AudioTapGuard` 加固端侧语音听写。
- 快速打卡支持**多选独立心情投罐**，升级 SpriteKit 异形贴纸碰撞体与 `CoreMotion` 重力倾斜/摇晃物理心情罐。
- 上线**四阶企鹅饱腹养成与元气伴写加成**、亲密升级庆祝谢礼，以及可选激励点位服务 `RewardedAdService`（Pro 会员享**免广告一键直领**）。
- 同步升级版本号至 `2.1.0`（iOS/Widgets `MARKETING_VERSION = 2.1.0`、`CURRENT_PROJECT_VERSION = 3`，Admin `version = 2.1.0`），并更新全套项目文档与审计报告。

### v2.0.0（2026-12）
- 完整集成 P1 全套功能（手账/模板/回顾、企鹅养成与冰屋探险、任务/扭蛋/双价商店、轻社交、小组件与运营后台）。
- 完成 V2 触感手账视觉重构、2D 剪纸骨骼动画引擎、内置手写字体与 6 组物理音效。
- 落地生产目录与 7 语种同步迁移（`0008`–`0010`、`bootstrap.sql`）、XcodeGen 工程配置、移除演示假数据，并加固锁屏、Keychain 与运营后台 HMAC 鉴权。
- 同步升级版本号至 `2.0.0`（iOS `MARKETING_VERSION = 2.0.0`、`CURRENT_PROJECT_VERSION = 2`，Admin `version = 2.0.0`）。

### v1.0.0（P0）
- 完成 PeelPage P0 基础闭环：本地手账与拼贴画布、三种月历与心情罐、PIN/Face ID、Pro iCloud 同步、7 语种本地化、贴纸商店与小鱼干账本、Sign in with Apple 及基础运营后台。
