import StoreKit
import SwiftUI

struct PaywallView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var products: [Product] = []
    @State private var busyID: String?

    private let perkRows: [(icon: String, key: String)] = [
        ("icloud.fill", "platform.paywall.perkSync"),
        ("fish.fill", "platform.paywall.perkShop"),
        ("doc.richtext.fill", "platform.paywall.perkPaper"),
        ("sparkles", "platform.paywall.perkMonthlySet"),
        ("map.fill", "platform.paywall.perkAdventure"),
        ("snowflake", "platform.paywall.perkFreeze"),
        ("photo.on.rectangle.angled", "platform.paywall.perkCustomSticker")
    ]

    var body: some View {
        let _ = app.commerce.snapshot
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        StickerImageView(asset: .badgeProCrown, size: CGSize(width: 56, height: 56), tiltDegrees: -3)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(app.text("paywall.title"))
                                    .font(.system(.title2, design: .rounded).weight(.semibold))
                                    .foregroundStyle(Palette.ink)
                                Text(app.text("platform.paywall.zeroAds"))
                                    .font(.system(.caption2, design: .rounded).weight(.semibold))
                                    .foregroundStyle(Palette.ink)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Palette.sage.opacity(0.28), in: Capsule())
                            }
                            Text(app.text("paywall.perks"))
                                .font(.system(.subheadline, design: .rounded))
                                .foregroundStyle(Palette.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Text(app.text("paywall.body"))
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    perkMatrixCard

                    Text(app.text("paywall.trial"))
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Palette.inkSecondary)

                    if app.commerce.isPro {
                        Text(app.text("paywall.current"))
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Palette.ink)
                    }

                    ForEach(Billing.offers) { offer in
                        plan(offer)
                    }

                    if products.isEmpty {
                        Text(app.text("paywall.unavailable"))
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Palette.inkTertiary)
                    }

                    Button(app.text("paywall.restore")) {
                        Task { await Billing.restore(app: app) }
                    }
                    .buttonStyle(PaperButtonStyle(role: .quiet))
                }
                .padding(20)
            }
            .background(Palette.canvas)
            .navigationTitle(app.text("paywall.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
        }
        .task {
            AnalyticsService.shared.track("paywall_view", properties: ["is_pro": app.commerce.isPro ? "true" : "false"])
            products = (try? await Product.products(for: Billing.productIDs)) ?? []
        }
        .presentationDetents([.large])
    }

    private var perkMatrixCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(perkRows, id: \.key) { item in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: item.icon)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Palette.lavender)
                        .frame(width: 22, alignment: .center)
                    Text(app.text(item.key))
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private func plan(_ offer: Billing.Offer) -> some View {
        let product = products.first { $0.id == offer.id }
        let price = product?.displayPrice ?? offer.fallbackPrice
        return Button {
            guard let product, busyID == nil else { return }
            busyID = offer.id
            AnalyticsService.shared.track("paywall_purchase_tap", properties: ["offer_id": offer.id])
            Task {
                await Billing.purchase(product, app: app)
                busyID = nil
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(app.text(offer.titleKey))
                            .font(.system(.headline, design: .rounded))
                        if offer.id == Billing.lifetimeID {
                            Text(app.text("platform.paywall.lifetimeBadge"))
                                .font(.system(.caption2, design: .rounded).weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Palette.fish.opacity(0.28), in: Capsule())
                        }
                    }
                    Text(price)
                        .font(.system(.subheadline, design: .rounded).monospacedDigit())
                }
                Spacer()
                if busyID == offer.id {
                    ProgressView()
                }
            }
            .foregroundStyle(Palette.ink)
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(offer.highlighted ? Palette.lavender.opacity(0.28) : Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(offer.highlighted ? Palette.lavender : Palette.line, lineWidth: offer.highlighted ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(product == nil || busyID != nil)
        .accessibilityLabel("\(app.text(offer.titleKey)) \(price)")
    }
}
