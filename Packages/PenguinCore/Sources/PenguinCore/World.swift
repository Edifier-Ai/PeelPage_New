import Foundation

// MARK: - C2: Day/Night Lighting & Mood Weather

public enum DayPhase: String, Codable, CaseIterable, Sendable {
    case dawn
    case morning
    case afternoon
    case evening
    case night

    public static func from(date: Date = Date(), calendar: Calendar = .current) -> DayPhase {
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 5..<8: return .dawn
        case 8..<12: return .morning
        case 12..<17: return .afternoon
        case 17..<20: return .evening
        default: return .night
        }
    }
}

public enum RoomWeather: String, Codable, CaseIterable, Sendable {
    case clear
    case sunbeams
    case snow
    case aurora
    case sparkles

    public static func from(moodStickerID: String?, dayPhase: DayPhase) -> RoomWeather {
        let mood = (moodStickerID ?? "").lowercased()
        if mood.contains("rainy") || mood.contains("sleepy") || mood.contains("cocoa") {
            return .snow
        }
        if mood.contains("happy") || mood.contains("cheer") || mood.contains("coffee") {
            return dayPhase == .night ? .aurora : .sunbeams
        }
        if mood.contains("star") || mood.contains("fish") {
            return .sparkles
        }
        if dayPhase == .night || dayPhase == .evening {
            return .aurora
        }
        return .clear
    }
}

public struct WorldAtmosphere: Equatable, Sendable {
    public let phase: DayPhase
    public let weather: RoomWeather

    public init(phase: DayPhase, weather: RoomWeather) {
        self.phase = phase
        self.weather = weather
    }

    public static func current(date: Date = Date(), latestMoodStickerID: String?, calendar: Calendar = .current) -> WorldAtmosphere {
        let phase = DayPhase.from(date: date, calendar: calendar)
        let weather = RoomWeather.from(moodStickerID: latestMoodStickerID, dayPhase: phase)
        return WorldAtmosphere(phase: phase, weather: weather)
    }
}

// MARK: - C1: Decoratable Cottage

public enum RoomSlot: String, Codable, CaseIterable, Identifiable, Sendable {
    case wallpaper
    case floor
    case window
    case rug
    case desk
    case lamp
    case plant
    case shelf
    case keepsake

    public var id: String { rawValue }
    public var isBaseLayer: Bool {
        self == .wallpaper || self == .floor || self == .window
    }
}

public typealias RoomDecorSlot = RoomSlot

public struct RoomDecorMetadata: Codable, Equatable, Sendable {
    public var slot: String
    public var setID: String?
    public var themeTag: String?

    enum CodingKeys: String, CodingKey {
        case slot
        case setID = "set_id"
        case themeTag = "theme_tag"
    }

    public init(slot: String = "", setID: String? = nil, themeTag: String? = nil) {
        self.slot = slot
        self.setID = setID
        self.themeTag = themeTag
    }

    public static func decode(_ json: String) -> RoomDecorMetadata? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(RoomDecorMetadata.self, from: data)
    }
}

public struct RoomBundleMetadata: Codable, Equatable, Sendable {
    public var itemIDs: [String]
    public var themeTag: String?

    enum CodingKeys: String, CodingKey {
        case itemIDs = "item_ids"
        case themeTag = "theme_tag"
    }

    public init(itemIDs: [String] = [], themeTag: String? = nil) {
        self.itemIDs = itemIDs
        self.themeTag = themeTag
    }

    public static func decode(_ json: String) -> RoomBundleMetadata? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(RoomBundleMetadata.self, from: data)
    }
}

public enum RoomLayoutHelper {
    public static func slot(for item: ShopItem) -> RoomSlot? {
        guard item.kind == .decor, let meta = RoomDecorMetadata.decode(item.metadataJSON) else {
            return nil
        }
        return RoomSlot(rawValue: meta.slot)
    }

