import PenguinCore
import SwiftData
import SwiftUI

struct SeasonalEventSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \JournalEntry.entryDateKey, order: .reverse) private var entries: [JournalEntry]
    @State private var claimedFree: Set<Int> = []
    @State private var claimedPro: Set<Int> = []
    @State private var busyKey: String?

    private var event: SeasonalEvent {
        SeasonalEventEngine.defaultActiveEvent()
    }

    private var earnedPoints: Int {
        let count = entries.filter { entry in
            entry.isRecorded && entry.updatedAt >= event.availableFrom && entry.updatedAt <= event.availableUntil
        }.count
        return count * SeasonalEventEngine.pointsPerJournalEntry
    }

    private var progress: SeasonalEventProgress {
        SeasonalEventProgress(
            eventID: event.id,
            points: earnedPoints,
            claimedFreeTiers: Array(claimedFree),
            claimedProTiers: Array(claimedPro)
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    eventHeader
                    ForEach(event.tiers) { tier in
                        tierRow(tier)
                    }
                }
                .padding(20)
            }
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle(app.text("world.event.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
            }
            .onAppear(perform: loadClaimed)
        }
    }

    private var eventHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                StickerArtwork(
                    name: event.badgeAssetKey,
                    label: event.title(language: app.languageCode),
                    tint: Color("lavenderSoft")
                )
                .frame(width: 56, height: 56)

                VStack(alignment: .leading, spacing: 4) {
                    Text(event.title(language: app.languageCode))
                        .font(.system(.title3, design: .rounded, weight: .bold))
                    HStack(spacing: 8) {
                        Text(app.format("world.event.daysLeft", event.daysRemaining()))
                        Text("·")
                        Text(app.format("world.event.points", earnedPoints))
                            .foregroundStyle(Palette.lavender)
                    }
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                }
                Spacer()
            }
            Text(event.detail(language: app.languageCode))
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Palette.inkSecondary)
            Text(app.text("world.event.hint"))
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(Palette.inkTertiary)
        }
        .padding(16)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.line))
    }

    private func tierRow(_ tier: SeasonalEventTier) -> some View {
        let unlocked = earnedPoints >= tier.pointsRequired
        let freeClaimed = claimedFree.contains(tier.tier)
        let proClaimed = claimedPro.contains(tier.tier)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tier \(tier.tier)")
                    .font(.system(.headline, design: .rounded))
                Spacer()
                Text(app.format("world.event.points", tier.pointsRequired))
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(unlocked ? Palette.sage : Palette.inkTertiary)
            }

            HStack(spacing: 10) {
                trackCard(
                    title: app.text("world.event.freeTrack"),
                    fish: tier.freeRewardFish,
                    itemID: tier.freeRewardItemID,
                    claimed: freeClaimed,
                    canClaim: SeasonalEventEngine.canClaimFree(tier: tier, progress: progress),
                    lockedByPro: false
                ) {
                    claim(tier: tier, isProTrack: false)
                }

                trackCard(
                    title: app.text("world.event.proTrack"),
                    fish: tier.proRewardFish,
                    itemID: tier.proRewardItemID,
                    claimed: proClaimed,
                    canClaim: SeasonalEventEngine.canClaimPro(tier: tier, progress: progress, isPro: app.commerce.isPro),
                    lockedByPro: !app.commerce.isPro
                ) {
                    if app.commerce.isPro {
                        claim(tier: tier, isProTrack: true)
                    } else {
                        app.showPaywall = true
                    }
                }
            }
        }
        .padding(14)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.line))
    }

    private func trackCard(
        title: String,
        fish: Int,
        itemID: String?,
        claimed: Bool,
        canClaim: Bool,
        lockedByPro: Bool,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(.caption2, design: .rounded, weight: .bold))
                .foregroundStyle(Palette.inkSecondary)
            if fish > 0 {
                Text("+\(fish) Fish")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
            }
            if let itemID,
               let item = app.commerce.items.first(where: { $0.id == itemID }) {
                Text(item.title(language: app.languageCode))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 2)
            Button(claimed ? app.text("world.event.claimed") : (lockedByPro ? "Pro" : app.text("world.event.claim"))) {
                action()
            }
            .buttonStyle(PaperButtonStyle(role: claimed ? .quiet : .primary))
            .disabled(claimed || (!canClaim && !lockedByPro))
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .background(claimed ? Color("sageSoft") : Palette.canvas, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line))
    }

    private func claim(tier: SeasonalEventTier, isProTrack: Bool) {
        let track = isProTrack ? "pro" : "free"
        let key = "\(event.id):\(track):\(tier.tier)"
        guard busyKey == nil else { return }
        busyKey = key

        Task {
            _ = await app.commerce.claimReward(reason: "seasonal_event", ref: key)
            if isProTrack {
                claimedPro.insert(tier.tier)
            } else {
                claimedFree.insert(tier.tier)
            }
            saveClaimed()
            busyKey = nil
        }
    }

    private var freeDefaultsKey: String { "peel.world.event.free.\(event.id)" }
    private var proDefaultsKey: String { "peel.world.event.pro.\(event.id)" }

    private func loadClaimed() {
        let free = UserDefaults.standard.array(forKey: freeDefaultsKey) as? [Int] ?? []
        let pro = UserDefaults.standard.array(forKey: proDefaultsKey) as? [Int] ?? []
        claimedFree = Set(free)
        claimedPro = Set(pro)
    }

    private func saveClaimed() {
        UserDefaults.standard.set(Array(claimedFree), forKey: freeDefaultsKey)
        UserDefaults.standard.set(Array(claimedPro), forKey: proDefaultsKey)
    }
}
