# 2.2.2 验证记录

日期：2026-12-20。设备为 vivo S12（Android 14），包体为 versionCode 6，安装包签名与发布密钥一致。

## Android 真机广告

诊断包只用于验证 TopOn 测试模式，测试结束后已恢复正式源码并重新安装 T5 的正式 APK。

- Google AdMob 测试插屏展示、关闭成功，日志记录 network=Admob。
- 激励视频播放完成，回调 onReward 一次，余额由 50 增至 65。再次点击没有重复发奖。
- 正式广告配置复测返回开屏 4004 和激励、插屏 4001，表示当前正式广告位没有填充或策略没有广告源。正式包没有保留测试设备配置。
- 激励补给后，已打开的差额弹窗仍显示旧数值，重新打开后更新为 235。这是界面刷新问题，未在本轮修改。

## 商店

Google Play Billing 连接成功，订阅和一次性商品查询均返回 response code 0，但商品数量为 0，恢复购买数量也为 0。当前环境没有可用的内测商品，所以没有执行真实购买、续订、退款或恢复购买扣款流程，也没有伪造成功结果。

## R8 复核

release shrink 构建成功。8.7.18 R8 输出 109 条 Kotlin metadata 解析提示，以及 3 组广告 SDK 依赖提示，分别涉及 myTarget 服务元数据、Pangle NetExtParams/TTSdkSettings 和 Kwai KsSafetyPrivateDataController。未添加 blanket keep 或 suppress 规则。构建产物和 mapping 已保存于 releases/2.2.2。

验证命令 python3 scripts/verify-contracts.py --strict-dead-keys 结果为 9/9。
