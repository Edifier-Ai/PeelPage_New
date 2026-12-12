---
name: ios-visual-verify
description: >-
  Build, install, capture screenshots, visually verify iOS UI changes in PeelPage
  on a connected physical iPhone (preferred) or booted iOS Simulator across affected
  tabs/states and Light/Dark modes, and delete temporary verification media upon
  completion. Use after any SwiftUI UI, layout, or styling edit.
---

# PeelPage iOS Visual Verification

## 1. Check Target Device (Real Device First)

Run device discovery before choosing Simulator:

```sh
xcrun devicectl list devices
iph devices
xcrun simctl list devices booted
```

- If a physical iPhone is connected, build for device, install via `xcrun devicectl device install app`, launch, and capture screenshots into `/tmp/peelpage-verify/` with `mkdir -p /tmp/peelpage-verify && iph screenshot -o /tmp/peelpage-verify/<state>.png` (or `iph record -o /tmp/peelpage-verify/<flow>.mp4` for video).
- If the physical iPhone is offline (`unavailable` / `Devices Offline`), inform the user and verify on the booted iOS Simulator.

## 2. Build for iOS Simulator (External Drive Safe)

Because this repo lives on an external drive (`T5`), default `build/` paths fail with `Stale NFS file handle` and `-scheme` can fail on AppleDouble (`._*`) workspace files. Always redirect build products to `/tmp`:

```sh
xcodebuild \
  -project ios/PenguinJournal/PenguinJournal.xcodeproj \
  -target PenguinJournal \
  -sdk iphonesimulator \
  -arch arm64 \
  -configuration Debug \
  CODE_SIGNING_ALLOWED=NO \
  SYMROOT=/tmp/PeelPageBuild/Products \
  OBJROOT=/tmp/PeelPageBuild/Intermediates \
  SHARED_PRECOMPS_DIR=/tmp/PeelPageBuild/Precomps \
  build
```

## 3. Install, Launch & Capture All States

1. Install and launch `com.peelpage.penguinjournal`:
   ```sh
   xcrun simctl terminate booted com.peelpage.penguinjournal 2>/dev/null || true
   xcrun simctl install booted /tmp/PeelPageBuild/Products/Debug-iphonesimulator/PenguinJournal.app
   xcrun simctl launch booted com.peelpage.penguinjournal
   ```
2. Create `/tmp/peelpage-verify` (`mkdir -p /tmp/peelpage-verify`) and capture every affected tab/state in both `light` and `dark` appearance (`xcrun simctl ui booted appearance light|dark`), waiting ~2s after launch before `xcrun simctl io booted screenshot /tmp/peelpage-verify/<state>.png`.
   - Avoid relying on `xcrun simctl openurl` on a fresh simulator if SpringBoard shows a confirmation dialog that dims the screen; dismiss or navigate directly instead.
3. Crop/zoom the modified UI region (saving crops inside `/tmp/peelpage-verify/`) and visually inspect **every captured state** with `read_file`. Check centering, border/corner clipping, spacing symmetry, and Light/Dark contrast.
4. If any temporary `#if DEBUG` navigation hook was used to reach states, remove it, rebuild cleanly, and reinstall the final binary on the device/simulator.

## 4. Clean Up Verification Artifacts (Mandatory)

1. Write all transient verification artifacts (screenshots, cropped regions, screen recordings, and debug exports) exclusively to `/tmp/peelpage-verify/`.
2. Do not save transient verification media into the project repository or `<appDataDir>/brain/<conversation-id>/` (including `scratch/`). Copy an image to `<appDataDir>/brain/<conversation-id>/` only when it is explicitly embedded in a user-facing Markdown report artifact.
3. Immediately after visual verification passes, remove all temporary verification media before finishing the task:
   ```sh
   rm -rf /tmp/peelpage-verify
   ```
