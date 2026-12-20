import Foundation

/// Remote-config economy rules. Field names match `app_remote_config.economy_rules`.
/// Journal rewards are capped per calendar day. The 7-day streak bonus is outside that cap.
/// Pro multiplier applies to journal rewards only, then the cap clamps the result.
public enum JournalEntryKind: String, Codable, Equatable, Sendable {
    case fullJournal = "full_journal"
    case quickCheckIn = "quick_checkin"
}

public struct EconomyRules: Codable, Equatable, Sendable {
    public var welcomeBonusFish: Int
    public var dailyFirstJournalFish: Int
    public var extraJournalFish: Int
    public var dailyJournalFishCap: Int
    public var proDailyJournalFishCap: Int
    public var quickCheckInFish: Int
    public var streak7BonusFish: Int
    public var proFishMultiplier: Double

    public init(
        welcomeBonusFish: Int = 50,
        dailyFirstJournalFish: Int = 30,
        extraJournalFish: Int = 10,
        dailyJournalFishCap: Int = 60,
        proDailyJournalFishCap: Int = 75,
        quickCheckInFish: Int = 10,
        streak7BonusFish: Int = 100,
        proFishMultiplier: Double = 1.25
    ) {
        self.welcomeBonusFish = welcomeBonusFish
        self.dailyFirstJournalFish = dailyFirstJournalFish
        self.extraJournalFish = extraJournalFish
        self.dailyJournalFishCap = dailyJournalFishCap
        self.proDailyJournalFishCap = proDailyJournalFishCap
        self.quickCheckInFish = quickCheckInFish
        self.streak7BonusFish = streak7BonusFish
        self.proFishMultiplier = proFishMultiplier
    }

    enum CodingKeys: String, CodingKey {
        case welcomeBonusFish = "welcome_bonus_fish"
        case dailyFirstJournalFish = "daily_first_journal_fish"
        case extraJournalFish = "extra_journal_fish"
        case dailyJournalFishCap = "daily_journal_fish_cap"
        case proDailyJournalFishCap = "pro_daily_journal_fish_cap"
        case quickCheckInFish = "quick_checkin_fish"
        case streak7BonusFish = "streak_7_bonus_fish"
        case proFishMultiplier = "pro_fish_multiplier"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        welcomeBonusFish = try c.decodeIfPresent(Int.self, forKey: .welcomeBonusFish) ?? 50
        dailyFirstJournalFish = try c.decodeIfPresent(Int.self, forKey: .dailyFirstJournalFish) ?? 30
        extraJournalFish = try c.decodeIfPresent(Int.self, forKey: .extraJournalFish) ?? 10
        dailyJournalFishCap = try c.decodeIfPresent(Int.self, forKey: .dailyJournalFishCap) ?? 60
        proFishMultiplier = try c.decodeIfPresent(Double.self, forKey: .proFishMultiplier) ?? 1.25
        let fallbackProCap = max(dailyJournalFishCap, Int((Double(dailyJournalFishCap) * proFishMultiplier).rounded()))
        proDailyJournalFishCap = try c.decodeIfPresent(Int.self, forKey: .proDailyJournalFishCap) ?? fallbackProCap
        quickCheckInFish = try c.decodeIfPresent(Int.self, forKey: .quickCheckInFish) ?? 10
        streak7BonusFish = try c.decodeIfPresent(Int.self, forKey: .streak7BonusFish) ?? 100
    }

    public func effectiveDailyCap(isPro: Bool) -> Int {
        isPro ? max(dailyJournalFishCap, proDailyJournalFishCap) : dailyJournalFishCap
    }

    public static let p0Default = EconomyRules()
}

public struct JournalRewardInput: Equatable, Sendable {
    public var dateKey: String
    public var entryID: String
    /// Journal rewards already stored for this date, excluding a replay of `entryID`.
    public var journalsRewardedToday: Int
    public var fishEarnedFromJournalsToday: Int
    public var alreadyClaimedForThisEntry: Bool
    public var streakDays: Int
    public var streakBonusAlreadyGranted: Bool
    public var isPro: Bool
    public var entryKind: JournalEntryKind
    /// Full journals already rewarded today; nil falls back to `journalsRewardedToday`.
    public var fullJournalsRewardedToday: Int?

