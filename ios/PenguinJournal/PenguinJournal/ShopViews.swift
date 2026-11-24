import PenguinCore
import SwiftUI

enum ShopTab: String, CaseIterable, Identifiable {
    case stickers
    case food
    case outfits
    case decor
    case items
    case gacha

    var id: String { rawValue }

    var titleKey: String { "progress.shop.tab.\(rawValue)" }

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

struct ShopView: View {
    @Environment(AppModel.self) private var app
    var trySticker: ((String) -> Void)? = nil
    @State private var tab: ShopTab = .stickers
    @State private var category = "all"
    @State private var selectedPack: StickerPack?
    @State private var selectedItem: ShopItem?
    @State private var selectedStickerKey: String?
    @State private var showQuests = false

    private var packs: [StickerPack] {
        let _ = app.commerce.snapshot
        return app.commerce.catalog.filter { category == "all" || $0.category == category }
    }

    private var tabItems: [ShopItem] {
        let _ = app.commerce.snapshot
        let kinds = Set(tab.itemKinds)
        return app.commerce.items.filter { $0.isAvailable && kinds.contains($0.kind) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow
            topTabsBar
            contentBody
        }
        .padding(.top, 12)
        .sheet(item: $selectedPack, onDismiss: {
            if let key = selectedStickerKey {
                selectedStickerKey = nil
                trySticker?(key)
            }
        }) { pack in
            PackDetail(pack: pack, trySticker: trySticker == nil ? nil : { key in
                selectedStickerKey = key
                selectedPack = nil
            })
        }
        .sheet(item: $selectedItem) { item in
            ShopItemDetail(item: item)
        }
        .sheet(isPresented: $showQuests) {
            QuestSheetView()
        }
        .onAppear {
            handleDeepLinkIfNeeded()
        }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Text(app.text("shop.title"))
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.ink)
            Spacer()
            Button {
                showQuests = true
            } label: {
                StickerImageView(asset: .badgeStreak, size: CGSize(width: 24, height: 24))
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(app.text("progress.quests.title"))
            if app.commerce.isPro {
                StickerImageView(asset: .badgeProCrown, size: CGSize(width: 22, height: 22))
            }
            FishChip(amount: app.commerce.balance) { app.showLedger = true }
        }
        .padding(.horizontal, 16)
    }

