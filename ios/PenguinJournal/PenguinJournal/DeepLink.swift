import Foundation

enum DeepLink: Equatable {
    case tab(DockTab)
    case compose
    case openToday
    case paywall(winback: Bool)
    case ledger
    case shop
    case shopTab(String)
    case item(id: String)
    case sheet(name: String)

    private static let allowedSheets: Set<String> = [
        "settings", "checkin", "moodjar", "report", "quests",
        "feed", "wardrobe", "decor", "worldmap", "event", "door", "mailbox", "friends", "profile"
    ]

    private static func sanitizeToken(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 64,
              trimmed.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else {
            return nil
        }
        return trimmed
    }

    static func parse(_ url: URL) -> DeepLink? {
        guard url.scheme?.lowercased() == "peelpage" else { return nil }
        let host = (url.host ?? "").lowercased()
        let pathParts = url.pathComponents.filter { $0 != "/" }
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []

        switch host {
        case "journal", "home":
            return .tab(.journal)
        case "calendar":
            return .tab(.calendar)
        case "penguin", "cottage":
            return .tab(.penguin)
        case "shelf", "market":
            return .tab(.shelf)
        case "settings":
            return .sheet(name: "settings")
        case "checkin":
            return .sheet(name: "checkin")
        case "moodjar":
            return .sheet(name: "moodjar")
        case "report":
            return .sheet(name: "report")
        case "quests":
            return .sheet(name: "quests")
        case "compose", "new":
            return .compose
        case "today", "entry":
            return .openToday
        case "paywall", "pro":
            let winback = queryItems.first(where: { $0.name == "winback" })?.value == "1"
                || pathParts.first?.lowercased() == "winback"
            return .paywall(winback: winback)
        case "ledger", "fish":
            return .ledger
        case "shop":
            if let id = sanitizeToken(queryItems.first(where: { $0.name == "item" })?.value) {
                return .item(id: id)
            }
            if let t = sanitizeToken(queryItems.first(where: { $0.name == "tab" })?.value) {
                return .shopTab(t.lowercased())
            }
            if pathParts.first == "item", pathParts.count >= 2, let id = sanitizeToken(pathParts[1]) {
                return .item(id: id)
            }
            return .shop
        case "item":
            if let id = sanitizeToken(pathParts.first) {
                return .item(id: id)
            }
            return .shop
        case "sheet":
            if let rawName = pathParts.first?.lowercased(), allowedSheets.contains(rawName) {
                return .sheet(name: rawName)
            }
            return nil
        default:
            return nil
        }
    }
}
