import Foundation
import PenguinCore
import SwiftData
import UIKit

struct CollageSummary: Equatable {
    let hasUnlockedSticker: Bool
    let firstUnlockedStickerID: String?
    let unlockedStickerCounts: [String: Int]
}

@MainActor
enum CanvasSummaryCache {
    private struct CollageKey: Hashable {
        let id: UUID
        let updatedAt: Date
        let layoutHash: Int
    }

    private struct WordCountKey: Hashable {
        let id: UUID
        let updatedAt: Date
        let titleHash: Int
        let bodyByteCount: Int
        let previewHash: Int
        let layoutHash: Int
    }

    private static var collageTable: [CollageKey: CollageSummary] = [:]
    private static var wordCountTable: [WordCountKey: Int] = [:]
    private static var searchTextTable: [WordCountKey: String] = [:]

    private static func contentKey(for entry: JournalEntry) -> WordCountKey {
        WordCountKey(
            id: entry.id,
            updatedAt: entry.updatedAt,
            titleHash: entry.title.hashValue,
            bodyByteCount: entry.bodyRichData?.count ?? 0,
            previewHash: entry.plainTextPreview.hashValue,
            layoutHash: entry.canvasLayoutJSON.hashValue
        )
    }

    private static func decodedBodyString(for entry: JournalEntry) -> String {
        if let data = entry.bodyRichData {
            if let attr = try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            ), attr.length > 0 {
                return attr.string
            }
            if let attr = try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtfd],
                documentAttributes: nil
            ), attr.length > 0 {
                return attr.string
            }
        }
        return entry.plainTextPreview
    }

    static func fullSearchableText(for entry: JournalEntry) -> String {
        let key = contentKey(for: entry)
        if let cached = searchTextTable[key] {
            return cached
        }
        let bodyText = decodedBodyString(for: entry)
        let combined = [entry.title, bodyText, entry.plainTextPreview, entry.canvasTextSummary]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        if searchTextTable.count > 2048 {
            searchTextTable.removeAll(keepingCapacity: true)
        }
        searchTextTable[key] = combined
        return combined
    }

    static func summary(for entry: JournalEntry) -> CollageSummary {
        let key = CollageKey(
            id: entry.id,
            updatedAt: entry.updatedAt,
            layoutHash: entry.canvasLayoutJSON.hashValue
        )
        if let cached = collageTable[key] {
            return cached
        }
        let items = CanvasDocument.decodeLongStrip(entry.canvasLayoutJSON).items
        var firstSticker: String?
        var counts: [String: Int] = [:]
        for item in items where item.type == "sticker" && item.isPreviewLocked != true {
            if let stickerID = item.stickerId, !stickerID.isEmpty {
                if firstSticker == nil {
                    firstSticker = stickerID
                }
                counts[stickerID, default: 0] += 1
            }
        }
        let computed = CollageSummary(
            hasUnlockedSticker: firstSticker != nil,
            firstUnlockedStickerID: firstSticker,
            unlockedStickerCounts: counts
        )
        if collageTable.count > 2048 {
            collageTable.removeAll(keepingCapacity: true)
        }
        collageTable[key] = computed
        return computed
    }

    static func wordCount(for entry: JournalEntry) -> Int {
        let key = contentKey(for: entry)
        if let cached = wordCountTable[key] {
            return cached
        }
        let bodyText = decodedBodyString(for: entry)
        let combined = [entry.title, bodyText, entry.canvasTextSummary].joined(separator: "\n")
        let count = countCJKAndWords(in: combined)
        if wordCountTable.count > 2048 {
            wordCountTable.removeAll(keepingCapacity: true)
        }
        wordCountTable[key] = count
        return count
    }

    static func countCJKAndWords(in text: String) -> Int {
        var total = 0
        var inNonCJKWord = false

        for scalar in text.unicodeScalars {
            if isCJKOrKanaOrHangul(scalar) {
                if inNonCJKWord {
                    total += 1
                    inNonCJKWord = false
                }
                total += 1
            } else if CharacterSet.alphanumerics.contains(scalar) {
                inNonCJKWord = true
            } else if (scalar == "'" || scalar == "’" || scalar == "-") && inNonCJKWord {
                inNonCJKWord = true
            } else if inNonCJKWord {
                total += 1
                inNonCJKWord = false
            }
        }

        if inNonCJKWord {
            total += 1
        }
        return total
    }

    private static func isCJKOrKanaOrHangul(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3400...0x4DBF,   // CJK Unified Ideographs Extension A
             0x4E00...0x9FFF,   // CJK Unified Ideographs
             0xF900...0xFAFF,   // CJK Compatibility Ideographs
             0x20000...0x2EBEF, // CJK Unified Ideographs Extensions B–F
             0x2F800...0x2FA1F, // CJK Compatibility Ideographs Supplement
             0x30000...0x323AF, // CJK Unified Ideographs Extensions G–I
             0x3040...0x309F,   // Hiragana
             0x30A0...0x30FF,   // Katakana
             0x31F0...0x31FF,   // Katakana Phonetic Extensions
             0xFF66...0xFF9F,   // Halfwidth Katakana
             0x1100...0x11FF,   // Hangul Jamo
             0x3130...0x318F,   // Hangul Compatibility Jamo
             0xA960...0xA97F,   // Hangul Jamo Extended-A
             0xAC00...0xD7AF,   // Hangul Syllables
             0xD7B0...0xD7FF:   // Hangul Jamo Extended-B
            return true
        default:
            return false
        }
    }
}