    public static func equippedItemID(for slot: RoomSlot, in layout: PenguinRoomLayout) -> String? {
        let value: String?
        switch slot {
        case .wallpaper: value = layout.wallpaper
        case .floor: value = layout.floor
        case .window: value = layout.window
        case .rug, .desk, .lamp, .plant, .shelf, .keepsake:
            value = layout.slots[slot.rawValue]
        }
        return (value ?? "").isEmpty ? nil : value
    }

    public static func equip(itemID: String?, slot: RoomSlot, into layout: inout PenguinRoomLayout) {
        let value = itemID ?? ""
        switch slot {
        case .wallpaper: layout.wallpaper = value
        case .floor: layout.floor = value
        case .window: layout.window = value
        case .rug, .desk, .lamp, .plant, .shelf, .keepsake:
            if value.isEmpty {
                layout.slots.removeValue(forKey: slot.rawValue)
            } else {
                layout.slots[slot.rawValue] = value
            }
        }
    }

    public static func applyThemeSet(bundle: ShopItem, catalog: [ShopItem], into layout: inout PenguinRoomLayout) -> Int {
        guard bundle.kind == .bundle, let meta = RoomBundleMetadata.decode(bundle.metadataJSON) else {
            return 0
        }
        var applied = 0
        let byID = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
        for id in meta.itemIDs {
            if let decor = byID[id], let slot = slot(for: decor) {
                equip(itemID: decor.id, slot: slot, into: &layout)
                applied += 1
            }
        }
        return applied
    }
}

// MARK: - C5 & B3: Antarctica Map & Adventures

public struct AntarcticaLandmark: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let titleKey: String
    public let subtitleKey: String
    public let mapAssetKey: String
    public let postcardAssetKey: String
    public let durationSeconds: TimeInterval
    public let mapX: Double
    public let mapY: Double
    public let requiredVisits: Int

    public init(
        id: String,
        titleKey: String,
        subtitleKey: String,
        mapAssetKey: String,
        postcardAssetKey: String,
        durationSeconds: TimeInterval,
        mapX: Double,
        mapY: Double,
        requiredVisits: Int = 3
    ) {
        self.id = id
        self.titleKey = titleKey
        self.subtitleKey = subtitleKey
        self.mapAssetKey = mapAssetKey
        self.postcardAssetKey = postcardAssetKey
        self.durationSeconds = durationSeconds
        self.mapX = mapX
        self.mapY = mapY
        self.requiredVisits = requiredVisits
    }
}

