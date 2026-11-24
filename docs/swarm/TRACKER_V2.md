# PeelPage V2 Redesign Swarm Integration Tracker

| Track / Branch | Owner | Status | Commit | Notes |
|---|---|---|---|---|
| V2 Foundation (`main`) | `core-v2` | done | `535f767` | Fonts (`PatrickHand-Regular.ttf`, `Gaegu-Bold.ttf`), `PeelTypography`, `PeelMotion`, `PeelHaptics`, `TactileComponents`, `PeelFlightOverlay`, stationery colorsets, BUG-1 & BUG-2 fixes, Dock glow |
| `feat/artist-v2` | `artist-v2` | done | `c5e1c16` (`d99ca3f`) | 35 `.imageset`s (modular `rig_penguin_*`, layered cottage/stall scenes, `obj_*`, `stk_ui_*`, `paper_grain_tile`) + 6 `.wav` SFX verified in `.app` |
| `feat/rig` | `rig` | done | `c275bb4` (`e8f119f`) | 2D Cutout Skeletal Animation Engine (`SkeletonRig.swift`, `PenguinSkeletonRig.swift`, `InteractivePenguinView.swift`, live animated `PenguinAvatar`/`PenguinCompanionView`/`OnboardingView`, `SPEC_V2` §4 `rig APIs`) |
| `feat/cottage-home` | `cottage-home` | done | `f3f5b19` (`b4d878c`) | Screen 1 (Full-bleed layered Pip's Cottage + interactive skeletal Pip + 4 die-cut charms + feeding flight) & Screen 2 (Warm cotton Home + cottage peek + deckled washi Today card + 7-day mood stamps + Polaroid cards) |
| `feat/calendar-editor` | `calendar-editor` | done | `11a6cf0` (`f0fa617`) | Screen 3 (Calendar + BUG-3 Moods default + washi tabs + glass jar on oak desk) & Screen 4 (Cream dot-grid Editor + pencil pouch + 6 `.wav` SFX + Save stamp ceremony) |
| `feat/shop-paywall` | `shop-paywall` | done | `ce00e01` (`241a709`) | Screen 5 (Sticker Stall + drag-to-crank Gacha + swipe-to-rip sticker packs) & Screen 6 (Pro Paywall + BUG-4 non-dimmed tickets + WaxSealBadge) + Shelf & Ledger V2 |
| Visual & Build QA | `qa-visual` | in_progress | — | `calendar-editor` & `shop-paywall` passed (#133); ready for final `cottage-home` & full-suite visual QA |
