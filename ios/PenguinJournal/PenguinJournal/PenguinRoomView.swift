import PenguinCore
import SwiftData
import SwiftUI
import UIKit

enum PenguinOutfit: String, CaseIterable, Identifiable {
    case classic, scarf, bow, star

    var id: Self { self }
    var titleKey: String { "outfit." + rawValue }

    var requiredMeals: Int {
        switch self {
        case .classic: 0
        case .scarf: 1
        case .bow: 3
        case .star: 7
        }
    }
}

private enum CottageDoorTab: Hashable {
    case mailbox
    case friends
}

struct PenguinRoomView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Query(sort: \JournalEntry.entryDateKey, order: .reverse) private var entries: [JournalEntry]
    @Query(sort: \StickerJarRecord.createdAt, order: .reverse) private var jarRecords: [StickerJarRecord]

    var showMarket: (() -> Void)? = nil

    @State private var showDecor = false
    @State private var showWorldMap = false
    @State private var showEvent = false
    @State private var showDoorHub = false
    @State private var doorHubInitialTab: CottageDoorTab = .mailbox
    @State private var showFeed = false
    @State private var showWardrobe = false
    @State private var showProfileSheet = false
    @State private var showMoodJar = false
    @State private var openEntry: OpenEntry?
    @State private var visitingFriendSheet: FriendSummary?

    // Living Pip speech, floating numerical feedback & eating flight reaction state
    @State private var customSpeechLine: String?
    @State private var speechResetTask: Task<Void, Never>?
    @State private var eatingAnimState: PenguinAnimState?
    @State private var eatingResetTask: Task<Void, Never>?
    @State private var floatingFeedback: CottageFloatingFeedback?
    @State private var feedbackResetTask: Task<Void, Never>?
    @State private var isInlineFeeding = false
    @State private var lastRubPetRewardAt: Date = .distantPast
    @State private var shortfallContext: FishShortfallContext?
    @State private var levelUpGiftContext: LevelUpGiftContext?
    @State private var levelUpScheduleTask: Task<Void, Never>?
    @State private var hasPlayedEnergizedGreeting = false
    @State private var minuteRefreshTick = 0

    // Friends, Mailbox & Active Seasonal Event state
    @State private var friendsService = FriendsService()
    @State private var hasUnreadMail = false
    @State private var hasActiveFestival = false

    private var isAnyModalPresented: Bool {
        showDecor
            || showWorldMap
            || showEvent
            || showDoorHub
            || showWardrobe
            || showProfileSheet
            || showMoodJar
            || shortfallContext != nil
            || levelUpGiftContext != nil
            || visitingFriendSheet != nil
            || openEntry != nil
            || app.editorOpen
            || app.showPaywall
            || app.showShop
            || app.showSettings
            || app.showLedger
    }

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var effectiveRoomLayout: PenguinRoomLayout {
        app.penguin.state.room
    }

    private var isAuroraWallActive: Bool {
        effectiveRoomLayout.wallpaper == "decor_wallpaper_aurora"
    }

    private var latestMoodStickerID: String? {
        let latestEntry = entries.first(where: { $0.isRecorded })
        let latestDrop = jarRecords.first(where: { $0.entryId == nil })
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

    private var currentMonthKey: String {
        DateKeys.month(fromDayKey: DateKeys.day(Date(), timeZone: .current))
    }

    private var currentMonthEntries: [JournalEntry] {
        entries.filter { $0.isRecorded && DateKeys.month(fromDayKey: $0.entryDateKey) == currentMonthKey }
    }

    private var recentMonthMoodIDs: [String] {
        let standaloneDrops = jarRecords
            .filter { $0.entryId == nil && $0.monthKey == currentMonthKey }
            .map(\.stickerId)
        return standaloneDrops + currentMonthEntries.map(\.moodStickerId)
    }

    private var atmosphere: WorldAtmosphere {
        WorldAtmosphere.current(date: Date(), latestMoodStickerID: latestMoodStickerID)
    }

    private var progress: PenguinLevelProgress {
        app.penguin.levelProgress
    }

    private var fullnessTier: PenguinFullnessTier {
        app.penguin.currentFullnessTier
    }

    private var isHungry: Bool {
        fullnessTier == .hungry
    }

    private var feedCharmBadgeColor: Color? {
        if fullnessTier == .hungry { return Palette.coral }
        if progress.isCloseToLevelUp { return Palette.lavender }
        if fullnessTier == .peckish { return Palette.fish }
        return nil
    }

    private var hasReadyPostcard: Bool {
        if let adv = app.penguin.state.adventure {
            return AdventureEngine.isReadyToClaim(adventure: adv)
        }
        return false
    }

    private var visitingFriend: FriendSummary? {
        friendsService.snapshot.friends.first(where: { $0.receivedGreetingToday })
    }

    private var activeSpeechLine: String {
        if let customSpeechLine { return customSpeechLine }
        if let adventure = app.penguin.state.adventure, !adventure.claimed {
            return app.text("cottage.speech.adventure")
        }
        switch fullnessTier {
        case .hungry:
            return app.text("cottage.speech.hungry")
        case .peckish:
            return app.text("cottage.speech.peckish")
        case .energized:
            if progress.isCloseToLevelUp {
                return app.text("cottage.speech.nearLevelUp")
            }
            return app.text("cottage.speech.energized")
        case .cozy:
            if progress.isCloseToLevelUp {
                return app.text("cottage.speech.nearLevelUp")
            }
            if progress.stage == .explorer {
                return app.text("cottage.speech.stageExplorer")
            } else if progress.stage == .junior && atmosphere.phase == .afternoon {
                return app.text("cottage.speech.stageJunior")
            }
            switch atmosphere.weather {
            case .aurora:
                return app.text("cottage.speech.aurora")
            case .snow:
                return app.text("cottage.speech.snow")
            default:
                switch atmosphere.phase {
                case .night: return app.text("cottage.speech.aurora")
                case .evening: return app.text("cottage.speech.evening")
                case .dawn: return app.text("cottage.speech.dawn")
                case .morning, .afternoon: return app.text("cottage.speech.morning")
                }
            }
        }
    }

    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    var body: some View {
        let _ = minuteRefreshTick
        GeometryReader { geo in
            let safeTop = geo.safeAreaInsets.top
            let isCompactWidth = geo.size.width < 390
            let headerTopPadding: CGFloat = isPad ? max(38, 48 - safeTop) : 6
            let totalH = geo.size.height + safeTop
            let trayBlockH: CGFloat = showFeed ? 244 : 136
            let sceneH = max(320, totalH - trayBlockH + 24)

            ZStack(alignment: .bottom) {
                // Full-bleed layered painted cottage interior extending behind status bar
                RoomSceneView(
                    latestMoodStickerID: latestMoodStickerID,
                    recentMonthMoodIDs: recentMonthMoodIDs,
                    overrideAnimState: eatingAnimState,
                    speechLine: activeSpeechLine,
                    floatingFeedback: floatingFeedback,
                    visitingFriend: visitingFriend,
                    hasUnreadMail: hasUnreadMail,
                    topContentInset: safeTop + headerTopPadding + 122,
                    isOccluded: isAnyModalPresented,
                    onPet: handlePipPet,
                    onPetTick: handlePipPetTick,
                    onDrop: handlePipDrop,
                    onLampTap: handleLampTap,
                    onOpenMoodJar: { showMoodJar = true },
                    onOpenCompose: openTodayCompose,
                    onOpenDoor: { showDoorHub = true },
                    onOpenWorldMap: { showWorldMap = true },
                    onOpenFeed: { toggleInlineFeedDrawer(true) },
                    onVisitFriend: { visitingFriendSheet = $0 }
                )
                .frame(width: geo.size.width, height: sceneH)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea(edges: .top)

                // Top translucent cottage header + always-visible dual-progress companion card
                topHeaderBar(isCompactWidth: isCompactWidth)
                    .padding(.top, headerTopPadding)
                    .padding(.horizontal, isCompactWidth ? 14 : 20)
                    .frame(maxHeight: .infinity, alignment: .top)

                // Bottom inline feed drawer OR rounded cream stationery charm apron
                if showFeed {
                    CottageInlineFeedDrawer(
                        isFeeding: isInlineFeeding,
                        onClose: { toggleInlineFeedDrawer(false) },
                        onFeedShopItem: { item, anchor in
                            feedShopItemInline(item, sourceAnchor: anchor)
                        },
                        onClaimFreeTreat: { anchor in
                            claimDailyFreeTreatInline(sourceAnchor: anchor)
                        },
                        onShortfall: { ctx in
                            shortfallContext = ctx
                        }
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(12)
                } else {
                    bottomCharmApron
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(
                PeelMotion.animation(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode),
                value: showFeed
            )
        }
        .onAppear {
            consumeCottageDeepLinkSheet()
            playEnergizedGreetingIfNeeded()
            presentPendingLevelUpGiftIfNeeded(delayMs: 420)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { break }
                minuteRefreshTick &+= 1
            }
        }
        .task(id: app.languageCode) {
            consumeCottageDeepLinkSheet()
            autoEquipNewGachaKeepsakeIfNeeded()
            await refreshMailUnreadBadge()
            await refreshActiveFestivalState()
            await friendsService.refresh(commerce: app.commerce, language: app.languageCode)
        }
        .onChange(of: app.commerce.snapshot) { _, _ in
            autoEquipNewGachaKeepsakeIfNeeded()
        }
        .onChange(of: app.penguin.levelProgress.level) { _, _ in
            presentPendingLevelUpGiftIfNeeded(delayMs: 550)
        }
        .onChange(of: isAnyModalPresented) { _, presented in
            if !presented {
                presentPendingLevelUpGiftIfNeeded(delayMs: 380)
            }
        }
        .onChange(of: app.deepLinkSheet) { _, _ in
            consumeCottageDeepLinkSheet()
        }
        .onDisappear {
            speechResetTask?.cancel()
            eatingResetTask?.cancel()
            feedbackResetTask?.cancel()
            levelUpScheduleTask?.cancel()
        }
        .sheet(isPresented: $showProfileSheet) {
            PenguinCottageProfileSheet(
                hasActiveFestival: hasActiveFestival,
                onOpenFeed: { toggleInlineFeedDrawer(true) },
                onOpenWardrobe: { showWardrobe = true },
                onOpenShop: { showMarket?() },
                onOpenEvent: { showEvent = true }
            )
        }
        .sheet(isPresented: $showDecor) {
            RoomDecorSheet()
        }
        .sheet(isPresented: $showWorldMap) {
            WorldMapSheet()
        }
        .sheet(isPresented: $showEvent) {
            SeasonalEventSheet()
        }
        .sheet(isPresented: $showDoorHub, onDismiss: {
            Task {
                await refreshMailUnreadBadge()
                await friendsService.refresh(commerce: app.commerce, language: app.languageCode)
            }
        }) {
            CottageDoorHubSheet(friendsService: friendsService, initialTab: doorHubInitialTab)
        }
        .sheet(isPresented: $showMoodJar, onDismiss: {
            TopOnInterstitialAdManager.shared.showIfReady(scenario: "mood_jar_close", isPro: app.commerce.isPro)
        }) {
            StickerJarView(monthKey: currentMonthKey, entries: currentMonthEntries) { entryID in
                showMoodJar = false
                openEntry = OpenEntry(id: entryID)
            }
        }
        .sheet(item: $shortfallContext) { ctx in
            FishShortfallReplenishSheet(context: ctx) {
                toggleInlineFeedDrawer(false)
                openTodayCompose()
            }
        }
        .sheet(item: $levelUpGiftContext, onDismiss: {
            presentPendingLevelUpGiftIfNeeded(delayMs: 360)
        }) { ctx in
            PenguinLevelUpGiftSheet(context: ctx)
        }
        .sheet(isPresented: $showWardrobe) {
            PenguinWardrobeSheet()
        }
        .sheet(item: $visitingFriendSheet) { friend in
            FriendCottageVisitSheet(friend: friend)
        }
        .fullScreenCover(item: $openEntry, onDismiss: { app.reconcileCloudSync() }) { route in
            EditorScreen(entryID: route.id, initialStickerKey: route.stickerKey)
        }
    }

    private func consumeCottageDeepLinkSheet() {
        guard let target = app.deepLinkSheet else { return }
        switch target {
        case "feed":
            app.deepLinkSheet = nil; toggleInlineFeedDrawer(true)
        case "wardrobe":
            app.deepLinkSheet = nil; showWardrobe = true
        case "decor":
            app.deepLinkSheet = nil; showDecor = true
        case "worldmap":
            app.deepLinkSheet = nil; showWorldMap = true
        case "event":
            app.deepLinkSheet = nil; showEvent = true
        case "door", "mailbox":
            app.deepLinkSheet = nil; doorHubInitialTab = .mailbox; showDoorHub = true
        case "friends":
            app.deepLinkSheet = nil; doorHubInitialTab = .friends; showDoorHub = true
        case "profile":
            app.deepLinkSheet = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                showProfileSheet = true
            }
        default:
            break
        }
    }

    // MARK: - Top Translucent Header Bar (Matches concept_01_cottage.jpg)

    private func topHeaderBar(isCompactWidth: Bool) -> some View {
        let useLightTitle = isAuroraWallActive || colorScheme == .dark

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: isCompactWidth ? 6 : 10) {
                Text(app.format("cottage.title", app.penguin.displayName))
                    .font(PeelTypography.displayTitle)
                    .foregroundStyle(useLightTitle ? Color(red: 0.98, green: 0.95, blue: 0.90) : Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.54)
                    .allowsTightening(true)
                    .shadow(
                        color: useLightTitle ? Color.black.opacity(0.58) : Palette.paperCream.opacity(0.88),
                        radius: useLightTitle ? 5 : 4,
                        y: 1
                    )
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: 6)

                FishChip(amount: app.commerce.balance) { app.showLedger = true }
                    .fixedSize()
            }

            CottageCompanionStatusCard(isCompactWidth: isCompactWidth) {
                showProfileSheet = true
            }

            if hasActiveFestival && !showFeed {
                HStack {
                    Spacer(minLength: 4)
                    compactWallBadge(
                        assetName: "stk_ui_event_lantern",
                        label: app.text("world.cottage.event"),
                        compact: isCompactWidth
                    ) {
                        showEvent = true
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
    }

    private func compactWallBadge(assetName: String, label: String, compact: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            PeelHaptics.soft(intensity: 0.55, quietMode: quietMode)
            action()
        } label: {
            HStack(spacing: 5) {
                StickerArtwork(name: assetName, label: "", tint: Palette.butterSoft)
                    .frame(width: compact ? 20 : 22, height: compact ? 20 : 22)
                    .shadow(color: Palette.shadow.opacity(0.18), radius: 1.8, x: 0, y: 1)
                Text(label)
                    .font(PeelTypography.body(size: compact ? 11.5 : 12.0, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.leading, compact ? 7 : 8)
            .padding(.trailing, compact ? 10 : 11)
            .padding(.vertical, 5)
            .background {
                ZStack {
                    Capsule().fill(Palette.paperCream.opacity(0.95))
                    Capsule().fill(Palette.butterSoft.opacity(colorScheme == .dark ? 0.16 : 0.42))
                }
            }
            .overlay(
                Capsule()
                    .inset(by: 1)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(colorScheme == .dark ? 0.16 : 0.72), Color.clear],
                            startPoint: .top,
                            endPoint: .center
                        ),
                        lineWidth: 0.9
                    )
            )
            .overlay(Capsule().strokeBorder(Palette.fish.opacity(0.55), lineWidth: 1))
            .shadow(color: Palette.shadow.opacity(colorScheme == .dark ? 0.34 : 0.16), radius: 5, x: 0, y: 2)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
    }

    // MARK: - Bottom Tactile Charm Tray (Matches concept_01_cottage.jpg)

    private var bottomCharmApron: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                charmButton(
                    assetName: "stk_ui_feed_bowl",
                    title: app.text("cottage.charm.feed"),
                    badgeColor: feedCharmBadgeColor,
                    flightAnchorID: .custom("cottage.feedCharm")
                ) {
                    toggleInlineFeedDrawer(true)
                }

                charmButton(
                    assetName: "stk_ui_dress_scarf",
                    title: app.text("cottage.charm.dressUp")
                ) {
                    showWardrobe = true
                }

                charmButton(
                    assetName: "stk_ui_decor_chair",
                    title: app.text("cottage.charm.decorate")
                ) {
                    showDecor = true
                }

                charmButton(
                    assetName: "stk_ui_world_map",
                    title: app.text("cottage.charm.worldMap"),
                    badgeColor: hasReadyPostcard ? Palette.fish : nil
                ) {
                    showWorldMap = true
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Palette.butterSoft.opacity(0.58))
                    PaperGrainOverlay(opacity: 0.045, seed: 57)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Palette.stitchLine.opacity(0.5), lineWidth: 1)
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 6)
        }
        .frame(maxWidth: .infinity)
        .background {
            UnevenRoundedRectangle(
                topLeadingRadius: 26,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 26,
                style: .continuous
            )
            .fill(Palette.canvas)
            .overlay(
                PaperGrainOverlay(opacity: 0.04, seed: 61)
                    .clipShape(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 26,
                            bottomLeadingRadius: 0,
                            bottomTrailingRadius: 0,
                            topTrailingRadius: 26,
                            style: .continuous
                        )
                    )
            )
            .shadow(color: Palette.shadow.opacity(0.14), radius: 10, y: -3)
        }
    }

    private func charmButton(
        assetName: String,
        title: String,
        badgeColor: Color? = nil,
        flightAnchorID: FlightAnchorID? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            PeelHaptics.soft(intensity: 0.65, quietMode: quietMode)
            action()
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    StickerArtwork(name: assetName, label: title, tint: Palette.paperCream)
                        .frame(width: 56, height: 56)
                        .shadow(color: Palette.shadow.opacity(0.14), radius: 4, y: 2)

                    if let badgeColor {
                        Circle()
                            .fill(badgeColor)
                            .overlay(Circle().strokeBorder(Palette.paperCream, lineWidth: 1.8))
                            .frame(width: 11, height: 11)
                            .offset(x: 2, y: -1)
                    }
                }

                Text(title)
                    .font(PeelTypography.body(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.52)
                    .allowsTightening(true)
            }
            .frame(maxWidth: .infinity, minHeight: 82)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .modifier(OptionalFlightAnchorModifier(anchorID: flightAnchorID))
        .accessibilityLabel(title)
    }

    // MARK: - Interactions & Feeding Flight Animation

    private func toggleInlineFeedDrawer(_ open: Bool) {
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
            showFeed = open
        }
    }

    private func playEnergizedGreetingIfNeeded() {
        guard !hasPlayedEnergizedGreeting,
              !quietMode,
              !reduceMotion,
              (fullnessTier == .energized || progress.stage != .chick) else { return }
        hasPlayedEnergizedGreeting = true
        eatingResetTask?.cancel()
        eatingAnimState = .waving
        eatingResetTask = Task {
            try? await Task.sleep(for: .milliseconds(1300))
            guard !Task.isCancelled else { return }
            PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                eatingAnimState = nil
            }
        }
    }

    private func handlePipPet() {
        applyPetAndShowFeedback()
    }

    private func handlePipPetTick() {
        let now = Date()
        guard now.timeIntervalSince(lastRubPetRewardAt) >= 1.25 else { return }
        lastRubPetRewardAt = now
        applyPetAndShowFeedback()
    }

    private func applyPetAndShowFeedback() {
        let result = app.penguin.petWithFeedback()
        if result.gainedXP > 0 {
            let countClamped = min(result.petCountToday, result.maxDailyCount)
            let pillText = result.isEnergizedBonus
                ? app.format("penguin.pet.gainEnergized", result.gainedXP, countClamped, result.maxDailyCount)
                : app.format("penguin.pet.gainNormal", result.gainedXP, countClamped, result.maxDailyCount)
            showFloatingFeedback(
                CottageFloatingFeedback(text: pillText, isGolden: result.isEnergizedBonus),
                duration: 1.9
            )
            switch fullnessTier {
            case .hungry:
                showTemporarySpeech(app.text("cottage.speech.hungry"), duration: 2.8)
            case .peckish:
                showTemporarySpeech(app.text("cottage.speech.peckishPetted"), duration: 2.8)
            case .cozy, .energized:
                showTemporarySpeech(app.text("cottage.speech.petted"), duration: 2.6)
            }
            if let level = result.leveledUpTo {
                scheduleLevelUpGift(level: app.penguin.nextPendingGiftLevel ?? level, delayMs: 550)
            }
        } else {
            showFloatingFeedback(
                CottageFloatingFeedback(
                    text: app.format("penguin.pet.capFeedNudge", result.maxDailyCount, result.maxDailyCount),
                    isGolden: false,
                    isInteractiveFeedNudge: !showFeed
                ),
                duration: 2.8
            )
            showTemporarySpeech(
                app.text(fullnessTier == .hungry ? "cottage.speech.hungry" : "cottage.speech.petCapReached"),
                duration: 2.8
            )
        }
    }

    private func handlePipDrop() {
        showTemporarySpeech(app.text("cottage.speech.dropped"), duration: 2.4)
    }

    private func handleLampTap() {
        showTemporarySpeech(app.text("cottage.speech.lampToggle"), duration: 2.6)
    }

    private func showFloatingFeedback(_ feedback: CottageFloatingFeedback, duration: Double) {
        feedbackResetTask?.cancel()
        PeelMotion.run(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: true) {
            floatingFeedback = feedback
        }
        feedbackResetTask = Task {
            try? await Task.sleep(for: .milliseconds(Int(duration * 1000)))
            guard !Task.isCancelled else { return }
            PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: true) {
                floatingFeedback = nil
            }
        }
    }

    private func showTemporarySpeech(_ text: String, duration: Double) {
        speechResetTask?.cancel()
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
            customSpeechLine = text
        }
        speechResetTask = Task {
            try? await Task.sleep(for: .milliseconds(Int(duration * 1000)))
            guard !Task.isCancelled else { return }
            PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                customSpeechLine = nil
            }
        }
    }

    private func feedShopItemInline(_ item: ShopItem, sourceAnchor: FlightAnchorID) {
        guard !isInlineFeeding else { return }
        isInlineFeeding = true
        Task {
            if let result = await app.penguin.feed(item: item) {
                launchInlineFeedingFlight(
                    assetKey: item.assetKey,
                    sourceAnchor: sourceAnchor,
                    result: result
                )
            } else {
                let quote = app.commerce.quote(for: item, quantity: 1)
                if quote.block == .insufficientFish || app.commerce.balance < quote.totalPrice {
                    let diff = max(1, quote.totalPrice - app.commerce.balance)
                    shortfallContext = FishShortfallContext(
                        itemTitle: item.title(language: app.languageCode),
                        shortfall: diff
                    )
                }
            }
            isInlineFeeding = false
        }
    }

    private func claimDailyFreeTreatInline(sourceAnchor: FlightAnchorID) {
        guard !isInlineFeeding, !RewardedAdService.shared.isPresenting else { return }
        Task {
            let outcome = await RewardedAdService.shared.requestReward(
                for: .dailyFreeTreat,
                isPro: app.commerce.isPro,
                userID: app.commerce.currentUserId
            )
            guard case .rewarded = outcome else { return }
            let treatXP = RewardedAdPlacement.freeTreatAffectionGain(isPro: app.commerce.isPro)
            let result = app.penguin.feedDailyBonusTreat(
                hungerGain: RewardedAdPlacement.freeTreatHungerGain,
                affectionGain: treatXP
            )
            launchInlineFeedingFlight(
                assetKey: "stk_deco_coral_heart",
                sourceAnchor: sourceAnchor,
                result: result
            )
        }
    }

    private func launchInlineFeedingFlight(
        assetKey: String,
        sourceAnchor: FlightAnchorID,
        result: PenguinFeedResult
    ) {
        let flightAsset = UIImage(named: assetKey) != nil
            ? assetKey
            : UIStickerAsset.badgeFishCoin.rawValue

        let arriveHandler: () -> Void = {
            let pillText: String
            if result.wasAlreadyFull {
                pillText = app.format("penguin.feed.fullBellyGain", result.affectionGain)
            } else {
                pillText = "+\(result.hungerGainApplied) \(app.text("penguin.hunger.short")) · +\(result.affectionGain) XP"
            }
            PeelMotion.run(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode) {
                eatingAnimState = .eating
            }
            showFloatingFeedback(
                CottageFloatingFeedback(
                    text: pillText,
                    isGolden: app.penguin.currentFullnessTier == .energized
                ),
                duration: 2.1
            )
            showTemporarySpeech(app.text(result.lineKey), duration: 3.2)
            SoundPlayer.shared.playSFX(.snackCrunch, quietMode: quietMode)
            PeelHaptics.celebrate(quietMode: quietMode)

            if let level = result.leveledUpTo {
                scheduleLevelUpGift(level: app.penguin.nextPendingGiftLevel ?? level, delayMs: 850)
            }

            eatingResetTask?.cancel()
            eatingResetTask = Task {
                try? await Task.sleep(for: .milliseconds(1900))
                guard !Task.isCancelled else { return }
                PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                    eatingAnimState = .happyBounce
                }
                SoundPlayer.shared.playSFX(.penguinChirp, quietMode: quietMode)
                try? await Task.sleep(for: .milliseconds(850))
                guard !Task.isCancelled else { return }
                PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                    eatingAnimState = nil
                }
            }
        }

        app.flights.launchSticker(
            asset: flightAsset,
            from: sourceAnchor,
            to: .penguinMouth,
            size: 40,
            onArrive: arriveHandler
        )
    }

    private func scheduleLevelUpGift(level: Int, delayMs: Int) {
        levelUpScheduleTask?.cancel()
        levelUpScheduleTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled, !isAnyModalPresented else { return }
            let target = app.penguin.nextPendingGiftLevel ?? level
            SoundPlayer.shared.playSFX(.fishChime, quietMode: quietMode)
            levelUpGiftContext = LevelUpGiftContext(level: target)
        }
    }

    private func presentPendingLevelUpGiftIfNeeded(delayMs: Int) {
        guard !isAnyModalPresented, let pending = app.penguin.nextPendingGiftLevel else { return }
        scheduleLevelUpGift(level: pending, delayMs: delayMs)
    }

    private func openTodayCompose() {
        let today = DateKeys.day(Date(), timeZone: .current)
        if let existing = entries.first(where: { !$0.isDeletedSoft && $0.entryDateKey == today }) {
            openEntry = OpenEntry(id: existing.id)
        } else {
            let id = JournalStore.createToday(in: app.journalContainer.mainContext, folder: nil)
            openEntry = OpenEntry(id: id)
        }
    }

    private func refreshMailUnreadBadge() async {
        guard app.commerce.remote != nil else {
            hasUnreadMail = false
            return
        }
        try? await app.commerce.ensureAuthenticatedSession()
        let letters = await MailboxService.fetchLetters(
            remote: app.commerce.remote,
            language: app.languageCode,
            accessToken: app.commerce.accessToken
        )
        let read = MailboxService.readIDs(userID: app.commerce.currentUserId)
        hasUnreadMail = letters.contains { !read.contains($0.id) }
    }

    private func autoEquipNewGachaKeepsakeIfNeeded() {
        let keepsakeIDs = app.commerce.items
            .filter { ($0.id.hasPrefix("gacha_") || $0.id == ProPerks.monthlyGiftItemID || $0.id == "item_aurora_snow_charm") && RoomLayoutHelper.slot(for: $0) == .keepsake }
            .map(\.id)
        let uid = app.commerce.currentUserId
        let seenKey = uid.isEmpty ? "peel.cottage.seenKeepsakeIDs" : "peel.cottage.seenKeepsakeIDs.\(uid)"
        var seen = Set(UserDefaults.standard.stringArray(forKey: seenKey) ?? [])
        let ownedKeepsakes = keepsakeIDs.filter { app.commerce.quantity(of: $0) > 0 }
        guard !ownedKeepsakes.isEmpty else { return }

        let newlyWon = ownedKeepsakes.filter { !seen.contains($0) }
        guard !newlyWon.isEmpty else { return }

        seen.formUnion(newlyWon)
        UserDefaults.standard.set(Array(seen), forKey: seenKey)

        if (app.penguin.state.room.slots["keepsake"] ?? "").isEmpty, let firstNew = newlyWon.first {
            app.penguin.state.room.slots["keepsake"] = firstNew
            app.penguin.save()
        }
    }

    private func refreshActiveFestivalState() async {
        guard let remote = app.commerce.remote else {
            hasActiveFestival = true
            return
        }
        try? await app.commerce.ensureAuthenticatedSession()
        let baseStr = remote.baseURL.absoluteString.hasSuffix("/")
            ? remote.baseURL.absoluteString
            : remote.baseURL.absoluteString + "/"
        guard var components = URLComponents(string: baseStr + "rest/v1/seasonal_events") else {
            hasActiveFestival = true
            return
        }
        components.queryItems = [
            URLQueryItem(name: "select", value: "id,slug,title_i18n,description_i18n,available_from,available_until,tiers,badge_asset_key"),
            URLQueryItem(name: "is_active", value: "eq.true"),
            URLQueryItem(name: "order", value: "available_from.desc"),
            URLQueryItem(name: "limit", value: "5")
        ]
        guard let url = components.url else {
            hasActiveFestival = true
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.assumesHTTP3Capable = false
        req.setValue(remote.anonKey, forHTTPHeaderField: "apikey")
        let bearer = app.commerce.accessToken.isEmpty ? remote.anonKey : app.commerce.accessToken
        req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await CommerceService.performNetworkData(for: req, idempotent: true)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                hasActiveFestival = true
                return
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .custom { dec in
                let raw = try dec.singleValueContainer().decode(String.self)
                let iso = ISO8601DateFormatter()
                iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let d = iso.date(from: raw) { return d }
                iso.formatOptions = [.withInternetDateTime]
                if let d = iso.date(from: raw) { return d }
                throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "Invalid date"))
            }
            let events = try decoder.decode([SeasonalEvent].self, from: data)
            hasActiveFestival = events.contains(where: { $0.isActive() }) || SeasonalEventEngine.defaultActiveEvent().isActive()
        } catch {
            hasActiveFestival = true
        }
    }
}

