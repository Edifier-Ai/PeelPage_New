import Foundation

public struct PackPrice: Equatable, Sendable {
    public var regularPriceFish: Int
    public var proPriceFish: Int
    public var isProExclusive: Bool
    public var isAvailable: Bool

    public init(
        regularPriceFish: Int,
        proPriceFish: Int,
        isProExclusive: Bool,
        isAvailable: Bool = true
    ) {
        self.regularPriceFish = regularPriceFish
        self.proPriceFish = proPriceFish
        self.isProExclusive = isProExclusive
        self.isAvailable = isAvailable
    }
}

public enum PurchaseBlock: String, Equatable, Sendable {
    case unavailable
    case proRequired
    case insufficientFish
}

public struct PurchaseQuote: Equatable, Sendable {
    public var status: String
    public var finalPrice: Int
    public var acquiredVia: String
    public var block: PurchaseBlock?

    public var canPurchase: Bool { block == nil && status == "purchased" }

    public init(status: String, finalPrice: Int, acquiredVia: String, block: PurchaseBlock?) {
        self.status = status
        self.finalPrice = finalPrice
        self.acquiredVia = acquiredVia
        self.block = block
    }
}

public enum DualPrice {
    /// Mirrors `purchase_sticker_pack`. Callers still have to run the balance mutation atomically.
    public static func quote(pack: PackPrice, isPro: Bool, balance: Int, alreadyOwned: Bool) -> PurchaseQuote {
        if alreadyOwned {
            return PurchaseQuote(status: "already_owned", finalPrice: 0, acquiredVia: "already_owned", block: nil)
        }
        if !pack.isAvailable {
            return PurchaseQuote(status: "blocked", finalPrice: 0, acquiredVia: "none", block: .unavailable)
        }
        if pack.isProExclusive && !isPro {
            return PurchaseQuote(status: "blocked", finalPrice: pack.proPriceFish, acquiredVia: "none", block: .proRequired)
        }

        let price = isPro ? pack.proPriceFish : pack.regularPriceFish
        let via: String
        if isPro {
            via = price == 0 ? "pro_free" : "fish_pro_discount"
        } else {
            via = price == 0 ? "free_claim" : "fish_regular"
        }
        if price > balance {
            return PurchaseQuote(status: "blocked", finalPrice: price, acquiredVia: via, block: .insufficientFish)
        }
        return PurchaseQuote(status: "purchased", finalPrice: price, acquiredVia: via, block: nil)
    }

    public static func isProActive(isPro: Bool, expiresAt: Date?, now: Date) -> Bool {
        guard isPro else { return false }
        guard let expiresAt else { return true }
        return expiresAt > now
    }
}

public enum PaywallPricingMath {
    public static let winbackCooldownDays: Double = 30
    public static let cloudSyncNudgeEntryThreshold: Int = 5

    public static func annualSavingsPercent(monthlyPrice: Decimal, annualPrice: Decimal) -> Int? {
        let monthly = NSDecimalNumber(decimal: monthlyPrice).doubleValue
        let annual = NSDecimalNumber(decimal: annualPrice).doubleValue
        guard monthly > 0, annual > 0 else { return nil }
        let fullYear = monthly * 12.0
        guard annual < fullYear else { return nil }
        let pct = Int(((fullYear - annual) / fullYear) * 100.0)
        return (5...95).contains(pct) ? pct : nil
    }

    public static func discountPercent(regularPrice: Decimal, offerPrice: Decimal) -> Int? {
        let regular = NSDecimalNumber(decimal: regularPrice).doubleValue
        let offer = NSDecimalNumber(decimal: offerPrice).doubleValue
        guard regular > 0, offer > 0, offer < regular else { return nil }
        let pct = Int((((regular - offer) / regular) * 100.0).rounded())
        return (5...95).contains(pct) ? pct : nil
    }

    public static func shouldShowWinback(
        isPro: Bool,
        lastShownAt: Date?,
        now: Date,
        cooldownDays: Double = winbackCooldownDays
    ) -> Bool {
        guard !isPro else { return false }
        guard let lastShownAt else { return true }
        return now.timeIntervalSince(lastShownAt) >= cooldownDays * 86_400
    }

    public static func shouldShowCloudSyncNudge(
        isPro: Bool,
        recordedEntryCount: Int,
        dismissed: Bool
    ) -> Bool {
        !isPro && !dismissed && recordedEntryCount >= cloudSyncNudgeEntryThreshold
    }
}

public enum ProPlanTier: String, Equatable, Sendable {
    case none
    case weekly
    case monthly
    case annual
    case lifetime
    case adminGrant
}

