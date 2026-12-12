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
    @Query(sort: \StickerJarRecord.createdAt) private var jarRecords: [StickerJarRecord]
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
        .task(id: "\(entries.count)-\(jarRecords.count)") {
            JournalStore.purgeExpiredSoftDeletedEntries(in: context)
            _ = await JournalStore.evaluateAndApplyFreezes(entries: entries, jarRecords: jarRecords, commerce: app.commerce)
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
            let dayDrops = standaloneJarDrops(on: slot.dateKey)
            let hasEntry = !dayEntries.isEmpty || !dayDrops.isEmpty
            let isBouncing = bouncingDayKey == slot.dateKey
            let tilt = deterministicTilt(for: slot.dayNumber)
            let stickerSide: CGFloat = rowHeight <= 52 ? 31 : 34

            Button {
                triggerDayTap(slot.dateKey)
            } label: {
                ZStack(alignment: .topLeading) {
                    Text("\(slot.dayNumber)")
                        .font(PeelTypography.body(size: 10.5, weight: hasEntry || slot.isToday ? .bold : .medium).monospacedDigit())
                        .foregroundStyle(dayNumberColor(slot: slot, hasEntry: hasEntry))
                        .padding(.horizontal, 2.5)
                        .padding(.vertical, 0.5)
                        .background(
                            Palette.paperCream.opacity(slot.isToday ? 0.92 : 0.0),
                            in: RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        )
                        .padding(.top, 2.5)
                        .padding(.leading, 3.5)
                        .zIndex(3)

                    ZStack {
                        if let entry = dayEntries.first {
                            dayArtwork(entry, dayEntries: dayEntries, tilt: tilt, stickerSide: stickerSide)
                                .scaleEffect(isBouncing ? 1.16 : 1.0)
                                .animation(
                                    PeelMotion.animation(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode),
                                    value: isBouncing
                                )
                        } else if let drop = dayDrops.first, lens != .photos {
                            StickerArtwork(
                                name: drop.stickerId,
                                label: "",
                                tint: Color(MoodCatalog.colorName(for: drop.stickerId))
                            )
                            .frame(width: stickerSide, height: stickerSide)
                            .rotationEffect(.degrees(tilt))
                            .shadow(color: Palette.shadow.opacity(0.12), radius: 2, x: 0, y: 1.5)
                            .scaleEffect(isBouncing ? 1.16 : 1.0)
                            .animation(
                                PeelMotion.animation(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode),
                                value: isBouncing
                            )
                        }

                        if slot.isToday {
                            HandDrawnCoralCircle()
                                .stroke(
                                    Palette.coral.opacity(0.92),
                                    style: StrokeStyle(lineWidth: 1.95, lineCap: .round, lineJoin: .round)
                                )
                                .frame(width: stickerSide + 5, height: stickerSide + 5)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 2)
                    .offset(x: 2)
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
    private func dayArtwork(_ entry: JournalEntry, dayEntries: [JournalEntry], tilt: Double, stickerSide: CGFloat) -> some View {
        switch lens {
        case .moods:
            StickerArtwork(
                name: entry.moodStickerId,
                label: "",
                tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
            )
            .frame(width: stickerSide, height: stickerSide)
            .rotationEffect(.degrees(tilt))
            .shadow(color: Palette.shadow.opacity(0.12), radius: 2, x: 0, y: 1.5)

        case .stickers:
            let canvasSticker = dayEntries.lazy.compactMap { page in
                CanvasSummaryCache.summary(for: page).firstUnlockedStickerID
            }.first
            let resolvedSticker = canvasSticker ?? entry.moodStickerId
            StickerArtwork(
                name: resolvedSticker,
                label: "",
                tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
            )
            .frame(width: stickerSide, height: stickerSide)
            .rotationEffect(.degrees(tilt))
            .shadow(color: Palette.shadow.opacity(0.12), radius: 2, x: 0, y: 1.5)

        case .photos:
            let photoSide = max(24, stickerSide - 6)
            if let data = dayEntries.lazy.compactMap({ $0.attachments?.first?.thumbnailData ?? $0.attachments?.first?.originalData }).first,
               let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: photoSide, height: photoSide)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .padding(2.5)
                    .background(Palette.stickerWhite, in: RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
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
                    .frame(width: 20, height: 20)
                    .opacity(0.42)
                }
                .frame(width: stickerSide - 2, height: stickerSide - 2)
                .rotationEffect(.degrees(tilt * 0.6))
            }
        }
    }

    // MARK: - Wooden Desk Strip Showcase (Mood Jar + Paperclip Mood Report)

    private var woodenDeskShowcase: some View {
        let isFutureMonth = monthKey > DateKeys.month(fromDayKey: todayKey)
        return VStack(spacing: 4) {
            if monthEntries.isEmpty && standaloneMonthJarRecords.isEmpty {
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
                                .background(StitchedPillRole.sage.fillColor(for: colorScheme), in: Capsule())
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
        let previewStickerIDs = Array(monthJarStickerIDs.suffix(8))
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

                    // Soft glass cavity glow in dark mode for crisp silhouette contrast
                    if colorScheme == .dark {
                        JarCavityShape()
                            .fill(Color.white.opacity(0.065))
                            .overlay(JarCavityShape().stroke(Color.white.opacity(0.18), lineWidth: 1.0))
                            .frame(width: 98, height: 136)
                            .allowsHitTesting(false)
                    }

                    // Miniature mood stickers physically piled inside the glass jar belly
                    jarStickerPile(stickerIDs: previewStickerIDs)
                        .offset(y: -11)

                    // Illustrated translucent glass Mason jar overlaid on top
                    Group {
                        if let jarImage = MoodJarArtworkCache.image(for: colorScheme) {
                            Image(uiImage: jarImage)
                                .resizable()
                                .scaledToFit()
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

    private func jarStickerPile(stickerIDs: [String]) -> some View {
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
            ForEach(Array(stickerIDs.enumerated()), id: \.offset) { index, stickerID in
                let slot = placements[index % placements.count]
                StickerArtwork(
                    name: stickerID,
                    label: "",
                    tint: Color(MoodCatalog.colorName(for: stickerID))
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
        let count: Int = {
            var days = Set(monthEntries.map(\.entryDateKey))
            for drop in standaloneMonthJarRecords {
                let day = drop.dayKey
                if day.hasPrefix(monthKey) {
                    days.insert(day)
                }
            }
            return days.count
        }()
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
        let dayDrops = standaloneJarDrops(on: key)
        let isFutureDay = key > todayKey
        return NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if !dayDrops.isEmpty {
                            Text(app.text("cal.daySheet.moodDrops"))
                                .font(PeelTypography.cardTitle)
                                .foregroundStyle(Palette.inkSecondary)

                            FlowLayout(spacing: 8) {
                                ForEach(dayDrops) { drop in
                                    HStack(spacing: 6) {
                                        StickerArtwork(
                                            name: drop.stickerId,
                                            label: "",
                                            tint: Color(MoodCatalog.colorName(for: drop.stickerId))
                                        )
                                        .frame(width: 28, height: 28)

                                        Text(app.text(MoodCatalog.labelKey(for: drop.stickerId)))
                                            .font(PeelTypography.body(size: 13.5, weight: .semibold))
                                            .foregroundStyle(Palette.ink)
                                            .lineLimit(1)
                                    }
                                    .padding(.leading, 9)
                                    .padding(.trailing, 12)
                                    .padding(.vertical, 6)
                                    .background(Palette.paperCream, in: Capsule())
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1)
                                    )
                                }
                            }
                            .padding(.bottom, dayRecords.isEmpty ? 0 : 4)
                        }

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
                                            if !entry.displayPreviewText.isEmpty {
                                                Text(entry.displayPreviewText)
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
                        } else if dayDrops.isEmpty && !isFutureDay {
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

    private var standaloneMonthJarRecords: [StickerJarRecord] {
        jarRecords.filter { $0.monthKey == monthKey && $0.entryId == nil }
    }

    private var monthJarStickerIDs: [String] {
        monthEntries.map(\.moodStickerId) + standaloneMonthJarRecords.map(\.stickerId)
    }

    private func standaloneJarDrops(on key: String) -> [StickerJarRecord] {
        jarRecords
            .filter { $0.entryId == nil && $0.dayKey == key }
            .sorted { $0.createdAt > $1.createdAt }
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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let monthKey: String
    var monthName: String = ""
    var monthTitle: String = ""
    let entries: [JournalEntry]
    var onOpenEntry: ((UUID) -> Void)? = nil

    @Query(sort: \StickerJarRecord.createdAt) private var records: [StickerJarRecord]
    @State private var tappedRecordID: UUID?
    @State private var showMonthCard = false
    @State private var showShareJar = false
    @State private var showDropMoodSheet = false
    @State private var claiming = false

    private static let claimedMonthsKey = "peel.jar.claimedMonths"
    private static let rewardThreshold = 15
    private static let maxPhysicsStickers = 45

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var isCurrentMonth: Bool {
        monthKey == DateKeys.month(fromDayKey: DateKeys.day(Date(), timeZone: .current))
    }

    private var scopedClaimedMonthsKey: String {
        let uid = app.commerce.currentUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        return uid.isEmpty ? Self.claimedMonthsKey : "\(Self.claimedMonthsKey).\(uid)"
    }

    private var isMonthClaimed: Bool {
        let claimed = UserDefaults.standard.stringArray(forKey: scopedClaimedMonthsKey) ?? []
        if claimed.contains(monthKey) { return true }
        return app.commerce.ledger().contains {
            $0.delta > 0 && $0.reasonType == "mood_jar" && $0.refID == monthKey
        }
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

    private var activeMonthRecords: [StickerJarRecord] {
        let validEntryIDs = Set(entries.map(\.id))
        var seenEntryIDs = Set<UUID>()
        var result: [StickerJarRecord] = []
        for record in monthRecords {
            if let entryID = record.entryId {
                guard validEntryIDs.contains(entryID), !seenEntryIDs.contains(entryID) else { continue }
                seenEntryIDs.insert(entryID)
                result.append(record)
            } else {
                result.append(record)
            }
        }
        return result
    }

    private var physicsMonthRecords: [StickerJarRecord] {
        if activeMonthRecords.count > Self.maxPhysicsStickers {
            return Array(activeMonthRecords.suffix(Self.maxPhysicsStickers))
        }
        return activeMonthRecords
    }

    private var overflowStickerCount: Int {
        max(0, activeMonthRecords.count - Self.maxPhysicsStickers)
    }

    private var recordedMonthDayCount: Int {
        var days = Set(entries.map(\.entryDateKey))
        for record in activeMonthRecords where record.entryId == nil {
            let day = record.dayKey
            if day.hasPrefix(monthKey) {
                days.insert(day)
            }
        }
        return days.count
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
                            if let jarImage = MoodJarArtworkCache.image(for: colorScheme) {
                                Image(uiImage: jarImage)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 140, height: 200)
                                    .opacity(colorScheme == .dark ? 0.92 : 0.82)
                            }
                            Text(jarTitle)
                                .font(PeelTypography.pageTitle)
                                .foregroundStyle(Palette.ink)
                            Text(app.text("cal.jarEmpty"))
                                .font(PeelTypography.body)
                                .foregroundStyle(Palette.inkSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)

                            if isCurrentMonth {
                                StitchedPillButton(app.text("journal.jar.dropMood"), role: .primary) {
                                    showDropMoodSheet = true
                                }
                                .padding(.top, 4)
                            }
                        }
                        Spacer()
                    } else {
                        Text(app.text("journal.jar.tapHint"))
                            .font(PeelTypography.handwrittenNote)
                            .foregroundStyle(Palette.inkSecondary)
                            .padding(.top, 4)

                        // Illustrated Mason glass jar framing the live SpriteKit physics simulation
                        GeometryReader { jarProxy in
                            let jarAspect: CGFloat = 333.0 / 512.0
                            let availH = max(200, jarProxy.size.height - 8)
                            let availW = max(140, jarProxy.size.width - 24)
                            let jarWidth = min(availW, availH * jarAspect)
                            let jarHeight = jarWidth / jarAspect
                            let isSimulationActive = !app.editorOpen && !showMonthCard && !showShareJar && !showDropMoodSheet

                            ZStack {
                                // Soft tinted glass body backing aligned strictly to curved inner glass cavity
                                JarCavityShape()
                                    .fill(
                                        colorScheme == .dark
                                            ? LinearGradient(
                                                colors: [
                                                    Color.white.opacity(0.085),
                                                    Color(red: 0.56, green: 0.66, blue: 0.78).opacity(0.075),
                                                    Color.white.opacity(0.115)
                                                ],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                            : LinearGradient(
                                                colors: [
                                                    Palette.glacierSoft.opacity(0.22),
                                                    Palette.glacierSoft.opacity(0.22)
                                                ],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                    )
                                    .overlay {
                                        if colorScheme == .dark {
                                            JarCavityShape()
                                                .stroke(Color.white.opacity(0.24), lineWidth: 1.35)
                                        }
                                    }
                                    .frame(width: jarWidth, height: jarHeight)
                                    .allowsHitTesting(false)

                                // Full-jar SpriteKit physics simulation bounded by curved Mason jar glass walls
                                JarRepresentable(
                                    items: jarItems,
                                    isSimulationActive: isSimulationActive,
                                    reduceMotion: reduceMotion,
                                    quietMode: quietMode,
                                    onTapEntry: { id in
                                        if activeMonthRecords.contains(where: { $0.id == id }) {
                                            PeelHaptics.soft(intensity: 0.7, quietMode: quietMode)
                                            SoundPlayer.shared.playSFX(.stickerDrop, quietMode: quietMode)
                                            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                                                tappedRecordID = id
                                            }
                                        }
                                    },
                                    onSettle: { settled in
                                        save(settled)
                                    }
                                )
                                .frame(width: jarWidth, height: jarHeight)
                                .clipShape(JarCavityShape())

                                // Illustrated clear glass Mason jar & twine overlaid on top
                                if let jarImage = MoodJarArtworkCache.image(for: colorScheme) {
                                    Image(uiImage: jarImage)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: jarWidth, height: jarHeight)
                                        .allowsHitTesting(false)
                                }

                                if overflowStickerCount > 0 {
                                    HStack(spacing: 4) {
                                        Image(systemName: "sparkles")
                                            .font(.system(size: 10.5, weight: .bold))
                                            .foregroundStyle(Palette.lavender)
                                        Text("+\(overflowStickerCount)")
                                            .font(PeelTypography.fishDigits(size: 12.5, weight: .bold))
                                            .foregroundStyle(Palette.ink)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Palette.paperCream.opacity(0.95), in: Capsule())
                                    .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.85), lineWidth: 1))
                                    .shadow(color: Palette.shadow.opacity(0.20), radius: 4, y: 2)
                                    .frame(width: jarWidth, height: jarHeight, alignment: .bottomTrailing)
                                    .offset(x: -14, y: -16)
                                    .allowsHitTesting(false)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }

                        if let selectedRecord = tappedRecordID.flatMap({ id in activeMonthRecords.first(where: { $0.id == id }) }) {
                            Group {
                                if let entryID = selectedRecord.entryId,
                                   let match = entries.first(where: { $0.id == entryID }) {
                                    snippetPreviewCard(match)
                                } else {
                                    standaloneDropPreviewCard(selectedRecord)
                                }
                            }
                            .padding(.horizontal, 16)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }

                        jarRewardBanner
                            .padding(.horizontal, 16)

                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) {
                                if isCurrentMonth {
                                    StitchedPillButton(app.text("journal.jar.dropMood"), role: .primary, compact: true) {
                                        showDropMoodSheet = true
                                    }
                                    StitchedPillButton(app.text("journal.jar.monthCard"), role: .cream, compact: true) {
                                        showMonthCard = true
                                    }
                                } else {
                                    StitchedPillButton(app.text("journal.jar.monthCard"), role: .cream, compact: true) {
                                        showMonthCard = true
                                    }
                                    StitchedPillButton(app.text("calendar.jar.share"), role: .sage, compact: true) {
                                        showShareJar = true
                                    }
                                }
                            }

                            VStack(spacing: 8) {
                                if isCurrentMonth {
                                    StitchedPillButton(app.text("journal.jar.dropMood"), role: .primary, fullWidth: true, compact: true) {
                                        showDropMoodSheet = true
                                    }
                                    StitchedPillButton(app.text("journal.jar.monthCard"), role: .cream, fullWidth: true, compact: true) {
                                        showMonthCard = true
                                    }
                                } else {
                                    StitchedPillButton(app.text("journal.jar.monthCard"), role: .cream, fullWidth: true, compact: true) {
                                        showMonthCard = true
                                    }
                                    StitchedPillButton(app.text("calendar.jar.share"), role: .sage, fullWidth: true, compact: true) {
                                        showShareJar = true
                                    }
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
                    jarRecords: activeMonthRecords,
                    monthTitle: resolvedMonthTitle
                )
            }
            .sheet(isPresented: $showDropMoodSheet) {
                QuickCheckInSheet(pureJarDropOnly: true) { _, grantedFish in
                    app.reconcileCloudSync()
                    app.refreshWidgetSnapshot()
                    if grantedFish > 0 {
                        app.showToast(app.format("journal.checkin.savedJar", grantedFish))
                    } else {
                        app.showToast(app.text("journal.checkin.savedJarNoFish"))
                    }
                }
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
    }

    @ViewBuilder
    private var jarRewardBanner: some View {
        if recordedMonthDayCount >= Self.rewardThreshold || isMonthClaimed {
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
            let ratio = min(1.0, CGFloat(recordedMonthDayCount) / CGFloat(Self.rewardThreshold))
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 18, height: 18))
                    Text(String(
                        format: app.text("calendar.jar.rewardProgress"),
                        locale: Locale(identifier: app.languageCode),
                        recordedMonthDayCount,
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
                            tappedRecordID = nil
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Palette.inkTertiary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.text("common.close"))
                }

                if !entry.displayPreviewText.isEmpty {
                    Text(entry.displayPreviewText)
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

    private func standaloneDropPreviewCard(_ record: StickerJarRecord) -> some View {
        let timeString = record.createdAt.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened)
                .locale(Locale(identifier: app.languageCode))
        )
        return DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 10),
            grainOpacity: 0.04,
            seed: 47
        ) {
            HStack(spacing: 10) {
                StickerArtwork(
                    name: record.stickerId,
                    label: "",
                    tint: Color(MoodCatalog.colorName(for: record.stickerId))
                )
                .frame(width: 42, height: 42)
                .rotationEffect(.degrees(-4))

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(record.dayKey) · \(timeString)")
                        .font(PeelTypography.caption.monospacedDigit())
                        .foregroundStyle(Palette.inkSecondary)
                    Text(app.text(MoodCatalog.labelKey(for: record.stickerId)))
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    removeStandaloneDrop(record)
                } label: {
                    Text(app.text("journal.jar.removeDrop"))
                        .font(PeelTypography.body(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.coral)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)

                Button {
                    PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                        tappedRecordID = nil
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.inkTertiary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.text("common.close"))
            }
        }
    }

    private func removeStandaloneDrop(_ record: StickerJarRecord) {
        guard record.entryId == nil else { return }
        PeelHaptics.soft(intensity: 0.6, quietMode: quietMode)
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
            tappedRecordID = nil
        }
        context.delete(record)
        try? context.save()
    }

    private var monthlyJarCardSheet: some View {
        let collectedMoodIDs = activeMonthRecords.map(\.stickerId)
        let topMood = Dictionary(grouping: collectedMoodIDs, by: { $0 })
            .max { $0.value.count < $1.value.count }?.key ?? "stk_mood_happy"
        var seenUnique = Set<String>()
        let uniqueMoods = collectedMoodIDs.filter { seenUnique.insert($0).inserted }
        let canClaim = recordedMonthDayCount >= Self.rewardThreshold && !isMonthClaimed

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

                            Text(String(format: app.text("journal.jar.count"), locale: Locale(identifier: app.languageCode), activeMonthRecords.count))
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
                            recordedMonthDayCount,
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
        guard recordedMonthDayCount >= Self.rewardThreshold, !isMonthClaimed, !claiming else { return }
        claiming = true
        defer { claiming = false }
        if let grant = await app.commerce.claimReward(reason: "mood_jar", ref: monthKey) {
            let key = scopedClaimedMonthsKey
            var claimed = UserDefaults.standard.stringArray(forKey: key) ?? []
            if !claimed.contains(monthKey) {
                claimed.append(monthKey)
                UserDefaults.standard.set(claimed, forKey: key)
            }
            PeelHaptics.celebrate(quietMode: quietMode)
            SoundPlayer.shared.playSFX(.chime, quietMode: quietMode)
            app.showToast(app.format("fish.gained", grant.delta))
        }
    }

    private static func uprightClampedRotation(_ raw: Double, index: Int) -> Double {
        let fallback = Double((index % 5) - 2) * 0.11
        guard raw.isFinite else { return fallback }
        var wrapped = raw.truncatingRemainder(dividingBy: .pi * 2.0)
        if wrapped > .pi { wrapped -= .pi * 2.0 }
        if wrapped < -.pi { wrapped += .pi * 2.0 }
        if abs(wrapped) > .pi * 0.48 {
            return fallback
        }
        return wrapped
    }

    private static func defaultInteriorPlacement(for index: Int) -> (x: Double, y: Double, rotation: Double) {
        let col = index % 4
        let row = (index / 4) % 6
        let x = 0.21 + Double(col) * 0.19 + Double((row % 2) == 0 ? 0.0 : 0.04)
        let y = 0.10 + Double(row) * 0.13
        let rot = Double((index % 5) - 2) * 0.11
        return (min(max(x, 0.12), 0.88), min(max(y, 0.08), 0.88), rot)
    }

    private static func isValidNormalizedPosition(x: Double, y: Double) -> Bool {
        x.isFinite && y.isFinite && (0.03...0.97).contains(x) && (0.03...0.97).contains(y)
    }

    private func sanitizeAndSyncJarRecords() {
        var didMutate = false
        let currentRecords = monthRecords

        // 1. Repair any out-of-bounds StickerJarRecord coordinates or inverted upside-down resting rotations
        for (idx, record) in currentRecords.enumerated() {
            if !Self.isValidNormalizedPosition(x: record.normalizedX, y: record.normalizedY) {
                let fallback = Self.defaultInteriorPlacement(for: idx)
                let clampedX = record.normalizedX.isFinite ? min(max(record.normalizedX, 0.10), 0.90) : fallback.x
                let repairedX = (record.normalizedX < 0.01 || record.normalizedX > 0.99) ? fallback.x : clampedX
                let repairedY = (record.normalizedY >= 0.03 && record.normalizedY <= 0.97)
                    ? record.normalizedY
                    : fallback.y
                record.normalizedX = min(max(repairedX, 0.04), 0.96)
                record.normalizedY = min(max(repairedY, 0.04), 0.96)
                record.rotationRadians = Self.uprightClampedRotation(record.rotationRadians, index: idx)
                didMutate = true
            } else {
                let upright = Self.uprightClampedRotation(record.rotationRadians, index: idx)
                if abs(upright - record.rotationRadians) > 0.25 {
                    record.rotationRadians = upright
                    didMutate = true
                }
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
        physicsMonthRecords.enumerated().map { index, record in
            let validCoord: (Double, Double)? = {
                guard Self.isValidNormalizedPosition(x: record.normalizedX, y: record.normalizedY) else {
                    return nil
                }
                return (record.normalizedX, record.normalizedY)
            }()
            let fallback = Self.defaultInteriorPlacement(for: index)
            return JarPiece(
                id: record.id.uuidString,
                stickerID: record.stickerId,
                x: validCoord?.0 ?? fallback.x,
                y: validCoord?.1 ?? fallback.y,
                rotation: Self.uprightClampedRotation(record.rotationRadians, index: index)
            )
        }
    }

    private func save(_ pieces: [JarPiece]) {
        guard !pieces.isEmpty else { return }
        var didChange = false
        for (idx, piece) in pieces.enumerated() {
            guard let uuid = UUID(uuidString: piece.id) else { continue }
            let fallback = Self.defaultInteriorPlacement(for: idx)
            let safeX: Double = {
                guard let x = piece.x, x.isFinite else { return fallback.x }
                return min(max(x, 0.03), 0.97)
            }()
            let safeY: Double = {
                guard let y = piece.y, y.isFinite else { return fallback.y }
                return min(max(y, 0.03), 0.97)
            }()
            let safeRot: Double = {
                guard let r = piece.rotation, r.isFinite else { return 0 }
                return r
            }()
            if let record = records.first(where: { ($0.id == uuid || $0.entryId == uuid) && $0.monthKey == monthKey }) {
                let moved = abs(record.normalizedX - safeX) > 0.008
                    || abs(record.normalizedY - safeY) > 0.008
                    || abs(record.rotationRadians - safeRot) > 0.03
                    || record.stickerId != piece.stickerID
                if moved {
                    record.stickerId = piece.stickerID
                    record.normalizedX = safeX
                    record.normalizedY = safeY
                    record.rotationRadians = safeRot
                    didChange = true
                }
            }
        }
        if didChange {
            try? context.save()
        }
    }
}

// MARK: - Mason Jar Curved Glass Cavity Geometry

private enum JarCavityGeometry {
    static let minU: CGFloat = 0.098
    static let maxU: CGFloat = 0.886
    static let centerU: CGFloat = 0.492
    /// Top-down normalized vertical bounds of the clear glass physics cavity inside `obj_mood_jar.png` (333x512).
    static let topV: CGFloat = 0.282
    static let bottomV: CGFloat = 0.920

    /// Visual clip contour aligned to the middle of the outer glass rim stroke so sticker white borders never get clipped.
    static let visualClipUVTop: [(u: CGFloat, v: CGFloat)] = [
        (0.150, 0.270),
        (0.320, 0.266),
        (0.492, 0.266),
        (0.664, 0.266),
        (0.834, 0.270),
        (0.874, 0.290),
        (0.900, 0.326),
        (0.914, 0.372),
        (0.918, 0.420),
        (0.918, 0.808),
        (0.912, 0.840),
        (0.896, 0.872),
        (0.870, 0.900),
        (0.826, 0.922),
        (0.754, 0.935),
        (0.630, 0.940),
        (0.492, 0.942),
        (0.354, 0.940),
        (0.230, 0.935),
        (0.158, 0.922),
        (0.114, 0.900),
        (0.088, 0.872),
        (0.072, 0.840),
        (0.066, 0.808),
        (0.066, 0.420),
        (0.070, 0.372),
        (0.084, 0.326),
        (0.110, 0.290)
    ]

    /// Physics inner glass wall contour inset cleanly inside the inner glass rim.
    static let physicsWallUVTop: [(u: CGFloat, v: CGFloat)] = [
        // Underside of lid & twine collar
        (0.176, 0.285),
        (0.325, 0.282),
        (0.492, 0.282),
        (0.659, 0.282),
        (0.808, 0.285),
        // Right curved glass shoulder
        (0.844, 0.302),
        (0.869, 0.335),
        (0.882, 0.378),
        (0.886, 0.424),
        // Right vertical glass belly
        (0.886, 0.800),
        // Bottom-right curved glass base corner
        (0.880, 0.831),
        (0.865, 0.860),
        (0.840, 0.886),
        (0.798, 0.905),
        (0.732, 0.916),
        // Gently curved clear glass floor
        (0.620, 0.919),
        (0.492, 0.920),
        (0.364, 0.919),
        // Bottom-left curved glass base corner
        (0.252, 0.916),
        (0.186, 0.905),
        (0.144, 0.886),
        (0.119, 0.860),
        (0.104, 0.831),
        (0.098, 0.800),
        // Left vertical glass belly
        (0.098, 0.424),
        // Left curved glass shoulder
        (0.102, 0.378),
        (0.115, 0.335),
        (0.140, 0.302)
    ]

    /// Symmetric width profile `(vTop, leftU, rightU)` sorted from top neck to bottom floor.
    private static let horizontalProfile: [(v: CGFloat, leftU: CGFloat, rightU: CGFloat)] = [
        (0.282, 0.176, 0.808),
        (0.302, 0.140, 0.844),
        (0.335, 0.115, 0.869),
        (0.378, 0.102, 0.882),
        (0.424, 0.098, 0.886),
        (0.800, 0.098, 0.886),
        (0.831, 0.104, 0.880),
        (0.860, 0.119, 0.865),
        (0.886, 0.144, 0.840),
        (0.905, 0.186, 0.798),
        (0.916, 0.252, 0.732),
        (0.920, 0.364, 0.620)
    ]

    static func swiftUIPath(in rect: CGRect) -> Path {
        var path = Path()
        guard let first = visualClipUVTop.first else { return path }
        path.move(to: CGPoint(x: rect.minX + first.u * rect.width, y: rect.minY + first.v * rect.height))
        for pt in visualClipUVTop.dropFirst() {
            path.addLine(to: CGPoint(x: rect.minX + pt.u * rect.width, y: rect.minY + pt.v * rect.height))
        }
        path.closeSubpath()
        return path
    }

    static func spriteKitPath(in size: CGSize) -> CGPath {
        let path = CGMutablePath()
        guard let first = physicsWallUVTop.first else { return path }
        path.move(to: CGPoint(x: first.u * size.width, y: (1.0 - first.v) * size.height))
        for pt in physicsWallUVTop.dropFirst() {
            path.addLine(to: CGPoint(x: pt.u * size.width, y: (1.0 - pt.v) * size.height))
        }
        path.closeSubpath()
        return path
    }

    static func cavityBoundsInScene(_ size: CGSize) -> CGRect {
        let x = minU * size.width
        let w = (maxU - minU) * size.width
        let minY = (1.0 - bottomV) * size.height
        let maxY = (1.0 - topV) * size.height
        return CGRect(x: x, y: minY, width: max(1, w), height: max(1, maxY - minY))
    }

    static func horizontalSpanU(atVTop rawV: CGFloat) -> (leftU: CGFloat, rightU: CGFloat) {
        let v = min(max(rawV, topV), bottomV)
        guard let first = horizontalProfile.first, let last = horizontalProfile.last else {
            return (minU, maxU)
        }
        if v <= first.v { return (first.leftU, first.rightU) }
        if v >= last.v { return (last.leftU, last.rightU) }
        for idx in 0..<(horizontalProfile.count - 1) {
            let a = horizontalProfile[idx]
            let b = horizontalProfile[idx + 1]
            if v >= a.v && v <= b.v {
                let t = (b.v - a.v) > 0.0001 ? (v - a.v) / (b.v - a.v) : 0
                return (
                    a.leftU + (b.leftU - a.leftU) * t,
                    a.rightU + (b.rightU - a.rightU) * t
                )
            }
        }
        return (minU, maxU)
    }

    static func clampScenePoint(_ point: CGPoint, in size: CGSize, margin: CGFloat) -> CGPoint {
        guard size.width > 10, size.height > 10 else { return point }
        let minSceneY = (1.0 - bottomV) * size.height + margin
        let maxSceneY = max(minSceneY, (1.0 - topV) * size.height - margin)
        let clampedY = min(max(point.y, minSceneY), maxSceneY)

        let vTop = 1.0 - (clampedY / size.height)
        let span = horizontalSpanU(atVTop: vTop)
        let minSceneX = span.leftU * size.width + margin
        let maxSceneX = span.rightU * size.width - margin
        let clampedX: CGFloat
        if minSceneX <= maxSceneX {
            clampedX = min(max(point.x, minSceneX), maxSceneX)
        } else {
            clampedX = centerU * size.width
        }
        return CGPoint(x: clampedX, y: clampedY)
    }

    static func scenePoint(fromNormalizedX nx: Double, normalizedY ny: Double, in size: CGSize, margin: CGFloat) -> CGPoint {
        let box = cavityBoundsInScene(size)
        let raw = CGPoint(
            x: box.minX + CGFloat(nx) * box.width,
            y: box.minY + CGFloat(ny) * box.height
        )
        return clampScenePoint(raw, in: size, margin: margin)
    }

    static func normalizedCoordinates(fromScenePoint point: CGPoint, in size: CGSize) -> (x: Double, y: Double) {
        let box = cavityBoundsInScene(size)
        let nx = Double((point.x - box.minX) / max(1, box.width))
        let ny = Double((point.y - box.minY) / max(1, box.height))
        return (
            min(max(nx, 0.03), 0.97),
            min(max(ny, 0.03), 0.97)
        )
    }
}

private struct JarCavityShape: Shape {
    func path(in rect: CGRect) -> Path {
        JarCavityGeometry.swiftUIPath(in: rect)
    }
}

struct JarPiece: Identifiable, Equatable {
    var id: String
    var stickerID: String
    var x: Double?
    var y: Double?
    var rotation: Double?
}

// MARK: - Dark-Mode Clean Glass Jar Artwork Cache (Eliminates Opaque Pale Patches & Lifts Rim Contrast)

private enum MoodJarArtworkCache {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var cachedDarkImage: UIImage?

    static func image(for colorScheme: ColorScheme) -> UIImage? {
        guard let base = UIImage(named: "obj_mood_jar") else { return nil }
        guard colorScheme == .dark else { return base }

        lock.lock()
        if let hit = cachedDarkImage {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let processed = buildCleanDarkJar(from: base) ?? base
        lock.lock()
        cachedDarkImage = processed
        lock.unlock()
        return processed
    }

    private static func buildCleanDarkJar(from source: UIImage) -> UIImage? {
        guard let cg = source.cgImage else { return nil }
        let w = cg.width
        let h = cg.height
        guard w > 16, h > 16 else { return nil }

        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        let fw = Float(w)
        let fh = Float(h)

        for y in 0..<h {
            let v = Float(y) / fh
            for x in 0..<w {
                let idx = (y * w + x) * 4
                let aByte = pixels[idx + 3]
                guard aByte > 0 else { continue }

                let a = Float(aByte) / 255.0
                let invA = 1.0 / max(0.004, a)
                var r = min(255.0, Float(pixels[idx]) * invA)
                var g = min(255.0, Float(pixels[idx + 1]) * invA)
                var b = min(255.0, Float(pixels[idx + 2]) * invA)

                let maxC = max(r, max(g, b))
                let minC = min(r, min(g, b))
                let sat = maxC - minC
                let lum = 0.299 * r + 0.587 * g + 0.114 * b
                let u = Float(x) / fw

                var nextA = a

                // 1. Clean unmasked pale white-background patches inside twine bow loop & lid threads
                let inRightBowLoop = (u > 0.765 && v >= 0.175 && v <= 0.345)
                let inLidZone = (v < 0.275)
                if sat < 40.0 && lum > 155.0 {
                    let whiteness = min(1.0, max(0.0, (lum - 155.0) / 88.0))
                    if inRightBowLoop {
                        nextA = a * (1.0 - whiteness * 0.96)
                    } else if inLidZone {
                        nextA = a * (0.20 + (1.0 - whiteness) * 0.28)
                    } else {
                        // Soft translucent glacier-frost specular glass sheen along jar walls
                        nextA = min(a, 0.22 + (1.0 - whiteness) * 0.16)
                    }
                    r = 216.0
                    g = 224.0
                    b = 234.0
                } else if sat < 46.0 && lum < 120.0 {
                    // 2. Lift dark espresso glass rim strokes so the jar silhouette stands out crisply on dark paper
                    let lift = (120.0 - lum) / 120.0
                    r = min(255.0, r + lift * 138.0)
                    g = min(255.0, g + lift * 128.0)
                    b = min(255.0, b + lift * 116.0)
                    nextA = min(1.0, a * 1.12)
                } else if sat >= 38.0 {
                    // 3. Natural warm hemp twine: gently brighten so fibers pop warmly against dark background
                    r = min(255.0, r * 1.07 + 8.0)
                    g = min(255.0, g * 1.06 + 6.0)
                    b = min(255.0, b * 1.05 + 5.0)
                }

                let clampedA = min(1.0, max(0.0, nextA))
                pixels[idx] = UInt8(min(255.0, max(0.0, r * clampedA)))
                pixels[idx + 1] = UInt8(min(255.0, max(0.0, g * clampedA)))
                pixels[idx + 2] = UInt8(min(255.0, max(0.0, b * clampedA)))
                pixels[idx + 3] = UInt8(clampedA * 255.0)
            }
        }

        guard let outCG = ctx.makeImage() else { return nil }
        return UIImage(cgImage: outCG, scale: source.scale, orientation: source.imageOrientation)
    }
}

// MARK: - SpriteKit Host View & 60Hz CoreMotion Bridge (With 1.5s Idle Sleep & Instant Wake)

final class ShakeCatchingSKView: SKView {
    weak var jarScene: JarScene?
    var onUserWake: (() -> Void)?

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            for delay in [0.05, 0.45] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, self.window != nil else { return }
                    let current = UIResponder.currentFirstResponder
                    if current == nil || !(current is UITextInput) {
                        _ = self.becomeFirstResponder()
                    }
                }
            }
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        onUserWake?()
        super.touchesBegan(touches, with: event)
    }

    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        if motion == .motionShake {
            onUserWake?()
            jarScene?.applySimulatedShakeBurst()
        }
    }
}

private extension UIResponder {
    private static weak var _currentFirstResponder: UIResponder?

    static var currentFirstResponder: UIResponder? {
        _currentFirstResponder = nil
        UIApplication.shared.sendAction(#selector(findFirstResponder(_:)), to: nil, from: nil, for: nil)
        return _currentFirstResponder
    }

    @objc private func findFirstResponder(_ sender: Any?) {
        UIResponder._currentFirstResponder = self
    }
}

struct JarRepresentable: UIViewRepresentable {
    var items: [JarPiece]
    var isSimulationActive: Bool
    var reduceMotion: Bool
    var quietMode: Bool
    var onTapEntry: (UUID) -> Void
    var onSettle: ([JarPiece]) -> Void

    func makeUIView(context: Context) -> ShakeCatchingSKView {
        let view = ShakeCatchingSKView()
        view.allowsTransparency = true
        view.backgroundColor = .clear
        view.preferredFramesPerSecond = 120
        view.ignoresSiblingOrder = true

        let scene = JarScene(size: .zero)
        scene.scaleMode = .resizeFill
        scene.backgroundColor = .clear
        scene.physicsWorld.speed = 0
        scene.reduceMotion = reduceMotion
        scene.quietMode = quietMode
        scene.onTapEntry = onTapEntry
        scene.onAutoSettle = onSettle

        view.presentScene(scene)
        view.jarScene = scene

        context.coordinator.attach(view: view, scene: scene)
        context.coordinator.onSettle = onSettle
        scene.syncItems(items)
        context.coordinator.setSimulationActive(isSimulationActive)
        return view
    }

    func updateUIView(_ uiView: ShakeCatchingSKView, context: Context) {
        guard let scene = uiView.scene as? JarScene else { return }
        uiView.jarScene = scene
        scene.reduceMotion = reduceMotion
        scene.quietMode = quietMode
        scene.onTapEntry = onTapEntry
        scene.onAutoSettle = onSettle

        context.coordinator.attach(view: uiView, scene: scene)
        context.coordinator.onSettle = onSettle
        scene.syncItems(items)
        context.coordinator.setSimulationActive(isSimulationActive)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleUIView(_ uiView: ShakeCatchingSKView, coordinator: Coordinator) {
        coordinator.teardown()
        guard let settled = coordinator.scene?.settled(), !settled.isEmpty else { return }
        coordinator.onSettle?(settled)
    }

    @MainActor
    final class Coordinator {
        weak var view: ShakeCatchingSKView?
        var scene: JarScene?
        var onSettle: (([JarPiece]) -> Void)?

        private let motionManager = CMMotionManager()
        private var wantsActive = false
        private var appIsForeground = true
        private var isIdleSleeping = false
        private var sleepBaselineAccel: CMAcceleration?
        private var lifecycleObservers: [NSObjectProtocol] = []

        init() {
            let center = NotificationCenter.default
            lifecycleObservers.append(
                center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.appIsForeground = false
                        self?.refreshExecutionState()
                    }
                }
            )
            lifecycleObservers.append(
                center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.appIsForeground = true
                        self?.refreshExecutionState()
                    }
                }
            )
        }

        func attach(view: ShakeCatchingSKView, scene: JarScene) {
            self.view = view
            self.scene = scene
            view.onUserWake = { [weak self] in
                self?.wakeFromIdleSleep()
            }
            scene.onEnterIdleSleep = { [weak self] in
                self?.enterIdleSleep()
            }
            scene.onWakeRequested = { [weak self] in
                self?.wakeFromIdleSleep()
            }
        }

        func setSimulationActive(_ active: Bool) {
            let changed = (wantsActive != active)
            wantsActive = active
            if changed && active {
                isIdleSleeping = false
            }
            refreshExecutionState()
        }

        func enterIdleSleep() {
            guard wantsActive && appIsForeground && !isIdleSleeping else { return }
            isIdleSleeping = true
            stopMotionStream()
            scene?.isPaused = true
            view?.isPaused = true
            startLowPowerWakeMonitorIfAvailable()
        }

        func wakeFromIdleSleep() {
            guard isIdleSleeping else { return }
            isIdleSleeping = false
            stopLowPowerWakeMonitor()
            scene?.markAwakeFromIdleSleep()
            refreshExecutionState()
        }

        private func refreshExecutionState() {
            let shouldRun = wantsActive && appIsForeground
            guard let scene else { return }

            if !shouldRun {
                isIdleSleeping = false
                stopLowPowerWakeMonitor()
                stopMotionStream()
                scene.isPaused = true
                view?.isPaused = true
                return
            }

            if isIdleSleeping {
                stopMotionStream()
                scene.isPaused = true
                view?.isPaused = true
                startLowPowerWakeMonitorIfAvailable()
                return
            }

            stopLowPowerWakeMonitor()
            scene.isPaused = false
            view?.isPaused = false
            scene.resumePhysicsIfReady()
            startMotionStreamIfAvailable()
        }

        private func startMotionStreamIfAvailable() {
            guard motionManager.isDeviceMotionAvailable else { return }
            guard !motionManager.isDeviceMotionActive else { return }

            motionManager.deviceMotionUpdateInterval = 1.0 / 60.0
            motionManager.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
                guard let self, let data, let scene = self.scene else { return }
                let orientation = self.view?.window?.windowScene?.interfaceOrientation ?? .portrait
                let screenG = Self.mapToScreen(x: data.gravity.x, y: data.gravity.y, orientation: orientation)
                let screenU = Self.mapToScreen(x: data.userAcceleration.x, y: data.userAcceleration.y, orientation: orientation)

                scene.ingestDeviceMotion(
                    gravityX: screenG.x,
                    gravityY: screenG.y,
                    gravityZ: CGFloat(data.gravity.z),
                    userAccelX: screenU.x,
                    userAccelY: screenU.y,
                    userAccelZ: CGFloat(data.userAcceleration.z),
                    rotationRateZ: CGFloat(data.rotationRate.z)
                )
            }
        }

        private func stopMotionStream() {
            if motionManager.isDeviceMotionActive {
                motionManager.stopDeviceMotionUpdates()
            }
        }

        private func startLowPowerWakeMonitorIfAvailable() {
            guard motionManager.isAccelerometerAvailable, !motionManager.isAccelerometerActive else { return }
            sleepBaselineAccel = nil
            motionManager.accelerometerUpdateInterval = 0.25
            motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let self, self.isIdleSleeping, let accel = data?.acceleration else { return }
                if let base = self.sleepBaselineAccel {
                    let delta = hypot(hypot(accel.x - base.x, accel.y - base.y), accel.z - base.z)
                    if delta > 0.095 {
                        self.wakeFromIdleSleep()
                    }
                } else {
                    self.sleepBaselineAccel = accel
                }
            }
        }

        private func stopLowPowerWakeMonitor() {
            sleepBaselineAccel = nil
            if motionManager.isAccelerometerActive {
                motionManager.stopAccelerometerUpdates()
            }
        }

        func teardown() {
            stopLowPowerWakeMonitor()
            stopMotionStream()
            for token in lifecycleObservers {
                NotificationCenter.default.removeObserver(token)
            }
            lifecycleObservers.removeAll()
        }

        private static func mapToScreen(x hx: Double, y hy: Double, orientation: UIInterfaceOrientation) -> CGPoint {
            switch orientation {
            case .portraitUpsideDown:
                return CGPoint(x: -hx, y: -hy)
            case .landscapeLeft:
                return CGPoint(x: hy, y: -hx)
            case .landscapeRight:
                return CGPoint(x: -hy, y: hx)
            case .portrait, .unknown:
                return CGPoint(x: hx, y: hy)
            @unknown default:
                return CGPoint(x: hx, y: hy)
            }
        }
    }
}