    private var topTabsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ShopTab.allCases) { entry in
                    Button(app.text(entry.titleKey)) { tab = entry }
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(tab == entry ? Palette.lavender.opacity(0.35) : Palette.elevated, in: Capsule())
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        switch tab {
        case .stickers:
            stickersContent
        case .gacha:
            GachaView()
        case .food, .outfits, .decor, .items:
            itemsContent
        }
    }

    private var stickersContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filter("all", "shop.category.all")
                    filter("mood_set", "shop.category.mood_set")
                    filter("sticker_pack", "shop.category.sticker_pack")
                    filter("washi_tape", "shop.category.washi_tape")
                    filter("polaroid_frame", "shop.category.polaroid_frame")
                }
                .padding(.horizontal, 16)
            }
            if let error = app.commerce.shopError {
                VStack(alignment: .leading, spacing: 8) {
                    Text(app.text("shop.offline")).foregroundStyle(Palette.inkSecondary)
                    Text(error).font(.system(.caption, design: .rounded)).foregroundStyle(Palette.inkTertiary).lineLimit(3)
                    Button(app.text("shop.retry")) { Task { await app.commerce.refreshRemote() } }
                        .buttonStyle(PaperButtonStyle(role: .quiet))
                }
                .padding(.horizontal, 16)
            }
            if app.commerce.isLoadingShop && packs.isEmpty {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(0..<4, id: \.self) { _ in SkeletonBlock() }
                }
                .padding(.horizontal, 16)
            } else if packs.isEmpty {
                EmptyStage(asset: .emptyShop, title: app.text("shop.empty.title"), bodyText: app.text("shop.empty.body"))
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(packs) { pack in
                            Button { selectedPack = pack } label: { ShopCard(pack: pack) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    private var itemsContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if tab == .items && app.commerce.isPro {
                    ProMonthlyPerksCard()
                        .padding(.horizontal, 16)
                }
                if tabItems.isEmpty {
                    EmptyStage(asset: .emptyShop, title: app.text("shop.empty.title"), bodyText: app.text("shop.empty.body"))
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(tabItems) { item in
                            Button { selectedItem = item } label: { ShopItemCard(item: item) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    private var columns: [GridItem] {
        [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    }

    private func filter(_ id: String, _ key: String) -> some View {
        Button(app.text(key)) { category = id }
            .font(.system(.subheadline, design: .rounded).weight(.semibold))
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(category == id ? Palette.lavender.opacity(0.35) : Palette.elevated, in: Capsule())
    }

    private func handleDeepLinkIfNeeded() {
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                StickerImageView(asset: .badgeProCrown, size: CGSize(width: 18, height: 18))
                Text(app.text("progress.shop.proPerks.title"))
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Palette.ink)
            }
            Text(app.text("progress.shop.proPerks.body"))
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(Palette.inkSecondary)
            if canClaim {
                Button(app.text("progress.shop.proPerks.claim")) {
                    claimPerks()
                }
                .buttonStyle(PaperButtonStyle())
            } else {
                Text(app.text("progress.shop.proPerks.claimed"))
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(Palette.sage)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.elevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.lavender, lineWidth: 1))
        .onAppear {
            claimedMonths = ProgressLocalStore.claimedProMonths()
        }
    }

    private func claimPerks() {
        Task {
            if let giftItem = app.commerce.items.first(where: { $0.id == ProPerks.monthlyGiftItemID }) {
                _ = await app.commerce.purchase(item: giftItem, quantity: 1)
            }
            if let freezeItem = app.commerce.items.first(where: { $0.id == StreakCalculator.freezeItemID }) {
                let ownedFreezes = app.commerce.quantity(of: StreakCalculator.freezeItemID)
                if ProPerks.canClaimMonthlyFreeze(
                    isPro: app.commerce.isPro,
                    monthKey: currentMonth,
                    claimedMonths: claimedMonths,
                    ownedFreezes: ownedFreezes
                ) {
                    let freeFreeze = ShopItem(
                        id: freezeItem.id,
                        kind: freezeItem.kind,
                        titleI18n: freezeItem.titleI18n,
                        descriptionI18n: freezeItem.descriptionI18n,
                        assetKey: freezeItem.assetKey,
                        regularPriceFish: 0,
                        proPriceFish: 0,
                        isProExclusive: false,
                        isAvailable: true,
                        stackable: true,
                        maxOwned: freezeItem.maxOwned,
                        sortOrder: freezeItem.sortOrder
                    )
                    _ = await app.commerce.purchase(item: freeFreeze, quantity: 1)
                }
            }
            ProgressLocalStore.markProMonthClaimed(currentMonth)
            claimedMonths.insert(currentMonth)
            app.showToast(app.text("progress.shop.proPerks.success"))
        }
    }
}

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

        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                StickerArtwork(name: item.assetKey, label: item.id, tint: Color("glacierSoft"))
                    .frame(width: 72, height: 72)
                    .frame(maxWidth: .infinity)
                    .frame(height: 96)
                    .background(Palette.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                if onSale {
                    Text(app.text("progress.shop.sale"))
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.surface)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Palette.coral, in: Capsule())
                        .padding(6)
                }
            }

            Text(item.title(language: app.languageCode))
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)

            HStack(spacing: 6) {
                if !item.stackable && owned >= 1 {
                    Text(app.text("shop.owned"))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.sage)
                } else {
                    HStack(spacing: 4) {
                        StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 16, height: 16))
                        Text(quote.unitPrice == 0 ? app.text("shop.free") : "\(quote.unitPrice)")
                            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(onSale ? Palette.coral : Palette.ink)
                        if onSale {
                            Text("\(basePrice)")
                                .font(.system(size: 11, design: .rounded).monospacedDigit())
                                .strikethrough()
                                .foregroundStyle(Palette.inkTertiary)
                        }
                    }
                    Spacer()
                    if item.stackable && owned > 0 {
                        Text(app.format("progress.shop.ownedCount", owned))
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
        }
        .padding(8)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }
}

