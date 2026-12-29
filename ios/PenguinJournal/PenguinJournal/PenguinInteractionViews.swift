import PenguinCore
import SwiftUI

// MARK: - Fullness Tier Visual Helpers & Compact Cottage Dual-Progress Card

struct MiniStationeryProgressBar: View {
    @Environment(\.colorScheme) private var colorScheme

    let fraction: Double
    let tint: Color
    var useEnergizedGradient: Bool = false
    var height: CGFloat = 6.5

    var body: some View {
        let clamped = min(1.0, max(0.0, fraction))
        let isPlump = height >= 8.0
        let inset: CGFloat = isPlump ? 1.15 : 0.0

        GeometryReader { geo in
            let w = geo.size.width
            let innerMaxW = max(0, w - inset * 2)
            let innerH = max(3, height - inset * 2)
            let minPillW = isPlump ? min(innerMaxW, innerH * 1.55) : min(innerMaxW, innerH)
            let fillW = clamped <= 0 ? 0 : max(minPillW, innerMaxW * clamped)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Palette.ink.opacity(colorScheme == .dark ? (isPlump ? 0.26 : 0.18) : (isPlump ? 0.095 : 0.11)))
                    .overlay {
                        if isPlump {
                            Capsule()
                                .strokeBorder(
                                    Palette.woodDark.opacity(colorScheme == .dark ? 0.34 : 0.25),
                                    lineWidth: 0.85
                                )
                        }
                    }

                if fillW > 0 {
                    Capsule()
                        .fill(barFillGradient)
                        .frame(width: min(innerMaxW, fillW), height: innerH)
                        .overlay(alignment: .top) {
                            if isPlump {
                                Capsule()
                                    .fill(Color.white.opacity(colorScheme == .dark ? 0.24 : 0.38))
                                    .frame(height: max(1.8, innerH * 0.28))
                                    .padding(.horizontal, 2.5)
                                    .padding(.top, 0.9)
                            }
                        }
                        .padding(.leading, inset)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: clamped)
    }

    private var barFillGradient: LinearGradient {
        if useEnergizedGradient {
            return LinearGradient(
                colors: [
                    Palette.waxSage,
                    Color(red: 0.89, green: 0.67, blue: 0.26)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
        return LinearGradient(
            colors: [tint.opacity(0.88), tint],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}

enum PenguinFullnessTierStyle {
    static func barTint(for tier: PenguinFullnessTier) -> Color {
        switch tier {
        case .hungry: return Palette.coral
        case .peckish: return Palette.fish
        case .cozy: return Palette.waxSage
        case .energized: return Palette.waxSage
        }
    }

    static func dotTint(for tier: PenguinFullnessTier) -> Color {
        switch tier {
        case .hungry: return Palette.coral
        case .peckish: return Palette.fish
        case .cozy: return Palette.waxSage
        case .energized: return Palette.fish
        }
    }

    static func badgeFill(for tier: PenguinFullnessTier) -> Color {
        switch tier {
        case .hungry: return Palette.coral.opacity(0.22)
        case .peckish: return Palette.butterSoft.opacity(0.95)
        case .cozy: return Palette.sageSoft.opacity(0.95)
        case .energized: return Palette.butterSoft
        }
    }

    static func badgeStroke(for tier: PenguinFullnessTier) -> Color {
        switch tier {
        case .hungry: return Palette.coral.opacity(0.72)
        case .peckish: return Palette.fish.opacity(0.62)
        case .cozy: return Palette.waxSage.opacity(0.58)
        case .energized: return Color(red: 0.84, green: 0.62, blue: 0.22).opacity(0.82)
        }
    }
}

struct PenguinTierPillBadge: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var colorScheme
    let tier: PenguinFullnessTier
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 4.5) {
            if tier == .energized {
                StationerySparkleIcon(style: .gold, size: compact ? 11.5 : 13)
            } else {
                StationeryStatusDot(
                    color: PenguinFullnessTierStyle.dotTint(for: tier),
                    size: compact ? 6.5 : 7.5
                )
            }
            Text(app.text(tier.titleKey))
                .font(PeelTypography.body(size: compact ? 11 : 12, weight: .bold))
                .foregroundStyle(badgeForeground)
                .lineLimit(1)
        }
        .padding(.horizontal, compact ? 8 : 10)
        .padding(.vertical, compact ? 3 : 4.5)
        .background {
            if tier == .energized && colorScheme == .light {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 1.0, green: 0.957, blue: 0.816),
                                Color(red: 0.969, green: 0.890, blue: 0.659)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            } else {
                Capsule()
                    .fill(PenguinFullnessTierStyle.badgeFill(for: tier))
            }
        }
        .overlay(
            Capsule()
                .strokeBorder(PenguinFullnessTierStyle.badgeStroke(for: tier), lineWidth: 1.0)
        )
    }

    private var badgeForeground: Color {
        if tier == .energized && colorScheme == .light {
            return Color(red: 0.34, green: 0.22, blue: 0.07)
        }
        return Palette.ink
    }
}

private struct CottageLevelWaxSeal: View {
    let levelText: String
    let tier: PenguinFullnessTier
    var size: CGFloat = 38

    var body: some View {
        let seal = WaxSealShape(lobes: 12, waviness: 0.052)
        let palette = waxColors

        ZStack {
            seal
                .fill(
                    LinearGradient(
                        colors: [palette.top, palette.bottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    seal
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color.white.opacity(0.26),
                                    Color.clear
                                ],
                                center: .init(x: 0.30, y: 0.26),
                                startRadius: 1,
                                endRadius: size * 0.48
                            )
                        )
                }
                .overlay {
                    seal
                        .stroke(Color.black.opacity(0.18), lineWidth: 0.9)
                }

            Circle()
                .strokeBorder(Color.white.opacity(0.42), lineWidth: 1.1)
                .frame(width: size * 0.73, height: size * 0.73)

            Text(levelText)
                .font(PeelTypography.body(size: size * 0.31, weight: .bold))
                .foregroundStyle(Color(red: 0.992, green: 0.980, blue: 0.953))
                .lineLimit(1)
                .minimumScaleFactor(0.62)
                .shadow(color: Color.black.opacity(0.28), radius: 1, x: 0, y: 0.8)
                .padding(.horizontal, 4)
        }
        .frame(width: size, height: size)
        .shadow(color: Palette.shadow.opacity(0.22), radius: 3, x: 0, y: 1.5)
        .accessibilityHidden(true)
    }

    private var waxColors: (top: Color, bottom: Color) {
        if tier == .hungry {
            return (
                Color(red: 0.86, green: 0.47, blue: 0.41),
                Color(red: 0.67, green: 0.31, blue: 0.26)
            )
        }
        return (
            Color(red: 0.56, green: 0.70, blue: 0.52),
            Color(red: 0.37, green: 0.51, blue: 0.35)
        )
    }
}

