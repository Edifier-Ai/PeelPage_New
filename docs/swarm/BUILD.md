# PeelPage Baseline & Verification Builds

## Baseline (commit `bda29a4`, before foundation changes)

### 1. iOS Build
Command:
```bash
xcodebuild -project ios/PenguinJournal/PenguinJournal.xcodeproj \
  -scheme PenguinJournal \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath /tmp/peel-dd-core \
  CODE_SIGNING_ALLOWED=NO build
```
Result: `** BUILD SUCCEEDED **`

### 2. PenguinCoreChecks
Command:
```bash
swift run --package-path Packages/PenguinCore PenguinCoreChecks
```
Result: `PenguinCore checks passed` (0.16s)

### 3. Admin Build
Command:
```bash
cd admin && npm ci && npm run build
```
Result: Next.js 15.5.29 production build succeeded (`Compiled successfully`, `Linting and checking validity of types` passed, 9/9 static pages generated).
