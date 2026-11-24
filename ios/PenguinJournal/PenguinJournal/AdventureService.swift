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

        let title = app.text("world.map.ready")
        let body = app.text(landmark.titleKey)
        if let hook = notificationHook {
            hook(adventure.returnsAt, title, body)
        } else {
            scheduleLocalNotification(at: adventure.returnsAt, title: title, body: body)
        }
    }

    static func claimAdventure(app: AppModel) async -> (landmark: AntarcticaLandmark, fish: Int)? {
        guard var adventure = app.penguin.state.adventure,
              AdventureEngine.isReadyToClaim(adventure: adventure),
              let landmark = AdventureCatalog.landmark(id: adventure.destinationID) else {
            return nil
        }

        let ref = "adv:\(adventure.destinationID):\(adventure.seed)"
        let grant = await app.commerce.claimReward(reason: "adventure_return", ref: ref)

        adventure.claimed = true
        app.penguin.state.adventure = nil
        app.penguin.state.postcards.append(landmark.id)
        app.penguin.save()

        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["peel.adventure.return"])
        return (landmark, grant?.delta ?? 0)
    }

    private static func scheduleLocalNotification(at date: Date, title: String, body: String) {
        let interval = max(5, date.timeIntervalSinceNow)
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(identifier: "peel.adventure.return", content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }
}
