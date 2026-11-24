import PenguinCore
import SwiftUI

struct PenguinStatusCard: View {
    @Environment(AppModel.self) private var app
    var onOpenFeed: () -> Void
    var onOpenWardrobe: () -> Void

    @State private var showRename = false

    private var progress: PenguinLevelProgress { app.penguin.levelProgress }
    private var hunger: Int { app.penguin.currentHunger }
    private var mood: PenguinMood { app.penguin.currentMood }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(app.penguin.displayName)
                            .font(.system(.title3, design: .rounded, weight: .bold))
                            .foregroundStyle(Palette.ink)
                        Button {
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
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                }
                Spacer()
                Text(app.text(mood.titleKey))
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color("lavenderSoft"), in: Capsule())
                    .foregroundStyle(Palette.ink)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(app.text("penguin.hunger.label"))
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                    Spacer()
                    Text("\(hunger)/100")
                        .font(.system(.caption, design: .rounded).monospacedDigit())
                        .foregroundStyle(Palette.inkSecondary)
                }
                ProgressView(value: Double(hunger), total: 100)
                    .tint(hunger < PenguinCare.hungryThreshold ? Palette.coral : Palette.sage)

                HStack {
                    Text(app.text("penguin.affection.label"))
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                    Spacer()
                    if progress.level >= PenguinLeveling.maxLevel {
                        Text(app.text("penguin.level.max"))
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                    } else {
                        Text("\(progress.currentInLevel)/\(progress.neededForNext) XP")
                            .font(.system(.caption, design: .rounded).monospacedDigit())
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                ProgressView(value: progress.fraction, total: 1.0)
                    .tint(Palette.lavender)
            }

            HStack(spacing: 10) {
                Button(action: onOpenFeed) {
                    Label(app.text("penguin.feed.open"), systemImage: "fork.knife")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle())

                Button(action: onOpenWardrobe) {
                    Label(app.text("penguin.wardrobe"), systemImage: "tshirt")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle(role: .quiet))
            }
        }
        .padding(16)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
        .sheet(isPresented: $showRename) {
            PenguinRenameSheet()
        }
    }
}

struct PenguinRenameSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(app.text("penguin.rename.prompt"))
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(Palette.inkSecondary)
                TextField(app.text("penguin.onboarding.namePlaceholder"), text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .rounded))
                Spacer()
            }
            .padding(20)
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle(app.text("penguin.rename.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(app.text("penguin.rename.save")) {
                        app.penguin.rename(draft)
                        dismiss()
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                draft = app.penguin.displayName
            }
        }
    }
}

struct PenguinFeedSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var activePose: PenguinPose = .idle
    @State private var reactionLine: String?
    @State private var isFeeding = false

    private var foods: [ShopItem] {
        app.commerce.items
            .filter { $0.kind == .food && $0.isAvailable }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    var body: some View {
        let _ = app.commerce.snapshot
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 8) {
                        PenguinAvatar(state: app.penguin.state, pose: activePose, side: 120)
                        if let reactionLine {
                            Text(reactionLine)
                                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color("butterSoft"), in: Capsule())
                        } else {
                            Text(app.format("penguin.hunger.value", app.penguin.currentHunger))
                                .font(.system(.subheadline, design: .rounded))
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .background(Color("glacierSoft"), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    ForEach(foods) { item in
                        foodRow(item)
                    }
                }
                .padding(20)
            }
            .background(Palette.canvas.ignoresSafeArea())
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
                activePose = app.penguin.currentMood.defaultPose
            }
        }
    }

    private func foodRow(_ item: ShopItem) -> some View {
        let owned = app.commerce.quantity(of: item.id)
        let quote = app.commerce.quote(for: item, quantity: 1)
        let canUse = owned > 0 || quote.canPurchase
        let meta = PenguinFoodMetadata.parse(from: item.metadataJSON)

        return HStack(spacing: 12) {
            StickerArtwork(name: item.assetKey, label: item.title(language: app.languageCode), tint: Color("butterSoft"))
                .frame(width: 56, height: 56)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title(language: app.languageCode))
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Palette.ink)
                Text(item.detail(language: app.languageCode))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("+\(meta.hungerGain) \(app.text("penguin.hunger.label")) · +\(meta.affectionGain) XP")
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .foregroundStyle(Palette.sage)
            }

            Spacer(minLength: 8)

            Button {
                guard !isFeeding else { return }
                isFeeding = true
                Task {
                    if let result = await app.penguin.feed(item: item) {
                        activePose = result.pose
                        reactionLine = app.text(result.lineKey)
                        if let level = result.leveledUpTo {
                            app.showToast(app.format("penguin.levelUp", level))
                        }
                    } else if quote.block == .insufficientFish {
                        app.showToast(app.text("penguin.feed.needFish"))
                    }
                    isFeeding = false
                }
            } label: {
                if owned > 0 {
                    Text(app.format("penguin.feed.useOwned", owned))
                } else {
                    Text("\(quote.totalPrice) 🐟")
                }
            }
            .buttonStyle(PaperButtonStyle())
            .disabled(!canUse || isFeeding)
        }
        .padding(12)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }
}

