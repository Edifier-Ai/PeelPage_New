# PeelPage Project Rules (`AGENTS.md`)

## Workspace & Local Toolchain
- **Canonical repository path**: `/Volumes/T5/Migrated/Desktop-AI_Projects/PeelPage` (legacy `/Users/summer2077/Desktop/T5/AI_Projects/PeelPage` no longer exists).
- **Local tool paths**: Temurin JDK 17 at `/Users/summer2077/.local/jdk-17`, Android SDK at `/Volumes/T5/Migrated/Android-sdk`; run `firebase-tools` under Node.js v24 LTS (Node v26 throws `InvalidArgumentError`).
- **External exFAT drive (`T5`) guardrails**:
  - Never build iOS products inside the exFAT repo. Always build via `ios/PenguinJournal/PenguinJournal.xcworkspace` + `-scheme PenguinJournal` with `-derivedDataPath /tmp/peel-dd-verify` and `COMPILER_INDEX_STORE_ENABLE=NO` (see `.agents/skills/ios-visual-verify/SKILL.md`).
  - Android builds redirect outputs to `/tmp/PeelPageAndroidBuild`; pass explicit `JAVA_HOME` and `ANDROID_HOME` when invoking Gradle.
  - If `admin/` Next.js throws `ESTALE` / `Unknown system error -70`, clear `admin/.next` and restart; remove stray AppleDouble (`._*`) files that break Git or Xcode.
  - Avoid cold-booting large Android AVDs stored on T5 through unstable hubs; if T5 disconnects, stop lingering emulator processes and ask the user to reconnect directly via USB-C.
- **Protected local secrets & signing files (`.gitignore`)**: Never delete, overwrite, or reset `admin/.env.local`, `ios/PenguinJournal/PenguinJournal/Resources/Supabase.plist`, `ios/PenguinJournal/PenguinJournal/Resources/GoogleService-Info.plist`, `android/core/data/src/main/assets/supabase.json`, `android/core/platform/src/main/assets/topon_ads.json`, `android/core/platform/src/main/assets/google_auth.json`, `android/app/google-services.json`, `android/keystore.properties`, `android/local.properties`, or `peelpage-release.jks`.

## Cross-Platform Parity & Product Invariants
- **Market & device scope**: Overseas release across 7 locales (`en`, `ja`, `ko`, `de`, `fr`, `es`, `zh`); phone-only for current release (`v2.2.3`, no iPad target).
- **Strict iOS + Android parity**: Keep core features, 6 IAP SKUs, 10 ad trigger points, economy rules, visual assets, and admin remote-config behavior identical across iOS and Android, while letting admin `/ops` and analytics distinguish platform independently.
- **Zero fake data & first-day flow**: Never ship demo seeders, mock Pro switches, or hardcoded fake social records; keep day-1 free gifts, templates, and empty states free of paywall blocks.
- **Data & privacy isolation**: Journal text and personal photos stay local (iOS Pro optional private CloudKit `iCloud.com.peelpage.penguinjournal`; commercial ledger in Supabase). Strip all journal content and media fields from analytics; iOS links `FirebaseAnalyticsCore` (no IDFA / no ATT).
- **Single source of truth (`shared/`)**: Keep `shared/copy/`, `shared/seed/`, `shared/artwork/`, `shared/colors.json`, `shared/fonts/`, and `shared/sounds/` in sync with iOS `Resources/` and Android `PeelSharedAssetsPlugin`. When changing economy rules, also update `admin/lib/store.ts` (`sanitizeEconomyRules`) and `shared/tests/domain-golden.json`. When adding Supabase migrations, keep `supabase/bootstrap.sql` synchronized.

## Production Topology & Commercial Constants
- **Self-hosted Supabase backend**: GCP VM `peelpage-api` (`us-central1-a`, `e2-medium`, `/opt/peelpage/infra/gcp-supabase`), API `https://api-peelpage.poyocraft.com`. **Legacy Supabase Cloud project `xeobejjblotjsfikeatz` is deprecated and unused in production.**
- **Admin console**: GCP Cloud Run `peelpage-admin` (`us-central1`), `https://admin-peelpage.poyocraft.com`.
- **Static compliance site & R2 CDN**: Cloudflare Pages `https://poyocraft.com` (via `wrangler.jsonc`); Cloudflare R2 bucket `peelpage-assets` at `https://assets.poyocraft.com` (versioned immutable URLs `stub/stickers/{file}/{version}`).
- **Accounts & identifiers**:
  - Bundle ID / Android package: `com.peelpage.penguinjournal` (iOS Widget: `com.peelpage.penguinjournal.widgets`, App Group: `group.com.peelpage.penguinjournal`).
  - iOS App Store ID `6853656392`, Apple Team ID `ZWN7FY85WA`, Firebase project `peelpage-penguinjournal` (`690769150071`, GCP billing account `013AA9-024B9D-56FAF8` in SGD, owner `summer042052@gmail.com`).
  - Android Firebase project `peelpage` (`471722843981`, publisher-managed); TopOn Non-China App ID `h6b20f472930c7` (1 splash `n6b20ff5188ce5`, 1 interstitial `n6b20f487737b7`, 1 shared rewarded `n6b20f487c3534` across 3 placements).
  - Ops alerts & `support@poyocraft.com` forwarding target: `421779639@qq.com`.
- **6 Canonical IAP SKUs**: `peelpage.pro.annual`, `peelpage.pro.annual.winback`, `peelpage.pro.monthly`, `peelpage.pro.weekly`, `peelpage.pro.lifetime`, `peelpage.pack.starter`.

## Mandatory Verification & Release Sync
- After shared asset, copy, seed, or domain edits, run:
  1. `python3 scripts/verify-contracts.py --strict-dead-keys`
  2. `swift run --package-path Packages/PenguinCore --scratch-path /tmp/peel-core-build PenguinCoreChecks`
  3. `cd android && ./gradlew detekt testDebugUnitTest assembleDebug`
  4. `cd admin && npm run build` (when admin code changed)
- On every release bump, synchronize versions across iOS (`project.yml`, `project.pbxproj`, Widgets), Android (`app/build.gradle.kts`), Admin (`package.json`, login/sidebar badges), `README.md`, and Git tag.
- Use project skills in `.agents/skills/` for specialized workflows: `ios-visual-verify`, `peelpage-copy-sync`, `peelpage-release-audit`, `peelpage-ops-infra`, and `peelpage-art-assets`.
