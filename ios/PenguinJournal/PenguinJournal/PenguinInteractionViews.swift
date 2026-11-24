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

    var onOpenFeed: () -> Void
    var onOpenWardrobe: () -> Void
    var onOpenShop: () -> Void
    var onOpenEvent: () -> Void

    @State private var showRename = false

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
                        StitchedPillButton(app.text("world.cottage.event"), role: .sage, fullWidth: true, compact: true) {
                            dismiss()
                            onOpenEvent()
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
    @State private var sheetFlights = FlightCoordinator()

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
                    VStack(spacing: 16) {
                        pipFeedStage
                        ForEach(foods) { item in
                            foodRow(item)
                        }
                    }
                    .padding(20)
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
                ToolbarItem(placement: .topBarLeading) {
                    FishChip(amount: app.commerce.balance) { app.showLedger = true }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .onAppear {
                activeAnimState = PenguinAnimState.from(mood: app.penguin.currentMood)
            }
            .onDisappear {
                resetPoseTask?.cancel()
            }
        }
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
                Text(item.detail(language: app.languageCode))
                    .font(PeelTypography.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("+\(meta.hungerGain) \(app.text("penguin.hunger.label")) · +\(meta.affectionGain) XP")
                    .font(PeelTypography.body(size: 11.5, weight: .semibold))
                    .foregroundStyle(Palette.waxSage)
            }

            Spacer(minLength: 8)

            StitchedPillButton(role: canUse ? .primary : .cream, compact: true) {
                feedItem(item, quote: quote, sourceAnchor: anchorID)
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
            .disabled(!canUse || isFeeding)
        }
        .padding(12)
        .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1)
        )
        .shadow(color: Palette.shadow.opacity(0.08), radius: 5, y: 2)
    }

    private func feedItem(_ item: ShopItem, quote: ItemPurchaseQuote, sourceAnchor: FlightAnchorID) {
        guard !isFeeding else { return }
        isFeeding = true
        PeelHaptics.soft(intensity: 0.7, quietMode: quietMode)

        Task {
            if let result = await app.penguin.feed(item: item) {
                let flightAsset = UIImage(named: item.assetKey) != nil
                    ? item.assetKey
                    : UIStickerAsset.badgeFishCoin.rawValue

                let onArrive: () -> Void = {
                    PeelMotion.run(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode) {
                        activeAnimState = .eating
                        reactionLine = app.text(result.lineKey)
                    }
                    chewImpulseToken += 1
                    SoundPlayer.shared.playSFX(.fishChime, quietMode: quietMode)
                    PeelHaptics.celebrate(quietMode: quietMode)
                    onFed?(item, result)

                    if let level = result.leveledUpTo {
                        app.showToast(app.format("penguin.levelUp", level))
                    }

                    resetPoseTask?.cancel()
                    resetPoseTask = Task {
                        try? await Task.sleep(for: .milliseconds(2100))
                        guard !Task.isCancelled else { return }
                        PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                            activeAnimState = .happyBounce
                        }
                        try? await Task.sleep(for: .milliseconds(900))
                        guard !Task.isCancelled else { return }
                        PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                            activeAnimState = .idle
                        }
                    }
                }

                // Launch flying snack (plus a tiny fish sparkle coin) into Pip's mouth
                sheetFlights.launchSticker(
                    asset: flightAsset,
                    from: sourceAnchor,
                    to: .penguinMouth,
                    size: 40,
                    onArrive: onArrive
                )
            } else if quote.block == .insufficientFish {
                app.showToast(app.text("penguin.feed.needFish"))
            }
            isFeeding = false
        }
    }
}

// MARK: - PenguinWardrobeSheet

struct PenguinWardrobeSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var selectedSlot: PenguinOutfitSlot = .head
    @State private var isBuying = false
    @State private var previewBounceToken = 0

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
            VStack(spacing: 14) {
                DeckledPaperCard(fill: Palette.paperCream, padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16), seed: 29) {
                    ZStack {
                        Ellipse()
                            .fill(Palette.sageSoft.opacity(0.65))
                            .frame(width: 140, height: 30)
                            .offset(y: 52)
                        PenguinRigView(
                            state: .happyBounce,
                            outfitSlots: app.penguin.state.outfit,
                            stage: app.penguin.levelProgress.stage,
                            size: 138,
                            isInteractive: false,
                            animated: true,
                            showGroundShadow: true,
                            impulseToken: previewBounceToken,
                            squashImpulse: -1.3
                        )
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)

                ScrollView(.horizontal, showsIndicators: false) {
                    WashiSegmentBar(
                        selection: $selectedSlot,
                        items: slotSegmentItems,
                        style: .paperPill,
                        quietMode: app.penguin.state.quietMode
                    )
                    .padding(.horizontal, 20)
                }

                ScrollView {
                    VStack(spacing: 10) {
                        if app.penguin.state.outfit[selectedSlot.rawValue] != nil {
                            StitchedPillButton(app.text("penguin.wardrobe.unequip"), role: .cream, fullWidth: true, compact: true) {
                                app.penguin.equip(slot: selectedSlot, itemID: nil)
                                previewBounceToken += 1
                            }
                        }

                        ForEach(slotItems) { item in
                            outfitRow(item)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("cottage.charm.dressUp"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    FishChip(amount: app.commerce.balance) { app.showLedger = true }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
        }
    }

    private func outfitRow(_ item: ShopItem) -> some View {
        let owned = app.commerce.quantity(of: item.id) > 0
        let equipped = app.penguin.state.outfit[selectedSlot.rawValue] == item.id
        let quote = app.commerce.quote(for: item, quantity: 1)

        return HStack(spacing: 12) {
            StickerArtwork(name: item.assetKey, label: item.title(language: app.languageCode), tint: Palette.lavenderSoft)
                .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title(language: app.languageCode))
                    .font(PeelTypography.cardTitle)
                    .foregroundStyle(Palette.ink)
                Text(item.detail(language: app.languageCode))
                    .font(PeelTypography.caption)
                    .foregroundStyle(Palette.inkSecondary)
            }

            Spacer(minLength: 8)

            if equipped {
                Text(app.text("penguin.equipped"))
                    .font(PeelTypography.body(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.waxSage)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
            } else if owned {
                StitchedPillButton(app.text("penguin.equip"), role: .sage, compact: true) {
                    app.penguin.equip(slot: selectedSlot, itemID: item.id)
                    previewBounceToken += 1
                    PeelHaptics.soft(quietMode: app.penguin.state.quietMode)
                }
            } else {
                StitchedPillButton(role: .primary, compact: true) {
                    guard !isBuying else { return }
                    isBuying = true
                    Task {
                        let result = await app.commerce.purchase(item: item, quantity: 1)
                        if result.canPurchase {
                            app.penguin.equip(slot: selectedSlot, itemID: item.id)
                            previewBounceToken += 1
                            PeelHaptics.celebrate(quietMode: app.penguin.state.quietMode)
                        } else if result.block == .proRequired {
                            app.showPaywall = true
                        } else if result.block == .insufficientFish {
                            app.showToast(app.text("penguin.feed.needFish"))
                        }
                        isBuying = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 16, height: 16))
                        Text("\(quote.totalPrice)")
                            .font(PeelTypography.fishDigits(size: 14, weight: .bold))
                    }
                }
                .disabled(!quote.canPurchase || isBuying)
            }
        }
        .padding(12)
        .background(equipped ? Palette.sageSoft.opacity(0.65) : Palette.paperCream, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(equipped ? Palette.waxSage : Palette.stitchLine.opacity(0.6), lineWidth: 1)
        )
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