struct PenguinWardrobeSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var selectedSlot: PenguinOutfitSlot = .head
    @State private var isBuying = false

    private var slotItems: [ShopItem] {
        app.commerce.items
            .filter { item in
                item.kind == .outfit &&
                item.isAvailable &&
                PenguinOutfitMetadata.parse(from: item.metadataJSON)?.slot == selectedSlot
            }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    var body: some View {
        let _ = app.commerce.snapshot
        NavigationStack {
            VStack(spacing: 16) {
                PenguinAvatar(state: app.penguin.state, pose: .happy, side: 140)
                    .padding(.top, 8)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(PenguinOutfitSlot.allCases, id: \.self) { slot in
                            Button {
                                selectedSlot = slot
                            } label: {
                                Text(app.text("penguin.slot." + slot.rawValue))
                                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .background(selectedSlot == slot ? Color("lavenderSoft") : Palette.surface, in: Capsule())
                                    .overlay(Capsule().strokeBorder(selectedSlot == slot ? Palette.lavender : Palette.line, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }

                ScrollView {
                    VStack(spacing: 10) {
                        if app.penguin.state.outfit[selectedSlot.rawValue] != nil {
                            Button {
                                app.penguin.equip(slot: selectedSlot, itemID: nil)
                            } label: {
                                Label(app.text("penguin.wardrobe.unequip"), systemImage: "xmark.circle")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(PaperButtonStyle(role: .quiet))
                        }

                        ForEach(slotItems) { item in
                            outfitRow(item)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle(app.text("penguin.wardrobe"))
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
            StickerArtwork(name: item.assetKey, label: item.title(language: app.languageCode), tint: Color("lavenderSoft"))
                .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title(language: app.languageCode))
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Palette.ink)
                Text(item.detail(language: app.languageCode))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Palette.inkSecondary)
            }

            Spacer(minLength: 8)

            if equipped {
                Text(app.text("penguin.equipped"))
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(Palette.sage)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
            } else if owned {
                Button(app.text("penguin.equip")) {
                    app.penguin.equip(slot: selectedSlot, itemID: item.id)
                }
                .buttonStyle(PaperButtonStyle())
            } else {
                Button("\(quote.totalPrice) 🐟") {
                    guard !isBuying else { return }
                    isBuying = true
                    Task {
                        let result = await app.commerce.purchase(item: item, quantity: 1)
                        if result.canPurchase {
                            app.penguin.equip(slot: selectedSlot, itemID: item.id)
                        } else if result.block == .proRequired {
                            app.showPaywall = true
                        } else if result.block == .insufficientFish {
                            app.showToast(app.text("penguin.feed.needFish"))
                        }
                        isBuying = false
                    }
                }
                .buttonStyle(PaperButtonStyle())
                .disabled(!quote.canPurchase || isBuying)
            }
        }
        .padding(12)
        .background(equipped ? Color("sageSoft") : Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(equipped ? Palette.sage : Palette.line, lineWidth: 1))
    }
}

struct PenguinReturnLetterSheet: View {
    @Environment(AppModel.self) private var app
    let daysAway: Int
    var onDismiss: () -> Void
    @State private var claiming = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                PenguinAvatar(state: app.penguin.state, pose: .waving, side: 132)
                Text(app.format("penguin.return.title", app.penguin.displayName))
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                Text(app.format("penguin.return.body", daysAway))
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
                Button {
                    guard !claiming else { return }
                    claiming = true
                    Task {
                        let grant = await app.penguin.claimReturnGift()
                        if let grant {
                            app.showToast(app.format("penguin.return.claimed", grant.delta))
                        }
                        claiming = false
                        onDismiss()
                    }
                } label: {
                    Label(app.text("penguin.return.claim"), systemImage: "gift")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle())
                .disabled(claiming)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.canvas.ignoresSafeArea())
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
