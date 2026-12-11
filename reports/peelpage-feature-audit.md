# PeelPage 功能实现审计报告（`v2.1.0` / Build `3` 实盘对照）

本报告基于仓库当前实际代码基线（**`v2.1.0`**，iOS `MARKETING_VERSION = 2.1.0` / `CURRENT_PROJECT_VERSION = 3`，运营后台 `peelpage-admin@2.1.0`），对 P0 首发需求、P1/P2 拓展需求、V2 触感视觉与骨骼重构以及 `v2.1.0` 体验与商业化升级进行全量核对。

---

## 1. 产品架构与核心取舍（当前实际形态）

| 维度 | 早期立项假设 | `v2.1.0` 实际落地结果 |
| --- | --- | --- |
| 主导航与信息架构 | 底部含“极简/企鹅”双模式切换与“书架（Shelf）”页 | 企鹅 Pip 确立为核心陪伴角色，移除二元模式切换（由“安静模式”统一降噪）；底部 Dock 升级为 **日记 / 日历 / 小屋 / 市集（Market）** 四主栏 + 中央 **`+` 扇形新建菜单（写手账 / 记心情）**，设置抽离为独立模态页 **`SettingsSheet`**（`peelpage://settings`） |
| 手账创作与自由画布 | 线性文本 + 贴纸/照片/胶带/便签拼贴 | 棉纸点阵多主题画布（TextKit 2 + 长条拼贴层），新增**自由文本框（`text_box`）**（点按纸面任意处放置，含透明/纸卡/胶带/便签 4 种底衬、字体/字号 `10–48pt`/墨水色/对齐/粗斜体）、撤销/重做、拼贴组合、场景模板、端侧语音听写（带 Obj-C `AudioTapGuard` 异常防护）与可选端侧 Apple Intelligence 企鹅小记 |
| 心情打卡与物理心情罐 | 打卡强制生成日记记录，基础物理瓶 | 支持**多选心情（`1+`）独立投入心情罐**（`StickerJarRecord.entryId == nil`，无需生成空白日记页），自动同步微任务、小组件、心情统计与小屋天气；升级 SpriteKit 异形贴纸碰撞体与 `CoreMotion` 重力倾斜/摇晃脉冲物理引擎 |
| 企鹅养成与互动 | 写日记解锁每日 1 次喂食，3 档静态装扮 | **19 骨骼 2D 剪纸正向运动学（FK）+ 2 节弹簧围巾物理引擎**全场景实时驱动；**四阶饱腹状态**（饥饿/嘴馋/惬意/元气满满 `85+`），元气态享抚摸 `+8 XP` 与写手账 `+5 小鱼干` 加成；`Lv.1–20` 亲密成长、升级庆祝谢礼（`+15/+30` 鱼干）、5 槽位换装、分层冰屋装修与南极 8 地标探险 |
| 商业化与激励机制 | 单一鱼干 + Pro 订阅/买断，无任何广告点位 | 保持**零横幅/零插屏广告、零鱼干内购包**；新增克制可选的 **`RewardedAdService` 激励点位**（每日免费爱心加餐 `2/日`、鱼干差额 `+20` 补给 `3/日`、亲密升级谢礼双倍），**Pro 会员享免广告一键直领全部激励奖励** |
| 轻社交与隐私底线 | 排除情侣绑定与公开 UGC 模板广场 | 日记正文、照片与心情**绝不上传业务服务器或暴露给好友**；保留好友短码串门、每日问候（`+5` 鱼干，`3/日`）、赠送贴纸包、正文可选打码分享卡，模板由运营后台统一策划下发 |

---

## 2. P0 核心需求验收对照

