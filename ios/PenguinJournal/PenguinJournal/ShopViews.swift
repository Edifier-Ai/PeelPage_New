import PenguinCore
import SwiftData
import SwiftUI

// MARK: - Shop Tabs

enum ShopTab: String, CaseIterable, Identifiable {
    case stickers
    case food
    case outfits
    case decor
    case items
    case gacha

    var id: String { rawValue }

    var titleKey: String { "shopv2.tab.\(rawValue)" }

    var itemKinds: [ShopItemKind] {
        switch self {
        case .stickers, .gacha: return []
        case .food: return [.food]
        case .outfits: return [.outfit]
        case .decor: return [.decor]
        case .items: return [.consumable, .bundle]
        }
    }
}

// MARK: - Screen 5: Antarctic Sticker Stall

struct ShopView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \JournalEntry.entryDateKey, order: .reverse) private var entries: [JournalEntry]
    @Query(sort: \StickerJarRecord.createdAt, order: .reverse) private var jarRecords: [StickerJarRecord]

    var isRootTab: Bool = false
    var trySticker: ((String) -> Void)? = nil

    @State private var tab: ShopTab = .stickers
    @State private var selectedPack: StickerPack?
    @State private var selectedItem: ShopItem?
    @State private var selectedStickerKey: String?
    @State private var unboxingPack: StickerPack?
    @State private var showQuests = false
    @State private var showLedger = false
    @State private var shopkeeperBounceToken = 0
    @State private var claimedProMonths: Set<String> = []
    @State private var starterPackPrice = Billing.fallbackStarterPackPriceString
    @State private var isBuyingStarterPack = false
    @State private var showStarterPackOdds = false

    private var quietMode: Bool { app.penguin.state.quietMode }

    private var hasUnclaimedQuestRewards: Bool {
        let _ = app.commerce.snapshot
        return ProgressLocalStore.hasUnclaimedRewards(
            entries: entries,
            jarRecords: jarRecords,
            commerce: app.commerce,
            penguinState: app.penguin.state
        )
    }

    private var canClaimProMonthlyGift: Bool {
        let monthKey = DateKeys.month(fromDayKey: DateKeys.day(Date(), timeZone: .current))
        return ProPerks.canClaimMonthlyGift(
            isPro: app.commerce.isPro,
            monthKey: monthKey,
            claimedMonths: claimedProMonths
        )
    }

    private var orderedPacks: [StickerPack] {
        let _ = app.commerce.snapshot
        let owned = app.commerce.ownedPackIDs()
        return app.commerce.catalog.sorted { lhs, rhs in
            let lOwned = owned.contains(lhs.id)
            let rOwned = owned.contains(rhs.id)
            if lOwned != rOwned { return !lOwned }
            return lhs.sortOrder < rhs.sortOrder
        }
    }

    private var tabItems: [ShopItem] {
        let _ = app.commerce.snapshot
        let kinds = Set(tab.itemKinds)
        return app.commerce.items.filter {
            $0.isAvailable && !$0.id.hasPrefix("gacha_") && kinds.contains($0.kind)
        }
    }

    private var segmentItems: [WashiSegmentItem<ShopTab>] {
        ShopTab.allCases.map { entry in
            WashiSegmentItem(value: entry, title: app.text(entry.titleKey))
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.055, seed: 0x5348_4F50))
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    stallHeaderSection
                    hangingTabsRail
                    contentBody
                        .padding(.top, tab == .gacha ? 8 : 10)
                        .padding(.bottom, isRootTab ? 40 : 32)
                }
            }
            .safeAreaPadding(.bottom, isRootTab ? 12 : 0)

            if isRootTab {
                LinearGradient(
                    colors: [
                        Palette.canvas,
                        Palette.canvas.opacity(0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 6)
                .frame(maxWidth: .infinity)
                .background(alignment: .top) {
                    Palette.canvas
                        .ignoresSafeArea(edges: .top)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .presentationDragIndicator(isRootTab ? .hidden : .visible)
        .sheet(isPresented: $showLedger) {
            FishLedgerView()
        }
        .sheet(item: $selectedPack, onDismiss: {
            if let key = selectedStickerKey {
                selectedStickerKey = nil
                trySticker?(key)
            }
        }) { pack in
            PackDetail(
                pack: pack,
                trySticker: trySticker == nil ? nil : { key in
                    selectedStickerKey = key
                    selectedPack = nil
                },
                onPurchased: { purchasedPack in
                    selectedPack = nil
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(260))
                        unboxingPack = purchasedPack
                    }
                }
            )
        }
        .sheet(item: $unboxingPack) { pack in
            StickerPackUnboxingModal(pack: pack) {
                unboxingPack = nil
            }
        }
        .sheet(item: $selectedItem) { item in
            ShopItemDetail(item: item) {
                tab = .gacha
            }
        }
        .sheet(isPresented: $showQuests, onDismiss: {
            TopOnInterstitialAdManager.shared.showIfReady(scenario: "quests_close", isPro: app.commerce.isPro)
        }) {
            QuestSheetView()
        }
        .sheet(isPresented: $showStarterPackOdds) {
            GachaOddsSheet()
        }
        .onAppear {
            claimedProMonths = ProgressLocalStore.claimedProMonths(userID: app.commerce.currentUserId)
            handleDeepLinkIfNeeded()
        }
        .task {
            starterPackPrice = await Billing.loadStarterPackDisplayPrice()
        }
        .onChange(of: app.commerce.snapshot) { _, _ in
            claimedProMonths = ProgressLocalStore.claimedProMonths(userID: app.commerce.currentUserId)
        }
        .onChange(of: app.deepLinkSheet) { _, _ in
            handleDeepLinkIfNeeded()
        }
    }

    // MARK: - Snowy Wooden Market Stall Header

    private var stallHeaderSection: some View {
        let stallHeight: CGFloat = 148

        return VStack(spacing: 2) {
            // Unified single top action bar
            HStack(alignment: .center, spacing: 6) {
                if isRootTab {
                    HStack(spacing: 5) {
                        proHeaderButton
                        questsHeaderButton
                    }
                } else {
                    Button {
                        PeelHaptics.soft(quietMode: quietMode)
                        app.showShop = false
                        dismiss()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                            Text(app.text("common.close"))
                                .font(PeelTypography.body(size: 14, weight: .semibold))
                                .lineLimit(1)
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

                Spacer(minLength: 6)

                HStack(spacing: 5) {
                    if !isRootTab {
                        questsHeaderButton
                        if app.commerce.isPro {
                            StickerImageView(asset: .badgeProCrown, size: CGSize(width: 22, height: 22))
                        }
                    }

                    FishChip(amount: app.commerce.balance) {
                        if isRootTab {
                            app.showLedger = true
                        } else {
                            showLedger = true
                        }
                    }
                    .fixedSize()

                    if isRootTab {
                        settingsHeaderButton
                    }
                }
            }
            .overlay {
                if tab == .gacha {
                    Text(app.text("shopv2.stallTitle"))
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 118)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, isRootTab ? (UIDevice.current.userInterfaceIdiom == .pad ? 24 : 10) : 10)
            .padding(.bottom, tab == .gacha ? 8 : 0)

            if tab != .gacha {
                // Handwritten stall signboard with compact breathing room above the snowy roof & striped canopy
                Text(app.text("shopv2.stallTitle"))
                    .font(PeelTypography.displayTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)

                // Snowy wooden stall with live skeletal shopkeeper Pip behind the counter
                ZStack(alignment: .top) {
                    if let stallImage = UIImage(named: "scene_shop_stall") {
                        Image(uiImage: stallImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity)
                            .frame(height: stallHeight)
                    } else {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Palette.woodWarm.opacity(0.45))
                            .frame(height: stallHeight)
                    }

                    // Live skeletal shopkeeper Pip peeking cheerfully behind the wooden counter
                    GeometryReader { geo in
                        let h = geo.size.height
                        let counterTopY = h * 0.822
                        let rigSize = min(max(h * 0.56, 84), 104)

                        ZStack(alignment: .top) {
                            Button {
                                shopkeeperBounceToken += 1
                                PeelHaptics.soft(quietMode: quietMode)
                            } label: {
                                PenguinRigView(
                                    state: .shopkeeper,
                                    outfitSlots: app.penguin.state.outfit,
                                    stage: app.penguin.levelProgress.stage,
                                    size: rigSize,
                                    isInteractive: false,
                                    showGroundShadow: false,
                                    impulseToken: shopkeeperBounceToken,
                                    propOverride: .shopkeeper
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(app.penguin.displayName)
                            .position(x: geo.size.width * 0.5, y: counterTopY - rigSize * 0.25)
                        }
                        .frame(width: geo.size.width, height: counterTopY, alignment: .top)
                        .clipped()
                    }
                    .frame(height: stallHeight)
                }
                .padding(.horizontal, 10)
            }
        }
    }

    private var proHeaderButton: some View {
        Button {
            PeelHaptics.soft(quietMode: quietMode)
            if app.commerce.isPro && canClaimProMonthlyGift {
                PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                    tab = .items
                }
            } else {
                app.showPaywall = true
            }
        } label: {
            Group {
                if app.commerce.isPro {
                    ZStack(alignment: .topTrailing) {
                        StickerImageView(asset: .badgeProCrown, size: CGSize(width: 22, height: 22))
                            .shadow(color: Palette.shadow.opacity(0.16), radius: 1.8, x: 0, y: 1)
                            .stationeryCircleChrome(size: 36)

                        if canClaimProMonthlyGift {
                            Circle()
                                .fill(Palette.coral)
                                .frame(width: 9, height: 9)
                                .overlay(Circle().strokeBorder(Palette.paperCream, lineWidth: 1.5))
                                .offset(x: 1, y: -1)
                        }
                    }
                } else {
                    HStack(spacing: 4) {
                        StickerImageView(asset: .badgeProCrown, size: CGSize(width: 18, height: 18))
                        Text("Pro")
                            .font(PeelTypography.body(size: 13.5, weight: .bold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                    }
                    .padding(.leading, 8)
                    .padding(.trailing, 10)
                    .frame(height: 36)
                    .background {
                        ZStack {
                            Capsule().fill(Palette.paperCream.opacity(0.96))
                            Capsule().fill(Palette.lavenderSoft.opacity(0.42))
                        }
                    }
                    .overlay(Capsule().strokeBorder(Palette.lavender.opacity(0.65), lineWidth: 1))
                    .shadow(color: Palette.shadow.opacity(0.12), radius: 4, x: 0, y: 2)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(app.text("shelf.pro"))
    }

    private var questsHeaderButton: some View {
        Button {
            PeelHaptics.soft(quietMode: quietMode)
            showQuests = true
        } label: {
            ZStack(alignment: .topTrailing) {
                StickerImageView(asset: .badgeStreak, size: CGSize(width: 22, height: 22))
                    .shadow(color: Palette.shadow.opacity(0.16), radius: 1.8, x: 0, y: 1)
                    .stationeryCircleChrome(size: 36)

                if hasUnclaimedQuestRewards {
                    Circle()
                        .fill(Palette.coral)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().strokeBorder(Palette.paperCream, lineWidth: 1.6))
                        .offset(x: 1, y: -1)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(app.text("progress.quests.title"))
    }

    private var settingsHeaderButton: some View {
        Button {
            PeelHaptics.soft(quietMode: quietMode)
            app.showSettings = true
        } label: {
            StationeryGearIcon(side: 23, tiltDegrees: -6)
                .stationeryCircleChrome(size: 36)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(StickerPressStyle())
        .accessibilityLabel(app.text("settings.title"))
    }

    // MARK: - Hanging Wooden Tag Category Tabs (Full 6-Tag Fit at 390pt Without Clipping)

    private var hangingTabsRail: some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [Palette.woodWarm, Palette.woodDark.opacity(0.75)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 5)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Palette.woodDark.opacity(0.55)).frame(height: 1)
                }
                .offset(y: 1)

            HStack(alignment: .top, spacing: 5) {
                ForEach(ShopTab.allCases) { entry in
                    let isSelected = tab == entry
                    Button {
                        guard tab != entry else { return }
                        PeelHaptics.selection(quietMode: quietMode)
                        PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                            tab = entry
                        }
                    } label: {
                        VStack(spacing: 0) {
                            MarketTwineHangerShape()
                                .stroke(Palette.woodDark.opacity(0.65), lineWidth: 1.15)
                                .frame(width: 24, height: 9)
                                .opacity(isSelected ? 0.28 : 0.9)

                            Group {
                                if isSelected {
                                    HStack(spacing: 3.5) {
                                        Text(app.text(entry.titleKey))
                                            .font(PeelTypography.body(size: 13, weight: .bold))
                                            .foregroundStyle(Palette.ink)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.72)
                                            .allowsTightening(true)
                                        Circle()
                                            .strokeBorder(Palette.woodDark.opacity(0.75), lineWidth: 1.3)
                                            .background(Circle().fill(Palette.canvas))
                                            .frame(width: 5.5, height: 5.5)
                                    }
                                    .padding(.horizontal, 7)
                                    .frame(maxWidth: .infinity, minHeight: 32)
                                    .background(Palette.paperCream, in: MarketWoodPriceTagShape())
                                    .overlay(MarketWoodPriceTagShape().stroke(Palette.lavender.opacity(0.75), lineWidth: 1.4))
                                    .shadow(color: Palette.shadow.opacity(0.18), radius: 4.5, x: 0, y: 2)
                                } else {
                                    Text(app.text(entry.titleKey))
                                        .font(PeelTypography.body(size: 12.5, weight: .semibold))
                                        .foregroundStyle(Palette.ink)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.72)
                                        .allowsTightening(true)
                                        .padding(.horizontal, 5)
                                        .frame(maxWidth: .infinity, minHeight: 32)
                                        .background(
                                            LinearGradient(
                                                colors: [Palette.woodWarm, Palette.woodWarm.opacity(0.84)],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            ),
                                            in: RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                                .strokeBorder(Palette.woodDark.opacity(0.55), lineWidth: 1.05)
                                        )
                                        .shadow(color: Palette.shadow.opacity(0.14), radius: 3, x: 0, y: 1.5)
                                }
                            }
                            .offset(y: isSelected ? -2 : 0)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 10)
        }
        .padding(.top, -8)
    }

    // MARK: - Active Tab Content

    @ViewBuilder
    private var contentBody: some View {
        switch tab {
        case .stickers:
            stickersContent
        case .gacha:
            GachaView(embeddedInScroll: true)
        case .food, .outfits, .decor, .items:
            itemsContent
        }
    }

    // MARK: - Stickers Stall (Mystery Capsule Card + Wooden Shelf of Kraft Packets)

    private var stickersContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let error = app.commerce.shopError {
                DeckledPaperCard(fill: Palette.paperCream, padding: EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14), seed: 11) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(app.text("shop.offline"))
                                .font(PeelTypography.body(size: 13.5, weight: .semibold))
                                .foregroundStyle(Palette.inkSecondary)
                            Text(error)
                                .font(PeelTypography.caption)
                                .foregroundStyle(Palette.inkTertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        StitchedPillButton(app.text("common.retry"), role: .cream, compact: true) {
                            Task { await app.commerce.refreshRemote() }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16)
            }

            if !app.commerce.isStarterPackClaimed {
                starterPackBanner
                    .padding(.horizontal, 16)
            }

            if app.commerce.isLoadingShop && orderedPacks.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(0..<4, id: \.self) { _ in SkeletonBlock(height: 146) }
                }
                .padding(.horizontal, 16)
            } else if orderedPacks.isEmpty {
                EmptyStage(asset: .emptyShop, title: app.text("shop.empty.title"), bodyText: app.text("shop.empty.body"))
            } else {
                woodenStickerShelf(packs: orderedPacks)
                    .padding(.horizontal, 14)
            }
        }
    }

    private var starterPackBanner: some View {
        DeckledPaperCard(
            fill: Palette.butterSoft,
            padding: EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12),
            seed: 67
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 8) {
                    HStack(alignment: .center, spacing: 4) {
                        Text(app.text("shopv2.starterBox.title"))
                            .font(PeelTypography.handwritten(size: 18, relativeTo: .headline, uiStyle: .headline))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        Button {
                            PeelHaptics.soft(quietMode: quietMode)
                            showStarterPackOdds = true
                        } label: {
                            Image(systemName: "info.circle")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(Palette.inkSecondary)
                                .frame(minWidth: 26, minHeight: 26)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(GachaOddsSheet.titleText(languageCode: app.languageCode))
                    }

                    Spacer(minLength: 4)

                    StitchedPillButton(role: .primary, compact: true) {
                        guard !isBuyingStarterPack else { return }
                        isBuyingStarterPack = true
                        PeelHaptics.soft(quietMode: quietMode)
                        Task { @MainActor in
                            let purchased = await Billing.purchaseStarterPack(app: app)
                            isBuyingStarterPack = false
                            if purchased {
                                PeelHaptics.celebrate(quietMode: quietMode)
                                SoundPlayer.shared.playSFX(.chime, quietMode: quietMode)
                                app.showToast(app.text("shopv2.starterBox.claimed"), stickerAsset: "stk_outfit_head_beret")
                            }
                        }
                    } label: {
                        if isBuyingStarterPack {
                            ProgressView()
                                .tint(Palette.stickerWhite)
                        } else {
                            Text(starterPackPrice)
                                .font(PeelTypography.fishDigits(size: 14, weight: .bold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .disabled(isBuyingStarterPack)
                }

                HStack(spacing: 7) {
                    starterBoxItemPill(
                        assetKey: "stk_outfit_head_beret",
                        kind: .outfit,
                        caption: app.text("shopv2.starterBox.itemBeret")
                    )
                    starterBoxItemPill(
                        assetKey: UIStickerAsset.badgeFishCoin.rawValue,
                        kind: .fish,
                        caption: "+\(CommerceService.starterPackBonusFish)",
                        numeric: true
                    )
                    starterBoxItemPill(
                        assetKey: "stk_item_gacha_voucher",
                        kind: .consumable,
                        caption: app.text("shopv2.starterBox.itemToken")
                    )
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(app.text("shopv2.starterBox.title")), \(app.text("shopv2.starterBox.contents"))")
    }

    private func starterBoxItemPill(
        assetKey: String,
        kind: AssetCategoryKind,
        caption: String,
        numeric: Bool = false
    ) -> some View {
        VStack(spacing: 4) {
            AssetCategoryBadge(kind: kind, compact: true)
            StickerArtwork(name: assetKey, label: caption, tint: Palette.paperCream)
                .frame(width: 34, height: 34)
            Text(caption)
                .font(
                    numeric
                        ? PeelTypography.fishDigits(size: 12, weight: .bold)
                        : PeelTypography.body(size: 11.5, weight: .semibold)
                )
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(Palette.paperCream.opacity(0.92), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 0.9)
        )
    }

    private var mysteryCapsuleBanner: some View {
        ZStack(alignment: .leading) {
            // Dashed warm cream stationery card
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Palette.paperCream)
                .overlay(
                    PaperGrainOverlay(opacity: 0.055, seed: 0x4741_4348)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(
                            Palette.stitchLine.opacity(0.85),
                            style: StrokeStyle(lineWidth: 1.3, lineCap: .round, dash: [6, 4])
                        )
                )
                .shadow(color: Palette.shadow.opacity(0.12), radius: 9, x: 0, y: 4)

            HStack(spacing: 12) {
                // Spacer slot for protruding illustrated gacha machine
                Color.clear
                    .frame(width: 82, height: 108)

                VStack(alignment: .leading, spacing: 8) {
                    Text(app.text("shopv2.gachaBanner.title"))
                        .font(PeelTypography.sectionTitle)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 18, height: 18))
                            Text(app.format("shopv2.gachaBanner.price", GachaEngine.effectivePullPrice(isPro: app.commerce.isPro)))
                                .font(PeelTypography.fishDigits(size: 13.5, weight: .bold))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .frame(minHeight: 36)
                        .background(Palette.butterSoft, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.woodWarm.opacity(0.65), lineWidth: 1))

                        StitchedPillButton(
                            app.text("shopv2.gachaBanner.spin"),
                            role: .primary,
                            compact: true,
                            action: {
                                PeelHaptics.selection(quietMode: quietMode)
                                PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                                    tab = .gacha
                                }
                            }
                        )
                    }
                    .padding(.top, 2)
                }
                .padding(.vertical, 12)
                .padding(.trailing, 14)
            }

            // Illustrated vintage gacha machine slightly overlapping card top & bottom like concept_05
            Group {
                if let gachaImg = UIImage(named: "obj_gacha_machine") {
                    Image(uiImage: gachaImg)
                        .resizable()
                        .scaledToFit()
                } else {
                    StickerArtwork(name: "stk_item_gacha_box", label: "gacha", tint: Palette.lavenderSoft)
                }
            }
            .frame(width: 84, height: 132)
            .shadow(color: Palette.shadow.opacity(0.16), radius: 5, x: 0, y: 3)
            .offset(x: 10, y: -3)
            .allowsHitTesting(false)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            PeelHaptics.selection(quietMode: quietMode)
            PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                tab = .gacha
            }
        }
    }

    private func woodenStickerShelf(packs: [StickerPack]) -> some View {
        let rows = stride(from: 0, to: packs.count, by: 2).map { index in
            Array(packs[index..<min(index + 2, packs.count)])
        }

        return VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, rowPacks in
                // Dark warm wood cubby interior holding 2 crinkle kraft pouches
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(rowPacks) { pack in
                        Button {
                            PeelHaptics.soft(quietMode: quietMode)
                            selectedPack = pack
                        } label: {
                            ShopCard(pack: pack)
                        }
                        .buttonStyle(StickerPressStyle())
                    }
                    if rowPacks.count == 1 {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 14)
                .padding(.bottom, 8)
                .background {
                    LinearGradient(
                        colors: [
                            Palette.woodDark.opacity(0.92),
                            Palette.woodDark.opacity(0.76),
                            Palette.woodWarm.opacity(0.55)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }

                // Warm wooden shelf plank separating rows
                woodenShelfPlank(isBottom: rowIndex == rows.count - 1)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(7)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Palette.woodWarm, Palette.woodWarm.opacity(0.86)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Palette.woodDark.opacity(0.78), lineWidth: 1.6)
                )
                .shadow(color: Palette.shadow.opacity(0.22), radius: 10, x: 0, y: 5)
        }
    }

    private func woodenShelfPlank(isBottom: Bool) -> some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Palette.cottageGlow.opacity(0.32))
                .frame(height: 1.5)
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [Palette.woodWarm, Palette.woodDark.opacity(0.85)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: isBottom ? 8 : 10)
            if !isBottom {
                Rectangle()
                    .fill(Palette.ink.opacity(0.18))
                    .frame(height: 2)
            }
        }
    }

    // MARK: - Treats / Outfits / Cottage / Items Shelf

    private var itemsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if tab == .items && app.commerce.isPro {
                ProMonthlyPerksCard()
                    .padding(.horizontal, 16)
            }
            if tabItems.isEmpty {
                EmptyStage(asset: .emptyShop, title: app.text("shop.empty.title"), bodyText: app.text("shop.empty.body"))
            } else {
                woodenItemsShelf(items: tabItems)
                    .padding(.horizontal, 14)
            }
        }
    }

    private func woodenItemsShelf(items: [ShopItem]) -> some View {
        let rows = stride(from: 0, to: items.count, by: 2).map { index in
            Array(items[index..<min(index + 2, items.count)])
        }

        return VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, rowItems in
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(rowItems) { item in
                        Button {
                            PeelHaptics.soft(quietMode: quietMode)
                            selectedItem = item
                        } label: {
                            ShopItemCard(item: item)
                        }
                        .buttonStyle(StickerPressStyle())
                    }
                    if rowItems.count == 1 {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 12)
                .padding(.bottom, 10)
                .background(
                    LinearGradient(
                        colors: [
                            Palette.woodDark.opacity(0.88),
                            Palette.woodDark.opacity(0.70),
                            Palette.woodWarm.opacity(0.45)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                woodenShelfPlank(isBottom: rowIndex == rows.count - 1)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(7)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Palette.woodWarm)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Palette.woodDark.opacity(0.75), lineWidth: 1.5)
                )
                .shadow(color: Palette.shadow.opacity(0.20), radius: 10, x: 0, y: 5)
        }
    }

    private func handleDeepLinkIfNeeded() {
        if let sheetCmd = app.deepLinkSheet {
            if sheetCmd == "quests" {
                app.deepLinkSheet = nil
                showQuests = true
            } else if sheetCmd == "settings" {
                app.deepLinkSheet = nil
                app.showSettings = true
            } else if sheetCmd.hasPrefix("shoptab:") {
                let raw = String(sheetCmd.dropFirst("shoptab:".count))
                app.deepLinkSheet = nil
                if let matched = ShopTab(rawValue: raw) {
                    tab = matched
                }
            }
        }
        guard let targetID = app.deepLinkItemID else { return }
        app.deepLinkItemID = nil
        if let pack = app.commerce.catalog.first(where: { $0.id == targetID || $0.slug == targetID }) {
            tab = .stickers
            selectedPack = pack
        } else if let item = app.commerce.items.first(where: { $0.id == targetID }) {
            if let matchingTab = ShopTab.allCases.first(where: { $0.itemKinds.contains(item.kind) }) {
                tab = matchingTab
            }
            selectedItem = item
        }
    }
}

