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

    var tapeStyle: WashiTapeStyle {
        switch self {
        case .weekOutfit: return .lavender
        case .moodJar: return .butter
        case .journalPage: return .sageGrid
        }
    }
}

struct ShareCardSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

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

    private var quietMode: Bool { app.penguin.state.quietMode }

    private var availableKinds: [ShareCardKind] {
        if entry != nil {
            return ShareCardKind.allCases
        }
        return [.weekOutfit, .moodJar]
    }

    private var segmentItems: [WashiSegmentItem<ShareCardKind>] {
        availableKinds.map { kind in
            WashiSegmentItem(
                value: kind,
                title: app.text(kind.titleKey),
                tapeStyle: kind.tapeStyle
            )
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()

                ScrollView {
                    let previewCardWidth: CGFloat = horizontalSizeClass == .regular ? 400 : 346
                    VStack(spacing: 18) {
                        if segmentItems.count > 1 {
                            WashiSegmentBar(
                                selection: $selectedKind,
                                items: segmentItems,
                                style: .washiTape,
                                quietMode: quietMode
                            )
                        }

                        if selectedKind == .journalPage, entry != nil {
                            Toggle(app.text("social.share.blurText"), isOn: $blurText)
                                .font(PeelTypography.body(size: 15, weight: .medium))
                                .foregroundStyle(Palette.ink)
                                .tint(Palette.lavender)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 11)
                                .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1)
                                )
                        }

                        cardPreview(cardWidth: previewCardWidth)
                            .frame(width: previewCardWidth)
                            .padding(.top, 8)

                        if let renderedImage {
                            let image = Image(uiImage: renderedImage)
                            ShareLink(
                                item: image,
                                preview: SharePreview(app.text("social.share.title"), image: image)
                            ) {
                                Label(app.text("social.share.shareButton"), systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(StitchedPillButtonStyle(role: .primary, fullWidth: true))
                            .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: horizontalSizeClass == .regular ? 520 : .infinity)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 20)
                }
            }
            .navigationTitle(app.text("social.share.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .task(id: "\(selectedKind.rawValue)-\(blurText)-\(entry?.updatedAt.timeIntervalSince1970 ?? 0)") {
                renderCurrentCard()
            }
        }
    }

    @ViewBuilder
    private func cardPreview(cardWidth: CGFloat) -> some View {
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
                    watermark: app.text("social.share.watermark"),
                    innerPageWidth: max(280, cardWidth - 36)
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
        let exportContent = cardPreview(cardWidth: 360)
            .frame(width: 360)
            .padding(12)
            .background(Palette.canvas)
            .environment(\.colorScheme, .light)
            .environment(app)
        let renderer = ImageRenderer(content: exportContent)
        renderer.scale = 3.0
        renderedImage = renderer.uiImage
    }
}

struct WeekOutfitShareCard: View {
    let penguin: PenguinState
    let caption: String
    let watermark: String

    private var growthStage: PenguinGrowthStage {
        PenguinLeveling.progress(forXP: penguin.affectionXP).stage
    }

    var body: some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 24, leading: 20, bottom: 18, trailing: 20),
            grainOpacity: 0.055,
            seed: 41
        ) {
            VStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Palette.glacierSoft.opacity(0.85), Palette.butterSoft.opacity(0.65)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .inset(by: 4)
                                .strokeBorder(Palette.stitchLine.opacity(0.55), style: StrokeStyle(lineWidth: 1.1, dash: [5, 3.5]))
                        )
                        .frame(height: 224)

                    // Crisp static skeletal render (`animated: false`) so `ImageRenderer` captures Pip & outfits cleanly!
                    PenguinRigView(
                        state: .waving,
                        outfitSlots: penguin.outfit,
                        stage: growthStage,
                        size: 148,
                        isInteractive: false,
                        animated: false,
                        showGroundShadow: true,
                        showDieCutOutline: true
                    )
                }

                VStack(spacing: 5) {
                    Text(penguin.name)
                        .font(PeelTypography.pageTitle)
                        .foregroundStyle(Palette.ink)
                    Text(caption)
                        .font(PeelTypography.handwrittenNote)
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: 8) {
                    ForEach(0..<7, id: \.self) { idx in
                        let filled = idx < min(7, penguin.fedLog.count)
                        Circle()
                            .fill(filled ? Palette.fish : Palette.stitchLine.opacity(0.35))
                            .frame(width: 10, height: 10)
                            .overlay(
                                Circle()
                                    .strokeBorder(Palette.ink.opacity(0.12), lineWidth: 0.6)
                            )
                    }
                }
                .padding(.vertical, 2)

                stitchedWatermarkFooter(watermark)
            }
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: .lavender, width: 102, height: 21, rotationDegrees: -2.0)
                .offset(y: -10.5)
        }
    }
}