// MARK: - Die-Cut Sticker Alpha Silhouette Convex Hull Cache

private enum StickerHullCache {
    struct Entry {
        let aspect: CGFloat
        /// Strictly convex counter-clockwise vertices in normalized `[-0.5...0.5, -0.5...0.5]` sprite space (`<= 8` verts).
        let normalizedVertices: [CGPoint]
    }

    private static var cache: [String: Entry] = [:]
    private static let lock = NSLock()

    static func entry(for stickerID: String, image: UIImage?) -> Entry {
        lock.lock()
        if let hit = cache[stickerID] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let computed = computeEntry(from: image)
        lock.lock()
        cache[stickerID] = computed
        lock.unlock()
        return computed
    }

    private static func computeEntry(from image: UIImage?) -> Entry {
        guard let cgImage = image?.cgImage, cgImage.width > 4, cgImage.height > 4 else {
            return Entry(aspect: 1.0, normalizedVertices: [])
        }
        let rawAspect = CGFloat(cgImage.width) / CGFloat(cgImage.height)
        let clampedAspect = min(max(rawAspect, 0.62), 1.60)

        let grid = 32
        var pixels = [UInt8](repeating: 0, count: grid * grid * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: grid,
            height: grid,
            bitsPerComponent: 8,
            bytesPerRow: grid * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return Entry(aspect: clampedAspect, normalizedVertices: [])
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: grid, height: grid))

