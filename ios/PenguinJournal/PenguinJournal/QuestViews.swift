import PenguinCore
import SwiftData
import SwiftUI

enum ProgressLocalStore {
    private static func questClaimKey(day: String, userID: String = "") -> String {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "peel.progress.quests.claimed.\(day)" : "peel.progress.quests.claimed.\(trimmed).\(day)"
    }

    static func claimedQuests(day: String, userID: String = "") -> Set<String> {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        let primary = UserDefaults.standard.stringArray(forKey: questClaimKey(day: day, userID: trimmed)) ?? []
        return Set(primary)
    }

    static func markQuestClaimed(_ questID: String, day: String, userID: String = "") {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = questClaimKey(day: day, userID: trimmed)
        var set = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        set.insert(questID)
        UserDefaults.standard.set(Array(set), forKey: key)
    }

    private static let achievementClaimKey = "peel.progress.achievements.claimed"

    private static func scopedAchievementKey(userID: String) -> String {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? achievementClaimKey : "\(achievementClaimKey).\(trimmed)"
    }

    static func claimedAchievements(userID: String = "") -> Set<String> {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        let primary = UserDefaults.standard.stringArray(forKey: scopedAchievementKey(userID: trimmed)) ?? []
        return Set(primary)
    }

    static func markAchievementClaimed(_ id: String, userID: String = "") {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = scopedAchievementKey(userID: trimmed)
        var set = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        set.insert(id)
        UserDefaults.standard.set(Array(set), forKey: key)
    }

    private static let proMonthlyClaimKey = "peel.progress.pro.monthlyClaims"

    private static func scopedProMonthlyClaimKey(userID: String) -> String {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? proMonthlyClaimKey : "\(proMonthlyClaimKey).\(trimmed)"
    }

