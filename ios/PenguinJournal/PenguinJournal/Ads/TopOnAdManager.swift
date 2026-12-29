import Foundation
import PenguinCore
import UIKit
#if canImport(AnyThinkSDK)
import AnyThinkSDK
#endif
#if canImport(AnyThinkSplash)
import AnyThinkSplash
#endif
#if canImport(AnyThinkInterstitial)
import AnyThinkInterstitial
#endif
#if canImport(AnyThinkRewardedVideo)
import AnyThinkRewardedVideo
#endif

@MainActor
@Observable
final class TopOnAdManager: NSObject {
    static let shared = TopOnAdManager()

    private(set) var config: TopOnAdConfig = .disabled
    private(set) var isInitialized = false
    private(set) var isAdPresentationActive = false
    private(set) var lastShownAd: (networkName: String, placementId: String, adFormat: String)? = nil

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var adPresentationStartedAt: Date?
    @ObservationIgnored private var lastBackgroundedAt: Date?
    @ObservationIgnored private var lastSplashShownAt: Date?
    @ObservationIgnored private var sessionActive = false
    @ObservationIgnored private var currentSessionAdsSuppressed = false
    @ObservationIgnored private var splashCompletion: (() -> Void)?
    @ObservationIgnored private var splashTimeoutTask: Task<Void, Never>?

    @ObservationIgnored private var remoteAdsEnabled: Bool
    @ObservationIgnored private var remoteSplashAdsEnabled: Bool
    @ObservationIgnored private var remoteInterstitialAdsEnabled: Bool
    @ObservationIgnored private var remoteRewardedAdsEnabled: Bool
    @ObservationIgnored private var remoteIntroAdFreeSessions: Int
    @ObservationIgnored private var remoteHotStartCooldownSeconds: Int
    @ObservationIgnored private var remoteInterstitialCooldownSeconds: Int
    @ObservationIgnored private var remoteInterstitialDailyCap: Int

    private static let keyCachedIsPro = "peel.ios.ads.cachedIsPro"
    private static let keyIntroSessionsUsed = "peel.ios.ads.introFreeSessionsUsed"
    private static let keyOpsAdsEnabled = "peel.ios.ops.adsEnabled"
    private static let keyOpsSplashEnabled = "peel.ios.ops.splashEnabled"
    private static let keyOpsInterstitialEnabled = "peel.ios.ops.interstitialEnabled"
    private static let keyOpsRewardedEnabled = "peel.ios.ops.rewardedEnabled"
    private static let keyOpsIntroFreeSessions = "peel.ios.ops.introFreeSessions"
    private static let keyOpsHotStartCooldown = "peel.ios.ops.hotStartCooldown"
    private static let keyOpsInterstitialCooldown = "peel.ios.ops.interstitialCooldown"
    private static let keyOpsInterstitialDailyCap = "peel.ios.ops.interstitialDailyCap"
    private static let presentationTimeoutSeconds: TimeInterval = 90

    var isAdsEnabled: Bool { remoteAdsEnabled }
    var isSplashAdsEnabled: Bool { remoteAdsEnabled && remoteSplashAdsEnabled }
    var isInterstitialAdsEnabled: Bool { remoteAdsEnabled && remoteInterstitialAdsEnabled }
    var isRewardedAdsEnabled: Bool { remoteAdsEnabled && remoteRewardedAdsEnabled }
    var effectiveHotStartSplashCooldownSeconds: TimeInterval { TimeInterval(max(1, remoteHotStartCooldownSeconds)) }
    var effectiveInterstitialCooldownSeconds: TimeInterval { TimeInterval(max(1, remoteInterstitialCooldownSeconds)) }
    var effectiveInterstitialDailyCap: Int { max(0, remoteInterstitialDailyCap) }
    var isFullscreenAdsSuppressedForCurrentSession: Bool { currentSessionAdsSuppressed }

    var hasActiveAdPresentation: Bool {
        guard isAdPresentationActive else { return false }
        if let started = adPresentationStartedAt, Date().timeIntervalSince(started) > Self.presentationTimeoutSeconds {
            isAdPresentationActive = false
            adPresentationStartedAt = nil
            return false
        }
        return true
    }

