import Foundation
import Security
import SwiftData
import PenguinCore

enum KeychainTokenStore {
    private static let service = "com.peelpage.penguinjournal.supabase.auth"
    private static let accessAccount = "accessToken"
    private static let refreshAccount = "refreshToken"
    private static let lock = NSLock()
    private nonisolated(unsafe) static var memoryFallback: [String: String] = [:]

    static var accessToken: String {
        get { read(account: accessAccount) }
        set { write(newValue, account: accessAccount) }
    }

    static var refreshToken: String {
        get { read(account: refreshAccount) }
        set { write(newValue, account: refreshAccount) }
    }

    static func clear() {
        write("", account: accessAccount)
        write("", account: refreshAccount)
    }

    private static func simDefaultsKey(for account: String) -> String {
        "peel.sim.keychain.\(account)"
    }

    private static func write(_ value: String, account: String) {
        lock.lock()
        if value.isEmpty {
            memoryFallback.removeValue(forKey: account)
        } else {
            memoryFallback[account] = value
        }
        lock.unlock()

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(baseQuery as CFDictionary)
        guard !value.isEmpty else {
            #if targetEnvironment(simulator)
            UserDefaults.standard.removeObject(forKey: simDefaultsKey(for: account))
            #endif
            return
        }

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = Data(value.utf8)
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        #if targetEnvironment(simulator)
        if status == errSecSuccess {
            UserDefaults.standard.removeObject(forKey: simDefaultsKey(for: account))
        } else if status == errSecMissingEntitlement {
            UserDefaults.standard.set(value, forKey: simDefaultsKey(for: account))
        }
        #else
        if status != errSecSuccess && status != errSecMissingEntitlement {
            // In-memory fallback already holds `value` cleanly for this session.
        }
        #endif
    }

    private static func read(account: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess,
           let data = item as? Data,
           let str = String(data: data, encoding: .utf8),
           !str.isEmpty {
            lock.lock()
            memoryFallback[account] = str
            lock.unlock()
            return str
        }
        #if targetEnvironment(simulator)
        if status == errSecMissingEntitlement || status != errSecSuccess {
            if let simStored = UserDefaults.standard.string(forKey: simDefaultsKey(for: account)),
               !simStored.isEmpty {
                lock.lock()
                memoryFallback[account] = simStored
                lock.unlock()
                return simStored
            }
        }
        #endif
        lock.lock()
        let fallback = memoryFallback[account] ?? ""
        lock.unlock()
        return fallback
    }
}

extension JournalEntry: Identifiable {}
extension JournalFolder: Identifiable {}

@Model
final class JournalFolder {
    var id: UUID = UUID()
    var name: String = ""
    var stickerAssetKey: String = "stk_folder_default"
    var colorToken: String = "sage"
    var sortOrder: Int = 0
    var createdAt: Date = Date()

    @Relationship(deleteRule: .nullify, inverse: \JournalEntry.folder)
    var entries: [JournalEntry]? = []

    init(name: String, sortOrder: Int = 0) {
        self.name = name
        self.sortOrder = sortOrder
    }
}

@Model
final class JournalEntry {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var entryDateKey: String = ""
    var title: String = ""
    var bodyRichData: Data?
    var plainTextPreview: String = ""
    var moodStickerId: String = "stk_mood_calm"
    var paperThemeId: String = "paper_cream_default"
    var canvasLayoutJSON: String = "{\"version\":1,\"canvasReferenceWidth\":390,\"items\":[]}"
    var rewardClaimed: Bool = false
    var isDraft: Bool = false
    var isDeletedSoft: Bool = false
    var fontID: String = "rounded"
    var fontSize: Double = 16
    var lineSpacing: Double = 8
    var tags: [String] = []
    var activities: [String] = []

    var folder: JournalFolder?

    @Relationship(deleteRule: .cascade, inverse: \JournalMediaAttachment.entry)
    var attachments: [JournalMediaAttachment]? = []

