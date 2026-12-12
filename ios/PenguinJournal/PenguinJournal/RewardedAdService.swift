import Foundation
import Observation
import PenguinCore

/// Centralized Rewarded Ad placements across PeelPage.
/// Currently operates in placeholder mode so all UI, Pro-bypass, daily caps, and rewards
/// run end-to-end without a third-party Ad SDK.
///
/// When integrating a real Ad SDK (e.g., Google Mobile Ads / AdMob, AppLovin MAX, Unity LevelPlay):
/// implement `presentPlatformRewardedAd(for:)` below using the placement's ad unit ID.
enum RewardedAdPlacement: String, CaseIterable, Sendable {
    /// Top slot in the Cottage Feed Drawer: free daily treat (+25 fullness, +15 XP).
    case dailyFreeTreat = "daily_free_treat"
    /// Fish shortfall replenishment sheet: instant +20 fish grant to complete a purchase/feed.
    case fishShortfallTopUp = "fish_shortfall_topup"
    /// Bond Level-Up celebration card: doubles the level-up fish gift (+15 -> +30 fish).
    case levelUpDoubleGift = "level_up_double_gift"

    var dailyLimit: Int? {
        switch self {
        case .dailyFreeTreat:
            return 2
        case .fishShortfallTopUp:
            return 3
        case .levelUpDoubleGift:
            return nil
        }
    }

    static let freeTreatHungerGain = 25
    static let freeTreatAffectionGain = 15
    static let shortfallFishGrant = 20
}

enum RewardedAdOutcome: Equatable, Sendable {
    case rewarded(viaProBypass: Bool)
    case dailyLimitReached
    case dismissedOrFailed
}

@MainActor
@Observable
final class RewardedAdService {
    static let shared = RewardedAdService()
    static let isAdSDKIntegrated = false

    private(set) var activePlacement: RewardedAdPlacement?
    private(set) var preparationProgress: Double = 0
    private(set) var snapshot: Int = 0

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let keyPrefix = "peel.rewardedAd.daily."

    private init() {}

    var isPresenting: Bool {
        activePlacement != nil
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

    /// Presents a rewarded ad for free users, or grants instantly with zero ad for Pro subscribers.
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

    // MARK: - Ad SDK Integration Hook (Placeholder)

    private func presentPlatformRewardedAd(for placement: RewardedAdPlacement) async -> Bool {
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
