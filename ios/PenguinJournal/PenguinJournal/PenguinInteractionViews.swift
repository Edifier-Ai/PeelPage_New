import PenguinCore
import SwiftUI

// MARK: - PenguinStatusCard (V2 Stationery Companion Detail Card)

struct PenguinStatusCard: View {
    @Environment(AppModel.self) private var app
    var onOpenFeed: () -> Void
    var onOpenWardrobe: () -> Void

    @State private var showRename = false

    private var progress: PenguinLevelProgress { app.penguin.levelProgress }
    private var hunger: Int { app.penguin.currentHunger }
    private var mood: PenguinMood { app.penguin.currentMood }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(app.penguin.displayName)
                            .font(PeelTypography.sectionTitle)
                            .foregroundStyle(Palette.ink)
                        Button {
                            PeelHaptics.selection()
                            showRename = true
                        } label: {
                            Image(systemName: "pencil")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Palette.inkSecondary)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(app.text("penguin.rename.title"))
                    }
                    Text("\(app.format("penguin.level", progress.level)) · \(app.text(progress.stage.titleKey))")
                        .font(PeelTypography.body(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                }
                Spacer()
                Text(app.text(mood.titleKey))
                    .font(PeelTypography.body(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Palette.lavenderSoft, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.45), lineWidth: 0.8))
                    .foregroundStyle(Palette.ink)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(app.text("penguin.hunger.label"))
                        .font(PeelTypography.body(size: 13, weight: .semibold))
                    Spacer()
                    Text("\(hunger)/100")
                        .font(PeelTypography.fishDigits(size: 13, weight: .medium))
                        .foregroundStyle(Palette.inkSecondary)
                }
                ProgressView(value: Double(hunger), total: 100)
                    .tint(hunger < PenguinCare.hungryThreshold ? Palette.coral : Palette.waxSage)

                HStack {
                    Text(app.text("penguin.affection.label"))
                        .font(PeelTypography.body(size: 13, weight: .semibold))
                    Spacer()
                    if progress.level >= PenguinLeveling.maxLevel {
                        Text(app.text("penguin.level.max"))
                            .font(PeelTypography.body(size: 12.5, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                    } else {
                        Text("\(progress.currentInLevel)/\(progress.neededForNext) XP")
                            .font(PeelTypography.fishDigits(size: 13, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                ProgressView(value: progress.fraction, total: 1.0)
                    .tint(Palette.lavender)
            }

            HStack(spacing: 10) {
                StitchedPillButton(app.text("penguin.feed.open"), role: .primary, fullWidth: true, compact: true) {
                    onOpenFeed()
                }
                StitchedPillButton(app.text("penguin.wardrobe"), role: .cream, fullWidth: true, compact: true) {
                    onOpenWardrobe()
                }
            }
        }
        .padding(18)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Palette.paperCream)
                PaperGrainOverlay(opacity: 0.045, seed: 31)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1)
        )
        .shadow(color: Palette.shadow.opacity(0.10), radius: 8, y: 3)
        .sheet(isPresented: $showRename) {
            PenguinRenameSheet()
        }
    }
}

// MARK: - PenguinCottageProfileSheet (Tapped from Top Lv.X · Stage Pill)