// MARK: - Optional Flight Anchor Modifier

private struct OptionalFlightAnchorModifier: ViewModifier {
    let anchorID: FlightAnchorID?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let anchorID {
            content.flightAnchor(anchorID)
        } else {
            content
        }
    }
}

// MARK: - CottageDoorHubSheet (Mailbox + Friends Reachable from Cottage Door)

private struct CottageDoorHubSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    let friendsService: FriendsService
    var initialTab: CottageDoorTab = .mailbox

    @State private var selectedTab: CottageDoorTab = .mailbox
    @State private var letters: [MailboxLetter] = []
    @State private var readIDs: Set<String> = []
    @State private var loadingLetters = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                WashiSegmentBar(
                    selection: $selectedTab,
                    items: [
                        WashiSegmentItem(value: .mailbox, title: app.text("cottage.door.mailbox")),
                        WashiSegmentItem(value: .friends, title: app.text("cottage.door.friends"))
                    ],
                    style: .paperPill,
                    quietMode: app.penguin.state.quietMode
                )
                .padding(.horizontal, 20)
                .padding(.vertical, 10)

                if selectedTab == .mailbox {
                    mailboxContent
                } else {
                    FriendsView(externalService: friendsService)
                }
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("cottage.door.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .onAppear {
                selectedTab = initialTab
            }
            .task {
                let uid = app.commerce.currentUserId
                readIDs = MailboxService.readIDs(userID: uid)
                loadingLetters = true
                if app.commerce.remote != nil {
                    try? await app.commerce.ensureAuthenticatedSession()
                }
                letters = await MailboxService.fetchLetters(
                    remote: app.commerce.remote,
                    language: app.languageCode,
                    accessToken: app.commerce.accessToken
                )
                loadingLetters = false
            }
        }
    }

    private var mailboxContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if letters.isEmpty && !loadingLetters {
                    DeckledPaperCard(
                        fill: Palette.paperCream,
                        padding: EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12),
                        seed: 19
                    ) {
                        EmptyStage(
                            asset: .emptyJournal,
                            title: app.text("world.mailbox.title"),
                            bodyText: app.text("world.mailbox.empty")
                        )
                    }
                } else {
                    ForEach(Array(letters.enumerated()), id: \.element.id) { idx, letter in
                        letterCard(letter, index: idx)
                    }
                }
            }
            .padding(20)
        }
    }

    private func formattedLetterDate(_ date: Date) -> String {
        date.formatted(
            .dateTime.year().month(.wide).day()
                .locale(Locale(identifier: app.languageCode))
        )
    }

    private func letterCard(_ letter: MailboxLetter, index: Int) -> some View {
        let isRead = readIDs.contains(letter.id)
        let quietMode = app.penguin.state.quietMode
        let tapeStyles: [WashiTapeStyle] = [.coral, .lavender, .sageGrid]
        let hasGift = letter.giftFish > 0 || !(letter.giftItemID?.isEmpty ?? true)
        let giftItem = letter.giftItemID.flatMap { id in app.commerce.items.first(where: { $0.id == id }) }

        return DeckledPaperCard(
            fill: isRead ? Palette.paperCream : Palette.butterSoft.opacity(0.65),
            padding: EdgeInsets(top: 20, leading: 16, bottom: 16, trailing: 16),
            seed: abs(letter.id.hashValue % 97) + 1
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if !isRead {
                        Circle()
                            .fill(Palette.coral)
                            .frame(width: 8, height: 8)
                    }
                    Text(letter.title)
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: 8)
                    Text(formattedLetterDate(letter.createdAt))
                        .font(PeelTypography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }

                Text(letter.body)
                    .font(PeelTypography.body(size: 14.5, weight: .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if hasGift {
                    HStack(spacing: 8) {
                        if letter.giftFish > 0 {
                            CompactRewardChip(
                                assetKey: UIStickerAsset.badgeFishCoin.rawValue,
                                kind: .fish,
                                label: "+\(letter.giftFish)"
                            )
                        }
                        if let giftItem {
                            CompactRewardChip(
                                assetKey: giftItem.assetKey,
                                kind: AssetCategoryKind.from(shopItem: giftItem),
                                label: giftItem.title(language: app.languageCode)
                            )
                        }
                    }
                }

                if !isRead {
                    HStack(spacing: 10) {
                        if hasGift {
                            let buttonTitle = letter.giftFish > 0
                                ? app.format("world.mailbox.claimGift", letter.giftFish)
                                : app.text("world.mailbox.claimItemGift")
                            StitchedPillButton(
                                buttonTitle,
                                role: .primary,
                                compact: true,
                                trailingSticker: letter.giftFish > 0 ? UIStickerAsset.badgeFishCoin.rawValue : nil
                            ) {
                                Task {
                                    let uid = app.commerce.currentUserId
                                    let claimed = await MailboxService.claimGift(letter: letter, commerce: app.commerce)
                                    if claimed {
                                        PeelHaptics.celebrate(quietMode: quietMode)
                                        MailboxService.markRead(letter.id, userID: uid)
                                        readIDs = MailboxService.readIDs(userID: uid)
                                    } else if let err = MailboxService.lastClaimError ?? app.commerce.shopError {
                                        app.showToast(err)
                                    }
                                }
                            }
                        } else {
                            StitchedPillButton(app.text("world.mailbox.markRead"), role: .cream, compact: true) {
                                let uid = app.commerce.currentUserId
                                PeelHaptics.soft(quietMode: quietMode)
                                MailboxService.markRead(letter.id, userID: uid)
                                readIDs = MailboxService.readIDs(userID: uid)
                            }
                        }
                    }
                }
            }
        }
        .overlay(alignment: .topLeading) {
            WashiTapeStrip(
                style: tapeStyles[index % tapeStyles.count],
                width: 66,
                height: 16,
                rotationDegrees: index.isMultiple(of: 2) ? -1.8 : 1.6
            )
            .offset(x: 18, y: -6)
        }
        .padding(.top, 4)
    }
}
