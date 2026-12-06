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
    @Environment(\.colorScheme) private var colorScheme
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

    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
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
                        }
                        .padding(.top, isPad ? 24 : 6)

                        Spacer(minLength: 6)

                        woodenDeskShowcase
                    }
                    .frame(minHeight: proxy.size.height)
                }
            }
        }
        .task(id: entries.count) {
            JournalStore.purgeExpiredSoftDeletedEntries(in: context)
            _ = await JournalStore.evaluateAndApplyFreezes(entries: entries, commerce: app.commerce)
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
            StickerJarView(
                monthKey: monthKey,
                monthName: monthShortName,
                monthTitle: monthTitle,
                entries: monthEntries
            ) { entryID in
                showJar = false
                open(entryID)
            }
        }
        .sheet(isPresented: $showReport) {
            ReportView(entries: entries, selectedMonth: month)
        }
        .onAppear { consumeCalendarDeepLinkSheet() }
        .onChange(of: app.deepLinkSheet) { _, _ in consumeCalendarDeepLinkSheet() }
    }

    private func consumeCalendarDeepLinkSheet() {
        guard let target = app.deepLinkSheet else { return }
        switch target {
        case "moodjar":
            app.deepLinkSheet = nil; showJar = true
        case "report":
            app.deepLinkSheet = nil; showReport = true
        default:
            break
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

    private var cellRowHeight: CGFloat {
        let rows = max(1, daySlots.count / 7)
        return rows >= 6 ? 52 : 58
    }

    @ViewBuilder
    private func dayCell(_ slot: CalendarDaySlot) -> some View {
        let rowHeight = cellRowHeight
        if !slot.isCurrentMonth {
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(slot.dayNumber)")
                    .font(PeelTypography.body(size: 11, weight: .regular).monospacedDigit())
                    .foregroundStyle(colorScheme == .dark ? Palette.inkSecondary.opacity(0.45) : Palette.inkTertiary.opacity(0.55))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 4)
                    .padding(.trailing, 5)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .frame(height: rowHeight)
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
                                Palette.coral.opacity(0.90),
                                style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round)
                            )
                            .padding(3.5)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: rowHeight)
                .clipped()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(slot.dateKey)
        }
    }

    private func dayNumberColor(slot: CalendarDaySlot, hasEntry: Bool) -> Color {
        if slot.isToday || hasEntry {
            return Palette.ink
        }
        if slot.isFuture {
            return colorScheme == .dark
                ? Color(red: 0.67, green: 0.63, blue: 0.59)
                : Color(red: 0.44, green: 0.40, blue: 0.37)
        }
        return colorScheme == .dark
            ? Color(red: 0.77, green: 0.73, blue: 0.69)
            : Palette.inkSecondary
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
                CanvasSummaryCache.summary(for: page).firstUnlockedStickerID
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

    // MARK: - Wooden Desk Strip Showcase (Mood Jar + Paperclip Mood Report)

    private var woodenDeskShowcase: some View {
        let isFutureMonth = monthKey > DateKeys.month(fromDayKey: todayKey)
        return VStack(spacing: 4) {
            if monthEntries.isEmpty {
                HStack(spacing: 8) {
                    Text(app.text(isFutureMonth ? "calendar.futureDayNotice" : "journal.cal.emptyTitle"))
                        .font(PeelTypography.body(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    if !isFutureMonth {
                        Button {
                            PeelHaptics.soft(quietMode: quietMode)
                            open(JournalStore.createToday(in: context))
                        } label: {
                            Text(app.text("cal.write"))
                                .font(PeelTypography.body(size: 12, weight: .semibold))
                                .foregroundStyle(Palette.stickerWhite)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(Palette.waxSage, in: Capsule())
                        }
                        .buttonStyle(StickerPressStyle())
                    }
                }
                .padding(.horizontal, 16)
            }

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
        }
        .padding(.top, 2)
    }

    private var woodenDeskPlank: some View {
        Color.clear
            .frame(height: 64)
            .overlay {
                if let floorImage = UIImage(named: "scene_floor_oak") {
                    Image(uiImage: floorImage)
                        .resizable()
                        .scaledToFill()
                        .brightness(colorScheme == .dark ? -0.26 : 0)
                        .colorMultiply(colorScheme == .dark ? Color(red: 0.72, green: 0.63, blue: 0.54) : .white)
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
                                .brightness(colorScheme == .dark ? -0.10 : 0)
                                .colorMultiply(colorScheme == .dark ? Color(red: 0.88, green: 0.84, blue: 0.80) : .white)
                        } else {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(Palette.stitchLine, lineWidth: 2)
                                .background(Palette.glacierSoft.opacity(0.25), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                    }
                    .frame(width: 98, height: 136)
                }

                // Hanging kraft paper tag tied to the jar's twine collar
                jarHangingTag
                    .offset(x: 22, y: 22)
            }
            .padding(.trailing, 20)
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

    private var jarTagMonthLabel: String {
        let abbreviated = month.formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: app.languageCode)))
        let tag = app.format("cal.jarTag", monthShortName)
        return tag.count > 10 ? app.format("cal.jarTag", abbreviated) : tag
    }

    private var jarHangingTag: some View {
        VStack(spacing: 2) {
            Circle()
                .strokeBorder(Palette.woodDark.opacity(0.75), lineWidth: 1.2)
                .background(Circle().fill(Palette.paperCream))
                .frame(width: 6, height: 6)

            Text(jarTagMonthLabel)
                .font(PeelTypography.handwritten(size: 12, relativeTo: .caption, uiStyle: .caption1, fallbackWeight: .semibold))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(minWidth: 56, maxWidth: 72)
        .fixedSize(horizontal: true, vertical: false)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Palette.kraft)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Palette.woodDark.opacity(0.65), lineWidth: 1)
        )
        .shadow(color: Palette.shadow.opacity(0.18), radius: 3, x: 0, y: 2)
        .rotationEffect(.degrees(18))
        .allowsHitTesting(false)
    }

    private var moodReportDeskButton: some View {
        let count = monthEntries.count
        let caption: String = {
            guard count > 0 else { return app.text("journal.report.title") }
            if count == 1 {
                let oneKey = "cal.reportSummaryOne"
                let localized = app.text(oneKey)
                if localized != oneKey { return localized }
                switch app.languageCode {
                case "zh": return "情绪报告 · 1天"
                case "ja": return "気分レポート · 1日"
                case "ko": return "기분 리포트 · 1일"
                case "de": return "Stimmungsbericht · 1 Tag"
                case "fr": return "Bilan · 1 jour"
                case "es": return "Informe · 1 día"
                default: return "Mood Report · 1 day"
                }
            }
            return app.format("cal.reportSummary", count)
        }()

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
                            .brightness(colorScheme == .dark ? -0.20 : 0)
                            .colorMultiply(colorScheme == .dark ? Color(red: 0.79, green: 0.74, blue: 0.67) : .white)
                    } else {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Palette.paperCream)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Palette.stitchLine, lineWidth: 1.2)
                            )
                    }
                }
                .frame(width: 132, height: 130)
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
                    .offset(x: -3, y: -14)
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
        let isFutureDay = key > todayKey
        return NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if !dayRecords.isEmpty {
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
                        } else if !isFutureDay {
                            Text(app.text("cal.daySheet.empty"))
                                .font(PeelTypography.body)
                                .foregroundStyle(Palette.inkSecondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 18)
                        }

                        if isFutureDay {
                            DeckledPaperCard(
                                fill: Palette.paperCream,
                                padding: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16),
                                grainOpacity: 0.045,
                                seed: 37
                            ) {
                                HStack(spacing: 12) {
                                    StickerArtwork(
                                        name: "stk_mood_calm",
                                        label: "",
                                        tint: Palette.glacierSoft
                                    )
                                    .frame(width: 44, height: 44)
                                    .rotationEffect(.degrees(-4))

                                    Text(app.text("calendar.futureDayNotice"))
                                        .font(PeelTypography.body(size: 14.5, weight: .medium))
                                        .foregroundStyle(Palette.inkSecondary)
                                        .fixedSize(horizontal: false, vertical: true)

                                    Spacer(minLength: 0)
                                }
                            }
                            .padding(.top, 4)
                        } else {
                            StitchedPillButton(app.text("cal.writeDay"), role: .primary, fullWidth: true) {
                                nextEntry = JournalStore.create(on: key, in: context)
                                selectedDay = nil
                            }
                            .padding(.top, 6)
                        }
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
        let cy = rect.midY
        let rx = rect.width * 0.44
        let ry = rect.height * 0.44
        let steps = 42

        var path = Path()
        // Slightly over-drawn (0 to 2.10*pi) organic hand-sketched pencil loop, strictly bounded inside cell
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let theta = -0.35 + t * (.pi * 2.10)
            let wobble = 1.0 + 0.028 * sin(theta * 3.0 + 0.6) + 0.018 * cos(theta * 5.0)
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
    var monthTitle: String = ""
    let entries: [JournalEntry]
    var onOpenEntry: ((UUID) -> Void)? = nil

    @Query private var records: [StickerJarRecord]
    @State private var motion = CMMotionManager()
    @State private var tappedEntry: JournalEntry?
    @State private var showMonthCard = false
    @State private var showShareJar = false
    @State private var claiming = false

    private static let claimedMonthsKey = "peel.jar.claimedMonths"
    private static let rewardThreshold = 15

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

    private var resolvedMonthTitle: String {
        monthTitle.isEmpty ? jarTitle : monthTitle
    }

    private var monthRecords: [StickerJarRecord] {
        records.filter { $0.monthKey == monthKey }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()

                VStack(spacing: 10) {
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
                            .padding(.top, 4)

                        // Illustrated Mason glass jar framing the live SpriteKit physics simulation
                        GeometryReader { jarProxy in
                            let jarHeight = max(240, jarProxy.size.height - 8)
                            let jarWidth = min(jarProxy.size.width - 24, jarHeight * (333.0 / 512.0))

                            ZStack {
                                // Soft tinted glass body backing aligned strictly to clear inner glass cavity (28.5%...89.0%)
                                VStack(spacing: 0) {
                                    Spacer().frame(height: jarHeight * 0.285)
                                    RoundedRectangle(cornerRadius: jarWidth * 0.10, style: .continuous)
                                        .fill(Palette.glacierSoft.opacity(0.22))
                                        .frame(width: jarWidth * 0.78, height: jarHeight * 0.605)
                                    Spacer().frame(height: jarHeight * 0.110)
                                }
                                .frame(width: jarWidth, height: jarHeight)
                                .allowsHitTesting(false)

                                // Transparent SpriteKit physics jar positioned via real layout (no post-offset clip truncation)
                                VStack(spacing: 0) {
                                    Spacer().frame(height: jarHeight * 0.285)
                                    JarRepresentable(
                                        items: jarItems,
                                        motion: motion,
                                        isEditorOpen: app.editorOpen,
                                        allowDeviceTilt: !app.editorOpen && !reduceMotion && !quietMode,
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
                                    .frame(width: jarWidth * 0.78, height: jarHeight * 0.605)
                                    .clipShape(RoundedRectangle(cornerRadius: jarWidth * 0.10, style: .continuous))
                                    Spacer().frame(height: jarHeight * 0.110)
                                }
                                .frame(width: jarWidth, height: jarHeight)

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

                        jarRewardBanner
                            .padding(.horizontal, 16)

                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) {
                                StitchedPillButton(app.text("journal.jar.monthCard"), role: .cream, compact: true) {
                                    showMonthCard = true
                                }
                                StitchedPillButton(app.text("calendar.jar.share"), role: .sage, compact: true) {
                                    showShareJar = true
                                }
                            }

                            VStack(spacing: 8) {
                                StitchedPillButton(app.text("journal.jar.monthCard"), role: .cream, fullWidth: true, compact: true) {
                                    showMonthCard = true
                                }
                                StitchedPillButton(app.text("calendar.jar.share"), role: .sage, fullWidth: true, compact: true) {
                                    showShareJar = true
                                }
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
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        PeelHaptics.selection(quietMode: quietMode)
                        showShareJar = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(app.text("calendar.jar.share"))
                }
            }
            .sheet(isPresented: $showMonthCard) {
                monthlyJarCardSheet
            }
            .sheet(isPresented: $showShareJar) {
                ShareCardSheet(
                    initialKind: .moodJar,
                    jarRecords: monthRecords,
                    monthTitle: resolvedMonthTitle
                )
            }
        }
        .onAppear {
            sanitizeAndSyncJarRecords()
        }
        .onChange(of: entries.count) { _, _ in
            sanitizeAndSyncJarRecords()
        }
        .onChange(of: records.count) { _, _ in
            sanitizeAndSyncJarRecords()
        }
        .onDisappear { motion.stopDeviceMotionUpdates() }
    }

    @ViewBuilder
    private var jarRewardBanner: some View {
        if entries.count >= Self.rewardThreshold || isMonthClaimed {
            StitchedPillButton(
                app.text(isMonthClaimed ? "journal.jar.claimed" : "journal.jar.claimReward"),
                role: isMonthClaimed ? .sage : .primary,
                fullWidth: true,
                compact: true,
                trailingSticker: isMonthClaimed ? nil : UIStickerAsset.badgeFishCoin.rawValue
            ) {
                Task { await claimMonthlyReward() }
            }
            .disabled(isMonthClaimed || claiming)
            .opacity(isMonthClaimed ? 0.78 : 1)
        } else {
            let ratio = min(1.0, CGFloat(entries.count) / CGFloat(Self.rewardThreshold))
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 18, height: 18))
                    Text(String(
                        format: app.text("calendar.jar.rewardProgress"),
                        locale: Locale(identifier: app.languageCode),
                        entries.count,
                        Self.rewardThreshold
                    ))
                    .font(PeelTypography.body(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Palette.paperCream)
                            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 0.8))
                        Capsule()
                            .fill(Palette.butterSoft)
                            .overlay(Capsule().strokeBorder(Palette.fish.opacity(0.65), lineWidth: 0.8))
                            .frame(width: max(12, proxy.size.width * ratio))
                    }
                }
                .frame(height: 9)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Palette.paperCream.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 0.9)
            )
        }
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
        let canClaim = entries.count >= Self.rewardThreshold && !isMonthClaimed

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

                    if isMonthClaimed || canClaim {
                        StitchedPillButton(
                            app.text(isMonthClaimed ? "journal.jar.claimed" : "journal.jar.claimReward"),
                            role: isMonthClaimed ? .sage : .primary,
                            fullWidth: true
                        ) {
                            Task { await claimMonthlyReward() }
                        }
                        .disabled(!canClaim || claiming)
                        .opacity(isMonthClaimed ? 0.75 : 1)
                    } else {
                        Text(String(
                            format: app.text("calendar.jar.rewardProgress"),
                            locale: Locale(identifier: app.languageCode),
                            entries.count,
                            Self.rewardThreshold
                        ))
                        .font(PeelTypography.body(size: 13.5, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                    }

                    StitchedPillButton(app.text("calendar.jar.share"), role: .cream, fullWidth: true, compact: true) {
                        showMonthCard = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            showShareJar = true
                        }
                    }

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
        .presentationDetents([.medium, .large])
    }

    private func claimMonthlyReward() async {
        guard entries.count >= Self.rewardThreshold, !isMonthClaimed, !claiming else { return }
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

    private static func defaultInteriorPlacement(for index: Int) -> (x: Double, y: Double, rotation: Double) {
        let col = index % 4
        let row = (index / 4) % 5
        let x = 0.27 + Double(col) * 0.15 + Double((row % 2) == 0 ? 0.0 : 0.03)
        let y = 0.22 + Double(row) * 0.12
        let rot = Double((index % 5) - 2) * 0.09
        return (min(max(x, 0.20), 0.80), min(max(y, 0.18), 0.82), rot)
    }

    private static func isValidNormalizedPosition(x: Double, y: Double) -> Bool {
        x.isFinite && y.isFinite && (0.18...0.82).contains(x) && (0.14...0.86).contains(y)
    }

    private func sanitizeAndSyncJarRecords() {
        var didMutate = false
        let currentRecords = monthRecords

        // 1. Repair any previously glitched out-of-bounds StickerJarRecord coordinates
        for (idx, record) in currentRecords.enumerated() {
            if !Self.isValidNormalizedPosition(x: record.normalizedX, y: record.normalizedY) {
                let fallback = Self.defaultInteriorPlacement(for: idx)
                let clampedX = record.normalizedX.isFinite ? min(max(record.normalizedX, 0.22), 0.78) : fallback.x
                let repairedX = (record.normalizedX < 0.05 || record.normalizedX > 0.95) ? fallback.x : clampedX
                let repairedY = (record.normalizedY >= 0.14 && record.normalizedY <= 0.86)
                    ? record.normalizedY
                    : fallback.y
                record.normalizedX = min(max(repairedX, 0.18), 0.82)
                record.normalizedY = min(max(repairedY, 0.14), 0.86)
                if !record.rotationRadians.isFinite {
                    record.rotationRadians = fallback.rotation
                }
                didMutate = true
            }
        }

        // 2. Ensure every recorded entry in this month has a StickerJarRecord (for ShareCard & persistence)
        for (idx, entry) in entries.enumerated() {
            if let existing = currentRecords.first(where: { $0.entryId == entry.id }) {
                if existing.stickerId != entry.moodStickerId {
                    existing.stickerId = entry.moodStickerId
                    didMutate = true
                }
            } else {
                let placement = Self.defaultInteriorPlacement(for: idx)
                let created = StickerJarRecord(monthKey: monthKey, entryId: entry.id, stickerId: entry.moodStickerId)
                created.normalizedX = placement.x
                created.normalizedY = placement.y
                created.rotationRadians = placement.rotation
                context.insert(created)
                didMutate = true
            }
        }

        if didMutate {
            try? context.save()
        }
    }

    private var jarItems: [JarPiece] {
        entries.enumerated().map { index, entry in
            let existing = records.first { $0.entryId == entry.id && $0.monthKey == monthKey }
            let validCoord: (Double, Double)? = {
                guard let ex = existing,
                      Self.isValidNormalizedPosition(x: ex.normalizedX, y: ex.normalizedY) else {
                    return nil
                }
                return (ex.normalizedX, ex.normalizedY)
            }()
            let fallback = Self.defaultInteriorPlacement(for: index)
            return JarPiece(
                id: entry.id.uuidString,
                stickerID: entry.moodStickerId,
                x: validCoord?.0 ?? fallback.x,
                y: validCoord?.1 ?? fallback.y,
                rotation: existing?.rotationRadians
            )
        }
    }

    private func save(_ pieces: [JarPiece]) {
        guard !pieces.isEmpty else { return }
        for (idx, piece) in pieces.enumerated() {
            guard let uuid = UUID(uuidString: piece.id) else { continue }
            let fallback = Self.defaultInteriorPlacement(for: idx)
            let safeX: Double = {
                guard let x = piece.x, x.isFinite else { return fallback.x }
                return min(max(x, 0.18), 0.82)
            }()
            let safeY: Double = {
                guard let y = piece.y, y.isFinite else { return fallback.y }
                return min(max(y, 0.14), 0.86)
            }()
            let safeRot: Double = {
                guard let r = piece.rotation, r.isFinite else { return 0 }
                return r
            }()
            if let record = records.first(where: { $0.entryId == uuid && $0.monthKey == monthKey }) {
                record.stickerId = piece.stickerID
                record.normalizedX = safeX
                record.normalizedY = safeY
                record.rotationRadians = safeRot
            } else {
                let record = StickerJarRecord(monthKey: monthKey, entryId: uuid, stickerId: piece.stickerID)
                record.normalizedX = safeX
                record.normalizedY = safeY
                record.rotationRadians = safeRot
                context.insert(record)
            }
        }
        try? context.save()
    }
}