public enum AdventureCatalog {
    public static let landmarks: [AntarcticaLandmark] = [
        AntarcticaLandmark(
            id: "glacier_post",
            titleKey: "world.landmark.glacier_post.title",
            subtitleKey: "world.landmark.glacier_post.sub",
            mapAssetKey: "stk_map_glacier_post",
            postcardAssetKey: "stk_postcard_glacier_post",
            durationSeconds: 7200, // 2h
            mapX: 0.22,
            mapY: 0.28
        ),
        AntarcticaLandmark(
            id: "aurora_station",
            titleKey: "world.landmark.aurora_station.title",
            subtitleKey: "world.landmark.aurora_station.sub",
            mapAssetKey: "stk_map_aurora_station",
            postcardAssetKey: "stk_postcard_aurora_station",
            durationSeconds: 10800, // 3h
            mapX: 0.72,
            mapY: 0.22
        ),
        AntarcticaLandmark(
            id: "cocoa_cabin",
            titleKey: "world.landmark.cocoa_cabin.title",
            subtitleKey: "world.landmark.cocoa_cabin.sub",
            mapAssetKey: "stk_map_cocoa_cabin",
            postcardAssetKey: "stk_postcard_cocoa_cabin",
            durationSeconds: 7200, // 2h
            mapX: 0.38,
            mapY: 0.45
        ),
        AntarcticaLandmark(
            id: "whale_bay",
            titleKey: "world.landmark.whale_bay.title",
            subtitleKey: "world.landmark.whale_bay.sub",
            mapAssetKey: "stk_map_whale_bay",
            postcardAssetKey: "stk_postcard_whale_bay",
            durationSeconds: 10800, // 3h
            mapX: 0.18,
            mapY: 0.64
        ),
        AntarcticaLandmark(
            id: "iceberg_cafe",
            titleKey: "world.landmark.iceberg_cafe.title",
            subtitleKey: "world.landmark.iceberg_cafe.sub",
            mapAssetKey: "stk_map_iceberg_cafe",
            postcardAssetKey: "stk_postcard_iceberg_cafe",
            durationSeconds: 9000, // 2.5h
            mapX: 0.58,
            mapY: 0.48
        ),
        AntarcticaLandmark(
            id: "penguin_springs",
            titleKey: "world.landmark.penguin_springs.title",
            subtitleKey: "world.landmark.penguin_springs.sub",
            mapAssetKey: "stk_map_penguin_springs",
            postcardAssetKey: "stk_postcard_penguin_springs",
            durationSeconds: 10800, // 3h
            mapX: 0.80,
            mapY: 0.56
        ),
        AntarcticaLandmark(
            id: "shipwreck_museum",
            titleKey: "world.landmark.shipwreck_museum.title",
            subtitleKey: "world.landmark.shipwreck_museum.sub",
            mapAssetKey: "stk_map_shipwreck_museum",
            postcardAssetKey: "stk_postcard_shipwreck_museum",
            durationSeconds: 14400, // 4h
            mapX: 0.34,
            mapY: 0.78
        ),
        AntarcticaLandmark(
            id: "starlight_cape",
            titleKey: "world.landmark.starlight_cape.title",
            subtitleKey: "world.landmark.starlight_cape.sub",
            mapAssetKey: "stk_map_starlight_cape",
            postcardAssetKey: "stk_postcard_starlight_cape",
            durationSeconds: 14400, // 4h
            mapX: 0.68,
            mapY: 0.76
        )
    ]

    public static func landmark(id: String) -> AntarcticaLandmark? {
        landmarks.first { $0.id == id }
    }
}

public enum AdventureEngine {
    public static func effectiveDuration(for landmark: AntarcticaLandmark, isPro: Bool) -> TimeInterval {
        isPro ? landmark.durationSeconds / 2.0 : landmark.durationSeconds
    }

    public static func start(
        destinationID: String,
        isPro: Bool,
        now: Date = Date(),
        seed: UInt64 = UInt64.random(in: 1...UInt64.max)
    ) -> PenguinAdventureState? {
        guard let landmark = AdventureCatalog.landmark(id: destinationID) else { return nil }
        let duration = effectiveDuration(for: landmark, isPro: isPro)
        return PenguinAdventureState(
            destinationID: landmark.id,
            startedAt: now,
            returnsAt: now.addingTimeInterval(duration),
            seed: seed,
            claimed: false
        )
    }

    public static func progress(adventure: PenguinAdventureState, now: Date = Date()) -> Double {
        let total = adventure.returnsAt.timeIntervalSince(adventure.startedAt)
        guard total > 0 else { return 1.0 }
        let elapsed = now.timeIntervalSince(adventure.startedAt)
        return min(1.0, max(0.0, elapsed / total))
    }

    public static func isReadyToClaim(adventure: PenguinAdventureState, now: Date = Date()) -> Bool {
        !adventure.claimed && now >= adventure.returnsAt
    }

    public static func remainingSeconds(adventure: PenguinAdventureState, now: Date = Date()) -> TimeInterval {
        max(0, adventure.returnsAt.timeIntervalSince(now))
    }

    /// Deterministic bonus fish estimate (10-20 Free / 20-30 Pro) matching claim settlement.
    public static func rewardFishRange(seed: UInt64, isPro: Bool) -> Int {
        let base = Int(seed % 11) + 10 // 10...20
        return isPro ? min(30, base + 10) : base
    }

    public static func postcardsCount(isPro: Bool) -> Int {
        isPro ? 2 : 1
    }

