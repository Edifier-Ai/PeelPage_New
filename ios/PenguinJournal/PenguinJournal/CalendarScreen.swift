import CoreMotion
import PenguinCore
import SpriteKit
import SwiftData
import SwiftUI
import UIKit

private enum CalendarLens: Int, Hashable, CaseIterable {
    case moods = 0
    case stickers = 1
    case photos = 2
}

private struct CalendarDaySlot: Identifiable, Hashable {
    let id: String
    let dateKey: String
    let dayNumber: Int
    let isCurrentMonth: Bool
    let isToday: Bool
    let isFuture: Bool
}

struct CalendarScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \JournalEntry.entryDateKey) private var entries: [JournalEntry]
    var open: (UUID) -> Void

    @State private var month = Date()
    // BUG-3 fix: default to Moods lens so recorded days burst with colorful penguin mood stickers.
    @State private var lens: CalendarLens = .moods
    @State private var showJar = false
    @State private var showReport = false
    @State private var selectedDay: String?
    @State private var nextEntry: UUID?
    @State private var bouncingDayKey: String?

    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.locale = Locale(identifier: app.languageCode)
        value.timeZone = .current
        return value
    }

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var todayKey: String {
        DateKeys.day(Date(), timeZone: .current)
    }

    var body: some View {
        let _ = app.commerce.snapshot
        GeometryReader { proxy in
            ZStack {
                Palette.paperCream
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        VStack(spacing: 10) {
                            monthHeader
                                .padding(.horizontal, 12)

                            WashiSegmentBar(
                                selection: $lens,
                                items: [
                                    WashiSegmentItem(value: .moods, title: app.text("cal.lens.moods"), tapeStyle: .lavender),
                                    WashiSegmentItem(value: .stickers, title: app.text("cal.sticker"), tapeStyle: .butter),
                                    WashiSegmentItem(value: .photos, title: app.text("cal.photo"), tapeStyle: .sageGrid)
                                ],
                                style: .washiTape,
                                quietMode: quietMode
                            )
                            .padding(.horizontal, 16)

                            weekdayHeader
                                .padding(.horizontal, 16)
                                .padding(.top, 2)

                            plannerGrid
                                .padding(.horizontal, 16)

                            if monthEntries.isEmpty {
                                emptyMonthSlip
                                    .padding(.horizontal, 16)
                                    .padding(.top, 4)
                            }
                        }
                        .padding(.top, 8)

                        Spacer(minLength: 10)

                        woodenDeskShowcase
                    }
                    .frame(minHeight: proxy.size.height)
                }
            }
        }
        .onChange(of: app.isLocked) { _, locked in
            if locked {
                nextEntry = nil
                selectedDay = nil
                showJar = false
                showReport = false
            }
        }
        .sheet(isPresented: Binding(get: { selectedDay != nil }, set: { if !$0 { selectedDay = nil } }), onDismiss: {
            if let id = nextEntry {
                nextEntry = nil
                open(id)
            }
        }) {
            if let key = selectedDay {
                dayEntriesSheet(for: key)
            }
        }
        .sheet(isPresented: $showJar) {
            StickerJarView(monthKey: monthKey, monthName: monthShortName, entries: monthEntries) { entryID in
                showJar = false
                open(entryID)
            }
        }
        .sheet(isPresented: $showReport) {
            ReportView(entries: entries, selectedMonth: month)
        }
    }

    // MARK: - Month Header

    private var monthHeader: some View {
        HStack(spacing: 4) {
            HStack(spacing: 2) {
                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    shift(-1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.text("cal.prevMonth"))

                Text(monthTitle)
                    .font(PeelTypography.displayTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)

                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    shift(1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.text("cal.nextMonth"))
            }

            Spacer(minLength: 8)

            FishChip(amount: app.commerce.balance) {
                app.showLedger = true
            }
        }
    }

    // MARK: - Weekday Row & Dotted Planner Grid

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        guard !symbols.isEmpty else { return ["S", "M", "T", "W", "T", "F", "S"] }
        let start = max(0, (calendar.firstWeekday - 1) % symbols.count)
        return Array(symbols[start...]) + Array(symbols[..<start])
    }

    private var weekdayHeader: some View {
        HStack(spacing: 0) {
            ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(PeelTypography.body(size: 13.5, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var plannerGrid: some View {
        let slots = daySlots
        let rowCount = max(1, slots.count / 7)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

        return LazyVGrid(columns: columns, spacing: 0) {
            ForEach(slots) { slot in
                dayCell(slot)
            }
        }
        .background {
            DottedPlannerGridLines(rows: rowCount, columns: 7)
                .stroke(
                    Palette.stitchLine.opacity(0.65),
                    style: StrokeStyle(lineWidth: 0.9, lineCap: .round, dash: [2, 3])
                )
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func dayCell(_ slot: CalendarDaySlot) -> some View {
        if !slot.isCurrentMonth {
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(slot.dayNumber)")
                    .font(PeelTypography.body(size: 11, weight: .regular).monospacedDigit())
                    .foregroundStyle(Palette.inkTertiary.opacity(0.45))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 4)
                    .padding(.trailing, 5)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .accessibilityHidden(true)
        } else {
            let dayEntries = records(on: slot.dateKey)
            let hasEntry = !dayEntries.isEmpty
            let isBouncing = bouncingDayKey == slot.dateKey
            let tilt = deterministicTilt(for: slot.dayNumber)

            Button {
                triggerDayTap(slot.dateKey)
            } label: {
                ZStack {
                    VStack(spacing: 1) {
                        Text("\(slot.dayNumber)")
                            .font(PeelTypography.body(size: 11, weight: hasEntry || slot.isToday ? .semibold : .medium).monospacedDigit())
                            .foregroundStyle(dayNumberColor(slot: slot, hasEntry: hasEntry))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 3)
                            .padding(.leading, 5)

                        if let entry = dayEntries.first {
                            dayArtwork(entry, dayEntries: dayEntries, tilt: tilt)
                                .scaleEffect(isBouncing ? 1.16 : 1.0)
                                .animation(
                                    PeelMotion.animation(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode),
                                    value: isBouncing
                                )
                        } else {
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if slot.isToday {
                        HandDrawnCoralCircle()
                            .stroke(
                                Palette.coral.opacity(0.88),
                                style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                            )
                            .padding(.horizontal, -3)
                            .padding(.vertical, -2)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 64)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(slot.dateKey)
        }
    }

    private func dayNumberColor(slot: CalendarDaySlot, hasEntry: Bool) -> Color {
        if slot.isToday { return Palette.ink }
        if slot.isFuture { return Palette.inkTertiary.opacity(0.68) }
        return hasEntry ? Palette.ink : Palette.inkSecondary.opacity(0.78)
    }

    private func triggerDayTap(_ dateKey: String) {
        PeelHaptics.selection(quietMode: quietMode)
        if !reduceMotion && !quietMode {
            bouncingDayKey = dateKey
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(160))
                if bouncingDayKey == dateKey {
                    bouncingDayKey = nil
                }
            }
        }
        selectedDay = dateKey
    }

    @ViewBuilder
    private func dayArtwork(_ entry: JournalEntry, dayEntries: [JournalEntry], tilt: Double) -> some View {
        switch lens {
        case .moods:
            StickerArtwork(
                name: entry.moodStickerId,
                label: "",
                tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
            )
            .frame(width: 40, height: 40)
            .rotationEffect(.degrees(tilt))
            .shadow(color: Palette.shadow.opacity(0.12), radius: 2, x: 0, y: 1.5)

        case .stickers:
            let canvasSticker = dayEntries.lazy.compactMap { page in
                CanvasItem.decodeJSON(page.canvasLayoutJSON).items
                    .first { $0.type == "sticker" && $0.isPreviewLocked != true }?.stickerId
            }.first
            // BUG-3 fix: fall back to the entry's mood sticker rather than identical notebook icons.
            let resolvedSticker = canvasSticker ?? entry.moodStickerId
            StickerArtwork(
                name: resolvedSticker,
                label: "",
                tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
            )
            .frame(width: 40, height: 40)
            .rotationEffect(.degrees(tilt))
            .shadow(color: Palette.shadow.opacity(0.12), radius: 2, x: 0, y: 1.5)

        case .photos:
            if let data = dayEntries.lazy.compactMap({ $0.attachments?.first?.thumbnailData ?? $0.attachments?.first?.originalData }).first,
               let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .padding(3)
                    .padding(.bottom, 3)
                    .background(Palette.stickerWhite, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Palette.stitchLine.opacity(0.45), lineWidth: 0.7)
                    )
                    .shadow(color: Palette.shadow.opacity(0.14), radius: 2.5, x: 0, y: 1.5)
                    .rotationEffect(.degrees(tilt))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Palette.sageSoft.opacity(0.5))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Palette.stitchLine.opacity(0.5), style: StrokeStyle(lineWidth: 0.9, dash: [2.5, 2]))
                        )
                    StickerArtwork(
                        name: entry.moodStickerId,
                        label: "",
                        tint: Palette.sageSoft
                    )
                    .frame(width: 22, height: 22)
                    .opacity(0.42)
                }
                .frame(width: 34, height: 34)
                .rotationEffect(.degrees(tilt * 0.6))
            }
        }
    }

    // MARK: - Empty Month Slip

    private var emptyMonthSlip: some View {
        DeckledPaperCard(
            fill: Palette.surface,
            padding: EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14),
            grainOpacity: 0.04,
            seed: 29
        ) {
            HStack(spacing: 12) {
                StickerImageView(asset: .emptyJournal, size: CGSize(width: 44, height: 44), tiltDegrees: -4)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.text("journal.cal.emptyTitle"))
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)
                    Text(app.text("cal.empty"))
                        .font(PeelTypography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                }
                Spacer(minLength: 4)
                StitchedPillButton(app.text("cal.write"), role: .sage, compact: true) {
                    open(JournalStore.createToday(in: context))
                }
            }
        }
    }

    // MARK: - Wooden Desk Strip Showcase (Mood Jar + Paperclip Mood Report)

    private var woodenDeskShowcase: some View {
        ZStack(alignment: .bottom) {
            woodenDeskPlank

            HStack(alignment: .bottom, spacing: 18) {
                moodJarDeskButton
                    .flightAnchor(.moodJar)

                Spacer(minLength: 8)

                moodReportDeskButton
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    private var woodenDeskPlank: some View {
        Color.clear
            .frame(height: 68)
            .overlay {
                if let floorImage = UIImage(named: "scene_floor_oak") {
                    Image(uiImage: floorImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    LinearGradient(
                        colors: [Palette.woodWarm, Palette.woodWarm.opacity(0.86)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .clipped()
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Palette.woodDark.opacity(0.55))
                    .frame(height: 1.5)
            }
            .shadow(color: Palette.shadow.opacity(0.10), radius: 6, x: 0, y: -2)
            .accessibilityHidden(true)
    }

    private var moodJarDeskButton: some View {
        let previewMoods = Array(monthEntries.prefix(8))
        return Button {
            PeelHaptics.soft(intensity: 0.7, quietMode: quietMode)
            SoundPlayer.shared.playSFX(.stickerDrop, quietMode: quietMode)
            showJar = true
        } label: {
            ZStack(alignment: .topTrailing) {
                ZStack(alignment: .bottom) {
                    // Warm desk contact shadow beneath the Mason jar
                    Ellipse()
                        .fill(Palette.woodDark.opacity(0.32))
                        .frame(width: 82, height: 14)
                        .blur(radius: 3)
                        .offset(y: 4)

                    // Miniature mood stickers physically piled inside the glass jar belly
                    jarStickerPile(entries: previewMoods)
                        .offset(y: -11)

                    // Illustrated translucent glass Mason jar overlaid on top
                    Group {
                        if let jarImage = UIImage(named: "obj_mood_jar") {
                            Image(uiImage: jarImage)
                                .resizable()
                                .scaledToFit()
                        } else {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(Palette.stitchLine, lineWidth: 2)
                                .background(Palette.glacierSoft.opacity(0.25), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                    }
                    .frame(width: 102, height: 144)
                }

                // Hanging kraft paper tag tied to the jar's twine collar
                jarHangingTag
                    .offset(x: 20, y: 24)
            }
            .padding(.trailing, 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(app.format("cal.jarTag", monthShortName))
        .accessibilityHint(app.text("cal.jar.openHint"))
    }

    private func jarStickerPile(entries: [JournalEntry]) -> some View {
        let placements: [(x: CGFloat, y: CGFloat, tilt: Double, size: CGFloat)] = [
            (-19, 24, -14, 32),
            (18, 25, 13, 32),
            (0, 22, -4, 33),
            (-21, 1, -18, 30),
            (19, 3, 16, 30),
            (-1, -1, 7, 31),
            (-12, -20, -11, 28),
            (13, -18, 12, 28)
        ]
        return ZStack {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                let slot = placements[index % placements.count]
                StickerArtwork(
                    name: entry.moodStickerId,
                    label: "",
                    tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
                )
                .frame(width: slot.size, height: slot.size)
                .rotationEffect(.degrees(slot.tilt))
                .offset(x: slot.x, y: slot.y)
            }
        }
        .frame(width: 78, height: 90)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .allowsHitTesting(false)
    }

    private var jarHangingTag: some View {
        VStack(spacing: 2) {
            Circle()
                .strokeBorder(Palette.woodDark.opacity(0.75), lineWidth: 1.2)
                .background(Circle().fill(Palette.paperCream))
                .frame(width: 6, height: 6)

            Text(app.format("cal.jarTag", monthShortName))
                .font(PeelTypography.handwritten(size: 12.5, relativeTo: .caption, uiStyle: .caption1, fallbackWeight: .semibold))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .frame(width: 54)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Palette.kraft)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Palette.woodDark.opacity(0.65), lineWidth: 1)
        )
        .shadow(color: Palette.shadow.opacity(0.18), radius: 3, x: 0, y: 2)
        .rotationEffect(.degrees(22))
        .allowsHitTesting(false)
    }

    private var moodReportDeskButton: some View {
        let count = monthEntries.count
        let caption = count > 0
            ? app.format("cal.reportSummary", count)
            : app.text("journal.report.title")

        return Button {
            PeelHaptics.soft(intensity: 0.7, quietMode: quietMode)
            showReport = true
        } label: {
            ZStack(alignment: .bottom) {
                Ellipse()
                    .fill(Palette.woodDark.opacity(0.30))
                    .frame(width: 118, height: 14)
                    .blur(radius: 3)
                    .offset(y: 4)

                Group {
                    if let reportCard = UIImage(named: "stk_ui_paperclip_report") {
                        Image(uiImage: reportCard)
                            .resizable()
                            .scaledToFit()
                    } else {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Palette.paperCream)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Palette.stitchLine, lineWidth: 1.2)
                            )
                    }
                }
                .frame(width: 138, height: 136)
                .shadow(color: Palette.shadow.opacity(0.16), radius: 5, x: 0, y: 3)

                // Crisp caption pill anchored cleanly on the tabletop card's lower margin
                Text(caption)
                    .font(PeelTypography.body(size: 10.5, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Palette.paperCream.opacity(0.94), in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 0.7))
                    .offset(x: -3, y: -15)
                    .rotationEffect(.degrees(2.2))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(caption)
        .accessibilityHint(app.text("cal.report.openHint"))
    }

    // MARK: - Day Entries Sheet

    private func dayEntriesSheet(for key: String) -> some View {
        let dayRecords = records(on: key)
        return NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if dayRecords.isEmpty {
                            Text(app.text("cal.daySheet.empty"))
                                .font(PeelTypography.body)
                                .foregroundStyle(Palette.inkSecondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 18)
                        } else {
                            Text(app.text("cal.daySheet.entries"))
                                .font(PeelTypography.cardTitle)
                                .foregroundStyle(Palette.inkSecondary)

                            ForEach(dayRecords) { entry in
                                Button {
                                    PeelHaptics.selection(quietMode: quietMode)
                                    nextEntry = entry.id
                                    selectedDay = nil
                                } label: {
                                    HStack(spacing: 12) {
                                        StickerArtwork(
                                            name: entry.moodStickerId,
                                            label: "",
                                            tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
                                        )
                                        .frame(width: 44, height: 44)
                                        .rotationEffect(.degrees(-3))

                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(entry.title.isEmpty ? app.text("editor.untitled") : entry.title)
                                                .font(PeelTypography.cardTitle)
                                                .foregroundStyle(Palette.ink)
                                                .lineLimit(1)
                                            if !entry.plainTextPreview.isEmpty {
                                                Text(entry.plainTextPreview)
                                                    .font(PeelTypography.body(size: 14))
                                                    .foregroundStyle(Palette.inkSecondary)
                                                    .lineLimit(2)
                                            }
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Palette.inkTertiary)
                                    }
                                    .padding(14)
                                    .frame(minHeight: 60)
                                    .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        StitchedPillButton(app.text("cal.writeDay"), role: .primary, fullWidth: true) {
                            nextEntry = JournalStore.create(on: key, in: context)
                            selectedDay = nil
                        }
                        .padding(.top, 6)
                    }
                    .padding(20)
                }
            }
            .navigationTitle(formattedDayTitle(key))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { selectedDay = nil }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Calendar Helpers

    private var monthKey: String {
        let parts = calendar.dateComponents([.year, .month], from: month)
        return String(format: "%04d-%02d", parts.year ?? 2026, parts.month ?? 1)
    }

    private var monthTitle: String {
        month.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: app.languageCode)))
    }

    private var monthShortName: String {
        month.formatted(.dateTime.month(.wide).locale(Locale(identifier: app.languageCode)))
    }

    private var monthEntries: [JournalEntry] {
        entries.filter { $0.isRecorded && $0.entryDateKey.hasPrefix(monthKey) }
    }

    private var daySlots: [CalendarDaySlot] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let range = calendar.range(of: .day, in: .month, for: month) else { return [] }

        let weekday = calendar.component(.weekday, from: interval.start)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        var result: [CalendarDaySlot] = []

        // Leading adjacent-month days
        if leading > 0 {
            for offset in stride(from: leading, through: 1, by: -1) {
                if let prevDate = calendar.date(byAdding: .day, value: -offset, to: interval.start) {
                    let dayNum = calendar.component(.day, from: prevDate)
                    let key = DateKeys.day(prevDate, timeZone: .current)
                    result.append(CalendarDaySlot(
                        id: "lead-\(key)",
                        dateKey: key,
                        dayNumber: dayNum,
                        isCurrentMonth: false,
                        isToday: false,
                        isFuture: false
                    ))
                }
            }
        }

        // Current-month days
        let today = todayKey
        for day in range {
            var parts = calendar.dateComponents([.year, .month], from: month)
            parts.day = day
            if let date = calendar.date(from: parts) {
                let key = DateKeys.day(date, timeZone: .current)
                result.append(CalendarDaySlot(
                    id: key,
                    dateKey: key,
                    dayNumber: day,
                    isCurrentMonth: true,
                    isToday: key == today,
                    isFuture: key > today
                ))
            }
        }

        // Trailing adjacent-month days to complete the final planner row
        let remainder = result.count % 7
        let trailing = remainder == 0 ? 0 : (7 - remainder)
        if trailing > 0 {
            for offset in 0..<trailing {
                if let nextDate = calendar.date(byAdding: .day, value: offset, to: interval.end) {
                    let dayNum = calendar.component(.day, from: nextDate)
                    let key = DateKeys.day(nextDate, timeZone: .current)
                    result.append(CalendarDaySlot(
                        id: "trail-\(key)",
                        dateKey: key,
                        dayNumber: dayNum,
                        isCurrentMonth: false,
                        isToday: false,
                        isFuture: true
                    ))
                }
            }
        }

        return result
    }

    private func records(on key: String) -> [JournalEntry] {
        entries.filter { $0.entryDateKey == key && $0.isRecorded }.sorted { $0.createdAt > $1.createdAt }
    }

    private func deterministicTilt(for dayNumber: Int) -> Double {
        let angles: [Double] = [-3.8, 3.2, -2.4, 4.0, -3.0, 2.2, -1.6, 3.6, -4.0, 1.8]
        return angles[abs(dayNumber * 7 + 3) % angles.count]
    }

    private func formattedDayTitle(_ key: String) -> String {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return key }
        var comps = DateComponents()
        comps.year = parts[0]
        comps.month = parts[1]
        comps.day = parts[2]
        guard let date = calendar.date(from: comps) else { return key }
        return date.formatted(.dateTime.month(.abbreviated).day().year().locale(Locale(identifier: app.languageCode)))
    }

    private func shift(_ delta: Int) {
        if let next = calendar.date(byAdding: .month, value: delta, to: month) {
            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                month = next
            }
        }
    }
}

