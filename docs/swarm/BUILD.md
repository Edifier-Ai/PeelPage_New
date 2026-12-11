# PeelPage Build & Verification Guide (`v2.1.0` / Build `3`)

## Current Verification Suite (`v2.1.0`)

### 1. Domain Core Self-Checks (`PenguinCoreChecks`)
Validates economy & dual-price shop rules, streak/freeze logic, canvas clamping & free-text typography bounds (`fontSize` `10...48`), 4-tier penguin fullness & energized companion buffs, adventure/quest progress, and 2D skeletal FK/clip/spring physics:
```bash
swift run --package-path Packages/PenguinCore PenguinCoreChecks
```
Expected output: `PenguinCore checks passed`

### 2. iOS App & Widget Extension Build (`PenguinJournal` + `PeelPageWidgets`)
- Version: `MARKETING_VERSION = 2.1.0`, `CURRENT_PROJECT_VERSION = 3`
- Bridging Header: `PenguinJournal/PenguinJournal-Bridging-Header.h` (`AudioTapGuard.h/.m`)
- Regenerate `.xcodeproj` after editing `ios/PenguinJournal/project.yml`:
  ```bash
  cd ios/PenguinJournal && xcodegen generate
  ```
- External-drive-safe Simulator build (redirects `SYMROOT` / `OBJROOT` / `SHARED_PRECOMPS_DIR` to `/tmp` to avoid exFAT/external SSD `Stale NFS file handle` & AppleDouble `._*` issues):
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
- Standard Simulator scheme build (on internal APFS volumes):
  ```bash
  xcodebuild -project ios/PenguinJournal/PenguinJournal.xcodeproj \
    -scheme PenguinJournal \
    -destination 'platform=iOS Simulator,name=iPhone 17' \
    -derivedDataPath /tmp/peel-dd-verify \
    CODE_SIGNING_ALLOWED=NO build
  ```
Expected output: `** BUILD SUCCEEDED **`

### 3. Next.js 15 Operations Admin Build (`admin`)
- Version: `peelpage-admin@2.1.0`
```bash
cd admin && npm run build
```
Expected output: Next.js 15 production build succeeds (`Compiled successfully`, typecheck & static/dynamic route generation pass).

### 4. Localization & Seed Catalog Integrity Checks
- Every `ios/PenguinJournal/PenguinJournal/Resources/copy*.tsv` row must contain exactly **8 tab-separated columns** (`key`, `en`, `ja`, `ko`, `de`, `fr`, `es`, `zh`), and `copy.txt` must mirror `copy.tsv`.
- `shared/seed-catalog.json` and `ios/PenguinJournal/PenguinJournal/Resources/seed-catalog.json` must remain byte-identical.

```bash
diff -u ios/PenguinJournal/PenguinJournal/Resources/copy.tsv ios/PenguinJournal/PenguinJournal/Resources/copy.txt
diff -u shared/seed-catalog.json ios/PenguinJournal/PenguinJournal/Resources/seed-catalog.json
```

---

## Historical P1 Baseline (`bda29a4`, pre-foundation)
- `xcodebuild -scheme PenguinJournal -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO build` -> `** BUILD SUCCEEDED **`
- `swift run --package-path Packages/PenguinCore PenguinCoreChecks` -> `PenguinCore checks passed`
- `cd admin && npm ci && npm run build` -> Next.js 15.5.29 production build succeeded