struct CottageCompanionStatusCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var isCompactWidth: Bool = false
    var onOpenProfile: () -> Void

    @State private var hungryPulse = false

    private var progress: PenguinLevelProgress { app.penguin.levelProgress }
    private var hunger: Int { app.penguin.currentHunger }
    private var tier: PenguinFullnessTier { app.penguin.currentFullnessTier }
    private var quietMode: Bool { app.penguin.state.quietMode }

    var body: some View {
        Button {
            PeelHaptics.selection(quietMode: quietMode)
            onOpenProfile()
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                // Header row: Embossed Wax Seal Level Badge + Stage Title + Tier Pill + Tactile Chevron Circle
                HStack(spacing: isCompactWidth ? 7.5 : 9) {
                    CottageLevelWaxSeal(
                        levelText: app.format("penguin.level", progress.level),
                        tier: tier,
                        size: isCompactWidth ? 36 : 38
                    )

                    Text(app.text(progress.stage.titleKey))
                        .font(PeelTypography.body(size: isCompactWidth ? 15.5 : 16.5, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    PenguinTierPillBadge(tier: tier, compact: false)
                        .opacity(tier == .hungry && hungryPulse ? 0.74 : 1.0)

                    Spacer(minLength: 4)

                    StationeryChevronCircle(direction: .right, size: 26)
                }

                // Dual 10pt glossy stationery gauges aligned on shared columns
                Grid(alignment: .center, horizontalSpacing: isCompactWidth ? 8 : 10, verticalSpacing: 7.5) {
                    GridRow {
                        metricLabel(
                            iconName: UIStickerAsset.badgeFishCoin.rawValue,
                            title: app.text("penguin.hunger.label")
                        )

                        MiniStationeryProgressBar(
                            fraction: Double(hunger) / 100.0,
                            tint: PenguinFullnessTierStyle.barTint(for: tier),
                            useEnergizedGradient: tier == .energized,
                            height: 10
                        )

                        Text("\(hunger)/100")
                            .font(PeelTypography.fishDigits(size: 12.5, weight: .bold))
                            .foregroundStyle(tier == .hungry ? Palette.coral : Palette.ink.opacity(0.84))
                            .lineLimit(1)
                            .fixedSize()
                            .gridColumnAlignment(.trailing)
                    }

                    GridRow {
                        metricLabel(
                            iconName: "stk_deco_coral_heart",
                            title: app.text("penguin.affection.label")
                        )

                        MiniStationeryProgressBar(
                            fraction: progress.fraction,
                            tint: Palette.lavender,
                            height: 10
                        )

                        bondTrailingLabel
                            .lineLimit(1)
                            .fixedSize()
                            .gridColumnAlignment(.trailing)
                    }
                }
            }
            .padding(.horizontal, isCompactWidth ? 13 : 15)
            .padding(.vertical, 11.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(cardSurfaceFill)
                    PaperGrainOverlay(opacity: 0.048, seed: 29)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    RoundedRectangle(cornerRadius: 19, style: .continuous)
                        .inset(by: 1)
                        .strokeBorder(
                            Color.white.opacity(colorScheme == .dark ? 0.07 : 0.72),
                            lineWidth: 0.9
                        )
                    RoundedRectangle(cornerRadius: 15.5, style: .continuous)
                        .inset(by: 4.5)
                        .strokeBorder(
                            innerStitchColor,
                            style: StrokeStyle(lineWidth: 1.15, lineCap: .round, dash: [4.5, 3.2])
                        )
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(outerBorderColor, lineWidth: 1.5)
            )
            .overlay(alignment: .topLeading) {
                WashiTapeStrip(
                    style: tier == .hungry ? .coral : .sageGrid,
                    width: 58,
                    height: 13.5,
                    rotationDegrees: -2.2,
                    opacity: colorScheme == .dark ? 0.72 : 0.80
                )
                .offset(x: 20, y: -5.5)
                .allowsHitTesting(false)
            }
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.12), radius: 10, x: 0, y: 4)
            .shadow(color: Palette.shadow.opacity(colorScheme == .dark ? 0.24 : 0.16), radius: 2.5, x: 0, y: 1.5)
            .padding(.top, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(app.text("cottage.a11y.statusPill"))
        .onAppear {
            updateHungryPulse()
        }
        .onChange(of: tier) { _, _ in
            updateHungryPulse()
        }
    }

    private func metricLabel(iconName: String, title: String) -> some View {
        HStack(spacing: 5) {
            if let img = UIImage(named: iconName) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 17, height: 17)
            }
            Text(title)
                .font(PeelTypography.body(size: isCompactWidth ? 12.5 : 13, weight: .bold))
                .foregroundStyle(Palette.ink.opacity(0.88))
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .gridColumnAlignment(.leading)
    }

    private var cardSurfaceFill: Color {
        if colorScheme == .dark {
            return Color(red: 0.165, green: 0.153, blue: 0.140).opacity(0.96)
        }
        return Color(red: 0.992, green: 0.978, blue: 0.946).opacity(0.98)
    }

    private var innerStitchColor: Color {
        if colorScheme == .dark {
            return Palette.woodDark.opacity(0.36)
        }
        return Color(red: 0.56, green: 0.43, blue: 0.30).opacity(0.44)
    }

    private var outerBorderColor: Color {
        switch tier {
        case .hungry:
            return Palette.coral.opacity(0.80)
        case .energized:
            return colorScheme == .dark
                ? Palette.fish.opacity(0.62)
                : Color(red: 0.58, green: 0.40, blue: 0.18).opacity(0.56)
        case .peckish, .cozy:
            return colorScheme == .dark
                ? Palette.woodDark.opacity(0.48)
                : Color(red: 0.46, green: 0.32, blue: 0.20).opacity(0.48)
        }
    }

    @ViewBuilder
    private var bondTrailingLabel: some View {
        if progress.level >= PenguinLeveling.maxLevel {
            Text(app.text("penguin.level.max"))
                .font(PeelTypography.body(size: 12, weight: .bold))
                .foregroundStyle(Palette.inkSecondary)
        } else if progress.isCloseToLevelUp {
            Text(app.format("penguin.bond.nearNextShort", progress.remainingXP, progress.level + 1))
                .font(PeelTypography.body(size: 12, weight: .bold))
                .foregroundStyle(Palette.lavender)
        } else {
            Text("\(progress.currentInLevel)/\(progress.neededForNext)")
                .font(PeelTypography.fishDigits(size: 12.5, weight: .bold))
                .foregroundStyle(Palette.ink.opacity(0.84))
        }
    }

    private func updateHungryPulse() {
        guard tier == .hungry, !reduceMotion, !quietMode else {
            hungryPulse = false
            return
        }
        withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
            hungryPulse = true
        }
    }
}

// MARK: - PenguinStatusCard (V2 Stationery Companion Detail Card)

struct PenguinStatusCard: View {
    @Environment(AppModel.self) private var app
    var onOpenFeed: () -> Void
    var onOpenWardrobe: () -> Void

    @State private var showRename = false

    private var progress: PenguinLevelProgress { app.penguin.levelProgress }
    private var hunger: Int { app.penguin.currentHunger }
    private var mood: PenguinMood { app.penguin.currentMood }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(app.penguin.displayName)
                            .font(PeelTypography.sectionTitle)
                            .foregroundStyle(Palette.ink)
                        Button {
                            PeelHaptics.selection()
                            showRename = true
                        } label: {
                            Image(systemName: "pencil")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Palette.inkSecondary)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(app.text("penguin.rename.title"))
                    }
                    Text("\(app.format("penguin.level", progress.level)) · \(app.text(progress.stage.titleKey))")
                        .font(PeelTypography.body(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                }
                Spacer()
                Text(app.text(mood.titleKey))
                    .font(PeelTypography.body(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Palette.lavenderSoft, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.45), lineWidth: 0.8))
                    .foregroundStyle(Palette.ink)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(app.text("penguin.hunger.label"))
                        .font(PeelTypography.body(size: 13, weight: .semibold))
                    Spacer()
                    Text("\(hunger)/100")
                        .font(PeelTypography.fishDigits(size: 13, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                }
                ProgressView(value: Double(hunger), total: 100)
                    .tint(hunger < PenguinCare.hungryThreshold ? Palette.coral : Palette.waxSage)

                HStack {
                    Text(app.text("penguin.affection.label"))
                        .font(PeelTypography.body(size: 13, weight: .semibold))
                    Spacer()
                    if progress.level >= PenguinLeveling.maxLevel {
                        Text(app.text("penguin.level.max"))
                            .font(PeelTypography.body(size: 12.5, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                    } else {
                        Text("\(progress.currentInLevel)/\(progress.neededForNext) XP")
                            .font(PeelTypography.fishDigits(size: 13, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                ProgressView(value: progress.fraction, total: 1.0)
                    .tint(Palette.lavender)
            }

            HStack(spacing: 10) {
                StitchedPillButton(app.text("penguin.feed.open"), role: .primary, fullWidth: true, compact: true) {
                    onOpenFeed()
                }
                StitchedPillButton(app.text("penguin.wardrobe"), role: .cream, fullWidth: true, compact: true) {
                    onOpenWardrobe()
                }
            }
        }
        .padding(18)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Palette.paperCream)
                PaperGrainOverlay(opacity: 0.045, seed: 31)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1)
        )
        .shadow(color: Palette.shadow.opacity(0.10), radius: 8, y: 3)
        .sheet(isPresented: $showRename) {
            PenguinRenameSheet()
        }
    }
}

// MARK: - PenguinCottageProfileSheet (Tapped from Top Lv.X · Stage Pill)

