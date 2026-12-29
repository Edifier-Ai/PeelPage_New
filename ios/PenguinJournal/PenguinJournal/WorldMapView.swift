import PenguinCore
import SwiftUI
import UIKit

struct WorldMapSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedLandmark: AntarcticaLandmark? = AdventureCatalog.landmarks.first
    @State private var claimedPostcard: AntarcticaLandmark?
    @State private var claimedFish = 0
    @State private var claiming = false

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var postcards: [String] { app.penguin.state.postcards }
    private var collectedCount: Int { AdventureEngine.collectedLandmarkCount(postcards: postcards) }

    private static let voyageSegments: [(from: String, to: String, bend: CGFloat)] = [
        ("glacier_post", "cocoa_cabin", -14),
        ("glacier_post", "aurora_station", -18),
        ("cocoa_cabin", "whale_bay", -12),
        ("whale_bay", "shipwreck_museum", 14),
        ("cocoa_cabin", "iceberg_cafe", -10),
        ("iceberg_cafe", "aurora_station", -12),
        ("iceberg_cafe", "penguin_springs", 12),
        ("shipwreck_museum", "starlight_cape", 14),
        ("starlight_cape", "penguin_springs", 12)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headerStats
                    if let adventure = app.penguin.state.adventure, !adventure.claimed {
                        activeAdventureCard(adventure)
                    }
                    mapCanvas
                    if let selectedLandmark {
                        landmarkDetailCard(selectedLandmark)
                    }
                }
                .padding(20)
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055, seed: 0x574D_4150))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("world.map.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) {
                        PeelHaptics.soft(intensity: 0.5, quietMode: quietMode)
                        dismiss()
                    }
                    .font(PeelTypography.body(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                }
            }
            .sheet(item: $claimedPostcard) { landmark in
                postcardRewardSheet(landmark)
            }
        }
    }

    private var headerStats: some View {
        let total = max(1, AdventureCatalog.landmarks.count)
        let ratio = min(1.0, Double(collectedCount) / Double(total))

        return DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16),
            seed: 13
        ) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.format("world.map.progress", collectedCount))
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)

                    if app.commerce.isPro {
                        Text(app.text("world.map.proHalf"))
                            .font(PeelTypography.body(size: 12.5, weight: .semibold))
                            .foregroundStyle(Palette.lavender)
                    }
                }

                Spacer()

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Palette.elevated)
                            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.5), lineWidth: 0.8))
                        Capsule()
                            .fill(Palette.waxSage)
                            .frame(width: max(10, proxy.size.width * ratio))
                    }
                }
                .frame(width: 96, height: 10)
            }
        }
    }

    private func activeAdventureCard(_ adventure: PenguinAdventureState) -> some View {
        let landmark = AdventureCatalog.landmark(id: adventure.destinationID)
        let ready = AdventureEngine.isReadyToClaim(adventure: adventure)
        let progress = AdventureEngine.progress(adventure: adventure)

        return DeckledPaperCard(
            fill: Palette.butterSoft.opacity(0.76),
            padding: EdgeInsets(top: 20, leading: 16, bottom: 16, trailing: 16),
            seed: 23
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(app.text(ready ? "world.map.ready" : "world.map.activeTitle"))
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    if !ready {
                        Text(formatRemaining(AdventureEngine.remainingSeconds(adventure: adventure)))
                            .font(PeelTypography.fishDigits(size: 13.5, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }

                if let landmark {
                    Text(app.text(landmark.titleKey))
                        .font(PeelTypography.body(size: 14, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Palette.paperCream)
                            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.5), lineWidth: 0.8))
                        Capsule()
                            .fill(ready ? Palette.waxSage : Palette.lavender)
                            .frame(width: max(12, proxy.size.width * progress))
                    }
                }
                .frame(height: 9)

                if ready {
                    StitchedPillButton(
                        app.text("world.map.claim"),
                        role: .primary,
                        fullWidth: true,
                        trailingSticker: UIStickerAsset.badgeFishCoin.rawValue
                    ) {
                        claim(adventure)
                    }
                    .disabled(claiming)
                    .padding(.top, 2)
                }
            }
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: .coral, width: 88, height: 18, rotationDegrees: -1.5)
                .offset(y: -7)
        }
        .padding(.top, 4)
    }

    private var mapCanvas: some View {
        let chartShape = DeckledPaperShape(amplitude: 2.0, segmentLength: 14, seed: 37)
        let activeDestinationID = app.penguin.state.adventure?.claimed == false
            ? app.penguin.state.adventure?.destinationID
            : nil

        let hasParchmentRaster = UIImage(named: "map_parchment_bg") != nil

        return GeometryReader { proxy in
            ZStack {
                if let parchment = UIImage(named: "map_parchment_bg") {
                    Image(uiImage: parchment)
                        .resizable()
                        .scaledToFill()
                        .colorMultiply(colorScheme == .dark ? Color(red: 0.84, green: 0.79, blue: 0.74) : .white)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                } else {
                    Palette.glacierSoft
                }

                PaperGrainOverlay(opacity: 0.045, seed: 0x4348_5254)

                // Hand-drawn curved dashed voyage paths connecting the 8 Antarctic landmarks
                Canvas { context, size in
                    let defaultRouteColor = hasParchmentRaster
                        ? Color(red: 0.28, green: 0.20, blue: 0.14).opacity(colorScheme == .dark ? 0.78 : 0.58)
                        : Palette.inkSecondary.opacity(0.65)
                    let highlightedRouteColor = hasParchmentRaster
                        ? Color(red: 0.84, green: 0.35, blue: 0.27)
                        : Palette.coral

                    for seg in Self.voyageSegments {
                        guard let a = AdventureCatalog.landmark(id: seg.from),
                              let b = AdventureCatalog.landmark(id: seg.to) else { continue }
                        let p0 = CGPoint(x: size.width * a.mapX, y: size.height * a.mapY)
                        let p1 = CGPoint(x: size.width * b.mapX, y: size.height * b.mapY)
                        let mid = CGPoint(x: (p0.x + p1.x) * 0.5, y: (p0.y + p1.y) * 0.5)
                        let dx = p1.x - p0.x
                        let dy = p1.y - p0.y
                        let len = max(1, hypot(dx, dy))
                        let nx = -dy / len
                        let ny = dx / len
                        let ctrl = CGPoint(x: mid.x + nx * seg.bend, y: mid.y + ny * seg.bend)

                        var route = Path()
                        route.move(to: p0)
                        route.addQuadCurve(to: p1, control: ctrl)

                        let isHighlighted = selectedLandmark?.id == seg.from
                            || selectedLandmark?.id == seg.to
                            || activeDestinationID == seg.from
                            || activeDestinationID == seg.to

                        context.stroke(
                            route,
                            with: .color(isHighlighted ? highlightedRouteColor : defaultRouteColor),
                            style: StrokeStyle(
                                lineWidth: isHighlighted ? 2.3 : 1.65,
                                lineCap: .round,
                                dash: [5.5, 4.5]
                            )
                        )
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                // Antique cartographer's compass rose accent in the lower-right polar sea
                StickerArtwork(
                    name: "stk_deco_compass",
                    label: "",
                    tint: Palette.butterSoft
                )
                .frame(width: 48, height: 48)
                .rotationEffect(.degrees(-8))
                .opacity(0.92)
                .position(
                    x: proxy.size.width * 0.89,
                    y: proxy.size.height * 0.84
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                // 8 interactive Antarctica landmarks
                ForEach(AdventureCatalog.landmarks) { landmark in
                    let isSelected = selectedLandmark?.id == landmark.id
                    let visited = AdventureEngine.visitCount(for: landmark.id, postcards: postcards) > 0
                    let isCurrentVoyage = activeDestinationID == landmark.id

                    Button {
                        PeelHaptics.selection(quietMode: quietMode)
                        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                            selectedLandmark = landmark
                        }
                    } label: {
                        ZStack(alignment: .bottomTrailing) {
                            StickerArtwork(
                                name: landmark.mapAssetKey,
                                label: app.text(landmark.titleKey),
                                tint: visited ? Palette.sageSoft : Palette.glacierSoft
                            )
                            .frame(width: isSelected ? 52 : 44, height: isSelected ? 52 : 44)
                            .background {
                                if isSelected || isCurrentVoyage {
                                    Circle()
                                        .fill(
                                            hasParchmentRaster
                                                ? Color(red: 0.99, green: 0.96, blue: 0.90).opacity(0.92)
                                                : Palette.paperCream.opacity(0.90)
                                        )
                                        .padding(-4)
                                        .shadow(color: Palette.shadow.opacity(0.24), radius: 5, x: 0, y: 2)
                                }
                            }
                            .overlay {
                                if isSelected {
                                    Circle()
                                        .strokeBorder(
                                            hasParchmentRaster ? Color(red: 0.84, green: 0.35, blue: 0.27) : Palette.coral,
                                            style: StrokeStyle(lineWidth: 2.1, lineCap: .round, dash: [4.5, 3])
                                        )
                                        .padding(-4)
                                }
                            }

                            if visited {
                                Circle()
                                    .fill(Palette.waxSage)
                                    .frame(width: 11, height: 11)
                                    .overlay(Circle().strokeBorder(Palette.stickerWhite, lineWidth: 1.5))
                                    .offset(x: 2, y: 2)
                            }
                        }
                        .frame(minWidth: 48, minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .position(
                        x: proxy.size.width * landmark.mapX,
                        y: proxy.size.height * landmark.mapY
                    )
                    .accessibilityLabel(app.text(landmark.titleKey))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .clipShape(chartShape)
            .overlay {
                chartShape
                    .stroke(Palette.stitchLine.opacity(0.65), lineWidth: 1.1)
            }
            .shadow(color: Palette.shadow.opacity(0.16), radius: 10, x: 0, y: 4)
        }
        .frame(height: 286)
        .overlay(alignment: .topLeading) {
            WashiTapeStrip(style: .butter, width: 62, height: 16, rotationDegrees: -14)
                .offset(x: -6, y: -4)
        }
        .overlay(alignment: .topTrailing) {
            WashiTapeStrip(style: .sageGrid, width: 62, height: 16, rotationDegrees: 14)
                .offset(x: 6, y: -4)
        }
        .padding(.vertical, 4)
    }

    private func landmarkDetailCard(_ landmark: AntarcticaLandmark) -> some View {
        let visits = AdventureEngine.visitCount(for: landmark.id, postcards: postcards)
        let duration = AdventureEngine.effectiveDuration(for: landmark, isPro: app.commerce.isPro)
        let hasActive = app.penguin.state.adventure != nil && app.penguin.state.adventure?.claimed == false
        let visitRatio = min(1.0, Double(min(visits, landmark.requiredVisits)) / Double(max(1, landmark.requiredVisits)))

        return DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 20, leading: 16, bottom: 16, trailing: 16),
            seed: 53
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    StickerArtwork(
                        name: landmark.postcardAssetKey,
                        label: app.text(landmark.titleKey),
                        tint: Palette.butterSoft
                    )
                    .frame(width: 68, height: 68)

                    VStack(alignment: .leading, spacing: 4) {
                        AssetCategoryBadge(kind: .postcard, compact: true)

                        Text(app.text(landmark.titleKey))
                            .font(PeelTypography.sectionTitle)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(2)
                            .minimumScaleFactor(0.84)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("\(app.format("world.map.visits", visits)) · \(formatDurationHours(duration))")
                            .font(PeelTypography.fishDigits(size: 12.5, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Palette.elevated)
                            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.45), lineWidth: 0.8))
                        Capsule()
                            .fill(visits > 0 ? Palette.waxSage : Palette.lavender)
                            .frame(width: max(10, proxy.size.width * visitRatio))
                    }
                }
                .frame(height: 8)

                HStack(spacing: 10) {
                    StitchedPillButton(
                        app.text("world.map.depart"),
                        role: hasActive ? .cream : .primary,
                        compact: true
                    ) {
                        PeelHaptics.solid(intensity: 0.75, quietMode: quietMode)
                        AdventureService.startAdventure(landmark: landmark, app: app)
                    }
                    .disabled(hasActive)
                    .opacity(hasActive ? 0.65 : 1.0)

                    if visits > 0 {
                        StitchedPillButton(
                            app.text("world.map.useInJournal"),
                            role: .cream,
                            compact: true
                        ) {
                            PeelHaptics.soft(quietMode: quietMode)
                            dismiss()
                            app.shopStickerRequest = landmark.postcardAssetKey
                        }
                    }
                }
            }
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: .lavender, width: 88, height: 18, rotationDegrees: 1.2)
                .offset(y: -7)
        }
        .padding(.top, 2)
    }

    private func postcardRewardSheet(_ landmark: AntarcticaLandmark) -> some View {
        ZStack {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.055, seed: 0x5043_5244))
                .ignoresSafeArea()

            VStack(spacing: 20) {
                Spacer()

                DeckledPaperCard(
                    fill: Palette.paperCream,
                    padding: EdgeInsets(top: 26, leading: 22, bottom: 22, trailing: 22),
                    seed: 71
                ) {
                    VStack(spacing: 16) {
                        AssetCategoryBadge(kind: .postcard, compact: false)

                        StickerArtwork(
                            name: landmark.postcardAssetKey,
                            label: app.text(landmark.titleKey),
                            tint: Palette.butterSoft
                        )
                        .frame(width: 156, height: 156)

                        Text(app.text(landmark.titleKey))
                            .font(PeelTypography.pageTitle)
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.center)

                        if claimedFish > 0 {
                            FishChip(amount: claimedFish) {}
                        }

                        StitchedPillButton(
                            app.text("world.map.useInJournal"),
                            role: .primary,
                            fullWidth: true
                        ) {
                            PeelHaptics.soft(quietMode: quietMode)
                            claimedPostcard = nil
                            dismiss()
                            app.shopStickerRequest = landmark.postcardAssetKey
                        }

                        StitchedPillButton(
                            app.text("common.close"),
                            role: .cream,
                            fullWidth: true
                        ) {
                            PeelHaptics.soft(intensity: 0.5, quietMode: quietMode)
                            claimedPostcard = nil
                        }
                    }
                }
                .overlay(alignment: .top) {
                    WashiTapeStrip(style: .coral, width: 96, height: 20, rotationDegrees: -1.8)
                        .offset(y: -8)
                }

                Spacer()
            }
            .padding(24)
        }
    }

    private func claim(_ adventure: PenguinAdventureState) {
        claiming = true
        Task {
            let result = await AdventureService.claimAdventure(app: app)
            claiming = false
            if let result {
                PeelHaptics.celebrate(quietMode: quietMode)
                claimedFish = result.fish
                claimedPostcard = result.landmark
            }
        }
    }

    private func formatDurationHours(_ seconds: TimeInterval) -> String {
        let hours = seconds / 3600.0
        if hours.rounded() == hours {
            return "\(Int(hours))h"
        }
        return String(format: "%.1fh", hours)
    }

    private func formatRemaining(_ seconds: TimeInterval) -> String {
        let mins = Int(ceil(seconds / 60.0))
        let h = mins / 60
        let m = mins % 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}