// MARK: - Crinkle Kraft Sticker Packet Tile (`ShopCard`)

struct ShopCard: View {
    @Environment(AppModel.self) private var app
    let pack: StickerPack

    var body: some View {
        let _ = app.commerce.snapshot
        let owned = app.commerce.ownedPackIDs().contains(pack.id)
        let showProRibbon = !owned && (pack.isProExclusive || pack.proPriceFish < pack.regularPriceFish)

        ZStack(alignment: .topTrailing) {
            // Crinkle-edge kraft paper pouch base (sized strictly to grid cell width so it never overflows)
            VStack(spacing: 4) {
                // Fanned die-cut stickers printed/peeking on the upper face of the pouch
                ZStack {
                    ForEach(Array(pack.items.prefix(3).enumerated()), id: \.element.id) { index, item in
                        let count = min(pack.items.count, 3)
                        let spread: CGFloat = count == 1 ? 0 : (count == 2 ? (index == 0 ? -20 : 20) : CGFloat(index - 1) * 21)
                        let tilt: Double = count == 1 ? -3 : (count == 2 ? (index == 0 ? -8 : 7) : Double(index - 1) * 9)
                        let liftY: CGFloat = (count == 3 && index == 1) ? -4 : 2

                        StickerArtwork(name: item.itemKey, label: item.itemKey, tint: Palette.glacierSoft)
                            .frame(width: count == 1 ? 58 : 48, height: count == 1 ? 58 : 48)
                            .shadow(color: Palette.shadow.opacity(0.22), radius: 3, x: 0, y: 2)
                            .rotationEffect(.degrees(tilt))
                            .offset(x: spread - (showProRibbon ? 10 : 0), y: liftY)
                    }
                }
                .frame(height: 68)
                .padding(.top, 16)

                Spacer(minLength: 0)

                // Full-width centered title across the bottom flat face of the kraft pouch, clear of corner price tags
                Text(pack.title(language: app.languageCode))
                    .font(PeelTypography.handwritten(size: 14.5, relativeTo: .subheadline, uiStyle: .subheadline))
                    .foregroundStyle(Color(red: 0.17, green: 0.14, blue: 0.12))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .center)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 10)
            }
            .frame(minWidth: 0, maxWidth: .infinity)
            .frame(height: 148)
            .background {
                if let packetImg = UIImage(named: "obj_sticker_packet") {
                    Image(uiImage: packetImg)
                        .resizable()
                } else {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Palette.kraft)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Palette.woodDark.opacity(0.5), lineWidth: 1)
                        )
                }
            }
            .shadow(color: Palette.ink.opacity(0.26), radius: 5, x: 0, y: 3)

            // Paper corner price tag + hanging lavender Pro bookmark ribbon
            VStack(alignment: .trailing, spacing: -2) {
                if owned {
                    HStack(spacing: 3) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                        Text(app.text("shop.owned"))
                            .font(PeelTypography.body(size: 10.5, weight: .bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color(red: 0.99, green: 0.97, blue: 0.93))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(red: 0.310, green: 0.416, blue: 0.318), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color(red: 0.99, green: 0.97, blue: 0.93).opacity(0.6), lineWidth: 1))
                    .shadow(color: Palette.shadow.opacity(0.18), radius: 2.5, x: 0, y: 1.5)
                } else {
                    if !pack.isProExclusive {
                        CornerPriceTagBadge(
                            text: pack.regularPriceFish == 0 ? app.text("shop.free") : "\(pack.regularPriceFish)"
                        )
                    }

                    if showProRibbon {
                        ProRibbonBookmark(
                            topText: "Pro",
                            bottomText: proRibbonBottomLabel
                        )
                        .padding(.trailing, 4)
                    }
                }
            }
            .offset(x: 2, y: -4)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var proRibbonBottomLabel: String {
        if pack.isProExclusive { return app.text("shopv2.proOnlyShort") }
        if pack.proPriceFish == 0 { return app.text("shop.free").lowercased() }
        return "\(pack.proPriceFish)"
    }
}

