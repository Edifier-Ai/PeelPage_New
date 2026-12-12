import CryptoKit
import SwiftUI
import UIKit

enum Palette {
    static let canvas = Color("bgCanvas")
    static let surface = Color("bgSurface")
    static let elevated = Color("bgElevated")
    static let stickerWhite = Color("stickerBorderWhite")
    static let ink = Color("inkPrimary")
    static let inkSecondary = Color("inkSecondary")
    static let inkTertiary = Color("inkTertiary")
    static let lavender = Color("accentLavender")
    static let sage = Color("accentSage")
    static let polar = Color("accentPolarBlue")
    static let fish = Color("accentFishGold")
    static let coral = Color("accentCoralSoft")
    static let line = Color("borderSubtle")
    static let shadow = Color("shadowWarm")
    static let kraft = Color("paperKraft")
    static let paperCream = Color("paperCream")
    static let woodWarm = Color("woodWarm")
    static let woodDark = Color("woodDark")
    static let penguinEyeInk = Color("penguinEyeInk")
    static let staticPaperInk = Color("staticPaperInk")
    static let woodWalnut = Color(red: 0.239, green: 0.180, blue: 0.129)
    static let stitchLine = Color("stitchLine")
    static let waxSage = Color("waxSage")
    static let cottageGlow = Color("cottageGlow")
    static let butterSoft = Color("butterSoft")
    static let lavenderSoft = Color("lavenderSoft")
    static let sageSoft = Color("sageSoft")
    static let glacierSoft = Color("glacierSoft")
}

enum UIStickerAsset: String, CaseIterable, Identifiable {
    case navJournal = "stk_nav_journal"
    case navCalendar = "stk_nav_calendar"
    case navComposePlus = "stk_nav_compose_plus"
    case navPenguinRoom = "stk_nav_penguin_room"
    case navMoreShelf = "stk_nav_more_shelf"
    case badgeStreak = "stk_badge_streak"
    case badgeFishCoin = "stk_badge_fish_coin"
    case badgeProCrown = "stk_badge_pro_crown"
    case badgeCloudSynced = "stk_badge_cloud_synced"
    case badgeCloudLocked = "stk_badge_cloud_locked"
    case toolFont = "stk_tool_font"
    case toolSticker = "stk_tool_sticker"
    case toolPhoto = "stk_tool_photo"
    case toolPaper = "stk_tool_paper"
    case toolPrompt = "stk_tool_prompt"
    case viewSticker = "stk_view_sticker"
    case viewPhoto = "stk_view_photo"
    case viewMood = "stk_view_mood"
    case shopStorefront = "stk_shop_storefront"
    case emptyJournal = "stk_empty_journal"
    case emptyShop = "stk_empty_shop"
    case penguinIdle = "stk_penguin_idle"

    var id: String { rawValue }

    var placeholderLabel: String {
        switch self {
        case .navJournal: return "日记"
        case .navCalendar: return "日历"
        case .navComposePlus: return "写一篇"
        case .navPenguinRoom: return "企鹅屋"
        case .navMoreShelf: return "书架"
        case .shopStorefront: return "市集"
        case .badgeFishCoin: return "小鱼干"
        case .badgeProCrown: return "PRO"
        case .toolSticker: return "贴纸"
        default:
            return rawValue.replacingOccurrences(of: "stk_", with: "").replacingOccurrences(of: "_", with: " ")
        }
    }

    var placeholderTint: Color {
        if rawValue.hasPrefix("stk_nav_") { return Color("lavenderSoft") }
        if rawValue.hasPrefix("stk_tool_") { return Color("sageSoft") }
        if rawValue.hasPrefix("stk_badge_") { return Color("butterSoft") }
        return Color("glacierSoft")
    }
}

struct StickerImageView: View {
    let asset: UIStickerAsset
    let size: CGSize
    var tiltDegrees: Double = 0

    var body: some View {
        artwork(name: asset.rawValue, label: asset.placeholderLabel, tint: asset.placeholderTint)
            .frame(width: size.width, height: size.height)
            .rotationEffect(.degrees(tiltDegrees))
    }

    @ViewBuilder
    static func artwork(name: String, label: String, tint: Color, size: CGSize, tilt: Double = 0) -> some View {
        StickerArtwork(name: name, label: label, tint: tint)
            .frame(width: size.width, height: size.height)
            .rotationEffect(.degrees(tilt))
    }

