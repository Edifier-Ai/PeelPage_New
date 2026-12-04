import Foundation

// MARK: - B4: Daily Quests & Achievements

public enum DailyQuestKind: String, Codable, CaseIterable, Sendable {
    case writeJournal = "write_journal"
    case placeSticker = "place_sticker"
    case carePenguin = "care_penguin"
    case moodCheckIn = "mood_checkin"
    case extraJournal = "extra_journal"
}

public struct DailyQuestDefinition: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: DailyQuestKind
    public var titleKey: String
    public var rewardFish: Int
    public var targetCount: Int

    public init(id: String, kind: DailyQuestKind, titleKey: String, rewardFish: Int, targetCount: Int = 1) {
        self.id = id
        self.kind = kind
        self.titleKey = titleKey
        self.rewardFish = rewardFish
        self.targetCount = max(1, targetCount)
    }
}

public struct AchievementDefinition: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var assetKey: String
    public var titleKey: String
    public var detailKey: String
    public var targetCount: Int
    public var rewardFish: Int

    public init(id: String, assetKey: String, titleKey: String, detailKey: String, targetCount: Int, rewardFish: Int) {
        self.id = id
        self.assetKey = assetKey
        self.titleKey = titleKey
        self.detailKey = detailKey
        self.targetCount = max(1, targetCount)
        self.rewardFish = max(0, rewardFish)
    }
}

public struct AchievementProgressInput: Equatable, Sendable {
    public var totalEntries: Int
    public var uniqueMoodCount: Int
    public var currentStreak: Int
    public var hasMidnightEntry: Bool
    public var ownedCollectionCount: Int

    public init(
        totalEntries: Int,
        uniqueMoodCount: Int,
        currentStreak: Int,
        hasMidnightEntry: Bool,
        ownedCollectionCount: Int
    ) {
        self.totalEntries = totalEntries
        self.uniqueMoodCount = uniqueMoodCount
        self.currentStreak = currentStreak
        self.hasMidnightEntry = hasMidnightEntry
        self.ownedCollectionCount = ownedCollectionCount
    }
}

public enum QuestCatalog {
    public static let allDailyPool: [DailyQuestDefinition] = [
        DailyQuestDefinition(id: "write_journal", kind: .writeJournal, titleKey: "progress.quest.write_journal", rewardFish: 15, targetCount: 1),
        DailyQuestDefinition(id: "place_sticker", kind: .placeSticker, titleKey: "progress.quest.place_sticker", rewardFish: 10, targetCount: 1),
        DailyQuestDefinition(id: "care_penguin", kind: .carePenguin, titleKey: "progress.quest.care_penguin", rewardFish: 15, targetCount: 1),
        DailyQuestDefinition(id: "mood_checkin", kind: .moodCheckIn, titleKey: "progress.quest.mood_checkin", rewardFish: 10, targetCount: 1),
        DailyQuestDefinition(id: "extra_journal", kind: .extraJournal, titleKey: "progress.quest.extra_journal", rewardFish: 15, targetCount: 1),
    ]

    /// Returns 3 deterministic daily quests for `dateKey` (`YYYY-MM-DD`), 10-15 fish each (<= 45/day).
    public static func dailyQuests(for dateKey: String) -> [DailyQuestDefinition] {
        let primary = allDailyPool[0] // Always include write_journal (15 fish)
        let rotating = Array(allDailyPool.dropFirst())
        let dayHash = dateKey.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        let idxA = abs(dayHash) % rotating.count
        let idxB = (idxA + 1) % rotating.count
        return [primary, rotating[idxA], rotating[idxB]]
    }

