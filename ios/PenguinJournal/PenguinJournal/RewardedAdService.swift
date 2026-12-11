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

    private(set) var activePlacement: RewardedAdPlacement?
    private(set) var snapshot: Int = 0

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let keyPrefix = "peel.rewardedAd.daily."

    private init() {}

    var isPresenting: Bool {
        activePlacement != nil
    }

    func usedCountToday(for placement: RewardedAdPlacement, now: Date = Date()) -> Int {
        let _ = snapshot
        let dayKey = DateKeys.day(now, timeZone: .current)
        return max(0, defaults.integer(forKey: storageKey(for: placement, dayKey: dayKey)))
    }

    func remainingToday(for placement: RewardedAdPlacement, now: Date = Date()) -> Int? {
        guard let limit = placement.dailyLimit else { return nil }
        return max(0, limit - usedCountToday(for: placement, now: now))
    }

    func canClaimToday(for placement: RewardedAdPlacement, now: Date = Date()) -> Bool {
        guard let remaining = remainingToday(for: placement, now: now) else { return true }
        return remaining > 0
    }

    /// Presents a rewarded ad for free users, or grants instantly with zero ad for Pro subscribers.
    func requestReward(
        for placement: RewardedAdPlacement,
        isPro: Bool,
        now: Date = Date()
    ) async -> RewardedAdOutcome {
        guard activePlacement == nil else { return .dismissedOrFailed }
        guard canClaimToday(for: placement, now: now) else { return .dailyLimitReached }

        if isPro {
            incrementCountToday(for: placement, now: now)
            return .rewarded(viaProBypass: true)
        }

        activePlacement = placement
        defer { activePlacement = nil }

        let completed = await presentPlatformRewardedAd(for: placement)
        guard completed else {
            return .dismissedOrFailed
        }

        incrementCountToday(for: placement, now: now)
        return .rewarded(viaProBypass: false)
    }

    // MARK: - Ad SDK Integration Hook (Placeholder)

    /// TODO: Replace this placeholder with real Rewarded Video SDK presentation when SDK is provided.
    /// Map `placement` to its ad unit ID:
    /// - `.dailyFreeTreat`     -> Rewarded Ad Unit for Daily Free Penguin Snack
    /// - `.fishShortfallTopUp` -> Rewarded Ad Unit for +20 Fish Shortfall Top-Up
    /// - `.levelUpDoubleGift`  -> Rewarded Ad Unit for 2x Level-Up Fish Gift
    /// Return `true` only inside the SDK's `userDidEarnReward` completion callback.
    private func presentPlatformRewardedAd(for placement: RewardedAdPlacement) async -> Bool {
        try? await Task.sleep(for: .milliseconds(850))
        return !Task.isCancelled
    }

    private func incrementCountToday(for placement: RewardedAdPlacement, now: Date) {
        let dayKey = DateKeys.day(now, timeZone: .current)
        let key = storageKey(for: placement, dayKey: dayKey)
        let next = max(0, defaults.integer(forKey: key)) + 1
        defaults.set(next, forKey: key)
        snapshot += 1
    }

    private func storageKey(for placement: RewardedAdPlacement, dayKey: String) -> String {
        "\(keyPrefix)\(placement.rawValue).\(dayKey)"
    }
}
