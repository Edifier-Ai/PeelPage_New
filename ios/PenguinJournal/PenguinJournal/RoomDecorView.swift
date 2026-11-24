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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !bundles.isEmpty {
                        setsSection
                    }
                    itemsSection
                }
                .padding(20)
            }
            .background(Palette.canvas.ignoresSafeArea())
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
        VStack(alignment: .leading, spacing: 10) {
            Text(app.text("world.decor.sets"))
                .font(.system(.title3, design: .rounded, weight: .bold))
            ForEach(bundles) { bundle in
                let owned = app.commerce.quantity(of: bundle.id) > 0
                let quote = app.commerce.quote(for: bundle)
                HStack(spacing: 12) {
                    StickerArtwork(
                        name: bundle.assetKey,
                        label: bundle.title(language: app.languageCode),
                        tint: Color("lavenderSoft")
                    )
                    .frame(width: 56, height: 56)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(bundle.title(language: app.languageCode))
                            .font(.system(.headline, design: .rounded))
                        Text(bundle.detail(language: app.languageCode))
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    if owned {
                        Button(app.text("world.decor.applySet")) {
                            applyBundle(bundle)
                        }
                        .buttonStyle(PaperButtonStyle())
                    } else {
                        Button(app.format("world.decor.buy", quote.unitPrice)) {
                            buyBundle(bundle)
                        }
                        .buttonStyle(PaperButtonStyle())
                        .disabled(!quote.canPurchase || busyID == bundle.id)
                    }
                }
                .padding(14)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.line))
            }
        }
    }

    private var itemsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(app.text("world.decor.items"))
                .font(.system(.title3, design: .rounded, weight: .bold))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RoomSlot.allCases) { slot in
                        Button {
                            selectedSlot = slot
                        } label: {
                            Text(app.text("world.decor.slot." + slot.rawValue))
                                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                .padding(.horizontal, 14)
                                .frame(minHeight: 38)
                                .background(selectedSlot == slot ? Color("sageSoft") : Palette.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(selectedSlot == slot ? Palette.sage : Palette.line))
                        }
                        .buttonStyle(.plain)
                    }
                }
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

        return VStack(spacing: 8) {
            StickerArtwork(
                name: item.assetKey,
                label: item.title(language: app.languageCode),
                tint: Color("glacierSoft")
            )
            .frame(width: 64, height: 64)

            Text(item.title(language: app.languageCode))
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2)

            if owned {
                Button(app.text(equipped ? "world.decor.remove" : "world.decor.equip")) {
                    RoomLayoutHelper.equip(
                        itemID: equipped ? nil : item.id,
                        slot: selectedSlot,
                        into: &app.penguin.state.room
                    )
                    app.penguin.save()
                }
                .buttonStyle(PaperButtonStyle(role: equipped ? .quiet : .primary))
            } else {
                Button(app.format("world.decor.buy", quote.unitPrice)) {
                    buyDecor(item)
                }
                .buttonStyle(PaperButtonStyle())
                .disabled(!quote.canPurchase || busyID == item.id)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(equipped ? Color("sageSoft") : Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(equipped ? Palette.sage : Palette.line)
        )
    }

    private func buyDecor(_ item: ShopItem) {
        busyID = item.id
        Task {
            let result = await app.commerce.purchase(item: item)
            busyID = nil
            if result.status == "purchased" || result.status == "already_owned" {
                RoomLayoutHelper.equip(itemID: item.id, slot: selectedSlot, into: &app.penguin.state.room)
                app.penguin.save()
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
            app.showToast(bundle.title(language: app.languageCode))
        }
    }
}
