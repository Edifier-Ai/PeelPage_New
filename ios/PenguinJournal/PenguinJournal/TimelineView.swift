import PenguinCore
import SwiftUI

struct OnThisDayMemory: Identifiable {
    let id: UUID
    let entry: JournalEntry
    let badgeText: String
}

enum OnThisDayFinder {
    @MainActor
    static func find(in entries: [JournalEntry], today: String, app: AppModel) -> OnThisDayMemory? {
        guard let todayParts = DateKeys.parse(today),
              let todayYear = todayParts.year,
              let todayMonth = todayParts.month,
              let todayDay = todayParts.day else {
            return nil
        }

        let monthDaySuffix = String(format: "-%02d-%02d", todayMonth, todayDay)
        let yearMatches = entries
            .filter { $0.isRecorded && $0.entryDateKey.hasSuffix(monthDaySuffix) && $0.entryDateKey < today }
            .sorted { $0.entryDateKey > $1.entryDateKey }

        if let match = yearMatches.first,
           let matchYear = DateKeys.parse(match.entryDateKey)?.year {
            let diff = max(1, todayYear - matchYear)
            let badge = diff == 1 ? app.text("journal.memory.lastYear") : app.format("journal.memory.yearsAgo", diff)
            return OnThisDayMemory(id: match.id, entry: match, badgeText: badge)
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        if let lastMonthDate = calendar.date(byAdding: .month, value: -1, to: Date()) {
            let lastMonthKey = DateKeys.day(lastMonthDate, timeZone: .current)
            if let match = entries.first(where: { $0.isRecorded && $0.entryDateKey == lastMonthKey }) {
                return OnThisDayMemory(id: match.id, entry: match, badgeText: app.text("journal.memory.lastMonth"))
            }
        }

        return nil
    }
}

struct OnThisDayCard: View {
    @Environment(AppModel.self) private var app
    let memory: OnThisDayMemory
    var onOpen: (UUID) -> Void

    var body: some View {
        Button {
            onOpen(memory.entry.id)
        } label: {
            HStack(spacing: 12) {
                StickerArtwork(
                    name: memory.entry.moodStickerId,
                    label: "",
                    tint: Color(MoodCatalog.colorName(for: memory.entry.moodStickerId))
                )
                .frame(width: 52, height: 52)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(app.text("journal.memory.title"))
                            .font(.system(.caption, design: .rounded, weight: .bold))
                            .foregroundStyle(Palette.lavender)
                        Text("·")
                            .foregroundStyle(Palette.inkTertiary)
                        Text(memory.badgeText)
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    Text(memory.entry.title.isEmpty ? app.text("editor.untitled") : memory.entry.title)
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    if !memory.entry.displayPreviewText.isEmpty {
                        Text(memory.entry.displayPreviewText)
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.inkTertiary)
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .background(Color("lavenderSoft").opacity(0.45), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line))
        }
        .buttonStyle(.plain)
    }
}

struct JournalTimelineList: View {
    @Environment(AppModel.self) private var app
    let entries: [JournalEntry]
    var onOpen: (UUID) -> Void
    var onShareCard: ((JournalEntry) -> Void)? = nil
    var onExportPage: ((JournalEntry) -> Void)? = nil
    var onEditTags: ((JournalEntry) -> Void)? = nil
    var onDelete: ((JournalEntry) -> Void)? = nil

    @State private var collapsedMonths: Set<String> = []