    static func claimedProMonths(userID: String = "") -> Set<String> {
        let key = scopedProMonthlyClaimKey(userID: userID)
        return Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    static func markProMonthClaimed(_ monthKey: String, userID: String = "") {
        let key = scopedProMonthlyClaimKey(userID: userID)
        var set = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        set.insert(monthKey)
        UserDefaults.standard.set(Array(set), forKey: key)
    }

    static func placedStickerCount(in entry: JournalEntry) -> Int {
        CanvasDocument.decodeLongStrip(entry.canvasLayoutJSON)
            .items
            .filter { ($0.type == "sticker" || $0.type == "custom_sticker") && $0.isPreviewLocked != true }
            .count
    }

    static func scopedFrozenDates(userID: String) -> Set<String> {
        let trimmed = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseKey = "peel.progress.streak.frozenDates"
        if !trimmed.isEmpty,
           let scoped = UserDefaults.standard.stringArray(forKey: "\(baseKey).\(trimmed)") {
            return Set(scoped)
        }
        return Set(UserDefaults.standard.stringArray(forKey: baseKey) ?? [])
    }

    static func unifiedStreakDays(
        recordedEntries: [JournalEntry],
        jarRecords: [StickerJarRecord],
        userID: String,
        today: String
    ) -> Int {
        let entryDates = Set(recordedEntries.map(\.entryDateKey))
        let standaloneJarDates = Set(jarRecords.filter { $0.entryId == nil }.map(\.dayKey))
        let activeDates = entryDates.union(standaloneJarDates)
        return StreakCalculator.evaluate(
            entryDates: activeDates,
            frozenDates: scopedFrozenDates(userID: userID),
            availableFreezes: 0,
            today: today
        ).streakDays
    }

    @MainActor
    static func resolvedClaimedSets(
        day: String,
        commerce: CommerceService
    ) -> (quests: Set<String>, achievements: Set<String>) {
        let uid = commerce.currentUserId
        var questSet = claimedQuests(day: day, userID: uid)
        var achSet = claimedAchievements(userID: uid)
        for row in commerce.ledger() where row.delta > 0 {
            if row.reasonType == "quest", row.refID.hasPrefix("\(day):") {
                let qid = String(row.refID.dropFirst(day.count + 1))
                if !qid.isEmpty { questSet.insert(qid) }
            } else if row.reasonType == "achievement", !row.refID.isEmpty {
                achSet.insert(row.refID)
            }
        }
        return (questSet, achSet)
    }

    @MainActor
    static func hasUnclaimedRewards(
        entries: [JournalEntry],
        jarRecords: [StickerJarRecord],
        commerce: CommerceService,
        penguinState: PenguinState,
        now: Date = Date()
    ) -> Bool {
        unclaimedRewardCount(
            entries: entries,
            jarRecords: jarRecords,
            commerce: commerce,
            penguinState: penguinState,
            now: now
        ) > 0
    }

    @MainActor
    static func unclaimedRewardCount(
        entries: [JournalEntry],
        jarRecords: [StickerJarRecord],
        commerce: CommerceService,
        penguinState: PenguinState,
        now: Date = Date()
    ) -> Int {
        let today = DateKeys.day(now, timeZone: .current)
        let recorded = entries.filter(\.isRecorded)
        let standaloneJars = jarRecords.filter { $0.entryId == nil }
        let claimed = resolvedClaimedSets(day: today, commerce: commerce)
        var count = 0

        let dailyQuests: [DailyQuestDefinition] = {
            let remote = commerce.remoteQuests
            if !remote.isEmpty {
                let mappedPool = remote.map { q in
                    DailyQuestDefinition(
                        id: q.id,
                        kind: q.resolvedKind,
                        titleKey: "progress.quest.\(q.resolvedKind.rawValue)",
                        rewardFish: q.rewardFish,
                        targetCount: q.targetCount,
                        titleI18n: q.titleI18n,
                        descriptionI18n: q.descriptionI18n,
                        isActive: q.isActive
                    )
                }
                return QuestCatalog.dailyQuests(for: today, pool: mappedPool)
            }
            return QuestCatalog.dailyQuests(for: today)
        }()

        let todayEntries = recorded.filter { $0.entryDateKey == today }
        let hasTodayStandaloneJar = standaloneJars.contains { $0.dayKey == today }
        let todayRecordUnits = todayEntries.count + (hasTodayStandaloneJar ? 1 : 0)

        for quest in dailyQuests where !claimed.quests.contains(quest.id) {
            let done: Bool
            switch quest.kind {
            case .writeJournal:
                done = todayRecordUnits >= max(1, quest.targetCount)
            case .placeSticker:
                let count = todayEntries.reduce(0) { $0 + placedStickerCount(in: $1) }
                done = count >= max(1, quest.targetCount)
            case .carePenguin:
                done = penguinState.fedLog.contains(today) || penguinState.lastPetDay == today
            case .moodCheckIn:
                let hasEntryMood = todayEntries.contains { !$0.moodStickerId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                done = hasEntryMood || hasTodayStandaloneJar
            case .extraJournal:
                done = todayRecordUnits >= max(2, quest.targetCount)
            }
            if done { count += 1 }
        }

        let activeAchievements: [AchievementDefinition] = {
            let remote = commerce.remoteAchievements
            if !remote.isEmpty {
                return remote.map { a in
                    AchievementDefinition(
                        id: a.id,
                        assetKey: a.badgeAssetKey.isEmpty ? "stk_ach_first_page" : a.badgeAssetKey,
                        titleKey: "progress.ach.\(a.id).title",
                        detailKey: "progress.ach.\(a.id).detail",
                        targetCount: a.threshold,
                        rewardFish: a.rewardFish,
                        metric: a.resolvedMetric,
                        titleI18n: a.titleI18n,
                        descriptionI18n: a.descriptionI18n,
                        isActive: a.isActive
                    )
                }
            }
            return QuestCatalog.achievements
        }()

        let entryDates = Set(recorded.map(\.entryDateKey))
        let standaloneOnlyDays = Set(standaloneJars.map(\.dayKey)).subtracting(entryDates)
        let moods = Set(recorded.map(\.moodStickerId) + standaloneJars.map(\.stickerId))
        let hasMidnight = recorded.contains { (0...4).contains(Calendar.current.component(.hour, from: $0.createdAt)) }
            || standaloneJars.contains { (0...4).contains(Calendar.current.component(.hour, from: $0.createdAt)) }
        let ownedCount = commerce.ownedPackIDs().count
            + commerce.ownedItemQuantities().values.filter { $0 > 0 }.count
        let input = AchievementProgressInput(
            totalEntries: recorded.count + standaloneOnlyDays.count,
            uniqueMoodCount: moods.count,
            currentStreak: unifiedStreakDays(
                recordedEntries: recorded,
                jarRecords: jarRecords,
                userID: commerce.currentUserId,
                today: today
            ),
            hasMidnightEntry: hasMidnight,
            ownedCollectionCount: ownedCount
        )

        for ach in activeAchievements where !claimed.achievements.contains(ach.id) {
            var current = QuestCatalog.progressValue(for: ach, input: input)
            if current <= 0 {
                let lower = ach.id.lowercased()
                if lower.contains("entries") || lower.contains("page") { current = input.totalEntries }
                else if lower.contains("mood") { current = input.uniqueMoodCount }
                else if lower.contains("streak") { current = input.currentStreak }
                else if lower.contains("night") || lower.contains("midnight") { current = input.hasMidnightEntry ? 1 : 0 }
                else if lower.contains("collect") { current = input.ownedCollectionCount }
            }
            if current >= ach.targetCount { count += 1 }
        }
        return count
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
        let existing = ((try? commerce.context.fetch(FetchDescriptor<FishLedgerRecord>(predicate: #Predicate {
            $0.idempotencyKey == idempotencyKey
        }))) ?? []).filter { $0.userId.isEmpty || $0.userId == commerce.currentUserId }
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
            remoteSynced: commerce.remote == nil,
            userId: commerce.currentUserId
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
    @Query(sort: \StickerJarRecord.createdAt, order: .reverse) private var jarRecords: [StickerJarRecord]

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
        let remote = app.commerce.remoteQuests
        if !remote.isEmpty {
            let mappedPool = remote.map { q in
                DailyQuestDefinition(
                    id: q.id,
                    kind: q.resolvedKind,
                    titleKey: "progress.quest.\(q.resolvedKind.rawValue)",
                    rewardFish: q.rewardFish,
                    targetCount: q.targetCount,
                    titleI18n: q.titleI18n,
                    descriptionI18n: q.descriptionI18n,
                    isActive: q.isActive
                )
            }
            return QuestCatalog.dailyQuests(for: today, pool: mappedPool)
        }
        return QuestCatalog.dailyQuests(for: today)
    }

    private var activeAchievements: [AchievementDefinition] {
        let remote = app.commerce.remoteAchievements
        if !remote.isEmpty {
            return remote.map { a in
                AchievementDefinition(
                    id: a.id,
                    assetKey: a.badgeAssetKey.isEmpty ? "stk_ach_first_page" : a.badgeAssetKey,
                    titleKey: "progress.ach.\(a.id).title",
                    detailKey: "progress.ach.\(a.id).detail",
                    targetCount: a.threshold,
                    rewardFish: a.rewardFish,
                    metric: a.resolvedMetric,
                    titleI18n: a.titleI18n,
                    descriptionI18n: a.descriptionI18n,
                    isActive: a.isActive
                )
            }
        }
        return QuestCatalog.achievements
    }

    private func localizedQuestTitle(_ quest: DailyQuestDefinition) -> String {
        if let remoteHit = app.commerce.remoteQuests.first(where: { $0.id == quest.id }),
           let custom = remoteHit.title(language: app.languageCode) {
            return custom
        }
        return app.text(quest.titleKey)
    }

    private func localizedAchievementTitle(_ ach: AchievementDefinition) -> String {
        if let remoteHit = app.commerce.remoteAchievements.first(where: { $0.id == ach.id }),
           let custom = remoteHit.title(language: app.languageCode) {
            return custom
        }
        return app.text(ach.titleKey)
    }

    private func localizedAchievementDetail(_ ach: AchievementDefinition) -> String {
        if let remoteHit = app.commerce.remoteAchievements.first(where: { $0.id == ach.id }),
           let custom = remoteHit.detail(language: app.languageCode) {
            return custom
        }
        return app.text(ach.detailKey)
    }

    private func resolvedAchievementProgress(_ ach: AchievementDefinition) -> Int {
        let direct = QuestCatalog.progressValue(for: ach, input: achievementInput)
        if direct > 0 { return direct }
        let lower = ach.id.lowercased()
        if lower.contains("entries") || lower.contains("page") {
            return achievementInput.totalEntries
        }
        if lower.contains("mood") {
            return achievementInput.uniqueMoodCount
        }
        if lower.contains("streak") {
            return achievementInput.currentStreak
        }
        if lower.contains("night") || lower.contains("midnight") {
            return achievementInput.hasMidnightEntry ? 1 : 0
        }
        if lower.contains("collect") {
            return achievementInput.ownedCollectionCount
        }
        return 0
    }

    private var segmentItems: [WashiSegmentItem<QuestSheetTab>] {
        [
            WashiSegmentItem(value: .daily, title: app.text("progress.quests.dailyHeader"), tapeStyle: .butter),
            WashiSegmentItem(value: .achievements, title: app.text("progress.quests.achievementsHeader"), tapeStyle: .lavender)
        ]
    }

    private var achievementInput: AchievementProgressInput {
        let recorded = recordedEntries
        let standaloneJars = jarRecords.filter { $0.entryId == nil }
        let entryDates = Set(recorded.map(\.entryDateKey))
        let standaloneOnlyDays = Set(standaloneJars.map(\.dayKey)).subtracting(entryDates)
        let moods = Set(recorded.map(\.moodStickerId) + standaloneJars.map(\.stickerId))
        let hasMidnight = recorded.contains { entry in
            let hour = Calendar.current.component(.hour, from: entry.createdAt)
            return (0...4).contains(hour)
        } || standaloneJars.contains { jar in
            let hour = Calendar.current.component(.hour, from: jar.createdAt)
            return (0...4).contains(hour)
        }
        let ownedCount = app.commerce.ownedPackIDs().count
            + app.commerce.ownedItemQuantities().values.filter { $0 > 0 }.count
        return AchievementProgressInput(
            totalEntries: recorded.count + standaloneOnlyDays.count,
            uniqueMoodCount: moods.count,
            currentStreak: ProgressLocalStore.unifiedStreakDays(
                recordedEntries: recorded,
                jarRecords: jarRecords,
                userID: app.commerce.currentUserId,
                today: today
            ),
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
                            ForEach(Array(activeAchievements.enumerated()), id: \.element.id) { idx, ach in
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
                let claimed = ProgressLocalStore.resolvedClaimedSets(day: today, commerce: app.commerce)
                claimedQuests = claimed.quests
                claimedAchievements = claimed.achievements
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
        let hasJarDrop = jarRecords.contains { $0.entryId == nil && $0.dayKey == today }
        let todayRecordUnits = todayEntries.count + (hasJarDrop ? 1 : 0)
        switch quest.kind {
        case .writeJournal:
            return todayRecordUnits >= max(1, quest.targetCount)
        case .placeSticker:
            let placedCount = todayEntries.reduce(0) { $0 + ProgressLocalStore.placedStickerCount(in: $1) }
            return placedCount >= max(1, quest.targetCount)
        case .carePenguin:
            return app.penguin.state.fedLog.contains(today) || app.penguin.state.lastPetDay == today
        case .moodCheckIn:
            let hasEntryMood = todayEntries.contains { !$0.moodStickerId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            return hasEntryMood || hasJarDrop
        case .extraJournal:
            return todayRecordUnits >= max(2, quest.targetCount)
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
            HStack(spacing: 10) {
                StickerArtwork(name: iconSpec.asset, label: quest.id, tint: iconSpec.tint)
                    .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 5) {
                    Text(localizedQuestTitle(quest))
                        .font(PeelTypography.handwritten(size: 18, relativeTo: .headline, uiStyle: .headline))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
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

                Spacer(minLength: 6)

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
        let current = resolvedAchievementProgress(ach)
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

                VStack(alignment: .leading, spacing: 6) {
                    Text(localizedAchievementTitle(ach))
                        .font(PeelTypography.handwritten(size: 18, relativeTo: .headline, uiStyle: .headline))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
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
            .font(PeelTypography.body(size: 12, weight: .bold))
            .foregroundStyle(active ? Palette.waxSage : Palette.inkTertiary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 10)
            .frame(minHeight: 40)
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
            let granted = await app.commerce.claimReward(reason: "quest", ref: ref, customAmount: quest.rewardFish)
            let uid = app.commerce.currentUserId
            if let granted, granted.delta > 0 {
                PeelHaptics.celebrate(quietMode: quietMode)
                ProgressLocalStore.markQuestClaimed(quest.id, day: today, userID: uid)
                claimedQuests.insert(quest.id)
                app.showToast(app.format("fish.shortfall.claimedToast", granted.delta))
            } else {
                PeelHaptics.soft(quietMode: quietMode)
                ProgressLocalStore.markQuestClaimed(quest.id, day: today, userID: uid)
                claimedQuests.insert(quest.id)
                app.showToast(app.text("fish.none"))
            }
            busyID = nil
        }
    }

    private func claimAchievement(_ ach: AchievementDefinition) {
        guard busyID == nil else { return }
        busyID = ach.id
        Task {
            let granted = await app.commerce.claimReward(reason: "achievement", ref: ach.id, customAmount: ach.rewardFish)
            let uid = app.commerce.currentUserId
            if let granted, granted.delta > 0 {
                PeelHaptics.celebrate(quietMode: quietMode)
                ProgressLocalStore.markAchievementClaimed(ach.id, userID: uid)
                claimedAchievements.insert(ach.id)
                app.showToast(app.format("fish.shortfall.claimedToast", granted.delta))
            } else {
                PeelHaptics.soft(quietMode: quietMode)
                ProgressLocalStore.markAchievementClaimed(ach.id, userID: uid)
                claimedAchievements.insert(ach.id)
                app.showToast(app.text("fish.none"))
            }
            busyID = nil
        }
    }
}
