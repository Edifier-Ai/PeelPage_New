import PenguinCore
import SwiftData
import SwiftUI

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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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

    // A3: Multi-dimensional filters & tag editing
    @State private var filterPhotoOnly = false
    @State private var filterStickerOnly = false
    @State private var filterMoodID: String?
    @State private var filterTag: String?
    @State private var tagEditEntry: JournalEntry?
    @State private var newTagText = ""

    // A4: Pages vs Timeline
    @State private var isTimelineMode = false

    private var quietMode: Bool { app.penguin.state.quietMode }
    private var ambientMotionAllowed: Bool {
        PeelMotion.allowsAmbientMotion(reduceMotion: reduceMotion, quietMode: quietMode)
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

    private var visible: [JournalEntry] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return journal.filter { entry in
            guard folderID == nil || entry.folder?.id == folderID else { return false }
            if filterPhotoOnly && (entry.attachments ?? []).isEmpty { return false }
            if filterStickerOnly {
                let hasCanvasSticker = CanvasItem.decodeJSON(entry.canvasLayoutJSON).items
                    .contains { $0.type == "sticker" && $0.isPreviewLocked != true }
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
        ZStack {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.055, seed: 71))
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    if app.showsCottage {
                        cottagePeekBanner
                    }
                    todayCard
                    if let memory = onThisDayMemory {
                        OnThisDayCard(memory: memory, onOpen: open)
                    }
                    collection
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .sheet(isPresented: $showQuickCheckIn) {
            QuickCheckInSheet(existingEntry: todayEntry)
        }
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

    // MARK: - Editorial Handwritten Header (Matches concept_02_home.jpg)

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(app.text(greetingKey))
                .font(PeelTypography.displayTitle)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 4)

            FishChip(amount: app.commerce.balance) { app.showLedger = true }

            streakPill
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
                        .frame(width: 26, height: 26)
                    StickerImageView(asset: .badgeStreak, size: CGSize(width: 22, height: 22))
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
                                    .clipped()
                                    .mask(
                                        LinearGradient(
                                            colors: [Color.clear, Palette.ink, Palette.ink],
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
                                            endRadius: 34
                                        )
                                    )
                                if let winImg = UIImage(named: "scene_window_arch") {
                                    Image(uiImage: winImg)
                                        .resizable()
                                        .scaledToFit()
                                }
                            }
                            .frame(width: 44, height: 56)
                            .offset(x: w * 0.14, y: -12)

                            // Miniature glowing mushroom lamp
                            ZStack {
                                Circle()
                                    .fill(
                                        RadialGradient(
                                            colors: [Palette.cottageGlow.opacity(0.95), Color.clear],
                                            center: .center,
                                            startRadius: 2,
                                            endRadius: 26
                                        )
                                    )
                                    .frame(width: 48, height: 48)
                                if let lampImg = UIImage(named: "scene_lamp_mushroom") {
                                    Image(uiImage: lampImg)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 26, height: 42)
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
                        size: 84,
                        isInteractive: false,
                        animated: true,
                        showGroundShadow: false
                    )
                    .offset(x: 8, y: 14)

                    // 5. Warm handwritten invitation nudge in the clean center
                    Text(nudgeText)
                        .font(PeelTypography.body(size: 13.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                        .frame(maxWidth: w * 0.43)
                        .position(x: w * 0.455, y: h * 0.5)
                }
            }
            .frame(height: 82)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 1)
            )
            .shadow(color: Palette.shadow.opacity(0.11), radius: 7, y: 3)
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
            padding: EdgeInsets(top: 16, leading: 18, bottom: 14, trailing: 18),
            grainOpacity: 0.06,
            seed: 11
        ) {
            VStack(alignment: .leading, spacing: 11) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day().locale(Locale(identifier: app.languageCode))))
                        .font(PeelTypography.body(size: 14, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)

                    Text(titleText)
                        .font(PeelTypography.handwritten(size: 26, relativeTo: .title2, uiStyle: .title2, fallbackWeight: .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.trailing, 34)
                }

                // Stitched lavender CTA + Tactile 10s Mood sticker pill
                HStack(spacing: 10) {
                    StitchedPillButton(app.text(ctaKey), role: .primary, fullWidth: true) {
                        if let entry = todayEntry {
                            open(entry.id)
                        } else {
                            compose(nil)
                        }
                    }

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
                            .frame(width: 32, height: 32)
                            .rotationEffect(.degrees(-3))

                            Text(app.text("home.quickMood"))
                                .font(PeelTypography.body(size: 13.5, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 46)
                        .background(Palette.paperCream.opacity(0.95), in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 1))
                        .shadow(color: Palette.shadow.opacity(0.09), radius: 4, y: 2)
                    }
                    .buttonStyle(StickerPressStyle())
                }

                // 7-day colorful penguin mood sticker stamp row
                recentDaysMoodStrip
                    .padding(.top, 2)
            }
        }
        .overlay(alignment: .topTrailing) {
            WashiTapeStrip(style: .sageGrid, width: 88, height: 22, rotationDegrees: 34)
                .offset(x: 13, y: 2)
                .allowsHitTesting(false)
        }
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
                    VStack(spacing: 5) {
                        Text(date.formatted(.dateTime.weekday(.narrow).locale(locale)))
                            .font(PeelTypography.body(size: 12.5, weight: isToday ? .bold : .semibold))
                            .foregroundStyle(isToday ? Palette.ink : Palette.inkSecondary)
                            .frame(width: 24, height: 22)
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
                                .frame(width: 38, height: 38)
                                .rotationEffect(.degrees(tilt))
                                .shadow(color: Palette.shadow.opacity(0.10), radius: 2, y: 1)
                            } else {
                                Circle()
                                    .fill(Palette.paperCream.opacity(0.65))
                                    .frame(width: 34, height: 34)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(
                                                Palette.stitchLine.opacity(0.65),
                                                style: StrokeStyle(lineWidth: 1.1, dash: [3.5, 3])
                                            )
                                    )
                                Text(date.formatted(.dateTime.day().locale(locale)))
                                    .font(PeelTypography.fishDigits(size: 12, weight: .medium))
                                    .foregroundStyle(Palette.inkTertiary)
                            }

                            if isToday {
                                HandDrawnCoralCircleShape()
                                    .stroke(Palette.coral, style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
                                    .frame(width: 44, height: 44)
                            }
                        }
                        .frame(width: 44, height: 44)
                    }
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StickerPressStyle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(date.formatted(.dateTime.month().day().locale(locale)))
                .accessibilityValue(app.text(entry != nil ? "home.dayRecorded" : "home.dayEmpty"))
            }
        }
    }

    // MARK: - Journal List / Timeline Section (Matches concept_02_home.jpg)

    private var collection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                Text(app.text("home.myJournal"))
                    .font(PeelTypography.pageTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: 4)

                WashiSegmentBar(
                    selection: $isTimelineMode,
                    items: [
                        WashiSegmentItem(value: false, title: app.text("home.pagesTab")),
                        WashiSegmentItem(value: true, title: app.text("journal.view.timeline"))
                    ],
                    style: .paperPill,
                    quietMode: quietMode
                )
            }

            if !journal.isEmpty {
                searchSlip
                filterBar
            }

            if !folders.isEmpty {
                folderRow
                if let folder = selectedFolder {
                    folderStatsBanner(folder)
                }
            }

            if visible.isEmpty {
                if !query.isEmpty || hasActiveFilters {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(app.text("home.noResults"))
                            .font(PeelTypography.body)
                            .foregroundStyle(Palette.inkSecondary)
                        if hasActiveFilters {
                            StitchedPillButton(app.text("journal.filter.clear"), role: .cream, compact: true) {
                                clearFilters()
                            }
                        }
                    }
                    .padding(.vertical, 8)
                } else {
                    EmptyStage(
                        asset: .emptyJournal,
                        title: app.text(folderID == nil ? "home.empty.title" : "home.folderEmpty"),
                        bodyText: app.text(folderID == nil ? "home.empty.body" : "home.folderEmpty"),
                        actionTitle: selectedFolder != nil ? app.text("home.newEntry") : nil,
                        action: selectedFolder.map { folder in { compose(folder) } }
                    )
                }
            } else if isTimelineMode {
                JournalTimelineList(entries: visible, onOpen: open)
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

    private var searchSlip: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Palette.inkSecondary)
                .accessibilityHidden(true)

            TextField(app.text("home.searchPages"), text: $query)
                .font(PeelTypography.body(size: 15.5, weight: .regular))
                .foregroundStyle(Palette.ink)

            if !query.isEmpty {
                Button {
                    query = ""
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
        .padding(.trailing, query.isEmpty ? 14 : 4)
        .frame(minHeight: 46)
        .background(Palette.elevated.opacity(0.85), in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.45), lineWidth: 0.9))
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                tactileFilterPill(
                    title: app.text("journal.filter.photo"),
                    active: filterPhotoOnly,
                    activeFill: Palette.sageSoft
                ) {
                    filterPhotoOnly.toggle()
                }

                tactileFilterPill(
                    title: app.text("journal.filter.sticker"),
                    active: filterStickerOnly,
                    activeFill: Palette.butterSoft
                ) {
                    filterStickerOnly.toggle()
                }

                Menu {
                    Button(app.text("journal.filter.all")) { filterMoodID = nil }
                    ForEach(MoodCatalog.all) { mood in
                        Button(app.text(mood.labelKey)) { filterMoodID = mood.id }
                    }
                } label: {
                    filterPillLabel(
                        title: filterMoodID.map { app.text(MoodCatalog.labelKey(for: $0)) } ?? app.text("journal.filter.mood"),
                        active: filterMoodID != nil,
                        activeFill: Palette.glacierSoft
                    )
                }
                .buttonStyle(.plain)

                if !allTags.isEmpty {
                    Menu {
                        Button(app.text("journal.filter.all")) { filterTag = nil }
                        ForEach(allTags, id: \.self) { tag in
                            Button("#\(tag)") { filterTag = tag }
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

                // New notebook pill
                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    folderName = ""
                    folderColorToken = "sage"
                    folderStickerKey = "stk_nav_journal"
                    editingFolder = nil
                    newFolder = true
                } label: {
                    HStack(spacing: 4) {
                        StickerImageView(asset: .navJournal, size: CGSize(width: 16, height: 16))
                        Text(app.text("home.newFolder"))
                            .font(PeelTypography.body(size: 12.5, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .padding(.horizontal, 11)
                    .frame(minHeight: 34)
                    .background(Palette.paperCream, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 0.9))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StickerPressStyle())

                // Cloud sync status sticker pill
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
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 34)
                    .background(Palette.paperCream, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.5), lineWidth: 0.9))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StickerPressStyle())
                .accessibilityLabel(app.text(app.cloudSyncOn ? "cloud.synced" : "cloud.local"))

                if hasActiveFilters {
                    Button {
                        clearFilters()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.text("journal.filter.clear"))
                }
            }
        }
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
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(active ? activeFill : Palette.paperCream, in: Capsule())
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

    // MARK: - Folders Row & Stats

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
            }
        }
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
            folderID = folder?.id
        } label: {
            HStack(spacing: 6) {
                if let folder {
                    StickerArtwork(
                        name: folder.stickerAssetKey == "stk_folder_default" ? "stk_nav_journal" : folder.stickerAssetKey,
                        label: "",
                        tint: Color(NotebookCoverPalette.colorAsset(for: folder.colorToken))
                    )
                    .frame(width: 22, height: 22)
                }
                Text(title)
                    .font(PeelTypography.body(size: 13.5, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 13)
            .frame(minHeight: 44)
            .background(bgColor, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? Palette.woodDark.opacity(0.45) : Palette.stitchLine.opacity(0.5), lineWidth: 0.9))
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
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
            .frame(width: 36, height: 36)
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
        .padding(.vertical, 8)
        .background(
            Color(NotebookCoverPalette.colorAsset(for: folder.colorToken)).opacity(0.55),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Palette.stitchLine.opacity(0.5), lineWidth: 0.9)
        )
    }

    // MARK: - Polaroid / Stationery Entry Card (Matches concept_02_home.jpg)

    private func polaroidEntryCard(_ entry: JournalEntry) -> some View {
        let photoImage: UIImage? = {
            guard let data = entry.attachments?.first?.thumbnailData else { return nil }
            return UIImage(data: data)
        }()
        let stickerTilt = entryTiltDegrees(for: entry.entryDateKey)

        return Button {
            PeelHaptics.soft(intensity: 0.55, quietMode: quietMode)
            open(entry.id)
        } label: {
            HStack(alignment: .center, spacing: 14) {
                if let photoImage {
                    polaroidThumbnail(photoImage)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(formattedEntryDate(entry.entryDateKey) + (entry.isDraft ? " · " + app.text("home.draft") : ""))
                        .font(PeelTypography.body(size: 12, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)

                    Text(entry.title.isEmpty ? app.text("editor.untitled") : entry.title)
                        .font(PeelTypography.handwritten(size: 21, relativeTo: .title3, uiStyle: .title3, fallbackWeight: .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)

                    if !entry.plainTextPreview.isEmpty {
                        Text(entry.plainTextPreview)
                            .font(PeelTypography.body(size: 13.5, weight: .regular))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                    }

                    if !entry.tags.isEmpty || !entry.activities.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(entry.activities.prefix(2), id: \.self) { act in
                                Text(app.text("journal.act.\(act)"))
                                    .font(PeelTypography.body(size: 11, weight: .semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(Palette.sageSoft.opacity(0.8), in: Capsule())
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            ForEach(entry.tags.prefix(3), id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(PeelTypography.body(size: 11, weight: .semibold))
                                    .foregroundStyle(Palette.lavender)
                            }
                        }
                    }
                }

                Spacer(minLength: 4)

                // Tilted colorful penguin mood sticker stamp on the right
                StickerArtwork(
                    name: entry.moodStickerId,
                    label: "",
                    tint: Color(MoodCatalog.colorName(for: entry.moodStickerId))
                )
                .frame(width: 58, height: 58)
                .rotationEffect(.degrees(stickerTilt))
                .shadow(color: Palette.shadow.opacity(0.12), radius: 3, y: 1.5)
                .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Palette.paperCream)
                    PaperGrainOverlay(opacity: 0.04, seed: UInt64(abs(entry.entryDateKey.hashValue) &+ 13))
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Palette.stitchLine.opacity(0.5), lineWidth: 0.9)
            )
            .shadow(color: Palette.shadow.opacity(0.09), radius: 7, y: 3)
        }
        .buttonStyle(StickerPressStyle())
        .contextMenu {
            Button(app.text("journal.tags.edit")) {
                newTagText = ""
                tagEditEntry = entry
            }
            Menu(app.text("home.move")) {
                Button(app.text("home.unfiled")) { entry.folder = nil; saveChange() }
                ForEach(folders) { folder in
                    Button(folder.name) { entry.folder = folder; saveChange() }
                }
            }
            Button(app.text("editor.delete"), role: .destructive) { pendingDelete = entry }
        }
    }

    private func polaroidThumbnail(_ image: UIImage) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 72, height: 60)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            }
            .padding(.top, 5)
            .padding(.horizontal, 5)
            .padding(.bottom, 14)
            .background(Palette.stickerWhite, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Palette.stitchLine.opacity(0.4), lineWidth: 0.7)
            )
            .shadow(color: Palette.shadow.opacity(0.16), radius: 5, y: 2.5)
            .rotationEffect(.degrees(-3.5))

            WashiTapeStrip(style: .sageGrid, width: 40, height: 11, rotationDegrees: -42)
                .offset(x: -10, y: 4)
        }
        .frame(width: 84, height: 82)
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

    // MARK: - Sheets (Folder, Tags, Cloud)

    private var folderSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                TextField(app.text("home.folderName"), text: $folderName)
                    .font(PeelTypography.body)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.stitchLine.opacity(0.65)))

                VStack(alignment: .leading, spacing: 8) {
                    Text(app.text("journal.folder.cover"))
                        .font(PeelTypography.body(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                    HStack(spacing: 12) {
                        ForEach(NotebookCoverPalette.colors) { color in
                            Button {
                                PeelHaptics.selection(quietMode: quietMode)
                                folderColorToken = color.id
                            } label: {
                                Circle()
                                    .fill(Color(color.assetName))
                                    .frame(width: 36, height: 36)
                                    .overlay(Circle().strokeBorder(folderColorToken == color.id ? Palette.ink : Palette.line, lineWidth: folderColorToken == color.id ? 2.5 : 1))
                            }
                            .buttonStyle(.plain)
                            .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(app.text("journal.folder.badge"))
                        .font(PeelTypography.body(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(NotebookCoverPalette.stickers, id: \.self) { key in
                            let selected = folderStickerKey == key
                            Button {
                                PeelHaptics.selection(quietMode: quietMode)
                                folderStickerKey = key
                            } label: {
                                StickerArtwork(name: key, label: "", tint: Color(NotebookCoverPalette.colorAsset(for: folderColorToken)))
                                    .frame(width: 44, height: 44)
                                    .padding(6)
                                    .background(selected ? Color(NotebookCoverPalette.colorAsset(for: folderColorToken)) : Palette.paperCream, in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Palette.lavender : Palette.stitchLine.opacity(0.55), lineWidth: selected ? 2 : 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 10) {
                    StitchedPillButton(app.text("common.cancel"), role: .cream, fullWidth: true, compact: true) {
                        newFolder = false
                        editingFolder = nil
                    }

                    StitchedPillButton(app.text("common.save"), role: .primary, fullWidth: true, compact: true) {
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
                }
            }
            .padding(24)
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text(editingFolder == nil ? "home.newFolder" : "journal.folder.edit"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }

    private func tagEditorSheet(_ entry: JournalEntry) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    TextField(app.text("journal.tags.add"), text: $newTagText)
                        .font(PeelTypography.body)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.stitchLine.opacity(0.65)))
                        .onSubmit { addTag(to: entry) }
                    StitchedPillButton(app.text("common.save"), role: .primary, compact: true) {
                        addTag(to: entry)
                    }
                }

                FlowLayout(spacing: 8) {
                    ForEach(entry.tags, id: \.self) { tag in
                        Button {
                            entry.tags.removeAll { $0 == tag }
                            saveChange()
                        } label: {
                            HStack(spacing: 4) {
                                Text("#\(tag)")
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                            }
                            .font(PeelTypography.body(size: 13.5, weight: .semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(Palette.lavenderSoft, in: Capsule())
                            .foregroundStyle(Palette.ink)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer()
            }
            .padding(20)
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("journal.tags.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { tagEditEntry = nil }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func addTag(to entry: JournalEntry) {
        let cleaned = newTagText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard !cleaned.isEmpty, !entry.tags.contains(cleaned) else {
            newTagText = ""
            return
        }
        entry.tags.append(cleaned)
        entry.updatedAt = Date()
        saveChange()
        newTagText = ""
    }

    private var cloudSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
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
            if !app.commerce.isPro {
                StitchedPillButton(app.text("cloud.upgrade"), role: .primary, fullWidth: true) {
                    cloudNote = false
                    app.showPaywall = true
                }
            }
            StitchedPillButton(app.text("common.close"), role: .cream, fullWidth: true) {
                cloudNote = false
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.05))
                .ignoresSafeArea()
        }
        .presentationDetents([.medium])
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