        var points: [CGPoint] = []
        points.reserveCapacity(256)
        let insetScale: CGFloat = 0.98

        for row in 0..<grid {
            for col in 0..<grid {
                let alpha = pixels[(row * grid + col) * 4 + 3]
                if alpha > 52 {
                    let nx = ((CGFloat(col) + 0.5) / CGFloat(grid) - 0.5) * insetScale
                    let ny = (0.5 - (CGFloat(row) + 0.5) / CGFloat(grid)) * insetScale
                    points.append(CGPoint(x: nx, y: ny))
                }
            }
        }

        guard points.count >= 6 else {
            return Entry(aspect: clampedAspect, normalizedVertices: [])
        }

        points.sort { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }

        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }

        var lower: [CGPoint] = []
        for p in points {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 {
                lower.removeLast()
            }
            lower.append(p)
        }

        var upper: [CGPoint] = []
        for p in points.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 {
                upper.removeLast()
            }
            upper.append(p)
        }

        lower.removeLast()
        upper.removeLast()
        var hull = lower + upper

        // Simplify strictly convex CCW polygon down to <= 8 vertices (Box2D optimal limit) via Visvalingam-Whyatt
        while hull.count > 8 {
            var smallestIndex = 0
            var smallestArea = CGFloat.greatestFiniteMagnitude
            let count = hull.count
            for i in 0..<count {
                let prev = hull[(i - 1 + count) % count]
                let curr = hull[i]
                let next = hull[(i + 1) % count]
                let area = abs(cross(prev, curr, next))
                if area < smallestArea {
                    smallestArea = area
                    smallestIndex = i
                }
            }
            hull.remove(at: smallestIndex)
        }

        return Entry(aspect: clampedAspect, normalizedVertices: hull.count >= 4 ? hull : [])
    }
}