public enum ProExpiryAlertKind: String, Equatable, Sendable {
    case none
    case expiringSoon
    case recentlyExpired
}

public struct ProMembershipStatus: Equatable, Sendable {
    public var isPro: Bool
    public var tier: ProPlanTier
    public var productID: String?
    public var proSource: String
    public var expiresAt: Date?
    public var isAutoRenewing: Bool
    public var daysRemaining: Int?
    public var alertKind: ProExpiryAlertKind

    public var isLifetime: Bool {
        tier == .lifetime || (isPro && expiresAt == nil && proSource != "admin_grant")
    }

    public var canUpgradeOrChangePlan: Bool {
        !isLifetime
    }
}

public enum ProMembershipPolicy {
    public static let nonRenewingReminderDays = 7
    public static let autoRenewingReminderDays = 3
    public static let recentExpiryWindowDays = 14

    public static func evaluate(
        isProFlag: Bool,
        proSource: String,
        proProductID: String?,
        expiresAt: Date?,
        lastExpiredAt: Date?,
        isAutoRenewing: Bool,
        now: Date
    ) -> ProMembershipStatus {
        let active = DualPrice.isProActive(isPro: isProFlag, expiresAt: expiresAt, now: now)
        let normalizedSource = proSource.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedProduct = proProductID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let validProduct = (normalizedProduct?.isEmpty == false) ? normalizedProduct : nil

        let tier: ProPlanTier
        if !active {
            tier = .none
        } else if normalizedSource == "admin_grant" {
            tier = .adminGrant
        } else if normalizedSource == "lifetime" || expiresAt == nil {
            tier = .lifetime
        } else if validProduct == "peelpage.pro.weekly" {
            tier = .weekly
        } else if validProduct == "peelpage.pro.monthly" {
            tier = .monthly
        } else if validProduct == "peelpage.pro.annual"
            || validProduct == "peelpage.pro.annual.winback"
            || validProduct == "peelpage.pro.yearly" {
            tier = .annual
        } else if let expiresAt {
            let days = Int(ceil(max(0, expiresAt.timeIntervalSince(now)) / 86_400.0))
            if days <= 10 {
                tier = .weekly
            } else if days <= 45 {
                tier = .monthly
            } else {
                tier = .annual
            }
        } else {
            tier = .lifetime
        }

        let daysRemaining: Int?
        if active, let expiresAt {
            let diff = expiresAt.timeIntervalSince(now)
            daysRemaining = diff <= 0 ? 0 : Int(ceil(diff / 86_400.0))
        } else {
            daysRemaining = nil
        }

        let effectiveExpiryForHistory = expiresAt ?? lastExpiredAt
        let alertKind: ProExpiryAlertKind
        if active, expiresAt != nil, let daysRemaining {
            let threshold = isAutoRenewing ? autoRenewingReminderDays : nonRenewingReminderDays
            alertKind = (1...threshold).contains(daysRemaining) ? .expiringSoon : .none
        } else if !active, let historyExpiry = effectiveExpiryForHistory {
            let elapsed = now.timeIntervalSince(historyExpiry)
            alertKind = (elapsed > 0 && elapsed <= Double(recentExpiryWindowDays) * 86_400.0) ? .recentlyExpired : .none
        } else {
            alertKind = .none
        }

        return ProMembershipStatus(
            isPro: active,
            tier: tier,
            productID: active ? validProduct : nil,
            proSource: active ? (normalizedSource.isEmpty ? "subscription" : normalizedSource) : "none",
            expiresAt: active ? expiresAt : effectiveExpiryForHistory,
            isAutoRenewing: active && tier != .lifetime && tier != .adminGrant && isAutoRenewing,
            daysRemaining: daysRemaining,
            alertKind: alertKind
        )
    }
}

public struct RemotePaywallConfig: Codable, Equatable, Sendable {
    public var defaultTrialDays: Int
    public var highlightPlan: String
    public var showWeeklyOption: Bool
    public var showLifetimeOption: Bool
    public var winbackCooldownDays: Int

    public init(
        defaultTrialDays: Int = 7,
        highlightPlan: String = "annual",
        showWeeklyOption: Bool = false,
        showLifetimeOption: Bool = true,
        winbackCooldownDays: Int = 30
    ) {
        self.defaultTrialDays = defaultTrialDays
        self.highlightPlan = highlightPlan
        self.showWeeklyOption = showWeeklyOption
        self.showLifetimeOption = showLifetimeOption
        self.winbackCooldownDays = winbackCooldownDays
    }