    public static func visitCount(for landmarkID: String, postcards: [String]) -> Int {
        postcards.filter { $0 == landmarkID || $0.hasPrefix("\(landmarkID):") }.count
    }

    public static func collectedLandmarkCount(postcards: [String]) -> Int {
        AdventureCatalog.landmarks.filter { visitCount(for: $0.id, postcards: postcards) > 0 }.count
    }
}

// MARK: - B9: Seasonal Events

public struct SeasonalEventTier: Codable, Equatable, Identifiable, Sendable {
    public var tier: Int
    public var pointsRequired: Int
    public var freeRewardFish: Int
    public var freeRewardItemID: String?
    public var proRewardFish: Int
    public var proRewardItemID: String?

    public var id: Int { tier }

    enum CodingKeys: String, CodingKey {
        case tier
        case pointsRequired = "points_required"
        case freeRewardFish = "free_reward_fish"
        case freeRewardItemID = "free_reward_item_id"
        case proRewardFish = "pro_reward_fish"
        case proRewardItemID = "pro_reward_item_id"
    }

    public init(
        tier: Int,
        pointsRequired: Int,
        freeRewardFish: Int = 0,
        freeRewardItemID: String? = nil,
        proRewardFish: Int = 0,
        proRewardItemID: String? = nil
    ) {
        self.tier = tier
        self.pointsRequired = pointsRequired
        self.freeRewardFish = freeRewardFish
        self.freeRewardItemID = freeRewardItemID
        self.proRewardFish = proRewardFish
        self.proRewardItemID = proRewardItemID
    }
}

public struct SeasonalEvent: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var slug: String
    public var titleI18n: [String: String]
    public var descriptionI18n: [String: String]
    public var availableFrom: Date
    public var availableUntil: Date
    public var tiers: [SeasonalEventTier]
    public var badgeAssetKey: String

    enum CodingKeys: String, CodingKey {
        case id, slug, tiers
        case titleI18n = "title_i18n"
        case descriptionI18n = "description_i18n"
        case availableFrom = "available_from"
        case availableUntil = "available_until"
        case badgeAssetKey = "badge_asset_key"
    }

    public init(
        id: String,
        slug: String,
        titleI18n: [String: String],
        descriptionI18n: [String: String],
        availableFrom: Date,
        availableUntil: Date,
        tiers: [SeasonalEventTier],
        badgeAssetKey: String = "stk_ui_event_lantern"
    ) {
        self.id = id
        self.slug = slug
        self.titleI18n = titleI18n
        self.descriptionI18n = descriptionI18n
        self.availableFrom = availableFrom
        self.availableUntil = availableUntil
        self.tiers = tiers.sorted { $0.tier < $1.tier }
        self.badgeAssetKey = badgeAssetKey
    }

    public func title(language: String) -> String {
        Self.localizedValue(in: titleI18n, language: language) ?? slug
    }

    public func detail(language: String) -> String {
        Self.localizedValue(in: descriptionI18n, language: language) ?? ""
    }

    private static func localizedValue(in map: [String: String], language: String) -> String? {
        let trimmed = language.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let prefix = String(lower.prefix(2))
        for candidate in [trimmed, lower, prefix, "en", "zh"] where !candidate.isEmpty {
            if let value = map[candidate]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
        }
        return nil
    }

    public func isActive(at now: Date = Date()) -> Bool {
        now >= availableFrom && now <= availableUntil
    }

    public func daysRemaining(at now: Date = Date()) -> Int {
        guard now <= availableUntil else { return 0 }
        let seconds = availableUntil.timeIntervalSince(now)
        return max(1, Int(ceil(seconds / 86400.0)))
    }
}

public struct SeasonalEventProgress: Codable, Equatable, Sendable {
    public var eventID: String
    public var points: Int
    public var claimedFreeTiers: [Int]
    public var claimedProTiers: [Int]