    private func artwork(name: String, label: String, tint: Color) -> some View {
        StickerArtwork(name: name, label: label, tint: tint)
    }
}

struct StickerArtwork: View {
    @Environment(AppModel.self) private var app
    let name: String
    let label: String
    let tint: Color
    var source: String? = nil
    var assetVersion: Int? = nil
    @State private var downloaded: UIImage?

    private var remoteSource: String? {
        if let source, !source.isEmpty { return source }
        let item = app.commerce.stickerItem(name)
        return item?.thumbnailURL.flatMap { $0.isEmpty ? nil : $0 } ?? item?.imageURL
    }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let radius = side * 0.28
            Group {
                if let uiImage = downloaded ?? UIImage(named: name) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(tint)
                            .overlay(
                                RoundedRectangle(cornerRadius: radius, style: .continuous)
                                    .strokeBorder(Palette.inkSecondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2.5]))
                            )
                        Text(label)
                            .font(.system(size: max(9, side * 0.22), weight: .semibold, design: .rounded))
                            .foregroundStyle(Palette.ink.opacity(0.75))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(3)
                    }
                    .padding(2.5)
                    .background(
                        RoundedRectangle(cornerRadius: side * 0.30, style: .continuous)
                            .fill(Palette.stickerWhite)
                            .shadow(color: Palette.shadow.opacity(0.12), radius: 3, x: 0, y: 1.5)
                    )
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
        }
        .task(id: "\(remoteSource ?? "")#v=\(assetVersion ?? 0)#s=\(app.commerce.snapshot)") {
            downloaded = nil
            guard let url = remoteSource,
                  let data = await StickerImageCache.shared.data(for: url, assetVersion: assetVersion),
                  !Task.isCancelled else { return }
            downloaded = UIImage(data: data)
        }
    }
}

