import Foundation

public struct CanvasDocument: Codable, Equatable, Sendable {
    public var version: Int
    public var canvasReferenceWidth: Double
    public var items: [CanvasItem]

    public init(version: Int = 1, canvasReferenceWidth: Double = 390, items: [CanvasItem] = []) {
        self.version = version
        self.canvasReferenceWidth = canvasReferenceWidth
        self.items = items
    }

    public static let empty = CanvasDocument()

    public var lockedItemIDs: [String] {
        items.filter { $0.isPreviewLocked == true }.map(\.id)
    }

    public func clearingLocks(for stickerIDs: Set<String>) -> CanvasDocument {
        var copy = self
        copy.items = items.map { item in
            var next = item
            if let stickerID = item.stickerId, stickerIDs.contains(stickerID) {
                next.isPreviewLocked = false
            }
            return next
        }
        return copy
    }

    public func removingLockedItems() -> CanvasDocument {
        var copy = self
        copy.items.removeAll { $0.isPreviewLocked == true }
        return copy
    }
}

public struct CanvasItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var type: String
    public var stickerId: String?
    public var stickerImageURL: String?
    public var attachmentId: String?
    public var frameStyleId: String?
    public var caption: String?
    public var x: Double
    public var y: Double
    public var widthRatio: Double
    public var rotationDeg: Double
    public var zIndex: Int
    public var isPreviewLocked: Bool?
    public var fontID: String?
    public var fontSize: Double?
    public var textColorToken: String?
    public var textAlignment: String?
    public var isBold: Bool?
    public var isItalic: Bool?

    public init(
        id: String,
        type: String,
        stickerId: String? = nil,
        stickerImageURL: String? = nil,
        attachmentId: String? = nil,
        frameStyleId: String? = nil,
        caption: String? = nil,
        x: Double,
        y: Double,
        widthRatio: Double,
        rotationDeg: Double = 0,
        zIndex: Int = 0,
        isPreviewLocked: Bool? = nil,
        fontID: String? = nil,
        fontSize: Double? = nil,
        textColorToken: String? = nil,
        textAlignment: String? = nil,
        isBold: Bool? = nil,
        isItalic: Bool? = nil
    ) {
        self.id = id
        self.type = type
        self.stickerId = stickerId
        self.stickerImageURL = stickerImageURL
        self.attachmentId = attachmentId
        self.frameStyleId = frameStyleId
        self.caption = caption
        self.x = min(1, max(0, x))
        self.y = min(1, max(0, y))
        self.widthRatio = min(1, max(0.08, widthRatio))
        self.rotationDeg = rotationDeg
        self.zIndex = zIndex
        self.isPreviewLocked = isPreviewLocked
        self.fontID = fontID
        self.fontSize = fontSize.map { min(48, max(10, $0)) }
        self.textColorToken = textColorToken
        self.textAlignment = textAlignment
        self.isBold = isBold
        self.isItalic = isItalic
    }

    public static func decodeJSON(_ raw: String) -> CanvasDocument {
        guard let data = raw.data(using: .utf8),
              let document = try? JSONDecoder().decode(CanvasDocument.self, from: data) else {
            return .empty
        }
        return document.normalized()
    }

    public static func encodeJSON(_ document: CanvasDocument) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(document.normalized()),
              let text = String(data: data, encoding: .utf8) else {
            return "{\"version\":1,\"canvasReferenceWidth\":390,\"items\":[]}"
        }
        return text
    }
}

extension CanvasDocument {
    public static let maxLongStripNormalizedY: Double = 40.0

    public func normalized(maxNormalizedY: Double = 1.0) -> CanvasDocument {
        var copy = self
        if copy.version == 0 { copy.version = 1 }
        if copy.canvasReferenceWidth <= 0 { copy.canvasReferenceWidth = 390 }
        copy.items = items.map { item in
            var next = item
            next.x = min(1, max(0, item.x))
            next.y = min(maxNormalizedY, max(0, item.y))
            next.widthRatio = min(1, max(0.08, item.widthRatio))
            if let size = item.fontSize {
                next.fontSize = min(48, max(10, size))
            }
            return next
        }
        return copy
    }

    public func normalizedForLongStrip() -> CanvasDocument {
        normalized(maxNormalizedY: Self.maxLongStripNormalizedY)
    }

    public static func decodeLongStrip(_ raw: String) -> CanvasDocument {
        guard let data = raw.data(using: .utf8),
              let document = try? JSONDecoder().decode(CanvasDocument.self, from: data) else {
            return .empty
        }
        return document.normalizedForLongStrip()
    }

    public static func encodeLongStrip(_ document: CanvasDocument) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(document.normalizedForLongStrip()),
              let text = String(data: data, encoding: .utf8) else {
            return "{\"version\":1,\"canvasReferenceWidth\":390,\"items\":[]}"
        }
        return text
    }
}
