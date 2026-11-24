import Foundation
import PenguinCore

struct StickerItem: Codable, Identifiable, Equatable {
    var itemKey: String
    var isMoodEligible: Bool
    var sortOrder: Int
    var imageURL: String?
    var thumbnailURL: String? = nil

    enum CodingKeys: String, CodingKey {
        case itemKey = "item_key"
        case isMoodEligible = "is_mood_eligible"
        case sortOrder = "sort_order"
        case imageURL = "image_url"
        case thumbnailURL = "thumbnail_url"
    }

    var id: String { itemKey }
}

struct StickerPack: Codable, Identifiable, Equatable {
    var id: String
    var slug: String
    var category: String
    var titleI18n: [String: String]
    var descriptionI18n: [String: String]
    var badgeTag: String?
    var regularPriceFish: Int
    var proPriceFish: Int
    var isProExclusive: Bool
    var status: String
    var sortOrder: Int
    var items: [StickerItem]
    var coverImageURL: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, slug, category, status, items
        case titleI18n = "title_i18n"
        case descriptionI18n = "description_i18n"
        case badgeTag = "badge_tag"
        case regularPriceFish = "regular_price_fish"
        case proPriceFish = "pro_price_fish"
        case isProExclusive = "is_pro_exclusive"
        case sortOrder = "sort_order"
        case coverImageURL = "cover_image_url"
    }

    func title(language: String) -> String {
        titleI18n[language] ?? titleI18n["en"] ?? slug
    }

    func detail(language: String) -> String {
        descriptionI18n[language] ?? descriptionI18n["en"] ?? ""
    }

    var price: PackPrice {
        PackPrice(
            regularPriceFish: regularPriceFish,
            proPriceFish: proPriceFish,
            isProExclusive: isProExclusive,
            isAvailable: status == "published"
        )
    }
}

struct CatalogFile: Codable {
    var packs: [StickerPack]
}

struct ShopItemsFile: Codable {
    var items: [ShopItem]
}

enum CatalogLoader {
    static func bundled() -> [StickerPack] {
        let decoder = JSONDecoder()
        guard let url = Bundle.main.url(forResource: "seed-catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? decoder.decode(CatalogFile.self, from: data) else {
            return []
        }
        return file.packs.sorted { $0.sortOrder < $1.sortOrder }
    }

    static func bundledItems() -> [ShopItem] {
        let urls = (Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("seed-items-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let decoder = itemDecoder()
        var byID: [String: ShopItem] = [:]
        for url in urls {
            guard let data = try? Data(contentsOf: url) else { continue }
            if let file = try? decoder.decode(ShopItemsFile.self, from: data) {
                for item in file.items { byID[item.id] = item }
            } else if let list = try? decoder.decode([ShopItem].self, from: data) {
                for item in list { byID[item.id] = item }
            }
        }
        return byID.values.sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return $0.id < $1.id
        }
    }

    private static var itemsCacheURL: URL {
        URL.cachesDirectory.appending(path: "PeelPage-shop-items.json")
    }

    static func cachedRemoteItems() -> [ShopItem]? {
        guard let data = try? Data(contentsOf: itemsCacheURL) else { return nil }
        return decodeRemoteItems(data)
    }

    static func cacheRemoteItems(_ data: Data) {
        try? data.write(to: itemsCacheURL, options: .atomic)
    }

    static func decodeRemoteItems(_ data: Data) -> [ShopItem]? {
        guard let rows = try? itemDecoder().decode([ShopItem].self, from: data) else { return nil }
        return rows.sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return $0.id < $1.id
        }
    }

    private static func itemDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: value) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: value) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid timestamp"))
        }
        return decoder
    }

    private static var cacheURL: URL {
        URL.cachesDirectory.appending(path: "PeelPage-sticker-catalog.json")
    }

    static func cachedRemote() -> [StickerPack]? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        return decodeRemote(data)
    }

    static func cacheRemote(_ data: Data) {
        try? data.write(to: cacheURL, options: .atomic)
    }

    static func decodeRemote(_ data: Data) -> [StickerPack]? {
        struct RemotePack: Decodable {
            var id: UUID
            var slug: String
            var category: String
            var titleI18n: [String: String]
            var descriptionI18n: [String: String]
            var badgeTag: String?
            var regularPriceFish: Int
            var proPriceFish: Int
            var isProExclusive: Bool
            var status: String
            var sortOrder: Int
            var stickerItems: [StickerItem]?
            var coverImageURL: String?

            enum CodingKeys: String, CodingKey {
                case id, slug, category, status
                case titleI18n = "title_i18n"
                case descriptionI18n = "description_i18n"
                case badgeTag = "badge_tag"
                case regularPriceFish = "regular_price_fish"
                case proPriceFish = "pro_price_fish"
                case isProExclusive = "is_pro_exclusive"
                case sortOrder = "sort_order"
                case stickerItems = "sticker_items"
                case coverImageURL = "cover_image_url"
            }
        }
        let decoder = JSONDecoder()
        guard let rows = try? decoder.decode([RemotePack].self, from: data) else { return nil }
        return rows.map { row in
            StickerPack(
                id: row.id.uuidString.lowercased(),
                slug: row.slug,
                category: row.category,
                titleI18n: row.titleI18n,
                descriptionI18n: row.descriptionI18n,
                badgeTag: row.badgeTag,
                regularPriceFish: row.regularPriceFish,
                proPriceFish: row.proPriceFish,
                isProExclusive: row.isProExclusive,
                status: row.status,
                sortOrder: row.sortOrder,
                items: (row.stickerItems ?? []).sorted { $0.sortOrder < $1.sortOrder },
                coverImageURL: row.coverImageURL
            )
        }.sorted { $0.sortOrder < $1.sortOrder }
    }
}

enum JournalTypeface: String, CaseIterable, Identifiable {
    case system, rounded, avenir, noteworthy, script

    var id: String { rawValue }

    var nameKey: String {
        switch self {
        case .system: return "font.system"
        case .rounded: return "font.rounded"
        case .avenir: return "font.avenir"
        case .noteworthy: return "font.note"
        case .script: return "font.script"
        }
    }

    var uiFontName: String? {
        switch self {
        case .system, .rounded: return nil
        case .avenir: return "Avenir-Book"
        case .noteworthy: return "Noteworthy-Light"
        case .script: return "SnellRoundhand"
        }
    }
}

enum PaperTheme: String, CaseIterable, Identifiable {
    case cream = "paper_cream_default"
    case grid = "paper_sage_grid"
    case dots = "paper_polar_dots"
    case kraft = "paper_kraft"

    var id: String { rawValue }
    var nameKey: String {
        switch self {
        case .cream: return "paper.cream"
        case .grid: return "paper.grid"
        case .dots: return "paper.dots"
        case .kraft: return "paper.kraft"
        }
    }
}

enum PromptCard: CaseIterable {
    static let keys = (0...7).map { "prompt.\($0)" }
}

enum MoodLibrary {
    static func nameKey(for itemKey: String) -> String {
        let suffix = itemKey.replacingOccurrences(of: "stk_mood_", with: "")
        return "mood.\(suffix)"
    }
}
