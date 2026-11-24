# PeelPage Optimization & Gamification — Swarm Specification

Repo: `/Users/summer2077/Desktop/AI_Projects/PeelPage` (cloned from `Edifier-Ai/PeelPage_New`, `main` @ `bda29a4`)
Proposal: `/Users/summer2077/.gemini/antigravity/brain/df248fc2-a421-4642-88c3-9572239dbbb3/peelpage_optimization_proposal.md`

---

## 1. User Decisions (Final)
1. **Penguin is the core companion pet.** The user can name it and rename it later. It is a simple die-cut sticker character that the user can interact with (pet, feed, dress, decorate its cottage, send it on adventures). It may evolve into an AI agent in a future release, but not now.
2. **Market: Western first.** English (`en`) is the primary voice. Every copy row MUST still fill all 7 columns (`en\tja\tko\tde\tfr\tes\tzh`) because `L10n.load` drops rows with a wrong column count. The style is cozy and gamified, not minimalist-only.
3. **Very restrained light social.** Friend by `display_code`, penguin visits and daily greetings, plus an optional small sticker pack gift.
   - **D3 (couple/partner features) is DROPPED.**
   - **D4 (public UGC template gallery) is DROPPED.** Admin-curated templates (A2/E4) replace it.
   - **Privacy invariant:** Journal text, photos, and moods NEVER leave the device to the server or to friends.
4. **No cloud AI.** A10 = on-device only:
   - Apple `Speech` dictation with `requiresOnDeviceRecognition = true`.
   - Optional Apple Intelligence "penguin's note" via `FoundationModels`, guarded with `#if canImport(FoundationModels)`, `if #available(iOS 26, *)`, and `SystemLanguageModel.default.availability == .available`. It is opt-in, OFF by default, and hidden when unavailable.
5. **Monetization:** Single currency (小鱼干 / fish) + Pro subscription + lifetime buyout. **Zero ads ever. No fish IAP packs.** E3 = limited-time fish-price sales only.
6. **Scope:** Everything else in the proposal (`A1–A10`, `B1–B9`, `C1–C7`, `D1–D2`, `D5`, `E1–E5`, `F1–F4`, `G1–G5`) is IN SCOPE.
   - **C7 decision:** Since the penguin is now core, remove the minimal/penguin binary `ModePicker`. The Cottage tab and home penguin card are always shown. Add a "Quiet mode" toggle in Shelf that reduces animations, sounds, and nudges.

---

## 2. Environment Facts
- **Xcode:** 27.2. Simulators include `iPhone 17`.
- **Project structure:** Uses `PBXFileSystemSynchronizedRootGroup`, so any new `.swift` file added under `ios/PenguinJournal/PenguinJournal/` is automatically included without editing `project.pbxproj`. Deployment target is **iOS 17.0**, Swift 5 mode.
- **iOS build command** (each worker MUST use its own `-derivedDataPath` to avoid lock contention):
  ```bash
  xcodebuild -project ios/PenguinJournal/PenguinJournal.xcodeproj \
    -scheme PenguinJournal \
    -destination 'platform=iOS Simulator,name=iPhone 17' \
    -derivedDataPath /tmp/peel-dd-<worker> \
    CODE_SIGNING_ALLOWED=NO build
  ```
  Must end with `** BUILD SUCCEEDED **`.
- **Core checks:**
  ```bash
  swift run --package-path Packages/PenguinCore PenguinCoreChecks
  ```
  Must print `PenguinCore checks passed`. Add checks for every new rule in `PenguinCore`.
- **Admin build:**
  ```bash
  cd admin && npm ci && npm run build
  ```
  (Node v26 is available.)
- **Database / SQL:** No `psql`, `docker`, or `supabase` CLI is installed, so SQL cannot be executed against a live DB. Use a parse check instead: `python3 -m pip install --user pglast` (if available) and parse each migration, plus careful manual review of RLS, revokes, idempotency, and types.
- **Image processing:** PIL is not pre-installed; `artist` should run `python3 -m pip install --user pillow` if needed.
- **SwiftData + CloudKit:** The journal container syncs for Pro users. All new `@Model` properties MUST have default values, NO `@Attribute(.unique)`, and all relationships MUST be optional.
- **Git commits:** Use `git -c user.name="PeelPage Swarm" -c user.email="swarm@peelpage.local" commit ...`. Do not change global git config. **NEVER push.**
- **Existing art style:** See `Assets.xcassets/stk_penguin_idle.imageset/stk_penguin_idle.png` and `stk_mood_cozy`. Lavender-grey chubby penguin, colored-pencil texture, thick white die-cut sticker border, transparent background. `StickerArtwork` renders a labeled dashed placeholder when an asset is missing, so features can ship before art arrives.