struct PenguinCottageProfileSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var hasActiveFestival: Bool = false
    var onOpenFeed: () -> Void
    var onOpenWardrobe: () -> Void
    var onOpenShop: () -> Void
    var onOpenEvent: () -> Void

    @State private var showRename = false
    @State private var showShareOutfit = false

    private var progress: PenguinLevelProgress { app.penguin.levelProgress }
    private var hunger: Int { app.penguin.currentHunger }
    private var mood: PenguinMood { app.penguin.currentMood }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    DeckledPaperCard(fill: Palette.paperCream, seed: 19) {
                        VStack(spacing: 14) {
                            HStack(spacing: 14) {
                                PenguinRigView(
                                    state: PenguinAnimState.from(mood: mood),
                                    outfitSlots: app.penguin.state.outfit,
                                    stage: progress.stage,
                                    size: 92,
                                    isInteractive: false,
                                    animated: true,
                                    showGroundShadow: true
                                )

                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 4) {
                                        Text(app.penguin.displayName)
                                            .font(PeelTypography.pageTitle)
                                            .foregroundStyle(Palette.ink)
                                        Button {
                                            PeelHaptics.selection()
                                            showRename = true
                                        } label: {
                                            Image(systemName: "pencil")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(Palette.inkSecondary)
                                                .frame(minWidth: 44, minHeight: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(app.text("penguin.rename.title"))
                                    }

                                    HStack(spacing: 6) {
                                        Text("\(app.format("penguin.level", progress.level)) · \(app.text(progress.stage.titleKey))")
                                            .font(PeelTypography.body(size: 13, weight: .semibold))
                                            .foregroundStyle(Palette.inkSecondary)
                                        Text(app.text(mood.titleKey))
                                            .font(PeelTypography.body(size: 12, weight: .semibold))
                                            .foregroundStyle(Palette.ink)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 3)
                                            .background(Palette.lavenderSoft, in: Capsule())
                                    }
                                }
                                Spacer(minLength: 0)
                            }

                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(app.text("penguin.hunger.label"))
                                        .font(PeelTypography.body(size: 13.5, weight: .semibold))
                                    Spacer()
                                    Text("\(hunger)/100")
                                        .font(PeelTypography.fishDigits(size: 13, weight: .medium))
                                        .foregroundStyle(Palette.inkSecondary)
                                }
                                ProgressView(value: Double(hunger), total: 100)
                                    .tint(hunger < PenguinCare.hungryThreshold ? Palette.coral : Palette.waxSage)

                                HStack {
                                    Text(app.text("penguin.affection.label"))
                                        .font(PeelTypography.body(size: 13.5, weight: .semibold))
                                    Spacer()
                                    if progress.level >= PenguinLeveling.maxLevel {
                                        Text(app.text("penguin.level.max"))
                                            .font(PeelTypography.body(size: 13, weight: .semibold))
                                            .foregroundStyle(Palette.inkSecondary)
                                    } else {
                                        Text("\(progress.currentInLevel)/\(progress.neededForNext) XP")
                                            .font(PeelTypography.fishDigits(size: 13, weight: .medium))
                                            .foregroundStyle(Palette.inkSecondary)
                                    }
                                }
                                ProgressView(value: progress.fraction, total: 1.0)
                                    .tint(Palette.lavender)
                            }
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        WashiTapeStrip(style: .sageGrid, width: 72, height: 20, rotationDegrees: 28)
                            .offset(x: 10, y: -6)
                            .allowsHitTesting(false)
                    }

                    // Quiet mode switch
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.text("cottage.profile.quietMode"))
                                .font(PeelTypography.cardTitle)
                                .foregroundStyle(Palette.ink)
                            Text(app.text("cottage.profile.quietHint"))
                                .font(PeelTypography.caption)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { app.penguin.state.quietMode },
                            set: { enabled in
                                app.penguin.setQuietMode(enabled)
                                SoundPlayer.shared.syncQuietMode(enabled)
                            }
                        ))
                        .labelsHidden()
                        .tint(Palette.waxSage)
                    }
                    .padding(16)
                    .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1)
                    )

                    // Quick shortcuts
                    HStack(spacing: 10) {
                        StitchedPillButton(app.text("shop.title"), role: .warm, fullWidth: true, compact: true) {
                            dismiss()
                            onOpenShop()
                        }
                        if hasActiveFestival {
                            StitchedPillButton(app.text("world.cottage.event"), role: .sage, fullWidth: true, compact: true) {
                                dismiss()
                                onOpenEvent()
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        StitchedPillButton(app.text("cottage.charm.feed"), role: .primary, fullWidth: true, compact: true) {
                            dismiss()
                            onOpenFeed()
                        }
                        StitchedPillButton(app.text("cottage.charm.dressUp"), role: .cream, fullWidth: true, compact: true) {
                            dismiss()
                            onOpenWardrobe()
                        }
                    }

                    StitchedPillButton(role: .warm, fullWidth: true, compact: true) {
                        PeelHaptics.soft(quietMode: app.penguin.state.quietMode)
                        showShareOutfit = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.subheadline.weight(.semibold))
                            Text(app.text("cottage.profile.shareOutfit"))
                        }
                    }
                }
                .padding(20)
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("cottage.profile.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .sheet(isPresented: $showRename) {
                PenguinRenameSheet()
            }
            .sheet(isPresented: $showShareOutfit) {
                ShareCardSheet(initialKind: .weekOutfit)
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - PenguinRenameSheet

struct PenguinRenameSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    PenguinRigView(
                        state: .waving,
                        outfitSlots: app.penguin.state.outfit,
                        stage: app.penguin.levelProgress.stage,
                        size: 74,
                        isInteractive: false,
                        animated: true,
                        showGroundShadow: false
                    )
                    Text(app.text("penguin.rename.prompt"))
                        .font(PeelTypography.body)
                        .foregroundStyle(Palette.inkSecondary)
                }

                TextField(app.text("penguin.onboarding.namePlaceholder"), text: $draft)
                    .font(PeelTypography.cardTitle)
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                    .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Palette.stitchLine.opacity(0.75), lineWidth: 1)
                    )

                StitchedPillButton(app.text("penguin.rename.save"), role: .primary, fullWidth: true) {
                    let cleaned = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cleaned.isEmpty else { return }
                    PeelHaptics.celebrate(quietMode: app.penguin.state.quietMode)
                    app.penguin.rename(cleaned)
                    dismiss()
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()
            }
            .padding(20)
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("penguin.rename.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .onAppear {
                draft = app.penguin.displayName
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - PenguinFeedSheet (With Parabolic Flying Snack -> Chewing Skeletal Pip!)

struct PenguinFeedSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var onFed: ((ShopItem, PenguinFeedResult) -> Void)? = nil

    @State private var activeAnimState: PenguinAnimState = .idle
    @State private var reactionLine: String?
    @State private var isFeeding = false
    @State private var chewImpulseToken = 0
    @State private var resetPoseTask: Task<Void, Never>?
    @State private var toastResetTask: Task<Void, Never>?
    @State private var sheetFlights = FlightCoordinator()
    @State private var feedParticles: [FeedCelebrationParticle] = []
    @State private var floatingGainToast: FeedFloatingGainToast?
    @State private var showLedger = false

    private var foods: [ShopItem] {
        app.commerce.items
            .filter { $0.kind == .food && $0.isAvailable }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    var body: some View {
        let _ = app.commerce.snapshot
        NavigationStack {
            ZStack {
                ScrollView {
                    VStack(spacing: 14) {
                        feedBalanceHeaderBar
                        pipFeedStage
                        ForEach(foods) { item in
                            foodRow(item)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
                .background {
                    Palette.canvas
                        .overlay(PaperGrainOverlay(opacity: 0.05))
                        .ignoresSafeArea()
                }

                // Local flight overlay so snacks visibly soar right into Pip's mouth inside the sheet!
                PeelFlightOverlay(coordinator: sheetFlights)
            }
            .coordinateSpace(name: PeelFlightSpace.name)
            .onPreferenceChange(FlightAnchorPreferenceKey.self) { anchors in
                sheetFlights.registerAnchors(anchors)
            }
            .navigationTitle(app.text("penguin.feed.open"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .sheet(isPresented: $showLedger) {
                FishLedgerView()
            }
            .onAppear {
                activeAnimState = PenguinAnimState.from(mood: app.penguin.currentMood)
            }
            .onDisappear {
                resetPoseTask?.cancel()
                toastResetTask?.cancel()
            }
        }
    }

    private var feedBalanceHeaderBar: some View {
        HStack(spacing: 10) {
            Text(app.text("cottage.balanceLabel"))
                .font(PeelTypography.body(size: 13.5, weight: .semibold))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)

            Spacer(minLength: 8)

            FishChip(amount: app.commerce.balance) {
                showLedger = true
            }
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Palette.paperCream.opacity(0.92), in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1))
    }

    private var pipFeedStage: some View {
        DeckledPaperCard(fill: Palette.paperCream, padding: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16), seed: 23) {
            VStack(spacing: 10) {
                if let reactionLine {
                    PenguinStorySpeechBubble(text: reactionLine)
                        .transition(.scale(scale: 0.88, anchor: .bottom).combined(with: .opacity))
                }

                ZStack {
                    Ellipse()
                        .fill(Palette.sageSoft.opacity(0.75))
                        .frame(width: 144, height: 34)
                        .offset(y: 48)

                    PenguinRigView(
                        state: activeAnimState,
                        outfitSlots: app.penguin.state.outfit,
                        stage: app.penguin.levelProgress.stage,
                        size: 132,
                        isInteractive: false,
                        animated: true,
                        showGroundShadow: true,
                        impulseToken: chewImpulseToken,
                        squashImpulse: -1.4
                    )
                    .overlay {
                        Color.clear
                            .frame(width: 20, height: 20)
                            .offset(y: -18)
                            .flightAnchor(.penguinMouth)
                    }

                    // Hand-drawn coral heart & gold star particles rising gently above Pip
                    ForEach(feedParticles) { particle in
                        FeedCelebrationParticleView(particle: particle)
                            .allowsHitTesting(false)
                    }

                    // "+Hunger / +XP" floating stationery pill toast near Pip
                    if let toast = floatingGainToast {
                        FeedGainPillToastView(
                            text: toast.text,
                            animateFloat: !reduceMotion && !quietMode
                        )
                        .id(toast.id)
                        .offset(y: -56)
                        .transition(.scale(scale: 0.86).combined(with: .opacity))
                        .allowsHitTesting(false)
                    }
                }

                HStack(spacing: 8) {
                    Text(app.format("penguin.hunger.value", app.penguin.currentHunger))
                        .font(PeelTypography.body(size: 13.5, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                    Text("·")
                        .foregroundStyle(Palette.inkTertiary)
                    Text(app.format("cottage.feed.tapToToss", app.penguin.displayName))
                        .font(PeelTypography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }

                ProgressView(value: Double(app.penguin.currentHunger), total: 100)
                    .tint(app.penguin.currentHunger < PenguinCare.hungryThreshold ? Palette.coral : Palette.waxSage)
                    .padding(.horizontal, 8)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func foodRow(_ item: ShopItem) -> some View {
        let owned = app.commerce.quantity(of: item.id)
        let quote = app.commerce.quote(for: item, quantity: 1)
        let canUse = owned > 0 || quote.canPurchase
        let meta = PenguinFoodMetadata.parse(from: item.metadataJSON)
        let anchorID = FlightAnchorID.custom("feed.item.\(item.id)")

        return HStack(spacing: 12) {
            StickerArtwork(name: item.assetKey, label: item.title(language: app.languageCode), tint: Palette.butterSoft)
                .frame(width: 56, height: 56)
                .flightAnchor(anchorID)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title(language: app.languageCode))
                    .font(PeelTypography.cardTitle)
                    .foregroundStyle(Palette.ink)
                let detail = item.detail(language: app.languageCode)
                if !detail.isEmpty {
                    Text(detail)
                        .font(PeelTypography.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("+\(meta.hungerGain) \(app.text("penguin.hunger.label")) · +\(meta.affectionGain) XP")
                        .font(PeelTypography.body(size: 11.5, weight: .semibold))
                        .foregroundStyle(Palette.waxSage)
                }
            }

            Spacer(minLength: 8)

            StitchedPillButton(role: canUse ? .primary : .cream, compact: true) {
                feedItem(item, owned: owned, quote: quote, sourceAnchor: anchorID)
            } label: {
                if owned > 0 {
                    Text(app.format("penguin.feed.useOwned", owned))
                } else {
                    HStack(spacing: 4) {
                        StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 16, height: 16))
                        Text("\(quote.totalPrice)")
                            .font(PeelTypography.fishDigits(size: 14, weight: .bold))
                    }
                }
            }
            .disabled(isFeeding)
            .opacity(canUse ? 1.0 : 0.72)
        }
        .padding(12)
        .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1)
        )
        .shadow(color: Palette.shadow.opacity(0.08), radius: 5, y: 2)
    }

    private func feedItem(_ item: ShopItem, owned: Int, quote: ItemPurchaseQuote, sourceAnchor: FlightAnchorID) {
        guard !isFeeding else { return }
        if owned <= 0 {
            if quote.block == .proRequired {
                PeelHaptics.soft(quietMode: quietMode)
                app.showPaywall = true
                return
            }
            if app.commerce.balance < quote.totalPrice || quote.block == .insufficientFish {
                PeelHaptics.soft(quietMode: quietMode)
                app.showToast(app.text("shop.notEnoughFish"))
                return
            }
        }
        isFeeding = true
        PeelHaptics.soft(intensity: 0.7, quietMode: quietMode)
        let meta = PenguinFoodMetadata.parse(from: item.metadataJSON)

        Task {
            if let result = await app.penguin.feed(item: item) {
                let flightAsset = UIImage(named: item.assetKey) != nil
                    ? item.assetKey
                    : UIStickerAsset.badgeFishCoin.rawValue

                let onArrive: () -> Void = {
                    let gainLabel = "+\(meta.hungerGain) \(app.text("penguin.hunger.label")) · +\(meta.affectionGain) XP"
                    PeelMotion.run(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: true) {
                        activeAnimState = .eating
                        reactionLine = app.text(result.lineKey)
                        floatingGainToast = FeedFloatingGainToast(text: gainLabel)
                    }
                    chewImpulseToken += 1
                    SoundPlayer.shared.playSFX(.snackCrunch, quietMode: quietMode)
                    PeelHaptics.celebrate(quietMode: quietMode)
                    spawnFeedParticles()
                    onFed?(item, result)

                    if let level = result.leveledUpTo {
                        SoundPlayer.shared.playSFX(.fishChime, quietMode: quietMode)
                        app.showToast(app.format("penguin.levelUp", level))
                    }

                    toastResetTask?.cancel()
                    toastResetTask = Task {
                        try? await Task.sleep(for: .milliseconds(1750))
                        guard !Task.isCancelled else { return }
                        PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode, subtleFadeInQuietMode: true) {
                            floatingGainToast = nil
                        }
                    }

                    resetPoseTask?.cancel()
                    resetPoseTask = Task {
                        try? await Task.sleep(for: .milliseconds(2100))
                        guard !Task.isCancelled else { return }
                        PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                            activeAnimState = .happyBounce
                        }
                        SoundPlayer.shared.playSFX(.penguinChirp, quietMode: quietMode)
                        try? await Task.sleep(for: .milliseconds(900))
                        guard !Task.isCancelled else { return }
                        PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                            activeAnimState = .idle
                        }
                    }
                }

                // Launch flying snack into Pip's mouth
                sheetFlights.launchSticker(
                    asset: flightAsset,
                    from: sourceAnchor,
                    to: .penguinMouth,
                    size: 40,
                    onArrive: onArrive
                )
            } else if quote.block == .insufficientFish {
                app.showToast(app.text("shop.notEnoughFish"))
            }
            isFeeding = false
        }
    }

    private func spawnFeedParticles() {
        guard !reduceMotion && !quietMode else { return }
        let count = Int.random(in: 4...5)
        for index in 0..<count {
            let isStar = index.isMultiple(of: 2) == false
            let laneOffset = CGFloat(index - (count - 1) / 2) * 24 + CGFloat.random(in: -6...6)
            let particle = FeedCelebrationParticle(
                assetName: isStar ? "stk_deco_gold_star" : "stk_deco_coral_heart",
                startX: laneOffset,
                startY: CGFloat.random(in: -26 ... -10),
                riseDistance: CGFloat.random(in: 54...76),
                swayAmplitude: (index.isMultiple(of: 2) ? 1 : -1) * CGFloat.random(in: 9...16),
                targetScale: CGFloat.random(in: 0.88...1.16),
                tiltDegrees: Double.random(in: -16...16),
                delay: Double(index) * 0.065
            )
            feedParticles.append(particle)
            let id = particle.id
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1350 + index * 70))
                feedParticles.removeAll { $0.id == id }
            }
        }
    }
}

