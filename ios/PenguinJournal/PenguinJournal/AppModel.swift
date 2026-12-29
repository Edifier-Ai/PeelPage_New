import CommonCrypto
import PenguinCore
import Security
import SwiftData
import SwiftUI
import UIKit

struct AppToast: Equatable {
    let id: UUID
    let message: String
    let stickerAsset: String?
    let actionLabel: String?

    init(
        id: UUID = UUID(),
        message: String,
        stickerAsset: String? = nil,
        actionLabel: String? = nil
    ) {
        self.id = id
        self.message = message
        self.stickerAsset = stickerAsset
        self.actionLabel = actionLabel
    }
}

private struct QueuedPassiveToast {
    let message: String
    let stickerAsset: String?
    let duration: Double?
}

@MainActor
@Observable
final class AppModel {
    var journalContainer: ModelContainer
    private let commerceContainer: ModelContainer
    var journalEpoch = 0
    private(set) var cloudSyncOn = false
    var commerce: CommerceService
    var penguin: PenguinStore
    var flights = FlightCoordinator()
    var languageCode: String
    var editorOpen = false
    var isLocked = false
    var shield = false
    var toast: AppToast?
    var showPaywall = false
    var paywallStartsInWinback = false
    var showLedger = false
    var showShop = false
    var showSettings = false
    var deepLinkItemID: String?
    var deepLinkSheet: String?
    var shopStickerRequest: String?
    var syncError: String?
    var penguinFedDays: Set<String> { Set(penguin.state.fedLog) }
    var penguinOutfit: PenguinOutfit {
        if penguin.state.outfit[PenguinOutfitSlot.aura.rawValue] == "legacy_star" { return .star }
        if penguin.state.outfit[PenguinOutfitSlot.head.rawValue] == "legacy_bow" { return .bow }
        if penguin.state.outfit[PenguinOutfitSlot.neck.rawValue] == "legacy_scarf" { return .scarf }
        return .classic
    }
    private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var toastAction: (@MainActor () -> Void)?
    @ObservationIgnored private var queuedPassiveToast: QueuedPassiveToast?

    init() {
        let shopOpen = Self.makeContainer(sync: false, journal: false)
        let service = CommerceService(context: ModelContext(shopOpen.container))
        let wantCloudSync = UserDefaults.standard.bool(forKey: "peel.icloud") && service.isPro
        let journalOpen = Self.makeContainer(sync: wantCloudSync, journal: true)
        let penguinStore = PenguinStore(commerce: service)
        let stored = UserDefaults.standard.string(forKey: "peel.language")
        let code = stored ?? service.profile.locale
        journalContainer = journalOpen.container
        commerceContainer = shopOpen.container
        cloudSyncOn = journalOpen.cloudSyncActive
        commerce = service
        penguin = penguinStore
        languageCode = code
        PeelHaptics.isQuietMode = penguinStore.state.quietMode
        Self.cleanupStaleExports()
        if PrivacyPIN.isLockEnabled {
            isLocked = true
        }
        service.onSnapshotChange = { [weak self] in
            self?.refreshWidgetSnapshot()
        }
        penguinStore.onSave = { [weak self] in
            self?.refreshWidgetSnapshot()
        }
        if journalOpen.recoveredFromBackup || shopOpen.recoveredFromBackup {
            let message = L10n.text("shelf.storeRecoveredBackup", language: code)
            syncError = message
            showToast(message)
        } else if journalOpen.fallbackToMemory || shopOpen.fallbackToMemory || (wantCloudSync && !journalOpen.cloudSyncActive) {
            syncError = L10n.text("shelf.syncFailed", language: code)
        }
        refreshWidgetSnapshot()
    }

    func text(_ key: String) -> String {
        L10n.text(key, language: languageCode)
    }

    func format(_ key: String, _ args: CVarArg...) -> String {
        String(format: text(key), locale: Locale(identifier: languageCode), arguments: args)
    }

