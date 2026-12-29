import Foundation
import PenguinCore
import SwiftData

struct PenguinFeedResult: Equatable {
    let pose: PenguinPose
    let lineKey: String
    let hungerAfter: Int
    let hungerGainApplied: Int
    let affectionGain: Int
    let wasAlreadyFull: Bool
    let leveledUpTo: Int?
}

struct PenguinPetResult: Equatable {
    let gainedXP: Int
    let petCountToday: Int
    let maxDailyCount: Int
    let isEnergizedBonus: Bool
    let leveledUpTo: Int?
}

@MainActor
@Observable
final class PenguinStore {
    var state: PenguinState
    private unowned let commerce: CommerceService
    @ObservationIgnored var onSave: (() -> Void)?
    @ObservationIgnored private static let migratedKey = "peel.penguin.migratedV1"
    @ObservationIgnored private static let returnGiftClaimedDayKey = "peel.penguin.returnGiftClaimedDay"
    @ObservationIgnored private static let lastClaimedGiftLevelKeyPrefix = "peel.penguin.lastClaimedGiftLevel"
    private(set) var giftQueueRevision: Int = 0

    init(commerce: CommerceService) {
        self.commerce = commerce
        self.state = PenguinState.decodeJSON(commerce.profile.penguinStateJSON)
        migrateLegacyUserDefaultsIfNeeded()
        ensureLastClaimedGiftLevelInitialized()
    }

    var displayName: String {
        let trimmed = state.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Pip" : trimmed
    }

    var levelProgress: PenguinLevelProgress {
        PenguinLeveling.progress(forXP: state.affectionXP)
    }

    var currentHunger: Int {
        PenguinCare.decayedHunger(current: state.hunger, lastUpdated: state.hungerUpdatedAt, now: Date())
    }

    var currentFullnessTier: PenguinFullnessTier {
        PenguinCare.fullnessTier(for: currentHunger)
    }

    var currentMood: PenguinMood {
        PenguinCare.effectiveMood(state: state, now: Date())
    }

    func petCountToday(now: Date = Date()) -> Int {
        let today = DateKeys.day(now, timeZone: .current)
        return state.lastPetDay == today ? state.petCountToday : 0
    }

    func remainingPetAffectionCount(now: Date = Date()) -> Int {
        max(0, PenguinCare.maxDailyPetAffection - petCountToday(now: now))
    }

    var needsOnboarding: Bool {
        state.adoptedAt == nil
    }

    private var scopedReturnGiftClaimedDayKey: String {
        let uid = commerce.currentUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        return uid.isEmpty ? Self.returnGiftClaimedDayKey : "\(Self.returnGiftClaimedDayKey).\(uid)"
    }

    private var scopedLastClaimedGiftLevelKey: String {
        let uid = commerce.currentUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        return uid.isEmpty ? Self.lastClaimedGiftLevelKeyPrefix : "\(Self.lastClaimedGiftLevelKeyPrefix).\(uid)"
    }

    private func claimedGiftLevelsInLedger() -> Set<Int> {
        let uid = commerce.currentUserId
        let legacyPrefix = "reward:penguin_level_gift:lv_"
        let scopedPrefix = uid.isEmpty ? legacyPrefix : "reward:\(uid):penguin_level_gift:lv_"
        let rows = (try? commerce.context.fetch(FetchDescriptor<FishLedgerRecord>())) ?? []
        var levels: Set<Int> = []
        for row in rows where row.userId.isEmpty || uid.isEmpty || row.userId == uid {
            if row.idempotencyKey.hasPrefix(scopedPrefix),
               let lv = Int(row.idempotencyKey.dropFirst(scopedPrefix.count)) {
                levels.insert(lv)
            } else if row.idempotencyKey.hasPrefix(legacyPrefix),
                      let lv = Int(row.idempotencyKey.dropFirst(legacyPrefix.count)) {
                levels.insert(lv)
            } else if (row.reasonType == "penguin_level_gift" || row.reasonType == "penguin_level_gift_double"),
                      row.refID.hasPrefix("lv_"),
                      let lv = Int(row.refID.dropFirst(3)) {
                levels.insert(lv)
            }
        }
        return levels
    }

    private func ensureLastClaimedGiftLevelInitialized() {
        let key = scopedLastClaimedGiftLevelKey
        guard UserDefaults.standard.object(forKey: key) == nil else { return }
        if needsOnboarding {
            UserDefaults.standard.set(1, forKey: key)
        } else {
            let maxLedger = claimedGiftLevelsInLedger().max() ?? 1
            let initial = max(1, max(maxLedger, levelProgress.level))
            UserDefaults.standard.set(initial, forKey: key)
        }
    }

