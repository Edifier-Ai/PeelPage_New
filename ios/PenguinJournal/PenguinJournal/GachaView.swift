import PenguinCore
import SwiftUI

enum GachaLocalStore {
    private static let ownedKey = "peel.progress.gacha.owned"

    static func ownedIDs() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: ownedKey) ?? [])
    }

    static func markOwned(_ id: String) {
        var set = ownedIDs()
        set.insert(id)
        UserDefaults.standard.set(Array(set), forKey: ownedKey)
    }
}

struct GachaView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var ownedIDs: Set<String> = []
    @State private var lastResult: GachaDrawResult?
    @State private var pulling = false
    @State private var pulse = false

    private var gachaBoxItem: ShopItem {
        app.commerce.items.first { $0.id == GachaEngine.pullItemID }
            ?? ShopItem(
                id: GachaEngine.pullItemID,
                kind: .gacha,
                assetKey: "stk_item_gacha_box",
                regularPriceFish: GachaEngine.pullPriceFish,
                proPriceFish: GachaEngine.pullPriceFish,
                stackable: true
            )
    }

    var body: some View {
        let _ = app.commerce.snapshot
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                heroCard
                if let result = lastResult {
                    resultCard(result)
                }
                Text(app.text("progress.gacha.poolTitle"))
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Palette.ink)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(GachaEngine.defaultPool) { entry in
                        poolCard(entry)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .onAppear {
            ownedIDs = GachaLocalStore.ownedIDs()
                .union(Set(app.commerce.ownedItemQuantities().keys))
        }
    }

    private var heroCard: some View {
        VStack(spacing: 12) {
            StickerArtwork(name: "stk_item_gacha_box", label: "gacha", tint: Color("lavenderSoft"))
                .frame(width: 96, height: 96)
                .scaleEffect(pulse && !reduceMotion && !app.penguin.state.quietMode ? 1.06 : 1.0)
            Text(app.text("progress.gacha.title"))
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .foregroundStyle(Palette.ink)
            Text(app.text("progress.gacha.subtitle"))
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
            Button(app.text("progress.gacha.pull")) {
                pullOnce()
            }
            .buttonStyle(PaperButtonStyle())
            .disabled(pulling || app.commerce.balance < GachaEngine.pullPriceFish)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private func resultCard(_ result: GachaDrawResult) -> some View {
        HStack(spacing: 12) {
            StickerArtwork(name: result.entry.assetKey, label: result.entry.id, tint: Color("butterSoft"))
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(app.text(result.entry.titleKey))
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Palette.ink)
                if result.isDuplicate {
                    Text(app.format("progress.gacha.duplicate", result.refundFish))
                        .font(.system(.caption, design: .rounded).weight(.semibold))
                        .foregroundStyle(Palette.coral)
                } else {
                    Text(app.text("progress.gacha.new"))
                        .font(.system(.caption, design: .rounded).weight(.semibold))
                        .foregroundStyle(Palette.sage)
                }
            }
            Spacer()
        }
        .padding(12)
        .background(Palette.elevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.lavender, lineWidth: 1.5))
    }

    private func poolCard(_ entry: GachaPoolEntry) -> some View {
        let owned = ownedIDs.contains(entry.id)
        return VStack(spacing: 8) {
            StickerArtwork(name: entry.assetKey, label: entry.id, tint: Color("glacierSoft"))
                .frame(width: 64, height: 64)
            Text(app.text(entry.titleKey))
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            HStack(spacing: 6) {
                Text(app.text("progress.gacha.rarity.\(entry.rarity.rawValue)"))
                    .font(.system(.caption2, design: .rounded).weight(.semibold))
                    .foregroundStyle(rarityColor(entry.rarity))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Palette.elevated, in: Capsule())
                if owned {
                    Text(app.text("shop.owned"))
                        .font(.system(.caption2, design: .rounded).weight(.semibold))
                        .foregroundStyle(Palette.sage)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(10)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private func rarityColor(_ rarity: GachaRarity) -> Color {
        switch rarity {
        case .common: return Palette.inkSecondary
        case .rare: return Palette.lavender
        case .epic: return Palette.coral
        }
    }

    private func pullOnce() {
        guard !pulling else { return }
        pulling = true
        if !reduceMotion && !app.penguin.state.quietMode {
            withAnimation(.spring(duration: 0.35)) { pulse = true }
        }
        Task {
            let quote = await app.commerce.purchase(item: gachaBoxItem, quantity: 1)
            guard quote.canPurchase else {
                pulling = false
                pulse = false
                if quote.block == .insufficientFish {
                    app.showToast(app.text("shop.insufficient"))
                } else {
                    app.showToast(app.text("shop.offline"))
                }
                return
            }

            let seed = UInt64.random(in: 1...UInt64.max)
            if let draw = GachaEngine.draw(ownedIDs: ownedIDs, seed: seed) {
                if draw.isDuplicate {
                    let ref = "gacha_dup:\(draw.entry.id):\(UUID().uuidString)"
                    let granted = await app.commerce.claimReward(reason: "gacha_refund", ref: ref)
                    if granted == nil {
                        ProgressLocalStore.grantLocalFallback(
                            commerce: app.commerce,
                            amount: draw.refundFish,
                            reason: "gacha_refund",
                            idempotencyKey: "reward:gacha_refund:\(ref)",
                            refID: draw.entry.id
                        )
                    }
                } else {
                    GachaLocalStore.markOwned(draw.entry.id)
                    ownedIDs.insert(draw.entry.id)
                }
                lastResult = draw
            }

            pulling = false
            pulse = false
        }
    }
}
