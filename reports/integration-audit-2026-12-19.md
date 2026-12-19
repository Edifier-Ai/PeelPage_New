# PeelPage 整合审计与实测记录

2026-12-19 · 本地候选分支 `codex/peelpage-integration` · 2.2.0（4）

## 当前结论

本地修改和 GitHub 的四个分支已合并。核心写作流程、两种建库方式和后台操作完成了隔离验证。正式支付、广告、线上数据迁移、iOS 签名和真机回归尚未完成，暂不作为商店发布版。

## 来源与取舍

| 来源 | 纳入的内容 |
| --- | --- |
| 原目录 `6b03875` 及本地快照 `cc452c8` | 新手引导、首日任务、奖励和商店调整、广告接入、后台抽屉和内联操作。131 条本地变更中 130 个文件进入快照，真实广告配置单独保存。 |
| GitHub main `d131875`，含 #1–4 | CI、跨端规则样例、目录去重、权限与经济规则、后台审计及测试。旧平台分支 `bda29a4` 已在历史中。 |
| iOS #5 `5ebbf76` | App Group、CloudKit、StoreKit 2、离线同步和核心测试。 |
| Android #6 `43e17d0` | Billing 7、撤销与到期处理、全量同步和回归测试。 |

已处理 23 个冲突。保留上游 `0013_security_and_economy_hardening.sql`，将本地同编号版本的增量逻辑整合进 `0014_economy_ftue_integration.sql`。客户端直接授予 Pro 的限制继续由 0013 实施。日记和快速打卡共享额度，服务端处理会员价格、扭蛋保底和用券。同步更新 bootstrap 和种子。共享目录只保留 `shared/seed/seed-catalog.json` 作为源文件。日记奖励入口沿用上游结构，快速打卡参数由 handler 转发。

Android 离线用券改为按原请求标识重放一次抽奖，避免另发扣券请求。恢复礼包和扭蛋标题文案，补齐后台 favicon 请求。后台兼容直接跳转与抽屉内提交，保留防重复提交、权限检查、表单反馈和审计记录。

## 验证范围

| 模块 | 本地结果 |
| --- | --- |
| 共享资源 | 严格检查 9/9 通过。778 个文案键、91 组跨端规则样例、15 套贴纸包、62 个贴纸条目、84 个商品。 |
| Android | JDK 17，使用本机缓存的依赖。Detekt、Debug 构建、100 个单元测试和 Android 15 模拟器 1 条完整旅程通过。旅程包括领养、礼包、心情打卡、写作保存、日历、小屋、市集、设置和深链接。Debug 测试副本不带线上配置。 |
| iOS | PenguinCore 自检及 8 个 XCTest 通过。独立模拟器工程临时排除 Firebase 和线上配置，编译应用及组件，跑通引导、礼包和四个主页面。系统切换深色后主要背景仍偏浅，需继续检查主题和可读性。原工程保留 Firebase。 |
| 运营后台 | Next.js 生产构建、类型检查、ESLint、52 个单元测试通过。生产依赖审计当时报告 0 项。Chrome 测过登录、10 个页面、商品和公告操作、上传校验、用户调账、审计与限流。图标修复后有一次审计页 React #418，最后连续 3 轮各 4 条均通过，尚未定位偶发渲染问题。另在 1440 和 390 像素宽度检查概览、商品、活动、审计页面，未见横向溢出。 |
| 数据库 | PostgreSQL 16 隔离库分别走增量迁移加种子、bootstrap 连续执行两次。比对 28 张表和 69 个函数，均一致。每个库 16 组 SQL 回归和 3 组并发测试通过，覆盖重复请求、权限、会员、冻结卡、奖励、定价、保底及用券。 |
| Edge Functions | Node 测试 12/12。包括快速打卡参数、Webhook 事件转发与错误处理、依赖锁定检查。未以真实商店票据或线上服务完成端到端验证。 |

## Android 签名与覆盖安装

完整 Release 构建开启 R8，生成 APK 和 AAB，两个包内的 Supabase 与 TopOn 配置均与本地配置一致。`apksigner` 与 `jarsigner` 验签通过，两个证书的 SHA-256 指纹和备份的旧版 APK 完全相同。AAB 工具同时提示自签证书、无受信任的证书链及无时间戳。安装包、混淆映射和校验清单保存在私有本地目录，不进入 Git。

在断网的 Android 15 模拟器先安装原签名包，领养 Pebble，写入带标题、正文和贴纸的日记。用新签名包直接覆盖安装，没有卸载或清除数据。打开后确认仍为 Pebble、余额 90、连续 1 天、首日进度 1/3，重新打开旧日记时标题、正文和贴纸均存在。两包均为 2.2.0（4），此次验证覆盖同版本替换。商店升级需要另行提高构建号并复测。

## 上线前优先处理

1. 在生产数据副本上核对实际迁移版本、目录和奖励配置。尤其确认是否已有不同内容的 0013，以及 `verify-pro-receipt`、奖励入口和会员回调的部署情况。不要直接覆盖线上库。
2. 使用商店沙盒跑通购买、续订、退款、到期、换账号与恢复购买。Android 的原生购买结果与 RevenueCat 订阅者状态需证明能对应。Apple 交易回退路径还需验证交易归属、环境和账号绑定。
3. Android 在真机上验证 TopOn 开屏、激励、插屏、同意管理和无填充降级。检查 R8 的 Kotlin 元数据及广告 SDK 缺失类警告。当前网络配置允许全局明文流量，应确认 SDK 的实际需求并收窄范围。
4. iOS 解析 Firebase 依赖超过 26 分钟仍未完成，已中止这次拉取。当前钥匙串未找到有效签名身份。补做完整工程归档、真机、CloudKit 跨设备、组件和 StoreKit 回归。
5. 继续复现审计页偶发的 React #418。对历史大日记库、图片与录音、备份恢复、断网跨设备同步和全部语言进行扩展回归。现有验证不能保证所有边界行为完全一致。

原工作区、私密配置与签名文件另有受限本地备份。后台隔离测试未载入原有 .env.local。没有推送远端、部署生产服务或向商店发布。

## 复测入口

在干净的隔离副本中运行。以下命令不包含本机的离线依赖镜像路径。Android 仪器测试会重置应用数据，只连接测试模拟器，移除线上服务配置。后台不载入正式环境文件。数据库脚本只连接临时 PostgreSQL 实例。iOS 的完整工程构建仍需要获取 Firebase。

```bash
python3 scripts/verify-contracts.py --strict-dead-keys
swift run --package-path Packages/PenguinCore PenguinCoreChecks
swift test --package-path Packages/PenguinCore
node --test supabase/tests/edge_functions.test.mjs
bash scripts/verify-supabase-migrations.sh
# 仓库自带的数据库全套回归入口依赖 Docker
python3 supabase/tests/run_tests.py
(cd android && ./gradlew detekt testDebugUnitTest :app:assembleDebug :app:connectedDebugAndroidTest)
(cd admin && npm ci && npm run typecheck && npm run lint && npm test && npm run build && npm run test:e2e)
```

本次数据库测试使用本机临时 PostgreSQL 16，直接执行 SQL 回归套件和测试脚本内的三组并发用例，未跑 Docker 容器编排。macOS 运行后台浏览器测试时可通过 `CHROME_EXECUTABLE` 指定本机 Chrome 路径。
