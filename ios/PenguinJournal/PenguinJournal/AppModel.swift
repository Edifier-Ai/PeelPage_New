import Security
import SwiftData
import SwiftUI

@MainActor
@Observable
final class AppModel {
    var journalContainer: ModelContainer
    private let commerceContainer: ModelContainer
    var journalEpoch = 0
    private(set) var cloudSyncOn = false
    var commerce: CommerceService
    var languageCode: String
    var editorOpen = false
    var isLocked = false
    var shield = false
    var toast: String?
    var showPaywall = false
    var showLedger = false
    var shopStickerRequest: String?
    var syncError: String?
    private(set) var penguinFedDays = Set(UserDefaults.standard.stringArray(forKey: "peel.penguin.fedDays") ?? [])
    private(set) var penguinOutfit = PenguinOutfit(rawValue: UserDefaults.standard.string(forKey: "peel.penguin.outfit") ?? "") ?? .classic
    private var toastTask: Task<Void, Never>?

    init() {
        let journal = Self.makeContainer(sync: false, journal: true)
        let shop = Self.makeContainer(sync: false, journal: false)
        let service = CommerceService(context: ModelContext(shop))
        let stored = UserDefaults.standard.string(forKey: "peel.language")
        let code = stored ?? service.profile.locale
        journalContainer = journal
        commerceContainer = shop
        commerce = service
        languageCode = code
        if UserDefaults.standard.bool(forKey: "peel.lock.on"), PrivacyPIN.hasPIN {
            isLocked = true
        }
    }

    var mode: String {
        commerce.profile.hasChosenMode ? commerce.profile.appMode : ""
    }

    var showsCottage: Bool { mode == "penguin" }

    func text(_ key: String) -> String {
        L10n.text(key, language: languageCode)
    }

    func format(_ key: String, _ value: Int) -> String {
        String(format: text(key), locale: Locale(identifier: languageCode), value)
    }

    func chooseMode(_ mode: String) {
        commerce.setMode(mode)
    }

    func setLanguage(_ code: String) {
        languageCode = code
        UserDefaults.standard.set(code, forKey: "peel.language")
        commerce.setLanguage(code)
    }

    func feedPenguin(on day: String) -> Bool {
        guard penguinFedDays.insert(day).inserted else { return false }
        UserDefaults.standard.set(penguinFedDays.sorted(), forKey: "peel.penguin.fedDays")
        return true
    }

    func equipPenguin(_ outfit: PenguinOutfit) {
        guard penguinFedDays.count >= outfit.requiredMeals else { return }
        penguinOutfit = outfit
        UserDefaults.standard.set(outfit.rawValue, forKey: "peel.penguin.outfit")
    }

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            toast = nil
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
            let updated = try Self.build(sync: sync, journal: true, memory: false)
            journalContainer = updated
            cloudSyncOn = sync
            journalEpoch += 1
            syncError = nil
            return true
        } catch {
            syncError = text("shelf.syncFailed")
            return false
        }
    }

    private static func makeContainer(sync: Bool, journal: Bool) -> ModelContainer {
        if let container = try? build(sync: sync && journal, journal: journal, memory: false) {
            return container
        }
        if let container = try? build(sync: false, journal: journal, memory: true) {
            return container
        }
        fatalError("PeelPage could not open a store")
    }

    private static func build(sync: Bool, journal: Bool, memory: Bool) throws -> ModelContainer {
        let configuration: ModelConfiguration
        if memory {
            configuration = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        } else {
            let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(journal ? "PenguinJournal.sqlite" : "PenguinCommerce.sqlite")
            let cloud: ModelConfiguration.CloudKitDatabase = sync ? .private("iCloud.com.peelpage.penguinjournal") : .none
            configuration = ModelConfiguration(url: url, cloudKitDatabase: cloud)
        }
        if journal {
            return try ModelContainer(
                for: JournalFolder.self, JournalEntry.self, JournalMediaAttachment.self, StickerJarRecord.self,
                configurations: configuration
            )
        }
        return try ModelContainer(
            for: CommerceProfile.self, OwnedPackRecord.self, FishLedgerRecord.self,
            configurations: configuration
        )
    }
}

enum PrivacyPIN {
    private static let service = "com.peelpage.penguinjournal.pin"

    static var hasPIN: Bool { read() != nil }

    static func set(_ pin: String) {
        let data = Data(pin.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "pin"
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        SecItemAdd(add as CFDictionary, nil)
    }

    static func matches(_ pin: String) -> Bool {
        read() == pin
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "pin"
        ]
        SecItemDelete(query as CFDictionary)
    }

    private static func read() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "pin",
            kSecReturnData as String: true
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
