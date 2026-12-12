# PeelPage Swarm Integration Tracker

| Item ID | Owner | Status | Commit | Notes |
|---|---|---|---|---|
| Foundation | `core` | done | `b25f90c` | `Items.swift`, `L10n.swift`, `Catalog.swift`, `CommerceService.swift`, `JournalStore.swift`, `DeepLink.swift`, `DemoSeeder.swift` (removed in `v2.0.0` `011e948`), `0002_core_items.sql`, `SPEC.md`, `BUILD.md` |
| A1 | `journal` | done | `9fea3b4` | Quick 10s mood check-in (`QuickCheckInSheet.swift`, `JournalHomeView.swift`) |
| A2 | `editor` | done | `6c4ed6c` | Scenario templates (`TemplateModels.swift`, `TemplateService.swift`, `TemplatePickerSheet.swift`) |
| A3 | `journal` | done | `9fea3b4` | Multi-dimensional search & filters (`#tags`, mood, photo, sticker) |
| A4 | `journal` | done | `9fea3b4` | Timeline view & On This Day (`TimelineView.swift`, `JournalHomeView.swift`) |
| A5 | `platform` | done | `9d63359` | WidgetKit extension (`PeelPageWidgets/`, `WidgetSnapshotStore.swift`) |
| A6 | `social` | done | `0f96ae7` | Page image export, Pro notebook PDF, book reading mode (`ExportRenderer.swift`, `ReadingModeView.swift`) |
| A7 | `journal` | done | `9fea3b4` | Notebook cover color & sticker customization + per-notebook stats |
| A8 | `journal` | done | `9fea3b4` | Monthly/annual mood report & Year in Pixels (`ReportView.swift`) |
| A9 | `editor` | done | `6c4ed6c` | Canvas Undo/Redo & reusable collage combos (`EditorUndoManager.swift`) |
| A10 | `editor` | done | `6c4ed6c`, `e2f8319` | On-device `Speech` dictation (`DictationService.swift`) + guarded `FoundationModels` note (`EditorPenguinNote.swift`) |
| B1 | `penguin` | done | `fc8ebbe` | Fish-funded feeding (`PenguinInteractionViews.swift`, `seed-items-penguin.json`) |
| B2 | `penguin` | done | `fc8ebbe` | Hunger (0–100), mood, affection Lv.1–20, 3 growth stages (`Penguin.swift`) |
| B3 | `world` | done | `64e15ab` | Penguin adventures, postcards & `adventure_return` reward (`AdventureService.swift`, `0004_world.sql`) |
| B4 | `progress` | done | `bb8aa18` | Daily 3 quests & milestone achievements (`QuestViews.swift`, `Progress.swift`, `0003_progress.sql`) |
| B5 | `progress` | done | `bb8aa18` | Streak freeze & yesterday backfill (`JournalStore.swift`, `0003_progress.sql`) |
| B6 | `progress` | done | `bb8aa18` | Gacha machine & duplicate partial refund (`GachaView.swift`, `0003_progress.sql`) |
| B7 | `penguin` | done | `fc8ebbe` | Slot-based sticker outfits (`PenguinAvatar.swift`, 5 slots `head/neck/body/hand/aura`) |
| B8 | `journal` | done | `9fea3b4` | Mood jar tap-to-peek & monthly jar completion card (`CalendarScreen.swift`) |
| B9 | `world` | done | `64e15ab` | 14-day seasonal events with Free + Pro tracks (`EventViews.swift`, `0004_world.sql`) |
| C1 | `world` | done | `64e15ab` | Decoratable cottage (`RoomDecorView.swift`, `PenguinRoomView.swift`, `seed-items-world.json`) |
| C2 | `world` | done | `64e15ab` | Real-time day/night lighting & mood-driven weather (`RoomAtmosphereView.swift`) |
| C3 | `penguin` | done | `fc8ebbe` | Editor penguin companion (`PenguinCompanionView.swift`) |
| C4 | `editor` | done | `6c4ed6c`, `c5aac78` | Page-peel open animation & save ceremony (`EditorSaveCeremonyView.swift`, `EditorScreen.swift`) |
| C5 | `world` | done | `64e15ab` | Antarctica world map with 8 landmarks (`WorldMapView.swift`, `World.swift`) |
| C6 | `editor` | done | `6c4ed6c` | Ambient white noise & SFX respecting silent switch & quiet mode (`SoundPlayer.swift`) |
| C7 | `penguin` | done | `fc8ebbe` | Always-on cottage & removed binary `ModePicker` (`AppModel.swift`, `RootView.swift`) |
| D1 | `social` | done | `0f96ae7` | Friends by `display_code`, daily greeting (+5 fish, 3/day), friend visits (`FriendsService.swift`, `FriendsView.swift`, `0005_social.sql`) |
| D2 | `social` | done | `0f96ae7` | Share cards with optional text blur (`ShareCardView.swift`) |
| D3 | — | dropped | — | Couple/partner features dropped per user decision (`SPEC.md` §1) |
| D4 | — | dropped | — | Public UGC template gallery dropped per user decision (`SPEC.md` §1); replaced by admin-curated templates (A2/E4) |
| D5 | `social` | done | `0f96ae7` | Gift sticker pack to friend (`gift_sticker_pack` RPC in `0005_social.sql`) |
| E1 | `progress` | done | `bb8aa18` | Rebalanced fish sinks & catalog (`seed-catalog.json`, `seed-items-progress.json`) |
| E2 | `progress`, `platform` | done | `bb8aa18`, `9d63359` | Pro perks & paywall matrix (`PaywallView.swift`, `ShopViews.swift`, `0003_progress.sql`) |
| E3 | `progress` | done | `bb8aa18` | Timed fish-price sales (`0003_progress.sql`, `ShopViews.swift`) |
| E4 | `admin` | done | `f8eea12`, `0a27685` | Admin pages (`/items`, `/quests`, `/events`, `/announcements`, `/templates`, `/analytics`, `/economy`, `0007_admin.sql`) |
| E5 | `admin` | done | `f8eea12` | Sticker pack creator fields (`author_name`, `author_url`) & sales stats (`/packs`) |
| F1 | `platform` | done | `9d63359` | Local penguin-voiced notifications (`NotificationScheduler.swift`) |
| F2 | `penguin` | done | `fc8ebbe`, `064a43b` | 3-step onboarding & penguin naming/renaming (`OnboardingView.swift`) |
| F3 | `platform` | done | `9d63359` | Privacy-safe analytics (`AnalyticsService.swift`, `0006_platform.sql`) |
| F4 | `penguin` | done | `fc8ebbe` | Return letter & gift after >=3 days away (`PenguinInteractionViews.swift`) |
| G1 | `journal` | done | `9fea3b4` | Calendar empty-month `EmptyStage` + quick write-today CTA (`CalendarScreen.swift`) |
| G2 | `artist` | done | `b9d5bb2`, `7060ef1`, `51d9712`, `e76adfa` | All missing UI, penguin pose, gacha & achievement `.imageset`s (`Assets.xcassets`) |
| G3 | `progress` | done | `bb8aa18` | Server-computed streak in `claim_journal_reward` (`0003_progress.sql`) |
| G4 | `core` | done | `b25f90c` | `PenguinState` + `PenguinStore` + `UserDefaults` migration + `save_penguin_state` RPC |
| G5 | `editor` | done | `6c4ed6c` | Split `EditorScreen.swift` into modular subviews & managers |

