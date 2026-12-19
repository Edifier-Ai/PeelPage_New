import AVFoundation
import PenguinCore
import SwiftData
import SwiftUI

// MARK: - Shop Tactile WAV Sound Helper (Respects Quiet Mode & SFX Toggle)

enum ShopSFXKind {
    case gachaTick
    case chime
    case pagePeel

    var resourceName: String {
        switch self {
        case .gachaTick: return "sfx_gacha_tick"
        case .chime: return "sfx_chime"
        case .pagePeel: return "sfx_page_peel"
        }
    }

    var fallbackEditorSFX: EditorSFX {
        switch self {
        case .gachaTick: return .stickerDrop
        case .chime: return .fishChime
        case .pagePeel: return .pagePeel
        }
    }
}

@MainActor
final class ShopSoundFX {
    static let shared = ShopSoundFX()

    private var players: [String: AVAudioPlayer] = [:]
    private init() {}

    func play(_ kind: ShopSFXKind, quietMode: Bool) {
        guard !quietMode, SoundPlayer.shared.sfxEnabled else { return }
        if let player = cachedPlayer(for: kind.resourceName) {
            try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            player.currentTime = 0
            player.play()
        } else {
            SoundPlayer.shared.playSFX(kind.fallbackEditorSFX, quietMode: quietMode)
        }
    }

    private func cachedPlayer(for resource: String) -> AVAudioPlayer? {
        if let existing = players[resource] { return existing }
        let url = Bundle.main.url(forResource: resource, withExtension: "wav", subdirectory: "Sounds")
            ?? Bundle.main.url(forResource: resource, withExtension: "wav", subdirectory: "Resources/Sounds")
            ?? Bundle.main.url(forResource: resource, withExtension: "wav")
        guard let url, let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
        player.volume = 0.72
        player.prepareToPlay()
        players[resource] = player
        return player
    }
}

// MARK: - Gacha Local Persistence & Real Inventory Mapping

enum GachaLocalStore {
    private static let ownedKeyPrefix = "peel.progress.gacha.owned"
    private static let pityKeyPrefix = "peel.progress.gacha.pity"

    private static func scopedKey(prefix: String, userID: String) -> String {
        userID.isEmpty ? prefix : "\(prefix).\(userID)"
    }

    static func ownedIDs(userID: String = "") -> Set<String> {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        let primary = UserDefaults.standard.stringArray(forKey: scopedKey(prefix: ownedKeyPrefix, userID: trimmed)) ?? []
        return Set(primary.map(GachaEngine.canonicalPrizeID))
    }

    static func markOwned(_ id: String, userID: String = "") {
        let canonical = GachaEngine.canonicalPrizeID(id)
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = scopedKey(prefix: ownedKeyPrefix, userID: trimmed)
        var set = Set((UserDefaults.standard.stringArray(forKey: key) ?? []).map(GachaEngine.canonicalPrizeID))
        set.insert(canonical)
        UserDefaults.standard.set(Array(set), forKey: key)
    }

    static func consecutiveDuplicates(userID: String = "") -> Int {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        return max(0, UserDefaults.standard.integer(forKey: scopedKey(prefix: pityKeyPrefix, userID: trimmed)))
    }

    static func setConsecutiveDuplicates(_ value: Int, userID: String = "") {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(max(0, value), forKey: scopedKey(prefix: pityKeyPrefix, userID: trimmed))
    }

    struct InventoryUnlockSpec {
        var nonConsumableItemIDs: [String]
        var consumableItemIDs: [String] = []
        var packIDs: [String] = []
    }

    static func unlockSpec(for gachaID: String) -> InventoryUnlockSpec {
        let canonical = GachaEngine.canonicalPrizeID(gachaID)
        switch canonical {
        case "gacha_ice_tea", "gacha_aurora_muffin":
            return InventoryUnlockSpec(
                nonConsumableItemIDs: [],
                consumableItemIDs: [canonical]
            )
        default:
            return InventoryUnlockSpec(nonConsumableItemIDs: [canonical])
        }
    }

