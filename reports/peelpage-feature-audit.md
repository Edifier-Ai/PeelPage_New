# PeelPage 功能实现审计报告（`v2.2.0` / Build `4`）

本报告基于仓库 `v2.2.0` 代码基线（iOS 与小组件 `MARKETING_VERSION = 2.2.0` / `CURRENT_PROJECT_VERSION = 4`，Android `versionName = "2.2.0"` / `versionCode = 4`，运营后台 `peelpage-admin@2.2.0`），记录各子系统的设计方案、实际实现与运行前置条件。

---

## 1. 系统架构与产品形态对照

| 模块 | 初始方案 | 当前实现（`v2.2.0`） |
| --- | --- | --- |
| 客户端平台与资源管线 | 单一 iOS iPhone 竖屏工程 | iOS 启用 iPhone + iPad 通用架构（`TARGETED_DEVICE_FAMILY = "1,2"`）；新增 Android 原生 11 模块 Jetpack Compose 客户端（`android/`）；建立 `shared/` 跨端资源源目录，通过 `PeelSharedAssetsPlugin` 在 Android 构建期自动同步贴纸美术、7 语种文案、字体、音效、色板与商品种子 |
| 主导航与弹窗层级 | 底部包含二元模式切换与“书架”页 | 移除二元模式切换（由“安静模式”统一控制动效与声音）；双端底部主栏统一为 **日记 / 日历 / 小屋 / 市集（Market）** + 中央 **`+` 新建菜单（写手账 / 记心情）**；设置独立为模态面板 `SettingsSheet`（`peelpage://settings`）；iOS 通过透传窗口 `AppToastWindowPresenter` 在模态页上方渲染交互式提示条 |
| 编辑器与自由画布 | 线性文本与贴纸/照片/胶带/便签拼贴 | 支持多款基础与插画信纸（新增 10 款 `paper_art_*` 主题）、富文本、清单、灵感提示、照片（免费页最多 3 张，Pro 无上限）、贴纸、胶带、便签与**自由文本框（`text_box`）**（含透明/纸卡/胶带/便签 4 种底衬及字体、字号 `10–48pt`、颜色、对齐、粗斜体），并与撤销栈、全文 RTF/画布检索索引（`CanvasSummaryCache`）及长图/PDF 导出对齐 |
| 心情记录与物理心情罐 | 打卡绑定日记页，基础碰撞模拟 | 支持一次多选心情（`1+`）独立投入心情罐（`entryId == nil`），数据联动每日任务、桌面小组件、统计报表与小屋窗景；iOS 采用 SpriteKit 异形碰撞体 + `CoreMotion` 传感器输入（带静止休眠节电机制），Android 采用 JBox2D 物理引擎 + 加速度计输入 |
| 企鹅骨骼动画与养成 | 写日记解锁每日单次投喂，3 档静态换装 | 双端内置 19 骨骼 2D 正向运动学（FK）与双节弹簧围巾物理引擎（`SkeletonRig`），全场景动态渲染；实现四阶饱腹状态（饥饿 `<35` / 有点馋 `35–59` / 惬意 `60–84` / 元气 `85–100`），元气态下抚摸获 `+8 XP`、写手账额外获 `+5` 小鱼干；支持 `Lv.1–20` 亲密等级、升级谢礼（`+15/+30` 小鱼干）、5 槽位换装、分层冰屋布置与南极 8 地标探险 |
| 市集目录与商业化 | 6 套基础贴纸包，单一内购订阅 | 扩充至 **15 套贴纸/和纸胶带/拍立得相框包** 及新增 44 项零食、装扮、家具、礼包/道具与扭蛋藏品（迁移 `0012`）；无横幅与插屏广告、无小鱼干内购包，通过 `RewardedAdService` 提供 3 处可选激励点位（每日免费加餐 `2/日`、差额补给 `+20` 小鱼干 `3/日`、升级谢礼翻倍），Pro 会员直接免广告领取；iOS 接入 StoreKit 2，Android 接入 Google Play Billing 7，服务端通过 `sync_client_pro_status` 保护永久买断与后台赠予权益 |
| 隐私、分析与运营后台 | 本地锁屏与基础后台表单 | 日记正文与照片仅保存在设备本地（iOS Pro 可选私有 CloudKit 同步，Android Pro 可选本地加密云备份导出/恢复）；双端锁屏采用 PIN + 生物识别（iOS Keychain + Face ID，Android Tink AEAD + BiometricPrompt）；接入无 IDFA 隐私安全 Firebase Analytics（过滤正文与图片字段，无配置文件时自动静默降级）；Next.js 15 运营后台（`v2.2.0`）增加登录限流、服务端动作幂等校验、上传图片二进制魔数检测、安全响应头与全局错误边界 |

---

## 2. 核心需求与子系统状态核对

