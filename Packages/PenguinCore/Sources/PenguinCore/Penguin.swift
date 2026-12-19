import Foundation

public enum PenguinGrowthStage: String, Codable, CaseIterable, Sendable {
    case chick
    case junior
    case explorer

    public var titleKey: String {
        "penguin.stage." + rawValue
    }

    public var scaleMultiplier: Double {
        switch self {
        case .chick: return 0.90
        case .junior: return 0.95
        case .explorer: return 1.0
        }
    }
}

public enum PenguinPose: String, Codable, CaseIterable, Sendable {
    case idle
    case happy
    case eating
    case hungry
    case petted
    case sleepy
    case waving
    case writing
    case cheer
    case reading
    case backpack

    public var assetKey: String {
        "stk_penguin_" + rawValue
    }
}

public enum PenguinMood: String, Codable, CaseIterable, Sendable {
    case calm
    case happy
    case cozy
    case hungry
    case sleepy
    case excited

    public var titleKey: String {
        "penguin.mood." + rawValue
    }

    public var defaultPose: PenguinPose {
        switch self {
        case .calm: return .idle
        case .happy: return .happy
        case .cozy: return .reading
        case .hungry: return .hungry
        case .sleepy: return .sleepy
        case .excited: return .cheer
        }
    }
}

public struct PenguinFoodMetadata: Codable, Equatable, Sendable {
    public var hungerGain: Int
    public var affectionGain: Int
    public var pose: String
    public var lineKey: String

    public init(
        hungerGain: Int = 25,
        affectionGain: Int = 15,
        pose: String = PenguinPose.eating.rawValue,
        lineKey: String = "penguin.feed.line.default"
    ) {
        self.hungerGain = hungerGain
        self.affectionGain = affectionGain
        self.pose = pose
        self.lineKey = lineKey
    }

    enum CodingKeys: String, CodingKey {
        case hungerGain = "hunger_gain"
        case affectionGain = "affection_gain"
        case pose
        case lineKey = "line_key"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hungerGain = max(1, try c.decodeIfPresent(Int.self, forKey: .hungerGain) ?? 25)
        affectionGain = max(0, try c.decodeIfPresent(Int.self, forKey: .affectionGain) ?? 15)
        pose = try c.decodeIfPresent(String.self, forKey: .pose) ?? PenguinPose.eating.rawValue
        lineKey = try c.decodeIfPresent(String.self, forKey: .lineKey) ?? "penguin.feed.line.default"
    }

    public static func parse(from metadataJSON: String) -> PenguinFoodMetadata {
        guard let data = metadataJSON.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(PenguinFoodMetadata.self, from: data) else {
            return PenguinFoodMetadata()
        }
        return decoded
    }
}

public struct PenguinOutfitMetadata: Codable, Equatable, Sendable {
    public var slot: PenguinOutfitSlot
    public var unlockLevel: Int?

    public init(slot: PenguinOutfitSlot, unlockLevel: Int? = nil) {
        self.slot = slot
        self.unlockLevel = unlockLevel
    }

    enum CodingKeys: String, CodingKey {
        case slot
        case unlockLevel = "unlock_level"
    }

    public static func parse(from metadataJSON: String) -> PenguinOutfitMetadata? {
        guard let data = metadataJSON.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(PenguinOutfitMetadata.self, from: data)
    }
}

public enum PenguinFullnessTier: String, Codable, CaseIterable, Sendable {
    case hungry
    case peckish
    case cozy
    case energized

    public var titleKey: String {
        "penguin.tier." + rawValue
    }
}

public struct PenguinLevelProgress: Equatable, Sendable {
    public let level: Int
    public let currentInLevel: Int
    public let neededForNext: Int
    public let fraction: Double
    public let stage: PenguinGrowthStage

    public var remainingXP: Int {
        max(0, neededForNext - currentInLevel)
    }

    public var isCloseToLevelUp: Bool {
        guard level < PenguinLeveling.maxLevel, neededForNext > 0 else { return false }
        return fraction >= 0.75 || remainingXP <= 10
    }

    public func willLevelUp(addingXP gain: Int) -> Bool {
        guard level < PenguinLeveling.maxLevel, neededForNext > 0 else { return false }
        return (currentInLevel + max(0, gain)) >= neededForNext
    }
}

public enum PenguinLeveling {
    public static let maxLevel = 20