struct JarPiece: Identifiable, Equatable {
    var id: String
    var stickerID: String
    var x: Double?
    var y: Double?
    var rotation: Double?
}

struct JarRepresentable: UIViewRepresentable {
    var items: [JarPiece]
    var motion: CMMotionManager
    var isEditorOpen: Bool
    var allowDeviceTilt: Bool
    var onTapEntry: (UUID) -> Void
    var onSettle: ([JarPiece]) -> Void

    func makeUIView(context: Context) -> SKView {
        let view = SKView()
        view.allowsTransparency = true
        view.backgroundColor = .clear
        let scene = JarScene(size: .zero)
        scene.scaleMode = .resizeFill
        scene.backgroundColor = .clear
        scene.physicsWorld.speed = 0
        scene.onTapEntry = onTapEntry
        scene.onAutoSettle = onSettle
        scene.syncItems(items)
        view.presentScene(scene)
        context.coordinator.scene = scene
        context.coordinator.onSettle = onSettle
        return view
    }

    func updateUIView(_ uiView: SKView, context: Context) {
        guard let scene = uiView.scene as? JarScene else { return }
        if isEditorOpen {
            scene.isPaused = true
            uiView.isPaused = true
        } else if !scene.isAutoSettledPaused {
            scene.isPaused = false
            uiView.isPaused = false
        }
        scene.onTapEntry = onTapEntry
        scene.onAutoSettle = onSettle
        scene.syncItems(items)

        if !allowDeviceTilt {
            motion.stopDeviceMotionUpdates()
            scene.physicsWorld.gravity = CGVector(dx: 0, dy: -6.5)
        } else if motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive {
            motion.deviceMotionUpdateInterval = 1.0 / 30
            motion.startDeviceMotionUpdates(to: .main) { [weak coordinator = context.coordinator] data, _ in
                guard let gravity = data?.gravity else { return }
                let target = CGVector(dx: gravity.x * 9.8, dy: gravity.y * 9.8)
                let prev = coordinator?.lastGravity ?? CGVector(dx: 0, dy: -6.5)
                let delta = hypot(target.dx - prev.dx, target.dy - prev.dy)
                if delta > 0.35 {
                    coordinator?.lastGravity = target
                    scene.physicsWorld.gravity = target
                    scene.wakeFromRest(jolt: delta > 1.8)
                } else if !scene.isAutoSettledPaused {
                    scene.physicsWorld.gravity = target
                }
            }
        }
        context.coordinator.scene = scene
        context.coordinator.onSettle = onSettle
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleUIView(_ uiView: SKView, coordinator: Coordinator) {
        guard let settled = coordinator.scene?.settled(), !settled.isEmpty else { return }
        coordinator.onSettle?(settled)
    }

    final class Coordinator {
        var scene: JarScene?
        var onSettle: (([JarPiece]) -> Void)?
        var lastGravity = CGVector(dx: 0, dy: -6.5)
    }
}

final class JarScene: SKScene {
    var onTapEntry: ((UUID) -> Void)?
    var onAutoSettle: (([JarPiece]) -> Void)?
    private(set) var isAutoSettledPaused = false