// MARK: - JarScene (Multi-Directional Gravity, Inertial Shake, Swirl & Tactile Collisions)

final class JarScene: SKScene, SKPhysicsContactDelegate {
    private enum PhysicsCategory {
        static let wall: UInt32 = 1 << 0
        static let sticker: UInt32 = 1 << 1
    }

    private static let shadowNodeName = "__peel_sticker_shadow"
    private static let baseGravityMagnitude: CGFloat = 17.5
    private static let maxLinearSpeed: CGFloat = 1850
    private static let maxAngularSpeed: CGFloat = 18.0
    private static let maxPhysicsBodies = 45
    private static let idleSleepDelay: TimeInterval = 1.5

    var onTapEntry: ((UUID) -> Void)?
    var onAutoSettle: (([JarPiece]) -> Void)?
    var onEnterIdleSleep: (() -> Void)?
    var onWakeRequested: (() -> Void)?
    var reduceMotion: Bool = false
    var quietMode: Bool = false

    private var pendingItems: [JarPiece] = []
    private var stickerNodesByID: [String: SKSpriteNode] = [:]
    private var stickerIDByNodeID: [String: String] = [:]
    private var orderedIDs: [String] = []
    private var hasPerformedInitialSpawn = false

    private var settledDuration: TimeInterval = 0
    private var hasSavedCurrentRest = false
    private var hasTriggeredIdleSleep = false
    private var lastFrameTimestamp: TimeInterval = 0
    private var sceneStartTime: TimeInterval = 0
    private var lastHapticTime: TimeInterval = 0

