import PenguinCore
import SwiftData
import SwiftUI

enum MoodCatalog {
    struct MoodOption: Identifiable {
        let id: String
        let labelKey: String
        let colorName: String
    }

    static let all: [MoodOption] = [
        MoodOption(id: "stk_mood_happy", labelKey: "mood.happy", colorName: "butterSoft"),
        MoodOption(id: "stk_mood_cozy", labelKey: "mood.cozy", colorName: "lavenderSoft"),
        MoodOption(id: "stk_mood_calm", labelKey: "mood.calm", colorName: "glacierSoft"),
        MoodOption(id: "stk_mood_coffee", labelKey: "mood.coffee", colorName: "paperKraft"),
        MoodOption(id: "stk_mood_cocoa", labelKey: "mood.cocoa", colorName: "butterSoft"),
        MoodOption(id: "stk_mood_rainy", labelKey: "mood.rainy", colorName: "glacierSoft"),
        MoodOption(id: "stk_mood_star", labelKey: "mood.star", colorName: "lavenderSoft"),
        MoodOption(id: "stk_mood_cheer", labelKey: "mood.cheer", colorName: "sageSoft"),
        MoodOption(id: "stk_mood_sleepy", labelKey: "mood.sleepy", colorName: "lavenderSoft"),
        MoodOption(id: "stk_mood_shy", labelKey: "mood.shy", colorName: "accentCoralSoft"),
        MoodOption(id: "stk_mood_fish", labelKey: "mood.fish", colorName: "butterSoft"),
        MoodOption(id: "stk_mood_writing", labelKey: "mood.writing", colorName: "sageSoft")
    ]

    static func colorName(for moodID: String) -> String {
        all.first { $0.id == moodID }?.colorName ?? "glacierSoft"
    }

    static func labelKey(for moodID: String) -> String {
        all.first { $0.id == moodID }?.labelKey ?? "mood.calm"
    }
}

enum ActivityCatalog {
    struct ActivityOption: Identifiable {
        let id: String
        let icon: String
        var labelKey: String { "journal.act.\(id)" }
    }

    static let all: [ActivityOption] = [
        ActivityOption(id: "coffee", icon: "cup.and.saucer.fill"),
        ActivityOption(id: "walk", icon: "figure.walk"),
        ActivityOption(id: "reading", icon: "book.fill"),
        ActivityOption(id: "work", icon: "laptopcomputer"),
        ActivityOption(id: "exercise", icon: "figure.run"),
        ActivityOption(id: "friends", icon: "person.2.fill"),
        ActivityOption(id: "cooking", icon: "fork.knife"),
        ActivityOption(id: "music", icon: "music.note"),
        ActivityOption(id: "rest", icon: "moon.zzz.fill"),
        ActivityOption(id: "movie", icon: "film.fill")
    ]
}

struct QuickCheckInSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var existingEntry: JournalEntry?
    @State private var selectedMood: String = "stk_mood_happy"
    @State private var selectedActivities: [String] = []
    @State private var quickNote: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(app.text("journal.checkin.moodPrompt"))
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Palette.ink)

                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                            ForEach(MoodCatalog.all) { mood in
                                let isSelected = selectedMood == mood.id
                                Button {
                                    selectedMood = mood.id
                                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                                } label: {
                                    VStack(spacing: 4) {
                                        StickerArtwork(name: mood.id, label: app.text(mood.labelKey), tint: Color(mood.colorName))
                                            .frame(width: 48, height: 48)
                                        Text(app.text(mood.labelKey))
                                            .font(.system(.caption2, design: .rounded, weight: .semibold))
                                            .foregroundStyle(isSelected ? Palette.ink : Palette.inkSecondary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 74)
                                    .padding(.vertical, 4)
                                    .background(
                                        isSelected ? Color(mood.colorName) : Palette.surface,
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(isSelected ? Palette.lavender : Palette.line, lineWidth: isSelected ? 2 : 1)
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(app.text("journal.checkin.activityPrompt"))
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Palette.ink)

                        FlowLayout(spacing: 8) {
                            ForEach(ActivityCatalog.all) { activity in
                                let isSelected = selectedActivities.contains(activity.id)
                                Button {
                                    toggleActivity(activity.id)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: activity.icon)
                                            .font(.system(size: 13, weight: .semibold))
                                        Text(app.text(activity.labelKey))
                                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(isSelected ? Color("sageSoft") : Palette.surface, in: Capsule())
                                    .overlay(Capsule().strokeBorder(isSelected ? Palette.sage : Palette.line, lineWidth: isSelected ? 1.5 : 1))
                                    .foregroundStyle(Palette.ink)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }
                        }
                    }

                    TextField(app.text("editor.placeholder"), text: $quickNote)
                        .font(.system(.body, design: .rounded))
                        .padding(12)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line))

                    Button(app.text("journal.checkin.save")) {
                        saveCheckIn()
                    }
                    .buttonStyle(PaperButtonStyle())
                    .frame(maxWidth: .infinity)
                }
                .padding(20)
            }
            .background(Palette.canvas)
            .navigationTitle(app.text("journal.checkin.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.cancel")) { dismiss() }
                }
            }
        }
        .onAppear {
            if let existingEntry {
                selectedMood = existingEntry.moodStickerId
                selectedActivities = existingEntry.activities
            }
        }
    }

    private func toggleActivity(_ id: String) {
        if let idx = selectedActivities.firstIndex(of: id) {
            selectedActivities.remove(at: idx)
        } else if selectedActivities.count < 3 {
            selectedActivities.append(id)
        } else {
            selectedActivities.removeFirst()
            selectedActivities.append(id)
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func saveCheckIn() {
        let today = DateKeys.day(Date(), timeZone: .current)
        let entry: JournalEntry
        if let existingEntry {
            entry = existingEntry
        } else {
            entry = JournalEntry(entryDateKey: today)
            context.insert(entry)
        }

        entry.moodStickerId = selectedMood
        entry.activities = selectedActivities
        let trimmedNote = quickNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNote.isEmpty {
            if entry.title.isEmpty {
                entry.title = trimmedNote
            }
            if entry.plainTextPreview.isEmpty {
                entry.plainTextPreview = trimmedNote
            }
        }
        entry.isDraft = false
        entry.updatedAt = Date()

        let monthKey = DateKeys.month(fromDayKey: today)
        let existingJar = (try? context.fetch(FetchDescriptor<StickerJarRecord>()))?
            .first { $0.entryId == entry.id && $0.monthKey == monthKey }
        if let existingJar {
            existingJar.stickerId = selectedMood
        } else {
            let jar = StickerJarRecord(monthKey: monthKey, entryId: entry.id, stickerId: selectedMood)
            context.insert(jar)
        }

        var grantedFish = 0
        if !entry.rewardClaimed {
            let allEntries = (try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []
            let decision = app.commerce.reward(
                entryID: entry.id.uuidString,
                dateKey: today,
                streakDays: JournalStore.streak(entries: allEntries),
                alreadyClaimed: false
            )
            entry.rewardClaimed = true
            grantedFish = decision.totalFish
        }

        do {
            try context.save()
            if grantedFish > 0 {
                app.showToast(app.format("journal.checkin.saved", grantedFish))
                Task { await app.commerce.flushRewards() }
            } else {
                app.showToast(app.text("journal.checkin.savedNoFish"))
            }
            dismiss()
        } catch {
            context.rollback()
            app.showToast(app.text("editor.saveFailed"))
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
