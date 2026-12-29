import PenguinCore
import SwiftUI

struct FishLedgerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private var rows: [FishLedgerRecord] {
        let _ = app.commerce.snapshot
        return app.commerce.ledger()
    }

    private var totalEarned: Int {
        rows.filter { $0.delta > 0 }.reduce(0) { $0 + $1.delta }
    }

    private var totalSpent: Int {
        rows.filter { $0.delta < 0 }.reduce(0) { $0 + abs($1.delta) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                // Warm cotton paper fills behind status/nav bar cleanly (no margin rule slicing Close button!)
                Palette.paperCream
                    .ignoresSafeArea()

                RuledLedgerPaperBackground()
                    .ignoresSafeArea(edges: .bottom)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        balanceHeaderCard

                        if rows.isEmpty {
                            EmptyStage(
                                asset: .badgeFishCoin,
                                title: app.text("ledger.title"),
                                bodyText: app.text("ledger.empty")
                            )
                            .padding(.top, 12)
                        } else {
                            ledgerEntriesSection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle(app.text("ledger.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) {
                        PeelHaptics.soft(quietMode: app.penguin.state.quietMode)
                        dismiss()
                    }
                }
            }
        }
    }

    // MARK: - Handwritten Balance Header Card

    private var balanceHeaderCard: some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18),
            seed: 55
        ) {
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Palette.cottageGlow.opacity(0.6))
                            .frame(width: 60, height: 60)
                        StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 48, height: 48), tiltDegrees: -5)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.text("ledgerv2.balanceLabel"))
                            .font(PeelTypography.handwritten(size: 18, relativeTo: .subheadline, uiStyle: .subheadline))
                            .foregroundStyle(Palette.inkSecondary)

                        Text("\(app.commerce.balance)")
                            .font(PeelTypography.fishDigits(size: 32, weight: .bold))
                            .foregroundStyle(Palette.ink)
                    }

                    Spacer(minLength: 0)
                }

                if !rows.isEmpty {
                    HStack(spacing: 10) {
                        summaryBadge(
                            title: app.text("ledgerv2.earned"),
                            amount: totalEarned > 0 ? "+\(totalEarned)" : "0",
                            tint: Palette.sageSoft,
                            accent: Palette.waxSage
                        )
                        summaryBadge(
                            title: app.text("ledgerv2.spent"),
                            amount: totalSpent > 0 ? "-\(totalSpent)" : "0",
                            tint: Palette.butterSoft,
                            accent: Palette.coral
                        )
                    }
                }
            }
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: .butter, width: 78, height: 18, rotationDegrees: -2)
                .offset(y: -8)
        }
    }

    private func summaryBadge(title: String, amount: String, tint: Color, accent: Color) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(PeelTypography.caption)
                .foregroundStyle(Palette.inkSecondary)
            Spacer(minLength: 4)
            Text(amount)
                .font(PeelTypography.fishDigits(size: 13.5, weight: .bold))
                .foregroundStyle(accent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(tint.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Palette.stitchLine.opacity(0.6), style: StrokeStyle(lineWidth: 0.9, dash: [3.5, 2.5]))
        )
    }

    // MARK: - Ruled Ledger Entries

    private var ledgerEntriesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(app.text("ledgerv2.entriesHeader"))
                .font(PeelTypography.sectionTitle)
                .foregroundStyle(Palette.ink)
                .padding(.leading, 18)

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.idempotencyKey) { index, row in
                    ledgerRow(row)

                    if index < rows.count - 1 {
                        LedgerDashedRule()
                            .stroke(Palette.stitchLine.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .frame(height: 1)
                            .padding(.horizontal, 14)
                    }
                }
            }
            .padding(.vertical, 6)
            .background {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Palette.paperCream.opacity(0.92))

                    // Classic vertical coral margin rule tucked neatly inside the ledger entries card
                    Rectangle()
                        .fill(Palette.coral.opacity(0.28))
                        .frame(width: 1)
                        .padding(.leading, 50)
                        .padding(.vertical, 8)
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Palette.stitchLine.opacity(0.75), lineWidth: 1)
                )
                .shadow(color: Palette.shadow.opacity(0.08), radius: 6, x: 0, y: 2)
            }
        }
    }

    private func ledgerRow(_ row: FishLedgerRecord) -> some View {
        let formattedDate = row.createdAt.formatted(
            Date.FormatStyle(date: .abbreviated, time: .shortened)
                .locale(Locale(identifier: app.languageCode))
        )

        return HStack(spacing: 14) {
            StickerArtwork(name: iconName(for: row), label: "", tint: Palette.butterSoft)
                .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(label(for: row))
                    .font(PeelTypography.body(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text(formattedDate)
                    .font(PeelTypography.caption)
                    .foregroundStyle(Palette.inkTertiary)
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                Text(signed(row.delta))
                    .font(PeelTypography.fishDigits(size: 15.5, weight: .bold))
                    .foregroundStyle(row.delta < 0 ? Palette.coral : Palette.waxSage)
                StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 16, height: 16))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                (row.delta < 0 ? Palette.butterSoft : Palette.sageSoft).opacity(0.65),
                in: Capsule()
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func iconName(for row: FishLedgerRecord) -> String {
        if row.reasonType == "item_purchase" {
            if row.refID == GachaEngine.pullItemID { return "stk_item_gacha_box" }
            if row.refID.hasPrefix("food_") { return "stk_ui_feed_bowl" }
        }
        switch row.reasonType {
        case RewardCalculator.journalReason: return UIStickerAsset.navJournal.rawValue
        case RewardCalculator.streakReason, "quest", "achievement": return UIStickerAsset.badgeStreak.rawValue
        case "shop_purchase", "item_purchase", "gift_sticker_pack": return UIStickerAsset.shopStorefront.rawValue
        case "gacha_pull", "gacha_draw", "gacha_refund": return "stk_item_gacha_box"
        case "adventure_return", "adventure_reward": return "stk_ui_world_map"
        case "seasonal_event": return "stk_ui_event_lantern"
        case "feed_penguin": return "stk_ui_feed_bowl"
        case "penguin_energized_bonus", "penguin_level_gift", "penguin_level_gift_double": return UIStickerAsset.navPenguinRoom.rawValue
        case "ad_fish_topup": return UIStickerAsset.badgeFishCoin.rawValue
        case "mood_jar": return "stk_mood_happy"
        case "welcome_gift", "announcement_gift", "return_gift", "starter_pack": return UIStickerAsset.badgeFishCoin.rawValue
        default: return UIStickerAsset.badgeFishCoin.rawValue
        }
    }

    private func label(for row: FishLedgerRecord) -> String {
        if row.reasonType == "item_purchase" {
            if row.refID == GachaEngine.pullItemID { return app.text("progress.reason.gacha_pull") }
            if row.refID.hasPrefix("food_") { return app.text("progress.reason.feed_penguin") }
        }
        switch row.reasonType {
        case RewardCalculator.journalReason: return app.text("reason.journal")
        case RewardCalculator.streakReason: return app.text("reason.streak")
        case RewardCalculator.welcomeReason, "welcome_gift": return app.text("ledgerv2.reason.welcome_gift")
        case "starter_pack": return app.text("ledgerv2.reason.starter_pack")
        case "announcement_gift": return app.text("ledgerv2.reason.announcement_gift")
        case "shop_purchase": return app.text("reason.shop")
        case "item_purchase": return app.text("progress.reason.item_purchase")
        case "gift_sticker_pack": return app.text("ledgerv2.reason.gift_sticker_pack")
        case "quest": return app.text("progress.reason.quest")
        case "achievement": return app.text("progress.reason.achievement")
        case "gacha_pull": return app.text("progress.reason.gacha_pull")
        case "gacha_draw": return app.text("ledgerv2.reason.gacha_draw")
        case "gacha_refund": return app.text("progress.reason.gacha_refund")
        case "friend_greeting": return app.text("progress.reason.friend_greeting")
        case "adventure_return", "adventure_reward": return app.text("progress.reason.adventure_return")
        case "seasonal_event": return app.text("ledgerv2.reason.seasonal_event")
        case "mood_jar": return app.text("progress.reason.mood_jar")
        case "return_gift": return app.text("progress.reason.return_gift")
        case "feed_penguin": return app.text("progress.reason.feed_penguin")
        case "penguin_energized_bonus": return app.text("ledgerv2.reason.penguin_energized")
        case "penguin_level_gift", "penguin_level_gift_double": return app.text("ledgerv2.reason.penguin_level_gift")
        case "ad_fish_topup": return app.text("ledgerv2.reason.ad_fish_topup")
        default: return app.text("reason.admin")
        }
    }

    private func signed(_ delta: Int) -> String {
        delta > 0 ? "+\(delta)" : "\(delta)"
    }
}

// MARK: - Ruled Cotton Ledger Paper Background

private struct LedgerDashedRule: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

private struct RuledLedgerPaperBackground: View {
    var body: some View {
        ZStack {
            Palette.paperCream

            Canvas { context, size in
                guard size.width > 1, size.height > 1 else { return }
                let spacing: CGFloat = 28
                var rules = Path()
                var y: CGFloat = 18
                while y < size.height {
                    rules.move(to: CGPoint(x: 0, y: y))
                    rules.addLine(to: CGPoint(x: size.width, y: y))
                    y += spacing
                }
                context.stroke(rules, with: .color(Palette.stitchLine.opacity(0.28)), lineWidth: 0.75)
            }
            .allowsHitTesting(false)

            PaperGrainOverlay(opacity: 0.06, seed: 0x4C45_4447)
        }
    }
}