---

## 3. Shared Conventions (Anti-Collision Rules)
- **Copy (`L10n`):** `core` updates `L10n.load` to merge `copy.tsv`/`copy.txt` plus every bundle file named `copy_<area>.tsv` (or `.txt` — whichever `core` verifies lands in the built `.app`). Each worker adds strings **only** to its own `Resources/copy_<worker>.(tsv|txt)`. Prefix keys with `<worker>.` (e.g. `penguin.feed.cost`). Fill all 7 columns (`en\tja\tko\tde\tfr\tes\tzh`).
- **Seed items:** `core` adds loader for `Resources/seed-items-*.json` for non-sticker goods. Each worker owns its own `seed-items-<worker>.json`. Sticker packs stay in `seed-catalog.json` (owned by `progress`; keep `shared/seed-catalog.json` and `ios/.../Resources/seed-catalog.json` in sync).
- **Migrations:** Additive numbered files under `supabase/migrations/`:
  - `0002_core_items.sql` — `core`
  - `0003_progress.sql` — `progress`
  - `0004_world.sql` — `world`
  - `0005_social.sql` — `social`
  - `0006_platform.sql` — `platform`
  - `0007_admin.sql` — `admin`
  Replacing an existing function with `create or replace` is allowed. Every `security definer` helper that should not be client-callable MUST revoke from `public, anon, authenticated` just like `0001_init.sql`.
- **Asset keys:**
  - `stk_penguin_<pose>`
  - `stk_outfit_<slot>_<name>`
  - `stk_food_<name>`
  - `stk_decor_<slot>_<name>`
  - `stk_postcard_<dest>`
  - `stk_map_<dest>`
  - `stk_ach_<id>`
  - `stk_item_<name>`
  - `stk_tpl_<id>`
  - `stk_ui_<name>`
  Request art on the board with `@artist need: <key> — <description>`. Only `artist` adds new `.imageset` folders.
- **UI & Design System:** Colors go in `Assets.xcassets` colorsets — no new hard-coded `Color(red:...)` in Swift. Core icons go through `StickerImageView` / `StickerArtwork`. Touch targets `>= 44pt`. Respect `accessibilityReduceMotion` and `app.penguin.state.quietMode`.
- **Economy authority:** Server-authoritative when Supabase is configured, local-first otherwise (matching `CommerceService`). Diary text never leaves the device.
- **Git flow:**
  - `core` works on `main` in the coordinator workspace and is the **only** worker who edits `main`.
  - Feature authors work in `workspace:"share"`, branching `git switch -c feat/<worker> main`.
  - Authors commit often, `git merge main` regularly, and post `@core merge feat/<worker>` when a milestone builds green.
  - `core` merges into `main`, resolves minor shared-file hooks, runs iOS build + `PenguinCoreChecks` + admin build, updates `docs/swarm/TRACKER.md`, and replies pass/fail.
- **Screenshots:** Save to `/Users/summer2077/.gemini/antigravity/brain/df248fc2-a421-4642-88c3-9572239dbbb3/shots/` and flag each on its own post line:
  `Screenshot: <abs path> | <description <= 10 words>`
  Use simulator `iPhone 17`, light theme, full window.
- **Done post format:** `@coordinator [done] <items covered> — <build/check output lines> — <commit shas>`

---

## 4. Economy Targets (All Remote-Configurable)
- **Income (Fish / 小鱼干):**
  - Daily first journal: `30`, extra journal: `10`, daily journal cap: `60` (Pro `1.5x` multiplier → cap `90` or configured cap).
  - Daily quests (3/day): `10–15` each (daily cap `45`).
  - Friend daily greetings: `5` each (daily cap `15` = 3/day).
  - Penguin adventure return: `10–30` (daily cap `60`).
  - 7-day streak bonus: `100`.
  - Monthly mood jar completion: `50` (monthly/daily cap enforced).
  - Return gift (after >=3 days away): `30`.
- **Spend (Fish / 小鱼干):**
  - Foods: `10–40`
  - Streak freeze (`consumable`): `50` (max owned `2`)
  - Gacha pull: `60` (duplicate partial refund ~`15–20`)
  - Outfits (slot items): `80–250`
  - Room decor (single furniture/wallpaper/window): `60–600`
  - Room theme sets (bundle): `800–1200`
  - Sticker packs: `120–400` (Pro discount ~1/3, some Pro-free)

---

## 5. Worker Ownership Matrix

