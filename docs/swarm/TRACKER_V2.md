# PeelPage V2 Redesign Swarm Integration Tracker

| Track / Branch | Owner | Status | Commit | Notes |
|---|---|---|---|---|
| V2 Foundation (`main`) | `core-v2` | done | `535f767` | Fonts (`PatrickHand-Regular.ttf`, `Gaegu-Bold.ttf`), `PeelTypography`, `PeelMotion`, `PeelHaptics`, `TactileComponents`, `PeelFlightOverlay`, stationery colorsets, BUG-1 & BUG-2 fixes, Dock glow |
| `feat/artist-v2` | `artist-v2` | done | `c5e1c16` (`d99ca3f`) | 35 `.imageset`s (modular `rig_penguin_*`, layered cottage/stall scenes, `obj_*`, `stk_ui_*`, `paper_grain_tile`) + 6 `.wav` SFX verified in `.app` |
| `feat/rig` | `rig` | done | `c275bb4` (`e8f119f`) | 2D Cutout Skeletal Animation Engine (`SkeletonRig.swift`, `PenguinSkeletonRig.swift`, `InteractivePenguinView.swift`, live animated `PenguinAvatar`/`PenguinCompanionView`/`OnboardingView`, `SPEC_V2` §4 `rig APIs`) |
| `feat/cottage-home` | `cottage-home` | pending | — | Screen 1 (Pip's Cottage) & Screen 2 (Journal Home) matching `concept_01` & `concept_02` |
| `feat/calendar-editor` | `calendar-editor` | pending | — | Screen 3 (Calendar + BUG-3 + glass jar) & Screen 4 (Cream Editor + pencil pouch + WAV SFX) matching `concept_03` & `concept_04` |
| `feat/shop-paywall` | `shop-paywall` | pending | — | Screen 5 (Sticker Stall + crank Gacha + rip packs) & Screen 6 (Pro Paywall + BUG-4) matching `concept_05` & `concept_06` |
| Visual & Build QA | `qa-visual` | pending | — | Simulator screenshots vs `concept_01..06`, TSV 8-col check, zero `Color(red:...)` check |