// MARK: - Paper Corner Price Tag & Lavender Bookmark Ribbon

private struct CornerPriceTagBadge: View {
    let text: String

    var body: some View {
        let darkKraftInk = Color(red: 0.17, green: 0.14, blue: 0.12)
        let walnutRim = Color(red: 0.42, green: 0.30, blue: 0.19)

        HStack(spacing: 4) {
            Circle()
                .strokeBorder(walnutRim, lineWidth: 1.2)
                .background(Circle().fill(walnutRim.opacity(0.20)))
                .frame(width: 6, height: 6)

            Text(text)
                .font(PeelTypography.fishDigits(size: 13.5, weight: .bold))
                .foregroundStyle(darkKraftInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.leading, 11)
        .padding(.trailing, 8)
        .padding(.vertical, 4.5)
        .background(
            LeftPointingTagShape()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.99, green: 0.93, blue: 0.76),
                            Color(red: 0.95, green: 0.85, blue: 0.63)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        )
        .overlay(
            LeftPointingTagShape()
                .stroke(walnutRim.opacity(0.85), lineWidth: 1.2)
        )
        .shadow(color: Palette.shadow.opacity(0.24), radius: 3, x: 0, y: 2)
    }
}

private struct LeftPointingTagShape: Shape {
    func path(in rect: CGRect) -> Path {
        let chamfer = min(9, rect.height * 0.38)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + chamfer, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - 3, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + 3), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 3))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - 3, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + chamfer, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        path.closeSubpath()
        return path
    }
}

