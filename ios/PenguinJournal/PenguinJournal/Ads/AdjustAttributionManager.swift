import Foundation
#if canImport(AdjustSdk)
import AdjustSdk
#endif

@MainActor
final class AdjustAttributionManager {
    static let shared = AdjustAttributionManager()

    static let eventSubscriptionPurchase = "subscription_purchase"
    static let eventLifetimePurchase = "lifetime_purchase"
    static let eventStarterPackPurchase = "starter_pack_purchase"
    static let eventOnboardingAdopt = "onboarding_adopt"
    static let eventFirstJournalSave = "first_journal_save"

    private static let topOnRevenueSource = "topon_sdk"
    private static let partnerGoogleDma = "google_dma"

    private(set) var isInitialized = false
    private var config: TopOnAdConfig = .disabled
    private var pendingConsent: UmpConsentState?

    private init() {}

    @discardableResult
    func initialize(config: TopOnAdConfig, initialConsent: UmpConsentState? = nil) -> Bool {
        self.config = config
        if let initialConsent {
            pendingConsent = initialConsent
        }
        guard config.isAdjustConfigured else { return false }
        if isInitialized {
            if let pendingConsent {
                applyThirdPartySharing(pendingConsent)
            }
            return true
        }
        #if canImport(AdjustSdk)
        #if DEBUG
        let environment = ADJEnvironmentSandbox
        #else
        let environment = ADJEnvironmentProduction
        #endif
        guard let adjustConfig = ADJConfig(appToken: config.adjustAppToken, environment: environment) else {
            return false
        }
        #if DEBUG
        adjustConfig.logLevel = .verbose
        #else
        adjustConfig.logLevel = .suppress
        #endif
        if let pendingConsent {
            applyThirdPartySharing(pendingConsent)
        }
        Adjust.initSdk(adjustConfig)
        isInitialized = true
        return true
        #else
        return false
        #endif
    }

    func updateConsent(_ consent: UmpConsentState) {
        pendingConsent = consent
        if isInitialized {
            applyThirdPartySharing(consent)
        }
    }

    func trackTopOnAdRevenue(_ event: AdRevenueEvent) {
        guard isInitialized else { return }
        #if canImport(AdjustSdk)
        guard let adRevenue = ADJAdRevenue(source: Self.topOnRevenueSource) else { return }
        adRevenue.setRevenue(event.revenue, currency: event.currency)
        adRevenue.setAdRevenueNetwork(event.adSource)
        if !event.adUnitName.isEmpty {
            adRevenue.setAdRevenueUnit(event.adUnitName)
        }
        if !event.placementId.isEmpty {
            adRevenue.setAdRevenuePlacement(event.placementId)
        }
        Adjust.trackAdRevenue(adRevenue)
        #endif
    }

    func trackAppStoreSubscription(
        price: Decimal,
        currencyCode: String,
        transactionId: String,
        transactionDate: Date?,
        salesRegion: String?
    ) {
        guard isInitialized, !currencyCode.isEmpty, !transactionId.isEmpty else { return }
        #if canImport(AdjustSdk)
        let decimalNum = NSDecimalNumber(decimal: price)
        guard let sub = ADJAppStoreSubscription(
            price: decimalNum,
            currency: currencyCode,
            transactionId: transactionId
        ) else { return }
        if let transactionDate {
            sub.setTransactionDate(transactionDate)
        }
        if let salesRegion, !salesRegion.isEmpty {
            sub.setSalesRegion(salesRegion)
        }
        Adjust.trackAppStoreSubscription(sub)
        #endif
    }

    func trackEvent(
        key: String,
        revenueAmount: Double? = nil,
        currencyCode: String? = nil,
        transactionId: String? = nil
    ) {
        guard isInitialized, let token = config.adjustEventToken(for: key) else { return }
        #if canImport(AdjustSdk)
        guard let event = ADJEvent(eventToken: token) else { return }
        if let revenueAmount, revenueAmount > 0, let currencyCode, !currencyCode.isEmpty {
            event.setRevenue(revenueAmount, currency: currencyCode)
        }
        if let transactionId, !transactionId.isEmpty {
            event.setTransactionId(transactionId)
        }
        Adjust.trackEvent(event)
        #endif
    }

    private func applyThirdPartySharing(_ consent: UmpConsentState) {
        #if canImport(AdjustSdk)
        let enabledNumber: NSNumber = consent.adPersonalizationGranted ? 1 : 0
        guard let sharing = ADJThirdPartySharing(isEnabled: enabledNumber) else { return }
        sharing.addGranularOption(Self.partnerGoogleDma, key: "eea", value: consent.isInEea ? "1" : "0")
        sharing.addGranularOption(
            Self.partnerGoogleDma,
            key: "ad_personalization",
            value: consent.adPersonalizationGranted ? "1" : "0"
        )
        sharing.addGranularOption(
            Self.partnerGoogleDma,
            key: "ad_user_data",
            value: consent.adUserDataGranted ? "1" : "0"
        )
        Adjust.trackThirdPartySharing(sharing)
        #endif
    }
}
