---
name: peelpage-art-assets
description: >-
  Generate, crop, audit, and integrate PeelPage colored-pencil watercolor art
  assets (stickers, washi tapes, frames, penguin outfits/auras, cottage walls
  and floors, app icons, and store screenshots/holiday variants) across shared/
  and iOS/Android catalogs. Use whenever creating or updating visual assets,
  outfit sprites, or app store graphics in PeelPage.
---

# PeelPage Art Asset & Store Visual Pipeline

## 1. Visual Style Baseline & Reference Anchors

All PeelPage artwork follows one unified storybook style: **soft pastel watercolor washes with textured warm dark walnut-brown colored-pencil closed outlines** on a **pure flat `#FFFFFF` background**, with **strictly NO text, NO labels, NO grid/dividing lines, and NO cast drop shadows**. The mascot is a rounded dusty-lavender baby penguin with cream belly, diagonal blush, and small yellow beak.

Always anchor prompts to the canonical reference images in `ios/PenguinJournal/PenguinJournal/Resources/Assets.xcassets/` (or `shared/artwork/`):
- **Penguin mood stickers (`stk_mood_*`)**: `stk_mood_calm.png`
- **Food (`stk_food_*`)**: `stk_food_salmon.png`
- **Furniture / decor (`stk_decor_*`)**: `stk_decor_lamp_warm.png`
- **Washi tape (`tape_*`)**: `tape_sage_grid.png`
- **Frames (`frame_*`)**: `frame_cream_tape.png`
- **Headwear (`stk_outfit_head_*`)**: `stk_outfit_head_beanie.png`
- **Body outfits (`stk_outfit_body_*`)**: `stk_outfit_body_sweater.png`
- **Auras (`stk_outfit_aura_*`)**: `stk_outfit_aura_star.png`
- **Cottage walls (`scene_wall_*`)**: `scene_wall_cozy_wood.png`
- **Cottage floors (`scene_floor_*`)**: `scene_floor_oak.png`

## 2. Category-Specific Composition & Border Rules

| Asset Class | Border / Alpha Rule | Geometry & Rig Constraints |
|---|---|---|
| Stickers, food, decor, frames, gift bundles | **Keep** neat warm cream-white die-cut paper sticker border | Single centered object; check for AI artifacts (e.g., double teapot handles, pseudo-letters on dials) |
| Washi tapes (`tape_*`) | Thin cream-white die-cut sticker border | Horizontal flat strip, ~3.2:1 width-to-height ratio, hand-torn zig-zag left/right ends |
| Penguin wearables (`stk_outfit_head_*`, `neck`, `body_*`) | **NO** outer white sticker border, **NO** mannequin, **NO** penguin body; clip tight to colored-pencil outline | Body garments must be **wide sleeveless rounded penguin silhouettes** (never human long-sleeve shirts that clip onto the belly), matching real-time `bodyOuterPath` clipping in `PenguinSkeletonRig.swift` and `PenguinRigView.kt` |
| Held props (`stk_outfit_hand_*`, e.g., teacup/lantern) | Tight colored-pencil outline, no white halo | Apply 0.10 rotation damping clamped to `±8°` in both rigs so held cups/lanterns stay upright during cheer animations |
| Auras (`stk_outfit_aura_*`) | Tight outline, **NO** white sticker halo | Leave an open empty center space for the penguin to stand inside |
| Cottage walls (`scene_wall_*`) | Full-bleed edge-to-edge, no border | `1:1` square: bottom ~22% light-wood wainscoting, top ~78% flat front-facing wall, no furniture |
| Cottage floors (`scene_floor_*`) | Full-bleed edge-to-edge, no border | `16:9` landscape: horizontal wooden baseboard molding at top, indoor floor perspective below, no furniture |

## 3. Batch Generation, Concurrency & Local Image Processing

1. **2×2 Quadrant Sheets**: Pack 4 small same-category items into one `1:1` pure `#FFFFFF` image in a clean 2×2 layout with wide outer margins and wide gaps between quadrants so items never touch or overlap.
2. **Rate-Limit Guardrail**: Cap concurrent image-generation subagents to **4–9 per batch**. Launching 13+ in the same second triggers `HTTP 429 RESOURCE_EXHAUSTED` (2s quota reset) with silent zero-reply drops. Always require subagents to return `{"key": "...", "path": "..."}` JSON so missed keys can be re-queued deterministically.
3. **Local Cropping & Alpha Inspection**: Terminal Python on this machine lacks `PIL` and `numpy`. Write lightweight Swift (`CoreGraphics` / `ImageIO`) scripts for alpha checks, bounding-box inspection, quadrant slicing, and padding checks (verify `CGImage` parameter labels before running).
4. **No decorative emojis**: Never place emoji characters in UI icons, buttons, or localized labels—render shared artwork through `StickerImageView` / `StickerArtwork` or custom vector icons.

## 4. App Icons & Store Screenshots

- **AppIcon**: Export `1024×1024` **RGB PNG with NO alpha channel** (`hasAlpha: no`) for App Store Connect compliance; sync `admin/app/icon.png` (`256×256` rounded PNG). Present multi-direction candidates in a 60pt Light/Dark home-screen + store-list comparison view before finalizing.
- **Google Play Store Assets**:
  - Use exact dimensions with `hasAlpha: no` PNGs: Icon `512×512`, Feature Graphic `1024×500`, Screenshots `1080×1920`.
  - **Strip all iOS hardware/OS artifacts** (no iPhone frames, Dynamic Island, notch, or Home Bar).
  - If a screenshot exposes any rig/clipping defect, fix the underlying client code and sprite artwork first—never paint over bugs in screenshots.
- **Holiday / Seasonal Store Variants**: Keep the original store asset directory untouched; edit existing base images incrementally with holiday elements and output to a separate folder (e.g., `store-assets/google-play-en-holiday`), preserving layout, legible UI text, and exact pixel specs.

## 5. Multi-Platform Catalog Registration & Verification

1. Place finalized PNGs in `shared/artwork/` AND mirror byte-for-byte into `ios/PenguinJournal/PenguinJournal/Resources/Assets.xcassets/<key>.imageset/` (Android syncs from `shared/` via `PeelSharedAssetsPlugin`).
2. Update `shared/seed/*.json`, iOS `Resources/seed*.json`, 7-language `shared/copy/copy*.tsv` (+ iOS mirror), and Supabase migrations + `supabase/bootstrap.sql` (see `peelpage-copy-sync`).
3. Run `python3 scripts/verify-contracts.py --strict-dead-keys` to confirm zero missing asset keys and exact byte parity, then visually inspect Light/Dark modes in Simulator (`ios-visual-verify`).