    var lastClaimedGiftLevel: Int {
        let _ = giftQueueRevision
        ensureLastClaimedGiftLevelInitialized()
        return max(1, UserDefaults.standard.integer(forKey: scopedLastClaimedGiftLevelKey))
    }

    func unclaimedGiftLevels() -> [Int] {
        let _ = giftQueueRevision
        guard !needsOnboarding else { return [] }
        let currentLv = levelProgress.level
        let baseLv = lastClaimedGiftLevel
        guard currentLv > baseLv else { return [] }
        let ledgerClaimed = claimedGiftLevelsInLedger()
        var pending: [Int] = []
        var contiguousClaimed = baseLv
        for lv in (baseLv + 1)...currentLv {
            if ledgerClaimed.contains(lv) {
                if pending.isEmpty {
                    contiguousClaimed = lv
                }
            } else {
                pending.append(lv)
            }
        }
        if contiguousClaimed > baseLv {
            UserDefaults.standard.set(contiguousClaimed, forKey: scopedLastClaimedGiftLevelKey)
        }
        return pending
    }

    var nextPendingGiftLevel: Int? {
        unclaimedGiftLevels().first
    }

    func markGiftLevelClaimed(_ level: Int) {
        let key = scopedLastClaimedGiftLevelKey
        let current = max(1, UserDefaults.standard.integer(forKey: key))
        if level > current {
            UserDefaults.standard.set(level, forKey: key)
        }
        giftQueueRevision += 1
    }

    func pendingReturnGiftDays(now: Date = Date()) -> Int? {
        guard !needsOnboarding,
              PenguinCare.shouldOfferReturnGift(lastOpenedAt: state.lastOpenedAt, now: now) else {
            return nil
        }
        let today = DateKeys.day(now, timeZone: .current)
        if UserDefaults.standard.string(forKey: scopedReturnGiftClaimedDayKey) == today {
            return nil
        }
        return PenguinCare.daysSinceLastOpen(lastOpenedAt: state.lastOpenedAt, now: now)
    }

    func markOpened(now: Date = Date()) {
        guard !needsOnboarding else { return }
        if pendingReturnGiftDays(now: now) != nil {
            return
        }
        state.lastOpenedAt = now
        save()
    }