    func setLanguage(_ code: String) {
        languageCode = code
        UserDefaults.standard.set(code, forKey: "peel.language")
        let appleLang = (code == "zh") ? "zh-Hans" : code
        UserDefaults.standard.set([appleLang], forKey: "AppleLanguages")
        commerce.setLanguage(code)
        refreshWidgetSnapshot()
    }

    var systemLocaleIdentifier: String {
        languageCode == "zh" ? "zh-Hans" : languageCode
    }

    func feedPenguin(on day: String) -> Bool {
        guard !penguin.state.fedLog.contains(day) else { return false }
        penguin.state.fedLog.append(day)
        penguin.state.legacyMeals += 1
        penguin.save()
        return true
    }

    func equipPenguin(_ outfit: PenguinOutfit) {
        guard penguinFedDays.count >= outfit.requiredMeals else { return }
        penguin.state.outfit.removeValue(forKey: PenguinOutfitSlot.neck.rawValue)
        penguin.state.outfit.removeValue(forKey: PenguinOutfitSlot.head.rawValue)
        penguin.state.outfit.removeValue(forKey: PenguinOutfitSlot.aura.rawValue)
        switch outfit {
        case .classic:
            break
        case .scarf:
            penguin.state.outfit[PenguinOutfitSlot.neck.rawValue] = "legacy_scarf"
        case .bow:
            penguin.state.outfit[PenguinOutfitSlot.head.rawValue] = "legacy_bow"
        case .star:
            penguin.state.outfit[PenguinOutfitSlot.aura.rawValue] = "legacy_star"
        }
        penguin.save()
    }

    func showToast(
        _ message: String,
        stickerAsset: String? = nil,
        actionLabel: String? = nil,
        duration: Double? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        guard !isLocked else { return }
        let isIncomingInteractive = (action != nil && actionLabel != nil)
        let isCurrentInteractive = (toast?.actionLabel != nil && toastAction != nil)

        // Protect active interactive toasts from being overwritten by passive informational toasts.
        if isCurrentInteractive && !isIncomingInteractive {
            queuedPassiveToast = QueuedPassiveToast(
                message: message,
                stickerAsset: stickerAsset,
                duration: duration
            )
            return
        }

        if isIncomingInteractive {
            queuedPassiveToast = nil
        }

        presentToastImmediately(
            message: message,
            stickerAsset: stickerAsset,
            actionLabel: actionLabel,
            duration: duration,
            action: action
        )
    }

    private func presentToastImmediately(
        message: String,
        stickerAsset: String?,
        actionLabel: String?,
        duration: Double?,
        action: (@MainActor () -> Void)?
    ) {
        let currentToast = AppToast(message: message, stickerAsset: stickerAsset, actionLabel: actionLabel)
        toast = currentToast
        toastAction = action
        AppToastWindowPresenter.shared.attachIfNeeded(app: self)
        toastTask?.cancel()
        let staySeconds = duration ?? (action != nil ? 3.8 : 2.2)
        let expectedID = currentToast.id
        toastTask = Task {
            try? await Task.sleep(for: .seconds(staySeconds))
            guard !Task.isCancelled, toast?.id == expectedID else { return }
            toast = nil
            toastAction = nil
            if let next = queuedPassiveToast, !isLocked {
                queuedPassiveToast = nil
                presentToastImmediately(
                    message: next.message,
                    stickerAsset: next.stickerAsset,
                    actionLabel: nil,
                    duration: next.duration,
                    action: nil
                )
            }
        }
    }

    func triggerToastAction() {
        let handler = toastAction
        queuedPassiveToast = nil
        dismissToast()
        handler?()
    }

    func dismissToast() {
        toastTask?.cancel()
        toast = nil
        toastAction = nil
        queuedPassiveToast = nil
    }

