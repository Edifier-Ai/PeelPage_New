import PenguinCore
import SwiftData
import SwiftUI

enum ProgressLocalStore {
    private static func questClaimKey(day: String) -> String {
        "peel.progress.quests.claimed.\(day)"
    }

    static func claimedQuests(day: String) -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: questClaimKey(day: day)) ?? [])
    }

    static func markQuestClaimed(_ questID: String, day: String) {
        var set = claimedQuests(day: day)
        set.insert(questID)
        UserDefaults.standard.set(Array(set), forKey: questClaimKey(day: day))
    }

    private static let achievementClaimKey = "peel.progress.achievements.claimed"

    static func claimedAchievements() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: achievementClaimKey) ?? [])
    }

    static func markAchievementClaimed(_ id: String) {
        var set = claimedAchievements()
        set.insert(id)
        UserDefaults.standard.set(Array(set), forKey: achievementClaimKey)
    }

    private static let proMonthlyClaimKey = "peel.progress.pro.monthlyClaims"

    static func claimedProMonths() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: proMonthlyClaimKey) ?? [])
    }

    static func markProMonthClaimed(_ monthKey: String) {
        var set = claimedProMonths()
        set.insert(monthKey)
        UserDefaults.standard.set(Array(set), forKey: proMonthlyClaimKey)
    }

    @MainActor
    static func grantLocalFallback(
        commerce: CommerceService,
        amount: Int,
        reason: String,
        idempotencyKey: String,
        refID: String
    ) {
        guard amount > 0 else { return }
        let existing = (try? commerce.context.fetch(FetchDescriptor<FishLedgerRecord>(predicate: #Predicate {
            $0.idempotencyKey == idempotencyKey
        }))) ?? []
        guard existing.isEmpty else { return }
        let nextBalance = max(0, commerce.profile.fishBalance + amount)
        commerce.profile.fishBalance = nextBalance
        let grant = FishGrant(
            delta: amount,
            reasonType: reason,
            idempotencyKey: idempotencyKey,
            refID: refID
        )
        let row = FishLedgerRecord(
            grant: grant,
            balanceAfter: nextBalance,
            remoteSynced: commerce.remote == nil
        )
        commerce.context.insert(row)
        try? commerce.context.save()
        commerce.snapshot += 1
    }
}

