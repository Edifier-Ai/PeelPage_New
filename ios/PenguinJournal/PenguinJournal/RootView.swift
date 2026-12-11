import PenguinCore
import SwiftData
import SwiftUI
import UIKit

enum DockTab: Hashable {
    case journal, calendar, penguin, shelf
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Namespace private var dockSelectionNamespace
    @State private var tab: DockTab = .journal
    @State private var openEntry: OpenEntry?
    @State private var showComposeMenu = false
    @State private var showQuickCheckIn = false
    @State private var checkInEntry: JournalEntry?
    @State private var pendingCheckInFeedback: (moodStickerIDs: [String], grantedFish: Int)?
    @State private var returnGiftDays: Int?
    @State private var deferredReturnGiftDays: Int?
    @State private var pendingDeepLink: URL?

    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    private var isModalBlocking: Bool {
        app.isLocked || app.penguin.needsOnboarding
    }

    var body: some View {
        let _ = app.commerce.snapshot
        ZStack {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.04))
                .ignoresSafeArea()
            VStack(spacing: 0) {
                Group {
                    switch tab {
                    case .journal:
                        JournalHomeView(
                            open: { openEntry = OpenEntry(id: $0) },
                            compose: { folder, promptText in compose(folder: folder, promptText: promptText) },
                            showCalendar: { tab = .calendar },
                            showPenguin: { tab = .penguin }
                        )
                    case .calendar:
                        CalendarScreen { openEntry = OpenEntry(id: $0) }
                    case .penguin:
                        PenguinRoomView(showMarket: { tab = .shelf })
                    case .shelf:
                        ShopView(isRootTab: true) { key in
                            app.shopStickerRequest = key
                        }
                    }
                }
                .frame(maxWidth: isPad ? 1080 : 720)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !isModalBlocking {
                    dock
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                }
            }
            .allowsHitTesting(!isModalBlocking && !showComposeMenu)
            .accessibilityHidden(isModalBlocking || showComposeMenu)

            if showComposeMenu && !isModalBlocking {
                composeMenuOverlay
                    .zIndex(30)
            }