private struct ProRibbonBookmark: View {
    let topText: String
    let bottomText: String

    var body: some View {
        VStack(spacing: -1.5) {
            Text(topText)
                .font(PeelTypography.body(size: 10.5, weight: .bold))
            Text(bottomText)
                .font(PeelTypography.body(size: 10.5, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 6)
        .padding(.top, 5)
        .padding(.bottom, 10)
        .frame(minWidth: 36)
        .background(
            RibbonTailShape()
                .fill(Palette.lavenderSoft)
        )
        .overlay(
            RibbonTailShape()
                .stroke(Palette.lavender, lineWidth: 1.1)
        )
        .shadow(color: Palette.shadow.opacity(0.18), radius: 2, x: 0, y: 1.5)
    }
}

private struct RibbonTailShape: Shape {
    func path(in rect: CGRect) -> Path {
        let notch = min(6, rect.height * 0.2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - notch))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Swipe-to-Rip Sticker Pack Unboxing Modal

struct StickerPackUnboxingModal: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let pack: StickerPack
    let onDone: () -> Void

    @State private var ripProgress: CGFloat = 0
    @State private var lastRipTickStep = 0
    @State private var isRipped = false
    @State private var stickersBursted = false
    @State private var packetCenterPoint: CGPoint = .zero

    private var quietMode: Bool { app.penguin.state.quietMode }
    private var allowMotion: Bool { PeelMotion.allowsAmbientMotion(reduceMotion: reduceMotion, quietMode: quietMode) }

    var body: some View {
        ZStack {
            Palette.canvas
                .overlay(PaperGrainOverlay(opacity: 0.06, seed: 0x554E_4258))
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Text(isRipped ? app.text("shopv2.unbox.revealed") : app.text("shopv2.unbox.title"))
                    .font(PeelTypography.pageTitle)
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                    .padding(.top, 20)
                    .padding(.horizontal, 20)

                Spacer(minLength: 4)

                // Interactive rip-open pouch stage
                ZStack {
                    if stickersBursted {
                        burstedStickersFan
                    }

                    pouchInteractiveBody
                        .background(
                            GeometryReader { geo in
                                Color.clear.onAppear {
                                    let f = geo.frame(in: .named(PeelFlightSpace.name))
                                    packetCenterPoint = CGPoint(x: f.midX, y: f.midY)
                                }
                            }
                        )
                }
                .frame(height: 296)

                Spacer(minLength: 4)

                if isRipped {
                    StitchedPillButton(
                        app.text("shopv2.unbox.keep"),
                        role: .primary,
                        fullWidth: true,
                        action: { tuckIntoJournalAndDismiss() }
                    )
                    .padding(.horizontal, 24)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                } else {
                    let hintText = app.text("shopv2.unbox.hint").trimmingCharacters(in: .whitespacesAndNewlines)
                    VStack(spacing: 10) {
                        if !hintText.isEmpty {
                            Text(hintText)
                                .font(PeelTypography.body(size: 13.5, weight: .medium))
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        StitchedPillButton(
                            app.text("shopv2.unbox.tapFallback"),
                            role: .cream,
                            compact: true,
                            action: { triggerRipComplete() }
                        )
                    }
                    .padding(.horizontal, 24)
                }
            }
            .padding(.bottom, 24)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var pouchInteractiveBody: some View {
        let pouchW: CGFloat = 264
        let pouchH: CGFloat = 204
        let tearInk = Color(red: 0.25, green: 0.19, blue: 0.14)

        return ZStack(alignment: .top) {
            // Main kraft pouch body
            ZStack {
                if let img = UIImage(named: "obj_sticker_packet") {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Palette.kraft)
                }

                VStack(spacing: 6) {
                    Spacer()
                    let pouchInk = Color(red: 0.17, green: 0.14, blue: 0.12)
                    Text(pack.title(language: app.languageCode))
                        .font(PeelTypography.sectionTitle)
                        .foregroundStyle(pouchInk)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 18)
                    Text(app.format("shopv2.unbox.packCount", pack.items.count))
                        .font(PeelTypography.caption)
                        .foregroundStyle(pouchInk.opacity(0.76))
                    Spacer()
                }
            }
            .frame(width: pouchW, height: pouchH)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: Palette.shadow.opacity(0.22), radius: 11, x: 0, y: 5)
            .offset(y: isRipped ? 56 : 16)
            .opacity(isRipped ? 0.55 : 1.0)
            .scaleEffect(isRipped ? 0.92 : 1.0)

            // Soft washi-perforated kraft tear strip with paper pull tab
            if !isRipped {
                VStack(spacing: 0) {
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.95, green: 0.89, blue: 0.78),
                                        Color(red: 0.89, green: 0.80, blue: 0.66)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(tearInk.opacity(0.32), lineWidth: 1)
                            )

                        // Soft sage/butter paper reveal slit as user slides right
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Palette.sageSoft.opacity(0.72))
                            .frame(width: max(48, pouchW * ripProgress))

                        // Delicate perforated tear seam along bottom of crimp strip
                        Path { p in
                            p.move(to: CGPoint(x: 12, y: 34))
                            p.addLine(to: CGPoint(x: pouchW - 12, y: 34))
                        }
                        .stroke(tearInk.opacity(0.45), style: StrokeStyle(lineWidth: 1.25, lineCap: .round, dash: [4, 4]))

                        // Tactile stitched paper pull tab sliding along the perforation
                        HStack(spacing: 3) {
                            Circle()
                                .fill(tearInk.opacity(0.38))
                                .frame(width: 4, height: 4)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .bold))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .bold))
                                .opacity(0.65)
                        }
                        .foregroundStyle(tearInk)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(
                            Color(red: 0.99, green: 0.96, blue: 0.90),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(tearInk.opacity(0.38), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        )
                        .shadow(color: Palette.shadow.opacity(0.14), radius: 3, x: 0, y: 1.5)
                        .offset(x: 6 + ripProgress * (pouchW - 64))
                    }
                    .frame(width: pouchW, height: 38)
                    .rotationEffect(.degrees(Double(-ripProgress) * 12), anchor: .topTrailing)
                    .offset(x: ripProgress * 12, y: -ripProgress * 16)
                }
                .offset(y: 4)
                .contentShape(Rectangle().inset(by: -16))
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            let dx = max(0, value.translation.width)
                            let next = min(1, dx / (pouchW * 0.78))
                            ripProgress = next
                            let step = Int(next * 6)
                            if step > lastRipTickStep {
                                lastRipTickStep = step
                                PeelHaptics.ratchetTick(quietMode: quietMode)
                            }
                            if next >= 0.72 {
                                triggerRipComplete()
                            }
                        }
                        .onEnded { _ in
                            if !isRipped {
                                PeelMotion.run(PeelMotion.snappy, reduceMotion: reduceMotion, quietMode: quietMode) {
                                    ripProgress = 0
                                    lastRipTickStep = 0
                                }
                            }
                        }
                )
            }
        }
    }

    private var burstedStickersFan: some View {
        let items = Array(pack.items.prefix(6))
        let count = max(items.count, 1)

        return ZStack {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let normalized = count == 1 ? 0.0 : (Double(index) / Double(count - 1)) - 0.5
                let fanAngle = normalized * 34.0
                let offsetX = CGFloat(normalized) * min(CGFloat(count) * 44, 188)
                let offsetY = -72 + abs(CGFloat(normalized)) * 34

                StickerArtwork(name: item.itemKey, label: item.itemKey, tint: Palette.butterSoft)
                    .frame(width: 82, height: 82)
                    .shadow(color: Palette.shadow.opacity(0.24), radius: 8, x: 0, y: 4)
                    .rotationEffect(.degrees(fanAngle))
                    .offset(x: offsetX, y: offsetY)
                    .transition(.scale(scale: 0.25).combined(with: .opacity))
            }
        }
    }

    private func triggerRipComplete() {
        guard !isRipped else { return }
        PeelHaptics.solid(intensity: 0.9, quietMode: quietMode)
        ShopSoundFX.shared.play(.pagePeel, quietMode: quietMode)

        PeelMotion.run(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode) {
            ripProgress = 1
            isRipped = true
            stickersBursted = true
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(160))
            ShopSoundFX.shared.play(.chime, quietMode: quietMode)
            PeelHaptics.celebrate(quietMode: quietMode)
        }
    }

    private func tuckIntoJournalAndDismiss() {
        PeelHaptics.soft(quietMode: quietMode)
        let origin = packetCenterPoint == .zero ? CGPoint(x: 196, y: 380) : packetCenterPoint
        if let dest = app.flights.anchorPoint(for: .dockJournal) {
            for (index, item) in pack.items.prefix(3).enumerated() {
                let start = CGPoint(x: origin.x + CGFloat(index - 1) * 32, y: origin.y - 40)
                app.flights.launchSticker(
                    asset: item.itemKey,
                    from: start,
                    to: dest,
                    size: 44,
                    targetDockTab: index == 0 ? .journal : nil
                )
            }
        } else {
            app.flights.triggerDockBounce(.journal)
        }
        onDone()
    }
}

