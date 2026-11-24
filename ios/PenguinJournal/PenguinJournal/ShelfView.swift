import AuthenticationServices
import CryptoKit
import Security
import SwiftData
import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

struct ShelfView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @State private var showShop = false
    @State private var shopStickerKey: String?
    @State private var showPrivacy = false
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

    var body: some View {
        let _ = app.commerce.snapshot
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(app.text("shelf.title"))
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                Button {
                    UIPasteboard.general.string = app.commerce.profile.displayCode
                    app.showToast(app.text("shelf.copied"))
                } label: {
                    row(app.text("shelf.code"), detail: app.commerce.profile.displayCode, asset: .badgeFishCoin)
                }
                .buttonStyle(.plain)
                languageRow
                companionSettingsSection
                rowButton(app.text("shelf.privacy"), detail: UserDefaults.standard.bool(forKey: "peel.lock.on") ? app.text("privacy.enable") : nil, asset: .navJournal) {
                    showPrivacy = true
                }
                rowButton(app.text("shelf.ledger"), detail: app.format("shop.balance", app.commerce.balance), asset: .badgeFishCoin) {
                    app.showLedger = true
                }
                rowButton(app.text("shelf.pro"), detail: app.commerce.isPro ? app.text("paywall.current") : app.text("cloud.upgrade"), asset: .badgeProCrown) {
                    app.showPaywall = true
                }
                appleRow
                icloudRow
                rowButton(app.text("shop.title"), detail: nil, asset: .shopStorefront) {
                    showShop = true
                }
                if let syncError = app.syncError {
                    Text(syncError)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Palette.coral)
                }
                Button(app.text("shelf.deleteAll"), role: .destructive) {
                    confirmErase = true
                }
                .buttonStyle(PaperButtonStyle(role: .danger))
                .padding(.top, 8)
                #if DEBUG
                Toggle(isOn: Binding(
                    get: { app.commerce.profile.proSource == "debug" && app.commerce.isPro },
                    set: { app.commerce.setPreviewPro($0) }
                )) {
                    Text(app.text("shelf.previewPro"))
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Palette.ink)
                }
                .tint(Palette.lavender)
                #endif
            }
            .padding(16)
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

    private var companionSettingsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(app.text("platform.shelf.companionSection"))
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(Palette.inkSecondary)

            rowButton(
                app.text("platform.shelf.renamePenguin"),
                detail: app.penguin.state.name,
                asset: .penguinIdle
            ) {
                renameDraft = app.penguin.state.name
                showRenameAlert = true
            }

            settingsCard {
                Toggle(isOn: Binding(
                    get: { app.penguin.state.quietMode },
                    set: { enabled in
                        app.penguin.state.quietMode = enabled
                        app.penguin.save()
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
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.text("platform.shelf.quietMode"))
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .foregroundStyle(Palette.ink)
                        Text(app.text("platform.shelf.quietModeHint"))
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                .tint(Palette.lavender)
            }

            settingsCard {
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
                        VStack(alignment: .leading, spacing: 3) {
                            Text(app.text("platform.shelf.notifications"))
                                .font(.system(.body, design: .rounded).weight(.semibold))
                                .foregroundStyle(Palette.ink)
                            Text(app.text("platform.shelf.notificationsHint"))
                                .font(.system(.caption, design: .rounded))
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                    .tint(Palette.lavender)

                    if scheduler.isEnabled {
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
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Palette.ink)

                        Toggle(app.text("platform.shelf.notificationsAdventure"), isOn: $scheduler.adventureEnabled)
                            .font(.system(.subheadline, design: .rounded))
                            .tint(Palette.lavender)
                    }

                    if scheduler.authorizationStatus == .denied {
                        Text(app.text("platform.shelf.notificationsDenied"))
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Palette.coral)
                    }
                }
            }

            settingsCard {
                Toggle(isOn: $analytics.isOptedOut) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.text("platform.shelf.analyticsOptOut"))
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .foregroundStyle(Palette.ink)
                        Text(app.text("platform.shelf.analyticsHint"))
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                .tint(Palette.lavender)
            }

            appleIntelligenceRow
        }
    }

    @ViewBuilder
    private var appleIntelligenceRow: some View {
        #if canImport(FoundationModels)
        if #available(iOS 26, *), SystemLanguageModel.default.availability == .available {
            settingsCard {
                Toggle(isOn: $appleIntelligenceEnabled) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.text("platform.shelf.appleIntelligence"))
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .foregroundStyle(Palette.ink)
                        Text(app.text("platform.shelf.appleIntelligenceHint"))
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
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

    private func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private var languageRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(app.text("shelf.language"))
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(Palette.inkSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(languages, id: \.0) { code, name in
                        Button(name) { app.setLanguage(code) }
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(app.languageCode == code ? Palette.lavender.opacity(0.35) : Palette.surface, in: Capsule())
                            .overlay(Capsule().strokeBorder(Palette.line, lineWidth: 1))
                    }
                }
            }
        }
        .padding(12)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private var appleRow: some View {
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
                .signInWithAppleButtonStyle(.black)
                .frame(height: 44)
            } else {
                Text(app.text("shelf.appleOn"))
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Text(app.text("shelf.linkedNote"))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private var icloudRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(
                get: { app.cloudSyncOn },
                set: { app.setCloudSync($0) }
            )) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.text("shelf.icloud"))
                        .font(.system(.body, design: .rounded).weight(.semibold))
                        .foregroundStyle(Palette.ink)
                    Text(app.cloudSyncOn ? app.text("shelf.icloudOn") : app.text("shelf.icloudOff"))
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
            .tint(Palette.lavender)
            if let error = app.syncError {
                Text(error).font(.footnote).foregroundStyle(Palette.coral)
            }
        }
        .padding(12)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private func rowButton(_ title: String, detail: String?, asset: UIStickerAsset, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            row(title, detail: detail, asset: asset)
        }
        .buttonStyle(.plain)
    }

    private func row(_ title: String, detail: String?, asset: UIStickerAsset) -> some View {
        HStack(spacing: 12) {
            StickerImageView(asset: asset, size: CGSize(width: 32, height: 32))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                if let detail {
                    Text(detail)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(2)
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.inkTertiary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private func eraseJournal() {
        let folders = (try? context.fetch(FetchDescriptor<JournalFolder>())) ?? []
        let entries = (try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []
        let jars = (try? context.fetch(FetchDescriptor<StickerJarRecord>())) ?? []
        for entry in entries { context.delete(entry) }
        for folder in folders { context.delete(folder) }
        for jar in jars { context.delete(jar) }
        try? context.save()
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
            VStack(alignment: .leading, spacing: 16) {
                Toggle(app.text("privacy.enable"), isOn: $lockOn)
                    .font(.system(.body, design: .rounded))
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
                if lockOn {
                    SecureField(app.text("privacy.set"), text: $first)
                        .keyboardType(.numberPad)
                        .fieldChrome()
                    SecureField(app.text("privacy.confirm"), text: $second)
                        .keyboardType(.numberPad)
                        .fieldChrome()
                    if mismatch {
                        Text(app.text("privacy.mismatch"))
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Palette.coral)
                    }
                    Button(app.text("common.save")) { savePIN() }
                        .buttonStyle(PaperButtonStyle())
                    Toggle(app.text("privacy.face"), isOn: $faceOn)
                        .font(.system(.body, design: .rounded))
                        .tint(Palette.lavender)
                        .onChange(of: faceOn) { _, enabled in
                            guard PrivacyPIN.hasPIN else {
                                faceOn = false
                                return
                            }
                            UserDefaults.standard.set(enabled, forKey: "peel.face.on")
                        }
                }
                Spacer()
            }
            .padding(20)
            .background(Palette.canvas)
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
        app.showToast(app.text("privacy.enable"))
    }
}

private extension View {
    func fieldChrome() -> some View {
        self
            .font(.system(.body, design: .rounded).monospacedDigit())
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }
}
