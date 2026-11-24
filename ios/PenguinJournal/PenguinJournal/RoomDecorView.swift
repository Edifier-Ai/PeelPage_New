import PenguinCore
import SwiftUI

struct RoomDecorSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var selectedSlot: RoomSlot = .wallpaper
    @State private var busyID: String?

    private var bundles: [ShopItem] {
        app.commerce.items.filter { $0.kind == .bundle && $0.isAvailable }
    }

    private var decorItems: [ShopItem] {
        app.commerce.items.filter {
            $0.kind == .decor && $0.isAvailable && RoomLayoutHelper.slot(for: $0) == selectedSlot
        }
    }

    private var slotSegmentItems: [WashiSegmentItem<RoomSlot>] {
        RoomSlot.allCases.map { slot in
            WashiSegmentItem(value: slot, title: app.text("world.decor.slot." + slot.rawValue))
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if !bundles.isEmpty {
                        setsSection
                    }
                    itemsSection
                }
                .padding(20)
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
                ToolbarItem(placement: .topBarTrailing) {
                    FishChip(amount: app.commerce.balance) { app.showLedger = true }
                }
            }
        }
    }

    private var setsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(app.text("world.decor.sets"))
                .font(PeelTypography.sectionTitle)
                .foregroundStyle(Palette.ink)
            ForEach(bundles) { bundle in
                let owned = app.commerce.quantity(of: bundle.id) > 0
                let quote = app.commerce.quote(for: bundle)
                HStack(spacing: 12) {
                    StickerArtwork(
                        name: bundle.assetKey,
                        label: bundle.title(language: app.languageCode),
                        tint: Palette.lavenderSoft
                    )
                    .frame(width: 56, height: 56)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(bundle.title(language: app.languageCode))
                            .font(PeelTypography.cardTitle)
                            .foregroundStyle(Palette.ink)
                        Text(bundle.detail(language: app.languageCode))
                            .font(PeelTypography.caption)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    if owned {
                        StitchedPillButton(app.text("world.decor.applySet"), role: .sage, compact: true) {
                            applyBundle(bundle)
                        }
                    } else {
                        StitchedPillButton(role: .primary, compact: true) {
                            buyBundle(bundle)
                        } label: {
                            HStack(spacing: 4) {
                                StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 15, height: 15))
                                Text("\(quote.unitPrice)")
                                    .font(PeelTypography.fishDigits(size: 13.5, weight: .bold))
                            }
                        }
                        .disabled(!quote.canPurchase || busyID == bundle.id)
                    }
                }
                .padding(14)
                .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1)
                )
                .shadow(color: Palette.shadow.opacity(0.08), radius: 5, y: 2)
            }
        }
    }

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
                    quietMode: app.penguin.state.quietMode
                )
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 12)], spacing: 12) {
                ForEach(decorItems) { item in
                    decorCard(item)
                }
            }
        }
    }

    private func decorCard(_ item: ShopItem) -> some View {
        let owned = app.commerce.quantity(of: item.id) > 0
        let equipped = RoomLayoutHelper.equippedItemID(for: selectedSlot, in: app.penguin.state.room) == item.id
        let quote = app.commerce.quote(for: item)

        return VStack(spacing: 10) {
            StickerArtwork(
                name: item.assetKey,
                label: item.title(language: app.languageCode),
                tint: Palette.glacierSoft
            )
            .frame(width: 66, height: 66)

            Text(item.title(language: app.languageCode))
                .font(PeelTypography.cardTitle)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)

            if owned {
                StitchedPillButton(
                    app.text(equipped ? "world.decor.remove" : "world.decor.equip"),
                    role: equipped ? .cream : .sage,
                    fullWidth: true,
                    compact: true
                ) {
                    RoomLayoutHelper.equip(
                        itemID: equipped ? nil : item.id,
                        slot: selectedSlot,
                        into: &app.penguin.state.room
                    )
                    app.penguin.save()
                    PeelHaptics.soft(quietMode: app.penguin.state.quietMode)
                }
            } else {
                StitchedPillButton(role: .primary, fullWidth: true, compact: true) {
                    buyDecor(item)
                } label: {
                    HStack(spacing: 4) {
                        StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 15, height: 15))
                        Text("\(quote.unitPrice)")
                            .font(PeelTypography.fishDigits(size: 13.5, weight: .bold))
                    }
                }
                .disabled(!quote.canPurchase || busyID == item.id)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(
            equipped ? Palette.sageSoft.opacity(0.65) : Palette.paperCream,
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(equipped ? Palette.waxSage : Palette.stitchLine.opacity(0.6), lineWidth: 1)
        )
        .shadow(color: Palette.shadow.opacity(0.08), radius: 5, y: 2)
    }

    private func buyDecor(_ item: ShopItem) {
        busyID = item.id
        Task {
            let result = await app.commerce.purchase(item: item)
            busyID = nil
            if result.status == "purchased" || result.status == "already_owned" {
                RoomLayoutHelper.equip(itemID: item.id, slot: selectedSlot, into: &app.penguin.state.room)
                app.penguin.save()
                PeelHaptics.celebrate(quietMode: app.penguin.state.quietMode)
            } else if let error = app.commerce.shopError {
                app.showToast(error)
            }
        }
    }

    private func buyBundle(_ bundle: ShopItem) {
        busyID = bundle.id
        Task {
            let result = await app.commerce.purchase(item: bundle)
            busyID = nil
            if result.status == "purchased" || result.status == "already_owned" {
                applyBundle(bundle)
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
            app.penguin.save()
            PeelHaptics.celebrate(quietMode: app.penguin.state.quietMode)
            app.showToast(bundle.title(language: app.languageCode))
        }
    }
}
