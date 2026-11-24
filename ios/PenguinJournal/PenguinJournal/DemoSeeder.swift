import Foundation
import PenguinCore
import SwiftData

#if DEBUG
enum DemoSeeder {
    static var isDemoLaunch: Bool {
        let args = CommandLine.arguments
        guard let idx = args.firstIndex(of: "-peelDemo") else { return false }
        if idx + 1 < args.count {
            let next = args[idx + 1]
            if !next.hasPrefix("-") {
                return (next as NSString).boolValue
            }
        }
        return true
    }

    static var launchRouteURL: URL? {
        let args = CommandLine.arguments
        guard let idx = args.firstIndex(of: "-peelRoute"), idx + 1 < args.count else { return nil }
        return URL(string: args[idx + 1])
    }

    @MainActor
    static func seedIfNeeded(app: AppModel) {
        guard isDemoLaunch else { return }
        app.isLocked = false
        if app.mode.isEmpty {
            app.chooseMode("penguin")
        }
        if app.commerce.balance < 500 {
            app.commerce.profile.fishBalance = 520
            try? app.commerce.context.save()
        }
        if app.penguin.state.name.isEmpty {
            app.penguin.state.name = "Pip"
            app.penguin.state.adoptedAt = Date().addingTimeInterval(-30 * 86_400)
            app.penguin.state.affectionXP = 140
            app.penguin.state.hunger = 85
            app.penguin.save()
        }

        let context = app.journalContainer.mainContext
        let existingCount = (try? context.fetchCount(FetchDescriptor<JournalEntry>())) ?? 0
        guard existingCount < 5 else { return }

        let moods = [
            "stk_mood_happy", "stk_mood_cozy", "stk_mood_calm", "stk_mood_coffee",
            "stk_mood_rainy", "stk_mood_star", "stk_mood_cocoa", "stk_mood_sleepy"
        ]
        let titles = [
            "Morning cocoa by the window",
            "Quiet walk in crisp air",
            "Finished a chapter before bed",
            "Warm soup and rainy afternoon",
            "Small wins today",
            "Starry sky on the walk home"
        ]
        let previews = [
            "Took ten slow minutes to breathe, jot down three small things I am grateful for, and watch the snow settle.",
            "Tried a new oat latte at the corner cafe and sketched a tiny penguin in the margin.",
            "Felt a bit tired after lunch, so I kept the evening simple and cozy."
        ]

        let todayKey = DateKeys.day(Date(), timeZone: .current)
        let currentMonth = DateKeys.month(fromDayKey: todayKey)

        for offset in 0..<30 {
            guard let dayKey = DateKeys.addingDays(todayKey, -offset) else { continue }
            let entry = JournalEntry(entryDateKey: dayKey)
            let mood = moods[offset % moods.count]
            entry.title = titles[offset % titles.count]
            entry.plainTextPreview = previews[offset % previews.count]
            entry.moodStickerId = mood
            entry.isDraft = false
            entry.rewardClaimed = true
            let date = Date().addingTimeInterval(Double(-offset) * 86_400)
            entry.createdAt = date
            entry.updatedAt = date
            context.insert(entry)

            if DateKeys.month(fromDayKey: dayKey) == currentMonth {
                let jar = StickerJarRecord(monthKey: currentMonth, entryId: entry.id, stickerId: mood)
                jar.normalizedX = 0.25 + Double((offset * 17) % 50) / 100.0
                jar.normalizedY = 0.35 + Double((offset * 23) % 45) / 100.0
                jar.rotationRadians = Double((offset % 7) - 3) * 0.12
                context.insert(jar)
            }
        }
        try? context.save()
    }
}
#endif