struct PenguinCottageProfileSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var hasActiveFestival: Bool = false
    var onOpenFeed: () -> Void
    var onOpenWardrobe: () -> Void
    var onOpenShop: () -> Void
    var onOpenEvent: () -> Void

    @State private var showRename = false
    @State private var showShareOutfit = false

    private var progress: PenguinLevelProgress { app.penguin.levelProgress }
    private var hunger: Int { app.penguin.currentHunger }
    private var mood: PenguinMood { app.penguin.currentMood }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    DeckledPaperCard(fill: Palette.paperCream, seed: 19) {
                        VStack(spacing: 14) {
                            HStack(spacing: 14) {
                                PenguinRigView(
                                    state: PenguinAnimState.from(mood: mood),
                                    outfitSlots: app.penguin.state.outfit,
                                    stage: progress.stage,
                                    size: 92,
                                    isInteractive: false,
                                    animated: true,
                                    showGroundShadow: true
                                )

                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 4) {
                                        Text(app.penguin.displayName)
                                            .font(PeelTypography.pageTitle)
                                            .foregroundStyle(Palette.ink)
                                        Button {
                                            PeelHaptics.selection()
                                            showRename = true
                                        } label: {
                                            Image(systemName: "pencil")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(Palette.inkSecondary)
                                                .frame(minWidth: 44, minHeight: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(app.text("penguin.rename.title"))
                                    }

                                    HStack(spacing: 6) {
                                        Text("\(app.format("penguin.level", progress.level)) · \(app.text(progress.stage.titleKey))")
                                            .font(PeelTypography.body(size: 13, weight: .semibold))
                                            .foregroundStyle(Palette.inkSecondary)
                                        PenguinTierPillBadge(tier: app.penguin.currentFullnessTier, compact: true)
                                    }
                                }
                                Spacer(minLength: 0)
                            }

                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(app.text("penguin.hunger.label"))
                                        .font(PeelTypography.body(size: 13.5, weight: .semibold))
                                    Spacer()
                                    Text("\(hunger)/100")
                                        .font(PeelTypography.fishDigits(size: 13, weight: .medium))
                                        .foregroundStyle(Palette.inkSecondary)
                                }
                                MiniStationeryProgressBar(
                                    fraction: Double(hunger) / 100.0,
                                    tint: PenguinFullnessTierStyle.barTint(for: app.penguin.currentFullnessTier),
                                    useEnergizedGradient: app.penguin.currentFullnessTier == .energized,
                                    height: 7.5
                                )

                                HStack {
                                    Text(app.text("penguin.affection.label"))
                                        .font(PeelTypography.body(size: 13.5, weight: .semibold))
                                    Spacer()
                                    if progress.level >= PenguinLeveling.maxLevel {
                                        Text(app.text("penguin.level.max"))
                                            .font(PeelTypography.body(size: 13, weight: .semibold))
                                            .foregroundStyle(Palette.inkSecondary)
                                    } else if progress.isCloseToLevelUp {
                                        Text(app.format("penguin.bond.nearNextShort", progress.remainingXP, progress.level + 1))
                                            .font(PeelTypography.body(size: 12.5, weight: .bold))
                                            .foregroundStyle(Palette.lavender)
                                    } else {
                                        Text("\(progress.currentInLevel)/\(progress.neededForNext) XP")
                                            .font(PeelTypography.fishDigits(size: 13, weight: .medium))
                                            .foregroundStyle(Palette.inkSecondary)
                                    }
                                }
                                MiniStationeryProgressBar(
                                    fraction: progress.fraction,
                                    tint: Palette.lavender,
                                    height: 7.5
                                )

                                HStack(alignment: .top, spacing: 6) {
                                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                                        if app.penguin.currentFullnessTier == .energized {
                                            StationerySparkleIcon(style: .gold, size: 12.5)
                                        }
                                        Text(app.penguin.currentFullnessTier == .energized
                                             ? app.text("penguin.tier.energizedBuffShort")
                                             : app.text("penguin.tier.feedToEnergizeShort"))
                                            .font(PeelTypography.body(size: 11.5, weight: .semibold))
                                            .foregroundStyle(Palette.inkSecondary)
                                            .lineLimit(2)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 6)
                                    if progress.level < PenguinLeveling.maxLevel {
                                        Text(app.format("penguin.bond.nextGiftShort", progress.level + 1, PenguinCare.levelUpGiftBaseFish))
                                            .font(PeelTypography.body(size: 11.5, weight: .semibold))
                                            .foregroundStyle(Palette.waxSage)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        WashiTapeStrip(style: .sageGrid, width: 72, height: 20, rotationDegrees: 28)
                            .offset(x: 10, y: -6)
                            .allowsHitTesting(false)
                    }

                    // Quiet mode switch (single-line crisp primary title)
                    HStack(spacing: 12) {
                        Text(app.text("cottage.profile.quietMode"))
                            .font(PeelTypography.cardTitle)
                            .foregroundStyle(Palette.ink)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { app.penguin.state.quietMode },
                            set: { enabled in
                                app.penguin.setQuietMode(enabled)
                                SoundPlayer.shared.syncQuietMode(enabled)
                            }
                        ))
                        .labelsHidden()
                        .tint(Palette.waxSage)
                    }
                    .padding(16)
                    .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1)
                    )

                    // Quick shortcuts
                    HStack(spacing: 10) {
                        StitchedPillButton(app.text("shopv2.stallTitle"), role: .warm, fullWidth: true, compact: true) {
                            dismiss()
                            onOpenShop()
                        }
                        if hasActiveFestival {
                            StitchedPillButton(app.text("world.cottage.event"), role: .sage, fullWidth: true, compact: true) {
                                dismiss()
                                onOpenEvent()
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        StitchedPillButton(app.text("cottage.charm.feed"), role: .primary, fullWidth: true, compact: true) {
                            dismiss()
                            onOpenFeed()
                        }
                        StitchedPillButton(app.text("cottage.charm.dressUp"), role: .cream, fullWidth: true, compact: true) {
                            dismiss()
                            onOpenWardrobe()
                        }
                    }

                    StitchedPillButton(role: .warm, fullWidth: true, compact: true) {
                        PeelHaptics.soft(quietMode: app.penguin.state.quietMode)
                        showShareOutfit = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.subheadline.weight(.semibold))
                            Text(app.text("cottage.profile.shareOutfit"))
                        }
                    }
                }
                .padding(20)
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("cottage.profile.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .sheet(isPresented: $showRename) {
                PenguinRenameSheet()
            }
            .sheet(isPresented: $showShareOutfit) {
                ShareCardSheet(initialKind: .weekOutfit)
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - PenguinRenameSheet

struct PenguinRenameSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    PenguinRigView(
                        state: .waving,
                        outfitSlots: app.penguin.state.outfit,
                        stage: app.penguin.levelProgress.stage,
                        size: 74,
                        isInteractive: false,
                        animated: true,
                        showGroundShadow: false
                    )
                    Text(app.text("penguin.rename.prompt"))
                        .font(PeelTypography.body)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }

                TextField(app.text("penguin.onboarding.namePlaceholder"), text: $draft)
                    .font(PeelTypography.cardTitle)
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                    .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Palette.stitchLine.opacity(0.75), lineWidth: 1)
                    )

                StitchedPillButton(app.text("penguin.rename.save"), role: .primary, fullWidth: true) {
                    let cleaned = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cleaned.isEmpty else { return }
                    PeelHaptics.celebrate(quietMode: app.penguin.state.quietMode)
                    app.penguin.rename(cleaned)
                    dismiss()
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()
            }
            .padding(20)
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("penguin.rename.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .onAppear {
                draft = app.penguin.displayName
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - PenguinFeedSheet (With Parabolic Flying Snack -> Chewing Skeletal Pip!)

struct PenguinFeedSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var onFed: ((ShopItem, PenguinFeedResult) -> Void)? = nil

    @State private var activeAnimState: PenguinAnimState = .idle
    @State private var reactionLine: String?
    @State private var isFeeding = false
    @State private var chewImpulseToken = 0
    @State private var resetPoseTask: Task<Void, Never>?
    @State private var toastResetTask: Task<Void, Never>?
    @State private var sheetFlights = FlightCoordinator()
    @State private var feedParticles: [FeedCelebrationParticle] = []
    @State private var floatingGainToast: FeedFloatingGainToast?
    @State private var showLedger = false
    @State private var showMembership = false
    @State private var levelUpGiftContext: LevelUpGiftContext?

    private var foods: [ShopItem] {
        app.commerce.items
            .filter { $0.kind == .food && ($0.isAvailable || app.commerce.quantity(of: $0.id) > 0) }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    var body: some View {
        let _ = app.commerce.snapshot
        NavigationStack {
            ZStack {
                ScrollView {
                    VStack(spacing: 14) {
                        feedBalanceHeaderBar
                        pipFeedStage
                        ForEach(foods) { item in
                            foodRow(item)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
                .background {
                    Palette.canvas
                        .overlay(PaperGrainOverlay(opacity: 0.05))
                        .ignoresSafeArea()
                }

                // Local flight overlay so snacks visibly soar right into Pip's mouth inside the sheet!
                PeelFlightOverlay(coordinator: sheetFlights)
            }
            .coordinateSpace(name: PeelFlightSpace.name)
            .onPreferenceChange(FlightAnchorPreferenceKey.self) { anchors in
                sheetFlights.registerAnchors(anchors)
            }
            .navigationTitle(app.text("penguin.feed.open"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .sheet(isPresented: $showLedger) {
                FishLedgerView()
            }
            .sheet(isPresented: $showMembership) {
                PaywallView()
            }
            .sheet(item: $levelUpGiftContext, onDismiss: {
                if let nextLv = app.penguin.nextPendingGiftLevel {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        levelUpGiftContext = LevelUpGiftContext(level: nextLv)
                    }
                }
            }) { ctx in
                PenguinLevelUpGiftSheet(context: ctx)
            }
            .onAppear {
                activeAnimState = PenguinAnimState.from(mood: app.penguin.currentMood)
            }
            .onDisappear {
                resetPoseTask?.cancel()
                toastResetTask?.cancel()
            }
        }
    }

    private var feedBalanceHeaderBar: some View {
        HStack(spacing: 10) {
            Text(app.text("cottage.balanceLabel"))
                .font(PeelTypography.body(size: 13.5, weight: .semibold))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)

            Spacer(minLength: 8)

            FishChip(amount: app.commerce.balance) {
                showLedger = true
            }
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Palette.paperCream.opacity(0.92), in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1))
    }

    private var pipFeedStage: some View {
        DeckledPaperCard(fill: Palette.paperCream, padding: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16), seed: 23) {
            VStack(spacing: 10) {
                if let reactionLine {
                    PenguinStorySpeechBubble(text: reactionLine)
                        .transition(.scale(scale: 0.88, anchor: .bottom).combined(with: .opacity))
                }

                ZStack {
                    Ellipse()
                        .fill(Palette.sageSoft.opacity(0.75))
                        .frame(width: 144, height: 34)
                        .offset(y: 48)

                    PenguinRigView(
                        state: activeAnimState,
                        outfitSlots: app.penguin.state.outfit,
                        stage: app.penguin.levelProgress.stage,
                        size: 132,
                        isInteractive: false,
                        animated: true,
                        showGroundShadow: true,
                        impulseToken: chewImpulseToken,
                        squashImpulse: -1.4
                    )
                    .overlay {
                        Color.clear
                            .frame(width: 20, height: 20)
                            .offset(y: -18)
                            .flightAnchor(.penguinMouth)
                    }

                    // Hand-drawn coral heart & gold star particles rising gently above Pip
                    ForEach(feedParticles) { particle in
                        FeedCelebrationParticleView(particle: particle)
                            .allowsHitTesting(false)
                    }

                    // "+Hunger / +XP" floating stationery pill toast near Pip
                    if let toast = floatingGainToast {
                        FeedGainPillToastView(
                            text: toast.text,
                            animateFloat: !reduceMotion && !quietMode
                        )
                        .id(toast.id)
                        .offset(y: -56)
                        .transition(.scale(scale: 0.86).combined(with: .opacity))
                        .allowsHitTesting(false)
                    }
                }

                HStack(spacing: 8) {
                    Text(app.format("penguin.hunger.value", app.penguin.currentHunger))
                        .font(PeelTypography.body(size: 13.5, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                    Text("·")
                        .foregroundStyle(Palette.inkTertiary)
                    Text(app.format("cottage.feed.tapToToss", app.penguin.displayName))
                        .font(PeelTypography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }

                ProgressView(value: Double(app.penguin.currentHunger), total: 100)
                    .tint(app.penguin.currentHunger < PenguinCare.hungryThreshold ? Palette.coral : Palette.waxSage)
                    .padding(.horizontal, 8)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func foodRow(_ item: ShopItem) -> some View {
        let owned = app.commerce.quantity(of: item.id)
        let quote = app.commerce.quote(for: item, quantity: 1)
        let canUse = owned > 0 || quote.canPurchase
        let meta = PenguinFoodMetadata.parse(from: item.metadataJSON)
        let anchorID = FlightAnchorID.custom("feed.item.\(item.id)")

        return HStack(spacing: 12) {
            StickerArtwork(name: item.assetKey, label: item.title(language: app.languageCode), tint: Palette.butterSoft)
                .frame(width: 56, height: 56)
                .flightAnchor(anchorID)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title(language: app.languageCode))
                    .font(PeelTypography.cardTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                Text("+\(meta.hungerGain) \(app.text("penguin.hunger.short")) · +\(meta.affectionGain) XP")
                    .font(PeelTypography.body(size: 11.5, weight: .semibold))
                    .foregroundStyle(Palette.waxSage)
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            StitchedPillButton(role: canUse ? .primary : .cream, compact: true) {
                feedItem(item, owned: owned, quote: quote, sourceAnchor: anchorID)
            } label: {
                if owned > 0 {
                    Text(app.format("penguin.feed.useOwned", owned))
                } else {
                    HStack(spacing: 4) {
                        StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 16, height: 16))
                        Text("\(quote.totalPrice)")
                            .font(PeelTypography.fishDigits(size: 14, weight: .bold))
                    }
                }
            }
            .disabled(isFeeding)
            .opacity(canUse ? 1.0 : 0.72)
        }
        .padding(12)
        .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1)
        )
        .shadow(color: Palette.shadow.opacity(0.08), radius: 5, y: 2)
    }

    private func feedItem(_ item: ShopItem, owned: Int, quote: ItemPurchaseQuote, sourceAnchor: FlightAnchorID) {
        guard !isFeeding else { return }
        if owned <= 0 {
            if quote.block == .proRequired {
                PeelHaptics.soft(quietMode: quietMode)
                showMembership = true
                return
            }
            if app.commerce.balance < quote.totalPrice || quote.block == .insufficientFish {
                PeelHaptics.soft(quietMode: quietMode)
                app.showToast(app.text("shop.notEnoughFish"))
                return
            }
        }
        isFeeding = true
        PeelHaptics.soft(intensity: 0.7, quietMode: quietMode)
        let meta = PenguinFoodMetadata.parse(from: item.metadataJSON)

        Task {
            if let result = await app.penguin.feed(item: item) {
                let flightAsset = UIImage(named: item.assetKey) != nil
                    ? item.assetKey
                    : UIStickerAsset.badgeFishCoin.rawValue

                let onArrive: () -> Void = {
                    let gainLabel = "+\(meta.hungerGain) \(app.text("penguin.hunger.label")) · +\(meta.affectionGain) XP"
                    PeelMotion.run(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: true) {
                        activeAnimState = .eating
                        reactionLine = app.text(result.lineKey)
                        floatingGainToast = FeedFloatingGainToast(text: gainLabel)
                    }
                    chewImpulseToken += 1
                    SoundPlayer.shared.playSFX(.snackCrunch, quietMode: quietMode)
                    PeelHaptics.celebrate(quietMode: quietMode)
                    spawnFeedParticles()
                    onFed?(item, result)

                    if let level = result.leveledUpTo {
                        SoundPlayer.shared.playSFX(.fishChime, quietMode: quietMode)
                        let targetLv = app.penguin.nextPendingGiftLevel ?? level
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(850))
                            levelUpGiftContext = LevelUpGiftContext(level: targetLv)
                        }
                    }

                    toastResetTask?.cancel()
                    toastResetTask = Task {
                        try? await Task.sleep(for: .milliseconds(1750))
                        guard !Task.isCancelled else { return }
                        PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: true) {
                            floatingGainToast = nil
                        }
                    }

                    resetPoseTask?.cancel()
                    resetPoseTask = Task {
                        try? await Task.sleep(for: .milliseconds(2100))
                        guard !Task.isCancelled else { return }
                        PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                            activeAnimState = .happyBounce
                        }
                        SoundPlayer.shared.playSFX(.penguinChirp, quietMode: quietMode)
                        try? await Task.sleep(for: .milliseconds(900))
                        guard !Task.isCancelled else { return }
                        PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                            activeAnimState = .idle
                        }
                    }
                }

                // Launch flying snack into Pip's mouth
                sheetFlights.launchSticker(
                    asset: flightAsset,
                    from: sourceAnchor,
                    to: .penguinMouth,
                    size: 40,
                    onArrive: onArrive
                )
            } else if quote.block == .insufficientFish {
                app.showToast(app.text("shop.notEnoughFish"))
            }
            isFeeding = false
        }
    }

    private func spawnFeedParticles() {
        guard !reduceMotion && !quietMode else { return }
        let count = Int.random(in: 4...5)
        for index in 0..<count {
            let isStar = index.isMultiple(of: 2) == false
            let laneOffset = CGFloat(index - (count - 1) / 2) * 24 + CGFloat.random(in: -6...6)
            let particle = FeedCelebrationParticle(
                assetName: isStar ? "stk_deco_gold_star" : "stk_deco_coral_heart",
                startX: laneOffset,
                startY: CGFloat.random(in: -26 ... -10),
                riseDistance: CGFloat.random(in: 54...76),
                swayAmplitude: (index.isMultiple(of: 2) ? 1 : -1) * CGFloat.random(in: 9...16),
                targetScale: CGFloat.random(in: 0.88...1.16),
                tiltDegrees: Double.random(in: -16...16),
                delay: Double(index) * 0.065
            )
            feedParticles.append(particle)
            let id = particle.id
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1350 + index * 70))
                feedParticles.removeAll { $0.id == id }
            }
        }
    }
}

