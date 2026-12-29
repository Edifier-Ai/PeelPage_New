# PeelPage 双端上架核查

2026-12-28 · 2.2.3 · iOS Build 7 / Android versionCode 10 · App Store 与海外 Google Play

**建议暂缓双端送审。** 先解决奖励到账、会员恢复、备份承诺、付费展示和 Apple 线上服务问题。即使先发 Android，也会遇到共用账本、备份与优惠展示问题。以下优先级按用户影响和本次双端一致性目标划分，不代表商店一定拒审。

核查以本机 main 工作区（HEAD 71292e9，含暂存、未暂存和未跟踪改动）、12 月 24 日 vc10 AAB/APK、本次 iOS 无签名 Release、生产配置及 Cloud Run 当前镜像为准。构建号无需相同。线上只读，测试数据仅在本机临时 PostgreSQL 创建。没有改代码、操作生产用户、改配置、部署、提交或上传商店。

## 一、送审前必须解决

| 项目 | 实际证据与影响 | 通过条件 |
|---|---|---|
| Apple 登录与交易通知 | 线上 GoTrue 设置返回 Apple 关闭，Google 和匿名开启。iOS 设置仍有 Apple 登录按钮。生产 /functions/v1/apple-app-store-notifications 返回 404 FUNCTION_NOT_FOUND，本地路由已注册，处理器对 GET 应返回 405。按当前回调路径收不到续费、退款、撤销通知。 | 真机授权成功且重登为同一用户。部署并核对 App Store Connect 通知 URL，测试通知成功，再用沙盒交易验证实际变更与重试。不能只测健康页。 |
| iOS 广告与签名 | 隔离副本执行 pod install --no-repo-update，TPNMintegralSDKAdapter 解析至 1.0.0，要求 TPNiOS = 1.0.0，与 Podfile 的 ~> 6.5 冲突。当前 xcodeproj 走 canImport 降级分支。实包仅有 topon_ads.example.json，Info.plist 使用示例 AdMob ID。工程 Team 空，本机有效签名身份 0。 | 核对各适配器版本和源，锁定依赖。注入 iOS 正式参数并通过 workspace 签名归档，验证主 App、Widget、CloudKit、Apple 登录、广告 SDK 均进入正式包。CI 当前只构建 xcodeproj。 |
| 升级礼与跨用户发奖 | 两端先记本地账并标记已领，服务端拒绝普通及双倍升级礼。两名用户领相同任务、心情罐奖励或同日 iOS 补给会发生全局键冲突。可能出现看完广告提示成功，刷新后余额回退且额度耗尽。详见第二节。 | 同一用户重试只发一次，不同用户各得一次。双端、跨设备与 Pro 直领均能对账。失败可补发，保留服务端资格校验。 |
| 购买后绑定和恢复 | 双端可用匿名 UID 购买。登录路径换取新会话，没有看到把原账号收据安全迁到新 UID 的完整流程。Android 换 UID 会清本地商店权益，iOS 恢复会跳过 appAccountToken 不匹配的收据。服务端也检查购买归属。 | 先买后绑、先绑后买、重装、换机、切号、匿名身份丢失都要验证。保持稳定业务账号或做受控合并，不能放宽订单归属。需要跨系统互认时，提供双端可登录同一账户的入口，原商店负责管理订阅。 |
| Android Pro 备份 | vc10 与源码均显示“私有云备份”。实际使用 filesDir/private_cloud_vault 和 Android Keystore，设置仅提供开关。未找到云端传输、口令式文件导入导出和跨设备恢复。官网和隐私页承诺可导出换机。iOS 有私有 CloudKit 路径，尚未做双机验证。 | 补齐可换机恢复能力并验证正文、照片、文件夹、画布和心情记录。功能上线前，移除购买页、设置、官网、隐私页和商店素材中超出本机副本的承诺，明确卸载风险。 |
| 试用与优惠 | iOS 年付卡、按钮和续费说明固定承诺 7 天免费，仅挽留商品判断首购资格。Android 主年付会读取 Play 报价，但挽留页仅按非 Pro 与冷却等条件触发，价格相同或报价缺失时仍可能显示减 33%。 | 只展示当前账户实际可购买的报价。试用、首期价格和周期、续费价、币种及最终下单方案相符。无折扣隐藏优惠，无有效商品时禁止购买并支持重试。见 [Apple 3.1.2](https://developer.apple.com/app-store/review/guidelines/#subscriptions) 和 [Google 订阅政策](https://support.google.com/googleplay/android-developer/answer/9900533?hl=en)。 |
| 付费礼包与随机奖励 | 新手礼盒发贝雷帽、150 小鱼干及 1 张扭蛋券。券可兑换随机奖品，双端购买入口和抽取页未找到概率披露。稀有度标签和保底次数不能说明概率。 | 在付款前紧邻礼盒入口及抽取前展示奖品概率、保底和重复补偿规则，覆盖所有语言。若改为固定权益，还需处理付费小鱼干可用于抽取的路径。见 [Apple 3.1.1](https://developer.apple.com/app-store/review/guidelines/#in-app-purchase) 和 [Google 支付政策第 7 条](https://support.google.com/googleplay/android-developer/answer/9858738?hl=en)。 |

### 主要代码位置

- 登录和恢复见 iOS ShelfView.swift:257、CommerceService.swift:1038、Billing.swift:113/175/307，Android PeelAppStore.kt:2822/2927、SupabaseSessionStore.kt:393、BillingStateMachine.kt:274，服务端 supabase/functions/verify-pro-receipt/store.ts:43–107。
- 通知见 infra/gcp-supabase/volumes/functions/main/index.ts:45/108 和 supabase/functions/apple-app-store-notifications/handler.ts:72。Google Pub/Sub 推送订阅状态 ACTIVE，RTDN GET 返回 405。验单与删号 GET 返回 401，仅证实有认证门槛。
- 广告见 ios/PenguinJournal/Podfile、Info.plist:7、Ads/TopOnAdConfig.swift:94、Ads/TopOnAdManager.swift:143，CI 见 .github/workflows/ci.yml:190。
- 备份见 PrivateCloudBackupManager.kt:119/153/214、PeelAppStore.kt:2974、SettingsSheet.kt:620、AppModel.swift:497。[线上帮助](https://poyocraft.com/peelpage/support/)和[隐私页](https://poyocraft.com/peelpage/privacy/)均需同步。
- 价格见 PaywallView.swift:521/885/915/950、PaywallSheet.kt:215/349/1085–1099、PaywallWinbackContent.kt:192。礼包见 ShopViews.swift:588–632、ShopScreen.kt:853–901。抽取规则见 0014_economy_ftue_integration.sql:745–850，普通池 16 件，总权重 272。连续 9 次重复且仍有未拥有物品时，下一抽按未拥有池的权重重算。

## 二、发奖复现记录

在隔离 PostgreSQL 16.16 中加载测试角色、23 份迁移及 seed，建立两个不同的测试 UID。按客户端格式分别调用 claim_reward，比较返回值并回滚。日期 D 为同一天，M 为同一月份。结果来自本机迁移，未在生产发奖。

| 场景 | 客户端提交特征 | 本地数据库结果 |
|---|---|---|
| 双端亲密升级普通礼 / 双倍礼 | penguin_level_gift / penguin_level_gift_double | 两端四次均被拒绝，INTERNAL_REWARD_REASON |
| iOS 补给 | 同日首个 slot，键为 reward:ad_fish_topup:D:D_slot_1 | 第一人 +15，第二人 IDEMPOTENCY_CONFLICT |
| Android 补给对照 | 日期加独立 UUID | 两人各 +15。仍需验证超时重试与每日限制 |
| 双端心情罐 | reward:mood_jar:M | 第一人 +50，第二人冲突 |
| 双端每日任务 | iOS 用 reward:quest:D:D:write_journal，Android 用 quest:D:write_journal | 分别测试两种格式，第一人 +15，第二人冲突 |

fish_ledger.idempotency_key 全表唯一。claim_reward 先查键的所属用户，另一个 UID 使用同键会被拒绝。建议由服务端按账号、业务和领取周期确定唯一性，为普通和双倍升级礼提供同一等级互斥的可信领取流程。成就、回归礼和元气加成也要逐项检查固定键。处理旧账时先确认历史发放和已消费情况，避免重复补偿。

证据见 0001_init.sql:90、20261222020000_security_anti_abuse_hardening.sql:661–717，iOS PenguinStore.swift:387–445、CommerceService.swift:827–850/1615–1651、QuestViews.swift:724、CalendarScreen.swift:1670，Android PeelAppStore.kt:1172/1834/2630/2814/3262、PeelRemoteSyncCoordinator.kt:223–257。

## 三、共用后台和广告场景

Android vc10、iOS Release 和 Cloud Run 运营后台指向同一自建 Supabase。iOS 正式 Supabase.plist 已打包，源文件实际位于 App 源目录。线上配置是核查时快照。

| 功能 | 核查结果 |
|---|---|
| 广告开关 | 线上总开关、开屏、插屏、激励均开。热启动和插屏各冷却 60 秒，插屏日上限 12。线上新用户免全屏为 **0**，源码默认 3，拉取后无法保证前三次免广告。先确认运营意图。 |
| 分平台运营 | 本地 admin/app/ops/page.tsx:28–29、actions.ts:711–747 已分 iOS 和 Android。线上生效镜像 00011-4zp 的服务端代码仍只有旧版表单特征，数据库也只有共同字段。当前客户端回退到共用值。需在测试环境分别开关两端，确认旧包兼容。 |
| 付费墙 | 线上年付推荐、周付隐藏、永久显示、挽留冷却 30 天。两端消费周付、永久、冷却配置。highlight_plan 和 default_trial_days 虽可保存，两端未见用于改变默认选择和试用展示。试用资格由商店决定，后台不应自行承诺天数。 |
| 经济与商品 | 线上普通写作日上限 60、Pro 75、倍率 1.25。两份 IAP 表和客户端商品 ID 对齐，含年、挽留年、月、周、永久及新手礼盒。未核实商店后台的可售地区、实际定价与审核状态。 |
| 版本与维护 | 维护关闭，两端最低构建号均为 1。iOS RootView.swift:1187 强更地址 https://apps.apple.com/app/peelpage 实测 404。启用强更前换成实际数字 App ID 链接并验证各区可访问。 |
| 举报 | 双端有好友举报和屏蔽。举报写 user_reports，后台未见对应处置列表，需有受理和跟进渠道。未找到 iOS 不当广告专用举报入口，启用广告前确认 SDK 是否覆盖，必要时补入口。[Apple 1.2、2.5.18](https://developer.apple.com/app-store/review/guidelines/) |

| 广告位置 | 双端源码 | 发版注意事项 |
|---|---|---|
| 冷启动、热启动开屏 | 均有 | 首次同意、锁屏、Pro、回前台和无填充都要测试，核查启动顺序及关闭按钮。[Google 广告政策](https://support.google.com/googleplay/android-developer/answer/9857753?hl=en) |
| 快速打卡完成、报告关闭、阅读关闭、任务关闭、心情罐关闭 | 均有这 5 个插屏触发点，未见写作关闭插屏 | 分别验证正常完成和取消、操作不中断、连续弹窗不叠加，频控应在跨场景时生效 |
| 每日加餐、小鱼干不足补给、升级双倍礼 | 前两项各 1 次/日，升级礼按等级。Pro 走免广告领取逻辑 | 开关关闭、无填充、播放中断、奖励回调重复、看完断网、跨日换机都要验最终账本。iOS 当前包无法展示正式广告 |

广告源码入口见 RootView.swift、JournalHomeView.swift、ShopViews.swift、CalendarScreen.swift、PenguinRoomView.swift、RootScreen.kt:235、两端 RewardedAdService。Android AAB 能检出上述场景标识，不能据此推断海外填充或真实收益。

## 四、功能差异和审核材料

- **日记与工具。** 两端均能定位到手账编辑、照片与贴纸、快速打卡、日历、阅读、长图和 PDF 导出、锁屏、提醒、小组件、市集、扭蛋、好友和活动实现。静态覆盖不能证明交互和最终产物一致。重点用同一份多图长文核对分页、字体、附件恢复、锁屏后小组件预览及 iPad 布局。
- **企鹅小记。** iOS 在系统支持且用户开启后调用 Foundation Models，读取部分日记生成内容。Android 检测 AICore 包后只按心情挑选固定句子，部分语言回退英文。见 EditorPenguinNote.swift:42–58、AnalyticsService.kt:428–444、EditorScreen.kt:816。需要统一能力或明确分平台介绍。
- **听写。** iOS 强制设备端识别，Android 在设备端不可用时可回退系统识别器，离线偏好并不保证生效。见 DictationService.swift:136、DictationController.kt:46–61/125。若承诺始终离线，应禁用不满足条件的路径。[Android 识别器说明](https://developer.android.com/reference/android/speech/RecognizerIntent#EXTRA_PREFER_OFFLINE)
- **隐私与主体。** iOS 链接使用 [PoyoCraft](https://poyocraft.com/peelpage/privacy/)，Android 使用 [bitraode](https://bitraode.com/privacyPolicy.html)。两套隐私、条款和删号网页均返回 200，但署名不同。与商店开发者主体、支持邮箱核对。隐私页只列 Android 广告，iOS 主清单 NSPrivacyTracking 为真且跟踪域名数组为空。接入正式 SDK 后按合并清单和实际流量核对 ATT、UMP、App Privacy、Data safety、含广告声明和年龄分级，验证拒绝及撤回后的行为。
- **删号。** 设置和服务端有删除路径。没有执行真实删除，未见 Sign in with Apple 令牌撤销调用。用测试账号验证匿名和已绑定用户、撤销授权、重新注册、数据留存说明及订阅另行取消提示。[Apple 删号要求](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion) · [Google 删号要求](https://support.google.com/googleplay/android-developer/answer/13327111?hl=en)
- **收入与退款。** iOS Billing.swift:232 取商品标准价，Android BillingClientWrapper.kt:574 采用首期价或常规价，试用开通可能被统计为全额收入。试用、首扣、续费、恢复和退款应分开核账。礼包退款 SQL 会停用收据，未见自动冲回已发道具和鱼干，需明确补偿规则。Apple 沙盒查单允许回退，数据写入和正式权益共用路径，应隔离测试与真实权益并保留审核购买能力。

## 五、验证记录与放行顺序

| 检查 | 结果 |
|---|---|
| 跨端合约 | verify-contracts.py --strict-dead-keys 通过 9/9，覆盖 836 个文案键、15 个贴纸包、62 个贴纸条目、84 个商品及迁移同步 |
| iOS | Swift 10/10、PenguinCoreChecks 和 generic iOS Release 无签名构建通过。广告 Pod 解析失败，无签名归档和 TestFlight 证据 |
| Android | Detekt 通过。Debug 单测汇总 90/91。DeepLinkParserTest.kt:40 对含空格的商品 ID 期待详情页，当前返回货架。双端白名单都拒绝空格，建议核对商品 ID 规范并修正测试，保留非法输入回退 |
| 既有 Android 产物 | vc10 APK targetSdk 36，v2 验签和 16 KB zipalign 通过。AAB 签名内容校验通过，证书自签名警告，未核对 Play 上传证书。13 个 arm64 原生库 LOAD 对齐均至少 16 KB。不能替代 Play 生成包测试。工程 Billing 8.0.0，参考 [Google 支持时间表](https://developer.android.com/google/play/billing/deprecation-faq) |
| 运营后台与函数 | TypeScript、ESLint、后台 66/66、Edge 23/23 通过。未改线上后台开关，未发真实通知 |
| SQL | 无 Docker，使用隔离 PostgreSQL 16.16。原始测试替身缺 storage.buckets 的 file_size_limit 和 allowed_mime_types。临时补列后，测试 5 的 day:retro1/2 不符合日期规则，测试 15 仍按旧倍率及上限校验。仅在临时副本换为真实日期并把初始 100 的预期余额改为 113、138、175，迁移加种子和两次 bootstrap 路径均通过 17 组。原仓库测试未修复，未跑 Docker 并发套件。上述独立双账号用例仍失败 |
| 发布可复现性 | 工作区含未跟踪的 Ads、Podfile、认证、支付函数、数据库迁移等，已有 AAB 早于本次改动。先核对 Git 文件清单，保留凭据在受控环境，使用干净检出和正式配置重建。不要将私钥、签名文件和私有配置提交到仓库 |

**建议按以下顺序验收**

1. 在隔离环境修复发奖与账号归属。两个独立用户分别领取、同用户重试、卸载重装、跨设备恢复后，余额与权益都要匹配。
2. 打通 Apple 登录、交易通知和正式广告依赖。同步两端付费页、备份和概率披露。测试分端开关、回滚和旧版兼容，逐项核对部署版本。
3. 用 TestFlight 和 Play 内测覆盖六个商品，包括无试用资格、取消、待支付、续费、宽限期、退款撤权、永久与订阅共存、礼包重复恢复。核对商店订单、服务端和手机状态。Google 测试订单需使用隔离测试配置。
4. 在目标市场真机覆盖全部广告位置、同意与拒绝、Pro 免广告、无填充、奖励到账。核对商店资料、审核路径、支持链接与签名。以上未实测项目完成后再决定放行。
