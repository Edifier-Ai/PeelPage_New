import Foundation
import PenguinCore
import SwiftData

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
        return DateKeys.currentStreak(entryDates: dates, today: DateKeys.day(Date(), timeZone: .current))
    }
}