enum StreakFreezeStore {
    private static let frozenKey = "peel.progress.streak.frozenDates"
    private static let lock = NSLock()
    private nonisolated(unsafe) static var activeUserID: String = ""

    static func setActiveUserID(_ userID: String) {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.lock()
        activeUserID = trimmed
        lock.unlock()
    }

    private static func resolvedUserID(_ explicitUserID: String) -> String {
        let trimmed = explicitUserID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        lock.lock()
        let current = activeUserID
        lock.unlock()
        return current
    }

    private static func scopedKey(userID: String) -> String {
        let resolved = resolvedUserID(userID)
        return resolved.isEmpty ? frozenKey : "\(frozenKey).\(resolved)"
    }

    static func frozenDates(userID: String = "") -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: scopedKey(userID: userID)) ?? [])
    }

    static func addFrozenDates(_ days: [String], userID: String = "") {
        guard !days.isEmpty else { return }
        let key = scopedKey(userID: userID)
        var set = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        set.formUnion(days)
        UserDefaults.standard.set(Array(set), forKey: key)
    }
}

enum JournalStore {
    @MainActor
    static func createToday(in context: ModelContext, folder: JournalFolder? = nil) -> UUID {
        create(on: DateKeys.day(Date(), timeZone: .current), in: context, folder: folder)
    }

    @MainActor
    static func create(on key: String, in context: ModelContext, folder: JournalFolder? = nil) -> UUID {
        let entry = JournalEntry(entryDateKey: key)
        entry.isDraft = true
        entry.folder = folder
        context.insert(entry)
        return entry.id
    }

    private static func combinedRecordedDateKeys(
        entries: [JournalEntry],
        jarRecords: [StickerJarRecord]?
    ) -> Set<String> {
        var dates = Set(entries.filter(\.isRecorded).map(\.entryDateKey))
        let resolvedJars: [StickerJarRecord]
        if let jarRecords {
            resolvedJars = jarRecords
        } else if Thread.isMainThread, let context = entries.first?.modelContext {
            resolvedJars = (try? context.fetch(FetchDescriptor<StickerJarRecord>())) ?? []
        } else {
            resolvedJars = []
        }
        for jar in resolvedJars where jar.entryId == nil {
            let day = jar.dayKey
            if !day.isEmpty {
                dates.insert(day)
            }
        }
        return dates
    }

    static func streak(
        entries: [JournalEntry],
        jarRecords: [StickerJarRecord]? = nil,
        userID: String = ""
    ) -> Int {
        if !userID.isEmpty {
            StreakFreezeStore.setActiveUserID(userID)
        }
        let dates = combinedRecordedDateKeys(entries: entries, jarRecords: jarRecords)
        let today = DateKeys.day(Date(), timeZone: .current)
        return StreakCalculator.evaluate(
            entryDates: dates,
            frozenDates: StreakFreezeStore.frozenDates(userID: userID),
            availableFreezes: 0,
            today: today
        ).streakDays
    }

    @MainActor
    static func evaluateAndApplyFreezes(
        entries: [JournalEntry],
        jarRecords: [StickerJarRecord]? = nil,
        commerce: CommerceService
    ) async -> StreakEvaluation {
        let userID = commerce.currentUserId
        StreakFreezeStore.setActiveUserID(userID)
        let dates = combinedRecordedDateKeys(entries: entries, jarRecords: jarRecords)
        let today = DateKeys.day(Date(), timeZone: .current)
        let available = commerce.quantity(of: StreakCalculator.freezeItemID)
        let existingFrozen = StreakFreezeStore.frozenDates(userID: userID)
        let eval = StreakCalculator.evaluate(
            entryDates: dates,
            frozenDates: existingFrozen,
            availableFreezes: available,
            today: today
        )
        guard !eval.newlyFrozenDates.isEmpty else {
            return eval
        }

        var appliedDays: [String] = []
        for day in eval.newlyFrozenDates {
            if await commerce.applyStreakFreeze(forDateKey: day) {
                appliedDays.append(day)
            }
        }
        if !appliedDays.isEmpty {
            StreakFreezeStore.addFrozenDates(appliedDays, userID: userID)
        }
        if appliedDays.count == eval.newlyFrozenDates.count {
            return eval
        }
        return StreakCalculator.evaluate(
            entryDates: dates,
            frozenDates: StreakFreezeStore.frozenDates(userID: userID),
            availableFreezes: 0,
            today: today
        )
    }

    @MainActor
    @discardableResult
    static func purgeExpiredSoftDeletedEntries(in context: ModelContext, olderThanDays: Int = 30) -> Int {
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -max(1, olderThanDays), to: Date()) else {
            return 0
        }
        let expired = (try? context.fetch(FetchDescriptor<JournalEntry>(
            predicate: #Predicate { $0.isDeletedSoft && $0.updatedAt < cutoff }
        ))) ?? []
        guard !expired.isEmpty else { return 0 }
        let expiredIDs = Set(expired.map(\.id))
        if let jars = try? context.fetch(FetchDescriptor<StickerJarRecord>()) {
            for jar in jars {
                if let entryID = jar.entryId, expiredIDs.contains(entryID) {
                    context.delete(jar)
                }
            }
        }
        for entry in expired {
            context.delete(entry)
        }
        try? context.save()
        return expired.count
    }
}