private struct FeedFloatingGainToast: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

private struct FeedCelebrationParticle: Identifiable {
    let id = UUID()
    let assetName: String
    let startX: CGFloat
    let startY: CGFloat
    let riseDistance: CGFloat
    let swayAmplitude: CGFloat
    let targetScale: CGFloat
    let tiltDegrees: Double
    let delay: Double
}

private struct FeedCelebrationParticleView: View {
    let particle: FeedCelebrationParticle
    @State private var risen = false
    @State private var swayed = false

    var body: some View {
        Group {
            if let image = UIImage(named: particle.assetName) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
            } else {
                StickerArtwork(
                    name: particle.assetName,
                    label: "",
                    tint: particle.assetName.contains("star") ? Palette.butterSoft : Palette.coral
                )
                .frame(width: 22, height: 22)
            }
        }
        .shadow(color: Palette.shadow.opacity(0.16), radius: 2.5, x: 0, y: 1.5)
        .scaleEffect(risen ? particle.targetScale : 0.36)
        .rotationEffect(.degrees(particle.tiltDegrees + (swayed ? 11 : -9)))
        .offset(
            x: particle.startX + (swayed ? particle.swayAmplitude : -particle.swayAmplitude * 0.35),
            y: particle.startY - (risen ? particle.riseDistance : 0)
        )
        .opacity(risen ? 0.0 : 0.98)
        .task {
            if particle.delay > 0 {
                try? await Task.sleep(for: .seconds(particle.delay))
            }
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.52).repeatCount(2, autoreverses: true)) {
                swayed = true
            }
            withAnimation(.easeOut(duration: 1.08)) {
                risen = true
            }
        }
    }
}