| 需求编号 | `v2.1.0` 状态 | 实际代码实现与说明 |
| --- | --- | --- |
| F-01-01 轻量富文本 | 已完成 | 标题、正文、多款手写/圆体字体、字号、行距、清单、可切换灵感卡均已落地（`EditorScreen.swift`） |
| F-01-02 自由画布 | 已完成（含 `v2.1.0` 增强） | 支持照片（免费页 3 张 / Pro 不限）、贴纸、和纸胶带、便签及 **`v2.1.0` 自由文本框（`FreeTextPieceView`）**，含选区控制柄、图层上下移动、删除及完整撤销/重做栈（`EditorComposerView.swift`、`EditorUndoManager.swift`） |
| F-01-03 渲染与防抖性能 | 已完成 | 打开编辑器期间自动暂停心情罐 SpriteKit 物理模拟；300ms 防抖落盘 + 关闭/切后台强制保存；`CanvasSummaryCache` 按内容与画布哈希缓存字数与拼贴摘要 |
| F-02-01 时间轴与首页 | 已完成（含 `v2.1.0` 增强） | 含小屋实时探头横幅（联动饱腹阶梯与升级提示）、可换题今日手撕灵感卡、当日篇数角标、近 7 日企鹅心情印章（点击可查看当日详情）、拍立得页卡与折叠时间轴双视图、多维筛选（`#标签`/心情/照片/贴纸）与自定义手账本封面 |
| F-02-02 三视角月历 | 已完成 | 和纸胶带分段器切换**心情（默认）/ 照片 / 贴纸**三视角，支持同日多篇手账与当日独立心情投罐明细查看及增删（`CalendarScreen.swift`） |
| F-02-03 物理心情罐 | 已完成（含 `v2.1.0` 增强） | 橡木桌玻璃梅森罐，SpriteKit 异形轮廓碰撞体 + `CoreMotion` 真机倾斜与摇晃脉冲（含无陀螺仪环境模拟摇晃）、点击偷看详情、罐内直接投颗心情、记录满天数领 `+50` 小鱼干月度奖励及心情罐分享卡 |
| F-03-01 模式与降噪 | 已演进完成 | 按产品最终决策移除二元模式切换，小屋与企鹅常驻；在 `SettingsSheet` 提供**安静模式（Quiet Mode）**，一键收敛循环动效、音效、触感与提醒 |
| F-03-02 小鱼干经济结算 | 已完成 | 支持手账首篇/续篇、7 日连胜、元气伴写加成、微任务、成就、探险归来、心情罐月奖、久别回归礼、亲密升级礼与差额补给；本地账本优先落盘并通过幂等键与 Supabase `claim-journal-reward` / `claim_reward` 同步 |
| F-05-01 本地持久化 | 已完成 | SwiftData 双容器隔离（日记库与商业账本库分离），清空本机日记需二次确认且不影响小鱼干余额与已购贴纸/装扮/家具 |
| F-05-02 Pro iCloud 同步 | 已完成（待真机签名联调） | Pro 开启后切换个人私有 CloudKit 容器（`iCloud.com.peelpage.penguinjournal`），所有 `@Model` 字段均遵循 CloudKit 默认值与可选关系约束，编辑器打开期间禁止切库以保障写入安全 |
| F-05-03 隐私锁与凭据安全 | 已完成 | PIN 码（Keychain SHA-256 加盐哈希）+ Face ID 解锁、后台毛玻璃防窥遮罩、锁屏态深链延迟执行隔离（`LockScreen.swift`、`RootView.swift`） |
| F-06-01 商业化与 Paywall | 已完成（待线上商品联调） | StoreKit 2（`Products.storekit` 周/月/年/买断 4 档商品）+ `revenuecat-webhook` Edge Function + V2 极光皇冠企鹅邀请函 Paywall + `RewardedAdService` Pro 免广告直领权益 |
| F-06-02 七语种本地化 | 已完成 | `en / ja / ko / de / fr / es / zh` 全部 `copy*.tsv` 严格 8 列对齐，`copy.txt` 镜像同步，Info.plist 与 Bundle 本地化脚本支持应用内即时切换语言 |
| F-07-01 ~ 04 市集、试贴与账本 | 已完成 | 底部第 4 栏**市集（Market）**整合贴纸、零食、装扮、家具、道具、扭蛋 6 大分类；支持未购贴纸入画布试贴（结算前带锁态）、普通价/Pro 价/限时折扣双价结算、离线目录缓存、小鱼干收支账本与 Sign in with Apple 账号绑定 |
| F-08-01 ~ 04 运营后台（`admin`） | 已完成 | Next.js 15 + React 19 + Tailwind CSS 后台（`peelpage-admin@2.1.0`），覆盖贴纸包（含作者署名与销量）、道具商店、任务与成就、手账模板、季节活动、应用内公告、用户与鱼干调账、经济规则配置及隐私埋点看板，具备 HMAC 会话签名鉴权与本地 `store.json` 回退能力 |

---

## 3. P1 / P2、V2 与 `v2.1.0` 拓展能力完成度总览

