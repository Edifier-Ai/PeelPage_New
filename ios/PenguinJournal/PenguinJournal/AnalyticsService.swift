import Foundation

struct AnalyticsEvent: Codable, Equatable, Sendable {
    var eventName: String
    var properties: [String: String]
    var appVersion: String
    var platform: String
    var createdAt: Date
}

/// Privacy-safe analytics buffer.
///
/// Never collects diary text, titles, photos, or free-form user notes.
/// Events are buffered locally and optionally flushed to Supabase `analytics_events`
/// via `record_analytics_events` RPC unless the user has opted out.
@MainActor
@Observable
final class AnalyticsService {
    static let shared = AnalyticsService()

    private static let optOutKey = "peel.analytics.optOut"
    private static let maxBufferedEvents = 200
    private static let forbiddenKeys: Set<String> = [
        "text", "body", "content", "title", "diary", "journal", "photo", "note", "entry", "mood_text"
    ]

    var isOptedOut: Bool {
        didSet {
            UserDefaults.standard.set(isOptedOut, forKey: Self.optOutKey)
            if isOptedOut {
                clearBuffer()
            }
        }
    }

    private(set) var bufferedCount: Int = 0
    private var buffer: [AnalyticsEvent] = []
    private var isFlushing = false

    private init() {
        self.isOptedOut = UserDefaults.standard.bool(forKey: Self.optOutKey)
        self.buffer = Self.loadBuffer()
        self.bufferedCount = buffer.count
    }

    func track(_ eventName: String, properties: [String: String] = [:]) {
        guard !isOptedOut else { return }
        let trimmed = eventName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let sanitized = properties.filter { key, _ in
            !Self.forbiddenKeys.contains(key.lowercased())
        }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.1.0"
        let event = AnalyticsEvent(
            eventName: String(trimmed.prefix(80)),
            properties: sanitized,
            appVersion: version,
            platform: "ios",
            createdAt: Date()
        )
        buffer.append(event)
        if buffer.count > Self.maxBufferedEvents {
            buffer.removeFirst(buffer.count - Self.maxBufferedEvents)
        }
        bufferedCount = buffer.count
        Self.saveBuffer(buffer)
    }

    func flush(commerce: CommerceService) async {
        guard !isOptedOut, !isFlushing, !buffer.isEmpty, let remote = commerce.remote else { return }
        if commerce.accessToken.isEmpty {
            try? await commerce.ensureAuthenticatedSession()
        }
        let token = commerce.accessToken.isEmpty ? remote.anonKey : commerce.accessToken
        guard !token.isEmpty else { return }

        isFlushing = true
        defer { isFlushing = false }

        let batch = Array(buffer.prefix(50))
        let root = remote.baseURL.absoluteString.hasSuffix("/") ? remote.baseURL.absoluteString : remote.baseURL.absoluteString + "/"
        guard let url = URL(string: root + "rest/v1/rpc/record_analytics_events") else { return }

        let payloadEvents: [[String: Any]] = batch.map { item in
            [
                "event_name": item.eventName,
                "properties": item.properties,
                "app_version": item.appVersion,
                "platform": item.platform,
                "created_at": ISO8601DateFormatter().string(from: item.createdAt)
            ]
        }

        guard let body = try? JSONSerialization.data(withJSONObject: ["p_events": payloadEvents]) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(remote.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = body

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return }
            buffer.removeFirst(min(batch.count, buffer.count))
            bufferedCount = buffer.count
            Self.saveBuffer(buffer)
        } catch {
            // Keep buffered events for next retry
        }
    }

    func clearBuffer() {
        buffer.removeAll()
        bufferedCount = 0
        Self.saveBuffer(buffer)
    }

    private static var bufferURL: URL? {
        guard let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("analytics_queue.json")
    }

    private static func loadBuffer() -> [AnalyticsEvent] {
        guard let url = bufferURL, let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([AnalyticsEvent].self, from: data)) ?? []
    }

    private static func saveBuffer(_ events: [AnalyticsEvent]) {
        guard let url = bufferURL else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(events) else { return }
        try? data.write(to: url, options: [.atomic])
    }
}