// MARK: - Hand-Drawn Planner Shapes

private struct DottedPlannerGridLines: Shape {
    let rows: Int
    let columns: Int

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard rows > 0, columns > 0 else { return path }

        let colWidth = rect.width / CGFloat(columns)
        let rowHeight = rect.height / CGFloat(rows)

        // Horizontal planner lines (including top & bottom framing lines)
        for r in 0...rows {
            let y = rect.minY + CGFloat(r) * rowHeight
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }

        // Vertical planner lines
        for c in 0...columns {
            let x = rect.minX + CGFloat(c) * colWidth
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
        }

        return path
    }
}

private struct HandDrawnCoralCircle: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let cy = rect.midY + 1
        let rx = rect.width * 0.53
        let ry = rect.height * 0.51
        let steps = 42

        var path = Path()
        // Slightly over-drawn (0 to 2.12*pi) organic hand-sketched pencil loop
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let theta = -0.35 + t * (.pi * 2.10)
            let wobble = 1.0 + 0.032 * sin(theta * 3.0 + 0.6) + 0.020 * cos(theta * 5.0)
            let x = cx + cos(theta) * rx * CGFloat(wobble)
            let y = cy + sin(theta) * ry * CGFloat(wobble)
            let point = CGPoint(x: x, y: y)
            if i == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path
    }
}