actor StickerImageCache {
    static let shared = StickerImageCache()
    private let folder = URL.cachesDirectory.appending(path: "PeelPage-Stickers", directoryHint: .isDirectory)
    private let catalogCacheFile = URL.cachesDirectory.appending(path: "PeelPage-sticker-catalog.json")
    private var cachedURLVersions: [String: Int] = [:]
    private var lastCatalogModified: Date?

    private struct RawCatalogVersionRow: Decodable {
        struct RawItem: Decodable {
            var image_url: String?
            var thumbnail_url: String?
        }
        var asset_version: Int?
        var cover_image_url: String?
        var sticker_items: [RawItem]?
    }

    private func resolvedVersion(for address: String, explicitVersion: Int?) -> Int {
        if let explicitVersion, explicitVersion > 0 {
            return explicitVersion
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: catalogCacheFile.path)
        let modDate = attrs?[.modificationDate] as? Date
        if modDate != lastCatalogModified {
            lastCatalogModified = modDate
            var nextMap: [String: Int] = [:]
            if let data = try? Data(contentsOf: catalogCacheFile),
               let rows = try? JSONDecoder().decode([RawCatalogVersionRow].self, from: data) {
                for row in rows {
                    let version = max(1, row.asset_version ?? 1)
                    if let cover = row.cover_image_url, !cover.isEmpty {
                        nextMap[cover] = version
                    }
                    for item in row.sticker_items ?? [] {
                        if let img = item.image_url, !img.isEmpty {
                            nextMap[img] = version
                        }
                        if let thumb = item.thumbnail_url, !thumb.isEmpty {
                            nextMap[thumb] = version
                        }
                    }
                }
            }
            cachedURLVersions = nextMap
        }
        return cachedURLVersions[address] ?? 1
    }

    func data(for address: String, assetVersion: Int? = nil) async -> Data? {
        guard let url = URL(string: address), url.scheme == "https", url.host != nil else { return nil }
        let version = resolvedVersion(for: address, explicitVersion: assetVersion)
        let cacheKeyInput = "\(address)#asset_version=\(version)"
        let key = SHA256.hash(data: Data(cacheKeyInput.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = folder.appending(path: key)
        if let cached = try? Data(contentsOf: file) { return cached }
        var req = URLRequest(url: url)
        req.assumesHTTP3Capable = false
        guard let (data, response) = try? await CommerceService.performNetworkData(for: req, idempotent: true),
              let response = response as? HTTPURLResponse, response.statusCode == 200,
              data.count <= 12_000_000, UIImage(data: data) != nil else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return data
    }
}

struct StickerGearBadgeIcon: View {
    var side: CGFloat = 22
    var tiltDegrees: Double = -5

    var body: some View {
        Canvas { context, size in
            let w = min(size.width, size.height)
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let teeth = 6
            let outerR = w * 0.42
            let valleyR = w * 0.30
            let holeR = w * 0.13

            func gearPath(scale: CGFloat) -> Path {
                var path = Path()
                let totalSteps = teeth * 4
                let rOut = outerR * scale
                let rIn = valleyR * scale
                var pts: [CGPoint] = []
                pts.reserveCapacity(totalSteps)
                for step in 0..<totalSteps {
                    let frac = Double(step) / Double(totalSteps)
                    let angle = frac * .pi * 2.0 - .pi * 0.5
                    let phase = step % 4
                    let radius = (phase == 1 || phase == 2) ? rOut : rIn
                    let angleJitter = (phase == 1 ? -0.05 : (phase == 2 ? 0.05 : 0.0))
                    pts.append(CGPoint(
                        x: center.x + CGFloat(cos(angle + angleJitter)) * radius,
                        y: center.y + CGFloat(sin(angle + angleJitter)) * radius
                    ))
                }
                guard let first = pts.first, let last = pts.last else { return path }
                let startMid = CGPoint(x: (last.x + first.x) * 0.5, y: (last.y + first.y) * 0.5)
                path.move(to: startMid)
                for idx in 0..<pts.count {
                    let curr = pts[idx]
                    let next = pts[(idx + 1) % pts.count]
                    let mid = CGPoint(x: (curr.x + next.x) * 0.5, y: (curr.y + next.y) * 0.5)
                    path.addQuadCurve(to: mid, control: curr)
                }
                path.closeSubpath()
                return path
            }

            let dieCut = gearPath(scale: 1.13)
            context.fill(dieCut, with: .color(Palette.stickerWhite))

            let bodyGear = gearPath(scale: 0.96)
            context.fill(
                bodyGear,
                with: .linearGradient(
                    Gradient(colors: [Palette.sageSoft, Palette.waxSage]),
                    startPoint: CGPoint(x: center.x - outerR, y: center.y - outerR),
                    endPoint: CGPoint(x: center.x + outerR, y: center.y + outerR)
                )
            )
            context.stroke(
                bodyGear,
                with: .color(Palette.woodWalnut.opacity(0.88)),
                style: StrokeStyle(lineWidth: max(1.15, w * 0.058), lineCap: .round, lineJoin: .round)
            )

            let innerRing = Path(ellipseIn: CGRect(
                x: center.x - holeR * 1.65,
                y: center.y - holeR * 1.65,
                width: holeR * 3.3,
                height: holeR * 3.3
            ))
            context.fill(innerRing, with: .color(Palette.butterSoft))
            context.stroke(
                innerRing,
                with: .color(Palette.woodWalnut.opacity(0.75)),
                lineWidth: max(0.9, w * 0.042)
            )

            let rivet = Path(ellipseIn: CGRect(
                x: center.x - holeR * 0.78,
                y: center.y - holeR * 0.78,
                width: holeR * 1.56,
                height: holeR * 1.56
            ))
            context.fill(rivet, with: .color(Palette.paperCream))
        }
        .frame(width: side, height: side)
        .rotationEffect(.degrees(tiltDegrees))
        .shadow(color: Palette.shadow.opacity(0.18), radius: 2, x: 0, y: 1.2)
        .accessibilityHidden(true)
    }
}

struct StickerPressStyle: ButtonStyle {
    var selected: Bool = false
    var dimWhenIdle: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : (selected ? 1.08 : 1))
            .rotationEffect(.degrees(configuration.isPressed ? 0 : 0))
            .saturation(dimWhenIdle && !selected ? 0.55 : 1)
            .opacity(dimWhenIdle && !selected ? 0.72 : 1)
            .animation(
                PeelMotion.animation(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: PeelHaptics.isQuietMode),
                value: configuration.isPressed
            )
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed {
                    PeelHaptics.soft()
                }
            }
    }
}

struct StickerButton: View {
    let asset: UIStickerAsset
    var side: CGFloat = 32
    var selected: Bool = false
    var dimWhenIdle: Bool = false
    var tilt: Double = 0
    var label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            StickerImageView(asset: asset, size: CGSize(width: side, height: side), tiltDegrees: selected ? 0 : tilt)
        }
        .buttonStyle(StickerPressStyle(selected: selected, dimWhenIdle: dimWhenIdle))
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityLabel(label)
    }
}

