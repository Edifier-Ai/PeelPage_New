import PenguinCore
import SwiftData
import SwiftUI
import UIKit

private enum NotebookCoverPalette {
    struct CoverColor: Identifiable {
        let id: String
        let assetName: String
    }

    static let colors: [CoverColor] = [
        CoverColor(id: "sage", assetName: "sageSoft"),
        CoverColor(id: "lavender", assetName: "lavenderSoft"),
        CoverColor(id: "butter", assetName: "butterSoft"),
        CoverColor(id: "glacier", assetName: "glacierSoft"),
        CoverColor(id: "kraft", assetName: "paperKraft")
    ]

    static let stickers: [String] = [
        "stk_nav_journal",
        "stk_mood_happy",
        "stk_mood_cozy",
        "stk_mood_coffee",
        "stk_mood_star",
        "stk_mood_cocoa",
        "stk_penguin_idle",
        "stk_penguin_reading"
    ]

    static func colorAsset(for token: String) -> String {
        colors.first { $0.id == token }?.assetName ?? "sageSoft"
    }
}

struct JournalHomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Query(sort: [SortDescriptor(\JournalEntry.entryDateKey, order: .reverse),
                  SortDescriptor(\JournalEntry.createdAt, order: .reverse)])
    private var entries: [JournalEntry]
    @Query(sort: \JournalFolder.sortOrder) private var folders: [JournalFolder]

    var open: (UUID) -> Void
    var compose: (JournalFolder?) -> Void
    var showCalendar: () -> Void
    var showPenguin: () -> Void

    @State private var query = ""
    @State private var folderID: UUID?
    @State private var newFolder = false
    @State private var editingFolder: JournalFolder?
    @State private var folderName = ""
    @State private var folderColorToken = "sage"
    @State private var folderStickerKey = "stk_nav_journal"
    @State private var cloudNote = false
    @State private var pendingDelete: JournalEntry?
    @State private var pendingFolderDelete: JournalFolder?

    // A1: Quick Check-in
    @State private var showQuickCheckIn = false

    // A3: Collapsible search/filter drawer & tag editing
    @State private var isSearchFilterExpanded = false
    @FocusState private var isSearchFieldFocused: Bool
    @State private var filterPhotoOnly = false
    @State private var filterStickerOnly = false
    @State private var filterMoodID: String?
    @State private var filterTag: String?
    @State private var tagEditEntry: JournalEntry?
    @State private var newTagText = ""

    // A4: Pages vs Timeline & Restored Orphaned Entry Points
    @State private var isTimelineMode = false
    @State private var showReadingMode = false
    @State private var showNotebookExport = false
    @State private var shareCardEntry: JournalEntry?
    @State private var exportPageEntry: JournalEntry?

    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    private var currentNotebookTitle: String {
        selectedFolder?.name ?? app.text("home.myJournal")
    }

    private var quietMode: Bool { app.penguin.state.quietMode }
    private var ambientMotionAllowed: Bool {
        PeelMotion.allowsAmbientMotion(reduceMotion: reduceMotion, quietMode: quietMode)
    }
    private var snappyMotion: Animation? {
        PeelMotion.animation(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode)
    }

    private var today: String { DateKeys.day(Date(), timeZone: .current) }
    private var selectedFolder: JournalFolder? { folders.first { $0.id == folderID } }
    private var journal: [JournalEntry] { entries.filter { !$0.isDeletedSoft && $0.hasContent } }
    private var recorded: [JournalEntry] { journal.filter { !$0.isDraft } }
    private var todayEntry: JournalEntry? {
        journal.filter { $0.entryDateKey == today }.max { $0.updatedAt < $1.updatedAt }
    }

    private var latestMoodStickerID: String? {
        recorded.first?.moodStickerId
    }

    private var streakDays: Int {
        JournalStore.streak(entries: recorded)
    }

    private var greetingKey: String {
        switch DayPhase.from(date: Date()) {
        case .dawn, .morning: return "home.greeting.morning"
        case .afternoon: return "home.greeting.afternoon"
        case .evening, .night: return "home.greeting.evening"
        }
    }

    private var onThisDayMemory: OnThisDayMemory? {
        OnThisDayFinder.find(in: recorded, today: today, app: app)
    }

    private var allTags: [String] {
        Array(Set(journal.flatMap(\.tags))).sorted()
    }

    private var hasActiveFilters: Bool {
        filterPhotoOnly || filterStickerOnly || filterMoodID != nil || filterTag != nil
    }

    private var hasActiveSearchOrFilters: Bool {
        hasActiveFilters || !query.isEmpty
    }

    private var activeSearchOrFilterCount: Int {
        var count = 0
        if !query.isEmpty { count += 1 }
        if filterPhotoOnly { count += 1 }
        if filterStickerOnly { count += 1 }
        if filterMoodID != nil { count += 1 }
        if filterTag != nil { count += 1 }
        return count
    }

    private var visible: [JournalEntry] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return journal.filter { entry in
            guard folderID == nil || entry.folder?.id == folderID else { return false }
            if filterPhotoOnly && (entry.attachments ?? []).isEmpty { return false }
            if filterStickerOnly {
                let hasCanvasSticker = CanvasSummaryCache.summary(for: entry).hasUnlockedSticker
                if !hasCanvasSticker { return false }
            }
            if let mood = filterMoodID, entry.moodStickerId != mood { return false }
            if let tag = filterTag, !entry.tags.contains(tag) { return false }
            if keyword.isEmpty { return true }
            if keyword.hasPrefix("#") {
                let tagQuery = String(keyword.dropFirst())
                return tagQuery.isEmpty ? !entry.tags.isEmpty : entry.tags.contains { $0.localizedCaseInsensitiveContains(tagQuery) }
            }
            let tagMatch = entry.tags.contains { $0.localizedCaseInsensitiveContains(keyword) }
            return (entry.title + " " + entry.plainTextPreview).localizedCaseInsensitiveContains(keyword) || tagMatch
        }
    }

    var body: some View {
        let _ = app.commerce.snapshot
        ZStack(alignment: .top) {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.055, seed: 71))
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    cottagePeekBanner
                    todayCard
                    if let memory = onThisDayMemory {
                        OnThisDayCard(memory: memory, onOpen: open)
                    }
                    collection
                }
                .padding(.horizontal, 20)
                .padding(.top, isPad ? 26 : 2)
                .padding(.bottom, 44)
            }
            .safeAreaPadding(.bottom, 12)
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .bottom) {
                LinearGradient(
                    colors: [
                        Palette.canvas.opacity(0.0),
                        Palette.canvas.opacity(0.86)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 18)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }

            topSafeAreaPaperScrim
        }
        .task(id: entries.count) {
            JournalStore.purgeExpiredSoftDeletedEntries(in: context)
            _ = await JournalStore.evaluateAndApplyFreezes(entries: entries, commerce: app.commerce)
        }
        .onChange(of: recorded.count) { _, _ in
            Task {
                _ = await JournalStore.evaluateAndApplyFreezes(entries: entries, commerce: app.commerce)
            }
        }
        .sheet(isPresented: $showQuickCheckIn) {
            QuickCheckInSheet(existingEntry: todayEntry)
        }
        .sheet(isPresented: $showReadingMode) {
            ReadingModeView(entries: visible, notebookTitle: currentNotebookTitle)
        }
        .sheet(isPresented: $showNotebookExport) {
            ExportSheet(notebookEntries: visible, notebookTitle: currentNotebookTitle)
        }
        .sheet(item: $shareCardEntry) { entry in
            ShareCardSheet(initialKind: .journalPage, entry: entry)
        }
        .sheet(item: $exportPageEntry) { entry in
            ExportSheet(entry: entry, notebookEntries: visible, notebookTitle: currentNotebookTitle)
        }
        .onAppear { consumeHomeDeepLinkSheet() }
        .onChange(of: app.deepLinkSheet) { _, _ in consumeHomeDeepLinkSheet() }
        .sheet(isPresented: $newFolder) { folderSheet }
        .sheet(item: $editingFolder) { _ in folderSheet }
        .sheet(item: $tagEditEntry) { entry in tagEditorSheet(entry) }
        .sheet(isPresented: $cloudNote) { cloudSheet }
        .confirmationDialog(app.text("editor.delete"), isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible) {
            Button(app.text("editor.delete"), role: .destructive) {
                if let entry = pendingDelete {
                    entry.isDeletedSoft = true
                    entry.updatedAt = Date()
                    saveChange()
                }
                pendingDelete = nil
            }
            Button(app.text("common.cancel"), role: .cancel) { pendingDelete = nil }
        } message: {
            Text(app.text("editor.deleteBody"))
        }
        .confirmationDialog(app.text("folder.delete"), isPresented: Binding(
            get: { pendingFolderDelete != nil },
            set: { if !$0 { pendingFolderDelete = nil } }
        ), titleVisibility: .visible) {
            Button(app.text("folder.delete"), role: .destructive) {
                if let folder = pendingFolderDelete {
                    let id = folder.id
                    context.delete(folder)
                    if saveChange(), folderID == id { folderID = nil }
                }
                pendingFolderDelete = nil
            }
            Button(app.text("common.cancel"), role: .cancel) { pendingFolderDelete = nil }
        } message: {
            Text(app.text("folder.deleteBody"))
        }
    }

    private var topSafeAreaPaperScrim: some View {
        GeometryReader { geo in
            let scrimHeight = max(isPad ? 28 : 0, geo.safeAreaInsets.top) + 18
            LinearGradient(
                colors: [
                    Palette.canvas,
                    Palette.canvas.opacity(0.92),
                    Palette.canvas.opacity(0.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: scrimHeight)
            .frame(maxWidth: .infinity, alignment: .top)
            .ignoresSafeArea(edges: .top)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func consumeHomeDeepLinkSheet() {
        guard app.deepLinkSheet == "checkin" else { return }
        app.deepLinkSheet = nil
        showQuickCheckIn = true
    }

    // MARK: - Editorial Handwritten Header (Matches concept_02_home.jpg)

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(app.text(greetingKey))
                .font(PeelTypography.displayTitle)
                .foregroundStyle(Palette.ink)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .minimumScaleFactor(0.68)
                .layoutPriority(1)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 4)

            FishChip(amount: app.commerce.balance) { app.showLedger = true }
                .fixedSize(horizontal: true, vertical: false)

            streakPill
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var streakPill: some View {
        Button {
            PeelHaptics.selection(quietMode: quietMode)
            showCalendar()
        } label: {
            HStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Palette.cottageGlow.opacity(0.9), Color.clear],
                                center: .center,
                                startRadius: 2,
                                endRadius: 14
                            )
                        )
                        .frame(width: 24, height: 24)
                    StickerImageView(asset: .badgeStreak, size: CGSize(width: 20, height: 20))
                }
                Text(app.format("home.streak", streakDays))
                    .font(PeelTypography.fishDigits(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.ink)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 36)
            .background(
                LinearGradient(
                    colors: [Palette.cottageGlow.opacity(0.88), Palette.butterSoft],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: Capsule()
            )
            .overlay(Capsule().strokeBorder(Palette.fish.opacity(0.55), lineWidth: 1))
            .shadow(color: Palette.cottageGlow.opacity(0.45), radius: 5, y: 2)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(app.format("home.streakDays", streakDays))
    }

    // MARK: - Panoramic Living Cottage Peek Banner (Matches concept_02_home.jpg)

    private var cottagePeekBanner: some View {
        let isHungry = app.penguin.currentHunger < PenguinCare.hungryThreshold
        let nudgeText = app.format(isHungry ? "home.peek.hungry" : "home.peek.warmSpot", app.penguin.displayName)
        let atmosphere = WorldAtmosphere.current(date: Date(), latestMoodStickerID: latestMoodStickerID)

        return Button {
            PeelHaptics.selection(quietMode: quietMode)
            showPenguin()
        } label: {
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height

                ZStack(alignment: .leading) {
                    // 1. Live snowy sky across left & center
                    CottageWindowSkyView(
                        atmosphere: atmosphere,
                        animated: ambientMotionAllowed
                    )
                    .frame(width: w, height: h)

                    // 2. Soft cream atmospheric paper mist in the middle for effortless text legibility
                    LinearGradient(
                        colors: [
                            Palette.paperCream.opacity(0.08),
                            Palette.paperCream.opacity(0.76),
                            Palette.paperCream.opacity(0.88),
                            Palette.paperCream.opacity(0.28)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: w, height: h)

                    // 3. Cozy cottage nook on the right (wood wall + warm glowing lamp + lit window)
                    HStack(spacing: 0) {
                        Spacer()
                        ZStack(alignment: .bottomLeading) {
                            if let wallImg = UIImage(named: "scene_wall_wood") {
                                Image(uiImage: wallImg)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: w * 0.34, height: h)
                                    .brightness(colorScheme == .dark ? -0.26 : 0)
                                    .colorMultiply(colorScheme == .dark ? Color(red: 0.72, green: 0.62, blue: 0.52) : .white)
                                    .clipped()
                                    .mask(
                                        LinearGradient(
                                            colors: [Color.clear, Color.black, Color.black],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                            }

                            // Miniature warm lit arched window
                            ZStack {
                                CottageArchWindowPaneShape()
                                    .fill(
                                        RadialGradient(
                                            colors: [Palette.cottageGlow, Palette.butterSoft, Palette.woodWarm],
                                            center: .center,
                                            startRadius: 4,
                                            endRadius: 30
                                        )
                                    )
                                if let winImg = UIImage(named: "scene_window_arch") {
                                    Image(uiImage: winImg)
                                        .resizable()
                                        .scaledToFit()
                                }
                            }
                            .frame(width: 40, height: 50)
                            .offset(x: w * 0.14, y: -9)

                            // Miniature glowing mushroom lamp
                            ZStack {
                                Circle()
                                    .fill(
                                        RadialGradient(
                                            colors: [Palette.cottageGlow.opacity(0.95), Color.clear],
                                            center: .center,
                                            startRadius: 2,
                                            endRadius: 22
                                        )
                                    )
                                    .frame(width: 42, height: 42)
                                if let lampImg = UIImage(named: "scene_lamp_mushroom") {
                                    Image(uiImage: lampImg)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 24, height: 38)
                                }
                            }
                            .offset(x: 12, y: 2)
                        }
                        .frame(width: w * 0.34, height: h)
                    }

                    // 4. Live skeletal waving Pip peeking from the bottom-left corner
                    PenguinRigView(
                        state: .waving,
                        outfitSlots: app.penguin.state.outfit,
                        stage: app.penguin.levelProgress.stage,
                        size: 74,
                        isInteractive: false,
                        animated: true,
                        showGroundShadow: false
                    )
                    .offset(x: 6, y: 12)

                    // 5. Warm handwritten invitation nudge in the clean center
                    Text(nudgeText)
                        .font(PeelTypography.body(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.72)
                        .frame(maxWidth: w * 0.47)
                        .position(x: w * 0.455, y: h * 0.5)
                }
            }
            .frame(height: dynamicTypeSize.isAccessibilitySize ? 84 : 68)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 1)
            )
            .shadow(color: Palette.shadow.opacity(0.11), radius: 6, y: 2.5)
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nudgeText)
    }

    // MARK: - Tactile Deckled Today Card + Sage-Grid Washi Tape + 7-Day Mood Stamps

    private var todayCard: some View {
        let titleText: String = {
            if let entry = todayEntry {
                let candidate = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty { return candidate }
                let preview = entry.plainTextPreview.trimmingCharacters(in: .whitespacesAndNewlines)
                if !preview.isEmpty { return preview }
            }
            return app.text(todayEntry == nil ? "home.promptTitle" : "home.todayWritten")
        }()

        let ctaKey: String = {
            guard let entry = todayEntry else { return "home.writeToday" }
            return entry.isDraft ? "home.resumeToday" : "home.openToday"
        }()

        return DeckledPaperCard(
            fill: Palette.butterSoft.opacity(0.52),
            padding: EdgeInsets(top: 12, leading: 16, bottom: 10, trailing: 16),
            grainOpacity: 0.06,
            seed: 11
        ) {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day().locale(Locale(identifier: app.languageCode))))
                        .font(PeelTypography.body(size: 13, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)

                    Text(titleText)
                        .font(PeelTypography.handwritten(size: 23, relativeTo: .title3, uiStyle: .title3, fallbackWeight: .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(todayEntry == nil ? 2 : 1)
                        .minimumScaleFactor(0.85)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.trailing, 30)
                }

                // Stitched lavender CTA + Tactile 10s Mood sticker pill (stacks cleanly at accessibility sizes so neither truncates)
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 8) {
                        StitchedPillButton(app.text(ctaKey), role: .primary, fullWidth: true, compact: true) {
                            if let entry = todayEntry {
                                open(entry.id)
                            } else {
                                compose(nil)
                            }
                        }

                        quickMoodButton(fullWidth: true)
                    }
                } else {
                    HStack(spacing: 8) {
                        StitchedPillButton(app.text(ctaKey), role: .primary, fullWidth: true, compact: true) {
                            if let entry = todayEntry {
                                open(entry.id)
                            } else {
                                compose(nil)
                            }
                        }

                        quickMoodButton(fullWidth: false)
                    }
                }

                // 7-day colorful penguin mood sticker stamp row
                recentDaysMoodStrip
            }
        }
        .overlay(alignment: .topTrailing) {
            WashiTapeStrip(style: .sageGrid, width: 82, height: 20, rotationDegrees: 34)
                .offset(x: 12, y: 1)
                .allowsHitTesting(false)
        }
    }

    private func quickMoodButton(fullWidth: Bool) -> some View {
        Button {
            PeelHaptics.soft(quietMode: quietMode)
            showQuickCheckIn = true
        } label: {
            HStack(spacing: 6) {
                StickerArtwork(
                    name: todayEntry?.moodStickerId ?? "stk_mood_happy",
                    label: "",
                    tint: Palette.lavenderSoft
                )
                .frame(width: 28, height: 28)
                .rotationEffect(.degrees(-3))

                Text(app.text("home.quickMood"))
                    .font(PeelTypography.body(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 11)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 44)
            .background(Palette.paperCream.opacity(0.95), in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 1))
            .shadow(color: Palette.shadow.opacity(0.09), radius: 4, y: 2)
        }
        .buttonStyle(StickerPressStyle())
    }

    private var recentDaysMoodStrip: some View {
        let calendar = Calendar.current
        let locale = Locale(identifier: app.languageCode)
        let byDay: [String: JournalEntry] = Dictionary(
            recorded.map { ($0.entryDateKey, $0) },
            uniquingKeysWith: { a, b in a.updatedAt >= b.updatedAt ? a : b }
        )
        let dates = (0...6).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: Date()) }
        let tilts: [Double] = [-3.0, 2.5, -2.2, 3.0, -2.5, 2.0, 0.0]

        return HStack(spacing: 2) {
            ForEach(Array(dates.enumerated()), id: \.element) { index, date in
                let key = DateKeys.day(date, timeZone: .current)
                let entry = byDay[key]
                let isToday = key == today
                let tilt = tilts[index % tilts.count]

                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    if let entry {
                        open(entry.id)
                    } else if isToday {
                        compose(nil)
                    } else {
                        showCalendar()
                    }
                } label: {
                    VStack(spacing: 3) {
                        Text(date.formatted(.dateTime.weekday(.narrow).locale(locale)))
                            .font(PeelTypography.body(size: 12, weight: isToday ? .bold : .semibold))
                            .foregroundStyle(isToday ? Palette.ink : Palette.inkSecondary)
                            .frame(width: 22, height: 18)
                            .background {
                                if isToday {
                                    Ellipse()
                                        .fill(Palette.coral.opacity(0.32))
                                        .rotationEffect(.degrees(-8))
                                }
                            }

                        ZStack {
                            if let entry {
                                StickerArtwork(
                                    name: entry.moodStickerId,
                                    label: "",
                                    tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
                                )
                                .frame(width: 34, height: 34)
                                .rotationEffect(.degrees(tilt))
                                .shadow(color: Palette.shadow.opacity(0.10), radius: 2, y: 1)
                            } else {
                                Circle()
                                    .fill(Palette.paperCream.opacity(0.65))
                                    .frame(width: 30, height: 30)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(
                                                Palette.stitchLine.opacity(0.65),
                                                style: StrokeStyle(lineWidth: 1.1, dash: [3.5, 3])
                                            )
                                    )
                                Text(date.formatted(.dateTime.day().locale(locale)))
                                    .font(PeelTypography.fishDigits(size: 11.5, weight: .medium))
                                    .foregroundStyle(Palette.inkTertiary)
                            }

                            if isToday {
                                HandDrawnCoralCircleShape()
                                    .stroke(Palette.coral, style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))
                                    .frame(width: 40, height: 40)
                            }
                        }
                        .frame(width: 40, height: 40)
                    }
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StickerPressStyle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(date.formatted(.dateTime.month().day().locale(locale)))
                .accessibilityValue(app.text(entry != nil ? "home.dayRecorded" : "home.dayEmpty"))
            }
        }
    }

    // MARK: - Journal List / Timeline Section + Collapsible Search & Filter Drawer

    private var viewModeSegmentBar: some View {
        WashiSegmentBar(
            selection: $isTimelineMode,
            items: [
                WashiSegmentItem(value: false, title: app.text("home.pagesTab")),
                WashiSegmentItem(value: true, title: app.text("journal.view.timeline"))
            ],
            style: .paperPill,
            quietMode: quietMode
        )
        .fixedSize(horizontal: true, vertical: false)
    }

    private var collection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 8) {
                    Text(app.text("home.myJournal"))
                        .font(PeelTypography.handwritten(size: 25, relativeTo: .title2, uiStyle: .title2, fallbackWeight: .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityAddTraits(.isHeader)

                    Spacer(minLength: 8)

                    viewModeSegmentBar
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(app.text("home.myJournal"))
                        .font(PeelTypography.handwritten(size: 25, relativeTo: .title2, uiStyle: .title2, fallbackWeight: .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .accessibilityAddTraits(.isHeader)

                    HStack(spacing: 8) {
                        viewModeSegmentBar
                        Spacer(minLength: 0)
                    }
                }
            }

            if showNotebookActionToolbar {
                notebookActionToolbar
            }

            if isSearchFilterExpanded {
                searchFilterDrawer
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            } else if hasActiveSearchOrFilters {
                activeFilterSummaryRow
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if !journal.isEmpty || !folders.isEmpty {
                folderRow
                if let folder = selectedFolder {
                    folderStatsBanner(folder)
                }
            }

            if visible.isEmpty {
                if hasActiveSearchOrFilters {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(app.text("home.noResults"))
                            .font(PeelTypography.body)
                            .foregroundStyle(Palette.inkSecondary)
                        StitchedPillButton(app.text("journal.filter.clear"), role: .cream, compact: true) {
                            withAnimation(snappyMotion) {
                                clearSearchAndFilters()
                            }
                        }
                    }
                    .padding(.vertical, 8)
                } else {
                    EmptyStage(
                        asset: .emptyJournal,
                        title: app.text(folderID == nil ? "home.empty.title" : "home.folderEmpty"),
                        bodyText: folderID == nil ? app.text("home.empty.body") : "",
                        actionTitle: selectedFolder != nil ? app.text("home.newEntry") : nil,
                        action: selectedFolder.map { folder in { compose(folder) } }
                    )
                }
            } else if isTimelineMode {
                JournalTimelineList(
                    entries: visible,
                    onOpen: open,
                    onShareCard: { entry in shareCardEntry = entry },
                    onExportPage: { entry in exportPageEntry = entry },
                    onEditTags: { entry in
                        newTagText = ""
                        tagEditEntry = entry
                    },
                    onDelete: { entry in pendingDelete = entry }
                )
            } else if horizontalSizeClass == .regular {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 18, alignment: .top),
                        GridItem(.flexible(), spacing: 18, alignment: .top)
                    ],
                    spacing: 18
                ) {
                    ForEach(visible) { entry in
                        polaroidEntryCard(entry)
                    }
                }
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(visible) { entry in
                        polaroidEntryCard(entry)
                    }
                }
            }
        }
        .foregroundStyle(Palette.ink)
    }

    private var showNotebookActionToolbar: Bool {
        !recorded.isEmpty || !journal.isEmpty || isSearchFilterExpanded || hasActiveSearchOrFilters
    }

    private var notebookActionToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if !journal.isEmpty || isSearchFilterExpanded || hasActiveSearchOrFilters {
                    searchFilterToggleButton
                }

                if !recorded.isEmpty {
                    readingModeActionButton
                    exportNotebookActionButton
                }
            }
            .padding(.trailing, 16)
        }
    }

    private var readingModeActionButton: some View {
        Button {
            PeelHaptics.selection(quietMode: quietMode)
            showReadingMode = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "book.pages")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text(app.text("home.action.readingMode"))
                    .font(PeelTypography.body(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(Palette.paperCream, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 1))
            .shadow(color: Palette.shadow.opacity(0.08), radius: 3, y: 1.5)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(app.text("social.reading.title"))
    }

    private var exportNotebookActionButton: some View {
        Button {
            PeelHaptics.selection(quietMode: quietMode)
            showNotebookExport = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text(app.text("home.action.export"))
                    .font(PeelTypography.body(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(Palette.paperCream, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 1))
            .shadow(color: Palette.shadow.opacity(0.08), radius: 3, y: 1.5)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(app.text("social.export.title"))
    }

    private var searchFilterToggleButton: some View {
        let isActive = hasActiveSearchOrFilters
        let pillFill: Color = {
            if isSearchFilterExpanded { return Palette.lavenderSoft }
            if isActive { return Palette.butterSoft }
            return Palette.paperCream
        }()
        let borderColor: Color = {
            if isSearchFilterExpanded { return Palette.lavender.opacity(0.75) }
            if isActive { return Palette.coral.opacity(0.65) }
            return Palette.stitchLine.opacity(0.65)
        }()

        return Button {
            PeelHaptics.selection(quietMode: quietMode)
            if isSearchFilterExpanded {
                isSearchFieldFocused = false
            }
            withAnimation(snappyMotion) {
                isSearchFilterExpanded.toggle()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)

                if isActive {
                    Text("\(activeSearchOrFilterCount)")
                        .font(PeelTypography.fishDigits(size: 11, weight: .bold))
                        .foregroundStyle(Palette.stickerWhite)
                        .padding(.horizontal, 5.5)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Palette.coral, in: Capsule())
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isSearchFilterExpanded ? Palette.lavender : Palette.inkSecondary)
                }
            }
            .padding(.horizontal, 11)
            .frame(minHeight: 36)
            .background(pillFill, in: Capsule())
            .overlay(Capsule().strokeBorder(borderColor, lineWidth: 1))
            .shadow(color: Palette.shadow.opacity(0.09), radius: 3, y: 1.5)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle(selected: isSearchFilterExpanded))
        .accessibilityLabel(app.text("journal.filter.toggle"))
        .accessibilityValue(isActive ? "\(activeSearchOrFilterCount)" : "")
        .accessibilityAddTraits(isSearchFilterExpanded ? .isSelected : [])
    }

    private var searchFilterDrawer: some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 10, leading: 12, bottom: 8, trailing: 12),
            grainOpacity: 0.05,
            seed: 29
        ) {
            VStack(alignment: .leading, spacing: 8) {
                searchSlip
                filterBar
            }
        }
    }

    private var searchSlip: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.inkSecondary)
                .accessibilityHidden(true)

            TextField(app.text("home.searchPages"), text: $query)
                .focused($isSearchFieldFocused)
                .font(PeelTypography.body(size: 15, weight: .regular))
                .foregroundStyle(Palette.ink)
                .submitLabel(.search)

            if !query.isEmpty {
                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    withAnimation(snappyMotion) {
                        query = ""
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.text("common.clear"))
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, query.isEmpty ? 14 : 2)
        .frame(minHeight: 44)
        .background(Palette.canvas.opacity(0.88), in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 0.9))
    }

    private var filterBar: some View {
        FlowLayout(spacing: 8) {
            tactileFilterPill(
                title: app.text("journal.filter.photo"),
                active: filterPhotoOnly,
                activeFill: Palette.sageSoft
            ) {
                withAnimation(snappyMotion) {
                    filterPhotoOnly.toggle()
                }
            }

            tactileFilterPill(
                title: app.text("journal.filter.sticker"),
                active: filterStickerOnly,
                activeFill: Palette.butterSoft
            ) {
                withAnimation(snappyMotion) {
                    filterStickerOnly.toggle()
                }
            }

            Menu {
                Button(app.text("journal.filter.all")) {
                    withAnimation(snappyMotion) { filterMoodID = nil }
                }
                ForEach(MoodCatalog.all) { mood in
                    Button(app.text(mood.labelKey)) {
                        withAnimation(snappyMotion) { filterMoodID = mood.id }
                    }
                }
            } label: {
                filterPillLabel(
                    title: filterMoodID.map { app.text(MoodCatalog.labelKey(for: $0)) } ?? app.text("journal.filter.mood"),
                    active: filterMoodID != nil,
                    activeFill: Palette.glacierSoft
                )
            }
            .buttonStyle(.plain)

            if !allTags.isEmpty || filterTag != nil {
                Menu {
                    Button(app.text("journal.filter.all")) {
                        withAnimation(snappyMotion) { filterTag = nil }
                    }
                    ForEach(allTags, id: \.self) { tag in
                        Button("#\(tag)") {
                            withAnimation(snappyMotion) { filterTag = tag }
                        }
                    }
                } label: {
                    filterPillLabel(
                        title: filterTag.map { "#\($0)" } ?? app.text("journal.filter.tag"),
                        active: filterTag != nil,
                        activeFill: Palette.lavenderSoft
                    )
                }
                .buttonStyle(.plain)
            }

            // Cloud sync status sticker pill (natural wrapping so full device label never clips)
            Button {
                PeelHaptics.selection(quietMode: quietMode)
                cloudNote = true
            } label: {
                HStack(spacing: 4) {
                    StickerImageView(
                        asset: app.cloudSyncOn ? .badgeCloudSynced : .badgeCloudLocked,
                        size: CGSize(width: 18, height: 18)
                    )
                    Text(app.text(app.cloudSyncOn ? "cloud.synced" : "cloud.local"))
                        .font(PeelTypography.body(size: 12, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 10)
                .frame(minHeight: 34)
                .background(Palette.canvas.opacity(0.75), in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.5), lineWidth: 0.9))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(StickerPressStyle())
            .accessibilityLabel(app.text(app.cloudSyncOn ? "cloud.synced" : "cloud.local"))

            if hasActiveSearchOrFilters {
                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    withAnimation(snappyMotion) {
                        clearSearchAndFilters()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                        Text(app.text("journal.filter.clear"))
                            .font(PeelTypography.body(size: 12, weight: .semibold))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(Palette.coral)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 34)
                    .background(Palette.coral.opacity(0.12), in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.coral.opacity(0.45), lineWidth: 0.9))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StickerPressStyle())
            }
        }
    }

    private var activeFilterSummaryRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if !query.isEmpty {
                    let displayQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
                    dismissibleSummaryChip(
                        icon: "magnifyingglass",
                        title: displayQuery.isEmpty ? query : displayQuery,
                        fill: Palette.butterSoft
                    ) {
                        query = ""
                    }
                }

                if filterPhotoOnly {
                    dismissibleSummaryChip(
                        icon: nil,
                        title: app.text("journal.filter.photo"),
                        fill: Palette.sageSoft
                    ) {
                        filterPhotoOnly = false
                    }
                }

                if filterStickerOnly {
                    dismissibleSummaryChip(
                        icon: nil,
                        title: app.text("journal.filter.sticker"),
                        fill: Palette.butterSoft
                    ) {
                        filterStickerOnly = false
                    }
                }

                if let moodID = filterMoodID {
                    dismissibleSummaryChip(
                        icon: nil,
                        stickerKey: moodID,
                        title: app.text(MoodCatalog.labelKey(for: moodID)),
                        fill: Palette.glacierSoft
                    ) {
                        filterMoodID = nil
                    }
                }

                if let tag = filterTag {
                    dismissibleSummaryChip(
                        icon: nil,
                        title: "#\(tag)",
                        fill: Palette.lavenderSoft
                    ) {
                        filterTag = nil
                    }
                }

                if activeSearchOrFilterCount > 1 {
                    Button {
                        PeelHaptics.selection(quietMode: quietMode)
                        withAnimation(snappyMotion) {
                            clearSearchAndFilters()
                        }
                    } label: {
                        Text(app.text("journal.filter.clear"))
                            .font(PeelTypography.body(size: 12, weight: .semibold))
                            .foregroundStyle(Palette.coral)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 32)
                            .background(Palette.paperCream, in: Capsule())
                            .overlay(Capsule().strokeBorder(Palette.coral.opacity(0.45), lineWidth: 0.9))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(StickerPressStyle())
                }
            }
        }
    }

    private func dismissibleSummaryChip(
        icon: String?,
        stickerKey: String? = nil,
        title: String,
        fill: Color,
        onRemove: @escaping () -> Void
    ) -> some View {
        Button {
            PeelHaptics.selection(quietMode: quietMode)
            withAnimation(snappyMotion) {
                onRemove()
            }
        } label: {
            HStack(spacing: 5) {
                if let stickerKey {
                    StickerArtwork(name: stickerKey, label: "", tint: fill)
                        .frame(width: 18, height: 18)
                } else if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                }
                Text(title)
                    .font(PeelTypography.body(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.inkSecondary)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background(fill, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.woodDark.opacity(0.32), lineWidth: 0.9))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
    }

    private func tactileFilterPill(
        title: String,
        active: Bool,
        activeFill: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            PeelHaptics.selection(quietMode: quietMode)
            action()
        } label: {
            filterPillLabel(title: title, active: active, activeFill: activeFill)
        }
        .buttonStyle(StickerPressStyle())
    }

    private func filterPillLabel(title: String, active: Bool, activeFill: Color) -> some View {
        Text(title)
            .font(PeelTypography.body(size: 12.5, weight: .semibold))
            .foregroundStyle(active ? Palette.ink : Palette.inkSecondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(active ? activeFill : Palette.canvas.opacity(0.75), in: Capsule())
            .overlay(Capsule().strokeBorder(active ? Palette.woodDark.opacity(0.35) : Palette.stitchLine.opacity(0.55), lineWidth: 0.9))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }

    private func clearFilters() {
        filterPhotoOnly = false
        filterStickerOnly = false
        filterMoodID = nil
        filterTag = nil
    }

    private func clearSearchAndFilters() {
        query = ""
        clearFilters()
    }

    // MARK: - Folders Row & Trailing "+ New Notebook" Chip

    private var folderRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(app.text("home.all"), folder: nil)

                ForEach(folders) { folder in
                    chip(folder.name, folder: folder)
                        .contextMenu {
                            Button(app.text("journal.folder.edit")) {
                                editingFolder = folder
                                folderName = folder.name
                                folderColorToken = folder.colorToken
                                folderStickerKey = folder.stickerAssetKey
                            }
                            Button(app.text("folder.delete"), role: .destructive) {
                                pendingFolderDelete = folder
                            }
                        }
                }

                newNotebookChip
            }
            .padding(.leading, 2)
            .padding(.trailing, 28)
        }
        .mask(
            HStack(spacing: 0) {
                Color.black
                LinearGradient(
                    colors: [Color.black, Color.clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 22)
            }
        )
    }

    private func chip(_ title: String, folder: JournalFolder?) -> some View {
        let selected = folderID == folder?.id
        let bgColor: Color = {
            if !selected { return Palette.paperCream }
            if let folder { return Color(NotebookCoverPalette.colorAsset(for: folder.colorToken)) }
            return Palette.lavenderSoft
        }()
        return Button {
            PeelHaptics.selection(quietMode: quietMode)
            withAnimation(snappyMotion) {
                folderID = folder?.id
            }
        } label: {
            HStack(spacing: 6) {
                if let folder {
                    StickerArtwork(
                        name: folder.stickerAssetKey == "stk_folder_default" ? "stk_nav_journal" : folder.stickerAssetKey,
                        label: "",
                        tint: Color(NotebookCoverPalette.colorAsset(for: folder.colorToken))
                    )
                    .frame(width: 20, height: 20)
                }
                Text(title)
                    .font(PeelTypography.body(size: 13, weight: .semibold))
                    .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(bgColor, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? Palette.woodDark.opacity(0.45) : Palette.stitchLine.opacity(0.55), lineWidth: 0.9))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var newNotebookChip: some View {
        Button {
            PeelHaptics.selection(quietMode: quietMode)
            folderName = ""
            folderColorToken = "sage"
            folderStickerKey = "stk_nav_journal"
            editingFolder = nil
            newFolder = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "plus")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Palette.inkSecondary)
                StickerImageView(asset: .navJournal, size: CGSize(width: 16, height: 16))
                Text(app.text("home.newFolder"))
                    .font(PeelTypography.body(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(Palette.paperCream.opacity(0.88), in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(
                        Palette.stitchLine.opacity(0.75),
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                    )
            )
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
    }

    private func folderStatsBanner(_ folder: JournalFolder) -> some View {
        let folderEntries = recorded.filter { $0.folder?.id == folder.id }
        let photoCount = folderEntries.reduce(0) { $0 + ($1.attachments?.count ?? 0) }
        return HStack(spacing: 12) {
            StickerArtwork(
                name: folder.stickerAssetKey == "stk_folder_default" ? "stk_nav_journal" : folder.stickerAssetKey,
                label: "",
                tint: Color(NotebookCoverPalette.colorAsset(for: folder.colorToken))
            )
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name)
                    .font(PeelTypography.cardTitle)
                    .foregroundStyle(Palette.ink)
                Text(String(format: app.text("journal.folder.stats"), locale: Locale(identifier: app.languageCode), folderEntries.count, photoCount))
                    .font(PeelTypography.fishDigits(size: 12, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
            }
            Spacer()
            Button {
                PeelHaptics.selection(quietMode: quietMode)
                editingFolder = folder
                folderName = folder.name
                folderColorToken = folder.colorToken
                folderStickerKey = folder.stickerAssetKey
            } label: {
                Image(systemName: "paintbrush")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(app.text("journal.folder.edit"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(
            Color(NotebookCoverPalette.colorAsset(for: folder.colorToken)).opacity(0.55),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Palette.stitchLine.opacity(0.5), lineWidth: 0.9)
        )
    }

    // MARK: - Deckled Polaroid / Stationery Entry Card (Matches concept_02_home.jpg)

    private func polaroidEntryCard(_ entry: JournalEntry) -> some View {
        let photoImage: UIImage? = {
            guard let data = entry.attachments?.first?.thumbnailData else { return nil }
            return UIImage(data: data)
        }()
        let stickerTilt = entryTiltDegrees(for: entry.entryDateKey)
        let deckledSeed = abs(entry.entryDateKey.unicodeScalars.reduce(5) { ($0 &* 31) &+ Int($1.value) }) % 97 + 3
        let cardShape = DeckledPaperShape(amplitude: 1.5, segmentLength: 14, seed: deckledSeed)

        return Button {
            PeelHaptics.soft(intensity: 0.55, quietMode: quietMode)
            open(entry.id)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 14) {
                    if let photoImage {
                        polaroidThumbnail(photoImage)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(formattedEntryDate(entry.entryDateKey) + (entry.isDraft ? " · " + app.text("home.draft") : ""))
                            .font(PeelTypography.body(size: 12, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)

                        Text(entry.title.isEmpty ? app.text("editor.untitled") : entry.title)
                            .font(PeelTypography.handwritten(size: 20.5, relativeTo: .title3, uiStyle: .title3, fallbackWeight: .bold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(2)

                        if !entry.plainTextPreview.isEmpty {
                            Text(entry.plainTextPreview)
                                .font(PeelTypography.body(size: 13.5, weight: .regular))
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(2)
                        }
                    }

                    Spacer(minLength: 4)

                    // Tilted colorful penguin mood sticker stamp on the right
                    StickerArtwork(
                        name: entry.moodStickerId,
                        label: "",
                        tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
                    )
                    .frame(width: 56, height: 56)
                    .rotationEffect(.degrees(stickerTilt))
                    .shadow(color: Palette.shadow.opacity(0.12), radius: 3, y: 1.5)
                    .accessibilityHidden(true)
                }

                // Full-width bottom row for activity & tag chips so short CJK chips never wrap vertically
                if !entry.activities.isEmpty || !entry.tags.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(entry.activities.prefix(3), id: \.self) { act in
                            Text(app.text("journal.act.\(act)"))
                                .font(PeelTypography.body(size: 11, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Palette.sageSoft.opacity(0.85), in: Capsule())
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        ForEach(entry.tags.prefix(4), id: \.self) { tag in
                            Text("#\(tag)")
                                .font(PeelTypography.body(size: 11, weight: .semibold))
                                .lineLimit(1)
                                .foregroundStyle(Palette.lavender)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background {
                ZStack {
                    cardShape.fill(Palette.paperCream)
                    PaperGrainOverlay(opacity: 0.045, seed: UInt64(deckledSeed &+ 13))
                        .clipShape(cardShape)
                    cardShape.stroke(Palette.stitchLine.opacity(0.5), lineWidth: 0.9)
                }
                .shadow(color: Palette.shadow.opacity(0.10), radius: 7, y: 3)
            }
        }
        .buttonStyle(StickerPressStyle())
        .contextMenu {
            Button {
                shareCardEntry = entry
            } label: {
                Label(app.text("home.action.shareCard"), systemImage: "sparkles.rectangle.stack")
            }
            Button {
                exportPageEntry = entry
            } label: {
                Label(app.text("home.action.exportPage"), systemImage: "square.and.arrow.up")
            }
            Button {
                newTagText = ""
                tagEditEntry = entry
            } label: {
                Label(app.text("journal.tags.edit"), systemImage: "tag")
            }
            Menu {
                Button(app.text("home.unfiled")) { entry.folder = nil; saveChange() }
                ForEach(folders) { folder in
                    Button(folder.name) { entry.folder = folder; saveChange() }
                }
            } label: {
                Label(app.text("home.move"), systemImage: "folder")
            }
            Button(role: .destructive) {
                pendingDelete = entry
            } label: {
                Label(app.text("editor.delete"), systemImage: "trash")
            }
        }
    }

    private func polaroidThumbnail(_ image: UIImage) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 70, height: 58)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            }
            .padding(.top, 5)
            .padding(.horizontal, 5)
            .padding(.bottom, 13)
            .background(Palette.stickerWhite, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Palette.stitchLine.opacity(0.4), lineWidth: 0.7)
            )
            .shadow(color: Palette.shadow.opacity(0.16), radius: 5, y: 2.5)
            .rotationEffect(.degrees(-3.5))

            WashiTapeStrip(style: .sageGrid, width: 38, height: 10, rotationDegrees: -42)
                .offset(x: -10, y: 4)
        }
        .frame(width: 82, height: 80)
        .accessibilityHidden(true)
    }

    private func entryTiltDegrees(for key: String) -> Double {
        let hash = key.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        let presets: [Double] = [-3.0, 2.5, -2.0, 3.0, -1.5, 2.0]
        return presets[abs(hash) % presets.count]
    }

    private func formattedEntryDate(_ key: String) -> String {
        guard let parts = DateKeys.parse(key),
              let y = parts.year, let m = parts.month, let d = parts.day,
              let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: y, month: m, day: d)) else {
            return key
        }
        return date.formatted(.dateTime.month(.abbreviated).day().weekday(.abbreviated).locale(Locale(identifier: app.languageCode)))
    }

    // MARK: - V2 Tactile Stationery Sheets (Notebook Cover, Tags, Cloud)

    private var folderSheet: some View {
        let coverAsset = NotebookCoverPalette.colorAsset(for: folderColorToken)
        let previewTitle = folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? app.text("home.folderName")
            : folderName.trimmingCharacters(in: .whitespacesAndNewlines)

        return ZStack {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.055, seed: 83))
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    // Editorial header + Live miniature notebook preview pill
                    HStack(alignment: .center, spacing: 12) {
                        Text(app.text(editingFolder == nil ? "home.newFolder" : "journal.folder.edit"))
                            .font(PeelTypography.sectionTitle)
                            .foregroundStyle(Palette.ink)
                            .accessibilityAddTraits(.isHeader)

                        Spacer(minLength: 8)

                        HStack(spacing: 6) {
                            StickerArtwork(
                                name: folderStickerKey == "stk_folder_default" ? "stk_nav_journal" : folderStickerKey,
                                label: "",
                                tint: Color(coverAsset)
                            )
                            .frame(width: 22, height: 22)

                            Text(previewTitle)
                                .font(PeelTypography.body(size: 12.5, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                                .frame(maxWidth: 110)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(Color(coverAsset), in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.woodDark.opacity(0.38), lineWidth: 1))
                        .shadow(color: Palette.shadow.opacity(0.08), radius: 3, y: 1.5)
                    }
                    .padding(.top, 4)

                    DeckledPaperCard(
                        fill: Palette.paperCream,
                        padding: EdgeInsets(top: 18, leading: 16, bottom: 16, trailing: 16),
                        grainOpacity: 0.055,
                        seed: 41
                    ) {
                        VStack(alignment: .leading, spacing: 16) {
                            // Notebook name field
                            TextField(app.text("home.folderName"), text: $folderName)
                                .font(PeelTypography.body(size: 15.5, weight: .medium))
                                .foregroundStyle(Palette.ink)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 46)
                                .background(Palette.canvas.opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(Palette.stitchLine.opacity(0.7), lineWidth: 1)
                                )

                            // Cover color picker
                            VStack(alignment: .leading, spacing: 8) {
                                Text(app.text("journal.folder.cover"))
                                    .font(PeelTypography.body(size: 13.5, weight: .semibold))
                                    .foregroundStyle(Palette.inkSecondary)

                                HStack(spacing: 10) {
                                    ForEach(NotebookCoverPalette.colors) { color in
                                        let isSelected = folderColorToken == color.id
                                        Button {
                                            PeelHaptics.selection(quietMode: quietMode)
                                            withAnimation(snappyMotion) {
                                                folderColorToken = color.id
                                            }
                                        } label: {
                                            ZStack {
                                                Circle()
                                                    .fill(Color(color.assetName))
                                                    .frame(width: 38, height: 38)
                                                    .overlay(
                                                        Circle()
                                                            .strokeBorder(
                                                                isSelected ? Palette.woodDark : Palette.stitchLine.opacity(0.75),
                                                                lineWidth: isSelected ? 2.2 : 1
                                                            )
                                                    )
                                                    .shadow(color: Palette.shadow.opacity(isSelected ? 0.16 : 0.05), radius: 3, y: 1.5)

                                                if isSelected {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 12, weight: .bold))
                                                        .foregroundStyle(Palette.ink)
                                                }
                                            }
                                            .frame(minWidth: 44, minHeight: 44)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(StickerPressStyle(selected: isSelected))
                                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                                    }
                                }
                            }

                            // Notebook sticker badge picker
                            VStack(alignment: .leading, spacing: 8) {
                                Text(app.text("journal.folder.badge"))
                                    .font(PeelTypography.body(size: 13.5, weight: .semibold))
                                    .foregroundStyle(Palette.inkSecondary)

                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                                    ForEach(NotebookCoverPalette.stickers, id: \.self) { key in
                                        let selected = folderStickerKey == key
                                        Button {
                                            PeelHaptics.selection(quietMode: quietMode)
                                            withAnimation(snappyMotion) {
                                                folderStickerKey = key
                                            }
                                        } label: {
                                            StickerArtwork(name: key, label: "", tint: Color(coverAsset))
                                                .frame(width: 40, height: 40)
                                                .padding(8)
                                                .frame(maxWidth: .infinity, minHeight: 54)
                                                .background(
                                                    selected ? Color(coverAsset) : Palette.canvas.opacity(0.65),
                                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                )
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                        .strokeBorder(
                                                            selected ? Palette.lavender : Palette.stitchLine.opacity(0.55),
                                                            lineWidth: selected ? 2 : 1
                                                        )
                                                )
                                        }
                                        .buttonStyle(StickerPressStyle(selected: selected))
                                        .accessibilityAddTraits(selected ? .isSelected : [])
                                    }
                                }
                            }
                        }
                    }
                    .overlay(alignment: .top) {
                        WashiTapeStrip(style: .sageGrid, width: 76, height: 18, rotationDegrees: -2)
                            .offset(y: -8)
                            .allowsHitTesting(false)
                    }

                    HStack(spacing: 10) {
                        StitchedPillButton(app.text("common.cancel"), role: .cream, fullWidth: true, compact: true) {
                            newFolder = false
                            editingFolder = nil
                        }

                        StitchedPillButton(app.text("common.save"), role: .primary, fullWidth: true, compact: true) {
                            saveFolderFromSheet()
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 24)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func saveFolderFromSheet() {
        let name = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if let editing = editingFolder {
            editing.name = name
            editing.colorToken = folderColorToken
            editing.stickerAssetKey = folderStickerKey
            if saveChange() {
                editingFolder = nil
            }
        } else {
            let folder = JournalFolder(name: name, sortOrder: (folders.last?.sortOrder ?? -1) + 1)
            folder.colorToken = folderColorToken
            folder.stickerAssetKey = folderStickerKey
            context.insert(folder)
            if saveChange() {
                folderID = folder.id
                folderName = ""
                newFolder = false
            }
        }
    }

    private func tagEditorSheet(_ entry: JournalEntry) -> some View {
        let suggestedTags = allTags.filter { !entry.tags.contains($0) }

        return ZStack {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.055, seed: 89))
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    // Warm handwritten stationery header + stitched Close pill
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.text("journal.tags.title"))
                                .font(PeelTypography.sectionTitle)
                                .foregroundStyle(Palette.ink)
                                .accessibilityAddTraits(.isHeader)

                            Text(entry.title.isEmpty ? app.text("editor.untitled") : entry.title)
                                .font(PeelTypography.body(size: 13, weight: .medium))
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        StitchedPillButton(app.text("common.close"), role: .cream, compact: true) {
                            tagEditEntry = nil
                        }
                    }
                    .padding(.top, 4)

                    DeckledPaperCard(
                        fill: Palette.paperCream,
                        padding: EdgeInsets(top: 18, leading: 16, bottom: 16, trailing: 16),
                        grainOpacity: 0.055,
                        seed: 47
                    ) {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 8) {
                                TextField(app.text("journal.tags.add"), text: $newTagText)
                                    .font(PeelTypography.body(size: 15, weight: .medium))
                                    .foregroundStyle(Palette.ink)
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .background(Palette.canvas.opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(Palette.stitchLine.opacity(0.7), lineWidth: 1)
                                    )
                                    .onSubmit { addTag(to: entry) }

                                StitchedPillButton(app.text("common.save"), role: .primary, compact: true) {
                                    addTag(to: entry)
                                }
                            }

                            if !entry.tags.isEmpty {
                                FlowLayout(spacing: 8) {
                                    ForEach(entry.tags, id: \.self) { tag in
                                        Button {
                                            PeelHaptics.selection(quietMode: quietMode)
                                            withAnimation(snappyMotion) {
                                                entry.tags.removeAll { $0 == tag }
                                                entry.updatedAt = Date()
                                                saveChange()
                                            }
                                        } label: {
                                            HStack(spacing: 5) {
                                                Text("#\(tag)")
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(Palette.inkSecondary)
                                            }
                                            .font(PeelTypography.body(size: 13.5, weight: .semibold))
                                            .foregroundStyle(Palette.ink)
                                            .padding(.horizontal, 12)
                                            .frame(minHeight: 36)
                                            .background(Palette.lavenderSoft, in: Capsule())
                                            .overlay(Capsule().strokeBorder(Palette.lavender.opacity(0.55), lineWidth: 0.9))
                                            .frame(minHeight: 44)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(StickerPressStyle())
                                    }
                                }
                            }

                            if !suggestedTags.isEmpty {
                                FlowLayout(spacing: 8) {
                                    ForEach(suggestedTags.prefix(8), id: \.self) { suggestion in
                                        Button {
                                            PeelHaptics.selection(quietMode: quietMode)
                                            withAnimation(snappyMotion) {
                                                guard !entry.tags.contains(suggestion) else { return }
                                                entry.tags.append(suggestion)
                                                entry.updatedAt = Date()
                                                saveChange()
                                            }
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: "plus")
                                                    .font(.system(size: 10, weight: .bold))
                                                Text("#\(suggestion)")
                                            }
                                            .font(PeelTypography.body(size: 12.5, weight: .semibold))
                                            .foregroundStyle(Palette.inkSecondary)
                                            .padding(.horizontal, 11)
                                            .frame(minHeight: 34)
                                            .background(Palette.canvas.opacity(0.75), in: Capsule())
                                            .overlay(
                                                Capsule()
                                                    .strokeBorder(
                                                        Palette.stitchLine.opacity(0.7),
                                                        style: StrokeStyle(lineWidth: 0.9, dash: [3.5, 2.5])
                                                    )
                                            )
                                            .frame(minHeight: 44)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(StickerPressStyle())
                                    }
                                }
                            }
                        }
                    }
                    .overlay(alignment: .top) {
                        WashiTapeStrip(style: .lavender, width: 76, height: 18, rotationDegrees: 1.8)
                            .offset(y: -8)
                            .allowsHitTesting(false)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 24)
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func addTag(to entry: JournalEntry) {
        let cleaned = newTagText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard !cleaned.isEmpty, !entry.tags.contains(cleaned) else {
            newTagText = ""
            return
        }
        PeelHaptics.soft(quietMode: quietMode)
        withAnimation(snappyMotion) {
            entry.tags.append(cleaned)
            entry.updatedAt = Date()
            saveChange()
            newTagText = ""
        }
    }

    private var cloudSheet: some View {
        ZStack {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.055, seed: 97))
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 18) {
                DeckledPaperCard(
                    fill: Palette.paperCream,
                    padding: EdgeInsets(top: 20, leading: 18, bottom: 18, trailing: 18),
                    grainOpacity: 0.055,
                    seed: 53
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            StickerImageView(
                                asset: app.cloudSyncOn ? .badgeCloudSynced : .badgeCloudLocked,
                                size: CGSize(width: 44, height: 44)
                            )
                            Text(app.text("cloud.title"))
                                .font(PeelTypography.sectionTitle)
                                .foregroundStyle(Palette.ink)
                        }
                        Text(app.text("cloud.body"))
                            .font(PeelTypography.body)
                            .foregroundStyle(Palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .overlay(alignment: .top) {
                    WashiTapeStrip(style: .butter, width: 76, height: 18, rotationDegrees: -1.5)
                        .offset(y: -8)
                        .allowsHitTesting(false)
                }

                if !app.commerce.isPro {
                    StitchedPillButton(app.text("cloud.upgrade"), role: .primary, fullWidth: true) {
                        cloudNote = false
                        app.showPaywall = true
                    }
                }
                StitchedPillButton(app.text("common.close"), role: .cream, fullWidth: true) {
                    cloudNote = false
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 24)
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    @discardableResult
    private func saveChange() -> Bool {
        do {
            try context.save()
            return true
        } catch {
            context.rollback()
            app.showToast(app.text("editor.saveFailed"))
            return false
        }
    }
}

// MARK: - Hand-Drawn Coral Pencil Circle (For Today in 7-Day Stamp Row)

private struct HandDrawnCoralCircleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let cy = rect.midY
        let rx = rect.width * 0.46
        let ry = rect.height * 0.47
        let steps = 40
        var path = Path()
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            // Slightly over-draw past 2π like a real hand-drawn pencil loop
            let angle = -0.4 + t * (.pi * 2.08)
            let wobble = 1.0 + 0.035 * sin(angle * 3.0 + 0.6) + 0.02 * cos(angle * 5.0)
            let pt = CGPoint(
                x: cx + CGFloat(cos(angle) * wobble) * rx,
                y: cy + CGFloat(sin(angle) * wobble) * ry
            )
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        return path
    }
}