    private override init() {
        let d = UserDefaults.standard
        let loaded = TopOnAdConfigLoader.load()
        self.config = loaded
        self.remoteAdsEnabled = d.object(forKey: Self.keyOpsAdsEnabled) as? Bool ?? true
        self.remoteSplashAdsEnabled = d.object(forKey: Self.keyOpsSplashEnabled) as? Bool ?? true
        self.remoteInterstitialAdsEnabled = d.object(forKey: Self.keyOpsInterstitialEnabled) as? Bool ?? true
        self.remoteRewardedAdsEnabled = d.object(forKey: Self.keyOpsRewardedEnabled) as? Bool ?? true
        self.remoteIntroAdFreeSessions = d.object(forKey: Self.keyOpsIntroFreeSessions) as? Int ?? 3
        self.remoteHotStartCooldownSeconds = d.object(forKey: Self.keyOpsHotStartCooldown) as? Int ?? loaded.hotStartSplashCooldownSeconds
        self.remoteInterstitialCooldownSeconds = d.object(forKey: Self.keyOpsInterstitialCooldown) as? Int ?? loaded.interstitialCooldownSeconds
        self.remoteInterstitialDailyCap = d.object(forKey: Self.keyOpsInterstitialDailyCap) as? Int ?? 12
        super.init()
    }

    func applyRemoteOpsConfig(_ ops: RemoteClientOpsConfig) {
        remoteAdsEnabled = ops.effectiveIosAdsEnabled
        remoteSplashAdsEnabled = ops.effectiveIosSplashAdsEnabled
        remoteInterstitialAdsEnabled = ops.effectiveIosInterstitialAdsEnabled
        remoteRewardedAdsEnabled = ops.effectiveIosRewardedAdsEnabled
        remoteIntroAdFreeSessions = ops.effectiveIosIntroAdFreeSessions
        remoteHotStartCooldownSeconds = ops.effectiveIosHotStartSplashCooldownSeconds
        remoteInterstitialCooldownSeconds = ops.effectiveIosInterstitialCooldownSeconds
        remoteInterstitialDailyCap = ops.effectiveIosInterstitialDailyCap

        defaults.set(remoteAdsEnabled, forKey: Self.keyOpsAdsEnabled)
        defaults.set(remoteSplashAdsEnabled, forKey: Self.keyOpsSplashEnabled)
        defaults.set(remoteInterstitialAdsEnabled, forKey: Self.keyOpsInterstitialEnabled)
        defaults.set(remoteRewardedAdsEnabled, forKey: Self.keyOpsRewardedEnabled)
        defaults.set(remoteIntroAdFreeSessions, forKey: Self.keyOpsIntroFreeSessions)
        defaults.set(remoteHotStartCooldownSeconds, forKey: Self.keyOpsHotStartCooldown)
        defaults.set(remoteInterstitialCooldownSeconds, forKey: Self.keyOpsInterstitialCooldown)
        defaults.set(remoteInterstitialDailyCap, forKey: Self.keyOpsInterstitialDailyCap)
        RewardedAdService.shared.notifyReadinessChanged()
    }

    func updateCachedProStatus(_ isPro: Bool) {
        defaults.set(isPro, forKey: Self.keyCachedIsPro)
    }

    func isCachedProUser() -> Bool {
        defaults.bool(forKey: Self.keyCachedIsPro)
    }

    @discardableResult
    func beginSession() -> Bool {
        if sessionActive { return currentSessionAdsSuppressed }
        sessionActive = true
        let used = defaults.integer(forKey: Self.keyIntroSessionsUsed)
        currentSessionAdsSuppressed = used < remoteIntroAdFreeSessions
        if currentSessionAdsSuppressed {
            defaults.set(used + 1, forKey: Self.keyIntroSessionsUsed)
        }
        return currentSessionAdsSuppressed
    }

    func onAppBackgrounded(now: Date = Date()) {
        guard !hasActiveAdPresentation else { return }
        lastBackgroundedAt = now
        sessionActive = false
        currentSessionAdsSuppressed = false
    }