struct EmptyStage: View {
    let asset: UIStickerAsset
    let title: String
    let bodyText: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            StickerImageView(asset: asset, size: CGSize(width: 102, height: 102), tiltDegrees: -2)
            Text(title)
                .font(PeelTypography.sectionTitle)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if !bodyText.isEmpty, bodyText != title {
                Text(bodyText)
                    .font(PeelTypography.body(size: 15))
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PaperButtonStyle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
    }
}

struct PaperButtonStyle: ButtonStyle {
    var role: ButtonRole = .primary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    enum ButtonRole { case primary, quiet, danger }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PeelTypography.body(size: 16.5, weight: .semibold))
            .foregroundStyle(foreground)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(background, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.line, lineWidth: role == .quiet ? 1 : 0))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.7), value: configuration.isPressed)
    }

    private var background: Color {
        switch role {
        case .primary:
            return colorScheme == .dark
                ? Color(red: 0.431, green: 0.361, blue: 0.600)
                : Color(red: 0.478, green: 0.408, blue: 0.667)
        case .quiet:
            return Palette.surface
        case .danger:
            return Color(red: 0.725, green: 0.353, blue: 0.306)
        }
    }

    private var foreground: Color {
        switch role {
        case .quiet: return Palette.ink
        default: return Palette.stickerWhite
        }
    }
}

struct SkeletonBlock: View {
    var height: CGFloat = 168
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(Palette.elevated)
            .frame(height: height)
            .opacity(pulse ? 0.55 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
    }
}

struct FishChip: View {
    let amount: Int
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 22, height: 22))
                Text("\(amount)")
                    .font(PeelTypography.fishDigits)
                    .foregroundStyle(Palette.ink)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 36)
            .background(Palette.paperCream, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.7), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .frame(minWidth: 44, minHeight: 44)
        .flightAnchor(.fishChip)
        .accessibilityLabel("\(amount)")
    }
}

