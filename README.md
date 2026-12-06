# PeelPage

![Version](https://img.shields.io/badge/version-2.0.0-8AA889) ![Platform](https://img.shields.io/badge/platform-iOS%2017%2B-D9B48B) ![Admin](https://img.shields.io/badge/admin-Next.js%2015-2E2319) ![License](https://img.shields.io/badge/license-See%20LICENSE-blue)

企鹅手账 **PeelPage**（当前版本 **`v2.0.0`** / iOS Build `2`）——一款以手账质感、2D 剪纸骨骼动态企鹅与隐私优先为核心的 iOS 日记应用及配套运营平台。

日记正文与个人照片始终留在设备本地（开启 Pro 后可选同步至个人 iCloud 私有库）；贴纸商店、小鱼干账本、任务与扭蛋、好友轻互动及会员状态由 Supabase 与 Next.js 运营后台支撑。

---

## v2.0.0 版本亮点

- **V2 触感手账视觉全面重塑**：引入内置手写展示字体（`PatrickHand-Regular.ttf`、`Gaegu-Bold.ttf`）、棉纸颗粒肌理、手撕毛边纸卡、和纸胶带分段器、缝线胶囊按钮、火漆印章及全局飞入动效，重绘小屋、首页、月历、编辑器、南极贴纸摊与 Pro 邀请函 6 大核心页面，并完善深色模式对比度与动态字体支持。
- **2D 剪纸骨骼动画引擎**：在 `PenguinCore` 与 iOS 端内置层级正向运动学（FK）骨骼驱动与 2 节弹簧阻尼围巾物理，实现自然眨眼、呼吸、摇摆漫步、视线跟随、轻戳、长按抚摸呼噜、拎起晃动与设备摇晃反馈；企鹅 Pip 在小屋、首页探头卡、编辑器笔袋边缘、贴纸摊柜台、Paywall、领养仪式等所有场景均以活体骨骼渲染。
- **手账触感音效**：内置 6 组 `.wav` 手账物理音效（翻页撕纸、落贴、盖章、鱼干咀嚼、扭蛋棘轮、轻响提示音），并完整遵循系统“减弱动态效果”与 App 内“安静模式”。
- **生产目录同步与工程加固**：新增 `supabase/bootstrap.sql` 一键全量初始化脚本与 `0008`–`0010` 生产迁移（7 语种完整商品目录、扭蛋纪念摆件槽位、前后端 1:1 任务与成就同步、后台埋点汇总 RPC），移除演示假数据注入（`DemoSeeder`），引入 XcodeGen `project.yml` 工程声明，并加固锁屏、Keychain 凭据存储与运营后台 HMAC 会话鉴权。

---

## 目录结构

- `ios/PenguinJournal`：iOS 17+ SwiftUI 主工程与 `PeelPageWidgets` 桌面/锁屏小组件（Bundle ID `com.peelpage.penguinjournal` / `com.peelpage.penguinjournal.widgets`），含 XcodeGen 配置文件 `project.yml`
  - `PenguinJournal/Resources/Assets.xcassets`：所有语义化明暗色板、模块化企鹅骨骼部件、分层小屋/摊位场景、贴纸与文具素材
  - `PenguinJournal/Resources/Fonts`：手写展示字体（`PatrickHand-Regular.ttf`、`Gaegu-Bold.ttf`）
  - `PenguinJournal/Resources/Sounds`：6 组触感 `.wav` 音效
  - `PenguinJournal/Resources/copy*.tsv`：7 语种界面文案表（8 列：`key` + `en` / `ja` / `ko` / `de` / `fr` / `es` / `zh`；`copy.txt` 与 `copy.tsv` 保持镜像同步）
- `Packages/PenguinCore`：Swift 领域核心包，封装奖励结算、双价商店、连胜与冻结卡、日期/探险/任务、画布布局、权限规则与 2D 骨骼动画引擎（`SkeletonRig`），附 `PenguinCoreChecks` 自检可执行目标
- `supabase`：数据库表结构、RLS 策略、奖励/经济/任务/社交 RPC、Edge Functions 与一键启动脚本
  - `supabase/bootstrap.sql`：整合迁移 `0001`–`0010` 与生产目录种子的完整初始化脚本
  - `supabase/migrations/0001_init.sql` – `0010_audit_fixes_and_sync.sql`：增量数据库迁移
  - `supabase/functions/claim-journal-reward` & `revenuecat-webhook`：日记奖励发放与 RevenueCat 订阅 Webhook
- `shared/seed-catalog.json`：6 个基础贴纸包的种子数据（iOS 端在 `ios/PenguinJournal/PenguinJournal/Resources/seed-catalog.json` 保留同步副本，修改后需保持两端一致）
- `admin`：Next.js 15 + React 19 + Tailwind CSS 运营后台
- `docs/swarm`：P1 / V2 设计规范与集成追踪文档

---

## 核心功能

### 手账、日历与回顾
- **写作与拼贴画布**：奶油点阵信纸与多款纸张主题、富文本、灵感提示、待办清单、照片贴纸（免费页最多 3 张，Pro 不限）、长条画布滚动、选区控制柄、撤销/重做、常用拼贴组合、保存盖章结算仪式、缝线帆布笔袋工具栏。
- **快速记录与端侧智能**：10 秒极速心情打卡、场景化手账模板（支持运营后台远程下发）、端侧语音听写、可选端侧 Apple Intelligence 企鹅小记（默认关闭，日记正文不出设备）。
- **多维回顾与导出**：按标签/心情/图文筛选、按年月折叠时间轴与“往年今日”回忆卡、三种月历视图（默认心情贴纸视图）、年度像素热力图、物理玻璃瓶心情罐与月度完成奖励、月报/年报、翻页阅读态、长图与 PDF 导出、手账本封面自定义。

### 企鹅养成与南极世界
- **陪伴与互动**：领养起名仪式与欢迎礼、久别回归来信、购买零食投喂与三维状态成长（饱腹/亲密/心情）、全场景 2D 骨骼互动企鹅、写作台陪伴与环境白噪音。
- **装扮与分层冰屋**：5 部位贴纸化换装与实时试穿、可装修分层手绘冰屋（墙纸、地板、窗景、摆件与扭蛋纪念品槽位）以及昼夜天气窗景。
- **探险与活动**：南极地图探险与明信片收集、季节主题活动与小屋邮箱、安静模式统一降噪与导航。

### 经济系统、任务与 Pro 权益
- **成长与扭蛋**：每日 3 件微任务、里程碑成就、连胜冰块冻结卡与补签、拖拽摇杆盲盒扭蛋机与手撕贴纸袋开箱体验。
- **双价商店与账本**：普通价 / Pro 专属价与限时小鱼干折扣、本机目录缓存、小鱼干收支账本。
- **Pro 权益**：iCloud 私有库同步、额外信纸/字体与不限照片张数、月度限定装扮/家具、探险耗时减半与双倍明信片、每月免费冻结卡、本地自定义 PNG 贴纸、永无广告，提供周/月/年订阅与一次性买断。

### 轻社交、隐私安全与平台生态
- **轻社交（零正文暴露）**：好友短码串门、每日小鱼干问候、赠送好友贴纸包，以及拍立得/心情罐/手账局部隐私分享卡。
- **隐私与安全**：PIN 码与 Face ID 锁屏保护、Keychain 安全凭据、不含日记正文的隐私友好埋点（可在书架设置关闭）。
- **桌面小组件与提醒**：`PeelPageWidgets` 桌面/锁屏小组件及交互式摸企鹅 AppIntent（通过 App Group `group.com.peelpage.penguinjournal` 共享只读快照；未签名模拟器环境自动降级为标准 `UserDefaults` 与占位快照）、企鹅口吻本地定时提醒与探险归来通知。
- **运营后台（`admin`）**：覆盖贴纸包管理、道具商店、任务与成就、手账模板、季节活动、应用内公告、用户与小鱼干调账、经济与奖励规则、隐私埋点数据看板。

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
- 签名团队（`DEVELOPMENT_TEAM`）留空，真机调试前请填入自己的 Apple Developer Team。
- 模拟器测试内购前，请确认 Scheme 的 StoreKit 配置指向 `PenguinJournal/Products.storekit`。
- 将 `ios/PenguinJournal/PenguinJournal/Resources/Supabase.example.plist` 复制为 `Supabase.plist` 并填入项目 URL 与 anon key（带有 `YOUR_` 占位符的配置会被忽略，此时商店与账本运行在纯本地模式；`Supabase.plist` 已被 `.gitignore` 忽略，请勿提交）。
- iCloud 容器为 `iCloud.com.peelpage.penguinjournal`，App Group 为 `group.com.peelpage.penguinjournal`。

RevenueCat 商品配置：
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
2. **色彩与文案解耦**：明暗色值全部定义在 `Assets.xcassets` colorset 中；7 语种界面文案统一维护在 `Resources/copy*.tsv`（严格 8 列制表符分隔）。
3. **几何与无障碍**：可点击区域不小于 `44pt`，遵循 `4pt` 间距网格，适配动态字体与系统“减弱动态效果”。
4. **隐私与写入安全**：打开编辑器时暂停心情罐物理模拟，正文防抖落盘；删除日记与清空本机日记均需二次确认且默认取消，清空日记不影响小鱼干与已购道具。

---

## 版本历史

### v2.0.0（2026-12）
- 完整集成 P1 全套功能（手账/模板/回顾、企鹅养成与冰屋探险、任务/扭蛋/双价商店、轻社交、小组件与运营后台）。
- 完成 V2 触感手账视觉重构、2D 剪纸骨骼动画引擎、内置手写字体与 6 组物理音效。
- 落地生产目录与 7 语种同步迁移（`0008`–`0010`、`bootstrap.sql`）、XcodeGen 工程配置、移除演示假数据，并加固锁屏、Keychain 与运营后台 HMAC 鉴权。
- 同步升级版本号至 `2.0.0`（iOS `MARKETING_VERSION = 2.0.0`、`CURRENT_PROJECT_VERSION = 2`，Admin `version = 2.0.0`）。

### v1.0.0（P0）
- 完成 PeelPage P0 基础闭环：本地手账与拼贴画布、三种月历与心情罐、PIN/Face ID、Pro iCloud 同步、7 语种本地化、贴纸商店与小鱼干账本、Sign in with Apple 及基础运营后台。
