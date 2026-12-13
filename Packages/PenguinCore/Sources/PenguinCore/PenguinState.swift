import Foundation

public enum PenguinOutfitSlot: String, Codable, CaseIterable, Sendable {
    case head
    case neck
    case body
    case hand
    case aura
}

public struct PenguinRoomLayout: Codable, Equatable, Sendable {
    public var wallpaper: String
    public var floor: String
    public var window: String
    public var slots: [String: String]

    public init(
        wallpaper: String = "",
        floor: String = "",
        window: String = "",
        slots: [String: String] = [:]
    ) {
        self.wallpaper = wallpaper
        self.floor = floor
        self.window = window
        self.slots = slots
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wallpaper = try c.decodeIfPresent(String.self, forKey: .wallpaper) ?? ""
        floor = try c.decodeIfPresent(String.self, forKey: .floor) ?? ""
        window = try c.decodeIfPresent(String.self, forKey: .window) ?? ""
        slots = try c.decodeIfPresent([String: String].self, forKey: .slots) ?? [:]
    }
}

public struct PenguinAdventureState: Codable, Equatable, Sendable {
    public var destinationID: String
    public var startedAt: Date
    public var returnsAt: Date
    public var seed: UInt64
    public var claimed: Bool

    public init(
        destinationID: String,
        startedAt: Date,
        returnsAt: Date,
        seed: UInt64,
        claimed: Bool = false
    ) {
        self.destinationID = destinationID
        self.startedAt = startedAt
        self.returnsAt = returnsAt
        self.seed = seed
        self.claimed = claimed
    }
}

public struct PenguinState: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var name: String
    public var adoptedAt: Date?
    public var outfit: [String: String]
    public var affectionXP: Int
    public var hunger: Int
    public var hungerUpdatedAt: Date
    public var mood: String
    public var petCountToday: Int
    public var lastPetDay: String
    public var fedLog: [String]
    public var legacyMeals: Int
    public var room: PenguinRoomLayout
    public var adventure: PenguinAdventureState?
    public var postcards: [String]
    public var lastOpenedAt: Date?
    public var quietMode: Bool

    public init(
        version: Int = PenguinState.currentVersion,
        name: String = "",
        adoptedAt: Date? = nil,
        outfit: [String: String] = [:],
        affectionXP: Int = 0,
        hunger: Int = 70,
        hungerUpdatedAt: Date = Date(timeIntervalSince1970: 0),
        mood: String = "calm",
        petCountToday: Int = 0,
        lastPetDay: String = "",
        fedLog: [String] = [],
        legacyMeals: Int = 0,
        room: PenguinRoomLayout = PenguinRoomLayout(),
        adventure: PenguinAdventureState? = nil,
        postcards: [String] = [],
        lastOpenedAt: Date? = nil,
        quietMode: Bool = false
    ) {
        self.version = version
        self.name = name
        self.adoptedAt = adoptedAt
        self.outfit = outfit
        self.affectionXP = max(0, affectionXP)
        self.hunger = min(100, max(0, hunger))
        self.hungerUpdatedAt = hungerUpdatedAt
        self.mood = mood
        self.petCountToday = max(0, petCountToday)
        self.lastPetDay = lastPetDay
        self.fedLog = fedLog
        self.legacyMeals = max(0, legacyMeals)
        self.room = room
        self.adventure = adventure
        self.postcards = postcards
        self.lastOpenedAt = lastOpenedAt
        self.quietMode = quietMode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        adoptedAt = try c.decodeIfPresent(Date.self, forKey: .adoptedAt)
        outfit = try c.decodeIfPresent([String: String].self, forKey: .outfit) ?? [:]
        affectionXP = max(0, try c.decodeIfPresent(Int.self, forKey: .affectionXP) ?? 0)
        hunger = min(100, max(0, try c.decodeIfPresent(Int.self, forKey: .hunger) ?? 70))
        hungerUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .hungerUpdatedAt) ?? Date(timeIntervalSince1970: 0)
        mood = try c.decodeIfPresent(String.self, forKey: .mood) ?? "calm"
        petCountToday = max(0, try c.decodeIfPresent(Int.self, forKey: .petCountToday) ?? 0)
        lastPetDay = try c.decodeIfPresent(String.self, forKey: .lastPetDay) ?? ""
        fedLog = try c.decodeIfPresent([String].self, forKey: .fedLog) ?? []
        legacyMeals = max(0, try c.decodeIfPresent(Int.self, forKey: .legacyMeals) ?? 0)
        room = try c.decodeIfPresent(PenguinRoomLayout.self, forKey: .room) ?? PenguinRoomLayout()
        adventure = try c.decodeIfPresent(PenguinAdventureState.self, forKey: .adventure)
        postcards = try c.decodeIfPresent([String].self, forKey: .postcards) ?? []
        lastOpenedAt = try c.decodeIfPresent(Date.self, forKey: .lastOpenedAt)
        quietMode = try c.decodeIfPresent(Bool.self, forKey: .quietMode) ?? false
    }

    public static let defaultJSON = "{}"

    public static func decodeJSON(_ json: String) -> PenguinState {
        guard let data = json.data(using: .utf8) else { return PenguinState() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { dec in
            let container = try dec.singleValueContainer()
            let raw = try container.decode(String.self)
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: raw) {
                return date
            }
            let standard = ISO8601DateFormatter()
            standard.formatOptions = [.withInternetDateTime]
            if let date = standard.date(from: raw) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO-8601 date: \(raw)"
            )
        }
        return (try? decoder.decode(PenguinState.self, from: data)) ?? PenguinState()
    }

    public func encodeJSON() -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self),
              let string = String(data: data, encoding: .utf8) else {
            return Self.defaultJSON
        }
        return string
    }
}
