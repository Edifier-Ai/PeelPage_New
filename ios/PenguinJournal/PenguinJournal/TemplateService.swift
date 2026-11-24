import Foundation
import PenguinCore

@MainActor
@Observable
final class TemplateService {
    static let shared = TemplateService()

    private(set) var templates: [JournalTemplate] = JournalTemplate.bundledPresets
    private(set) var isLoading = false

    private let cacheURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("templates_cache.json")
    }()

    private init() {
        loadCachedOrBundled()
    }

    func refreshRemote(accessToken: String? = nil) async {
        guard let endpoint = RemoteEndpoint.load() else { return }
        isLoading = true
        defer { isLoading = false }

        let url = endpoint.baseURL.appendingPathComponent("rest/v1/templates")
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "is_active", value: "eq.true"),
            URLQueryItem(name: "order", value: "sort_order.asc")
        ]
        guard let finalURL = components?.url else { return }
        var request = URLRequest(url: finalURL)
        request.setValue(endpoint.anonKey, forHTTPHeaderField: "apikey")
        let bearer = (accessToken?.isEmpty == false) ? accessToken! : endpoint.anonKey
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return }
            let rows = try JSONDecoder().decode([RemoteTemplateRow].self, from: data)
            let mapped = rows.map { $0.toTemplate() }
            if !mapped.isEmpty {
                templates = merge(bundled: JournalTemplate.bundledPresets, remote: mapped)
                saveCache(templates)
            }
        } catch {
            // Keep bundled / cached templates silently when offline or table not yet deployed.
        }
    }

    private func loadCachedOrBundled() {
        if let data = try? Data(contentsOf: cacheURL),
           let cached = try? JSONDecoder().decode([JournalTemplate].self, from: data),
           !cached.isEmpty {
            templates = cached
        } else {
            templates = JournalTemplate.bundledPresets
        }
    }

    private func saveCache(_ list: [JournalTemplate]) {
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    private func merge(bundled: [JournalTemplate], remote: [JournalTemplate]) -> [JournalTemplate] {
        var byID: [String: JournalTemplate] = Dictionary(uniqueKeysWithValues: bundled.map { ($0.id, $0) })
        for item in remote {
            byID[item.id] = item
        }
        return byID.values.sorted { $0.sortOrder < $1.sortOrder }
    }
}

private struct RemoteTemplateRow: Decodable {
    let id: String
    let category: String?
    let titleI18n: [String: String]?
    let descriptionI18n: [String: String]?
    let previewAssetKey: String?
    let promptI18n: [String: String]?
    let canvasJSON: CanvasDocument?
    let isProOnly: Bool?
    let sortOrder: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case category
        case titleI18n = "title_i18n"
        case descriptionI18n = "description_i18n"
        case previewAssetKey = "preview_asset_key"
        case promptI18n = "prompt_i18n"
        case canvasJSON = "canvas_json"
        case isProOnly = "is_pro_only"
        case sortOrder = "sort_order"
    }

    func toTemplate() -> JournalTemplate {
        let asset = (previewAssetKey?.isEmpty == false) ? previewAssetKey! : "stk_mood_writing"
        return JournalTemplate(
            id: id,
            titleI18n: titleI18n ?? ["en": id],
            descriptionI18n: descriptionI18n ?? [:],
            category: category ?? "daily",
            assetKey: asset,
            paperThemeId: PaperPolicy.freeThemeID,
            moodStickerId: "stk_mood_calm",
            promptTextI18n: promptI18n ?? [:],
            canvas: (canvasJSON ?? .empty).normalized(),
            isPro: isProOnly ?? false,
            sortOrder: sortOrder ?? 100
        )
    }
}