    func refreshWidgetSnapshot() {
        let now = Date()
        let todayKey = DateKeys.day(now, timeZone: .current)
        let allEntries = (try? journalContainer.mainContext.fetch(FetchDescriptor<JournalEntry>())) ?? []
        let allJarRecords = (try? journalContainer.mainContext.fetch(FetchDescriptor<StickerJarRecord>())) ?? []
        let standaloneDrops = allJarRecords.filter { $0.entryId == nil }
        let recorded = allEntries.filter(\.isRecorded)
        let wroteToday = recorded.contains { $0.entryDateKey == todayKey }
            || standaloneDrops.contains { $0.dayKey == todayKey }
        let streakDays = JournalStore.streak(
            entries: recorded,
            jarRecords: allJarRecords,
            userID: commerce.currentUserId
        )

        let weekMoods: [WidgetDayMood] = (0..<7).reversed().compactMap { offset in
            guard let dayKey = DateKeys.addingDays(todayKey, -offset) else { return nil }
            let dayDate = Self.parseDayKey(dayKey) ?? now.addingTimeInterval(Double(-offset) * 86_400)
            let label = Self.shortWeekdayLabel(for: dayDate, language: languageCode)
            let latestEntry = recorded
                .filter { $0.entryDateKey == dayKey }
                .max { $0.updatedAt < $1.updatedAt }
            let latestDrop = standaloneDrops
                .filter { $0.dayKey == dayKey }
                .max { $0.createdAt < $1.createdAt }

            let resolvedStickerID: String? = {
                switch (latestEntry, latestDrop) {
                case let (entry?, drop?):
                    return drop.createdAt > entry.updatedAt ? drop.stickerId : entry.moodStickerId
                case let (entry?, nil):
                    return entry.moodStickerId
                case let (nil, drop?):
                    return drop.stickerId
                case (nil, nil):
                    return nil
                }
            }()

            if let resolvedStickerID {
                return WidgetDayMood(
                    dayKey: dayKey,
                    weekdayLabel: label,
                    moodEmoji: WidgetSnapshotStore.moodToken(for: resolvedStickerID),
                    hasEntry: true
                )
            }
            return WidgetDayMood(
                dayKey: dayKey,
                weekdayLabel: label,
                moodEmoji: "none",
                hasEntry: false
            )
        }

        let lockActive = UserDefaults.standard.bool(forKey: "peel.lock.on") && PrivacyPIN.hasPIN
        let memoryLine: String
        if lockActive {
            memoryLine = text("widget.memoryLocked")
        } else if let recent = recorded.max(by: { $0.updatedAt < $1.updatedAt }) {
            let trimmedTitle = recent.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedBody = recent.displayPreviewText
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let candidate = !trimmedTitle.isEmpty ? trimmedTitle : trimmedBody
            memoryLine = candidate.isEmpty ? text("widget.memoryFallback") : String(candidate.prefix(96))
        } else {
            memoryLine = text("widget.memoryFallback")
        }

        let existing = WidgetSnapshotStore.load()
        let appPetCount = penguin.state.lastPetDay == todayKey ? penguin.state.petCountToday : 0
        let widgetPetCount = existing.lastPetDay == todayKey ? existing.petCountToday : 0
        let mergedPetCount = max(appPetCount, widgetPetCount)

        let snapshot = WidgetSnapshot(
            version: 2,
            updatedAt: now,
            penguinName: penguin.displayName,
            penguinMood: penguin.currentMood.rawValue,
            penguinLevel: penguin.levelProgress.level,
            hunger: penguin.currentHunger,
            fishBalance: commerce.balance,
            wroteToday: wroteToday,
            streakDays: streakDays,
            petCountToday: mergedPetCount,
            lastPetDay: todayKey,
            weekMoods: weekMoods,
            memoryLine: memoryLine,
            quietMode: penguin.state.quietMode,
            languageCode: languageCode
        )
        WidgetSnapshotStore.save(snapshot)
    }