    func setAdPresentationActive(_ active: Bool) {
        isAdPresentationActive = active
        adPresentationStartedAt = active ? Date() : nil
    }

    func bootstrapAdsIfNeeded(isPro: Bool, isLocked: Bool) async {
        updateCachedProStatus(isPro)
        _ = beginSession()

        RewardedAdService.shared.isRewardedAdsEnabledProvider = { [weak self] in
            self?.isRewardedAdsEnabled ?? true
        }
        UmpConsentManager.shared.configure(
            enableUmp: config.enableUmpConsent,
            enableAttPrompt: config.enableAttPrompt
        )
        UmpConsentManager.shared.onConsentStateUpdated = { [weak self] consent in
            self?.applyConsentState(consent)
        }

        let hostVC = Self.topViewController()
        let consent: UmpConsentState
        if config.isSdkConfigured || config.isAdjustConfigured {
            consent = await UmpConsentManager.shared.requestConsentAndAttIfRequired(from: hostVC)
        } else {
            consent = UmpConsentManager.shared.evaluateCurrentState()
        }

        applyConsentState(consent)
        _ = AdjustAttributionManager.shared.initialize(config: config, initialConsent: consent)

        guard consent.canRequestAds, config.isSdkConfigured else { return }
        if initializeSdkIfNeeded(personalizedAllowed: consent.adPersonalizationGranted) {
            if config.isRewardedConfigured {
                let provider = TopOnRewardedAdProvider(adManager: self)
                RewardedAdService.shared.configure(provider: provider)
            }
            if !isPro && !isLocked && !currentSessionAdsSuppressed && isSplashAdsEnabled && config.isSplashConfigured {
                await presentColdStartSplash()
            }
            preloadPostSplashAds(isPro: isPro)
        }
    }

    func handleForegroundReturn(isPro: Bool, isLocked: Bool) {
        updateCachedProStatus(isPro)
        _ = beginSession()
        guard isInitialized else { return }
        if shouldShowHotStartSplash(isPro: isPro, isLocked: isLocked) {
            presentHotStartSplash()
        } else {
            preloadPostSplashAds(isPro: isPro)
        }
    }

    func shouldShowHotStartSplash(isPro: Bool, isLocked: Bool, now: Date = Date()) -> Bool {
        guard isInitialized, config.isSplashConfigured, isSplashAdsEnabled else { return false }
        guard !isPro, !isLocked, !hasActiveAdPresentation, !currentSessionAdsSuppressed else { return false }
        guard let backgroundedAt = lastBackgroundedAt else { return false }
        let cooldown = effectiveHotStartSplashCooldownSeconds
        let bgElapsed = now.timeIntervalSince(backgroundedAt)
        let sinceLastSplash = lastSplashShownAt.map { now.timeIntervalSince($0) } ?? .greatestFiniteMagnitude
        return bgElapsed >= cooldown && sinceLastSplash >= cooldown && isSplashReady()
    }

    func preloadPostSplashAds(isPro: Bool) {
        guard isInitialized, !isPro else { return }
        TopOnInterstitialAdManager.shared.preload(isPro: false)
        preloadSplashAd(isPro: false)
        if isRewardedAdsEnabled && config.isRewardedConfigured {
            RewardedAdService.shared.preloadAll()
        }
    }

    func preloadSplashAd(isPro: Bool) {
        guard isInitialized, config.isSplashConfigured, isSplashAdsEnabled, !isPro, !currentSessionAdsSuppressed else {
            return
        }
        #if canImport(AnyThinkSplash)
        guard !ATAdManager.shared().splashReady(forPlacementID: config.splashPlacementId) else { return }
        let timeoutSec = max(1.0, Double(config.splashTimeoutMillis) / 1000.0)
        emitLifecycle(AdLifecycleEvent(
            eventName: AnalyticsEventName.adRequest,
            adFormat: "splash",
            placementId: config.splashPlacementId
        ))
        ATAdManager.shared().loadAD(
            withPlacementID: config.splashPlacementId,
            extra: [kATSplashExtraTolerateTimeoutKey: timeoutSec],
            delegate: self
        )
        #endif
    }

