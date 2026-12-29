import Foundation
import PenguinCore
import UserNotifications

@MainActor
@Observable
final class NotificationScheduler {
    static let shared = NotificationScheduler()

    private static let enabledKey = "peel.notif.enabled"
    private static let hourKey = "peel.notif.hour"
    private static let minuteKey = "peel.notif.minute"
    private static let adventureEnabledKey = "peel.notif.adventureEnabled"

    static let dailyReminderID = "peel.notif.daily"
    static let adventureReturnID = "peel.notif.adventure.return"
    static let proExpiry3DayID = "peel.notif.proExpiry.3d"
    static let proExpiry1DayID = "peel.notif.proExpiry.1d"

    var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey) }
    }
    var hour: Int {
        didSet { UserDefaults.standard.set(hour, forKey: Self.hourKey) }
    }
    var minute: Int {
        didSet { UserDefaults.standard.set(minute, forKey: Self.minuteKey) }
    }
    var adventureEnabled: Bool {
        didSet { UserDefaults.standard.set(adventureEnabled, forKey: Self.adventureEnabledKey) }
    }
    private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined

    var reminderDate: Date {
        get {
            var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
            comps.hour = hour
            comps.minute = minute
            return Calendar.current.date(from: comps) ?? Date()
        }
        set {
            let comps = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            hour = comps.hour ?? 20
            minute = comps.minute ?? 0
        }
    }

    private init() {
        let defaults = UserDefaults.standard
        self.isEnabled = defaults.bool(forKey: Self.enabledKey)
        self.hour = defaults.object(forKey: Self.hourKey) as? Int ?? 20
        self.minute = defaults.object(forKey: Self.minuteKey) as? Int ?? 0
        self.adventureEnabled = defaults.object(forKey: Self.adventureEnabledKey) as? Bool ?? true
    }

    func refreshAuthorizationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    func requestAuthorization() async -> Bool {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            await refreshAuthorizationStatus()
            return granted
        } catch {
            await refreshAuthorizationStatus()
            return false
        }
    }

    func setDailyReminder(
        enabled: Bool,
        hour: Int? = nil,
        minute: Int? = nil,
        penguinName: String = "Pip",
        languageCode: String = "en",
        quietMode: Bool = false
    ) async -> Bool {
        if let hour { self.hour = hour }
        if let minute { self.minute = minute }

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.dailyReminderID])

        guard enabled else {
            self.isEnabled = false
            return true
        }

        await refreshAuthorizationStatus()
        var authorized = authorizationStatus == .authorized || authorizationStatus == .provisional
        if authorizationStatus == .notDetermined {
            authorized = await requestAuthorization()
        }
        guard authorized else {
            self.isEnabled = false
            return false
        }

        self.isEnabled = true
        let content = UNMutableNotificationContent()
        let titleTemplate = L10n.text("platform.notif.dailyTitle", language: languageCode)
        let bodyTemplate = L10n.text("platform.notif.dailyBody", language: languageCode)
        content.title = String(format: titleTemplate, locale: Locale(identifier: languageCode), penguinName)
        content.body = String(format: bodyTemplate, locale: Locale(identifier: languageCode), penguinName)
        content.sound = quietMode ? nil : .default

        var dateComponents = DateComponents()
        dateComponents.hour = self.hour
        dateComponents.minute = self.minute

        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        let request = UNNotificationRequest(identifier: Self.dailyReminderID, content: content, trigger: trigger)
        try? await center.add(request)
        return true
    }

    /// Hook for `world` adventure flow: schedules a gentle notification when the penguin returns.
    func scheduleAdventureReturn(
        destinationTitle: String,
        returnsAt: Date,
        penguinName: String = "Pip",
        languageCode: String = "en",
        quietMode: Bool = false
    ) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.adventureReturnID])

        guard adventureEnabled else { return }
        let interval = returnsAt.timeIntervalSinceNow
        guard interval > 5 else { return }

        await refreshAuthorizationStatus()
        guard authorizationStatus == .authorized || authorizationStatus == .provisional else { return }

        let content = UNMutableNotificationContent()
        let titleTemplate = L10n.text("platform.notif.adventureTitle", language: languageCode)
        let bodyTemplate = L10n.text("platform.notif.adventureBody", language: languageCode)
        content.title = String(format: titleTemplate, locale: Locale(identifier: languageCode), penguinName)
        content.body = String(format: bodyTemplate, locale: Locale(identifier: languageCode), penguinName, destinationTitle)
        content.sound = quietMode ? nil : .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(identifier: Self.adventureReturnID, content: content, trigger: trigger)
        try? await center.add(request)
    }

    func cancelAdventureReturn() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.adventureReturnID])
    }

    func syncProExpiryReminders(
        status: ProMembershipStatus,
        languageCode: String,
        quietMode: Bool
    ) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.proExpiry3DayID, Self.proExpiry1DayID])

        guard status.isPro, !status.isLifetime, status.tier != .adminGrant, let expiresAt = status.expiresAt else {
            return
        }
        await refreshAuthorizationStatus()
        guard authorizationStatus == .authorized || authorizationStatus == .provisional else { return }

        let schedules: [(id: String, daysBefore: Int)] = [
            (Self.proExpiry3DayID, 3),
            (Self.proExpiry1DayID, 1)
        ]
        for item in schedules {
            let fireDate = expiresAt.addingTimeInterval(-Double(item.daysBefore) * 86_400.0)
            let interval = fireDate.timeIntervalSinceNow
            guard interval > 60 else { continue }
            let content = UNMutableNotificationContent()
            content.title = L10n.text("android.pro.notif.expiryTitle", language: languageCode)
            let bodyKey = status.isAutoRenewing ? "android.pro.notif.renewBody" : "android.pro.notif.expiryBody"
            let rawBody = String(
                format: L10n.text(bodyKey, language: languageCode),
                locale: Locale(identifier: languageCode),
                "\(item.daysBefore)"
            )
            content.body = rawBody.replacingOccurrences(of: "Google Play", with: "App Store")
            content.sound = quietMode ? nil : .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: trigger))
        }
    }

    func cancelAll() {
        isEnabled = false
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }
}