    @MainActor
    static func grantRealInventory(for gachaID: String, commerce: CommerceService, includeConsumables: Bool = true) {
        let canonical = GachaEngine.canonicalPrizeID(gachaID)
        markOwned(canonical, userID: commerce.currentUserId)
        let spec = unlockSpec(for: canonical)

        for itemID in spec.nonConsumableItemIDs {
            let catalogItem = commerce.items.first { $0.id == itemID }
            let isStackable = catalogItem?.stackable ?? false
            let current = commerce.quantity(of: itemID)
            let nextQty = isStackable ? (current + 1) : max(1, current)
            commerce.setOwnedItemQuantity(itemID, quantity: nextQty)
        }

        if includeConsumables {
            for itemID in spec.consumableItemIDs {
                let current = commerce.quantity(of: itemID)
                commerce.setOwnedItemQuantity(itemID, quantity: max(1, current + 1))
            }
        }

        if !spec.packIDs.isEmpty {
            let ownedPacks = commerce.ownedPackIDs()
            for packID in spec.packIDs where !ownedPacks.contains(packID) {
                commerce.context.insert(
                    OwnedPackRecord(packID: packID, acquiredVia: "gacha", paidFish: 0, userId: commerce.currentUserId)
                )
            }
        }

        try? commerce.context.save()
        commerce.snapshot += 1
    }
}

// MARK: - Interactive Drag-to-Crank Gacha View