    public static func xpForNextLevel(from level: Int) -> Int {
        guard level < maxLevel else { return 0 }
        let clamped = max(1, level)
        return 25 + (clamped - 1) * 15
    }

    public static func progress(forXP rawXP: Int) -> PenguinLevelProgress {
        var remaining = max(0, rawXP)
        var level = 1
        while level < maxLevel {
            let needed = xpForNextLevel(from: level)
            if remaining < needed {
                let fraction = needed > 0 ? Double(remaining) / Double(needed) : 1.0
                return PenguinLevelProgress(
                    level: level,
                    currentInLevel: remaining,
                    neededForNext: needed,
                    fraction: min(1.0, max(0.0, fraction)),
                    stage: stage(forLevel: level)
                )
            }
            remaining -= needed
            level += 1
        }
        return PenguinLevelProgress(
            level: maxLevel,
            currentInLevel: 0,
            neededForNext: 0,
            fraction: 1.0,
            stage: stage(forLevel: maxLevel)
        )
    }

    public static func level(forXP xp: Int) -> Int {
        progress(forXP: xp).level
    }

    public static func stage(forLevel level: Int) -> PenguinGrowthStage {
        switch level {
        case ...5: return .chick
        case 6...12: return .junior
        default: return .explorer
        }
    }
}

public enum PenguinCare {
    /// Gentle floor: the penguin never starves or suffers harsh penalties.
    public static let minimumGentleHunger = 15
    public static let hungryThreshold = 30
    public static let peckishThreshold = 60
    public static let energizedThreshold = 85
    public static let initialAdoptHunger = 95
    public static let hungerDecayPerHour = 1.0
    public static let maxDailyPetAffection = 3
    public static let basePetAffectionXP = 5
    public static let energizedPetAffectionXP = 8
    public static let energizedJournalBonusFish = 10
    public static let levelUpGiftBaseFish = 15
    public static let returnGiftDaysThreshold = 3

    public static func fullnessTier(for hunger: Int) -> PenguinFullnessTier {
        let clamped = min(100, max(0, hunger))
        if clamped < hungryThreshold {
            return .hungry
        } else if clamped < peckishThreshold {
            return .peckish
        } else if clamped < energizedThreshold {
            return .cozy
        } else {
            return .energized
        }
    }

    public static func effectiveFullnessTier(state: PenguinState, now: Date = Date()) -> PenguinFullnessTier {
        let hunger = decayedHunger(current: state.hunger, lastUpdated: state.hungerUpdatedAt, now: now)
        return fullnessTier(for: hunger)
    }

    public static func petAffectionGain(for hunger: Int) -> Int {
        fullnessTier(for: hunger) == .energized ? energizedPetAffectionXP : basePetAffectionXP
    }

    public static func decayedHunger(current: Int, lastUpdated: Date, now: Date) -> Int {
        let clamped = min(100, max(0, current))
        guard lastUpdated.timeIntervalSince1970 > 0, now > lastUpdated else {
            return clamped
        }
        let elapsedHours = now.timeIntervalSince(lastUpdated) / 3600.0
        let decay = Int(elapsedHours * hungerDecayPerHour)
        guard decay > 0 else { return clamped }
        if clamped <= minimumGentleHunger {
            return clamped
        }
        return max(minimumGentleHunger, clamped - decay)
    }

    public static func effectiveMood(state: PenguinState, now: Date = Date()) -> PenguinMood {
        let hunger = decayedHunger(current: state.hunger, lastUpdated: state.hungerUpdatedAt, now: now)
        let parsed = PenguinMood(rawValue: state.mood)
        switch fullnessTier(for: hunger) {
        case .hungry:
            return .hungry
        case .peckish:
            return parsed == .sleepy ? .sleepy : .calm
        case .cozy:
            return parsed == .sleepy ? .sleepy : .cozy
        case .energized:
            if let parsed, parsed != .hungry {
                return parsed
            }
            return .happy
        }
    }

    public static func daysSinceLastOpen(lastOpenedAt: Date?, now: Date = Date()) -> Int {
        guard let lastOpenedAt, now > lastOpenedAt else { return 0 }
        return Int(now.timeIntervalSince(lastOpenedAt) / 86_400.0)
    }

    public static func shouldOfferReturnGift(lastOpenedAt: Date?, now: Date = Date()) -> Bool {
        daysSinceLastOpen(lastOpenedAt: lastOpenedAt, now: now) >= returnGiftDaysThreshold
    }
}
