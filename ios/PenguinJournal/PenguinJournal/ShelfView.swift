import AuthenticationServices
import CryptoKit
import PenguinCore
import Security
import SwiftData
import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

struct ShelfView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var showShop = false
    @State private var shopStickerKey: String?
    @State private var showPrivacy = false
    @State private var showAnalyticsInfo = false
    @State private var confirmErase = false
    @State private var showRenameAlert = false
    @State private var renameDraft = ""
    @State private var appleNonce = ""
    @State private var scheduler = NotificationScheduler.shared
    @State private var analytics = AnalyticsService.shared
    @State private var appleIntelligenceEnabled = UserDefaults.standard.bool(forKey: "peel.ai.penguinNote.enabled")

    private let languages: [(String, String)] = [
        ("en", "English"),
        ("ja", "日本語"),
        ("ko", "한국어"),
        ("de", "Deutsch"),
        ("fr", "Français"),
        ("es", "Español"),
        ("zh", "中文")
    ]

    private var quietMode: Bool { app.penguin.state.quietMode }

    var body: some View {
        let _ = app.commerce.snapshot

        ZStack(alignment: .top) {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.055, seed: 0x5348_4C46))
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    headerRow
                    companionSettingsSection
                    stallAndTreasurySection
                    journalAndCloudSection
                    localDataSection
                }
                .padding(.horizontal, 16)
                .padding(.top, UIDevice.current.userInterfaceIdiom == .pad ? 24 : 12)
                .padding(.bottom, 48)
            }
            .safeAreaPadding(.bottom, 12)

            LinearGradient(
                colors: [
                    Palette.canvas,
                    Palette.canvas.opacity(0.92),
                    Palette.canvas.opacity(0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 18)
            .background(alignment: .top) {
                Palette.canvas
                    .ignoresSafeArea(edges: .top)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .task {
            await scheduler.refreshAuthorizationStatus()
        }
        .sheet(isPresented: $showShop, onDismiss: {
            if let key = shopStickerKey {
                shopStickerKey = nil
                app.shopStickerRequest = key
            }
        }) {
            NavigationStack {
                ShopView(trySticker: { key in
                    shopStickerKey = key
                    showShop = false
                })
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(app.text("common.close")) { showShop = false }
                    }
                }
            }
        }
        .sheet(isPresented: $showPrivacy) {
            PrivacySheet()
        }
        .sheet(isPresented: $showAnalyticsInfo) {
            AnalyticsPrivacyInfoSheet()
        }
        .alert(app.text("platform.shelf.renameTitle"), isPresented: $showRenameAlert) {
            TextField(app.text("platform.shelf.renamePlaceholder"), text: $renameDraft)
            Button(app.text("common.save")) {
                let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                app.penguin.state.name = String(trimmed.prefix(24))
                app.penguin.save()
                var snap = WidgetSnapshotStore.load()
                snap.penguinName = app.penguin.state.name
                WidgetSnapshotStore.save(snap)
                if scheduler.isEnabled {
                    Task {
                        _ = await scheduler.setDailyReminder(
                            enabled: true,
                            penguinName: app.penguin.state.name,
                            languageCode: app.languageCode,
                            quietMode: app.penguin.state.quietMode
                        )
                    }
                }
            }
            Button(app.text("common.cancel"), role: .cancel) {}
        }
        .confirmationDialog(app.text("shelf.deleteAll"), isPresented: $confirmErase, titleVisibility: .visible) {
            Button(app.text("common.delete"), role: .destructive) { eraseJournal() }
            Button(app.text("common.cancel"), role: .cancel) {}
        } message: {
            Text(app.text("shelf.deleteAllBody"))
        }
    }

    // MARK: - Handwritten Header

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(app.text("shelf.title"))
                .font(PeelTypography.displayTitle)
                .foregroundStyle(Palette.ink)
            Spacer()
            FishChip(amount: app.commerce.balance) {
                app.showLedger = true
            }
        }
    }

    private func sectionHeader(_ key: String) -> some View {
        Text(app.text(key))
            .font(PeelTypography.sectionTitle)
            .foregroundStyle(Palette.ink)
            .padding(.leading, 4)
    }

    // MARK: - Section 1: Companion & Preferences (Live Mini Skeletal Pip!)

    private var companionSettingsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("platform.shelf.companionSection")

            // Penguin Name Row with live mini animated PenguinRigView!
            Button {
                PeelHaptics.soft(quietMode: quietMode)
                renameDraft = app.penguin.displayName
                showRenameAlert = true
            } label: {
                stationeryCard {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Palette.butterSoft.opacity(0.7))
                                .frame(width: 50, height: 50)
                                .overlay(Circle().strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 1))

                            PenguinRigView(
                                state: .waving,
                                outfitSlots: app.penguin.state.outfit,
                                stage: app.penguin.levelProgress.stage,
                                size: 46,
                                isInteractive: false,
                                showGroundShadow: false
                            )
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.text("platform.shelf.renamePenguin"))
                                .font(PeelTypography.body(size: 15.5, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                            Text(app.penguin.displayName)
                                .font(PeelTypography.handwrittenNote)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
            .buttonStyle(.plain)

            // Quiet Mode
            stationeryCard {
                Toggle(isOn: Binding(
                    get: { app.penguin.state.quietMode },
                    set: { enabled in
                        app.penguin.state.quietMode = enabled
                        app.penguin.save()
                        PeelHaptics.isQuietMode = enabled
                        var snap = WidgetSnapshotStore.load()
                        snap.quietMode = enabled
                        WidgetSnapshotStore.save(snap)
                        if scheduler.isEnabled {
                            Task {
                                _ = await scheduler.setDailyReminder(
                                    enabled: true,
                                    penguinName: app.penguin.state.name,
                                    languageCode: app.languageCode,
                                    quietMode: enabled
                                )
                            }
                        }
                    }
                )) {
                    HStack(spacing: 10) {
                        StickerArtwork(name: "stk_mood_sleepy", label: "", tint: Palette.lavenderSoft)
                            .frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.text("platform.shelf.quietMode"))
                                .font(PeelTypography.body(size: 15.5, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                            Text(app.text("platform.shelf.quietModeHint"))
                                .font(PeelTypography.caption)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                    }
                }
                .tint(Palette.lavender)
            }

            // Daily Reminders
            stationeryCard {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: Binding(
                        get: { scheduler.isEnabled },
                        set: { enabled in
                            Task {
                                _ = await scheduler.setDailyReminder(
                                    enabled: enabled,
                                    penguinName: app.penguin.state.name,
                                    languageCode: app.languageCode,
                                    quietMode: app.penguin.state.quietMode
                                )
                            }
                        }
                    )) {
                        HStack(spacing: 10) {
                            StickerArtwork(name: "stk_mood_star", label: "", tint: Palette.butterSoft)
                                .frame(width: 32, height: 32)
                            Text(app.text("platform.shelf.notifications"))
                                .font(PeelTypography.body(size: 15.5, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                        }
                    }
                    .tint(Palette.lavender)

                    if scheduler.isEnabled {
                        Divider().overlay(Palette.stitchLine.opacity(0.5))

                        DatePicker(
                            app.text("platform.shelf.notificationsTime"),
                            selection: Binding(
                                get: { scheduler.reminderDate },
                                set: { newDate in
                                    scheduler.reminderDate = newDate
                                    Task {
                                        _ = await scheduler.setDailyReminder(
                                            enabled: true,
                                            penguinName: app.penguin.state.name,
                                            languageCode: app.languageCode,
                                            quietMode: app.penguin.state.quietMode
                                        )
                                    }
                                }
                            ),
                            displayedComponents: .hourAndMinute
                        )
                        .font(PeelTypography.body(size: 14.5, weight: .medium))
                        .foregroundStyle(Palette.ink)

                        Toggle(app.text("platform.shelf.notificationsAdventure"), isOn: $scheduler.adventureEnabled)
                            .font(PeelTypography.body(size: 14.5, weight: .medium))
                            .tint(Palette.lavender)
                    }

                    if scheduler.authorizationStatus == .denied {
                        Text(app.text("platform.shelf.notificationsDenied"))
                            .font(PeelTypography.caption)
                            .foregroundStyle(Palette.coral)
                    }
                }
            }

            // Privacy-safe Analytics (Single-line row + compact ⓘ policy sheet)
            stationeryCard {
                HStack(spacing: 10) {
                    StickerArtwork(name: "stk_ui_paperclip_report", label: "", tint: Palette.sageSoft)
                        .frame(width: 32, height: 32)

                    Text(app.text("shelf.analyticsAllowTitle"))
                        .font(PeelTypography.body(size: 15.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)

                    Button {
                        PeelHaptics.soft(quietMode: quietMode)
                        showAnalyticsInfo = true
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(minWidth: 32, minHeight: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.text("shelf.analyticsAllowTitle"))

                    Spacer(minLength: 4)

                    Toggle("", isOn: Binding(
                        get: { !analytics.isOptedOut },
                        set: { allow in
                            analytics.isOptedOut = !allow
                        }
                    ))
                    .labelsHidden()
                    .tint(Palette.lavender)
                }
            }

            appleIntelligenceRow
        }
    }

    @ViewBuilder
    private var appleIntelligenceRow: some View {
        #if canImport(FoundationModels)
        if #available(iOS 26, *), SystemLanguageModel.default.availability == .available {
            stationeryCard {
                Toggle(isOn: $appleIntelligenceEnabled) {
                    HStack(spacing: 10) {
                        StickerArtwork(name: "stk_mood_writing", label: "", tint: Palette.glacierSoft)
                            .frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.text("platform.shelf.appleIntelligence"))
                                .font(PeelTypography.body(size: 15.5, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                            Text(app.text("platform.shelf.appleIntelligenceHint"))
                                .font(PeelTypography.caption)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                    }
                }
                .tint(Palette.lavender)
                .onChange(of: appleIntelligenceEnabled) { _, newValue in
                    UserDefaults.standard.set(newValue, forKey: "peel.ai.penguinNote.enabled")
                }
            }
        }
        #endif
    }

    // MARK: - Section 2: Stall & Treasury

    private var stallAndTreasurySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("shelfv2.section.stall")

            rowButton(
                app.text("shopv2.stallTitle"),
                detail: nil,
                assetName: UIStickerAsset.shopStorefront.rawValue,
                tint: Palette.butterSoft
            ) {
                showShop = true
            }

            rowButton(
                app.text("shelf.ledger"),
                detail: app.format("shop.balance", app.commerce.balance),
                assetName: UIStickerAsset.badgeFishCoin.rawValue,
                tint: Palette.butterSoft
            ) {
                app.showLedger = true
            }

            rowButton(
                app.text("shelf.pro"),
                detail: app.commerce.isPro ? app.text("paywall.current") : nil,
                assetName: UIStickerAsset.badgeProCrown.rawValue,
                tint: Palette.lavenderSoft
            ) {
                app.showPaywall = true
            }
        }
    }

    // MARK: - Section 3: Journal & Cloud

    private var journalAndCloudSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("shelfv2.section.stationery")

            languageRow

            icloudRow

            rowButton(
                app.text("shelf.privacy"),
                detail: UserDefaults.standard.bool(forKey: "peel.lock.on") ? app.text("privacy.activeBadge") : nil,
                assetName: UIStickerAsset.navJournal.rawValue,
                tint: Palette.sageSoft
            ) {
                showPrivacy = true
            }

            Button {
                PeelHaptics.soft(quietMode: quietMode)
                UIPasteboard.general.string = app.commerce.profile.displayCode
                app.showToast(app.text("shelf.copied"))
            } label: {
                stationeryRow(
                    title: app.text("shelf.code"),
                    detail: app.commerce.profile.displayCode,
                    assetName: "stk_ui_paperclip_report",
                    tint: Palette.butterSoft
                )
            }
            .buttonStyle(.plain)

            appleRow

            if let syncError = app.syncError {
                Text(syncError)
                    .font(PeelTypography.caption)
                    .foregroundStyle(Palette.coral)
                    .padding(.horizontal, 4)
            }
        }
    }

    private var languageRow: some View {
        stationeryCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    StickerArtwork(name: "stk_ui_world_map", label: "", tint: Palette.glacierSoft)
                        .frame(width: 28, height: 28)
                    Text(app.text("shelf.language"))
                        .font(PeelTypography.body(size: 15.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(languages, id: \.0) { code, name in
                            let selected = app.languageCode == code
                            Button {
                                PeelHaptics.selection(quietMode: quietMode)
                                app.setLanguage(code)
                            } label: {
                                Text(name)
                                    .font(PeelTypography.body(size: 13.5, weight: selected ? .bold : .semibold))
                                    .foregroundStyle(selected ? Palette.stickerWhite : Palette.ink)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 13)
                                    .frame(minHeight: 36)
                                    .background(selected ? Palette.lavender : Palette.canvas, in: Capsule())
                                    .overlay(
                                        Capsule().strokeBorder(
                                            selected ? Palette.stickerWhite.opacity(0.55) : Palette.stitchLine.opacity(0.8),
                                            style: selected ? StrokeStyle(lineWidth: 1, dash: [3.5, 2.5]) : StrokeStyle(lineWidth: 1)
                                        )
                                    )
                                    .frame(minHeight: 44)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.leading, 2)
                    .padding(.trailing, 18)
                }
            }
        }
    }

    private var icloudRow: some View {
        stationeryCard {
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: Binding(
                    get: { app.cloudSyncOn },
                    set: { app.setCloudSync($0) }
                )) {
                    HStack(spacing: 10) {
                        StickerArtwork(name: "stk_ui_cloud_sync", label: "", tint: Palette.glacierSoft)
                            .frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.text("shelf.icloud"))
                                .font(PeelTypography.body(size: 15.5, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                            Text(app.cloudSyncOn ? app.text("shelf.icloudOn") : app.text("shelf.icloudOff"))
                                .font(PeelTypography.caption)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                    }
                }
                .tint(Palette.lavender)
                if let error = app.syncError {
                    Text(error)
                        .font(PeelTypography.caption)
                        .foregroundStyle(Palette.coral)
                }
            }
        }
    }

    private var appleRow: some View {
        stationeryCard {
            VStack(alignment: .leading, spacing: 8) {
                if app.commerce.profile.appleSub.isEmpty {
                    SignInWithAppleButton(.signIn) { request in
                        let raw = AppleNonce.random()
                        appleNonce = raw
                        request.requestedScopes = []
                        request.nonce = AppleNonce.sha256(raw)
                    } onCompletion: { result in
                        guard case .success(let auth) = result,
                              let credential = auth.credential as? ASAuthorizationAppleIDCredential,
                              let tokenData = credential.identityToken,
                              let token = String(data: tokenData, encoding: .utf8) else { return }
                        let nonce = appleNonce
                        Task { await app.commerce.linkApple(sub: credential.user, identityToken: token, nonce: nonce) }
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .whiteOutline : .black)
                    .frame(height: 44)
                    .clipShape(Capsule())
                    .id("apple-\(colorScheme == .dark ? "dark" : "light")-\(app.languageCode)")
                } else {
                    HStack(spacing: 10) {
                        StickerImageView(asset: .badgeCloudSynced, size: CGSize(width: 30, height: 30))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.text("shelf.appleOn"))
                                .font(PeelTypography.body(size: 15.5, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                            Text(app.text("shelf.linkedNote"))
                                .font(PeelTypography.caption)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Section 4: Local Data & Debug

    private var localDataSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("shelfv2.section.danger")

            StitchedPillButton(app.text("shelf.deleteAll"), role: .danger, fullWidth: true) {
                confirmErase = true
            }
        }
    }

    // MARK: - Warm Tactile Stationery Primitives

    private func stationeryCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Palette.paperCream)
                    PaperGrainOverlay(opacity: 0.04, seed: 0x4341_5244)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Palette.stitchLine.opacity(0.75), lineWidth: 1)
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .inset(by: 3.5)
                        .strokeBorder(
                            Palette.stitchLine.opacity(0.42),
                            style: StrokeStyle(lineWidth: 0.85, dash: [4, 3])
                        )
                }
                .shadow(color: Palette.shadow.opacity(0.09), radius: 6, x: 0, y: 2.5)
            }
    }

    private func rowButton(_ title: String, detail: String?, assetName: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button {
            PeelHaptics.soft(quietMode: quietMode)
            action()
        } label: {
            stationeryRow(title: title, detail: detail, assetName: assetName, tint: tint)
        }
        .buttonStyle(.plain)
    }

    private func stationeryRow(title: String, detail: String?, assetName: String, tint: Color) -> some View {
        stationeryCard {
            HStack(spacing: 12) {
                StickerArtwork(name: assetName, label: "", tint: tint)
                    .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(PeelTypography.body(size: 15.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(PeelTypography.caption)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
    }

    private func eraseJournal() {
        let folders = (try? context.fetch(FetchDescriptor<JournalFolder>())) ?? []
        let entries = (try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []
        let jars = (try? context.fetch(FetchDescriptor<StickerJarRecord>())) ?? []
        for entry in entries { context.delete(entry) }
        for folder in folders { context.delete(folder) }
        for jar in jars { context.delete(jar) }
        try? context.save()
        app.refreshWidgetSnapshot()
    }
}

private enum AppleNonce {
    static func random(length: Int = 32) -> String {
        let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var output = ""
        while output.count < length {
            var byte: UInt8 = 0
            guard SecRandomCopyBytes(kSecRandomDefault, 1, &byte) == errSecSuccess else { continue }
            if byte < alphabet.count {
                output.append(alphabet[Int(byte)])
            }
        }
        return output
    }

    static func sha256(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

private struct PrivacySheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var first = ""
    @State private var second = ""
    @State private var mismatch = false
    @State private var lockOn = UserDefaults.standard.bool(forKey: "peel.lock.on")
    @State private var faceOn = UserDefaults.standard.bool(forKey: "peel.face.on")

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 16) {
                    DeckledPaperCard(fill: Palette.paperCream, padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16), seed: 13) {
                        Toggle(app.text("privacy.enable"), isOn: $lockOn)
                            .font(PeelTypography.body(size: 16, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .tint(Palette.lavender)
                            .onChange(of: lockOn) { _, enabled in
                                if !enabled {
                                    PrivacyPIN.clear()
                                    UserDefaults.standard.set(false, forKey: "peel.lock.on")
                                    UserDefaults.standard.set(false, forKey: "peel.face.on")
                                    faceOn = false
                                    app.isLocked = false
                                }
                            }
                    }

                    if lockOn {
                        PinBulletInputField(
                            placeholder: app.text("privacy.set"),
                            text: $first
                        )
                        PinBulletInputField(
                            placeholder: app.text("privacy.confirm"),
                            text: $second
                        )
                        if mismatch {
                            Text(app.text("privacy.mismatch"))
                                .font(PeelTypography.caption)
                                .foregroundStyle(Palette.coral)
                        }
                        StitchedPillButton(app.text("common.save"), role: .primary, fullWidth: true) {
                            savePIN()
                        }
                        DeckledPaperCard(fill: Palette.paperCream, padding: EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16), seed: 17) {
                            Toggle(app.text("privacy.face"), isOn: $faceOn)
                                .font(PeelTypography.body(size: 15.5, weight: .medium))
                                .foregroundStyle(Palette.ink)
                                .tint(Palette.lavender)
                                .onChange(of: faceOn) { _, enabled in
                                    guard PrivacyPIN.hasPIN else {
                                        faceOn = false
                                        return
                                    }
                                    UserDefaults.standard.set(enabled, forKey: "peel.face.on")
                                }
                        }
                    }
                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle(app.text("privacy.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func savePIN() {
        let a = first.filter(\.isNumber)
        let b = second.filter(\.isNumber)
        guard (4...6).contains(a.count), a == b else {
            mismatch = true
            return
        }
        PrivacyPIN.set(a)
        UserDefaults.standard.set(true, forKey: "peel.lock.on")
        mismatch = false
        first = ""
        second = ""
        app.refreshWidgetSnapshot()
        app.showToast(app.text("privacy.saved"))
        dismiss()
    }
}

private struct AnalyticsPrivacyInfoSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 16) {
                    DeckledPaperCard(
                        fill: Palette.paperCream,
                        padding: EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18),
                        seed: 23
                    ) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "lock.shield.fill")
                                    .foregroundStyle(Palette.waxSage)
                                    .font(.system(size: 18, weight: .semibold))
                                Text(app.text("shelf.analyticsAllowTitle"))
                                    .font(PeelTypography.cardTitle)
                                    .foregroundStyle(Palette.ink)
                            }
                            Text(app.text("shelf.analyticsPolicySheetBody"))
                                .font(PeelTypography.body(size: 14.5, weight: .regular))
                                .foregroundStyle(Palette.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle(app.text("shelf.analyticsAllowTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
        }
        .presentationDetents([.height(260), .medium])
    }
}

private struct PinBulletInputField: View {
    let placeholder: String
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Palette.paperCream)
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onTapGesture {
                    isFocused = true
                }

            TextField(
                placeholder,
                text: Binding(
                    get: { text },
                    set: { updated in
                        let filtered = String(updated.filter(\.isNumber).prefix(6))
                        if filtered != text {
                            text = filtered
                        }
                    }
                )
            )
            .keyboardType(.numberPad)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .focused($isFocused)
            .foregroundStyle(.clear)
            .tint(.clear)
            .opacity(0.015)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 46)
            .accessibilityLabel(placeholder)
            .accessibilityValue(String(repeating: "•", count: text.count))

            HStack(spacing: 8) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(PeelTypography.body(size: 15, weight: .regular))
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                } else {
                    ForEach(0..<text.count, id: \.self) { _ in
                        Circle()
                            .fill(Palette.ink)
                            .frame(width: 9.5, height: 9.5)
                    }
                }
                if isFocused {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Palette.lavender)
                        .frame(width: 2, height: 18)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .frame(minHeight: 46)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isFocused ? Palette.lavender : Palette.stitchLine, lineWidth: isFocused ? 1.4 : 1.1)
                .allowsHitTesting(false)
        )
    }
}
