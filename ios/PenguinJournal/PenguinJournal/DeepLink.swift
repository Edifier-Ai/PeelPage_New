import Foundation

enum DeepLink: Equatable {
    case tab(DockTab)
    case compose
    case openToday
    case paywall
    case ledger
    case shop
    case shopTab(String)
    case item(id: String)
    case sheet(name: String)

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
            return .paywall
        case "ledger", "fish":
            return .ledger
        case "shop":
            if let id = queryItems.first(where: { $0.name == "item" })?.value, !id.isEmpty {
                return .item(id: id)
            }
            if let t = queryItems.first(where: { $0.name == "tab" })?.value, !t.isEmpty {
                return .shopTab(t.lowercased())
            }
            if pathParts.first == "item", pathParts.count >= 2 {
                return .item(id: pathParts[1])
            }
            return .shop
        case "item":
            if let id = pathParts.first, !id.isEmpty {
                return .item(id: id)
            }
            return .shop
        case "sheet":
            if let name = pathParts.first, !name.isEmpty {
                return .sheet(name: name)
            }
            return nil
        default:
            return nil
        }
    }
}
