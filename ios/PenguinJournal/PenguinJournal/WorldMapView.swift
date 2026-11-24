import PenguinCore
import SwiftUI

struct WorldMapSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var selectedLandmark: AntarcticaLandmark? = AdventureCatalog.landmarks.first
    @State private var claimedPostcard: AntarcticaLandmark?
    @State private var claimedFish = 0
    @State private var claiming = false

    private var postcards: [String] { app.penguin.state.postcards }
    private var collectedCount: Int { AdventureEngine.collectedLandmarkCount(postcards: postcards) }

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
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle(app.text("world.map.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .sheet(item: $claimedPostcard) { landmark in
                postcardRewardSheet(landmark)
            }
        }
    }

    private var headerStats: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(app.format("world.map.progress", collectedCount))
                    .font(.system(.headline, design: .rounded))
                if app.commerce.isPro {
                    Text(app.text("world.map.proHalf"))
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(Palette.lavender)
                }
            }
            Spacer()
            ProgressView(value: Double(collectedCount), total: Double(AdventureCatalog.landmarks.count))
                .frame(width: 96)
        }
        .padding(14)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.line))
    }

    private func activeAdventureCard(_ adventure: PenguinAdventureState) -> some View {
        let landmark = AdventureCatalog.landmark(id: adventure.destinationID)
        let ready = AdventureEngine.isReadyToClaim(adventure: adventure)
        let progress = AdventureEngine.progress(adventure: adventure)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(app.text(ready ? "world.map.ready" : "world.map.activeTitle"))
                    .font(.system(.headline, design: .rounded))
                Spacer()
                if !ready {
                    Text(formatRemaining(AdventureEngine.remainingSeconds(adventure: adventure)))
                        .font(.system(.subheadline, design: .rounded).monospacedDigit())
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
            if let landmark {
                Text(app.text(landmark.titleKey))
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(Palette.inkSecondary)
            }
            ProgressView(value: progress)
            if ready {
                Button(app.text("world.map.claim")) {
                    claim(adventure)
                }
                .buttonStyle(PaperButtonStyle())
                .disabled(claiming)
            }
        }
        .padding(14)
        .background(Color("butterSoft"), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.line))
    }

    private var mapCanvas: some View {
        GeometryReader { proxy in
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color("glacierSoft"), Color("accentPolarBlue").opacity(0.28)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Circle()
                    .fill(Palette.stickerWhite.opacity(0.48))
                    .frame(width: proxy.size.width * 0.78, height: proxy.size.height * 0.72)
                    .blur(radius: 8)

                ForEach(AdventureCatalog.landmarks) { landmark in
                    let isSelected = selectedLandmark?.id == landmark.id
                    let visited = AdventureEngine.visitCount(for: landmark.id, postcards: postcards) > 0
                    Button {
                        selectedLandmark = landmark
                    } label: {
                        VStack(spacing: 2) {
                            StickerArtwork(
                                name: landmark.mapAssetKey,
                                label: app.text(landmark.titleKey),
                                tint: visited ? Color("sageSoft") : Color("glacierSoft")
                            )
                            .frame(width: isSelected ? 52 : 42, height: isSelected ? 52 : 42)
                            .overlay(
                                Circle()
                                    .strokeBorder(isSelected ? Palette.coral : Color.clear, lineWidth: 2)
                                    .padding(-3)
                            )
                        }
                    }
                    .buttonStyle(.plain)
                    .position(
                        x: proxy.size.width * landmark.mapX,
                        y: proxy.size.height * landmark.mapY
                    )
                    .accessibilityLabel(app.text(landmark.titleKey))
                }
            }
        }
        .frame(height: 270)
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Palette.line, lineWidth: 1)
        )
    }

    private func landmarkDetailCard(_ landmark: AntarcticaLandmark) -> some View {
        let visits = AdventureEngine.visitCount(for: landmark.id, postcards: postcards)
        let duration = AdventureEngine.effectiveDuration(for: landmark, isPro: app.commerce.isPro)
        let hasActive = app.penguin.state.adventure != nil && app.penguin.state.adventure?.claimed == false

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                StickerArtwork(
                    name: landmark.postcardAssetKey,
                    label: app.text(landmark.titleKey),
                    tint: Color("butterSoft")
                )
                .frame(width: 64, height: 64)

                VStack(alignment: .leading, spacing: 4) {
                    Text(app.text(landmark.titleKey))
                        .font(.system(.headline, design: .rounded))
                    Text(app.text(landmark.subtitleKey))
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Palette.inkSecondary)
                    Text("\(app.format("world.map.visits", visits)) · \(formatDurationHours(duration))")
                        .font(.system(.caption2, design: .rounded, weight: .semibold))
                        .foregroundStyle(Palette.inkTertiary)
                }
                Spacer()
            }

            ProgressView(value: Double(min(visits, landmark.requiredVisits)), total: Double(landmark.requiredVisits))

            HStack(spacing: 10) {
                Button(app.text("world.map.depart")) {
                    AdventureService.startAdventure(landmark: landmark, app: app)
                }
                .buttonStyle(PaperButtonStyle())
                .disabled(hasActive)

                if visits > 0 {
                    Button(app.text("world.map.useInJournal")) {
                        dismiss()
                        app.shopStickerRequest = landmark.postcardAssetKey
                    }
                    .buttonStyle(PaperButtonStyle(role: .quiet))
                }
            }
        }
        .padding(14)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.line))
    }

    private func postcardRewardSheet(_ landmark: AntarcticaLandmark) -> some View {
        VStack(spacing: 18) {
            Spacer()
            StickerArtwork(
                name: landmark.postcardAssetKey,
                label: app.text(landmark.titleKey),
                tint: Color("butterSoft")
            )
            .frame(width: 150, height: 150)
            Text(app.text(landmark.titleKey))
                .font(.system(.title2, design: .rounded, weight: .bold))
            if claimedFish > 0 {
                FishChip(amount: claimedFish) {}
            }
            Button(app.text("world.map.useInJournal")) {
                claimedPostcard = nil
                dismiss()
                app.shopStickerRequest = landmark.postcardAssetKey
            }
            .buttonStyle(PaperButtonStyle())
            Button(app.text("common.close")) {
                claimedPostcard = nil
            }
            .buttonStyle(PaperButtonStyle(role: .quiet))
            Spacer()
        }
        .padding(24)
        .background(Palette.canvas.ignoresSafeArea())
    }

    private func claim(_ adventure: PenguinAdventureState) {
        claiming = true
        Task {
            let result = await AdventureService.claimAdventure(app: app)
            claiming = false
            if let result {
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