// MARK: - Pro Monthly Perks Card

struct ProMonthlyPerksCard: View {
    @Environment(AppModel.self) private var app
    @State private var claimedMonths: Set<String> = []

    private var currentMonth: String {
        DateKeys.month(fromDayKey: DateKeys.day(Date(), timeZone: .current))
    }

    private var canClaim: Bool {
        ProPerks.canClaimMonthlyGift(isPro: app.commerce.isPro, monthKey: currentMonth, claimedMonths: claimedMonths)
    }

    var body: some View {
        DeckledPaperCard(fill: Palette.paperCream, padding: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16), seed: 19) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    StickerImageView(asset: .badgeProCrown, size: CGSize(width: 22, height: 22))
                    Text(app.text("progress.shop.proPerks.title"))
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)
                }
                Text(app.text("progress.shop.proPerks.body"))
                    .font(PeelTypography.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if canClaim {
                    StitchedPillButton(app.text("progress.shop.proPerks.claim"), role: .primary, compact: true) {
                        claimPerks()
                    }
                    .padding(.top, 4)
                } else {
                    Text(app.text("progress.shop.proPerks.claimed"))
                        .font(PeelTypography.body(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.waxSage)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: .lavender, width: 72, height: 18, rotationDegrees: 2)
                .offset(y: -8)
        }
        .onAppear {
            claimedMonths = ProgressLocalStore.claimedProMonths(userID: app.commerce.currentUserId)
        }
    }

    private func claimPerks() {
        Task {
            let ok = await app.commerce.claimProMonthlyPerks(monthKey: currentMonth)
            guard ok else { return }
            ProgressLocalStore.markProMonthClaimed(currentMonth, userID: app.commerce.currentUserId)
            claimedMonths.insert(currentMonth)
            PeelHaptics.celebrate(quietMode: app.penguin.state.quietMode)
            app.showToast(app.text("progress.shop.proPerks.success"))
        }
    }
}

