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
        .task(id: remoteSource) {
            downloaded = nil
            guard let url = remoteSource, let data = await StickerImageCache.shared.data(for: url),
                  !Task.isCancelled else { return }
            downloaded = UIImage(data: data)
        }
    }
}

actor StickerImageCache {
    static let shared = StickerImageCache()
    private let folder = URL.cachesDirectory.appending(path: "PeelPage-Stickers", directoryHint: .isDirectory)

    func data(for address: String) async -> Data? {
        guard let url = URL(string: address), url.scheme == "https", url.host != nil else { return nil }
        let key = SHA256.hash(data: Data(address.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = folder.appending(path: key)
        if let cached = try? Data(contentsOf: file) { return cached }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              let response = response as? HTTPURLResponse, response.statusCode == 200,
              data.count <= 12_000_000, UIImage(data: data) != nil else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return data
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
    let themeID: String

    var body: some View {
        ZStack {
            Canvas { context, size in
                let base: Color = themeID == "paper_kraft" ? Palette.kraft : Palette.paperCream
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))

                if themeID == "paper_sage_grid" {
                    var path = Path()
                    let step: CGFloat = 28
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
                    context.stroke(path, with: .color(Palette.waxSage.opacity(0.28)), lineWidth: 0.65)
                } else if themeID == "paper_polar_dots" {
                    let step: CGFloat = 22
                    var y: CGFloat = 16
                    while y < size.height {
                        var x: CGFloat = 16
                        while x < size.width {
                            let dot = Path(ellipseIn: CGRect(x: x, y: y, width: 2.8, height: 2.8))
                            context.fill(dot, with: .color(Palette.polar.opacity(0.42)))
                            x += step
                        }
                        y += step
                    }
                } else if themeID == "paper_kraft" {
                    var lines = Path()
                    let step: CGFloat = 30
                    var y: CGFloat = 28
                    while y < size.height {
                        lines.move(to: CGPoint(x: 0, y: y))
                        lines.addLine(to: CGPoint(x: size.width, y: y))
                        y += step
                    }
                    context.stroke(lines, with: .color(Palette.woodDark.opacity(0.14)), lineWidth: 0.6)
                } else {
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

            PaperGrainOverlay(opacity: themeID == "paper_kraft" ? 0.08 : 0.055)
        }
    }
}