    private static func parseDayKey(_ dayKey: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: dayKey)
    }

    private static func shortWeekdayLabel(for date: Date, language: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let weekdayIndex = max(0, min(6, calendar.component(.weekday, from: date) - 1))
        switch String(language.prefix(2)).lowercased() {
        case "zh":
            return ["日", "一", "二", "三", "四", "五", "六"][weekdayIndex]
        case "ja":
            return ["日", "月", "火", "水", "木", "金", "土"][weekdayIndex]
        case "ko":
            return ["일", "월", "화", "수", "목", "금", "토"][weekdayIndex]
        case "de":
            return ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"][weekdayIndex]
        case "fr":
            return ["D", "L", "M", "M", "J", "V", "S"][weekdayIndex]
        case "es":
            return ["D", "L", "M", "X", "J", "V", "S"][weekdayIndex]
        default:
            return ["S", "M", "T", "W", "T", "F", "S"][weekdayIndex]
        }
    }

    func setCloudSync(_ enabled: Bool) {
        guard !enabled || commerce.isPro else {
            showPaywall = true
            return
        }
        if switchJournalStore(sync: enabled) {
            UserDefaults.standard.set(enabled, forKey: "peel.icloud")
        }
    }

    func reconcileCloudSync() {
        guard !editorOpen else { return }
        let shouldSync = UserDefaults.standard.bool(forKey: "peel.icloud") && commerce.isPro
        if shouldSync != cloudSyncOn { _ = switchJournalStore(sync: shouldSync) }
    }

    private func switchJournalStore(sync: Bool) -> Bool {
        guard sync != cloudSyncOn else { return true }
        do {
            if journalContainer.mainContext.hasChanges { try journalContainer.mainContext.save() }
            let updated = try Self.build(sync: sync, journal: true)
            journalContainer = updated
            cloudSyncOn = sync
            journalEpoch += 1
            syncError = nil
            refreshWidgetSnapshot()
            return true
        } catch {
            syncError = text("shelf.syncFailed")
            return false
        }
    }

    private static func makeContainer(
        sync: Bool,
        journal: Bool
    ) -> (container: ModelContainer, recoveredFromBackup: Bool, cloudSyncActive: Bool, fallbackToMemory: Bool) {
        let wantSync = sync && journal
        if let container = try? build(sync: wantSync, journal: journal) {
            return (container, false, wantSync, false)
        }
        if wantSync, let localContainer = try? build(sync: false, journal: journal) {
            return (localContainer, false, false, false)
        }

        // Quarantine unreadable SQLite files into a timestamped backup in Application Support
        // so zero user data is ever destroyed, then open a fresh on-disk SQLite store.
        let quarantined = quarantineStoreFiles(journal: journal)
        if let freshOnDisk = try? build(sync: false, journal: journal) {
            return (freshOnDisk, quarantined, false, false)
        }

        // Last-resort in-memory fallback (e.g., disk full or pre-first-unlock) avoids crashing on launch.
        let memContainer = buildInMemory(journal: journal)
        return (memContainer, quarantined, false, true)
    }

    private static func buildInMemory(journal: Bool) -> ModelContainer {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        do {
            if journal {
                return try ModelContainer(
                    for: JournalFolder.self, JournalEntry.self, JournalMediaAttachment.self, StickerJarRecord.self,
                    configurations: config
                )
            }
            return try ModelContainer(
                for: CommerceProfile.self, OwnedPackRecord.self, OwnedItemRecord.self, FishLedgerRecord.self,
                configurations: config
            )
        } catch {
            preconditionFailure("Unable to initialize in-memory SwiftData container: \(error.localizedDescription)")
        }
    }

    private static func storeBaseURL(journal: Bool) throws -> URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(journal ? "PenguinJournal.sqlite" : "PenguinCommerce.sqlite")
    }

    private static func quarantineStoreFiles(journal: Bool) -> Bool {
        let fm = FileManager.default
        guard let baseURL = try? storeBaseURL(journal: journal) else { return false }
        let folder = baseURL.deletingLastPathComponent()
        let baseName = baseURL.lastPathComponent

        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())

        var preservedAny = false
        for suffix in ["", "-wal", "-shm"] {
            let src = folder.appendingPathComponent(baseName + suffix)
            guard fm.fileExists(atPath: src.path) else { continue }
            let dst = folder.appendingPathComponent("\(baseName).backup-\(stamp)\(suffix)")
            do {
                try fm.moveItem(at: src, to: dst)
                preservedAny = true
            } catch {
                if (try? fm.copyItem(at: src, to: dst)) != nil, fm.fileExists(atPath: dst.path) {
                    try? fm.removeItem(at: src)
                    preservedAny = true
                }
            }
        }
        return preservedAny
    }

    static func cleanupStaleExports(maxAgeSeconds: TimeInterval = 3600) {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
        guard let items = try? fm.contentsOfDirectory(
            at: tempDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let cutoff = Date().addingTimeInterval(-maxAgeSeconds)
        for url in items where url.lastPathComponent.hasPrefix("PeelPage-") {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if maxAgeSeconds <= 0 || modified < cutoff {
                try? fm.removeItem(at: url)
            }
        }
    }

    private static func build(sync: Bool, journal: Bool) throws -> ModelContainer {
        let url = try storeBaseURL(journal: journal)
        if journal {
            for suffix in ["", "-wal", "-shm"] {
                let target = url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + suffix)
                if FileManager.default.fileExists(atPath: target.path) {
                    try? FileManager.default.setAttributes(
                        [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                        ofItemAtPath: target.path
                    )
                }
            }
        }
        let cloud: ModelConfiguration.CloudKitDatabase = sync ? .private("iCloud.com.peelpage.penguinjournal") : .none
        let configuration = ModelConfiguration(url: url, cloudKitDatabase: cloud)
        if journal {
            let container = try ModelContainer(
                for: JournalFolder.self, JournalEntry.self, JournalMediaAttachment.self, StickerJarRecord.self,
                configurations: configuration
            )
            try? FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: url.path
            )
            return container
        }
        return try ModelContainer(
            for: CommerceProfile.self, OwnedPackRecord.self, OwnedItemRecord.self, FishLedgerRecord.self,
            configurations: configuration
        )
    }
}

