import PenguinCore
import SwiftUI

// MARK: - RoomSceneView (Full-Bleed Layered Painted Cottage Interior)

struct RoomSceneView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let latestMoodStickerID: String?
    var recentMonthMoodIDs: [String] = []
    var overrideAnimState: PenguinAnimState? = nil
    var speechLine: String? = nil
    var visitingFriend: FriendSummary? = nil
    var hasUnreadMail: Bool = false
    var topContentInset: CGFloat = 0

    var onPet: () -> Void
    var onPetTick: (() -> Void)? = nil
    var onDrop: (() -> Void)? = nil
    var onLampTap: (() -> Void)? = nil
    var onOpenMoodJar: (() -> Void)? = nil
    var onOpenCompose: (() -> Void)? = nil
    var onOpenDoor: (() -> Void)? = nil
    var onOpenWorldMap: (() -> Void)? = nil
    var onVisitFriend: ((FriendSummary) -> Void)? = nil

    @State private var lampPulse = false
    @State private var lampBoost = false

    private var atmosphere: WorldAtmosphere {
        WorldAtmosphere.current(date: Date(), latestMoodStickerID: latestMoodStickerID)
    }

    private var layout: PenguinRoomLayout {
        app.penguin.state.room
    }

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var animationsEnabled: Bool {
        PeelMotion.allowsAmbientMotion(reduceMotion: reduceMotion, quietMode: quietMode)
    }

    private var activeAdventure: PenguinAdventureState? {
        guard let adv = app.penguin.state.adventure, !adv.claimed else { return nil }
        return adv
    }

    private var resolvedPipBaseState: PenguinAnimState {
        if let overrideAnimState { return overrideAnimState }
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
            let sceneH = max(280, H - usableTop)
            let floorTopY = usableTop + sceneH * 0.655
            let floorH = max(120, H - floorTopY + 26)

            // Responsive object sizing tuned to match concept_01_cottage.jpg across iPhone sizes
            let unit = min(W, sceneH * 0.86)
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
            let pipSize = min(172, max(136, unit * 0.415))

            ZStack(alignment: .topLeading) {
                // 1. Full-bleed painted vertical wood-plank cottage wall
                wallLayer(width: W, height: floorTopY + 18)

                // 2. Perspective honey-oak plank floor with top baseboard molding
                floorLayer(width: W, height: floorH)
                    .position(x: W * 0.5, y: floorTopY + floorH * 0.5 - 6)

                // 3. Arched wooden window with live 4-phase sky, aurora & drifting snow
                windowAssembly(width: windowW, height: windowH)
                    .position(x: W * 0.265, y: usableTop + sceneH * 0.41)

                // 4. Right-wall arched wooden cottage door & brass mailbox (tappable)
                doorAssembly(width: doorW, height: doorH)
                    .position(x: W * 0.915, y: usableTop + sceneH * 0.525)

                // 5. Right-wall wooden shelf + miniature transparent glass Mood Jar (tappable)
                shelfAndJarAssembly(shelfW: shelfW, shelfH: shelfH, jarW: jarW, jarH: jarH)
                    .position(x: W * 0.665, y: usableTop + sceneH * 0.435)

                // 6. Slanted oak writing desk with open journal (tappable -> Compose)
                deskAssembly(width: deskW, height: deskH)
                    .position(x: W * 0.665, y: usableTop + sceneH * 0.61)

                // 7. Optional equipped potted plant tucked cleanly in back-left floor nook
                if let plantItem = equippedItem(for: .plant) {
                    StickerArtwork(
                        name: plantItem.assetKey,
                        label: plantItem.title(language: app.languageCode),
                        tint: Palette.sageSoft
                    )
                    .frame(width: unit * 0.145, height: unit * 0.145)
                    .shadow(color: Palette.shadow.opacity(0.14), radius: 4, y: 2)
                    .position(x: W * 0.355, y: floorTopY + sceneH * 0.035)
                    .allowsHitTesting(false)
                }

                // 8. Knitted sage oval rug centered on the oak floor
                rugLayer(width: rugW, height: rugH)
                    .position(x: W * 0.50, y: usableTop + sceneH * 0.835)

                // 9. Cozy mushroom lamp on 3-legged stool with warm pulsing glow
                mushroomLampAssembly(width: lampW, height: lampH)
                    .position(x: W * 0.125, y: usableTop + sceneH * 0.675)

                // 10. Optional visiting friend penguin near the cottage door
                if let friend = visitingFriend {
                    visitingFriendView(friend: friend, size: min(86, unit * 0.22))
                        .position(x: W * 0.80, y: usableTop + sceneH * 0.72)
                }

                // 11. Living skeletal Pip standing on the knitted rug
                pipCenterpiece(size: pipSize, wanderRange: min(56, W * 0.14))
                    .position(x: W * 0.50, y: usableTop + sceneH * 0.695)

                // 12. Warm contextual storybook speech bubble floating gently above-right of Pip
                if let line = speechLine, !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    PenguinStorySpeechBubble(text: line)
                        .frame(maxWidth: min(192, W * 0.49))
                        .position(x: W * 0.68, y: usableTop + sceneH * 0.225)
                        .transition(.scale(scale: 0.9, anchor: .bottomLeading).combined(with: .opacity))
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

    private func wallLayer(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            if let wallImg = UIImage(named: "scene_wall_wood") {
                Image(uiImage: wallImg)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
            } else {
                Palette.paperCream
                    .frame(width: width, height: height)
            }

            // Soft wallpaper decor atmosphere tint
            if layout.wallpaper == "decor_wallpaper_aurora" {
                LinearGradient(
                    colors: [
                        Palette.lavenderSoft.opacity(0.28),
                        Palette.sageSoft.opacity(0.18),
                        Color.clear
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(width: width, height: height)
            } else if layout.wallpaper == "decor_wallpaper_cozy_wood" {
                Palette.butterSoft.opacity(0.18)
                    .frame(width: width, height: height)
            }

            // Subtle time-of-day wall light warmth so evening/night makes the lamp glow pop
            wallTimeTint
                .frame(width: width, height: height)
                .allowsHitTesting(false)
        }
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

    private func floorLayer(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            if let floorImg = UIImage(named: "scene_floor_oak") {
                Image(uiImage: floorImg)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
            } else {
                Palette.woodWarm
                    .frame(width: width, height: height)
            }

            if layout.floor == "decor_floor_ice" {
                Palette.glacierSoft.opacity(0.32)
                    .blendMode(.multiply)
                    .frame(width: width, height: height)
            } else if layout.floor == "decor_floor_oak" {
                Palette.cottageGlow.opacity(0.12)
                    .frame(width: width, height: height)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Arched Window with Live Sky, Aurora & Snow

    private func windowAssembly(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            // Animated sky + aurora + twinkling stars + drifting snow visible through transparent panes
            CottageWindowSkyView(
                atmosphere: atmosphere,
                animated: animationsEnabled,
                showExtraAurora: layout.wallpaper == "decor_wallpaper_aurora"
            )
            .frame(width: width, height: height)
            .clipShape(CottageArchWindowPaneShape())

            // Painted wooden arched window frame on top of the sky
            if let winImg = UIImage(named: "scene_window_arch") {
                Image(uiImage: winImg)
                    .resizable()
                    .scaledToFit()
                    .frame(width: width, height: height)
            }

            // Optional brass porthole or crystal hanging decor accent
            if layout.window == "decor_window_porthole" {
                Circle()
                    .strokeBorder(Palette.woodDark.opacity(0.75), lineWidth: 3.5)
                    .overlay(Circle().strokeBorder(Palette.cottageGlow.opacity(0.65), lineWidth: 1.5).padding(2))
                    .frame(width: width * 0.56, height: width * 0.56)
                    .offset(x: -width * 0.02, y: -height * 0.05)
                    .allowsHitTesting(false)
            } else if layout.window == "decor_window_arch", UIImage(named: "stk_decor_window_crystal") != nil {
                Image("stk_decor_window_crystal")
                    .resizable()
                    .scaledToFit()
                    .frame(width: width * 0.20, height: width * 0.20)
                    .offset(x: -width * 0.14, y: -height * 0.18)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: width, height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.text("cottage.a11y.window"))
        .accessibilityValue(
            "\(app.text("world.cottage.phase." + atmosphere.phase.rawValue)), \(app.text("world.cottage.weather." + atmosphere.weather.rawValue))"
        )
    }

    // MARK: - Mushroom Lamp with Warm Pulsing Glow

    private func mushroomLampAssembly(width: CGFloat, height: CGFloat) -> some View {
        let isWarmPhase = atmosphere.phase == .evening || atmosphere.phase == .night || atmosphere.phase == .dawn
        let hasExtraLamp = equippedItem(for: .lamp) != nil
        let baseOpacity = (isWarmPhase ? 0.96 : 0.68) + (hasExtraLamp ? 0.08 : 0) + (lampBoost ? 0.14 : 0)
        let haloScale: CGFloat = (lampPulse ? 1.11 : 0.94) * (lampBoost ? 1.12 : 1.0)

        return Button {
            PeelHaptics.soft(intensity: 0.6, quietMode: quietMode)
            PeelMotion.run(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode) {
                lampBoost.toggle()
            }
            onLampTap?()
        } label: {
            ZStack {
                // Soft warm radial cottage glow halo behind mushroom cap
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Palette.cottageGlow.opacity(min(1.0, baseOpacity)),
                                Palette.fish.opacity(min(0.45, baseOpacity * 0.32)),
                                Palette.cottageGlow.opacity(min(0.55, baseOpacity * 0.35)),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: width * 0.06,
                            endRadius: width * 1.28
                        )
                    )
                    .frame(width: width * 2.55, height: width * 2.55)
                    .scaleEffect(haloScale)
                    .offset(y: -height * 0.22)
                    .allowsHitTesting(false)

                if let lampImg = UIImage(named: "scene_lamp_mushroom") {
                    Image(uiImage: lampImg)
                        .resizable()
                        .scaledToFit()
                        .frame(width: width, height: height)
                        .shadow(color: Palette.shadow.opacity(0.16), radius: 5, y: 3)
                }

                if hasExtraLamp, UIImage(named: "stk_decor_slot_lantern") != nil {
                    Image("stk_decor_slot_lantern")
                        .resizable()
                        .scaledToFit()
                        .frame(width: width * 0.34, height: width * 0.34)
                        .offset(x: width * 0.36, y: -height * 0.55)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: max(44, width), height: max(44, height))
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(app.text("cottage.a11y.lamp"))
    }

    // MARK: - Wall Shelf & Tappable Miniature Mood Jar

    private func shelfAndJarAssembly(shelfW: CGFloat, shelfH: CGFloat, jarW: CGFloat, jarH: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            // Wooden bracket shelf flipped horizontally to match right-wall perspective
            if let shelfImg = UIImage(named: "scene_wall_shelf") {
                Image(uiImage: shelfImg)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(x: -1, y: 1)
                    .frame(width: shelfW, height: shelfH)
                    .shadow(color: Palette.shadow.opacity(0.12), radius: 4, y: 2)
            }

            // Optional equipped shelf charm sitting beside the mood jar
            if equippedItem(for: .shelf) != nil, UIImage(named: "stk_decor_slot_aurora_charm") != nil {
                Image("stk_decor_slot_aurora_charm")
                    .resizable()
                    .scaledToFit()
                    .frame(width: jarW * 0.62, height: jarW * 0.62)
                    .offset(x: shelfW * 0.24, y: -shelfH * 0.56)
                    .allowsHitTesting(false)
            }

            // Tappable miniature glass Mood Jar holding tiny recorded mood stickers
            Button {
                PeelHaptics.soft(intensity: 0.65, quietMode: quietMode)
                onOpenMoodJar?()
            } label: {
                MiniShelfMoodJar(moodIDs: recentMonthMoodIDs, width: jarW, height: jarH)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StickerPressStyle())
            .flightAnchor(.moodJar)
            .offset(x: -shelfW * 0.06, y: -shelfH * 0.45)
            .accessibilityLabel(app.text("cottage.a11y.moodJar"))
        }
        .frame(width: max(shelfW, 44), height: shelfH + jarH * 0.72, alignment: .bottom)
    }

    // MARK: - Slanted Writing Desk (Tappable -> Compose)

    private func deskAssembly(width: CGFloat, height: CGFloat) -> some View {
        Button {
            PeelHaptics.soft(intensity: 0.7, quietMode: quietMode)
            onOpenCompose?()
        } label: {
            ZStack {
                if let deskImg = UIImage(named: "scene_desk_journal") {
                    Image(uiImage: deskImg)
                        .resizable()
                        .scaledToFit()
                        .frame(width: width, height: height)
                        .shadow(color: Palette.shadow.opacity(0.16), radius: 5, y: 3)
                }

                if equippedItem(for: .desk) != nil {
                    StickerImageView(asset: .toolPrompt, size: CGSize(width: width * 0.22, height: width * 0.22), tiltDegrees: 8)
                        .offset(x: width * 0.28, y: -height * 0.14)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: max(44, width), height: max(44, height))
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(app.text("cottage.a11y.desk"))
    }

    // MARK: - Cottage Door & Mailbox (Tappable -> Mailbox & Friends)

    private func doorAssembly(width: CGFloat, height: CGFloat) -> some View {
        Button {
            PeelHaptics.soft(intensity: 0.7, quietMode: quietMode)
            onOpenDoor?()
        } label: {
            ZStack {
                if let doorImg = UIImage(named: "scene_door_mailbox") {
                    Image(uiImage: doorImg)
                        .resizable()
                        .scaledToFit()
                        .frame(width: width, height: height)
                        .shadow(color: Palette.shadow.opacity(0.12), radius: 4, x: -2, y: 2)
                }

                if hasUnreadMail {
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
        .accessibilityLabel(app.text("cottage.a11y.door"))
    }

    // MARK: - Knitted Sage Rug

    private func rugLayer(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            if let rugImg = UIImage(named: "scene_rug_sage") {
                Image(uiImage: rugImg)
                    .resizable()
                    .scaledToFit()
                    .frame(width: width, height: height)
                    .shadow(color: Palette.shadow.opacity(0.14), radius: 6, y: 3)
            } else {
                Ellipse()
                    .fill(Palette.sageSoft)
                    .frame(width: width, height: height)
            }

            if layout.slots[RoomSlot.rug.rawValue] == "decor_rug_cream" {
                Ellipse()
                    .fill(Palette.paperCream.opacity(0.32))
                    .frame(width: width * 0.88, height: height * 0.80)
                    .overlay(
                        Ellipse()
                            .strokeBorder(
                                Palette.stitchLine.opacity(0.65),
                                style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                            )
                            .frame(width: width * 0.80, height: height * 0.70)
                    )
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
                        animated: true,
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
                allowDrag: true,
                allowWander: overrideAnimState == nil,
                wanderRange: wanderRange,
                speechBubble: nil,
                showGroundShadow: true,
                onTap: onPet,
                onPetTick: onPetTick,
                onDrop: onDrop
            )
            .overlay {
                Color.clear
                    .frame(width: 22, height: 22)
                    .offset(y: -size * 0.14)
                    .flightAnchor(.penguinMouth)
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: - Helpers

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
        let fallback = ["stk_mood_happy", "stk_mood_cozy", "stk_mood_calm", "stk_mood_cocoa"]
        let source = moodIDs.isEmpty ? fallback : Array(moodIDs.prefix(5))
        return source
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

// MARK: - Live Animated 4-Phase Sky, Aurora Ribbons & Drifting Snow

struct CottageWindowSkyView: View {
    let atmosphere: WorldAtmosphere
    let animated: Bool
    var showExtraAurora: Bool = false

    private var showsAurora: Bool {
        showExtraAurora
            || atmosphere.weather == .aurora
            || atmosphere.phase == .night
            || atmosphere.phase == .evening
    }

    private var showsStars: Bool {
        atmosphere.phase == .night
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
                context.fill(snowDrift, with: .color(Palette.paperCream.opacity(0.92)))
            }
        }
        .allowsHitTesting(false)
    }

    private var skyColors: [Color] {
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

        context.drawLayer { layer in
            layer.addFilter(.blur(radius: max(5, size.width * 0.045)))
            for ribbon in ribbonConfigs {
                var path = Path()
                let steps = 16
                for i in 0...steps {
                    let frac = CGFloat(i) / CGFloat(steps)
                    let x = frac * size.width
                    let wave1 = sin(Double(frac) * 4.2 + time * 0.55 + ribbon.phase)
                    let wave2 = cos(Double(frac) * 2.4 - time * 0.35 + ribbon.phase * 0.7)
                    let y = size.height * (ribbon.yBase - frac * 0.16) + CGFloat(wave1 * 0.65 + wave2 * 0.35) * size.height * ribbon.amp
                    if i == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
                layer.stroke(
                    path,
                    with: .color(ribbon.color),
                    style: StrokeStyle(lineWidth: ribbon.thickness, lineCap: .round, lineJoin: .round)
                )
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