| 模块 | 代表文件 | 当前状态 |
| --- | --- | --- |
| 场景模板与后台远程下发 | `TemplateModels.swift`、`TemplateService.swift`、`TemplatePickerSheet.swift`、`admin/app/templates` | **已完成** |
| 端侧语音听写（含硬件异常防护） | `DictationService.swift`、`AudioTapGuard.h/.m`、`PenguinJournal-Bridging-Header.h` | **已完成**（`requiresOnDeviceRecognition = true`，安全拦截无麦克风/路由切换底层 `NSException`） |
| 端侧 Apple Intelligence 企鹅小记 | `EditorPenguinNote.swift`、`ShelfView.swift` | **已完成**（`#if canImport(FoundationModels)` 守卫，默认关闭，日记不出设备） |
| 长图 / Pro PDF 导出与翻页阅读态 | `ExportRenderer.swift`、`ReadingModeView.swift`、`ShareCardView.swift` | **已完成**（完整还原便签与 `v2.1.0` 自由文本框样式） |
| 月报 / 年报与年度像素热力图 | `ReportView.swift` | **已完成**（含独立心情投罐统计与月份下钻阅读） |
| 2D 剪纸骨骼引擎与全场景活体企鹅 | `SkeletonRig.swift`、`PenguinSkeletonRig.swift`、`InteractivePenguinView.swift` | **已完成**（19 骨骼 FK + 2 节弹簧围巾 + 12 组动画状态 + 预留 `ExternalPenguinRigAdapter`） |
| 四阶饱腹养成与元气伴写加成 | `Penguin.swift`、`PenguinStore.swift`、`PenguinRoomView.swift`、`PenguinInteractionViews.swift` | **已完成（`v2.1.0`）** |
| 拖拽摇杆扭蛋机与手撕贴纸袋开箱 | `GachaView.swift`、`ShopViews.swift` | **已完成**（含重复抽中鱼干返还与小屋纪念摆件解锁） |
| 南极 8 地标探险、季节活动与邮箱 | `AdventureService.swift`、`WorldMapView.swift`、`EventViews.swift`、`MailboxView.swift` | **已完成** |
| 好友短码串门、问候与赠礼 | `FriendsService.swift`、`FriendsView.swift`、`0005_social.sql` | **已完成** |
| 桌面/锁屏小组件与交互式摸企鹅 | `PeelPageWidgets/`、`WidgetSnapshotStore.swift`、`PetPenguinIntent.swift` | **已完成**（支持 App Group 快照共享与未签名环境平滑降级） |
| 克制激励视频点位与 Pro 免广告直领 | `RewardedAdService.swift`、`PenguinInteractionViews.swift`、`ShopViews.swift`、`PaywallView.swift` | **已完成（`v2.1.0`）**（预留 `presentPlatformRewardedAd` 第三方 SDK 接入点） |
| 数据库一键引导与 7 语种生产目录 | `supabase/bootstrap.sql`、`supabase/migrations/0001`–`0010` | **已完成** |

---

## 4. 正式上架前外部环境配置清单

代码与本地/模拟器闭环均已就绪，正式发布至 App Store 与生产环境前仅需完成以下外部凭据接入：

1. **Apple Developer 签名与容器**：在 Xcode / `project.yml` 填入正式 `DEVELOPMENT_TEAM`，在开发者后台开启 `iCloud.com.peelpage.penguinjournal`（CloudKit）与 `group.com.peelpage.penguinjournal`（App Group）。
2. **Supabase 生产库部署**：在正式 Supabase 实例执行 `supabase/bootstrap.sql`，部署 `claim-journal-reward` 与 `revenuecat-webhook` 两个 Edge Functions，并将线上 URL 与 `anon key` 写入本地未追踪的 `ios/PenguinJournal/PenguinJournal/Supabase.plist`（生产运营若需服务端校验 `ad_fish_topup` / `penguin_energized_bonus` / `penguin_level_gift`，可在后台 `app_remote_config.reward_rules` 同步添加对应规则键）。
3. **StoreKit / RevenueCat 生产联调**：在 App Store Connect 配置 `peelpage.pro.annual` / `monthly` / `weekly` / `lifetime` 四档商品并与 RevenueCat Webhook 密钥联通。
4. **激励视频 SDK 接入（可选）**：如需向免费用户展示真实激励视频广告，在 `RewardedAdService.presentPlatformRewardedAd(for:)` 中接入 AdMob / AppLovin MAX / Unity LevelPlay 广告单元回调即可（Pro 会员走免广告直领分支，不受影响）。
