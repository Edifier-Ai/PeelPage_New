import Foundation
import Observation
import PenguinCore

/// Pluggable Rewarded Ad SDK adapter (e.g., AdMob, AppLovin MAX, Unity LevelPlay).
/// Register at app launch via `RewardedAdService.shared.configure(provider:)`.
@MainActor
protocol RewardedAdProvider: AnyObject {
    func isReady(for placement: RewardedAdPlacement) -> Bool
    func preload(placement: RewardedAdPlacement)
    func present(placement: RewardedAdPlacement) async -> Bool
}

extension RewardedAdProvider {
    func preload(placement: RewardedAdPlacement) {}
}

enum RewardedAdPlacement: String, CaseIterable, Sendable {
    /// Top slot in the Cottage Feed Drawer: free daily treat (+12 fullness, +8 XP; Pro +12 XP).
    case dailyFreeTreat = "daily_free_treat"
    /// Fish shortfall replenishment sheet: +15 fish grant once per day.
    case fishShortfallTopUp = "fish_shortfall_topup"
    /// Bond Level-Up celebration card: doubles the level-up fish gift (+15 -> +30 fish).
    case levelUpDoubleGift = "level_up_double_gift"

    var dailyLimit: Int? {
        switch self {
        case .dailyFreeTreat:
            return 1
        case .fishShortfallTopUp:
            return 1
        case .levelUpDoubleGift:
            return nil
        }
    }

    static let freeTreatHungerGain = 12
    static let freeTreatAffectionGain = 8
    static let proFreeTreatBonusAffectionGain = 4
    static let shortfallFishGrant = 15

    static func freeTreatAffectionGain(isPro: Bool) -> Int {
        freeTreatAffectionGain + (isPro ? proFreeTreatBonusAffectionGain : 0)
    }
}

enum RewardedAdOutcome: Equatable, Sendable {
    case rewarded(viaProBypass: Bool)
    case dailyLimitReached
    case adUnavailable
    case dismissedOrFailed
}

@MainActor
@Observable
final class RewardedAdService {
    static let shared = RewardedAdService()

    private(set) var activePlacement: RewardedAdPlacement?
    private(set) var preparationProgress: Double = 0
    private(set) var snapshot: Int = 0
    private(set) var isAdSDKIntegrated: Bool = false

    @ObservationIgnored private var provider: RewardedAdProvider?
    @ObservationIgnored var isRewardedAdsEnabledProvider: () -> Bool = { true }
    #if DEBUG
    @ObservationIgnored var allowDebugPlaceholder: Bool = true
    #else
    @ObservationIgnored var allowDebugPlaceholder: Bool = false
    #endif
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let keyPrefix = "peel.rewardedAd.daily."

    private init() {}

    func configure(provider: RewardedAdProvider?) {
        self.provider = provider
        self.isAdSDKIntegrated = provider != nil
        if let provider {
            for placement in RewardedAdPlacement.allCases {
                provider.preload(placement: placement)
            }
        }
        snapshot += 1
    }

    func preloadAll() {
        guard let provider else { return }
        for placement in RewardedAdPlacement.allCases {
            provider.preload(placement: placement)
        }
    }

    func preload(placement: RewardedAdPlacement) {
        provider?.preload(placement: placement)
    }

    func notifyReadinessChanged() {
        snapshot += 1
    }

    var isPresenting: Bool {
        activePlacement != nil
    }

    func shouldDisplayPlacement(isPro: Bool) -> Bool {
        let _ = snapshot
        if isPro { return true }
        guard isRewardedAdsEnabledProvider() else { return false }
        return isAdSDKIntegrated || allowDebugPlaceholder
    }

    func isPlacementReady(for placement: RewardedAdPlacement, isPro: Bool) -> Bool {
        let _ = snapshot
        if isPro { return true }
        guard isRewardedAdsEnabledProvider() else { return false }
        if let provider { return provider.isReady(for: placement) }
        return allowDebugPlaceholder
    }

    func usedCountToday(
        for placement: RewardedAdPlacement,
        userID: String = "",
        now: Date = Date()
    ) -> Int {
        let _ = snapshot
        let dayKey = DateKeys.day(now, timeZone: .current)
        return max(0, defaults.integer(forKey: storageKey(for: placement, dayKey: dayKey, userID: userID)))
    }

    func remainingToday(
        for placement: RewardedAdPlacement,
        userID: String = "",
        now: Date = Date()
    ) -> Int? {
        guard let limit = placement.dailyLimit else { return nil }
        return max(0, limit - usedCountToday(for: placement, userID: userID, now: now))
    }

    func canClaimToday(
        for placement: RewardedAdPlacement,
        userID: String = "",
        now: Date = Date()
    ) -> Bool {
        guard let remaining = remainingToday(for: placement, userID: userID, now: now) else { return true }
        return remaining > 0
    }

    func requestReward(
        for placement: RewardedAdPlacement,
        isPro: Bool,
        userID: String = "",
        now: Date = Date()
    ) async -> RewardedAdOutcome {
        guard activePlacement == nil else { return .dismissedOrFailed }
        guard canClaimToday(for: placement, userID: userID, now: now) else { return .dailyLimitReached }

        if isPro {
            incrementCountToday(for: placement, userID: userID, now: now)
            AnalyticsService.shared.track(
                AnalyticsEventName.rewardedBenefitClaim,
                properties: [
                    AnalyticsParamKey.placement: placement.rawValue,
                    AnalyticsParamKey.viaProBypass: "true"
                ]
            )
            return .rewarded(viaProBypass: true)
        }

        guard isPlacementReady(for: placement, isPro: false) else {
            return .adUnavailable
        }

        activePlacement = placement
        preparationProgress = 0.25
        snapshot += 1
        PeelHaptics.selection()
        defer {
            activePlacement = nil
            preparationProgress = 0
            snapshot += 1
        }

        let completed = await presentPlatformRewardedAd(for: placement)
        guard completed else {
            return .dismissedOrFailed
        }

        incrementCountToday(for: placement, userID: userID, now: now)
        AnalyticsService.shared.track(
            AnalyticsEventName.rewardedBenefitClaim,
            properties: [
                AnalyticsParamKey.placement: placement.rawValue,
                AnalyticsParamKey.viaProBypass: "false"
            ]
        )
        return .rewarded(viaProBypass: false)
    }

    private func presentPlatformRewardedAd(for placement: RewardedAdPlacement) async -> Bool {
        if let provider {
            let completed = await provider.present(placement: placement)
            provider.preload(placement: placement)
            return completed
        }
        guard allowDebugPlaceholder else { return false }
        try? await Task.sleep(for: .milliseconds(160))
        guard !Task.isCancelled else { return false }
        preparationProgress = 0.75
        snapshot += 1
        try? await Task.sleep(for: .milliseconds(160))
        guard !Task.isCancelled else { return false }
        preparationProgress = 1.0
        return true
    }

    private func incrementCountToday(for placement: RewardedAdPlacement, userID: String, now: Date) {
        let dayKey = DateKeys.day(now, timeZone: .current)
        let key = storageKey(for: placement, dayKey: dayKey, userID: userID)
        let next = max(0, defaults.integer(forKey: key)) + 1
        defaults.set(next, forKey: key)
        snapshot += 1
    }

    private func storageKey(for placement: RewardedAdPlacement, dayKey: String, userID: String) -> String {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "\(keyPrefix)\(placement.rawValue).\(dayKey)"
        }
        return "\(keyPrefix)\(trimmed).\(placement.rawValue).\(dayKey)"
    }
}