struct ShopItemDetail: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let item: ShopItem
    @State private var working = false
    @State private var showMembership = false

    var body: some View {
        let _ = app.commerce.snapshot
        let quote = app.commerce.quote(for: item)
        let owned = app.commerce.quantity(of: item.id)
        let basePrice = app.commerce.isPro ? item.proPriceFish : item.regularPriceFish
        let onSale = SalePricing.isSaleActive(
            salePriceFish: item.salePriceFish,
            saleUntil: item.saleUntil,
            regularOrProBase: basePrice
        )

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    StickerArtwork(name: item.assetKey, label: item.id, tint: Color("glacierSoft"))
                        .frame(width: 120, height: 120)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Palette.elevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    if onSale, let until = item.saleUntil, let left = SalePricing.remainingText(until: until) {
                        HStack(spacing: 6) {
                            Text(app.text("progress.shop.sale"))
                                .font(.system(.caption, design: .rounded).weight(.bold))
                                .foregroundStyle(Palette.surface)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Palette.coral, in: Capsule())
                            Text(app.format("progress.shop.saleEnds", left))
                                .font(.system(.caption, design: .rounded).weight(.semibold))
                                .foregroundStyle(Palette.coral)
                        }
                    }

                    Text(item.detail(language: app.languageCode))
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Palette.inkSecondary)

                    if item.stackable && owned > 0 {
                        Text(app.format("progress.shop.ownedCount", owned))
                            .font(.system(.footnote, design: .rounded).weight(.semibold))
                            .foregroundStyle(Palette.sage)
                    }

                    if quote.status == "already_owned" {
                        Text(app.text("shop.owned")).foregroundStyle(Palette.sage)
                    } else if quote.block == .maxOwnedReached {
                        Text(app.text("progress.shop.maxed")).foregroundStyle(Palette.sage)
                    } else if quote.block == .proRequired {
                        Button(app.text("shop.exclusive")) { showMembership = true }
                            .buttonStyle(PaperButtonStyle())
                    } else {
                        Button(quote.totalPrice == 0 ? app.text("shop.free") : app.format("progress.shop.buyCount", quote.totalPrice)) {
                            guard !working else { return }
                            working = true
                            Task {
                                let result = await app.commerce.purchase(item: item, quantity: 1)
                                working = false
                                if result.canPurchase || result.status == "already_owned" {
                                    app.showToast(app.text("shop.success"))
                                    dismiss()
                                } else if result.block == .insufficientFish {
                                    app.showToast(app.text("shop.insufficient"))
                                } else if result.block == .proRequired {
                                    showMembership = true
                                } else {
                                    app.showToast(app.text("shop.offline"))
                                }
                            }
                        }
                        .buttonStyle(PaperButtonStyle())
                        .disabled(working || quote.block == .insufficientFish)
                    }
                }
                .padding(20)
            }
            .navigationTitle(item.title(language: app.languageCode))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(app.text("common.close")) { dismiss() } } }
        }
        .sheet(isPresented: $showMembership) { PaywallView() }
    }
}

struct ShopCard: View {
    @Environment(AppModel.self) private var app
    let pack: StickerPack

