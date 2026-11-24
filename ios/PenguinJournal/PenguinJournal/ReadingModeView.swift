import PenguinCore
import SwiftUI

struct ReadingModeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    let entries: [JournalEntry]
    var notebookTitle: String = ""

    @State private var currentPage = 0
    @State private var showExport = false

    private var recordedEntries: [JournalEntry] {
        entries.filter(\.isRecorded).sorted { $0.entryDateKey < $1.entryDateKey }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if recordedEntries.isEmpty {
                    Spacer()
                    VStack(spacing: 14) {
                        StickerImageView(asset: .emptyJournal, size: CGSize(width: 96, height: 96))
                        Text(app.text("social.reading.empty"))
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(32)
                    Spacer()
                } else {
                    TabView(selection: $currentPage) {
                        ForEach(Array(recordedEntries.enumerated()), id: \.element.id) { index, entry in
                            ScrollView {
                                JournalPageRenderView(entry: entry, blurText: false, pageWidth: 340)
                                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .strokeBorder(Palette.line, lineWidth: 1)
                                    )
                                    .shadow(color: Palette.shadow.opacity(0.14), radius: 10, y: 5)
                                    .padding(.vertical, 12)
                            }
                            .tag(index)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))

                    HStack(spacing: 16) {
                        Button {
                            withAnimation {
                                currentPage = max(0, currentPage - 1)
                            }
                        } label: {
                            Label(app.text("social.reading.prev"), systemImage: "chevron.left")
                        }
                        .buttonStyle(PaperButtonStyle(role: .quiet))
                        .disabled(currentPage == 0)

                        Spacer()

                        Text(String(
                            format: app.text("social.reading.pageOf"),
                            locale: Locale(identifier: app.languageCode),
                            currentPage + 1,
                            recordedEntries.count
                        ))
                        .font(.system(.footnote, design: .rounded).weight(.semibold).monospacedDigit())
                        .foregroundStyle(Palette.inkSecondary)

                        Spacer()

                        Button {
                            withAnimation {
                                currentPage = min(recordedEntries.count - 1, currentPage + 1)
                            }
                        } label: {
                            Label(app.text("social.reading.next"), systemImage: "chevron.right")
                        }
                        .buttonStyle(PaperButtonStyle(role: .quiet))
                        .disabled(currentPage >= recordedEntries.count - 1)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
                }
            }
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle(notebookTitle.isEmpty ? app.text("social.reading.coverTitle") : notebookTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
                if !recordedEntries.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            showExport = true
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                }
            }
            .sheet(isPresented: $showExport) {
                let currentEntry = recordedEntries.indices.contains(currentPage) ? recordedEntries[currentPage] : nil
                ExportSheet(
                    entry: currentEntry,
                    notebookEntries: recordedEntries,
                    notebookTitle: notebookTitle.isEmpty ? app.text("social.reading.coverTitle") : notebookTitle
                )
            }
        }
    }
}