private struct FeedFloatingGainToast: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

private struct FeedCelebrationParticle: Identifiable {
    let id = UUID()
    let assetName: String
    let startX: CGFloat
    let startY: CGFloat
    let riseDistance: CGFloat
    let swayAmplitude: CGFloat
    let targetScale: CGFloat
    let tiltDegrees: Double
    let delay: Double
}

private struct FeedCelebrationParticleView: View {
    let particle: FeedCelebrationParticle
    @State private var risen = false
    @State private var swayed = false

    var body: some View {
        Group {
            if let image = UIImage(named: particle.assetName) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
            } else {
                StickerArtwork(
                    name: particle.assetName,
                    label: "",
                    tint: particle.assetName.contains("star") ? Palette.butterSoft : Palette.coral
                )
                .frame(width: 22, height: 22)
            }
        }
        .shadow(color: Palette.shadow.opacity(0.16), radius: 2.5, x: 0, y: 1.5)
        .scaleEffect(risen ? particle.targetScale : 0.36)
        .rotationEffect(.degrees(particle.tiltDegrees + (swayed ? 11 : -9)))
        .offset(
            x: particle.startX + (swayed ? particle.swayAmplitude : -particle.swayAmplitude * 0.35),
            y: particle.startY - (risen ? particle.riseDistance : 0)
        )
        .opacity(risen ? 0.0 : 0.98)
        .task {
            if particle.delay > 0 {
                try? await Task.sleep(for: .seconds(particle.delay))
            }
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.52).repeatCount(2, autoreverses: true)) {
                swayed = true
            }
            withAnimation(.easeOut(duration: 1.08)) {
                risen = true
            }
        }
    }
}

private struct FeedGainPillToastView: View {
    let text: String
    let animateFloat: Bool
    @State private var floated = false

    var body: some View {
        HStack(spacing: 6) {
            if let heart = UIImage(named: "stk_deco_coral_heart") {
                Image(uiImage: heart)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
            }
            Text(text)
                .font(PeelTypography.body(size: 12.5, weight: .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Palette.paperCream.opacity(0.97), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Palette.waxSage.opacity(0.75), lineWidth: 1.2)
        )
        .shadow(color: Palette.shadow.opacity(0.16), radius: 5, x: 0, y: 2.5)
        .offset(y: floated ? -12 : 0)
        .onAppear {
            guard animateFloat else { return }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.76)) {
                floated = true
            }
        }
    }
}

// MARK: - PenguinWardrobeSheet (With Live Try-On Stage, Balance Bar & Affordability Feedback)

