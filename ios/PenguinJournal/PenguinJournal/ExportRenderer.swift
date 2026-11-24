import PenguinCore
import SwiftUI
import UIKit

struct JournalPageRenderView: View {
    let entry: JournalEntry
    var blurText: Bool = false
    var pageWidth: CGFloat = 360

    private var pageHeight: CGFloat {
        pageWidth * 1.38
    }

    private var bodyText: String {
        if let data = entry.bodyRichData,
           let attributed = try? NSAttributedString(
               data: data,
               options: [.documentType: NSAttributedString.DocumentType.rtfd],
               documentAttributes: nil
           ) {
            let text = attributed.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        return entry.plainTextPreview
    }

    private var canvasItems: [CanvasItem] {
        CanvasItem.decodeJSON(entry.canvasLayoutJSON)
            .removingLockedItems()
            .items
            .sorted { $0.zIndex < $1.zIndex }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            PaperBackground(themeID: entry.paperThemeId)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    StickerArtwork(name: entry.moodStickerId, label: "", tint: Color("butterSoft"))
                        .frame(width: 42, height: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.entryDateKey)
                            .font(.system(.caption, design: .rounded).weight(.semibold))
                            .foregroundStyle(Palette.inkSecondary)
                        if !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(entry.title)
                                .font(.system(.headline, design: .rounded).weight(.bold))
                                .foregroundStyle(Palette.ink)
                                .blur(radius: blurText ? 7 : 0)
                        }
                    }
                    Spacer()
                }

                if !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(bodyText)
                        .font(.system(size: 14, weight: .regular, design: .rounded))
                        .lineSpacing(5)
                        .foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .blur(radius: blurText ? 7 : 0)
                }

                Spacer(minLength: 0)
            }
            .padding(20)

            ForEach(canvasItems) { item in
                canvasElement(item)
            }
        }
        .frame(width: pageWidth, height: pageHeight)
        .clipped()
    }

    @ViewBuilder
    private func canvasElement(_ item: CanvasItem) -> some View {
        let itemWidth = max(36, pageWidth * item.widthRatio)
        let posX = pageWidth * item.x
        let posY = pageHeight * item.y

        Group {
            if let attachmentID = item.attachmentId,
               let attachment = (entry.attachments ?? []).first(where: { $0.id.uuidString == attachmentID }),
               let data = attachment.originalData ?? attachment.thumbnailData,
               let uiImage = UIImage(data: data) {
                VStack(spacing: 4) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: itemWidth, height: itemWidth / max(0.5, attachment.aspectRatio))
                        .clipped()
                    if let caption = item.caption, !caption.isEmpty {
                        Text(caption)
                            .font(.system(size: 9, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                            .blur(radius: blurText ? 5 : 0)
                    }
                }
                .padding(6)
                .background(Palette.stickerWhite)
                .shadow(color: Palette.shadow.opacity(0.18), radius: 4, y: 2)
            } else if let stickerID = item.stickerId, !stickerID.isEmpty {
                StickerArtwork(name: stickerID, label: "", tint: Color("lavenderSoft"), source: item.stickerImageURL)
                    .frame(width: itemWidth, height: itemWidth)
            }
        }
        .rotationEffect(.degrees(item.rotationDeg))
        .position(x: posX, y: posY)
    }
}

@MainActor
enum ExportRenderer {
    static func renderPageImage(entry: JournalEntry, app: AppModel, scale: CGFloat = 3.0) -> UIImage? {
        let view = JournalPageRenderView(entry: entry, blurText: false, pageWidth: 390)
            .environment(app)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return renderer.uiImage
    }

