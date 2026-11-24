import PenguinCore
import SwiftUI

struct PenguinAvatar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let outfitSlots: [String: String]
    let pose: PenguinPose
    let stage: PenguinGrowthStage
    let side: CGFloat

    init(
        outfitSlots: [String: String],
        pose: PenguinPose = .idle,
        stage: PenguinGrowthStage = .explorer,
        side: CGFloat = 140
    ) {
        self.outfitSlots = outfitSlots
        self.pose = pose
        self.stage = stage
        self.side = side
    }

    init(
        state: PenguinState,
        pose: PenguinPose? = nil,
        side: CGFloat = 140
    ) {
        let level = PenguinLeveling.level(forXP: state.affectionXP)
        let resolvedStage = PenguinLeveling.stage(forLevel: level)
        let effectiveMood = PenguinCare.effectiveMood(state: state)
        self.outfitSlots = state.outfit
        self.pose = pose ?? effectiveMood.defaultPose
        self.stage = resolvedStage
        self.side = side
    }

    /// Legacy compatibility initializer for callers still passing `PenguinOutfit`.
    init(outfit: PenguinOutfit, side: CGFloat) {
        var slots: [String: String] = [:]
        switch outfit {
        case .classic: break
        case .scarf: slots[PenguinOutfitSlot.neck.rawValue] = "legacy_scarf"
        case .bow: slots[PenguinOutfitSlot.head.rawValue] = "legacy_bow"
        case .star: slots[PenguinOutfitSlot.aura.rawValue] = "legacy_star"
        }
        self.outfitSlots = slots
        self.pose = .idle
        self.stage = .explorer
        self.side = side
    }

    var body: some View {
        let baseSide = side * stage.scaleMultiplier
        ZStack {
            if let auraKey = resolvedAssetKey(for: .aura) {
                slotSticker(assetKey: auraKey, slot: .aura, side: side)
                    .opacity(0.92)
            }

            StickerArtwork(
                name: pose.assetKey,
                label: app.penguin.displayName,
                tint: Color("glacierSoft")
            )
            .frame(width: baseSide, height: baseSide)

            if let bodyKey = resolvedAssetKey(for: .body) {
                slotSticker(assetKey: bodyKey, slot: .body, side: baseSide)
            }
            if let neckKey = resolvedAssetKey(for: .neck) {
                slotSticker(assetKey: neckKey, slot: .neck, side: baseSide)
            }
            if let handKey = resolvedAssetKey(for: .hand) {
                slotSticker(assetKey: handKey, slot: .hand, side: baseSide)
            }
            if let headKey = resolvedAssetKey(for: .head) {
                slotSticker(assetKey: headKey, slot: .head, side: baseSide)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    private func resolvedAssetKey(for slot: PenguinOutfitSlot) -> String? {
        guard let itemID = outfitSlots[slot.rawValue], !itemID.isEmpty else { return nil }
        if let item = app.commerce.items.first(where: { $0.id == itemID }), !item.assetKey.isEmpty {
            return item.assetKey
        }
        switch itemID {
        case "legacy_scarf": return "stk_outfit_neck_scarf"
        case "legacy_bow": return "stk_outfit_head_bow"
        case "legacy_star": return "stk_outfit_aura_star"
        default:
            return itemID.hasPrefix("stk_") ? itemID : "stk_\(itemID)"
        }
    }

    @ViewBuilder
    private func slotSticker(assetKey: String, slot: PenguinOutfitSlot, side: CGFloat) -> some View {
        let metrics = slotMetrics(slot, side: side)
        StickerArtwork(
            name: assetKey,
            label: slot.rawValue,
            tint: slotTint(slot)
        )
        .frame(width: metrics.size, height: metrics.size)
        .offset(x: metrics.x, y: metrics.y)
    }

    private func slotMetrics(_ slot: PenguinOutfitSlot, side: CGFloat) -> (size: CGFloat, x: CGFloat, y: CGFloat) {
        switch slot {
        case .aura:
            return (side * 1.06, 0, -side * 0.04)
        case .body:
            return (side * 0.54, 0, side * 0.14)
        case .neck:
            return (side * 0.44, 0, side * 0.01)
        case .hand:
            return (side * 0.34, side * 0.28, side * 0.10)
        case .head:
            return (side * 0.42, 0, -side * 0.32)
        }
    }

    private func slotTint(_ slot: PenguinOutfitSlot) -> Color {
        switch slot {
        case .head: return Color("lavenderSoft")
        case .neck: return Color("accentCoralSoft")
        case .body: return Color("sageSoft")
        case .hand: return Color("butterSoft")
        case .aura: return Color("glacierSoft")
        }
    }
}