    func isSplashReady() -> Bool {
        #if canImport(AnyThinkSplash)
        guard isInitialized, config.isSplashConfigured else { return false }
        return ATAdManager.shared().splashReady(forPlacementID: config.splashPlacementId)
        #else
        return false
        #endif
    }

    func applyConsentState(_ consent: UmpConsentState) {
        AnalyticsService.shared.updateConsent(consent)
        AdjustAttributionManager.shared.updateConsent(consent)
        #if canImport(AnyThinkSDK)
        ATAPI.sharedInstance().setDataConsentSet(
            consent.adPersonalizationGranted ? .personalized : .nonpersonalized,
            consentString: [:]
        )
        #endif
    }

    @discardableResult
    private func initializeSdkIfNeeded(personalizedAllowed: Bool) -> Bool {
        guard config.isSdkConfigured else { return false }
        if isInitialized { return true }
        #if canImport(AnyThinkSDK)
        #if DEBUG
        ATAPI.setLogEnabled(true)
        #else
        ATAPI.setLogEnabled(config.enableNetworkLogDebug)
        #endif
        ATAPI.sharedInstance().setDataConsentSet(
            personalizedAllowed ? .personalized : .nonpersonalized,
            consentString: [:]
        )
        do {
            try ATAPI.sharedInstance().start(withAppID: config.appId, appKey: config.appKey)
            isInitialized = true
            return true
        } catch {
            return false
        }
        #else
        return false
        #endif
    }

