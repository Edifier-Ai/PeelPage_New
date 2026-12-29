import AuthenticationServices
import CryptoKit
import LocalAuthentication
import PenguinCore
import Security
import StoreKit
import SwiftData
import SwiftUI
import UIKit
#if canImport(FoundationModels)
import FoundationModels
#endif

typealias ShelfView = SettingsSheet

struct SettingsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var showPaywall = false
    @State private var showPrivacy = false
    @State private var showManageSubscriptions = false
    @State private var showAnalyticsInfo = false
    @State private var confirmErase = false
    @State private var confirmDeleteAccount = false
    @State private var isDeletingAccount = false
    @State private var showReportAdDialog = false
    @State private var reportAdDetails = ""
    @State private var isReportingAd = false
    @State private var appleNonce = ""
    @State private var scheduler = NotificationScheduler.shared
    @State private var analytics = AnalyticsService.shared
    @State private var appleIntelligenceEnabled = UserDefaults.standard.bool(forKey: "peel.ai.penguinNote.enabled")
    @State private var privacyLockOn = UserDefaults.standard.bool(forKey: "peel.lock.on")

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

    private var currentLanguageDisplayName: String {
        languages.first(where: { $0.0 == app.languageCode })?.1 ?? "English"
    }

    private var appVersionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.2.3"
        return "PeelPage v\(version)"
    }

    private func deviceAdaptedText(_ key: String) -> String {
        let raw = app.text(key)
        if UIDevice.current.userInterfaceIdiom == .pad {
            return raw.replacingOccurrences(of: "iPhone", with: "iPad")
        }
        return raw
    }

    var body: some View {
        let _ = app.commerce.snapshot

        ZStack(alignment: .top) {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.055, seed: 0x5348_4C46))
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 6)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        accountAndCloudSection
                        preferencesAndRemindersSection
                        privacyAndDataSection
                        supportFooter
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 28)
                }
            }
        }
        .environment(\.locale, Locale(identifier: app.systemLocaleIdentifier))
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task {
            privacyLockOn = UserDefaults.standard.bool(forKey: "peel.lock.on") && PrivacyPIN.hasPIN
            await scheduler.refreshAuthorizationStatus()
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .sheet(isPresented: $showPrivacy, onDismiss: {
            privacyLockOn = UserDefaults.standard.bool(forKey: "peel.lock.on") && PrivacyPIN.hasPIN
        }) {
            PrivacySheet()
        }
        .sheet(isPresented: $showAnalyticsInfo) {
            AnalyticsPrivacyInfoSheet()
        }
        .manageSubscriptionsSheet(isPresented: $showManageSubscriptions)
        .confirmationDialog(deviceAdaptedText("shelf.deleteAll"), isPresented: $confirmErase, titleVisibility: .visible) {
            Button(app.text("common.delete"), role: .destructive) { eraseJournal() }
            Button(app.text("common.cancel"), role: .cancel) {}
        } message: {
            Text(deviceAdaptedText("shelf.deleteAllBody"))
        }
        .confirmationDialog(app.text("shelf.deleteAccount"), isPresented: $confirmDeleteAccount, titleVisibility: .visible) {
            Button(app.text("common.delete"), role: .destructive) { deleteCloudAccount() }
            Button(app.text("common.cancel"), role: .cancel) {}
        } message: {
            Text(app.text("shelf.deleteAccountBody"))
        }
        .alert(app.text("settings.reportAd"), isPresented: $showReportAdDialog) {
            TextField(app.text("settings.reportAdPlaceholder"), text: $reportAdDetails)
            Button(app.text("common.done")) {
                submitInappropriateAdReport()
            }
            Button(app.text("common.cancel"), role: .cancel) {
                reportAdDetails = ""
            }
        } message: {
            Text(app.text("settings.reportAdBody"))
        }
    }

    // MARK: - Sheet Header

    private var topBar: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(app.text("settings.title"))
                .font(PeelTypography.pageTitle)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)

            Spacer()

            Button {
                PeelHaptics.soft(quietMode: quietMode)
                app.showSettings = false
                dismiss()
            } label: {
                HStack(spacing: 5) {
                    Text(app.text("common.close"))
                        .font(PeelTypography.body(size: 14, weight: .semibold))
                        .lineLimit(1)
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .bold))
                }
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(Palette.paperCream.opacity(0.96), in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.75), lineWidth: 1))
                .shadow(color: Palette.shadow.opacity(0.10), radius: 3, x: 0, y: 1.5)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(StickerPressStyle())
            .accessibilityLabel(app.text("common.close"))
        }
    }

    private func sectionHeader(_ key: String) -> some View {
        Text(app.text(key))
            .font(PeelTypography.sectionTitle)
            .foregroundStyle(Palette.ink)
            .padding(.leading, 4)
    }

    // MARK: - Section 1: Account & Cloud Sync

    private var accountAndCloudSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("settings.section.account")

            stationeryGroupCard {
                // 1. PeelPage Pro
                let proStatus = app.commerce.membershipStatus()
                Button {
                    PeelHaptics.soft(quietMode: quietMode)
                    showPaywall = true
                } label: {
                    HStack(spacing: 11) {
                        StickerArtwork(name: UIStickerAsset.badgeProCrown.rawValue, label: "", tint: Palette.lavenderSoft)
                            .frame(width: 28, height: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.text("shelf.pro"))
                                .font(PeelTypography.body(size: 15.5, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                            if let subtitle = proStatusSubtitle(proStatus) {
                                Text(subtitle)
                                    .font(PeelTypography.caption)
                                    .foregroundStyle(proStatus.alertKind == .expiringSoon ? Palette.coral : Palette.inkSecondary)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        Spacer(minLength: 6)

                        if proStatus.isPro {
                            statusCapsule(text: app.text("paywall.current"), fill: Palette.sageSoft, textColor: Palette.waxSage)
                        } else {
                            statusCapsule(text: "Pro", fill: Palette.lavenderSoft, textColor: Palette.lavender)
                        }

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if proStatus.isPro && !proStatus.isLifetime && proStatus.tier != .adminGrant {
                    groupDivider

                    Button {
                        PeelHaptics.soft(quietMode: quietMode)
                        showManageSubscriptions = true
                    } label: {
                        HStack(spacing: 11) {
                            StationeryIconMedallion(systemName: "creditcard", tint: Palette.lavender, size: 28, iconSize: 13.5)

                            Text(app.text("android.paywall.manageSubscription"))
                                .font(PeelTypography.body(size: 15.5, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)

                            Spacer(minLength: 6)

                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                groupDivider

                // 2. Apple ID Binding
                appleRow

                groupDivider

                // 3. iCloud Sync
                icloudRow
            }
        }
    }

    private var appleRow: some View {
        Group {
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
                    let authCode = credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
                    Task {
                        await app.commerce.linkApple(
                            sub: credential.user,
                            identityToken: token,
                            nonce: nonce,
                            authorizationCode: authCode
                        )
                        if let err = app.commerce.shopError, !err.isEmpty {
                            app.showToast(err)
                        }
                        await Billing.refresh(app: app)
                    }
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .whiteOutline : .black)
                .frame(height: 42)
                .clipShape(Capsule())
                .padding(.vertical, 3)
                .id("apple-\(colorScheme == .dark ? "dark" : "light")-\(app.languageCode)")
            } else {
                HStack(spacing: 11) {
                    StickerImageView(asset: .badgeCloudSynced, size: CGSize(width: 28, height: 28))

                    Text(app.text("shelf.appleOn"))
                        .font(PeelTypography.body(size: 15.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    StationeryCheckBadgeIcon(checked: true, style: .sage, size: 18)
                }
                .frame(minHeight: 44)
            }
        }
    }

    private var icloudRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(
                get: { app.cloudSyncOn },
                set: { enabled in
                    if enabled && !app.commerce.isPro {
                        showPaywall = true
                    } else {
                        app.setCloudSync(enabled)
                    }
                }
            )) {
                HStack(spacing: 11) {
                    StickerArtwork(name: "stk_ui_cloud_sync", label: "", tint: Palette.glacierSoft)
                        .frame(width: 28, height: 28)
                    Text(app.text("shelf.icloud"))
                        .font(PeelTypography.body(size: 15.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                }
            }
            .tint(Palette.lavender)
            .frame(minHeight: 44)

            if let error = app.syncError {
                Text(error)
                    .font(PeelTypography.caption)
                    .foregroundStyle(Palette.coral)
            }
        }
    }

    // MARK: - Section 2: Preferences & Reminders

    private var preferencesAndRemindersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("settings.section.preferences")

            stationeryGroupCard {
                // 1. Daily Reminders
                VStack(alignment: .leading, spacing: 8) {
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
                        HStack(spacing: 11) {
                            StickerArtwork(name: "stk_mood_star", label: "", tint: Palette.butterSoft)
                                .frame(width: 28, height: 28)
                            Text(app.text("platform.shelf.notifications"))
                                .font(PeelTypography.body(size: 15.5, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                        }
                    }
                    .tint(Palette.lavender)
                    .frame(minHeight: 44)

                    if scheduler.isEnabled {
                        Divider().overlay(Palette.stitchLine.opacity(0.45))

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
                        .padding(.leading, 39)

                        Toggle(app.text("platform.shelf.notificationsAdventure"), isOn: $scheduler.adventureEnabled)
                            .font(PeelTypography.body(size: 14.5, weight: .medium))
                            .foregroundStyle(Palette.ink)
                            .tint(Palette.lavender)
                            .padding(.leading, 39)
                    }

                    if scheduler.authorizationStatus == .denied {
                        Text(app.text("platform.shelf.notificationsDenied"))
                            .font(PeelTypography.caption)
                            .foregroundStyle(Palette.coral)
                            .padding(.leading, 39)
                    }
                }

                groupDivider

                // 2. Quiet Mode (single-line, zero redundant subtitle)
                Toggle(isOn: Binding(
                    get: { app.penguin.state.quietMode },
                    set: { enabled in
                        app.penguin.setQuietMode(enabled)
                        SoundPlayer.shared.syncQuietMode(enabled)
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
                    HStack(spacing: 11) {
                        StickerArtwork(name: "stk_mood_sleepy", label: "", tint: Palette.lavenderSoft)
                            .frame(width: 28, height: 28)
                        Text(app.text("platform.shelf.quietMode"))
                            .font(PeelTypography.body(size: 15.5, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                    }
                }
                .tint(Palette.lavender)
                .frame(minHeight: 44)

                appleIntelligenceGroupRows

                groupDivider

                // 4. Compact Single-Line Language Menu
                languageMenuRow
            }
        }
    }

    @ViewBuilder
    private var appleIntelligenceGroupRows: some View {
        #if canImport(FoundationModels)
        if #available(iOS 26, *), SystemLanguageModel.default.availability == .available {
            groupDivider

            Toggle(isOn: $appleIntelligenceEnabled) {
                HStack(spacing: 11) {
                    StickerArtwork(name: "stk_mood_writing", label: "", tint: Palette.glacierSoft)
                        .frame(width: 28, height: 28)
                    Text(app.text("platform.shelf.appleIntelligence"))
                        .font(PeelTypography.body(size: 15.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Palette.lavender)
            .frame(minHeight: 44)
            .onChange(of: appleIntelligenceEnabled) { _, newValue in
                UserDefaults.standard.set(newValue, forKey: "peel.ai.penguinNote.enabled")
            }
        }
        #endif
    }

    private var languageMenuRow: some View {
        HStack(spacing: 11) {
            StickerArtwork(name: "stk_ui_world_map", label: "", tint: Palette.glacierSoft)
                .frame(width: 28, height: 28)

            Text(app.text("shelf.language"))
                .font(PeelTypography.body(size: 15.5, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)

            Spacer(minLength: 8)

            Menu {
                ForEach(languages, id: \.0) { code, name in
                    Button {
                        PeelHaptics.selection(quietMode: quietMode)
                        app.setLanguage(code)
                    } label: {
                        if app.languageCode == code {
                            Label(name, systemImage: "checkmark")
                        } else {
                            Text(name)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(currentLanguageDisplayName)
                        .font(PeelTypography.body(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Palette.inkSecondary)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background(Palette.canvas, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.75), lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .menuOrder(.fixed)
        }
        .frame(minHeight: 44)
    }

    // MARK: - Section 3: Privacy & Data

    private var privacyAndDataSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("settings.section.privacy")

            stationeryGroupCard {
                // 1. Privacy Lock
                Button {
                    PeelHaptics.soft(quietMode: quietMode)
                    showPrivacy = true
                } label: {
                    HStack(spacing: 11) {
                        StationeryLockShieldIcon(size: 28)

                        Text(app.text("shelf.privacy"))
                            .font(PeelTypography.body(size: 15.5, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)

                        Spacer(minLength: 6)

                        if privacyLockOn {
                            statusCapsule(text: app.text("privacy.activeBadge"), fill: Palette.sageSoft, textColor: Palette.waxSage)
                        }

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                groupDivider

                // 2. Anonymous Usage Stats + ⓘ Policy Modal
                HStack(spacing: 10) {
                    StickerArtwork(name: "stk_ui_paperclip_report", label: "", tint: Palette.sageSoft)
                        .frame(width: 28, height: 28)

                    Text(app.text("shelf.analyticsAllowTitle"))
                        .font(PeelTypography.body(size: 15.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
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
                .frame(minHeight: 44)

                if UmpConsentManager.shared.isPrivacyOptionsRequired {
                    groupDivider

                    Button {
                        PeelHaptics.soft(quietMode: quietMode)
                        Task {
                            _ = await UmpConsentManager.shared.showPrivacyOptionsForm(
                                from: TopOnAdManager.topViewController()
                            )
                        }
                    } label: {
                        HStack(spacing: 11) {
                            StickerArtwork(name: "stk_ui_world_map", label: "", tint: Palette.glacierSoft)
                                .frame(width: 28, height: 28)

                            Text(adPrivacyOptionsTitle)
                                .font(PeelTypography.body(size: 15.5, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)

                            Spacer(minLength: 6)

                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if !app.commerce.isPro && app.commerce.remote != nil {
                    groupDivider

                    Button {
                        PeelHaptics.soft(quietMode: quietMode)
                        reportAdDetails = ""
                        showReportAdDialog = true
                    } label: {
                        HStack(spacing: 11) {
                            StationeryIconMedallion(systemName: "flag", tint: Palette.coral, size: 28, iconSize: 13.5)

                            Text(app.text("settings.reportAd"))
                                .font(PeelTypography.body(size: 15.5, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                                .fixedSize(horizontal: false, vertical: true)

                            Spacer(minLength: 6)

                            if isReportingAd {
                                ProgressView()
                                    .scaleEffect(0.8)
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isReportingAd)
                }

                groupDivider

                // 3. Restrained Local Erase Row
                Button {
                    PeelHaptics.soft(quietMode: quietMode)
                    confirmErase = true
                } label: {
                    HStack(spacing: 11) {
                        StationeryIconMedallion(systemName: "trash", tint: Palette.coral, size: 28, iconSize: 13.5)

                        Text(deviceAdaptedText("shelf.deleteAll"))
                            .font(PeelTypography.body(size: 15.5, weight: .semibold))
                            .foregroundStyle(Palette.coral)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                groupDivider

                // 4. Delete Cloud Account Row
                Button {
                    PeelHaptics.soft(quietMode: quietMode)
                    confirmDeleteAccount = true
                } label: {
                    HStack(spacing: 11) {
                        StationeryIconMedallion(systemName: "person.crop.circle.badge.xmark", tint: Palette.coral, size: 28, iconSize: 13.5)

                        Text(app.text("shelf.deleteAccount"))
                            .font(PeelTypography.body(size: 15.5, weight: .semibold))
                            .foregroundStyle(Palette.coral)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 0)

                        if isDeletingAccount {
                            ProgressView()
                                .scaleEffect(0.8)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isDeletingAccount)
            }
        }
    }

    // MARK: - Compact Support Footer

    private var supportFooter: some View {
        VStack(spacing: 4) {
            if !app.commerce.profile.displayCode.isEmpty {
                Button {
                    PeelHaptics.soft(quietMode: quietMode)
                    UIPasteboard.general.string = app.commerce.profile.displayCode
                    app.showToast(app.text("shelf.copied"))
                } label: {
                    HStack(spacing: 5) {
                        Text("\(app.text("shelf.code")): \(app.commerce.profile.displayCode)")
                            .font(PeelTypography.caption)
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Link(destination: URL(string: "https://poyocraft.com/peelpage/privacy")!) {
                    Text(app.text("paywallv2.privacyLink"))
                        .font(PeelTypography.caption)
                        .underline()
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Text("·")
                    .font(PeelTypography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .accessibilityHidden(true)

                Link(destination: URL(string: "https://poyocraft.com/peelpage/terms")!) {
                    Text(app.text("paywallv2.termsLink"))
                        .font(PeelTypography.caption)
                        .underline()
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Link(destination: URL(string: "https://poyocraft.com/peelpage/account-deletion")!) {
                    Text(app.text("shelf.accountDeletionLink"))
                        .font(PeelTypography.caption)
                        .underline()
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Text("·")
                    .font(PeelTypography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .accessibilityHidden(true)

                Link(destination: URL(string: "https://poyocraft.com/peelpage/support")!) {
                    Text(app.text("shelf.supportLink"))
                        .font(PeelTypography.caption)
                        .underline()
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Text(appVersionText)
                .font(PeelTypography.caption)
                .foregroundStyle(Palette.inkTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
    }

    // MARK: - Warm Tactile Grouped Stationery Primitives

    private func stationeryGroupCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            content()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Palette.paperCream)
                PaperGrainOverlay(opacity: 0.04, seed: 0x4341_5244)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Palette.stitchLine.opacity(0.75), lineWidth: 1)
                RoundedRectangle(cornerRadius: 16.5, style: .continuous)
                    .inset(by: 3.5)
                    .strokeBorder(
                        Palette.stitchLine.opacity(0.40),
                        style: StrokeStyle(lineWidth: 0.85, dash: [4, 3])
                    )
            }
            .shadow(color: Palette.shadow.opacity(0.09), radius: 6, x: 0, y: 2.5)
        }
    }

    private var groupDivider: some View {
        Divider()
            .overlay(Palette.stitchLine.opacity(0.45))
            .padding(.leading, 39)
    }

    private func statusCapsule(text: String, fill: Color, textColor: Color) -> some View {
        Text(text)
            .font(PeelTypography.body(size: 12, weight: .bold))
            .foregroundStyle(textColor)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(fill, in: Capsule())
    }

    private func eraseJournal() {
        let context = app.journalContainer.mainContext
        let folders = (try? context.fetch(FetchDescriptor<JournalFolder>())) ?? []
        let entries = (try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []
        let jars = (try? context.fetch(FetchDescriptor<StickerJarRecord>())) ?? []
        for entry in entries { context.delete(entry) }
        for folder in folders { context.delete(folder) }
        for jar in jars { context.delete(jar) }
        try? context.save()
        AppModel.cleanupStaleExports(maxAgeSeconds: 0)
        app.refreshWidgetSnapshot()
    }

    private func proStatusSubtitle(_ status: ProMembershipStatus) -> String? {
        guard status.isPro else { return nil }
        if status.tier == .adminGrant {
            return app.text("android.paywall.adminGrant")
        }
        if status.isLifetime {
            return app.text("android.paywall.lifetimeForever")
        }
        if status.alertKind == .expiringSoon, let days = status.daysRemaining {
            return app.format("android.paywall.expiringSoon", "\(days)")
        }
        if let exp = status.expiresAt {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: app.systemLocaleIdentifier)
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            let formatted = formatter.string(from: exp)
            let key = status.isAutoRenewing ? "android.paywall.renewsOn" : "android.paywall.expiresOn"
            return app.format(key, formatted)
        }
        return nil
    }

    private var adPrivacyOptionsTitle: String {
        switch String(app.languageCode.prefix(2)).lowercased() {
        case "zh": return "广告隐私选项"
        case "ja": return "広告プライバシー設定"
        case "ko": return "광고 개인정보 옵션"
        case "de": return "Werbe-Datenschutzoptionen"
        case "fr": return "Options de confidentialité pub"
        case "es": return "Opciones de privacidad de anuncios"
        default: return "Ad privacy options"
        }
    }

    private func submitInappropriateAdReport() {
        guard !isReportingAd else { return }
        isReportingAd = true
        let details = reportAdDetails
        reportAdDetails = ""
        let lastAd = TopOnAdManager.shared.lastShownAd
        Task {
            let ok = await app.commerce.reportInappropriateAd(
                networkName: lastAd?.networkName,
                placementId: lastAd?.placementId,
                adFormat: lastAd?.adFormat,
                details: details
            )
            await MainActor.run {
                isReportingAd = false
                app.showToast(app.text(ok ? "settings.reportAdSubmitted" : "settings.reportAdFailed"))
            }
        }
    }

    private func deleteCloudAccount() {
        guard !isDeletingAccount else { return }
        isDeletingAccount = true
        let needsAppleRevoke = !app.commerce.profile.appleSub.isEmpty && app.commerce.remote != nil
        Task {
            var appleAuthCode: String? = nil
            if needsAppleRevoke {
                appleAuthCode = await AppleReauthAuthorizationHelper.requestAuthorizationCode()
                if appleAuthCode == nil {
                    await MainActor.run {
                        isDeletingAccount = false
                        app.showToast(app.text("shelf.deleteAccountFailed"))
                    }
                    return
                }
            }
            let deleted = await app.commerce.deleteCloudAccount(appleAuthorizationCode: appleAuthCode)
            await MainActor.run {
                isDeletingAccount = false
                if deleted {
                    app.penguin.reloadFromProfile()
                    app.refreshWidgetSnapshot()
                    app.showToast(app.text("shelf.deleteAccountSuccess"))
                } else {
                    app.showToast(app.text("shelf.deleteAccountFailed"))
                }
            }
        }
    }
}

@MainActor
private final class AppleReauthAuthorizationHelper: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private static var active: AppleReauthAuthorizationHelper?
    private var continuation: CheckedContinuation<String?, Never>?

    static func requestAuthorizationCode() async -> String? {
        await withCheckedContinuation { cont in
            let helper = AppleReauthAuthorizationHelper()
            helper.continuation = cont
            active = helper
            let request = ASAuthorizationAppleIDProvider().createRequest()
            request.requestedScopes = []
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = helper
            controller.presentationContextProvider = helper
            controller.performRequests()
        }
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
            ?? UIWindow()
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        let code: String?
        if let cred = authorization.credential as? ASAuthorizationAppleIDCredential,
           let codeData = cred.authorizationCode {
            code = String(data: codeData, encoding: .utf8)
        } else {
            code = nil
        }
        finish(with: code)
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        finish(with: nil)
    }

    private func finish(with code: String?) {
        let cont = continuation
        continuation = nil
        Self.active = nil
        cont?.resume(returning: code)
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
    @State private var hasActivePIN = PrivacyPIN.isLockEnabled
    @State private var lockOn = PrivacyPIN.isLockEnabled
    @State private var faceOn = UserDefaults.standard.bool(forKey: "peel.face.on")
    @State private var isVerifyingDisable = false
    @State private var verifyPin = ""
    @State private var verifyWrong = false
    @State private var currentPinForChange = ""
    @State private var currentPinWrong = false

    private var quietMode: Bool { app.penguin.state.quietMode }
    private var langPrefix: String { String(app.languageCode.prefix(2)).lowercased() }

    private var pinEnabledChangeLabel: String {
        let resolved = app.text("privacy.pinEnabledChange")
        if resolved != "privacy.pinEnabledChange" && !resolved.isEmpty {
            return resolved
        }
        switch langPrefix {
        case "zh": return "已启用 PIN（可修改）"
        case "ja": return "PIN設定済み（変更可）"
        case "ko": return "PIN 사용 중 (변경 가능)"
        case "de": return "PIN aktiv (änderbar)"
        case "fr": return "Code PIN actif (modifiable)"
        case "es": return "PIN activo (editable)"
        default: return "PIN enabled (editable)"
        }
    }

    private var verifyToDisableLabel: String {
        let resolved = app.text("privacy.verifyToDisable")
        if resolved != "privacy.verifyToDisable" && !resolved.isEmpty {
            return resolved
        }
        switch langPrefix {
        case "zh": return "请输入当前 PIN 以关闭隐私锁"
        case "ja": return "オフにするには現在のPINを入力"
        case "ko": return "잠금을 끄려면 현재 PIN을 입력하세요"
        case "de": return "Aktuelle PIN zum Deaktivieren eingeben"
        case "fr": return "Entrez le PIN actuel pour désactiver"
        case "es": return "Ingresa el PIN actual para desactivar"
        default: return "Verify current PIN to turn off"
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        DeckledPaperCard(
                            fill: Palette.paperCream,
                            padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16),
                            seed: 13
                        ) {
                            VStack(alignment: .leading, spacing: 10) {
                                Toggle(app.text("privacy.enable"), isOn: Binding(
                                    get: { lockOn },
                                    set: { requested in
                                        handleLockToggleRequest(requested)
                                    }
                                ))
                                .font(PeelTypography.body(size: 16, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .tint(Palette.lavender)

                                if hasActivePIN {
                                    HStack(spacing: 6) {
                                        StationeryCheckBadgeIcon(checked: true, style: .sage, size: 14.5)
                                        Text(pinEnabledChangeLabel)
                                            .font(PeelTypography.body(size: 13, weight: .semibold))
                                            .foregroundStyle(Palette.waxSage)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.85)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Palette.sageSoft, in: Capsule())
                                    .overlay(Capsule().strokeBorder(Palette.waxSage.opacity(0.45), lineWidth: 0.9))
                                }
                            }
                        }

                        if isVerifyingDisable {
                            DeckledPaperCard(
                                fill: Palette.paperCream,
                                padding: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16),
                                seed: 19
                            ) {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text(verifyToDisableLabel)
                                        .font(PeelTypography.body(size: 14.5, weight: .semibold))
                                        .foregroundStyle(Palette.ink)

                                    PinBulletInputField(
                                        placeholder: app.text("privacy.enter"),
                                        text: $verifyPin
                                    )
                                    .onChange(of: verifyPin) { _, updated in
                                        verifyWrong = false
                                        if updated.count >= PrivacyPIN.pinLength && PrivacyPIN.matches(updated) {
                                            confirmDisableLock()
                                        }
                                    }

                                    if verifyWrong {
                                        Text(app.text("privacy.wrong"))
                                            .font(PeelTypography.caption)
                                            .foregroundStyle(Palette.coral)
                                    }

                                    HStack(spacing: 10) {
                                        StitchedPillButton(app.text("common.cancel"), role: .cream, fullWidth: true, compact: true) {
                                            isVerifyingDisable = false
                                            verifyPin = ""
                                            verifyWrong = false
                                            lockOn = true
                                        }

                                        StitchedPillButton(app.text("privacy.unlock"), role: .primary, fullWidth: true, compact: true) {
                                            submitVerifyDisable()
                                        }
                                    }
                                }
                            }
                        } else if lockOn {
                            if hasActivePIN {
                                PinBulletInputField(
                                    placeholder: app.text("privacy.enter"),
                                    text: $currentPinForChange
                                )
                                .onChange(of: currentPinForChange) { _, _ in
                                    currentPinWrong = false
                                }
                                if currentPinWrong {
                                    Text(app.text("privacy.wrong"))
                                        .font(PeelTypography.caption)
                                        .foregroundStyle(Palette.coral)
                                }
                            }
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
                            if hasActivePIN {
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
                        }
                    }
                    .padding(20)
                }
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

    private func handleLockToggleRequest(_ requested: Bool) {
        if requested {
            lockOn = true
            isVerifyingDisable = false
            verifyPin = ""
            verifyWrong = false
            return
        }

        // Turning off when no PIN was ever saved requires no verification.
        guard hasActivePIN && PrivacyPIN.hasPIN else {
            lockOn = false
            isVerifyingDisable = false
            return
        }

        // Keep lock active until current PIN or Face ID is verified!
        lockOn = true
        if faceOn {
            Task { @MainActor in
                let ok = await evaluateBiometricsForDisable()
                if ok {
                    confirmDisableLock()
                } else {
                    verifyPin = ""
                    verifyWrong = false
                    isVerifyingDisable = true
                }
            }
        } else {
            verifyPin = ""
            verifyWrong = false
            isVerifyingDisable = true
        }
    }

    private func evaluateBiometricsForDisable() async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return false
        }
        return (try? await context.evaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics,
            localizedReason: app.text("privacy.reason")
        )) ?? false
    }

    private func submitVerifyDisable() {
        let cleaned = verifyPin.filter(\.isNumber)
        if PrivacyPIN.matches(cleaned) {
            confirmDisableLock()
        } else {
            PeelHaptics.soft(intensity: 0.85, quietMode: quietMode)
            verifyWrong = true
        }
    }

    private func confirmDisableLock() {
        PeelHaptics.celebrate(quietMode: quietMode)
        PrivacyPIN.clear()
        UserDefaults.standard.set(false, forKey: "peel.lock.on")
        UserDefaults.standard.set(false, forKey: "peel.face.on")
        hasActivePIN = false
        lockOn = false
        faceOn = false
        isVerifyingDisable = false
        verifyPin = ""
        verifyWrong = false
        app.isLocked = false
        app.refreshWidgetSnapshot()
    }

    private func savePIN() {
        if hasActivePIN {
            let currentCleaned = currentPinForChange.filter(\.isNumber)
            guard PrivacyPIN.matches(currentCleaned) else {
                PeelHaptics.soft(intensity: 0.85, quietMode: quietMode)
                currentPinWrong = true
                return
            }
        }
        let a = first.filter(\.isNumber)
        let b = second.filter(\.isNumber)
        guard (4...6).contains(a.count), a == b else {
            mismatch = true
            return
        }
        PrivacyPIN.set(a)
        UserDefaults.standard.set(true, forKey: "peel.lock.on")
        hasActivePIN = true
        lockOn = true
        mismatch = false
        currentPinWrong = false
        currentPinForChange = ""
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
                                StationeryLockShieldIcon(size: 24)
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