    var body: some View {
        let _ = app.commerce.snapshot
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                ForEach(Array(pack.items.prefix(3).enumerated()), id: \.element.id) { index, item in
                    StickerArtwork(name: item.itemKey, label: item.itemKey, tint: Color("glacierSoft"))
                        .frame(width: 64, height: 64)
                        .rotationEffect(.degrees(Double(index * 6 - 6)))
                        .offset(x: CGFloat(index * 14 - 14), y: CGFloat(index % 2 == 0 ? -4 : 6))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 96)
            .padding(8)
            .background(Palette.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(pack.title(language: app.languageCode))
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            priceRow
        }
        .padding(8)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private var priceRow: some View {
        let owned = app.commerce.ownedPackIDs().contains(pack.id)
        return HStack(spacing: 6) {
            if owned {
                Text(app.text("shop.owned"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.sage)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                if !pack.isProExclusive {
                    HStack(spacing: 4) {
                        StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 16, height: 16))
                        Text(pack.regularPriceFish == 0 ? app.text("shop.free") : "\(pack.regularPriceFish)")
                            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(pack.regularPriceFish == 0 ? Palette.sage : Palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                HStack(spacing: 3) {
                    StickerImageView(asset: .badgeProCrown, size: CGSize(width: 14, height: 14))
                    Text(proLabel)
                        .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 28)
                .background(Palette.lavender.opacity(0.25), in: Capsule())
            }
        }
    }

    private var proLabel: String {
        if pack.isProExclusive { return app.text("shop.exclusive") }
        if pack.proPriceFish == 0 { return app.text("shop.proFree") }
        return "\(pack.proPriceFish)"
    }
}

struct PackDetail: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let pack: StickerPack
    var trySticker: ((String) -> Void)? = nil
    @State private var working = false
    @State private var showMembership = false

    var body: some View {
        let _ = app.commerce.snapshot
        let quote = app.commerce.quote(for: pack)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(pack.detail(language: app.languageCode))
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let cover = pack.coverImageURL, !cover.isEmpty {
                        StickerArtwork(name: pack.slug, label: pack.title(language: app.languageCode),
                                       tint: Color("glacierSoft"), source: cover)
                            .frame(height: 124)
                    }
                    HStack(spacing: 12) {
                        if !pack.isProExclusive {
                            Text(app.format("shop.regularAmount", pack.regularPriceFish))
                                .font(.system(.footnote, design: .rounded, weight: .semibold))
                        }
                        Button(app.format("shop.memberAmount", pack.proPriceFish)) {
                            showMembership = true
                        }
                        .disabled(app.commerce.isPro)
                        .frame(minHeight: 44)
                        .font(.system(.footnote, design: .rounded, weight: .semibold))
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 12) {
                        ForEach(pack.items) { item in
                            StickerArtwork(name: item.itemKey, label: item.itemKey, tint: Color("glacierSoft"))
                                .frame(width: 88, height: 88)
                        }
                    }
                    if quote.status == "already_owned" {
                        Text(app.text("shop.owned")).foregroundStyle(Palette.sage)
                    } else if let block = quote.block, block == .proRequired {
                        Button(app.text("shop.exclusive")) { showMembership = true }
                            .buttonStyle(PaperButtonStyle())
                    } else {
                        Button(quote.finalPrice == 0 ? app.text("shop.free") : app.format("shop.buy", quote.finalPrice)) {
                            guard !working else { return }
                            working = true
                            Task {
                                let result = await app.commerce.purchase(pack)
                                working = false
                                if result.canPurchase || result.status == "already_owned" {
                                    app.showToast(app.text("shop.success"))
                                    dismiss()
                                } else if result.block == .insufficientFish {
                                    app.showToast(app.text("shop.insufficient"))
                                } else if result.block == .proRequired {
                                    showMembership = true
                                } else {
                                    app.showToast(app.text("shop.offline"))
                                }
                            }
                        }
                        .buttonStyle(PaperButtonStyle())
                        .disabled(working || quote.block == .insufficientFish)
                    }
                    if let trySticker, let key = pack.items.first?.itemKey {
                        Button(app.text("shop.try")) { trySticker(key) }
                            .buttonStyle(PaperButtonStyle(role: .quiet))
                    }
                }
                .padding(20)
            }
            .navigationTitle(pack.title(language: app.languageCode))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(app.text("common.close")) { dismiss() } } }
        }
        .sheet(isPresented: $showMembership) { PaywallView() }
    }
}
