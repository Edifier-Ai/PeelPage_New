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

struct PenguinRoomView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \JournalEntry.entryDateKey, order: .reverse) private var entries: [JournalEntry]
    @State private var showShop = false
    @State private var showDecor = false
    @State private var showWorldMap = false
    @State private var showEvent = false
    @State private var showMailbox = false
    @State private var showFeed = false
    @State private var showWardrobe = false
    @State private var shopStickerKey: String?
    @State private var reacting = false

    private var latestMoodStickerID: String? {
        entries.first(where: { $0.isRecorded })?.moodStickerId
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(app.penguin.displayName)
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 4)
                    FishChip(amount: app.commerce.balance) { app.showLedger = true }
                }

                RoomSceneView(
                    latestMoodStickerID: latestMoodStickerID,
                    reacting: reacting,
                    onPet: petPenguin
                )

                PenguinStatusCard(
                    onOpenFeed: { showFeed = true },
                    onOpenWardrobe: { showWardrobe = true }
                )

                worldActionBar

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
        .sheet(isPresented: $showDecor) {
            RoomDecorSheet()
        }
        .sheet(isPresented: $showWorldMap) {
            WorldMapSheet()
        }
        .sheet(isPresented: $showEvent) {
            SeasonalEventSheet()
        }
        .sheet(isPresented: $showMailbox) {
            MailboxSheet()
        }
        .sheet(isPresented: $showFeed) {
            PenguinFeedSheet()
        }
        .sheet(isPresented: $showWardrobe) {
            PenguinWardrobeSheet()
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

    private var worldActionBar: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            worldActionTile(
                title: app.text("world.cottage.decorate"),
                systemImage: "sofa.fill",
                tint: Color("sageSoft")
            ) { showDecor = true }

            worldActionTile(
                title: app.text("world.cottage.map"),
                systemImage: "map.fill",
                tint: Color("glacierSoft")
            ) { showWorldMap = true }

            worldActionTile(
                title: app.text("world.cottage.event"),
                systemImage: "sparkles",
                tint: Color("lavenderSoft")
            ) { showEvent = true }

            worldActionTile(
                title: app.text("world.cottage.mailbox"),
                systemImage: "envelope.fill",
                tint: Color("butterSoft")
            ) { showMailbox = true }
        }
    }

    private func worldActionTile(
        title: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Text(title)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(tint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.line))
        }
        .buttonStyle(.plain)
    }

    private func petPenguin() {
        _ = app.penguin.pet()
        guard !reacting else { return }
        let anim: Animation? = (reduceMotion || app.penguin.state.quietMode) ? nil : .spring(response: 0.3)
        withAnimation(anim) { reacting = true }
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(anim) { reacting = false }
        }
    }
}
