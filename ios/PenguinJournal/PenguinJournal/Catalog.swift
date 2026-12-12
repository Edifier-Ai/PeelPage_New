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
    var authorName: String? = nil
    var authorURL: String? = nil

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
        case authorName = "author_name"
        case authorURL = "author_url"
    }

    func title(language: String) -> String {
        Self.localizedValue(in: titleI18n, language: language) ?? slug
    }

    func detail(language: String) -> String {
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

    static func mergePacks(bundled: [StickerPack], remote: [StickerPack]?) -> [StickerPack] {
        guard let remote, !remote.isEmpty else { return bundled }
        let bundledByID = Dictionary(uniqueKeysWithValues: bundled.map { ($0.id.lowercased(), $0) })
        let bundledBySlug = Dictionary(uniqueKeysWithValues: bundled.map { ($0.slug, $0) })

        var merged = remote.map { remotePack -> StickerPack in
            guard let localPack = bundledByID[remotePack.id.lowercased()] ?? bundledBySlug[remotePack.slug] else {
                return remotePack
            }
            var pack = remotePack
            var mergedTitles = localPack.titleI18n
            for (k, v) in remotePack.titleI18n where !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                mergedTitles[k] = v
            }
            var mergedDescriptions = localPack.descriptionI18n
            for (k, v) in remotePack.descriptionI18n where !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                mergedDescriptions[k] = v
            }
            pack.titleI18n = mergedTitles
            pack.descriptionI18n = mergedDescriptions

            var itemsByKey: [String: StickerItem] = [:]
            for item in remotePack.items {
                itemsByKey[item.itemKey] = item
            }
            if remotePack.items.count < localPack.items.count || localPack.items.contains(where: { itemsByKey[$0.itemKey] == nil }) {
                for localItem in localPack.items where itemsByKey[localItem.itemKey] == nil {
                    itemsByKey[localItem.itemKey] = localItem
                }
            }
            pack.items = itemsByKey.values.sorted {
                if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
                return $0.itemKey < $1.itemKey
            }
            return pack
        }

        let existingIDs = Set(merged.map { $0.id.lowercased() })
        let existingSlugs = Set(merged.map(\.slug))
        for localPack in bundled where !existingIDs.contains(localPack.id.lowercased()) && !existingSlugs.contains(localPack.slug) {
            merged.append(localPack)
        }

        return merged.sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return $0.id < $1.id
        }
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
            var authorName: String?
            var authorURL: String?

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
                case authorName = "author_name"
                case authorURL = "author_url"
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
                coverImageURL: row.coverImageURL,
                authorName: row.authorName,
                authorURL: row.authorURL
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
    case oatRuled = "paper_oat_ruled"
    case blushFloral = "paper_blush_floral"
    case glacierLined = "paper_glacier_lined"
    case grid = "paper_sage_grid"
    case dots = "paper_polar_dots"
    case kraft = "paper_kraft"
    case botanicalHerb = "paper_botanical_herb"
    case lavenderDream = "paper_lavender_dream"
    case starryParchment = "paper_starry_parchment"
    case honeyGingham = "paper_honey_gingham"
    case airmailVintage = "paper_airmail_vintage"
    case musicManuscript = "paper_music_manuscript"
    case matchaWashi = "paper_matcha_washi"

    var id: String { rawValue }
    var nameKey: String {
        switch self {
        case .cream: return "paper.cream"
        case .oatRuled: return "paper.oat_ruled"
        case .blushFloral: return "paper.blush_floral"
        case .glacierLined: return "paper.glacier_lined"
        case .grid: return "paper.grid"
        case .dots: return "paper.dots"
        case .kraft: return "paper.kraft"
        case .botanicalHerb: return "paper.botanical_herb"
        case .lavenderDream: return "paper.lavender_dream"
        case .starryParchment: return "paper.starry_parchment"
        case .honeyGingham: return "paper.honey_gingham"
        case .airmailVintage: return "paper.airmail_vintage"
        case .musicManuscript: return "paper.music_manuscript"
        case .matchaWashi: return "paper.matcha_washi"
        }
    }

    var artAssetName: String? {
        switch self {
        case .cream, .grid, .dots, .kraft:
            return nil
        case .oatRuled: return "paper_art_oat_ruled"
        case .blushFloral: return "paper_art_blush_floral"
        case .glacierLined: return "paper_art_glacier_lined"
        case .botanicalHerb: return "paper_art_botanical_herb"
        case .lavenderDream: return "paper_art_lavender_dream"
        case .starryParchment: return "paper_art_starry_parchment"
        case .honeyGingham: return "paper_art_honey_gingham"
        case .airmailVintage: return "paper_art_airmail_vintage"
        case .musicManuscript: return "paper_art_music_manuscript"
        case .matchaWashi: return "paper_art_matcha_washi"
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