    private func presentColdStartSplash() async {
        #if canImport(AnyThinkSplash)
        guard isInitialized, config.isSplashConfigured, isSplashAdsEnabled else { return }
        if ATAdManager.shared().splashReady(forPlacementID: config.splashPlacementId) {
            presentReadySplashInternal()
            return
        }
        let timeoutSec = max(1.0, Double(config.splashTimeoutMillis) / 1000.0)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            splashCompletion = { continuation.resume() }
            splashTimeoutTask?.cancel()
            splashTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(timeoutSec))
                self?.finishSplashFlow()
            }
            emitLifecycle(AdLifecycleEvent(
                eventName: AnalyticsEventName.adRequest,
                adFormat: "splash",
                placementId: config.splashPlacementId
            ))
            ATAdManager.shared().loadAD(
                withPlacementID: config.splashPlacementId,
                extra: [kATSplashExtraTolerateTimeoutKey: timeoutSec],
                delegate: self
            )
        }
        #endif
    }

    private func presentHotStartSplash() {
        #if canImport(AnyThinkSplash)
        guard isSplashReady() else { return }
        presentReadySplashInternal()
        #endif
    }

    private func presentReadySplashInternal() {
        #if canImport(AnyThinkSplash)
        guard let window = Self.keyWindow(),
              let rootVC = Self.topViewController(),
              ATAdManager.shared().splashReady(forPlacementID: config.splashPlacementId) else {
            finishSplashFlow()
            return
        }
        setAdPresentationActive(true)
        let showConfig = ATShowConfig(scene: "app_splash", showCustomExt: nil)
        ATAdManager.shared().showSplash(
            withPlacementID: config.splashPlacementId,
            config: showConfig,
            window: window,
            in: rootVC,
            extra: nil,
            delegate: self
        )
        #else
        finishSplashFlow()
        #endif
    }

    private func finishSplashFlow() {
        splashTimeoutTask?.cancel()
        splashTimeoutTask = nil
        if let done = splashCompletion {
            splashCompletion = nil
            done()
        }
    }

    func emitLifecycle(_ event: AdLifecycleEvent) {
        if event.eventName == AnalyticsEventName.adImpression {
            lastShownAd = (
                networkName: event.networkName,
                placementId: event.placementId,
                adFormat: event.adFormat
            )
        }
        AnalyticsService.shared.trackAdLifecycle(event)
    }

    func emitRevenue(_ event: AdRevenueEvent) {
        AdjustAttributionManager.shared.trackTopOnAdRevenue(event)
        AnalyticsService.shared.trackAdRevenue(event)
    }

    static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?
            .windows
            .first(where: \.isKeyWindow)
            ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first
    }

    static func topViewController() -> UIViewController? {
        var current = keyWindow()?.rootViewController
        while let presented = current?.presentedViewController {
            current = presented
        }
        return current
    }

    static func revenueEvent(from extra: [AnyHashable: Any], placementId: String, format: String) -> AdRevenueEvent? {
        let rawRev = (extra["publisher_revenue"] as? NSNumber)?.doubleValue
            ?? (extra["revenue"] as? NSNumber)?.doubleValue
            ?? 0
        guard rawRev > 0 else { return nil }
        let currency = (extra["currency"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "USD"
        let network = (extra["network_name"] as? String)
            ?? (extra["adsource_name"] as? String)
            ?? "unknown"
        let unit = (extra["adunit_name"] as? String) ?? ""
        return AdRevenueEvent(
            revenue: rawRev,
            currency: currency.isEmpty ? "USD" : currency,
            adSource: network,
            adUnitName: unit,
            placementId: placementId,
            adFormat: format
        )
    }
}

#if canImport(AnyThinkSplash)
extension TopOnAdManager: ATSplashDelegate {
    nonisolated func didFinishLoadingAD(withPlacementID placementID: String) {
        Task { @MainActor in
            emitLifecycle(AdLifecycleEvent(eventName: AnalyticsEventName.adLoaded, adFormat: "splash", placementId: placementID))
            if splashCompletion != nil {
                splashTimeoutTask?.cancel()
                presentReadySplashInternal()
            }
        }
    }

    nonisolated func didFailToLoadAD(withPlacementID placementID: String, error: Error) {
        Task { @MainActor in
            emitLifecycle(AdLifecycleEvent(
                eventName: AnalyticsEventName.adLoadFailed,
                adFormat: "splash",
                placementId: placementID,
                errorCode: String((error as NSError).code)
            ))
            finishSplashFlow()
        }
    }

    nonisolated func splashDidShow(forPlacementID placementID: String, extra: [AnyHashable: Any]) {
        Task { @MainActor in
            lastSplashShownAt = Date()
            lastBackgroundedAt = nil
            let net = (extra["network_name"] as? String) ?? ""
            emitLifecycle(AdLifecycleEvent(
                eventName: AnalyticsEventName.adImpression,
                adFormat: "splash",
                placementId: placementID,
                networkName: net
            ))
            if let rev = Self.revenueEvent(from: extra, placementId: placementID, format: "splash") {
                emitRevenue(rev)
            }
        }
    }

    nonisolated func splashDidClick(forPlacementID placementID: String, extra: [AnyHashable: Any]) {
        Task { @MainActor in
            emitLifecycle(AdLifecycleEvent(
                eventName: AnalyticsEventName.adClick,
                adFormat: "splash",
                placementId: placementID,
                networkName: (extra["network_name"] as? String) ?? ""
            ))
        }
    }

    nonisolated func splashDidClose(forPlacementID placementID: String, extra: [AnyHashable: Any]) {
        Task { @MainActor in
            setAdPresentationActive(false)
            finishSplashFlow()
            preloadSplashAd(isPro: isCachedProUser())
        }
    }

    nonisolated func splashDidShowFailed(forPlacementID placementID: String, error: Error, extra: [AnyHashable: Any]) {
        Task { @MainActor in
            setAdPresentationActive(false)
            finishSplashFlow()
        }
    }
}
#endif

// MARK: - Interstitial Manager (Exact 5 Scenarios Parity with Android)

@MainActor
final class TopOnInterstitialAdManager: NSObject {
    static let shared = TopOnInterstitialAdManager()

    private let defaults = UserDefaults.standard
    private var isLoading = false
    private var retryAttempt = 0
    private var lastShownAt: Date?
    private var activeScenario = ""
    private var retryTask: Task<Void, Never>?

    private override init() {
        super.init()
    }

    func preload(isPro: Bool) {
        let manager = TopOnAdManager.shared
        guard !isPro, manager.isInitialized, manager.config.isInterstitialConfigured, manager.isInterstitialAdsEnabled else {
            return
        }
        #if canImport(AnyThinkInterstitial)
        let placementID = manager.config.interstitialPlacementId
        if ATAdManager.shared().interstitialReady(forPlacementID: placementID) || isLoading { return }
        retryTask?.cancel()
        retryAttempt = 0
        loadInternal(placementID: placementID)
        #endif
    }

    @discardableResult
    func showIfReady(
        scenario: String,
        isPro: Bool,
        isBlocked: Bool = false,
        bypassCooldown: Bool = false,
        now: Date = Date()
    ) -> Bool {
        let manager = TopOnAdManager.shared
        guard !isPro, !isBlocked, !manager.isFullscreenAdsSuppressedForCurrentSession,
              manager.isInitialized, manager.config.isInterstitialConfigured,
              manager.isInterstitialAdsEnabled, !manager.hasActiveAdPresentation else {
            return false
        }

        let dailyCap = manager.effectiveInterstitialDailyCap
        if dailyCap <= 0 || shownCountToday(now: now) >= dailyCap {
            return false
        }

        let cooldown = manager.effectiveInterstitialCooldownSeconds
        if !bypassCooldown, let lastShownAt, now.timeIntervalSince(lastShownAt) < cooldown {
            return false
        }

        #if canImport(AnyThinkInterstitial)
        let placementID = manager.config.interstitialPlacementId
        guard ATAdManager.shared().interstitialReady(forPlacementID: placementID),
              let hostVC = TopOnAdManager.topViewController() else {
            preload(isPro: isPro)
            return false
        }
        activeScenario = scenario
        manager.setAdPresentationActive(true)
        ATAdManager.shared().entryInterstitialScenario(withPlacementID: placementID, scene: scenario)
        let showConfig = ATShowConfig(scene: scenario, showCustomExt: nil)
        ATAdManager.shared().showInterstitial(
            withPlacementID: placementID,
            showConfig: showConfig,
            in: hostVC,
            delegate: self
        )
        return true
        #else
        return false
        #endif
    }

    private func shownCountToday(now: Date) -> Int {
        defaults.integer(forKey: dailyCountKey(now: now))
    }

    private func incrementShownCountToday(now: Date) {
        let key = dailyCountKey(now: now)
        defaults.set(defaults.integer(forKey: key) + 1, forKey: key)
    }

    private func dailyCountKey(now: Date) -> String {
        "peel.ios.interstitial.shown.\(DateKeys.day(now, timeZone: .current))"
    }

    private func loadInternal(placementID: String) {
        #if canImport(AnyThinkInterstitial)
        isLoading = true
        TopOnAdManager.shared.emitLifecycle(AdLifecycleEvent(
            eventName: AnalyticsEventName.adRequest,
            adFormat: "interstitial",
            placementId: placementID
        ))
        ATAdManager.shared().loadAD(withPlacementID: placementID, extra: [:], delegate: self)
        #endif
    }

    private func scheduleRetry(placementID: String) {
        retryTask?.cancel()
        let delaySec = min(64.0, pow(2.0, Double(min(retryAttempt, 6))))
        retryAttempt += 1
        retryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delaySec))
            guard let self, !Task.isCancelled else { return }
            self.loadInternal(placementID: placementID)
        }
    }
}

