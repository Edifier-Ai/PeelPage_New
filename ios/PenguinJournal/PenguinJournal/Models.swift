import Foundation
import SwiftData
import PenguinCore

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

    var hasContent: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !plainTextPreview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || moodStickerId != "stk_mood_calm"
            || !activities.isEmpty
            || !tags.isEmpty
            || !(attachments ?? []).isEmpty
            || !CanvasItem.decodeJSON(canvasLayoutJSON).items.isEmpty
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
    var appMode: String = ""
    var locale: String = "en"
    var hasChosenMode: Bool = false
    var welcomeGranted: Bool = false
    var accessToken: String = ""
    var refreshToken: String = ""
    var penguinStateJSON: String = "{}"

    init() {}
}

@Model
final class OwnedItemRecord {
    var itemID: String = ""
    var quantity: Int = 0
    var updatedAt: Date = Date()

    init(itemID: String, quantity: Int) {
        self.itemID = itemID
        self.quantity = quantity
    }
}

@Model
final class OwnedPackRecord {
    var packID: String = ""
    var acquiredVia: String = ""
    var paidFish: Int = 0
    var acquiredAt: Date = Date()

    init(packID: String, acquiredVia: String, paidFish: Int) {
        self.packID = packID
        self.acquiredVia = acquiredVia
        self.paidFish = paidFish
    }
}

@Model
final class FishLedgerRecord {
    var idempotencyKey: String = ""
    var delta: Int = 0
    var balanceAfter: Int = 0
    var reasonType: String = ""
    var refID: String = ""
    var note: String = ""
    var createdAt: Date = Date()
    var remoteSynced: Bool = true

    init(grant: FishGrant, balanceAfter: Int, remoteSynced: Bool) {
        self.idempotencyKey = grant.idempotencyKey
        self.delta = grant.delta
        self.balanceAfter = balanceAfter
        self.reasonType = grant.reasonType
        self.refID = grant.refID
        self.remoteSynced = remoteSynced
    }
}
