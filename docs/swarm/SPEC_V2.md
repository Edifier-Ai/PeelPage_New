# PeelPage V2 Visual, Skeletal Rig & Tactile Redesign — Swarm Specification

Repo: `/Users/summer2077/Desktop/T5/AI_Projects/PeelPage` (current release **`v2.2.0` / Build & `versionCode` `4`**; V2 baseline `main` @ `5a258fe`)

> **`v2.1.0` – `v2.2.0` Production Alignment Notes**:
> - **Dual-Platform Parity (`ios/` + `android/` + `shared/`)**: All V2 tactile components, 19-bone 2D skeletal rig (`PenguinRigView`), fonts (`PatrickHand`, `Gaegu`), 6 `.wav` SFX, and expanded 15-pack / 10-illustrated-paper catalog are shared across universal iOS/iPadOS (`TARGETED_DEVICE_FAMILY = "1,2"`) and native Android Jetpack Compose (`android/`, synced at build time via `PeelSharedAssetsPlugin` from `shared/`).
> - **Screen 5 (`Market` Root Tab) & `SettingsSheet`**: The 4th Dock tab is **Market (`市集`)** (`ShopView(isRootTab: true)` / `ShopScreen.kt` with 6 tabs: `Stickers`, `Treats`, `Outfits`, `Decor`, `Items`, `Gacha`), while Settings lives in modal **`SettingsSheet`** (`ShelfView.swift` / `SettingsSheet.kt`, `peelpage://settings`). The center Dock `+` button opens a `Write Journal` / `Log Mood` menu, and iOS toasts render through pass-through `AppToastWindowPresenter`.
> - **Screen 6 (Pro Paywall)**: Wax seal and footer copy present **`"Ad-free rewards / 免广告直领"`**, pairing with `RewardedAdService` (opt-in video rewards for free users; instant ad-free claim for Pro subscribers) and `sync_client_pro_status` lifetime/`admin_grant` membership protection.
> - **Screen 3 (Calendar & Physics Mood Jar)**: Supports multi-mood standalone jar drops, contoured SpriteKit/`CoreMotion` (iOS, with idle physics sleep) & JBox2D/accelerometer (Android) physics, and recorded-days monthly bonus tracking.
> - **Screen 4 (Editor & Free-Text Canvas)**: Supports movable/rotatable `text_box` elements (`Clear` / `Paper` / `Tape` / `Sticky` styles, font/size/ink/alignment/bold/italic & `ExportRenderer` parity), 10 illustrated paper themes (`paper_art_*`), full-body RTF/canvas search indexing, and Obj-C `AudioTapGuard` (iOS) / `DictationController` (Android) speech dictation.
> - **Screen 1 (Pip's Cottage)**: Implements 4-tier fullness (`hungry` / `peckish` / `cozy` / `energized` `85+`), Energized buffs (`+8 XP` pet, `+5 Fish` journal bonus), floating numerical `+XP` feedback, and Bond Level-Up celebration + gift cards.

## 1. User Decisions (Final)
1. **Visual Direction Approved ("这套好极了")**: Match the 6 approved concept mockups under `/Users/summer2077/.gemini/antigravity/brain/df248fc2-a421-4642-88c3-9572239dbbb3/design_concepts/`:
   - `concept_01_cottage.jpg` — Pip's Cottage (full-bleed layered wood cottage, aurora window, lamp, mood jar on shelf, desk, door + mailbox, knitted rug, 4 die-cut charm actions)
   - `concept_02_home.jpg` — Journal Home (warm cotton paper, handwritten greeting, panoramic living cottage peek, deckled sage-washi-taped Today card, 7-day actual penguin mood sticker stamps, Polaroid entry cards)
   - `concept_03_calendar.jpg` — Monthly Sticker Calendar (washi-tape tabs, default Moods lens with tilted diverse penguin mood stickers, coral-circled today, wood desk strip with physical glass Mason Mood Jar + paperclipped Mood Report card)
   - `concept_04_editor.jpg` — Textured Cream Editor (dot-grid warm cotton paper `#FAF5EA`, stitched Save pill, taped Polaroid & curled star sticker, live writing penguin perched directly on top of a stitched canvas pencil pouch with 100% die-cut sticker tools & wooden undo/redo)
   - `concept_05_shop.jpg` — Antarctic Market / Sticker Stall (fairy-lit snowy wooden stall with shopkeeper penguin, wooden hanging tag tabs across `Stickers / Treats / Outfits / Decor / Items / Gacha`, vintage drag-to-crank Gacha machine, crinkle-edge kraft sticker packets on wood shelves; promoted to 4th root Dock tab **Market** in `v2.1.0`)
   - `concept_06_paywall.jpg` — PeelPage Pro Invitation (crowned aurora-cottage penguin, sage wax-seal `"Ad-free rewards"`, 6-icon sticker perk grid, cotton-ticket pricing options)
2. **Every Penguin Presence MUST Be Alive & Animated**: Everywhere Pip appears (Cottage, Home peek banner, Editor pencil-pouch rim, Sticker Stall counter, Paywall aurora arch, Onboarding, Return Letter), Pip MUST render using the live **2D Cutout Skeletal Rig** (`PenguinRigView` / `InteractivePenguinView`), never a static frozen PNG!
3. **Typography = Warm Handwritten Display Font ("手写体")**: Bundle SIL-OFL Google Font `PatrickHand-Regular.ttf` (and optionally `Gaegu-Bold.ttf` for playful notes/accents) under `ios/PenguinJournal/PenguinJournal/Resources/Fonts/`, register at launch via `CTFontManagerRegisterFontsForURL`, and expose `PeelTypography` (`displayTitle`, `sectionTitle`, `cardTitle`, `handwrittenNote`, `body`, `caption`, `fishDigits`) with warm rounded fallback for CJK/non-Latin scripts.
4. **Skeletal Animation ("引入骨骼动画，一步到位")**:
   - Build a genuine **2D Cutout Skeletal Animation Engine** (`PenguinCore/SkeletonRig.swift` + `PenguinSkeletonRig.swift` + `InteractivePenguinView.swift`):
     - Hierarchical FK bone tree: `root` (shadow + squash/stretch) -> `pelvis` -> `torso` -> [`leftFoot`, `rightFoot`, `leftFlipper`, `rightFlipper`, `head` -> (`faceEyes`, `faceBeak`, `faceBlush`, `headSocket`), `neckSocket` -> `scarfTail1` -> `scarfTail2` (2-bone spring-damper physics!), `bodySocket`, `handSocket`, `auraSocket`].
     - Keyframed animation clips with smooth crossfade blending (`idle`, `walking`, `waving`, `happyBounce`, `eating`, `pettedBliss`, `sleepyNod`, `hungryPlead`, `writing`, `shopkeeper`, `royalPose`, `draggedDangle`).
     - Autonomous natural blinking (2.8–5.5s randomized), continuous breathing, rhythmic beak chomp when eating, foot-alternating waddle walking across the cottage rug, finger-touch gaze tracking, tap poke, long-press-drag purring rub, drag-lift dangle + spring landing, and device shake reaction!
     - Uses modular colored-pencil body-part textures generated by `artist` (with seamless fallback to existing `stk_penguin_*` textures so it always looks 100% colored-pencil hand-painted, NEVER primitive geometric shapes).
     - Also expose an `ExternalPenguinRigAdapter` protocol slot for future drop-in `.riv` Rive state machines.
5. **Full Scope**: Execute Stage 1 + Stage 2 + Stage 3 completely!

---

## 2. Environment & Anti-Collision Rules
- **Git worktrees**: `.worktrees/` is already in `.git/info/exclude`.
  - `core-v2` works ONLY on `main` in `/Users/summer2077/Desktop/AI_Projects/PeelPage` and is the ONLY integrator who edits `main`.
  - All other authors create worktrees: `git -C /Users/summer2077/Desktop/AI_Projects/PeelPage worktree add .worktrees/<you> -b feat/<you> main` and work ONLY inside `.worktrees/<you>`.
  - Commits use `git -c user.name="PeelPage Swarm" -c user.email="swarm@peelpage.local" commit`. **NEVER push.**
- **Build command** (each worker uses its own DerivedData):
  ```bash
  xcodebuild -project ios/PenguinJournal/PenguinJournal.xcodeproj \
    -scheme PenguinJournal \
    -destination 'platform=iOS Simulator,name=iPhone 17' \
    -derivedDataPath /tmp/peel-dd-<worker> \
    CODE_SIGNING_ALLOWED=NO build
  ```
- **Core checks**: `swift run --package-path Packages/PenguinCore PenguinCoreChecks`
- **Design invariants**:
  - Colors in `Assets.xcassets` colorsets (no new hard-coded `Color(red:...)`).
  - Core icons through `StickerImageView` / `StickerArtwork` — eliminate mismatched black SF Symbols on main screens.
  - All `copy_*.tsv` rows MUST have 8 tab-separated columns (`key\ten\tja\tko\tde\tfr\tes\tzh`).
  - Respect `accessibilityReduceMotion` and `app.penguin.state.quietMode` (disable ambient loops/haptics/SFX gracefully).
  - Touch targets `>= 44pt`.
  - SwiftData + CloudKit safety preserved (no breaking schema changes).
- **Art relay**: Workers post `@artist-v2 need: <key> — <description>`. `artist-v2` posts `@coordinator gen-request batch N:` (<=12 keys per batch). Coordinator invokes `image-generator`, moves files to `/Users/summer2077/.gemini/antigravity/brain/df248fc2-a421-4642-88c3-9572239dbbb3/art_v2/raw/batchN/<key>.jpg`, and notifies `@artist-v2`.
- **Screenshots**: Save to `/Users/summer2077/.gemini/antigravity/brain/df248fc2-a421-4642-88c3-9572239dbbb3/shots_v2/` and flag as `Screenshot: <abs path> | <desc <= 10 words>`. Wait >= 3 seconds after `simctl launch` before capturing so LaunchScreen crossfade is 100% finished!

---

## 3. Worker Ownership Matrix (V2 Redesign)

| Worker | Scope & Owned Files |
|---|---|
| **core-v2** | V2 Foundation + Integrator: download & bundle SIL-OFL handwritten fonts (`Resources/Fonts/PatrickHand-Regular.ttf`, `Gaegu-Bold.ttf`), `PeelTypography.swift`, `PeelMotion.swift`, `PeelHaptics.swift`, `TactileComponents.swift` (`PaperGrainOverlay`, `DeckledPaperCard`, `WashiTapeStrip`, `WashiSegmentBar`, `StitchedPillButton`, `WaxSealBadge`), `PeelFlightOverlay.swift`, new `Assets.xcassets` colorsets (`paperCream`, `woodWarm`, `woodDark`, `stitchLine`, `waxSage`), fix BUG-1 (warm LaunchScreen background) & BUG-2 (`PaperBackground` warm cream + grain), `RootView.swift` flight overlay & dock glow, `docs/swarm/TRACKER_V2.md`, merge all branches on `main`. |
| **rig** | 2D Cutout Skeletal Animation Engine: `Packages/PenguinCore/Sources/PenguinCore/SkeletonRig.swift` (+ `PenguinCoreChecks` tests for bone FK, clip blending, spring physics), `PenguinSkeletonRig.swift`, `InteractivePenguinView.swift`, refactor `PenguinAvatar.swift`, `PenguinCompanionView.swift`, `OnboardingView.swift` so Pip is live skeletal-animated everywhere. |
| **artist-v2** | All new V2 visual & audio assets ONLY: `Assets.xcassets/rig_penguin_*.imageset`, `Assets.xcassets/scene_*.imageset`, `Assets.xcassets/obj_*.imageset`, `Assets.xcassets/stk_ui_*.imageset`, `Assets.xcassets/paper_grain_tile.imageset`, and `Resources/Sounds/*.wav` (6 crisp warm tactile SFX). |
| **cottage-home** | Screen 1 (Cottage) & Screen 2 (Home): `PenguinRoomView.swift`, `RoomAtmosphereView.swift`, `RoomDecorView.swift`, `PenguinInteractionViews.swift`, `JournalHomeView.swift`, `Resources/copy_cottage_v2.tsv`. Match `concept_01_cottage.jpg` & `concept_02_home.jpg`. |
| **calendar-editor** | Screen 3 (Calendar) & Screen 4 (Editor): `CalendarScreen.swift` (fix BUG-3 default Moods lens, washi tabs, tilted stickers, physical glass Mason jar + paperclipped report on wood desk), `EditorScreen.swift`, `EditorComposerView.swift`, `EditorSheets.swift`, `EditorSaveCeremonyView.swift`, `SoundPlayer.swift` (play real bundled `.wav` SFX), `Resources/copy_editor_v2.tsv`. Match `concept_03_calendar.jpg` & `concept_04_editor.jpg`. |
| **shop-paywall** | Screen 5 (Sticker Stall & Gacha), Screen 6 (Pro Invitation) & Shelf/Ledger polish: `ShopViews.swift`, `GachaView.swift` (drag-to-crank gacha + swipe-to-rip sticker pack unboxing!), `PaywallView.swift` (fix BUG-4 non-dimming tickets, crowned skeletal Pip in aurora arch, wax seal, 6-icon grid), `ShelfView.swift`, `FishLedgerView.swift`, `Resources/copy_shop_v2.tsv`. Match `concept_05_shop.jpg` & `concept_06_paywall.jpg`. |
| **qa-visual** | Read-only visual & build QA in detached worktree `.worktrees/qa-visual`: build verification, `PenguinCoreChecks`, 8-column `copy*.tsv` check, zero `Color(red:...)` check, iPhone 17 simulator full-window screenshots (waiting past launch crossfade!) of all redesigned screens compared against `concept_01..06`, defect reporting by `@author`. |
| **monitor-2** | Stall monitor (`swarm_monitor` skill). |

---

## 4. V2 Foundation & Rig APIs

### core-v2 APIs

- **Handwritten Display Fonts & Typography (`PeelTypography.swift`)**:
  - Bundled SIL-OFL fonts under `ios/PenguinJournal/PenguinJournal/Resources/Fonts/`: `PatrickHand-Regular.ttf` (`PatrickHand-Regular`) and `Gaegu-Bold.ttf` (`Gaegu-Bold`), registered at app launch via `PeelTypography.registerBundledFonts()` in `PenguinJournalApp.init()`.
  - Semantic styles (with rounded fallback cascade for CJK/non-Latin scripts & Dynamic Type scaling):
    - `PeelTypography.displayTitle` (32pt Patrick Hand)
    - `PeelTypography.pageTitle` (28pt Patrick Hand)
    - `PeelTypography.sectionTitle` (23pt Patrick Hand)
    - `PeelTypography.cardTitle` (20pt Patrick Hand)
    - `PeelTypography.handwrittenNote` (18pt Gaegu Bold)
    - `PeelTypography.bubbleText` (17pt Patrick Hand)
    - `PeelTypography.body` (rounded `.body`)
    - `PeelTypography.caption` (rounded `.caption`)
    - `PeelTypography.fishDigits` (rounded `.subheadline`, semibold, `.monospacedDigit()`)
  - Parameterized helpers: `PeelTypography.handwritten(size:relativeTo:uiStyle:fallbackWeight:)`, `PeelTypography.playfulNote(size:relativeTo:uiStyle:fallbackWeight:)`, `PeelTypography.body(size:weight:)`, `PeelTypography.fishDigits(size:weight:)`.

- **Warm Stationery Palette (`DesignSystem.swift` + `Assets.xcassets`)**:
  - New light/dark colorsets exposed on `Palette`:
    - `Palette.paperCream` (`#FAF5EA` / `#22201C`)
    - `Palette.woodWarm` (`#D9B48B` / `#4A3A2B`)
    - `Palette.woodDark` (`#9E7550` / `#2E2319`)
    - `Palette.stitchLine` (`#C7B8A5` / `#4A433B`)
    - `Palette.waxSage` (`#8AA889` / `#556D55`)
    - `Palette.cottageGlow` (`#FFE6A8` / `#7A6332`)
  - Soft accent tokens also exposed: `Palette.butterSoft`, `Palette.lavenderSoft`, `Palette.sageSoft`, `Palette.glacierSoft`.
  - `PaperBackground(themeID:)` fixed (BUG-2): `paper_cream_default` renders `Palette.paperCream` + warm subtle dot-grid + `PaperGrainOverlay`; all paper themes layer `PaperGrainOverlay`.
  - LaunchScreen fixed (BUG-1): `UILaunchScreen.UIColorName = bgCanvas` in `ios/PenguinJournal/Info.plist`.

- **Motion & Haptics (`PeelMotion.swift`, `PeelHaptics.swift`)**:
  - `PeelMotion.snappy`, `PeelMotion.bouncy`, `PeelMotion.gentle`, `PeelMotion.peel`, `PeelMotion.quietFade`.
  - `PeelMotion.animation(_:reduceMotion:quietMode:subtleFadeInQuietMode:)` (`Animation` overload) and `PeelMotion.animation(preset:reduceMotion:quietMode:subtleFadeInQuietMode:)` (`PeelMotion.Preset`), `PeelMotion.allowsAmbientMotion(reduceMotion:quietMode:)`, `PeelMotion.run(_:reduceMotion:quietMode:_:)`.
  - `PeelHaptics.selection(quietMode:)`, `PeelHaptics.soft(intensity:quietMode:)`, `PeelHaptics.solid(intensity:quietMode:)`, `PeelHaptics.ratchetTick(quietMode:)`, `PeelHaptics.petPurr(quietMode:)`, `PeelHaptics.celebrate(quietMode:)`.
  - `PeelHaptics.isQuietMode` is synced automatically from `AppModel` / `PenguinStore` / `RootView`, so parameterless calls like `PeelHaptics.soft()` automatically respect `app.penguin.state.quietMode`.

- **Tactile Stationery Components (`TactileComponents.swift`)**:
  - `PaperGrainOverlay(opacity:seed:)` — tiles `paper_grain_tile` if present in `Assets.xcassets`, otherwise renders deterministic cotton-paper fiber grain in `Canvas` (`allowsHitTesting(false)`).
  - `DeckledPaperShape(amplitude:segmentLength:seed:)` & `DeckledPaperCard(fill:padding:grainOpacity:seed:content:)` — organic hand-torn cotton paper card with grain and warm soft shadow.
  - `WashiTapeStyle` (`.sageGrid`, `.lavender`, `.butter`, `.coral`, `.wood`), `TornTapeShape`, `WashiTapeStrip(style:width:height:rotationDegrees:opacity:label:)`.
  - `WashiSegmentBar(selection:items:style:quietMode:)` with `WashiSegmentItem(value:title:tapeStyle:)` and `WashiSegmentStyle` (`.washiTape`, `.woodTag`, `.paperPill`) replacing `Picker(.segmented)`.
  - `StitchedPillRole` (`.primary`, `.sage`, `.warm`, `.cream`, `.danger`), `StitchedPillButtonStyle(role:fullWidth:compact:)`, and `StitchedPillButton(_:role:fullWidth:compact:leadingSticker:trailingSticker:action:)` / generic label overload.
  - `WaxSealShape` & `WaxSealBadge(title:tint:useCustomTintOnly:size:rotationDegrees:)` — uses `obj_wax_seal` artwork when present (unless `useCustomTintOnly: true`), falling back to sculpted scalloped vector seal.

- **Global Flight Overlay & Dock Glow (`PeelFlightOverlay.swift`, `AppModel.swift`, `RootView.swift`)**:
  - `app.flights` (`FlightCoordinator`) registered at `RootView` with coordinate space `PeelFlightSpace.name` (`"peel.flight.space"`) and overlay `PeelFlightOverlay(coordinator: app.flights)`.
  - Anchors via `.flightAnchor(_ id: FlightAnchorID)` (`FishChip` auto-registers `.fishChip`; `RootView` auto-registers `.dockJournal`, `.dockCalendar`, `.dockCompose`, `.dockPenguin`, `.dockShelf`; screens can register `.moodJar`, `.penguinMouth`, or `.custom(String)`).
  - Launchers:
    - `app.flights.launchFish(from: CGPoint, to: CGPoint, count: Int = 1, onArrive: (() -> Void)? = nil)`
    - `app.flights.launchFish(from: FlightAnchorID, to: FlightAnchorID = .fishChip, count: Int = 1, onArrive: (() -> Void)? = nil)`
    - `app.flights.launchSticker(asset: String, from: CGPoint, to: CGPoint, size: CGFloat = 48, targetDockTab: DockTab? = nil, onArrive: (() -> Void)? = nil)`
    - `app.flights.launchSticker(asset: String, from: FlightAnchorID, to: FlightAnchorID = .dockJournal, size: CGFloat = 48, onArrive: (() -> Void)? = nil)`
    - `app.flights.triggerDockBounce(_ tab: DockTab)`
  - Active Dock tab in `RootView` renders a warm golden `Palette.cottageGlow` radial halo glow and bounces with `PeelMotion.bouncy` when a flying sticker arrives.

### rig APIs

- **Pure-Swift Skeletal Core (`Packages/PenguinCore/Sources/PenguinCore/SkeletonRig.swift`)**:
  - `PenguinBoneID` (19 hierarchical bones in `topologicalOrder`): `root`, `pelvis`, `torso`, `leftFoot`, `rightFoot`, `leftFlipper`, `rightFlipper`, `head`, `eyes`, `beak`, `blush`, `headSocket`, `neckSocket`, `scarfNeck`, `scarfTail1`, `scarfTail2`, `bodySocket`, `handSocket`, `auraSocket`.
  - `BoneTransform(dx:dy:rotationDeg:scaleX:scaleY:)`, `WorldBoneTransform`, `RigPoint`, `EyeExpression` (`open`, `happy`, `blink`, `sleepy`, `bliss`, `focused`, `pleading`), `BeakExpression` (`closed`, `smileOpen`, `chomp`, `oMouth`), `RigPose`.
  - `PenguinAnimState` (12 states): `idle`, `walking`, `waving`, `happyBounce`, `eating`, `pettedBliss`, `sleepyNod`, `hungryPlead`, `writing`, `shopkeeper`, `royalPose`, `draggedDangle` — plus `PenguinAnimState.from(pose:)` and `PenguinAnimState.from(mood:)`.
  - `SkeletonFK.evaluateWorldTransforms(for pose:)` computes full parent-to-child FK transforms.
  - `SkeletonClipEvaluator`: `evaluate(state:time:enableBlink:blinkSeed:)`, `blend(from:to:progress:eased:)`, `blinkFactor(at:seed:)` (deterministic intervals strictly in `[2.8, 5.5]s`, `0.14s` duration), `staticPose(for:)`.
  - `SpringBoneState`: coupled 2-bone damped scarf tail spring (`angle1Deg`, `angle2Deg`), volume-preserving body squash-and-stretch impulse (`triggerSquashImpulse(_:)`, `triggerScarfImpulse(_:)`), smooth gaze tracking, `step(dt:horizontalAccel:verticalAccel:windDeg:targetGaze:)`, `apply(to:)`.

- **SwiftUI Cutout Rig Renderer (`PenguinSkeletonRig.swift`)**:
  - `PenguinRigView(state:outfitSlots:stage:size:gazeTarget:isInteractive:animated:facingLeft:showGroundShadow:showDieCutOutline:impulseToken:squashImpulse:horizontalAccel:verticalAccel:propOverride:)`
    - 60/120fps `TimelineView(.animation)` renderer with automatic crossfade blending, 2-bone spring scarf physics (`rig_penguin_scarf_neck` + articulated upper/lower `rig_penguin_scarf_tail`), modular colored-pencil parts (`rig_penguin_torso`, `flipper_l/r`, `foot`, `apron`, `crown`, `pencil_pad`) with unified outer warm die-cut sticker outline + soft ground shadow, and automatic fallback to hand-painted `stk_penguin_*` stickers if any part is absent.
    - Respects `accessibilityReduceMotion` and `app.penguin.state.quietMode` (freezes cleanly to `staticPose`).
    - Auto-mounts `outfitSlots` (`head`/`neck`/`body`/`hand`/`aura`) onto live FK sockets and auto-applies `rig_penguin_apron` in `.shopkeeper`, `rig_penguin_crown` in `.royalPose`, and `rig_penguin_pencil_pad` in `.writing`.
  - `PenguinRigPropOverride` presets: `.shopkeeper`, `.royal`, `.writing`.
  - `ExternalPenguinRigAdapter` protocol + `PenguinRigAdapterRegistry.shared.adapter` slot for future `.riv` Rive drop-in.

- **Tactile Interactive Wrapper (`InteractivePenguinView.swift`)**:
  - `InteractivePenguinView(baseState:outfitSlots:stage:size:allowDrag:allowWander:wanderRange:speechBubble:showGroundShadow:showDieCutOutline:propOverride:onTap:onPetTick:onDrop:)` and convenience `init(penguinState:baseState:size:allowDrag:allowWander:wanderRange:speechBubble:showGroundShadow:propOverride:onTap:onPetTick:onDrop:)`.
  - Built-in gestures: tap poke (`happyBounce` + hand-drawn hearts/sparkles), long-press/rub drag (`pettedBliss` + `PeelHaptics.petPurr`), optional `allowDrag` lift-and-dangle (`draggedDangle` + landing squash impulse), optional `allowWander` autonomous cottage rug stroll (`idle` <-> `walking`), and live finger gaze tracking.
  - `PenguinStorySpeechBubble(text:)` using `PeelTypography.bubbleText` & `Palette.paperCream`.

- **Upgraded Shared Components (Wave 2 Drop-In Ready)**:
  - `PenguinAvatar` (`animated: Bool = true` flag; set `animated: false` for PDF/export snapshots) now renders live skeletal `PenguinRigView` everywhere.
  - `PenguinCompanionView(activity:size:showBubbleByDefault:onTap:)` sits directly on the editor pencil-pouch rim (no boxy capsule frame) in live `.writing` skeletal animation with floating storybook whisper bubble.
  - `OnboardingView` greets the user with live `.waving` + `.happyBounce` + `.writing` `InteractivePenguinView`.
  - **Screen Presets for Wave 2**:
    - Cottage (`cottage-home`): `InteractivePenguinView(penguinState: app.penguin.state, size: 154, allowDrag: true, allowWander: true, wanderRange: 54, speechBubble: ..., onTap: ...)`
    - Home banner peek (`cottage-home`): `PenguinRigView(state: .waving, outfitSlots: app.penguin.state.outfit, size: 84, showGroundShadow: false)`
    - Editor pencil pouch (`calendar-editor`): `PenguinCompanionView(activity: companionActivity)`
    - Sticker Stall counter (`shop-paywall`): `PenguinRigView(state: .shopkeeper, outfitSlots: app.penguin.state.outfit, size: 118, showGroundShadow: false, propOverride: .shopkeeper)`
    - Paywall aurora arch (`shop-paywall`): `PenguinRigView(state: .royalPose, outfitSlots: app.penguin.state.outfit, size: 148, propOverride: .royal)`