    public static let achievements: [AchievementDefinition] = [
        AchievementDefinition(id: "first_page", assetKey: "stk_ach_first_page", titleKey: "progress.ach.first_page.title", detailKey: "progress.ach.first_page.detail", targetCount: 1, rewardFish: 20),
        AchievementDefinition(id: "ten_pages", assetKey: "stk_ach_ten_pages", titleKey: "progress.ach.ten_pages.title", detailKey: "progress.ach.ten_pages.detail", targetCount: 10, rewardFish: 50),
        AchievementDefinition(id: "fifty_pages", assetKey: "stk_ach_fifty_pages", titleKey: "progress.ach.fifty_pages.title", detailKey: "progress.ach.fifty_pages.detail", targetCount: 50, rewardFish: 150),
        AchievementDefinition(id: "hundred_pages", assetKey: "stk_ach_hundred_pages", titleKey: "progress.ach.hundred_pages.title", detailKey: "progress.ach.hundred_pages.detail", targetCount: 100, rewardFish: 300),
        AchievementDefinition(id: "five_moods", assetKey: "stk_ach_five_moods", titleKey: "progress.ach.five_moods.title", detailKey: "progress.ach.five_moods.detail", targetCount: 5, rewardFish: 30),
        AchievementDefinition(id: "streak_7", assetKey: "stk_ach_streak_7", titleKey: "progress.ach.streak_7.title", detailKey: "progress.ach.streak_7.detail", targetCount: 7, rewardFish: 50),
        AchievementDefinition(id: "streak_30", assetKey: "stk_ach_streak_30", titleKey: "progress.ach.streak_30.title", detailKey: "progress.ach.streak_30.detail", targetCount: 30, rewardFish: 150),
        AchievementDefinition(id: "night_owl", assetKey: "stk_ach_night_owl", titleKey: "progress.ach.night_owl.title", detailKey: "progress.ach.night_owl.detail", targetCount: 1, rewardFish: 25),
        AchievementDefinition(id: "collector", assetKey: "stk_ach_collector", titleKey: "progress.ach.collector.title", detailKey: "progress.ach.collector.detail", targetCount: 5, rewardFish: 40),
    ]

    public static func progressValue(for achievement: AchievementDefinition, input: AchievementProgressInput) -> Int {
        switch achievement.id {
        case "first_page", "ten_pages", "fifty_pages", "hundred_pages":
            return input.totalEntries
        case "five_moods":
            return input.uniqueMoodCount
        case "streak_7", "streak_30":
            return input.currentStreak
        case "night_owl":
            return input.hasMidnightEntry ? 1 : 0
        case "collector":
            return input.ownedCollectionCount
        default:
            return 0
        }
    }
}

// MARK: - B5: Streak Freeze Calculator

public struct StreakEvaluation: Equatable, Sendable {
    public var streakDays: Int
    public var newlyFrozenDates: [String]
    public var allFrozenDates: Set<String>

    public init(streakDays: Int, newlyFrozenDates: [String], allFrozenDates: Set<String>) {
        self.streakDays = streakDays
        self.newlyFrozenDates = newlyFrozenDates
        self.allFrozenDates = allFrozenDates
    }
}

public enum StreakCalculator {
    public static let freezeItemID = "item_streak_freeze"
    public static let freezePriceFish = 50
    public static let maxOwnedFreezes = 2

    /// Computes the current streak, auto-applying available freezes to missed days (up to `availableFreezes`)
    /// only when doing so bridges to an existing recorded/frozen day. Yesterday backfill counts naturally.
    public static func evaluate(
        entryDates: Set<String>,
        frozenDates: Set<String>,
        availableFreezes: Int,
        today: String
    ) -> StreakEvaluation {
        let activeDates = entryDates.union(frozenDates)
        guard !activeDates.isEmpty else {
            return StreakEvaluation(streakDays: 0, newlyFrozenDates: [], allFrozenDates: frozenDates)
        }

        var remainingFreezes = max(0, availableFreezes)
        var newlyFrozen: [String] = []
        var combinedFrozen = frozenDates

        // Determine starting cursor: today if recorded/frozen, else yesterday if recorded/frozen or bridgeable.
        var cursor: String
        if activeDates.contains(today) {
            cursor = today
        } else if let yesterday = DateKeys.addingDays(today, -1) {
            if activeDates.contains(yesterday) {
                cursor = yesterday
            } else if remainingFreezes > 0,
                      canBridge(fromMissedDay: yesterday, activeDates: activeDates, freezesAvailable: remainingFreezes) {
                cursor = yesterday
            } else {
                return StreakEvaluation(streakDays: 0, newlyFrozenDates: [], allFrozenDates: frozenDates)
            }
        } else {
            return StreakEvaluation(streakDays: 0, newlyFrozenDates: [], allFrozenDates: frozenDates)
        }

        var count = 0
        while true {
            if entryDates.contains(cursor) || combinedFrozen.contains(cursor) {
                count += 1
            } else if remainingFreezes > 0,
                      canBridge(fromMissedDay: cursor, activeDates: activeDates, freezesAvailable: remainingFreezes) {
                remainingFreezes -= 1
                newlyFrozen.append(cursor)
                combinedFrozen.insert(cursor)
                count += 1
            } else {
                break
            }
            guard let prev = DateKeys.addingDays(cursor, -1) else { break }
            cursor = prev
        }

        return StreakEvaluation(
            streakDays: count,
            newlyFrozenDates: newlyFrozen,
            allFrozenDates: combinedFrozen
        )
    }

