import Foundation

struct AdRevenueEvent: Equatable, Sendable {
    var revenue: Double
    var currency: String
    var adSource: String
    var adUnitName: String
    var placementId: String
    var adFormat: String
    var platform: String = "ios"
}

struct AdLifecycleEvent: Equatable, Sendable {
    var eventName: String
    var adFormat: String
    var placementId: String
    var scenario: String = ""
    var networkName: String = ""
    var errorCode: String = ""
    var platform: String = "ios"
}

struct TopOnAdConfig: Codable, Equatable, Sendable {
    var platform: String = "ios"
    var appId: String = ""
    var appKey: String = ""
    var admobAppId: String = ""
    var splashPlacementId: String = ""
    var interstitialPlacementId: String = ""
    var defaultRewardedPlacementId: String = ""
    var rewardedPlacementIds: [String: String] = [:]
    var adjustAppToken: String = ""
    var adjustEventTokens: [String: String] = [:]
    var splashTimeoutMillis: Int = 8000
    var hotStartSplashCooldownSeconds: Int = 60
    var interstitialCooldownSeconds: Int = 60
    var enableUmpConsent: Bool = true
    var enableAttPrompt: Bool = true
    var enableNetworkLogDebug: Bool = false

    static let disabled = TopOnAdConfig()

    private static func isValidValue(_ raw: String?) -> Bool {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return false
        }
        return !value.hasPrefix("YOUR_") && !value.contains("PLACEHOLDER")
    }

    var isPlatformValidForIOS: Bool {
        platform.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "ios"
    }

    var isSdkConfigured: Bool {
        isPlatformValidForIOS && Self.isValidValue(appId) && Self.isValidValue(appKey)
    }

    var isSplashConfigured: Bool {
        isSdkConfigured && Self.isValidValue(splashPlacementId)
    }

    var isInterstitialConfigured: Bool {
        isSdkConfigured && Self.isValidValue(interstitialPlacementId)
    }

    var isRewardedConfigured: Bool {
        guard isSdkConfigured else { return false }
        if Self.isValidValue(defaultRewardedPlacementId) { return true }
        return rewardedPlacementIds.values.contains(where: Self.isValidValue)
    }

    var isAdjustConfigured: Bool {
        isPlatformValidForIOS && Self.isValidValue(adjustAppToken)
    }

    func rewardedPlacementId(for placement: RewardedAdPlacement) -> String? {
        if let specific = rewardedPlacementIds[placement.rawValue], Self.isValidValue(specific) {
            return specific.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if Self.isValidValue(defaultRewardedPlacementId) {
            return defaultRewardedPlacementId.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    func adjustEventToken(for key: String) -> String? {
        guard let raw = adjustEventTokens[key], Self.isValidValue(raw) else { return nil }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum TopOnAdConfigLoader {
    static func load(bundle: Bundle = .main) -> TopOnAdConfig {
        guard let url = bundle.url(forResource: "topon_ads", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(TopOnAdConfig.self, from: data),
              decoded.isPlatformValidForIOS else {
            return .disabled
        }
        return decoded
    }
}
