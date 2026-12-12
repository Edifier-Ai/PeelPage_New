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

    private var scaleRatio: CGFloat {
        pageWidth / 390.0
    }

    private var composerInsetX: CGFloat {
        10.0 * scaleRatio
    }

    private var composerWidth: CGFloat {
        max(140, pageWidth - composerInsetX * 2)
    }

    private var refPageHeight: CGFloat {
        composerWidth * 1.38
    }

    // Matches EditorScreen's 10pt outer horizontal padding + ComposerView's 14pt container inset + 5pt lineFragmentPadding (332pt column on 390pt page).
    private var horizontalBodyInset: CGFloat {
        29.0 * scaleRatio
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

    private var measuredCanvasHeight: CGFloat {
        let contentWidth = max(100, pageWidth - horizontalBodyInset * 2)

        var textBottom: CGFloat = 24 * scaleRatio
        let trimmedBody = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBody.isEmpty {
            if let nsAttr = decodedNSAttributedBody {
                let bodyRect = nsAttr.boundingRect(
                    with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    context: nil
                )
                textBottom = 10 * scaleRatio + ceil(bodyRect.height) + 34 * scaleRatio
            } else {
                let face = JournalTypeface(rawValue: entry.fontID) ?? .rounded
                let uiFont = ComposerView.font(face: face, size: Double(scaledBodyFontSize))
                let style = NSMutableParagraphStyle()
                style.lineSpacing = scaledLineSpacing
                style.paragraphSpacing = max(8, 12 * scaleRatio)
                let bodyRect = (trimmedBody as NSString).boundingRect(
                    with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: [.font: uiFont, .paragraphStyle: style],
                    context: nil
                )
                textBottom = 10 * scaleRatio + ceil(bodyRect.height) + 34 * scaleRatio
            }
        }

        var lowestCollageBottom: CGFloat = 0
        for item in canvasItems {
            let w = max(36 * scaleRatio, composerWidth * CGFloat(item.widthRatio))
            let h = estimatedItemHeight(for: item, width: w)
            let rad = CGFloat(item.rotationDeg * .pi / 180)
            let extentHalfH = (abs(w * sin(rad)) + abs(h * cos(rad))) * 0.5
            let centerY = refPageHeight * CGFloat(item.y)
            lowestCollageBottom = max(lowestCollageBottom, centerY + extentHalfH + 28 * scaleRatio)
        }

        return max(refPageHeight * 0.88, max(textBottom, lowestCollageBottom))
    }

    private func estimatedItemHeight(for item: CanvasItem, width: CGFloat) -> CGFloat {
        if item.type == "polaroid_photo" || item.attachmentId != nil {
            return width * 1.18
        }
        if FreeTextMetrics.isTextItem(item) {
            let scale = scaleRatio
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
            return max(16 * scaleRatio, width * 0.28)
        }
        return width
    }

    var body: some View {
        let canvasHeight = measuredCanvasHeight
        ZStack(alignment: .topLeading) {
            PaperBackground(themeID: entry.paperThemeId)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 10 * scaleRatio) {
                    synchronousMoodStamp
                        .frame(width: 44 * scaleRatio, height: 44 * scaleRatio)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(localizedDateString)
                            .font(PeelTypography.body(size: 12.5 * scaleRatio, weight: .semibold))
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
                .padding(.horizontal, 20 * scaleRatio)
                .padding(.top, 18 * scaleRatio)
                .padding(.bottom, 10 * scaleRatio)

                Rectangle()
                    .fill(Palette.stitchLine.opacity(0.38))
                    .frame(height: 0.8)
                    .padding(.horizontal, 20 * scaleRatio)

                ZStack(alignment: .topLeading) {
                    if let styled = styledBodyAttributedString,
                       !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        // `decodedNSAttributedBody` already embeds `paragraphStyle.lineSpacing`; do not apply `.lineSpacing` twice.
                        Text(styled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, horizontalBodyInset)
                            .padding(.top, 10 * scaleRatio)
                            .blur(radius: blurText ? 7 : 0)
                    } else if !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(bodyText)
                            .font(bodyFont)
                            .lineSpacing(scaledLineSpacing)
                            .foregroundStyle(Palette.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, horizontalBodyInset)
                            .padding(.top, 10 * scaleRatio)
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
        let itemWidth = max(36 * scaleRatio, composerWidth * CGFloat(item.widthRatio))
        let posX = composerInsetX + composerWidth * CGFloat(item.x)
        let posY = refPageHeight * CGFloat(item.y)

        Group {
            if let attachmentID = item.attachmentId,
               let attachment = (entry.attachments ?? []).first(where: { $0.id.uuidString == attachmentID }),
               let data = attachment.originalData ?? attachment.thumbnailData,
               let uiImage = UIImage(data: data) {
                polaroidElement(item: item, image: uiImage, width: itemWidth)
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

    private func polaroidElement(item: CanvasItem, image: UIImage, width: CGFloat) -> some View {
        let cardHeight = width * 1.18
        let insetTop = 9.0 * scaleRatio
        let insetSide = 9.0 * scaleRatio
        let chinBottom = max(22.0 * scaleRatio, cardHeight * 0.16)
        let photoSideW = max(12, width - insetSide * 2)
        let photoSideH = max(12, cardHeight - insetTop - chinBottom)

        return VStack(spacing: 0) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: photoSideW, height: photoSideH)
                .clipShape(RoundedRectangle(cornerRadius: 2 * scaleRatio, style: .continuous))
                .padding(.top, insetTop)
                .padding(.horizontal, insetSide)

            Group {
                if let caption = item.caption, !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(caption)
                        .font(PeelTypography.body(size: 9.5 * scaleRatio, weight: .medium))
                        .foregroundStyle(Color(red: 0.24, green: 0.20, blue: 0.18))
                        .lineLimit(1)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, insetSide)
                        .blur(radius: blurText ? 5 : 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .frame(width: width, height: cardHeight)
        .background(
            RoundedRectangle(cornerRadius: 5 * scaleRatio, style: .continuous)
                .fill(Color(red: 0.992, green: 0.984, blue: 0.965))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5 * scaleRatio, style: .continuous)
                .strokeBorder(Color(red: 0.72, green: 0.64, blue: 0.54).opacity(0.48), lineWidth: 0.8)
        )
        .overlay(alignment: .top) {
            WashiTapeStrip(
                style: .sageGrid,
                width: max(52 * scaleRatio, width * 0.46),
                height: 19 * scaleRatio,
                rotationDegrees: -2.75
            )
            .offset(y: -8.7 * scaleRatio)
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
    private static let exportPageWidth: CGFloat = 390
    // Tile height kept well under Metal's 16,384px texture ceiling (1,200pt * 3x = 3,600px).
    private static let maxTileHeightPt: CGFloat = 1200
    private static let maxCompositePixelHeight: CGFloat = 32768

    static func paperBaseUIColor(for themeID: String) -> UIColor {
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        if themeID == "paper_kraft" {
            return UIColor(named: "paperKraft")?.resolvedColor(with: lightTraits)
                ?? UIColor(red: 0.859, green: 0.761, blue: 0.620, alpha: 1.0)
        }
        if themeID == "paper_cream_default" || themeID == "paper_sage_grid" || themeID == "paper_polar_dots" {
            return UIColor(named: "paperCream")?.resolvedColor(with: lightTraits)
                ?? UIColor(red: 0.980, green: 0.961, blue: 0.918, alpha: 1.0)
        }
        let (r, g, b) = PaperBackground.lightBaseRGB(for: themeID)
        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }

    static func entryContainsLockedPreviewStickers(_ entry: JournalEntry, app: AppModel) -> Bool {
        var owned = app.commerce.ownedStickerIDs()
        let quantities = app.commerce.ownedItemQuantities()
        let gachaOwned = GachaLocalStore.ownedIDs(userID: app.commerce.currentUserId)
        for item in app.commerce.items where item.id.hasPrefix("gacha_") && item.id != "gacha_antarctic_box" {
            if (quantities[item.id] ?? 0) > 0 || gachaOwned.contains(item.id) {
                owned.insert(EditorStickersSheet.resolvedGachaAssetKey(for: item))
            }
        }
        for custom in EditorCustomStickerStore.shared.list() {
            owned.insert("custom_\(custom.id)")
        }
        let doc = CanvasDocument.decodeLongStrip(entry.canvasLayoutJSON).clearingLocks(for: owned)
        return !doc.lockedItemIDs.isEmpty
    }

    private static func makeExportView(entry: JournalEntry, app: AppModel, pageWidth: CGFloat = exportPageWidth) -> some View {
        JournalPageRenderView(
            entry: entry,
            blurText: false,
            pageWidth: pageWidth,
            languageCodeOverride: app.languageCode
        )
        .environment(\.colorScheme, .light)
        .environment(app)
    }

    private static func measureExportPageHeight(entry: JournalEntry, app: AppModel, pageWidth: CGFloat = exportPageWidth) -> CGFloat {
        let root = makeExportView(entry: entry, app: app, pageWidth: pageWidth)
        let hostController = UIHostingController(rootView: root)
        let measured = hostController.sizeThatFits(in: CGSize(width: pageWidth, height: .greatestFiniteMagnitude))
        return max(ceil(pageWidth * 1.28), ceil(measured.height))
    }

    private static func renderPageSlice(
        entry: JournalEntry,
        app: AppModel,
        pageWidth: CGFloat,
        totalHeight: CGFloat,
        yOffset: CGFloat,
        sliceHeight: CGFloat,
        scale: CGFloat
    ) -> UIImage? {
        let baseColor = paperBaseUIColor(for: entry.paperThemeId)
        let sliceView = makeExportView(entry: entry, app: app, pageWidth: pageWidth)
            .frame(width: pageWidth, height: totalHeight, alignment: .topLeading)
            .offset(y: -yOffset)
            .frame(width: pageWidth, height: sliceHeight, alignment: .topLeading)
            .clipped()
            .background(Color(uiColor: baseColor))
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: sliceView)
        renderer.scale = scale
        renderer.isOpaque = true
        return renderer.uiImage
    }

    static func renderPageImage(entry: JournalEntry, app: AppModel, scale: CGFloat = 3.0) -> UIImage? {
        let totalHeight = measureExportPageHeight(entry: entry, app: app, pageWidth: exportPageWidth)
        guard totalHeight > 0 else { return nil }

        let effectiveScale = min(
            scale,
            max(1.5, floor((maxCompositePixelHeight / totalHeight) * 2.0) / 2.0)
        )

        if totalHeight <= maxTileHeightPt {
            return renderPageSlice(
                entry: entry,
                app: app,
                pageWidth: exportPageWidth,
                totalHeight: totalHeight,
                yOffset: 0,
                sliceHeight: totalHeight,
                scale: effectiveScale
            )
        }

        // Rasterize long strips in Metal-safe tiles and stitch inside a CPU CoreGraphics context.
        let format = UIGraphicsImageRendererFormat()
        format.scale = effectiveScale
        format.opaque = true
        let targetSize = CGSize(width: exportPageWidth, height: totalHeight)
        let baseColor = paperBaseUIColor(for: entry.paperThemeId)
        let compositeRenderer = UIGraphicsImageRenderer(size: targetSize, format: format)

        var allTilesSucceeded = true
        let image = compositeRenderer.image { ctx in
            baseColor.setFill()
            ctx.fill(CGRect(origin: .zero, size: targetSize))

            var yOffset: CGFloat = 0
            while yOffset < totalHeight {
                let sliceH = min(maxTileHeightPt, totalHeight - yOffset)
                autoreleasepool {
                    if let tile = renderPageSlice(
                        entry: entry,
                        app: app,
                        pageWidth: exportPageWidth,
                        totalHeight: totalHeight,
                        yOffset: yOffset,
                        sliceHeight: sliceH,
                        scale: effectiveScale
                    ) {
                        tile.draw(in: CGRect(x: 0, y: yOffset, width: exportPageWidth, height: sliceH))
                    } else {
                        allTilesSucceeded = false
                    }
                }
                yOffset += sliceH
            }
        }
        return allTilesSucceeded ? image : nil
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

        // Paginate strictly onto standard A4 sheets (595 x 842 pt) rather than creating oversized single-page strips.
        let standardBounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let margin: CGFloat = 36
        let insetBounds = standardBounds.insetBy(dx: margin, dy: margin)
        let contentW = insetBounds.width
        let scaleToPDF = contentW / exportPageWidth
        let a4SourceSliceHeight = floor(insetBounds.height / scaleToPDF)

        let renderer = UIGraphicsPDFRenderer(bounds: standardBounds)
        let pdfData = renderer.pdfData { ctx in
            for entry in recorded {
                let totalHeight = measureExportPageHeight(entry: entry, app: app, pageWidth: exportPageWidth)
                guard totalHeight > 0 else { continue }
                let paperFill = paperBaseUIColor(for: entry.paperThemeId)

                var yOffset: CGFloat = 0
                while yOffset < totalHeight {
                    let sliceH = min(a4SourceSliceHeight, totalHeight - yOffset)
                    var renderedSlice: UIImage?
                    autoreleasepool {
                        renderedSlice = renderPageSlice(
                            entry: entry,
                            app: app,
                            pageWidth: exportPageWidth,
                            totalHeight: totalHeight,
                            yOffset: yOffset,
                            sliceHeight: sliceH,
                            scale: 2.0
                        )
                    }
                    guard let sliceImage = renderedSlice else {
                        yOffset += sliceH
                        continue
                    }

                    ctx.beginPage(withBounds: standardBounds, pageInfo: [:])
                    paperFill.setFill()
                    ctx.fill(standardBounds)

                    let drawH = min(insetBounds.height, ceil(sliceH * scaleToPDF))
                    let drawRect = CGRect(
                        x: insetBounds.minX,
                        y: insetBounds.minY,
                        width: contentW,
                        height: drawH
                    )
                    sliceImage.draw(in: drawRect)
                    yOffset += sliceH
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
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var entry: JournalEntry? = nil
    var notebookEntries: [JournalEntry] = []
    var notebookTitle: String = ""

    private enum PendingLockedExport {
        case singlePage(JournalEntry)
        case notebookPDF
    }

    @State private var pagePNGURL: URL?
    @State private var notebookPDFURL: URL?
    @State private var isGeneratingPDF = false
    @State private var fallbackEntries: [JournalEntry] = []
    @State private var pendingLockedExport: PendingLockedExport?
    @State private var showLockedStickersNotice = false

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

    private var lockedNoticeTitle: String {
        let key = "social.export.lockedNoticeTitle"
        let localized = app.text(key)
        if localized != key { return localized }
        switch app.languageCode {
        case "zh": return "未拥有的试贴贴纸将被剔除"
        case "ja": return "試し貼りシールは除外されます"
        case "ko": return "미보유 스티커 제외 안내"
        case "de": return "Probe-Sticker werden entfernt"
        case "fr": return "Stickers d’essai exclus"
        case "es": return "Stickers de prueba excluidos"
        default: return "Preview stickers excluded"
        }
    }

    private var lockedNoticeConfirmTitle: String {
        let key = "social.export.lockedNoticeConfirm"
        let localized = app.text(key)
        if localized != key { return localized }
        switch app.languageCode {
        case "zh": return "剔除并导出"
        case "ja": return "除外して書き出す"
        case "ko": return "제외하고 내보내기"
        case "de": return "Ohne sie exportieren"
        case "fr": return "Exporter sans eux"
        case "es": return "Exportar sin ellos"
        default: return "Remove & Export"
        }
    }

    private func performSinglePageExport(_ pageEntry: JournalEntry) {
        pagePNGURL = ExportRenderer.exportPagePNG(entry: pageEntry, app: app)
    }

    private func performNotebookPDFExport() {
        isGeneratingPDF = true
        let resolvedTitle = notebookTitle.isEmpty ? app.text("social.reading.coverTitle") : notebookTitle
        notebookPDFURL = ExportRenderer.exportNotebookPDF(
            entries: effectiveNotebookEntries,
            title: resolvedTitle,
            app: app
        )
        isGeneratingPDF = false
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
                                        if ExportRenderer.entryContainsLockedPreviewStickers(pageEntry, app: app) {
                                            pendingLockedExport = .singlePage(pageEntry)
                                            showLockedStickersNotice = true
                                        } else {
                                            performSinglePageExport(pageEntry)
                                        }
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
                                    let hasLocked = effectiveNotebookEntries.contains {
                                        ExportRenderer.entryContainsLockedPreviewStickers($0, app: app)
                                    }
                                    if hasLocked {
                                        pendingLockedExport = .notebookPDF
                                        showLockedStickersNotice = true
                                    } else {
                                        performNotebookPDFExport()
                                    }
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
            .alert(lockedNoticeTitle, isPresented: $showLockedStickersNotice) {
                Button(app.text("common.cancel"), role: .cancel) {
                    pendingLockedExport = nil
                }
                Button(lockedNoticeConfirmTitle) {
                    let target = pendingLockedExport
                    pendingLockedExport = nil
                    switch target {
                    case .singlePage(let pageEntry):
                        performSinglePageExport(pageEntry)
                    case .notebookPDF:
                        performNotebookPDFExport()
                    case nil:
                        break
                    }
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