// MARK: - Compact Market Wood Tag Shapes

private struct MarketTwineHangerShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX - rect.width * 0.34, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY + 1))
        path.addLine(to: CGPoint(x: rect.midX + rect.width * 0.34, y: rect.maxY))
        return path
    }
}

private struct MarketWoodPriceTagShape: Shape {
    func path(in rect: CGRect) -> Path {
        let chamfer: CGFloat = min(6.5, rect.height * 0.26)
        let r: CGFloat = 5.5
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - chamfer, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + chamfer))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - chamfer))
        path.addLine(to: CGPoint(x: rect.maxX - chamfer, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Shop Item Card & Detail (Treats, Outfits, Cottage, Items)

struct ShopItemCard: View {
    @Environment(AppModel.self) private var app
    let item: ShopItem

    var body: some View {
        let _ = app.commerce.snapshot
        let owned = app.commerce.quantity(of: item.id)
        let quote = app.commerce.quote(for: item)
        let basePrice = app.commerce.isPro ? item.proPriceFish : item.regularPriceFish
        let onSale = SalePricing.isSaleActive(
            salePriceFish: item.salePriceFish,
            saleUntil: item.saleUntil,
            regularOrProBase: basePrice
        )

        let categoryKind = AssetCategoryKind.from(shopItem: item)
        let bundleChildCount = item.kind == .bundle ? (RoomBundleMetadata.decode(item.metadataJSON)?.itemIDs.count ?? 0) : 0

        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topLeading) {
                    StickerArtwork(name: item.assetKey, label: item.id, tint: Palette.glacierSoft)
                        .frame(width: 64, height: 64)
                        .frame(maxWidth: .infinity)
                        .frame(height: 88)
                        .padding(.top, 10)
                        .background(Palette.elevated.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    HStack(spacing: 4) {
                        AssetCategoryBadge(kind: categoryKind, compact: true)
                        if bundleChildCount > 0 {
                            Text(app.format("badge.bundle.count", bundleChildCount))
                                .font(PeelTypography.body(size: 9.5, weight: .semibold))
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(5)
                }

                Text(item.title(language: app.languageCode))
                    .font(PeelTypography.handwritten(size: 15, relativeTo: .subheadline, uiStyle: .subheadline))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, minHeight: 38, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 5) {
                    if !item.stackable && owned >= 1 {
                        HStack(spacing: 4) {
                            StationeryCheckBadgeIcon(checked: true, style: .sage, size: 13.5)
                            Text(app.text("editor.owned"))
                                .font(PeelTypography.body(size: 11.5, weight: .bold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Palette.waxSage)
                    } else {
                        HStack(spacing: 3) {
                            StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 15, height: 15))
                            Text(quote.unitPrice == 0 ? app.text("shop.free") : "\(quote.unitPrice)")
                                .font(PeelTypography.fishDigits(size: 13, weight: .bold))
                                .foregroundStyle(onSale ? Palette.coral : Palette.ink)
                            if onSale {
                                Text("\(basePrice)")
                                    .font(PeelTypography.fishDigits(size: 11, weight: .regular))
                                    .strikethrough()
                                    .foregroundStyle(Palette.inkTertiary)
                            }
                        }
                        Spacer(minLength: 2)
                        if item.stackable && owned > 0 {
                            Text("×\(owned)")
                                .font(PeelTypography.fishDigits(size: 11, weight: .semibold))
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                }
            }
            .padding(10)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Palette.paperCream)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Palette.stitchLine.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    )
                    .shadow(color: Palette.shadow.opacity(0.18), radius: 5, x: 0, y: 3)
            }

            if onSale {
                Text(app.text("progress.shop.sale"))
                    .font(PeelTypography.body(size: 10, weight: .bold))
                    .foregroundStyle(Palette.stickerWhite)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Palette.coral, in: Capsule())
                    .offset(x: -6, y: 6)
            }
        }
    }
}