    // Live 3D motion state in screen coordinates
    private var gravityUnit = CGVector(dx: 0, dy: -1)
    private var gravityZ: CGFloat = 0
    private var smoothedShake = CGVector.zero
    private var latestUserAccelZ: CGFloat = 0
    private var currentRotationRateZ: CGFloat = 0
    private var previousRotationRateZ: CGFloat = 0
    private var smoothedAngularAccelZ: CGFloat = 0

    // Direct touch drag / flick / tap interaction
    private weak var activeTouch: UITouch?
    private weak var grabbedNode: SKSpriteNode?
    private var touchStartPoint: CGPoint = .zero
    private var touchLastPoint: CGPoint = .zero
    private var touchLastTimestamp: TimeInterval = 0
    private var touchVelocity: CGVector = .zero
    private var touchDidDrag = false

    private var nominalStickerSide: CGFloat {
        min(56, max(38, size.width * 0.180))
    }

    private var safetyMargin: CGFloat {
        nominalStickerSide * 0.43
    }

    private var hasValidJarBounds: Bool {
        size.width > 90 && size.height > 120
    }

    override func didMove(to view: SKView) {
        super.didMove(to: view)
        physicsWorld.contactDelegate = self
        physicsWorld.gravity = CGVector(dx: 0, dy: -Self.baseGravityMagnitude)
        sceneStartTime = CACurrentMediaTime()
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

        rebuildWalls()

        if !hasPerformedInitialSpawn, !pendingItems.isEmpty {
            reconcileNodes(with: pendingItems, forceFullRebuild: true)
        } else if !stickerNodesByID.isEmpty {
            let sizeDelta = hypot(size.width - oldSize.width, size.height - oldSize.height)
            if sizeDelta > 18 {
                refreshNodeSizesForCurrentBounds()
            }
            clampAllNodesInsideCavity()
            wakeAllBodies()
        }
        resumePhysicsIfReady()
    }

