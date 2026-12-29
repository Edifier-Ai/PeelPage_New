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

- If a physical iPhone is connected, build for device, install via `xcrun devicectl device install app`, launch, and capture screenshots into `/tmp/peelpage-verify/` with `mkdir -p /tmp/peelpage-verify && iph screenshot -o /tmp/peelpage-verify/<state>.png` (or `iph record -o /tmp/peelpage-verify/<flow>.mp4` for video). Note: when iPhone 15 Pro Max reports `available (paired)` in `devicectl`, some automated discovery scripts may still return `count: 0`; double-check `iph devices` directly.
- If the physical iPhone is offline (`unavailable` / `Devices Offline`), inform the user and verify on the booted iOS Simulator. Never build with a `My Mac` destination (`PeelPageWidgets.appex` does not support macOS).
- When verifying sibling Android UI on the connected physical device (e.g., Vivo V2162A), USB overwrite installation may pause on a system confirmation dialog—prompt the user to tap confirm on-device or re-trigger the install. Before running zero-mock Android instrumentation/E2E tests (`connectedDebugAndroidTest`), clear `commerceDatabase` ledger tables for idempotency.

## 2. Build for iOS Simulator (External Drive Safe)

Because this repo lives on an external drive (`T5`) and uses CocoaPods (`PenguinJournal.xcworkspace`), using `-project`/`-target` with `SYMROOT`/`OBJROOT` fails on Xcode 27.3 (`Read-only file system` on `-index-store-path`). Always build through the workspace and scheme with `-derivedDataPath` in `/tmp` and index store disabled:

```sh
xcodebuild \
  -workspace ios/PenguinJournal/PenguinJournal.xcworkspace \
  -scheme PenguinJournal \
  -destination 'id=<BOOTED_SIMULATOR_UDID>' \
  -configuration Debug \
  -derivedDataPath /tmp/peel-dd-verify \
  CODE_SIGNING_ALLOWED=NO \
  COMPILER_INDEX_STORE_ENABLE=NO \
  build
```

Built app path: `/tmp/peel-dd-verify/Build/Products/Debug-iphonesimulator/PenguinJournal.app`.

## 3. Install, Launch & Capture All States

1. Install and launch `com.peelpage.penguinjournal`:
   ```sh
   xcrun simctl terminate booted com.peelpage.penguinjournal 2>/dev/null || true
   xcrun simctl install booted /tmp/peel-dd-verify/Build/Products/Debug-iphonesimulator/PenguinJournal.app
   xcrun simctl launch booted com.peelpage.penguinjournal
   ```
   - To switch in-app language on Simulator reliably (direct plist writes are ignored by `cfprefsd`), run:
     `xcrun simctl spawn booted defaults write com.peelpage.penguinjournal peel.language -string '<zh|en|...>'`
   - To test first-launch onboarding, run `xcrun simctl uninstall booted com.peelpage.penguinjournal` before `install`, and wait ~3s after launch so the first screenshot does not capture a blank splash frame.
2. Create `/tmp/peelpage-verify` (`mkdir -p /tmp/peelpage-verify`) and capture every affected tab/state in both `light` and `dark` appearance (`xcrun simctl ui booted appearance light|dark`), waiting ~2s after launch before `xcrun simctl io booted screenshot /tmp/peelpage-verify/<state>.png`.
   - Avoid relying on `xcrun simctl openurl` on a fresh simulator if SpringBoard shows a confirmation dialog that dims the screen; if an alert is stuck, clear it with `xcrun simctl spawn booted launchctl kickstart -k system/com.apple.SpringBoard`.
3. Crop/zoom the modified UI region (saving crops inside `/tmp/peelpage-verify/`) and visually inspect **every captured state** with `read_file`. Check centering, border/corner clipping, spacing symmetry, and Light/Dark contrast. For layout, copy, or card changes, also spot-check compact width (`375pt`, e.g., iPhone 17e), `en`/`zh`/`de` locales, and `accessibility-extra-large` Dynamic Type.
4. If any temporary `#if DEBUG` navigation hook or demo launch argument (such as `-peelDemo YES`) was used to reach states, remove it, restore clean simulator state, rebuild cleanly, and reinstall the final binary on the device/simulator.

## 4. Clean Up Verification Artifacts (Mandatory)

1. Write all transient verification artifacts (screenshots, cropped regions, screen recordings, and debug exports) exclusively to `/tmp/peelpage-verify/`.
2. Do not save transient verification media into the project repository or `<appDataDir>/brain/<conversation-id>/` (including `scratch/`). Copy an image to `<appDataDir>/brain/<conversation-id>/` only when it is explicitly embedded in a user-facing Markdown report artifact.
3. Immediately after visual verification passes, remove all temporary verification media before finishing the task:
   ```sh
   rm -rf /tmp/peelpage-verify
   ```