struct PaperBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    let themeID: String

    static func lightBaseRGB(for themeID: String) -> (Double, Double, Double) {
        switch themeID {
        case "paper_kraft": return (0.859, 0.761, 0.620)
        case "paper_oat_ruled": return (0.973, 0.949, 0.902)
        case "paper_blush_floral": return (0.992, 0.957, 0.957)
        case "paper_glacier_lined": return (0.945, 0.969, 0.984)
        case "paper_botanical_herb": return (0.969, 0.961, 0.925)
        case "paper_lavender_dream": return (0.969, 0.953, 0.984)
        case "paper_starry_parchment": return (0.980, 0.953, 0.894)
        case "paper_honey_gingham": return (0.996, 0.984, 0.945)
        case "paper_airmail_vintage": return (0.980, 0.961, 0.918)
        case "paper_music_manuscript": return (0.980, 0.969, 0.941)
        case "paper_matcha_washi": return (0.949, 0.965, 0.933)
        default: return (0.980, 0.961, 0.918)
        }
    }

    private var baseFillColor: Color {
        if themeID == "paper_kraft" { return Palette.kraft }
        if themeID == "paper_cream_default" || themeID == "paper_sage_grid" || themeID == "paper_polar_dots" {
            return Palette.paperCream
        }
        if colorScheme == .dark {
            switch themeID {
            case "paper_oat_ruled": return Color(red: 0.149, green: 0.137, blue: 0.118)
            case "paper_blush_floral": return Color(red: 0.165, green: 0.129, blue: 0.137)
            case "paper_glacier_lined": return Color(red: 0.114, green: 0.145, blue: 0.169)
            case "paper_botanical_herb": return Color(red: 0.125, green: 0.145, blue: 0.125)
            case "paper_lavender_dream": return Color(red: 0.145, green: 0.129, blue: 0.169)
            case "paper_starry_parchment": return Color(red: 0.153, green: 0.137, blue: 0.114)
            case "paper_honey_gingham": return Color(red: 0.157, green: 0.145, blue: 0.118)
            case "paper_airmail_vintage": return Color(red: 0.145, green: 0.133, blue: 0.122)
            case "paper_music_manuscript": return Color(red: 0.141, green: 0.133, blue: 0.122)
            case "paper_matcha_washi": return Color(red: 0.118, green: 0.149, blue: 0.122)
            default: return Palette.paperCream
            }
        }
        let (r, g, b) = Self.lightBaseRGB(for: themeID)
        return Color(red: r, green: g, blue: b)
    }

    private var artAssetName: String? {
        PaperTheme(rawValue: themeID)?.artAssetName
    }

    private struct PaperArtSlices {
        let full: UIImage
        let top: UIImage
        let mid: UIImage
        let bottom: UIImage
        let aspect: CGFloat
    }

    @MainActor
    private static var sliceCache: [String: PaperArtSlices] = [:]

    @MainActor
    private static func resolvedSlices(named assetName: String) -> PaperArtSlices? {
        if let hit = sliceCache[assetName] { return hit }
        guard let img = UIImage(named: assetName), let cg = img.cgImage else { return nil }
        let pw = cg.width
        let ph = cg.height
        guard pw > 16, ph > 32 else { return nil }
        let topH = max(1, Int(Double(ph) * 0.28))
        let botH = max(1, Int(Double(ph) * 0.28))
        let midY = topH
        let midH = max(1, ph - topH - botH)
        guard let topCG = cg.cropping(to: CGRect(x: 0, y: 0, width: pw, height: topH)),
              let midCG = cg.cropping(to: CGRect(x: 0, y: midY, width: pw, height: midH)),
              let botCG = cg.cropping(to: CGRect(x: 0, y: ph - botH, width: pw, height: botH)) else {
            return nil
        }
        let slices = PaperArtSlices(
            full: img,
            top: UIImage(cgImage: topCG, scale: img.scale, orientation: img.imageOrientation),
            mid: UIImage(cgImage: midCG, scale: img.scale, orientation: img.imageOrientation),
            bottom: UIImage(cgImage: botCG, scale: img.scale, orientation: img.imageOrientation),
            aspect: CGFloat(ph) / CGFloat(pw)
        )
        sliceCache[assetName] = slices
        return slices
    }

    var body: some View {
        let isDark = (colorScheme == .dark)
        let slices = artAssetName.flatMap { Self.resolvedSlices(named: $0) }

        ZStack {
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(baseFillColor))

                if let slices, size.width > 4, size.height > 4 {
                    let fullPageH = size.width * slices.aspect
                    context.drawLayer { layer in
                        layer.opacity = isDark ? 0.36 : 0.96
                        if size.height < size.width * 0.92 {
                            // Thumbnail card: show top & bottom decorative corners together proportionally
                            let resolvedFull = context.resolve(Image(uiImage: slices.full))
                            let drawW = size.width
                            let drawH = max(size.height, drawW * 0.85)
                            layer.draw(resolvedFull, in: CGRect(x: 0, y: (size.height - drawH) * 0.5, width: drawW, height: drawH))
                        } else if size.height <= fullPageH * 1.08 {
                            let resolvedFull = context.resolve(Image(uiImage: slices.full))
                            layer.draw(resolvedFull, in: CGRect(origin: .zero, size: size))
                        } else {
                            // 3-Slice vertical layout: anchor top header & bottom footer corners, tile seamless side/center band
                            let capH = fullPageH * 0.28
                            let midBandH = max(48, fullPageH * 0.44)
                            let resolvedTop = context.resolve(Image(uiImage: slices.top))
                            let resolvedMid = context.resolve(Image(uiImage: slices.mid))
                            let resolvedBot = context.resolve(Image(uiImage: slices.bottom))

                            let midStart = capH
                            let midEnd = max(midStart, size.height - capH)
                            if midEnd > midStart {
                                layer.drawLayer { midLayer in
                                    midLayer.clip(to: Path(CGRect(x: 0, y: midStart, width: size.width, height: midEnd - midStart)))
                                    var y = midStart
                                    while y < midEnd {
                                        midLayer.draw(resolvedMid, in: CGRect(x: 0, y: y, width: size.width, height: midBandH))
                                        y += midBandH
                                    }
                                }
                            }
                            layer.draw(resolvedTop, in: CGRect(x: 0, y: 0, width: size.width, height: capH))
                            layer.draw(resolvedBot, in: CGRect(x: 0, y: size.height - capH, width: size.width, height: capH))
                        }
                    }
                }

                drawRulingPattern(in: &context, size: size, isDark: isDark)
            }

            PaperGrainOverlay(opacity: themeID == "paper_kraft" ? 0.08 : 0.05)
        }
    }

    private func drawRulingPattern(in context: inout GraphicsContext, size: CGSize, isDark: Bool) {
        switch themeID {
        case "paper_sage_grid", "paper_botanical_herb", "paper_matcha_washi":
            var path = Path()
            let step: CGFloat = themeID == "paper_sage_grid" ? 28 : 26
            var x: CGFloat = 0
            while x <= size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            var y: CGFloat = 0
            while y <= size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
            let strokeAlpha = themeID == "paper_sage_grid" ? 0.28 : (isDark ? 0.22 : 0.17)
            context.stroke(path, with: .color(Palette.waxSage.opacity(strokeAlpha)), lineWidth: 0.65)

        case "paper_polar_dots", "paper_blush_floral", "paper_starry_parchment":
            let step: CGFloat = 22
            let dotColor: Color = {
                if themeID == "paper_polar_dots" { return Palette.polar.opacity(0.42) }
                if themeID == "paper_blush_floral" { return Palette.coral.opacity(isDark ? 0.30 : 0.24) }
                return Palette.fish.opacity(isDark ? 0.32 : 0.28)
            }()
            var y: CGFloat = 16
            while y < size.height {
                var x: CGFloat = 16
                while x < size.width {
                    let dot = Path(ellipseIn: CGRect(x: x, y: y, width: 2.5, height: 2.5))
                    context.fill(dot, with: .color(dotColor))
                    x += step
                }
                y += step
            }

        case "paper_kraft", "paper_oat_ruled", "paper_glacier_lined", "paper_lavender_dream", "paper_airmail_vintage":
            var lines = Path()
            let step: CGFloat = 28
            var y: CGFloat = 28
            let insetX: CGFloat = themeID == "paper_airmail_vintage" ? min(22, size.width * 0.07) : 0
            while y < size.height {
                lines.move(to: CGPoint(x: insetX, y: y))
                lines.addLine(to: CGPoint(x: size.width - insetX, y: y))
                y += step
            }
            let lineColor: Color = {
                switch themeID {
                case "paper_kraft": return Palette.woodDark.opacity(0.14)
                case "paper_glacier_lined": return Palette.polar.opacity(isDark ? 0.26 : 0.22)
                case "paper_lavender_dream": return Palette.lavender.opacity(isDark ? 0.26 : 0.20)
                case "paper_airmail_vintage": return Palette.polar.opacity(isDark ? 0.24 : 0.18)
                default: return Palette.stitchLine.opacity(isDark ? 0.34 : 0.28)
                }
            }()
            context.stroke(lines, with: .color(lineColor), lineWidth: 0.65)

        case "paper_music_manuscript":
            var staves = Path()
            let staffGap: CGFloat = 5.5
            let groupStep: CGFloat = 52
            let marginX: CGFloat = min(20, size.width * 0.08)
            var yGroup: CGFloat = 26
            while yGroup + staffGap * 4 < size.height {
                for lineIdx in 0..<5 {
                    let ly = yGroup + CGFloat(lineIdx) * staffGap
                    staves.move(to: CGPoint(x: marginX, y: ly))
                    staves.addLine(to: CGPoint(x: size.width - marginX, y: ly))
                }
                yGroup += groupStep
            }
            context.stroke(staves, with: .color(Palette.stitchLine.opacity(isDark ? 0.26 : 0.22)), lineWidth: 0.55)

        case "paper_honey_gingham":
            let step: CGFloat = 24
            let inset: CGFloat = min(20, size.width * 0.08)
            var y: CGFloat = max(18, inset)
            while y < size.height - inset * 0.5 {
                var x: CGFloat = max(18, inset)
                while x < size.width - inset * 0.5 {
                    let dot = Path(ellipseIn: CGRect(x: x, y: y, width: 2.1, height: 2.1))
                    context.fill(dot, with: .color(Palette.stitchLine.opacity(isDark ? 0.28 : 0.26)))
                    x += step
                }
                y += step
            }

        default:
            // Warm cotton cream default (`paper_cream_default`): gentle tactile dot grid
            let step: CGFloat = 22
            var y: CGFloat = 16
            while y < size.height {
                var x: CGFloat = 16
                while x < size.width {
                    let dot = Path(ellipseIn: CGRect(x: x, y: y, width: 2.3, height: 2.3))
                    context.fill(dot, with: .color(Palette.stitchLine.opacity(0.42)))
                    x += step
                }
                y += step
            }
        }
    }
}
