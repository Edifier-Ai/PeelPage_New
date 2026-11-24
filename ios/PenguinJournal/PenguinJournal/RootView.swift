import PenguinCore
import SwiftData
import SwiftUI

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

    var body: some View {
        let _ = app.commerce.snapshot
        ZStack {
            Palette.canvas.ignoresSafeArea()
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
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                dock
            }
            if app.mode.isEmpty {
                ModePicker()
            }
            if app.isLocked, openEntry == nil {
                LockScreen()
            }
            if app.shield {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .ignoresSafeArea()
                    .overlay(Palette.canvas.opacity(0.35))
                    .allowsHitTesting(false)
            }
            if let toast = app.toast {
                VStack {
                    Text(toast)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Palette.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.line, lineWidth: 1))
                        .padding(.top, 8)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86), value: app.toast)
        .fullScreenCover(item: $openEntry, onDismiss: { app.reconcileCloudSync() }) { route in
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
        .onOpenURL { url in
            handleDeepLink(url)
        }
        .onChange(of: app.shopStickerRequest) { _, key in
            guard let key else { return }
            app.shopStickerRequest = nil
            tab = .journal
            compose(stickerKey: key)
        }
        .onChange(of: scenePhase) { _, phase in
            let lockOn = UserDefaults.standard.bool(forKey: "peel.lock.on")
            app.shield = lockOn && phase != .active
            if phase == .background, lockOn, PrivacyPIN.hasPIN {
                app.isLocked = true
            }
            if phase == .active, openEntry == nil { app.reconcileCloudSync() }
        }
        .task {
            await app.commerce.refreshRemote()
            app.penguin.reloadFromProfile()
            await Billing.refresh(app: app)
            app.reconcileCloudSync()
        }
    }

    private var dock: some View {
        HStack(alignment: .center, spacing: 0) {
            dockButton(.journal, asset: .navJournal, title: app.text("tab.journal"), tilt: -6)
            dockButton(.calendar, asset: .navCalendar, title: app.text("tab.calendar"), tilt: 4)
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                compose()
            } label: {
                StickerImageView(asset: .navComposePlus, size: CGSize(width: 76, height: 104))
                    .offset(y: -22)
                    .frame(width: 84, height: 80)
            }
            .buttonStyle(StickerPressStyle())
            .accessibilityLabel(app.text("home.newEntry"))
            dockButton(.penguin, asset: .navPenguinRoom, title: app.text("tab.penguin"), tilt: -3)
            dockButton(.shelf, asset: .navMoreShelf, title: app.text("tab.shelf"), tilt: 5)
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
                    .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.65), lineWidth: 1.5)
                    .mask(
                        LinearGradient(colors: [.white, .white.opacity(0.2), .clear], startPoint: .top, endPoint: .bottom)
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
                    Color(red: 0.24, green: 0.22, blue: 0.19),
                    Color(red: 0.16, green: 0.15, blue: 0.13)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            colors: [
                Color(red: 0.973, green: 0.949, blue: 0.910),
                Color(red: 0.945, green: 0.918, blue: 0.859),
                Color(red: 0.910, green: 0.875, blue: 0.804)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func compose(folder: JournalFolder? = nil, stickerKey: String? = nil) {
        let id = JournalStore.createToday(in: app.journalContainer.mainContext, folder: folder)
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
        case .paywall:
            app.showPaywall = true
        case .ledger:
            app.showLedger = true
        case .shop:
            app.showShop = true
        case .item(let id):
            app.deepLinkItemID = id
            app.showShop = true
        case .sheet(let name):
            app.deepLinkSheet = name
        }
    }

    private func dockButton(_ value: DockTab, asset: UIStickerAsset, title: String, tilt: Double) -> some View {
        Button { tab = value } label: {
            StickerImageView(asset: asset, size: CGSize(width: 52, height: 52), tiltDegrees: tilt)
                .frame(maxWidth: .infinity)
                .frame(height: 80)
        }
        .buttonStyle(StickerPressStyle(selected: tab == value))
        .frame(maxWidth: .infinity)
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel(title)
        .accessibilityAddTraits(tab == value ? .isSelected : [])
    }
}

struct OpenEntry: Identifiable {
    let id: UUID
    var stickerKey: String? = nil
}

struct ModePicker: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            Palette.canvas.opacity(0.96).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 20) {
                Text(app.text("mode.title"))
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                modeCard(mode: "minimal", title: "mode.minimal", bodyKey: "mode.minimal.body", asset: .navJournal)
                modeCard(mode: "penguin", title: "mode.penguin", bodyKey: "mode.penguin.body", asset: .navPenguinRoom)
            }
            .padding(24)
            .frame(maxWidth: 520)
        }
    }

    private func modeCard(mode: String, title: String, bodyKey: String, asset: UIStickerAsset) -> some View {
        Button {
            app.chooseMode(mode)
        } label: {
            HStack(alignment: .top, spacing: 16) {
                StickerImageView(asset: asset, size: CGSize(width: 64, height: 64), tiltDegrees: -2)
                VStack(alignment: .leading, spacing: 6) {
                    Text(app.text(title))
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(Palette.ink)
                    Text(app.text(bodyKey))
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
