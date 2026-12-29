import PenguinCore
import SwiftUI

struct RoomDecorSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedSlot: RoomSlot = .wallpaper
    @State private var busyID: String?
    @State private var previewLayout: PenguinRoomLayout = PenguinRoomLayout()
    @State private var previewTargetID: String?
    @State private var pipPreviewAnim: PenguinAnimState?
    @State private var previewSpeech: String?
    @State private var previewAnimTask: Task<Void, Never>?
    @State private var showLedger = false
    @State private var showMembership = false

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var bundles: [ShopItem] {
        app.commerce.items.filter { item in
            guard item.kind == .bundle && item.isAvailable,
                  let meta = RoomBundleMetadata.decode(item.metadataJSON) else {
                return false
            }
            return meta.itemIDs.contains { $0.hasPrefix("decor_") }
        }
    }

    private var decorItems: [ShopItem] {
        app.commerce.items.filter { item in
            guard item.kind == .decor, RoomLayoutHelper.slot(for: item) == selectedSlot else {
                return false
            }
            return item.isAvailable || app.commerce.quantity(of: item.id) > 0
        }
    }

    private var slotSegmentItems: [WashiSegmentItem<RoomSlot>] {
        RoomSlot.allCases.map { slot in
            WashiSegmentItem(value: slot, title: app.text("world.decor.slot." + slot.rawValue))
        }
    }

    private var isPreviewingChanges: Bool {
        !RoomPresetBuilder.isSameLayout(previewLayout, app.penguin.state.room)
    }

    var body: some View {
        let _ = app.commerce.snapshot
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    decorBalanceHeaderBar

                    livePreviewStageSection

                    if !bundles.isEmpty {
                        setsSection
                    }

                    itemsSection
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("world.decor.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .sheet(isPresented: $showLedger) {
                FishLedgerView()
            }
            .sheet(isPresented: $showMembership) {
                PaywallView()
            }
            .onAppear {
                previewLayout = app.penguin.state.room
            }
            .onDisappear {
                previewAnimTask?.cancel()
            }
        }
    }

    private var decorBalanceHeaderBar: some View {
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

    // MARK: - Live Cottage Miniature Preview Stage

    private var livePreviewStageSection: some View {
        ZStack(alignment: .top) {
            DeckledPaperCard(
                fill: Palette.paperCream,
                padding: EdgeInsets(top: 16, leading: 12, bottom: 12, trailing: 12),
                grainOpacity: 0.055,
                seed: 19
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    // Header row: Stage title + Previewing badge + Reset button
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.text("world.decor.previewStageTitle"))
                                .font(PeelTypography.cardTitle)
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)

                            previewStatusBadge
                        }

                        Spacer(minLength: 4)

                        if isPreviewingChanges {
                            StitchedPillButton(
                                app.text("world.decor.resetPreview"),
                                role: .cream,
                                compact: true
                            ) {
                                resetPreview()
                            }
                        }
                    }

                    // Live Miniature Cottage Viewport with Pip standing inside
                    RoomSceneView(
                        latestMoodStickerID: "stk_mood_happy",
                        overrideAnimState: pipPreviewAnim,
                        speechLine: previewSpeech,
                        topContentInset: 8,
                        previewRoomOverride: previewLayout,
                        isPreviewStage: true,
                        onPet: triggerPipPreviewReaction
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 228)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(
                                isPreviewingChanges ? Palette.lavender.opacity(0.85) : Palette.stitchLine.opacity(0.65),
                                lineWidth: isPreviewingChanges ? 1.6 : 1.0
                            )
                    )
                    .shadow(color: Palette.shadow.opacity(0.10), radius: 6, y: 2)
                }
            }

            WashiTapeStrip(
                style: isPreviewingChanges ? .lavender : .sageGrid,
                width: 96,
                height: 18,
                rotationDegrees: -1.8
            )
            .offset(y: -8)
            .allowsHitTesting(false)
        }
    }

    private var previewStatusBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(isPreviewingChanges ? Palette.lavender : Palette.waxSage)
                .frame(width: 7, height: 7)
            Text(app.text(isPreviewingChanges ? "world.decor.previewBadge" : "world.decor.currentBadge"))
                .font(PeelTypography.body(size: 12, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            (isPreviewingChanges ? Palette.lavenderSoft : Palette.sageSoft).opacity(0.75),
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

    // MARK: - Theme Sets Section (V2 DeckledPaperCard + Live Try-On)

    private var setsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(app.text("world.decor.sets"))
                .font(PeelTypography.sectionTitle)
                .foregroundStyle(Palette.ink)

            ForEach(Array(bundles.enumerated()), id: \.element.id) { index, bundle in
                bundleCard(bundle, seed: 31 + index * 7)
            }
        }
    }

    private func bundleCard(_ bundle: ShopItem, seed: Int) -> some View {
        let owned = app.commerce.quantity(of: bundle.id) > 0
        let quote = app.commerce.quote(for: bundle)
        let isPreviewed = isBundleCurrentlyPreviewed(bundle)
        let childCount = RoomBundleMetadata.decode(bundle.metadataJSON)?.itemIDs.count ?? 0

        return DeckledPaperCard(
            fill: isPreviewed ? Palette.lavenderSoft.opacity(0.45) : Palette.paperCream,
            padding: EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14),
            grainOpacity: 0.05,
            seed: seed
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    StickerArtwork(
                        name: bundle.assetKey,
                        label: bundle.title(language: app.languageCode),
                        tint: Palette.lavenderSoft
                    )
                    .frame(width: 58, height: 58)

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            AssetCategoryBadge(kind: .bundle, compact: true)
                            if childCount > 0 {
                                Text(app.format("badge.bundle.count", childCount))
                                    .font(PeelTypography.body(size: 10.5, weight: .semibold))
                                    .foregroundStyle(Palette.inkSecondary)
                                    .lineLimit(1)
                            }
                        }
                        Text(bundle.title(language: app.languageCode))
                            .font(PeelTypography.cardTitle)
                            .foregroundStyle(Palette.ink)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    toggleBundlePreview(bundle)
                }

                HStack(spacing: 10) {
                    StitchedPillButton(
                        app.text(isPreviewed ? "world.decor.previewingBtn" : "world.decor.tryPreview"),
                        role: isPreviewed ? .warm : .cream,
                        fullWidth: true,
                        compact: true
                    ) {
                        toggleBundlePreview(bundle)
                    }

                    if owned {
                        StitchedPillButton(
                            app.text("world.decor.applySet"),
                            role: .sage,
                            fullWidth: true,
                            compact: true
                        ) {
                            applyBundle(bundle)
                        }
                    } else {
                        let unaffordable = app.commerce.balance < quote.totalPrice || quote.block == .insufficientFish
                        StitchedPillButton(role: unaffordable ? .cream : .primary, fullWidth: true, compact: true) {
                            buyBundle(bundle, quote: quote)
                        } label: {
                            HStack(spacing: 4) {
                                StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 15, height: 15))
                                Text("\(quote.unitPrice)")
                                    .font(PeelTypography.fishDigits(size: 13.5, weight: .bold))
                            }
                        }
                        .disabled(busyID != nil)
                        .opacity(unaffordable ? 0.78 : 1.0)
                    }
                }
            }
        }
    }

    // MARK: - Individual Furniture & Walls Section (V2 DeckledPaperCard + Live Try-On)

    private var itemsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(app.text("world.decor.items"))
                .font(PeelTypography.sectionTitle)
                .foregroundStyle(Palette.ink)

            ScrollView(.horizontal, showsIndicators: false) {
                WashiSegmentBar(
                    selection: $selectedSlot,
                    items: slotSegmentItems,
                    style: .paperPill,
                    quietMode: quietMode
                )
            }

            if decorItems.isEmpty {
                DeckledPaperCard(
                    fill: Palette.paperCream,
                    padding: EdgeInsets(top: 18, leading: 16, bottom: 18, trailing: 16),
                    grainOpacity: 0.05,
                    seed: 59
                ) {
                    HStack(spacing: 12) {
                        StickerArtwork(
                            name: "stk_item_gacha_box",
                            label: "",
                            tint: Palette.lavenderSoft
                        )
                        .frame(width: 44, height: 44)

                        Text(app.text("world.decor.keepsakeEmpty"))
                            .font(PeelTypography.body(size: 14, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(Array(decorItems.enumerated()), id: \.element.id) { index, item in
                        decorCard(item, seed: 61 + index * 5)
                    }
                }
            }
        }
    }

    private func decorCard(_ item: ShopItem, seed: Int) -> some View {
        let owned = app.commerce.quantity(of: item.id) > 0
        let equipped = RoomLayoutHelper.equippedItemID(for: selectedSlot, in: app.penguin.state.room) == item.id
        let previewEquipped = RoomLayoutHelper.equippedItemID(for: selectedSlot, in: previewLayout) == item.id
        let isPreviewingThisItem = previewEquipped && !equipped
        let quote = app.commerce.quote(for: item)

        let cardFill: Color = {
            if equipped { return Palette.sageSoft.opacity(0.62) }
            if isPreviewingThisItem { return Palette.butterSoft.opacity(0.72) }
            return Palette.paperCream
        }()

        return DeckledPaperCard(
            fill: cardFill,
            padding: EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12),
            grainOpacity: 0.05,
            seed: seed
        ) {
            VStack(spacing: 8) {
                Button {
                    toggleItemPreview(item)
                } label: {
                    VStack(spacing: 8) {
                        StickerArtwork(
                            name: item.assetKey,
                            label: item.title(language: app.languageCode),
                            tint: Palette.glacierSoft
                        )
                        .frame(width: 64, height: 64)

                        Text(item.title(language: app.languageCode))
                            .font(PeelTypography.cardTitle)
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .frame(minHeight: 36)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StickerPressStyle(selected: isPreviewingThisItem))

                if owned {
                    StitchedPillButton(
                        app.text(equipped ? "world.decor.remove" : "world.decor.equip"),
                        role: equipped ? .cream : .sage,
                        fullWidth: true,
                        compact: true
                    ) {
                        let nextID: String? = equipped ? nil : item.id
                        RoomLayoutHelper.equip(
                            itemID: nextID,
                            slot: selectedSlot,
                            into: &app.penguin.state.room
                        )
                        RoomLayoutHelper.equip(
                            itemID: nextID,
                            slot: selectedSlot,
                            into: &previewLayout
                        )
                        app.penguin.save()
                        PeelHaptics.soft(quietMode: quietMode)
                        triggerPipPreviewReaction()
                        AnalyticsService.shared.track(
                            AnalyticsEventName.penguinInteract,
                            properties: [
                                AnalyticsParamKey.action: "equip_decor",
                                AnalyticsParamKey.slot: selectedSlot.rawValue
                            ]
                        )
                    }
                } else {
                    StitchedPillButton(
                        app.text(isPreviewingThisItem ? "world.decor.previewingBtn" : "world.decor.tryPreview"),
                        role: isPreviewingThisItem ? .warm : .cream,
                        fullWidth: true,
                        compact: true
                    ) {
                        toggleItemPreview(item)
                    }

                    let unaffordable = app.commerce.balance < quote.totalPrice || quote.block == .insufficientFish
                    StitchedPillButton(role: unaffordable ? .cream : .primary, fullWidth: true, compact: true) {
                        buyDecor(item, quote: quote)
                    } label: {
                        HStack(spacing: 4) {
                            StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 15, height: 15))
                            Text("\(quote.unitPrice)")
                                .font(PeelTypography.fishDigits(size: 13.5, weight: .bold))
                        }
                    }
                    .disabled(busyID != nil)
                    .opacity(unaffordable ? 0.78 : 1.0)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Live Try-On & Purchase Actions

    private func isBundleCurrentlyPreviewed(_ bundle: ShopItem) -> Bool {
        guard isPreviewingChanges else { return false }
        if previewTargetID == bundle.id { return true }
        var testLayout = app.penguin.state.room
        _ = RoomLayoutHelper.applyThemeSet(bundle: bundle, catalog: app.commerce.items, into: &testLayout)
        return RoomPresetBuilder.isSameLayout(previewLayout, testLayout)
    }

    private func toggleBundlePreview(_ bundle: ShopItem) {
        if isBundleCurrentlyPreviewed(bundle) {
            resetPreview()
            return
        }
        var next = app.penguin.state.room
        let applied = RoomLayoutHelper.applyThemeSet(bundle: bundle, catalog: app.commerce.items, into: &next)
        guard applied > 0 else { return }
        PeelHaptics.selection(quietMode: quietMode)
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
            previewLayout = next
            previewTargetID = bundle.id
        }
        triggerPipPreviewReaction()
    }

    private func toggleItemPreview(_ item: ShopItem) {
        guard let slot = RoomLayoutHelper.slot(for: item) else { return }
        let currentlyInPreview = RoomLayoutHelper.equippedItemID(for: slot, in: previewLayout) == item.id
        let equippedInSaved = RoomLayoutHelper.equippedItemID(for: slot, in: app.penguin.state.room)
        PeelHaptics.selection(quietMode: quietMode)
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
            if currentlyInPreview && equippedInSaved != item.id {
                RoomLayoutHelper.equip(itemID: equippedInSaved, slot: slot, into: &previewLayout)
                if RoomPresetBuilder.isSameLayout(previewLayout, app.penguin.state.room) {
                    previewTargetID = nil
                }
            } else {
                RoomLayoutHelper.equip(itemID: item.id, slot: slot, into: &previewLayout)
                previewTargetID = item.id
            }
        }
        triggerPipPreviewReaction()
    }

    private func resetPreview() {
        PeelHaptics.soft(quietMode: quietMode)
        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
            previewLayout = app.penguin.state.room
            previewTargetID = nil
            previewSpeech = nil
            pipPreviewAnim = nil
        }
    }

    private func triggerPipPreviewReaction() {
        previewAnimTask?.cancel()
        PeelMotion.run(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode) {
            pipPreviewAnim = .happyBounce
            if isPreviewingChanges {
                previewSpeech = app.text("world.decor.previewSpeech")
            }
        }
        previewAnimTask = Task {
            try? await Task.sleep(for: .milliseconds(1800))
            guard !Task.isCancelled else { return }
            PeelMotion.run(PeelMotion.gentle, reduceMotion: reduceMotion, quietMode: quietMode) {
                pipPreviewAnim = nil
                previewSpeech = nil
            }
        }
    }

    private func buyDecor(_ item: ShopItem, quote: ItemPurchaseQuote) {
        guard busyID == nil else { return }
        if quote.block == .proRequired {
            PeelHaptics.soft(quietMode: quietMode)
            showMembership = true
            return
        }
        if app.commerce.balance < quote.totalPrice || quote.block == .insufficientFish {
            PeelHaptics.soft(quietMode: quietMode)
            app.showToast(app.text("shop.notEnoughFish"))
            return
        }
        busyID = item.id
        Task {
            let result = await app.commerce.purchase(item: item)
            busyID = nil
            if result.status == "purchased" || result.status == "already_owned" {
                RoomLayoutHelper.equip(itemID: item.id, slot: selectedSlot, into: &app.penguin.state.room)
                previewLayout = app.penguin.state.room
                previewTargetID = nil
                app.penguin.save()
                PeelHaptics.celebrate(quietMode: quietMode)
                triggerPipPreviewReaction()
            } else if result.block == .proRequired {
                showMembership = true
            } else if result.block == .insufficientFish {
                app.showToast(app.text("shop.notEnoughFish"))
            } else if let error = app.commerce.shopError {
                app.showToast(error)
            }
        }
    }

    private func buyBundle(_ bundle: ShopItem, quote: ItemPurchaseQuote) {
        guard busyID == nil else { return }
        if quote.block == .proRequired {
            PeelHaptics.soft(quietMode: quietMode)
            showMembership = true
            return
        }
        if app.commerce.balance < quote.totalPrice || quote.block == .insufficientFish {
            PeelHaptics.soft(quietMode: quietMode)
            app.showToast(app.text("shop.notEnoughFish"))
            return
        }
        busyID = bundle.id
        Task {
            let result = await app.commerce.purchase(item: bundle)
            busyID = nil
            if result.status == "purchased" || result.status == "already_owned" {
                applyBundle(bundle)
            } else if result.block == .proRequired {
                showMembership = true
            } else if result.block == .insufficientFish {
                app.showToast(app.text("shop.notEnoughFish"))
            } else if let error = app.commerce.shopError {
                app.showToast(error)
            }
        }
    }

    private func applyBundle(_ bundle: ShopItem) {
        let count = RoomLayoutHelper.applyThemeSet(
            bundle: bundle,
            catalog: app.commerce.items,
            into: &app.penguin.state.room
        )
        if count > 0 {
            previewLayout = app.penguin.state.room
            previewTargetID = nil
            app.penguin.save()
            PeelHaptics.celebrate(quietMode: quietMode)
            triggerPipPreviewReaction()
            app.showToast(bundle.title(language: app.languageCode))
            AnalyticsService.shared.track(
                AnalyticsEventName.penguinInteract,
                properties: [
                    AnalyticsParamKey.action: "equip_decor_bundle",
                    AnalyticsParamKey.itemID: bundle.id
                ]
            )
        }
    }
}
