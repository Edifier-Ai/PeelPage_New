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
                // Warm cotton ruled ledger paper + subtle fiber grain
                RuledLedgerPaperBackground()
                    .ignoresSafeArea()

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
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Palette.paperCream.opacity(0.86))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Palette.stitchLine.opacity(0.75), lineWidth: 1)
                    )
                    .shadow(color: Palette.shadow.opacity(0.08), radius: 6, x: 0, y: 2)
            }
        }
    }

    private func ledgerRow(_ row: FishLedgerRecord) -> some View {
        HStack(spacing: 12) {
            StickerArtwork(name: iconName(for: row.reasonType), label: "", tint: Palette.butterSoft)
                .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(label(row.reasonType))
                    .font(PeelTypography.body(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text(row.createdAt.formatted(date: .abbreviated, time: .shortened))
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

    private func iconName(for reason: String) -> String {
        switch reason {
        case RewardCalculator.journalReason: return UIStickerAsset.navJournal.rawValue
        case RewardCalculator.streakReason, "quest", "achievement": return UIStickerAsset.badgeStreak.rawValue
        case "shop_purchase", "item_purchase": return UIStickerAsset.shopStorefront.rawValue
        case "gacha_pull", "gacha_refund": return "stk_item_gacha_box"
        case "adventure_return": return "stk_ui_world_map"
        case "feed_penguin": return "stk_ui_feed_bowl"
        case "mood_jar": return "stk_mood_happy"
        default: return UIStickerAsset.badgeFishCoin.rawValue
        }
    }

    private func label(_ reason: String) -> String {
        switch reason {
        case RewardCalculator.journalReason: return app.text("reason.journal")
        case RewardCalculator.streakReason: return app.text("reason.streak")
        case RewardCalculator.welcomeReason: return app.text("reason.welcome")
        case "shop_purchase": return app.text("reason.shop")
        case "item_purchase": return app.text("progress.reason.item_purchase")
        case "quest": return app.text("progress.reason.quest")
        case "achievement": return app.text("progress.reason.achievement")
        case "gacha_pull": return app.text("progress.reason.gacha_pull")
        case "gacha_refund": return app.text("progress.reason.gacha_refund")
        case "friend_greeting": return app.text("progress.reason.friend_greeting")
        case "adventure_return": return app.text("progress.reason.adventure_return")
        case "mood_jar": return app.text("progress.reason.mood_jar")
        case "return_gift": return app.text("progress.reason.return_gift")
        case "feed_penguin": return app.text("progress.reason.feed_penguin")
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
                var y: CGFloat = 24
                while y < size.height {
                    rules.move(to: CGPoint(x: 0, y: y))
                    rules.addLine(to: CGPoint(x: size.width, y: y))
                    y += spacing
                }
                context.stroke(rules, with: .color(Palette.stitchLine.opacity(0.32)), lineWidth: 0.75)

                // Classic warm vertical ledger margin rule
                var margin = Path()
                margin.move(to: CGPoint(x: 26, y: 0))
                margin.addLine(to: CGPoint(x: 26, y: size.height))
                context.stroke(margin, with: .color(Palette.coral.opacity(0.28)), lineWidth: 1.0)
            }
            .allowsHitTesting(false)

            PaperGrainOverlay(opacity: 0.06, seed: 0x4C45_4447)
        }
    }
}