    private var pendingItems: [JarPiece] = []
    private var spawnedSignature: String = ""
    private var settledDuration: TimeInterval = 0
    private var lastFrameTimestamp: TimeInterval = 0

    private var currentSpriteSide: CGFloat {
        min(58, max(40, size.width * 0.225))
    }

    private var stickerRadius: CGFloat {
        currentSpriteSide * 0.465
    }

    private var hasValidJarBounds: Bool {
        size.width > 80 && size.height > 80
    }

    override func didMove(to view: SKView) {
        super.didMove(to: view)
        physicsWorld.gravity = CGVector(dx: 0, dy: -6.5)
        if !hasValidJarBounds {
            physicsWorld.speed = 0
        }
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        guard hasValidJarBounds else {
            physicsWorld.speed = 0
            return
        }

        // 1. Rebuild floor & side walls FIRST before any physics step can run
        rebuildWalls()

        // 2. Spawn deferred stickers now that real bounds (> 80x80) are observed, or clamp existing ones
        if spawnedSignature.isEmpty, !pendingItems.isEmpty {
            spawnAndEnablePhysics(pendingItems)
        } else if !children.isEmpty {
            clampExistingNodesInsideJar()
            wakeFromRest(jolt: false)
        }
    }

    override func update(_ currentTime: TimeInterval) {
        super.update(currentTime)
        guard hasValidJarBounds, physicsWorld.speed > 0 else { return }
        let dt = lastFrameTimestamp > 0 ? min(0.1, max(0, currentTime - lastFrameTimestamp)) : 0
        lastFrameTimestamp = currentTime

        let bodies = children.compactMap(\.physicsBody)
        guard !bodies.isEmpty else { return }
        let allQuiet = bodies.allSatisfy { body in
            hypot(body.velocity.dx, body.velocity.dy) < 8.5 && abs(body.angularVelocity) < 0.35
        }
        if allQuiet {
            settledDuration += dt
            if settledDuration >= 0.80 {
                settledDuration = 0
                isAutoSettledPaused = true
                onAutoSettle?(settled())
                isPaused = true
                view?.isPaused = true
            }
        } else {
            settledDuration = 0
        }
    }

