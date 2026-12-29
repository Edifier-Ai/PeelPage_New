import Foundation
import UIKit

struct CustomStickerEntry: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var filename: String
    var createdAt: Date

    var localSourceURI: String { "local-custom://\(filename)" }
}

@MainActor
final class EditorCustomStickerStore {
    static let shared = EditorCustomStickerStore()

    private let indexURL: URL
    private let folderURL: URL
    private var cache: [String: UIImage] = [:]

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        folderURL = base.appendingPathComponent("CustomStickers", isDirectory: true)
        indexURL = folderURL.appendingPathComponent("index.json")
        try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
    }

    func list() -> [CustomStickerEntry] {
        guard let data = try? Data(contentsOf: indexURL),
              let entries = try? JSONDecoder().decode([CustomStickerEntry].self, from: data) else {
            return []
        }
        return entries.sorted { $0.createdAt > $1.createdAt }
    }

    func importImageData(_ data: Data) -> CustomStickerEntry? {
        guard let image = UIImage(data: data) else { return nil }
        let resized = downscaleIfNeeded(image, maxEdge: 512)
        guard let pngData = resized.pngData() else { return nil }
        let id = UUID().uuidString
        let filename = "\(id).png"
        let fileURL = folderURL.appendingPathComponent(filename)
        do {
            try pngData.write(to: fileURL, options: .atomic)
            var entries = list()
            let entry = CustomStickerEntry(id: id, filename: filename, createdAt: Date())
            entries.insert(entry, at: 0)
            saveIndex(entries)
            cache[filename] = resized
            return entry
        } catch {
            return nil
        }
    }

    private func resolvedSafeFileURL(filename: String) -> URL? {
        guard filename.range(of: #"^[0-9a-fA-F-]+\.png$"#, options: .regularExpression) != nil else {
            return nil
        }
        let basePath = folderURL.standardizedFileURL.path
        let candidate = folderURL.appendingPathComponent(filename).standardizedFileURL
        guard candidate.path.hasPrefix(basePath + "/") else {
            return nil
        }
        return candidate
    }

    func delete(_ entry: CustomStickerEntry) {
        if let fileURL = resolvedSafeFileURL(filename: entry.filename) {
            try? FileManager.default.removeItem(at: fileURL)
        }
        cache[entry.filename] = nil
        var entries = list()
        entries.removeAll { $0.id == entry.id }
        saveIndex(entries)
    }

    func image(for entry: CustomStickerEntry) -> UIImage? {
        image(forURI: entry.localSourceURI)
    }

    func image(forURI uri: String) -> UIImage? {
        guard uri.hasPrefix("local-custom://") else { return nil }
        let filename = String(uri.dropFirst("local-custom://".count))
        guard let fileURL = resolvedSafeFileURL(filename: filename) else { return nil }
        if let cached = cache[filename] { return cached }
        guard let data = try? Data(contentsOf: fileURL), let img = UIImage(data: data) else { return nil }
        cache[filename] = img
        return img
    }

    private func saveIndex(_ entries: [CustomStickerEntry]) {
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    private func downscaleIfNeeded(_ image: UIImage, maxEdge: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > maxEdge else { return image }
        let scale = maxEdge / longest
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