| Worker | Items | Owned Files / Areas | Verifier |
|---|---|---|---|
| **core** | Foundation + Integration + G4 | `PenguinCore/Items.swift`, `L10n.swift`, `Catalog.swift`, `CommerceService.swift`, `PenguinStore`, `JournalStore.swift`, `DeepLink`, `0002_core_items.sql`, `main` merges, `docs/swarm/TRACKER.md`, `docs/swarm/BUILD.md` | — |
| **artist** | G2 + all art | `Assets.xcassets/*.imageset` only | — |
| **penguin** | B1, B2, B7, C3, C7, F2, F4 | `PenguinAvatar.swift`, `PenguinStore` logic, `PenguinCore/Penguin.swift`, `PenguinInteractionViews.swift`, `OnboardingView.swift`, `PenguinCompanionView.swift`, `RootView` ModePicker/dock hooks | `qa-ios` |
| **world** | B3, B9, C1, C2, C5 | `PenguinRoomView.swift`, `Room*.swift`, `Adventure*.swift`, `WorldMap*.swift`, `Event*.swift`, `Mailbox*.swift`, `PenguinCore/World.swift`, `0004_world.sql` | `qa-ios` |
| **progress** | B4, B5, B6, E1, E2, E3, G3 | `ShopViews.swift`, `FishLedgerView.swift`, `JournalStore.swift` streak, `Quest*.swift`, `Gacha*.swift`, `PenguinCore/Progress.swift`, `seed-catalog.json`, `0003_progress.sql` | `qa-ios`, `qa-backend` |
| **journal** | A1, A3, A4, A7, A8, B8, G1 | `JournalHomeView.swift`, `CalendarScreen.swift`, `Models.swift` journal fields, `Timeline*.swift`, `Report*.swift`, `QuickCheckIn*.swift` | `qa-ios` |
| **editor** | A2, A9, A10, C4, C6, G5 | `EditorScreen*.swift`, `Editor*.swift`, `Template*.swift`, `Sound*.swift`, `Dictation*.swift` | `qa-ios` |
| **social** | A6, D1, D2, D5 | `Friends*.swift`, `Share*.swift`, `Export*.swift`, `ReadingMode*.swift`, `0005_social.sql` | `qa-backend` |
| **platform** | A5, F1, F3, Shelf/Paywall, README | `project.pbxproj`, `PeelPageWidgets/`, `ShelfView.swift`, `PaywallView.swift`, `Notification*.swift`, `Analytics*.swift`, `WidgetSnapshot*.swift`, `0006_platform.sql`, `README.md` | `qa-backend` |
| **admin** | E4, E5 | `admin/**`, `0007_admin.sql` | `qa-backend` |
| **qa-ios** | Verify iOS features | Read-only review, simulator builds, `-peelDemo` + `peelpage://` screenshots | — |
| **qa-backend** | Verify SQL, Core, Admin, Backend | Read-only review, `pglast` parse, `PenguinCoreChecks`, `admin` build | — |

---

## 6. Foundation APIs

### L10n (`ios/PenguinJournal/PenguinJournal/L10n.swift`)
- `L10n.load()` merges `copy.tsv` (fallback `copy.txt`) plus every bundle resource matching `copy_<area>.tsv` or `copy_<area>.txt` (sorted by filename). **Both `.tsv` and `.txt` land in the `.app` bundle**; verified `copy_core.tsv` in `PenguinJournal.app/copy_core.tsv`.
- `AppModel.format(_ key: String, _ value: String) -> String` added for `%@` formatting alongside `format(_:_: Int)`.

### PenguinCore — Generic Item Economy (`Packages/PenguinCore/Sources/PenguinCore/Items.swift`)
- `ShopItemKind`: `.food`, `.consumable`, `.decor`, `.outfit`, `.gacha`, `.bundle`
- `ShopItem`: `id`, `kind`, `titleI18n`, `descriptionI18n`, `assetKey`, `regularPriceFish`, `proPriceFish`, `salePriceFish`, `saleUntil`, `isProExclusive`, `isAvailable`, `stackable`, `maxOwned`, `sortOrder`, `metadataJSON`, plus `title(language:)` and `detail(language:)`.
- `ItemPurchaseBlock`: `.unavailable`, `.proRequired`, `.insufficientFish`, `.maxOwnedReached`, `.invalidQuantity`
- `ItemPurchaseQuote`: `status`, `unitPrice`, `totalPrice`, `quantity`, `acquiredVia`, `block`, `canPurchase`
- `ItemPricing.quote(item:quantity:isPro:balance:currentOwned:now:)` — reuses `DualPrice` semantics plus timed sales (`salePriceFish` / `saleUntil`) and `maxOwned` caps.
- `RewardRule`: `{ amount: Int, dailyCap: Int }` (`daily_cap`)
- `RewardRules`: `[String: RewardRule]` map (`RewardRules.p0Default`), `subscript(reason:)`, `decide(reason:refID:earnedTodayForReason:alreadyClaimed:idempotencyKey:) -> FishGrant?`.

