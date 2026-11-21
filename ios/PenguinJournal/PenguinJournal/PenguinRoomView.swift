import PenguinCore
import SwiftData
import SwiftUI

enum PenguinOutfit: String, CaseIterable, Identifiable {
    case classic, scarf, bow, star

    var id: Self { self }
    var titleKey: String { "outfit." + rawValue }

    var requiredMeals: Int {
        switch self {
        case .classic: 0
        case .scarf: 1
        case .bow: 3
        case .star: 7
        }
    }
}

struct PenguinAvatar: View {
    let outfit: PenguinOutfit
    let side: CGFloat

    var body: some View {
        ZStack {
            StickerImageView(asset: .penguinIdle, size: CGSize(width: side, height: side))
            switch outfit {
            case .classic:
                EmptyView()
            case .scarf:
                ZStack(alignment: .trailing) {
                    RoundedRectangle(cornerRadius: side * 0.024)
                        .frame(width: side * 0.09, height: side * 0.17)
                        .rotationEffect(.degrees(-13))
                        .offset(x: -side * 0.035, y: side * 0.05)
                    Capsule().frame(width: side * 0.43, height: side * 0.073)
                }
                .foregroundStyle(Palette.coral)
                .shadow(color: Palette.shadow.opacity(0.25), radius: 1, y: 1)
                .offset(y: -side * 0.06)
            case .bow:
                Image(systemName: "bow.fill")
                    .font(.system(size: side * 0.25, weight: .semibold))
                    .foregroundStyle(Palette.lavender)
                    .rotationEffect(.degrees(18))
                    .offset(x: side * 0.20, y: -side * 0.29)
            case .star:
                Image(systemName: "star.fill")
                    .font(.system(size: side * 0.23, weight: .semibold))
                    .foregroundStyle(Palette.fish)
                    .rotationEffect(.degrees(-15))
                    .offset(x: -side * 0.18, y: -side * 0.27)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

struct PenguinRoomView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \JournalEntry.entryDateKey, order: .reverse) private var entries: [JournalEntry]
    @State private var showShop = false
    @State private var shopStickerKey: String?
    @State private var reacting = false

    private var today: String { DateKeys.day(Date(), timeZone: .current) }
    private var recordedToday: Bool { entries.contains { $0.entryDateKey == today && $0.isRecorded } }
    private var fedToday: Bool { app.penguinFedDays.contains(today) }
    private var meals: Int { app.penguinFedDays.count }
    private var nextOutfit: PenguinOutfit? { PenguinOutfit.allCases.first { $0.requiredMeals > meals } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(app.text("penguin.title"))
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 4)
                    FishChip(amount: app.commerce.balance) { app.showLedger = true }
                }
                habitat
                wardrobe
                Button { showShop = true } label: {
                    Label(app.text("shop.title"), systemImage: "bag")
                }
                .buttonStyle(PaperButtonStyle(role: .quiet))
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .sheet(isPresented: $showShop, onDismiss: {
            if let key = shopStickerKey {
                shopStickerKey = nil
                app.shopStickerRequest = key
            }
        }) {
            NavigationStack {
                ShopView(trySticker: { key in
                    shopStickerKey = key
                    showShop = false
                })
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(app.text("common.close")) { showShop = false }
                    }
                }
            }
        }
    }

    private var habitat: some View {
        VStack(spacing: 12) {
            ZStack {
                Capsule()
                    .fill(Color("sageSoft"))
                    .frame(width: 156, height: 24)
                    .offset(y: 72)
                Button(action: react) {
                    PenguinAvatar(outfit: app.penguinOutfit, side: 164)
                        .rotationEffect(.degrees(reacting ? -8 : 0))
                        .scaleEffect(reacting ? 1.07 : 1)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.text("penguin.pet"))
                if reacting {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(Palette.coral)
                        .offset(x: 83, y: -51)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)

            Text(app.format("penguin.meals", meals))
                .font(.system(.headline, design: .rounded).monospacedDigit())
            Text(app.text(fedToday ? "penguin.fed" : recordedToday ? "penguin.feedReady" : "penguin.feedLocked"))
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(app.text(fedToday ? "penguin.fedButton" : "penguin.feed")) {
                if app.feedPenguin(on: today) {
                    react()
                    if let unlocked = PenguinOutfit.allCases.first(where: { $0.requiredMeals == meals }) {
                        app.showToast(app.text(unlocked.titleKey) + " · " + app.text("penguin.unlocked"))
                    }
                }
            }
            .buttonStyle(PaperButtonStyle())
            .disabled(fedToday || !recordedToday)
        }
        .padding(16)
        .background(Color("glacierSoft"), in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Palette.line))
    }

    private var wardrobe: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(app.text("penguin.wardrobe"))
                .font(.system(.title2, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            if let nextOutfit {
                Text(app.format("penguin.next", nextOutfit.requiredMeals - meals))
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(Palette.inkSecondary)
                ProgressView(value: Double(meals), total: Double(nextOutfit.requiredMeals))
                    .accessibilityLabel(app.text("penguin.wardrobe"))
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 10)], spacing: 10) {
                ForEach(PenguinOutfit.allCases) { outfit in outfitCard(outfit) }
            }
        }
    }

    private func outfitCard(_ outfit: PenguinOutfit) -> some View {
        let unlocked = meals >= outfit.requiredMeals
        let equipped = outfit == app.penguinOutfit
        return Button { app.equipPenguin(outfit) } label: {
            VStack(spacing: 3) {
                PenguinAvatar(outfit: outfit, side: 63)
                Text(app.text(outfit.titleKey))
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                Text(equipped ? app.text("penguin.equipped") : unlocked ? app.text("penguin.equip")
                     : app.format("penguin.unlockMeals", outfit.requiredMeals))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Palette.inkSecondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 110)
            .padding(6)
            .background(equipped ? Color("sageSoft") : Palette.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(equipped ? Palette.sage : Palette.line))
        }
        .buttonStyle(.plain)
        .disabled(!unlocked)
        .accessibilityAddTraits(equipped ? .isSelected : [])
    }

    private func react() {
        guard !reacting else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.3)) { reacting = true }
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(reduceMotion ? nil : .spring(response: 0.3)) { reacting = false }
        }
    }
}