struct QuestSheetView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \JournalEntry.entryDateKey, order: .reverse) private var entries: [JournalEntry]

    @State private var claimedQuests: Set<String> = []
    @State private var claimedAchievements: Set<String> = []
    @State private var busyID: String?

    private var today: String {
        DateKeys.day(Date(), timeZone: .current)
    }

    private var recordedEntries: [JournalEntry] {
        entries.filter(\.isRecorded)
    }

    private var dailyQuests: [DailyQuestDefinition] {
        QuestCatalog.dailyQuests(for: today)
    }

    private var achievementInput: AchievementProgressInput {
        let recorded = recordedEntries
        let moods = Set(recorded.map(\.moodStickerId))
        let hasMidnight = recorded.contains { entry in
            let hour = Calendar.current.component(.hour, from: entry.createdAt)
            return (0...4).contains(hour)
        }
        let ownedCount = app.commerce.ownedPackIDs().count
            + app.commerce.ownedItemQuantities().values.filter { $0 > 0 }.count
        return AchievementProgressInput(
            totalEntries: recorded.count,
            uniqueMoodCount: moods.count,
            currentStreak: JournalStore.streak(entries: recorded),
            hasMidnightEntry: hasMidnight,
            ownedCollectionCount: ownedCount
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    sectionHeader(app.text("progress.quests.dailyHeader"))
                    VStack(spacing: 10) {
                        ForEach(dailyQuests) { quest in
                            questRow(quest)
                        }
                    }

                    sectionHeader(app.text("progress.quests.achievementsHeader"))
                    VStack(spacing: 10) {
                        ForEach(QuestCatalog.achievements) { ach in
                            achievementRow(ach)
                        }
                    }
                }
                .padding(16)
            }
            .background(Palette.canvas)
            .navigationTitle(app.text("progress.quests.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    FishChip(amount: app.commerce.balance) { app.showLedger = true }
                }
            }
            .onAppear {
                claimedQuests = ProgressLocalStore.claimedQuests(day: today)
                claimedAchievements = ProgressLocalStore.claimedAchievements()
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(.headline, design: .rounded))
            .foregroundStyle(Palette.ink)
    }

    private func isQuestCompleted(_ quest: DailyQuestDefinition) -> Bool {
        let todayEntries = recordedEntries.filter { $0.entryDateKey == today }
        switch quest.kind {
        case .writeJournal:
            return !todayEntries.isEmpty
        case .placeSticker:
            return todayEntries.contains { !CanvasItem.decodeJSON($0.canvasLayoutJSON).items.isEmpty }
        case .carePenguin:
            return app.penguin.state.fedLog.contains(today) || app.penguin.state.lastPetDay == today
        case .moodCheckIn:
            return !todayEntries.isEmpty
        case .extraJournal:
            return todayEntries.count >= 2
        }
    }

    private func questRow(_ quest: DailyQuestDefinition) -> some View {
        let completed = isQuestCompleted(quest)
        let claimed = claimedQuests.contains(quest.id)
        return HStack(spacing: 12) {
            StickerArtwork(name: "stk_badge_streak", label: quest.id, tint: Color("butterSoft"))
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(app.text(quest.titleKey))
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                HStack(spacing: 4) {
                    StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 14, height: 14))
                    Text("+\(quest.rewardFish)")
                        .font(.system(.caption, design: .rounded).weight(.semibold).monospacedDigit())
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
            Spacer()
            if claimed {
                Text(app.text("progress.quests.claimed"))
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(Palette.sage)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
            } else if completed {
                Button(app.format("progress.quests.claim", quest.rewardFish)) {
                    claimQuest(quest)
                }
                .buttonStyle(PaperButtonStyle())
                .disabled(busyID == quest.id)
            } else {
                Text(app.text("progress.quests.locked"))
                    .font(.system(.caption, design: .rounded).weight(.medium))
                    .foregroundStyle(Palette.inkTertiary)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
            }
        }
        .padding(12)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private func achievementRow(_ ach: AchievementDefinition) -> some View {
        let current = QuestCatalog.progressValue(for: ach, input: achievementInput)
        let unlocked = current >= ach.targetCount
        let claimed = claimedAchievements.contains(ach.id)
        return HStack(spacing: 12) {
            StickerArtwork(name: ach.assetKey, label: ach.id, tint: Color("lavenderSoft"))
                .frame(width: 52, height: 52)
                .opacity(unlocked ? 1 : 0.55)
            VStack(alignment: .leading, spacing: 4) {
                Text(app.text(ach.titleKey))
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Text(app.text(ach.detailKey))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(min(current, ach.targetCount))/\(ach.targetCount)")
                    .font(.system(.caption2, design: .rounded).monospacedDigit())
                    .foregroundStyle(Palette.inkTertiary)
            }
            Spacer()
            if claimed {
                Text(app.text("progress.quests.claimed"))
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(Palette.sage)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
            } else if unlocked {
                Button(app.format("progress.quests.claim", ach.rewardFish)) {
                    claimAchievement(ach)
                }
                .buttonStyle(PaperButtonStyle())
                .disabled(busyID == ach.id)
            } else {
                HStack(spacing: 3) {
                    StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 14, height: 14))
                    Text("\(ach.rewardFish)")
                        .font(.system(.caption, design: .rounded).weight(.semibold).monospacedDigit())
                        .foregroundStyle(Palette.inkTertiary)
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
            }
        }
        .padding(12)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private func claimQuest(_ quest: DailyQuestDefinition) {
        guard busyID == nil else { return }
        busyID = quest.id
        Task {
            let ref = "\(today):\(quest.id)"
            let granted = await app.commerce.claimReward(reason: "quest", ref: ref)
            if granted == nil {
                ProgressLocalStore.grantLocalFallback(
                    commerce: app.commerce,
                    amount: quest.rewardFish,
                    reason: "quest",
                    idempotencyKey: "reward:quest:\(today):\(quest.id)",
                    refID: ref
                )
            }
            ProgressLocalStore.markQuestClaimed(quest.id, day: today)
            claimedQuests.insert(quest.id)
            busyID = nil
            app.showToast("+\(granted?.delta ?? quest.rewardFish)")
        }
    }

    private func claimAchievement(_ ach: AchievementDefinition) {
        guard busyID == nil else { return }
        busyID = ach.id
        Task {
            let granted = await app.commerce.claimReward(reason: "achievement", ref: ach.id)
            if granted == nil {
                ProgressLocalStore.grantLocalFallback(
                    commerce: app.commerce,
                    amount: ach.rewardFish,
                    reason: "achievement",
                    idempotencyKey: "reward:achievement:\(ach.id)",
                    refID: ach.id
                )
            }
            ProgressLocalStore.markAchievementClaimed(ach.id)
            claimedAchievements.insert(ach.id)
            busyID = nil
            app.showToast("+\(granted?.delta ?? ach.rewardFish)")
        }
    }
}