    public init(
        eventID: String,
        points: Int = 0,
        claimedFreeTiers: [Int] = [],
        claimedProTiers: [Int] = []
    ) {
        self.eventID = eventID
        self.points = max(0, points)
        self.claimedFreeTiers = claimedFreeTiers
        self.claimedProTiers = claimedProTiers
    }
}

public enum SeasonalEventEngine {
    public static let eventDurationDays = 14
    public static let pointsPerJournalEntry = 20

    public static func defaultActiveEvent(anchorDate: Date = Date(), calendar: Calendar = .current) -> SeasonalEvent {
        var anchoredCalendar = Calendar(identifier: .gregorian)
        anchoredCalendar.timeZone = calendar.timeZone
        let ym = anchoredCalendar.dateComponents([.year, .month], from: anchorDate)
        let start = anchoredCalendar.date(
            from: DateComponents(year: ym.year, month: ym.month, day: 1, hour: 0, minute: 0, second: 0)
        ) ?? anchoredCalendar.startOfDay(for: anchorDate)
        let end = anchoredCalendar.date(byAdding: .month, value: 1, to: start)
            ?? start.addingTimeInterval(TimeInterval(30 * 86400))
        return SeasonalEvent(
            id: "evt_aurora_lantern_s1",
            slug: "aurora-lantern",
            titleI18n: [
                "en": "Aurora Lantern Festival",
                "ja": "オーロラランタン祭",
                "ko": "오로라 등불 축제",
                "de": "Polarlicht-Laternenfest",
                "fr": "Festival des Lanternes Aurores",
                "es": "Festival de Linternas Aurora",
                "zh": "极光灯笼节"
            ],
            descriptionI18n: [
                "en": "Journal daily during the 14-day festival to earn lantern points and cozy cottage rewards.",
                "ja": "14日間のフェスティバル中に日記を書いて報酬を集めよう。",
                "ko": "14일간의 축제 동안 매일 일기를 쓰고 보상을 모아보세요.",
                "de": "Schreibe 14 Tage lang Tagebuch, um Laternenpunkte und Deko zu sammeln.",
                "fr": "Écrivez chaque jour pendant 14 jours pour débloquer des récompenses d'aurore.",
                "es": "Escribe cada día durante 14 días para desbloquear recompensas de aurora.",
                "zh": "在 14 天极光节期间写手账攒积分，解锁免费与 Pro 专属小屋奖励。"
            ],
            availableFrom: start,
            availableUntil: end,
            tiers: [
                SeasonalEventTier(tier: 1, pointsRequired: 20, freeRewardFish: 15, proRewardFish: 25),
                SeasonalEventTier(tier: 2, pointsRequired: 50, freeRewardFish: 20, freeRewardItemID: "decor_lamp_warm", proRewardFish: 30),
                SeasonalEventTier(tier: 3, pointsRequired: 90, freeRewardFish: 25, proRewardFish: 35, proRewardItemID: "decor_window_arch"),
                SeasonalEventTier(tier: 4, pointsRequired: 140, freeRewardFish: 30, freeRewardItemID: "decor_plant_fern", proRewardFish: 45),
                SeasonalEventTier(tier: 5, pointsRequired: 200, freeRewardFish: 40, proRewardFish: 60, proRewardItemID: "decor_wallpaper_aurora"),
                SeasonalEventTier(tier: 6, pointsRequired: 280, freeRewardFish: 50, proRewardFish: 80)
            ]
        )
    }

    public static func unlockedTiers(event: SeasonalEvent, points: Int) -> [SeasonalEventTier] {
        event.tiers.filter { points >= $0.pointsRequired }
    }

    public static func canClaimFree(tier: SeasonalEventTier, progress: SeasonalEventProgress) -> Bool {
        progress.points >= tier.pointsRequired && !progress.claimedFreeTiers.contains(tier.tier)
    }

    public static func canClaimPro(tier: SeasonalEventTier, progress: SeasonalEventProgress, isPro: Bool) -> Bool {
        isPro && progress.points >= tier.pointsRequired && !progress.claimedProTiers.contains(tier.tier)
    }
}
