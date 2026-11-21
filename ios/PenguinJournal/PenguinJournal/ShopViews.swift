import SwiftUI

struct ShopView: View {
    @Environment(AppModel.self) private var app
    var trySticker: ((String) -> Void)? = nil
    @State private var category = "all"
    @State private var selected: StickerPack?
    @State private var selectedStickerKey: String?

    private var packs: [StickerPack] {
        let _ = app.commerce.snapshot
        return app.commerce.catalog.filter { category == "all" || $0.category == category }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(app.text("shop.title"))
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                Spacer()
                if app.commerce.isPro {
                    StickerImageView(asset: .badgeProCrown, size: CGSize(width: 22, height: 22))
                }
                FishChip(amount: app.commerce.balance) { app.showLedger = true }
            }
            .padding(.horizontal, 16)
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
                            Button { selected = pack } label: { ShopCard(pack: pack) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
        .padding(.top, 12)
        .sheet(item: $selected, onDismiss: {
            if let key = selectedStickerKey {
                selectedStickerKey = nil
                trySticker?(key)
            }
        }) { pack in
            PackDetail(pack: pack, trySticker: trySticker == nil ? nil : { key in
                selectedStickerKey = key
                selected = nil
            })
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
