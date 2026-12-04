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

private enum QuestSheetTab: Hashable {
    case daily
    case achievements
}

struct QuestSheetView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \JournalEntry.entryDateKey, order: .reverse) private var entries: [JournalEntry]

    @State private var tab: QuestSheetTab = .daily
    @State private var claimedQuests: Set<String> = []
    @State private var claimedAchievements: Set<String> = []
    @State private var busyID: String?
    @State private var showLedger = false

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private var today: String {
        DateKeys.day(Date(), timeZone: .current)
    }

    private var recordedEntries: [JournalEntry] {
        entries.filter(\.isRecorded)
    }

    private var dailyQuests: [DailyQuestDefinition] {
        QuestCatalog.dailyQuests(for: today)
    }

    private var segmentItems: [WashiSegmentItem<QuestSheetTab>] {
        [
            WashiSegmentItem(value: .daily, title: app.text("progress.quests.dailyHeader"), tapeStyle: .butter),
            WashiSegmentItem(value: .achievements, title: app.text("progress.quests.achievementsHeader"), tapeStyle: .lavender)
        ]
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
        let _ = app.commerce.snapshot
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    questHeaderCard

                    WashiSegmentBar(
                        selection: $tab,
                        items: segmentItems,
                        style: .washiTape,
                        quietMode: quietMode
                    )

                    if tab == .daily {
                        VStack(spacing: 14) {
                            ForEach(Array(dailyQuests.enumerated()), id: \.element.id) { idx, quest in
                                questRow(quest, index: idx)
                            }
                        }
                        .padding(.top, 4)
                    } else {
                        VStack(spacing: 14) {
                            ForEach(Array(QuestCatalog.achievements.enumerated()), id: \.element.id) { idx, ach in
                                achievementRow(ach, index: idx)
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(20)
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055, seed: 0x5155_5354))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("quest.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) {
                        PeelHaptics.soft(intensity: 0.5, quietMode: quietMode)
                        dismiss()
                    }
                    .font(PeelTypography.body(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                }
            }
            .sheet(isPresented: $showLedger) {
                FishLedgerView()
            }
            .onAppear {
                claimedQuests = ProgressLocalStore.claimedQuests(day: today)
                claimedAchievements = ProgressLocalStore.claimedAchievements()
            }
        }
    }

    private var questHeaderCard: some View {
        let completedTodayCount = dailyQuests.filter { isQuestCompleted($0) || claimedQuests.contains($0.id) }.count

        return DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16),
            seed: 7
        ) {
            HStack(spacing: 12) {
                StickerImageView(asset: .badgeStreak, size: CGSize(width: 34, height: 34))

                VStack(alignment: .leading, spacing: 2) {
                    Text(app.text("progress.quests.dailyHeader"))
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)
                    Text(String(
                        format: app.text("questv2.summaryDone"),
                        locale: Locale(identifier: app.languageCode),
                        completedTodayCount,
                        dailyQuests.count
                    ))
                    .font(PeelTypography.caption)
                    .foregroundStyle(Palette.inkSecondary)
                }

                Spacer(minLength: 6)

                FishChip(amount: app.commerce.balance) {
                    showLedger = true
                }
                .fixedSize()
            }
        }
    }

    private func isQuestCompleted(_ quest: DailyQuestDefinition) -> Bool {
        let todayEntries = recordedEntries.filter { $0.entryDateKey == today }
        switch quest.kind {
        case .writeJournal:
            return todayEntries.contains { entry in
                let bodyCount = entry.plainTextPreview.trimmingCharacters(in: .whitespacesAndNewlines).count
                let hasTitle = !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                return bodyCount >= 10 || hasTitle
            }
        case .placeSticker:
            return todayEntries.contains { !CanvasItem.decodeJSON($0.canvasLayoutJSON).items.isEmpty }
        case .carePenguin:
            return app.penguin.state.fedLog.contains(today) || app.penguin.state.lastPetDay == today
        case .moodCheckIn:
            return todayEntries.contains { !$0.moodStickerId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        case .extraJournal:
            return todayEntries.count >= 2
        }
    }

    private func questIconSpec(for kind: DailyQuestKind) -> (asset: String, tint: Color) {
        switch kind {
        case .writeJournal:
            return (UIStickerAsset.navJournal.rawValue, Palette.butterSoft)
        case .moodCheckIn:
            return ("stk_mood_happy", Palette.lavenderSoft)
        case .placeSticker:
            return (UIStickerAsset.toolSticker.rawValue, Palette.sageSoft)
        case .carePenguin:
            return ("stk_ui_feed_bowl", Palette.butterSoft)
        case .extraJournal:
            return ("stk_mood_writing", Palette.glacierSoft)
        }
    }

    private func questRow(_ quest: DailyQuestDefinition, index: Int) -> some View {
        let completed = isQuestCompleted(quest)
        let claimed = claimedQuests.contains(quest.id)
        let showClaimButton = completed && !claimed
        let iconSpec = questIconSpec(for: quest.kind)
        let tapeStyles: [WashiTapeStyle] = [.butter, .sageGrid, .coral]

        return DeckledPaperCard(
            fill: claimed ? Palette.sageSoft.opacity(0.6) : Palette.paperCream,
            padding: EdgeInsets(top: 18, leading: 14, bottom: 14, trailing: 14),
            seed: index * 17 + 11
        ) {
            HStack(spacing: 12) {
                StickerArtwork(name: iconSpec.asset, label: quest.id, tint: iconSpec.tint)
                    .frame(width: 46, height: 46)

                VStack(alignment: .leading, spacing: 5) {
                    Text(app.text(quest.titleKey))
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    if !showClaimButton {
                        HStack(spacing: 5) {
                            StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 15, height: 15))
                            Text("+\(quest.rewardFish)")
                                .font(PeelTypography.fishDigits(size: 13, weight: .bold))
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                }

                Spacer(minLength: 8)

                if claimed {
                    statusStamp(text: app.text("progress.quests.claimed"), active: true)
                } else if showClaimButton {
                    StitchedPillButton(
                        app.format("progress.quests.claim", quest.rewardFish),
                        role: .primary,
                        compact: true,
                        trailingSticker: UIStickerAsset.badgeFishCoin.rawValue
                    ) {
                        claimQuest(quest)
                    }
                    .disabled(busyID == quest.id)
                } else {
                    statusStamp(text: app.text("progress.quests.locked"), active: false)
                }
            }
        }
        .overlay(alignment: .topLeading) {
            WashiTapeStrip(
                style: tapeStyles[index % tapeStyles.count],
                width: 64,
                height: 16,
                rotationDegrees: index.isMultiple(of: 2) ? -2.2 : 2.0
            )
            .offset(x: 18, y: -6)
        }
    }

    private func achievementRow(_ ach: AchievementDefinition, index: Int) -> some View {
        let current = QuestCatalog.progressValue(for: ach, input: achievementInput)
        let unlocked = current >= ach.targetCount
        let claimed = claimedAchievements.contains(ach.id)
        let ratio = min(1.0, Double(current) / Double(max(1, ach.targetCount)))

        return DeckledPaperCard(
            fill: claimed ? Palette.sageSoft.opacity(0.6) : Palette.paperCream,
            padding: EdgeInsets(top: 16, leading: 14, bottom: 14, trailing: 14),
            seed: index * 13 + 29
        ) {
            HStack(spacing: 12) {
                StickerArtwork(name: ach.assetKey, label: ach.id, tint: Palette.lavenderSoft)
                    .frame(width: 54, height: 54)
                    .opacity(unlocked ? 1 : 0.58)

                VStack(alignment: .leading, spacing: 5) {
                    Text(app.text(ach.titleKey))
                        .font(PeelTypography.cardTitle)
                        .foregroundStyle(Palette.ink)

                    Text(app.text(ach.detailKey))
                        .font(PeelTypography.body(size: 13, weight: .regular))
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Palette.elevated)
                                Capsule()
                                    .fill(unlocked ? Palette.waxSage : Palette.lavender)
                                    .frame(width: max(8, proxy.size.width * ratio))
                            }
                        }
                        .frame(height: 7)

                        Text("\(min(current, ach.targetCount))/\(ach.targetCount)")
                            .font(PeelTypography.fishDigits(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.inkTertiary)
                    }
                    .padding(.top, 2)
                }

                Spacer(minLength: 6)

                if claimed {
                    statusStamp(text: app.text("progress.quests.claimed"), active: true)
                } else if unlocked {
                    StitchedPillButton(
                        app.format("progress.quests.claim", ach.rewardFish),
                        role: .primary,
                        compact: true,
                        trailingSticker: UIStickerAsset.badgeFishCoin.rawValue
                    ) {
                        claimAchievement(ach)
                    }
                    .disabled(busyID == ach.id)
                } else {
                    HStack(spacing: 4) {
                        StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 15, height: 15))
                        Text("+\(ach.rewardFish)")
                            .font(PeelTypography.fishDigits(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.inkTertiary)
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .background(Palette.canvas, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 0.8))
                }
            }
        }
    }

    private func statusStamp(text: String, active: Bool) -> some View {
        Text(text)
            .font(PeelTypography.body(size: 12.5, weight: .bold))
            .foregroundStyle(active ? Palette.waxSage : Palette.inkTertiary)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(
                active ? Palette.sageSoft : Palette.canvas,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        active ? Palette.waxSage.opacity(0.65) : Palette.stitchLine.opacity(0.55),
                        style: StrokeStyle(lineWidth: 1.0, lineCap: .round, dash: [4, 2.5])
                    )
            )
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
            PeelHaptics.celebrate(quietMode: quietMode)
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
            PeelHaptics.celebrate(quietMode: quietMode)
            ProgressLocalStore.markAchievementClaimed(ach.id)
            claimedAchievements.insert(ach.id)
            busyID = nil
            app.showToast("+\(granted?.delta ?? ach.rewardFish)")
        }
    }
}
