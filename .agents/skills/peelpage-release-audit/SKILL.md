---
name: peelpage-release-audit
description: >-
  Run PeelPage's dual-platform (iOS and Android) pre-release six-state audit,
  signed release build packaging, publisher/ops handoff table generation,
  version synchronization, and production switch checks. Use whenever preparing
  App Store or Google Play releases, auditing release readiness, syncing with
  third-party publishers/ops, or bumping release versions.
---

# PeelPage Dual-Platform Release Audit & Handoff

## 1. Six-State Pre-Release Audit (Never Assume Local Code = Live)

Verify and report each release item across all six distinct states with concrete evidence:
1. **Local source implemented**
2. **Synced to GitHub (`origin/main`)**
3. **Included in the signed release binary (`.xcarchive`/`.ipa` or `.aab`/`.apk`)**
4. **Deployed to production (`peelpage-api` VM / `peelpage-admin` Cloud Run)**
5. **Active in live production configuration (`client_ops_config`, env vars, store console)**
6. **Verified on physical device or Simulator**

### Critical Blocker Checklist
- **Production switches**: Confirm `ALLOW_STORE_TEST_PURCHASES=false` and `intro_ad_free_sessions=3` for both platforms before launch (during internal test-card QA, temporarily use `true` / `0`, then switch back immediately after QA and purge test records).
- **Receipt & RTDN / ASSN V2 verification**:
  - `verify-pro-receipt` and `delete-account` return HTTP `401 INVALID_JWT` without auth; `google-play-rtdn` returns `401 UNAUTHORIZED` without auth, `503 STORE_UNAVAILABLE` on transient Play outage (must NOT permanently burn the dedup key on transient 503), and `500 RTDN_PROCESSING_FAILED` on processing error.
  - Apple receipt verification uses dynamic ES256 JWT (15-min TTL) with Production -> Sandbox fallback (`verify-pro-receipt/apple.ts`); verify `apple-app-store-notifications` and `store-apple-token` are deployed and active.
  - Verify all 6 SKUs (`peelpage.pro.annual`, `peelpage.pro.annual.winback`, `peelpage.pro.monthly`, `peelpage.pro.weekly`, `peelpage.pro.lifetime`, `peelpage.pack.starter`) are `ACTIVE` across target territories, with `legacyCompatible=true` on Play one-time items (`lifetime`, `starter`).
- **Account deletion & Apple Sign-In**: Confirm `delete-account` is live (never 404), revokes Sign in with Apple refresh tokens when applicable, cleans cloud profile/friends/receipt aliases, and leaves local journals intact.
- **Ads & attribution binary integrity**:
  - Verify CocoaPods resolved without version deadlocks (e.g., `TPNMintegralSDKAdapter` HTTP 403) and that the iOS binary links real TopOn, UMP, and Adjust symbols (not 0 ad symbols).
  - Confirm production `topon_ads.json` (no AdMob sample test IDs) and production Adjust mode in Release builds; keep TopOn `integrationChecking` and Adjust sandbox only in Debug APK.
  - Verify Consent Mode v2 + IAB TCF v2.2 + Adjust DMA sync and `analytics_events` ingestion (`ad_show`, `ad_impression`, `ad_dismiss`, `purchase`).
- **Compliance links & publisher account isolation**:
  - Verify store update links (never 404 placeholder URLs like `apps.apple.com/app/peelpage`), privacy policy, terms, support, and `app-ads.txt` return HTTP 200.
  - When publishing through a third-party publisher's Google Play account (e.g., `bitraode.com`), isolate all in-app legal/support/deletion URLs (including standalone `accountDeletion.html`) to the publisher's domain to prevent cross-account association bans, and hide unconfigured OAuth sign-in buttons.
- **CloudKit Production schema**: On iOS, trigger at least one real-device write to `iCloud.com.peelpage.penguinjournal` before deploying the CloudKit schema to Production.

## 2. Signed Release Packaging

### Android (Local Gradle Build)
Explicitly export `JAVA_HOME=/Users/summer2077/.local/jdk-17` and `ANDROID_HOME=/Volumes/T5/Migrated/Android-sdk`:
1. Confirm `.gitignore`-protected production configs exist: `android/core/data/src/main/assets/supabase.json`, `android/core/platform/src/main/assets/topon_ads.json`, `android/app/google-services.json`, `android/keystore.properties`, and `peelpage-release.jks`.
2. Run verification first: `cd android && ./gradlew detekt testDebugUnitTest`.
3. Build signed Release AAB (`bundleRelease`), Release APK (`assembleRelease`), and Debug APK (`assembleDebug`); preserve ProGuard `mapping.txt` and verify Crashlytics symbol upload.
4. Verify signing with `apksigner verify` / `jarsigner -verify` and compute SHA-256 checksums for every deliverable artifact. Remove stale demo APKs before delivery.

### iOS (CocoaPods + XcodeGen)
1. After any `ios/PenguinJournal/project.yml` edit (including the `Upload Firebase Crashlytics dSYMs` run script), run `cd ios/PenguinJournal && xcodegen generate && pod install`.
2. Confirm `DEVELOPMENT_TEAM` (`ZWN7FY85WA`), production `Supabase.plist`, `GoogleService-Info.plist`, and production ad config are present.
3. Archive via `-workspace ios/PenguinJournal/PenguinJournal.xcworkspace -scheme PenguinJournal` with `-derivedDataPath /tmp/peel-dd-release` and `COMPILER_INDEX_STORE_ENABLE=NO`.

## 3. Publisher / Ops Handoff Deliverables

- **Structured `.xlsx` onboarding sheets**: Generate a clean Excel file (e.g., `PeelPage_IAP表.xlsx`) with exact SKU IDs, base plans/offers, pricing, ad placement IDs, and blank backfill columns for ops.
- **Prevent duplicate ad placements**: Clearly explain in plain language that PeelPage uses **1 splash (`n6b20ff5188ce5`) + 1 interstitial (`n6b20f487737b7`) + 1 shared rewarded placement (`n6b20f487c3534`)** mapped across 3 entry points (`daily_free_treat`, `fish_shortfall_topup`, `level_up_double_gift`) via scenario tags—do not let ops create extra placement IDs that force avoidable rebuilds.
- **Communication format**: Deliver a timeline + owner (Us / Ops / Publisher) + concrete action table, plus ready-to-paste concise Chinese messages.

## 4. Safe Version Bump & GitHub Release Sync

1. Synchronize version name and build/versionCode across:
   - iOS `project.yml`, `project.pbxproj` (main app + `PeelPageWidgets`), and in-app version labels
   - Android `android/app/build.gradle.kts` (`versionName`, `versionCode`)
   - Admin `admin/package.json`, login page, and sidebar version badges
   - `README.md` and relevant docs in `docs/` / `reports/`
2. Never run `git reset --hard` or `git clean`. If syncing with `origin/main` while local edits exist, back up with `git stash push -u`, pull/merge, verify `.gitignore` secrets are untouched, reconcile non-conflicting edits back from the stash, and re-verify `python3 scripts/verify-contracts.py --strict-dead-keys` and `supabase/bootstrap.sql` parity.
3. Push commits and tag the release.