    func resumePhysicsIfReady() {
        guard hasValidJarBounds else { return }
        if physicsBody == nil {
            rebuildWalls()
        }
        physicsWorld.speed = 1.0
    }

    // MARK: - 60Hz CoreMotion Ingestion

    func ingestDeviceMotion(
        gravityX: CGFloat,
        gravityY: CGFloat,
        gravityZ gz: CGFloat,
        userAccelX: CGFloat,
        userAccelY: CGFloat,
        userAccelZ uz: CGFloat,
        rotationRateZ rotZ: CGFloat
    ) {
        guard hasValidJarBounds else { return }

        let prevGX = gravityUnit.dx
        let prevGY = gravityUnit.dy
        gravityUnit = CGVector(dx: gravityX, dy: gravityY)
        gravityZ = min(max(gz, -1.0), 1.0)

        // Deadzone tiny MEMS accelerometer white noise (< 0.022 G) while keeping immediate response to real motion
        let rawMag = hypot(userAccelX, userAccelY)
        let targetShake: CGVector
        if rawMag > 0.022 {
            let cleanScale = (rawMag - 0.022) / rawMag
            let cleanX = userAccelX * cleanScale
            let cleanY = userAccelY * cleanScale
            let gain: CGFloat = reduceMotion ? 26.0 : 54.0
            let highGBoost: CGFloat = 1.0 + min(0.90, max(0, rawMag - 0.40) * 0.75)
            targetShake = CGVector(dx: cleanX * gain * highGBoost, dy: cleanY * gain * highGBoost)
        } else {
            targetShake = .zero
        }

        // Fast low-latency blend so crisp wrist snaps transmit instantly without single-sample spikes
        smoothedShake = CGVector(
            dx: smoothedShake.dx * 0.30 + targetShake.dx * 0.70,
            dy: smoothedShake.dy * 0.30 + targetShake.dy * 0.70
        )
        latestUserAccelZ = abs(uz) > 0.04 ? uz : 0
        currentRotationRateZ = abs(rotZ) > 0.05 ? rotZ : 0

        physicsWorld.gravity = CGVector(
            dx: gravityUnit.dx * Self.baseGravityMagnitude + smoothedShake.dx,
            dy: gravityUnit.dy * Self.baseGravityMagnitude + smoothedShake.dy
        )

        let tiltShift = hypot(gravityUnit.dx - prevGX, gravityUnit.dy - prevGY)
        if tiltShift > 0.010 || rawMag > 0.032 || abs(uz) > 0.25 || abs(rotZ) > 0.22 {
            wakeAllBodies()
        }
    }

