import Foundation

// MARK: - B4: Daily Quests & Achievements

public enum DailyQuestKind: String, Codable, CaseIterable, Sendable {
    case writeJournal = "write_journal"
    case placeSticker = "place_sticker"
    case carePenguin = "care_penguin"
    case moodCheckIn = "mood_checkin"
    case extraJournal = "extra_journal"

    public static func resolve(_ raw: String) -> DailyQuestKind {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "journal_save", "write_journal": return .writeJournal
        case "sticker_place", "place_sticker": return .placeSticker
        case "penguin_care", "care_penguin": return .carePenguin
        case "mood_checkin": return .moodCheckIn
        case "extra_journal": return .extraJournal
        default: return .writeJournal
        }
    }
}

public enum AchievementMetric: String, Codable, CaseIterable, Sendable {
    case totalEntries = "total_entries"
    case uniqueMoods = "unique_moods"
    case streakDays = "streak_days"
    case midnightEntry = "midnight_entry"
    case ownedCollection = "owned_collection"

    public static func inferred(for achievementID: String) -> AchievementMetric {
        let lower = achievementID.lowercased()
        if lower.contains("mood") { return .uniqueMoods }
        if lower.contains("streak") { return .streakDays }
        if lower.contains("night") || lower.contains("midnight") { return .midnightEntry }
        if lower.contains("collect") { return .ownedCollection }
        return .totalEntries
    }
}

public struct DailyQuestDefinition: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: DailyQuestKind
    public var titleKey: String
    public var titleI18n: [String: String]
    public var descriptionI18n: [String: String]
    public var rewardFish: Int
    public var targetCount: Int
    public var isActive: Bool

    public var triggerType: String { kind.rawValue }

    public init(
        id: String,
        kind: DailyQuestKind,
        titleKey: String,
        rewardFish: Int,
        targetCount: Int = 1,
        titleI18n: [String: String] = [:],
        descriptionI18n: [String: String] = [:],
        isActive: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.titleKey = titleKey
        self.titleI18n = titleI18n
        self.descriptionI18n = descriptionI18n
        self.rewardFish = max(0, rewardFish)
        self.targetCount = max(1, targetCount)
        self.isActive = isActive
    }
}