enum PrivacyPIN {
    private static let service = "com.peelpage.penguinjournal.pin"
    private static let account = "pin"
    private static let hashPrefix = "pbkdf2:v1:"
    private static let pbkdf2Iterations: UInt32 = 120_000
    private static let saltLength = 16
    private static let hashLength = 32
    private static let pinLengthKey = "peel.lock.pinLength"
    private static let failedAttemptsKey = "peel.lock.failedAttempts"
    private static let lockoutUntilKey = "peel.lock.lockoutUntil"

    static var hasPIN: Bool { readStoredRecord() != nil }

    // Keychain PIN presence is the source of truth so flipping UserDefaults cannot bypass lock.
    static var isLockEnabled: Bool {
        hasPIN
    }

    static var pinLength: Int {
        if let stored = readStoredRecord(),
           stored.hasPrefix(hashPrefix) {
            let parts = stored.split(separator: ":")
            if parts.count >= 5, let len = Int(parts[2]), (4...6).contains(len) {
                return len
            }
        }
        let stored = UserDefaults.standard.integer(forKey: pinLengthKey)
        if (4...6).contains(stored) {
            return stored
        }
        return 4
    }

    static func remainingLockoutSeconds(now: Date = Date()) -> Int {
        let until = UserDefaults.standard.double(forKey: lockoutUntilKey)
        guard until > 0 else { return 0 }
        let remaining = Int(ceil(until - now.timeIntervalSince1970))
        return max(0, remaining)
    }

