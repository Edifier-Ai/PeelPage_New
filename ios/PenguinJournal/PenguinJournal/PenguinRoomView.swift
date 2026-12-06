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

    @State private var showShop = false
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
    @State private var shopStickerKey: String?
    @State private var visitingFriendSheet: FriendSummary?

    // Living Pip speech & eating flight reaction state
    @State private var customSpeechLine: String?
    @State private var speechResetTask: Task<Void, Never>?
    @State private var eatingAnimState: PenguinAnimState?
    @State private var eatingResetTask: Task<Void, Never>?
    @State private var pendingCottageFeedArrival: (assetKey: String, lineKey: String)?

    // Friends, Mailbox & Active Seasonal Event state
    @State private var friendsService = FriendsService()
    @State private var hasUnreadMail = false
    @State private var hasActiveFestival = false

    private var isAnyModalPresented: Bool {
        showShop
            || showDecor
            || showWorldMap
            || showEvent
            || showDoorHub
            || showFeed
            || showWardrobe
            || showProfileSheet
            || showMoodJar
            || visitingFriendSheet != nil
            || openEntry != nil
            || app.editorOpen
            || app.showPaywall
            || app.showShop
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
        entries.first(where: { $0.isRecorded })?.moodStickerId
    }

    private var currentMonthKey: String {
        DateKeys.month(fromDayKey: DateKeys.day(Date(), timeZone: .current))
    }

    private var currentMonthEntries: [JournalEntry] {
        entries.filter { $0.isRecorded && DateKeys.month(fromDayKey: $0.entryDateKey) == currentMonthKey }
    }

    private var recentMonthMoodIDs: [String] {
        currentMonthEntries.map(\.moodStickerId)
    }

    private var atmosphere: WorldAtmosphere {
        WorldAtmosphere.current(date: Date(), latestMoodStickerID: latestMoodStickerID)
    }

    private var progress: PenguinLevelProgress {
        app.penguin.levelProgress
    }

    private var isHungry: Bool {
        app.penguin.currentHunger < PenguinCare.hungryThreshold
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
        if isHungry {
            return app.text("cottage.speech.hungry")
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

    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    var body: some View {
        GeometryReader { geo in
            let safeTop = geo.safeAreaInsets.top
            let isCompactWidth = geo.size.width < 390
            let headerTopPadding: CGFloat = isPad ? max(38, 48 - safeTop) : 6
            let totalH = geo.size.height + safeTop
            let trayBlockH: CGFloat = 136
            let sceneH = max(340, totalH - trayBlockH + 24)

            ZStack(alignment: .bottom) {
                // Full-bleed layered painted cottage interior extending behind status bar
                RoomSceneView(
                    latestMoodStickerID: latestMoodStickerID,
                    recentMonthMoodIDs: recentMonthMoodIDs,
                    overrideAnimState: eatingAnimState,
                    speechLine: activeSpeechLine,
                    visitingFriend: visitingFriend,
                    hasUnreadMail: hasUnreadMail,
                    topContentInset: safeTop + headerTopPadding + 62,
                    isOccluded: isAnyModalPresented,
                    onPet: handlePipPet,
                    onPetTick: handlePipPetTick,
                    onDrop: handlePipDrop,
                    onLampTap: handleLampTap,
                    onOpenMoodJar: { showMoodJar = true },
                    onOpenCompose: openTodayCompose,
                    onOpenDoor: { showDoorHub = true },
                    onOpenWorldMap: { showWorldMap = true },
                    onVisitFriend: { visitingFriendSheet = $0 }
                )
                .frame(width: geo.size.width, height: sceneH)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea(edges: .top)

                // Top translucent cottage header overlaid delicately on the upper wood planks
                topHeaderBar(isCompactWidth: isCompactWidth)
                    .padding(.top, headerTopPadding)
                    .padding(.horizontal, isCompactWidth ? 14 : 20)
                    .frame(maxHeight: .infinity, alignment: .top)

                // Bottom rounded cream stationery apron holding the 4 die-cut sticker charms
                bottomCharmApron
            }
        }
        .task(id: app.languageCode) {
            autoEquipNewGachaKeepsakeIfNeeded()
            await refreshMailUnreadBadge()
            await refreshActiveFestivalState()
            await friendsService.refresh(commerce: app.commerce, language: app.languageCode)
            consumeCottageDeepLinkSheet()
        }
        .onChange(of: app.commerce.snapshot) { _, _ in
            autoEquipNewGachaKeepsakeIfNeeded()
        }
        .onChange(of: app.deepLinkSheet) { _, _ in
            consumeCottageDeepLinkSheet()
        }
        .onDisappear {
            speechResetTask?.cancel()
            eatingResetTask?.cancel()
        }
        .sheet(isPresented: $showProfileSheet) {
            PenguinCottageProfileSheet(
                hasActiveFestival: hasActiveFestival,
                onOpenFeed: { showFeed = true },
                onOpenWardrobe: { showWardrobe = true },
                onOpenShop: { showShop = true },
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
        .sheet(isPresented: $showMoodJar) {
            StickerJarView(monthKey: currentMonthKey, entries: currentMonthEntries) { entryID in
                showMoodJar = false
                openEntry = OpenEntry(id: entryID)
            }
        }
        .sheet(isPresented: $showFeed, onDismiss: {
            if let pending = pendingCottageFeedArrival {
                pendingCottageFeedArrival = nil
                triggerCottageFeedingFlight(assetKey: pending.assetKey, lineKey: pending.lineKey)
            }
        }) {
            PenguinFeedSheet { item, result in
                pendingCottageFeedArrival = (item.assetKey, result.lineKey)
            }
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
        .sheet(isPresented: $showShop, onDismiss: {
            if let key = shopStickerKey {
                shopStickerKey = nil
                app.shopStickerRequest = key
            }
        }) {
            ShopView(trySticker: { key in
                shopStickerKey = key
                showShop = false
            })
        }
    }

    private func consumeCottageDeepLinkSheet() {
        guard let target = app.deepLinkSheet else { return }
        switch target {
        case "feed":
            app.deepLinkSheet = nil; showFeed = true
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
            app.deepLinkSheet = nil; showProfileSheet = true
        default:
            break
        }
    }

    // MARK: - Top Translucent Header Bar (Matches concept_01_cottage.jpg)

    private func topHeaderBar(isCompactWidth: Bool) -> some View {
        let useLightTitle = isAuroraWallActive || colorScheme == .dark

        return HStack(alignment: .top, spacing: isCompactWidth ? 6 : 10) {
            VStack(alignment: .leading, spacing: 0) {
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

                Button {
                    PeelHaptics.selection(quietMode: quietMode)
                    showProfileSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Text("\(app.format("penguin.level", progress.level)) · \(app.text(progress.stage.titleKey))")
                            .font(PeelTypography.body(size: 13.5, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.62)
                            .allowsTightening(true)
                    }
                    .padding(.horizontal, isCompactWidth ? 10 : 12)
                    .padding(.vertical, 6)
                    .background(Palette.paperCream.opacity(0.92), in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 0.9))
                    .shadow(color: Palette.shadow.opacity(0.10), radius: 3, y: 1)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StickerPressStyle())
                .accessibilityLabel(app.text("cottage.a11y.statusPill"))
            }
            .layoutPriority(1)

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 0) {
                FishChip(amount: app.commerce.balance) { app.showLedger = true }
                    .fixedSize()

                // Subtle compact quick badges for Sticker Stall & live Seasonal Festival
                HStack(spacing: isCompactWidth ? 5 : 6) {
                    if hasActiveFestival {
                        compactWallBadge(
                            assetName: "stk_decor_slot_lantern",
                            label: app.text("world.cottage.event"),
                            compact: isCompactWidth
                        ) {
                            showEvent = true
                        }
                    }
                    compactWallBadge(
                        assetName: UIStickerAsset.shopStorefront.rawValue,
                        label: app.text("cottage.stallBadge"),
                        compact: isCompactWidth
                    ) {
                        showShop = true
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private func compactWallBadge(assetName: String, label: String, compact: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            PeelHaptics.soft(intensity: 0.55, quietMode: quietMode)
            action()
        } label: {
            HStack(spacing: 4) {
                StickerArtwork(name: assetName, label: "", tint: Palette.butterSoft)
                    .frame(width: compact ? 16 : 18, height: compact ? 16 : 18)
                Text(label)
                    .font(PeelTypography.body(size: compact ? 11.0 : 11.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, compact ? 8 : 9)
            .padding(.vertical, 5)
            .background(Palette.paperCream.opacity(0.90), in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.60), lineWidth: 0.8))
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
                    badgeColor: isHungry ? Palette.coral : nil,
                    flightAnchorID: .custom("cottage.feedCharm")
                ) {
                    showFeed = true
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

    private func handlePipPet() {
        _ = app.penguin.pet()
        showTemporarySpeech(app.text("cottage.speech.petted"), duration: 2.6)
    }

    private func handlePipPetTick() {
        _ = app.penguin.pet()
        showTemporarySpeech(app.text("cottage.speech.petted"), duration: 2.4)
    }

    private func handlePipDrop() {
        showTemporarySpeech(app.text("cottage.speech.dropped"), duration: 2.4)
    }

    private func handleLampTap() {
        showTemporarySpeech(app.text("cottage.speech.lampToggle"), duration: 2.6)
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

    private func triggerCottageFeedingFlight(assetKey: String, lineKey: String) {
        let flightAsset = UIImage(named: assetKey) != nil
            ? assetKey
            : UIStickerAsset.badgeFishCoin.rawValue

        let arriveHandler: () -> Void = {
            PeelMotion.run(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode) {
                eatingAnimState = .eating
            }
            showTemporarySpeech(app.text(lineKey), duration: 3.2)
            SoundPlayer.shared.playSFX(.fishChime, quietMode: quietMode)
            PeelHaptics.celebrate(quietMode: quietMode)

            eatingResetTask?.cancel()
            eatingResetTask = Task {
                try? await Task.sleep(for: .milliseconds(2200))
                guard !Task.isCancelled else { return }
                PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                    eatingAnimState = .happyBounce
                }
                try? await Task.sleep(for: .milliseconds(800))
                guard !Task.isCancelled else { return }
                PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                    eatingAnimState = nil
                }
            }
        }

        app.flights.launchSticker(
            asset: flightAsset,
            from: .custom("cottage.feedCharm"),
            to: .penguinMouth,
            size: 42,
            onArrive: arriveHandler
        )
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
        if app.commerce.accessToken.isEmpty {
            try? await app.commerce.ensureAuthenticatedSession()
        }
        let letters = await MailboxService.fetchLetters(
            remote: app.commerce.remote,
            language: app.languageCode,
            accessToken: app.commerce.accessToken
        )
        let read = MailboxService.readIDs()
        hasUnreadMail = letters.contains { !read.contains($0.id) }
    }

    private func autoEquipNewGachaKeepsakeIfNeeded() {
        let keepsakeIDs = [
            "gacha_aurora_seal",
            "gacha_snow_globe",
            "gacha_polaroid_aurora",
            "gacha_star_lantern"
        ]
        let seenKey = "peel.cottage.seenKeepsakeIDs"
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
            hasActiveFestival = false
            return
        }
        if app.commerce.accessToken.isEmpty {
            try? await app.commerce.ensureAuthenticatedSession()
        }
        let baseStr = remote.baseURL.absoluteString.hasSuffix("/")
            ? remote.baseURL.absoluteString
            : remote.baseURL.absoluteString + "/"
        guard var components = URLComponents(string: baseStr + "rest/v1/seasonal_events") else {
            hasActiveFestival = false
            return
        }
        components.queryItems = [
            URLQueryItem(name: "select", value: "id,slug,title_i18n,description_i18n,available_from,available_until,tiers,badge_asset_key"),
            URLQueryItem(name: "is_active", value: "eq.true"),
            URLQueryItem(name: "order", value: "available_from.desc"),
            URLQueryItem(name: "limit", value: "5")
        ]
        guard let url = components.url else {
            hasActiveFestival = false
            return
        }
        var req = URLRequest(url: url)
        req.setValue(remote.anonKey, forHTTPHeaderField: "apikey")
        let bearer = app.commerce.accessToken.isEmpty ? remote.anonKey : app.commerce.accessToken
        req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                hasActiveFestival = false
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
            hasActiveFestival = events.contains(where: { $0.isActive() })
        } catch {
            hasActiveFestival = false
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
                readIDs = MailboxService.readIDs()
                loadingLetters = true
                if app.commerce.remote != nil && app.commerce.accessToken.isEmpty {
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

                if !isRead {
                    let hasGift = letter.giftFish > 0 || !(letter.giftItemID?.isEmpty ?? true)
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
                                    await MailboxService.claimGift(letter: letter, commerce: app.commerce)
                                    PeelHaptics.celebrate(quietMode: quietMode)
                                    MailboxService.markRead(letter.id)
                                    readIDs = MailboxService.readIDs()
                                }
                            }
                        } else {
                            StitchedPillButton(app.text("world.mailbox.markRead"), role: .cream, compact: true) {
                                PeelHaptics.soft(quietMode: quietMode)
                                MailboxService.markRead(letter.id)
                                readIDs = MailboxService.readIDs()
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
