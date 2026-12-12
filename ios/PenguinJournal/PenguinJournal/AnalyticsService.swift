#if canImport(FirebaseAnalytics) && canImport(FirebaseCore)
import FirebaseAnalytics
import FirebaseCore
#endif
import Foundation

enum AnalyticsEventName {
    static let screenView = "screen_view"
    static let appOpen = "app_open"
    static let onboardingAdopt = "onboarding_adopt"
    static let journalSave = "journal_save"
    static let moodCheckinSave = "mood_checkin_save"
    static let editorToolUse = "editor_tool_use"
    static let penguinInteract = "penguin_interact"
    static let adventureStart = "adventure_start"
    static let adventureClaim = "adventure_claim"
    static let marketPurchasePack = "market_purchase_pack"
    static let marketPurchaseItem = "market_purchase_item"
    static let gachaPull = "gacha_pull"
    static let rewardedBenefitClaim = "rewarded_benefit_claim"
    static let paywallView = "paywall_view"
    static let paywallPurchaseTap = "paywall_purchase_tap"
    static let paywallPurchaseSuccess = "paywall_purchase_success"
}

enum AnalyticsParamKey {
    static let screenName = "screen_name"
    static let screenClass = "screen_class"
    static let isPro = "is_pro"
    static let elementCount = "element_count"
    static let fishEarned = "fish_earned"
    static let fishSpent = "fish_spent"
    static let paperID = "paper_id"
    static let moodCount = "mood_count"
    static let activityCount = "activity_count"
    static let pureJarDrop = "pure_jar_drop"
    static let toolType = "tool_type"
    static let lockedPreview = "locked_preview"
    static let templateID = "template_id"
    static let action = "action"
    static let slot = "slot"
    static let energized = "energized"
    static let penguinLevel = "penguin_level"
    static let landmarkID = "landmark_id"
    static let packID = "pack_id"
    static let itemID = "item_id"
    static let itemKind = "item_kind"
    static let quantity = "quantity"
    static let prizeID = "prize_id"
    static let rarity = "rarity"
    static let isDuplicate = "is_duplicate"
    static let viaVoucher = "via_voucher"
    static let placement = "placement"
    static let viaProBypass = "via_pro_bypass"
    static let offerID = "offer_id"
    static let isLifetime = "is_lifetime"
}

struct AnalyticsEvent: Codable, Equatable, Sendable {
    var eventName: String
    var properties: [String: String]
    var appVersion: String
    var platform: String
    var createdAt: Date
}

@MainActor
@Observable
final class AnalyticsService {
    static let shared = AnalyticsService()

    private static let optOutKey = "peel.analytics.optOut"
    private static let maxBufferedEvents = 200
    private static let ga4IdentifierLimit = 40
    private static let ga4ValueLimit = 100
    private static let forbiddenKeySubstrings: [String] = [
        "text", "body", "content", "title", "diary", "journal", "photo", "note", "entry", "mood_text"
    ]
    private static let reservedPrefixes: [String] = ["firebase_", "google_", "ga_"]

    var isOptedOut: Bool {
        didSet {
            UserDefaults.standard.set(isOptedOut, forKey: Self.optOutKey)
            #if canImport(FirebaseAnalytics) && canImport(FirebaseCore)
            if isFirebaseConfigured {
                Analytics.setAnalyticsCollectionEnabled(!isOptedOut)
            }
            #endif
            if isOptedOut {
                #if canImport(FirebaseAnalytics) && canImport(FirebaseCore)
                if isFirebaseConfigured {
                    Analytics.setUserID(nil)
                }
                #endif
                currentUserID = nil
                clearBuffer()
            }
        }
    }

    private(set) var isFirebaseConfigured = false
    private(set) var currentUserID: String?
    private(set) var bufferedCount: Int = 0
    private var buffer: [AnalyticsEvent] = []

    var bufferedEvents: [AnalyticsEvent] { buffer }

    private init() {
        self.isOptedOut = UserDefaults.standard.bool(forKey: Self.optOutKey)
        self.buffer = Self.loadBuffer()
        self.bufferedCount = buffer.count
    }