#if canImport(AnyThinkInterstitial)
extension TopOnInterstitialAdManager: ATInterstitialDelegate {
    nonisolated func didFinishLoadingAD(withPlacementID placementID: String) {
        Task { @MainActor in
            isLoading = false
            retryAttempt = 0
            TopOnAdManager.shared.emitLifecycle(AdLifecycleEvent(
                eventName: AnalyticsEventName.adLoaded,
                adFormat: "interstitial",
                placementId: placementID
            ))
        }
    }

    nonisolated func didFailToLoadAD(withPlacementID placementID: String, error: Error) {
        Task { @MainActor in
            isLoading = false
            TopOnAdManager.shared.emitLifecycle(AdLifecycleEvent(
                eventName: AnalyticsEventName.adLoadFailed,
                adFormat: "interstitial",
                placementId: placementID,
                errorCode: String((error as NSError).code)
            ))
            scheduleRetry(placementID: placementID)
        }
    }

    nonisolated func interstitialDidShow(forPlacementID placementID: String, extra: [AnyHashable: Any]) {
        Task { @MainActor in
            let now = Date()
            lastShownAt = now
            incrementShownCountToday(now: now)
            TopOnAdManager.shared.emitLifecycle(AdLifecycleEvent(
                eventName: AnalyticsEventName.adImpression,
                adFormat: "interstitial",
                placementId: placementID,
                scenario: activeScenario,
                networkName: (extra["network_name"] as? String) ?? ""
            ))
            if let rev = TopOnAdManager.revenueEvent(from: extra, placementId: placementID, format: "interstitial") {
                TopOnAdManager.shared.emitRevenue(rev)
            }
        }
    }

