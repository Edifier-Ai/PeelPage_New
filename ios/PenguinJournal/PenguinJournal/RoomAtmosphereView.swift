import PenguinCore
import SwiftUI
import UIKit

// MARK: - SceneDecorSpriteStore (Removes Outer Die-Cut Sticker Rim for Painted Room Integration)

@MainActor
private enum SceneDecorSpriteStore {
    private static var cache: [String: UIImage] = [:]

    static func image(named name: String) -> UIImage? {
        if let hit = cache[name] {
            return hit
        }
        guard let raw = UIImage(named: name) else {
            return nil
        }
        guard name.hasPrefix("stk_"), let cg = raw.cgImage else {
            cache[name] = raw
            return raw
        }
        let cleaned = stripOuterStickerRim(from: cg, scale: raw.scale, orientation: raw.imageOrientation) ?? raw
        cache[name] = cleaned
        return cleaned
    }

    private static func stripOuterStickerRim(
        from cgImage: CGImage,
        scale: CGFloat,
        orientation: UIImage.Orientation
    ) -> UIImage? {
        let w = cgImage.width
        let h = cgImage.height
        guard w > 8, h > 8, w <= 1024, h <= 1024 else { return nil }

        let bytesPerRow = w * 4
        let totalBytes = bytesPerRow * h
        var pixels = [UInt8](repeating: 0, count: totalBytes)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        @inline(__always)
        func isRimPixel(at idx: Int) -> Bool {
            let o = idx * 4
            let a = Int(pixels[o + 3])
            if a < 36 { return true }
            let r = min(255, Int(pixels[o]) * 255 / max(1, a))
            let g = min(255, Int(pixels[o + 1]) * 255 / max(1, a))
            let b = min(255, Int(pixels[o + 2]) * 255 / max(1, a))
            let mn = min(r, min(g, b))
            let mx = max(r, max(g, b))
            return mn >= 152 && (mx - mn) <= 44
        }

        var visited = [UInt8](repeating: 0, count: w * h)
        var queue = [Int]()
        queue.reserveCapacity(w * 8)

        @inline(__always)
        func seed(_ x: Int, _ y: Int) {
            let idx = y * w + x
            if visited[idx] == 0 && isRimPixel(at: idx) {
                visited[idx] = 1
                queue.append(idx)
            }
        }

        for x in 0..<w {
            seed(x, 0)
            seed(x, h - 1)
        }
        for y in 0..<h {
            seed(0, y)
            seed(w - 1, y)
        }

        var head = 0
        while head < queue.count {
            let idx = queue[head]
            head += 1
            let o = idx * 4
            pixels[o] = 0
            pixels[o + 1] = 0
            pixels[o + 2] = 0
            pixels[o + 3] = 0

            let x = idx % w
            let y = idx / w
            if x > 0 { seed(x - 1, y) }
            if x + 1 < w { seed(x + 1, y) }
            if y > 0 { seed(x, y - 1) }
            if y + 1 < h { seed(x, y + 1) }
        }

        guard let outCG = ctx.makeImage() else { return nil }
        return UIImage(cgImage: outCG, scale: scale, orientation: orientation)
    }
}

// MARK: - RoomSceneView (Full-Bleed Layered Painted Cottage Interior)

struct CottageFloatingFeedback: Identifiable, Equatable {
    let id = UUID()
    let text: String
    var isGolden: Bool = false
    var isInteractiveFeedNudge: Bool = false
}