    enum CodingKeys: String, CodingKey {
        case defaultTrialDays = "default_trial_days"
        case highlightPlan = "highlight_plan"
        case showWeeklyOption = "show_weekly_option"
        case showLifetimeOption = "show_lifetime_option"
        case winbackCooldownDays = "winback_cooldown_days"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        defaultTrialDays = try c.decodeIfPresent(Int.self, forKey: .defaultTrialDays) ?? 7
        highlightPlan = try c.decodeIfPresent(String.self, forKey: .highlightPlan) ?? "annual"
        showWeeklyOption = try c.decodeIfPresent(Bool.self, forKey: .showWeeklyOption) ?? false
        showLifetimeOption = try c.decodeIfPresent(Bool.self, forKey: .showLifetimeOption) ?? true
        winbackCooldownDays = max(1, try c.decodeIfPresent(Int.self, forKey: .winbackCooldownDays) ?? 30)
    }
}

public struct RemotePlatformAdOpsConfig: Codable, Equatable, Sendable {
    public var adsEnabled: Bool?
    public var splashAdsEnabled: Bool?
    public var interstitialAdsEnabled: Bool?
    public var rewardedAdsEnabled: Bool?
    public var introAdFreeSessions: Int?
    public var hotStartSplashCooldownSeconds: Int?
    public var interstitialCooldownSeconds: Int?
    public var interstitialDailyCap: Int?

    public init(
        adsEnabled: Bool? = nil,
        splashAdsEnabled: Bool? = nil,
        interstitialAdsEnabled: Bool? = nil,
        rewardedAdsEnabled: Bool? = nil,
        introAdFreeSessions: Int? = nil,
        hotStartSplashCooldownSeconds: Int? = nil,
        interstitialCooldownSeconds: Int? = nil,
        interstitialDailyCap: Int? = nil
    ) {
        self.adsEnabled = adsEnabled
        self.splashAdsEnabled = splashAdsEnabled
        self.interstitialAdsEnabled = interstitialAdsEnabled
        self.rewardedAdsEnabled = rewardedAdsEnabled
        self.introAdFreeSessions = introAdFreeSessions
        self.hotStartSplashCooldownSeconds = hotStartSplashCooldownSeconds
        self.interstitialCooldownSeconds = interstitialCooldownSeconds
        self.interstitialDailyCap = interstitialDailyCap
    }

    enum CodingKeys: String, CodingKey {
        case adsEnabled = "ads_enabled"
        case splashAdsEnabled = "splash_ads_enabled"
        case interstitialAdsEnabled = "interstitial_ads_enabled"
        case rewardedAdsEnabled = "rewarded_ads_enabled"
        case introAdFreeSessions = "intro_ad_free_sessions"
        case hotStartSplashCooldownSeconds = "hot_start_splash_cooldown_seconds"
        case interstitialCooldownSeconds = "interstitial_cooldown_seconds"
        case interstitialDailyCap = "interstitial_daily_cap"
    }
}

public struct RemoteClientOpsConfig: Codable, Equatable, Sendable {
    public var adsEnabled: Bool
    public var splashAdsEnabled: Bool
    public var interstitialAdsEnabled: Bool
    public var rewardedAdsEnabled: Bool
    public var introAdFreeSessions: Int
    public var hotStartSplashCooldownSeconds: Int
    public var interstitialCooldownSeconds: Int
    public var interstitialDailyCap: Int
    public var android: RemotePlatformAdOpsConfig?
    public var ios: RemotePlatformAdOpsConfig?
    public var minSupportedAndroidVersionCode: Int
    public var minSupportedIosBuild: Int
    public var maintenanceMode: Bool
    public var maintenanceMessageI18n: [String: String]

    public init(
        adsEnabled: Bool = true,
        splashAdsEnabled: Bool = true,
        interstitialAdsEnabled: Bool = true,
        rewardedAdsEnabled: Bool = true,
        introAdFreeSessions: Int = 3,
        hotStartSplashCooldownSeconds: Int = 60,
        interstitialCooldownSeconds: Int = 60,
        interstitialDailyCap: Int = 12,
        android: RemotePlatformAdOpsConfig? = nil,
        ios: RemotePlatformAdOpsConfig? = nil,
        minSupportedAndroidVersionCode: Int = 1,
        minSupportedIosBuild: Int = 1,
        maintenanceMode: Bool = false,
        maintenanceMessageI18n: [String: String] = [:]
    ) {
        self.adsEnabled = adsEnabled
        self.splashAdsEnabled = splashAdsEnabled
        self.interstitialAdsEnabled = interstitialAdsEnabled
        self.rewardedAdsEnabled = rewardedAdsEnabled
        self.introAdFreeSessions = introAdFreeSessions
        self.hotStartSplashCooldownSeconds = hotStartSplashCooldownSeconds
        self.interstitialCooldownSeconds = interstitialCooldownSeconds
        self.interstitialDailyCap = interstitialDailyCap
        self.android = android
        self.ios = ios
        self.minSupportedAndroidVersionCode = minSupportedAndroidVersionCode
        self.minSupportedIosBuild = minSupportedIosBuild
        self.maintenanceMode = maintenanceMode
        self.maintenanceMessageI18n = maintenanceMessageI18n
    }

