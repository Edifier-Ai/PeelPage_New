import PenguinCore
import SwiftUI

struct PenguinAvatar: View {
    var outfitSlots: [String: String]
    var animState: PenguinAnimState
    var stage: PenguinGrowthStage
    var side: CGFloat
    var animated: Bool = true
    var showGroundShadow: Bool

    init(
        outfitSlots: [String: String],
        pose: PenguinPose = .idle,
        stage: PenguinGrowthStage = .explorer,
        side: CGFloat = 140,
        animated: Bool = true
    ) {
        self.outfitSlots = outfitSlots
        self.animState = PenguinAnimState.from(pose: pose)
        self.stage = stage
        self.side = side
        self.animated = animated
        self.showGroundShadow = side >= 64
    }

    init(
        state: PenguinState,
        pose: PenguinPose? = nil,
        side: CGFloat = 140,
        animated: Bool = true
    ) {
        let level = PenguinLeveling.level(forXP: state.affectionXP)
        let resolvedStage = PenguinLeveling.stage(forLevel: level)
        let effectiveMood = PenguinCare.effectiveMood(state: state)
        self.outfitSlots = state.outfit
        if let pose {
            self.animState = PenguinAnimState.from(pose: pose)
        } else {
            self.animState = PenguinAnimState.from(mood: effectiveMood)
        }
        self.stage = resolvedStage
        self.side = side
        self.animated = animated
        self.showGroundShadow = side >= 64
    }

    init(
        animState: PenguinAnimState,
        outfitSlots: [String: String] = [:],
        stage: PenguinGrowthStage = .explorer,
        side: CGFloat = 140,
        animated: Bool = true,
        showGroundShadow: Bool? = nil
    ) {
        self.outfitSlots = outfitSlots
        self.animState = animState
        self.stage = stage
        self.side = side
        self.animated = animated
        self.showGroundShadow = showGroundShadow ?? (side >= 64)
    }

    /// Legacy compatibility initializer for callers still passing `PenguinOutfit`.
    init(outfit: PenguinOutfit, side: CGFloat, animated: Bool = true) {
        var slots: [String: String] = [:]
        switch outfit {
        case .classic: break
        case .scarf: slots[PenguinOutfitSlot.neck.rawValue] = "legacy_scarf"
        case .bow: slots[PenguinOutfitSlot.head.rawValue] = "legacy_bow"
        case .star: slots[PenguinOutfitSlot.aura.rawValue] = "legacy_star"
        }
        self.outfitSlots = slots
        self.animState = .idle
        self.stage = .explorer
        self.side = side
        self.animated = animated
        self.showGroundShadow = side >= 64
    }

    var body: some View {
        PenguinRigView(
            state: animState,
            outfitSlots: outfitSlots,
            stage: stage,
            size: side,
            isInteractive: false,
            animated: animated,
            showGroundShadow: showGroundShadow
        )
        .accessibilityHidden(true)
    }
}