struct MoodJarShareCard: View {
    let records: [StickerJarRecord]
    let title: String
    let watermark: String

    var body: some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 24, leading: 20, bottom: 18, trailing: 20),
            grainOpacity: 0.055,
            seed: 57
        ) {
            VStack(spacing: 14) {
                Text(title)
                    .font(PeelTypography.sectionTitle)
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)

                VStack(spacing: 0) {
                    // Cozy cork jar lid
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Palette.woodWarm)
                        .frame(width: 112, height: 16)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Palette.woodDark.opacity(0.45), lineWidth: 1)
                        )
                        .zIndex(1)

                    ZStack {
                        RoundedRectangle(cornerRadius: 34, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Palette.glacierSoft.opacity(0.58), Palette.stickerWhite.opacity(0.75)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 34, style: .continuous)
                                    .strokeBorder(Palette.stitchLine.opacity(0.72), lineWidth: 1.6)
                            )
                            .frame(height: 236)

                        if records.isEmpty {
                            if let idleImg = UIImage(named: UIStickerAsset.penguinIdle.rawValue) {
                                Image(uiImage: idleImg)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 86, height: 86)
                            } else {
                                StickerImageView(asset: .penguinIdle, size: CGSize(width: 86, height: 86))
                            }
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 42), spacing: 8)], spacing: 8) {
                                ForEach(records.prefix(20)) { record in
                                    Group {
                                        if let img = UIImage(named: record.stickerId) {
                                            Image(uiImage: img)
                                                .resizable()
                                                .scaledToFit()
                                        } else {
                                            StickerArtwork(name: record.stickerId, label: "", tint: Palette.butterSoft)
                                        }
                                    }
                                    .frame(width: 40, height: 40)
                                    .rotationEffect(.radians(record.rotationRadians * 0.4))
                                    .shadow(color: Palette.shadow.opacity(0.14), radius: 2, x: 0, y: 1.5)
                                }
                            }
                            .padding(18)
                        }
                    }
                    .offset(y: -2)
                }

                stitchedWatermarkFooter(watermark)
            }
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: .butter, width: 102, height: 21, rotationDegrees: 1.6)
                .offset(y: -10.5)
        }
    }
}

struct JournalPageShareCard: View {
    let entry: JournalEntry
    let blurText: Bool
    let watermark: String
    var innerPageWidth: CGFloat = 320

    var body: some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 22, leading: 16, bottom: 16, trailing: 16),
            grainOpacity: 0.05,
            seed: 83
        ) {
            VStack(spacing: 12) {
                JournalPageRenderView(entry: entry, blurText: blurText, pageWidth: innerPageWidth)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Palette.stitchLine.opacity(0.62), lineWidth: 1)
                    )

                stitchedWatermarkFooter(watermark)
            }
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: .sageGrid, width: 102, height: 21, rotationDegrees: -1.8)
                .offset(y: -10.5)
        }
    }
}

private func stitchedWatermarkFooter(_ watermark: String) -> some View {
    VStack(spacing: 8) {
        Rectangle()
            .fill(Color.clear)
            .frame(height: 1)
            .overlay(
                Path { p in
                    p.move(to: .zero)
                    p.addLine(to: CGPoint(x: 400, y: 0))
                }
                .stroke(Palette.stitchLine.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .clipped()
            )
        Text(watermark)
            .font(PeelTypography.body(size: 11.5, weight: .semibold))
            .foregroundStyle(Palette.inkTertiary)
    }
}