    /// Used by hardware/Simulator `.motionShake` when CoreMotion sensors are unavailable or via shake gesture.
    func applySimulatedShakeBurst() {
        guard hasValidJarBounds else { return }
        resumePhysicsIfReady()
        wakeAllBodies()

        let pulses: [(delay: TimeInterval, vec: CGVector, spin: CGFloat)] = [
            (0.00, CGVector(dx: -860, dy: 1420), 10.5),
            (0.10, CGVector(dx: 940, dy: 1360), -11.5),
            (0.20, CGVector(dx: -580, dy: 980), 8.5)
        ]

        for (stepIdx, pulse) in pulses.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + pulse.delay) { [weak self] in
                guard let self, self.hasValidJarBounds else { return }
                self.wakeAllBodies()
                for (nodeIdx, id) in self.orderedIDs.enumerated() {
                    guard let node = self.stickerNodesByID[id], let body = node.physicsBody else { continue }
                    let phase = CGFloat((nodeIdx + stepIdx) % 3 - 1) * 145
                    let jitterY = CGFloat((nodeIdx * 37) % 160) - 60
                    body.velocity = CGVector(
                        dx: min(max(body.velocity.dx * 0.45 + pulse.vec.dx + phase, -Self.maxLinearSpeed), Self.maxLinearSpeed),
                        dy: min(max(body.velocity.dy * 0.45 + pulse.vec.dy + jitterY, -Self.maxLinearSpeed), Self.maxLinearSpeed)
                    )
                    let spinSign: CGFloat = (nodeIdx.isMultiple(of: 2) ? 1.0 : -0.85)
                    body.angularVelocity = min(max(body.angularVelocity + pulse.spin * spinSign, -Self.maxAngularSpeed), Self.maxAngularSpeed)
                }
                PeelHaptics.soft(intensity: stepIdx == 0 ? 0.80 : 0.55, quietMode: self.quietMode)
            }
        }
    }

    // MARK: - Per-Frame Physics Solver (Swirl, 3D Glass Friction, Shadow Parallax & Settle Detection)

    override func update(_ currentTime: TimeInterval) {
        super.update(currentTime)
        guard hasValidJarBounds, physicsWorld.speed > 0 else { return }

        let dt = lastFrameTimestamp > 0 ? min(1.0 / 20.0, max(0, currentTime - lastFrameTimestamp)) : (1.0 / 60.0)
        lastFrameTimestamp = currentTime

        // Maintain live composite gravity + decaying shake impulse between sensor samples
        smoothedShake.dx *= 0.88
        smoothedShake.dy *= 0.88
        latestUserAccelZ *= 0.82
        physicsWorld.gravity = CGVector(
            dx: gravityUnit.dx * Self.baseGravityMagnitude + smoothedShake.dx,
            dy: gravityUnit.dy * Self.baseGravityMagnitude + smoothedShake.dy
        )

        // Angular acceleration around Z axis for realistic jar swirling (Euler + centrifugal forces)
        let rawAlphaZ = dt > 0.0001 ? (currentRotationRateZ - previousRotationRateZ) / CGFloat(dt) : 0
        previousRotationRateZ = currentRotationRateZ
        let clampedAlphaZ = min(max(rawAlphaZ, -55), 55)
        smoothedAngularAccelZ = smoothedAngularAccelZ * 0.55 + clampedAlphaZ * 0.45

        // 3D normal-force sliding damping when phone lies flat (|gz| -> 1) vs free air fall when upright (|gz| -> 0)
        let flatFactor = gravityZ * gravityZ
        let targetLinearDamping: CGFloat = 0.13 + flatFactor * 1.55
        let targetAngularDamping: CGFloat = 0.16 + flatFactor * 1.15

        // Gravity-aligned subtle contact shadow offset in scene coordinates
        let inPlaneMag = hypot(gravityUnit.dx, gravityUnit.dy)
        let shadowSceneX = inPlaneMag > 0.12 ? gravityUnit.dx * 3.2 : 0.7
        let shadowSceneY = inPlaneMag > 0.12 ? gravityUnit.dy * 3.2 : -1.5

        let cavityCenter = CGPoint(x: JarCavityGeometry.centerU * size.width, y: size.height * 0.42)
        let shakeSpeedMag = hypot(smoothedShake.dx, smoothedShake.dy)
        let zRattleMag = abs(latestUserAccelZ)
        let omegaZ = currentRotationRateZ
        let alphaZ = smoothedAngularAccelZ

        // Drive finger-dragged sticker smoothly via physics velocity so it collides naturally with neighbors
        if touchDidDrag, let grabbed = grabbedNode, let body = grabbed.physicsBody {
            let clampedTarget = JarCavityGeometry.clampScenePoint(touchLastPoint, in: size, margin: safetyMargin * 0.88)
            let dx = clampedTarget.x - grabbed.position.x
            let dy = clampedTarget.y - grabbed.position.y
            body.isResting = false
            body.velocity = CGVector(
                dx: min(max(dx * 20.0, -1550), 1550),
                dy: min(max(dy * 20.0, -1550), 1550)
            )
        }

        var allQuiet = !orderedIDs.isEmpty
        let fDt = CGFloat(dt)

        for (index, id) in orderedIDs.enumerated() {
            guard let node = stickerNodesByID[id], let body = node.physicsBody else { continue }

            body.linearDamping = targetLinearDamping
            body.angularDamping = targetAngularDamping

            // 1. Rotational swirl forces (Euler tangential + outward centrifugal) when twisting phone
            if abs(omegaZ) > 0.18 || abs(alphaZ) > 1.2 {
                let rx = node.position.x - cavityCenter.x
                let ry = node.position.y - cavityCenter.y
                let swirlScale: CGFloat = reduceMotion ? 0.45 : 0.85
                let axEuler = alphaZ * ry * swirlScale
                let ayEuler = -alphaZ * rx * swirlScale
                let centScale: CGFloat = reduceMotion ? 0.35 : 0.65
                let axCent = omegaZ * omegaZ * rx * centScale
                let ayCent = omegaZ * omegaZ * ry * centScale

                body.velocity.dx += (axEuler + axCent) * fDt
                body.velocity.dy += (ayEuler + ayCent) * fDt
                body.angularVelocity -= alphaZ * 0.16 * fDt
            }

            // 2. Per-piece organic scatter & spin during vigorous shakes (including Z-axis perpendicular shakes)
            if (shakeSpeedMag > 16.0 || zRattleMag > 0.35), node !== grabbedNode {
                let seedAngle = CGFloat(index) * 2.39996 + CGFloat(currentTime * 19.0)
                let scatterStrength = (shakeSpeedMag * 3.2 + zRattleMag * 320.0) * (reduceMotion ? 0.4 : 1.0)
                body.velocity.dx += cos(seedAngle) * scatterStrength * fDt
                body.velocity.dy += sin(seedAngle * 1.13) * scatterStrength * fDt
                body.angularVelocity += sin(seedAngle * 0.77) * (scatterStrength * 0.014) * fDt
            }

            // 2b. Subtle bottom-weighted center-of-mass righting torque so stickers settle upright instead of upside-down
            if node !== grabbedNode, inPlaneMag > 0.22, shakeSpeedMag < 24.0 {
                let restAngleBias = CGFloat((index % 5) - 2) * 0.085
                let theta = node.zRotation - restAngleBias
                let normGX = gravityUnit.dx / inPlaneMag
                let normGY = gravityUnit.dy / inPlaneMag
                let torque = (normGX * cos(theta) + normGY * sin(theta)) * 24.0
                body.angularVelocity += torque * fDt
                if hypot(body.velocity.dx, body.velocity.dy) < 42.0 {
                    body.angularDamping = max(targetAngularDamping, 0.95)
                }
            }

            // 3. Clamp extreme velocities & rescue only if a body ever escaped outer cavity bounds
            let speed = hypot(body.velocity.dx, body.velocity.dy)
            if speed > Self.maxLinearSpeed {
                let scale = Self.maxLinearSpeed / speed
                body.velocity.dx *= scale
                body.velocity.dy *= scale
            }
            if abs(body.angularVelocity) > Self.maxAngularSpeed {
                body.angularVelocity = body.angularVelocity > 0 ? Self.maxAngularSpeed : -Self.maxAngularSpeed
            }

            let outerBounds = JarCavityGeometry.cavityBoundsInScene(size).insetBy(dx: 6, dy: 6)
            if !outerBounds.contains(node.position) {
                node.position = JarCavityGeometry.clampScenePoint(node.position, in: size, margin: safetyMargin * 0.72)
            }

            // 4. Update child contact shadow in rotated local sprite space
            if let shadow = node.childNode(withName: Self.shadowNodeName) {
                let cosR = cos(node.zRotation)
                let sinR = sin(node.zRotation)
                shadow.position = CGPoint(
                    x: shadowSceneX * cosR + shadowSceneY * sinR,
                    y: -shadowSceneX * sinR + shadowSceneY * cosR
                )
            }

            if hypot(body.velocity.dx, body.velocity.dy) >= 6.0 || abs(body.angularVelocity) >= 0.25 {
                allQuiet = false
            }
        }

        // Persist settled coordinates at 0.75s, then pause 120fps SKView & 60Hz CoreMotion at 1.5s rest
        if allQuiet && !touchDidDrag && shakeSpeedMag < 2.0 {
            settledDuration += dt
            if settledDuration >= 0.75 && !hasSavedCurrentRest {
                hasSavedCurrentRest = true
                onAutoSettle?(settled())
            }
            if settledDuration >= Self.idleSleepDelay && !hasTriggeredIdleSleep {
                hasTriggeredIdleSleep = true
                onEnterIdleSleep?()
            }
        } else {
            settledDuration = 0
            if !allQuiet {
                hasSavedCurrentRest = false
                hasTriggeredIdleSleep = false
            }
        }
    }

    func markAwakeFromIdleSleep() {
        settledDuration = 0
        hasTriggeredIdleSleep = false
        lastFrameTimestamp = 0
    }

    private func wakeAllBodies() {
        settledDuration = 0
        hasSavedCurrentRest = false
        if hasTriggeredIdleSleep {
            hasTriggeredIdleSleep = false
            onWakeRequested?()
        }
        for node in stickerNodesByID.values {
            node.physicsBody?.isResting = false
        }
    }

    // MARK: - Tactile Collision Haptics

    nonisolated func didBegin(_ contact: SKPhysicsContact) {
        let impulse = contact.collisionImpulse
        guard impulse > 0.01 else { return }
        let massA = contact.bodyA.mass
        let massB = contact.bodyB.mass
        let hitWall = (contact.bodyA.categoryBitMask == PhysicsCategory.wall)
            || (contact.bodyB.categoryBitMask == PhysicsCategory.wall)

        let refMass: CGFloat
        if massA > 0 && massB > 0 {
            refMass = min(massA, massB)
        } else {
            refMass = max(0.02, max(massA, massB))
        }
        let deltaV = impulse / max(0.015, refMass)

        MainActor.assumeIsolated {
            self.emitCollisionHaptic(deltaV: deltaV, hitWall: hitWall)
        }
    }

    private func emitCollisionHaptic(deltaV: CGFloat, hitWall: Bool) {
        guard !quietMode else { return }
        let now = CACurrentMediaTime()
        // Suppress haptics during initial layout settle right when sheet opens
        guard now - sceneStartTime > 0.38 else { return }

        let threshold: CGFloat = hitWall ? 1.65 : 2.10
        guard deltaV >= threshold else { return }

        let minInterval: TimeInterval = deltaV > 4.5 ? 0.055 : 0.085
        guard now - lastHapticTime >= minInterval else { return }
        lastHapticTime = now

        if hitWall && deltaV > 4.8 {
            PeelHaptics.ratchetTick(quietMode: quietMode)
        } else {
            let normalized = min(0.92, max(0.22, (deltaV - threshold) / 5.2 + 0.22))
            PeelHaptics.soft(intensity: normalized, quietMode: quietMode)
        }
    }

    // MARK: - Direct Finger Tap, Stir & Flick

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        resumePhysicsIfReady()
        wakeAllBodies()

        let loc = touch.location(in: self)
        activeTouch = touch
        touchStartPoint = loc
        touchLastPoint = loc
        touchLastTimestamp = touch.timestamp
        touchVelocity = .zero
        touchDidDrag = false
        grabbedNode = topStickerNode(at: loc)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        let loc = touch.location(in: self)
        let dt = max(1.0 / 240.0, touch.timestamp - touchLastTimestamp)

        let instVX = (loc.x - touchLastPoint.x) / CGFloat(dt)
        let instVY = (loc.y - touchLastPoint.y) / CGFloat(dt)
        touchVelocity = CGVector(
            dx: touchVelocity.dx * 0.35 + instVX * 0.65,
            dy: touchVelocity.dy * 0.35 + instVY * 0.65
        )
        touchLastPoint = loc
        touchLastTimestamp = touch.timestamp

        if !touchDidDrag && hypot(loc.x - touchStartPoint.x, loc.y - touchStartPoint.y) > 9.0 {
            touchDidDrag = true
            PeelHaptics.selection(quietMode: quietMode)
        }

        guard touchDidDrag else { return }
        wakeAllBodies()

        // If dragging across open space without holding a single sticker, stir stickers brushed by the finger
        if grabbedNode == nil {
            let brushRadius = nominalStickerSide * 0.78
            for node in stickerNodesByID.values {
                let dist = hypot(node.position.x - loc.x, node.position.y - loc.y)
                if dist < brushRadius, let body = node.physicsBody {
                    body.isResting = false
                    let falloff = max(0.25, 1.0 - dist / brushRadius)
                    body.velocity = CGVector(
                        dx: min(max(body.velocity.dx * 0.55 + touchVelocity.dx * 0.48 * falloff, -1450), 1450),
                        dy: min(max(body.velocity.dy * 0.55 + touchVelocity.dy * 0.48 * falloff, -1450), 1450)
                    )
                }
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        let endLoc = touch.location(in: self)

        if !touchDidDrag {
            if let tapped = grabbedNode ?? topStickerNode(at: endLoc),
               let idStr = tapped.userData?["recordID"] as? String,
               let uuid = UUID(uuidString: idStr) {
                if let body = tapped.physicsBody {
                    body.isResting = false
                    let upX = -gravityUnit.dx * 260 + CGFloat.random(in: -95...95)
                    let upY = -gravityUnit.dy * 260 + 120
                    body.velocity.dx += upX
                    body.velocity.dy += upY
                    body.angularVelocity += CGFloat.random(in: -4.2...4.2)
                }
                onTapEntry?(uuid)
            } else {
                applyGlassTapRipple(at: endLoc)
            }
        } else if let grabbed = grabbedNode, let body = grabbed.physicsBody {
            body.isResting = false
            body.velocity = CGVector(
                dx: min(max(touchVelocity.dx * 0.85, -1650), 1650),
                dy: min(max(touchVelocity.dy * 0.85, -1650), 1650)
            )
            body.angularVelocity += min(max(-touchVelocity.dx * 0.008, -12), 12)
        }

        clearTouchTracking()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        clearTouchTracking()
    }

    private func clearTouchTracking() {
        activeTouch = nil
        grabbedNode = nil
        touchDidDrag = false
        touchVelocity = .zero
    }

    private func topStickerNode(at location: CGPoint) -> SKSpriteNode? {
        for node in nodes(at: location) {
            if let sprite = node as? SKSpriteNode, sprite.userData?["recordID"] != nil {
                return sprite
            }
            if let parentSprite = node.parent as? SKSpriteNode, parentSprite.userData?["recordID"] != nil {
                return parentSprite
            }
        }
        return nil
    }

    private func applyGlassTapRipple(at tapPoint: CGPoint) {
        wakeAllBodies()
        PeelHaptics.soft(intensity: 0.45, quietMode: quietMode)
        let againstGX = -gravityUnit.dx
        let againstGY = -gravityUnit.dy
        for node in stickerNodesByID.values {
            guard let body = node.physicsBody else { continue }
            let dx = node.position.x - tapPoint.x
            let dy = node.position.y - tapPoint.y
            let dist = max(32, hypot(dx, dy))
            let strength = min(420, 18000 / dist)
            body.isResting = false
            body.velocity.dx += (dx / dist) * strength * 0.55 + againstGX * strength * 0.75 + CGFloat.random(in: -70...70)
            body.velocity.dy += (dy / dist) * strength * 0.55 + againstGY * strength * 0.90
            body.angularVelocity += CGFloat.random(in: -5.5...5.5)
        }
    }

    // MARK: - Curved Glass Wall & Incremental Sticker Spawning

    private func rebuildWalls() {
        guard hasValidJarBounds else { return }
        let wallBody = SKPhysicsBody(edgeLoopFrom: JarCavityGeometry.spriteKitPath(in: size))
        wallBody.categoryBitMask = PhysicsCategory.wall
        wallBody.collisionBitMask = PhysicsCategory.sticker
        wallBody.contactTestBitMask = PhysicsCategory.sticker
        wallBody.friction = 0.30
        wallBody.restitution = 0.28
        physicsBody = wallBody
    }

    private func clampAllNodesInsideCavity() {
        let margin = safetyMargin * 0.85
        for node in stickerNodesByID.values {
            node.position = JarCavityGeometry.clampScenePoint(node.position, in: size, margin: margin)
        }
    }

    func syncItems(_ items: [JarPiece]) {
        pendingItems = items
        guard hasValidJarBounds else {
            physicsWorld.speed = 0
            return
        }
        reconcileNodes(with: items, forceFullRebuild: !hasPerformedInitialSpawn)
    }

    private func reconcileNodes(with rawItems: [JarPiece], forceFullRebuild: Bool) {
        let items = rawItems.count > Self.maxPhysicsBodies
            ? Array(rawItems.suffix(Self.maxPhysicsBodies))
            : rawItems

        if forceFullRebuild {
            physicsWorld.speed = 0
            removeAllChildren()
            stickerNodesByID.removeAll()
            stickerIDByNodeID.removeAll()
            orderedIDs.removeAll()
            rebuildWalls()

            for (index, item) in items.enumerated() {
                let node = buildStickerNode(for: item, index: index, isLiveTopDrop: false)
                stickerNodesByID[item.id] = node
                stickerIDByNodeID[item.id] = item.stickerID
                orderedIDs.append(item.id)
                addChild(node)
            }

            hasPerformedInitialSpawn = true
            sceneStartTime = CACurrentMediaTime()
            resumePhysicsIfReady()
            wakeAllBodies()
            return
        }

        let incomingIDs = Set(items.map(\.id))
        var didMutateNodes = false

        // 1. Remove deleted stickers cleanly and let neighbors settle into the space
        for existingID in Array(stickerNodesByID.keys) where !incomingIDs.contains(existingID) {
            stickerNodesByID[existingID]?.removeFromParent()
            stickerNodesByID.removeValue(forKey: existingID)
            stickerIDByNodeID.removeValue(forKey: existingID)
            didMutateNodes = true
        }

        // 2. Update modified sticker artwork or drop newly added stickers from the jar neck
        var nextOrderedIDs: [String] = []
        nextOrderedIDs.reserveCapacity(items.count)

        for (index, item) in items.enumerated() {
            nextOrderedIDs.append(item.id)
            if let existingNode = stickerNodesByID[item.id] {
                existingNode.zPosition = CGFloat(index) * 2.0 + 2.0
                if stickerIDByNodeID[item.id] != item.stickerID {
                    configureSpriteAppearanceAndBody(node: existingNode, id: item.id, stickerID: item.stickerID)
                    stickerIDByNodeID[item.id] = item.stickerID
                    didMutateNodes = true
                }
            } else {
                let droppedNode = buildStickerNode(for: item, index: index, isLiveTopDrop: true)
                stickerNodesByID[item.id] = droppedNode
                stickerIDByNodeID[item.id] = item.stickerID
                addChild(droppedNode)
                didMutateNodes = true
            }
        }

        orderedIDs = nextOrderedIDs
        if didMutateNodes {
            onWakeRequested?()
            resumePhysicsIfReady()
            wakeAllBodies()
        }
    }

    private func refreshNodeSizesForCurrentBounds() {
        for (index, id) in orderedIDs.enumerated() {
            guard let node = stickerNodesByID[id], let stickerID = stickerIDByNodeID[id] else { continue }
            let savedVelocity = node.physicsBody?.velocity ?? .zero
            let savedAngVel = node.physicsBody?.angularVelocity ?? 0
            configureSpriteAppearanceAndBody(node: node, id: id, stickerID: stickerID)
            node.zPosition = CGFloat(index) * 2.0 + 2.0
            node.physicsBody?.velocity = savedVelocity
            node.physicsBody?.angularVelocity = savedAngVel
        }
    }

    private func buildStickerNode(for item: JarPiece, index: Int, isLiveTopDrop: Bool) -> SKSpriteNode {
        let node = SKSpriteNode()
        node.zPosition = CGFloat(index) * 2.0 + 2.0
        configureSpriteAppearanceAndBody(node: node, id: item.id, stickerID: item.stickerID)

        let margin = max(node.size.width, node.size.height) * 0.44
        if isLiveTopDrop {
            let nx = item.x ?? (0.35 + Double(index % 3) * 0.15)
            let ny = max(0.82, item.y ?? 0.86)
            node.position = JarCavityGeometry.scenePoint(
                fromNormalizedX: nx,
                normalizedY: ny,
                in: size,
                margin: margin
            )
            node.zRotation = CGFloat(item.rotation ?? Double.random(in: -0.22...0.22))
            node.physicsBody?.velocity = CGVector(
                dx: CGFloat.random(in: -45...45),
                dy: -110
            )
            node.physicsBody?.angularVelocity = CGFloat.random(in: -2.2...2.2)
        } else if let x = item.x, let y = item.y, x.isFinite, y.isFinite {
            node.position = JarCavityGeometry.scenePoint(
                fromNormalizedX: x,
                normalizedY: y,
                in: size,
                margin: margin
            )
            node.zRotation = CGFloat(item.rotation ?? 0)
        } else {
            let col = index % 4
            let row = (index / 4) % 6
            let nx = 0.22 + Double(col) * 0.18
            let ny = 0.10 + Double(row) * 0.13
            node.position = JarCavityGeometry.scenePoint(
                fromNormalizedX: nx,
                normalizedY: ny,
                in: size,
                margin: margin
            )
            node.zRotation = CGFloat((index % 5) - 2) * 0.10
        }

        return node
    }

    private func configureSpriteAppearanceAndBody(node: SKSpriteNode, id: String, stickerID: String) {
        let baseSide = nominalStickerSide
        let uiImage = UIImage(named: stickerID)
        let hullEntry = StickerHullCache.entry(for: stickerID, image: uiImage)
        let sqrtAspect = sqrt(hullEntry.aspect)
        let targetSize = CGSize(
            width: baseSide * sqrtAspect,
            height: baseSide / sqrtAspect
        )

        if let uiImage {
            let tex = SKTexture(image: uiImage)
            node.texture = tex
            node.color = .clear
            node.size = targetSize
        } else {
            let fallbackTex = SKTexture(imageNamed: stickerID)
            node.texture = fallbackTex
            node.color = UIColor(named: "accentPolarBlue") ?? .systemTeal
            node.size = targetSize
        }

        node.name = id + "|" + stickerID
        let data = NSMutableDictionary()
        data["recordID"] = id
        data["stickerID"] = stickerID
        node.userData = data

        // Subtle gravity-aligned die-cut contact shadow child sprite
        node.childNode(withName: Self.shadowNodeName)?.removeFromParent()
        if let tex = node.texture {
            let shadow = SKSpriteNode(texture: tex)
            shadow.name = Self.shadowNodeName
            shadow.size = targetSize
            shadow.color = UIColor(red: 0.18, green: 0.13, blue: 0.10, alpha: 1.0)
            shadow.colorBlendFactor = 1.0
            shadow.alpha = 0.15
            shadow.zPosition = -0.5
            shadow.position = CGPoint(x: 0.7, y: -2.6)
            node.addChild(shadow)
        }

        // Exact convex hull polygon body with slight upward hull shift (+0.045H) so effective COM sits lower in belly
        let comShiftY = targetSize.height * 0.045
        let body: SKPhysicsBody
        if hullEntry.normalizedVertices.count >= 4 {
            let hullPath = CGMutablePath()
            let first = hullEntry.normalizedVertices[0]
            hullPath.move(to: CGPoint(x: first.x * targetSize.width, y: first.y * targetSize.height + comShiftY))
            for v in hullEntry.normalizedVertices.dropFirst() {
                hullPath.addLine(to: CGPoint(x: v.x * targetSize.width, y: v.y * targetSize.height + comShiftY))
            }
            hullPath.closeSubpath()
            body = SKPhysicsBody(polygonFrom: hullPath)
        } else {
            body = SKPhysicsBody(
                circleOfRadius: min(targetSize.width, targetSize.height) * 0.45,
                center: CGPoint(x: 0, y: comShiftY)
            )
        }

        // Deterministic micro-variation per sticker so tokens tumble organically instead of moving in lockstep
        var hashAcc: UInt64 = 1469598103934665603
        for byte in id.utf8 {
            hashAcc ^= UInt64(byte)
            hashAcc &*= 1099511628211
        }
        let unitJitter = CGFloat(hashAcc % 1000) / 1000.0 // 0...1

        body.usesPreciseCollisionDetection = true
        body.allowsRotation = true
        body.density = 0.94 + unitJitter * 0.14
        body.restitution = 0.25 + unitJitter * 0.09
        body.friction = 0.34 + unitJitter * 0.09
        body.linearDamping = 0.13
        body.angularDamping = 0.16
        body.categoryBitMask = PhysicsCategory.sticker
        body.collisionBitMask = PhysicsCategory.wall | PhysicsCategory.sticker
        body.contactTestBitMask = PhysicsCategory.wall | PhysicsCategory.sticker
        node.physicsBody = body
    }

    func settled() -> [JarPiece] {
        guard hasValidJarBounds else { return [] }
        return orderedIDs.compactMap { id in
            guard let node = stickerNodesByID[id],
                  let stickerID = stickerIDByNodeID[id] else { return nil }
            let norm = JarCavityGeometry.normalizedCoordinates(fromScenePoint: node.position, in: size)
            guard norm.x.isFinite, norm.y.isFinite else { return nil }
            return JarPiece(
                id: id,
                stickerID: stickerID,
                x: norm.x,
                y: norm.y,
                rotation: Double(node.zRotation)
            )
        }
    }
}
