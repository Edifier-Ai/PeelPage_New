import Foundation

enum DeepLink: Equatable {
    case tab(DockTab)
    case compose
    case paywall
    case ledger
    case shop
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
        case "shelf", "settings":
            return .tab(.shelf)
        case "compose", "new":
            return .compose
        case "paywall", "pro":
            return .paywall
        case "ledger", "fish":
            return .ledger
        case "shop":
            if let id = queryItems.first(where: { $0.name == "item" })?.value, !id.isEmpty {
                return .item(id: id)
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