    nonisolated func interstitialDidClick(forPlacementID placementID: String, extra: [AnyHashable: Any]) {
        Task { @MainActor in
            TopOnAdManager.shared.emitLifecycle(AdLifecycleEvent(
                eventName: AnalyticsEventName.adClick,
                adFormat: "interstitial",
                placementId: placementID,
                scenario: activeScenario,
                networkName: (extra["network_name"] as? String) ?? ""
            ))
        }
    }

    nonisolated func interstitialDidClose(forPlacementID placementID: String, extra: [AnyHashable: Any]) {
        Task { @MainActor in
            TopOnAdManager.shared.setAdPresentationActive(false)
            activeScenario = ""
            preload(isPro: TopOnAdManager.shared.isCachedProUser())
        }
    }

    nonisolated func interstitialFailedToShow(forPlacementID placementID: String, error: Error, extra: [AnyHashable: Any]) {
        Task { @MainActor in
            TopOnAdManager.shared.setAdPresentationActive(false)
            activeScenario = ""
            preload(isPro: TopOnAdManager.shared.isCachedProUser())
        }
    }
}
#endif

// MARK: - Rewarded Video Provider (3 Placements Parity with Android)

@MainActor
final class TopOnRewardedAdProvider: NSObject, RewardedAdProvider {
    private unowned let adManager: TopOnAdManager
    private var pendingContinuation: CheckedContinuation<Bool, Never>?
    private var presentationTimeoutTask: Task<Void, Never>?
    private var rewardEarnedForCurrentShow = false
    private var activePlacement: RewardedAdPlacement?

    init(adManager: TopOnAdManager) {
        self.adManager = adManager
        super.init()
    }

    func isReady(for placement: RewardedAdPlacement) -> Bool {
        #if canImport(AnyThinkRewardedVideo)
        guard adManager.isInitialized,
              adManager.isRewardedAdsEnabled,
              let placementID = adManager.config.rewardedPlacementId(for: placement) else {
            return false
        }
        return ATAdManager.shared().rewardedVideoReady(forPlacementID: placementID)
        #else
        return false
        #endif
    }

    func preload(placement: RewardedAdPlacement) {
        #if canImport(AnyThinkRewardedVideo)
        guard adManager.isInitialized,
              adManager.isRewardedAdsEnabled,
              let placementID = adManager.config.rewardedPlacementId(for: placement) else {
            return
        }
        guard !ATAdManager.shared().rewardedVideoReady(forPlacementID: placementID) else {
            RewardedAdService.shared.notifyReadinessChanged()
            return
        }
        adManager.emitLifecycle(AdLifecycleEvent(
            eventName: AnalyticsEventName.adRequest,
            adFormat: "rewarded",
            placementId: placementID,
            scenario: placement.rawValue
        ))
        ATAdManager.shared().loadAD(withPlacementID: placementID, extra: [:], delegate: self)
        #endif
    }