struct ShopItemDetail: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let item: ShopItem
    var onJumpToGacha: (() -> Void)? = nil
    @State private var working = false
    @State private var showMembership = false
    @State private var shortfallContext: FishShortfallContext? = nil

    private var canUseDirectly: Bool {
        ["item_energy_bento", "item_affection_musicbox", "item_adventure_compass", "item_gacha_voucher"].contains(item.id)
    }

    var body: some View {
        let _ = app.commerce.snapshot
        let bundleBreakdown = (item.kind == .bundle && !item.stackable) ? app.commerce.bundleQuote(for: item) : nil
        let quote = bundleBreakdown?.quote ?? app.commerce.quote(for: item)
        let owned = app.commerce.quantity(of: item.id)
        let basePrice = app.commerce.isPro ? item.proPriceFish : item.regularPriceFish
        let onSale = SalePricing.isSaleActive(
            salePriceFish: item.salePriceFish,
            saleUntil: item.saleUntil,
            regularOrProBase: basePrice
        )

        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        let categoryKind = AssetCategoryKind.from(shopItem: item)
                        let slotTitleKey = AssetCategoryKind.slotTitleKey(for: item)
                        let bundleChildren: [ShopItem] = {
                            guard item.kind == .bundle,
                                  let ids = RoomBundleMetadata.decode(item.metadataJSON)?.itemIDs else { return [] }
                            return ids.compactMap { cid in app.commerce.items.first(where: { $0.id == cid }) }
                        }()

                        DeckledPaperCard(fill: Palette.paperCream, padding: EdgeInsets(top: 16, leading: 16, bottom: 18, trailing: 16), seed: 29) {
                            VStack(spacing: 10) {
                                HStack(spacing: 6) {
                                    AssetCategoryBadge(kind: categoryKind, compact: false)
                                    if let slotTitleKey {
                                        Text(app.text(slotTitleKey))
                                            .font(PeelTypography.body(size: 11, weight: .semibold))
                                            .foregroundStyle(Palette.inkSecondary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3.5)
                                            .background(Palette.elevated, in: Capsule())
                                            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 0.85))
                                    } else if !bundleChildren.isEmpty {
                                        Text(app.format("badge.bundle.count", bundleChildren.count))
                                            .font(PeelTypography.body(size: 11, weight: .semibold))
                                            .foregroundStyle(Palette.inkSecondary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3.5)
                                            .background(Palette.elevated, in: Capsule())
                                            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 0.85))
                                    }
                                    Spacer(minLength: 0)
                                }

                                StickerArtwork(name: item.assetKey, label: item.id, tint: Palette.glacierSoft)
                                    .frame(width: 120, height: 120)
                                    .frame(maxWidth: .infinity)
                            }
                        }

                        if !bundleChildren.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(app.text("badge.bundle.includes"))
                                    .font(PeelTypography.body(size: 13, weight: .bold))
                                    .foregroundStyle(Palette.ink)
                                FlowLayout(spacing: 8) {
                                    ForEach(bundleChildren) { child in
                                        CompactRewardChip(
                                            assetKey: child.assetKey,
                                            kind: AssetCategoryKind.from(shopItem: child),
                                            label: child.title(language: app.languageCode),
                                            owned: app.commerce.quantity(of: child.id) > 0
                                        )
                                    }
                                }
                            }
                        }

                        if onSale, let until = item.saleUntil, let left = SalePricing.remainingText(until: until) {
                            HStack(spacing: 6) {
                                Text(app.text("progress.shop.sale"))
                                    .font(PeelTypography.body(size: 11, weight: .bold))
                                    .foregroundStyle(Palette.stickerWhite)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Palette.coral, in: Capsule())
                                Text(app.format("progress.shop.saleEnds", left))
                                    .font(PeelTypography.body(size: 12, weight: .semibold))
                                    .foregroundStyle(Palette.coral)
                            }
                        }

                        Text(item.detail(language: app.languageCode))
                            .font(PeelTypography.body)
                            .foregroundStyle(Palette.inkSecondary)

                        if let bundleBreakdown, bundleBreakdown.ownedChildCount > 0, quote.status != "already_owned" {
                            HStack(spacing: 6) {
                                Image(systemName: "tag.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Palette.waxSage)
                                Text(app.format("bundle.ownedDeduction", bundleBreakdown.ownedChildCount, bundleBreakdown.totalChildCount))
                                    .font(PeelTypography.body(size: 12.5, weight: .semibold))
                                    .foregroundStyle(Palette.waxSage)
                                if bundleBreakdown.originalUnitPrice > quote.totalPrice {
                                    Text("\(bundleBreakdown.originalUnitPrice)")
                                        .font(PeelTypography.fishDigits(size: 12, weight: .medium))
                                        .strikethrough()
                                        .foregroundStyle(Palette.inkSecondary)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Palette.sageSoft, in: Capsule())
                        }

                        if item.stackable && owned > 0 {
                            Text(app.format("progress.shop.ownedCount", owned))
                                .font(PeelTypography.body(size: 13.5, weight: .semibold))
                                .foregroundStyle(Palette.waxSage)

                            if canUseDirectly {
                                StitchedPillButton(
                                    item.id == "item_gacha_voucher" ? app.text("shopv2.item.useVoucher") : app.text("shopv2.item.useNow"),
                                    role: .sage,
                                    fullWidth: true,
                                    action: { useOwnedConsumable() }
                                )
                                .disabled(working)
                            }
                        }

                        if quote.status == "already_owned" {
                            HStack(spacing: 6) {
                                StationeryCheckBadgeIcon(checked: true, style: .sage, size: 18)
                                Text(app.text("editor.owned"))
                                    .font(PeelTypography.cardTitle)
                                    .foregroundStyle(Palette.waxSage)
                            }
                        } else if quote.block == .maxOwnedReached {
                            Text(app.text("progress.shop.maxed"))
                                .font(PeelTypography.cardTitle)
                                .foregroundStyle(Palette.waxSage)
                        } else if quote.block == .proRequired {
                            StitchedPillButton(app.text("shop.exclusive"), role: .primary, fullWidth: true) {
                                showMembership = true
                            }
                        } else {
                            let unaffordable = app.commerce.balance < quote.totalPrice || quote.block == .insufficientFish
                            StitchedPillButton(
                                quote.totalPrice == 0 ? app.text("shop.free") : app.format("progress.shop.buyCount", quote.totalPrice),
                                role: unaffordable ? .cream : .primary,
                                fullWidth: true,
                                action: {
                                    guard !working else { return }
                                    if unaffordable {
                                        PeelHaptics.soft(quietMode: app.penguin.state.quietMode)
                                        shortfallContext = FishShortfallContext(
                                            itemTitle: item.title(language: app.languageCode),
                                            shortfall: max(1, quote.totalPrice - app.commerce.balance)
                                        )
                                        return
                                    }
                                    working = true
                                    Task {
                                        let result = await app.commerce.purchase(item: item, quantity: 1)
                                        working = false
                                        if result.canPurchase || result.status == "already_owned" {
                                            PeelHaptics.celebrate(quietMode: app.penguin.state.quietMode)
                                            ShopSoundFX.shared.play(.chime, quietMode: app.penguin.state.quietMode)
                                            app.showToast(app.text("shop.success"))
                                            dismiss()
                                        } else if result.block == .insufficientFish {
                                            shortfallContext = FishShortfallContext(
                                                itemTitle: item.title(language: app.languageCode),
                                                shortfall: max(1, result.totalPrice - app.commerce.balance)
                                            )
                                        } else if result.block == .proRequired {
                                            showMembership = true
                                        } else {
                                            app.showToast(app.text("shop.offline"))
                                        }
                                    }
                                }
                            )
                            .disabled(working)
                            .opacity(working || unaffordable ? 0.75 : 1)
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle(item.title(language: app.languageCode))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(app.text("common.close")) { dismiss() } } }
        }
        .sheet(isPresented: $showMembership) { PaywallView() }
        .sheet(item: $shortfallContext) { ctx in
            FishShortfallReplenishSheet(context: ctx) {
                shortfallContext = nil
                dismiss()
            }
        }
    }

    private func useOwnedConsumable() {
        guard !working else { return }
        if item.id == "item_gacha_voucher" {
            dismiss()
            onJumpToGacha?()
            return
        }
        if item.id == "item_adventure_compass" {
            guard let adv = app.penguin.state.adventure, !adv.claimed, adv.returnsAt > Date() else {
                PeelHaptics.soft(quietMode: app.penguin.state.quietMode)
                app.showToast(app.text("shopv2.item.compassIdle"))
                return
            }
            working = true
            Task {
                let ok = await app.commerce.consume(item: item, quantity: 1, context: "adventure_compass")
                working = false
                guard ok else { return }
                app.penguin.state.adventure?.returnsAt = Date()
                app.penguin.save()
                PeelHaptics.celebrate(quietMode: app.penguin.state.quietMode)
                ShopSoundFX.shared.play(.chime, quietMode: app.penguin.state.quietMode)
                app.showToast(app.text("shopv2.item.compassUsed"))
                dismiss()
            }
            return
        }
        working = true
        Task {
            let ok = await app.commerce.consume(item: item, quantity: 1, context: item.id)
            working = false
            guard ok else { return }
            if item.id == "item_energy_bento" {
                app.penguin.state.hunger = 100
                app.penguin.state.hungerUpdatedAt = Date()
                app.penguin.state.affectionXP += 55
                app.penguin.save()
                PeelHaptics.celebrate(quietMode: app.penguin.state.quietMode)
                ShopSoundFX.shared.play(.chime, quietMode: app.penguin.state.quietMode)
                app.showToast(app.text("shopv2.item.bentoUsed"))
            } else if item.id == "item_affection_musicbox" {
                app.penguin.state.affectionXP += 90
                app.penguin.save()
                PeelHaptics.celebrate(quietMode: app.penguin.state.quietMode)
                ShopSoundFX.shared.play(.chime, quietMode: app.penguin.state.quietMode)
                app.showToast(app.text("shopv2.item.musicboxUsed"))
            }
            dismiss()
        }
    }
}