    func configureFirebaseIfAvailable() {
        guard !isFirebaseConfigured else { return }
        // FirebaseApp.configure() throws an Objective-C NSException when GoogleService-Info.plist is absent or unpopulated.
        guard Self.hasValidGoogleServicePlist() else { return }
        #if canImport(FirebaseAnalytics) && canImport(FirebaseCore)
        if FirebaseApp.app() == nil {
            FirebaseApp.configure()
        }
        isFirebaseConfigured = (FirebaseApp.app() != nil)
        if isFirebaseConfigured {
            Analytics.setAnalyticsCollectionEnabled(!isOptedOut)
            Analytics.setConsent([
                .analyticsStorage: isOptedOut ? .denied : .granted,
                .adStorage: .denied,
                .adUserData: .denied,
                .adPersonalization: .denied
            ])
        }
        #endif
    }

    func syncUserID(_ rawUserID: String) {
        guard !isOptedOut else { return }
        let trimmed = rawUserID.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = (trimmed.isEmpty || trimmed == "local-user") ? nil : String(trimmed.prefix(64))
        guard currentUserID != normalized else { return }
        currentUserID = normalized
        #if canImport(FirebaseAnalytics) && canImport(FirebaseCore)
        if isFirebaseConfigured {
            Analytics.setUserID(normalized)
        }
        #endif
    }

    func trackScreen(_ screenName: String, screenClass: String) {
        track(
            AnalyticsEventName.screenView,
            properties: [
                AnalyticsParamKey.screenName: screenName,
                AnalyticsParamKey.screenClass: screenClass
            ]
        )
    }

    func track(_ eventName: String, properties: [String: String] = [:]) {
        guard !isOptedOut else { return }
        let normalizedName = Self.normalizeGA4Identifier(eventName)
        guard !normalizedName.isEmpty else { return }

        let sanitized = Self.sanitizeParameters(properties)
        #if canImport(FirebaseAnalytics) && canImport(FirebaseCore)
        if isFirebaseConfigured {
            Analytics.logEvent(normalizedName, parameters: sanitized)
        }
        #endif

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.2.0"
        let event = AnalyticsEvent(
            eventName: normalizedName,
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
        configureFirebaseIfAvailable()
        syncUserID(commerce.currentUserId)
    }

    func clearBuffer() {
        buffer.removeAll()
        bufferedCount = 0
        Self.saveBuffer(buffer)
    }

    static func normalizeGA4Identifier(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return "" }
        var scalars = String.UnicodeScalarView()
        var previousUnderscore = false
        for scalar in trimmed.unicodeScalars {
            let isAlpha = (scalar.value >= 97 && scalar.value <= 122)
            let isDigit = (scalar.value >= 48 && scalar.value <= 57)
            if isAlpha || isDigit {
                scalars.append(scalar)
                previousUnderscore = false
            } else if !previousUnderscore && !scalars.isEmpty {
                scalars.append("_")
                previousUnderscore = true
            }
        }
        var cleaned = String(scalars).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        guard !cleaned.isEmpty else { return "" }
        if let first = cleaned.unicodeScalars.first, !(first.value >= 97 && first.value <= 122) {
            cleaned = "e_" + cleaned
        }
        if reservedPrefixes.contains(where: { cleaned.hasPrefix($0) }) {
            cleaned = "app_" + cleaned
        }
        return String(cleaned.prefix(ga4IdentifierLimit))
    }

    static func sanitizeParameters(_ properties: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for (rawKey, rawValue) in properties {
            let lowerKey = rawKey.lowercased()
            if forbiddenKeySubstrings.contains(where: { lowerKey.contains($0) }) {
                continue
            }
            let cleanKey = normalizeGA4Identifier(rawKey)
            if cleanKey.isEmpty {
                continue
            }
            result[cleanKey] = String(rawValue.prefix(ga4ValueLimit))
        }
        return result
    }

    private static func hasValidGoogleServicePlist() -> Bool {
        guard let url = Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist"),
              let dict = NSDictionary(contentsOf: url),
              let appID = dict["GOOGLE_APP_ID"] as? String else {
            return false
        }
        let trimmed = appID.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && !trimmed.hasPrefix("YOUR_")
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