struct PenguinWardrobeSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedSlot: PenguinOutfitSlot = .head
    @State private var isBuying = false
    @State private var previewOutfit: [String: String] = [:]
    @State private var previewAnimState: PenguinAnimState = .idle
    @State private var previewAnimTask: Task<Void, Never>?
    @State private var showLedger = false
    @State private var showShareOutfit = false
    @State private var showMembership = false

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var isPreviewingChanges: Bool {
        previewOutfit != app.penguin.state.outfit
    }

    private var slotItems: [ShopItem] {
        app.commerce.items
            .filter { item in
                item.kind == .outfit &&
                (item.isAvailable || app.commerce.quantity(of: item.id) > 0) &&
                PenguinOutfitMetadata.parse(from: item.metadataJSON)?.slot == selectedSlot
            }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private var slotSegmentItems: [WashiSegmentItem<PenguinOutfitSlot>] {
        PenguinOutfitSlot.allCases.map { slot in
            WashiSegmentItem(value: slot, title: app.text("penguin.slot." + slot.rawValue))
        }
    }

    var body: some View {
        let _ = app.commerce.snapshot
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    wardrobeTopBalanceBar

                    wardrobeLivePreviewStage

                    ScrollView(.horizontal, showsIndicators: false) {
                        WashiSegmentBar(
                            selection: $selectedSlot,
                            items: slotSegmentItems,
                            style: .paperPill,
                            quietMode: quietMode
                        )
                    }

                    VStack(spacing: 10) {
                        if app.penguin.state.outfit[selectedSlot.rawValue] != nil || previewOutfit[selectedSlot.rawValue] != nil {
                            StitchedPillButton(app.text("penguin.wardrobe.unequip"), role: .cream, fullWidth: true, compact: true) {
                                if app.penguin.state.outfit[selectedSlot.rawValue] != nil {
                                    app.penguin.equip(slot: selectedSlot, itemID: nil)
                                }
                                previewOutfit.removeValue(forKey: selectedSlot.rawValue)
                                triggerWardrobeReaction()
                            }
                        }

                        ForEach(slotItems) { item in
                            outfitRow(item)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 26)
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("cottage.charm.dressUp"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .onAppear {
                previewOutfit = app.penguin.state.outfit
            }
            .onDisappear {
                previewAnimTask?.cancel()
            }
            .sheet(isPresented: $showLedger) {
                FishLedgerView()
            }
            .sheet(isPresented: $showShareOutfit) {
                ShareCardSheet(initialKind: .weekOutfit)
            }
            .sheet(isPresented: $showMembership) {
                PaywallView()
            }
        }
    }

    private var wardrobeTopBalanceBar: some View {
        HStack(spacing: 10) {
            Button {
                PeelHaptics.soft(quietMode: quietMode)
                showShareOutfit = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.caption.weight(.bold))
                    Text(app.text("cottage.profile.shareOutfit"))
                        .font(PeelTypography.body(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(Palette.paperCream, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(StickerPressStyle())

            Spacer(minLength: 6)

            FishChip(amount: app.commerce.balance) {
                showLedger = true
            }
            .fixedSize()
        }
    }

    private var wardrobeLivePreviewStage: some View {
        ZStack(alignment: .top) {
            DeckledPaperCard(
                fill: Palette.paperCream,
                padding: EdgeInsets(top: 16, leading: 14, bottom: 14, trailing: 14),
                grainOpacity: 0.055,
                seed: 29
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.text("cottage.wardrobe.stageTitle"))
                                .font(PeelTypography.cardTitle)
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)

                            wardrobePreviewBadge
                        }

                        Spacer(minLength: 4)

                        if isPreviewingChanges {
                            StitchedPillButton(
                                app.text("world.decor.resetPreview"),
                                role: .cream,
                                compact: true
                            ) {
                                resetWardrobePreview()
                            }
                        }
                    }

                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Palette.butterSoft.opacity(0.42),
                                        Palette.sageSoft.opacity(0.32)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )

                        Ellipse()
                            .fill(Palette.sageSoft.opacity(0.75))
                            .frame(width: 148, height: 34)
                            .offset(y: 60)

                        InteractivePenguinView(
                            baseState: previewAnimState,
                            outfitSlots: previewOutfit,
                            stage: app.penguin.levelProgress.stage,
                            size: 134,
                            allowDrag: false,
                            allowWander: false,
                            speechBubble: nil,
                            showGroundShadow: true,
                            onTap: {
                                triggerWardrobeReaction()
                            }
                        )
                        .offset(y: 10)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 192)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(
                                isPreviewingChanges ? Palette.lavender.opacity(0.85) : Palette.stitchLine.opacity(0.6),
                                lineWidth: isPreviewingChanges ? 1.5 : 1.0
                            )
                    )
                }
            }

            WashiTapeStrip(
                style: isPreviewingChanges ? .lavender : .sageGrid,
                width: 92,
                height: 18,
                rotationDegrees: -1.6
            )
            .offset(y: -8)
            .allowsHitTesting(false)
        }
        .padding(.top, 4)
    }

    private var wardrobePreviewBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(isPreviewingChanges ? Palette.lavender : Palette.waxSage)
                .frame(width: 7, height: 7)
            Text(app.text(isPreviewingChanges ? "cottage.wardrobe.previewBadge" : "cottage.wardrobe.currentBadge"))
                .font(PeelTypography.body(size: 12, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            (isPreviewingChanges ? Palette.lavenderSoft : Palette.sageSoft).opacity(0.78),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    (isPreviewingChanges ? Palette.lavender : Palette.waxSage).opacity(0.55),
                    lineWidth: 0.85
                )
        )
    }

    private func toggleOutfitPreview(_ item: ShopItem) {
        let slotKey = selectedSlot.rawValue
        let savedID = app.penguin.state.outfit[slotKey]
        let currentlyPreviewed = previewOutfit[slotKey] == item.id

        PeelHaptics.selection(quietMode: quietMode)
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
            if currentlyPreviewed && savedID != item.id {
                if let savedID {
                    previewOutfit[slotKey] = savedID
                } else {
                    previewOutfit.removeValue(forKey: slotKey)
                }
            } else {
                previewOutfit[slotKey] = item.id
            }
        }
        triggerWardrobeReaction()
    }

    private func resetWardrobePreview() {
        PeelHaptics.soft(quietMode: quietMode)
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
            previewOutfit = app.penguin.state.outfit
            previewAnimState = .idle
        }
    }

    private func triggerWardrobeReaction() {
        previewAnimTask?.cancel()
        PeelMotion.run(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode) {
            previewAnimState = .happyBounce
        }
        previewAnimTask = Task {
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled else { return }
            PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                previewAnimState = .idle
            }
        }
    }

    private func outfitRow(_ item: ShopItem) -> some View {
        let owned = app.commerce.quantity(of: item.id) > 0
        let equipped = app.penguin.state.outfit[selectedSlot.rawValue] == item.id
        let previewEquipped = previewOutfit[selectedSlot.rawValue] == item.id
        let isPreviewingThisItem = previewEquipped && !equipped
        let quote = app.commerce.quote(for: item, quantity: 1)
        let unaffordable = !owned && (app.commerce.balance < quote.totalPrice || quote.block == .insufficientFish)

        let rowFill: Color = {
            if equipped { return Palette.sageSoft.opacity(0.65) }
            if isPreviewingThisItem { return Palette.lavenderSoft.opacity(0.45) }
            return Palette.paperCream
        }()

        let rowBorder: Color = {
            if equipped { return Palette.waxSage }
            if isPreviewingThisItem { return Palette.lavender.opacity(0.85) }
            return Palette.stitchLine.opacity(0.6)
        }()

        return VStack(alignment: .leading, spacing: 10) {
            Button {
                toggleOutfitPreview(item)
            } label: {
                HStack(spacing: 12) {
                    StickerArtwork(name: item.assetKey, label: item.title(language: app.languageCode), tint: Palette.lavenderSoft)
                        .frame(width: 54, height: 54)

                    Text(item.title(language: app.languageCode))
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                if equipped {
                    Text(app.text("penguin.equipped"))
                        .font(PeelTypography.body(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.waxSage)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Palette.sageSoft.opacity(0.85), in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.waxSage.opacity(0.55), lineWidth: 0.9))
                } else if owned {
                    StitchedPillButton(app.text("penguin.equip"), role: .sage, fullWidth: true, compact: true) {
                        app.penguin.equip(slot: selectedSlot, itemID: item.id)
                        previewOutfit[selectedSlot.rawValue] = item.id
                        PeelHaptics.soft(quietMode: quietMode)
                        triggerWardrobeReaction()
                    }
                } else {
                    StitchedPillButton(
                        app.text(isPreviewingThisItem ? "cottage.wardrobe.tryingOn" : "cottage.wardrobe.tryOn"),
                        role: isPreviewingThisItem ? .warm : .cream,
                        fullWidth: true,
                        compact: true
                    ) {
                        toggleOutfitPreview(item)
                    }

                    StitchedPillButton(role: unaffordable ? .cream : .primary, fullWidth: true, compact: true) {
                        buyOutfitItem(item, quote: quote)
                    } label: {
                        HStack(spacing: 4) {
                            StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 15, height: 15))
                            Text("\(quote.totalPrice)")
                                .font(PeelTypography.fishDigits(size: 13.5, weight: .bold))
                        }
                    }
                    .disabled(isBuying)
                    .opacity(unaffordable ? 0.78 : 1.0)
                }
            }
        }
        .padding(14)
        .background(rowFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(rowBorder, lineWidth: isPreviewingThisItem ? 1.4 : 1)
        )
    }

    private func stripRedundantSlotPrefix(_ raw: String) -> String {
        for separator in [" · ", "・", " • "] {
            if let range = raw.range(of: separator) {
                let rest = raw[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                if !rest.isEmpty {
                    return rest
                }
            }
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func buyOutfitItem(_ item: ShopItem, quote: ItemPurchaseQuote) {
        guard !isBuying else { return }
        if quote.block == .proRequired {
            PeelHaptics.soft(quietMode: quietMode)
            showMembership = true
            return
        }
        if app.commerce.balance < quote.totalPrice || quote.block == .insufficientFish {
            PeelHaptics.soft(quietMode: quietMode)
            app.showToast(app.text("shop.notEnoughFish"))
            return
        }
        isBuying = true
        Task {
            let result = await app.commerce.purchase(item: item, quantity: 1)
            if result.canPurchase || result.status == "already_owned" {
                app.penguin.equip(slot: selectedSlot, itemID: item.id)
                previewOutfit[selectedSlot.rawValue] = item.id
                PeelHaptics.celebrate(quietMode: quietMode)
                triggerWardrobeReaction()
            } else if result.block == .proRequired {
                showMembership = true
            } else if result.block == .insufficientFish {
                app.showToast(app.text("shop.notEnoughFish"))
            }
            isBuying = false
        }
    }
}

// MARK: - PenguinReturnLetterSheet

struct PenguinReturnLetterSheet: View {
    @Environment(AppModel.self) private var app
    let daysAway: Int
    var onDismiss: () -> Void
    @State private var claiming = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Spacer(minLength: 10)
                DeckledPaperCard(fill: Palette.paperCream, padding: EdgeInsets(top: 24, leading: 22, bottom: 24, trailing: 22), seed: 41) {
                    VStack(spacing: 16) {
                        PenguinRigView(
                            state: .waving,
                            outfitSlots: app.penguin.state.outfit,
                            stage: app.penguin.levelProgress.stage,
                            size: 136,
                            isInteractive: false,
                            animated: true,
                            showGroundShadow: true
                        )
                        Text(app.format("penguin.return.title", app.penguin.displayName))
                            .font(PeelTypography.pageTitle)
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.center)
                        Text(app.format("penguin.return.body", daysAway))
                            .font(PeelTypography.body)
                            .foregroundStyle(Palette.inkSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 4)

                        StitchedPillButton(
                            app.text("penguin.return.claim"),
                            role: .primary,
                            fullWidth: true,
                            trailingSticker: UIStickerAsset.badgeFishCoin.rawValue
                        ) {
                            guard !claiming else { return }
                            claiming = true
                            Task {
                                let grant = await app.penguin.claimReturnGift()
                                if let grant {
                                    PeelHaptics.celebrate(quietMode: app.penguin.state.quietMode)
                                    app.showToast(app.format("penguin.return.claimed", grant.delta))
                                }
                                claiming = false
                                onDismiss()
                            }
                        }
                        .disabled(claiming)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    WashiTapeStrip(style: .sageGrid, width: 84, height: 22, rotationDegrees: 32)
                        .offset(x: 12, y: -8)
                        .allowsHitTesting(false)
                }
                Spacer(minLength: 10)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) {
                        app.penguin.dismissReturnLetter()
                        onDismiss()
                    }
                }
            }
        }
    }
}

