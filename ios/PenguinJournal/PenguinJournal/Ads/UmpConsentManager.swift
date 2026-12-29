import AppTrackingTransparency
import Foundation
import UIKit
#if canImport(UserMessagingPlatform)
import UserMessagingPlatform
#endif

struct UmpConsentState: Equatable, Sendable {
    var canRequestAds: Bool
    var isInEea: Bool
    var adStorageGranted: Bool
    var adUserDataGranted: Bool
    var adPersonalizationGranted: Bool
    var attAuthorized: Bool

    static let restricted = UmpConsentState(
        canRequestAds: false,
        isInEea: false,
        adStorageGranted: false,
        adUserDataGranted: false,
        adPersonalizationGranted: false,
        attAuthorized: false
    )

    static func unrestricted(attAuthorized: Bool) -> UmpConsentState {
        UmpConsentState(
            canRequestAds: true,
            isInEea: false,
            adStorageGranted: true,
            adUserDataGranted: attAuthorized,
            adPersonalizationGranted: attAuthorized,
            attAuthorized: attAuthorized
        )
    }

    static func evaluate(
        enabled: Bool,
        canRequestAds: Bool,
        gdprApplies: Int,
        purposeConsents: String,
        attAuthorized: Bool
    ) -> UmpConsentState {
        guard enabled else {
            return unrestricted(attAuthorized: attAuthorized)
        }
        let isEea = gdprApplies == 1
        guard canRequestAds else {
            return UmpConsentState(
                canRequestAds: false,
                isInEea: isEea,
                adStorageGranted: false,
                adUserDataGranted: false,
                adPersonalizationGranted: false,
                attAuthorized: attAuthorized
            )
        }
        if !isEea {
            return UmpConsentState(
                canRequestAds: true,
                isInEea: false,
                adStorageGranted: true,
                adUserDataGranted: attAuthorized,
                adPersonalizationGranted: attAuthorized,
                attAuthorized: attAuthorized
            )
        }
        func hasPurpose(_ oneBasedIndex: Int) -> Bool {
            guard oneBasedIndex >= 1, purposeConsents.count >= oneBasedIndex else { return false }
            let idx = purposeConsents.index(purposeConsents.startIndex, offsetBy: oneBasedIndex - 1)
            return purposeConsents[idx] == "1"
        }
        // IAB TCF v2.2: Purpose 1 = Storage, Purposes 3+4 = Personalized Ads, Purpose 7 = Measurement.
        let p1 = hasPurpose(1)
        let p3 = hasPurpose(3)
        let p4 = hasPurpose(4)
        let p7 = hasPurpose(7)
        return UmpConsentState(
            canRequestAds: true,
            isInEea: true,
            adStorageGranted: p1,
            adUserDataGranted: p1 && p7 && attAuthorized,
            adPersonalizationGranted: p1 && p3 && p4 && attAuthorized,
            attAuthorized: attAuthorized
        )
    }
}

@MainActor
@Observable
final class UmpConsentManager {
    static let shared = UmpConsentManager()

    private(set) var isPrivacyOptionsRequired = false
    private(set) var currentState: UmpConsentState = .restricted

    @ObservationIgnored var onConsentStateUpdated: ((UmpConsentState) -> Void)?
    @ObservationIgnored private var isEnabled = true
    @ObservationIgnored private var isAttPromptEnabled = true

    private static let keyGdprApplies = "IABTCF_gdprApplies"
    private static let keyPurposeConsents = "IABTCF_PurposeConsents"

    private init() {}

    func configure(enableUmp: Bool, enableAttPrompt: Bool) {
        isEnabled = enableUmp
        isAttPromptEnabled = enableAttPrompt
        currentState = evaluateCurrentState()
        refreshPrivacyOptionsStatus()
    }

    func evaluateCurrentState() -> UmpConsentState {
        let attGranted = ATTrackingManager.trackingAuthorizationStatus == .authorized
        guard isEnabled else {
            return .unrestricted(attAuthorized: attGranted)
        }
        let defaults = UserDefaults.standard
        let gdprApplies = defaults.object(forKey: Self.keyGdprApplies) as? Int ?? -1
        let purposeConsents = defaults.string(forKey: Self.keyPurposeConsents) ?? ""
        #if canImport(UserMessagingPlatform)
        let canRequest = ConsentInformation.shared.canRequestAds
        #else
        let canRequest = true
        #endif
        return UmpConsentState.evaluate(
            enabled: isEnabled,
            canRequestAds: canRequest,
            gdprApplies: gdprApplies,
            purposeConsents: purposeConsents,
            attAuthorized: attGranted
        )
    }

    func refreshPrivacyOptionsStatus() {
        #if canImport(UserMessagingPlatform)
        isPrivacyOptionsRequired =
            ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        #else
        isPrivacyOptionsRequired = false
        #endif
    }

    func requestConsentAndAttIfRequired(
        from viewController: UIViewController?,
        timeoutSeconds: Double = 3.5
    ) async -> UmpConsentState {
        if isEnabled {
            await runUmpFlow(from: viewController, timeoutSeconds: timeoutSeconds)
        }
        if isAttPromptEnabled && ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
            _ = await ATTrackingManager.requestTrackingAuthorization()
        }
        refreshPrivacyOptionsStatus()
        let state = evaluateCurrentState()
        currentState = state
        onConsentStateUpdated?(state)
        return state
    }

    func showPrivacyOptionsForm(from viewController: UIViewController?) async -> String? {
        #if canImport(UserMessagingPlatform)
        guard let vc = viewController else { return "Unavailable" }
        let errMessage: String? = await withCheckedContinuation { continuation in
            ConsentForm.presentPrivacyOptionsForm(from: vc) { error in
                continuation.resume(returning: error?.localizedDescription)
            }
        }
        refreshPrivacyOptionsStatus()
        let state = evaluateCurrentState()
        currentState = state
        onConsentStateUpdated?(state)
        return errMessage
        #else
        return nil
        #endif
    }

    private func runUmpFlow(from viewController: UIViewController?, timeoutSeconds: Double) async {
        #if canImport(UserMessagingPlatform)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            var resumed = false
            let finish: () -> Void = {
                guard !resumed else { return }
                resumed = true
                continuation.resume()
            }

            let timeoutTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(max(0.5, timeoutSeconds)))
                finish()
            }

            let params = RequestParameters()
            params.isTaggedForUnderAgeOfConsent = false
            ConsentInformation.shared.requestConsentInfoUpdate(with: params) { error in
                Task { @MainActor in
                    if error != nil {
                        timeoutTask.cancel()
                        finish()
                        return
                    }
                    let info = ConsentInformation.shared
                    if info.consentStatus == .required && info.formStatus == .available {
                        // Cancel network timeout once the user is actively interacting with the consent form.
                        timeoutTask.cancel()
                    }
                    ConsentForm.loadAndPresentIfRequired(from: viewController) { _ in
                        Task { @MainActor in
                            timeoutTask.cancel()
                            finish()
                        }
                    }
                }
            }
        }
        #endif
    }
}