| 模块 | 实现位置 | 状态 | 说明 |
| --- | --- | --- | --- |
| 富文本与自由拼贴画布 | iOS `EditorScreen.swift`、`EditorComposerView.swift`；Android `feature/journal/Editor*.kt` | 已完成 | 涵盖自由文本框、便签、胶带、相框、照片、贴纸、图层排序、拼贴组合收藏与撤销/重做 |
| 场景模板与远程下发 | iOS `TemplateService.swift`；Android `PeelAppStore.kt`；后台 `admin/app/templates` | 已完成 | 支持内置模板与 Supabase 远程配置模板拉取 |
| 端侧语音听写与端侧摘要 | iOS `DictationService.swift` + `AudioTapGuard.h/.m`、`EditorPenguinNote.swift`；Android `DictationController.kt` | 已完成 | iOS 通过 Obj-C 异常边界捕获 `AVAudioEngine` 硬件格式异常；Apple Intelligence 企鹅小记默认关闭且仅在端侧可用设备展示 |
| 首页、全文检索与多维筛选 | iOS `JournalHomeView.swift`、`JournalStore.swift`；Android `JournalHomeScreen.kt` | 已完成 | 索引覆盖标题、RTF/RTFD 正文与画布文本框内容；支持 `#标签`、心情、照片、贴纸筛选及手账本封面定制 |
| 三视角月历、物理罐与报表 | iOS `CalendarScreen.swift`、`ReportView.swift`；Android `feature/calendar/*.kt` | 已完成 | 默认心情贴纸视角，含月度集满天数 `+50` 小鱼干奖励、月报/年报与年度像素热力图 |
| 长图 / PDF 导出与阅读态 | iOS `ExportRenderer.swift`、`ReadingModeView.swift`；Android `ExportRenderer.kt`、`ReadingModeDialog.kt` | 已完成 | 完整还原信纸底纹、贴纸、便签与自由文本框样式 |
| 企鹅养成、冰屋、探险与季节活动 | `PenguinCore`；iOS `PenguinRoomView.swift`、`AdventureService.swift`、`EventViews.swift`；Android `feature/penguin/*.kt` | 已完成 | 含四阶饱腹度、元气伴写加成、久别回归来信、南极 8 地标明信片与 14 天双轨季节活动 |
| 南极市集、扭蛋机与双价账本 | iOS `ShopViews.swift`、`GachaView.swift`、`CommerceService.swift`；Android `feature/market/*.kt` | 已完成 | 6 大分类货架、未购贴纸画布试贴、礼包自动拆包入库、离线扭蛋与奖励队列重放、小鱼干账本 |
| 轻社交、信箱与隐私分享卡 | iOS `FriendsView.swift`、`MailboxView.swift`、`ShareCardView.swift`；Android `feature/social/*.kt` | 已完成 | 好友短码串门、每日问候（`+5` 小鱼干，`3/日`）、贴纸包赠礼（双行死锁防护锁）、最低版本过滤公告与可选正文打码分享卡 |
| 桌面小组件与本地提醒 | iOS `PeelPageWidgets/`（12 种心情表情渲染）；Android `widget/*GlanceWidget.kt` | 已完成 | 通过 App Group（iOS）与共享快照存储（Android）同步只读状态与桌面摸企鹅交互 |
| 数据库迁移与 Edge Functions | `supabase/migrations/0001`–`0012`、`supabase/bootstrap.sql`、`supabase/functions/*` | 已完成 | `bootstrap.sql` 整合 `0001`–`0012` 全部表结构、RLS 时间窗策略、幂等扣减/领奖 RPC 与 15 包生产目录；`revenuecat-webhook` 采用恒定时间密钥比对 |
| 运营后台（`admin`） | `admin/app/*`、`admin/lib/*`、`admin/components/*` | 已完成 | 9 大运营模块全部就绪，侧边栏与登录页展示 `v2.2.0` 版本号，支持 Supabase 正式库与本地 `store.json` 双模式运行 |

---

## 3. 生产环境部署前置条件

仓库代码、自动化自检与本地/模拟器构建均已验证通过；正式上线前需在目标部署环境配置以下外部凭据（均已通过 `.gitignore` 隔离，禁止提交至代码仓库）：

1. **客户端签名与商店配置**：iOS 在 `project.yml` / Xcode 配置正式 `DEVELOPMENT_TEAM` 并开通 `iCloud.com.peelpage.penguinjournal` 与 `group.com.peelpage.penguinjournal`；Android 配置正式签名密钥并在 Google Play Console 创建与 `peelpage.pro.annual` / `monthly` / `weekly` / `lifetime` 对应的商品项。
2. **Supabase 实例与 Webhook**：在生产数据库执行 `supabase/bootstrap.sql`，部署 `claim-journal-reward` 与 `revenuecat-webhook`（配置环境变量 `REVENUECAT_WEBHOOK_SECRET`），并分别将项目 URL 与 `anon key` 填入本地 `ios/PenguinJournal/PenguinJournal/Supabase.plist` 与 `android/app/src/main/assets/supabase.json`。
3. **Firebase Analytics 配置文件（可选）**：如需启用线上埋点上报，在 iOS 放置 `ios/PenguinJournal/PenguinJournal/Resources/GoogleService-Info.plist`，在 Android 放置 `android/app/google-services.json`（仓库内已提供对应 `.example` 模板）。
4. **第三方激励视频 SDK 绑定（可选）**：如需向免费用户展示真实激励视频，分别在 iOS `RewardedAdService.swift` 的 `presentPlatformRewardedAd(for:)` 与 Android `RewardedAdService.kt` 中绑定对应广告平台回调。