public struct AchievementDefinition: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var metric: AchievementMetric
    public var assetKey: String
    public var titleKey: String
    public var detailKey: String
    public var titleI18n: [String: String]
    public var descriptionI18n: [String: String]
    public var targetCount: Int
    public var rewardFish: Int
    public var isActive: Bool

    public var badgeAssetKey: String { assetKey }
    public var threshold: Int { targetCount }

    public init(
        id: String,
        assetKey: String,
        titleKey: String,
        detailKey: String,
        targetCount: Int,
        rewardFish: Int,
        metric: AchievementMetric? = nil,
        titleI18n: [String: String] = [:],
        descriptionI18n: [String: String] = [:],
        isActive: Bool = true
    ) {
        self.id = id
        self.metric = metric ?? AchievementMetric.inferred(for: id)
        self.assetKey = assetKey
        self.titleKey = titleKey
        self.detailKey = detailKey
        self.titleI18n = titleI18n
        self.descriptionI18n = descriptionI18n
        self.targetCount = max(1, targetCount)
        self.rewardFish = max(0, rewardFish)
        self.isActive = isActive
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
        DailyQuestDefinition(
            id: "write_journal",
            kind: .writeJournal,
            titleKey: "progress.quest.write_journal",
            rewardFish: 15,
            targetCount: 1,
            titleI18n: [
                "en": "Write a journal entry today",
                "ja": "きょう1ページ書く",
                "ko": "오늘 일기 1편 쓰기",
                "de": "Heute einen Eintrag schreiben",
                "fr": "Écrire une page aujourd'hui",
                "es": "Escribir una entrada hoy",
                "zh": "今天写 1 篇日记"
            ],
            descriptionI18n: [
                "en": "Save any journal entry or quick mood check-in today.",
                "ja": "きょうの日記または10秒気分チェックを保存しよう。",
                "ko": "오늘 일기나 빠른 기분 기록을 저장하세요.",
                "de": "Speichere heute einen Eintrag oder Stimmungs-Check-in.",
                "fr": "Enregistre une page ou une humeur rapide aujourd'hui.",
                "es": "Guarda una entrada o estado rápido hoy.",
                "zh": "今天保存任意一篇手账或 10 秒快速打卡。"
            ]
        ),
        DailyQuestDefinition(
            id: "place_sticker",
            kind: .placeSticker,
            titleKey: "progress.quest.place_sticker",
            rewardFish: 10,
            targetCount: 1,
            titleI18n: [
                "en": "Decorate a page with a sticker",
                "ja": "ページにステッカーを貼る",
                "ko": "페이지에 스티커 붙이기",
                "de": "Seite mit Sticker verzieren",
                "fr": "Ajouter un sticker sur une page",
                "es": "Decorar con una pegatina",
                "zh": "在手账页贴 1 张贴纸"
            ],
            descriptionI18n: [
                "en": "Peel and place at least one sticker on today's page.",
                "ja": "きょうのページにステッカーを1枚以上貼ろう。",
                "ko": "오늘 페이지에 스티커를 1장 이상 붙여보세요.",
                "de": "Klebe mindestens einen Sticker auf die heutige Seite.",
                "fr": "Ajoute au moins un sticker sur la page du jour.",
                "es": "Coloca al menos una pegatina en la página de hoy.",
                "zh": "在今天的手账页上贴至少 1 张贴纸。"
            ]
        ),
        DailyQuestDefinition(
            id: "care_penguin",
            kind: .carePenguin,
            titleKey: "progress.quest.care_penguin",
            rewardFish: 10,
            targetCount: 1,
            titleI18n: [
                "en": "Feed or pet your penguin",
                "ja": "ペンギンにごはん・なでなで",
                "ko": "펭귄 돌봐주기",
                "de": "Pinguin füttern oder streicheln",
                "fr": "Nourrir ou caresser le pingouin",
                "es": "Alimentar o acariciar al pingüino",
                "zh": "喂食或摸摸小企鹅"
            ],
            descriptionI18n: [
                "en": "Visit the cottage to pet or feed your penguin today.",
                "ja": "小屋でペンギンをなでるかおやつをあげよう。",
                "ko": "오두막에서 펭귄을 쓰다듬거나 간식을 주세요.",
                "de": "Streichle oder füttere deinen Pinguin heute im Iglu.",
                "fr": "Caresse ou nourris ton pingouin au chalet aujourd'hui.",
                "es": "Acaricia o alimenta a tu pingüino hoy en la cabaña.",
                "zh": "今天去小屋摸摸或投喂一次小企鹅。"
            ]
        ),
        DailyQuestDefinition(
            id: "mood_checkin",
            kind: .moodCheckIn,
            titleKey: "progress.quest.mood_checkin",
            rewardFish: 10,
            targetCount: 1,
            titleI18n: [
                "en": "Log today's mood",
                "ja": "きょうの気分を記録する",
                "ko": "오늘의 기분 기록하기",
                "de": "Heutige Stimmung festhalten",
                "fr": "Noter ton humeur du jour",
                "es": "Registrar tu estado de ánimo",
                "zh": "记录今天的心情"
            ],
            descriptionI18n: [
                "en": "Drop a mood sticker into your jar for today.",
                "ja": "きょうの気分ステッカーを瓶に入れよう。",
                "ko": "오늘의 기분 스티커를 유리병에 담아보세요.",
                "de": "Lege heute einen Stimmungssticker ins Glas.",
                "fr": "Glisse une humeur du jour dans ton bocal.",
                "es": "Guarda tu estado de ánimo de hoy en el frasco.",
                "zh": "记录今天的心情贴纸并投进心情罐。"
            ]
        ),
        DailyQuestDefinition(
            id: "extra_journal",
            kind: .extraJournal,
            titleKey: "progress.quest.extra_journal",
            rewardFish: 10,
            targetCount: 2,
            titleI18n: [
                "en": "Write a second note today",
                "ja": "きょう2つ目のメモを書く",
                "ko": "오늘 두 번째 기록 남기기",
                "de": "Zweite Notiz heute schreiben",
                "fr": "Écrire une deuxième note",
                "es": "Escribir una segunda nota",
                "zh": "今天再写 1 篇记录"
            ],
            descriptionI18n: [
                "en": "Save 2 journal entries on the same day.",
                "ja": "同じ日に2つの日記を保存しよう。",
                "ko": "오늘 하루 동안 기록 2개를 저장하세요.",
                "de": "Speichere heute 2 Einträge.",
                "fr": "Enregistre 2 notes aujourd'hui.",
                "es": "Guarda 2 entradas hoy.",
                "zh": "同一天内保存 2 篇手账记录。"
            ]
        ),
    ]

    /// Returns up to 3 deterministic daily quests for `dateKey` (`YYYY-MM-DD`), 10-15 fish each (<= 45/day).
    public static func dailyQuests(for dateKey: String, pool: [DailyQuestDefinition] = allDailyPool) -> [DailyQuestDefinition] {
        let activePool = pool.filter(\.isActive)
        guard !activePool.isEmpty else { return [] }
        if activePool.count <= 3 {
            return activePool
        }
        let primaryIndex = activePool.firstIndex(where: { $0.kind == .writeJournal }) ?? 0
        let primary = activePool[primaryIndex]
        var rotating = activePool
        rotating.remove(at: primaryIndex)
        let dayHash = dateKey.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        let idxA = abs(dayHash) % rotating.count
        let idxB = (idxA + 1) % rotating.count
        return [primary, rotating[idxA], rotating[idxB]]
    }

    public static let achievements: [AchievementDefinition] = [
        AchievementDefinition(
            id: "first_page",
            assetKey: "stk_ach_first_page",
            titleKey: "progress.ach.first_page.title",
            detailKey: "progress.ach.first_page.detail",
            targetCount: 1,
            rewardFish: 20,
            metric: .totalEntries,
            titleI18n: [
                "en": "First Page",
                "ja": "はじめの一歩",
                "ko": "첫 페이지",
                "de": "Erste Seite",
                "fr": "Première page",
                "es": "Primera página",
                "zh": "第一页"
            ],
            descriptionI18n: [
                "en": "Write your very first journal entry.",
                "ja": "はじめての日記を書こう。",
                "ko": "첫 번째 일기를 작성하세요.",
                "de": "Schreibe deinen ersten Eintrag.",
                "fr": "Écris ta toute première page.",
                "es": "Escribe tu primera entrada.",
                "zh": "写下你的第一篇手账。"
            ]
        ),
        AchievementDefinition(
            id: "ten_pages",
            assetKey: "stk_ach_ten_pages",
            titleKey: "progress.ach.ten_pages.title",
            detailKey: "progress.ach.ten_pages.detail",
            targetCount: 10,
            rewardFish: 50,
            metric: .totalEntries,
            titleI18n: [
                "en": "Cozy Habit",
                "ja": "10ページの思い出",
                "ko": "10편의 기록",
                "de": "10 Seiten",
                "fr": "10 pages",
                "es": "10 páginas",
                "zh": "十页日记"
            ],
            descriptionI18n: [
                "en": "Save 10 journal entries.",
                "ja": "日記を10件保存しよう。",
                "ko": "일기 10편을 저장하세요.",
                "de": "Speichere 10 Einträge.",
                "fr": "Enregistre 10 pages.",
                "es": "Guarda 10 entradas.",
                "zh": "累计保存 10 篇手账。"
            ]
        ),
        AchievementDefinition(
            id: "fifty_pages",
            assetKey: "stk_ach_fifty_pages",
            titleKey: "progress.ach.fifty_pages.title",
            detailKey: "progress.ach.fifty_pages.detail",
            targetCount: 50,
            rewardFish: 150,
            metric: .totalEntries,
            titleI18n: [
                "en": "Paper Keeper",
                "ja": "50ページの物語",
                "ko": "50편의 이야기",
                "de": "50 Seiten",
                "fr": "50 pages",
                "es": "50 páginas",
                "zh": "五十页故事"
            ],
            descriptionI18n: [
                "en": "Save 50 journal entries.",
                "ja": "日記を50件保存しよう。",
                "ko": "일기 50편을 저장하세요.",
                "de": "Speichere 50 Einträge.",
                "fr": "Enregistre 50 pages.",
                "es": "Guarda 50 entradas.",
                "zh": "累计保存 50 篇手账。"
            ]
        ),
        AchievementDefinition(
            id: "hundred_pages",
            assetKey: "stk_ach_hundred_pages",
            titleKey: "progress.ach.hundred_pages.title",
            detailKey: "progress.ach.hundred_pages.detail",
            targetCount: 100,
            rewardFish: 300,
            metric: .totalEntries,
            titleI18n: [
                "en": "Penguin Chronicler",
                "ja": "100ページの旅",
                "ko": "100편의 여정",
                "de": "100 Seiten",
                "fr": "100 pages",
                "es": "100 páginas",
                "zh": "百页手账家"
            ],
            descriptionI18n: [
                "en": "Save 100 journal entries.",
                "ja": "日記を100件保存しよう。",
                "ko": "일기 100편을 저장하세요.",
                "de": "Speichere 100 Einträge.",
                "fr": "Enregistre 100 pages.",
                "es": "Guarda 100 entradas.",
                "zh": "累计保存 100 篇手账。"
            ]
        ),
        AchievementDefinition(
            id: "five_moods",
            assetKey: "stk_ach_five_moods",
            titleKey: "progress.ach.five_moods.title",
            detailKey: "progress.ach.five_moods.detail",
            targetCount: 5,
            rewardFish: 30,
            metric: .uniqueMoods,
            titleI18n: [
                "en": "Mood Collector",
                "ja": "5つの気分",
                "ko": "5가지 기분",
                "de": "5 Stimmungen",
                "fr": "5 humeurs",
                "es": "5 emociones",
                "zh": "五彩心情"
            ],
            descriptionI18n: [
                "en": "Use 5 different mood stickers.",
                "ja": "5種類の気分ステッカーを使おう。",
                "ko": "5가지 다른 기분 스티커를 사용하세요.",
                "de": "Nutze 5 verschiedene Stimmungen.",
                "fr": "Utilise 5 humeurs différentes.",
                "es": "Usa 5 estados distintos.",
                "zh": "收集并使用 5 种不同心情贴纸。"
            ]
        ),
        AchievementDefinition(
            id: "streak_7",
            assetKey: "stk_ach_streak_7",
            titleKey: "progress.ach.streak_7.title",
            detailKey: "progress.ach.streak_7.detail",
            targetCount: 7,
            rewardFish: 50,
            metric: .streakDays,
            titleI18n: [
                "en": "7-Day Flame",
                "ja": "7日連続",
                "ko": "7일 연속",
                "de": "7-Tage-Serie",
                "fr": "Série de 7 jours",
                "es": "Racha de 7 días",
                "zh": "七日连胜"
            ],
            descriptionI18n: [
                "en": "Keep a 7-day writing streak.",
                "ja": "7日連続で日記を続けよう。",
                "ko": "7일 연속 일기를 이어가세요.",
                "de": "Halte eine 7-Tage-Serie.",
                "fr": "Tiens une série de 7 jours.",
                "es": "Mantén 7 días seguidos.",
                "zh": "达成连续 7 天写作连胜。"
            ]
        ),
        AchievementDefinition(
            id: "streak_30",
            assetKey: "stk_ach_streak_30",
            titleKey: "progress.ach.streak_30.title",
            detailKey: "progress.ach.streak_30.detail",
            targetCount: 30,
            rewardFish: 150,
            metric: .streakDays,
            titleI18n: [
                "en": "Winter Legend",
                "ja": "30日連続",
                "ko": "30일 연속",
                "de": "30-Tage-Serie",
                "fr": "Série de 30 jours",
                "es": "Racha de 30 días",
                "zh": "三十日传奇"
            ],
            descriptionI18n: [
                "en": "Keep a 30-day writing streak.",
                "ja": "30日連続で日記を続けよう。",
                "ko": "30일 연속 일기를 이어가세요.",
                "de": "Halte eine 30-Tage-Serie.",
                "fr": "Tiens une série de 30 jours.",
                "es": "Mantén 30 días seguidos.",
                "zh": "达成连续 30 天写作连胜。"
            ]
        ),
        AchievementDefinition(
            id: "night_owl",
            assetKey: "stk_ach_night_owl",
            titleKey: "progress.ach.night_owl.title",
            detailKey: "progress.ach.night_owl.detail",
            targetCount: 1,
            rewardFish: 25,
            metric: .midnightEntry,
            titleI18n: [
                "en": "Night Owl Penguin",
                "ja": "夜ふかしペンギン",
                "ko": "올빼미 펭귄",
                "de": "Nachteule",
                "fr": "Oiseau de nuit",
                "es": "Búho nocturno",
                "zh": "夜猫子企鹅"
            ],
            descriptionI18n: [
                "en": "Write a page after midnight.",
                "ja": "深夜0時〜5時に日記を書こう。",
                "ko": "자정 이후에 일기를 작성하세요.",
                "de": "Schreibe nach Mitternacht.",
                "fr": "Écris après minuit.",
                "es": "Escribe después de medianoche.",
                "zh": "在午夜 0 点至 5 点之间写一次手账。"
            ]
        ),
        AchievementDefinition(
            id: "collector",
            assetKey: "stk_ach_collector",
            titleKey: "progress.ach.collector.title",
            detailKey: "progress.ach.collector.detail",
            targetCount: 5,
            rewardFish: 40,
            metric: .ownedCollection,
            titleI18n: [
                "en": "Cottage Collector",
                "ja": "コレクター",
                "ko": "수집가",
                "de": "Sammler",
                "fr": "Collectionneur",
                "es": "Coleccionista",
                "zh": "小屋收藏家"
            ],
            descriptionI18n: [
                "en": "Own 5 packs or shop items.",
                "ja": "パックやアイテムを5つ集めよう。",
                "ko": "팩이나 아이템을 5개 모으세요.",
                "de": "Besitze 5 Pakete oder Items.",
                "fr": "Possède 5 packs ou objets.",
                "es": "Ten 5 paquetes u objetos.",
                "zh": "拥有 5 件商店物品或贴纸包。"
            ]
        ),
    ]

    public static func progressValue(for achievement: AchievementDefinition, input: AchievementProgressInput) -> Int {
        switch achievement.metric {
        case .totalEntries:
            return input.totalEntries
        case .uniqueMoods:
            return input.uniqueMoodCount
        case .streakDays:
            return input.currentStreak
        case .midnightEntry:
            return input.hasMidnightEntry ? 1 : 0
        case .ownedCollection:
            return input.ownedCollectionCount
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
    public var pityTriggered: Bool

    public init(entry: GachaPoolEntry, isDuplicate: Bool, refundFish: Int, pityTriggered: Bool = false) {
        self.entry = entry
        self.isDuplicate = isDuplicate
        self.refundFish = refundFish
        self.pityTriggered = pityTriggered
    }
}

public enum GachaEngine {
    public static let pullItemID = "gacha_antarctic_box"
    public static let pullPriceFish = 60
    public static let proPullPriceFish = 45
    public static let pityUnownedThreshold = 10

    public static func effectivePullPrice(isPro: Bool) -> Int {
        isPro ? proPullPriceFish : pullPriceFish
    }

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
        GachaPoolEntry(
            id: "gacha_igloo_teapot",
            assetKey: "stk_item_gacha_teapot",
            titleKey: "progress.gacha.item.igloo_teapot",
            rarity: .common,
            weight: 25,
            rewardShopItemID: "decor_shelf_books"
        ),
        GachaPoolEntry(
            id: "gacha_aurora_muffin",
            assetKey: "stk_item_gacha_muffin",
            titleKey: "progress.gacha.item.aurora_muffin",
            rarity: .common,
            weight: 25,
            rewardShopItemID: "food_berry_tart"
        ),
        GachaPoolEntry(
            id: "gacha_wooden_sled",
            assetKey: "stk_item_gacha_sled",
            titleKey: "progress.gacha.item.wooden_sled",
            rarity: .common,
            weight: 25,
            rewardShopItemID: "decor_rug_cream"
        ),
        GachaPoolEntry(
            id: "gacha_message_bottle",
            assetKey: "stk_item_gacha_bottle",
            titleKey: "progress.gacha.item.message_bottle",
            rarity: .rare,
            weight: 14,
            rewardShopItemID: "decor_keepsake_gramophone"
        ),
        GachaPoolEntry(
            id: "gacha_sailor_collar",
            assetKey: "stk_outfit_neck_sailor",
            titleKey: "progress.gacha.item.sailor_collar",
            rarity: .rare,
            weight: 14,
            rewardShopItemID: "outfit_neck_bowtie"
        ),
        GachaPoolEntry(
            id: "gacha_music_carousel",
            assetKey: "stk_item_gacha_carousel",
            titleKey: "progress.gacha.item.music_carousel",
            rarity: .rare,
            weight: 14,
            rewardShopItemID: "decor_lamp_lantern"
        ),
        GachaPoolEntry(
            id: "gacha_celestial_orrery",
            assetKey: "stk_item_gacha_orrery",
            titleKey: "progress.gacha.item.celestial_orrery",
            rarity: .epic,
            weight: 5,
            rewardShopItemID: "decor_desk_walnut"
        ),
        GachaPoolEntry(
            id: "gacha_aurora_wings",
            assetKey: "stk_outfit_aura_aurora",
            titleKey: "progress.gacha.item.aurora_wings",
            rarity: .epic,
            weight: 5,
            rewardShopItemID: "outfit_aura_petals"
        ),
    ]

    public static func canonicalPrizeID(_ id: String) -> String {
        id == "gacha_aurora_tea" ? "gacha_ice_tea" : id
    }

    public static func entry(for gachaID: String, pool: [GachaPoolEntry] = defaultPool) -> GachaPoolEntry? {
        let canonical = canonicalPrizeID(gachaID)
        return pool.first { $0.id == canonical }
    }

    public static func rewardShopItemID(for gachaID: String) -> String? {
        let canonical = canonicalPrizeID(gachaID)
        return defaultPool.first(where: { $0.id == canonical })?.rewardShopItemID
    }

    public static func draw(
        pool: [GachaPoolEntry] = defaultPool,
        ownedIDs: Set<String>,
        consecutiveDuplicates: Int = 0,
        seed: UInt64
    ) -> GachaDrawResult? {
        guard !pool.isEmpty else { return nil }
        let normalizedOwned = Set(ownedIDs.map(canonicalPrizeID))
        let unownedPool = pool.filter { !normalizedOwned.contains(canonicalPrizeID($0.id)) }
        let pityTriggered = consecutiveDuplicates >= (pityUnownedThreshold - 1) && !unownedPool.isEmpty
        let activePool = pityTriggered ? unownedPool : pool
        let totalWeight = activePool.reduce(0) { $0 + max(1, $1.weight) }
        guard totalWeight > 0 else { return nil }

        // SplitMix64 step for deterministic uniform distribution from seed.
        var z = seed &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        let roll = Int(z % UInt64(totalWeight))

        var cumulative = 0
        var chosen = activePool[0]
        for entry in activePool {
            cumulative += max(1, entry.weight)
            if roll < cumulative {
                chosen = entry
                break
            }
        }

        let isDuplicate = normalizedOwned.contains(canonicalPrizeID(chosen.id))
        let refund = isDuplicate ? chosen.rarity.duplicateRefundFish : 0
        return GachaDrawResult(
            entry: chosen,
            isDuplicate: isDuplicate,
            refundFish: refund,
            pityTriggered: pityTriggered
        )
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