struct RoomSceneView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    let latestMoodStickerID: String?
    var recentMonthMoodIDs: [String] = []
    var overrideAnimState: PenguinAnimState? = nil
    var speechLine: String? = nil
    var floatingFeedback: CottageFloatingFeedback? = nil
    var visitingFriend: FriendSummary? = nil
    var hasUnreadMail: Bool = false
    var topContentInset: CGFloat = 0
    var previewRoomOverride: PenguinRoomLayout? = nil
    var isPreviewStage: Bool = false
    var isOccluded: Bool = false

    var onPet: () -> Void
    var onPetTick: (() -> Void)? = nil
    var onDrop: (() -> Void)? = nil
    var onLampTap: (() -> Void)? = nil
    var onOpenMoodJar: (() -> Void)? = nil
    var onOpenCompose: (() -> Void)? = nil
    var onOpenDoor: (() -> Void)? = nil
    var onOpenWorldMap: (() -> Void)? = nil
    var onOpenFeed: (() -> Void)? = nil
    var onVisitFriend: ((FriendSummary) -> Void)? = nil

    @State private var lampPulse = false
    @State private var lampBoost = false

    private var atmosphere: WorldAtmosphere {
        WorldAtmosphere.current(date: Date(), latestMoodStickerID: latestMoodStickerID)
    }

    private var layout: PenguinRoomLayout {
        previewRoomOverride ?? app.penguin.state.room
    }

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var animationsEnabled: Bool {
        !isOccluded && PeelMotion.allowsAmbientMotion(reduceMotion: reduceMotion, quietMode: quietMode)
    }

    private var activeAdventure: PenguinAdventureState? {
        guard !isPreviewStage, let adv = app.penguin.state.adventure, !adv.claimed else { return nil }
        return adv
    }

    private var resolvedPipBaseState: PenguinAnimState {
        if let overrideAnimState { return overrideAnimState }
        if isPreviewStage { return .idle }
        let mood = app.penguin.currentMood
        switch mood {
        case .hungry: return .hungryPlead
        case .sleepy: return .sleepyNod
        default: return .idle
        }
    }

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width
            let H = geo.size.height
            let usableTop = topContentInset
            let sceneH = max(isPreviewStage ? 164 : 280, H - usableTop)
            let floorTopY = usableTop + sceneH * 0.655
            let floorH = max(isPreviewStage ? 72 : 120, H - floorTopY + (isPreviewStage ? 16 : 26))

            // Responsive object sizing tuned to match concept_01_cottage.jpg across full-screen & miniature preview stage
            let unit = min(W, sceneH * (isPreviewStage ? 0.94 : 0.86))
            let windowW = unit * 0.385
            let windowH = windowW * (768.0 / 602.0)
            let doorW = unit * 0.272
            let doorH = doorW * (768.0 / 426.0)
            let shelfW = unit * 0.225
            let shelfH = shelfW * (293.0 / 512.0)
            let jarW = unit * 0.098
            let jarH = jarW * (512.0 / 333.0)
            let deskW = unit * 0.255
            let deskH = deskW * (640.0 / 621.0)
            let lampW = unit * 0.21
            let lampH = lampW * (640.0 / 382.0)
            let rugW = min(W * 0.72, unit * 0.71)
            let rugH = rugW * (368.0 / 768.0)
            let pipSize = isPreviewStage
                ? min(114, max(76, unit * 0.425))
                : min(172, max(136, unit * 0.415))

            ZStack(alignment: .topLeading) {
                // 1. Full-bleed painted cottage wall (Aurora Night / Cozy Cream Wood / Classic Wood)
                wallLayer(width: W, height: floorTopY + 18)

                // 2. Perspective floor (Glacier Crystal Tiles / Honey Oak Planks) with top baseboard molding
                floorLayer(width: W, height: floorH)
                    .position(x: W * 0.5, y: floorTopY + floorH * 0.5 - 6)

                // 3. Cottage window (Round Brass Porthole or Arched Wood Frame) framing live sky, aurora & snow
                windowAssembly(width: windowW, height: windowH)
                    .position(x: W * 0.265, y: usableTop + sceneH * 0.41)

                // 4. Right-wall arched wooden cottage door & brass mailbox (tappable)
                doorAssembly(width: doorW, height: doorH)
                    .position(x: W * 0.915, y: usableTop + sceneH * 0.525)

                // 5. Right-wall wooden shelf + Mood Jar or Display Shelf keepsakes (tappable)
                shelfAndJarAssembly(shelfW: shelfW, shelfH: shelfH, jarW: jarW, jarH: jarH)
                    .position(x: W * 0.665, y: usableTop + sceneH * 0.435)

                // 6. Slanted oak or birch writing desk with open journal (tappable -> Compose)
                deskAssembly(width: deskW, height: deskH)
                    .position(x: W * 0.665, y: usableTop + sceneH * 0.61)

                // 7. Equipped potted frost fern tucked cleanly in back-left floor nook
                if let plantItem = equippedItem(for: .plant) {
                    ZStack(alignment: .bottom) {
                        Ellipse()
                            .fill(Palette.shadow.opacity(0.20))
                            .frame(width: unit * 0.145, height: unit * 0.042)
                            .offset(y: -unit * 0.008)
                        if let plantImg = SceneDecorSpriteStore.image(named: plantItem.assetKey) {
                            Image(uiImage: plantImg)
                                .resizable()
                                .scaledToFit()
                                .colorMultiply(colorScheme == .dark ? Color(red: 0.80, green: 0.76, blue: 0.74) : .white)
                                .frame(width: unit * 0.195, height: unit * 0.195)
                                .shadow(color: Palette.shadow.opacity(0.16), radius: 4, y: 2)
                        } else {
                            StickerArtwork(
                                name: plantItem.assetKey,
                                label: plantItem.title(language: app.languageCode),
                                tint: Palette.sageSoft
                            )
                            .frame(width: unit * 0.195, height: unit * 0.195)
                            .shadow(color: Palette.shadow.opacity(0.16), radius: 4, y: 2)
                        }
                    }
                    .position(x: W * 0.352, y: floorTopY + sceneH * 0.018)
                    .allowsHitTesting(false)
                }

                // 7b. Equipped Gacha keepsake perched beside the writing desk / wall nook
                if let keepsakeItem = resolvedKeepsakeItem {
                    keepsakeLayer(item: keepsakeItem, unit: unit)
                        .position(x: W * 0.785, y: floorTopY + sceneH * 0.032)
                        .allowsHitTesting(false)
                }

                // 8. Woven Cream Rug or Knitted Sage Rug centered on the floor
                rugLayer(width: rugW, height: rugH)
                    .position(x: W * 0.50, y: usableTop + sceneH * 0.835)

                // 9. Warm Table Lamp or Mushroom Lamp on 3-legged stool with pulsing glow
                mushroomLampAssembly(width: lampW, height: lampH)
                    .position(x: W * 0.125, y: usableTop + sceneH * 0.675)

                // 10. Optional visiting friend penguin standing cleanly on the front-right rug (clear of desk leg & doorframe)
                if let friend = visitingFriend, !isPreviewStage {
                    visitingFriendView(friend: friend, size: min(82, unit * 0.205))
                        .position(x: W * 0.765, y: usableTop + sceneH * 0.815)
                }

                // 11. Living skeletal Pip standing on the rug
                let tierWanderScale: CGFloat = {
                    switch app.penguin.currentFullnessTier {
                    case .hungry: return 0
                    case .peckish: return 0.55
                    case .cozy: return 1.0
                    case .energized: return 1.18
                    }
                }()
                let baseWander: CGFloat = (visitingFriend != nil && !isPreviewStage)
                    ? min(34, W * 0.085)
                    : min(isPreviewStage ? 26 : 56, W * 0.14)
                let maxWander = baseWander * tierWanderScale
                pipCenterpiece(size: pipSize, wanderRange: maxWander)
                    .position(x: W * 0.50, y: usableTop + sceneH * 0.695)

                // 11b. Floating "+XP" / "+Fullness" pill toast right above Pip
                if let feedback = floatingFeedback, !isPreviewStage {
                    cottageFloatingFeedbackPill(feedback)
                        .id(feedback.id)
                        .position(x: W * 0.50, y: max(usableTop + 44, usableTop + sceneH * 0.695 - pipSize * 0.58))
                        .transition(.scale(scale: 0.88).combined(with: .opacity))
                        .zIndex(5)
                }

                // 12. Nocturnal cabin ambient light pools & soft edge vignette in Dark Mode
                if colorScheme == .dark && layout.wallpaper != "decor_wallpaper_aurora" {
                    nocturnalCabinLightOverlay(width: W, height: H, usableTop: usableTop, sceneH: sceneH)
                }

                // 13. Warm contextual storybook speech bubble centered above Pip & pointing directly toward Pip on the rug
                if let line = speechLine, !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    CottagePipSpeechBubble(text: line, tailHorizontalFraction: 0.52)
                        .frame(maxWidth: min(isPreviewStage ? 176 : 236, W * 0.64))
                        .scaleEffect(isPreviewStage ? 0.88 : 1.0, anchor: .bottom)
                        .position(x: W * 0.49, y: usableTop + sceneH * (isPreviewStage ? 0.255 : 0.285))
                        .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .frame(width: W, height: H, alignment: .topLeading)
            .clipped()
        }
        .onAppear {
            startLampPulseIfNeeded()
        }
        .onChange(of: animationsEnabled) { _, enabled in
            if enabled {
                startLampPulseIfNeeded()
            } else {
                lampPulse = false
            }
        }
    }

    // MARK: - Wall & Floor Layers

    private var resolvedWallAssetName: String {
        switch layout.wallpaper {
        case "decor_wallpaper_aurora":
            return "scene_wall_aurora"
        case "decor_wallpaper_cozy_wood":
            return "scene_wall_cozy_wood"
        case "decor_wallpaper_sage":
            return "scene_wall_sage"
        default:
            return "scene_wall_wood"
        }
    }

    private func wallLayer(width: CGFloat, height: CGFloat) -> some View {
        let isAuroraWall = layout.wallpaper == "decor_wallpaper_aurora"
        let isNocturnalWood = !isAuroraWall && colorScheme == .dark
        let resolvedImg = UIImage(named: resolvedWallAssetName) ?? UIImage(named: "scene_wall_wood")

        return ZStack {
            if let wallImg = resolvedImg {
                Image(uiImage: wallImg)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height, alignment: .bottom)
                    .clipped()
            } else {
                (isAuroraWall ? Palette.ink : Palette.paperCream)
                    .frame(width: width, height: height)
            }

            if isNocturnalWood {
                // Warm nocturnal cabin dimming: preserve wood grain via warm indigo/umber multiply + top contrast veil
                Color(red: 0.34, green: 0.28, blue: 0.39)
                    .blendMode(.multiply)
                    .frame(width: width, height: height)

                LinearGradient(
                    colors: [
                        Color(red: 0.08, green: 0.07, blue: 0.13).opacity(0.66),
                        Color(red: 0.11, green: 0.09, blue: 0.15).opacity(0.50),
                        Color(red: 0.13, green: 0.10, blue: 0.14).opacity(0.44)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(width: width, height: height)
            } else {
                // Subtle time-of-day wall light warmth so evening/night makes the lamp glow pop
                wallTimeTint
                    .opacity(isAuroraWall ? 0.35 : 1.0)
                    .frame(width: width, height: height)
            }
        }
        .allowsHitTesting(false)
    }

    private func nocturnalCabinLightOverlay(width: CGFloat, height: CGFloat, usableTop: CGFloat, sceneH: CGFloat) -> some View {
        let winCenter = UnitPoint(
            x: 0.265,
            y: min(0.85, max(0.15, (usableTop + sceneH * 0.41) / max(1, height)))
        )
        let lampCenter = UnitPoint(
            x: 0.14,
            y: min(0.92, max(0.25, (usableTop + sceneH * 0.64) / max(1, height)))
        )

        return ZStack {
            // Soft aurora/moonlight glow spilling from the arched cottage window
            RadialGradient(
                colors: [
                    Palette.polar.opacity(0.20),
                    Palette.lavender.opacity(0.10),
                    Color.clear
                ],
                center: winCenter,
                startRadius: 12,
                endRadius: width * 0.44
            )
            .blendMode(.screen)

            // Warm honey pool cast by the mushroom lamp across lower-left cabin & rug
            RadialGradient(
                colors: [
                    Palette.cottageGlow.opacity(0.28),
                    Palette.fish.opacity(0.12),
                    Color.clear
                ],
                center: lampCenter,
                startRadius: 8,
                endRadius: width * 0.48
            )
            .blendMode(.screen)

            // Cozy outer cabin vignette framing Pip on the center rug
            RadialGradient(
                colors: [
                    Color.clear,
                    Color(red: 0.06, green: 0.05, blue: 0.09).opacity(0.32)
                ],
                center: UnitPoint(x: 0.46, y: 0.62),
                startRadius: width * 0.32,
                endRadius: max(width, height) * 0.78
            )
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }

    private var wallTimeTint: some View {
        Group {
            switch atmosphere.phase {
            case .dawn:
                LinearGradient(
                    colors: [Palette.lavenderSoft.opacity(0.14), Palette.cottageGlow.opacity(0.08)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .morning, .afternoon:
                LinearGradient(
                    colors: [Palette.cottageGlow.opacity(0.06), Color.clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            case .evening:
                LinearGradient(
                    colors: [Palette.lavender.opacity(0.12), Palette.cottageGlow.opacity(0.10)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .night:
                LinearGradient(
                    colors: [Palette.ink.opacity(0.11), Palette.lavender.opacity(0.08), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }

    private var resolvedFloorAssetName: String {
        switch layout.floor {
        case "decor_floor_ice":
            return "scene_floor_ice"
        case "decor_floor_terracotta":
            return "scene_floor_terracotta"
        default:
            return "scene_floor_oak"
        }
    }

    private func floorLayer(width: CGFloat, height: CGFloat) -> some View {
        let resolvedImg = UIImage(named: resolvedFloorAssetName) ?? UIImage(named: "scene_floor_oak")

        return ZStack {
            if let floorImg = resolvedImg {
                Image(uiImage: floorImg)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height, alignment: .top)
                    .clipped()
            } else {
                Palette.woodWarm
                    .frame(width: width, height: height)
            }

            if colorScheme == .dark {
                Color(red: 0.38, green: 0.30, blue: 0.27)
                    .blendMode(.multiply)
                    .frame(width: width, height: height)

                LinearGradient(
                    colors: [
                        Color(red: 0.11, green: 0.09, blue: 0.12).opacity(0.42),
                        Color(red: 0.08, green: 0.07, blue: 0.09).opacity(0.62)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(width: width, height: height)

                RadialGradient(
                    colors: [
                        Palette.cottageGlow.opacity(0.22),
                        Palette.fish.opacity(0.08),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.24, y: 0.28),
                    startRadius: 8,
                    endRadius: width * 0.55
                )
                .blendMode(.screen)
                .frame(width: width, height: height)
            } else if layout.floor == "decor_floor_oak" {
                LinearGradient(
                    colors: [
                        Palette.cottageGlow.opacity(0.16),
                        Palette.fish.opacity(0.06),
                        Color.clear
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(width: width, height: height)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Cottage Window (Brass Expedition Porthole or Arched Wood Frame)

    private func windowAssembly(width: CGFloat, height: CGFloat) -> some View {
        let isPorthole = layout.window == "decor_window_porthole"
        let portholeSide = min(width * 1.08, height * 0.88)

        return ZStack {
            if isPorthole {
                // Circular live sky, aurora ribbons & drifting polar snow framed cleanly inside the brass porthole
                CottageWindowSkyView(
                    atmosphere: atmosphere,
                    animated: animationsEnabled,
                    showExtraAurora: layout.wallpaper == "decor_wallpaper_aurora"
                )
                .frame(width: portholeSide * 0.61, height: portholeSide * 0.61)
                .clipShape(Circle())

                if let portholeImg = UIImage(named: "scene_window_porthole") ?? SceneDecorSpriteStore.image(named: "stk_decor_window_porthole") {
                    Image(uiImage: portholeImg)
                        .resizable()
                        .scaledToFit()
                        .colorMultiply(colorScheme == .dark ? Color(red: 0.80, green: 0.74, blue: 0.72) : .white)
                        .frame(width: portholeSide, height: portholeSide)
                }
            } else {
                // Animated sky + aurora + twinkling stars + drifting snow visible through arched window panes
                CottageWindowSkyView(
                    atmosphere: atmosphere,
                    animated: animationsEnabled,
                    showExtraAurora: layout.wallpaper == "decor_wallpaper_aurora"
                )
                .frame(width: width, height: height)
                .clipShape(CottageArchWindowPaneShape())

                //Animated stained-glass top arch overlay when Stained Glass Window is equipped
                if layout.window == "decor_window_stained" {
                    CottageStainedGlassArchOverlay()
                        .frame(width: width, height: height)
                        .clipShape(CottageArchWindowPaneShape())
                        .allowsHitTesting(false)
                }

                // Painted wooden arched window frame on top of the sky
                if let winImg = UIImage(named: "scene_window_arch") {
                    Image(uiImage: winImg)
                        .resizable()
                        .scaledToFit()
                        .colorMultiply(colorScheme == .dark ? Color(red: 0.78, green: 0.72, blue: 0.70) : .white)
                        .frame(width: width, height: height)
                }

                // Sparkling hanging prism crystal when Arched Sky Window decor item is equipped
                if layout.window == "decor_window_arch", let crystalImg = UIImage(named: "stk_decor_window_crystal") {
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [Palette.cottageGlow.opacity(0.65), Color.clear],
                                    center: .center,
                                    startRadius: 1,
                                    endRadius: width * 0.16
                                )
                            )
                            .frame(width: width * 0.32, height: width * 0.32)
                        Image(uiImage: crystalImg)
                            .resizable()
                            .scaledToFit()
                            .frame(width: width * 0.24, height: width * 0.24)
                    }
                    .offset(x: -width * 0.14, y: -height * 0.16)
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(width: width, height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.text("cottage.a11y.window"))
        .accessibilityValue(
            "\(app.text("world.cottage.phase." + atmosphere.phase.rawValue)), \(app.text("world.cottage.weather." + atmosphere.weather.rawValue))"
        )
    }

    // MARK: - Warm Table Lamp or Mushroom Lamp with Pulsing Glow

    private func mushroomLampAssembly(width: CGFloat, height: CGFloat) -> some View {
        let isWarmPhase = atmosphere.phase == .evening || atmosphere.phase == .night || atmosphere.phase == .dawn
        let customLampItem = equippedItem(for: .lamp)
        let hasExtraLamp = customLampItem != nil
        let isAuroraWall = layout.wallpaper == "decor_wallpaper_aurora"
        let isNocturnal = colorScheme == .dark
        let baseOpacity = (isWarmPhase || isAuroraWall || isNocturnal ? 0.98 : 0.72) + (hasExtraLamp ? 0.12 : 0) + (lampBoost ? 0.14 : 0)
        let haloScale: CGFloat = (lampPulse ? 1.12 : 0.95) * (lampBoost ? 1.12 : 1.0) * (hasExtraLamp ? 1.08 : 1.0) * (isNocturnal ? 1.08 : 1.0)

        return Button {
            PeelHaptics.soft(intensity: 0.6, quietMode: quietMode)
            PeelMotion.run(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode) {
                lampBoost.toggle()
            }
            if !isPreviewStage {
                onLampTap?()
            }
        } label: {
            ZStack {
                // Soft warm radial cottage glow halo behind lamp shade
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Palette.cottageGlow.opacity(min(1.0, baseOpacity)),
                                Palette.fish.opacity(min(0.54, baseOpacity * 0.40)),
                                Palette.butterSoft.opacity(min(0.58, baseOpacity * 0.36)),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: width * 0.05,
                            endRadius: width * 1.32
                        )
                    )
                    .frame(width: width * 2.65, height: width * 2.65)
                    .scaleEffect(haloScale)
                    .offset(y: -height * 0.22)
                    .allowsHitTesting(false)

                if let lampItem = customLampItem, let warmLampImg = SceneDecorSpriteStore.image(named: lampItem.assetKey) {
                    // Keep the 3-legged wooden stool base from scene_lamp_mushroom and perch the painted Warm Table Lamp on top
                    if let stoolBase = UIImage(named: "scene_lamp_mushroom") {
                        Image(uiImage: stoolBase)
                            .resizable()
                            .scaledToFit()
                            .frame(width: width, height: height)
                            .mask(
                                VStack(spacing: 0) {
                                    Color.clear.frame(height: height * 0.56)
                                    LinearGradient(
                                        colors: [Color.clear, Palette.ink],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                    .frame(height: height * 0.04)
                                    Palette.ink
                                }
                            )
                            .shadow(color: Palette.shadow.opacity(0.16), radius: 5, y: 3)
                    }

                    Image(uiImage: warmLampImg)
                        .resizable()
                        .scaledToFit()
                        .frame(width: width * 1.12, height: width * 1.12)
                        .offset(y: -height * 0.12)
                        .shadow(color: Palette.shadow.opacity(0.16), radius: 4, y: 2)
                } else if let lampImg = UIImage(named: "scene_lamp_mushroom") {
                    Image(uiImage: lampImg)
                        .resizable()
                        .scaledToFit()
                        .frame(width: width, height: height)
                        .shadow(color: Palette.shadow.opacity(0.16), radius: 5, y: 3)
                }
            }
            .frame(width: max(44, width), height: max(44, height))
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(app.text("cottage.a11y.lamp"))
    }

    // MARK: - Wall Shelf & Tappable Miniature Mood Jar / Display Shelf

    private func shelfAndJarAssembly(shelfW: CGFloat, shelfH: CGFloat, jarW: CGFloat, jarH: CGFloat) -> some View {
        let customShelfItem = equippedItem(for: .shelf)

        return ZStack(alignment: .bottom) {
            if let shelfItem = customShelfItem, let customShelfImg = SceneDecorSpriteStore.image(named: shelfItem.assetKey) {
                Button {
                    guard !isPreviewStage else { return }
                    PeelHaptics.soft(intensity: 0.65, quietMode: quietMode)
                    onOpenMoodJar?()
                } label: {
                    ZStack(alignment: .bottom) {
                        Image(uiImage: customShelfImg)
                            .resizable()
                            .scaledToFit()
                            .scaleEffect(x: -1, y: 1)
                            .colorMultiply(colorScheme == .dark ? Color(red: 0.80, green: 0.74, blue: 0.72) : .white)
                            .frame(width: shelfW * 1.24, height: shelfW * 1.24)
                            .shadow(color: Palette.shadow.opacity(0.15), radius: 4, y: 2)

                        if let charmImg = SceneDecorSpriteStore.image(named: "stk_decor_slot_aurora_charm") {
                            Image(uiImage: charmImg)
                                .resizable()
                                .scaledToFit()
                                .frame(width: jarW * 0.58, height: jarW * 0.58)
                                .offset(x: shelfW * 0.34, y: jarH * 0.14)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StickerPressStyle())
                .disabled(isPreviewStage)
                .flightAnchor(.moodJar)
                .offset(y: -shelfH * 0.04)
                .accessibilityLabel(app.text("cottage.a11y.moodJar"))
            } else {
                // Default wooden bracket shelf flipped horizontally to match right-wall perspective
                if let shelfImg = UIImage(named: "scene_wall_shelf") {
                    Image(uiImage: shelfImg)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(x: -1, y: 1)
                        .colorMultiply(colorScheme == .dark ? Color(red: 0.78, green: 0.72, blue: 0.70) : .white)
                        .frame(width: shelfW, height: shelfH)
                        .shadow(color: Palette.shadow.opacity(0.12), radius: 4, y: 2)
                }

                // Tappable miniature glass Mood Jar holding tiny recorded mood stickers
                Button {
                    guard !isPreviewStage else { return }
                    PeelHaptics.soft(intensity: 0.65, quietMode: quietMode)
                    onOpenMoodJar?()
                } label: {
                    MiniShelfMoodJar(moodIDs: recentMonthMoodIDs, width: jarW, height: jarH)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(StickerPressStyle())
                .disabled(isPreviewStage)
                .flightAnchor(.moodJar)
                .offset(x: -shelfW * 0.06, y: -shelfH * 0.45)
                .accessibilityLabel(app.text("cottage.a11y.moodJar"))
            }
        }
        .frame(width: max(shelfW, 44), height: shelfH + jarH * 0.72, alignment: .bottom)
    }

    // MARK: - Slanted Writing Desk (Birch Desk w/ Quill or Classic Oak Desk -> Tappable Compose)

    private func deskAssembly(width: CGFloat, height: CGFloat) -> some View {
        let customDeskItem = equippedItem(for: .desk)

        return Button {
            guard !isPreviewStage else { return }
            PeelHaptics.soft(intensity: 0.7, quietMode: quietMode)
            onOpenCompose?()
        } label: {
            ZStack {
                if let deskItem = customDeskItem, let birchImg = SceneDecorSpriteStore.image(named: deskItem.assetKey) {
                    Image(uiImage: birchImg)
                        .resizable()
                        .scaledToFit()
                        .colorMultiply(colorScheme == .dark ? Color(red: 0.80, green: 0.74, blue: 0.72) : .white)
                        .frame(width: width * 1.04, height: height * 1.04)
                        .offset(y: height * 0.04)
                        .shadow(color: Palette.shadow.opacity(0.16), radius: 5, y: 3)
                } else if let deskImg = UIImage(named: "scene_desk_journal") {
                    Image(uiImage: deskImg)
                        .resizable()
                        .scaledToFit()
                        .colorMultiply(colorScheme == .dark ? Color(red: 0.80, green: 0.74, blue: 0.72) : .white)
                        .frame(width: width, height: height)
                        .shadow(color: Palette.shadow.opacity(0.16), radius: 5, y: 3)
                }
            }
            .frame(width: max(44, width), height: max(44, height))
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .disabled(isPreviewStage)
        .accessibilityLabel(app.text("cottage.a11y.desk"))
    }

    // MARK: - Cottage Door & Mailbox (Tappable -> Mailbox & Friends)

    private func doorAssembly(width: CGFloat, height: CGFloat) -> some View {
        Button {
            guard !isPreviewStage else { return }
            PeelHaptics.soft(intensity: 0.7, quietMode: quietMode)
            onOpenDoor?()
        } label: {
            ZStack {
                if let doorImg = UIImage(named: "scene_door_mailbox") {
                    Image(uiImage: doorImg)
                        .resizable()
                        .scaledToFit()
                        .colorMultiply(colorScheme == .dark ? Color(red: 0.78, green: 0.72, blue: 0.70) : .white)
                        .frame(width: width, height: height)
                        .shadow(color: Palette.shadow.opacity(0.12), radius: 4, x: -2, y: 2)
                }

                if hasUnreadMail && !isPreviewStage {
                    Circle()
                        .fill(Palette.coral)
                        .overlay(Circle().strokeBorder(Palette.paperCream, lineWidth: 1.8))
                        .frame(width: 11, height: 11)
                        .offset(x: width * 0.05, y: height * 0.05)
                        .shadow(color: Palette.shadow.opacity(0.2), radius: 2, y: 1)
                }
            }
            .frame(width: max(44, width), height: max(44, height))
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .disabled(isPreviewStage)
        .accessibilityLabel(app.text("cottage.a11y.door"))
    }

    // MARK: - Woven Cream Rug or Knitted Sage Rug

    private func rugLayer(width: CGFloat, height: CGFloat) -> some View {
        let customRugItem = equippedItem(for: .rug)

        return ZStack {
            if let rugItem = customRugItem, let creamRugImg = SceneDecorSpriteStore.image(named: rugItem.assetKey) {
                Image(uiImage: creamRugImg)
                    .resizable()
                    .scaledToFit()
                    .colorMultiply(colorScheme == .dark ? Color(red: 0.82, green: 0.78, blue: 0.76) : .white)
                    .frame(width: width * 1.06, height: width * 1.06)
                    .frame(width: width, height: height)
                    .shadow(color: Palette.shadow.opacity(0.15), radius: 6, y: 3)
            } else if let rugImg = UIImage(named: "scene_rug_sage") {
                Image(uiImage: rugImg)
                    .resizable()
                    .scaledToFit()
                    .colorMultiply(colorScheme == .dark ? Color(red: 0.82, green: 0.80, blue: 0.80) : .white)
                    .frame(width: width, height: height)
                    .shadow(color: Palette.shadow.opacity(0.14), radius: 6, y: 3)
            } else {
                Ellipse()
                    .fill(Palette.sageSoft)
                    .frame(width: width, height: height)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Visiting Friend Penguin Near Door

    private func visitingFriendView(friend: FriendSummary, size: CGFloat) -> some View {
        let level = PenguinLeveling.level(forXP: friend.penguin.affectionXP)
        let stage = PenguinLeveling.stage(forLevel: level)
        return Button {
            PeelHaptics.soft(intensity: 0.6, quietMode: quietMode)
            onVisitFriend?(friend)
        } label: {
            VStack(spacing: 2) {
                PenguinRigView(
                    state: .waving,
                    outfitSlots: friend.penguin.outfit,
                    stage: stage,
                    size: size,
                    isInteractive: false,
                    animated: true,
                    facingLeft: true,
                    showGroundShadow: true
                )
                Text(friend.penguin.name)
                    .font(PeelTypography.body(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Palette.paperCream.opacity(0.92), in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 0.8))
            }
            .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel("\(friend.penguin.name), \(app.text("cottage.visitingBadge"))")
    }

    // MARK: - Living Skeletal Pip on the Rug

    @ViewBuilder
    private func pipCenterpiece(size: CGFloat, wanderRange: CGFloat) -> some View {
        if let adventure = activeAdventure {
            let ready = AdventureEngine.isReadyToClaim(adventure: adventure)
            Button {
                PeelHaptics.soft(intensity: 0.65, quietMode: quietMode)
                onOpenWorldMap?()
            } label: {
                VStack(spacing: 6) {
                    PenguinRigView(
                        state: ready ? .happyBounce : .walking,
                        outfitSlots: app.penguin.state.outfit,
                        stage: app.penguin.levelProgress.stage,
                        size: size * 0.86,
                        isInteractive: false,
                        animated: animationsEnabled,
                        showGroundShadow: true
                    )
                    .opacity(ready ? 1.0 : 0.82)

                    Text(app.text(ready ? "world.map.ready" : "world.map.activeTitle"))
                        .font(PeelTypography.body(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Palette.paperCream.opacity(0.94), in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.7), lineWidth: 0.9))
                }
            }
            .buttonStyle(StickerPressStyle())
            .flightAnchor(.penguinMouth)
        } else {
            InteractivePenguinView(
                penguinState: app.penguin.state,
                baseState: resolvedPipBaseState,
                size: size,
                allowDrag: !isPreviewStage && animationsEnabled,
                allowWander: !isPreviewStage && overrideAnimState == nil && animationsEnabled,
                wanderRange: wanderRange,
                speechBubble: nil,
                showGroundShadow: true,
                onTap: onPet,
                onPetTick: isPreviewStage ? nil : onPetTick,
                onDrop: isPreviewStage ? nil : onDrop
            )
            .overlay {
                if !isPreviewStage {
                    Color.clear
                        .frame(width: 22, height: 22)
                        .offset(y: -size * 0.14)
                        .flightAnchor(.penguinMouth)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    @ViewBuilder
    private func cottageFloatingFeedbackPill(_ feedback: CottageFloatingFeedback) -> some View {
        let pillContent = HStack(spacing: 5) {
            Text(feedback.text)
                .font(PeelTypography.body(size: 12.5, weight: .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if feedback.isInteractiveFeedNudge {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Palette.coral)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            (feedback.isGolden ? Palette.butterSoft : Palette.paperCream).opacity(0.96),
            in: Capsule()
        )
        .overlay(
            Capsule().strokeBorder(
                feedback.isGolden ? Palette.fish.opacity(0.75) : Palette.lavender.opacity(0.75),
                lineWidth: 1.1
            )
        )
        .shadow(color: Palette.shadow.opacity(0.18), radius: 5, y: 2)

        if feedback.isInteractiveFeedNudge, let onOpenFeed {
            Button {
                PeelHaptics.soft(quietMode: quietMode)
                onOpenFeed()
            } label: {
                pillContent
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StickerPressStyle())
        } else {
            pillContent
                .allowsHitTesting(false)
        }
    }

    // MARK: - Helpers

    private var resolvedKeepsakeItem: ShopItem? {
        if let explicitID = layout.slots["keepsake"], !explicitID.isEmpty {
            return app.commerce.items.first(where: { $0.id == explicitID })
        }
        return nil
    }

    @ViewBuilder
    private func keepsakeLayer(item: ShopItem, unit: CGFloat) -> some View {
        let side = unit * 0.165
        ZStack(alignment: .bottom) {
            Ellipse()
                .fill(Palette.shadow.opacity(0.18))
                .frame(width: side * 0.72, height: side * 0.22)
                .offset(y: -side * 0.02)

            if let sprite = SceneDecorSpriteStore.image(named: item.assetKey) {
                Image(uiImage: sprite)
                    .resizable()
                    .scaledToFit()
                    .colorMultiply(colorScheme == .dark ? Color(red: 0.84, green: 0.80, blue: 0.78) : .white)
                    .frame(width: side, height: side)
                    .shadow(color: Palette.shadow.opacity(0.16), radius: 3.5, y: 2)
            } else {
                StickerArtwork(
                    name: item.assetKey,
                    label: item.title(language: app.languageCode),
                    tint: Palette.glacierSoft
                )
                .frame(width: side, height: side)
                .shadow(color: Palette.shadow.opacity(0.16), radius: 3.5, y: 2)
            }
        }
    }

    private func equippedItem(for slot: RoomSlot) -> ShopItem? {
        guard let itemID = RoomLayoutHelper.equippedItemID(for: slot, in: layout) else { return nil }
        return app.commerce.items.first(where: { $0.id == itemID })
    }

    private func startLampPulseIfNeeded() {
        guard animationsEnabled else {
            lampPulse = false
            return
        }
        lampPulse = false
        withAnimation(.easeInOut(duration: 3.1).repeatForever(autoreverses: true)) {
            lampPulse = true
        }
    }
}

// MARK: - Mini Shelf Mood Jar (Transparent Glass + Real Tiny Mood Stickers)

private struct MiniShelfMoodJar: View {
    let moodIDs: [String]
    let width: CGFloat
    let height: CGFloat

    private var displayedMoods: [String] {
        Array(moodIDs.prefix(5))
    }

    var body: some View {
        let slots: [(x: CGFloat, y: CGFloat, rot: Double)] = [
            (-0.18, 0.26, -12),
            (0.15, 0.28, 10),
            (0.0, 0.14, -5),
            (-0.14, 0.04, 14),
            (0.16, 0.05, -10)
        ]

        ZStack {
            // Subtle warm glass backing so stickers read crisply against wood wall
            RoundedRectangle(cornerRadius: width * 0.26, style: .continuous)
                .fill(Palette.paperCream.opacity(0.45))
                .frame(width: width * 0.72, height: height * 0.62)
                .offset(y: height * 0.12)

            // Tiny recorded mood stickers nested inside the jar body
            ForEach(Array(displayedMoods.enumerated()), id: \.offset) { index, stickerID in
                let slot = slots[index % slots.count]
                StickerArtwork(
                    name: stickerID,
                    label: "",
                    tint: Color(MoodCatalog.colorName(for: stickerID))
                )
                .frame(width: width * 0.34, height: width * 0.34)
                .rotationEffect(.degrees(slot.rot))
                .offset(x: width * slot.x, y: height * slot.y)
            }

            // Glass Mason jar illustration & twine bow layered on top
            if let jarImg = UIImage(named: "obj_mood_jar") {
                Image(uiImage: jarImg)
                    .resizable()
                    .scaledToFit()
                    .frame(width: width, height: height)
            }
        }
        .frame(width: width, height: height)
        .shadow(color: Palette.shadow.opacity(0.14), radius: 3, y: 1.5)
    }
}

// MARK: - Arched Window Inner Glass Silhouette (Matches scene_window_arch.png 1:1)

struct CottageArchWindowPaneShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        // Bottom-left inside windowsill
        p.move(to: CGPoint(x: w * 0.115, y: h * 0.845))
        // Left vertical jamb up to springline
        p.addLine(to: CGPoint(x: w * 0.115, y: h * 0.39))
        // Left arch curve up to apex
        p.addCurve(
            to: CGPoint(x: w * 0.465, y: h * 0.07),
            control1: CGPoint(x: w * 0.115, y: h * 0.18),
            control2: CGPoint(x: w * 0.27, y: h * 0.07)
        )
        // Right arch curve down to right jamb
        p.addCurve(
            to: CGPoint(x: w * 0.815, y: h * 0.35),
            control1: CGPoint(x: w * 0.67, y: h * 0.07),
            control2: CGPoint(x: w * 0.815, y: h * 0.165)
        )
        // Right vertical jamb down to angled sill
        p.addLine(to: CGPoint(x: w * 0.815, y: h * 0.73))
        // Sloped perspective bottom sill back to left jamb
        p.closeSubpath()
        return p
    }
}

private struct CottageStainedGlassArchOverlay: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let archBottom = h * 0.38
            let cx = w * 0.465
            let cy = h * 0.24
            let leadColor = Color(red: 0.28, green: 0.21, blue: 0.17).opacity(0.76)

            let panels: [(Color, CGPoint, CGPoint, CGPoint)] = [
                (Palette.polar.opacity(0.54), CGPoint(x: cx, y: cy), CGPoint(x: w * 0.10, y: archBottom), CGPoint(x: w * 0.16, y: h * 0.16)),
                (Palette.cottageGlow.opacity(0.56), CGPoint(x: cx, y: cy), CGPoint(x: w * 0.16, y: h * 0.16), CGPoint(x: w * 0.45, y: h * 0.05)),
                (Palette.lavender.opacity(0.54), CGPoint(x: cx, y: cy), CGPoint(x: w * 0.45, y: h * 0.05), CGPoint(x: w * 0.68, y: h * 0.14)),
                (Palette.coral.opacity(0.50), CGPoint(x: cx, y: cy), CGPoint(x: w * 0.68, y: h * 0.14), CGPoint(x: w * 0.83, y: archBottom))
            ]

            for (tint, p0, p1, p2) in panels {
                var tri = Path()
                tri.move(to: p0)
                tri.addLine(to: p1)
                tri.addLine(to: p2)
                tri.closeSubpath()
                context.fill(tri, with: .color(tint))
                context.stroke(tri, with: .color(leadColor), lineWidth: 1.3)
            }

            let lowerPanes: [(Color, CGRect)] = [
                (Palette.lavender.opacity(0.28), CGRect(x: w * 0.11, y: archBottom, width: w * 0.18, height: h * 0.22)),
                (Palette.cottageGlow.opacity(0.24), CGRect(x: w * 0.29, y: archBottom, width: w * 0.18, height: h * 0.22)),
                (Palette.sage.opacity(0.26), CGRect(x: w * 0.11, y: archBottom + h * 0.22, width: w * 0.18, height: h * 0.24)),
                (Palette.polar.opacity(0.26), CGRect(x: w * 0.47, y: archBottom + h * 0.18, width: w * 0.34, height: h * 0.24)),
                (Palette.coral.opacity(0.24), CGRect(x: w * 0.63, y: archBottom, width: w * 0.20, height: h * 0.20))
            ]
            for (tint, rect) in lowerPanes {
                let p = Path(rect)
                context.fill(p, with: .color(tint))
                context.stroke(p, with: .color(leadColor.opacity(0.55)), lineWidth: 1.0)
            }

            var bar = Path()
            bar.move(to: CGPoint(x: w * 0.10, y: archBottom))
            bar.addQuadCurve(to: CGPoint(x: w * 0.83, y: archBottom - h * 0.03), control: CGPoint(x: cx, y: archBottom - h * 0.04))
            context.stroke(bar, with: .color(leadColor), lineWidth: 1.6)

            let moonRect = CGRect(x: cx - w * 0.085, y: cy - w * 0.085, width: w * 0.17, height: w * 0.17)
            context.fill(Path(ellipseIn: moonRect), with: .color(Palette.cottageGlow.opacity(0.88)))
            context.stroke(Path(ellipseIn: moonRect), with: .color(leadColor), lineWidth: 1.4)
        }
    }
}

// MARK: - Live Animated 4-Phase Sky, Aurora Ribbons & Drifting Snow

struct CottageWindowSkyView: View {
    @Environment(\.colorScheme) private var colorScheme
    let atmosphere: WorldAtmosphere
    let animated: Bool
    var showExtraAurora: Bool = false

    private var showsAurora: Bool {
        showExtraAurora
            || colorScheme == .dark
            || atmosphere.weather == .aurora
            || atmosphere.phase == .night
            || atmosphere.phase == .evening
    }

    private var showsStars: Bool {
        colorScheme == .dark
            || atmosphere.phase == .night
            || atmosphere.phase == .evening
            || atmosphere.phase == .dawn
            || atmosphere.weather == .sparkles
            || showsAurora
    }

    private var showsSunbeams: Bool {
        !showsAurora && (atmosphere.phase == .morning || atmosphere.phase == .afternoon || atmosphere.weather == .sunbeams)
    }

    var body: some View {
        TimelineView(.animation(paused: !animated)) { timeline in
            let t = animated ? timeline.date.timeIntervalSinceReferenceDate : 12.4
            Canvas { context, size in
                let rect = CGRect(origin: .zero, size: size)
                guard size.width > 2, size.height > 2 else { return }

                // 1. 4-phase day/night sky gradient (strictly Palette tokens)
                let skyGradient = Gradient(colors: skyColors)
                context.fill(
                    Path(rect),
                    with: .linearGradient(
                        skyGradient,
                        startPoint: CGPoint(x: size.width * 0.5, y: 0),
                        endPoint: CGPoint(x: size.width * 0.5, y: size.height)
                    )
                )

                // 2. Animated aurora borealis ribbons
                if showsAurora {
                    drawAuroraRibbons(in: &context, size: size, time: t)
                }

                // 3. Daytime golden sunbeams
                if showsSunbeams {
                    drawSunbeams(in: &context, size: size, time: t)
                }

                // 4. Twinkling stars & 4-point sparkles
                if showsStars {
                    drawStars(in: &context, size: size, time: t)
                }

                // 5. Drifting polar snowfall
                drawSnowfall(in: &context, size: size, time: t)

                // 6. Soft snowy sill drift at the bottom edge of the glass
                var snowDrift = Path()
                snowDrift.move(to: CGPoint(x: 0, y: size.height * 0.80))
                snowDrift.addQuadCurve(
                    to: CGPoint(x: size.width * 0.52, y: size.height * 0.74),
                    control: CGPoint(x: size.width * 0.26, y: size.height * 0.73)
                )
                snowDrift.addQuadCurve(
                    to: CGPoint(x: size.width, y: size.height * 0.69),
                    control: CGPoint(x: size.width * 0.78, y: size.height * 0.75)
                )
                snowDrift.addLine(to: CGPoint(x: size.width, y: size.height))
                snowDrift.addLine(to: CGPoint(x: 0, y: size.height))
                snowDrift.closeSubpath()
                let snowColor = colorScheme == .dark
                    ? Color(red: 0.84, green: 0.89, blue: 0.96).opacity(0.78)
                    : Palette.paperCream.opacity(0.92)
                context.fill(snowDrift, with: .color(snowColor))
            }
        }
        .allowsHitTesting(false)
    }

    private var skyColors: [Color] {
        if colorScheme == .dark {
            return [
                Color(red: 0.07, green: 0.10, blue: 0.20),
                Color(red: 0.16, green: 0.15, blue: 0.30),
                Color(red: 0.12, green: 0.24, blue: 0.34)
            ]
        }
        switch atmosphere.phase {
        case .dawn:
            return [
                Palette.lavender.opacity(0.85),
                Palette.coral.opacity(0.55),
                Palette.cottageGlow.opacity(0.75)
            ]
        case .morning, .afternoon:
            return [
                Palette.polar.opacity(0.88),
                Palette.glacierSoft,
                Palette.paperCream
            ]
        case .evening:
            return [
                Palette.ink.opacity(0.82),
                Palette.lavender.opacity(0.82),
                Palette.polar.opacity(0.68)
            ]
        case .night:
            return [
                Palette.ink.opacity(0.96),
                Palette.lavender.opacity(0.84),
                Palette.polar.opacity(0.74)
            ]
        }
    }

    private func drawAuroraRibbons(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let ribbonConfigs: [(color: Color, yBase: CGFloat, amp: CGFloat, phase: Double, thickness: CGFloat)] = [
            (Palette.sage.opacity(0.78), 0.34, 0.085, 0.0, size.height * 0.16),
            (Palette.polar.opacity(0.68), 0.44, 0.09, 1.8, size.height * 0.14),
            (Palette.cottageGlow.opacity(0.34), 0.31, 0.065, 0.6, size.height * 0.075),
            (Palette.lavenderSoft.opacity(0.55), 0.26, 0.06, 3.2, size.height * 0.12)
        ]

        let blurRadius: CGFloat = max(5, size.width * 0.045)
        var renderedRibbons: [(path: Path, color: Color, thickness: CGFloat)] = []
        let steps = 16
        for ribbon in ribbonConfigs {
            var path = Path()
            for i in 0...steps {
                let frac = CGFloat(i) / CGFloat(steps)
                let x = frac * size.width
                let wave1 = sin(Double(frac) * 4.2 + time * 0.55 + ribbon.phase)
                let wave2 = cos(Double(frac) * 2.4 - time * 0.35 + ribbon.phase * 0.7)
                let baseY = size.height * (ribbon.yBase - frac * 0.16)
                let waveOffset = CGFloat(wave1 * 0.65 + wave2 * 0.35) * size.height * ribbon.amp
                let point = CGPoint(x: x, y: baseY + waveOffset)
                if i == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
            renderedRibbons.append((path, ribbon.color, ribbon.thickness))
        }

        context.drawLayer { layer in
            layer.addFilter(.blur(radius: blurRadius))
            for item in renderedRibbons {
                let style = StrokeStyle(lineWidth: item.thickness, lineCap: .round, lineJoin: .round)
                layer.stroke(item.path, with: .color(item.color), style: style)
            }
        }
    }

    private func drawSunbeams(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let shimmer = 0.24 + 0.08 * sin(time * 0.7)
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 6))
            for i in 0..<3 {
                let xStart = size.width * (0.18 + CGFloat(i) * 0.26)
                var beam = Path()
                beam.move(to: CGPoint(x: xStart, y: 0))
                beam.addLine(to: CGPoint(x: xStart + size.width * 0.16, y: 0))
                beam.addLine(to: CGPoint(x: xStart - size.width * 0.06, y: size.height * 0.85))
                beam.addLine(to: CGPoint(x: xStart - size.width * 0.20, y: size.height * 0.85))
                beam.closeSubpath()
                layer.fill(beam, with: .color(Palette.cottageGlow.opacity(shimmer)))
            }
        }
    }

    private func drawStars(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let stars: [(x: CGFloat, y: CGFloat, r: CGFloat, phase: Double, sparkle: Bool)] = [
            (0.26, 0.21, 2.2, 0.3, true),
            (0.62, 0.16, 1.9, 1.7, true),
            (0.38, 0.32, 1.4, 2.5, false),
            (0.72, 0.34, 1.6, 0.9, false),
            (0.22, 0.45, 1.5, 4.1, false),
            (0.56, 0.48, 2.0, 3.0, true),
            (0.75, 0.56, 1.3, 5.2, false)
        ]

        for star in stars {
            let twinkle = 0.48 + 0.52 * (0.5 + 0.5 * sin(time * 1.9 + star.phase))
            let cx = star.x * size.width
            let cy = star.y * size.height
            let r = star.r
            if star.sparkle {
                var sp = Path()
                sp.move(to: CGPoint(x: cx, y: cy - r * 2.1))
                sp.addQuadCurve(to: CGPoint(x: cx + r * 2.1, y: cy), control: CGPoint(x: cx + r * 0.35, y: cy - r * 0.35))
                sp.addQuadCurve(to: CGPoint(x: cx, y: cy + r * 2.1), control: CGPoint(x: cx + r * 0.35, y: cy + r * 0.35))
                sp.addQuadCurve(to: CGPoint(x: cx - r * 2.1, y: cy), control: CGPoint(x: cx - r * 0.35, y: cy + r * 0.35))
                sp.addQuadCurve(to: CGPoint(x: cx, y: cy - r * 2.1), control: CGPoint(x: cx - r * 0.35, y: cy - r * 0.35))
                sp.closeSubpath()
                context.fill(sp, with: .color(Palette.cottageGlow.opacity(twinkle)))
            } else {
                let dot = Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
                context.fill(dot, with: .color(Palette.stickerWhite.opacity(twinkle * 0.9)))
            }
        }
    }

    private func drawSnowfall(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let count = atmosphere.weather == .snow ? 20 : 12
        for i in 0..<count {
            let seed = Double(i) * 1.6180339
            let speed = 0.055 + Double(i % 5) * 0.018
            let yFrac = (seed * 0.37 + time * speed).truncatingRemainder(dividingBy: 1.0)
            let sway = sin(time * 0.9 + seed * 4.0) * 0.035
            let xFrac = ((seed * 0.73).truncatingRemainder(dividingBy: 1.0) + sway + 1.0).truncatingRemainder(dividingBy: 1.0)
            let radius: CGFloat = i % 4 == 0 ? 2.4 : 1.5
            let cx = CGFloat(xFrac) * size.width
            let cy = CGFloat(yFrac) * size.height * 0.85
            let flake = Path(ellipseIn: CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2))
            context.fill(flake, with: .color(Palette.stickerWhite.opacity(i % 4 == 0 ? 0.88 : 0.65)))
        }
    }
}

// MARK: - RoomPresetBuilder (Shared Try-On & Debug Route Preset Resolver)

enum RoomPresetBuilder {
    static func isSameLayout(_ lhs: PenguinRoomLayout, _ rhs: PenguinRoomLayout) -> Bool {
        lhs.wallpaper == rhs.wallpaper
            && lhs.floor == rhs.floor
            && lhs.window == rhs.window
            && lhs.slots == rhs.slots
    }

    static func layout(for rawPreset: String, base: PenguinRoomLayout, catalog: [ShopItem]) -> PenguinRoomLayout? {
        let key = rawPreset.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }

        var next = base
        switch key {
        case "default", "classic", "reset":
            return PenguinRoomLayout()

        case "aurora", "bundle_aurora_cottage", "bundle_aurora_room":
            if let bundle = catalog.first(where: { $0.id == "bundle_aurora_cottage" }),
               RoomLayoutHelper.applyThemeSet(bundle: bundle, catalog: catalog, into: &next) > 0 {
                return next
            }
            next.wallpaper = "decor_wallpaper_aurora"
            next.floor = "decor_floor_ice"
            next.window = "decor_window_arch"
            next.slots[RoomSlot.lamp.rawValue] = "decor_lamp_warm"
            next.slots[RoomSlot.shelf.rawValue] = "decor_shelf_jar"
            return next

        case "aurora_porthole", "showcase", "all":
            next.wallpaper = "decor_wallpaper_aurora"
            next.floor = "decor_floor_ice"
            next.window = "decor_window_porthole"
            next.slots[RoomSlot.rug.rawValue] = "decor_rug_cream"
            next.slots[RoomSlot.desk.rawValue] = "decor_desk_birch"
            next.slots[RoomSlot.lamp.rawValue] = "decor_lamp_warm"
            next.slots[RoomSlot.shelf.rawValue] = "decor_shelf_jar"
            next.slots[RoomSlot.plant.rawValue] = "decor_plant_fern"
            return next

        case "hygge", "cozy", "bundle_woodland_hygge", "bundle_cozy_study":
            if let bundle = catalog.first(where: { $0.id == "bundle_woodland_hygge" }),
               RoomLayoutHelper.applyThemeSet(bundle: bundle, catalog: catalog, into: &next) > 0 {
                return next
            }
            next.wallpaper = "decor_wallpaper_cozy_wood"
            next.floor = "decor_floor_oak"
            next.window = "decor_window_porthole"
            next.slots[RoomSlot.rug.rawValue] = "decor_rug_cream"
            next.slots[RoomSlot.desk.rawValue] = "decor_desk_birch"
            next.slots[RoomSlot.plant.rawValue] = "decor_plant_fern"
            return next

        case "porthole":
            next.window = "decor_window_porthole"
            return next

        default:
            if let item = catalog.first(where: { $0.id.lowercased() == key }) {
                if item.kind == .bundle, RoomLayoutHelper.applyThemeSet(bundle: item, catalog: catalog, into: &next) > 0 {
                    return next
                } else if let slot = RoomLayoutHelper.slot(for: item) {
                    RoomLayoutHelper.equip(itemID: item.id, slot: slot, into: &next)
                    return next
                }
            }
            return nil
        }
    }
}

// MARK: - Unified Seamless Cottage Pip Speech Bubble (Points Directly Toward Pip on Rug)

struct CottagePipSpeechBubble: View {
    let text: String
    var tailHorizontalFraction: CGFloat = 0.50

    private let tailHeight: CGFloat = 12

    var body: some View {
        let shape = UnifiedPipBubbleShape(
            cornerRadius: 16,
            tailWidth: 16,
            tailHeight: tailHeight,
            tailXFraction: tailHorizontalFraction
        )

        Text(text)
            .font(PeelTypography.bubbleText)
            .foregroundStyle(Palette.ink)
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .minimumScaleFactor(0.72)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 8 + tailHeight)
            .background {
                shape
                    .fill(Palette.paperCream.opacity(0.96))
                    .overlay(
                        shape.stroke(Palette.ink.opacity(0.45), lineWidth: 1.15)
                    )
                    .shadow(color: Palette.shadow.opacity(0.16), radius: 6, y: 2.5)
            }
    }
}

private struct UnifiedPipBubbleShape: Shape {
    let cornerRadius: CGFloat
    let tailWidth: CGFloat
    let tailHeight: CGFloat
    let tailXFraction: CGFloat

    func path(in rect: CGRect) -> Path {
        let bodyMaxY = max(cornerRadius * 2, rect.maxY - tailHeight)
        let r = min(cornerRadius, min(rect.width * 0.45, bodyMaxY * 0.45))
        let clampedFrac = min(0.78, max(0.22, tailXFraction))
        let tailCenterX = rect.minX + rect.width * clampedFrac
        let halfTail = min(tailWidth * 0.5, max(4, (rect.width - r * 2) * 0.35))
        let tailLeftX = max(rect.minX + r + 2, tailCenterX - halfTail)
        let tailRightX = min(rect.maxX - r - 2, tailCenterX + halfTail)
        let tipX = tailCenterX + 1.5
        let tipY = rect.maxY

        var p = Path()
        p.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addArc(
            center: CGPoint(x: rect.maxX - r, y: rect.minY + r),
            radius: r,
            startAngle: .degrees(-90),
            endAngle: .degrees(0),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.maxX, y: bodyMaxY - r))
        p.addArc(
            center: CGPoint(x: rect.maxX - r, y: bodyMaxY - r),
            radius: r,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        // Bottom edge right -> pointer tail -> bottom edge left (single seamless contour!)
        p.addLine(to: CGPoint(x: tailRightX, y: bodyMaxY))
        p.addQuadCurve(
            to: CGPoint(x: tipX, y: tipY),
            control: CGPoint(x: tailRightX - 2, y: bodyMaxY + tailHeight * 0.58)
        )
        p.addQuadCurve(
            to: CGPoint(x: tailLeftX, y: bodyMaxY),
            control: CGPoint(x: tailLeftX + 2.5, y: bodyMaxY + tailHeight * 0.52)
        )
        p.addLine(to: CGPoint(x: rect.minX + r, y: bodyMaxY))
        p.addArc(
            center: CGPoint(x: rect.minX + r, y: bodyMaxY - r),
            radius: r,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addArc(
            center: CGPoint(x: rect.minX + r, y: rect.minY + r),
            radius: r,
            startAngle: .degrees(180),
            endAngle: .degrees(270),
            clockwise: false
        )
        p.closeSubpath()
        return p
    }
}
