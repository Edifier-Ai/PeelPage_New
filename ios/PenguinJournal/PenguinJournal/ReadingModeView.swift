import PenguinCore
import SwiftUI

struct ReadingModeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let entries: [JournalEntry]
    var notebookTitle: String = ""

    @State private var currentPage = 0
    @State private var showExport = false
    @State private var showShareCard = false

    private var quietMode: Bool { app.penguin.state.quietMode }

    private var recordedEntries: [JournalEntry] {
        entries.filter(\.isRecorded).sorted { a, b in
            if a.entryDateKey != b.entryDateKey {
                return a.entryDateKey < b.entryDateKey
            }
            return a.createdAt < b.createdAt
        }
    }

    private var currentEntry: JournalEntry? {
        recordedEntries.indices.contains(currentPage) ? recordedEntries[currentPage] : recordedEntries.first
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()

                if recordedEntries.isEmpty {
                    VStack {
                        Spacer()
                        DeckledPaperCard(
                            fill: Palette.paperCream,
                            padding: EdgeInsets(top: 28, leading: 24, bottom: 26, trailing: 24),
                            grainOpacity: 0.05,
                            seed: 29
                        ) {
                            VStack(spacing: 14) {
                                StickerImageView(asset: .emptyJournal, size: CGSize(width: 104, height: 104), tiltDegrees: -3)
                                Text(app.text("social.reading.empty"))
                                    .font(PeelTypography.body(size: 15))
                                    .foregroundStyle(Palette.inkSecondary)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: 340)
                        }
                        .overlay(alignment: .top) {
                            WashiTapeStrip(style: .sageGrid, width: 92, height: 20, rotationDegrees: -2)
                                .offset(y: -10)
                        }
                        .padding(.horizontal, 24)
                        Spacer()
                    }
                } else {
                    GeometryReader { geo in
                        let isRegular = horizontalSizeClass == .regular
                        let targetPageWidth = isRegular
                            ? min(540, max(360, geo.size.width - 88))
                            : min(372, max(300, geo.size.width - 32))

                        VStack(spacing: 10) {
                            TabView(selection: $currentPage) {
                                ForEach(Array(recordedEntries.enumerated()), id: \.element.id) { index, entry in
                                    ScrollView(showsIndicators: true) {
                                        VStack(spacing: 0) {
                                            JournalPageRenderView(
                                                entry: entry,
                                                blurText: false,
                                                pageWidth: targetPageWidth,
                                                languageCodeOverride: app.languageCode
                                            )
                                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                                    .strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 1)
                                            )
                                            .overlay(alignment: .top) {
                                                WashiTapeStrip(
                                                    style: index.isMultiple(of: 2) ? .sageGrid : .lavender,
                                                    width: 96,
                                                    height: 20,
                                                    rotationDegrees: index.isMultiple(of: 2) ? -1.8 : 1.6
                                                )
                                                .offset(y: -10)
                                            }
                                            .shadow(color: Palette.shadow.opacity(0.16), radius: 12, x: 0, y: 6)
                                            .padding(.top, 18)
                                            .padding(.bottom, 16)
                                        }
                                        .frame(maxWidth: .infinity)
                                    }
                                    .tag(index)
                                }
                            }
                            .tabViewStyle(.page(indexDisplayMode: .never))
                            .onChange(of: currentPage) { _, _ in
                                SoundPlayer.shared.playSFX(.pagePeel, quietMode: quietMode)
                            }

                            readingBottomControls
                                .frame(maxWidth: isRegular ? 560 : .infinity)
                                .padding(.horizontal, 20)
                                .padding(.bottom, 12)
                        }
                    }
                }
            }
            .navigationTitle(notebookTitle.isEmpty ? app.text("social.reading.coverTitle") : notebookTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
                if !recordedEntries.isEmpty {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button {
                            PeelHaptics.selection(quietMode: quietMode)
                            showShareCard = true
                        } label: {
                            Image(systemName: "sparkles.rectangle.stack")
                                .frame(minWidth: 40, minHeight: 44)
                        }
                        .accessibilityLabel(app.text("social.share.title"))

                        Button {
                            PeelHaptics.selection(quietMode: quietMode)
                            showExport = true
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .frame(minWidth: 40, minHeight: 44)
                        }
                        .accessibilityLabel(app.text("social.export.title"))
                    }
                }
            }
            .sheet(isPresented: $showShareCard) {
                if let entry = currentEntry {
                    ShareCardSheet(initialKind: .journalPage, entry: entry)
                }
            }
            .sheet(isPresented: $showExport) {
                ExportSheet(
                    entry: currentEntry,
                    notebookEntries: recordedEntries,
                    notebookTitle: notebookTitle.isEmpty ? app.text("social.reading.coverTitle") : notebookTitle
                )
            }
        }
    }

    private var readingBottomControls: some View {
        HStack(spacing: 12) {
            StitchedPillButton(role: .cream, compact: true) {
                PeelHaptics.soft(quietMode: quietMode)
                PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                    currentPage = max(0, currentPage - 1)
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .bold))
                    Text(app.text("social.reading.prev"))
                }
            }
            .disabled(currentPage == 0)
            .opacity(currentPage == 0 ? 0.45 : 1.0)

            Spacer(minLength: 6)

            Text(String(
                format: app.text("social.reading.pageOf"),
                locale: Locale(identifier: app.languageCode),
                currentPage + 1,
                recordedEntries.count
            ))
            .font(PeelTypography.fishDigits(size: 13.5, weight: .semibold))
            .foregroundStyle(Palette.inkSecondary)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Palette.paperCream.opacity(0.92), in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 0.9))

            Spacer(minLength: 6)

            StitchedPillButton(role: .cream, compact: true) {
                PeelHaptics.soft(quietMode: quietMode)
                PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                    currentPage = min(recordedEntries.count - 1, currentPage + 1)
                }
            } label: {
                HStack(spacing: 5) {
                    Text(app.text("social.reading.next"))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                }
            }
            .disabled(currentPage >= recordedEntries.count - 1)
            .opacity(currentPage >= recordedEntries.count - 1 ? 0.45 : 1.0)
        }
    }
}