    @discardableResult
    static func recordFailedAttempt(now: Date = Date()) -> Int {
        let attempts = UserDefaults.standard.integer(forKey: failedAttemptsKey) + 1
        UserDefaults.standard.set(attempts, forKey: failedAttemptsKey)
        let cooldown: TimeInterval
        if attempts >= 10 {
            cooldown = 900
        } else if attempts >= 8 {
            cooldown = 300
        } else if attempts >= 5 {
            cooldown = 30
        } else {
            cooldown = 0
        }
        if cooldown > 0 {
            UserDefaults.standard.set(now.timeIntervalSince1970 + cooldown, forKey: lockoutUntilKey)
        }
        return Int(cooldown)
    }

    static func resetFailedAttempts() {
        UserDefaults.standard.removeObject(forKey: failedAttemptsKey)
        UserDefaults.standard.removeObject(forKey: lockoutUntilKey)
    }

    static func set(_ pin: String) {
        let clampedLength = min(6, max(4, pin.count))
        UserDefaults.standard.set(clampedLength, forKey: pinLengthKey)
        resetFailedAttempts()

        guard let encoded = encodeHashedPIN(pin, length: clampedLength) else { return }
        writeStoredRecord(encoded)
    }

    static func matches(_ pin: String) -> Bool {
        guard !pin.isEmpty, remainingLockoutSeconds() == 0 else { return false }
        guard let stored = readStoredRecord() else { return false }

        if stored.hasPrefix(hashPrefix) {
            let parts = stored.split(separator: ":")
            guard parts.count == 5,
                  let salt = Data(base64Encoded: String(parts[3])),
                  let expectedHash = Data(base64Encoded: String(parts[4])),
                  let derived = deriveKey(pin: pin, salt: salt) else {
                return false
            }
            return constantTimeEqual(derived, expectedHash)
        }

        // Seamless one-time migration from legacy plaintext Keychain PIN to PBKDF2 hash.
        if constantTimeEqual(Data(pin.utf8), Data(stored.utf8)) {
            set(pin)
            return true
        }
        return false
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: pinLengthKey)
        resetFailedAttempts()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    private static func encodeHashedPIN(_ pin: String, length: Int) -> String? {
        var saltBytes = [UInt8](repeating: 0, count: saltLength)
        guard SecRandomCopyBytes(kSecRandomDefault, saltLength, &saltBytes) == errSecSuccess else {
            return nil
        }
        let salt = Data(saltBytes)
        guard let derived = deriveKey(pin: pin, salt: salt) else { return nil }
        return "\(hashPrefix)\(length):\(salt.base64EncodedString()):\(derived.base64EncodedString())"
    }

    private static func deriveKey(pin: String, salt: Data) -> Data? {
        guard let pinData = pin.data(using: .utf8) else { return nil }
        var derived = [UInt8](repeating: 0, count: hashLength)
        let status = pinData.withUnsafeBytes { pinRaw in
            salt.withUnsafeBytes { saltRaw in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    pinRaw.bindMemory(to: Int8.self).baseAddress,
                    pinData.count,
                    saltRaw.bindMemory(to: UInt8.self).baseAddress,
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    pbkdf2Iterations,
                    &derived,
                    hashLength
                )
            }
        }
        guard status == kCCSuccess else { return nil }
        return Data(derived)
    }

    private static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var diff: UInt8 = 0
        for (a, b) in zip(lhs, rhs) {
            diff |= a ^ b
        }
        return diff == 0
    }

    private static func writeStoredRecord(_ value: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        _ = SecItemAdd(add as CFDictionary, nil)
    }

    private static func readStoredRecord() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data,
           let value = String(data: data, encoding: .utf8),
           !value.isEmpty {
            return value
        }
        return nil
    }
}

// MARK: - Top-Level Pass-Through Overlay Window for AppToast

private final class PassThroughToastWindow: UIWindow {
    var activeToastHitFrame: CGRect = .zero

    override var canBecomeKey: Bool { false }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard activeToastHitFrame.width > 1, activeToastHitFrame.height > 1 else {
            return false
        }
        return activeToastHitFrame.insetBy(dx: -8, dy: -8).contains(point)
    }
}

private struct ToastHitFramePreferenceKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0 && next.height > 0 {
            value = next
        }
    }
}

@MainActor
final class AppToastWindowPresenter {
    static let shared = AppToastWindowPresenter()

    private var overlayWindow: PassThroughToastWindow?
    private weak var attachedApp: AppModel?

    private init() {}

    func attachIfNeeded(app: AppModel) {
        let windowScenes: [UIWindowScene] = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene: UIWindowScene? = windowScenes.first {
            $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive
        } ?? windowScenes.first

        guard let scene = activeScene else { return }

        if let existing = overlayWindow, existing.windowScene === scene, attachedApp === app {
            if existing.isHidden {
                existing.isHidden = false
            }
            return
        }

        overlayWindow?.isHidden = true
        overlayWindow = nil
        attachedApp = app

        let window = PassThroughToastWindow(windowScene: scene)
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 20)
        window.backgroundColor = UIColor.clear
        window.isOpaque = false

        let rootView = AppToastOverlayRootView { [weak window] rect in
            window?.activeToastHitFrame = rect
        }
        .environment(app)

        let hosting = UIHostingController(rootView: rootView)
        hosting.view.backgroundColor = UIColor.clear
        hosting.view.isOpaque = false
        window.rootViewController = hosting
        window.isHidden = false
        overlayWindow = window
    }
}

private struct AppToastOverlayRootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var onHitFrameChange: (CGRect) -> Void

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
                .ignoresSafeArea()
                .allowsHitTesting(false)

            if let toast = app.toast, !app.isLocked {
                toastBanner(toast)
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: ToastHitFramePreferenceKey.self,
                                value: proxy.frame(in: .global)
                            )
                        }
                    )
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.locale, Locale(identifier: app.systemLocaleIdentifier))
        .animation(
            PeelMotion.animation(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: app.penguin.state.quietMode),
            value: app.toast
        )
        .onPreferenceChange(ToastHitFramePreferenceKey.self) { frame in
            onHitFrameChange((app.toast == nil || app.isLocked) ? .zero : frame)
        }
        .onChange(of: app.toast) { _, current in
            if current == nil {
                onHitFrameChange(.zero)
            }
        }
        .onChange(of: app.isLocked) { _, locked in
            if locked {
                onHitFrameChange(.zero)
            }
        }
    }

    @ViewBuilder
    private func toastBanner(_ toast: AppToast) -> some View {
        let quiet = app.penguin.state.quietMode
        let content = HStack(spacing: 8) {
            if let sticker = toast.stickerAsset {
                StickerArtwork(
                    name: sticker,
                    label: "",
                    tint: Color(MoodCatalog.colorName(for: sticker))
                )
                .frame(width: 26, height: 26)
                .rotationEffect(.degrees(-4))
            }

            Text(toast.message)
                .font(PeelTypography.body(size: 14.5, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.85)

            if let actionLabel = toast.actionLabel {
                Rectangle()
                    .fill(Palette.stitchLine.opacity(0.6))
                    .frame(width: 1, height: 16)

                HStack(spacing: 3) {
                    Text(actionLabel)
                        .font(PeelTypography.body(size: 14, weight: .bold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(Palette.lavender)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.leading, toast.stickerAsset == nil ? 16 : 11)
        .padding(.trailing, 15)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .background(Palette.paperCream, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.75), lineWidth: 1))
        .shadow(color: Palette.shadow.opacity(0.18), radius: 10, y: 4)
        .gesture(
            DragGesture(minimumDistance: 12)
                .onEnded { value in
                    if value.translation.height < -10 {
                        app.dismissToast()
                    }
                }
        )

        if toast.actionLabel != nil {
            Button {
                PeelHaptics.selection(quietMode: quiet)
                app.triggerToastAction()
            } label: {
                content
            }
            .buttonStyle(StickerPressStyle())
        } else {
            content
        }
    }
}
