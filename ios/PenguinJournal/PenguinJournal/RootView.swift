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
    @State private var tab: DockTab = .journal
    @State private var openEntry: OpenEntry?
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
                            compose: { compose(folder: $0) },
                            showCalendar: { tab = .calendar },
                            showPenguin: { tab = .penguin }
                        )
                    case .calendar:
                        CalendarScreen { openEntry = OpenEntry(id: $0) }
                    case .penguin:
                        PenguinRoomView()
                    case .shelf:
                        ShelfView()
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
            .allowsHitTesting(!isModalBlocking)
            .accessibilityHidden(isModalBlocking)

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
                    Text(toast)
                        .font(PeelTypography.body(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Palette.paperCream, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.75), lineWidth: 1))
                        .shadow(color: Palette.shadow.opacity(0.14), radius: 8, y: 3)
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
        .fullScreenCover(item: $openEntry, onDismiss: {
            app.reconcileCloudSync()
            app.refreshWidgetSnapshot()
        }) { route in
            EditorScreen(entryID: route.id, initialStickerKey: route.stickerKey)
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
        app.showPaywall = false
        app.showLedger = false
        app.showShop = false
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
                PeelHaptics.soft()
                compose()
            } label: {
                StickerImageView(asset: .navComposePlus, size: CGSize(width: 76, height: 104))
                    .offset(y: -22)
                    .frame(width: 84, height: 80)
            }
            .buttonStyle(StickerPressStyle())
            .flightAnchor(.dockCompose)
            .accessibilityLabel(app.text("home.newEntry"))
            dockButton(.penguin, asset: .navPenguinRoom, anchor: .dockPenguin, title: app.text("tab.penguin"), tilt: -3)
            dockButton(.shelf, asset: .navMoreShelf, anchor: .dockShelf, title: app.text("tab.shelf"), tilt: 5)
        }
        .padding(.horizontal, 8)
        .frame(height: 80)
        .background { dockTray }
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

    private func compose(folder: JournalFolder? = nil, stickerKey: String? = nil) {
        let todayKey = DateKeys.day(Date(), timeZone: .current)
        let context = app.journalContainer.mainContext
        let todayEntries = (try? context.fetch(
            FetchDescriptor<JournalEntry>(
                predicate: #Predicate { $0.entryDateKey == todayKey && !$0.isDeletedSoft },
                sortBy: [SortDescriptor(\JournalEntry.updatedAt, order: .reverse)]
            )
        )) ?? []

        if let existingDraft = todayEntries.first(where: { !$0.isRecorded && ($0.isDraft || !$0.hasContent) }) {
            if let folder, existingDraft.folder == nil {
                existingDraft.folder = folder
            }
            openEntry = OpenEntry(id: existingDraft.id, stickerKey: stickerKey)
            return
        }

        let id = JournalStore.createToday(in: context, folder: folder)
        openEntry = OpenEntry(id: id, stickerKey: stickerKey)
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
            app.showShop = true
        case .shopTab(let tabName):
            app.deepLinkSheet = "shoptab:\(tabName)"
            app.showShop = true
        case .item(let id):
            app.deepLinkItemID = id
            app.showShop = true
        case .sheet(let name):
            let lower = name.lowercased()
            switch lower {
            case "checkin":
                tab = .journal
            case "moodjar", "report":
                tab = .calendar
            case "feed", "wardrobe", "decor", "worldmap", "event", "door", "mailbox", "friends", "profile":
                tab = .penguin
            case "quests":
                app.showShop = true
            default:
                break
            }
            app.deepLinkSheet = lower
        }
    }

    private func dockButton(_ value: DockTab, asset: UIStickerAsset, anchor: FlightAnchorID, title: String, tilt: Double) -> some View {
        let isSelected = tab == value
        let isBouncing = app.flights.bouncingDockTab == value
        let quiet = app.penguin.state.quietMode

        return Button {
            PeelHaptics.selection(quietMode: quiet)
            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quiet) {
                tab = value
            }
        } label: {
            ZStack {
                if isSelected {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Palette.cottageGlow.opacity(colorScheme == .dark ? 0.65 : 0.95),
                                    Palette.fish.opacity(colorScheme == .dark ? 0.25 : 0.36),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 6,
                                endRadius: 34
                            )
                        )
                        .frame(width: 68, height: 68)
                        .overlay {
                            Circle()
                                .strokeBorder(Palette.cottageGlow.opacity(colorScheme == .dark ? 0.45 : 0.8), lineWidth: 1.5)
                                .frame(width: 58, height: 58)
                                .blur(radius: 1.5)
                        }
                        .transition(.scale(scale: 0.75).combined(with: .opacity))
                        .accessibilityHidden(true)
                }

                StickerImageView(asset: asset, size: CGSize(width: 52, height: 52), tiltDegrees: isSelected ? 0 : tilt)
                    .scaleEffect(isBouncing ? 1.18 : 1.0)
                    .animation(
                        PeelMotion.animation(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quiet),
                        value: isBouncing
                    )
            }
            .frame(maxWidth: .infinity)
            .frame(height: 80)
        }
        .buttonStyle(StickerPressStyle(selected: isSelected))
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
}
