# PeelPage 构建与验证指南（`v2.2.0` / Build `4`）

## 当前验证套件（`v2.2.0`）

### 1. Swift 领域核心自检（`PenguinCoreChecks`）
校验经济结算、双价商店与限时折扣、连胜与冻结卡、画布坐标与自由文本字号约束（`10...48`）、四阶企鹅饱腹度与元气加成、南极探险与任务进度，以及 19 骨骼 2D 正向运动学（FK）与双节弹簧围巾物理：

```bash
swift run --package-path Packages/PenguinCore --scratch-path /tmp/peel-core-build PenguinCoreChecks
```

预期输出：`PenguinCore checks passed`

### 2. iOS 与 iPadOS 应用及桌面小组件构建（`PenguinJournal` + `PeelPageWidgets`）
- 版本：`MARKETING_VERSION = 2.2.0`，`CURRENT_PROJECT_VERSION = 4`
- 设备形态：`TARGETED_DEVICE_FAMILY = "1,2"`（iPhone 竖屏，iPad 全方向自适应）
- 依赖与桥接：本地 `PenguinCore`、`FirebaseAnalyticsCore`（无 IDFA 模式，未放置有效 `GoogleService-Info.plist` 时自动静默降级）、`PenguinJournal-Bridging-Header.h`（`AudioTapGuard.h/.m`）
- 修改 `ios/PenguinJournal/project.yml` 后重新生成工程文件：
  ```bash
  cd ios/PenguinJournal && xcodegen generate
  ```
- 外置磁盘安全模拟器构建（将 `SYMROOT`、`OBJROOT`、`SHARED_PRECOMPS_DIR` 重定向至 `/tmp`，规避 exFAT 外置卷 `Stale NFS file handle` 与 AppleDouble `._*` 文件干扰）：
  ```bash
  xcodebuild \
    -project ios/PenguinJournal/PenguinJournal.xcodeproj \
    -target PenguinJournal \
    -sdk iphonesimulator \
    -arch arm64 \
    -configuration Debug \
    CODE_SIGNING_ALLOWED=NO \
    SYMROOT=/tmp/PeelPageBuild/Products \
    OBJROOT=/tmp/PeelPageBuild/Intermediates \
    SHARED_PRECOMPS_DIR=/tmp/PeelPageBuild/Precomps \
    build
  ```
- 本机 APFS 卷常规 Scheme 构建：
  ```bash
  xcodebuild -project ios/PenguinJournal/PenguinJournal.xcodeproj \
    -scheme PenguinJournal \
    -destination 'platform=iOS Simulator,name=iPhone 17' \
    -derivedDataPath /tmp/peel-dd-verify \
    CODE_SIGNING_ALLOWED=NO build
  ```

预期输出：`** BUILD SUCCEEDED **`

### 3. Android 客户端静态检查、集成测试与构建（`android`）
- 版本：`versionName = "2.2.0"`，`versionCode = 4`（`minSdk = 26`，`targetSdk = 35`，Java/Kotlin 17）
- 构建输出目录：`android/build.gradle.kts` 已统一将各子模块 `buildDirectory` 重定向至 `/tmp/PeelPageAndroidBuild/<module>`，`PeelSharedAssetsPlugin` 在编译期自动从 `../shared` 同步贴纸美术、7 语种文案、手写字体、音效、种子目录与色板。

```bash
cd android
./gradlew detekt
./gradlew testDebugUnitTest
./gradlew assembleDebug
```

- 连接模拟器或真机后执行设备端集成与端到端（E2E）测试：
  ```bash
  cd android && ./gradlew connectedDebugAndroidTest
  ```

预期产物：`/tmp/PeelPageAndroidBuild/app/outputs/apk/debug/app-debug.apk`

### 4. Next.js 15 运营后台构建（`admin`）
- 版本：`peelpage-admin@2.2.0`（登录页 `login/page.tsx` 与全局侧边栏 `Shell.tsx` 同步渲染 `v2.2.0` 版本标签）

```bash
cd admin && npm run build
```

预期输出：Next.js 15 生产构建通过，TypeScript 类型检查与路由编译完成。

### 5. 跨端共享资源与多语言表一致性校验
- `shared/copy/copy*.tsv` 与 `ios/PenguinJournal/PenguinJournal/Resources/copy*.tsv` 保持字节一致，每行必须包含 8 个制表符分隔字段（`key`、`en`、`ja`、`ko`、`de`、`fr`、`es`、`zh`），且 `copy.txt` 与 `copy.tsv` 保持一致。
- `shared/seed-catalog.json`、`shared/seed/seed-catalog.json` 与 `ios/PenguinJournal/PenguinJournal/Resources/seed-catalog.json` 保持字节一致；其余 `shared/seed/seed-items-*.json` 与 iOS `Resources/seed-items-*.json` 保持字节一致。

```bash
diff -u ios/PenguinJournal/PenguinJournal/Resources/copy.tsv ios/PenguinJournal/PenguinJournal/Resources/copy.txt
diff -u shared/seed-catalog.json shared/seed/seed-catalog.json
diff -u shared/seed-catalog.json ios/PenguinJournal/PenguinJournal/Resources/seed-catalog.json
```

---

## 历史基线记录（`bda29a4`）
- iOS Simulator Scheme 构建：`** BUILD SUCCEEDED **`
- `PenguinCoreChecks`：`PenguinCore checks passed`
- `admin` Next.js 15.5.29 生产构建：编译与类型检查通过
