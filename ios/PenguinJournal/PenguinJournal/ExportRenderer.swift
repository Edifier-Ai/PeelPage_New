import CryptoKit
import PenguinCore
import SwiftData
import SwiftUI
import UIKit

struct JournalPageRenderView: View {
    let entry: JournalEntry
    var blurText: Bool = false
    var pageWidth: CGFloat = 360
    var languageCodeOverride: String? = nil

    private var refPageHeight: CGFloat {
        pageWidth * 1.38
    }

    private var effectiveLanguageCode: String {
        languageCodeOverride ?? PeelTypography.activeLanguageCode
    }

    private var localizedDateString: String {
        let parts = entry.entryDateKey.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return entry.entryDateKey }
        var comps = DateComponents()
        comps.year = parts[0]
        comps.month = parts[1]
        comps.day = parts[2]
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        guard let date = cal.date(from: comps) else { return entry.entryDateKey }
        return date.formatted(
            .dateTime.month(.abbreviated).day().year().locale(Locale(identifier: effectiveLanguageCode))
        )
    }

    private var decodedNSAttributedBody: NSAttributedString? {
        guard let data = entry.bodyRichData else { return nil }
        let decoded: NSAttributedString? = {
            if let rtf = try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            ), !rtf.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return rtf
            }
            if let rtfd = try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtfd],
                documentAttributes: nil
            ), !rtfd.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return rtfd
            }
            return nil
        }()
        guard let decoded else { return nil }
        let mutable = NSMutableAttributedString(attributedString: decoded)
        ComposerView.upgradeLegacyChecklists(in: mutable)
        let fullRange = NSRange(location: 0, length: mutable.length)
        let face = JournalTypeface(rawValue: entry.fontID) ?? .rounded
        var runs: [(NSRange, UIFontDescriptor.SymbolicTraits)] = []
        mutable.enumerateAttribute(.font, in: fullRange, options: []) { val, range, _ in
            let traits = (val as? UIFont)?.fontDescriptor.symbolicTraits.intersection([.traitBold, .traitItalic]) ?? []
            runs.append((range, traits))
        }
        let style = NSMutableParagraphStyle()
        style.lineSpacing = scaledLineSpacing
        style.paragraphSpacing = max(8, 12 * (pageWidth / 390.0))
        mutable.addAttribute(.paragraphStyle, value: style, range: fullRange)
        for (range, traits) in runs {
            let runFont = ComposerView.font(face: face, size: Double(scaledBodyFontSize), traits: traits)
            mutable.addAttribute(.font, value: runFont, range: range)
        }
        ComposerView.applyChecklistAttributes(to: mutable)
        return mutable
    }

    private var styledBodyAttributedString: AttributedString? {
        guard let nsAttr = decodedNSAttributedBody else { return nil }
        return try? AttributedString(nsAttr, including: \.uiKit)
    }

    /// Decodes `.rtf` first (matching `ComposerView.rtfData()`), falling back to `.rtfd` then `plainTextPreview`
    /// so entries > 180 characters never lose their body text!
    private var bodyText: String {
        if let nsAttr = decodedNSAttributedBody {
            let text = nsAttr.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        return entry.plainTextPreview
    }

    private var canvasItems: [CanvasItem] {
        CanvasDocument.decodeLongStrip(entry.canvasLayoutJSON)
            .removingLockedItems()
            .items
            .sorted { $0.zIndex < $1.zIndex }
    }

    private var scaledBodyFontSize: CGFloat {
        let ratio = pageWidth / 390.0
        return max(12.5, CGFloat(entry.fontSize) * ratio)
    }

    private var scaledLineSpacing: CGFloat {
        let ratio = pageWidth / 390.0
        return max(4.0, CGFloat(entry.lineSpacing) * ratio)
    }

    private var bodyFont: Font {
        let face = JournalTypeface(rawValue: entry.fontID) ?? .rounded
        if face != .rounded, let name = face.uiFontName, UIFont(name: name, size: scaledBodyFontSize) != nil {
            return .custom(name, size: scaledBodyFontSize)
        }
        return .system(size: scaledBodyFontSize, weight: .regular, design: .rounded)
    }

    /// Measures the WYSIWYG canvas region height (whose `y = 0` matches `ComposerView`'s `textView`/`host` origin!).
    private var measuredCanvasHeight: CGFloat {
        let horizontalInset: CGFloat = 19 * (pageWidth / 390.0)
        let contentWidth = max(120, pageWidth - horizontalInset * 2)

        var textBottom: CGFloat = 24
        let trimmedBody = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBody.isEmpty {
            let face = JournalTypeface(rawValue: entry.fontID) ?? .rounded
            let uiFont = ComposerView.font(face: face, size: Double(scaledBodyFontSize))
            let style = NSMutableParagraphStyle()
            style.lineSpacing = scaledLineSpacing
            style.paragraphSpacing = max(8, 12 * (pageWidth / 390.0))
            let bodyRect = (trimmedBody as NSString).boundingRect(
                with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: uiFont, .paragraphStyle: style],
                context: nil
            )
            textBottom = 10 + ceil(bodyRect.height) + 34
        }

        var lowestCollageBottom: CGFloat = 0
        for item in canvasItems {
            let w = max(36, pageWidth * CGFloat(item.widthRatio))
            let h = estimatedItemHeight(for: item, width: w)
            let rad = CGFloat(item.rotationDeg * .pi / 180)
            let extentHalfH = (abs(w * sin(rad)) + abs(h * cos(rad))) * 0.5
            let centerY = refPageHeight * CGFloat(item.y)
            lowestCollageBottom = max(lowestCollageBottom, centerY + extentHalfH + 28)
        }

        return max(refPageHeight * 0.88, max(textBottom, lowestCollageBottom))
    }

    private func estimatedItemHeight(for item: CanvasItem, width: CGFloat) -> CGFloat {
        if item.type == "polaroid_photo" || item.attachmentId != nil {
            if let attachmentID = item.attachmentId,
               let attachment = (entry.attachments ?? []).first(where: { $0.id.uuidString == attachmentID }) {
                let photoH = width / CGFloat(max(0.55, min(1.8, attachment.aspectRatio)))
                return photoH + 34
            }
            return width * 1.18
        }
        if FreeTextMetrics.isTextItem(item) {
            let scale = pageWidth / 390.0
            let defaultFace = JournalTypeface(rawValue: entry.fontID) ?? .rounded
            return FreeTextMetrics.measureHeight(
                for: item,
                width: width,
                defaultFace: defaultFace,
                defaultSize: entry.fontSize,
                placeholder: "",
                scale: scale
            )
        }
        if item.type == "washi_tape" || (item.stickerId?.hasPrefix("tape_") == true) {
            return max(16, width * 0.28)
        }
        return width
    }

    var body: some View {
        let canvasHeight = measuredCanvasHeight
        let horizontalBodyInset = max(14, 19 * (pageWidth / 390.0))
        ZStack(alignment: .topLeading) {
            PaperBackground(themeID: entry.paperThemeId)

            VStack(alignment: .leading, spacing: 0) {
                // Header placed ABOVE the canvas ZStack so CanvasItem.y aligns 100% WYSIWYG with EditorScreen!
                HStack(alignment: .center, spacing: 10) {
                    synchronousMoodStamp
                        .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(localizedDateString)
                            .font(PeelTypography.body(size: 12.5, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                        if !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(entry.title)
                                .font(PeelTypography.cardTitle)
                                .foregroundStyle(Palette.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .blur(radius: blurText ? 7 : 0)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 10)

                Rectangle()
                    .fill(Palette.stitchLine.opacity(0.38))
                    .frame(height: 0.8)
                    .padding(.horizontal, 20)

                ZStack(alignment: .topLeading) {
                    if let styled = styledBodyAttributedString,
                       !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(styled)
                            .lineSpacing(scaledLineSpacing)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, horizontalBodyInset)
                            .padding(.top, 10)
                            .blur(radius: blurText ? 7 : 0)
                    } else if !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(bodyText)
                            .font(bodyFont)
                            .lineSpacing(scaledLineSpacing)
                            .foregroundStyle(Palette.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, horizontalBodyInset)
                            .padding(.top, 10)
                            .blur(radius: blurText ? 7 : 0)
                    }

                    ForEach(canvasItems) { item in
                        canvasElement(item)
                    }
                }
                .frame(width: pageWidth, height: canvasHeight, alignment: .topLeading)
            }
        }
        .frame(width: pageWidth)
        .clipped()
    }

    @ViewBuilder
    private var synchronousMoodStamp: some View {
        if let img = UIImage(named: entry.moodStickerId) {
            Image(uiImage: img)
                .resizable()
                .scaledToFit()
                .shadow(color: Palette.shadow.opacity(0.14), radius: 2, x: 0, y: 1.5)
        } else {
            StickerArtwork(
                name: entry.moodStickerId,
                label: "",
                tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
            )
        }
    }

    @ViewBuilder
    private func canvasElement(_ item: CanvasItem) -> some View {
        let itemWidth = max(36, pageWidth * CGFloat(item.widthRatio))
        let posX = pageWidth * CGFloat(item.x)
        let posY = refPageHeight * CGFloat(item.y)

        Group {
            if let attachmentID = item.attachmentId,
               let attachment = (entry.attachments ?? []).first(where: { $0.id.uuidString == attachmentID }),
               let data = attachment.originalData ?? attachment.thumbnailData,
               let uiImage = UIImage(data: data) {
                polaroidElement(item: item, image: uiImage, aspectRatio: attachment.aspectRatio, width: itemWidth)
            } else if FreeTextMetrics.isTextItem(item) {
                freeTextElement(item: item, width: itemWidth)
            } else if let customImg = resolveCustomStickerImage(for: item) {
                Image(uiImage: customImg)
                    .resizable()
                    .scaledToFit()
                    .frame(width: itemWidth, height: itemWidth)
                    .shadow(color: Palette.shadow.opacity(0.18), radius: 4, x: 1, y: 2.5)
            } else if item.type == "washi_tape" || (item.stickerId?.hasPrefix("tape_") == true) {
                washiTapeElement(item: item, width: itemWidth)
            } else if let stickerID = item.stickerId, !stickerID.isEmpty {
                if let syncImage = resolveCatalogStickerImage(stickerID: stickerID, remoteURL: item.stickerImageURL) {
                    Image(uiImage: syncImage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: itemWidth, height: itemWidth)
                        .shadow(color: Palette.shadow.opacity(0.18), radius: 4, x: 1, y: 2.5)
                } else {
                    StickerArtwork(name: stickerID, label: stickerID, tint: Palette.lavenderSoft, source: item.stickerImageURL)
                        .frame(width: itemWidth, height: itemWidth)
                }
            }
        }
        .rotationEffect(.degrees(item.rotationDeg))
        .position(x: posX, y: posY)
    }

    private func polaroidElement(item: CanvasItem, image: UIImage, aspectRatio: Double, width: CGFloat) -> some View {
        let photoSideW = max(24, width - 14)
        let photoSideH = photoSideW / CGFloat(max(0.55, min(1.8, aspectRatio)))
        return VStack(spacing: 5) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: photoSideW, height: photoSideH)
                .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))

            if let caption = item.caption, !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(caption)
                    .font(PeelTypography.body(size: 9.5, weight: .medium))
                    .foregroundStyle(Color(red: 0.24, green: 0.20, blue: 0.18))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .blur(radius: blurText ? 5 : 0)
            } else {
                Spacer(minLength: 0)
                    .frame(height: max(10, width * 0.09))
            }
        }
        .padding(.top, 7)
        .padding(.horizontal, 7)
        .padding(.bottom, 7)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color(red: 0.992, green: 0.984, blue: 0.965))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(Color(red: 0.72, green: 0.64, blue: 0.54).opacity(0.48), lineWidth: 0.8)
        )
        .overlay(alignment: .top) {
            WashiTapeStrip(
                style: .sageGrid,
                width: max(40, width * 0.45),
                height: 15,
                rotationDegrees: -2.8
            )
            .offset(y: -7.5)
        }
        .shadow(color: Palette.shadow.opacity(0.20), radius: 5, x: 1.5, y: 3)
    }

    @ViewBuilder
    private func freeTextElement(item: CanvasItem, width: CGFloat) -> some View {
        let scale = pageWidth / 390.0
        let defaultFace = JournalTypeface(rawValue: entry.fontID) ?? .rounded
        let style = FreeTextBackdropStyle.resolved(for: item)
        let ink = FreeTextInkToken.resolved(for: item)
        let alignment = FreeTextAlignment.resolved(for: item)
        let insets = style.contentInsets(scale: scale)
        let uiFont = FreeTextMetrics.resolvedFont(
            for: item,
            defaultFace: defaultFace,
            defaultSize: entry.fontSize,
            scale: scale
        )
        let height = FreeTextMetrics.measureHeight(
            for: item,
            width: width,
            defaultFace: defaultFace,
            defaultSize: entry.fontSize,
            placeholder: "",
            scale: scale
        )
        let contentText = (item.caption ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let textBody = Text(contentText)
            .font(Font(uiFont))
            .lineSpacing(FreeTextMetrics.lineSpacing(scale: scale))
            .foregroundStyle(ink.swiftUIColor)
            .multilineTextAlignment(alignment.swiftUIAlignment)
            .fixedSize(horizontal: false, vertical: true)
            .blur(radius: blurText ? 5.5 : 0)
            .padding(.top, insets.top)
            .padding(.bottom, insets.bottom)
            .padding(.leading, insets.left)
            .padding(.trailing, insets.right)
            .frame(minWidth: width, maxWidth: width, minHeight: height, alignment: alignment.frameAlignment)

        switch style {
        case .plain:
            textBody
        case .paperCard:
            textBody
                .background(
                    RoundedRectangle(cornerRadius: 10 * scale, style: .continuous)
                        .fill(Palette.paperCream.opacity(0.96))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10 * scale, style: .continuous)
                        .strokeBorder(Palette.stitchLine.opacity(0.62), lineWidth: 0.9)
                )
                .shadow(color: Palette.shadow.opacity(0.16), radius: 4, x: 1, y: 2.5)
        case .tapeLabel:
            textBody
                .background(
                    RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                        .fill(Palette.sageSoft.opacity(0.86))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                        .strokeBorder(Palette.waxSage.opacity(0.35), lineWidth: 0.8)
                )
                .shadow(color: Palette.shadow.opacity(0.10), radius: 2.5, x: 0.5, y: 1.5)
        case .stickyButter:
            textBody
                .background(
                    RoundedRectangle(cornerRadius: 8 * scale, style: .continuous)
                        .fill(Palette.butterSoft)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8 * scale, style: .continuous)
                        .strokeBorder(Palette.stitchLine.opacity(0.58), lineWidth: 0.85)
                )
                .overlay(alignment: .top) {
                    WashiTapeStrip(
                        style: .lavender,
                        width: min(44 * scale, width * 0.36),
                        height: 12 * scale,
                        rotationDegrees: 1.8
                    )
                    .offset(y: -6 * scale)
                }
                .shadow(color: Palette.shadow.opacity(0.18), radius: 4.5, x: 1, y: 3)
        }
    }

    @ViewBuilder
    private func washiTapeElement(item: CanvasItem, width: CGFloat) -> some View {
        let height = max(16, width * 0.28)
        if let key = item.stickerId, key != "tape_sage_grid", let img = UIImage(named: key) {
            Image(uiImage: img)
                .resizable()
                .scaledToFit()
                .frame(width: width, height: height)
        } else {
            let style: WashiTapeStyle = (item.stickerId?.contains("lavender") == true) ? .lavender : .sageGrid
            WashiTapeStrip(style: style, width: width, height: height)
        }
    }

    @MainActor
    private func resolveCustomStickerImage(for item: CanvasItem) -> UIImage? {
        if let uri = item.stickerImageURL, uri.hasPrefix("local-custom://"),
           let img = EditorCustomStickerStore.shared.image(forURI: uri) {
            return img
        }
        if let stickerId = item.stickerId, stickerId.hasPrefix("custom_") {
            let customID = String(stickerId.dropFirst("custom_".count))
            if let found = EditorCustomStickerStore.shared.list().first(where: { $0.id == customID }) {
                return EditorCustomStickerStore.shared.image(for: found)
            }
            return EditorCustomStickerStore.shared.image(forURI: "local-custom://\(customID).png")
        }
        if item.type == "custom_sticker", let uri = item.stickerImageURL {
            return EditorCustomStickerStore.shared.image(forURI: uri)
        }
        return nil
    }

    private func resolveCatalogStickerImage(stickerID: String, remoteURL: String?) -> UIImage? {
        if let assetImg = UIImage(named: stickerID) {
            return assetImg
        }
        guard let address = remoteURL, !address.isEmpty else { return nil }
        let key = SHA256.hash(data: Data(address.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = URL.cachesDirectory
            .appending(path: "PeelPage-Stickers", directoryHint: .isDirectory)
            .appending(path: key)
        if let data = try? Data(contentsOf: file), let cached = UIImage(data: data) {
            return cached
        }
        return nil
    }
}

@MainActor
enum ExportRenderer {
    static func renderPageImage(entry: JournalEntry, app: AppModel, scale: CGFloat = 3.0) -> UIImage? {
        let view = JournalPageRenderView(
            entry: entry,
            blurText: false,
            pageWidth: 390,
            languageCodeOverride: app.languageCode
        )
        .environment(\.colorScheme, .light)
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

        let standardBounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: standardBounds)
        let pdfData = renderer.pdfData { ctx in
            for entry in recorded {
                guard let pageImage = renderPageImage(entry: entry, app: app, scale: 2.0) else { continue }
                let aspect = pageImage.size.width / max(1, pageImage.size.height)
                let margin: CGFloat = 36
                let contentW = standardBounds.width - margin * 2
                let proportionalH = ceil(contentW / max(0.05, aspect))
                let dynamicPageHeight = max(standardBounds.height, proportionalH + margin * 2)
                let currentPageBounds = CGRect(x: 0, y: 0, width: standardBounds.width, height: dynamicPageHeight)

                ctx.beginPage(withBounds: currentPageBounds, pageInfo: [:])
                UIColor(red: 0.980, green: 0.961, blue: 0.918, alpha: 1.0).setFill()
                ctx.fill(currentPageBounds)

                let insetBounds = currentPageBounds.insetBy(dx: margin, dy: margin)
                let drawRect: CGRect
                if proportionalH <= insetBounds.height {
                    drawRect = CGRect(
                        x: insetBounds.minX,
                        y: insetBounds.midY - proportionalH * 0.5,
                        width: contentW,
                        height: proportionalH
                    )
                } else {
                    drawRect = CGRect(
                        x: insetBounds.minX,
                        y: insetBounds.minY,
                        width: contentW,
                        height: proportionalH
                    )
                }
                pageImage.draw(in: drawRect)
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
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var entry: JournalEntry? = nil
    var notebookEntries: [JournalEntry] = []
    var notebookTitle: String = ""

    @State private var pagePNGURL: URL?
    @State private var notebookPDFURL: URL?
    @State private var isGeneratingPDF = false
    @State private var fallbackEntries: [JournalEntry] = []

    private var quietMode: Bool { app.penguin.state.quietMode }

    private var effectiveNotebookEntries: [JournalEntry] {
        let base = notebookEntries.isEmpty ? fallbackEntries : notebookEntries
        return base.filter(\.isRecorded)
    }

    private var targetSingleEntry: JournalEntry? {
        if let entry { return entry }
        return effectiveNotebookEntries.max { a, b in
            if a.entryDateKey != b.entryDateKey {
                return a.entryDateKey < b.entryDateKey
            }
            return a.updatedAt < b.updatedAt
        }
    }

    private var latestPageButtonTitle: String {
        let key = "social.export.latestPageImage"
        let localized = app.text(key)
        if localized != key { return localized }
        switch app.languageCode {
        case "zh": return "导出最新一页 (PNG)"
        case "ja": return "最新ページをPNG書き出し"
        case "ko": return "최신 페이지 PNG 내보내기"
        case "de": return "Letzte Seite als PNG"
        case "fr": return "Dernière page en PNG"
        case "es": return "Última página en PNG"
        default: return "Export Latest Page (PNG)"
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        if let pageEntry = targetSingleEntry {
                            let singleTitle = entry != nil ? app.text("social.export.pageImage") : latestPageButtonTitle
                            exportCard(
                                title: singleTitle,
                                tapeStyle: .sageGrid,
                                seed: 17,
                                isProTag: false
                            ) {
                                if let url = pagePNGURL {
                                    ShareLink(item: url) {
                                        Label(app.text("social.share.shareButton"), systemImage: "square.and.arrow.up")
                                            .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(StitchedPillButtonStyle(role: .primary, fullWidth: true))
                                } else {
                                    StitchedPillButton(
                                        singleTitle,
                                        role: .primary,
                                        fullWidth: true
                                    ) {
                                        PeelHaptics.soft(quietMode: quietMode)
                                        pagePNGURL = ExportRenderer.exportPagePNG(entry: pageEntry, app: app)
                                    }
                                }
                            }
                        }

                        exportCard(
                            title: app.text("social.export.notebookPDF"),
                            tapeStyle: .lavender,
                            seed: 31,
                            isProTag: !app.commerce.isPro
                        ) {
                            if !app.commerce.isPro {
                                StitchedPillButton(
                                    app.text("cloud.upgrade"),
                                    role: .primary,
                                    fullWidth: true,
                                    trailingSticker: UIStickerAsset.badgeProCrown.rawValue
                                ) {
                                    PeelHaptics.selection(quietMode: quietMode)
                                    dismiss()
                                    app.showPaywall = true
                                }
                            } else if effectiveNotebookEntries.isEmpty {
                                Text(app.text("social.export.emptyNotebook"))
                                    .font(PeelTypography.body(size: 13.5))
                                    .foregroundStyle(Palette.inkSecondary)
                            } else if let pdfURL = notebookPDFURL {
                                ShareLink(item: pdfURL) {
                                    Label(app.text("social.share.shareButton"), systemImage: "doc.richtext")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(StitchedPillButtonStyle(role: .sage, fullWidth: true))
                            } else {
                                StitchedPillButton(
                                    isGeneratingPDF ? app.text("social.export.generating") : app.text("social.export.notebookPDF"),
                                    role: .sage,
                                    fullWidth: true
                                ) {
                                    PeelHaptics.soft(quietMode: quietMode)
                                    isGeneratingPDF = true
                                    let resolvedTitle = notebookTitle.isEmpty ? app.text("social.reading.coverTitle") : notebookTitle
                                    notebookPDFURL = ExportRenderer.exportNotebookPDF(
                                        entries: effectiveNotebookEntries,
                                        title: resolvedTitle,
                                        app: app
                                    )
                                    isGeneratingPDF = false
                                }
                                .disabled(isGeneratingPDF)
                            }
                        }
                    }
                    .frame(maxWidth: horizontalSizeClass == .regular ? 540 : .infinity)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 24)
                }
            }
            .navigationTitle(app.text("social.export.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .onAppear {
                if notebookEntries.isEmpty {
                    fallbackEntries = (try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func exportCard<Action: View>(
        title: String,
        subtitle: String? = nil,
        tapeStyle: WashiTapeStyle,
        seed: Int,
        isProTag: Bool,
        @ViewBuilder action: @escaping () -> Action
    ) -> some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 20, leading: 18, bottom: 18, trailing: 18),
            grainOpacity: 0.05,
            seed: seed
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)
                    if isProTag {
                        HStack(spacing: 4) {
                            StickerImageView(asset: .badgeProCrown, size: CGSize(width: 15, height: 15))
                            Text(app.text("social.export.proBadge"))
                                .font(PeelTypography.body(size: 11.5, weight: .bold))
                                .foregroundStyle(Palette.lavender)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Palette.lavenderSoft, in: Capsule())
                    }
                    Spacer(minLength: 0)
                }

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(PeelTypography.body(size: 13.5))
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }

                action()
                    .padding(.top, 2)
            }
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: tapeStyle, width: 92, height: 20, rotationDegrees: seed.isMultiple(of: 2) ? 1.8 : -2.0)
                .offset(y: -10)
        }
    }
}