    public init(
        dateKey: String,
        entryID: String,
        journalsRewardedToday: Int,
        fishEarnedFromJournalsToday: Int,
        alreadyClaimedForThisEntry: Bool,
        streakDays: Int,
        streakBonusAlreadyGranted: Bool,
        isPro: Bool,
        entryKind: JournalEntryKind = .fullJournal,
        fullJournalsRewardedToday: Int? = nil
    ) {
        self.dateKey = dateKey
        self.entryID = entryID
        self.journalsRewardedToday = journalsRewardedToday
        self.fishEarnedFromJournalsToday = fishEarnedFromJournalsToday
        self.alreadyClaimedForThisEntry = alreadyClaimedForThisEntry
        self.streakDays = streakDays
        self.streakBonusAlreadyGranted = streakBonusAlreadyGranted
        self.isPro = isPro
        self.entryKind = entryKind
        self.fullJournalsRewardedToday = fullJournalsRewardedToday
    }
}

public struct FishGrant: Equatable, Sendable {
    public var delta: Int
    public var reasonType: String
    public var idempotencyKey: String
    public var refID: String

    public init(delta: Int, reasonType: String, idempotencyKey: String, refID: String) {
        self.delta = delta
        self.reasonType = reasonType
        self.idempotencyKey = idempotencyKey
        self.refID = refID
    }
}

public struct JournalRewardDecision: Equatable, Sendable {
    public var grants: [FishGrant]

    public var totalFish: Int { grants.reduce(0) { $0 + $1.delta } }

    public init(grants: [FishGrant]) {
        self.grants = grants
    }
}

public enum RewardCalculator {
    public static let journalReason = "journal_reward"
    public static let streakReason = "streak_bonus"
    public static let welcomeReason = "welcome_gift"
    public static let penguinEnergizedBonusReason = "penguin_energized_bonus"
    public static let adFishTopupReason = "ad_fish_topup"
    public static let penguinLevelGiftReason = "penguin_level_gift"
    public static let penguinLevelGiftDoubleReason = "penguin_level_gift_double"

    public static func welcomeGrant(rules: EconomyRules, userID: String) -> FishGrant {
        FishGrant(
            delta: max(0, rules.welcomeBonusFish),
            reasonType: welcomeReason,
            idempotencyKey: "welcome:\(userID)",
            refID: "welcome"
        )
    }

    /// Mirrors `claim_journal_reward` in the Supabase migration.
    /// Quick check-in shares the daily first-entry quota (10/Pro 15); writing a full journal later tops up (+20/Pro +30).
    public static func decide(rules: EconomyRules, input: JournalRewardInput) -> JournalRewardDecision {
        var grants: [FishGrant] = []

        if !input.alreadyClaimedForThisEntry {
            let fullCount = input.fullJournalsRewardedToday ?? input.journalsRewardedToday
            let base: Int
            let keyPrefix: String
            switch input.entryKind {
            case .quickCheckIn:
                base = input.journalsRewardedToday == 0 ? rules.quickCheckInFish : 0
                keyPrefix = "checkin"
            case .fullJournal:
                if input.journalsRewardedToday == 0 {
                    base = rules.dailyFirstJournalFish
                } else if fullCount == 0 {
                    base = max(0, rules.dailyFirstJournalFish - rules.quickCheckInFish)
                } else {
                    base = rules.extraJournalFish
                }
                keyPrefix = "journal"
            }
            let multiplier = input.isPro ? rules.proFishMultiplier : 1
            let scaled = Int((Double(max(0, base)) * multiplier).rounded())
            let dailyCap = rules.effectiveDailyCap(isPro: input.isPro)
            let room = max(0, dailyCap - max(0, input.fishEarnedFromJournalsToday))
            let fish = min(max(0, scaled), room)
            if fish > 0 {
                grants.append(
                    FishGrant(
                        delta: fish,
                        reasonType: journalReason,
                        idempotencyKey: "\(keyPrefix):\(input.dateKey):\(input.entryID)",
                        refID: "day:\(input.dateKey)"
                    )
                )
            }
        }

        if input.streakDays > 0,
           input.streakDays.isMultiple(of: 7),
           !input.streakBonusAlreadyGranted {
            let bonus = max(0, rules.streak7BonusFish)
            if bonus > 0 {
                grants.append(
                    FishGrant(
                        delta: bonus,
                        reasonType: streakReason,
                        idempotencyKey: "streak7:\(input.dateKey):\(input.streakDays)",
                        refID: "streak:\(input.streakDays)"
                    )
                )
            }
        }

        return JournalRewardDecision(grants: grants)
    }
}
