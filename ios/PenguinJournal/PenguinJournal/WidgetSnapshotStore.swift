import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

struct WidgetDayMood: Codable, Equatable, Sendable, Identifiable {
    var id: String { dayKey }
    var dayKey: String
    var weekdayLabel: String
    var moodEmoji: String
    var hasEntry: Bool
}

struct WidgetSnapshot: Codable, Equatable, Sendable {
    var version: Int
    var updatedAt: Date
    var penguinName: String
    var penguinMood: String
    var penguinLevel: Int
    var hunger: Int
    var fishBalance: Int
    var wroteToday: Bool
    var streakDays: Int
    var petCountToday: Int
    var lastPetDay: String
    var weekMoods: [WidgetDayMood]
    var memoryLine: String
    var quietMode: Bool
    var languageCode: String = "en"

    enum CodingKeys: String, CodingKey {
        case version
        case updatedAt
        case penguinName
        case penguinMood
        case penguinLevel
        case hunger
        case fishBalance
        case wroteToday
        case streakDays
        case petCountToday
        case lastPetDay
        case weekMoods
        case memoryLine
        case quietMode
        case languageCode
    }

    init(
        version: Int,
        updatedAt: Date,
        penguinName: String,
        penguinMood: String,
        penguinLevel: Int,
        hunger: Int,
        fishBalance: Int,
        wroteToday: Bool,
        streakDays: Int,
        petCountToday: Int,
        lastPetDay: String,
        weekMoods: [WidgetDayMood],
        memoryLine: String,
        quietMode: Bool,
        languageCode: String = "en"
    ) {
        self.version = version
        self.updatedAt = updatedAt
        self.penguinName = penguinName
        self.penguinMood = penguinMood
        self.penguinLevel = penguinLevel
        self.hunger = hunger
        self.fishBalance = fishBalance
        self.wroteToday = wroteToday
        self.streakDays = streakDays
        self.petCountToday = petCountToday
        self.lastPetDay = lastPetDay
        self.weekMoods = weekMoods
        self.memoryLine = memoryLine
        self.quietMode = quietMode
        self.languageCode = languageCode
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        penguinName = try container.decodeIfPresent(String.self, forKey: .penguinName) ?? "Pip"
        penguinMood = try container.decodeIfPresent(String.self, forKey: .penguinMood) ?? "cozy"
        penguinLevel = try container.decodeIfPresent(Int.self, forKey: .penguinLevel) ?? 1
        hunger = try container.decodeIfPresent(Int.self, forKey: .hunger) ?? 80
        fishBalance = try container.decodeIfPresent(Int.self, forKey: .fishBalance) ?? 0
        wroteToday = try container.decodeIfPresent(Bool.self, forKey: .wroteToday) ?? false
        streakDays = try container.decodeIfPresent(Int.self, forKey: .streakDays) ?? 0
        petCountToday = try container.decodeIfPresent(Int.self, forKey: .petCountToday) ?? 0
        lastPetDay = try container.decodeIfPresent(String.self, forKey: .lastPetDay) ?? WidgetSnapshotStore.dayKey(for: Date())
        weekMoods = try container.decodeIfPresent([WidgetDayMood].self, forKey: .weekMoods) ?? []
        memoryLine = try container.decodeIfPresent(String.self, forKey: .memoryLine) ?? ""
        quietMode = try container.decodeIfPresent(Bool.self, forKey: .quietMode) ?? false
        languageCode = try container.decodeIfPresent(String.self, forKey: .languageCode) ?? "en"
    }

    static var empty: WidgetSnapshot {
        let today = WidgetSnapshotStore.dayKey(for: Date())
        let sys = Locale.current.language.languageCode?.identifier.lowercased() ?? "en"
        let code = sys.hasPrefix("zh") ? "zh" : String(sys.prefix(2))
        return WidgetSnapshot(
            version: 2,
            updatedAt: Date(),
            penguinName: "Pip",
            penguinMood: "calm",
            penguinLevel: 1,
            hunger: 85,
            fishBalance: 0,
            wroteToday: false,
            streakDays: 0,
            petCountToday: 0,
            lastPetDay: today,
            weekMoods: [],
            memoryLine: "",
            quietMode: false,
            languageCode: code
        )
    }

    static var placeholder: WidgetSnapshot {
        let today = WidgetSnapshotStore.dayKey(for: Date())
        let labels = ["M", "T", "W", "T", "F", "S", "S"]
        let sampleTokens = ["happy", "cozy", "calm", "coffee", "star", "none", "none"]
        let moods = labels.enumerated().map { idx, label in
            WidgetDayMood(
                dayKey: "sample-\(idx)",
                weekdayLabel: label,
                moodEmoji: sampleTokens[idx],
                hasEntry: idx < 5
            )
        }
        return WidgetSnapshot(
            version: 2,
            updatedAt: Date(),
            penguinName: "Pip",
            penguinMood: "cozy",
            penguinLevel: 3,
            hunger: 80,
            fishBalance: 120,
            wroteToday: false,
            streakDays: 4,
            petCountToday: 1,
            lastPetDay: today,
            weekMoods: moods,
            memoryLine: "A quiet page waiting for today's small moment.",
            quietMode: false,
            languageCode: "en"
        )
    }
}