    func adopt(name: String, now: Date = Date()) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        state.name = trimmed.isEmpty ? "Pip" : String(trimmed.prefix(24))
        if state.adoptedAt == nil {
            state.adoptedAt = now
        }
        state.hunger = max(state.hunger, PenguinCare.initialAdoptHunger)
        state.hungerUpdatedAt = now
        state.mood = PenguinMood.happy.rawValue
        state.lastOpenedAt = now
        if state.outfit[PenguinOutfitSlot.neck.rawValue] == nil {
            state.outfit[PenguinOutfitSlot.neck.rawValue] = "outfit_neck_sage"
        }
        ensureStarterScarfOwned()
        markGiftLevelClaimed(max(1, levelProgress.level))
        save()
        AnalyticsService.shared.track(
            AnalyticsEventName.onboardingAdopt,
            properties: [AnalyticsParamKey.isPro: commerce.isPro ? "true" : "false"]
        )
    }

    func ensureStarterScarfOwned() {
        let starterID = "outfit_neck_sage"
        if commerce.quantity(of: starterID) == 0 {
            let record = OwnedItemRecord(itemID: starterID, quantity: 1)
            commerce.context.insert(record)
            try? commerce.context.save()
        }
    }

    func grantWelcomeFish(_ amount: Int = 50) {
        let key = "onboarding:welcome_fish"
        let existing = (try? commerce.context.fetch(FetchDescriptor<FishLedgerRecord>(predicate: #Predicate {
            $0.idempotencyKey == key
        }))) ?? []
        guard existing.isEmpty else { return }
        commerce.profile.fishBalance += amount
        let grant = FishGrant(
            delta: amount,
            reasonType: "welcome_gift",
            idempotencyKey: key,
            refID: "onboarding"
        )
        let row = FishLedgerRecord(
            grant: grant,
            balanceAfter: commerce.profile.fishBalance,
            remoteSynced: commerce.remote == nil
        )
        commerce.context.insert(row)
        try? commerce.context.save()
        commerce.snapshot += 1
        onSave?()
    }

    func rename(_ newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        state.name = String(trimmed.prefix(24))
        save()
    }

    @discardableResult
    func pet(now: Date = Date()) -> Bool {
        petWithFeedback(now: now).gainedXP > 0
    }

    @discardableResult
    func petWithFeedback(now: Date = Date()) -> PenguinPetResult {
        let today = DateKeys.day(now, timeZone: .current)
        if state.lastPetDay != today {
            state.lastPetDay = today
            state.petCountToday = 0
        }
        state.petCountToday += 1
        let beforeLevel = levelProgress.level
        let hunger = PenguinCare.decayedHunger(current: state.hunger, lastUpdated: state.hungerUpdatedAt, now: now)
        let isEnergized = PenguinCare.fullnessTier(for: hunger) == .energized
        let withinCap = state.petCountToday <= PenguinCare.maxDailyPetAffection
        let xpGain = withinCap ? PenguinCare.petAffectionGain(for: hunger) : 0
        if xpGain > 0 {
            state.affectionXP += xpGain
        }
        state.mood = PenguinMood.happy.rawValue
        save()
        let afterLevel = levelProgress.level
        if withinCap {
            AnalyticsService.shared.track(
                AnalyticsEventName.penguinInteract,
                properties: [
                    AnalyticsParamKey.action: "pet",
                    AnalyticsParamKey.energized: isEnergized ? "true" : "false",
                    AnalyticsParamKey.penguinLevel: "\(afterLevel)"
                ]
            )
        }
        return PenguinPetResult(
            gainedXP: xpGain,
            petCountToday: state.petCountToday,
            maxDailyCount: PenguinCare.maxDailyPetAffection,
            isEnergizedBonus: withinCap && isEnergized,
            leveledUpTo: afterLevel > beforeLevel ? afterLevel : nil
        )
    }

    func feed(item: ShopItem, now: Date = Date()) async -> PenguinFeedResult? {
        guard item.kind == .food else { return nil }
        if commerce.quantity(of: item.id) > 0 {
            let consumed = await commerce.consume(item: item, quantity: 1, context: "feed_penguin")
            guard consumed else { return nil }
        } else {
            let quote = await commerce.purchase(item: item, quantity: 1)
            guard quote.canPurchase else { return nil }
            let consumed = await commerce.consume(item: item, quantity: 1, context: "feed_penguin")
            guard consumed else { return nil }
        }

        let meta = PenguinFoodMetadata.parse(from: item.metadataJSON)
        let result = applyFeedingGain(
            hungerGain: meta.hungerGain,
            affectionGain: meta.affectionGain,
            poseKey: meta.pose,
            lineKey: meta.lineKey,
            now: now
        )
        AnalyticsService.shared.track(
            AnalyticsEventName.penguinInteract,
            properties: [
                AnalyticsParamKey.action: "feed_snack",
                AnalyticsParamKey.itemID: item.id,
                AnalyticsParamKey.penguinLevel: "\(result.leveledUpTo ?? levelProgress.level)"
            ]
        )
        return result
    }

    func feedDailyBonusTreat(
        hungerGain: Int = RewardedAdPlacement.freeTreatHungerGain,
        affectionGain: Int = RewardedAdPlacement.freeTreatAffectionGain,
        now: Date = Date()
    ) -> PenguinFeedResult {
        let result = applyFeedingGain(
            hungerGain: hungerGain,
            affectionGain: affectionGain,
            poseKey: PenguinPose.happy.rawValue,
            lineKey: "penguin.feed.line.cocoa",
            now: now
        )
        AnalyticsService.shared.track(
            AnalyticsEventName.penguinInteract,
            properties: [
                AnalyticsParamKey.action: "feed_free_treat",
                AnalyticsParamKey.penguinLevel: "\(result.leveledUpTo ?? levelProgress.level)"
            ]
        )
        return result
    }

    private func applyFeedingGain(
        hungerGain: Int,
        affectionGain: Int,
        poseKey: String,
        lineKey: String,
        now: Date
    ) -> PenguinFeedResult {
        let beforeLevel = levelProgress.level
        let baseHunger = PenguinCare.decayedHunger(current: state.hunger, lastUpdated: state.hungerUpdatedAt, now: now)
        let wasAlreadyFull = baseHunger >= 100
        let newHunger = min(100, baseHunger + max(0, hungerGain))
        let appliedHunger = max(0, newHunger - baseHunger)
        state.hunger = newHunger
        state.hungerUpdatedAt = now
        state.affectionXP += max(0, affectionGain)
        state.mood = PenguinMood.happy.rawValue
        let today = DateKeys.day(now, timeZone: .current)
        if !state.fedLog.contains(today) {
            state.fedLog.append(today)
        }
        state.legacyMeals += 1
        save()

        let afterLevel = levelProgress.level
        let pose = PenguinPose(rawValue: poseKey) ?? .eating
        let resolvedLineKey = wasAlreadyFull ? "penguin.feed.line.full_belly" : lineKey
        return PenguinFeedResult(
            pose: pose,
            lineKey: resolvedLineKey,
            hungerAfter: state.hunger,
            hungerGainApplied: appliedHunger,
            affectionGain: max(0, affectionGain),
            wasAlreadyFull: wasAlreadyFull,
            leveledUpTo: afterLevel > beforeLevel ? afterLevel : nil
        )
    }

    @discardableResult
    func grantEnergizedJournalBonusIfEligible(dateKey: String) -> Int {
        guard currentFullnessTier == .energized else { return 0 }
        let uid = commerce.currentUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = uid.isEmpty
            ? "reward:penguin_energized_bonus:\(dateKey)"
            : "reward:\(uid):penguin_energized_bonus:\(dateKey)"
        return grantCustomFishSynchronously(
            amount: PenguinCare.energizedJournalBonusFish,
            reasonType: "penguin_energized_bonus",
            idempotencyKey: key,
            refID: dateKey
        )
    }

    @discardableResult
    func grantShortfallAdFish(slotIndex: Int, now: Date = Date()) async -> Int {
        let dayKey = DateKeys.day(now, timeZone: .current)
        let grant = await commerce.claimReward(
            reason: "ad_fish_topup",
            ref: "\(dayKey)_slot_\(slotIndex)",
            customAmount: RewardedAdPlacement.shortfallFishGrant
        )
        return grant?.delta ?? 0
    }

    @discardableResult
    func claimLevelUpGift(level: Int, doubled: Bool) async -> Int {
        let amount = doubled ? PenguinCare.levelUpGiftBaseFish * 2 : PenguinCare.levelUpGiftBaseFish
        let reason = doubled ? "penguin_level_gift_double" : "penguin_level_gift"
        let uid = commerce.currentUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = uid.isEmpty
            ? "reward:penguin_level_gift:lv_\(level)"
            : "reward:\(uid):penguin_level_gift:lv_\(level)"
        if commerce.remote != nil {
            await commerce.savePenguinStateRemote(state.encodeJSON())
            let outcome = await commerce.claimPenguinLevelGiftRemote(
                level: level,
                doubled: doubled,
                idempotencyKey: key
            )
            switch outcome {
            case .granted(let delta, let balance):
                commerce.profile.fishBalance = balance
                if delta > 0 {
                    let grant = FishGrant(
                        delta: delta,
                        reasonType: reason,
                        idempotencyKey: key,
                        refID: "lv_\(level)"
                    )
                    let existing = (try? commerce.context.fetch(FetchDescriptor<FishLedgerRecord>(predicate: #Predicate {
                        $0.idempotencyKey == key
                    }))) ?? []
                    if !existing.contains(where: { $0.userId.isEmpty || uid.isEmpty || $0.userId == uid }) {
                        let row = FishLedgerRecord(
                            grant: grant,
                            balanceAfter: balance,
                            remoteSynced: true,
                            userId: uid
                        )
                        commerce.context.insert(row)
                    }
                }
                try? commerce.context.save()
                commerce.snapshot += 1
                onSave?()
                markGiftLevelClaimed(level)
                return delta
            case .alreadyClaimed(let balance):
                commerce.profile.fishBalance = balance
                try? commerce.context.save()
                commerce.snapshot += 1
                onSave?()
                markGiftLevelClaimed(level)
                return 0
            case .rejected:
                return 0
            case .offline:
                let granted = grantCustomFishSynchronously(
                    amount: amount,
                    reasonType: reason,
                    idempotencyKey: key,
                    refID: "lv_\(level)"
                )
                markGiftLevelClaimed(level)
                return granted
            }
        }
        let granted = grantCustomFishSynchronously(
            amount: amount,
            reasonType: reason,
            idempotencyKey: key,
            refID: "lv_\(level)"
        )
        markGiftLevelClaimed(level)
        return granted
    }

    private func grantCustomFishSynchronously(
        amount: Int,
        reasonType: String,
        idempotencyKey: String,
        refID: String
    ) -> Int {
        guard amount > 0 else { return 0 }
        let userId = commerce.currentUserId
        let existing = (try? commerce.context.fetch(FetchDescriptor<FishLedgerRecord>(predicate: #Predicate {
            $0.idempotencyKey == idempotencyKey
        }))) ?? []
        if existing.contains(where: { $0.userId.isEmpty || userId.isEmpty || $0.userId == userId }) {
            return 0
        }
        let next = commerce.profile.fishBalance + amount
        commerce.profile.fishBalance = next
        let grant = FishGrant(
            delta: amount,
            reasonType: reasonType,
            idempotencyKey: idempotencyKey,
            refID: refID
        )
        let row = FishLedgerRecord(
            grant: grant,
            balanceAfter: next,
            remoteSynced: commerce.remote == nil,
            userId: userId
        )
        commerce.context.insert(row)
        try? commerce.context.save()
        commerce.snapshot += 1
        onSave?()
        return amount
    }

    func equip(slot: PenguinOutfitSlot, itemID: String?) {
        if let itemID, !itemID.isEmpty {
            state.outfit[slot.rawValue] = itemID
        } else {
            state.outfit.removeValue(forKey: slot.rawValue)
        }
        save()
        AnalyticsService.shared.track(
            AnalyticsEventName.penguinInteract,
            properties: [
                AnalyticsParamKey.action: "equip_outfit",
                AnalyticsParamKey.slot: slot.rawValue,
                AnalyticsParamKey.penguinLevel: "\(levelProgress.level)"
            ]
        )
    }

    func claimReturnGift(now: Date = Date()) async -> FishGrant? {
        let today = DateKeys.day(now, timeZone: .current)
        let grant = await commerce.claimReward(reason: "return_gift", ref: today)
        UserDefaults.standard.set(today, forKey: scopedReturnGiftClaimedDayKey)
        state.lastOpenedAt = now
        state.mood = PenguinMood.happy.rawValue
        state.affectionXP += 10
        giftQueueRevision += 1
        save()
        return grant
    }

    func dismissReturnLetter(now: Date = Date()) {
        let today = DateKeys.day(now, timeZone: .current)
        UserDefaults.standard.set(today, forKey: scopedReturnGiftClaimedDayKey)
        state.lastOpenedAt = now
        save()
    }

    func setQuietMode(_ enabled: Bool) {
        state.quietMode = enabled
        PeelHaptics.isQuietMode = enabled
        save()
    }

    private var remoteSaveTask: Task<Void, Never>?

    func save() {
        PeelHaptics.isQuietMode = state.quietMode
        let json = state.encodeJSON()
        commerce.profile.penguinStateJSON = json
        try? commerce.context.save()
        commerce.snapshot += 1
        onSave?()
        if commerce.remote != nil {
            remoteSaveTask?.cancel()
            remoteSaveTask = Task { [commerce] in
                try? await Task.sleep(for: .milliseconds(1500))
                guard !Task.isCancelled else { return }
                await commerce.savePenguinStateRemote(json)
            }
        }
    }

    func reloadFromProfile() {
        let decoded = PenguinState.decodeJSON(commerce.profile.penguinStateJSON)
        if decoded != state {
            state = decoded
        }
        ensureLastClaimedGiftLevelInitialized()
        giftQueueRevision += 1
        PeelHaptics.isQuietMode = state.quietMode
    }

    private func migrateLegacyUserDefaultsIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.migratedKey) else { return }
        let fedDays = UserDefaults.standard.stringArray(forKey: "peel.penguin.fedDays") ?? []
        let legacyOutfit = UserDefaults.standard.string(forKey: "peel.penguin.outfit") ?? ""
        var changed = false

        if !fedDays.isEmpty && state.fedLog.isEmpty && state.legacyMeals == 0 {
            let uniqueSorted = Array(Set(fedDays)).sorted()
            state.fedLog = uniqueSorted
            state.legacyMeals = uniqueSorted.count
            changed = true
        }

        if !legacyOutfit.isEmpty && legacyOutfit != "classic" && state.outfit.isEmpty {
            switch legacyOutfit {
            case "scarf":
                state.outfit[PenguinOutfitSlot.neck.rawValue] = "legacy_scarf"
                changed = true
            case "bow":
                state.outfit[PenguinOutfitSlot.head.rawValue] = "legacy_bow"
                changed = true
            case "star":
                state.outfit[PenguinOutfitSlot.aura.rawValue] = "legacy_star"
                changed = true
            default:
                break
            }
        }

        UserDefaults.standard.set(true, forKey: Self.migratedKey)
        if changed {
            commerce.profile.penguinStateJSON = state.encodeJSON()
            try? commerce.context.save()
        }
    }
}