    private var grouped: [(monthKey: String, items: [JournalEntry])] {
        let dict = Dictionary(grouping: entries) { DateKeys.month(fromDayKey: $0.entryDateKey) }
        return dict.keys.sorted(by: >).map { ($0, dict[$0] ?? []) }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            ForEach(grouped, id: \.monthKey) { section in
                let isCollapsed = collapsedMonths.contains(section.monthKey)
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        if isCollapsed {
                            collapsedMonths.remove(section.monthKey)
                        } else {
                            collapsedMonths.insert(section.monthKey)
                        }
                    } label: {
                        HStack {
                            Text(monthTitle(for: section.monthKey))
                                .font(.system(.subheadline, design: .rounded, weight: .bold).monospacedDigit())
                                .foregroundStyle(Palette.ink)
                            Text("(\(section.items.count))")
                                .font(.system(.caption, design: .rounded, weight: .semibold).monospacedDigit())
                                .foregroundStyle(Palette.inkSecondary)
                            Spacer()
                            Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        .frame(minHeight: 36)
                        .padding(.horizontal, 4)
                    }
                    .buttonStyle(.plain)

                    if !isCollapsed {
                        ForEach(section.items) { entry in
                            timelineRow(entry)
                        }
                    }
                }
            }
        }
    }

    private func timelineRow(_ entry: JournalEntry) -> some View {
        Button {
            onOpen(entry.id)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 4) {
                    Text(String(entry.entryDateKey.suffix(2)))
                        .font(.system(.headline, design: .rounded, weight: .bold).monospacedDigit())
                        .foregroundStyle(Palette.ink)
                    Circle()
                        .fill(Palette.lavender)
                        .frame(width: 8, height: 8)
                    Rectangle()
                        .fill(Palette.line)
                        .frame(width: 1.5)
                        .frame(maxHeight: .infinity)
                }
                .frame(width: 30)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        StickerArtwork(
                            name: entry.moodStickerId,
                            label: "",
                            tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
                        )
                        .frame(width: 32, height: 32)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(entry.createdAt.formatted(.dateTime.hour().minute().locale(Locale(identifier: app.languageCode))))
                                    .font(.system(.caption2, design: .rounded, weight: .medium).monospacedDigit())
                                    .foregroundStyle(Palette.inkSecondary)

                                if entry.isDraft {
                                    Text(app.text("home.draft"))
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .foregroundStyle(Palette.ink)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(Palette.butterSoft, in: Capsule())
                                        .overlay(Capsule().strokeBorder(Palette.coral.opacity(0.75), lineWidth: 1))
                                }
                            }

                            Text(entry.title.isEmpty ? app.text("editor.untitled") : entry.title)
                                .font(.system(.headline, design: .rounded))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 0)

                        if let data = entry.attachments?.first?.thumbnailData,
                           let uiImage = UIImage(data: data) {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    if !entry.displayPreviewText.isEmpty {
                        Text(entry.displayPreviewText)
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                    }

                    if !entry.activities.isEmpty || !entry.tags.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(entry.activities, id: \.self) { act in
                                Text(app.text("journal.act.\(act)"))
                                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(Color("sageSoft"), in: Capsule())
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            ForEach(entry.tags.prefix(4), id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                                    .lineLimit(1)
                                    .foregroundStyle(Palette.lavender)
                            }
                        }
                    }
                }
                .padding(12)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.line))
            }
            .multilineTextAlignment(.leading)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let onShareCard {
                Button {
                    onShareCard(entry)
                } label: {
                    Label(app.text("home.action.shareCard"), systemImage: "sparkles.rectangle.stack")
                }
            }
            if let onExportPage {
                Button {
                    onExportPage(entry)
                } label: {
                    Label(app.text("home.action.exportPage"), systemImage: "square.and.arrow.up")
                }
            }
            if let onEditTags {
                Button {
                    onEditTags(entry)
                } label: {
                    Label(app.text("journal.tags.edit"), systemImage: "tag")
                }
            }
            if let onDelete {
                Button(role: .destructive) {
                    onDelete(entry)
                } label: {
                    Label(app.text("editor.delete"), systemImage: "trash")
                }
            }
        }
    }

    private func monthTitle(for key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 2,
              let year = Int(parts[0]),
              let month = Int(parts[1]) else {
            return key
        }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        let calendar = Calendar(identifier: .gregorian)
        guard let date = calendar.date(from: comps) else { return key }
        return date.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: app.languageCode)))
    }
}