/// Persists a read-only widget snapshot across the main app and `PeelPageWidgets`.
///
/// Primary storage uses App Group `group.com.peelpage.penguinjournal` (both container JSON
/// file and suite `UserDefaults`). In unsigned simulator builds (`CODE_SIGN_ALLOWED=NO`),
/// `containerURL(forSecurityApplicationGroupIdentifier:)` or suite `UserDefaults` may be
/// unavailable; in that case `WidgetSnapshotStore` cleanly falls back to `UserDefaults.standard`
/// and `WidgetSnapshot.placeholder` without crashing or logging errors.
enum WidgetSnapshotStore {
    static let appGroupID = "group.com.peelpage.penguinjournal"
    static let snapshotFilename = "widget_snapshot.json"
    static let defaultsKey = "peel.widget.snapshot.v1"
    static let pendingPetsKey = "peel.widget.pendingPets.v1"

    static var isAppGroupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) != nil
    }

    static func moodToken(for stickerID: String) -> String {
        let lower = stickerID.lowercased()
        if lower.contains("happy") || lower.contains("joy") || lower.contains("wave") { return "happy" }
        if lower.contains("cozy") || lower.contains("scarf") || lower.contains("warm") { return "cozy" }
        if lower.contains("coffee") || lower.contains("cocoa") || lower.contains("tea") { return "coffee" }
        if lower.contains("rain") || lower.contains("cloud") || lower.contains("blue") { return "rainy" }
        if lower.contains("star") || lower.contains("spark") || lower.contains("excited") { return "star" }
        if lower.contains("cheer") || lower.contains("energ") { return "cheer" }
        if lower.contains("sleep") || lower.contains("tired") || lower.contains("night") { return "sleepy" }
        if lower.contains("shy") || lower.contains("blush") { return "shy" }
        if lower.contains("fish") || lower.contains("snack") || lower.contains("satisf") { return "fish" }
        if lower.contains("writ") || lower.contains("note") || lower.contains("read") { return "writing" }
        if lower.contains("calm") || lower.contains("peace") { return "calm" }
        return "calm"
    }

    static func load() -> WidgetSnapshot {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let fileURL = appGroupFileURL(),
           let data = try? Data(contentsOf: fileURL),
           let decoded = try? decoder.decode(WidgetSnapshot.self, from: data) {
            return decoded
        }

        if let suite = UserDefaults(suiteName: appGroupID),
           let data = suite.data(forKey: defaultsKey),
           let decoded = try? decoder.decode(WidgetSnapshot.self, from: data) {
            return decoded
        }

        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? decoder.decode(WidgetSnapshot.self, from: data) {
            return decoded
        }

        return .empty
    }

    static func save(_ snapshot: WidgetSnapshot) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }

        if let fileURL = appGroupFileURL() {
            try? data.write(to: fileURL, options: [.atomic])
        }
        if let suite = UserDefaults(suiteName: appGroupID) {
            suite.set(data, forKey: defaultsKey)
        }
        UserDefaults.standard.set(data, forKey: defaultsKey)

        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    @discardableResult
    static func recordWidgetPet(now: Date = Date()) -> WidgetSnapshot {
        var snapshot = load()
        let today = dayKey(for: now)
        if snapshot.lastPetDay != today {
            snapshot.petCountToday = 0
            snapshot.lastPetDay = today
        }
        snapshot.petCountToday += 1
        snapshot.updatedAt = now
        snapshot.penguinMood = "happy"

        if let suite = UserDefaults(suiteName: appGroupID) {
            suite.set(suite.integer(forKey: pendingPetsKey) + 1, forKey: pendingPetsKey)
        } else {
            UserDefaults.standard.set(UserDefaults.standard.integer(forKey: pendingPetsKey) + 1, forKey: pendingPetsKey)
        }

        save(snapshot)
        return snapshot
    }

    static func consumePendingWidgetPets() -> Int {
        if let suite = UserDefaults(suiteName: appGroupID) {
            let count = suite.integer(forKey: pendingPetsKey)
            if count > 0 {
                suite.set(0, forKey: pendingPetsKey)
                return count
            }
        }
        let fallbackCount = UserDefaults.standard.integer(forKey: pendingPetsKey)
        if fallbackCount > 0 {
            UserDefaults.standard.set(0, forKey: pendingPetsKey)
        }
        return fallbackCount
    }

    static func dayKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func appGroupFileURL() -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appendingPathComponent(snapshotFilename)
    }
}