            if app.penguin.needsOnboarding {
                OnboardingView {
                    compose(stickerKey: "stk_mood_cozy")
                }
                .zIndex(40)
            }
            if app.isLocked {
                LockScreen()
                    .zIndex(50)
            }
            if app.shield {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .ignoresSafeArea()
                    .overlay(Palette.canvas.opacity(0.35))
                    .allowsHitTesting(false)
                    .zIndex(60)
            }
            if let toast = app.toast {
                VStack {
                    toastBanner(toast)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(70)
            }
            PeelFlightOverlay(coordinator: app.flights)
                .zIndex(80)
        }
        .environment(\.locale, Locale(identifier: app.systemLocaleIdentifier))
        .coordinateSpace(name: PeelFlightSpace.name)
        .onPreferenceChange(FlightAnchorPreferenceKey.self) { anchors in
            app.flights.registerAnchors(anchors)
        }
        .onAppear {
            PeelHaptics.isQuietMode = app.penguin.state.quietMode
            if app.isLocked {
                enforceLockIsolation()
            }
            app.refreshWidgetSnapshot()
            consumeRootDeepLinkSheet()
        }
        .onChange(of: app.deepLinkSheet) { _, _ in
            consumeRootDeepLinkSheet()
        }
        .onChange(of: app.penguin.state.quietMode) { _, quiet in
            PeelHaptics.isQuietMode = quiet
        }
        .onChange(of: app.isLocked) { _, locked in
            if locked {
                enforceLockIsolation()
            } else {
                if let url = pendingDeepLink {
                    pendingDeepLink = nil
                    handleDeepLink(url)
                } else if let days = deferredReturnGiftDays {
                    deferredReturnGiftDays = nil
                    returnGiftDays = days
                }
            }
            app.refreshWidgetSnapshot()
        }
        .animation(
            PeelMotion.animation(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: app.penguin.state.quietMode),
            value: app.toast
        )
        .animation(
            PeelMotion.animation(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: app.penguin.state.quietMode),
            value: showComposeMenu
        )
        .fullScreenCover(item: $openEntry, onDismiss: {
            app.reconcileCloudSync()
            app.refreshWidgetSnapshot()
        }) { route in
            EditorScreen(
                entryID: route.id,
                initialStickerKey: route.stickerKey,
                initialPromptText: route.initialPromptText
            )
        }
        .sheet(isPresented: $showQuickCheckIn, onDismiss: {
            handleCheckInDismissed()
        }) {
            QuickCheckInSheet(existingEntry: checkInEntry) { moodStickerIDs, grantedFish in
                pendingCheckInFeedback = (moodStickerIDs, grantedFish)
            }
        }
        .sheet(isPresented: Bindable(app).showPaywall) {
            PaywallView()
        }
        .sheet(isPresented: Bindable(app).showLedger) {
            FishLedgerView()
        }
        .sheet(isPresented: Bindable(app).showShop) {
            ShopView { key in
                app.showShop = false
                app.shopStickerRequest = key
            }
        }
        .sheet(isPresented: Bindable(app).showSettings) {
            SettingsSheet()
        }
        .sheet(isPresented: Binding(
            get: { returnGiftDays != nil && !app.isLocked },
            set: { if !$0 { returnGiftDays = nil } }
        )) {
            if let days = returnGiftDays {
                PenguinReturnLetterSheet(daysAway: days) {
                    returnGiftDays = nil
                }
            }
        }
        .onOpenURL { url in
            if app.isLocked {
                pendingDeepLink = url
            } else {
                handleDeepLink(url)
            }
        }
        .onChange(of: app.shopStickerRequest) { _, key in
            guard let key else { return }
            app.shopStickerRequest = nil
            guard !app.isLocked else { return }
            tab = .journal
            compose(stickerKey: key)
        }
        .onChange(of: scenePhase) { _, phase in
            let lockOn = UserDefaults.standard.bool(forKey: "peel.lock.on")
            app.shield = lockOn && phase != .active
            if phase == .background {
                if lockOn, PrivacyPIN.hasPIN {
                    app.isLocked = true
                    enforceLockIsolation()
                }
                app.refreshWidgetSnapshot()
                Task {
                    await AnalyticsService.shared.flush(commerce: app.commerce)
                }
            }
            if phase == .active {
                if openEntry == nil { app.reconcileCloudSync() }
                Task {
                    await syncActiveState()
                }
            }
        }
        .task {
            if app.isLocked {
                enforceLockIsolation()
            }
            await syncActiveState()
            await app.commerce.refreshRemote()
            app.penguin.reloadFromProfile()
            if let days = app.penguin.pendingReturnGiftDays() {
                if app.isLocked {
                    deferredReturnGiftDays = days
                } else {
                    returnGiftDays = days
                }
            } else {
                app.penguin.markOpened()
            }
            await Billing.refresh(app: app)
            app.reconcileCloudSync()
            app.refreshWidgetSnapshot()
            await AnalyticsService.shared.flush(commerce: app.commerce)
        }
    }

    private func enforceLockIsolation() {
        showComposeMenu = false
        showQuickCheckIn = false
        checkInEntry = nil
        pendingCheckInFeedback = nil
        app.dismissToast()
        app.showPaywall = false
        app.showLedger = false
        app.showShop = false
        app.showSettings = false
        returnGiftDays = nil
        if openEntry != nil {
            openEntry = nil
        }
    }

    private func syncActiveState() async {
        let pendingPets = WidgetSnapshotStore.consumePendingWidgetPets()
        if pendingPets > 0 {
            for _ in 0..<pendingPets {
                _ = app.penguin.pet()
            }
        }
        let allEntries = (try? app.journalContainer.mainContext.fetch(FetchDescriptor<JournalEntry>())) ?? []
        _ = await JournalStore.evaluateAndApplyFreezes(entries: allEntries, commerce: app.commerce)
        app.refreshWidgetSnapshot()
    }

    private var dock: some View {
        HStack(alignment: .center, spacing: 0) {
            dockButton(.journal, asset: .navJournal, anchor: .dockJournal, title: app.text("tab.journal"), tilt: -6)
            dockButton(.calendar, asset: .navCalendar, anchor: .dockCalendar, title: app.text("tab.calendar"), tilt: 4)
            Button {
                PeelHaptics.soft(quietMode: app.penguin.state.quietMode)
                PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: app.penguin.state.quietMode) {
                    showComposeMenu.toggle()
                }
            } label: {
                StickerImageView(asset: .navComposePlus, size: CGSize(width: 76, height: 104))
                    .offset(y: -22)
                    .frame(width: 84, height: 80)
                    .opacity(showComposeMenu ? 0 : 1)
            }
            .buttonStyle(StickerPressStyle())
            .flightAnchor(.dockCompose)
            .accessibilityLabel(app.text(showComposeMenu ? "dock.compose.menuClose" : "home.newEntry"))
            .zIndex(2)
            dockButton(.penguin, asset: .navPenguinRoom, anchor: .dockPenguin, title: app.text("tab.penguin"), tilt: -3)
            dockButton(.shelf, asset: .shopStorefront, anchor: .dockShelf, title: app.text("tab.shelf"), tilt: 5)
        }
        .padding(.horizontal, 8)
        .frame(height: 80)
        .background { dockTray }
        .animation(
            PeelMotion.animation(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: app.penguin.state.quietMode),
            value: tab
        )
        .padding(.top, 36)
        .padding(.horizontal, 18)
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
    }

    private var dockTray: some View {
        Capsule()
            .fill(dockTrayFill)
            .overlay {
                Capsule()
                    .strokeBorder(Palette.stickerWhite.opacity(colorScheme == .dark ? 0.08 : 0.65), lineWidth: 1.5)
                    .mask(
                        LinearGradient(colors: [Palette.stickerWhite, Palette.stickerWhite.opacity(0.2), .clear], startPoint: .top, endPoint: .bottom)
                    )
            }
            .shadow(color: Palette.shadow.opacity(colorScheme == .dark ? 0.4 : 0.14), radius: 14, y: 8)
            .shadow(color: Palette.shadow.opacity(colorScheme == .dark ? 0.22 : 0.06), radius: 2, y: 1)
            .accessibilityHidden(true)
    }

    private var dockTrayFill: LinearGradient {
        if colorScheme == .dark {
            return LinearGradient(
                colors: [
                    Palette.elevated,
                    Palette.paperCream
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            colors: [
                Palette.paperCream,
                Palette.elevated,
                Palette.woodWarm.opacity(0.26)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func compose(folder: JournalFolder? = nil, stickerKey: String? = nil, promptText: String? = nil) {
        let todayKey = DateKeys.day(Date(), timeZone: .current)
        let context = app.journalContainer.mainContext
        let todayEntries = (try? context.fetch(
            FetchDescriptor<JournalEntry>(
                predicate: #Predicate { $0.entryDateKey == todayKey && !$0.isDeletedSoft },
                sortBy: [SortDescriptor(\JournalEntry.updatedAt, order: .reverse)]
            )
        )) ?? []

        // Reuse only completely empty records; drafts with actual content stay visible in the list
        // so tapping `+` or a daily prompt always opens a clean new page.
        if let emptyDraft = todayEntries.first(where: { !$0.isRecorded && !$0.hasContent }) {
            if let folder, emptyDraft.folder == nil {
                emptyDraft.folder = folder
            }
            openEntry = OpenEntry(id: emptyDraft.id, stickerKey: stickerKey, initialPromptText: promptText)
            return
        }

        let id = JournalStore.createToday(in: context, folder: folder)
        openEntry = OpenEntry(id: id, stickerKey: stickerKey, initialPromptText: promptText)
    }

    private func handleDeepLink(_ url: URL) {
        guard let link = DeepLink.parse(url) else { return }
        switch link {
        case .tab(let destination):
            tab = destination
        case .compose:
            tab = .journal
            compose()
        case .openToday:
            tab = .journal
            let todayKey = DateKeys.day(Date(), timeZone: .current)
            let existing = try? app.journalContainer.mainContext.fetch(
                FetchDescriptor<JournalEntry>(predicate: #Predicate { $0.entryDateKey == todayKey })
            )
            if let first = existing?.first(where: \.isRecorded) ?? existing?.first {
                openEntry = OpenEntry(id: first.id)
            } else {
                compose()
            }
        case .paywall:
            app.showPaywall = true
        case .ledger:
            app.showLedger = true
        case .shop:
            tab = .shelf
        case .shopTab(let tabName):
            app.deepLinkSheet = "shoptab:\(tabName)"
            tab = .shelf
        case .item(let id):
            app.deepLinkItemID = id
            tab = .shelf
        case .sheet(let name):
            let lower = name.lowercased()
            switch lower {
            case "checkin":
                presentQuickCheckIn()
                return
            case "settings":
                app.showSettings = true
                return
            case "moodjar", "report":
                tab = .calendar
            case "feed", "wardrobe", "decor", "worldmap", "event", "door", "mailbox", "friends", "profile":
                tab = .penguin
            case "quests":
                tab = .shelf
            default:
                break
            }
            app.deepLinkSheet = lower
        }
    }

    private func consumeRootDeepLinkSheet() {
        guard app.deepLinkSheet == "checkin" else { return }
        app.deepLinkSheet = nil
        presentQuickCheckIn()
    }

    private func closeComposeMenu() {
        let quiet = app.penguin.state.quietMode
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quiet) {
            showComposeMenu = false
        }
    }

    private func latestTodayEntry() -> JournalEntry? {
        let todayKey = DateKeys.day(Date(), timeZone: .current)
        let context = app.journalContainer.mainContext
        let todayEntries = (try? context.fetch(
            FetchDescriptor<JournalEntry>(
                predicate: #Predicate { $0.entryDateKey == todayKey && !$0.isDeletedSoft },
                sortBy: [SortDescriptor(\JournalEntry.updatedAt, order: .reverse)]
            )
        )) ?? []
        return todayEntries.first(where: \.hasContent)
    }

    private func presentQuickCheckIn() {
        showComposeMenu = false
        checkInEntry = nil
        showQuickCheckIn = true
    }

    private func handleCheckInDismissed() {
        checkInEntry = nil
        app.reconcileCloudSync()
        app.refreshWidgetSnapshot()

        guard let feedback = pendingCheckInFeedback, let firstMoodID = feedback.moodStickerIDs.first else { return }
        pendingCheckInFeedback = nil

        let quiet = app.penguin.state.quietMode
        let origin: CGPoint = {
            if let composeAnchor = app.flights.anchorPoint(for: .dockCompose) {
                return CGPoint(x: composeAnchor.x, y: max(180, composeAnchor.y - 250))
            }
            return CGPoint(x: 196, y: 400)
        }()

        let flightMoods = Array(feedback.moodStickerIDs.prefix(5))
        for (idx, moodID) in flightMoods.enumerated() {
            let delay = Double(idx) * 0.11
            let startPoint = CGPoint(x: origin.x + CGFloat((idx % 3) - 1) * 16, y: origin.y)
            Task { @MainActor in
                if delay > 0 {
                    try? await Task.sleep(for: .seconds(delay))
                }
                if tab == .calendar, let jarAnchor = app.flights.anchorPoint(for: .moodJar) {
                    app.flights.launchSticker(
                        asset: moodID,
                        from: startPoint,
                        to: jarAnchor,
                        size: 52,
                        targetDockTab: nil
                    )
                } else if let calendarAnchor = app.flights.anchorPoint(for: .dockCalendar) {
                    app.flights.launchSticker(
                        asset: moodID,
                        from: startPoint,
                        to: calendarAnchor,
                        size: 52,
                        targetDockTab: .calendar
                    )
                } else if idx == 0 {
                    app.flights.triggerDockBounce(.calendar)
                }
            }
        }

        if feedback.grantedFish > 0 && (tab == .journal || tab == .penguin) {
            let coinCount = min(4, max(1, feedback.grantedFish / 10))
            app.flights.launchFish(from: .dockCompose, to: .fishChip, count: coinCount)
        }

        let toastMessage = feedback.grantedFish > 0
            ? app.format("journal.checkin.savedJar", feedback.grantedFish)
            : app.text("journal.checkin.savedJarNoFish")

        app.showToast(
            toastMessage,
            stickerAsset: firstMoodID,
            actionLabel: app.text("journal.checkin.viewJar"),
            duration: 4.0
        ) {
            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quiet) {
                tab = .calendar
                app.deepLinkSheet = "moodjar"
            }
        }
    }

    @ViewBuilder
    private func toastBanner(_ toast: AppToast) -> some View {
        let quiet = app.penguin.state.quietMode
        let content = HStack(spacing: 8) {
            if let sticker = toast.stickerAsset {
                StickerArtwork(
                    name: sticker,
                    label: "",
                    tint: Color(MoodCatalog.colorName(for: sticker))
                )
                .frame(width: 26, height: 26)
                .rotationEffect(.degrees(-4))
            }

            Text(toast.message)
                .font(PeelTypography.body(size: 14.5, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.85)

            if let actionLabel = toast.actionLabel {
                Rectangle()
                    .fill(Palette.stitchLine.opacity(0.6))
                    .frame(width: 1, height: 16)

                HStack(spacing: 3) {
                    Text(actionLabel)
                        .font(PeelTypography.body(size: 14, weight: .bold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(Palette.lavender)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.leading, toast.stickerAsset == nil ? 16 : 11)
        .padding(.trailing, 15)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .background(Palette.paperCream, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.75), lineWidth: 1))
        .shadow(color: Palette.shadow.opacity(0.16), radius: 10, y: 4)

        if toast.actionLabel != nil {
            Button {
                PeelHaptics.selection(quietMode: quiet)
                app.triggerToastAction()
            } label: {
                content
            }
            .buttonStyle(StickerPressStyle())
        } else {
            content
        }
    }

    private var composeMenuOverlay: some View {
        let quiet = app.penguin.state.quietMode
        let flatMotion = reduceMotion || quiet
        let cardTransition: AnyTransition = flatMotion
            ? .opacity
            : .scale(scale: 0.72, anchor: .bottom)
                .combined(with: .opacity)
                .combined(with: .offset(y: 26))

        return ZStack(alignment: .bottom) {
            Palette.ink
                .opacity(colorScheme == .dark ? 0.50 : 0.24)
                .contentShape(Rectangle())
                .onTapGesture {
                    PeelHaptics.soft(intensity: 0.45, quietMode: quiet)
                    closeComposeMenu()
                }
                .ignoresSafeArea()
                .accessibilityLabel(app.text("dock.compose.menuClose"))
                .accessibilityAddTraits(.isButton)
                .transition(.opacity)

            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 10) {
                        composeFloatingCard(
                            title: app.text("dock.compose.writeJournal"),
                            asset: .navJournal,
                            tint: Palette.lavenderSoft,
                            stitchColor: Palette.lavender,
                            tilt: 0,
                            horizontal: true
                        ) {
                            PeelHaptics.soft(quietMode: quiet)
                            closeComposeMenu()
                            compose()
                        }

                        composeFloatingCard(
                            title: app.text("dock.compose.moodCheckIn"),
                            asset: .viewMood,
                            tint: Palette.butterSoft,
                            stitchColor: Palette.waxSage,
                            tilt: 0,
                            horizontal: true
                        ) {
                            PeelHaptics.soft(quietMode: quiet)
                            presentQuickCheckIn()
                        }
                    }
                    .padding(.horizontal, 28)
                } else {
                    HStack(spacing: 14) {
                        composeFloatingCard(
                            title: app.text("dock.compose.writeJournal"),
                            asset: .navJournal,
                            tint: Palette.lavenderSoft,
                            stitchColor: Palette.lavender,
                            tilt: flatMotion ? 0 : -2.6,
                            horizontal: false
                        ) {
                            PeelHaptics.soft(quietMode: quiet)
                            closeComposeMenu()
                            compose()
                        }

                        composeFloatingCard(
                            title: app.text("dock.compose.moodCheckIn"),
                            asset: .viewMood,
                            tint: Palette.butterSoft,
                            stitchColor: Palette.waxSage,
                            tilt: flatMotion ? 0 : 2.6,
                            horizontal: false
                        ) {
                            PeelHaptics.soft(quietMode: quiet)
                            presentQuickCheckIn()
                        }
                    }
                }
            }
            .padding(.bottom, 134)
            .transition(cardTransition)

            Button {
                PeelHaptics.soft(intensity: 0.5, quietMode: quiet)
                closeComposeMenu()
            } label: {
                StickerImageView(asset: .navComposePlus, size: CGSize(width: 76, height: 104))
                    .scaleEffect(flatMotion ? 1.0 : 1.05)
                    .shadow(color: Palette.shadow.opacity(colorScheme == .dark ? 0.50 : 0.24), radius: 12, y: 5)
                    .offset(y: -22)
                    .frame(width: 84, height: 80)
            }
            .buttonStyle(StickerPressStyle())
            .padding(.bottom, 8)
            .accessibilityLabel(app.text("dock.compose.menuClose"))
        }
    }

    private func composeFloatingCard(
        title: String,
        asset: UIStickerAsset,
        tint: Color,
        stitchColor: Color,
        tilt: Double,
        horizontal: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let cardFill = colorScheme == .dark ? Palette.elevated : Palette.paperCream

        return Button(action: action) {
            Group {
                if horizontal {
                    HStack(spacing: 12) {
                        StickerImageView(asset: asset, size: CGSize(width: 40, height: 40))
                        Text(title)
                            .font(PeelTypography.body(size: 16, weight: .bold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: 62)
                } else {
                    VStack(spacing: 8) {
                        StickerImageView(
                            asset: asset,
                            size: CGSize(width: 48, height: 48),
                            tiltDegrees: tilt * 1.1
                        )
                        Text(title)
                            .font(PeelTypography.body(size: 15, weight: .bold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 14)
                    .frame(width: 130, height: 104)
                }
            }
            .background {
                ZStack {
                    shape.fill(cardFill)
                    shape.fill(tint.opacity(colorScheme == .dark ? 0.16 : 0.42))
                }
            }
            .overlay {
                shape
                    .inset(by: 4)
                    .strokeBorder(
                        stitchColor.opacity(colorScheme == .dark ? 0.65 : 0.55),
                        style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [4, 3])
                    )
            }
            .overlay {
                shape
                    .strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 1)
            }
            .shadow(color: Palette.shadow.opacity(colorScheme == .dark ? 0.48 : 0.22), radius: 14, y: 6)
            .rotationEffect(.degrees(tilt))
        }
        .buttonStyle(StickerPressStyle())
    }

    private var dockSelectedPad: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return ZStack {
            shape
                .fill(colorScheme == .dark ? Palette.waxSage.opacity(0.34) : Palette.sageSoft)
            if colorScheme != .dark {
                shape
                    .fill(Palette.waxSage.opacity(0.14))
            }
        }
        .overlay {
            shape
                .strokeBorder(
                    colorScheme == .dark ? Palette.sage.opacity(0.75) : Palette.waxSage.opacity(0.88),
                    style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [4, 3])
                )
        }
        .shadow(
            color: Palette.shadow.opacity(colorScheme == .dark ? 0.34 : 0.08),
            radius: colorScheme == .dark ? 4 : 3,
            x: 0,
            y: 1.5
        )
        .frame(width: 58, height: 58)
        .offset(y: -3)
        .accessibilityHidden(true)
    }

    private var dockIndicatorColor: Color {
        colorScheme == .dark
            ? Palette.sage
            : Color(red: 0.345, green: 0.467, blue: 0.353)
    }

    private func dockButton(_ value: DockTab, asset: UIStickerAsset, anchor: FlightAnchorID, title: String, tilt: Double) -> some View {
        let isSelected = tab == value
        let isBouncing = app.flights.bouncingDockTab == value
        let isHighlighted = isSelected || isBouncing
        let quiet = app.penguin.state.quietMode

        return Button {
            PeelHaptics.selection(quietMode: quiet)
            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quiet) {
                showComposeMenu = false
                tab = value
            }
        } label: {
            StickerImageView(asset: asset, size: CGSize(width: 52, height: 52), tiltDegrees: isSelected ? 0 : tilt)
                .scaleEffect(isBouncing ? 1.16 : (isSelected ? 1.00 : 0.88))
                .offset(y: isSelected ? -3 : 0)
                .saturation(isHighlighted ? 1.0 : 0.76)
                .opacity(isHighlighted ? 1.0 : 0.78)
                .shadow(
                    color: Palette.shadow.opacity(isSelected ? (colorScheme == .dark ? 0.42 : 0.22) : 0.08),
                    radius: isSelected ? 6 : 2,
                    x: 0,
                    y: isSelected ? 4 : 1
                )
                .animation(
                    PeelMotion.animation(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quiet),
                    value: isBouncing
                )
                .frame(maxWidth: .infinity)
                .frame(height: 80)
                .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle(selected: false))
        .background {
            if isSelected {
                dockSelectedPad
                    .matchedGeometryEffect(id: "peel.dock.pad", in: dockSelectionNamespace)
            }
        }
        .overlay(alignment: .bottom) {
            if isSelected {
                Capsule()
                    .fill(dockIndicatorColor)
                    .frame(width: 18, height: 3.5)
                    .padding(.bottom, 5)
                    .matchedGeometryEffect(id: "peel.dock.indicator", in: dockSelectionNamespace)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .flightAnchor(anchor)
        .frame(maxWidth: .infinity)
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct OpenEntry: Identifiable {
    let id: UUID
    var stickerKey: String? = nil
    var initialPromptText: String? = nil
}