    static func exportPagePNG(entry: JournalEntry, app: AppModel) -> URL? {
        guard let image = renderPageImage(entry: entry, app: app, scale: 3.0),
              let data = image.pngData() else { return nil }
        let safeDate = entry.entryDateKey.isEmpty ? "page" : entry.entryDateKey
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PeelPage-\(safeDate)-\(UUID().uuidString.prefix(6)).png")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func exportNotebookPDF(entries: [JournalEntry], title: String, app: AppModel) -> URL? {
        let recorded = entries.filter(\.isRecorded).sorted { $0.entryDateKey < $1.entryDateKey }
        guard !recorded.isEmpty else { return nil }

        let pageBounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds)
        let pdfData = renderer.pdfData { ctx in
            for entry in recorded {
                ctx.beginPage()
                if let pageImage = renderPageImage(entry: entry, app: app, scale: 2.0) {
                    let insetBounds = pageBounds.insetBy(dx: 36, dy: 36)
                    let aspect = pageImage.size.width / max(1, pageImage.size.height)
                    var drawRect = insetBounds
                    if insetBounds.width / insetBounds.height > aspect {
                        let w = insetBounds.height * aspect
                        drawRect = CGRect(
                            x: insetBounds.midX - w / 2,
                            y: insetBounds.minY,
                            width: w,
                            height: insetBounds.height
                        )
                    } else {
                        let h = insetBounds.width / aspect
                        drawRect = CGRect(
                            x: insetBounds.minX,
                            y: insetBounds.midY - h / 2,
                            width: insetBounds.width,
                            height: h
                        )
                    }
                    pageImage.draw(in: drawRect)
                }
            }
        }

        let safeTitle = title.isEmpty ? "Notebook" : title.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PeelPage-\(safeTitle)-\(UUID().uuidString.prefix(6)).pdf")
        do {
            try pdfData.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}

struct ExportSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var entry: JournalEntry? = nil
    var notebookEntries: [JournalEntry] = []
    var notebookTitle: String = ""

    @State private var pagePNGURL: URL?
    @State private var notebookPDFURL: URL?
    @State private var isGeneratingPDF = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let entry {
                    exportRow(
                        title: app.text("social.export.pageImage"),
                        subtitle: app.text("social.export.pageImageDesc"),
                        isProTag: false
                    ) {
                        if let url = pagePNGURL {
                            ShareLink(item: url) {
                                Label(app.text("social.share.shareButton"), systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(PaperButtonStyle(role: .primary))
                        } else {
                            Button(app.text("social.export.pageImage")) {
                                pagePNGURL = ExportRenderer.exportPagePNG(entry: entry, app: app)
                            }
                            .buttonStyle(PaperButtonStyle(role: .primary))
                        }
                    }
                }

                exportRow(
                    title: app.text("social.export.notebookPDF"),
                    subtitle: app.text("social.export.notebookPDFDesc"),
                    isProTag: !app.commerce.isPro
                ) {
                    if !app.commerce.isPro {
                        Button(app.text("social.export.proBadge")) {
                            dismiss()
                            app.showPaywall = true
                        }
                        .buttonStyle(PaperButtonStyle(role: .primary))
                    } else if notebookEntries.filter(\.isRecorded).isEmpty {
                        Text(app.text("social.export.emptyNotebook"))
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
                    } else if let pdfURL = notebookPDFURL {
                        ShareLink(item: pdfURL) {
                            Label(app.text("social.share.shareButton"), systemImage: "doc.richtext")
                        }
                        .buttonStyle(PaperButtonStyle(role: .primary))
                    } else {
                        Button(isGeneratingPDF ? app.text("social.export.generating") : app.text("social.export.notebookPDF")) {
                            isGeneratingPDF = true
                            notebookPDFURL = ExportRenderer.exportNotebookPDF(
                                entries: notebookEntries,
                                title: notebookTitle,
                                app: app
                            )
                            isGeneratingPDF = false
                        }
                        .buttonStyle(PaperButtonStyle(role: .primary))
                        .disabled(isGeneratingPDF)
                    }
                }

                Spacer()
            }
            .padding(20)
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle(app.text("social.export.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
        }
    }

    private func exportRow<Action: View>(
        title: String,
        subtitle: String,
        isProTag: Bool,
        @ViewBuilder action: () -> Action
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Palette.ink)
                if isProTag {
                    Text(app.text("social.export.proBadge"))
                        .font(.system(.caption2, design: .rounded).weight(.bold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Palette.fish, in: Capsule())
                }
                Spacer()
            }
            Text(subtitle)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Palette.inkSecondary)
            action()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }
}
