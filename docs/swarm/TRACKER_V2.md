# PeelPage V2 与跨端版本演进追踪表

| 阶段 / 版本 | 负责模块 | 状态 | 提交 / 标签 | 说明 |
|---|---|---|---|---|
| V2 基础组件 (`main`) | `core-v2` | 已完成 | `535f767` | 内置字体（`PatrickHand-Regular.ttf`、`Gaegu-Bold.ttf`）、`PeelTypography`、`PeelMotion`、`PeelHaptics`、`TactileComponents`、`PeelFlightOverlay`、色板定义与启动屏背景修复 |
| `feat/artist-v2` | `artist-v2` | 已完成 | `c5e1c16` (`d99ca3f`) | 35 组 `.imageset`（模块化企鹅骨骼部件、分层小屋与市集木摊、`obj_*`、`stk_ui_*`、`paper_grain_tile`）与 6 组 `.wav` 音效 |
| `feat/rig` | `rig` | 已完成 | `c275bb4` (`e8f119f`) | 19 骨骼 2D 剪纸正向运动学动画引擎（`SkeletonRig.swift`、`PenguinSkeletonRig.swift`、`InteractivePenguinView.swift`）与双节弹簧围巾物理 |
| `feat/cottage-home` | `cottage-home` | 已完成 | `f3f5b19` (`b4d878c`) | 小屋页（分层木屋、骨骼互动企鹅、4 枚挂件入口、投喂飞入动效）与日记首页（小屋探头横幅、手撕今日卡、近 7 日心情印章、拍立得页卡） |
| `feat/calendar-editor` | `calendar-editor` | 已完成 | `11a6cf0` (`f0fa617`) | 月历页（默认心情视角、和纸胶带切换器、木桌物理玻璃心情罐）与编辑器（奶油点阵信纸、帆布笔袋工具栏、音效与盖章保存结算） |
| `feat/shop-paywall` | `shop-paywall` | 已完成 | `ce00e01` (`241a709`) | 市集木摊（拖拽摇杆扭蛋机、滑动撕袋开箱）与 Pro 订阅页（皇冠企鹅、火漆徽章、票券价格卡） |
| 视觉与构建验收 | `qa-visual` | 已完成 | `011e948` | 完成明暗主题对比度修正、便签导出尺寸修复（`c0ed53b`）与全页面构建检查 |
| `v2.0.0`（Build `2`） | `release` | 已完成 | `011e948` (`v2.0.0`) | 7 语种目录同步、迁移 `0008`–`0010` 与 `supabase/bootstrap.sql`、XcodeGen `project.yml`、移除 `DemoSeeder.swift`、锁屏 Keychain 与后台 HMAC 会话鉴权加固 |
| `v2.1.0`（Build `3`） | `release` | 已完成 | `0efea45` (`v2.1.0`) | 底部第 4 栏升级为市集（`Market`）并拆出独立 `SettingsSheet`、中央 `+` 新建菜单、自由画布文本框（`text_box`）、多选独立心情投罐与 `CoreMotion` 物理罐、四阶饱腹度与元气加成、`RewardedAdService` 与 Pro 免广告直领、`AudioTapGuard` 语音听写异常防护 |
| `v2.2.0`（Build `4`） | `release` | 已完成 | `v2.2.0` | 新增 Android 原生多模块客户端（`android/` 11 模块 + `PeelSharedAssetsPlugin`）与跨端共享资源目录 `shared/`；iOS 开启 iPhone + iPad 通用支持（`TARGETED_DEVICE_FAMILY = "1,2"`）；双端接入无 IDFA 隐私安全 Firebase Analytics；迁移 `0011` 全量审计修复与 `0012` 市集目录扩充（共 15 套贴纸/胶带/相框包、10 款插画信纸及新增零食/装扮/家具/礼包/扭蛋藏品，整合入 `bootstrap.sql`）；加固 `revenuecat-webhook` 与 Next.js 15 运营后台（登录限流、动作幂等、图片二进制头校验、安全响应头、全局错误页及页面 `v2.2.0` 版本标识） |