struct GachaView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var embeddedInScroll: Bool = false

    @State private var ownedIDs: Set<String> = []
    @State private var lastResult: GachaDrawResult?
    @State private var pulling = false
    @State private var shortfallContext: FishShortfallContext? = nil

    // Rotary brass crank state
    @State private var crankAngle: Double = 0
    @State private var lastDragAngleDeg: Double?
    @State private var lastTickStep: Int = 0
    @State private var isCranking = false
    @State private var globeJiggle: Double = 0

    // Capsule drop & pop animation state
    @State private var capsulePhase: CapsuleRevealPhase = .hidden
    @State private var capsuleSplitProgress: CGFloat = 0
    @State private var hintPulse = false

    private enum CapsuleRevealPhase: Equatable {
        case hidden
        case dropping
        case popping
        case revealed
    }

    private var quietMode: Bool { app.penguin.state.quietMode }
    private var allowMotion: Bool { PeelMotion.allowsAmbientMotion(reduceMotion: reduceMotion, quietMode: quietMode) }

    var body: some View {
        let _ = app.commerce.snapshot
        Group {
            if embeddedInScroll {
                gachaBodyContent
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    gachaBodyContent
                        .padding(.bottom, 28)
                }
            }
        }
        .onAppear {
            let uid = app.commerce.currentUserId
            var persistedGacha = GachaLocalStore.ownedIDs(userID: uid)
            let ownedQuantities = app.commerce.ownedItemQuantities()
            for (itemID, qty) in ownedQuantities where qty > 0 && itemID.hasPrefix("gacha_") {
                let canonical = GachaEngine.canonicalPrizeID(itemID)
                if !persistedGacha.contains(canonical) {
                    GachaLocalStore.markOwned(canonical, userID: uid)
                    persistedGacha.insert(canonical)
                }
            }
            if app.commerce.remote == nil {
                for oldID in persistedGacha {
                    let primaryIDs = GachaLocalStore.unlockSpec(for: oldID).nonConsumableItemIDs
                    if primaryIDs.contains(where: { (ownedQuantities[$0] ?? 0) == 0 }) {
                        GachaLocalStore.grantRealInventory(for: oldID, commerce: app.commerce, includeConsumables: false)
                    }
                }
            }
            ownedIDs = persistedGacha
                .union(Set(app.commerce.ownedItemQuantities().filter { $0.value > 0 }.map(\.key)))
            if allowMotion {
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                    hintPulse = true
                }
            }
        }
        .sheet(item: $shortfallContext) { ctx in
            FishShortfallReplenishSheet(context: ctx) {
                shortfallContext = nil
            }
        }
    }

    private var gachaBodyContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            interactiveMachineCard

            if let result = lastResult, capsulePhase == .revealed {
                prizeRevealCard(result)
                    .transition(.scale(scale: 0.88).combined(with: .opacity))
            }

            prizePoolSection
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Interactive Vintage Capsule Machine Card

    private var interactiveMachineCard: some View {
        let subtitle = app.text("progress.gacha.subtitle").trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(spacing: 10) {
            VStack(spacing: 3) {
                Text(app.text("gachav2.capsuleTitle"))
                    .font(PeelTypography.sectionTitle)
                    .foregroundStyle(Palette.ink)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(PeelTypography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .multilineTextAlignment(.center)
                }
            }

            // Interactive machine stage with rotary brass crank + capsule chute
            ZStack {
                // Soft warm glow behind glass globe
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Palette.cottageGlow.opacity(0.45),
                                Palette.butterSoft.opacity(0.18),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 12,
                            endRadius: 110
                        )
                    )
                    .frame(width: 216, height: 216)
                    .offset(y: -22)
                    .allowsHitTesting(false)

                gachaMachineStage

                // Dropping & popping pastel capsule overlay
                if capsulePhase == .dropping || capsulePhase == .popping {
                    capsuleDropOverlay
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .frame(height: 248)

            // Status hint + price chip
            let pullPrice = GachaEngine.effectivePullPrice(isPro: app.commerce.isPro)
            let hasUnowned = GachaEngine.defaultPool.contains { !ownedIDs.contains($0.id) }
            let pityDups = GachaLocalStore.consecutiveDuplicates(userID: app.commerce.currentUserId)
            let remainingToPity = max(1, GachaEngine.pityUnownedThreshold - pityDups)
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 18, height: 18))
                    Text(app.format("shopv2.gachaBanner.price", pullPrice))
                        .font(PeelTypography.fishDigits(size: 13.5, weight: .bold))
                        .foregroundStyle(Palette.ink)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Palette.butterSoft, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.woodWarm.opacity(0.65), lineWidth: 1))

                Text(statusPromptText)
                    .font(PeelTypography.body(size: 13, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }

            if hasUnowned {
                Text(
                    remainingToPity <= 1
                        ? app.text("gacha.pityReady")
                        : app.format("gacha.pityCounter", remainingToPity)
                )
                .font(PeelTypography.caption)
                .foregroundStyle(remainingToPity <= 1 ? Palette.lavender : Palette.inkSecondary)
                .lineLimit(1)
            }

            // Accessibility & single-tap fallback button (uses Golden Gacha Token first when owned)
            let voucherCount = app.commerce.quantity(of: "item_gacha_voucher")
            StitchedPillButton(
                voucherCount > 0 ? "\(app.text("shopv2.item.useVoucher")) (×\(voucherCount))" : app.format("gacha.pullPrice", pullPrice),
                role: .primary,
                fullWidth: true,
                action: { triggerTapSpin() }
            )
            .disabled(pulling)
            .opacity(pulling ? 0.72 : 1.0)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Palette.paperCream)
                PaperGrainOverlay(opacity: 0.055, seed: 0x6761_6368)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(
                        Palette.stitchLine.opacity(0.85),
                        style: StrokeStyle(lineWidth: 1.3, lineCap: .round, dash: [6, 4])
                    )
            }
            .shadow(color: Palette.shadow.opacity(0.14), radius: 10, x: 0, y: 4)
        }
    }

    private var statusPromptText: String {
        if capsulePhase == .dropping || capsulePhase == .popping {
            return app.text("gachav2.popping")
        }
        if isCranking || crankAngle > 5 {
            return app.text("gachav2.cranking")
        }
        return app.text("gachav2.crankHint")
    }

    private var gachaMachineStage: some View {
        let machineW: CGFloat = 152
        let machineH: CGFloat = 244
        // obj_gacha_machine.png (391x640) is illustrated in 3/4 view angled right;
        // its brass crank socket sits at x ≈ 0.585 (228/391) and y ≈ 0.705.
        let crankOffsetX = (0.585 - 0.5) * machineW
        let crankOffsetY = (0.705 - 0.5) * machineH

        return ZStack {
            // Illustrated vintage capsule machine
            Group {
                if let img = UIImage(named: "obj_gacha_machine") {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                } else {
                    StickerArtwork(name: "stk_item_gacha_box", label: "gacha", tint: Palette.lavenderSoft)
                }
            }
            .frame(width: machineW, height: machineH)
            .rotationEffect(.degrees(allowMotion ? globeJiggle : 0), anchor: .bottom)
            .shadow(color: Palette.shadow.opacity(0.18), radius: 8, x: 0, y: 5)
            .allowsHitTesting(false)

            // Rotary interactive brass crank dial overlaid directly over the machine's crank socket
            brassCrankControl
                .offset(x: crankOffsetX, y: crankOffsetY)
        }
        .frame(width: machineW + 44, height: machineH)
    }

    private var brassCrankControl: some View {
        let progress = min(max(crankAngle / 180.0, 0), 1)
        let dialSize: CGFloat = 80
        let bronzeRim = Color(red: 0.34, green: 0.24, blue: 0.16)

        return ZStack {
            // Subtle progress track around crank
            Circle()
                .stroke(Palette.inkSecondary.opacity(0.28), style: StrokeStyle(lineWidth: 3.5, dash: [3, 3]))
                .frame(width: 58, height: 58)

            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    Palette.lavender,
                    style: StrokeStyle(lineWidth: 4, lineCap: .round)
                )
                .frame(width: 58, height: 58)
                .rotationEffect(.degrees(-90))

            // Subtle clockwise gesture indicator arc when idle
            if !isCranking && !pulling && crankAngle < 2 {
                ClockwiseHintArc()
                    .stroke(Palette.inkSecondary.opacity(hintPulse ? 0.85 : 0.45), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: 72, height: 72)
            }

            // Sculpted warm brass crank dial + handle that rotates live with drag!
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Palette.cottageGlow, Palette.fish, Palette.woodWarm],
                            center: .topLeading,
                            startRadius: 2,
                            endRadius: 26
                        )
                    )
                    .frame(width: 44, height: 44)
                    .overlay(Circle().strokeBorder(bronzeRim, lineWidth: 1.8))

                Circle()
                    .strokeBorder(bronzeRim.opacity(0.40), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .frame(width: 34, height: 34)

                // Brass turn bar
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Palette.cottageGlow, Palette.fish, Palette.woodWarm],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 46, height: 11)
                    .overlay(Capsule().strokeBorder(bronzeRim, lineWidth: 1.6))
                    .shadow(color: Palette.shadow.opacity(0.25), radius: 2, x: 0, y: 1.5)

                // Center brass rivet
                Circle()
                    .fill(Palette.cottageGlow)
                    .frame(width: 12, height: 12)
                    .overlay(Circle().strokeBorder(bronzeRim, lineWidth: 1.4))
            }
            .rotationEffect(.degrees(crankAngle - 24))
            .scaleEffect(isCranking ? 1.07 : 1.0)
            .animation(PeelMotion.animation(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode), value: isCranking)
        }
        .frame(width: dialSize, height: dialSize)
        .contentShape(Circle())
        .highPriorityGesture(crankDragGesture)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.text("gachav2.crankHint"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            triggerTapSpin()
        }
    }

    private var crankDragGesture: some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                guard !pulling else { return }
                let center = CGPoint(x: 40, y: 40)
                let dx = value.location.x - center.x
                let dy = value.location.y - center.y
                guard hypot(dx, dy) > 8 else { return }

                let currentDeg = atan2(dy, dx) * 180.0 / .pi
                if let prev = lastDragAngleDeg {
                    var delta = currentDeg - prev
                    if delta < -180 { delta += 360 }
                    if delta > 180 { delta -= 360 }

                    // Clockwise rotation in screen coordinates is positive delta
                    if delta > 0 {
                        isCranking = true
                        let nextAngle = min(180, crankAngle + delta * 1.12)
                        crankAngle = nextAngle
                        let step = Int(nextAngle / 30.0)
                        if step > lastTickStep {
                            lastTickStep = step
                            fireRatchetTick()
                        }
                        if nextAngle >= 180 {
                            lastDragAngleDeg = nil
                            isCranking = false
                            executeCrankDraw()
                            return
                        }
                    }
                }
                lastDragAngleDeg = currentDeg
            }
            .onEnded { _ in
                lastDragAngleDeg = nil
                isCranking = false
                if !pulling && crankAngle < 180 {
                    PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                        crankAngle = 0
                        lastTickStep = 0
                    }
                }
            }
    }

    // MARK: - Capsule Drop & Pop Overlay

    private var capsuleDropOverlay: some View {
        let split = capsuleSplitProgress
        return ZStack {
            if capsulePhase == .popping {
                // Burst sparkles around opening capsule
                ForEach(0..<6, id: \.self) { idx in
                    let angle = Double(idx) * 60.0 * .pi / 180.0
                    let radius = 26 + split * 38
                    CapsuleSparkleShape()
                        .fill(idx.isMultiple(of: 2) ? Palette.cottageGlow : Palette.lavender)
                        .frame(width: 14, height: 14)
                        .offset(
                            x: CGFloat(cos(angle)) * radius,
                            y: CGFloat(sin(angle)) * radius
                        )
                        .opacity(Double(max(0, 1 - split * 0.65)))
                        .scaleEffect(0.6 + split * 0.6)
                }
            }

            // Two-tone pastel gacha capsule halves
            let capsuleRim = Color(red: 0.34, green: 0.24, blue: 0.16)
            VStack(spacing: 0) {
                // Top lavender dome
                CapsuleHalfShape(isTop: true)
                    .fill(Palette.lavender)
                    .overlay(CapsuleHalfShape(isTop: true).stroke(capsuleRim, lineWidth: 1.8))
                    .frame(width: 48, height: 26)
                    .offset(x: -split * 16, y: -split * 24)
                    .rotationEffect(.degrees(Double(-split) * 28))

                // Bottom butter/sage dome
                CapsuleHalfShape(isTop: false)
                    .fill(Palette.cottageGlow)
                    .overlay(CapsuleHalfShape(isTop: false).stroke(capsuleRim, lineWidth: 1.8))
                    .frame(width: 48, height: 26)
                    .offset(x: split * 16, y: split * 20)
                    .rotationEffect(.degrees(Double(split) * 24))
            }
            .shadow(color: Palette.shadow.opacity(0.24), radius: 8, x: 0, y: 5)
            .offset(y: capsulePhase == .dropping ? 92 : 12)
            .scaleEffect(capsulePhase == .dropping ? 0.85 : 1.18)
        }
    }

    // MARK: - Prize Reveal Card

    private func prizeRevealCard(_ result: GachaDrawResult) -> some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16),
            seed: 42
        ) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Palette.cottageGlow.opacity(0.55))
                        .frame(width: 72, height: 72)
                    StickerArtwork(name: result.entry.assetKey, label: result.entry.id, tint: Palette.butterSoft)
                        .frame(width: 64, height: 64)
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(app.text("progress.gacha.rarity.\(result.entry.rarity.rawValue)"))
                            .font(PeelTypography.body(size: 11, weight: .bold))
                            .foregroundStyle(Color(red: 0.99, green: 0.97, blue: 0.93))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(raritySolidFill(result.entry.rarity), in: Capsule())

                        if !result.isDuplicate {
                            Text(app.text("progress.gacha.new"))
                                .font(PeelTypography.body(size: 11, weight: .bold))
                                .foregroundStyle(Color(red: 0.99, green: 0.97, blue: 0.93))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color(red: 0.310, green: 0.416, blue: 0.318), in: Capsule())
                        }
                    }

                    Text(app.text(result.entry.titleKey))
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)

                    if result.isDuplicate {
                        Text(app.format("progress.gacha.duplicate", result.refundFish))
                            .font(PeelTypography.body(size: 12.5, weight: .semibold))
                            .foregroundStyle(Palette.coral)
                    } else {
                        Text(app.text("gachav2.unlockedInventory"))
                            .font(PeelTypography.caption)
                            .foregroundStyle(Palette.waxSage)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: result.isDuplicate ? .butter : .sageGrid, width: 76, height: 18, rotationDegrees: -2)
                .offset(y: -8)
        }
    }

    // MARK: - Wooden Shelf Prize Pool

    private var prizePoolSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(app.text("progress.gacha.poolTitle"))
                .font(PeelTypography.sectionTitle)
                .foregroundStyle(Palette.ink)

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                spacing: 10
            ) {
                ForEach(GachaEngine.defaultPool) { entry in
                    poolCard(entry)
                }
            }
        }
    }

    private func poolCard(_ entry: GachaPoolEntry) -> some View {
        let owned = ownedIDs.contains(entry.id)
        return VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                StickerArtwork(name: entry.assetKey, label: entry.id, tint: Palette.glacierSoft)
                    .frame(width: 66, height: 66)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)

                if owned {
                    HStack(spacing: 3) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .bold))
                        Text(app.text("editor.owned"))
                            .font(PeelTypography.body(size: 10, weight: .bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color(red: 0.99, green: 0.97, blue: 0.93))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(red: 0.310, green: 0.416, blue: 0.318), in: Capsule())
                }
            }

            Text(app.text(entry.titleKey))
                .font(PeelTypography.handwritten(size: 16.5, relativeTo: .subheadline, uiStyle: .subheadline))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.85)

            Text(app.text("progress.gacha.rarity.\(entry.rarity.rawValue)"))
                .font(PeelTypography.body(size: 11, weight: .semibold))
                .foregroundStyle(rarityTextColor(entry.rarity))
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(rarityTint(entry.rarity), in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(rarityBorderColor(entry.rarity), lineWidth: 0.9)
                )
        }
        .frame(maxWidth: .infinity)
        .padding(11)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Palette.paperCream)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Palette.stitchLine.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                )
                .shadow(color: Palette.shadow.opacity(0.08), radius: 5, x: 0, y: 2)
        }
    }

    private func raritySolidFill(_ rarity: GachaRarity) -> Color {
        switch rarity {
        case .common: return Color(red: 0.44, green: 0.33, blue: 0.23)
        case .rare: return Palette.lavender
        case .epic: return Palette.coral
        }
    }

    private func rarityTextColor(_ rarity: GachaRarity) -> Color {
        switch rarity {
        case .common:
            return colorScheme == .dark
                ? Color(red: 0.94, green: 0.88, blue: 0.79)
                : Color(red: 0.34, green: 0.25, blue: 0.18)
        case .rare:
            return colorScheme == .dark
                ? Color(red: 0.88, green: 0.84, blue: 0.98)
                : Palette.lavender
        case .epic:
            return colorScheme == .dark
                ? Color(red: 1.00, green: 0.82, blue: 0.76)
                : Palette.coral
        }
    }

    private func rarityTint(_ rarity: GachaRarity) -> Color {
        switch rarity {
        case .common:
            return colorScheme == .dark
                ? Color(red: 0.29, green: 0.25, blue: 0.21)
                : Palette.butterSoft.opacity(0.85)
        case .rare:
            return Palette.lavenderSoft
        case .epic:
            return colorScheme == .dark
                ? Palette.coral.opacity(0.24)
                : Palette.butterSoft
        }
    }

    private func rarityBorderColor(_ rarity: GachaRarity) -> Color {
        switch rarity {
        case .common:
            return colorScheme == .dark
                ? Color(red: 0.66, green: 0.56, blue: 0.44).opacity(0.78)
                : Color(red: 0.45, green: 0.35, blue: 0.25).opacity(0.38)
        case .rare:
            return Palette.lavender.opacity(0.55)
        case .epic:
            return Palette.coral.opacity(0.55)
        }
    }

    // MARK: - Crank & Draw Execution

    private func fireRatchetTick() {
        PeelHaptics.ratchetTick(quietMode: quietMode)
        ShopSoundFX.shared.play(.gachaTick, quietMode: quietMode)
        guard allowMotion else { return }
        withAnimation(.spring(response: 0.14, dampingFraction: 0.45)) {
            globeJiggle = lastTickStep.isMultiple(of: 2) ? 2.4 : -2.4
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(90))
            withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) {
                globeJiggle = 0
            }
        }
    }

    private func triggerTapSpin() {
        guard !pulling else { return }
        let pullPrice = GachaEngine.effectivePullPrice(isPro: app.commerce.isPro)
        let hasVoucher = app.commerce.quantity(of: "item_gacha_voucher") > 0
        guard hasVoucher || app.commerce.balance >= pullPrice else {
            shortfallContext = FishShortfallContext(
                itemTitle: app.text("progress.gacha.title"),
                shortfall: max(1, pullPrice - app.commerce.balance)
            )
            PeelHaptics.soft(quietMode: quietMode)
            return
        }

        if !allowMotion {
            executeCrankDraw()
            return
        }

        pulling = true
        lastTickStep = 0
        Task { @MainActor in
            for step in 1...6 {
                let targetAngle = Double(step * 30)
                withAnimation(PeelMotion.snappy) {
                    crankAngle = targetAngle
                }
                lastTickStep = step
                fireRatchetTick()
                try? await Task.sleep(for: .milliseconds(75))
            }
            await performDrawAndReveal()
        }
    }

    private func executeCrankDraw() {
        guard !pulling else { return }
        let pullPrice = GachaEngine.effectivePullPrice(isPro: app.commerce.isPro)
        let hasVoucher = app.commerce.quantity(of: "item_gacha_voucher") > 0
        guard hasVoucher || app.commerce.balance >= pullPrice else {
            shortfallContext = FishShortfallContext(
                itemTitle: app.text("progress.gacha.title"),
                shortfall: max(1, pullPrice - app.commerce.balance)
            )
            PeelHaptics.soft(quietMode: quietMode)
            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                crankAngle = 0
                lastTickStep = 0
            }
            return
        }
        pulling = true
        Task { @MainActor in
            await performDrawAndReveal()
        }
    }

    @MainActor
    private func performDrawAndReveal() async {
        let outcome: GachaPullResponseOutcome
        if app.commerce.quantity(of: "item_gacha_voucher") > 0 {
            outcome = await app.commerce.pullGachaUsingVoucher(ownedFallbackIDs: ownedIDs)
        } else {
            outcome = await app.commerce.pullGacha(ownedFallbackIDs: ownedIDs)
        }
        guard let draw = outcome.draw else {
            pulling = false
            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                crankAngle = 0
                lastTickStep = 0
            }
            if outcome.insufficientFish {
                let pullPrice = GachaEngine.effectivePullPrice(isPro: app.commerce.isPro)
                shortfallContext = FishShortfallContext(
                    itemTitle: app.text("progress.gacha.title"),
                    shortfall: max(1, pullPrice - app.commerce.balance)
                )
            } else {
                app.showToast(app.text("shop.offline"))
            }
            return
        }

        ownedIDs.insert(draw.entry.id)
        ownedIDs.formUnion(app.commerce.ownedItemQuantities().keys)

        if allowMotion {
            capsuleSplitProgress = 0
            withAnimation(PeelMotion.bouncy) {
                capsulePhase = .dropping
            }
            PeelHaptics.solid(intensity: 0.75, quietMode: quietMode)
            try? await Task.sleep(for: .milliseconds(320))

            withAnimation(PeelMotion.bouncy) {
                capsulePhase = .popping
                capsuleSplitProgress = 1
            }
            PeelHaptics.celebrate(quietMode: quietMode)
            ShopSoundFX.shared.play(.chime, quietMode: quietMode)
            try? await Task.sleep(for: .milliseconds(420))

            withAnimation(PeelMotion.bouncy) {
                lastResult = draw
                capsulePhase = .revealed
                crankAngle = 0
                lastTickStep = 0
            }
        } else {
            ShopSoundFX.shared.play(.chime, quietMode: quietMode)
            PeelHaptics.celebrate(quietMode: quietMode)
            lastResult = draw
            capsulePhase = .revealed
            crankAngle = 0
            lastTickStep = 0
        }

        pulling = false
    }
}

