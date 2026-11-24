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

    static var placeholder: WidgetSnapshot {
        let today = WidgetSnapshotStore.dayKey(for: Date())
        let labels = ["M", "T", "W", "T", "F", "S", "S"]
        let moods = labels.enumerated().map { idx, label in
            WidgetDayMood(
                dayKey: "sample-\(idx)",
                weekdayLabel: label,
                moodEmoji: idx < 5 ? "🐧" : "·",
                hasEntry: idx < 5
            )
        }
        return WidgetSnapshot(
            version: 1,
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
            quietMode: false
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

        return .placeholder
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