// MARK: - StickerJarView (Glass Mason Jar Physics Showcase)

struct StickerJarView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let monthKey: String
    var monthName: String = ""
    let entries: [JournalEntry]
    var onOpenEntry: ((UUID) -> Void)? = nil

    @Query private var records: [StickerJarRecord]
    @State private var motion = CMMotionManager()
    @State private var tappedEntry: JournalEntry?
    @State private var showMonthCard = false
    @State private var claiming = false

    private static let claimedMonthsKey = "peel.jar.claimedMonths"

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var isMonthClaimed: Bool {
        let claimed = UserDefaults.standard.stringArray(forKey: Self.claimedMonthsKey) ?? []
        return claimed.contains(monthKey)
    }

    private var jarTitle: String {
        monthName.isEmpty ? app.text("cal.jar") : app.format("cal.jarTag", monthName)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()

                VStack(spacing: 12) {
                    if jarItems.isEmpty {
                        Spacer()
                        VStack(spacing: 16) {
                            if let jarImage = UIImage(named: "obj_mood_jar") {
                                Image(uiImage: jarImage)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 140, height: 200)
                                    .opacity(0.82)
                            }
                            Text(jarTitle)
                                .font(PeelTypography.pageTitle)
                                .foregroundStyle(Palette.ink)
                            Text(app.text("cal.jarEmpty"))
                                .font(PeelTypography.body)
                                .foregroundStyle(Palette.inkSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
                        }
                        Spacer()
                    } else {
                        Text(app.text("journal.jar.tapHint"))
                            .font(PeelTypography.handwrittenNote)
                            .foregroundStyle(Palette.inkSecondary)
                            .padding(.top, 6)

                        // Illustrated Mason glass jar framing the live SpriteKit physics simulation
                        GeometryReader { jarProxy in
                            let jarHeight = max(260, jarProxy.size.height - 8)
                            let jarWidth = min(jarProxy.size.width - 24, jarHeight * (333.0 / 512.0))

                            ZStack {
                                // Soft tinted glass body backing
                                RoundedRectangle(cornerRadius: jarWidth * 0.14, style: .continuous)
                                    .fill(Palette.glacierSoft.opacity(0.22))
                                    .frame(width: jarWidth * 0.84, height: jarHeight * 0.72)
                                    .offset(y: jarHeight * 0.09)

                                // Transparent SpriteKit physics jar inside the glass walls
                                JarRepresentable(
                                    items: jarItems,
                                    motion: motion,
                                    paused: app.editorOpen || reduceMotion || quietMode,
                                    onTapEntry: { id in
                                        if let match = entries.first(where: { $0.id == id }) {
                                            PeelHaptics.soft(intensity: 0.7, quietMode: quietMode)
                                            SoundPlayer.shared.playSFX(.stickerDrop, quietMode: quietMode)
                                            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                                                tappedEntry = match
                                            }
                                        }
                                    },
                                    onSettle: { settled in
                                        save(settled)
                                    }
                                )
                                .frame(width: jarWidth * 0.86, height: jarHeight * 0.73)
                                .offset(y: jarHeight * 0.09)
                                .clipShape(RoundedRectangle(cornerRadius: jarWidth * 0.14, style: .continuous))

                                // Illustrated clear glass Mason jar & twine overlaid on top
                                if let jarImage = UIImage(named: "obj_mood_jar") {
                                    Image(uiImage: jarImage)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: jarWidth, height: jarHeight)
                                        .allowsHitTesting(false)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }

                        if let preview = tappedEntry {
                            snippetPreviewCard(preview)
                                .padding(.horizontal, 16)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }

                        HStack(spacing: 10) {
                            StitchedPillButton(app.text("journal.jar.monthCard"), role: .cream, compact: true) {
                                showMonthCard = true
                            }

                            if entries.count >= 5 {
                                StitchedPillButton(
                                    app.text(isMonthClaimed ? "journal.jar.claimed" : "journal.jar.claimReward"),
                                    role: isMonthClaimed ? .sage : .primary,
                                    compact: true
                                ) {
                                    Task { await claimMonthlyReward() }
                                }
                                .disabled(isMonthClaimed || claiming)
                                .opacity(isMonthClaimed ? 0.75 : 1)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                    }
                }
            }
            .navigationTitle(jarTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .sheet(isPresented: $showMonthCard) {
                monthlyJarCardSheet
            }
        }
        .onDisappear { motion.stopDeviceMotionUpdates() }
    }

    private func snippetPreviewCard(_ entry: JournalEntry) -> some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14),
            grainOpacity: 0.04,
            seed: 41
        ) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    StickerArtwork(
                        name: entry.moodStickerId,
                        label: "",
                        tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
                    )
                    .frame(width: 42, height: 42)
                    .rotationEffect(.degrees(-4))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.entryDateKey)
                            .font(PeelTypography.caption.monospacedDigit())
                            .foregroundStyle(Palette.inkSecondary)
                        Text(entry.title.isEmpty ? app.text("editor.untitled") : entry.title)
                            .font(PeelTypography.cardTitle)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                            tappedEntry = nil
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Palette.inkTertiary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.text("common.close"))
                }

                if !entry.plainTextPreview.isEmpty {
                    Text(entry.plainTextPreview)
                        .font(PeelTypography.body(size: 14.5))
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(3)
                }

                if let onOpenEntry {
                    Button(app.text("journal.jar.openEntry")) {
                        onOpenEntry(entry.id)
                    }
                    .font(PeelTypography.body(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.lavender)
                    .frame(minHeight: 44)
                }
            }
        }
    }

    private var monthlyJarCardSheet: some View {
        let topMood = Dictionary(grouping: entries, by: \.moodStickerId)
            .max { $0.value.count < $1.value.count }?.key ?? "stk_mood_happy"
        let uniqueMoods = Array(Set(entries.map(\.moodStickerId)))

        return NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()

                VStack(spacing: 18) {
                    DeckledPaperCard(
                        fill: Palette.butterSoft,
                        padding: EdgeInsets(top: 24, leading: 20, bottom: 24, trailing: 20),
                        grainOpacity: 0.05,
                        seed: 19
                    ) {
                        VStack(spacing: 12) {
                            Text(monthKey)
                                .font(PeelTypography.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(Palette.inkSecondary)

                            StickerArtwork(
                                name: topMood,
                                label: "",
                                tint: Color(MoodCatalog.colorName(for: topMood))
                            )
                            .frame(width: 78, height: 78)

                            Text(String(format: app.text("journal.jar.count"), locale: Locale(identifier: app.languageCode), entries.count))
                                .font(PeelTypography.sectionTitle)
                                .foregroundStyle(Palette.ink)

                            HStack(spacing: 8) {
                                ForEach(uniqueMoods.prefix(6), id: \.self) { moodID in
                                    StickerArtwork(
                                        name: moodID,
                                        label: "",
                                        tint: Color(MoodCatalog.colorName(for: moodID))
                                    )
                                    .frame(width: 36, height: 36)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .overlay(alignment: .top) {
                        WashiTapeStrip(style: .sageGrid, width: 92, height: 22, rotationDegrees: -2)
                            .offset(y: -10)
                    }

                    StitchedPillButton(
                        app.text(isMonthClaimed ? "journal.jar.claimed" : "journal.jar.claimReward"),
                        role: isMonthClaimed ? .sage : .primary,
                        fullWidth: true
                    ) {
                        Task { await claimMonthlyReward() }
                    }
                    .disabled(isMonthClaimed || claiming)
                    .opacity(isMonthClaimed ? 0.75 : 1)

                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle(app.text("journal.jar.monthCard"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { showMonthCard = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func claimMonthlyReward() async {
        guard !isMonthClaimed, !claiming else { return }
        claiming = true
        defer { claiming = false }
        if let grant = await app.commerce.claimReward(reason: "mood_jar", ref: monthKey) {
            var claimed = UserDefaults.standard.stringArray(forKey: Self.claimedMonthsKey) ?? []
            if !claimed.contains(monthKey) {
                claimed.append(monthKey)
                UserDefaults.standard.set(claimed, forKey: Self.claimedMonthsKey)
            }
            PeelHaptics.celebrate(quietMode: quietMode)
            SoundPlayer.shared.playSFX(.chime, quietMode: quietMode)
            app.showToast(app.format("fish.gained", grant.delta))
        }
    }

    private var jarItems: [JarPiece] {
        entries.map { entry in
            let existing = records.first { $0.entryId == entry.id && $0.monthKey == monthKey }
            return JarPiece(
                id: entry.id.uuidString,
                stickerID: entry.moodStickerId,
                x: existing?.normalizedX,
                y: existing?.normalizedY,
                rotation: existing?.rotationRadians
            )
        }
    }

    private func save(_ pieces: [JarPiece]) {
        for piece in pieces {
            guard let uuid = UUID(uuidString: piece.id) else { continue }
            if let record = records.first(where: { $0.entryId == uuid && $0.monthKey == monthKey }) {
                record.normalizedX = piece.x ?? 0.5
                record.normalizedY = piece.y ?? 0.5
                record.rotationRadians = piece.rotation ?? 0
            } else {
                let record = StickerJarRecord(monthKey: monthKey, entryId: uuid, stickerId: piece.stickerID)
                record.normalizedX = piece.x ?? 0.5
                record.normalizedY = piece.y ?? 0.5
                record.rotationRadians = piece.rotation ?? 0
                context.insert(record)
            }
        }
        try? context.save()
    }
}

struct JarPiece: Identifiable {
    var id: String
    var stickerID: String
    var x: Double?
    var y: Double?
    var rotation: Double?
}

struct JarRepresentable: UIViewRepresentable {
    var items: [JarPiece]
    var motion: CMMotionManager
    var paused: Bool
    var onTapEntry: (UUID) -> Void
    var onSettle: ([JarPiece]) -> Void

    func makeUIView(context: Context) -> SKView {
        let view = SKView()
        view.allowsTransparency = true
        view.backgroundColor = .clear
        let scene = JarScene(size: CGSize(width: 280, height: 360))
        scene.scaleMode = .resizeFill
        scene.backgroundColor = .clear
        scene.onTapEntry = onTapEntry
        view.presentScene(scene)
        scene.drop(items)
        return view
    }

    func updateUIView(_ uiView: SKView, context: Context) {
        guard let scene = uiView.scene as? JarScene else { return }
        scene.isPaused = paused
        scene.onTapEntry = onTapEntry
        if paused {
            motion.stopDeviceMotionUpdates()
        } else if motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive {
            motion.deviceMotionUpdateInterval = 1.0 / 30
            motion.startDeviceMotionUpdates(to: .main) { data, _ in
                guard let gravity = data?.gravity else { return }
                scene.physicsWorld.gravity = CGVector(dx: gravity.x * 9.8, dy: gravity.y * 9.8)
            }
        }
        context.coordinator.scene = scene
        context.coordinator.onSettle = onSettle
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleUIView(_ uiView: SKView, coordinator: Coordinator) {
        coordinator.onSettle?(coordinator.scene?.settled() ?? [])
    }

    final class Coordinator {
        var scene: JarScene?
        var onSettle: (([JarPiece]) -> Void)?
    }
}

final class JarScene: SKScene {
    var onTapEntry: ((UUID) -> Void)?

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        updateJarWalls()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let location = touch.location(in: self)
        for node in nodes(at: location) {
            if let name = node.name,
               let idString = name.split(separator: "|", maxSplits: 1).first,
               let uuid = UUID(uuidString: String(idString)) {
                onTapEntry?(uuid)
                return
            }
        }
    }

    private func updateJarWalls() {
        guard size.width > 32, size.height > 32 else { return }
        let boundsRect = CGRect(
            x: 10,
            y: 12,
            width: max(40, size.width - 20),
            height: max(40, size.height - 20)
        )
        physicsBody = SKPhysicsBody(edgeLoopFrom: boundsRect)
    }

    func drop(_ items: [JarPiece]) {
        removeAllChildren()
        updateJarWalls()
        physicsWorld.gravity = CGVector(dx: 0, dy: -6.5)
        for (index, item) in items.enumerated() {
            let node = SKSpriteNode(imageNamed: item.stickerID)
            if node.texture == nil {
                node.color = UIColor(named: "accentPolarBlue") ?? .systemTeal
                node.size = CGSize(width: 54, height: 54)
            } else {
                node.size = CGSize(width: 60, height: 60)
            }
            node.name = item.id + "|" + item.stickerID
            if let x = item.x, let y = item.y {
                let clampedX = min(max(x, 0.18), 0.82)
                let clampedY = min(max(y, 0.16), 0.84)
                node.position = CGPoint(x: clampedX * size.width, y: clampedY * size.height)
                node.zRotation = CGFloat(item.rotation ?? 0)
            } else {
                let spread = CGFloat((index % 5) - 2) * 18
                node.position = CGPoint(
                    x: min(max(size.width * 0.5 + spread, 42), max(42, size.width - 42)),
                    y: max(48, size.height - CGFloat(44 + (index % 8) * 14))
                )
            }
            node.physicsBody = SKPhysicsBody(circleOfRadius: 24)
            node.physicsBody?.restitution = 0.34
            node.physicsBody?.friction = 0.42
            node.physicsBody?.allowsRotation = true
            addChild(node)
        }
    }

    func settled() -> [JarPiece] {
        children.compactMap { node in
            guard let name = node.name, size.width > 0, size.height > 0 else { return nil }
            let parts = name.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            return JarPiece(
                id: parts[0],
                stickerID: parts[1],
                x: Double(node.position.x / size.width),
                y: Double(node.position.y / size.height),
                rotation: Double(node.zRotation)
            )
        }
    }
}