---

## Post-P1 Production & Feature Evolution (`v2.0.0` – `v2.1.0`)

| Milestone | Status | Version / Tag | Summary of Actual Implementation |
|---|---|---|---|
| V2 Tactile Redesign & Skeletal Rig | done | `v2.0.0` (`011e948`) | Handwritten fonts (`PatrickHand`, `Gaegu`), cotton-paper & washi UI components, 19-bone 2D cutout skeletal engine + 2-bone spring scarf physics, 6 tactile `.wav` SFX, full redesign of Cottage/Home/Calendar/Editor/Shop/Paywall |
| Production Catalog & Security Hardening | done | `v2.0.0` (`011e948`) | Consolidated `supabase/bootstrap.sql` & migrations `0008`–`0010` (7-locale catalog, 1:1 quests/achievements, analytics RPCs), removed `DemoSeeder.swift`, added XcodeGen `project.yml`, hardened Keychain/LockScreen & Admin HMAC session auth |
| Market Root Tab, Compose Menu & Settings Sheet | done | `v2.1.0` | 4th Dock tab upgraded from `Shelf` to **Market (`市集`)** (`ShopView(isRootTab: true)`); Settings extracted into modal **`SettingsSheet`** (`peelpage://settings`, `peelpage://market`); Dock `+` opens `Write Journal` / `Log Mood` fan menu; rich `AppToast` with action buttons; refreshed `AppIcon.png` & `admin/app/icon.png` |
| Free-Text Canvas Elements & Dictation Guard | done | `v2.1.0` | `CanvasItem` extended with `fontID`, `fontSize` (`10–48`), `textColorToken`, `textAlignment`, `isBold`, `isItalic`; movable/rotatable `text_box` (`FreeTextPieceView`) with 4 backdrop styles (`Clear`/`Paper`/`Tape`/`Sticky`), full Undo/Redo, word-count/preview indexing & image/PDF `ExportRenderer` parity; Obj-C `AudioTapGuard.h/.m` exception guard preventing `AVAudioEngine` hardware tap crashes |
| Multi-Mood Standalone Check-In & Physics Jar | done | `v2.1.0` | `QuickCheckInSheet` supports multi-mood selection (`1+`) and standalone Mood Jar drops (`StickerJarRecord.entryId == nil`) integrated with quests, widgets, reports, and cottage weather; upgraded contoured SpriteKit die-cut physics + `CoreMotion` tilt & `ShakeCatchingSKView` shake impulses |
| 4-Tier Penguin Care & Opt-In Rewarded Placements | done | `v2.1.0` (`0efea45`) | `PenguinFullnessTier` (`hungry`/`peckish`/`cozy`/`energized` `85+`), Energized buffs (`+8 XP` pet, `+5 Fish` journal bonus), Bond Level-Up celebration & `+15/+30 Fish` gift; `RewardedAdService` opt-in placements (Daily Hearty Treat `2/day`, Fish Shortfall `+20` Top-Up `3/day`, Level-Up `2x` Gift) with Pro Ad-Free Instant Claim |
| Dual-Platform Android Client & Shared Asset Pipeline | done | `v2.2.0` | Native Android Jetpack Compose client (`android/`: `:app`, `:widget`, `:core:domain`, `:core:data`, `:core:designsystem`, `:core:platform`, `:feature:journal`, `:feature:calendar`, `:feature:penguin`, `:feature:market`, `:feature:social`, `build-logic` `PeelSharedAssetsPlugin`) sharing `shared/` artwork, 7-locale TSV copy, fonts, SFX, colors, and seed catalogs 1:1 with iOS; Detekt + JUnit/HTTP integration tests + Android instrumented E2E tests |
| Market Catalog Expansion, Universal iPad & Full Audit Hardening | done | `v2.2.0` | Migrations `0011_v21_full_audit_fixes.sql` & `0012_expand_market_catalog.sql` consolidated into `supabase/bootstrap.sql` (15 sticker/washi/frame packs, +44 shop/gacha items, 10 illustrated paper themes, `sync_client_pro_status` RPC with lifetime/`admin_grant` protection, bundle unpacking, idempotent consumption & announcement claims, time-window RLS); iOS universal `TARGETED_DEVICE_FAMILY = "1,2"`, pass-through `AppToastWindowPresenter`, full-body RTF/canvas search index; dual-platform privacy-safe Firebase Analytics; constant-time `revenuecat-webhook`; Next.js 15 Admin login rate-limiting, action idempotency, magic-byte upload checks, security headers, and `v2.2.0` UI badge |