// MARK: - CottageInlineFeedDrawer (In-Place Half-Screen Snack Shelf Below Live Cottage Pip)

struct FishShortfallContext: Identifiable, Equatable {
    let id = UUID()
    let itemTitle: String
    let shortfall: Int
}

struct LevelUpGiftContext: Identifiable, Equatable {
    let level: Int
    var id: Int { level }
}

struct CottageInlineFeedDrawer: View {
    @Environment(AppModel.self) private var app

    var isFeeding: Bool
    var onClose: () -> Void
    var onFeedShopItem: (ShopItem, FlightAnchorID) -> Void
    var onClaimFreeTreat: (FlightAnchorID) -> Void
    var onShortfall: (FishShortfallContext) -> Void

    private var foods: [ShopItem] {
        app.commerce.items
            .filter { $0.kind == .food && ($0.isAvailable || app.commerce.quantity(of: $0.id) > 0) }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private var progress: PenguinLevelProgress { app.penguin.levelProgress }
    private var tier: PenguinFullnessTier { app.penguin.currentFullnessTier }
    private var quietMode: Bool { app.penguin.state.quietMode }

    var body: some View {
        let _ = app.commerce.snapshot
        let _ = RewardedAdService.shared.snapshot

        VStack(alignment: .leading, spacing: 10) {
            // Drawer header bar
            HStack(spacing: 8) {
                Text(app.format("cottage.feed.drawerTitle", app.penguin.displayName))
                    .font(PeelTypography.cardTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                HStack(spacing: 4) {
                    if tier == .energized {
                        StationerySparkleIcon(style: .gold, size: 11.5)
                    }
                    Text(tier == .energized
                         ? app.text("penguin.tier.energizedActiveShort")
                         : app.text("penguin.tier.feedToEnergizeShort"))
                        .font(PeelTypography.body(size: 11, weight: .semibold))
                        .foregroundStyle(tier == .energized ? Palette.ink : Palette.inkSecondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(
                    (tier == .energized ? Palette.butterSoft : Palette.paperCream).opacity(0.92),
                    in: Capsule()
                )
                .overlay(
                    Capsule().strokeBorder(
                        tier == .energized ? Palette.fish.opacity(0.65) : Palette.stitchLine.opacity(0.55),
                        lineWidth: 0.9
                    )
                )

                Spacer(minLength: 4)

                Button {
                    PeelHaptics.soft(quietMode: quietMode)
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 30, height: 30)
                        .background(Palette.paperCream, in: Circle())
                        .overlay(Circle().strokeBorder(Palette.stitchLine.opacity(0.7), lineWidth: 1))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(StickerPressStyle())
                .accessibilityLabel(app.text("common.close"))
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            // Horizontal tactile snack cards shelf
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    dailyFreeTreatCard
                    ForEach(foods) { item in
                        snackCard(item)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
            }
        }
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
        .background {
            UnevenRoundedRectangle(
                topLeadingRadius: 26,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 26,
                style: .continuous
            )
            .fill(Palette.canvas)
            .overlay(
                PaperGrainOverlay(opacity: 0.045, seed: 63)
                    .clipShape(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 26,
                            bottomLeadingRadius: 0,
                            bottomTrailingRadius: 0,
                            topTrailingRadius: 26,
                            style: .continuous
                        )
                    )
            )
            .overlay(alignment: .top) {
                UnevenRoundedRectangle(
                    topLeadingRadius: 26,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 26,
                    style: .continuous
                )
                .strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 1)
            }
            .shadow(color: Palette.shadow.opacity(0.18), radius: 12, y: -4)
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: .butter, width: 68, height: 15, rotationDegrees: -1.5)
                .offset(y: -7)
                .allowsHitTesting(false)
        }
    }

    private var dailyFreeTreatCard: some View {
        let uid = app.commerce.currentUserId
        let remaining = RewardedAdService.shared.remainingToday(for: .dailyFreeTreat, userID: uid) ?? 0
        let limit = RewardedAdPlacement.dailyFreeTreat.dailyLimit ?? 1
        let isClaiming = RewardedAdService.shared.activePlacement == .dailyFreeTreat
        let isAdVisible = RewardedAdService.shared.shouldDisplayPlacement(isPro: app.commerce.isPro)
        let isAdReady = RewardedAdService.shared.isPlacementReady(for: .dailyFreeTreat, isPro: app.commerce.isPro)
        let treatXP = RewardedAdPlacement.freeTreatAffectionGain(isPro: app.commerce.isPro)
        let canClaim = remaining > 0 && isAdReady && !isFeeding && !RewardedAdService.shared.isPresenting
        let willLevel = remaining > 0 && progress.willLevelUp(addingXP: treatXP)
        let anchorID = FlightAnchorID.custom("cottage.feed.freeTreat")

        return Group {
            if isAdVisible {
                VStack(spacing: 5) {
            // Top micro badge
            HStack {
                if willLevel {
                    levelUpTag(targetLevel: progress.level + 1)
                } else {
                    Text(app.commerce.isPro
                         ? app.format("ad.proDailyQuota", remaining, limit)
                         : app.format("ad.freeDailyQuota", remaining, limit))
                        .font(PeelTypography.body(size: 10, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Palette.butterSoft, in: Capsule())
                }
                Spacer(minLength: 0)
            }
            .frame(height: 18)

            HeartyTreatStickerIcon()
                .frame(width: 44, height: 44)
                .flightAnchor(anchorID)

            Text(app.text("penguin.feed.dailyTreatTitle"))
                .font(PeelTypography.body(size: 12.5, weight: .bold))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .center)
                .fixedSize(horizontal: false, vertical: true)

            Text("+\(RewardedAdPlacement.freeTreatHungerGain) \(app.text("penguin.hunger.short")) · +\(treatXP) XP")
                .font(PeelTypography.body(size: 10, weight: .semibold))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Button {
                guard canClaim else { return }
                PeelHaptics.soft(intensity: 0.7, quietMode: quietMode)
                onClaimFreeTreat(anchorID)
            } label: {
                HStack(spacing: 3.5) {
                    if isClaiming {
                        ProgressView()
                            .controlSize(.mini)
                    } else if remaining > 0 && isAdReady {
                        if app.commerce.isPro {
                            StickerImageView(asset: .badgeProCrown, size: CGSize(width: 14, height: 14))
                        } else {
                            StationeryHeartIcon(size: 11.5)
                        }
                    }
                    Text(remaining <= 0
                         ? app.text("penguin.feed.dailyDone")
                         : (!isAdReady
                            ? app.text("ad.unavailableShort")
                            : (isClaiming
                               ? app.text("ad.watchingShort")
                               : (app.commerce.isPro ? app.text("ad.proFreeFeedShort") : app.text("ad.watchFreeFeedShort")))))
                        .font(PeelTypography.body(size: 11, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
                .foregroundStyle(remaining > 0 && isAdReady ? Color(red: 0.99, green: 0.97, blue: 0.93) : Palette.inkSecondary)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 31)
                .background(
                    remaining > 0 && isAdReady ? Color(red: 0.310, green: 0.416, blue: 0.318) : Palette.ink.opacity(0.08),
                    in: Capsule()
                )
            }
            .buttonStyle(StickerPressStyle())
            .disabled(!canClaim)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 9)
        .frame(width: 124)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(Palette.paperCream)
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(Palette.butterSoft.opacity(0.32))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(Palette.fish.opacity(0.65), lineWidth: 1.1)
        )
                .shadow(color: Palette.shadow.opacity(0.10), radius: 5, y: 2)
                .onAppear {
                    RewardedAdService.shared.preload(placement: .dailyFreeTreat)
                }
            }
        }
    }

    private func snackCard(_ item: ShopItem) -> some View {
        let owned = app.commerce.quantity(of: item.id)
        let quote = app.commerce.quote(for: item, quantity: 1)
        let meta = PenguinFoodMetadata.parse(from: item.metadataJSON)
        let willLevel = progress.willLevelUp(addingXP: meta.affectionGain)
        let anchorID = FlightAnchorID.custom("cottage.feed.\(item.id)")
        let lacksFish = owned <= 0 && (app.commerce.balance < quote.totalPrice || quote.block == .insufficientFish)

        return VStack(spacing: 5) {
            HStack {
                if willLevel {
                    levelUpTag(targetLevel: progress.level + 1)
                } else if owned > 0 {
                    Text("×\(owned)")
                        .font(PeelTypography.fishDigits(size: 10.5, weight: .bold))
                        .foregroundStyle(Palette.waxSage)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(Palette.sageSoft, in: Capsule())
                }
                Spacer(minLength: 0)
            }
            .frame(height: 18)

            StickerArtwork(name: item.assetKey, label: item.title(language: app.languageCode), tint: Palette.butterSoft)
                .frame(width: 44, height: 44)
                .flightAnchor(anchorID)

            Text(item.title(language: app.languageCode))
                .font(PeelTypography.body(size: 12.5, weight: .bold))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .center)
                .fixedSize(horizontal: false, vertical: true)

            Text("+\(meta.hungerGain) \(app.text("penguin.hunger.short")) · +\(meta.affectionGain) XP")
                .font(PeelTypography.body(size: 10, weight: .semibold))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Button {
                guard !isFeeding else { return }
                if owned <= 0 {
                    if quote.block == .proRequired {
                        PeelHaptics.soft(quietMode: quietMode)
                        app.showPaywall = true
                        return
                    }
                    if lacksFish {
                        PeelHaptics.soft(quietMode: quietMode)
                        let diff = max(1, quote.totalPrice - app.commerce.balance)
                        onShortfall(FishShortfallContext(
                            itemTitle: item.title(language: app.languageCode),
                            shortfall: diff
                        ))
                        return
                    }
                }
                onFeedShopItem(item, anchorID)
            } label: {
                Group {
                    if owned > 0 {
                        Text(app.text("penguin.feed.open"))
                            .font(PeelTypography.body(size: 11.5, weight: .bold))
                    } else {
                        HStack(spacing: 3.5) {
                            StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 13.5, height: 13.5))
                            Text("\(quote.totalPrice)")
                                .font(PeelTypography.fishDigits(size: 12.5, weight: .bold))
                        }
                    }
                }
                .foregroundStyle(lacksFish ? Palette.coral : (owned > 0 ? Palette.stickerWhite : Palette.ink))
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 31)
                .background(
                    owned > 0
                        ? Palette.coral
                        : (lacksFish ? Palette.coral.opacity(0.14) : Palette.butterSoft.opacity(0.88)),
                    in: Capsule()
                )
                .overlay(
                    Capsule().strokeBorder(
                        owned > 0 ? Color.clear : (lacksFish ? Palette.coral.opacity(0.55) : Palette.stitchLine.opacity(0.6)),
                        lineWidth: 0.9
                    )
                )
            }
            .buttonStyle(StickerPressStyle())
            .disabled(isFeeding)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 9)
        .frame(width: 124)
        .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(
                    willLevel ? Palette.lavender.opacity(0.85) : Palette.stitchLine.opacity(0.6),
                    lineWidth: willLevel ? 1.3 : 1.0
                )
        )
        .shadow(color: Palette.shadow.opacity(0.08), radius: 5, y: 2)
    }

    private func levelUpTag(targetLevel: Int) -> some View {
        HStack(spacing: 3) {
            StationerySparkleIcon(style: .lavender, size: 10.5)
            Text(app.format("penguin.feed.directLevelUpTag", targetLevel))
                .font(PeelTypography.body(size: 10, weight: .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 6.5)
        .padding(.vertical, 2)
        .background(Palette.lavenderSoft, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.lavender.opacity(0.65), lineWidth: 0.8))
    }
}

