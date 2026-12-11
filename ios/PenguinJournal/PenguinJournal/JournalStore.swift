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
        let layoutHash: Int
    }

    private static var collageTable: [CollageKey: CollageSummary] = [:]
    private static var wordCountTable: [WordCountKey: Int] = [:]

    static func summary(for entry: JournalEntry) -> CollageSummary {
        let key = CollageKey(
            id: entry.id,
            updatedAt: entry.updatedAt,
            layoutHash: entry.canvasLayoutJSON.hashValue
        )
        if let cached = collageTable[key] {
            return cached
        }
        let items = CanvasItem.decodeJSON(entry.canvasLayoutJSON).items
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
        let key = WordCountKey(id: entry.id, updatedAt: entry.updatedAt, layoutHash: entry.canvasLayoutJSON.hashValue)
        if let cached = wordCountTable[key] {
            return cached
        }
        let bodyText: String = {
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
        }()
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

    static func frozenDates() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: frozenKey) ?? [])
    }

    static func addFrozenDates(_ days: [String]) {
        guard !days.isEmpty else { return }
        var set = frozenDates()
        set.formUnion(days)
        UserDefaults.standard.set(Array(set), forKey: frozenKey)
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

    static func streak(entries: [JournalEntry]) -> Int {
        let dates = Set(entries.filter(\.isRecorded).map(\.entryDateKey))
        let today = DateKeys.day(Date(), timeZone: .current)
        return StreakCalculator.evaluate(
            entryDates: dates,
            frozenDates: StreakFreezeStore.frozenDates(),
            availableFreezes: 0,
            today: today
        ).streakDays
    }

    @MainActor
    static func evaluateAndApplyFreezes(entries: [JournalEntry], commerce: CommerceService) async -> StreakEvaluation {
        let dates = Set(entries.filter(\.isRecorded).map(\.entryDateKey))
        let today = DateKeys.day(Date(), timeZone: .current)
        let available = commerce.quantity(of: StreakCalculator.freezeItemID)
        let eval = StreakCalculator.evaluate(
            entryDates: dates,
            frozenDates: StreakFreezeStore.frozenDates(),
            availableFreezes: available,
            today: today
        )
        if !eval.newlyFrozenDates.isEmpty {
            StreakFreezeStore.addFrozenDates(eval.newlyFrozenDates)
            if let freezeItem = commerce.items.first(where: { $0.id == StreakCalculator.freezeItemID }) {
                for day in eval.newlyFrozenDates {
                    _ = await commerce.consume(item: freezeItem, quantity: 1, context: "freeze:\(day)")
                }
            }
        }
        return eval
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
