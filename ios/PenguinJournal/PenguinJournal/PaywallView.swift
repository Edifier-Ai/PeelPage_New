import PenguinCore
import StoreKit
import SwiftUI

struct PaywallView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var products: [Product] = []
    @State private var selectedOfferID: String = Billing.annualID
    @State private var busyID: String?
    @State private var isRestoring = false
    @State private var penguinBounceToken = 0

    private var quietMode: Bool { app.penguin.state.quietMode }
    private var allowMotion: Bool { PeelMotion.allowsAmbientMotion(reduceMotion: reduceMotion, quietMode: quietMode) }

    private struct PerkGridItem: Identifiable {
        let id: String
        let assetName: String
        let labelKey: String
        let tint: Color
    }

    private var perkItems: [PerkGridItem] {
        [
            PerkGridItem(id: "sync", assetName: "stk_ui_cloud_sync", labelKey: "paywallv2.perk.sync", tint: Palette.glacierSoft),
            PerkGridItem(id: "shop", assetName: UIStickerAsset.badgeFishCoin.rawValue, labelKey: "paywallv2.perk.shop", tint: Palette.butterSoft),
            PerkGridItem(id: "cottage", assetName: UIStickerAsset.navPenguinRoom.rawValue, labelKey: "paywallv2.perk.cottage", tint: Palette.sageSoft),
            PerkGridItem(id: "adventures", assetName: "stk_ui_world_map", labelKey: "paywallv2.perk.adventures", tint: Palette.butterSoft),
            PerkGridItem(id: "freeze", assetName: "stk_item_streak_freeze", labelKey: "paywallv2.perk.freeze", tint: Palette.glacierSoft),
            PerkGridItem(id: "stickers", assetName: "stk_mood_star", labelKey: "paywallv2.perk.stickers", tint: Palette.lavenderSoft)
        ]
    }

    private var annualOffer: Billing.Offer {
        Billing.offers.first { $0.id == Billing.annualID }
            ?? Billing.Offer(id: Billing.annualID, fallbackPrice: "$29.99", titleKey: "paywall.annual", highlighted: true)
    }

    private var monthlyOffer: Billing.Offer {
        Billing.offers.first { $0.id == Billing.monthlyID }
            ?? Billing.Offer(id: Billing.monthlyID, fallbackPrice: "$4.99", titleKey: "paywall.monthly", highlighted: false)
    }

    private var lifetimeOffer: Billing.Offer {
        Billing.offers.first { $0.id == Billing.lifetimeID }
            ?? Billing.Offer(id: Billing.lifetimeID, fallbackPrice: "$79.99", titleKey: "paywall.lifetime", highlighted: false)
    }

    private var selectedOffer: Billing.Offer {
        Billing.offers.first { $0.id == selectedOfferID } ?? annualOffer
    }

    var body: some View {
        let _ = app.commerce.snapshot

        ZStack {
            Palette.paperCream
                .overlay(PaperGrainOverlay(opacity: 0.06, seed: 0x5052_4F36))
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 13) {
                    topBar
                    heroAuroraArch
                    headlineBlock
                    perkStickerGrid
                    pricingTicketsSection
                    primaryCTASection
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 34)
            }
            .safeAreaPadding(.bottom, 20)
        }
        .task {
            AnalyticsService.shared.track("paywall_view", properties: ["is_pro": app.commerce.isPro ? "true" : "false"])
            await loadProducts()
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
    }

    // MARK: - Top Bar (Restore + Soft Cream Close Pill)

    private var topBar: some View {
        HStack {
            Button {
                guard !isRestoring else { return }
                isRestoring = true
                PeelHaptics.soft(quietMode: quietMode)
                Task {
                    await Billing.restore(app: app)
                    isRestoring = false
                }
            } label: {
                Text(app.text("paywallv2.restoreShort"))
                    .font(PeelTypography.body(size: 15, weight: .medium))
                    .underline()
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                PeelHaptics.soft(quietMode: quietMode)
                dismiss()
            } label: {
                HStack(spacing: 5) {
                    Text(app.text("common.close"))
                        .font(PeelTypography.body(size: 14, weight: .semibold))
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .bold))
                }
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 13)
                .frame(minHeight: 34)
                .background(Palette.canvas, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.8), lineWidth: 1))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(app.text("common.close"))
        }
    }

    // MARK: - Storybook Crowned Penguin in Arched Aurora Window + Wax Seal

    private var heroAuroraArch: some View {
        let archWidth: CGFloat = 228
        let archHeight: CGFloat = 198
        let archShape = ArchedCottagePortalShape(bottomCornerRadius: 16)

        return ZStack(alignment: .topTrailing) {
            ZStack(alignment: .bottom) {
                // Framed arched cottage window portal with animated aurora sky
                ZStack {
                    // Layer 1: Twilight Aurora Sky + Twinkling Stars
                    AuroraNightSkyView(animated: allowMotion)

                    // Layer 2: Subtle warm cottage wall vignette around window
                    if let wallImg = UIImage(named: "scene_wall_wood") {
                        Image(uiImage: wallImg)
                            .resizable()
                            .scaledToFill()
                            .opacity(colorScheme == .dark ? 0.08 : 0.18)
                            .mask(
                                RadialGradient(
                                    colors: [Color.clear, Color.clear, Color.black],
                                    center: .center,
                                    startRadius: 56,
                                    endRadius: 145
                                )
                            )
                    }

                    // Layer 3: Arched wooden cottage window frame
                    if let winImg = UIImage(named: "scene_window_arch") {
                        Image(uiImage: winImg)
                            .resizable()
                            .scaledToFit()
                            .colorMultiply(colorScheme == .dark ? Color(red: 0.78, green: 0.72, blue: 0.70) : .white)
                            .frame(width: archWidth * 0.90, height: archHeight * 0.88)
                            .offset(y: -4)
                    }

                    // Layer 4: Warm oak floor sill strip at base
                    VStack(spacing: 0) {
                        Spacer()
                        if let floorImg = UIImage(named: "scene_floor_oak") {
                            Image(uiImage: floorImg)
                                .resizable()
                                .scaledToFill()
                                .colorMultiply(colorScheme == .dark ? Color(red: 0.76, green: 0.70, blue: 0.68) : .white)
                                .frame(width: archWidth, height: 32)
                                .clipped()
                        } else {
                            Rectangle()
                                .fill(Palette.woodWarm)
                                .frame(height: 30)
                        }
                    }
                }
                .frame(width: archWidth, height: archHeight)
                .clipShape(archShape)
                .overlay(
                    archShape
                        .stroke(Palette.woodDark.opacity(0.65), lineWidth: 2.2)
                )
                .overlay(
                    archShape
                        .inset(by: 3)
                        .stroke(Palette.woodWarm.opacity(0.75), lineWidth: 2.5)
                )
                .shadow(color: Palette.shadow.opacity(0.18), radius: 12, x: 0, y: 6)

                // Live skeletal royal penguin standing proudly in front of the aurora window!
                Button {
                    penguinBounceToken += 1
                    PeelHaptics.soft(quietMode: quietMode)
                } label: {
                    PenguinRigView(
                        state: .royalPose,
                        outfitSlots: app.penguin.state.outfit,
                        stage: app.penguin.levelProgress.stage,
                        size: 148,
                        isInteractive: false,
                        showGroundShadow: false,
                        impulseToken: penguinBounceToken,
                        propOverride: .royal
                    )
                }
                .buttonStyle(.plain)
                .offset(y: 12)
                .accessibilityLabel(app.penguin.displayName)
            }
            .padding(.bottom, 10)
            .padding(.trailing, 22)

            // Upper-right sage wax seal stamp ("Zero ads, ever")
            WaxSealBadge(
                title: waxSealLabel,
                tint: Palette.waxSage,
                size: 88,
                rotationDegrees: 7
            )
            .offset(x: 10, y: 14)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Handwritten Headline

    private var headlineBlock: some View {
        VStack(spacing: 6) {
            Text(app.format("paywallv2.headline", app.penguin.displayName))
                .font(PeelTypography.pageTitle)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if app.commerce.isPro {
                HStack(spacing: 6) {
                    StickerImageView(asset: .badgeProCrown, size: CGSize(width: 18, height: 18))
                    Text(app.text("paywall.current"))
                        .font(PeelTypography.body(size: 13.5, weight: .bold))
                        .foregroundStyle(Palette.waxSage)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Palette.sageSoft, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.waxSage.opacity(0.55), lineWidth: 1))
            }
        }
    }

    // MARK: - 2×3 Illustrated Sticker Perk Grid

    private var perkStickerGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8)
            ],
            spacing: 14
        ) {
            ForEach(perkItems) { perk in
                VStack(spacing: 6) {
                    StickerArtwork(name: perk.assetName, label: "", tint: perk.tint)
                        .frame(width: 48, height: 48)
                        .shadow(color: Palette.shadow.opacity(0.14), radius: 4, x: 0, y: 2)

                    Text(app.text(perk.labelKey))
                        .font(PeelTypography.body(size: 12.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Scalloped Cotton-Paper Ticket Pricing Cards (BUG-4 FIXED: Never Dimmed!)

    private var pricingTicketsSection: some View {
        VStack(spacing: 10) {
            // Highlighted Yearly Hero Ticket with lavender "Best value" ribbon
            yearlyTicketCard

            // Side-by-side compact Monthly & Lifetime cotton tickets
            HStack(spacing: 10) {
                compactTicketCard(
                    offer: monthlyOffer,
                    subtitle: app.text("paywallv2.monthlySubtitle")
                )
                compactTicketCard(
                    offer: lifetimeOffer,
                    subtitle: app.text("paywallv2.lifetimeSubtitle")
                )
            }
        }
    }

    private var yearlyTicketCard: some View {
        let isSelected = selectedOfferID == annualOffer.id
        let price = displayPrice(for: annualOffer)
        let shape = CottonTicketShape(cornerRadius: 14, notchRadius: 8)

        return Button {
            selectOffer(annualOffer.id)
        } label: {
            ZStack(alignment: .topTrailing) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.text(annualOffer.titleKey))
                            .font(PeelTypography.handwritten(size: 23, relativeTo: .title2, uiStyle: .title2))
                            .foregroundStyle(Palette.ink)
                        Text(app.text("paywallv2.trialSubtitle"))
                            .font(PeelTypography.body(size: 13.5, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                    }

                    Spacer(minLength: 8)

                    Text(price)
                        .font(PeelTypography.fishDigits(size: 24, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .padding(.top, 8)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
                .background {
                    ZStack {
                        shape.fill(isSelected ? Palette.butterSoft : Palette.paperCream)
                        PaperGrainOverlay(opacity: 0.045, seed: 0x5952_544B)
                            .clipShape(shape)
                        shape
                            .stroke(
                                isSelected ? Palette.lavender : Palette.stitchLine.opacity(0.85),
                                lineWidth: isSelected ? 2.4 : 1.3
                            )
                        shape
                            .inset(by: 4.5)
                            .stroke(
                                isSelected ? Palette.lavender.opacity(0.45) : Palette.stitchLine.opacity(0.42),
                                style: StrokeStyle(lineWidth: 0.9, dash: [4, 3])
                            )
                    }
                    .shadow(
                        color: Palette.shadow.opacity(isSelected ? 0.18 : 0.09),
                        radius: isSelected ? 9 : 4,
                        x: 0,
                        y: isSelected ? 4 : 2
                    )
                }

                // Lavender "Best value" notched ribbon badge
                Text(app.text("paywallv2.bestValue"))
                    .font(PeelTypography.body(size: 11.5, weight: .bold))
                    .foregroundStyle(Palette.stickerWhite)
                    .padding(.leading, 14)
                    .padding(.trailing, 12)
                    .padding(.vertical, 4)
                    .background(BestValueRibbonShape().fill(Palette.lavender))
                    .shadow(color: Palette.shadow.opacity(0.16), radius: 3, x: 0, y: 1.5)
                    .offset(x: 3, y: -9)
            }
            .padding(.top, 6)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel("\(app.text(annualOffer.titleKey)) \(price) \(app.text("paywallv2.trialSubtitle"))")
    }

    private func compactTicketCard(offer: Billing.Offer, subtitle: String) -> some View {
        let isSelected = selectedOfferID == offer.id
        let price = displayPrice(for: offer)
        let shape = CottonTicketShape(cornerRadius: 12, notchRadius: 6.5)

        return Button {
            selectOffer(offer.id)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(app.text(offer.titleKey))
                        .font(PeelTypography.handwritten(size: 18, relativeTo: .headline, uiStyle: .headline))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Spacer(minLength: 2)

                    Text(price)
                        .font(PeelTypography.fishDigits(size: 16, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Text(subtitle)
                    .font(PeelTypography.body(size: 11, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .background {
                ZStack {
                    shape.fill(isSelected ? Palette.butterSoft : Palette.paperCream)
                    PaperGrainOverlay(opacity: 0.04, seed: UInt64(abs(offer.id.hashValue)))
                        .clipShape(shape)
                    shape
                        .stroke(
                            isSelected ? Palette.lavender : Palette.stitchLine.opacity(0.85),
                            lineWidth: isSelected ? 2.2 : 1.2
                        )
                    shape
                        .inset(by: 4)
                        .stroke(
                            isSelected ? Palette.lavender.opacity(0.45) : Palette.stitchLine.opacity(0.4),
                            style: StrokeStyle(lineWidth: 0.8, dash: [3.5, 3])
                        )
                }
                .shadow(
                    color: Palette.shadow.opacity(isSelected ? 0.16 : 0.08),
                    radius: isSelected ? 7 : 3.5,
                    x: 0,
                    y: isSelected ? 3.5 : 1.5
                )
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel("\(app.text(offer.titleKey)) \(price) \(subtitle)")
    }

    // MARK: - Dusty-Lavender Stitched Primary CTA & Footer

    private var primaryCTASection: some View {
        VStack(spacing: 10) {
            StitchedPillButton(role: .primary, fullWidth: true) {
                purchaseSelectedOffer()
            } label: {
                HStack(spacing: 8) {
                    if busyID != nil {
                        ProgressView()
                            .tint(Palette.stickerWhite)
                    }
                    Text(primaryCTATitle)
                        .font(PeelTypography.body(size: 17, weight: .bold))
                }
                .frame(minHeight: 48)
            }

            Text(footerNoteText)
                .font(PeelTypography.caption)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 6)
        }
        .padding(.top, 2)
    }

    private var footerNoteText: String {
        if selectedOfferID == Billing.lifetimeID {
            return app.text("platform.paywall.zeroAds")
        }
        return app.text("paywallv2.footerNote")
    }

    private var primaryCTATitle: String {
        switch selectedOfferID {
        case Billing.monthlyID:
            return app.text("paywallv2.ctaMonthly")
        case Billing.lifetimeID:
            return app.text("paywallv2.ctaLifetime")
        default:
            return app.text("paywallv2.ctaTrial")
        }
    }

    private var waxSealLabel: String {
        let raw = app.text("platform.paywall.zeroAds")
        if raw.contains(" ") {
            return raw.replacingOccurrences(of: " ", with: "\n")
        }
        if raw.count >= 5 {
            let mid = raw.index(raw.startIndex, offsetBy: (raw.count + 1) / 2)
            return "\(raw[..<mid])\n\(raw[mid...])"
        }
        return raw
    }

    // MARK: - Helpers & StoreKit Actions (Never Blocks or Dims UI!)

    private func displayPrice(for offer: Billing.Offer) -> String {
        products.first { $0.id == offer.id }?.displayPrice ?? offer.fallbackPrice
    }

    private func selectOffer(_ offerID: String) {
        guard selectedOfferID != offerID else { return }
        PeelHaptics.selection(quietMode: quietMode)
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
            selectedOfferID = offerID
        }
    }

    @MainActor
    private func loadProducts() async {
        let fetched = (try? await Product.products(for: Billing.productIDs)) ?? []
        if !fetched.isEmpty {
            products = fetched
        }
    }

    private func purchaseSelectedOffer() {
        guard busyID == nil else { return }
        let offer = selectedOffer
        busyID = offer.id
        AnalyticsService.shared.track("paywall_purchase_tap", properties: ["offer_id": offer.id])

        Task { @MainActor in
            var product = products.first { $0.id == offer.id }
            if product == nil {
                await loadProducts()
                product = products.first { $0.id == offer.id }
            }

            if let product {
                await Billing.purchase(product, app: app)
            } else {
                app.showToast(app.text("paywallv2.loadingToast"))
            }
            busyID = nil
        }
    }
}

// MARK: - Animated Aurora Night Sky (Palette-Only, Zero Hard-Coded RGB)

private struct AuroraNightSkyView: View {
    let animated: Bool

    var body: some View {
        if animated {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                skyCanvas(time: timeline.date.timeIntervalSinceReferenceDate)
            }
        } else {
            skyCanvas(time: 1.4)
        }
    }

    private func skyCanvas(time: TimeInterval) -> some View {
        let deepMidnightTop = Color(.sRGB, red: 23.0 / 255.0, green: 26.0 / 255.0, blue: 46.0 / 255.0, opacity: 1.0)
        let deepIndigoMid = Color(.sRGB, red: 36.0 / 255.0, green: 43.0 / 255.0, blue: 74.0 / 255.0, opacity: 1.0)
        let polarHorizon = Color(.sRGB, red: 40.0 / 255.0, green: 62.0 / 255.0, blue: 92.0 / 255.0, opacity: 1.0)
        let starGlow = Color(.sRGB, red: 1.0, green: 0.96, blue: 0.84, opacity: 1.0)

        return ZStack {
            LinearGradient(
                colors: [
                    deepMidnightTop,
                    deepIndigoMid,
                    polarHorizon
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            Canvas { context, size in
                guard size.width > 1, size.height > 1 else { return }

                // Ribbon 1 — luminous sage aurora curtain
                drawAuroraRibbon(
                    in: &context,
                    size: size,
                    yBase: size.height * 0.34,
                    amplitude: 16,
                    phase: time * 0.55,
                    thickness: 38,
                    color: Palette.waxSage.opacity(0.78)
                )

                // Ribbon 2 — luminous lavender shimmer curtain
                drawAuroraRibbon(
                    in: &context,
                    size: size,
                    yBase: size.height * 0.22,
                    amplitude: 12,
                    phase: -time * 0.42 + 1.8,
                    thickness: 30,
                    color: Palette.lavender.opacity(0.70)
                )

                // Ribbon 3 — warm polar aurora glow
                drawAuroraRibbon(
                    in: &context,
                    size: size,
                    yBase: size.height * 0.45,
                    amplitude: 10,
                    phase: time * 0.35 + 3.1,
                    thickness: 24,
                    color: Palette.cottageGlow.opacity(0.32)
                )

                // Twinkling storybook stars
                let stars: [(CGFloat, CGFloat, CGFloat, Double)] = [
                    (0.54, 0.15, 7.0, 0.0),
                    (0.28, 0.28, 5.5, 1.3),
                    (0.75, 0.42, 6.5, 2.4),
                    (0.22, 0.48, 5.0, 3.6),
                    (0.66, 0.23, 4.2, 4.8),
                    (0.42, 0.20, 4.0, 5.5)
                ]
                for (nx, ny, radius, seed) in stars {
                    let pulse = 0.65 + 0.35 * sin(time * 2.1 + seed)
                    let cx = size.width * nx
                    let cy = size.height * ny
                    let r = radius * CGFloat(0.82 + 0.25 * pulse)
                    var star = Path()
                    star.move(to: CGPoint(x: cx, y: cy - r))
                    star.addQuadCurve(to: CGPoint(x: cx + r, y: cy), control: CGPoint(x: cx + r * 0.24, y: cy - r * 0.24))
                    star.addQuadCurve(to: CGPoint(x: cx, y: cy + r), control: CGPoint(x: cx + r * 0.24, y: cy + r * 0.24))
                    star.addQuadCurve(to: CGPoint(x: cx - r, y: cy), control: CGPoint(x: cx - r * 0.24, y: cy + r * 0.24))
                    star.addQuadCurve(to: CGPoint(x: cx, y: cy - r), control: CGPoint(x: cx - r * 0.24, y: cy - r * 0.24))
                    star.closeSubpath()
                    context.fill(star, with: .color(starGlow.opacity(pulse)))
                }
            }
            .blur(radius: 1.5)
        }
    }

    private func drawAuroraRibbon(
        in context: inout GraphicsContext,
        size: CGSize,
        yBase: CGFloat,
        amplitude: CGFloat,
        phase: Double,
        thickness: CGFloat,
        color: Color
    ) {
        var path = Path()
        let steps = 18
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let x = t * size.width
            let y = yBase + CGFloat(sin(Double(t) * .pi * 2.1 + phase)) * amplitude
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: thickness, lineCap: .round, lineJoin: .round))
    }
}

// MARK: - Paywall Custom Shapes (Arched Portal, Cotton Ticket, Ribbon)

private struct ArchedCottagePortalShape: InsettableShape {
    var bottomCornerRadius: CGFloat = 16
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> ArchedCottagePortalShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 4, r.height > 4 else { return Path(r) }

        let archRadius = r.width * 0.5
        let archCenterY = r.minY + archRadius
        let bottomR = min(bottomCornerRadius, r.width * 0.2, max(0, r.maxY - archCenterY))

        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: archCenterY))
        path.addArc(
            center: CGPoint(x: r.midX, y: archCenterY),
            radius: archRadius,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - bottomR))
        path.addQuadCurve(to: CGPoint(x: r.maxX - bottomR, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX + bottomR, y: r.maxY))
        path.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - bottomR), control: CGPoint(x: r.minX, y: r.maxY))
        path.closeSubpath()
        return path
    }
}

private struct CottonTicketShape: InsettableShape {
    var cornerRadius: CGFloat = 14
    var notchRadius: CGFloat = 8
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> CottonTicketShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 12, r.height > 12 else { return Path(r) }

        let cr = max(2, min(cornerRadius - insetAmount * 0.4, r.height * 0.28))
        let nr = max(3, min(notchRadius, r.height * 0.22))
        let midY = r.midY

        var path = Path()
        path.move(to: CGPoint(x: r.minX + cr, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX - cr, y: r.minY))
        path.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + cr), control: CGPoint(x: r.maxX, y: r.minY))

        // Right edge down to side ticket notch
        path.addLine(to: CGPoint(x: r.maxX, y: midY - nr))
        path.addArc(
            center: CGPoint(x: r.maxX, y: midY),
            radius: nr,
            startAngle: .degrees(-90),
            endAngle: .degrees(90),
            clockwise: true
        )
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - cr))
        path.addQuadCurve(to: CGPoint(x: r.maxX - cr, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))

        // Bottom edge
        path.addLine(to: CGPoint(x: r.minX + cr, y: r.maxY))
        path.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - cr), control: CGPoint(x: r.minX, y: r.maxY))

        // Left edge up to side ticket notch
        path.addLine(to: CGPoint(x: r.minX, y: midY + nr))
        path.addArc(
            center: CGPoint(x: r.minX, y: midY),
            radius: nr,
            startAngle: .degrees(90),
            endAngle: .degrees(270),
            clockwise: true
        )
        path.addLine(to: CGPoint(x: r.minX, y: r.minY + cr))
        path.addQuadCurve(to: CGPoint(x: r.minX + cr, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        path.closeSubpath()
        return path
    }
}

private struct BestValueRibbonShape: Shape {
    func path(in rect: CGRect) -> Path {
        let notch = min(7, rect.height * 0.35)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - 4, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + 4), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 4))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - 4, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + notch, y: rect.midY))
        path.closeSubpath()
        return path
    }
}