private struct HeartyTreatStickerIcon: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Color(red: 0.99, green: 0.96, blue: 0.90))
                .overlay(
                    Circle()
                        .inset(by: 2.2)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.99, green: 0.91, blue: 0.74),
                                    Color(red: 0.95, green: 0.80, blue: 0.58)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .overlay(
                    Circle()
                        .inset(by: 2.2)
                        .strokeBorder(
                            Color(red: 0.52, green: 0.34, blue: 0.20).opacity(0.68),
                            style: StrokeStyle(lineWidth: 1.15, lineCap: .round, dash: [3.2, 2.4])
                        )
                )
                .shadow(color: Palette.shadow.opacity(0.18), radius: 2.5, x: 0, y: 1.5)

            if let heartImg = UIImage(named: "stk_deco_coral_heart") {
                Image(uiImage: heartImg)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 27, height: 27)
                    .rotationEffect(.degrees(-6))
                    .offset(x: -1, y: 1)
            } else {
                Image(systemName: "heart.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Palette.coral)
            }

            if let starImg = UIImage(named: "stk_deco_gold_star") {
                Image(uiImage: starImg)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
                    .rotationEffect(.degrees(12))
                    .offset(x: 11, y: -11)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - FishShortfallReplenishSheet (Gentle 3-Path Top-Up When Fish Balance Is Low)

struct FishShortfallReplenishSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    let context: FishShortfallContext
    var onWriteJournal: () -> Void

    @State private var showMembership = false
    @State private var remainingShortfall: Int
    private var quietMode: Bool { app.penguin.state.quietMode }

    init(context: FishShortfallContext, onWriteJournal: @escaping () -> Void) {
        self.context = context
        self.onWriteJournal = onWriteJournal
        _remainingShortfall = State(initialValue: max(1, context.shortfall))
    }

    var body: some View {
        let _ = app.commerce.snapshot
        let _ = RewardedAdService.shared.snapshot
        let uid = app.commerce.currentUserId
        let remaining = RewardedAdService.shared.remainingToday(for: .fishShortfallTopUp, userID: uid) ?? 0
        let limit = RewardedAdPlacement.fishShortfallTopUp.dailyLimit ?? 1
        let isWatching = RewardedAdService.shared.activePlacement == .fishShortfallTopUp
        let showRewardedOption = RewardedAdService.shared.shouldDisplayPlacement(isPro: app.commerce.isPro)
        let isAdReady = RewardedAdService.shared.isPlacementReady(for: .fishShortfallTopUp, isPro: app.commerce.isPro)
        let canWatchTopUp = remaining > 0 && isAdReady && !RewardedAdService.shared.isPresenting
        let nextJournalFish = app.commerce.nextFullJournalRewardEstimate()

        NavigationStack {
            VStack(spacing: 16) {
                DeckledPaperCard(
                    fill: Palette.paperCream,
                    padding: EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18),
                    seed: 41
                ) {
                    VStack(spacing: 14) {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(Palette.butterSoft)
                                    .frame(width: 52, height: 52)
                                StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 38, height: 38), tiltDegrees: -6)
                            }

                            Text(app.format("fish.shortfall.title", remainingShortfall))
                                .font(PeelTypography.sectionTitle)
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)

                            Spacer(minLength: 0)
                        }

                        // Option 1: Rewarded Video / Pro Instant +15 Fish (1/day)
                        if showRewardedOption {
                            StitchedPillButton(
                                role: canWatchTopUp ? .primary : .cream,
                                fullWidth: true
                            ) {
                                guard canWatchTopUp else { return }
                                Task {
                                    let slotIdx = RewardedAdService.shared.usedCountToday(for: .fishShortfallTopUp, userID: uid) + 1
                                    let outcome = await RewardedAdService.shared.requestReward(
                                        for: .fishShortfallTopUp,
                                        isPro: app.commerce.isPro,
                                        userID: uid
                                    )
                                    if case .rewarded = outcome {
                                        let granted = await app.penguin.grantShortfallAdFish(slotIndex: slotIdx)
                                        if granted > 0 {
                                            SoundPlayer.shared.playSFX(.fishChime, quietMode: quietMode)
                                            PeelHaptics.celebrate(quietMode: quietMode)
                                            app.showToast(app.format("fish.shortfall.claimedToast", granted))
                                            remainingShortfall = max(0, remainingShortfall - granted)
                                            if remainingShortfall <= 0 {
                                                dismiss()
                                            }
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    if isWatching {
                                        ProgressView()
                                            .tint(Palette.stickerWhite)
                                    } else if remaining > 0 && isAdReady {
                                        if app.commerce.isPro {
                                            StickerImageView(asset: .badgeProCrown, size: CGSize(width: 17, height: 17))
                                        } else {
                                            StationeryPlayTicketIcon(size: 14.5)
                                        }
                                    }
                                    Text(remaining <= 0
                                         ? app.format("fish.shortfall.adExhausted", limit, limit)
                                         : (!isAdReady
                                            ? app.text("ad.unavailableShort")
                                            : (isWatching
                                               ? app.text("ad.watchingShort")
                                               : (app.commerce.isPro
                                                  ? app.format("fish.shortfall.proClaim", RewardedAdPlacement.shortfallFishGrant, remaining, limit)
                                                  : app.format("fish.shortfall.watchAd", RewardedAdPlacement.shortfallFishGrant, remaining, limit)))))
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2)
                                        .minimumScaleFactor(0.78)
                                        .fixedSize(horizontal: false, vertical: true)
                                    StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 17, height: 17))
                                }
                            }
                            .disabled(!canWatchTopUp)
                        }

                        // Option 2: Write Today's Journal (dynamically reflects remaining daily quota)
                        StitchedPillButton(
                            nextJournalFish > 0
                                ? app.format("fish.shortfall.writeJournal", nextJournalFish)
                                : app.text("fish.shortfall.dailyCapReached"),
                            role: nextJournalFish > 0 ? .warm : .cream,
                            fullWidth: true,
                            compact: true,
                            trailingSticker: UIStickerAsset.navJournal.rawValue
                        ) {
                            guard nextJournalFish > 0 else { return }
                            dismiss()
                            onWriteJournal()
                        }
                        .disabled(nextJournalFish <= 0)

                        // Option 3: Unlock Pro (25% more journal fish + member discounts + ad-free claims)
                        if !app.commerce.isPro {
                            StitchedPillButton(
                                app.text("fish.shortfall.openPro"),
                                role: .sage,
                                fullWidth: true,
                                compact: true,
                                trailingSticker: UIStickerAsset.badgeProCrown.rawValue
                            ) {
                                showMembership = true
                            }
                        }
                    }
                }
                .overlay(alignment: .topTrailing) {
                    WashiTapeStrip(style: .coral, width: 68, height: 18, rotationDegrees: 22)
                        .offset(x: 8, y: -6)
                        .allowsHitTesting(false)
                }

                Spacer(minLength: 0)
            }
            .padding(20)
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .sheet(isPresented: $showMembership) {
                PaywallView()
            }
        }
        .presentationDetents([.height(app.commerce.isPro ? 335 : 395)])
    }
}

