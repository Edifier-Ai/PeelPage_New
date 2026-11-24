# PeelPage

企鹅手账 PeelPage 的 P0。日记只留在手机上。商店、小鱼干和会员走 Supabase。这台电脑用 Xcode 27.2 编过 Debug 模拟器包（iPhone Duo，iOS 27.2），并在模拟器里打开过。签名团队仍是空的，真机还没装过。

## 目录

- `ios/PenguinJournal`：iOS 17 SwiftUI 工程，包名 `com.peelpage.penguinjournal`
- `Packages/PenguinCore`：奖励、双价、日期、画布和权限规则
- `supabase`：表、RLS、奖励 RPC、RevenueCat webhook
- `shared/seed-catalog.json`：6 个贴纸包的种子。iOS 包里有一份拷贝，改完需要再复制到 `ios/PenguinJournal/PenguinJournal/Resources/seed-catalog.json`。界面文案在 `copy.tsv`，`copy.txt` 是同一份，避免 Xcode 漏掉 tsv
- `admin`：Next.js 运营后台

## 领域检查

```bash
swift run --package-path Packages/PenguinCore PenguinCoreChecks
```

通过时打印 `PenguinCore checks passed`。

## 打开 iOS

用 Xcode 16 或更新版本打开 `ios/PenguinJournal/PenguinJournal.xcodeproj`。签名团队填自己的 Apple Developer Team。模拟器运行前，在 scheme 里确认 StoreKit 配置指向 `PenguinJournal/Products.storekit`。

把 `Resources/Supabase.example.plist` 复制成 `Resources/Supabase.plist`，填入项目 URL 和 anon key。文件名带 `YOUR_` 的钥匙会被忽略，这时商店和账本只在本机。`Supabase.plist` 不要提交。

iCloud 容器是 `iCloud.com.peelpage.penguinjournal`。Pro 开关打开后，日记库切到 CloudKit 私有库，小鱼干库仍然只在本机和 Supabase。

RevenueCat 商品：

- `peelpage.pro.annual` $29.99，7 天试用
- `peelpage.pro.monthly` $4.99
- `peelpage.pro.weekly` $1.99
- `peelpage.pro.lifetime` $79.99

## 后台

```bash
cd admin
npm install
npm run dev
```

浏览器打开 http://localhost:3000 。演示账号 `admin@peelpage.app` / `peelpage-admin`。没有配置 Supabase 时，数据写在 `admin/data/store.json`。演示用户是 `PG-8492A1`（320 小鱼干，不是 Pro）和 `PG-PRO001`（80 小鱼干，永久 Pro）。

连上正式库时，在 `admin/.env.local` 写入：

```
SUPABASE_URL=https://YOUR_PROJECT.supabase.co
SUPABASE_SERVICE_ROLE_KEY=service_role_key
ADMIN_EMAIL=admin@peelpage.app
ADMIN_PASSWORD=换成你的密码
```

数据库：

```bash
psql "$DATABASE_URL" -f supabase/migrations/0001_init.sql
psql "$DATABASE_URL" -f supabase/seed.sql
```

`apply_fish_delta` 和 `service_*` 只允许 service role 调用。RevenueCat webhook 指向 `supabase/functions/revenuecat-webhook`，请求头 `Authorization: Bearer $REVENUECAT_WEBHOOK_SECRET`。

## P0 里有什么

写作（富文本、灵感、清单）、拼贴画布、时间线、三种月历、心情罐、极简或企鹅底栏、小鱼干提示、本机日记库、Pro 的 iCloud、PIN 和 Face ID、无广告的 Pro 付费墙、英日韩德法西加中文界面、贴纸店和试贴、双价、本机目录缓存、小鱼干账本、Sign in with Apple、运营后台的贴纸、用户和经济数值。

免费信纸只有奶油底。一页免费照片最多 3 张。额外信纸、字体和照片张数属于 Pro。语音和手写笔不在这一版。

## P1 里有什么

- **手账与回顾**：10 秒极速心情打卡（A1）、场景化手账模板与后台下发模板（A2）、标签/心情/图文筛选（A3）、按年月折叠时间轴与“往年今日”回忆卡（A4）、年度像素热力图与月报/年报（A8）、心情罐点击回顾与月度完成奖励（B8）、画布撤销/重做与常用拼贴组合（A9）、翻页阅读态与长图/PDF 导出（A6）、手账本封面自定义（A7）、端侧语音听写与可选端侧 Apple Intelligence 企鹅小记（A10，默认关闭，日记正文不出设备）。
- **企鹅养成与南极世界**：领养起名仪式与欢迎礼（F2）、回归来信（F4）、小鱼干买零食喂食与三维状态成长（B1/B2）、5 部位贴纸化换装（B7）、可装修冰屋与昼夜天气窗景（C1/C2）、写作台企鹅陪伴与保存结算动画（C3/C4）、环境白噪音与音效（C6）、南极地图探险与明信片收集（B3/C5）、季节主题活动与邮箱（B9）、安静模式统一导航（C7）。
- **经济、任务与 Pro 权益**：每日 3 件微任务与里程碑成就（B4）、连胜冰块冻结卡与补签（B5）、盲盒扭蛋机（B6）、限时鱼干折扣（E3）、Pro 权益重塑（E2：月度限定装扮/家具、探险时间减半与双倍明信片、每月免费冻结卡、本地自定义 PNG 贴纸、永无广告、一次性买断）。
- **轻社交（无正文暴露）**：好友短码串门与每日小鱼干问候（D1）、拍立得/心情罐/手账局部分享卡（D2）、赠送好友贴纸包（D5）。
- **平台、小组件与后台**：`PeelPageWidgets` 桌面/锁屏小组件与交互式摸企鹅 AppIntent（A5，通过 `group.com.peelpage.penguinjournal` 共享只读快照；未签名模拟器构建在 App Group 容器不可用时自动回退到标准 `UserDefaults` 与占位快照）、企鹅口吻本地定时提醒与探险归来通知（F1）、不含任何日记正文的隐私友好埋点（F3，`0006_platform.sql`）、书架设置中心（安静模式、通知、埋点开关、Apple Intelligence 开关、企鹅改名），以及完整的运营后台（E4/E5：`0007_admin.sql`）。

数据库增量迁移位于 `supabase/migrations/0002_core_items.sql` 至 `0007_admin.sql`。

## 设计自检

1. Sticker-First：核心图标走 `StickerImageView`。书架行尾用了规范允许的返回箭头。语音和画笔按钮没有放上去。PASS
2. 色彩：色值在 Assets 里，Swift 里没有写死色值。文案在 `copy.tsv`，含六种语言和中文。PASS
3. 几何：点击区域从 44pt 起，间距按 4pt。卡片圆角 20，没有做两层套娃。PASS
4. 写作：编辑器打开时心情罐停住，正文 300ms 再落盘。付费墙出现在保存结算、锁定的信纸字体灵感，以及用户主动打开的时候。PASS
5. 边缘：首页空态、商店骨架和离线重试、删除日记和清空本机日记都要再确认一次，默认是取消。清空日记不会动小鱼干。PASS
