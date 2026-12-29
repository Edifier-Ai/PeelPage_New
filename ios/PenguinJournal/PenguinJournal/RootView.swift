import PenguinCore
import SwiftData
import SwiftUI
import UIKit

enum DockTab: Hashable {
    case journal, calendar, penguin, shelf
}

private enum RootModalRoute: String, Identifiable {
    case quickCheckIn
    case paywall
    case ledger
    case shop
    case settings
    case returnLetter

    var id: String { rawValue }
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
    @State private var activeRootModal: RootModalRoute?
    @State private var queuedRootModal: RootModalRoute?
    @State private var modalTransitionTask: Task<Void, Never>?
    @State private var checkInEntry: JournalEntry?
    @State private var pendingCheckInFeedback: (moodStickerIDs: [String], grantedFish: Int)?
    @State private var returnGiftDays: Int?
    @State private var deferredReturnGiftDays: Int?
    @State private var pendingDeepLink: URL?
    @State private var isKeyboardVisible = false
    @State private var lastForegroundSyncAt: Date = .distantPast

    private var currentBuildNumber: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1") ?? 1
    }

    private var needsForceUpdate: Bool {
        let minBuild = app.commerce.clientOpsConfig.minSupportedIosBuild
        return minBuild > 1 && currentBuildNumber < minBuild
    }

    private var isModalBlocking: Bool {
        app.isLocked || app.penguin.needsOnboarding || needsForceUpdate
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
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !isModalBlocking && !isKeyboardVisible {
                    dock
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                        .ignoresSafeArea(.keyboard, edges: .bottom)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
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
                    compose(stickerKey: MoodStickerPolicy.defaultOnboardingGiftStickerID)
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
            if app.commerce.clientOpsConfig.maintenanceMode && !app.isLocked && !needsForceUpdate {
                maintenanceBanner
                    .zIndex(55)
            }
            if needsForceUpdate {
                forceUpdateOverlay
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
            AppToastWindowPresenter.shared.attachIfNeeded(app: app)
            if app.isLocked {
                enforceLockIsolation()
            }
            app.refreshWidgetSnapshot()
            consumeRootDeepLinkSheet()
            AnalyticsService.shared.syncUserID(app.commerce.currentUserId)
            AnalyticsService.shared.track(AnalyticsEventName.appOpen)
            if app.penguin.needsOnboarding {
                AnalyticsService.shared.trackScreen("onboarding", screenClass: "OnboardingView")
            } else {
                reportTabScreenView(tab)
            }
        }
        .onChange(of: tab) { _, nextTab in
            guard !app.penguin.needsOnboarding else { return }
            reportTabScreenView(nextTab)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            updateKeyboardVisibility(from: note)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            if isKeyboardVisible {
                isKeyboardVisible = false
            }
        }
        .onChange(of: app.deepLinkSheet) { _, _ in
            consumeRootDeepLinkSheet()
        }
        .onChange(of: app.penguin.state.quietMode) { _, quiet in
            PeelHaptics.isQuietMode = quiet
        }
        .onChange(of: app.showPaywall) { _, wanted in
            if wanted {
                requestRootModal(.paywall)
            } else if activeRootModal == .paywall && queuedRootModal == nil {
                activeRootModal = nil
            }
        }
        .onChange(of: app.showLedger) { _, wanted in
            if wanted {
                requestRootModal(.ledger)
            } else if activeRootModal == .ledger && queuedRootModal == nil {
                activeRootModal = nil
            }
        }
        .onChange(of: app.showShop) { _, wanted in
            if wanted {
                requestRootModal(.shop)
            } else if activeRootModal == .shop && queuedRootModal == nil {
                activeRootModal = nil
            }
        }
        .onChange(of: app.showSettings) { _, wanted in
            if wanted {
                requestRootModal(.settings)
            } else if activeRootModal == .settings && queuedRootModal == nil {
                activeRootModal = nil
            }
        }
        .onChange(of: app.isLocked) { _, locked in
            if locked {
                enforceLockIsolation()
            } else if !app.penguin.needsOnboarding {
                flushDeferredNavigationIfPossible()
            }
            app.refreshWidgetSnapshot()
        }
        .onChange(of: app.penguin.needsOnboarding) { _, onboarding in
            if !onboarding && !app.isLocked {
                flushDeferredNavigationIfPossible()
            }
        }
        .animation(
            PeelMotion.animation(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: app.penguin.state.quietMode),
            value: showComposeMenu
        )
        .fullScreenCover(item: $openEntry, onDismiss: {
            app.reconcileCloudSync()
            app.refreshWidgetSnapshot()
            if !isModalBlocking, openEntry == nil {
                flushDeferredNavigationIfPossible()
            }
        }) { route in
            EditorScreen(
                entryID: route.id,
                initialStickerKey: route.stickerKey,
                initialPromptText: route.initialPromptText
            )
            .onAppear {
                AnalyticsService.shared.trackScreen("editor", screenClass: "EditorScreen")
            }
        }
        .sheet(item: $activeRootModal, onDismiss: {
            handleRootModalDismissed()
        }) { modal in
            Group {
                switch modal {
                case .quickCheckIn:
                    QuickCheckInSheet(existingEntry: checkInEntry) { moodStickerIDs, grantedFish in
                        pendingCheckInFeedback = (moodStickerIDs, grantedFish)
                    }
                case .paywall:
                    PaywallView(initialWinback: app.paywallStartsInWinback)
                        .onDisappear {
                            app.paywallStartsInWinback = false
                        }
                case .ledger:
                    FishLedgerView()
                case .shop:
                    ShopView { key in
                        app.showShop = false
                        activeRootModal = nil
                        app.shopStickerRequest = key
                    }
                case .settings:
                    SettingsSheet()
                case .returnLetter:
                    if let days = returnGiftDays {
                        PenguinReturnLetterSheet(daysAway: days) {
                            returnGiftDays = nil
                            if activeRootModal == .returnLetter {
                                activeRootModal = nil
                            }
                        }
                    }
                }
            }
            .onAppear {
                reportModalScreenView(modal)
            }
        }
        .onOpenURL { url in
            if isModalBlocking {
                pendingDeepLink = url
            } else {
                handleDeepLink(url)
            }
        }
        .onChange(of: app.shopStickerRequest) { _, key in
            guard let key else { return }
            app.shopStickerRequest = nil
            guard !isModalBlocking else { return }
            performAfterDismissingModals {
                tab = .journal
                compose(stickerKey: key)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            let lockOn = PrivacyPIN.isLockEnabled
            app.shield = lockOn && phase != .active
            if phase == .background {
                TopOnAdManager.shared.onAppBackgrounded()
                if lockOn {
                    app.isLocked = true
                    enforceLockIsolation()
                }
                app.refreshWidgetSnapshot()
                Task {
                    await AnalyticsService.shared.flush(commerce: app.commerce)
                }
            }
            if phase == .active {
                AppToastWindowPresenter.shared.attachIfNeeded(app: app)
                TopOnAdManager.shared.handleForegroundReturn(isPro: app.commerce.isPro, isLocked: app.isLocked)
                let now = Date()
                if now.timeIntervalSince(lastForegroundSyncAt) >= 30 {
                    lastForegroundSyncAt = now
                    Task {
                        await Billing.refresh(app: app)
                        if openEntry == nil { app.reconcileCloudSync() }
                        await syncActiveState()
                    }
                }
            }
        }
        .task {
            AppToastWindowPresenter.shared.attachIfNeeded(app: app)
            Billing.startTransactionObserver(app: app)
            if app.isLocked {
                enforceLockIsolation()
            }
            lastForegroundSyncAt = Date()
            await Billing.refresh(app: app)
            app.reconcileCloudSync()
            await syncActiveState()
            await app.commerce.refreshRemote()
            app.penguin.reloadFromProfile()
            await TopOnAdManager.shared.bootstrapAdsIfNeeded(isPro: app.commerce.isPro, isLocked: app.isLocked)
            if let days = app.penguin.pendingReturnGiftDays() {
                if isModalBlocking {
                    deferredReturnGiftDays = days
                } else {
                    returnGiftDays = days
                    requestRootModal(.returnLetter)
                }
            } else {
                app.penguin.markOpened()
            }
            app.reconcileCloudSync()
            app.refreshWidgetSnapshot()
            await AnalyticsService.shared.flush(commerce: app.commerce)
        }
    }

    private func reportTabScreenView(_ targetTab: DockTab) {
        switch targetTab {
        case .journal:
            AnalyticsService.shared.trackScreen("journal_home", screenClass: "JournalHomeView")
        case .calendar:
            AnalyticsService.shared.trackScreen("calendar", screenClass: "CalendarScreen")
        case .penguin:
            AnalyticsService.shared.trackScreen("penguin_room", screenClass: "PenguinRoomView")
        case .shelf:
            AnalyticsService.shared.trackScreen("market", screenClass: "ShopView")
        }
    }

    private func reportModalScreenView(_ modal: RootModalRoute) {
        switch modal {
        case .quickCheckIn:
            AnalyticsService.shared.trackScreen("quick_checkin", screenClass: "QuickCheckInSheet")
        case .paywall:
            AnalyticsService.shared.trackScreen("paywall", screenClass: "PaywallView")
        case .ledger:
            AnalyticsService.shared.trackScreen("fish_ledger", screenClass: "FishLedgerView")
        case .shop:
            AnalyticsService.shared.trackScreen("market_sheet", screenClass: "ShopView")
        case .settings:
            AnalyticsService.shared.trackScreen("settings", screenClass: "SettingsSheet")
        case .returnLetter:
            AnalyticsService.shared.trackScreen("return_letter", screenClass: "PenguinReturnLetterSheet")
        }
    }

    private func updateKeyboardVisibility(from notification: Notification) {
        guard let endFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
            return
        }
        let screenBounds = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }?
            .screen.bounds ?? CGRect(x: 0, y: 0, width: 390, height: 844)
        let overlap = screenBounds.intersection(endFrame)
        let visible = !overlap.isNull && overlap.height > 100
        if visible != isKeyboardVisible {
            isKeyboardVisible = visible
        }
    }

    private func flushDeferredNavigationIfPossible() {
        guard !isModalBlocking else { return }
        if let url = pendingDeepLink {
            if openEntry != nil, let parsed = DeepLink.parse(url), (parsed == .compose || parsed == .openToday) {
                pendingDeepLink = nil
                return
            }
            guard openEntry == nil else { return }
            pendingDeepLink = nil
            handleDeepLink(url)
        } else if let days = deferredReturnGiftDays, openEntry == nil {
            deferredReturnGiftDays = nil
            returnGiftDays = days
            requestRootModal(.returnLetter)
        }
    }

    private func primaryRootViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
            ?? scenes.first
        return activeScene?.windows.first { $0.windowLevel == .normal }?.rootViewController
    }

    private func syncAppModalFlags(for active: RootModalRoute?) {
        if app.showPaywall != (active == .paywall) {
            app.showPaywall = (active == .paywall)
        }
        if app.showLedger != (active == .ledger) {
            app.showLedger = (active == .ledger)
        }
        if app.showShop != (active == .shop) {
            app.showShop = (active == .shop)
        }
        if app.showSettings != (active == .settings) {
            app.showSettings = (active == .settings)
        }
    }

    private func requestRootModal(_ target: RootModalRoute) {
        guard !isModalBlocking else {
            syncAppModalFlags(for: nil)
            return
        }
        showComposeMenu = false
        if activeRootModal == target {
            syncAppModalFlags(for: target)
            return
        }

        modalTransitionTask?.cancel()

        if activeRootModal != nil {
            queuedRootModal = target
            activeRootModal = nil
            return
        }

        // Dismiss any child-view sheet (e.g. Wardrobe, Decor, Event, CloudNote, or nested ExportSheet)
        // before presenting the root modal so UIKit never drops the presentation silently.
        let hostRoot = primaryRootViewController()
        if let presented = hostRoot?.presentedViewController {
            if openEntry != nil {
                // Full-screen editor is active: dismiss any sub-sheet above EditorScreen, or close editor if needed.
                if let subPresented = presented.presentedViewController, !subPresented.isBeingDismissed {
                    subPresented.dismiss(animated: true)
                }
                openEntry = nil
            } else if !presented.isBeingDismissed {
                presented.dismiss(animated: true)
            }
        }

        if hostRoot?.presentedViewController == nil && openEntry == nil {
            syncAppModalFlags(for: target)
            activeRootModal = target
            return
        }

        queuedRootModal = target
        modalTransitionTask = Task { @MainActor in
            for _ in 0..<24 {
                try? await Task.sleep(for: .milliseconds(30))
                guard !Task.isCancelled, !isModalBlocking else { return }
                if primaryRootViewController()?.presentedViewController == nil && openEntry == nil {
                    break
                }
            }
            guard !Task.isCancelled, !isModalBlocking else { return }
            let next = queuedRootModal ?? target
            queuedRootModal = nil
            syncAppModalFlags(for: next)
            activeRootModal = next
        }
    }

    private func handleRootModalDismissed() {
        let completedQuickCheckIn = pendingCheckInFeedback != nil
        if pendingCheckInFeedback != nil || checkInEntry != nil {
            handleCheckInDismissed()
        }
        if queuedRootModal == nil {
            if activeRootModal == nil {
                returnGiftDays = nil
                syncAppModalFlags(for: nil)
                if completedQuickCheckIn {
                    TopOnInterstitialAdManager.shared.showIfReady(
                        scenario: "quick_checkin_complete",
                        isPro: app.commerce.isPro,
                        isBlocked: isModalBlocking
                    )
                }
            }
            return
        }

        let next = queuedRootModal
        queuedRootModal = nil
        modalTransitionTask?.cancel()
        modalTransitionTask = Task { @MainActor in
            for _ in 0..<20 {
                if primaryRootViewController()?.presentedViewController == nil {
                    break
                }
                try? await Task.sleep(for: .milliseconds(25))
                guard !Task.isCancelled else { return }
            }
            guard !Task.isCancelled, !isModalBlocking, let next else { return }
            syncAppModalFlags(for: next)
            activeRootModal = next
        }
    }

    private func performAfterDismissingModals(_ action: @escaping @MainActor () -> Void) {
        modalTransitionTask?.cancel()
        queuedRootModal = nil
        showComposeMenu = false

        let hadRootModal = (activeRootModal != nil)
        if hadRootModal {
            activeRootModal = nil
            syncAppModalFlags(for: nil)
        }

        let hostRoot = primaryRootViewController()
        if openEntry != nil {
            openEntry = nil
        } else if let presented = hostRoot?.presentedViewController, !presented.isBeingDismissed {
            presented.dismiss(animated: true)
        }

        if !hadRootModal && hostRoot?.presentedViewController == nil && openEntry == nil {
            action()
            return
        }

        modalTransitionTask = Task { @MainActor in
            for _ in 0..<24 {
                try? await Task.sleep(for: .milliseconds(30))
                guard !Task.isCancelled, !isModalBlocking else { return }
                if primaryRootViewController()?.presentedViewController == nil && openEntry == nil {
                    break
                }
            }
            guard !Task.isCancelled, !isModalBlocking else { return }
            action()
        }
    }

    private func enforceLockIsolation() {
        modalTransitionTask?.cancel()
        queuedRootModal = nil
        showComposeMenu = false
        activeRootModal = nil
        checkInEntry = nil
        pendingCheckInFeedback = nil
        app.dismissToast()
        syncAppModalFlags(for: nil)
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
        let allJarRecords = (try? app.journalContainer.mainContext.fetch(FetchDescriptor<StickerJarRecord>())) ?? []
        _ = await JournalStore.evaluateAndApplyFreezes(
            entries: allEntries,
            jarRecords: allJarRecords,
            commerce: app.commerce
        )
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
            performAfterDismissingModals {
                tab = destination
            }
        case .compose:
            performAfterDismissingModals {
                tab = .journal
                compose()
            }
        case .openToday:
            performAfterDismissingModals {
                let todayKey = DateKeys.day(Date(), timeZone: .current)
                let context = app.journalContainer.mainContext
                let existing = (try? context.fetch(
                    FetchDescriptor<JournalEntry>(
                        predicate: #Predicate { $0.entryDateKey == todayKey && !$0.isDeletedSoft },
                        sortBy: [SortDescriptor(\JournalEntry.updatedAt, order: .reverse)]
                    )
                )) ?? []
                if let first = existing.first(where: \.isRecorded) ?? existing.first(where: \.hasContent) {
                    tab = .journal
                    openEntry = OpenEntry(id: first.id)
                } else {
                    let jarDrops = (try? context.fetch(FetchDescriptor<StickerJarRecord>())) ?? []
                    let hasTodayDrop = jarDrops.contains { $0.entryId == nil && $0.dayKey == todayKey }
                    if hasTodayDrop {
                        tab = .calendar
                        app.deepLinkSheet = "moodjar"
                    } else {
                        tab = .journal
                        compose()
                    }
                }
            }
        case .paywall(let winback):
            app.paywallStartsInWinback = winback
            requestRootModal(.paywall)
        case .ledger:
            requestRootModal(.ledger)
        case .shop:
            performAfterDismissingModals {
                tab = .shelf
            }
        case .shopTab(let tabName):
            performAfterDismissingModals {
                tab = .shelf
                app.deepLinkSheet = "shoptab:\(tabName)"
            }
        case .item(let id):
            performAfterDismissingModals {
                tab = .shelf
                app.deepLinkItemID = id
            }
        case .sheet(let name):
            let lower = name.lowercased()
            switch lower {
            case "checkin":
                presentQuickCheckIn()
            case "settings":
                requestRootModal(.settings)
            case "moodjar", "report":
                performAfterDismissingModals {
                    tab = .calendar
                    app.deepLinkSheet = lower
                }
            case "feed", "wardrobe", "decor", "worldmap", "event", "door", "mailbox", "friends", "profile":
                performAfterDismissingModals {
                    tab = .penguin
                    app.deepLinkSheet = lower
                }
            case "quests":
                performAfterDismissingModals {
                    tab = .shelf
                    app.deepLinkSheet = lower
                }
            default:
                performAfterDismissingModals {
                    app.deepLinkSheet = lower
                }
            }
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
        requestRootModal(.quickCheckIn)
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
            performAfterDismissingModals {
                PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quiet) {
                    tab = .calendar
                    app.deepLinkSheet = "moodjar"
                }
            }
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
                .accessibilityAction(.escape) {
                    PeelHaptics.soft(intensity: 0.45, quietMode: quiet)
                    closeComposeMenu()
                }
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
        .accessibilityAction(.escape) {
            PeelHaptics.soft(intensity: 0.45, quietMode: quiet)
            closeComposeMenu()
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
        .frame(width: 62, height: 64)
        .offset(y: -2)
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
            VStack(spacing: 1.5) {
                StickerImageView(asset: asset, size: CGSize(width: 40, height: 40), tiltDegrees: isSelected ? 0 : tilt)
                    .scaleEffect(isBouncing ? 1.14 : (isSelected ? 1.00 : 0.90))
                    .saturation(isHighlighted ? 1.0 : 0.78)
                    .opacity(isHighlighted ? 1.0 : 0.80)
                    .shadow(
                        color: Palette.shadow.opacity(isSelected ? (colorScheme == .dark ? 0.40 : 0.20) : 0.08),
                        radius: isSelected ? 5 : 2,
                        x: 0,
                        y: isSelected ? 3 : 1
                    )
                    .animation(
                        PeelMotion.animation(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quiet),
                        value: isBouncing
                    )

                Text(title)
                    .font(PeelTypography.body(size: 10.5, weight: isSelected ? .bold : .semibold))
                    .foregroundStyle(isSelected ? Palette.ink : Palette.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .offset(y: isSelected ? -2 : 0)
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
                    .padding(.bottom, 3)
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

    private var maintenanceBanner: some View {
        let message = app.commerce.clientOpsConfig.maintenanceMessage(languageCode: app.languageCode)
        let displayText = message.isEmpty ? app.text("ops.maintenanceTitle") : message
        return VStack {
            HStack(spacing: 10) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.woodDark)
                Text(displayText)
                    .font(PeelTypography.body(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Palette.butterSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Palette.fish.opacity(0.45), lineWidth: 1)
            )
            .shadow(color: Palette.shadow.opacity(0.14), radius: 8, y: 3)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            Spacer()
        }
        .allowsHitTesting(false)
    }

    private var forceUpdateOverlay: some View {
        ZStack {
            Palette.canvas.opacity(0.96).ignoresSafeArea()
            DeckledPaperCard(
                fill: Palette.paperCream,
                padding: EdgeInsets(top: 24, leading: 22, bottom: 24, trailing: 22),
                seed: 91
            ) {
                VStack(spacing: 14) {
                    StickerImageView(asset: .badgeProCrown, size: CGSize(width: 56, height: 56))
                    Text(app.text("ops.forceUpdateTitle"))
                        .font(PeelTypography.pageTitle)
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.center)
                    Text(app.text("ops.forceUpdateBody"))
                        .font(PeelTypography.body(size: 14.5, weight: .regular))
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    StitchedPillButton(app.text("ops.forceUpdateAction"), role: .primary, fullWidth: true) {
                        if let url = URL(string: "https://apps.apple.com/app/id6853656392") {
                            UIApplication.shared.open(url)
                        }
                    }
                }
            }
            .padding(.horizontal, 26)
        }
    }
}

struct OpenEntry: Identifiable {
    let id: UUID
    var stickerKey: String? = nil
    var initialPromptText: String? = nil
}
