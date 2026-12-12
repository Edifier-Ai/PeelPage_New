import PenguinCore
import SwiftData
import SwiftUI

private struct PixelMonthSelection: Identifiable, Equatable {
    let year: Int
    let month: Int

    var id: String {
        String(format: "%04d-%02d", year, month)
    }
}

private struct PixelDaySummary {
    let dateKey: String
    let moodStickerID: String
    let entry: JournalEntry?
    let standaloneDrops: [StickerJarRecord]
}

struct ReportView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let entries: [JournalEntry]
    @Query(sort: \StickerJarRecord.createdAt) private var jarRecords: [StickerJarRecord]
    @State var selectedMonth: Date
    @State private var tab = 0
    @State private var selectedPixelDayKey: String?
    @State private var selectedPixelMonth: PixelMonthSelection?

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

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

    private var standaloneMonthJarRecords: [StickerJarRecord] {
        jarRecords.filter {
            $0.entryId == nil && ($0.monthKey == monthKey || $0.dayKey.hasPrefix(monthKey))
        }
    }

    private var monthMoodIDs: [String] {
        monthEntries.map(\.moodStickerId) + standaloneMonthJarRecords.map(\.stickerId)
    }

    private var monthRecordedCount: Int {
        let entryDays = Set(monthEntries.map(\.entryDateKey))
        let standaloneOnlyDays = Set(
            standaloneMonthJarRecords
                .map(\.dayKey)
                .filter { $0.hasPrefix(monthKey) }
        ).subtracting(entryDays)
        return monthEntries.count + standaloneOnlyDays.count
    }

    private var reportTabs: [WashiSegmentItem<Int>] {
        [
            WashiSegmentItem(value: 0, title: app.text("journal.report.monthly"), tapeStyle: .lavender),
            WashiSegmentItem(value: 1, title: app.text("journal.report.yearPixels"), tapeStyle: .sageGrid)
        ]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    WashiSegmentBar(
                        selection: $tab,
                        items: reportTabs,
                        style: .washiTape,
                        quietMode: quietMode
                    )

                    if tab == 0 {
                        monthlySection
                    } else {
                        yearInPixelsSection
                    }
                }
                .padding(20)
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055, seed: 0x5250_5254))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("journal.report.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) {
                        PeelHaptics.soft(intensity: 0.5, quietMode: quietMode)
                        dismiss()
                    }
                    .font(PeelTypography.body(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                }
            }
            .sheet(item: $selectedPixelMonth) { selection in
                monthPixelDayPickerSheet(for: selection)
            }
        }
    }

    private var monthlySection: some View {
        VStack(alignment: .leading, spacing: 18) {
            periodNavigator(
                title: selectedMonth.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: app.languageCode))),
                onPrevious: { shiftMonth(-1) },
                onNext: { shiftMonth(1) }
            )

            if monthEntries.isEmpty && standaloneMonthJarRecords.isEmpty {
                DeckledPaperCard(
                    fill: Palette.paperCream,
                    padding: EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12),
                    seed: 17
                ) {
                    EmptyStage(
                        asset: .emptyJournal,
                        title: app.text("journal.report.title"),
                        bodyText: app.text("journal.report.empty")
                    )
                }
            } else {
                HStack(spacing: 10) {
                    statCard(
                        value: "\(monthRecordedCount)",
                        label: app.text("journal.report.entries"),
                        tint: Palette.butterSoft,
                        tapeStyle: .butter,
                        seed: 19
                    )
                    statCard(
                        value: "\(longestStreak(entries: monthEntries, standaloneDrops: standaloneMonthJarRecords))",
                        label: app.text("journal.report.longestStreak"),
                        tint: Palette.sageSoft,
                        tapeStyle: .sageGrid,
                        seed: 23
                    )
                    statCard(
                        value: "\(totalWords(in: monthEntries))",
                        label: app.text("journal.report.words"),
                        tint: Palette.lavenderSoft,
                        tapeStyle: .lavender,
                        seed: 31
                    )
                }
                .padding(.top, 4)

                moodBreakdownCard
                topStickersCard
            }
        }
    }

    private func periodNavigator(
        title: String,
        onPrevious: @escaping () -> Void,
        onNext: @escaping () -> Void
    ) -> some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10),
            seed: 11
        ) {
            HStack {
                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                        onPrevious()
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(PeelTypography.body(size: 15, weight: .bold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 44, height: 44)
                        .background(Palette.canvas, in: Circle())
                        .overlay(Circle().strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 0.9))
                }
                .buttonStyle(.plain)

                Spacer()

                Text(title)
                    .font(PeelTypography.sectionTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Spacer()

                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                        onNext()
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(PeelTypography.body(size: 15, weight: .bold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 44, height: 44)
                        .background(Palette.canvas, in: Circle())
                        .overlay(Circle().strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 0.9))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func statCard(
        value: String,
        label: String,
        tint: Color,
        tapeStyle: WashiTapeStyle,
        seed: Int
    ) -> some View {
        DeckledPaperCard(
            fill: tint,
            padding: EdgeInsets(top: 16, leading: 8, bottom: 14, trailing: 8),
            seed: seed
        ) {
            VStack(spacing: 4) {
                Text(value)
                    .font(PeelTypography.handwritten(size: 27, relativeTo: .title2, uiStyle: .title2, fallbackWeight: .bold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(label)
                    .font(PeelTypography.body(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: tapeStyle, width: 46, height: 14, rotationDegrees: seed.isMultiple(of: 2) ? 1.5 : -1.5)
                .offset(y: -5)
        }
    }

    private var moodBreakdownCard: some View {
        let counts = Dictionary(grouping: monthMoodIDs, by: { $0 })
            .mapValues(\.count)
            .sorted { $0.value > $1.value }
        let total = max(1, monthMoodIDs.count)

        return DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 20, leading: 16, bottom: 18, trailing: 16),
            seed: 43
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Text(app.text("journal.report.moodMix"))
                    .font(PeelTypography.cardTitle)
                    .foregroundStyle(Palette.ink)

                ForEach(counts, id: \.key) { moodID, count in
                    HStack(spacing: 10) {
                        StickerArtwork(
                            name: moodID,
                            label: "",
                            tint: Color(MoodCatalog.colorName(for: moodID))
                        )
                        .frame(width: 34, height: 34)

                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(app.text(MoodCatalog.labelKey(for: moodID)))
                                    .font(PeelTypography.body(size: 14, weight: .semibold))
                                    .foregroundStyle(Palette.ink)
                                Spacer()
                                Text("\(count)")
                                    .font(PeelTypography.fishDigits(size: 13, weight: .bold))
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            GeometryReader { proxy in
                                let ratio = CGFloat(count) / CGFloat(total)
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Palette.elevated)
                                        .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.4), lineWidth: 0.7))
                                    Capsule()
                                        .fill(Color(MoodCatalog.colorName(for: moodID)))
                                        .overlay(Capsule().strokeBorder(Palette.ink.opacity(0.12), lineWidth: 0.6))
                                        .frame(width: max(14, proxy.size.width * ratio))
                                }
                            }
                            .frame(height: 11)
                        }
                    }
                }
            }
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: .coral, width: 84, height: 18, rotationDegrees: -1.4)
                .offset(y: -7)
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private var topStickersCard: some View {
        let stickerCounts: [(id: String, count: Int)] = {
            var counts: [String: Int] = [:]
            for entry in monthEntries {
                for (stickerID, tally) in CanvasSummaryCache.summary(for: entry).unlockedStickerCounts {
                    counts[stickerID, default: 0] += tally
                }
            }
            return counts.sorted { $0.value > $1.value }.prefix(6).map { ($0.key, $0.value) }
        }()

        if !stickerCounts.isEmpty {
            DeckledPaperCard(
                fill: Palette.paperCream,
                padding: EdgeInsets(top: 20, leading: 16, bottom: 16, trailing: 16),
                seed: 59
            ) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(app.text("journal.report.topStickers"))
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)

                    HStack(spacing: 12) {
                        ForEach(stickerCounts, id: \.id) { item in
                            VStack(spacing: 5) {
                                StickerArtwork(name: item.id, label: "", tint: Palette.glacierSoft)
                                    .frame(width: 42, height: 42)
                                Text("×\(item.count)")
                                    .font(PeelTypography.fishDigits(size: 12, weight: .bold))
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity)
                            .background(Palette.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 0.8)
                            )
                        }
                    }
                }
            }
            .overlay(alignment: .top) {
                WashiTapeStrip(style: .sageGrid, width: 82, height: 18, rotationDegrees: 1.2)
                    .offset(y: -7)
            }
            .padding(.top, 4)
        }
    }

    // MARK: - Year in Pixels (>= 48pt Tappable Month Rows + Day-Picker Sheet)

    private func yearDayMap(for year: Int) -> [String: PixelDaySummary] {
        let prefix = String(format: "%04d-", year)
        let entryByDay = Dictionary(
            recorded
                .filter { $0.entryDateKey.hasPrefix(prefix) }
                .map { ($0.entryDateKey, $0) },
            uniquingKeysWith: { first, second in first.updatedAt >= second.updatedAt ? first : second }
        )
        let dropsByDay = Dictionary(
            grouping: jarRecords.filter { $0.entryId == nil && $0.dayKey.hasPrefix(prefix) },
            by: \.dayKey
        ).mapValues { list in
            list.sorted { $0.createdAt > $1.createdAt }
        }

        let allKeys = Set(entryByDay.keys).union(dropsByDay.keys)
        var result: [String: PixelDaySummary] = [:]
        result.reserveCapacity(allKeys.count)

        for key in allKeys {
            let entry = entryByDay[key]
            let drops = dropsByDay[key] ?? []
            let latestDrop = drops.first
            let resolvedMood: String
            switch (entry, latestDrop) {
            case let (e?, d?):
                resolvedMood = d.createdAt > e.updatedAt ? d.stickerId : e.moodStickerId
            case let (e?, nil):
                resolvedMood = e.moodStickerId
            case let (nil, d?):
                resolvedMood = d.stickerId
            case (nil, nil):
                continue
            }
            result[key] = PixelDaySummary(
                dateKey: key,
                moodStickerID: resolvedMood,
                entry: entry,
                standaloneDrops: drops
            )
        }
        return result
    }

    private var yearInPixelsSection: some View {
        let yearMap = yearDayMap(for: yearNumber)

        return VStack(alignment: .leading, spacing: 16) {
            periodNavigator(
                title: String(yearNumber),
                onPrevious: { shiftYear(-1) },
                onNext: { shiftYear(1) }
            )

            Text(app.text("report.pixels.tapMonthHint"))
                .font(PeelTypography.body(size: 13.5, weight: .medium))
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, 4)

            DeckledPaperCard(
                fill: Palette.paperCream,
                padding: EdgeInsets(top: 16, leading: 12, bottom: 12, trailing: 12),
                seed: 67
            ) {
                VStack(spacing: 6) {
                    ForEach(1...12, id: \.self) { month in
                        tappableMonthPixelRow(month: month, yearMap: yearMap)
                    }
                }
            }
            .overlay(alignment: .top) {
                WashiTapeStrip(style: .lavender, width: 88, height: 18, rotationDegrees: -1.1)
                    .offset(y: -7)
            }
            .padding(.top, 2)

            if let dayKey = selectedPixelDayKey, let summary = yearMap[dayKey] {
                pixelDayPreviewCard(summary)
            }
        }
    }

    private func tappableMonthPixelRow(month: Int, yearMap: [String: PixelDaySummary]) -> some View {
        let totalDays = daysInMonth(year: yearNumber, month: month)
        let firstHalf = Array(1...min(16, totalDays))
        let secondHalf = totalDays > 16 ? Array(17...totalDays) : []
        let monthPrefix = String(format: "%04d-%02d-", yearNumber, month)
        let recordedCount = yearMap.keys.filter { $0.hasPrefix(monthPrefix) }.count

        return Button {
            PeelHaptics.selection(quietMode: quietMode)
            selectedPixelMonth = PixelMonthSelection(year: yearNumber, month: month)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(shortMonthLabel(month))
                        .font(PeelTypography.body(size: 13, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    if recordedCount > 0 {
                        Text("×\(recordedCount)")
                            .font(PeelTypography.fishDigits(size: 10.5, weight: .semibold))
                            .foregroundStyle(Palette.lavender)
                    }
                }
                .frame(width: 44, alignment: .leading)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 3) {
                        ForEach(firstHalf, id: \.self) { day in
                            pixelSwatch(day: day, month: month, yearMap: yearMap)
                        }
                    }
                    HStack(spacing: 3) {
                        ForEach(secondHalf, id: \.self) { day in
                            pixelSwatch(day: day, month: month, yearMap: yearMap)
                        }
                        if secondHalf.count < 16 {
                            ForEach(0..<(16 - secondHalf.count), id: \.self) { _ in
                                Color.clear
                                    .frame(maxWidth: .infinity, minHeight: 9, maxHeight: 9)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.inkTertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(
                Palette.canvas.opacity(recordedCount > 0 ? 0.92 : 0.55),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Palette.stitchLine.opacity(recordedCount > 0 ? 0.65 : 0.35), lineWidth: 0.85)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel("\(fullMonthTitle(year: yearNumber, month: month)) · \(recordedCount)")
    }

    private func pixelSwatch(day: Int, month: Int, yearMap: [String: PixelDaySummary]) -> some View {
        let key = DateKeys.format(year: yearNumber, month: month, day: day)
        let summary = yearMap[key]
        let isSelected = selectedPixelDayKey == key && summary != nil
        return RoundedRectangle(cornerRadius: 2.8, style: .continuous)
            .fill(summary.map { Color(MoodCatalog.colorName(for: $0.moodStickerID)) } ?? Palette.elevated)
            .overlay {
                RoundedRectangle(cornerRadius: 2.8, style: .continuous)
                    .strokeBorder(
                        isSelected ? Palette.ink : Palette.stitchLine.opacity(summary == nil ? 0.24 : 0.58),
                        lineWidth: isSelected ? 1.3 : 0.5
                    )
            }
            .frame(maxWidth: .infinity, minHeight: 9, maxHeight: 9)
    }

    private func monthPixelDayPickerSheet(for selection: PixelMonthSelection) -> some View {
        let yearMap = yearDayMap(for: selection.year)
        let totalDays = daysInMonth(year: selection.year, month: selection.month)
        let leadingBlankCount: Int = {
            var comps = DateComponents()
            comps.year = selection.year
            comps.month = selection.month
            comps.day = 1
            guard let start = calendar.date(from: comps) else { return 0 }
            let weekday = calendar.component(.weekday, from: start)
            return (weekday - calendar.firstWeekday + 7) % 7
        }()
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(app.text("report.pixels.monthSheetHint"))
                        .font(PeelTypography.body(size: 13.5, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)

                    DeckledPaperCard(
                        fill: Palette.paperCream,
                        padding: EdgeInsets(top: 16, leading: 12, bottom: 14, trailing: 12),
                        seed: 71
                    ) {
                        VStack(spacing: 8) {
                            HStack(spacing: 6) {
                                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                                    Text(symbol)
                                        .font(PeelTypography.body(size: 12, weight: .semibold))
                                        .foregroundStyle(Palette.inkSecondary)
                                        .frame(maxWidth: .infinity)
                                }
                            }

                            LazyVGrid(columns: columns, spacing: 6) {
                                ForEach(0..<leadingBlankCount, id: \.self) { idx in
                                    Color.clear
                                        .frame(minHeight: 46)
                                        .id("blank-\(idx)")
                                }

                                ForEach(1...totalDays, id: \.self) { day in
                                    let key = DateKeys.format(year: selection.year, month: selection.month, day: day)
                                    let summary = yearMap[key]
                                    let isSelected = selectedPixelDayKey == key && summary != nil

                                    if let summary {
                                        Button {
                                            PeelHaptics.selection(quietMode: quietMode)
                                            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                                                selectedPixelDayKey = key
                                            }
                                        } label: {
                                            VStack(spacing: 2) {
                                                Text("\(day)")
                                                    .font(PeelTypography.fishDigits(size: 10.5, weight: .bold))
                                                    .foregroundStyle(Palette.ink)
                                                StickerArtwork(
                                                    name: summary.moodStickerID,
                                                    label: "",
                                                    tint: Color(MoodCatalog.colorName(for: summary.moodStickerID))
                                                )
                                                .frame(width: 24, height: 24)
                                            }
                                            .frame(maxWidth: .infinity, minHeight: 48)
                                            .background(
                                                Color(MoodCatalog.colorName(for: summary.moodStickerID)),
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .strokeBorder(
                                                        isSelected ? Palette.ink : Palette.stitchLine.opacity(0.65),
                                                        lineWidth: isSelected ? 1.8 : 0.8
                                                    )
                                            )
                                            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        }
                                        .buttonStyle(StickerPressStyle(selected: isSelected))
                                        .accessibilityLabel("\(key) · \(app.text(MoodCatalog.labelKey(for: summary.moodStickerID)))")
                                    } else {
                                        VStack(spacing: 2) {
                                            Text("\(day)")
                                                .font(PeelTypography.fishDigits(size: 11, weight: .medium))
                                                .foregroundStyle(Palette.inkTertiary)
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 48)
                                        .background(
                                            Palette.elevated.opacity(0.65),
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(Palette.stitchLine.opacity(0.3), lineWidth: 0.6)
                                        )
                                        .accessibilityHidden(true)
                                    }
                                }
                            }
                        }
                    }

                    if let dayKey = selectedPixelDayKey,
                       dayKey.hasPrefix(selection.id),
                       let selectedSummary = yearMap[dayKey] {
                        pixelDayPreviewCard(selectedSummary)
                    } else if let firstOfMonth = (1...totalDays).lazy.compactMap({ d in
                        yearMap[DateKeys.format(year: selection.year, month: selection.month, day: d)]
                    }).first {
                        pixelDayPreviewCard(firstOfMonth)
                    } else {
                        Text(app.text("cal.empty"))
                            .font(PeelTypography.body(size: 14))
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 8)
                    }
                }
                .padding(20)
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05, seed: 79))
                    .ignoresSafeArea()
            }
            .navigationTitle(fullMonthTitle(year: selection.year, month: selection.month))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) {
                        selectedPixelMonth = nil
                    }
                    .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private func pixelDayPreviewCard(_ summary: PixelDaySummary) -> some View {
        if let entry = summary.entry {
            pixelEntryPreviewCard(entry)
        } else {
            DeckledPaperCard(
                fill: Palette.butterSoft.opacity(0.68),
                padding: EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14),
                seed: 73
            ) {
                HStack(spacing: 12) {
                    StickerArtwork(
                        name: summary.moodStickerID,
                        label: "",
                        tint: Color(MoodCatalog.colorName(for: summary.moodStickerID))
                    )
                    .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(summary.dateKey)
                                .font(PeelTypography.fishDigits(size: 12, weight: .semibold))
                                .foregroundStyle(Palette.inkSecondary)
                            Text("·")
                                .foregroundStyle(Palette.inkTertiary)
                            Text(app.text("cal.daySheet.moodDrops"))
                                .font(PeelTypography.body(size: 12, weight: .semibold))
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        let uniqueLabels: [String] = {
                            var seen = Set<String>()
                            return summary.standaloneDrops.compactMap { drop in
                                guard seen.insert(drop.stickerId).inserted else { return nil }
                                return app.text(MoodCatalog.labelKey(for: drop.stickerId))
                            }
                        }()
                        Text(uniqueLabels.joined(separator: " · "))
                            .font(PeelTypography.cardTitle)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func pixelEntryPreviewCard(_ entry: JournalEntry) -> some View {
        DeckledPaperCard(
            fill: Palette.butterSoft.opacity(0.68),
            padding: EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14),
            seed: 73
        ) {
            HStack(spacing: 12) {
                StickerArtwork(
                    name: entry.moodStickerId,
                    label: "",
                    tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
                )
                .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(entry.entryDateKey)
                            .font(PeelTypography.fishDigits(size: 12, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                        Text("·")
                            .foregroundStyle(Palette.inkTertiary)
                        Text(app.text(MoodCatalog.labelKey(for: entry.moodStickerId)))
                            .font(PeelTypography.body(size: 12, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    Text(entry.title.isEmpty ? app.text("editor.untitled") : entry.title)
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    if !entry.displayPreviewText.isEmpty {
                        Text(entry.displayPreviewText)
                            .font(PeelTypography.body(size: 13))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        guard !symbols.isEmpty else { return ["S", "M", "T", "W", "T", "F", "S"] }
        let start = max(0, (calendar.firstWeekday - 1) % symbols.count)
        return Array(symbols[start...]) + Array(symbols[..<start])
    }

    private func shortMonthLabel(_ month: Int) -> String {
        var comps = DateComponents()
        comps.year = yearNumber
        comps.month = month
        comps.day = 1
        guard let date = calendar.date(from: comps) else { return "\(month)" }
        return date.formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: app.languageCode)))
    }

    private func fullMonthTitle(year: Int, month: Int) -> String {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        guard let date = calendar.date(from: comps) else { return "\(year)-\(month)" }
        return date.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: app.languageCode)))
    }

    private func daysInMonth(year: Int, month: Int) -> Int {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        guard let date = calendar.date(from: comps),
              let range = calendar.range(of: .day, in: .month, for: date) else {
            return 30
        }
        return range.count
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

    private func longestStreak(entries items: [JournalEntry], standaloneDrops: [StickerJarRecord]) -> Int {
        var daySet = Set(items.map(\.entryDateKey))
        for drop in standaloneDrops {
            let day = drop.dayKey
            if day.hasPrefix(monthKey) {
                daySet.insert(day)
            }
        }
        let sortedDays = daySet.sorted()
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

    private func totalWords(in items: [JournalEntry]) -> Int {
        items.reduce(0) { total, entry in
            total + CanvasSummaryCache.wordCount(for: entry)
        }
    }
}