private struct FeedGainPillToastView: View {
    let text: String
    let animateFloat: Bool
    @State private var floated = false

    var body: some View {
        HStack(spacing: 6) {
            if let heart = UIImage(named: "stk_deco_coral_heart") {
                Image(uiImage: heart)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
            }
            Text(text)
                .font(PeelTypography.body(size: 12.5, weight: .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Palette.paperCream.opacity(0.97), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Palette.waxSage.opacity(0.75), lineWidth: 1.2)
        )
        .shadow(color: Palette.shadow.opacity(0.16), radius: 5, x: 0, y: 2.5)
        .offset(y: floated ? -12 : 0)
        .onAppear {
            guard animateFloat else { return }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.76)) {
                floated = true
            }
        }
    }
}

// MARK: - PenguinWardrobeSheet (With Live Try-On Stage, Balance Bar & Affordability Feedback)

struct PenguinWardrobeSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedSlot: PenguinOutfitSlot = .head
    @State private var isBuying = false
    @State private var previewOutfit: [String: String] = [:]
    @State private var previewAnimState: PenguinAnimState = .idle
    @State private var previewAnimTask: Task<Void, Never>?
    @State private var showLedger = false
    @State private var showShareOutfit = false

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var isPreviewingChanges: Bool {
        previewOutfit != app.penguin.state.outfit
    }

    private var slotItems: [ShopItem] {
        app.commerce.items
            .filter { item in
                item.kind == .outfit &&
                item.isAvailable &&
                PenguinOutfitMetadata.parse(from: item.metadataJSON)?.slot == selectedSlot
            }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private var slotSegmentItems: [WashiSegmentItem<PenguinOutfitSlot>] {
        PenguinOutfitSlot.allCases.map { slot in
            WashiSegmentItem(value: slot, title: app.text("penguin.slot." + slot.rawValue))
        }
    }

    var body: some View {
        let _ = app.commerce.snapshot
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    wardrobeTopBalanceBar

                    wardrobeLivePreviewStage

                    ScrollView(.horizontal, showsIndicators: false) {
                        WashiSegmentBar(
                            selection: $selectedSlot,
                            items: slotSegmentItems,
                            style: .paperPill,
                            quietMode: quietMode
                        )
                    }

                    VStack(spacing: 10) {
                        if app.penguin.state.outfit[selectedSlot.rawValue] != nil || previewOutfit[selectedSlot.rawValue] != nil {
                            StitchedPillButton(app.text("penguin.wardrobe.unequip"), role: .cream, fullWidth: true, compact: true) {
                                if app.penguin.state.outfit[selectedSlot.rawValue] != nil {
                                    app.penguin.equip(slot: selectedSlot, itemID: nil)
                                }
                                previewOutfit.removeValue(forKey: selectedSlot.rawValue)
                                triggerWardrobeReaction()
                            }
                        }

                        ForEach(slotItems) { item in
                            outfitRow(item)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 26)
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("cottage.charm.dressUp"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .onAppear {
                previewOutfit = app.penguin.state.outfit
            }
            .onDisappear {
                previewAnimTask?.cancel()
            }
            .sheet(isPresented: $showLedger) {
                FishLedgerView()
            }
            .sheet(isPresented: $showShareOutfit) {
                ShareCardSheet(initialKind: .weekOutfit)
            }
        }
    }

    private var wardrobeTopBalanceBar: some View {
        HStack(spacing: 10) {
            Button {
                PeelHaptics.soft(quietMode: quietMode)
                showShareOutfit = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.caption.weight(.bold))
                    Text(app.text("cottage.profile.shareOutfit"))
                        .font(PeelTypography.body(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(Palette.paperCream, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(StickerPressStyle())

            Spacer(minLength: 6)

            FishChip(amount: app.commerce.balance) {
                showLedger = true
            }
            .fixedSize()
        }
    }

    private var wardrobeLivePreviewStage: some View {
        ZStack(alignment: .top) {
            DeckledPaperCard(
                fill: Palette.paperCream,
                padding: EdgeInsets(top: 16, leading: 14, bottom: 14, trailing: 14),
                grainOpacity: 0.055,
                seed: 29
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.text("cottage.wardrobe.stageTitle"))
                                .font(PeelTypography.cardTitle)
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)

                            wardrobePreviewBadge
                        }

                        Spacer(minLength: 4)

                        if isPreviewingChanges {
                            StitchedPillButton(
                                app.text("world.decor.resetPreview"),
                                role: .cream,
                                compact: true
                            ) {
                                resetWardrobePreview()
                            }
                        }
                    }

                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Palette.butterSoft.opacity(0.42),
                                        Palette.sageSoft.opacity(0.32)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )

                        Ellipse()
                            .fill(Palette.sageSoft.opacity(0.75))
                            .frame(width: 148, height: 34)
                            .offset(y: 60)

                        InteractivePenguinView(
                            baseState: previewAnimState,
                            outfitSlots: previewOutfit,
                            stage: app.penguin.levelProgress.stage,
                            size: 134,
                            allowDrag: false,
                            allowWander: false,
                            speechBubble: nil,
                            showGroundShadow: true,
                            onTap: {
                                triggerWardrobeReaction()
                            }
                        )
                        .offset(y: 10)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 192)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(
                                isPreviewingChanges ? Palette.lavender.opacity(0.85) : Palette.stitchLine.opacity(0.6),
                                lineWidth: isPreviewingChanges ? 1.5 : 1.0
                            )
                    )
                }
            }

            WashiTapeStrip(
                style: isPreviewingChanges ? .lavender : .sageGrid,
                width: 92,
                height: 18,
                rotationDegrees: -1.6
            )
            .offset(y: -8)
            .allowsHitTesting(false)
        }
        .padding(.top, 4)
    }

    private var wardrobePreviewBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(isPreviewingChanges ? Palette.lavender : Palette.waxSage)
                .frame(width: 7, height: 7)
            Text(app.text(isPreviewingChanges ? "cottage.wardrobe.previewBadge" : "cottage.wardrobe.currentBadge"))
                .font(PeelTypography.body(size: 12, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            (isPreviewingChanges ? Palette.lavenderSoft : Palette.sageSoft).opacity(0.78),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    (isPreviewingChanges ? Palette.lavender : Palette.waxSage).opacity(0.55),
                    lineWidth: 0.85
                )
        )
    }

    private func toggleOutfitPreview(_ item: ShopItem) {
        let slotKey = selectedSlot.rawValue
        let savedID = app.penguin.state.outfit[slotKey]
        let currentlyPreviewed = previewOutfit[slotKey] == item.id

        PeelHaptics.selection(quietMode: quietMode)
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
            if currentlyPreviewed && savedID != item.id {
                if let savedID {
                    previewOutfit[slotKey] = savedID
                } else {
                    previewOutfit.removeValue(forKey: slotKey)
                }
            } else {
                previewOutfit[slotKey] = item.id
            }
        }
        triggerWardrobeReaction()
    }

    private func resetWardrobePreview() {
        PeelHaptics.soft(quietMode: quietMode)
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
            previewOutfit = app.penguin.state.outfit
            previewAnimState = .idle
        }
    }

    private func triggerWardrobeReaction() {
        previewAnimTask?.cancel()
        PeelMotion.run(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode) {
            previewAnimState = .happyBounce
        }
        previewAnimTask = Task {
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled else { return }
            PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                previewAnimState = .idle
            }
        }
    }

    private func outfitRow(_ item: ShopItem) -> some View {
        let owned = app.commerce.quantity(of: item.id) > 0
        let equipped = app.penguin.state.outfit[selectedSlot.rawValue] == item.id
        let previewEquipped = previewOutfit[selectedSlot.rawValue] == item.id
        let isPreviewingThisItem = previewEquipped && !equipped
        let quote = app.commerce.quote(for: item, quantity: 1)
        let unaffordable = !owned && (app.commerce.balance < quote.totalPrice || quote.block == .insufficientFish)

        let rowFill: Color = {
            if equipped { return Palette.sageSoft.opacity(0.65) }
            if isPreviewingThisItem { return Palette.lavenderSoft.opacity(0.45) }
            return Palette.paperCream
        }()

        let rowBorder: Color = {
            if equipped { return Palette.waxSage }
            if isPreviewingThisItem { return Palette.lavender.opacity(0.85) }
            return Palette.stitchLine.opacity(0.6)
        }()

        return VStack(alignment: .leading, spacing: 10) {
            Button {
                toggleOutfitPreview(item)
            } label: {
                HStack(spacing: 12) {
                    StickerArtwork(name: item.assetKey, label: item.title(language: app.languageCode), tint: Palette.lavenderSoft)
                        .frame(width: 54, height: 54)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title(language: app.languageCode))
                            .font(PeelTypography.cardTitle)
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)

                        let cleanedDetail = stripRedundantSlotPrefix(item.detail(language: app.languageCode))
                        if !cleanedDetail.isEmpty {
                            Text(cleanedDetail)
                                .font(PeelTypography.caption)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                if equipped {
                    Text(app.text("penguin.equipped"))
                        .font(PeelTypography.body(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.waxSage)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Palette.sageSoft.opacity(0.85), in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.waxSage.opacity(0.55), lineWidth: 0.9))
                } else if owned {
                    StitchedPillButton(app.text("penguin.equip"), role: .sage, fullWidth: true, compact: true) {
                        app.penguin.equip(slot: selectedSlot, itemID: item.id)
                        previewOutfit[selectedSlot.rawValue] = item.id
                        PeelHaptics.soft(quietMode: quietMode)
                        triggerWardrobeReaction()
                    }
                } else {
                    StitchedPillButton(
                        app.text(isPreviewingThisItem ? "cottage.wardrobe.tryingOn" : "cottage.wardrobe.tryOn"),
                        role: isPreviewingThisItem ? .warm : .cream,
                        fullWidth: true,
                        compact: true
                    ) {
                        toggleOutfitPreview(item)
                    }

                    StitchedPillButton(role: unaffordable ? .cream : .primary, fullWidth: true, compact: true) {
                        buyOutfitItem(item, quote: quote)
                    } label: {
                        HStack(spacing: 4) {
                            StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 15, height: 15))
                            Text("\(quote.totalPrice)")
                                .font(PeelTypography.fishDigits(size: 13.5, weight: .bold))
                        }
                    }
                    .disabled(isBuying)
                    .opacity(unaffordable ? 0.78 : 1.0)
                }
            }
        }
        .padding(14)
        .background(rowFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(rowBorder, lineWidth: isPreviewingThisItem ? 1.4 : 1)
        )
    }

    private func stripRedundantSlotPrefix(_ raw: String) -> String {
        for separator in [" · ", "・", " • "] {
            if let range = raw.range(of: separator) {
                let rest = raw[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                if !rest.isEmpty {
                    return rest
                }
            }
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func buyOutfitItem(_ item: ShopItem, quote: ItemPurchaseQuote) {
        guard !isBuying else { return }
        if quote.block == .proRequired {
            PeelHaptics.soft(quietMode: quietMode)
            app.showPaywall = true
            return
        }
        if app.commerce.balance < quote.totalPrice || quote.block == .insufficientFish {
            PeelHaptics.soft(quietMode: quietMode)
            app.showToast(app.text("shop.notEnoughFish"))
            return
        }
        isBuying = true
        Task {
            let result = await app.commerce.purchase(item: item, quantity: 1)
            if result.canPurchase || result.status == "already_owned" {
                app.penguin.equip(slot: selectedSlot, itemID: item.id)
                previewOutfit[selectedSlot.rawValue] = item.id
                PeelHaptics.celebrate(quietMode: quietMode)
                triggerWardrobeReaction()
            } else if result.block == .proRequired {
                app.showPaywall = true
            } else if result.block == .insufficientFish {
                app.showToast(app.text("shop.notEnoughFish"))
            }
            isBuying = false
        }
    }
}

// MARK: - PenguinReturnLetterSheet

struct PenguinReturnLetterSheet: View {
    @Environment(AppModel.self) private var app
    let daysAway: Int
    var onDismiss: () -> Void
    @State private var claiming = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Spacer(minLength: 10)
                DeckledPaperCard(fill: Palette.paperCream, padding: EdgeInsets(top: 24, leading: 22, bottom: 24, trailing: 22), seed: 41) {
                    VStack(spacing: 16) {
                        PenguinRigView(
                            state: .waving,
                            outfitSlots: app.penguin.state.outfit,
                            stage: app.penguin.levelProgress.stage,
                            size: 136,
                            isInteractive: false,
                            animated: true,
                            showGroundShadow: true
                        )
                        Text(app.format("penguin.return.title", app.penguin.displayName))
                            .font(PeelTypography.pageTitle)
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.center)
                        Text(app.format("penguin.return.body", daysAway))
                            .font(PeelTypography.body)
                            .foregroundStyle(Palette.inkSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 4)

                        StitchedPillButton(
                            app.text("penguin.return.claim"),
                            role: .primary,
                            fullWidth: true,
                            trailingSticker: UIStickerAsset.badgeFishCoin.rawValue
                        ) {
                            guard !claiming else { return }
                            claiming = true
                            Task {
                                let grant = await app.penguin.claimReturnGift()
                                if let grant {
                                    PeelHaptics.celebrate(quietMode: app.penguin.state.quietMode)
                                    app.showToast(app.format("penguin.return.claimed", grant.delta))
                                }
                                claiming = false
                                onDismiss()
                            }
                        }
                        .disabled(claiming)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    WashiTapeStrip(style: .sageGrid, width: 84, height: 22, rotationDegrees: 32)
                        .offset(x: 12, y: -8)
                        .allowsHitTesting(false)
                }
                Spacer(minLength: 10)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) {
                        app.penguin.dismissReturnLetter()
                        onDismiss()
                    }
                }
            }
        }
    }
}