// MARK: - PenguinLevelUpGiftSheet (Bond Level-Up Celebration + 2x Rewarded Ad / Pro Hook)

struct PenguinLevelUpGiftSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    let context: LevelUpGiftContext
    @State private var hasClaimed = false

    private var quietMode: Bool { app.penguin.state.quietMode }
    private var stageForLevel: PenguinGrowthStage { PenguinLeveling.stage(forLevel: context.level) }

    private var unlockedOutfitItem: ShopItem? {
        app.commerce.items.first { item in
            guard item.kind == .outfit,
                  let meta = PenguinOutfitMetadata.parse(from: item.metadataJSON) else { return false }
            return meta.unlockLevel == context.level
        }
    }

    private var unlockedOutfitTitle: String? {
        unlockedOutfitItem?.title(language: app.languageCode)
    }

    private var isStageMilestone: Bool {
        unlockedOutfitTitle == nil && (context.level == 6 || context.level == 13)
    }

    private var milestoneBadgeText: String {
        if let outfitTitle = unlockedOutfitTitle {
            return app.format("penguin.levelUp.unlockedOutfit", outfitTitle)
        }
        if context.level == 6 || context.level == 13 {
            return app.text(stageForLevel.titleKey)
        }
        return app.format("penguin.levelUp.giftBadge", PenguinCare.levelUpGiftBaseFish)
    }

    var body: some View {
        let _ = RewardedAdService.shared.snapshot
        let baseFish = PenguinCare.levelUpGiftBaseFish
        let doubleFish = baseFish * 2
        let isWatching = RewardedAdService.shared.activePlacement == .levelUpDoubleGift
        let showDoubleOption = RewardedAdService.shared.shouldDisplayPlacement(isPro: app.commerce.isPro)
        let isDoubleAdReady = RewardedAdService.shared.isPlacementReady(for: .levelUpDoubleGift, isPro: app.commerce.isPro)

        NavigationStack {
            VStack(spacing: 16) {
                DeckledPaperCard(
                    fill: Palette.paperCream,
                    padding: EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18),
                    seed: 73
                ) {
                    VStack(spacing: 12) {
                        PenguinRigView(
                            state: .happyBounce,
                            outfitSlots: app.penguin.state.outfit,
                            stage: stageForLevel,
                            size: 102,
                            isInteractive: false,
                            animated: true,
                            showGroundShadow: true
                        )

                        Text(app.format("penguin.levelUp", context.level))
                            .font(PeelTypography.pageTitle)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)

                        if let unlockedOutfitItem {
                            CompactRewardChip(
                                assetKey: unlockedOutfitItem.assetKey,
                                kind: .outfit,
                                label: unlockedOutfitItem.title(language: app.languageCode)
                            )
                            .accessibilityLabel(milestoneBadgeText)
                        } else {
                            HStack(spacing: 5) {
                                if isStageMilestone {
                                    StationerySparkleIcon(style: .lavender, size: 13.5)
                                }
                                Text(milestoneBadgeText)
                                    .font(PeelTypography.body(size: 12.5, weight: .bold))
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.78)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Palette.lavenderSoft, in: Capsule())
                            .overlay(Capsule().strokeBorder(Palette.lavender.opacity(0.65), lineWidth: 0.9))
                        }

                        if showDoubleOption {
                            StitchedPillButton(
                                role: isDoubleAdReady ? .primary : .cream,
                                fullWidth: true
                            ) {
                                guard !hasClaimed, isDoubleAdReady, !RewardedAdService.shared.isPresenting else { return }
                                Task {
                                    let outcome = await RewardedAdService.shared.requestReward(
                                        for: .levelUpDoubleGift,
                                        isPro: app.commerce.isPro,
                                        userID: app.commerce.currentUserId
                                    )
                                    if case .rewarded = outcome {
                                        hasClaimed = true
                                        let granted = await app.penguin.claimLevelUpGift(level: context.level, doubled: true)
                                        SoundPlayer.shared.playSFX(.fishChime, quietMode: quietMode)
                                        PeelHaptics.celebrate(quietMode: quietMode)
                                        if granted > 0 {
                                            app.showToast(app.format("fish.shortfall.claimedToast", granted))
                                        }
                                        dismiss()
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    if isWatching {
                                        ProgressView()
                                            .tint(Palette.stickerWhite)
                                    } else if isDoubleAdReady {
                                        if app.commerce.isPro {
                                            StickerImageView(asset: .badgeProCrown, size: CGSize(width: 17, height: 17))
                                        } else {
                                            StationeryPlayTicketIcon(size: 14.5)
                                        }
                                    }
                                    Text(!isDoubleAdReady
                                         ? app.text("ad.unavailableShort")
                                         : (isWatching
                                            ? app.text("ad.watchingShort")
                                            : (app.commerce.isPro
                                               ? app.format("penguin.levelUp.proDouble", doubleFish)
                                               : app.format("penguin.levelUp.watchDouble", doubleFish))))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                    StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 17, height: 17))
                                }
                            }
                            .disabled(hasClaimed || !isDoubleAdReady || RewardedAdService.shared.isPresenting)
                        }

                        StitchedPillButton(
                            app.format("penguin.levelUp.claimBase", baseFish),
                            role: .cream,
                            fullWidth: true,
                            compact: true
                        ) {
                            guard !hasClaimed else { return }
                            hasClaimed = true
                            Task {
                                let granted = await app.penguin.claimLevelUpGift(level: context.level, doubled: false)
                                SoundPlayer.shared.playSFX(.fishChime, quietMode: quietMode)
                                PeelHaptics.soft(quietMode: quietMode)
                                if granted > 0 {
                                    app.showToast(app.format("fish.shortfall.claimedToast", granted))
                                }
                                dismiss()
                            }
                        }
                        .disabled(hasClaimed || RewardedAdService.shared.isPresenting)
                    }
                    .frame(maxWidth: .infinity)
                }
                .overlay(alignment: .topLeading) {
                    WashiTapeStrip(style: .lavender, width: 72, height: 18, rotationDegrees: -16)
                        .offset(x: 10, y: -6)
                        .allowsHitTesting(false)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 20)
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()
            }
            .onDisappear {
                if !hasClaimed {
                    hasClaimed = true
                    let lv = context.level
                    let penguin = app.penguin
                    Task {
                        _ = await penguin.claimLevelUpGift(level: lv, doubled: false)
                    }
                }
            }
        }
        .presentationDetents([.height(415)])
        .presentationDragIndicator(.visible)
    }
}
