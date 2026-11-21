import StoreKit
import SwiftUI

struct PaywallView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var products: [Product] = []
    @State private var busyID: String?

    var body: some View {
        let _ = app.commerce.snapshot
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        StickerImageView(asset: .badgeProCrown, size: CGSize(width: 56, height: 56), tiltDegrees: -3)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.text("paywall.title"))
                                .font(.system(.title2, design: .rounded).weight(.semibold))
                                .foregroundStyle(Palette.ink)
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
            products = (try? await Product.products(for: Billing.productIDs)) ?? []
        }
        .presentationDetents([.large])
    }

    private func plan(_ offer: Billing.Offer) -> some View {
        let product = products.first { $0.id == offer.id }
        let price = product?.displayPrice ?? offer.fallbackPrice
        return Button {
            guard let product, busyID == nil else { return }
            busyID = offer.id
            Task {
                await Billing.purchase(product, app: app)
                busyID = nil
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.text(offer.titleKey))
                        .font(.system(.headline, design: .rounded))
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