### PenguinCore — Penguin State (`Packages/PenguinCore/Sources/PenguinCore/PenguinState.swift`)
- `PenguinOutfitSlot`: `.head`, `.neck`, `.body`, `.hand`, `.aura`
- `PenguinRoomLayout`: `wallpaper`, `floor`, `window`, `slots: [String: String]`
- `PenguinAdventureState`: `destinationID`, `startedAt`, `returnsAt`, `seed`, `claimed`
- `PenguinState` (`Codable`, `Equatable`, `Sendable`, `currentVersion = 1`): `version`, `name`, `adoptedAt`, `outfit: [String: String]`, `affectionXP`, `hunger` (0–100), `hungerUpdatedAt`, `mood`, `petCountToday`, `lastPetDay`, `fedLog: [String]`, `legacyMeals: Int`, `room: PenguinRoomLayout`, `adventure: PenguinAdventureState?`, `postcards: [String]`, `lastOpenedAt`, `quietMode: Bool`, plus `decodeJSON(_:)` / `encodeJSON()`.

### Catalog & Commerce (`Catalog.swift`, `Models.swift`, `CommerceService.swift`)
- `CatalogLoader.bundledItems() -> [ShopItem]` merges all `seed-items-*.json` bundle files (`{"items": [...]}` or `[ShopItem]`).
- `OwnedItemRecord` (`@Model` in `PenguinCommerce.sqlite`) & `CommerceProfile.penguinStateJSON: String = "{}"`.
- `CommerceService`:
  - `items: [ShopItem]`, `rewardRules: RewardRules`
  - `quantity(of itemID: String) -> Int`, `ownedItemQuantities() -> [String: Int]`
  - `quote(for item: ShopItem, quantity: Int = 1) -> ItemPurchaseQuote`
  - `purchase(item: ShopItem, quantity: Int = 1) async -> ItemPurchaseQuote`
  - `consume(item: ShopItem, quantity: Int = 1, context: String = "") async -> Bool`
  - `claimReward(reason: String, ref: String) async -> FishGrant?` (writes local ledger row first, syncs via `flushRewards()`)
  - `savePenguinStateRemote(_ json: String) async`

### PenguinStore & JournalStore (`PenguinStore.swift`, `JournalStore.swift`, `AppModel.swift`)
- `PenguinStore` (`@MainActor @Observable`, exposed as `app.penguin`): `state: PenguinState`, `save()`, `reloadFromProfile()`. Migrates `UserDefaults` `peel.penguin.fedDays` & `peel.penguin.outfit` once into `PenguinState`.
- `JournalStore` (extracted from `RootView.swift` into `JournalStore.swift`): `createToday(in:folder:)`, `create(on:in:folder:)`, `streak(entries:)`.

### DeepLink & Demo Seeding (`DeepLink.swift`, `DemoSeeder.swift`, `Info.plist`)
- URL scheme `peelpage://` registered in `ios/PenguinJournal/Info.plist`.
- `DeepLink.parse(_ url: URL) -> DeepLink?` supports `journal`, `calendar`, `penguin`/`cottage`, `shelf`, `compose`, `paywall`, `ledger`, `shop`, `item/<id>` (or `shop?item=<id>`), `sheet/<name>`.
- `RootView` handles `.onOpenURL`; `AppModel` exposes `showShop`, `deepLinkItemID`, `deepLinkSheet`.
- `#if DEBUG` launch arg `-peelDemo YES` (`DemoSeeder.seedIfNeeded`) seeds 30 days of entries, moods, jar records, `Pip`, and `520` fish.

### Supabase Migration (`supabase/migrations/0002_core_items.sql`)
- Tables `shop_items` and `user_items` with RLS (`select` for `authenticated`).
- Column `user_profiles.penguin_state jsonb not null default '{}'::jsonb`.
- `app_remote_config` row `reward_rules` + updated `config_read` policy.
- RPCs: `purchase_item(p_item_id, p_quantity, p_idempotency_key)`, `consume_item(p_item_id, p_quantity, p_idempotency_key, p_ref_id)`, `claim_reward(p_reason, p_ref_id, p_idempotency_key)`, `save_penguin_state(p_state)` (size-limited 32KB). All revoked from `public, anon, authenticated` then granted to `authenticated`.