// MARK: - Pack Detail Sheet (Triggers Swipe-to-Rip Unboxing on Purchase!)

struct PackDetail: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let pack: StickerPack
    var trySticker: ((String) -> Void)? = nil
    var onPurchased: ((StickerPack) -> Void)? = nil

    @State private var working = false
    @State private var showMembership = false
    @State private var shortfallContext: FishShortfallContext? = nil

    var body: some View {
        let _ = app.commerce.snapshot
        let quote = app.commerce.quote(for: pack)

        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055))
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(pack.detail(language: app.languageCode))
                            .font(PeelTypography.body)
                            .foregroundStyle(Palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) {
                                packPriceBadges
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                packPriceBadges
                            }
                        }

                        DeckledPaperCard(fill: Palette.paperCream, padding: EdgeInsets(top: 16, leading: 14, bottom: 16, trailing: 14), seed: 31) {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84))], spacing: 12) {
                                ForEach(pack.items) { item in
                                    StickerArtwork(name: item.itemKey, label: item.itemKey, tint: Palette.glacierSoft)
                                        .frame(width: 82, height: 82)
                                }
                            }
                        }

                        if quote.status == "already_owned" {
                            HStack(spacing: 6) {
                                StationeryCheckBadgeIcon(checked: true, style: .sage, size: 18)
                                Text(app.text("shop.owned"))
                                    .font(PeelTypography.cardTitle)
                                    .foregroundStyle(Palette.waxSage)
                            }
                        } else if let block = quote.block, block == .proRequired {
                            StitchedPillButton(app.text("shop.exclusive"), role: .primary, fullWidth: true) {
                                showMembership = true
                            }
                        } else {
                            let unaffordable = app.commerce.balance < quote.finalPrice || quote.block == .insufficientFish
                            StitchedPillButton(
                                quote.finalPrice == 0 ? app.text("shop.free") : app.format("shop.buy", quote.finalPrice),
                                role: unaffordable ? .cream : .primary,
                                fullWidth: true,
                                action: {
                                    guard !working else { return }
                                    if unaffordable {
                                        PeelHaptics.soft(quietMode: app.penguin.state.quietMode)
                                        shortfallContext = FishShortfallContext(
                                            itemTitle: pack.title(language: app.languageCode),
                                            shortfall: max(1, quote.finalPrice - app.commerce.balance)
                                        )
                                        return
                                    }
                                    working = true
                                    Task {
                                        let result = await app.commerce.purchase(pack)
                                        working = false
                                        if result.canPurchase || result.status == "already_owned" {
                                            PeelHaptics.solid(quietMode: app.penguin.state.quietMode)
                                            if let onPurchased {
                                                onPurchased(pack)
                                            } else {
                                                app.showToast(app.text("shop.success"))
                                                dismiss()
                                            }
                                        } else if result.block == .insufficientFish {
                                            shortfallContext = FishShortfallContext(
                                                itemTitle: pack.title(language: app.languageCode),
                                                shortfall: max(1, result.finalPrice - app.commerce.balance)
                                            )
                                        } else if result.block == .proRequired {
                                            showMembership = true
                                        } else {
                                            app.showToast(app.text("shop.offline"))
                                        }
                                    }
                                }
                            )
                            .disabled(working)
                            .opacity(working || unaffordable ? 0.75 : 1)
                        }

                        if let trySticker, let key = pack.items.first?.itemKey {
                            StitchedPillButton(app.text("shop.try"), role: .cream, fullWidth: true) {
                                trySticker(key)
                            }
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle(pack.title(language: app.languageCode))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(app.text("common.close")) { dismiss() } } }
        }
        .sheet(isPresented: $showMembership) { PaywallView() }
        .sheet(item: $shortfallContext) { ctx in
            FishShortfallReplenishSheet(context: ctx) {
                shortfallContext = nil
                dismiss()
            }
        }
    }

    @ViewBuilder
    private var packPriceBadges: some View {
        if !pack.isProExclusive {
            HStack(spacing: 4) {
                StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 16, height: 16))
                Text(app.format("shop.regularAmount", pack.regularPriceFish))
                    .font(PeelTypography.body(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Palette.butterSoft, in: Capsule())
        }
        Button {
            showMembership = true
        } label: {
            HStack(spacing: 4) {
                StickerImageView(asset: .badgeProCrown, size: CGSize(width: 15, height: 15))
                Text(app.format("shop.memberAmount", pack.proPriceFish))
                    .font(PeelTypography.body(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 36)
            .background(Palette.lavenderSoft, in: Capsule())
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .disabled(app.commerce.isPro)
    }
}
