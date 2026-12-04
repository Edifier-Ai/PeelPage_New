import Foundation
import PenguinCore
import SwiftData

struct PenguinFeedResult: Equatable {
    let pose: PenguinPose
    let lineKey: String
    let hungerAfter: Int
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

    init(commerce: CommerceService) {
        self.commerce = commerce
        self.state = PenguinState.decodeJSON(commerce.profile.penguinStateJSON)
        migrateLegacyUserDefaultsIfNeeded()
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

    var currentMood: PenguinMood {
        PenguinCare.effectiveMood(state: state, now: Date())
    }

    var needsOnboarding: Bool {
        state.adoptedAt == nil
    }

    func pendingReturnGiftDays(now: Date = Date()) -> Int? {
        guard !needsOnboarding,
              PenguinCare.shouldOfferReturnGift(lastOpenedAt: state.lastOpenedAt, now: now) else {
            return nil
        }
        let today = DateKeys.day(now, timeZone: .current)
        if UserDefaults.standard.string(forKey: Self.returnGiftClaimedDayKey) == today {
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
        state.hunger = max(state.hunger, 85)
        state.hungerUpdatedAt = now
        state.mood = PenguinMood.happy.rawValue
        state.lastOpenedAt = now
        if state.outfit[PenguinOutfitSlot.neck.rawValue] == nil {
            state.outfit[PenguinOutfitSlot.neck.rawValue] = "outfit_neck_sage"
        }
        ensureStarterScarfOwned()
        save()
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
        let today = DateKeys.day(now, timeZone: .current)
        if state.lastPetDay != today {
            state.lastPetDay = today
            state.petCountToday = 0
        }
        state.petCountToday += 1
        let gainedXP = state.petCountToday <= PenguinCare.maxDailyPetAffection
        if gainedXP {
            state.affectionXP += 5
        }
        state.mood = PenguinMood.happy.rawValue
        save()
        return gainedXP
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
        let beforeLevel = levelProgress.level
        let baseHunger = PenguinCare.decayedHunger(current: state.hunger, lastUpdated: state.hungerUpdatedAt, now: now)
        state.hunger = min(100, baseHunger + meta.hungerGain)
        state.hungerUpdatedAt = now
        state.affectionXP += meta.affectionGain
        state.mood = PenguinMood.happy.rawValue
        let today = DateKeys.day(now, timeZone: .current)
        if !state.fedLog.contains(today) {
            state.fedLog.append(today)
        }
        state.legacyMeals += 1
        save()

        let afterLevel = levelProgress.level
        let pose = PenguinPose(rawValue: meta.pose) ?? .eating
        return PenguinFeedResult(
            pose: pose,
            lineKey: meta.lineKey,
            hungerAfter: state.hunger,
            leveledUpTo: afterLevel > beforeLevel ? afterLevel : nil
        )
    }

    func equip(slot: PenguinOutfitSlot, itemID: String?) {
        if let itemID, !itemID.isEmpty {
            state.outfit[slot.rawValue] = itemID
        } else {
            state.outfit.removeValue(forKey: slot.rawValue)
        }
        save()
    }

    func claimReturnGift(now: Date = Date()) async -> FishGrant? {
        let today = DateKeys.day(now, timeZone: .current)
        let grant = await commerce.claimReward(reason: "return_gift", ref: today)
        UserDefaults.standard.set(today, forKey: Self.returnGiftClaimedDayKey)
        state.lastOpenedAt = now
        state.mood = PenguinMood.happy.rawValue
        state.affectionXP += 10
        save()
        return grant
    }

    func dismissReturnLetter(now: Date = Date()) {
        let today = DateKeys.day(now, timeZone: .current)
        UserDefaults.standard.set(today, forKey: Self.returnGiftClaimedDayKey)
        state.lastOpenedAt = now
        save()
    }

    func setQuietMode(_ enabled: Bool) {
        state.quietMode = enabled
        PeelHaptics.isQuietMode = enabled
        save()
    }

    func save() {
        PeelHaptics.isQuietMode = state.quietMode
        let json = state.encodeJSON()
        commerce.profile.penguinStateJSON = json
        try? commerce.context.save()
        commerce.snapshot += 1
        onSave?()
        if commerce.remote != nil {
            Task { [commerce] in
                await commerce.savePenguinStateRemote(json)
            }
        }
    }

    func reloadFromProfile() {
        let decoded = PenguinState.decodeJSON(commerce.profile.penguinStateJSON)
        if decoded != state {
            state = decoded
        }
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