    var canvasTextSummary: String {
        let doc = CanvasDocument.decodeLongStrip(canvasLayoutJSON)
        let parts = doc.items
            .filter { $0.type == "text_box" || $0.type == "sticky_note" }
            .sorted { a, b in
                if abs(a.y - b.y) > 0.04 { return a.y < b.y }
                return a.x < b.x
            }
            .compactMap { $0.caption?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }

    var displayPreviewText: String {
        let linear = plainTextPreview.trimmingCharacters(in: .whitespacesAndNewlines)
        if !linear.isEmpty { return linear }
        return String(canvasTextSummary.prefix(180))
    }

    var hasContent: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !plainTextPreview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || moodStickerId != "stk_mood_calm"
            || !activities.isEmpty
            || !tags.isEmpty
            || !(attachments ?? []).isEmpty
            || !CanvasDocument.decodeLongStrip(canvasLayoutJSON).items.isEmpty
            || rewardClaimed
    }

    var isRecorded: Bool { !isDeletedSoft && !isDraft && hasContent }

    init(entryDateKey: String) {
        self.entryDateKey = entryDateKey
    }
}

@Model
final class JournalMediaAttachment {
    var id: UUID = UUID()
    var mediaType: String = "photo"
    @Attribute(.externalStorage) var originalData: Data?
    @Attribute(.externalStorage) var thumbnailData: Data?
    var aspectRatio: Double = 1
    var createdAt: Date = Date()
    var entry: JournalEntry?

    init(mediaType: String = "photo") {
        self.mediaType = mediaType
    }
}

@Model
final class StickerJarRecord {
    var id: UUID = UUID()
    var monthKey: String = ""
    var entryId: UUID?
    var stickerId: String = ""
    var normalizedX: Double = 0.5
    var normalizedY: Double = 0.8
    var rotationRadians: Double = 0
    var createdAt: Date = Date()

    init(monthKey: String, entryId: UUID?, stickerId: String) {
        self.monthKey = monthKey
        self.entryId = entryId
        self.stickerId = stickerId
    }

    var dayKey: String {
        DateKeys.day(createdAt, timeZone: .current)
    }
}

@Model
final class CommerceProfile {
    var revenuecatAppUserId: String = ""
    var appleSub: String = ""
    var displayCode: String = ""
    var isProFlag: Bool = false
    var proSource: String = "none"
    var proExpiresAt: Date? = nil
    var fishBalance: Int = 0
    var locale: String = CommerceProfile.preferredSystemLanguageCode()
    var welcomeGranted: Bool = false
    var penguinStateJSON: String = "{}"

    var accessToken: String {
        get { KeychainTokenStore.accessToken }
        set { KeychainTokenStore.accessToken = newValue }
    }

    var refreshToken: String {
        get { KeychainTokenStore.refreshToken }
        set { KeychainTokenStore.refreshToken = newValue }
    }

    init() {
        self.locale = Self.preferredSystemLanguageCode()
    }

    static func preferredSystemLanguageCode() -> String {
        let supported: Set<String> = ["en", "ja", "ko", "de", "fr", "es", "zh"]
        for identifier in Locale.preferredLanguages {
            let lower = identifier.lowercased()
            let prefix = String(lower.prefix(2))
            if supported.contains(prefix) {
                return prefix
            }
        }
        return "en"
    }
}

@Model
final class OwnedItemRecord {
    var userId: String = ""
    var itemID: String = ""
    var quantity: Int = 0
    var updatedAt: Date = Date()

    init(itemID: String, quantity: Int, userId: String = "") {
        self.userId = userId
        self.itemID = itemID
        self.quantity = quantity
    }
}

@Model
final class OwnedPackRecord {
    var userId: String = ""
    var packID: String = ""
    var acquiredVia: String = ""
    var paidFish: Int = 0
    var acquiredAt: Date = Date()

    init(packID: String, acquiredVia: String, paidFish: Int, userId: String = "") {
        self.userId = userId
        self.packID = packID
        self.acquiredVia = acquiredVia
        self.paidFish = paidFish
    }
}

@Model
final class FishLedgerRecord {
    var userId: String = ""
    var idempotencyKey: String = ""
    var delta: Int = 0
    var balanceAfter: Int = 0
    var reasonType: String = ""
    var refID: String = ""
    var note: String = ""
    var createdAt: Date = Date()
    var remoteSynced: Bool = true

    init(grant: FishGrant, balanceAfter: Int, remoteSynced: Bool, userId: String = "") {
        self.userId = userId
        self.idempotencyKey = grant.idempotencyKey
        self.delta = grant.delta
        self.balanceAfter = balanceAfter
        self.reasonType = grant.reasonType
        self.refID = grant.refID
        self.remoteSynced = remoteSynced
    }
}