    func present(placement: RewardedAdPlacement) async -> Bool {
        #if canImport(AnyThinkRewardedVideo)
        guard adManager.isInitialized,
              adManager.isRewardedAdsEnabled,
              !adManager.hasActiveAdPresentation,
              let placementID = adManager.config.rewardedPlacementId(for: placement),
              ATAdManager.shared().rewardedVideoReady(forPlacementID: placementID),
              let hostVC = TopOnAdManager.topViewController() else {
            preload(placement: placement)
            return false
        }
        rewardEarnedForCurrentShow = false
        activePlacement = placement
        adManager.setAdPresentationActive(true)
        return await withCheckedContinuation { continuation in
            pendingContinuation = continuation
            presentationTimeoutTask?.cancel()
            presentationTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(60))
                guard let self, !Task.isCancelled, self.pendingContinuation != nil else { return }
                self.completePresentation(earned: self.rewardEarnedForCurrentShow)
            }
            ATAdManager.shared().entryRewardedVideoScenario(withPlacementID: placementID, scene: placement.rawValue)
            let showConfig = ATShowConfig(scene: placement.rawValue, showCustomExt: nil)
            ATAdManager.shared().showRewardedVideo(
                withPlacementID: placementID,
                config: showConfig,
                in: hostVC,
                delegate: self
            )
        }
        #else
        return false
        #endif
    }

    private func completePresentation(earned: Bool) {
        presentationTimeoutTask?.cancel()
        presentationTimeoutTask = nil
        adManager.setAdPresentationActive(false)
        let cont = pendingContinuation
        pendingContinuation = nil
        let finishedPlacement = activePlacement
        activePlacement = nil
        rewardEarnedForCurrentShow = false
        cont?.resume(returning: earned)
        if let finishedPlacement {
            preload(placement: finishedPlacement)
        }
    }
}

#if canImport(AnyThinkRewardedVideo)
extension TopOnRewardedAdProvider: ATRewardedVideoDelegate {
    nonisolated func didFinishLoadingAD(withPlacementID placementID: String) {
        Task { @MainActor in
            adManager.emitLifecycle(AdLifecycleEvent(
                eventName: AnalyticsEventName.adLoaded,
                adFormat: "rewarded",
                placementId: placementID
            ))
            RewardedAdService.shared.notifyReadinessChanged()
        }
    }

    nonisolated func didFailToLoadAD(withPlacementID placementID: String, error: Error) {
        Task { @MainActor in
            adManager.emitLifecycle(AdLifecycleEvent(
                eventName: AnalyticsEventName.adLoadFailed,
                adFormat: "rewarded",
                placementId: placementID,
                errorCode: String((error as NSError).code)
            ))
            RewardedAdService.shared.notifyReadinessChanged()
        }
    }

    nonisolated func rewardedVideoDidStartPlaying(forPlacementID placementID: String, extra: [AnyHashable: Any]) {
        Task { @MainActor in
            adManager.emitLifecycle(AdLifecycleEvent(
                eventName: AnalyticsEventName.adImpression,
                adFormat: "rewarded",
                placementId: placementID,
                scenario: activePlacement?.rawValue ?? "",
                networkName: (extra["network_name"] as? String) ?? ""
            ))
            if let rev = TopOnAdManager.revenueEvent(from: extra, placementId: placementID, format: "rewarded") {
                adManager.emitRevenue(rev)
            }
        }
    }

    nonisolated func rewardedVideoDidEndPlaying(forPlacementID placementID: String, extra: [AnyHashable: Any]) {
        // Required by ATRewardedVideoDelegate; reward settlement runs in didRewardSuccess / didClose.
    }

    nonisolated func rewardedVideoDidClick(forPlacementID placementID: String, extra: [AnyHashable: Any]) {
        Task { @MainActor in
            adManager.emitLifecycle(AdLifecycleEvent(
                eventName: AnalyticsEventName.adClick,
                adFormat: "rewarded",
                placementId: placementID,
                scenario: activePlacement?.rawValue ?? "",
                networkName: (extra["network_name"] as? String) ?? ""
            ))
        }
    }

    nonisolated func rewardedVideoDidRewardSuccess(forPlacemenID placementID: String, extra: [AnyHashable: Any]) {
        Task { @MainActor in
            rewardEarnedForCurrentShow = true
        }
    }

    nonisolated func rewardedVideoDidClose(forPlacementID placementID: String, rewarded: Bool, extra: [AnyHashable: Any]) {
        Task { @MainActor in
            completePresentation(earned: rewarded || rewardEarnedForCurrentShow)
        }
    }

    nonisolated func rewardedVideoDidFailToPlay(forPlacementID placementID: String, error: Error, extra: [AnyHashable: Any]) {
        Task { @MainActor in
            completePresentation(earned: false)
        }
    }
}
#endif
