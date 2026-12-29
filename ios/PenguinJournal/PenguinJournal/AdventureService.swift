import Foundation
import PenguinCore
import UserNotifications

@MainActor
enum AdventureService {
    static var notificationHook: ((Date, String, String) -> Void)?

    static func startAdventure(landmark: AntarcticaLandmark, app: AppModel) {
        guard app.penguin.state.adventure == nil || app.penguin.state.adventure?.claimed == true else { return }
        guard let adventure = AdventureEngine.start(destinationID: landmark.id, isPro: app.commerce.isPro) else { return }
        app.penguin.state.adventure = adventure
        app.penguin.save()
        AnalyticsService.shared.track(
            AnalyticsEventName.adventureStart,
            properties: [
                AnalyticsParamKey.landmarkID: landmark.id,
                AnalyticsParamKey.isPro: app.commerce.isPro ? "true" : "false"
            ]
        )

        let title = app.text("world.map.ready")
        let body = app.text(landmark.titleKey)
        if let hook = notificationHook {
            hook(adventure.returnsAt, title, body)
        } else {
            let explicitToggle = UserDefaults.standard.object(forKey: "peel.notify.adventure") as? Bool
            let isAdventureNotifyEnabled = explicitToggle ?? NotificationScheduler.shared.adventureEnabled
            if isAdventureNotifyEnabled {
                let destinationTitle = app.text(landmark.titleKey)
                let penguinName = app.penguin.displayName
                let languageCode = app.languageCode
                let quietMode = app.penguin.state.quietMode
                let returnsAt = adventure.returnsAt
                Task { @MainActor in
                    await NotificationScheduler.shared.scheduleAdventureReturn(
                        destinationTitle: destinationTitle,
                        returnsAt: returnsAt,
                        penguinName: penguinName,
                        languageCode: languageCode,
                        quietMode: quietMode
                    )
                }
            }
        }
    }

    static func claimAdventure(app: AppModel) async -> (landmark: AntarcticaLandmark, fish: Int)? {
        guard var adventure = app.penguin.state.adventure,
              AdventureEngine.isReadyToClaim(adventure: adventure),
              let landmark = AdventureCatalog.landmark(id: adventure.destinationID) else {
            return nil
        }

        let ref = "adv:\(adventure.destinationID):seed:\(adventure.seed)"
        let rewardAmount = AdventureEngine.rewardFishRange(seed: adventure.seed, isPro: app.commerce.isPro)
        let grant = await app.commerce.claimReward(reason: "adventure_return", ref: ref, customAmount: rewardAmount)

        adventure.claimed = true
        app.penguin.state.adventure = nil
        let postcardCount = AdventureEngine.postcardsCount(isPro: app.commerce.isPro)
        for _ in 0..<postcardCount {
            app.penguin.state.postcards.append(landmark.id)
        }
        app.penguin.save()

        NotificationScheduler.shared.cancelAdventureReturn()
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [NotificationScheduler.adventureReturnID, "peel.adventure.return"]
        )
        let fishDelta = grant?.delta ?? 0
        AnalyticsService.shared.track(
            AnalyticsEventName.adventureClaim,
            properties: [
                AnalyticsParamKey.landmarkID: landmark.id,
                AnalyticsParamKey.fishEarned: "\(fishDelta)"
            ]
        )
        return (landmark, fishDelta)
    }
}
