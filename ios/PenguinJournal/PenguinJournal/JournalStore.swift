import Foundation
import PenguinCore
import SwiftData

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
}