    private static func canBridge(fromMissedDay day: String, activeDates: Set<String>, freezesAvailable: Int) -> Bool {
        guard freezesAvailable > 0 else { return false }
        var check = day
        for step in 1...freezesAvailable {
            guard let prev = DateKeys.addingDays(check, -1) else { return false }
            if activeDates.contains(prev) { return true }
            if step == freezesAvailable { return false }
            check = prev
        }
        return false
    }
}

// MARK: - B6: Gacha Machine

public enum GachaRarity: String, Codable, CaseIterable, Sendable {
    case common
    case rare
    case epic

    public var duplicateRefundFish: Int {
        switch self {
        case .common: return 15
        case .rare: return 18
        case .epic: return 20
        }
    }
}

public struct GachaPoolEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var assetKey: String
    public var titleKey: String
    public var rarity: GachaRarity
    public var weight: Int
    public let rewardShopItemID: String?

    public init(
        id: String,
        assetKey: String,
        titleKey: String,
        rarity: GachaRarity,
        weight: Int,
        rewardShopItemID: String? = nil
    ) {
        self.id = id
        self.assetKey = assetKey
        self.titleKey = titleKey
        self.rarity = rarity
        self.weight = max(1, weight)
        self.rewardShopItemID = rewardShopItemID
    }
}

public struct GachaDrawResult: Equatable, Sendable {
    public var entry: GachaPoolEntry
    public var isDuplicate: Bool
    public var refundFish: Int

    public init(entry: GachaPoolEntry, isDuplicate: Bool, refundFish: Int) {
        self.entry = entry
        self.isDuplicate = isDuplicate
        self.refundFish = refundFish
    }
}

public enum GachaEngine {
    public static let pullItemID = "gacha_antarctic_box"
    public static let pullPriceFish = 60

