import PenguinCore
import SwiftUI
import UIKit

enum ShareCardKind: String, CaseIterable, Identifiable {
    case weekOutfit
    case moodJar
    case journalPage

    var id: Self { self }

    var titleKey: String {
        switch self {
        case .weekOutfit: return "social.share.cardOutfit"
        case .moodJar: return "social.share.cardMoodJar"
        case .journalPage: return "social.share.cardPage"
        }
    }
}

struct ShareCardSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    let initialKind: ShareCardKind
    var entry: JournalEntry? = nil
    var jarRecords: [StickerJarRecord] = []
    var monthTitle: String = ""

    @State private var selectedKind: ShareCardKind
    @State private var blurText = true
    @State private var renderedImage: UIImage?

    init(
        initialKind: ShareCardKind = .weekOutfit,
        entry: JournalEntry? = nil,
        jarRecords: [StickerJarRecord] = [],
        monthTitle: String = ""
    ) {
        self.initialKind = initialKind
        self.entry = entry
        self.jarRecords = jarRecords
        self.monthTitle = monthTitle
        _selectedKind = State(initialValue: initialKind)
    }

    private var availableKinds: [ShareCardKind] {
        if entry != nil {
            return ShareCardKind.allCases
        }
        return [.weekOutfit, .moodJar]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if availableKinds.count > 1 {
                        Picker("", selection: $selectedKind) {
                            ForEach(availableKinds) { kind in
                                Text(app.text(kind.titleKey)).tag(kind)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    if selectedKind == .journalPage, entry != nil {
                        Toggle(app.text("social.share.blurText"), isOn: $blurText)
                            .font(.system(.subheadline, design: .rounded).weight(.medium))
                            .tint(Palette.lavender)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    cardPreview
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .shadow(color: Palette.shadow.opacity(0.14), radius: 12, y: 6)

                    if let renderedImage {
                        let image = Image(uiImage: renderedImage)
                        ShareLink(
                            item: image,
                            preview: SharePreview(app.text("social.share.title"), image: image)
                        ) {
                            Label(app.text("social.share.shareButton"), systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PaperButtonStyle(role: .primary))
                    }
                }
                .padding(20)
            }
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle(app.text("social.share.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .task(id: "\(selectedKind.rawValue)-\(blurText)") {
                renderCurrentCard()
            }
        }
    }

    @ViewBuilder
    private var cardPreview: some View {
        switch selectedKind {
        case .weekOutfit:
            WeekOutfitShareCard(
                penguin: app.penguin.state,
                caption: app.format("social.share.outfitCaption", app.penguin.state.name),
                watermark: app.text("social.share.watermark")
            )
            .environment(app)
        case .moodJar:
            MoodJarShareCard(
                records: jarRecords,
                title: monthTitle.isEmpty ? app.text("social.share.moodJarCaption") : monthTitle,
                watermark: app.text("social.share.watermark")
            )
            .environment(app)
        case .journalPage:
            if let entry {
                JournalPageShareCard(
                    entry: entry,
                    blurText: blurText,
                    watermark: app.text("social.share.watermark")
                )
                .environment(app)
            } else {
                WeekOutfitShareCard(
                    penguin: app.penguin.state,
                    caption: app.format("social.share.outfitCaption", app.penguin.state.name),
                    watermark: app.text("social.share.watermark")
                )
                .environment(app)
            }
        }
    }

    @MainActor
    private func renderCurrentCard() {
        let renderer = ImageRenderer(content: cardPreview.frame(width: 360))
        renderer.scale = 3.0
        renderedImage = renderer.uiImage
    }
}

struct WeekOutfitShareCard: View {
    let penguin: PenguinState
    let caption: String
    let watermark: String

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color("glacierSoft"))
                    .frame(height: 230)
                FriendPenguinBadge(
                    penguin: PublicPenguinSubset(
                        name: penguin.name,
                        outfit: penguin.outfit,
                        mood: penguin.mood,
                        affectionXP: penguin.affectionXP,
                        room: penguin.room
                    ),
                    size: 144
                )
            }

            VStack(spacing: 6) {
                Text(penguin.name)
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .foregroundStyle(Palette.ink)
                Text(caption)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(Palette.inkSecondary)
            }

            HStack(spacing: 8) {
                ForEach(0..<7, id: \.self) { idx in
                    Circle()
                        .fill(idx < min(7, penguin.fedLog.count) ? Palette.fish : Palette.line)
                        .frame(width: 10, height: 10)
                }
            }

            Divider()
            Text(watermark)
                .font(.system(.caption2, design: .rounded).weight(.semibold))
                .foregroundStyle(Palette.inkTertiary)
        }
        .padding(20)
        .background(Palette.surface)
    }
}

struct MoodJarShareCard: View {
    let records: [StickerJarRecord]
    let title: String
    let watermark: String

    var body: some View {
        VStack(spacing: 16) {
            Text(title)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .foregroundStyle(Palette.ink)

            ZStack {
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .fill(Color("glacierSoft").opacity(0.65))
                    .overlay(
                        RoundedRectangle(cornerRadius: 34, style: .continuous)
                            .strokeBorder(Palette.line, lineWidth: 2)
                    )
                    .frame(height: 250)

                if records.isEmpty {
                    StickerImageView(asset: .penguinIdle, size: CGSize(width: 84, height: 84))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 42), spacing: 8)], spacing: 8) {
                        ForEach(records.prefix(20)) { record in
                            StickerArtwork(name: record.stickerId, label: "", tint: Color("butterSoft"))
                                .frame(width: 40, height: 40)
                                .rotationEffect(.radians(record.rotationRadians * 0.4))
                        }
                    }
                    .padding(18)
                }
            }

            Divider()
            Text(watermark)
                .font(.system(.caption2, design: .rounded).weight(.semibold))
                .foregroundStyle(Palette.inkTertiary)
        }
        .padding(20)
        .background(Palette.surface)
    }
}

struct JournalPageShareCard: View {
    let entry: JournalEntry
    let blurText: Bool
    let watermark: String

    var body: some View {
        VStack(spacing: 12) {
            JournalPageRenderView(entry: entry, blurText: blurText, pageWidth: 320)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))

            Text(watermark)
                .font(.system(.caption2, design: .rounded).weight(.semibold))
                .foregroundStyle(Palette.inkTertiary)
        }
        .padding(16)
        .background(Palette.surface)
    }
}