    enum CodingKeys: String, CodingKey {
        case adsEnabled = "ads_enabled"
        case splashAdsEnabled = "splash_ads_enabled"
        case interstitialAdsEnabled = "interstitial_ads_enabled"
        case rewardedAdsEnabled = "rewarded_ads_enabled"
        case introAdFreeSessions = "intro_ad_free_sessions"
        case hotStartSplashCooldownSeconds = "hot_start_splash_cooldown_seconds"
        case interstitialCooldownSeconds = "interstitial_cooldown_seconds"
        case interstitialDailyCap = "interstitial_daily_cap"
        case android
        case ios
        case minSupportedAndroidVersionCode = "min_supported_android_version_code"
        case minSupportedIosBuild = "min_supported_ios_build"
        case maintenanceMode = "maintenance_mode"
        case maintenanceMessageI18n = "maintenance_message_i18n"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        adsEnabled = try c.decodeIfPresent(Bool.self, forKey: .adsEnabled) ?? true
        splashAdsEnabled = try c.decodeIfPresent(Bool.self, forKey: .splashAdsEnabled) ?? true
        interstitialAdsEnabled = try c.decodeIfPresent(Bool.self, forKey: .interstitialAdsEnabled) ?? true
        rewardedAdsEnabled = try c.decodeIfPresent(Bool.self, forKey: .rewardedAdsEnabled) ?? true
        introAdFreeSessions = try c.decodeIfPresent(Int.self, forKey: .introAdFreeSessions) ?? 3
        hotStartSplashCooldownSeconds = try c.decodeIfPresent(Int.self, forKey: .hotStartSplashCooldownSeconds) ?? 60
        interstitialCooldownSeconds = try c.decodeIfPresent(Int.self, forKey: .interstitialCooldownSeconds) ?? 60
        interstitialDailyCap = try c.decodeIfPresent(Int.self, forKey: .interstitialDailyCap) ?? 12
        android = try c.decodeIfPresent(RemotePlatformAdOpsConfig.self, forKey: .android)
        ios = try c.decodeIfPresent(RemotePlatformAdOpsConfig.self, forKey: .ios)
        minSupportedAndroidVersionCode = try c.decodeIfPresent(Int.self, forKey: .minSupportedAndroidVersionCode) ?? 1
        minSupportedIosBuild = try c.decodeIfPresent(Int.self, forKey: .minSupportedIosBuild) ?? 1
        maintenanceMode = try c.decodeIfPresent(Bool.self, forKey: .maintenanceMode) ?? false
        maintenanceMessageI18n = try c.decodeIfPresent([String: String].self, forKey: .maintenanceMessageI18n) ?? [:]
    }

    public var effectiveIosAdsEnabled: Bool { ios?.adsEnabled ?? adsEnabled }
    public var effectiveIosSplashAdsEnabled: Bool { ios?.splashAdsEnabled ?? splashAdsEnabled }
    public var effectiveIosInterstitialAdsEnabled: Bool { ios?.interstitialAdsEnabled ?? interstitialAdsEnabled }
    public var effectiveIosRewardedAdsEnabled: Bool { ios?.rewardedAdsEnabled ?? rewardedAdsEnabled }
    public var effectiveIosIntroAdFreeSessions: Int { max(0, min(20, ios?.introAdFreeSessions ?? introAdFreeSessions)) }
    public var effectiveIosHotStartSplashCooldownSeconds: Int { max(1, ios?.hotStartSplashCooldownSeconds ?? hotStartSplashCooldownSeconds) }
    public var effectiveIosInterstitialCooldownSeconds: Int { max(1, ios?.interstitialCooldownSeconds ?? interstitialCooldownSeconds) }
    public var effectiveIosInterstitialDailyCap: Int { max(0, ios?.interstitialDailyCap ?? interstitialDailyCap) }

    public func maintenanceMessage(languageCode: String) -> String {
        let code = String(languageCode.prefix(2)).lowercased()
        if let exact = maintenanceMessageI18n[code], !exact.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return exact
        }
        if let en = maintenanceMessageI18n["en"], !en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return en
        }
        return maintenanceMessageI18n.values.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
    }
}
