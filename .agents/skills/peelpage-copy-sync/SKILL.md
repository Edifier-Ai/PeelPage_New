---
name: peelpage-copy-sync
description: >-
  Audit, edit, synchronize, and verify user-facing localization copy across PeelPage's
  shared TSV tables, iOS mirrored Resources, Android L10n platform overrides, and
  hardcoded Swift/Kotlin templates and widgets. Use whenever modifying app text,
  onboarding copy, translations, or localization keys in PeelPage.
---

# PeelPage Cross-Platform Copy Workflow

## 1. Complete Copy Inventory (Do Not Edit TSVs Alone)

When auditing or editing user-facing text in PeelPage, check all four layers:

1. **Canonical 7-language TSVs**: `shared/copy/copy*.tsv` (14 files, strictly 8 tab-separated columns: `key\ten\tja\tko\tde\tfr\tes\tzh`, UTF-8 without BOM, zero trailing/leading cell whitespace, zero CJK in `en`/`de`/`fr`/`es`).
2. **Mandatory iOS verbatim mirror**:
   - Copy every modified `shared/copy/copy*.tsv` byte-for-byte to `ios/PenguinJournal/PenguinJournal/Resources/copy*.tsv`.
   - Copy `shared/copy/copy.tsv` byte-for-byte to `ios/PenguinJournal/PenguinJournal/Resources/copy.txt`.
3. **Android platform overrides (`L10n.androidOverrides`)**:
   - File: `android/core/designsystem/src/main/kotlin/com/peelpage/penguinjournal/core/designsystem/l10n/L10n.kt`.
   - Overrides Apple-branded keys (`iCloud`, `App Store`, `Apple`, `iOS`, `iPhone`, `iPad`, `Face ID`, `StoreKit`, `Application Support`, etc.) ahead of TSV lookup.
   - Whenever editing a TSV key present in `androidOverrides`, update `L10n.kt` consistently while preserving exact format placeholders and zero Apple branding leaks.
4. **Hardcoded Swift/Kotlin copy outside TSVs**:
   - Journal templates: `ios/PenguinJournal/PenguinJournal/TemplateModels.swift` and `android/core/domain/src/main/kotlin/com/peelpage/penguinjournal/core/domain/catalog/CatalogModels.kt`.
   - Home widgets: `ios/PenguinJournal/PeelPageWidgets/PeelPageWidgets.swift` and `android/widget/src/main/kotlin/com/peelpage/penguinjournal/widget/WidgetThemeAndCopy.kt`.
   - iOS fallbacks & compliance sheets: `ExportRenderer.swift`, `GachaView.swift`, `PaywallView.swift`, `CalendarScreen.swift`, `ShelfView.swift`.
   - Android local notes & welcome letters: `AnalyticsService.kt` (`OnDevicePenguinNoteGenerator`), `SupabaseRemoteClient.kt` (`bundledWelcomeLetters`), `PaywallSheet.kt`.
   - Shared domain definitions: `Packages/PenguinCore/Sources/PenguinCore/{World,Progress}.swift` and `android/core/domain/src/main/kotlin/com/peelpage/penguinjournal/core/domain/world/World.kt`.

## 2. Guardrails Before Editing

- **Placeholders**: Preserve exact placeholder types and counts (`%d`, `%lld`, `%@`, `%1$@`) across all 7 languages.
- **String-parsing dependencies**: Check code callers before restructuring copy (e.g., `shortGreetVerb` splits `social.friends.greet` on `(`; `PaywallView`/`PaywallSheet` normalize spacing on `paywallv2.headline`).
- **Numeric parity**: Verify gameplay numbers mentioned in copy (such as XP or fish rewards) against `ShopViews.swift` and `PeelAppStore.kt`, and update all 7 languages if fixing a stale figure.
- **Seed JSON vs. SQL**: Only modify `shared/seed/*.json` when necessary; doing so requires keeping `ios/.../Resources/seed*.json`, `supabase/migrations/*.sql` + `supabase/seed.sql`, and `supabase/bootstrap.sql` in exact parity.

## 3. Mandatory Verification Chain

Run all checks from the repository root before finishing:

1. Cross-platform contracts (byte sync, 8-column hygiene, placeholders, 0 dead keys):
   ```sh
   python3 scripts/verify-contracts.py --strict-dead-keys
   ```
2. Swift core domain checks:
   ```sh
   swift run --package-path Packages/PenguinCore --scratch-path /tmp/peel-core-build PenguinCoreChecks
   ```
3. Android lint, branding/localization tests (`L10nAndroidBrandingTest`, `L10nTest`), and build:
   ```sh
   cd android && ./gradlew detekt testDebugUnitTest assembleDebug
   ```
4. iOS Simulator build and visual check for changed screens (follow the `ios-visual-verify` skill).
