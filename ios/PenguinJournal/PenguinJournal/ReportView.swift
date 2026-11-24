import PenguinCore
import SwiftUI

struct ReportView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    let entries: [JournalEntry]
    @State var selectedMonth: Date
    @State private var tab = 0
    @State private var selectedPixelEntry: JournalEntry?

    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: app.languageCode)
        cal.timeZone = .current
        return cal
    }

    private var recorded: [JournalEntry] {
        entries.filter(\.isRecorded)
    }

    private var monthKey: String {
        let parts = calendar.dateComponents([.year, .month], from: selectedMonth)
        return String(format: "%04d-%02d", parts.year ?? 2026, parts.month ?? 1)
    }

    private var yearNumber: Int {
        calendar.component(.year, from: selectedMonth)
    }

    private var monthEntries: [JournalEntry] {
        recorded.filter { $0.entryDateKey.hasPrefix(monthKey) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Picker("", selection: $tab) {
                        Text(app.text("journal.report.monthly")).tag(0)
                        Text(app.text("journal.report.yearPixels")).tag(1)
                    }
                    .pickerStyle(.segmented)

                    if tab == 0 {
                        monthlySection
                    } else {
                        yearInPixelsSection
                    }
                }
                .padding(20)
            }
            .background(Palette.canvas)
            .navigationTitle(app.text("journal.report.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
        }
    }

    private var monthlySection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button { shiftMonth(-1) } label: {
                    Image(systemName: "chevron.left")
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 44, height: 44)
                }
                Spacer()
                Text(selectedMonth.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: app.languageCode))))
                    .font(.system(.headline, design: .rounded).monospacedDigit())
                    .foregroundStyle(Palette.ink)
                Spacer()
                Button { shiftMonth(1) } label: {
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 44, height: 44)
                }
            }

            if monthEntries.isEmpty {
                EmptyStage(
                    asset: .emptyJournal,
                    title: app.text("journal.report.title"),
                    bodyText: app.text("journal.report.empty")
                )
            } else {
                HStack(spacing: 10) {
                    statCard(
                        value: "\(monthEntries.count)",
                        label: app.text("journal.report.entries"),
                        tint: Color("butterSoft")
                    )
                    statCard(
                        value: "\(longestStreak(in: monthEntries))",
                        label: app.text("journal.report.longestStreak"),
                        tint: Color("sageSoft")
                    )
                    statCard(
                        value: "\(wordCount(in: monthEntries))",
                        label: app.text("journal.report.words"),
                        tint: Color("lavenderSoft")
                    )
                }

                moodBreakdownCard
                topStickersCard
            }
        }
    }

    private func statCard(value: String, label: String, tint: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(.title2, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(Palette.ink)
            Text(label)
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .padding(.horizontal, 8)
        .background(tint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.line))
    }

    private var moodBreakdownCard: some View {
        let counts = Dictionary(grouping: monthEntries, by: \.moodStickerId)
            .mapValues(\.count)
            .sorted { $0.value > $1.value }
        let total = max(1, monthEntries.count)

        return VStack(alignment: .leading, spacing: 12) {
            Text(app.text("journal.report.moodMix"))
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Palette.ink)

            ForEach(counts, id: \.key) { moodID, count in
                HStack(spacing: 10) {
                    StickerArtwork(
                        name: moodID,
                        label: "",
                        tint: Color(MoodCatalog.colorName(for: moodID))
                    )
                    .frame(width: 32, height: 32)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(app.text(MoodCatalog.labelKey(for: moodID)))
                                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                            Spacer()
                            Text("\(count)")
                                .font(.system(.caption, design: .rounded, weight: .bold).monospacedDigit())
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        GeometryReader { proxy in
                            let ratio = CGFloat(count) / CGFloat(total)
                            ZStack(alignment: .leading) {
                                Capsule().fill(Palette.elevated)
                                Capsule()
                                    .fill(Color(MoodCatalog.colorName(for: moodID)))
                                    .frame(width: max(12, proxy.size.width * ratio))
                            }
                        }
                        .frame(height: 10)
                    }
                }
            }
        }
        .padding(16)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line))
    }

    @ViewBuilder
    private var topStickersCard: some View {
        let stickerCounts: [(id: String, count: Int)] = {
            var counts: [String: Int] = [:]
            for entry in monthEntries {
                for item in CanvasItem.decodeJSON(entry.canvasLayoutJSON).items
                where item.type == "sticker" && item.isPreviewLocked != true {
                    if let stickerID = item.stickerId {
                        counts[stickerID, default: 0] += 1
                    }
                }
            }
            return counts.sorted { $0.value > $1.value }.prefix(6).map { ($0.key, $0.value) }
        }()

        if !stickerCounts.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(app.text("journal.report.topStickers"))
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Palette.ink)

                HStack(spacing: 12) {
                    ForEach(stickerCounts, id: \.id) { item in
                        VStack(spacing: 4) {
                            StickerArtwork(name: item.id, label: "", tint: Color("glacierSoft"))
                                .frame(width: 40, height: 40)
                            Text("×\(item.count)")
                                .font(.system(.caption2, design: .rounded, weight: .bold).monospacedDigit())
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(16)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line))
        }
    }

    private var yearInPixelsSection: some View {
        let yearPrefix = String(format: "%04d-", yearNumber)
        let yearMap: [String: JournalEntry] = Dictionary(
            recorded
                .filter { $0.entryDateKey.hasPrefix(yearPrefix) }
                .map { ($0.entryDateKey, $0) },
            uniquingKeysWith: { first, second in first.updatedAt >= second.updatedAt ? first : second }
        )

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button { shiftYear(-1) } label: {
                    Image(systemName: "chevron.left")
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 44, height: 44)
                }
                Spacer()
                Text(String(yearNumber))
                    .font(.system(.headline, design: .rounded).monospacedDigit())
                    .foregroundStyle(Palette.ink)
                Spacer()
                Button { shiftYear(1) } label: {
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 44, height: 44)
                }
            }

            Text(app.text("journal.report.pixelsHint"))
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Palette.inkSecondary)

            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Text("")
                        .frame(width: 22)
                    ForEach(1...12, id: \.self) { m in
                        Text("\(m)")
                            .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(maxWidth: .infinity)
                    }
                }

                ForEach(1...31, id: \.self) { day in
                    HStack(spacing: 4) {
                        Text("\(day)")
                            .font(.system(size: 9, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Palette.inkTertiary)
                            .frame(width: 22, alignment: .trailing)

                        ForEach(1...12, id: \.self) { month in
                            let key = DateKeys.format(year: yearNumber, month: month, day: day)
                            let validDay = isValidDate(year: yearNumber, month: month, day: day)
                            if validDay {
                                let entry = yearMap[key]
                                Button {
                                    selectedPixelEntry = entry
                                } label: {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(entry.map { Color(MoodCatalog.colorName(for: $0.moodStickerId)) } ?? Palette.elevated)
                                        .frame(maxWidth: .infinity, minHeight: 13, maxHeight: 13)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(key)
                            } else {
                                Color.clear
                                    .frame(maxWidth: .infinity, minHeight: 13, maxHeight: 13)
                            }
                        }
                    }
                }
            }
            .padding(12)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.line))

            if let entry = selectedPixelEntry {
                HStack(spacing: 12) {
                    StickerArtwork(
                        name: entry.moodStickerId,
                        label: "",
                        tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
                    )
                    .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.entryDateKey)
                            .font(.system(.caption, design: .rounded).monospacedDigit())
                            .foregroundStyle(Palette.inkSecondary)
                        Text(entry.title.isEmpty ? app.text("editor.untitled") : entry.title)
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(12)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line))
            }
        }
    }

    private func shiftMonth(_ delta: Int) {
        if let next = calendar.date(byAdding: .month, value: delta, to: selectedMonth) {
            selectedMonth = next
        }
    }

    private func shiftYear(_ delta: Int) {
        if let next = calendar.date(byAdding: .year, value: delta, to: selectedMonth) {
            selectedMonth = next
        }
    }

    private func isValidDate(year: Int, month: Int, day: Int) -> Bool {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        guard let date = calendar.date(from: comps) else { return false }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        return check.year == year && check.month == month && check.day == day
    }

    private func longestStreak(in items: [JournalEntry]) -> Int {
        let sortedDays = Set(items.map(\.entryDateKey)).sorted()
        guard !sortedDays.isEmpty else { return 0 }
        var best = 1
        var current = 1
        for i in 1..<sortedDays.count {
            if DateKeys.addingDays(sortedDays[i - 1], 1) == sortedDays[i] {
                current += 1
                best = max(best, current)
            } else {
                current = 1
            }
        }
        return best
    }

    private func wordCount(in items: [JournalEntry]) -> Int {
        items.reduce(0) { total, entry in
            let text = entry.title + " " + entry.plainTextPreview
            let words = text.split { $0.isWhitespace || $0.isNewline }.count
            return total + max(words, text.trimmingCharacters(in: .whitespacesAndNewlines).count > 0 ? 1 : 0)
        }
    }
}