// MARK: - Gacha Vector Primitives

private struct ClockwiseHintArc: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) * 0.48
        var path = Path()
        path.addArc(center: center, radius: r, startAngle: .degrees(-65), endAngle: .degrees(28), clockwise: false)
        // Small arrowhead at end
        let endRad = 28.0 * .pi / 180.0
        let tip = CGPoint(x: center.x + cos(endRad) * r, y: center.y + sin(endRad) * r)
        path.move(to: CGPoint(x: tip.x - 5, y: tip.y - 3))
        path.addLine(to: tip)
        path.addLine(to: CGPoint(x: tip.x + 3, y: tip.y - 5))
        return path
    }
}

private struct CapsuleHalfShape: Shape {
    let isTop: Bool

    func path(in rect: CGRect) -> Path {
        if isTop {
            return Path(roundedRect: rect, cornerRadii: RectangleCornerRadii(topLeading: rect.height, topTrailing: rect.height))
        } else {
            return Path(roundedRect: rect, cornerRadii: RectangleCornerRadii(bottomLeading: rect.height, bottomTrailing: rect.height))
        }
    }
}

private struct CapsuleSparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let cy = rect.midY
        let rx = rect.width * 0.5
        let ry = rect.height * 0.5
        let inner = 0.28
        var path = Path()
        path.move(to: CGPoint(x: cx, y: cy - ry))
        path.addQuadCurve(to: CGPoint(x: cx + rx, y: cy), control: CGPoint(x: cx + rx * inner, y: cy - ry * inner))
        path.addQuadCurve(to: CGPoint(x: cx, y: cy + ry), control: CGPoint(x: cx + rx * inner, y: cy + ry * inner))
        path.addQuadCurve(to: CGPoint(x: cx - rx, y: cy), control: CGPoint(x: cx - rx * inner, y: cy + ry * inner))
        path.addQuadCurve(to: CGPoint(x: cx, y: cy - ry), control: CGPoint(x: cx - rx * inner, y: cy - ry * inner))
        path.closeSubpath()
        return path
    }
}
