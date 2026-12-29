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
    @Query(sort: \StickerJarRecord.createdAt, order: .reverse) private var jarRecords: [StickerJarRecord]

    var open: (UUID) -> Void
    var compose: (JournalFolder?, String?) -> Void
    var showCalendar: () -> Void
    var showPenguin: () -> Void

    private struct StampDaySelection: Identifiable {
        let dateKey: String
        var id: String { dateKey }
    }

    @State private var query = ""
    @State private var folderID: UUID?
    @State private var newFolder = false
    @State private var editingFolder: JournalFolder?
    @State private var folderName = ""
    @State private var folderColorToken = "sage"
    @State private var folderStickerKey = "stk_nav_journal"
    @State private var cloudNote = false
    @State private var showQuests = false
    @State private var pendingDelete: JournalEntry?
    @State private var pendingFolderDelete: JournalFolder?

    // A3: Collapsible search/filter drawer & tag editing
    @State private var isSearchFilterExpanded = false
    @FocusState private var isSearchFieldFocused: Bool
    @State private var filterPhotoOnly = false
    @State private var filterStickerOnly = false
    @State private var filterMoodID: String?
    @State private var filterTag: String?
    @State private var tagEditEntry: JournalEntry?
    @State private var newTagText = ""

    // A4: Pages vs Timeline & Compact Notebook Header Controls
    @State private var isTimelineMode = false
    @State private var showReadingMode = false
    @State private var showNotebookExport = false
    @State private var shareCardEntry: JournalEntry?
    @State private var exportPageEntry: JournalEntry?
    @State private var promptOffset = 0
    @State private var selectedStampDay: StampDaySelection?
    @State private var deferredStampSheetAction: (() -> Void)?
    @State private var day1GuideDismissed = UserDefaults.standard.bool(forKey: "peel.home.day1GuideDismissed")
    @State private var cloudSyncNudgeDismissed = UserDefaults.standard.bool(forKey: "peel.home.cloudSyncNudgeDismissed")
    @Namespace private var viewModeNamespace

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
    private var standaloneJarRecords: [StickerJarRecord] { jarRecords.filter { $0.entryId == nil } }
    private var todayEntries: [JournalEntry] {
        journal.filter { $0.entryDateKey == today }
    }
    private var dayEntryCounts: [String: Int] {
        Dictionary(journal.map { ($0.entryDateKey, 1) }, uniquingKeysWith: +)
    }
    private var unlockedPromptKeys: [String] {
        let keys = PromptCard.keys.enumerated().compactMap { index, key in
            PromptPolicy.isLocked(index: index, isPro: app.commerce.isPro) ? nil : key
        }
        return keys.isEmpty ? ["prompt.0"] : keys
    }
    private var currentPromptKey: String {
        let keys = unlockedPromptKeys
        let daySeed = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0
        return keys[(daySeed + promptOffset) % keys.count]
    }

    private var latestMoodStickerID: String? {
        let latestEntry = recorded.max { $0.updatedAt < $1.updatedAt }
        let latestDrop = standaloneJarRecords.max { $0.createdAt < $1.createdAt }
        switch (latestEntry, latestDrop) {
        case let (entry?, drop?):
            return drop.createdAt > entry.updatedAt ? drop.stickerId : entry.moodStickerId
        case let (entry?, nil):
            return entry.moodStickerId
        case let (nil, drop?):
            return drop.stickerId
        case (nil, nil):
            return nil
        }
    }

    private var streakDays: Int {
        JournalStore.streak(entries: recorded, jarRecords: jarRecords, userID: app.commerce.currentUserId)
    }

    private var hasClaimableRewards: Bool {
        ProgressLocalStore.hasUnclaimedRewards(
            entries: entries,
            jarRecords: jarRecords,
            commerce: app.commerce,
            penguinState: app.penguin.state
        )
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
            let searchable = CanvasSummaryCache.fullSearchableText(for: entry)
            return searchable.localizedCaseInsensitiveContains(keyword) || tagMatch
        }
    }

    var body: some View {
        let _ = app.commerce.snapshot
        ZStack(alignment: .top) {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.055, seed: 71))
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    cottagePeekBanner
                    if shouldShowDay1Guide {
                        day1GuideCard
                    }
                    if shouldShowCloudSyncNudge {
                        cloudSyncNudgeCard
                    }
                    todayCard
                        .padding(.top, 2)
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
        .task(id: "\(entries.count)-\(jarRecords.count)") {
            JournalStore.purgeExpiredSoftDeletedEntries(in: context)
            _ = await JournalStore.evaluateAndApplyFreezes(entries: entries, jarRecords: jarRecords, commerce: app.commerce)
        }
        .onAppear {
            if app.deepLinkSheet == "homequests" {
                app.deepLinkSheet = nil
                showQuests = true
            }
        }
        .onChange(of: app.deepLinkSheet) { _, next in
            if next == "homequests" {
                app.deepLinkSheet = nil
                showQuests = true
            }
        }
        .onChange(of: recorded.count) { _, _ in
            Task {
                _ = await JournalStore.evaluateAndApplyFreezes(entries: entries, jarRecords: jarRecords, commerce: app.commerce)
            }
        }
        .onChange(of: standaloneJarRecords.count) { _, _ in
            Task {
                _ = await JournalStore.evaluateAndApplyFreezes(entries: entries, jarRecords: jarRecords, commerce: app.commerce)
            }
        }
        .sheet(isPresented: $showQuests, onDismiss: {
            TopOnInterstitialAdManager.shared.showIfReady(scenario: "quests_close", isPro: app.commerce.isPro)
        }) {
            QuestSheetView()
        }
        .sheet(isPresented: $showReadingMode, onDismiss: {
            TopOnInterstitialAdManager.shared.showIfReady(scenario: "reading_mode_close", isPro: app.commerce.isPro)
        }) {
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
        .sheet(isPresented: $newFolder) { folderSheet }
        .sheet(item: $editingFolder) { _ in folderSheet }
        .sheet(item: $tagEditEntry) { entry in tagEditorSheet(entry) }
        .sheet(isPresented: $cloudNote) { cloudSheet }
        .sheet(item: $selectedStampDay, onDismiss: {
            if let action = deferredStampSheetAction {
                deferredStampSheetAction = nil
                action()
            }
        }) { selection in
            stampDaySheet(selection)
        }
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

    // MARK: - Editorial Handwritten Header (Matches concept_02_home.jpg)

    private var header: some View {
        HStack(alignment: .center, spacing: 6) {
            Text(app.text(greetingKey))
                .font(PeelTypography.displayTitle)
                .foregroundStyle(Palette.ink)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .minimumScaleFactor(0.64)
                .layoutPriority(1)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 4)

            FishChip(amount: app.commerce.balance) { app.showLedger = true }
                .fixedSize(horizontal: true, vertical: false)

            streakPill
                .fixedSize(horizontal: true, vertical: false)

            settingsStickerButton
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var day1Step1Done: Bool { !recorded.isEmpty }
    private var day1Step2Done: Bool {
        !app.penguin.state.lastPetDay.isEmpty || !app.penguin.state.fedLog.isEmpty
    }
    private var day1Step3Done: Bool {
        app.commerce.ledger().contains { $0.delta < 0 }
    }
    private var shouldShowDay1Guide: Bool {
        !day1GuideDismissed && !(day1Step1Done && day1Step2Done && day1Step3Done)
    }

    private var shouldShowCloudSyncNudge: Bool {
        PaywallPricingMath.shouldShowCloudSyncNudge(
            isPro: app.commerce.isPro,
            recordedEntryCount: recorded.count,
            dismissed: cloudSyncNudgeDismissed
        )
    }

    private var cloudSyncNudgeCard: some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 10),
            seed: 59
        ) {
            HStack(spacing: 10) {
                StickerArtwork(name: "stk_ui_cloud_sync", label: "", tint: Palette.glacierSoft)
                    .frame(width: 34, height: 34)

                Text(app.format("home.cloudNudge.title", recorded.count))
                    .font(PeelTypography.body(size: 13.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                StitchedPillButton(app.text("home.cloudNudge.cta"), role: .primary, compact: true) {
                    PeelHaptics.soft(quietMode: quietMode)
                    app.showPaywall = true
                }

                Button {
                    PeelHaptics.soft(quietMode: quietMode)
                    cloudSyncNudgeDismissed = true
                    UserDefaults.standard.set(true, forKey: "peel.home.cloudSyncNudgeDismissed")
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 26, height: 26)
                        .background(Palette.canvas, in: Circle())
                        .frame(minWidth: 36, minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.text("common.close"))
            }
        }
    }

    private var day1GuideCard: some View {
        DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 14),
            seed: 53
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(app.text("guide.day1.title"))
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Button {
                        PeelHaptics.soft(quietMode: quietMode)
                        day1GuideDismissed = true
                        UserDefaults.standard.set(true, forKey: "peel.home.day1GuideDismissed")
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(width: 26, height: 26)
                            .background(Palette.canvas, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.text("common.close"))
                }

                day1GuideRow(done: day1Step1Done, title: app.text("guide.day1.step1")) {
                    compose(nil, nil)
                }
                day1GuideRow(done: day1Step2Done, title: app.text("guide.day1.step2")) {
                    showPenguin()
                }
                day1GuideRow(done: day1Step3Done, title: app.text("guide.day1.step3")) {
                    app.showShop = true
                }
            }
        }
    }

    private func day1GuideRow(done: Bool, title: String, action: @escaping () -> Void) -> some View {
        Button {
            guard !done else { return }
            PeelHaptics.selection(quietMode: quietMode)
            action()
        } label: {
            HStack(spacing: 10) {
                StationeryCheckBadgeIcon(checked: done, style: .sage, size: 17)
                Text(title)
                    .font(PeelTypography.body(size: 14, weight: .semibold))
                    .foregroundStyle(done ? Palette.inkSecondary : Palette.ink)
                    .strikethrough(done)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if !done {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                (done ? Palette.sageSoft.opacity(0.45) : Palette.canvas),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(done)
    }

    private var streakPill: some View {
        let showRedDot = !recorded.isEmpty && hasClaimableRewards
        return Button {
            PeelHaptics.selection(quietMode: quietMode)
            showQuests = true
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
                        .shadow(color: Palette.shadow.opacity(0.16), radius: 1.8, x: 0, y: 1)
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
            .overlay(
                Capsule()
                    .inset(by: 1)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.14 : 0.70),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .center
                        ),
                        lineWidth: 0.9
                    )
            )
            .overlay(Capsule().strokeBorder(Palette.fish.opacity(0.60), lineWidth: 1))
            .overlay(alignment: .topTrailing) {
                if showRedDot {
                    Circle()
                        .fill(Palette.coral)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().strokeBorder(Palette.paperCream, lineWidth: 1.6))
                        .shadow(color: Palette.coral.opacity(0.45), radius: 2, y: 1)
                        .offset(x: 2, y: -2)
                }
            }
            .shadow(color: Palette.cottageGlow.opacity(0.45), radius: 5, y: 2)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(app.format("home.streakDays", streakDays))
    }

    private var settingsStickerButton: some View {
        Button {
            PeelHaptics.soft(quietMode: quietMode)
            app.showSettings = true
        } label: {
            StationeryGearIcon(side: 23, tiltDegrees: -6)
                .stationeryCircleChrome(size: 36)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(app.text("settings.title"))
    }

    // MARK: - Panoramic Living Cottage Peek Banner (Matches concept_02_home.jpg)

    private var cottagePeekBanner: some View {
        let hunger = app.penguin.currentHunger
        let tier = app.penguin.currentFullnessTier
        let progress = app.penguin.levelProgress
        let shouldOpenFeed = tier == .hungry || tier == .peckish || progress.isCloseToLevelUp
        let pipAnim: PenguinAnimState = {
            switch tier {
            case .hungry: return .hungryPlead
            case .energized: return .happyBounce
            case .peckish, .cozy: return .waving
            }
        }()
        let headlineText: String = {
            if tier == .hungry {
                return app.format("home.peek.hungryShort", app.penguin.displayName)
            } else if progress.isCloseToLevelUp {
                return app.format("home.peek.nearLevelShort", app.penguin.displayName, progress.level + 1)
            } else if tier == .peckish {
                return app.format("home.peek.peckishShort", app.penguin.displayName)
            } else if tier == .energized {
                return app.format("home.peek.energizedShort", app.penguin.displayName)
            } else {
                return app.format("home.peek.cozyShort", app.penguin.displayName)
            }
        }()
        let statusLineText: String = {
            if tier == .hungry || tier == .peckish {
                return "\(app.text("penguin.hunger.short")) \(hunger)%"
            } else if progress.isCloseToLevelUp {
                return app.format("penguin.bond.nearNextTiny", progress.remainingXP)
            } else if tier == .energized {
                return app.text("home.peek.energizedMeta")
            } else {
                return "\(app.text("penguin.hunger.short")) \(hunger)% · \(app.format("penguin.level", progress.level))"
            }
        }()
        let statusDotTint: Color = {
            if tier == .hungry { return Palette.coral }
            if progress.isCloseToLevelUp { return Palette.lavender }
            return PenguinFullnessTierStyle.dotTint(for: tier)
        }()
        let cardSurfaceFill: Color = colorScheme == .dark
            ? Color(red: 0.165, green: 0.153, blue: 0.140)
            : Color(red: 0.992, green: 0.979, blue: 0.948)
        let pipHaloTint: Color = {
            switch tier {
            case .hungry:
                return Palette.coral.opacity(colorScheme == .dark ? 0.16 : 0.14)
            case .energized:
                return Palette.cottageGlow.opacity(colorScheme == .dark ? 0.20 : 0.44)
            case .peckish, .cozy:
                return Palette.sageSoft.opacity(colorScheme == .dark ? 0.18 : 0.52)
            }
        }()
        let outerBorderTint: Color = {
            if tier == .hungry {
                return Palette.coral.opacity(0.76)
            }
            return colorScheme == .dark
                ? Palette.woodDark.opacity(0.46)
                : Palette.stitchLine.opacity(0.75)
        }()
        let atmosphere = WorldAtmosphere.current(date: Date(), latestMoodStickerID: latestMoodStickerID)

        return Button {
            PeelHaptics.selection(quietMode: quietMode)
            if shouldOpenFeed {
                app.deepLinkSheet = "feed"
            }
            showPenguin()
        } label: {
            GeometryReader { geo in
                let h = geo.size.height

                ZStack(alignment: .leading) {
                    // 1. Clean, high-contrast warm stationery paper base so typography stays crisp in all day phases
                    cardSurfaceFill
                        .overlay(PaperGrainOverlay(opacity: 0.045, seed: 43))

                    // 2. Soft localized halo behind Pip on the far left (never intrudes into text zone)
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [pipHaloTint, Color.clear],
                                center: .center,
                                startRadius: 4,
                                endRadius: 42
                            )
                        )
                        .frame(width: 84, height: 84)
                        .offset(x: 0, y: 8)

                    // 3. Cozy cottage nook confined to the right 82pt (wood wall + live sky inside arch window + lamp)
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        ZStack(alignment: .bottomLeading) {
                            if let wallImg = UIImage(named: "scene_wall_wood") {
                                Image(uiImage: wallImg)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 80, height: h)
                                    .brightness(colorScheme == .dark ? -0.24 : 0)
                                    .colorMultiply(colorScheme == .dark ? Color(red: 0.72, green: 0.62, blue: 0.52) : .white)
                                    .clipped()
                                    .mask(
                                        LinearGradient(
                                            stops: [
                                                .init(color: .clear, location: 0.0),
                                                .init(color: .black.opacity(0.68), location: 0.36),
                                                .init(color: .black, location: 0.68)
                                            ],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                            }

                            ZStack {
                                CottageWindowSkyView(
                                    atmosphere: atmosphere,
                                    animated: ambientMotionAllowed
                                )
                                .clipShape(CottageArchWindowPaneShape())

                                CottageArchWindowPaneShape()
                                    .fill(
                                        RadialGradient(
                                            colors: [Palette.cottageGlow.opacity(0.28), Color.clear],
                                            center: .bottom,
                                            startRadius: 2,
                                            endRadius: 26
                                        )
                                    )

                                if let winImg = UIImage(named: "scene_window_arch") {
                                    Image(uiImage: winImg)
                                        .resizable()
                                        .scaledToFit()
                                }
                            }
                            .frame(width: 35, height: 45)
                            .offset(x: 35, y: -20)

                            ZStack {
                                Circle()
                                    .fill(
                                        RadialGradient(
                                            colors: [Palette.cottageGlow.opacity(colorScheme == .dark ? 0.55 : 0.85), Color.clear],
                                            center: .center,
                                            startRadius: 2,
                                            endRadius: 20
                                        )
                                    )
                                    .frame(width: 36, height: 36)
                                if let lampImg = UIImage(named: "scene_lamp_mushroom") {
                                    Image(uiImage: lampImg)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 22, height: 34)
                                }
                            }
                            .offset(x: 9, y: -3)
                        }
                        .frame(width: 82, height: h)
                    }

                    // 4. Live skeletal Pip centered harmoniously on the left
                    PenguinRigView(
                        state: pipAnim,
                        outfitSlots: app.penguin.state.outfit,
                        stage: progress.stage,
                        size: 76,
                        isInteractive: false,
                        animated: true,
                        showGroundShadow: false
                    )
                    .offset(x: 6, y: 5)

                    // 5. Breathable, high-contrast status headline + concise single-metric status row
                    VStack(alignment: .leading, spacing: 5) {
                        Text(headlineText)
                            .font(PeelTypography.body(size: 16, weight: .bold))
                            .tracking(0.25)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(2)
                            .minimumScaleFactor(0.82)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(alignment: .center, spacing: 8) {
                            HStack(alignment: .center, spacing: 5.5) {
                                if tier == .energized && !progress.isCloseToLevelUp {
                                    StationerySparkleIcon(style: .gold, size: 13.5)
                                } else {
                                    StationeryStatusDot(color: statusDotTint, size: 7.5)
                                }
                                Text(statusLineText)
                                    .font(PeelTypography.fishDigits(size: 13, weight: .semibold))
                                    .foregroundStyle(Palette.ink.opacity(colorScheme == .dark ? 0.82 : 0.76))
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.82)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            if shouldOpenFeed {
                                Text(app.text("home.peek.feedCTA"))
                                    .font(PeelTypography.body(size: 11.5, weight: .bold))
                                    .foregroundStyle(tier == .hungry ? Palette.stickerWhite : Palette.ink)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 9.5)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        tier == .hungry
                                            ? Palette.coral
                                            : (progress.isCloseToLevelUp ? Palette.lavenderSoft : Palette.butterSoft),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(
                                            tier == .hungry
                                                ? Color.clear
                                                : (progress.isCloseToLevelUp ? Palette.lavender.opacity(0.58) : Palette.fish.opacity(0.55)),
                                            lineWidth: 0.9
                                        )
                                    )
                            }
                        }
                    }
                    .padding(.leading, 84)
                    .padding(.trailing, 82)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
            .frame(height: dynamicTypeSize.isAccessibilitySize ? 104 : 88)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .inset(by: 1)
                    .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.06 : 0.74), lineWidth: 0.9)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(outerBorderTint, lineWidth: 1.15)
            )
            .shadow(color: Palette.shadow.opacity(colorScheme == .dark ? 0.22 : 0.10), radius: 7, y: 2.5)
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(headlineText), \(statusLineText)")
    }

    // MARK: - Tactile Deckled Weekly Stamp & Daily Inspiration Card

    private var todayCard: some View {
        let todayCount = todayEntries.count
        let promptText = app.text(currentPromptKey)
        let actionKey = todayCount == 0 ? "home.promptWrite" : "home.promptWriteAnother"

        return DeckledPaperCard(
            fill: Palette.butterSoft.opacity(0.52),
            padding: EdgeInsets(top: 11, leading: 16, bottom: 10, trailing: 16),
            grainOpacity: 0.06,
            seed: 11
        ) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    Text(Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day().locale(Locale(identifier: app.languageCode))))
                        .font(PeelTypography.body(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    if todayCount > 0 {
                        Text(app.format("home.todayBadge", todayCount))
                            .font(PeelTypography.body(size: 11, weight: .bold))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(Palette.paperCream.opacity(0.88), in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 0.9)
                            )
                    }

                    Spacer(minLength: 28)
                }
                .frame(minHeight: 22)

                Text(app.format("home.dailyFishRemaining", app.commerce.remainingJournalFishToday()))
                    .font(PeelTypography.body(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(Palette.sageSoft.opacity(colorScheme == .dark ? 0.5 : 0.8), in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(Palette.waxSage.opacity(0.6), lineWidth: 0.8)
                    )

                // 7-day colorful penguin mood sticker stamp row (hero of the card)
                recentDaysMoodStrip

                // Stitched dashed separator
                GeometryReader { geo in
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 0.5))
                        path.addLine(to: CGPoint(x: geo.size.width, y: 0.5))
                    }
                    .stroke(Palette.stitchLine.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                .frame(height: 1)
                .accessibilityHidden(true)

                // Single-line daily prompt bar — always starts a fresh page seeded with this question
                HStack(alignment: .center, spacing: 6) {
                    Button {
                        PeelHaptics.soft(intensity: 0.55, quietMode: quietMode)
                        compose(selectedFolder, promptText)
                    } label: {
                        HStack(alignment: .center, spacing: 6) {
                            StationerySparkleIcon(style: .lavender, size: 15)

                            Text(promptText)
                                .font(PeelTypography.body(size: 13.5, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)

                            Spacer(minLength: 4)

                            HStack(spacing: 2.5) {
                                Text(app.text(actionKey))
                                    .font(PeelTypography.body(size: 12, weight: .bold))
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9.5, weight: .bold))
                            }
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Palette.lavenderSoft.opacity(colorScheme == .dark ? 0.62 : 0.92),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(Palette.lavender.opacity(0.58), lineWidth: 1)
                            )
                        }
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(StickerPressStyle())

                    if unlockedPromptKeys.count > 1 {
                        Button {
                            PeelHaptics.selection(quietMode: quietMode)
                            withAnimation(snappyMotion) {
                                promptOffset = (promptOffset + 1) % unlockedPromptKeys.count
                            }
                        } label: {
                            StationeryRefreshIcon(size: 13.5, tint: Palette.inkSecondary)
                                .stationeryCircleChrome(size: 28)
                                .frame(width: 34, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(StickerPressStyle())
                        .accessibilityLabel(app.text("home.promptShuffle"))
                    }
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            WashiTapeStrip(style: .sageGrid, width: 82, height: 20, rotationDegrees: 34)
                .offset(x: 10, y: 8)
                .allowsHitTesting(false)
        }
    }

    private var recentDaysMoodStrip: some View {
        let calendar = Calendar.current
        let locale = Locale(identifier: app.languageCode)
        let recordedByDay: [String: JournalEntry] = Dictionary(
            recorded.map { ($0.entryDateKey, $0) },
            uniquingKeysWith: { a, b in a.updatedAt >= b.updatedAt ? a : b }
        )
        let allByDay = Dictionary(grouping: journal, by: \.entryDateKey)
        let dropsByDay = Dictionary(grouping: standaloneJarRecords, by: \.dayKey)
        let dates = (0...6).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: Date()) }
        let tilts: [Double] = [-3.0, 2.5, -2.2, 3.0, -2.5, 2.0, 0.0]

        return HStack(spacing: 2) {
            ForEach(Array(dates.enumerated()), id: \.element) { index, date in
                let key = DateKeys.day(date, timeZone: .current)
                let stampedEntry = recordedByDay[key]
                let dayEntries = allByDay[key] ?? []
                let dayDrops = dropsByDay[key] ?? []
                let latestDrop = dayDrops.max { $0.createdAt < $1.createdAt }
                let resolvedMoodID: String? = {
                    switch (stampedEntry, latestDrop) {
                    case let (entry?, drop?):
                        return drop.createdAt > entry.updatedAt ? drop.stickerId : entry.moodStickerId
                    case let (entry?, nil):
                        return entry.moodStickerId
                    case let (nil, drop?):
                        return drop.stickerId
                    case (nil, nil):
                        return nil
                    }
                }()
                let dayCount = dayEntries.count
                let isToday = key == today
                let tilt = tilts[index % tilts.count]

                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    if dayCount >= 2 || (!dayDrops.isEmpty && dayCount >= 1) {
                        selectedStampDay = StampDaySelection(dateKey: key)
                    } else if let single = dayEntries.first {
                        open(single.id)
                    } else if !dayDrops.isEmpty {
                        selectedStampDay = StampDaySelection(dateKey: key)
                    } else if isToday {
                        compose(selectedFolder, nil)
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
                            if let resolvedMoodID {
                                StickerArtwork(
                                    name: resolvedMoodID,
                                    label: "",
                                    tint: Color(MoodCatalog.colorName(for: resolvedMoodID))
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

                            if dayCount >= 2 {
                                Text("\(dayCount)")
                                    .font(PeelTypography.fishDigits(size: 10, weight: .bold))
                                    .foregroundStyle(Palette.ink)
                                    .padding(.horizontal, 4.5)
                                    .frame(minWidth: 16, minHeight: 16)
                                    .background(Palette.paperCream, in: Capsule())
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(
                                                isToday ? Palette.coral : Palette.stitchLine.opacity(0.85),
                                                lineWidth: 1.1
                                            )
                                    )
                                    .shadow(color: Palette.shadow.opacity(0.14), radius: 1.5, y: 1)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                                    .offset(x: 4, y: 3)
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
                .accessibilityValue(
                    dayCount >= 2
                        ? app.format("home.dayEntriesCount", dayCount)
                        : app.text(resolvedMoodID != nil ? "home.dayRecorded" : "home.dayEmpty")
                )
            }
        }
    }

    // MARK: - Journal List / Timeline Section + Compact Single-Row Header Controls

    private var collectionHeaderRow: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    notebookTitleMenu
                    HStack(spacing: 6) {
                        collectionTrailingControls
                        Spacer(minLength: 0)
                    }
                }
            } else {
                HStack(alignment: .center, spacing: 6) {
                    notebookTitleMenu
                    Spacer(minLength: 6)
                    collectionTrailingControls
                }
            }
        }
    }

    private var notebookTitleMenu: some View {
        Menu {
            Button {
                PeelHaptics.selection(quietMode: quietMode)
                withAnimation(snappyMotion) {
                    folderID = nil
                }
            } label: {
                if folderID == nil {
                    Label(app.text("home.all"), systemImage: "checkmark")
                } else {
                    Text(app.text("home.all"))
                }
            }

            ForEach(folders) { folder in
                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    withAnimation(snappyMotion) {
                        folderID = folder.id
                    }
                } label: {
                    if folderID == folder.id {
                        Label(folder.name, systemImage: "checkmark")
                    } else {
                        Label(folder.name, systemImage: "book.closed")
                    }
                }
            }

            Divider()

            Button {
                PeelHaptics.selection(quietMode: quietMode)
                openNewFolderSheet()
            } label: {
                Label(app.text("home.newFolder"), systemImage: "folder.badge.plus")
            }

            if let folder = selectedFolder {
                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    openEditFolderSheet(folder)
                } label: {
                    Label(app.text("journal.folder.edit"), systemImage: "paintbrush")
                }

                Button(role: .destructive) {
                    PeelHaptics.selection(quietMode: quietMode)
                    pendingFolderDelete = folder
                } label: {
                    Label(app.text("folder.delete"), systemImage: "trash")
                }
            }
        } label: {
            HStack(spacing: 6) {
                if let folder = selectedFolder {
                    StickerArtwork(
                        name: folder.stickerAssetKey == "stk_folder_default" ? "stk_nav_journal" : folder.stickerAssetKey,
                        label: "",
                        tint: Color(NotebookCoverPalette.colorAsset(for: folder.colorToken))
                    )
                    .frame(width: 22, height: 22)
                }

                Text(currentNotebookTitle)
                    .font(PeelTypography.handwritten(size: 25, relativeTo: .title2, uiStyle: .title2, fallbackWeight: .bold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.8)

                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.top, 2)
                    .layoutPriority(1)
            }
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .accessibilityAddTraits(.isHeader)
    }

    private var collectionTrailingControls: some View {
        HStack(spacing: 4) {
            if !journal.isEmpty || isSearchFilterExpanded || hasActiveSearchOrFilters {
                searchFilterIconButton
            }

            if !journal.isEmpty {
                viewModeIconToggle
            }

            notebookMoreMenu
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var viewModeIconToggle: some View {
        HStack(spacing: 2) {
            viewModeToggleSegment(
                isTimeline: false,
                mode: .pages,
                accessibilityTitle: app.text("home.pagesTab")
            )
            viewModeToggleSegment(
                isTimeline: true,
                mode: .timeline,
                accessibilityTitle: app.text("journal.view.timeline")
            )
        }
        .padding(.horizontal, 3)
        .background {
            Capsule()
                .fill(Palette.elevated)
                .overlay(Capsule().strokeBorder(Palette.line.opacity(0.85), lineWidth: 0.9))
                .frame(height: 34)
        }
    }

    private func viewModeToggleSegment(
        isTimeline: Bool,
        mode: StationeryViewModeIcon.Mode,
        accessibilityTitle: String
    ) -> some View {
        let isSelected = isTimelineMode == isTimeline
        return Button {
            guard isTimelineMode != isTimeline else { return }
            PeelHaptics.selection(quietMode: quietMode)
            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                isTimelineMode = isTimeline
            }
        } label: {
            StationeryViewModeIcon(mode: mode, isSelected: isSelected, size: 15)
                .frame(width: 31, height: 28)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(Palette.paperCream)
                            .overlay(
                                Capsule()
                                    .inset(by: 0.8)
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: [Color.white.opacity(colorScheme == .dark ? 0.14 : 0.70), Color.clear],
                                            startPoint: .top,
                                            endPoint: .center
                                        ),
                                        lineWidth: 0.8
                                    )
                            )
                            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.58), lineWidth: 0.85))
                            .shadow(color: Palette.shadow.opacity(0.14), radius: 2.5, x: 0, y: 1.2)
                            .matchedGeometryEffect(id: "peel.home.viewMode.active", in: viewModeNamespace)
                    }
                }
                .frame(width: 32, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var notebookMoreMenu: some View {
        Menu {
            if !recorded.isEmpty {
                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    showReadingMode = true
                } label: {
                    Label(app.text("home.action.readingMode"), systemImage: "book.pages")
                }

                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    showNotebookExport = true
                } label: {
                    Label(app.text("home.action.export"), systemImage: "square.and.arrow.up")
                }

                Divider()
            }

            Button {
                PeelHaptics.selection(quietMode: quietMode)
                openNewFolderSheet()
            } label: {
                Label(app.text("home.newFolder"), systemImage: "folder.badge.plus")
            }

            if let folder = selectedFolder {
                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    openEditFolderSheet(folder)
                } label: {
                    Label(app.text("journal.folder.edit"), systemImage: "paintbrush")
                }
            }
        } label: {
            StationeryMoreDotsIcon(size: 16)
                .stationeryCircleChrome(size: 34)
                .frame(minWidth: 38, minHeight: 44)
                .contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .accessibilityLabel(app.text("editor.more"))
    }

    private var collection: some View {
        VStack(alignment: .leading, spacing: 8) {
            collectionHeaderRow

            if let folder = selectedFolder {
                selectedFolderStatusStrip(folder)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if isSearchFilterExpanded {
                searchFilterDrawer
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            } else if hasActiveSearchOrFilters {
                activeFilterSummaryRow
                    .transition(.opacity.combined(with: .move(edge: .top)))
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
                        actionTitle: folderID == nil ? app.text("home.empty.writeFirst") : app.text("home.newEntry"),
                        action: { compose(selectedFolder, nil) }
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

    private var searchFilterIconButton: some View {
        let isActive = hasActiveSearchOrFilters
        let circleFill: Color = {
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
            StationerySearchIcon(size: 15.5)
                .stationeryCircleChrome(size: 34, fill: circleFill, borderColor: borderColor)
                .overlay(alignment: .topTrailing) {
                    if isActive {
                        Text("\(activeSearchOrFilterCount)")
                            .font(PeelTypography.fishDigits(size: 10, weight: .bold))
                            .foregroundStyle(Palette.stickerWhite)
                            .padding(.horizontal, 4.5)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(Palette.coral, in: Capsule())
                            .overlay(Capsule().strokeBorder(Palette.canvas, lineWidth: 1.5))
                            .offset(x: 4, y: -4)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(minWidth: 38, minHeight: 44)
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

    // MARK: - Selected Notebook Helper & Compact Status Strip

    private func openNewFolderSheet() {
        folderName = ""
        folderColorToken = "sage"
        folderStickerKey = "stk_nav_journal"
        editingFolder = nil
        newFolder = true
    }

    private func openEditFolderSheet(_ folder: JournalFolder) {
        editingFolder = folder
        folderName = folder.name
        folderColorToken = folder.colorToken
        folderStickerKey = folder.stickerAssetKey
    }

    private func selectedFolderStatusStrip(_ folder: JournalFolder) -> some View {
        let folderEntries = recorded.filter { $0.folder?.id == folder.id }
        let photoCount = folderEntries.reduce(0) { $0 + ($1.attachments?.count ?? 0) }
        return HStack(spacing: 8) {
            Text(String(format: app.text("journal.folder.stats"), locale: Locale(identifier: app.languageCode), folderEntries.count, photoCount))
                .font(PeelTypography.fishDigits(size: 12, weight: .medium))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button {
                PeelHaptics.selection(quietMode: quietMode)
                openEditFolderSheet(folder)
            } label: {
                Image(systemName: "paintbrush")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(app.text("journal.folder.edit"))

            Button {
                PeelHaptics.selection(quietMode: quietMode)
                withAnimation(snappyMotion) {
                    folderID = nil
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(app.text("home.all"))
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .background {
            Capsule()
                .fill(Color(NotebookCoverPalette.colorAsset(for: folder.colorToken)).opacity(0.45))
                .overlay(
                    Capsule()
                        .strokeBorder(Palette.stitchLine.opacity(0.45), lineWidth: 0.85)
                )
                .frame(height: 34)
        }
    }

    // MARK: - Deckled Polaroid / Stationery Entry Card (Matches concept_02_home.jpg)

    private func polaroidEntryCard(_ entry: JournalEntry, customTap: (() -> Void)? = nil) -> some View {
        let photoImage: UIImage? = {
            guard let data = entry.attachments?.first?.thumbnailData else { return nil }
            return UIImage(data: data)
        }()
        let seedSource = entry.id.uuidString
        let stickerTilt = entryTiltDegrees(for: seedSource)
        let deckledSeed = abs(seedSource.unicodeScalars.reduce(5) { ($0 &* 31) &+ Int($1.value) }) % 97 + 3
        let cardShape = DeckledPaperShape(amplitude: 1.5, segmentLength: 14, seed: deckledSeed)

        return Button {
            PeelHaptics.soft(intensity: 0.55, quietMode: quietMode)
            if let customTap {
                customTap()
            } else {
                open(entry.id)
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 14) {
                    if let photoImage {
                        polaroidThumbnail(photoImage)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .center, spacing: 6) {
                            Text(formattedEntryTimestamp(entry))
                                .font(PeelTypography.body(size: 12, weight: .medium))
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)

                            if entry.isDraft {
                                Text(app.text("home.draft"))
                                    .font(PeelTypography.body(size: 10.5, weight: .bold))
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Palette.butterSoft, in: Capsule())
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(Palette.coral.opacity(0.75), lineWidth: 1)
                                    )
                            }
                        }

                        Text(entry.title.isEmpty ? app.text("editor.untitled") : entry.title)
                            .font(PeelTypography.handwritten(size: 20.5, relativeTo: .title3, uiStyle: .title3, fallbackWeight: .bold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(2)

                        if !entry.displayPreviewText.isEmpty {
                            Text(entry.displayPreviewText)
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

    private func formattedEntryTimestamp(_ entry: JournalEntry) -> String {
        let locale = Locale(identifier: app.languageCode)
        let timeText = entry.createdAt.formatted(.dateTime.hour().minute().locale(locale))
        if entry.entryDateKey == today {
            return "\(app.text("home.todayPrefix")) \(timeText)"
        }
        if (dayEntryCounts[entry.entryDateKey] ?? 0) > 1 {
            return "\(formattedEntryDate(entry.entryDateKey)) · \(timeText)"
        }
        return formattedEntryDate(entry.entryDateKey)
    }

    private func stampDaySheet(_ selection: StampDaySelection) -> some View {
        let dayEntries = journal.filter { $0.entryDateKey == selection.dateKey }
        let dayDrops = standaloneJarRecords.filter { $0.dayKey == selection.dateKey }
        let isTodaySheet = selection.dateKey == today

        return ZStack {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.055, seed: 89))
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 8) {
                    Text(formattedEntryDate(selection.dateKey))
                        .font(PeelTypography.sectionTitle)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)

                    if !dayEntries.isEmpty {
                        Text(app.format("home.dayEntriesCount", dayEntries.count))
                            .font(PeelTypography.body(size: 12, weight: .bold))
                            .foregroundStyle(Palette.inkSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Palette.paperCream, in: Capsule())
                            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 1))
                    }

                    Spacer(minLength: 8)

                    if isTodaySheet {
                        Button {
                            PeelHaptics.soft(intensity: 0.55, quietMode: quietMode)
                            let folder = selectedFolder
                            deferredStampSheetAction = { compose(folder, nil) }
                            selectedStampDay = nil
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus")
                                    .font(.system(size: 11, weight: .bold))
                                Text(app.text(dayEntries.isEmpty ? "home.promptWrite" : "home.promptWriteAnother"))
                                    .font(PeelTypography.body(size: 12.5, weight: .bold))
                            }
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 34)
                            .background(Palette.lavenderSoft, in: Capsule())
                            .overlay(Capsule().strokeBorder(Palette.lavender.opacity(0.6), lineWidth: 1))
                        }
                        .buttonStyle(StickerPressStyle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)

                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if !dayDrops.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(app.text("cal.daySheet.moodDrops"))
                                        .font(PeelTypography.cardTitle)
                                        .foregroundStyle(Palette.inkSecondary)
                                    Spacer()
                                    Button(app.text("journal.checkin.viewJar")) {
                                        deferredStampSheetAction = {
                                            app.deepLinkSheet = "moodjar"
                                            showCalendar()
                                        }
                                        selectedStampDay = nil
                                    }
                                    .font(PeelTypography.body(size: 13, weight: .semibold))
                                    .foregroundStyle(Palette.lavender)
                                }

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
                            }
                            .padding(.bottom, dayEntries.isEmpty ? 0 : 4)
                        }

                        ForEach(dayEntries) { entry in
                            polaroidEntryCard(entry) {
                                let targetID = entry.id
                                deferredStampSheetAction = { open(targetID) }
                                selectedStampDay = nil
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 28)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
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