    func wakeFromRest(jolt: Bool) {
        settledDuration = 0
        lastFrameTimestamp = 0
        isAutoSettledPaused = false
        isPaused = false
        view?.isPaused = false
        if hasValidJarBounds {
            physicsWorld.speed = 1
        }
        if jolt {
            for node in children {
                node.physicsBody?.applyImpulse(CGVector(
                    dx: CGFloat.random(in: -3.5...3.5),
                    dy: CGFloat.random(in: 1.5...5.5)
                ))
            }
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        wakeFromRest(jolt: false)
        guard let touch = touches.first else { return }
        let location = touch.location(in: self)
        for node in nodes(at: location) {
            if let name = node.name,
               let idString = name.split(separator: "|", maxSplits: 1).first,
               let uuid = UUID(uuidString: String(idString)) {
                node.physicsBody?.applyImpulse(CGVector(dx: CGFloat.random(in: -2.0...2.0), dy: 4.0))
                onTapEntry?(uuid)
                return
            }
        }
        wakeFromRest(jolt: true)
    }

    private var wallInteriorRect: CGRect {
        let insetX = max(8, size.width * 0.045)
        let bottomInset = max(14, size.height * 0.06)
        let topInset: CGFloat = 10
        return CGRect(
            x: insetX,
            y: bottomInset,
            width: max(56, size.width - insetX * 2),
            height: max(56, size.height - bottomInset - topInset)
        )
    }

    private func rebuildWalls() {
        guard hasValidJarBounds else { return }
        let wallBody = SKPhysicsBody(edgeLoopFrom: wallInteriorRect)
        wallBody.friction = 0.45
        wallBody.restitution = 0.25
        physicsBody = wallBody
    }

    private func clampExistingNodesInsideJar() {
        let rect = wallInteriorRect
        let minX = rect.minX + stickerRadius + 2
        let maxX = max(minX, rect.maxX - stickerRadius - 2)
        let minY = rect.minY + stickerRadius + 2
        let maxY = max(minY, rect.maxY - stickerRadius - 2)

        for node in children {
            node.position = CGPoint(
                x: min(max(node.position.x, minX), maxX),
                y: min(max(node.position.y, minY), maxY)
            )
        }
    }

    func syncItems(_ items: [JarPiece]) {
        pendingItems = items
        let sig = items.map { "\($0.id):\($0.stickerID)" }.joined(separator: ",")
        guard hasValidJarBounds else {
            physicsWorld.speed = 0
            return
        }
        if sig != spawnedSignature || children.count != items.count {
            spawnAndEnablePhysics(items)
        }
    }

    private func spawnAndEnablePhysics(_ items: [JarPiece]) {
        physicsWorld.speed = 0
        removeAllChildren()
        rebuildWalls()
        physicsWorld.gravity = CGVector(dx: 0, dy: -6.5)

        let spriteSide = currentSpriteSide
        let radius = stickerRadius
        let rect = wallInteriorRect
        let minX = rect.minX + radius + 2
        let maxX = max(minX, rect.maxX - radius - 2)
        let minY = rect.minY + radius + 2
        let maxY = max(minY, rect.maxY - radius - 2)

        for (index, item) in items.enumerated() {
            let node: SKSpriteNode
            if let uiImage = UIImage(named: item.stickerID) {
                node = SKSpriteNode(texture: SKTexture(image: uiImage))
                node.size = CGSize(width: spriteSide, height: spriteSide)
            } else {
                node = SKSpriteNode(imageNamed: item.stickerID)
                if node.texture == nil {
                    node.color = UIColor(named: "accentPolarBlue") ?? .systemTeal
                    node.size = CGSize(width: spriteSide * 0.9, height: spriteSide * 0.9)
                } else {
                    node.size = CGSize(width: spriteSide, height: spriteSide)
                }
            }

            node.name = item.id + "|" + item.stickerID

            if let x = item.x, let y = item.y,
               x.isFinite, y.isFinite,
               (0.18...0.82).contains(x), (0.14...0.86).contains(y) {
                let targetX = CGFloat(x) * size.width
                let targetY = CGFloat(y) * size.height
                node.position = CGPoint(
                    x: min(max(targetX, minX), maxX),
                    y: min(max(targetY, minY), maxY)
                )
                node.zRotation = CGFloat(item.rotation ?? 0)
            } else {
                let spread = CGFloat((index % 5) - 2) * 18
                let rawX = size.width * 0.5 + spread
                let rawY = size.height - CGFloat(46 + (index % 7) * 16)
                node.position = CGPoint(
                    x: min(max(rawX, minX), maxX),
                    y: min(max(rawY, minY), maxY)
                )
            }

            let body = SKPhysicsBody(circleOfRadius: radius)
            body.restitution = 0.30
            body.friction = 0.44
            body.linearDamping = 0.18
            body.allowsRotation = true
            node.physicsBody = body
            addChild(node)
        }

        spawnedSignature = items.map { "\($0.id):\($0.stickerID)" }.joined(separator: ",")
        wakeFromRest(jolt: false)
    }

    func settled() -> [JarPiece] {
        guard hasValidJarBounds else { return [] }
        return children.compactMap { node in
            guard let name = node.name else { return nil }
            let parts = name.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            let rawX = Double(node.position.x / size.width)
            let rawY = Double(node.position.y / size.height)
            guard rawX.isFinite, rawY.isFinite else { return nil }
            return JarPiece(
                id: parts[0],
                stickerID: parts[1],
                x: min(max(rawX, 0.18), 0.82),
                y: min(max(rawY, 0.14), 0.86),
                rotation: Double(node.zRotation)
            )
        }
    }
}