    public static let defaultPool: [GachaPoolEntry] = [
        GachaPoolEntry(
            id: "gacha_aurora_seal",
            assetKey: "stk_item_gacha_seal",
            titleKey: "progress.gacha.item.aurora_seal",
            rarity: .common,
            weight: 30,
            rewardShopItemID: "decor_shelf_jar"
        ),
        GachaPoolEntry(
            id: "gacha_ice_tea",
            assetKey: "stk_item_gacha_tea",
            titleKey: "progress.gacha.item.ice_tea",
            rarity: .common,
            weight: 30,
            rewardShopItemID: "food_cocoa"
        ),
        GachaPoolEntry(
            id: "gacha_snow_globe",
            assetKey: "stk_item_gacha_globe",
            titleKey: "progress.gacha.item.snow_globe",
            rarity: .common,
            weight: 30,
            rewardShopItemID: "item_aurora_snow_charm"
        ),
        GachaPoolEntry(
            id: "gacha_polaroid_aurora",
            assetKey: "stk_item_gacha_frame",
            titleKey: "progress.gacha.item.polaroid_aurora",
            rarity: .rare,
            weight: 15,
            rewardShopItemID: "decor_wallpaper_aurora"
        ),
        GachaPoolEntry(
            id: "gacha_knit_hat",
            assetKey: "stk_outfit_head_knit",
            titleKey: "progress.gacha.item.knit_hat",
            rarity: .rare,
            weight: 15,
            rewardShopItemID: "outfit_head_beanie"
        ),
        GachaPoolEntry(
            id: "gacha_star_lantern",
            assetKey: "stk_decor_slot_lantern",
            titleKey: "progress.gacha.item.star_lantern",
            rarity: .rare,
            weight: 15,
            rewardShopItemID: "decor_lamp_warm"
        ),
        GachaPoolEntry(
            id: "gacha_crown_penguin",
            assetKey: "stk_item_gacha_crown",
            titleKey: "progress.gacha.item.crown_penguin",
            rarity: .epic,
            weight: 5,
            rewardShopItemID: "outfit_aura_star"
        ),
        GachaPoolEntry(
            id: "gacha_crystal_igloo",
            assetKey: "stk_decor_window_crystal",
            titleKey: "progress.gacha.item.crystal_igloo",
            rarity: .epic,
            weight: 5,
            rewardShopItemID: "decor_window_arch"
        ),
    ]

    public static func rewardShopItemID(for gachaID: String) -> String? {
        if let hit = defaultPool.first(where: { $0.id == gachaID })?.rewardShopItemID {
            return hit
        }
        if gachaID == "gacha_aurora_tea" {
            return "food_cocoa"
        }
        return nil
    }

    public static func draw(
        pool: [GachaPoolEntry] = defaultPool,
        ownedIDs: Set<String>,
        seed: UInt64
    ) -> GachaDrawResult? {
        guard !pool.isEmpty else { return nil }
        let totalWeight = pool.reduce(0) { $0 + max(1, $1.weight) }
        guard totalWeight > 0 else { return nil }

        // SplitMix64 step for deterministic uniform distribution from seed.
        var z = seed &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        let roll = Int(z % UInt64(totalWeight))

        var cumulative = 0
        var chosen = pool[0]
        for entry in pool {
            cumulative += max(1, entry.weight)
            if roll < cumulative {
                chosen = entry
                break
            }
        }

        let isDuplicate = ownedIDs.contains(chosen.id)
        let refund = isDuplicate ? chosen.rarity.duplicateRefundFish : 0
        return GachaDrawResult(entry: chosen, isDuplicate: isDuplicate, refundFish: refund)
    }
}

// MARK: - E2 & E3: Pro Perks & Timed Sales

public enum ProPerks {
    public static let monthlyGiftItemID = "pro_monthly_gift_item"

    public static func canClaimMonthlyGift(isPro: Bool, monthKey: String, claimedMonths: Set<String>) -> Bool {
        isPro && !monthKey.isEmpty && !claimedMonths.contains(monthKey)
    }

    public static func canClaimMonthlyFreeze(
        isPro: Bool,
        monthKey: String,
        claimedMonths: Set<String>,
        ownedFreezes: Int,
        maxFreezes: Int = StreakCalculator.maxOwnedFreezes
    ) -> Bool {
        isPro && !monthKey.isEmpty && !claimedMonths.contains(monthKey) && ownedFreezes < maxFreezes
    }
}

public enum SalePricing {
    public static func isSaleActive(salePriceFish: Int?, saleUntil: Date?, regularOrProBase: Int, now: Date = Date()) -> Bool {
        guard let sale = salePriceFish, sale >= 0, sale < regularOrProBase else { return false }
        if let until = saleUntil {
            return until > now
        }
        return true
    }

    public static func remainingText(until: Date, now: Date = Date()) -> String? {
        let seconds = Int(until.timeIntervalSince(now))
        guard seconds > 0 else { return nil }
        let hours = seconds / 3600
        if hours >= 24 {
            return "\(hours / 24)d"
        }
        if hours >= 1 {
            return "\(hours)h"
        }
        let mins = max(1, seconds / 60)
        return "\(mins)m"
    }
}
