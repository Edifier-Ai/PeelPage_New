import PenguinCore
import SwiftData
import SwiftUI

private enum SeasonalTrackTab: Hashable {
    case free
    case pro
}

struct SeasonalEventSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \JournalEntry.entryDateKey, order: .reverse) private var entries: [JournalEntry]
    @State private var selectedTrack: SeasonalTrackTab = .free
    @State private var remoteEvent: SeasonalEvent?
    @State private var isLoading = true
    @State private var claimedFree: Set<Int> = []
    @State private var claimedPro: Set<Int> = []
    @State private var busyKey: String?
    @State private var showLedger = false

    private var quietMode: Bool {
        app.penguin.state.quietMode
    }

    private func earnedPoints(for event: SeasonalEvent) -> Int {
        let count = entries.filter { entry in
            entry.isRecorded && entry.updatedAt >= event.availableFrom && entry.updatedAt <= event.availableUntil
        }.count
        return count * SeasonalEventEngine.pointsPerJournalEntry
    }

    private func progress(for event: SeasonalEvent) -> SeasonalEventProgress {
        SeasonalEventProgress(
            eventID: event.id,
            points: earnedPoints(for: event),
            claimedFreeTiers: Array(claimedFree),
            claimedProTiers: Array(claimedPro)
        )
    }

    private var trackSegments: [WashiSegmentItem<SeasonalTrackTab>] {
        [
            WashiSegmentItem(value: .free, title: app.text("world.event.freeTrack"), tapeStyle: .sageGrid),
            WashiSegmentItem(value: .pro, title: app.text("world.event.proTrack"), tapeStyle: .lavender)
        ]
    }

    var body: some View {
        let _ = app.commerce.snapshot
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let event = remoteEvent {
                        eventHeader(event)

                        WashiSegmentBar(
                            selection: $selectedTrack,
                            items: trackSegments,
                            style: .washiTape,
                            quietMode: quietMode
                        )

                        VStack(spacing: 14) {
                            ForEach(event.tiers) { tier in
                                tierCard(tier, event: event)
                            }
                        }
                    } else if isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 180)
                    } else {
                        DeckledPaperCard(
                            fill: Palette.paperCream,
                            padding: EdgeInsets(top: 18, leading: 16, bottom: 18, trailing: 16),
                            seed: 19
                        ) {
                            EmptyStage(
                                asset: .emptyShop,
                                title: app.text("world.event.empty"),
                                bodyText: ""
                            )
                        }
                    }
                }
                .padding(20)
            }
            .background {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.055, seed: 0x4556_4E54))
                    .ignoresSafeArea()
            }
            .navigationTitle(app.text("world.event.title"))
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
            .task {
                await fetchRemoteActiveEventIfConfigured()
            }
        }
    }

    private func eventHeader(_ event: SeasonalEvent) -> some View {
        let currentPoints = earnedPoints(for: event)
        let maxPoints = max(1, event.tiers.last?.pointsRequired ?? 280)
        let progressRatio = min(1.0, Double(currentPoints) / Double(maxPoints))

        return DeckledPaperCard(
            fill: Palette.paperCream,
            padding: EdgeInsets(top: 22, leading: 16, bottom: 18, trailing: 16),
            seed: 19
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    StickerArtwork(
                        name: event.badgeAssetKey,
                        label: event.title(language: app.languageCode),
                        tint: Palette.lavenderSoft
                    )
                    .frame(width: 58, height: 58)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(event.title(language: app.languageCode))
                            .font(PeelTypography.sectionTitle)
                            .foregroundStyle(Palette.ink)

                        HStack(spacing: 8) {
                            Text(app.format("world.event.daysLeft", event.daysRemaining()))
                            Text("·")
                            Text(app.format("world.event.points", currentPoints))
                                .foregroundStyle(Palette.lavender)
                        }
                        .font(PeelTypography.body(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                    }
                    Spacer(minLength: 4)

                    FishChip(amount: app.commerce.balance) {
                        showLedger = true
                    }
                    .fixedSize()
                }

                Text(event.detail(language: app.languageCode))
                    .font(PeelTypography.body(size: 14.5, weight: .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Palette.elevated)
                            .overlay(Capsule().strokeBorder(Palette.stitchLine.opacity(0.45), lineWidth: 0.8))
                        Capsule()
                            .fill(Palette.lavender)
                            .frame(width: max(12, proxy.size.width * progressRatio))
                    }
                }
                .frame(height: 9)

                Text(app.text("world.event.hint"))
                    .font(PeelTypography.body(size: 12.5, weight: .medium))
                    .foregroundStyle(Palette.inkTertiary)
            }
        }
        .overlay(alignment: .top) {
            WashiTapeStrip(style: .coral, width: 96, height: 20, rotationDegrees: -1.4)
                .offset(y: -8)
        }
        .padding(.top, 4)
    }

    private func tierCard(_ tier: SeasonalEventTier, event: SeasonalEvent) -> some View {
        let currentPoints = earnedPoints(for: event)
        let currentProgress = progress(for: event)
        let isProTrack = selectedTrack == .pro
        let unlocked = currentPoints >= tier.pointsRequired
        let claimed = isProTrack ? claimedPro.contains(tier.tier) : claimedFree.contains(tier.tier)
        let fish = isProTrack ? tier.proRewardFish : tier.freeRewardFish
        let itemID = isProTrack ? tier.proRewardItemID : tier.freeRewardItemID
        let rewardItem = itemID.flatMap { id in app.commerce.items.first(where: { $0.id == id }) }
        let canClaim = isProTrack
            ? SeasonalEventEngine.canClaimPro(tier: tier, progress: currentProgress, isPro: app.commerce.isPro)
            : SeasonalEventEngine.canClaimFree(tier: tier, progress: currentProgress)
        let lockedByPro = isProTrack && !app.commerce.isPro

        return DeckledPaperCard(
            fill: claimed ? Palette.sageSoft.opacity(0.6) : (isProTrack ? Palette.lavenderSoft.opacity(0.42) : Palette.paperCream),
            padding: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16),
            seed: tier.tier * 17 + 7
        ) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(unlocked ? Palette.butterSoft : Palette.canvas)
                        .overlay(Circle().strokeBorder(Palette.stitchLine.opacity(0.65), lineWidth: 1))
                        .frame(width: 48, height: 48)

                    if let rewardItem {
                        StickerArtwork(
                            name: rewardItem.assetKey,
                            label: rewardItem.title(language: app.languageCode),
                            tint: Palette.lavenderSoft
                        )
                        .frame(width: 36, height: 36)
                    } else if isProTrack {
                        StickerImageView(asset: .badgeProCrown, size: CGSize(width: 30, height: 30))
                    } else {
                        StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 30, height: 30))
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(app.format("world.event.tier", tier.tier))
                            .font(PeelTypography.cardTitle)
                            .foregroundStyle(Palette.ink)

                        Text("·")
                            .foregroundStyle(Palette.inkTertiary)

                        Text(app.format("world.event.points", tier.pointsRequired))
                            .font(PeelTypography.fishDigits(size: 13, weight: .semibold))
                            .foregroundStyle(unlocked ? Palette.waxSage : Palette.inkTertiary)
                    }

                    if fish > 0 {
                        HStack(spacing: 5) {
                            StickerImageView(asset: .badgeFishCoin, size: CGSize(width: 15, height: 15))
                            Text(app.format("world.event.fishReward", fish))
                                .font(PeelTypography.body(size: 14, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                        }
                    }

                    if let rewardItem {
                        Text(rewardItem.title(language: app.languageCode))
                            .font(PeelTypography.body(size: 13, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                if claimed {
                    Text(app.text("world.event.claimed"))
                        .font(PeelTypography.body(size: 12.5, weight: .bold))
                        .foregroundStyle(Palette.waxSage)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Palette.sageSoft, in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    Palette.waxSage.opacity(0.65),
                                    style: StrokeStyle(lineWidth: 1.0, lineCap: .round, dash: [4, 2.5])
                                )
                        )
                } else if lockedByPro {
                    StitchedPillButton(
                        "Pro",
                        role: .warm,
                        compact: true,
                        trailingSticker: UIStickerAsset.badgeProCrown.rawValue
                    ) {
                        PeelHaptics.soft(quietMode: quietMode)
                        app.showPaywall = true
                    }
                } else {
                    StitchedPillButton(
                        app.text("world.event.claim"),
                        role: canClaim ? .primary : .cream,
                        compact: true
                    ) {
                        claim(tier: tier, isProTrack: isProTrack, event: event)
                    }
                    .disabled(!canClaim || busyKey != nil)
                    .opacity(canClaim ? 1.0 : 0.65)
                }
            }
        }
    }

    private func claim(tier: SeasonalEventTier, isProTrack: Bool, event: SeasonalEvent) {
        let track = isProTrack ? "pro" : "free"
        let key = "\(event.id):\(track):\(tier.tier)"
        guard busyKey == nil else { return }
        busyKey = key

        Task {
            let rewardFish = isProTrack ? tier.proRewardFish : tier.freeRewardFish
            if rewardFish > 0 {
                let granted = await app.commerce.claimReward(
                    reason: "seasonal_event",
                    ref: key,
                    customAmount: rewardFish
                )
                if granted == nil {
                    ProgressLocalStore.grantLocalFallback(
                        commerce: app.commerce,
                        amount: rewardFish,
                        reason: "seasonal_event",
                        idempotencyKey: "reward:seasonal_event:\(key)",
                        refID: key
                    )
                }
            }

            // Grant real OwnedItemRecord rewards into commerce context!
            var grantedItemIDs: [String] = []
            if !isProTrack, let freeItemID = tier.freeRewardItemID, !freeItemID.isEmpty {
                grantedItemIDs.append(freeItemID)
            }
            if isProTrack, app.commerce.isPro, let proItemID = tier.proRewardItemID, !proItemID.isEmpty {
                grantedItemIDs.append(proItemID)
            }
            if !grantedItemIDs.isEmpty {
                upsertOwnedRewardItems(grantedItemIDs)
            }

            PeelHaptics.celebrate(quietMode: quietMode)
            if isProTrack {
                claimedPro.insert(tier.tier)
            } else {
                claimedFree.insert(tier.tier)
            }
            saveClaimed(for: event)
            busyKey = nil

            if let firstID = grantedItemIDs.first,
               let item = app.commerce.items.first(where: { $0.id == firstID }) {
                app.showToast(item.title(language: app.languageCode))
            } else if rewardFish > 0 {
                app.showToast("+\(rewardFish)")
            }
        }
    }

    private func upsertOwnedRewardItems(_ itemIDs: [String]) {
        for itemID in itemIDs {
            let isStackable = app.commerce.items.first(where: { $0.id == itemID })?.stackable ?? false
            let current = app.commerce.quantity(of: itemID)
            let nextQty = isStackable ? (current + 1) : max(1, current)
            app.commerce.setOwnedItemQuantity(itemID, quantity: nextQty)
        }
        try? app.commerce.context.save()
        app.commerce.snapshot += 1
    }

    private func fetchRemoteActiveEventIfConfigured() async {
        isLoading = true
        defer { isLoading = false }
        guard let remote = app.commerce.remote else { return }
        if app.commerce.accessToken.isEmpty {
            try? await app.commerce.ensureAuthenticatedSession()
        }
        let baseStr = remote.baseURL.absoluteString.hasSuffix("/")
            ? remote.baseURL.absoluteString
            : remote.baseURL.absoluteString + "/"
        guard var components = URLComponents(string: baseStr + "rest/v1/seasonal_events") else { return }
        components.queryItems = [
            URLQueryItem(name: "select", value: "id,slug,title_i18n,description_i18n,available_from,available_until,tiers,badge_asset_key"),
            URLQueryItem(name: "is_active", value: "eq.true"),
            URLQueryItem(name: "order", value: "available_from.desc"),
            URLQueryItem(name: "limit", value: "5")
        ]
        guard let url = components.url else { return }
        var req = URLRequest(url: url)
        req.setValue(remote.anonKey, forHTTPHeaderField: "apikey")
        let bearer = app.commerce.accessToken.isEmpty ? remote.anonKey : app.commerce.accessToken
        req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .custom { dec in
                let raw = try dec.singleValueContainer().decode(String.self)
                let iso = ISO8601DateFormatter()
                iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let d = iso.date(from: raw) { return d }
                iso.formatOptions = [.withInternetDateTime]
                if let d = iso.date(from: raw) { return d }
                throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "Invalid date"))
            }
            let events = try decoder.decode([SeasonalEvent].self, from: data)
            if let active = events.first(where: { $0.isActive() }) {
                remoteEvent = active
                loadClaimed(for: active)
            } else {
                remoteEvent = nil
            }
        } catch {
            remoteEvent = nil
        }
    }

    private func freeDefaultsKey(for event: SeasonalEvent) -> String { "peel.world.event.free.\(event.id)" }
    private func proDefaultsKey(for event: SeasonalEvent) -> String { "peel.world.event.pro.\(event.id)" }

    private func loadClaimed(for event: SeasonalEvent) {
        let free = UserDefaults.standard.array(forKey: freeDefaultsKey(for: event)) as? [Int] ?? []
        let pro = UserDefaults.standard.array(forKey: proDefaultsKey(for: event)) as? [Int] ?? []
        claimedFree = Set(free)
        claimedPro = Set(pro)
    }

    private func saveClaimed(for event: SeasonalEvent) {
        UserDefaults.standard.set(Array(claimedFree), forKey: freeDefaultsKey(for: event))
        UserDefaults.standard.set(Array(claimedPro), forKey: proDefaultsKey(for: event))
    }
}
