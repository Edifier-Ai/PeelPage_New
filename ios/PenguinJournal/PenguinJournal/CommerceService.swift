import Foundation
import Network
import SwiftData
import PenguinCore

struct RemoteEndpoint {
    var baseURL: URL
    var anonKey: String

    static func load() -> RemoteEndpoint? {
        guard let url = Bundle.main.url(forResource: "Supabase", withExtension: "plist"),
              let dict = NSDictionary(contentsOf: url),
              let raw = dict["url"] as? String,
              let key = dict["anonKey"] as? String,
              let base = URL(string: raw),
              !key.hasPrefix("YOUR_"),
              !key.isEmpty else {
            return nil
        }
        return RemoteEndpoint(baseURL: base, anonKey: key)
    }
}

struct RemoteQuestDefinition: Codable, Identifiable, Equatable {
    var id: String
    var titleI18n: [String: String]
    var descriptionI18n: [String: String]
    var triggerType: String
    var targetCount: Int
    var rewardFish: Int
    var isActive: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case titleI18n = "title_i18n"
        case descriptionI18n = "description_i18n"
        case triggerType = "trigger_type"
        case targetCount = "target_count"
        case rewardFish = "reward_fish"
        case isActive = "is_active"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        titleI18n = try c.decodeIfPresent([String: String].self, forKey: .titleI18n) ?? [:]
        descriptionI18n = try c.decodeIfPresent([String: String].self, forKey: .descriptionI18n) ?? [:]
        triggerType = try c.decodeIfPresent(String.self, forKey: .triggerType) ?? id
        targetCount = max(1, try c.decodeIfPresent(Int.self, forKey: .targetCount) ?? 1)
        rewardFish = max(0, try c.decodeIfPresent(Int.self, forKey: .rewardFish) ?? 10)
        isActive = try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
    }

    var resolvedKind: DailyQuestKind {
        DailyQuestKind.resolve(triggerType.isEmpty ? id : triggerType)
    }

    func title(language: String) -> String? {
        let code = String(language.prefix(2)).lowercased()
        let val = titleI18n[language] ?? titleI18n[code] ?? titleI18n["en"] ?? titleI18n["zh"]
        let trimmed = val?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    func detail(language: String) -> String? {
        let code = String(language.prefix(2)).lowercased()
        let val = descriptionI18n[language] ?? descriptionI18n[code] ?? descriptionI18n["en"] ?? descriptionI18n["zh"]
        let trimmed = val?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

struct RemoteAchievementDefinition: Codable, Identifiable, Equatable {
    var id: String
    var metric: String?
    var titleI18n: [String: String]
    var descriptionI18n: [String: String]
    var badgeAssetKey: String
    var threshold: Int
    var rewardFish: Int
    var isActive: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case metric
        case titleI18n = "title_i18n"
        case descriptionI18n = "description_i18n"
        case badgeAssetKey = "badge_asset_key"
        case threshold
        case rewardFish = "reward_fish"
        case isActive = "is_active"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        metric = try c.decodeIfPresent(String.self, forKey: .metric)
        titleI18n = try c.decodeIfPresent([String: String].self, forKey: .titleI18n) ?? [:]
        descriptionI18n = try c.decodeIfPresent([String: String].self, forKey: .descriptionI18n) ?? [:]
        badgeAssetKey = try c.decodeIfPresent(String.self, forKey: .badgeAssetKey) ?? ""
        threshold = max(1, try c.decodeIfPresent(Int.self, forKey: .threshold) ?? 1)
        rewardFish = max(0, try c.decodeIfPresent(Int.self, forKey: .rewardFish) ?? 20)
        isActive = try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
    }

    var resolvedMetric: AchievementMetric {
        if let metric, let parsed = AchievementMetric(rawValue: metric.lowercased()) {
            return parsed
        }
        return AchievementMetric.inferred(for: id)
    }

    func title(language: String) -> String? {
        let code = String(language.prefix(2)).lowercased()
        let val = titleI18n[language] ?? titleI18n[code] ?? titleI18n["en"] ?? titleI18n["zh"]
        let trimmed = val?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    func detail(language: String) -> String? {
        let code = String(language.prefix(2)).lowercased()
        let val = descriptionI18n[language] ?? descriptionI18n[code] ?? descriptionI18n["en"] ?? descriptionI18n["zh"]
        let trimmed = val?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

struct GachaPullResponseOutcome {
    var draw: GachaDrawResult?
    var insufficientFish: Bool = false
    var errorMessage: String? = nil
}

@MainActor
@Observable
final class CommerceService {
    private static let lastRemoteUserDefaultsKey = "peel.commerce.lastRemoteUserId"
    private static var questsCacheURL: URL {
        URL.cachesDirectory.appending(path: "PeelPage-remote-quests.json")
    }
    private static var achievementsCacheURL: URL {
        URL.cachesDirectory.appending(path: "PeelPage-remote-achievements.json")
    }

    static let fullDefaultRewardRules = RewardRules.p0Default

    nonisolated static let networkSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    nonisolated static func performNetworkData(
        for request: URLRequest,
        idempotent: Bool = true
    ) async throws -> (Data, URLResponse) {
        var req = request
        req.assumesHTTP3Capable = false
        if req.timeoutInterval <= 0 || req.timeoutInterval > 12 {
            req.timeoutInterval = 12
        }
        do {
            return try await networkSession.data(for: req)
        } catch {
            guard idempotent, isTransientRetryableError(error) else {
                throw error
            }
            try? await Task.sleep(for: .milliseconds(350))
            return try await networkSession.data(for: req)
        }
    }

    let context: ModelContext
    private(set) var profile: CommerceProfile
    private(set) var catalog: [StickerPack] = []
    private(set) var items: [ShopItem] = []
    private(set) var rules: EconomyRules = .p0Default
    private(set) var rewardRules: RewardRules = CommerceService.fullDefaultRewardRules
    private(set) var paywallConfig: RemotePaywallConfig = RemotePaywallConfig()
    private(set) var clientOpsConfig: RemoteClientOpsConfig = RemoteClientOpsConfig()
    private(set) var remoteQuests: [RemoteQuestDefinition] = []
    private(set) var remoteAchievements: [RemoteAchievementDefinition] = []
    private(set) var shopError: String?
    private(set) var isLoadingShop = false
    var hasActiveStoreKitEntitlement = false
    var isProAutoRenewing = false
    var snapshot = 0
    let remote: RemoteEndpoint?
    @ObservationIgnored var onSnapshotChange: (() -> Void)?
    @ObservationIgnored private var sessionTask: Task<Void, Error>?
    @ObservationIgnored private var activeFlushTask: Task<Void, Never>?
    @ObservationIgnored private var storeKitIsLifetime = false
    @ObservationIgnored private var storeKitExpiresAt: Date?
    @ObservationIgnored private var storeKitProductID: String?
    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    @ObservationIgnored private let pathMonitorQueue = DispatchQueue(label: "com.peelpage.commerce.pathMonitor", qos: .utility)
    @ObservationIgnored private var lastPathSatisfied = true
    @ObservationIgnored private var storeKitSignedJWS: String?
    @ObservationIgnored private var linkedAliasUserIds: Set<UUID> = []

    private static func linkedAliasesDefaultsKey(for userId: String) -> String {
        "peel.commerce.linkedAliases.\(userId)"
    }

    func ownsStoreAccountToken(_ token: UUID) -> Bool {
        if let current = UUID(uuidString: currentUserId), token == current {
            return true
        }
        return linkedAliasUserIds.contains(token)
    }

    private func loadCachedLinkedAliases() {
        guard !currentUserId.isEmpty else {
            linkedAliasUserIds = []
            return
        }
        let raw = UserDefaults.standard.stringArray(forKey: Self.linkedAliasesDefaultsKey(for: currentUserId)) ?? []
        linkedAliasUserIds = Set(raw.compactMap(UUID.init(uuidString:)))
    }

    private func saveCachedLinkedAliases() {
        guard !currentUserId.isEmpty else { return }
        UserDefaults.standard.set(
            linkedAliasUserIds.map { $0.uuidString.lowercased() }.sorted(),
            forKey: Self.linkedAliasesDefaultsKey(for: currentUserId)
        )
    }

    var accessToken: String {
        get { KeychainTokenStore.accessToken }
        set { KeychainTokenStore.accessToken = newValue }
    }

    var refreshToken: String {
        get { KeychainTokenStore.refreshToken }
        set { KeychainTokenStore.refreshToken = newValue }
    }

    var currentUserId: String {
        profile.revenuecatAppUserId
    }

    init(context: ModelContext) {
        self.context = context
        self.remote = RemoteEndpoint.load()
        let existing = (try? context.fetch(FetchDescriptor<CommerceProfile>())) ?? []
        if let first = existing.first {
            profile = first
        } else {
            let created = CommerceProfile()
            created.displayCode = DisplayCode.make()
            created.revenuecatAppUserId = UUID().uuidString
            created.locale = L10n.systemLanguage()
            context.insert(created)
            profile = created
        }
        let bundledPacks = CatalogLoader.bundled()
        let bundledItems = CatalogLoader.bundledItems()
        catalog = CatalogLoader.mergePacks(
            bundled: bundledPacks,
            remote: remote == nil ? nil : CatalogLoader.cachedRemote()
        )
        items = Self.mergeItems(
            bundled: bundledItems,
            remote: remote == nil ? nil : CatalogLoader.cachedRemoteItems()
        )
        if remote != nil {
            remoteQuests = Self.loadCachedQuests() ?? []
            remoteAchievements = Self.loadCachedAchievements() ?? []
        }
        grantWelcomeIfNeeded()
        claimFreePacks()
        loadCachedLinkedAliases()
        try? context.save()
        note()
        startConnectivityMonitor()
    }

    deinit {
        pathMonitor?.cancel()
    }

    private func startConnectivityMonitor() {
        guard remote != nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let isSatisfied = (path.status == .satisfied)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasOffline = !self.lastPathSatisfied
                self.lastPathSatisfied = isSatisfied
                if isSatisfied && wasOffline {
                    await self.flushRewards()
                }
            }
        }
        pathMonitor = monitor
        monitor.start(queue: pathMonitorQueue)
    }

    private static func mergeItems(bundled: [ShopItem], remote: [ShopItem]?) -> [ShopItem] {
        guard let remote, !remote.isEmpty else { return bundled }
        var byID: [String: ShopItem] = [:]
        for item in bundled {
            byID[item.id] = item
        }
        for item in remote {
            byID[item.id] = item
        }
        return byID.values.sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return $0.id < $1.id
        }
    }

    private static func loadCachedQuests() -> [RemoteQuestDefinition]? {
        guard let data = try? Data(contentsOf: questsCacheURL),
              let rows = try? JSONDecoder().decode([RemoteQuestDefinition].self, from: data) else {
            return nil
        }
        return rows.filter(\.isActive)
    }

    private static func cacheQuests(_ rows: [RemoteQuestDefinition]) {
        guard let data = try? JSONEncoder().encode(rows) else { return }
        try? data.write(to: questsCacheURL, options: .atomic)
    }

    private static func loadCachedAchievements() -> [RemoteAchievementDefinition]? {
        guard let data = try? Data(contentsOf: achievementsCacheURL),
              let rows = try? JSONDecoder().decode([RemoteAchievementDefinition].self, from: data) else {
            return nil
        }
        return rows.filter(\.isActive)
    }

    private static func cacheAchievements(_ rows: [RemoteAchievementDefinition]) {
        guard let data = try? JSONEncoder().encode(rows) else { return }
        try? data.write(to: achievementsCacheURL, options: .atomic)
    }

    private func belongsToCurrentUser(_ rowUserId: String) -> Bool {
        rowUserId.isEmpty || currentUserId.isEmpty || rowUserId == currentUserId
    }

    private func note() {
        snapshot += 1
        onSnapshotChange?()
    }

    var isPro: Bool {
        DualPrice.isProActive(isPro: profile.isProFlag, expiresAt: profile.proExpiresAt, now: Date())
    }

    var balance: Int { profile.fishBalance }

    func stickerItem(_ key: String) -> StickerItem? {
        for pack in catalog {
            if let item = pack.items.first(where: { $0.itemKey == key }) { return item }
        }
        return nil
    }

    func ownedPackIDs() -> Set<String> {
        let rows = (try? context.fetch(FetchDescriptor<OwnedPackRecord>())) ?? []
        return Set(rows.filter { belongsToCurrentUser($0.userId) }.map(\.packID))
    }

    func ownedStickerIDs() -> Set<String> {
        let owned = ownedPackIDs()
        return Set(catalog.filter { owned.contains($0.id) }.flatMap { $0.items.map(\.itemKey) })
    }

    func ledger() -> [FishLedgerRecord] {
        var descriptor = FetchDescriptor<FishLedgerRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 250
        let all = (try? context.fetch(descriptor)) ?? []
        var filtered: [FishLedgerRecord] = []
        var seenWelcome = false
        for row in all where belongsToCurrentUser(row.userId) {
            if row.reasonType == RewardCalculator.welcomeReason || row.reasonType == "welcome_gift" {
                if seenWelcome { continue }
                seenWelcome = true
            }
            filtered.append(row)
            if filtered.count >= 200 { break }
        }
        return filtered
    }

    func hasPendingUnsyncedJournalReward() -> Bool {
        guard remote != nil else { return false }
        let pending = (try? context.fetch(FetchDescriptor<FishLedgerRecord>(
            predicate: #Predicate { !$0.remoteSynced }
        ))) ?? []
        return pending.contains {
            belongsToCurrentUser($0.userId) && (
                $0.reasonType == RewardCalculator.journalReason
                    || $0.reasonType == RewardCalculator.streakReason
            )
        }
    }

    func hasUnsyncedRewards() -> Bool {
        guard remote != nil else { return false }
        let pending = (try? context.fetch(FetchDescriptor<FishLedgerRecord>(
            predicate: #Predicate { !$0.remoteSynced }
        ))) ?? []
        return pending.contains {
            belongsToCurrentUser($0.userId)
                && $0.reasonType != RewardCalculator.welcomeReason
                && $0.reasonType != "welcome_gift"
        }
    }

    func quote(for pack: StickerPack) -> PurchaseQuote {
        DualPrice.quote(pack: pack.price, isPro: isPro, balance: balance, alreadyOwned: ownedPackIDs().contains(pack.id))
    }

    func quantity(of itemID: String) -> Int {
        let rows = (try? context.fetch(FetchDescriptor<OwnedItemRecord>(predicate: #Predicate {
            $0.itemID == itemID
        }))) ?? []
        return rows.first(where: { belongsToCurrentUser($0.userId) })?.quantity ?? 0
    }

    func ownedItemQuantities() -> [String: Int] {
        let rows = (try? context.fetch(FetchDescriptor<OwnedItemRecord>())) ?? []
        var result: [String: Int] = [:]
        for row in rows where row.quantity > 0 && belongsToCurrentUser(row.userId) {
            let key = GachaEngine.canonicalPrizeID(row.itemID)
            result[key] = max(result[key] ?? 0, row.quantity)
        }
        return result
    }

    func bundleQuote(for item: ShopItem) -> ItemPricing.BundleQuote {
        let ownedIDs = Set(ownedItemQuantities().filter { $0.value > 0 }.keys)
        return ItemPricing.quoteBundle(
            bundle: item,
            catalog: items,
            ownedItemIDs: ownedIDs,
            isPro: isPro,
            balance: balance,
            currentOwned: self.quantity(of: item.id)
        )
    }

    func quote(for item: ShopItem, quantity: Int = 1) -> ItemPurchaseQuote {
        if item.kind == .bundle && !item.stackable && quantity == 1 {
            return bundleQuote(for: item).quote
        }
        return ItemPricing.quote(
            item: item,
            quantity: quantity,
            isPro: isPro,
            balance: balance,
            currentOwned: self.quantity(of: item.id)
        )
    }

    @discardableResult
    func purchase(item: ShopItem, quantity: Int = 1) async -> ItemPurchaseQuote {
        let quote = quote(for: item, quantity: quantity)
        guard quote.canPurchase else { return quote }
        let idempotencyKey = "item:\(item.id):\(UUID().uuidString)"
        if remote != nil {
            await flushRewards()
            do {
                let result = try await remotePurchaseItem(itemID: item.id, quantity: quantity, idempotencyKey: idempotencyKey)
                profile.fishBalance = reconciledBalance(remoteBalance: result.balance)
                if result.status == "purchased" {
                    setOwnedItemQuantity(item.id, quantity: result.quantity ?? (self.quantity(of: item.id) + quantity))
                    unpackBundleItemsIfNeeded(for: item, quantity: quantity)
                } else if result.status == "already_owned" {
                    setOwnedItemQuantity(item.id, quantity: max(1, self.quantity(of: item.id)))
                    unpackBundleItemsIfNeeded(for: item, quantity: 1)
                }
                try? context.save()
                try? await pullLedger()
                note()
                if result.status == "purchased" {
                    AnalyticsService.shared.track(
                        AnalyticsEventName.marketPurchaseItem,
                        properties: [
                            AnalyticsParamKey.itemID: item.id,
                            AnalyticsParamKey.itemKind: item.kind.rawValue,
                            AnalyticsParamKey.quantity: "\(quantity)",
                            AnalyticsParamKey.fishSpent: "\(result.paid ?? quote.totalPrice)"
                        ]
                    )
                }
                return ItemPurchaseQuote(
                    status: result.status,
                    unitPrice: quote.unitPrice,
                    totalPrice: result.paid ?? quote.totalPrice,
                    quantity: quantity,
                    acquiredVia: result.acquiredVia ?? quote.acquiredVia,
                    block: nil
                )
            } catch {
                let msg = error.localizedDescription.uppercased()
                if !Self.isNetworkUnreachableError(error) && !msg.contains("ITEM_NOT_FOUND") {
                    shopError = error.localizedDescription
                    return ItemPurchaseQuote(
                        status: "blocked",
                        unitPrice: quote.unitPrice,
                        totalPrice: quote.totalPrice,
                        quantity: quantity,
                        acquiredVia: quote.acquiredVia,
                        block: .unavailable
                    )
                }
            }
        }
        let synced = (remote == nil)
        let grant = FishGrant(
            delta: -quote.totalPrice,
            reasonType: "item_purchase",
            idempotencyKey: idempotencyKey,
            refID: "\(item.id):\(quantity)"
        )
        if quote.totalPrice > 0 || remote != nil {
            applyLocal(grant, remoteSynced: synced)
        }
        setOwnedItemQuantity(item.id, quantity: self.quantity(of: item.id) + quantity)
        unpackBundleItemsIfNeeded(for: item, quantity: quantity)
        try? context.save()
        note()
        AnalyticsService.shared.track(
            AnalyticsEventName.marketPurchaseItem,
            properties: [
                AnalyticsParamKey.itemID: item.id,
                AnalyticsParamKey.itemKind: item.kind.rawValue,
                AnalyticsParamKey.quantity: "\(quantity)",
                AnalyticsParamKey.fishSpent: "\(quote.totalPrice)"
            ]
        )
        return quote
    }

    private func unpackBundleItemsIfNeeded(for item: ShopItem, quantity: Int = 1) {
        guard item.kind == .bundle || item.id.hasPrefix("bundle_"),
              let meta = RoomBundleMetadata.decode(item.metadataJSON) else {
            return
        }
        let step = max(1, quantity)
        for childID in meta.itemIDs where !childID.isEmpty {
            let childDef = items.first(where: { $0.id == childID })
            if childDef?.stackable == true {
                setOwnedItemQuantity(childID, quantity: self.quantity(of: childID) + step)
            } else {
                setOwnedItemQuantity(childID, quantity: max(1, self.quantity(of: childID)))
            }
        }
    }

    func pullGacha(ownedFallbackIDs: Set<String> = []) async -> GachaPullResponseOutcome {
        let pullPrice = GachaEngine.effectivePullPrice(isPro: isPro)
        guard balance >= pullPrice else {
            return GachaPullResponseOutcome(draw: nil, insufficientFish: true)
        }
        let idempotencyKey = "gacha:\(UUID().uuidString)"
        if remote != nil {
            await flushRewards()
            do {
                let resp = try await remotePullGacha(idempotencyKey: idempotencyKey, useVoucher: false)
                return try await finalizeRemoteGachaPull(resp, viaVoucher: false)
            } catch {
                if !Self.isNetworkUnreachableError(error) {
                    let message = error.localizedDescription
                    shopError = message
                    let insufficient = message.uppercased().contains("INSUFFICIENT_FISH")
                    return GachaPullResponseOutcome(
                        draw: nil,
                        insufficientFish: insufficient,
                        errorMessage: message
                    )
                }
            }
        }

        let canonicalOwned = Set(ownedFallbackIDs.map(GachaEngine.canonicalPrizeID))
            .union(GachaLocalStore.ownedIDs(userID: currentUserId))
            .union(Set(ownedItemQuantities().keys))
        let pityBefore = GachaLocalStore.consecutiveDuplicates(userID: currentUserId)
        guard let draw = GachaEngine.draw(
            ownedIDs: canonicalOwned,
            consecutiveDuplicates: pityBefore,
            seed: UInt64.random(in: 1...UInt64.max)
        ) else {
            return GachaPullResponseOutcome(draw: nil)
        }
        let synced = remote == nil
        let pullGrant = FishGrant(
            delta: -pullPrice,
            reasonType: "gacha_pull",
            idempotencyKey: idempotencyKey,
            refID: GachaEngine.pullItemID
        )
        applyLocal(pullGrant, remoteSynced: synced)
        if draw.isDuplicate && draw.refundFish > 0 {
            GachaLocalStore.setConsecutiveDuplicates(pityBefore + 1, userID: currentUserId)
            let refundGrant = FishGrant(
                delta: draw.refundFish,
                reasonType: "gacha_refund",
                idempotencyKey: "\(idempotencyKey):refund",
                refID: draw.entry.id
            )
            applyLocal(refundGrant, remoteSynced: synced)
        } else {
            GachaLocalStore.setConsecutiveDuplicates(0, userID: currentUserId)
            GachaLocalStore.markOwned(draw.entry.id, userID: currentUserId)
            GachaLocalStore.grantRealInventory(for: draw.entry.id, commerce: self, includeConsumables: true)
        }
        try? context.save()
        note()
        AnalyticsService.shared.track(
            AnalyticsEventName.gachaPull,
            properties: [
                AnalyticsParamKey.prizeID: draw.entry.id,
                AnalyticsParamKey.rarity: draw.entry.rarity.rawValue,
                AnalyticsParamKey.isDuplicate: draw.isDuplicate ? "true" : "false",
                AnalyticsParamKey.viaVoucher: "false"
            ]
        )
        return GachaPullResponseOutcome(draw: draw)
    }

    func pullGachaUsingVoucher(ownedFallbackIDs: Set<String> = []) async -> GachaPullResponseOutcome {
        guard let voucher = items.first(where: { $0.id == "item_gacha_voucher" }),
              quantity(of: voucher.id) >= 1 else {
            return GachaPullResponseOutcome(draw: nil, insufficientFish: true)
        }
        let idempotencyKey = "gacha_voucher:\(UUID().uuidString)"
        if remote != nil {
            await flushRewards()
            do {
                let resp = try await remotePullGacha(idempotencyKey: idempotencyKey, useVoucher: true)
                setOwnedItemQuantity(voucher.id, quantity: max(0, self.quantity(of: voucher.id) - 1))
                return try await finalizeRemoteGachaPull(resp, viaVoucher: true)
            } catch {
                if !Self.isNetworkUnreachableError(error) {
                    let message = error.localizedDescription
                    shopError = message
                    let insufficient = message.uppercased().contains("INSUFFICIENT")
                    return GachaPullResponseOutcome(
                        draw: nil,
                        insufficientFish: insufficient,
                        errorMessage: message
                    )
                }
                // Network unreachable -> fall back cleanly to offline voucher draw + queued replay
            }
        }
        setOwnedItemQuantity(voucher.id, quantity: max(0, quantity(of: voucher.id) - 1))
        let canonicalOwned = Set(ownedFallbackIDs.map(GachaEngine.canonicalPrizeID))
            .union(GachaLocalStore.ownedIDs(userID: currentUserId))
            .union(Set(ownedItemQuantities().keys))
        let pityBefore = GachaLocalStore.consecutiveDuplicates(userID: currentUserId)
        guard let draw = GachaEngine.draw(
            ownedIDs: canonicalOwned,
            consecutiveDuplicates: pityBefore,
            seed: UInt64.random(in: 1...UInt64.max)
        ) else {
            return GachaPullResponseOutcome(draw: nil)
        }
        let synced = (remote == nil)
        if remote != nil {
            let pullGrant = FishGrant(
                delta: 0,
                reasonType: "gacha_voucher_pull",
                idempotencyKey: idempotencyKey,
                refID: voucher.id
            )
            applyLocal(pullGrant, remoteSynced: false)
        }
        if draw.isDuplicate && draw.refundFish > 0 {
            GachaLocalStore.setConsecutiveDuplicates(pityBefore + 1, userID: currentUserId)
            let refundGrant = FishGrant(
                delta: draw.refundFish,
                reasonType: "gacha_refund",
                idempotencyKey: "\(idempotencyKey):refund",
                refID: draw.entry.id
            )
            applyLocal(refundGrant, remoteSynced: synced)
        } else {
            GachaLocalStore.setConsecutiveDuplicates(0, userID: currentUserId)
            GachaLocalStore.markOwned(draw.entry.id, userID: currentUserId)
            GachaLocalStore.grantRealInventory(for: draw.entry.id, commerce: self, includeConsumables: true)
        }
        try? context.save()
        note()
        AnalyticsService.shared.track(
            AnalyticsEventName.gachaPull,
            properties: [
                AnalyticsParamKey.prizeID: draw.entry.id,
                AnalyticsParamKey.rarity: draw.entry.rarity.rawValue,
                AnalyticsParamKey.isDuplicate: draw.isDuplicate ? "true" : "false",
                AnalyticsParamKey.viaVoucher: "true"
            ]
        )
        return GachaPullResponseOutcome(draw: draw)
    }

    private func finalizeRemoteGachaPull(
        _ resp: GachaPullRPCResponse,
        viaVoucher: Bool
    ) async throws -> GachaPullResponseOutcome {
        let prizeID = GachaEngine.canonicalPrizeID(resp.itemID)
        let rarity = GachaRarity(rawValue: resp.rarity.lowercased()) ?? .common
        let entry = GachaEngine.entry(for: prizeID) ?? GachaPoolEntry(
            id: prizeID,
            assetKey: items.first(where: { $0.id == prizeID })?.assetKey ?? "stk_item_gacha_seal",
            titleKey: "progress.gacha.item.aurora_seal",
            rarity: rarity,
            weight: 10
        )
        let draw = GachaDrawResult(
            entry: entry,
            isDuplicate: resp.isDuplicate,
            refundFish: resp.refundFish,
            pityTriggered: resp.pityTriggered
        )
        profile.fishBalance = reconciledBalance(remoteBalance: resp.fishBalance)
        if let serverDups = resp.consecutiveDuplicates {
            GachaLocalStore.setConsecutiveDuplicates(serverDups, userID: currentUserId)
        } else {
            let nextDups = resp.isDuplicate ? (GachaLocalStore.consecutiveDuplicates(userID: currentUserId) + 1) : 0
            GachaLocalStore.setConsecutiveDuplicates(nextDups, userID: currentUserId)
        }
        GachaLocalStore.markOwned(prizeID, userID: currentUserId)
        GachaLocalStore.grantRealInventory(
            for: prizeID,
            commerce: self,
            includeConsumables: !resp.isDuplicate
        )
        try? context.save()
        try? await pullLedger()
        note()
        AnalyticsService.shared.track(
            AnalyticsEventName.gachaPull,
            properties: [
                AnalyticsParamKey.prizeID: draw.entry.id,
                AnalyticsParamKey.rarity: draw.entry.rarity.rawValue,
                AnalyticsParamKey.isDuplicate: draw.isDuplicate ? "true" : "false",
                AnalyticsParamKey.viaVoucher: viaVoucher ? "true" : "false"
            ]
        )
        return GachaPullResponseOutcome(draw: draw)
    }

    @discardableResult
    func claimProMonthlyPerks(monthKey: String) async -> Bool {
        guard isPro, !monthKey.isEmpty else { return false }
        if remote != nil {
            await flushRewards()
            do {
                let resp = try await remoteClaimProMonthlyPerks(
                    monthKey: monthKey,
                    idempotencyKey: "pro_perks:\(monthKey):\(UUID().uuidString)"
                )
                setOwnedItemQuantity(ProPerks.monthlyGiftItemID, quantity: self.quantity(of: ProPerks.monthlyGiftItemID) + 1)
                if resp.grantedFreeze == true {
                    let nextFreezes = min(StreakCalculator.maxOwnedFreezes, self.quantity(of: StreakCalculator.freezeItemID) + 1)
                    setOwnedItemQuantity(StreakCalculator.freezeItemID, quantity: nextFreezes)
                }
                try? context.save()
                note()
                return true
            } catch {
                // If StoreKit Pro is local-only or offline, grant local monthly perks without deducting fish
            }
        }
        setOwnedItemQuantity(ProPerks.monthlyGiftItemID, quantity: self.quantity(of: ProPerks.monthlyGiftItemID) + 1)
        let currentFreezes = self.quantity(of: StreakCalculator.freezeItemID)
        if currentFreezes < StreakCalculator.maxOwnedFreezes {
            setOwnedItemQuantity(StreakCalculator.freezeItemID, quantity: min(StreakCalculator.maxOwnedFreezes, currentFreezes + 1))
        }
        try? context.save()
        note()
        return true
    }

    @discardableResult
    func consume(item: ShopItem, quantity: Int = 1, context consumeContext: String = "") async -> Bool {
        let current = self.quantity(of: item.id)
        guard quantity >= 1, current >= quantity else { return false }
        setOwnedItemQuantity(item.id, quantity: current - quantity)
        try? context.save()
        note()
        if remote != nil {
            do {
                let remaining = try await remoteConsumeItem(
                    itemID: item.id,
                    quantity: quantity,
                    idempotencyKey: "consume:\(item.id):\(UUID().uuidString)",
                    refID: consumeContext
                )
                setOwnedItemQuantity(item.id, quantity: remaining)
                try? context.save()
                note()
            } catch {
                let msg = error.localizedDescription.uppercased()
                if !Self.isNetworkUnreachableError(error) && !msg.contains("ITEM_NOT_FOUND") {
                    shopError = error.localizedDescription
                }
            }
        }
        return true
    }

    @discardableResult
    func applyStreakFreeze(forDateKey dateKey: String) async -> Bool {
        let trimmed = dateKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let current = self.quantity(of: StreakCalculator.freezeItemID)
        guard current >= 1 else { return false }

        setOwnedItemQuantity(StreakCalculator.freezeItemID, quantity: current - 1)
        try? context.save()
        note()

        if remote != nil {
            do {
                let remaining = try await remoteApplyStreakFreeze(
                    dayKey: trimmed,
                    idempotencyKey: "freeze:\(currentUserId):\(trimmed)"
                )
                setOwnedItemQuantity(StreakCalculator.freezeItemID, quantity: remaining)
                try? context.save()
                note()
            } catch {
                if Self.isNetworkUnreachableError(error) {
                    return true
                }
                let message = error.localizedDescription
                shopError = message
                if message.uppercased().contains("INSUFFICIENT_ITEMS") {
                    setOwnedItemQuantity(StreakCalculator.freezeItemID, quantity: 0)
                } else {
                    setOwnedItemQuantity(StreakCalculator.freezeItemID, quantity: current)
                }
                try? context.save()
                note()
                return false
            }
        }
        return true
    }

    @discardableResult
    func claimReward(reason: String, ref: String, customAmount: Int? = nil) async -> FishGrant? {
        let today = DateKeys.day(Date(), timeZone: .current)
        let rows = (try? context.fetch(FetchDescriptor<FishLedgerRecord>(predicate: #Predicate {
            $0.reasonType == reason
        }))) ?? []
        let userRows = rows.filter { belongsToCurrentUser($0.userId) }
        let earnedToday = userRows
            .filter { DateKeys.day($0.createdAt, timeZone: .current) == today }
            .reduce(0) { $0 + max(0, $1.delta) }
        let isOneTimePerRef = (reason == "achievement" || reason == "mood_jar")
        let uidScope = currentUserId.isEmpty ? "" : "\(currentUserId):"
        let key: String
        if reason == "achievement" {
            key = "reward:\(uidScope)achievement:\(ref)"
        } else if reason == "mood_jar" {
            key = "reward:\(uidScope)mood_jar:\(ref)"
        } else {
            key = "reward:\(uidScope)\(reason):\(today):\(ref)"
        }
        let alreadyClaimed = ledgerRow(key) != nil
            || (isOneTimePerRef && !ref.isEmpty && userRows.contains { $0.refID == ref && $0.delta > 0 })

        let effectiveRules: RewardRules
        if let customAmount, customAmount > 0 {
            var copy = rewardRules.rules
            let existingCap = copy[reason]?.dailyCap ?? max(customAmount, 500)
            copy[reason] = RewardRule(amount: customAmount, dailyCap: max(existingCap, customAmount))
            effectiveRules = RewardRules(rules: copy)
        } else {
            effectiveRules = rewardRules
        }

        guard let grant = effectiveRules.decide(
            reason: reason,
            refID: ref,
            earnedTodayForReason: earnedToday,
            alreadyClaimed: alreadyClaimed,
            idempotencyKey: key
        ) else {
            return nil
        }
        applyLocal(grant, remoteSynced: remote == nil)
        do {
            try context.save()
            note()
        } catch {
            context.rollback()
            return nil
        }
        if remote != nil {
            await flushRewards()
        }
        return grant
    }

    func remainingJournalFishToday(now: Date = Date()) -> Int {
        let today = DateKeys.day(now, timeZone: .current)
        let dayReference = "day:\(today)"
        let journalReason = RewardCalculator.journalReason
        let rows = ((try? context.fetch(FetchDescriptor<FishLedgerRecord>(predicate: #Predicate {
            $0.refID == dayReference && $0.reasonType == journalReason
        }))) ?? []).filter { belongsToCurrentUser($0.userId) }
        let earned = rows.reduce(0) { $0 + max(0, $1.delta) }
        return max(0, rules.effectiveDailyCap(isPro: isPro) - earned)
    }

    func nextFullJournalRewardEstimate(now: Date = Date()) -> Int {
        let today = DateKeys.day(now, timeZone: .current)
        let dayReference = "day:\(today)"
        let journalReason = RewardCalculator.journalReason
        let rows = ((try? context.fetch(FetchDescriptor<FishLedgerRecord>(predicate: #Predicate {
            $0.refID == dayReference && $0.reasonType == journalReason
        }))) ?? []).filter { belongsToCurrentUser($0.userId) }
        let earned = rows.reduce(0) { $0 + max(0, $1.delta) }
        let fullCount = rows.filter { $0.idempotencyKey.hasPrefix("journal:") }.count
        let decision = RewardCalculator.decide(
            rules: rules,
            input: JournalRewardInput(
                dateKey: today,
                entryID: "preview",
                journalsRewardedToday: rows.count,
                fishEarnedFromJournalsToday: earned,
                alreadyClaimedForThisEntry: false,
                streakDays: 1,
                streakBonusAlreadyGranted: true,
                isPro: isPro,
                entryKind: .fullJournal,
                fullJournalsRewardedToday: fullCount
            )
        )
        return decision.totalFish
    }

    func reward(
        entryID: String,
        dateKey: String,
        streakDays: Int,
        alreadyClaimed: Bool,
        entryKind: JournalEntryKind = .fullJournal
    ) -> JournalRewardDecision {
        let dayReference = "day:\(dateKey)"
        let journalReason = RewardCalculator.journalReason
        let rows = ((try? context.fetch(FetchDescriptor<FishLedgerRecord>(predicate: #Predicate {
            $0.refID == dayReference && $0.reasonType == journalReason
        }))) ?? []).filter { belongsToCurrentUser($0.userId) }
        let fullKey = "journal:\(dateKey):\(entryID)"
        let checkInKey = "checkin:\(dateKey):\(entryID)"
        let keyClaimed = entryKind == .quickCheckIn
            ? (ledgerRow(checkInKey) != nil || ledgerRow(fullKey) != nil)
            : (ledgerRow(fullKey) != nil)
        let streakKey = "streak7:\(dateKey):\(streakDays)"
        let earned = rows.reduce(0) { $0 + $1.delta }
        let fullCount = rows.filter { $0.idempotencyKey.hasPrefix("journal:") }.count
        let decision = RewardCalculator.decide(
            rules: rules,
            input: JournalRewardInput(
                dateKey: dateKey,
                entryID: entryID,
                journalsRewardedToday: rows.count,
                fishEarnedFromJournalsToday: earned,
                alreadyClaimedForThisEntry: alreadyClaimed || keyClaimed,
                streakDays: streakDays,
                streakBonusAlreadyGranted: ledgerRow(streakKey) != nil,
                isPro: isPro,
                entryKind: entryKind,
                fullJournalsRewardedToday: fullCount
            )
        )
        let synced = remote == nil
        for grant in decision.grants {
            applyLocal(grant, remoteSynced: synced)
        }
        do {
            try context.save()
            note()
            return decision
        } catch {
            context.rollback()
            return JournalRewardDecision(grants: [])
        }
    }

    @discardableResult
    func purchase(_ pack: StickerPack) async -> PurchaseQuote {
        let quote = quote(for: pack)
        guard quote.canPurchase else { return quote }
        let idempotencyKey = "shop:\(pack.id):\(UUID().uuidString)"
        if remote != nil {
            await flushRewards()
            do {
                let result = try await remotePurchase(pack, idempotencyKey: idempotencyKey)
                profile.fishBalance = reconciledBalance(remoteBalance: result.balance)
                if result.status == "purchased" || result.status == "already_owned" {
                    rememberOwned(packID: pack.id, via: result.acquiredVia ?? result.status, paid: result.paid ?? 0)
                }
                try? context.save()
                try? await pullLedger()
                note()
                if result.status == "purchased" {
                    AnalyticsService.shared.track(
                        AnalyticsEventName.marketPurchasePack,
                        properties: [
                            AnalyticsParamKey.packID: pack.id,
                            AnalyticsParamKey.fishSpent: "\(result.paid ?? 0)",
                            AnalyticsParamKey.isPro: isPro ? "true" : "false"
                        ]
                    )
                }
                return PurchaseQuote(status: result.status, finalPrice: result.paid ?? 0, acquiredVia: result.acquiredVia ?? result.status, block: nil)
            } catch {
                let msg = error.localizedDescription.uppercased()
                if !Self.isNetworkUnreachableError(error) && !msg.contains("PACK_NOT_FOUND") {
                    shopError = error.localizedDescription
                    return PurchaseQuote(status: "blocked", finalPrice: quote.finalPrice, acquiredVia: quote.acquiredVia, block: .unavailable)
                }
            }
        }
        let grant = FishGrant(
            delta: -quote.finalPrice,
            reasonType: "shop_purchase",
            idempotencyKey: idempotencyKey,
            refID: pack.id
        )
        if quote.finalPrice > 0 || remote != nil {
            applyLocal(grant, remoteSynced: remote == nil)
        }
        rememberOwned(packID: pack.id, via: quote.acquiredVia, paid: quote.finalPrice)
        try? context.save()
        note()
        AnalyticsService.shared.track(
            AnalyticsEventName.marketPurchasePack,
            properties: [
                AnalyticsParamKey.packID: pack.id,
                AnalyticsParamKey.fishSpent: "\(quote.finalPrice)",
                AnalyticsParamKey.isPro: isPro ? "true" : "false"
            ]
        )
        return quote
    }

    func setLanguage(_ code: String) {
        profile.locale = code
        try? context.save()
        note()
    }

    func setAppleSub(_ sub: String) {
        profile.appleSub = sub
        try? context.save()
        note()
    }

    func linkApple(sub: String, identityToken: String?, nonce: String?, authorizationCode: String? = nil) async {
        guard let remote, let identityToken, !identityToken.isEmpty else {
            shopError = "Sign in with Apple requires a configured service."
            return
        }
        shopError = nil
        do {
            var payload: [String: String] = [
                "provider": "apple",
                "id_token": identityToken
            ]
            if let nonce, !nonce.isEmpty {
                payload["nonce"] = nonce
            }
            let body = try JSONSerialization.data(withJSONObject: payload)
            guard let tokenURL = resolved("auth/v1/token?grant_type=id_token") else {
                throw URLError(.badURL)
            }
            var authRequest = URLRequest(url: tokenURL)
            authRequest.httpMethod = "POST"
            authRequest.httpBody = body
            authRequest.timeoutInterval = 12
            authRequest.assumesHTTP3Capable = false
            authRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            authRequest.setValue(remote.anonKey, forHTTPHeaderField: "apikey")
            authRequest.setValue("Bearer \(remote.anonKey)", forHTTPHeaderField: "Authorization")

            let (authData, authResp) = try await Self.performNetworkData(for: authRequest, idempotent: false)
            try throwIfNeeded(data: authData, response: authResp)
            let session = try JSONDecoder().decode(AuthSession.self, from: authData)

            let wasAnonymousSession = profile.appleSub.isEmpty
            let previousUID = currentUserId
            let previousAccessToken = accessToken
            if wasAnonymousSession && !previousUID.isEmpty && previousUID != session.user.id {
                migrateUnsyncedPositiveGrants(from: previousUID, to: session.user.id)
                UserDefaults.standard.set(session.user.id, forKey: Self.lastRemoteUserDefaultsKey)
            }
            saveSession(session)

            if wasAnonymousSession,
               !previousAccessToken.isEmpty,
               !previousUID.isEmpty,
               previousUID != session.user.id {
                await linkAnonymousAccountRemote(previousAccessToken: previousAccessToken, aliasUID: previousUID)
            }

            if let code = authorizationCode?.trimmingCharacters(in: .whitespacesAndNewlines), !code.isEmpty {
                await storeAppleAuthorizationCodeRemote(code)
            }

            let patch = try JSONSerialization.data(withJSONObject: ["apple_sub": sub])
            let (patchData, patchHTTP) = try await sendAuthorizedRequest(
                path: "rest/v1/user_profiles?id=eq.\(profile.revenuecatAppUserId)",
                method: "PATCH",
                body: patch,
                headers: ["Prefer": "return=minimal"],
                idempotent: true
            )
            if !(200..<300).contains(patchHTTP.statusCode) {
                let rawMessage = String(data: patchData, encoding: .utf8) ?? ""
                if patchHTTP.statusCode != 409 && !rawMessage.contains("23505") {
                    try throwIfNeeded(data: patchData, response: patchHTTP)
                }
            }
            setAppleSub(sub)
            await refreshRemote()
        } catch {
            shopError = error.localizedDescription
        }
    }

    @discardableResult
    func deleteCloudAccount(appleAuthorizationCode: String? = nil) async -> Bool {
        shopError = nil
        let previousUID = currentUserId
        if remote != nil {
            do {
                var bodyObj: [String: Any] = ["confirm": true]
                if let code = appleAuthorizationCode?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !code.isEmpty {
                    bodyObj["apple_authorization_code"] = code
                }
                let payload = try JSONSerialization.data(withJSONObject: bodyObj)
                let (data, http) = try await sendAuthorizedRequest(
                    path: "functions/v1/delete-account",
                    method: "POST",
                    body: payload,
                    idempotent: false
                )
                try throwIfNeeded(data: data, response: http)
            } catch {
                shopError = error.localizedDescription
                return false
            }
        }

        activeFlushTask?.cancel()
        activeFlushTask = nil
        sessionTask?.cancel()
        sessionTask = nil

        KeychainTokenStore.clear()
        UserDefaults.standard.removeObject(forKey: Self.lastRemoteUserDefaultsKey)
        if !previousUID.isEmpty {
            UserDefaults.standard.removeObject(forKey: "peel.starterPack.claimed.\(previousUID)")
            UserDefaults.standard.removeObject(forKey: "peel.penguin.returnGiftClaimedDay.\(previousUID)")
            UserDefaults.standard.removeObject(forKey: "peel.penguin.lastClaimedGiftLevel.\(previousUID)")
            UserDefaults.standard.removeObject(forKey: Self.linkedAliasesDefaultsKey(for: previousUID))
        }
        linkedAliasUserIds = []

        hasActiveStoreKitEntitlement = false
        storeKitIsLifetime = false
        storeKitExpiresAt = nil
        storeKitProductID = nil
        storeKitSignedJWS = nil

        let ledgerRows = (try? context.fetch(FetchDescriptor<FishLedgerRecord>())) ?? []
        for row in ledgerRows { context.delete(row) }
        let itemRows = (try? context.fetch(FetchDescriptor<OwnedItemRecord>())) ?? []
        for row in itemRows { context.delete(row) }
        let packRows = (try? context.fetch(FetchDescriptor<OwnedPackRecord>())) ?? []
        for row in packRows { context.delete(row) }

        let preservedLocale = profile.locale
        profile.revenuecatAppUserId = UUID().uuidString
        profile.appleSub = ""
        profile.displayCode = DisplayCode.make()
        profile.isProFlag = false
        profile.proSource = "none"
        profile.proExpiresAt = nil
        profile.fishBalance = 0
        profile.locale = preservedLocale
        profile.welcomeGranted = false
        profile.penguinStateJSON = "{}"

        grantWelcomeIfNeeded()
        claimFreePacks()
        try? context.save()
        note()
        AnalyticsService.shared.syncUserID(profile.revenuecatAppUserId)
        return true
    }

    private func migrateUnsyncedPositiveGrants(from oldUID: String, to newUID: String) {
        let pending = (try? context.fetch(FetchDescriptor<FishLedgerRecord>(
            predicate: #Predicate { !$0.remoteSynced }
        ))) ?? []
        for row in pending where (row.userId.isEmpty || row.userId == oldUID) {
            if row.delta > 0 && row.reasonType != RewardCalculator.welcomeReason && row.reasonType != "welcome_gift" {
                row.userId = newUID
            } else {
                context.delete(row)
            }
        }
    }

    func verifyAndApplyStoreKit(
        active: Bool,
        expires: Date?,
        lifetime: Bool,
        productID: String? = nil,
        isAuthoritativeFullSync: Bool = false,
        signedTransactionJWS: String? = nil
    ) async -> Bool {
        if remote != nil {
            let outcome = await syncClientProStatusRemote(
                productID: productID,
                signedTransactionJWS: signedTransactionJWS
            )
            switch outcome {
            case .verified(let serverActive):
                hasActiveStoreKitEntitlement = serverActive
                storeKitIsLifetime = lifetime && serverActive
                storeKitExpiresAt = lifetime ? nil : expires
                storeKitProductID = serverActive ? productID : nil
                storeKitSignedJWS = serverActive ? signedTransactionJWS : nil
                if !serverActive {
                    revokeLocalStorePro()
                }
                return serverActive
            case .rejected:
                hasActiveStoreKitEntitlement = false
                storeKitIsLifetime = false
                storeKitExpiresAt = nil
                storeKitProductID = nil
                storeKitSignedJWS = nil
                revokeLocalStorePro()
                return false
            case .offline:
                return false
            }
        }

        applyStoreKit(
            active: active,
            expires: expires,
            lifetime: lifetime,
            productID: productID,
            isAuthoritativeFullSync: isAuthoritativeFullSync,
            signedTransactionJWS: signedTransactionJWS
        )
        return active
    }

    private func revokeLocalStorePro() {
        let source = profile.proSource.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if source != "admin_grant" {
            profile.isProFlag = false
            profile.proSource = "none"
            profile.proExpiresAt = nil
            try? context.save()
            note()
        }
    }

    func applyStoreKit(
        active: Bool,
        expires: Date?,
        lifetime: Bool,
        productID: String? = nil,
        isAuthoritativeFullSync: Bool = false,
        signedTransactionJWS: String? = nil
    ) {
        let now = Date()
        let effectiveActive = active && (lifetime || (expires.map { $0 > now } ?? true))
        hasActiveStoreKitEntitlement = effectiveActive
        storeKitIsLifetime = lifetime && effectiveActive
        storeKitExpiresAt = lifetime ? nil : expires
        storeKitProductID = productID
        storeKitSignedJWS = signedTransactionJWS

        if effectiveActive {
            let alreadyLifetime = !isAuthoritativeFullSync
                && profile.proSource == "lifetime"
                && profile.isProFlag
                && profile.proExpiresAt == nil
            let adminGrantOutlives: Bool
            if profile.proSource == "admin_grant" && profile.isProFlag {
                if let existingExp = profile.proExpiresAt {
                    adminGrantOutlives = expires.map { existingExp > max(now, $0) } ?? false
                } else {
                    adminGrantOutlives = true
                }
            } else {
                adminGrantOutlives = false
            }

            profile.isProFlag = true
            if alreadyLifetime || lifetime {
                profile.proSource = "lifetime"
                profile.proExpiresAt = nil
            } else if adminGrantOutlives {
                profile.proSource = "admin_grant"
            } else {
                profile.proSource = "subscription"
                profile.proExpiresAt = expires
            }
        } else {
            let protectedAdmin = profile.proSource == "admin_grant"
                && profile.isProFlag
                && (profile.proExpiresAt.map { $0 > now } ?? true)
            let protectedLifetime = !isAuthoritativeFullSync
                && profile.proSource == "lifetime"
                && profile.isProFlag
                && profile.proExpiresAt == nil
            if !protectedAdmin && !protectedLifetime {
                profile.isProFlag = false
                profile.proSource = "none"
                profile.proExpiresAt = expires
            }
        }
        try? context.save()
        note()

        if remote != nil {
            Task { @MainActor in
                await syncClientProStatusRemote(
                    productID: productID,
                    signedTransactionJWS: signedTransactionJWS
                )
            }
        }
    }

    func handleNoActiveStoreKitEntitlement() {
        hasActiveStoreKitEntitlement = false
        storeKitIsLifetime = false
        storeKitExpiresAt = nil
        storeKitProductID = nil
        storeKitSignedJWS = nil
        let source = profile.proSource.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard source == "subscription" || source == "lifetime" else { return }
        profile.isProFlag = false
        profile.proSource = "none"
        profile.proExpiresAt = nil
        try? context.save()
        note()

        if remote != nil {
            Task { @MainActor in
                await syncClientProStatusRemote(
                    productID: nil, signedTransactionJWS: nil
                )
            }
        }
    }

    private enum RemoteVerifyOutcome {
        case verified(active: Bool)
        case rejected
        case offline
    }

    @discardableResult
    private func syncClientProStatusRemote(
        productID: String?,
        signedTransactionJWS: String?
    ) async -> RemoteVerifyOutcome {
        guard remote != nil else { return .offline }
        var bodyObj: [String: Any] = ["platform": "ios"]
        if let productID, !productID.isEmpty {
            bodyObj["product_id"] = productID
        }
        if let signedTransactionJWS, !signedTransactionJWS.isEmpty {
            bodyObj["signed_transaction_jws"] = signedTransactionJWS
        }

        guard let payload = try? JSONSerialization.data(withJSONObject: bodyObj) else { return .rejected }
        do {
            let (data, http) = try await sendAuthorizedRequest(
                path: "functions/v1/verify-pro-receipt",
                method: "POST",
                body: payload,
                idempotent: true
            )
            if (200..<300).contains(http.statusCode) {
                let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                let serverActive = (parsed?["active"] as? Bool) ?? true
                try? await pullProfile()
                note()
                return .verified(active: serverActive)
            }
            if [401, 403, 409, 422].contains(http.statusCode) {
                return .rejected
            }
            return .offline
        } catch {
            return .offline
        }
    }

    func refreshRemote() async {
        guard remote != nil, !isLoadingShop else { return }
        isLoadingShop = true
        shopError = nil
        defer { isLoadingShop = false }
        do {
            try await ensureSession()
            await pullLinkedAccountAliases()
            if hasActiveStoreKitEntitlement {
                await syncClientProStatusRemote(
                    productID: storeKitProductID,
                    signedTransactionJWS: storeKitSignedJWS
                )
            }
            try await pullRules()
            try await pullCatalog()
            try? await pullShopItems()
            await flushRewards()
            try await pullProfile()
            try await pullInventory()
            try await pullLedger()
        } catch {
            shopError = error.localizedDescription
        }
        note()
    }

    private func linkAnonymousAccountRemote(previousAccessToken: String, aliasUID: String) async {
        guard remote != nil else { return }
        let bodyObj: [String: Any] = [
            "platform": "ios",
            "action": "link_anonymous",
            "previous_access_token": previousAccessToken
        ]
        guard let payload = try? JSONSerialization.data(withJSONObject: bodyObj) else { return }
        if let (_, http) = try? await sendAuthorizedRequest(
            path: "functions/v1/verify-pro-receipt",
            method: "POST",
            body: payload,
            idempotent: true
        ), (200..<300).contains(http.statusCode) {
            if let uuid = UUID(uuidString: aliasUID) {
                linkedAliasUserIds.insert(uuid)
                saveCachedLinkedAliases()
            }
        }
    }

    private func storeAppleAuthorizationCodeRemote(_ authorizationCode: String) async {
        guard remote != nil else { return }
        guard let payload = try? JSONSerialization.data(withJSONObject: ["authorization_code": authorizationCode]) else {
            return
        }
        _ = try? await sendAuthorizedRequest(
            path: "functions/v1/store-apple-token",
            method: "POST",
            body: payload,
            idempotent: false
        )
    }

    enum LevelGiftClaimOutcome {
        case granted(delta: Int, balance: Int)
        case alreadyClaimed(balance: Int)
        case rejected
        case offline
    }

    func claimPenguinLevelGiftRemote(
        level: Int,
        doubled: Bool,
        idempotencyKey: String
    ) async -> LevelGiftClaimOutcome {
        guard remote != nil else { return .offline }
        do {
            let resp = try await remoteClaimPenguinLevelGift(
                level: level,
                doubled: doubled,
                idempotencyKey: idempotencyKey
            )
            let reconciled = reconciledBalance(remoteBalance: resp.fishBalance)
            if resp.status == "already_claimed" || resp.status == "replay" {
                return .alreadyClaimed(balance: reconciled)
            }
            return .granted(delta: resp.delta, balance: reconciled)
        } catch {
            if Self.isNetworkUnreachableError(error) {
                return .offline
            }
            if Self.isTerminalClientError(error) {
                return .rejected
            }
            return .offline
        }
    }

    @discardableResult
    func reportInappropriateAd(
        networkName: String?,
        placementId: String?,
        adFormat: String?,
        details: String?
    ) async -> Bool {
        guard remote != nil else { return false }
        var body: [String: Any] = [
            "p_platform": "ios",
            "p_reason": "inappropriate_ad"
        ]
        if let net = networkName?.trimmingCharacters(in: .whitespacesAndNewlines), !net.isEmpty {
            body["p_network_name"] = String(net.prefix(64))
        }
        if let pid = placementId?.trimmingCharacters(in: .whitespacesAndNewlines), !pid.isEmpty {
            body["p_placement_id"] = String(pid.prefix(64))
        }
        if let fmt = adFormat?.trimmingCharacters(in: .whitespacesAndNewlines), !fmt.isEmpty {
            body["p_ad_format"] = String(fmt.prefix(32))
        }
        if let det = details?.trimmingCharacters(in: .whitespacesAndNewlines), !det.isEmpty {
            body["p_details"] = String(det.prefix(500))
        }
        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !version.isEmpty {
            body["p_app_version"] = version
        }
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return false }
        do {
            let (_, http) = try await sendAuthorizedRequest(
                path: "rest/v1/rpc/report_inappropriate_ad",
                method: "POST",
                body: payload,
                idempotent: false
            )
            return (200..<300).contains(http.statusCode)
        } catch {
            return false
        }
    }

    private func pullLinkedAccountAliases() async {
        guard remote != nil else { return }
        struct AliasRow: Decodable {
            let aliasUserId: String
            enum CodingKeys: String, CodingKey { case aliasUserId = "alias_user_id" }
        }
        guard let (data, http) = try? await sendAuthorizedRequest(
            path: "rest/v1/user_linked_account_aliases?select=alias_user_id",
            idempotent: true
        ), (200..<300).contains(http.statusCode),
              let rows = try? JSONDecoder().decode([AliasRow].self, from: data) else {
            return
        }
        linkedAliasUserIds = Set(rows.compactMap { UUID(uuidString: $0.aliasUserId) })
        saveCachedLinkedAliases()
    }

    func flushRewards() async {
        guard remote != nil else { return }
        while let existingTask = activeFlushTask {
            await existingTask.value
        }
        let task = Task { @MainActor in
            await performFlushPass()
        }
        activeFlushTask = task
        await task.value
        if activeFlushTask == task {
            activeFlushTask = nil
        }
    }

    private func performFlushPass() async {
        guard remote != nil else { return }
        let allPending = ((try? context.fetch(FetchDescriptor<FishLedgerRecord>(
            predicate: #Predicate { !$0.remoteSynced },
            sortBy: [SortDescriptor(\.createdAt)]
        ))) ?? []).filter { belongsToCurrentUser($0.userId) }

        guard !allPending.isEmpty else { return }

        // Welcome fish is granted server-side by handle_new_user on signup; never replay via claim_reward
        for row in allPending where row.reasonType == RewardCalculator.welcomeReason || row.reasonType == "welcome_gift" {
            if row.idempotencyKey == "onboarding:welcome_fish" {
                context.delete(row)
            } else {
                row.remoteSynced = true
            }
        }

        let journalPending = allPending.filter {
            !$0.remoteSynced && (
                $0.reasonType == RewardCalculator.journalReason || $0.reasonType == RewardCalculator.streakReason
            )
        }
        var seenEntries = Set<String>()
        for row in journalPending where row.reasonType == RewardCalculator.journalReason {
            let parts = row.idempotencyKey.split(separator: ":", maxSplits: 2).map(String.init)
            guard parts.count == 3 else { continue }
            let kind: JournalEntryKind = parts[0] == "checkin" ? .quickCheckIn : .fullJournal
            let dateKey = parts[1]
            let entryID = parts[2]
            let dedupKey = "\(parts[0]):\(entryID)"
            if seenEntries.contains(dedupKey) { continue }
            seenEntries.insert(dedupKey)
            let streakRow = journalPending.first {
                $0.reasonType == RewardCalculator.streakReason && $0.idempotencyKey.hasPrefix("streak7:\(dateKey):")
            }
            let streakDays = streakRow.flatMap { Int($0.idempotencyKey.split(separator: ":").last.map(String.init) ?? "") } ?? 0
            do {
                let balance = try await remoteClaim(
                    dateKey: dateKey,
                    entryID: entryID,
                    streakDays: streakDays,
                    entryKind: kind
                )
                row.remoteSynced = true
                streakRow?.remoteSynced = true
                profile.fishBalance = reconciledBalance(remoteBalance: balance)
            } catch {
                if Self.isTerminalClientError(error) {
                    context.delete(row)
                    if let streakRow {
                        context.delete(streakRow)
                    }
                } else {
                    let msg = error.localizedDescription.uppercased()
                    if !Self.isNetworkUnreachableError(error) && !msg.contains("ITEM_NOT_FOUND") {
                        shopError = error.localizedDescription
                    }
                }
            }
        }

        // Flush standalone unsynced streak_bonus rows that have no paired unsynced journal row
        for streakRow in journalPending where !streakRow.remoteSynced && streakRow.reasonType == RewardCalculator.streakReason {
            let parts = streakRow.idempotencyKey.split(separator: ":").map(String.init)
            guard parts.count >= 3, let streakDays = Int(parts[2]), streakDays > 0 else {
                context.delete(streakRow)
                continue
            }
            let dateKey = parts[1]
            let entryRef = streakRow.refID.isEmpty ? "streak_\(dateKey)_\(streakDays)" : streakRow.refID
            do {
                let balance = try await remoteClaim(dateKey: dateKey, entryID: entryRef, streakDays: streakDays)
                streakRow.remoteSynced = true
                profile.fishBalance = reconciledBalance(remoteBalance: balance)
            } catch {
                if Self.isTerminalClientError(error) {
                    context.delete(streakRow)
                } else if !Self.isNetworkUnreachableError(error) {
                    shopError = error.localizedDescription
                }
            }
        }

        // Flush offline item purchases (delta <= 0, including free offline claims)
        let offlineItemPurchases = allPending.filter {
            !$0.remoteSynced && $0.reasonType == "item_purchase"
        }
        for row in offlineItemPurchases {
            let refParts = row.refID.split(separator: ":", maxSplits: 1).map(String.init)
            let itemID = refParts.first ?? row.refID
            let qty = refParts.count > 1 ? max(1, Int(refParts[1]) ?? 1) : 1
            guard !itemID.isEmpty else {
                context.delete(row)
                continue
            }
            do {
                let result = try await remotePurchaseItem(
                    itemID: itemID,
                    quantity: qty,
                    idempotencyKey: row.idempotencyKey
                )
                row.remoteSynced = true
                if let remoteQty = result.quantity {
                    setOwnedItemQuantity(itemID, quantity: max(remoteQty, self.quantity(of: itemID)))
                }
                profile.fishBalance = reconciledBalance(remoteBalance: result.balance)
            } catch {
                if Self.isTerminalClientError(error) {
                    context.delete(row)
                } else if !Self.isNetworkUnreachableError(error) {
                    shopError = error.localizedDescription
                }
            }
        }

        // Flush offline sticker pack purchases (delta <= 0, including free offline claims)
        let offlinePackPurchases = allPending.filter {
            !$0.remoteSynced && $0.reasonType == "shop_purchase"
        }
        for row in offlinePackPurchases {
            guard !row.refID.isEmpty else {
                context.delete(row)
                continue
            }
            do {
                let result = try await remotePurchase(packID: row.refID, idempotencyKey: row.idempotencyKey)
                row.remoteSynced = true
                if result.status == "purchased" || result.status == "already_owned" {
                    rememberOwned(packID: row.refID, via: result.acquiredVia ?? result.status, paid: result.paid ?? 0)
                }
                profile.fishBalance = reconciledBalance(remoteBalance: result.balance)
            } catch {
                if Self.isTerminalClientError(error) {
                    context.delete(row)
                } else if !Self.isNetworkUnreachableError(error) {
                    shopError = error.localizedDescription
                }
            }
        }

        // Flush offline gacha pulls (both fish-paid and voucher-paid)
        let offlineGachaPulls = allPending.filter {
            !$0.remoteSynced && (
                ($0.reasonType == "gacha_pull" && $0.delta < 0) || $0.reasonType == "gacha_voucher_pull"
            )
        }
        for pullRow in offlineGachaPulls {
            let useVoucher = (pullRow.reasonType == "gacha_voucher_pull")
            let refundKey = "\(pullRow.idempotencyKey):refund"
            let pairedRefund = allPending.first {
                !$0.remoteSynced && $0.reasonType == "gacha_refund" && $0.idempotencyKey == refundKey
            }
            do {
                let resp = try await remotePullGacha(idempotencyKey: pullRow.idempotencyKey, useVoucher: useVoucher)
                pullRow.remoteSynced = true
                if resp.status == "replay" {
                    pairedRefund?.remoteSynced = true
                } else if resp.isDuplicate && resp.refundFish > 0 {
                    if let pairedRefund {
                        pairedRefund.delta = resp.refundFish
                        pairedRefund.remoteSynced = true
                    }
                } else {
                    if let pairedRefund {
                        context.delete(pairedRefund)
                    }
                    let prizeID = GachaEngine.canonicalPrizeID(resp.itemID)
                    if !prizeID.isEmpty {
                        GachaLocalStore.markOwned(prizeID)
                        GachaLocalStore.grantRealInventory(for: prizeID, commerce: self, includeConsumables: true)
                    }
                }
                profile.fishBalance = reconciledBalance(remoteBalance: resp.fishBalance)
            } catch {
                let message = error.localizedDescription
                if message.uppercased().contains("INSUFFICIENT") || Self.isTerminalClientError(error) {
                    context.delete(pullRow)
                    if let pairedRefund {
                        context.delete(pairedRefund)
                    }
                } else if !Self.isNetworkUnreachableError(error) {
                    shopError = message
                }
            }
        }

        // Orphaned local gacha_refund rows (excluding voucher refunds that still have an unsynced parent)
        for orphanRefund in allPending where !orphanRefund.remoteSynced && orphanRefund.reasonType == "gacha_refund" {
            let parentKey = orphanRefund.idempotencyKey.hasSuffix(":refund")
                ? String(orphanRefund.idempotencyKey.dropLast(":refund".count))
                : ""
            let hasUnsyncedParent = !parentKey.isEmpty && allPending.contains {
                !$0.remoteSynced
                    && ($0.reasonType == "gacha_pull" || $0.reasonType == "gacha_voucher_pull")
                    && $0.idempotencyKey == parentKey
            }
            if !hasUnsyncedParent {
                context.delete(orphanRefund)
            }
        }

        let genericPending = allPending.filter {
            !$0.remoteSynced
                && $0.reasonType != RewardCalculator.journalReason
                && $0.reasonType != RewardCalculator.streakReason
                && $0.reasonType != RewardCalculator.welcomeReason
                && $0.reasonType != "welcome_gift"
                && $0.reasonType != "item_purchase"
                && $0.reasonType != "shop_purchase"
                && $0.reasonType != "gacha_pull"
                && $0.reasonType != "gacha_voucher_pull"
                && $0.reasonType != "gacha_refund"
                && $0.delta > 0
        }
        for row in genericPending {
            let mappedReason = Self.canonicalRewardReason(row.reasonType)
            let effectiveKey = row.idempotencyKey.count >= 4
                ? row.idempotencyKey
                : "reward:\(mappedReason):\(row.refID.isEmpty ? UUID().uuidString : row.refID)"
            do {
                let balance: Int
                if (mappedReason == "penguin_level_gift" || mappedReason == "penguin_level_gift_double"),
                   row.refID.hasPrefix("lv_"),
                   let levelNum = Int(row.refID.dropFirst(3)),
                   levelNum >= 2 {
                    await savePenguinStateRemote(profile.penguinStateJSON)
                    let resp = try await remoteClaimPenguinLevelGift(
                        level: levelNum,
                        doubled: mappedReason == "penguin_level_gift_double",
                        idempotencyKey: effectiveKey
                    )
                    balance = resp.fishBalance
                } else {
                    balance = try await remoteClaimReward(
                        reason: mappedReason,
                        refID: row.refID,
                        idempotencyKey: effectiveKey
                    )
                }
                row.remoteSynced = true
                profile.fishBalance = reconciledBalance(remoteBalance: balance)
            } catch {
                if Self.isTerminalClientError(error) {
                    context.delete(row)
                } else {
                    let msg = error.localizedDescription.uppercased()
                    if !Self.isNetworkUnreachableError(error) && !msg.contains("ITEM_NOT_FOUND") {
                        shopError = error.localizedDescription
                    }
                }
            }
        }
        try? context.save()
        note()
    }

    private static func canonicalRewardReason(_ raw: String) -> String {
        switch raw {
        case "adventure_reward": return "adventure_return"
        default: return raw
        }
    }

    private func unsyncedLocalDelta() -> Int {
        let pending = (try? context.fetch(FetchDescriptor<FishLedgerRecord>(
            predicate: #Predicate { !$0.remoteSynced }
        ))) ?? []
        return pending
            .filter {
                belongsToCurrentUser($0.userId)
                    && $0.reasonType != RewardCalculator.welcomeReason
                    && $0.reasonType != "welcome_gift"
            }
            .reduce(0) { $0 + $1.delta }
    }

    private func reconciledBalance(remoteBalance: Int) -> Int {
        max(0, remoteBalance + unsyncedLocalDelta())
    }

    private func grantWelcomeIfNeeded() {
        guard !profile.welcomeGranted else { return }
        let key = remote == nil ? "welcome:\(profile.revenuecatAppUserId)" : "welcome:local"
        let grant = FishGrant(
            delta: max(0, rules.welcomeBonusFish),
            reasonType: RewardCalculator.welcomeReason,
            idempotencyKey: key,
            refID: "welcome"
        )
        applyLocal(grant, remoteSynced: true)
        profile.welcomeGranted = true
    }

    private func claimFreePacks() {
        let owned = ownedPackIDs()
        for pack in catalog where pack.regularPriceFish == 0 && !pack.isProExclusive && pack.status == "published" && !owned.contains(pack.id) {
            rememberOwned(packID: pack.id, via: "free_claim", paid: 0)
        }
    }

    private func rememberOwned(packID: String, via: String, paid: Int) {
        guard !ownedPackIDs().contains(packID) else { return }
        context.insert(OwnedPackRecord(packID: packID, acquiredVia: via, paidFish: paid, userId: currentUserId))
    }

    static let starterPackOutfitID = "outfit_head_beret"
    static let starterPackVoucherID = "item_gacha_voucher"
    static let starterPackBonusFish = 150

    var isStarterPackClaimed: Bool {
        UserDefaults.standard.bool(forKey: "peel.starterPack.claimed.\(currentUserId)")
    }

    var activeStoreProductID: String? {
        storeKitProductID
    }

    @discardableResult
    func verifyAndGrantStarterPack(signedTransactionJWS: String) async -> Bool {
        if remote != nil {
            guard !signedTransactionJWS.isEmpty else { return false }
            let outcome = await syncClientProStatusRemote(
                productID: "peelpage.pack.starter",
                signedTransactionJWS: signedTransactionJWS
            )
            if case .verified(let active) = outcome, active {
                try? await pullProfile()
                try? await pullInventory()
                UserDefaults.standard.set(true, forKey: "peel.starterPack.claimed.\(currentUserId)")
                note()
                return true
            }
            return false
        }
        return grantStarterPackIfNeeded()
    }

    @discardableResult
    func grantStarterPackIfNeeded() -> Bool {
        // Offline-only fallback when no remote backend is configured.
        guard remote == nil else { return false }
        let key = "peel.starterPack.claimed.\(currentUserId)"
        guard !UserDefaults.standard.bool(forKey: key) else { return false }
        let grant = FishGrant(
            delta: Self.starterPackBonusFish,
            reasonType: "starter_pack",
            idempotencyKey: "starter_pack:\(currentUserId)",
            refID: "peelpage.pack.starter"
        )
        applyLocal(grant, remoteSynced: true)
        setOwnedItemQuantity(Self.starterPackOutfitID, quantity: max(1, quantity(of: Self.starterPackOutfitID)))
        setOwnedItemQuantity(Self.starterPackVoucherID, quantity: quantity(of: Self.starterPackVoucherID) + 1)
        UserDefaults.standard.set(true, forKey: key)
        try? context.save()
        note()
        return true
    }

    func setOwnedItemQuantity(_ itemID: String, quantity: Int) {
        let canonicalID = GachaEngine.canonicalPrizeID(itemID)
        let clamped = max(0, quantity)
        let existing = ((try? context.fetch(FetchDescriptor<OwnedItemRecord>(predicate: #Predicate {
            $0.itemID == canonicalID
        }))) ?? []).filter { belongsToCurrentUser($0.userId) }
        if let row = existing.first {
            row.userId = currentUserId
            row.quantity = clamped
            row.updatedAt = Date()
        } else if clamped > 0 {
            context.insert(OwnedItemRecord(itemID: canonicalID, quantity: clamped, userId: currentUserId))
        }
    }

    func savePenguinStateRemote(_ json: String) async {
        guard remote != nil else { return }
        do {
            guard let jsonData = json.data(using: .utf8),
                  let stateObj = try? JSONSerialization.jsonObject(with: jsonData) else { return }
            let payload = try JSONSerialization.data(withJSONObject: ["p_state": stateObj])
            let (data, http) = try await sendAuthorizedRequest(
                path: "rest/v1/rpc/save_penguin_state",
                method: "POST",
                body: payload,
                idempotent: true
            )
            try throwIfNeeded(data: data, response: http)
        } catch {
            shopError = error.localizedDescription
        }
    }

    private func applyLocal(_ grant: FishGrant, remoteSynced: Bool) {
        guard ledgerRow(grant.idempotencyKey) == nil else { return }
        let next = profile.fishBalance + grant.delta
        guard next >= 0 else { return }
        profile.fishBalance = next
        context.insert(FishLedgerRecord(grant: grant, balanceAfter: next, remoteSynced: remoteSynced, userId: currentUserId))
    }

    private func ledgerRow(_ key: String) -> FishLedgerRecord? {
        let rows = (try? context.fetch(FetchDescriptor<FishLedgerRecord>(predicate: #Predicate {
            $0.idempotencyKey == key
        }))) ?? []
        return rows.first { belongsToCurrentUser($0.userId) }
    }

    func ensureAuthenticatedSession() async throws {
        try await ensureSession()
    }

    func applyAnnouncementGiftResult(fishBalance: Int?, giftItemID: String?) {
        if let fishBalance {
            profile.fishBalance = reconciledBalance(remoteBalance: fishBalance)
        }
        if let giftItemID, !giftItemID.isEmpty {
            setOwnedItemQuantity(giftItemID, quantity: self.quantity(of: giftItemID) + 1)
        }
        try? context.save()
        note()
    }

    func billingAccountToken() async throws -> UUID {
        if remote != nil { try await ensureSession() }
        guard let id = UUID(uuidString: currentUserId) else { throw URLError(.userAuthenticationRequired) }
        return id
    }

    private func ensureSession() async throws {
        if let sessionTask { return try await sessionTask.value }
        let task = Task { try await openSession(forceRefresh: false) }
        sessionTask = task
        defer { sessionTask = nil }
        try await task.value
    }

    func forceRefreshAuthenticatedSession() async throws {
        if let sessionTask { _ = try? await sessionTask.value }
        let task = Task { try await openSession(forceRefresh: true) }
        sessionTask = task
        defer { sessionTask = nil }
        try await task.value
    }

    private func openSession(forceRefresh: Bool) async throws {
        guard let remote else { return }
        if !accessToken.isEmpty {
            if !forceRefresh,
               let expires = tokenExpiration(accessToken),
               expires > Date().addingTimeInterval(60) {
                return
            }
            if !refreshToken.isEmpty {
                do {
                    try await refreshSessionWithToken(remote: remote)
                    return
                } catch {
                    let ns = error as NSError
                    let authRejected = (ns.domain == "PeelPage" && (ns.code == 400 || ns.code == 401 || ns.code == 403))
                        || (ns.domain == NSURLErrorDomain && ns.code == NSURLErrorUserAuthenticationRequired)
                    if !authRejected || !profile.appleSub.isEmpty {
                        if authRejected {
                            accessToken = ""
                            refreshToken = ""
                        }
                        throw error
                    }
                    accessToken = ""
                    refreshToken = ""
                }
            } else if !profile.appleSub.isEmpty {
                accessToken = ""
                throw URLError(.userAuthenticationRequired)
            } else {
                accessToken = ""
            }
        }
        try await signUpAnonymousSession(remote: remote)
    }

    private func refreshSessionWithToken(remote: RemoteEndpoint) async throws {
        guard let refreshURL = resolved("auth/v1/token?grant_type=refresh_token") else {
            throw URLError(.badURL)
        }
        let body = try JSONSerialization.data(withJSONObject: ["refresh_token": refreshToken])
        var request = URLRequest(url: refreshURL)
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = 12
        request.assumesHTTP3Capable = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(remote.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(remote.anonKey)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await Self.performNetworkData(for: request, idempotent: true)
        try throwIfNeeded(data: data, response: response)
        saveSession(try JSONDecoder().decode(AuthSession.self, from: data))
    }

    private func signUpAnonymousSession(remote: RemoteEndpoint) async throws {
        guard let signupURL = resolved("auth/v1/signup") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: signupURL)
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        request.timeoutInterval = 12
        request.assumesHTTP3Capable = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(remote.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(remote.anonKey)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await Self.performNetworkData(for: request, idempotent: false)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.userAuthenticationRequired)
        }
        saveSession(try JSONDecoder().decode(AuthSession.self, from: data))
    }

    private func tokenExpiration(_ token: String) -> Date? {
        guard var payload = token.split(separator: ".").dropFirst().first.map(String.init) else { return nil }
        payload = payload.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let claims = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let expiration = claims["exp"] as? Double else { return nil }
        return Date(timeIntervalSince1970: expiration)
    }

    private func saveSession(_ session: AuthSession) {
        let newUserID = session.user.id
        let previousRemoteUID = UserDefaults.standard.string(forKey: Self.lastRemoteUserDefaultsKey) ?? ""
        let initialLocalUID = profile.revenuecatAppUserId

        accessToken = session.accessToken
        refreshToken = session.refreshToken ?? ""
        profile.revenuecatAppUserId = newUserID

        if !previousRemoteUID.isEmpty && previousRemoteUID != newUserID {
            hasActiveStoreKitEntitlement = false
            storeKitSignedJWS = nil
            storeKitProductID = nil
            storeKitExpiresAt = nil
            storeKitIsLifetime = false
            purgeRecordsNotMatching(userID: newUserID)
        } else {
            adoptProvisionalLocalRecords(from: initialLocalUID, to: newUserID)
        }
        UserDefaults.standard.set(newUserID, forKey: Self.lastRemoteUserDefaultsKey)
        loadCachedLinkedAliases()
        try? context.save()
        AnalyticsService.shared.syncUserID(newUserID)
    }

    private func adoptProvisionalLocalRecords(from oldLocalUID: String, to newUserID: String) {
        let ledgerRows = (try? context.fetch(FetchDescriptor<FishLedgerRecord>())) ?? []
        for row in ledgerRows where row.userId.isEmpty || row.userId == oldLocalUID {
            row.userId = newUserID
        }
        let itemRows = (try? context.fetch(FetchDescriptor<OwnedItemRecord>())) ?? []
        for row in itemRows where row.userId.isEmpty || row.userId == oldLocalUID {
            row.userId = newUserID
        }
        let packRows = (try? context.fetch(FetchDescriptor<OwnedPackRecord>())) ?? []
        for row in packRows where row.userId.isEmpty || row.userId == oldLocalUID {
            row.userId = newUserID
        }
    }

    private func purgeRecordsNotMatching(userID: String) {
        let ledgerRows = (try? context.fetch(FetchDescriptor<FishLedgerRecord>())) ?? []
        for row in ledgerRows where row.userId != userID {
            context.delete(row)
        }
        let itemRows = (try? context.fetch(FetchDescriptor<OwnedItemRecord>())) ?? []
        for row in itemRows where row.userId != userID {
            context.delete(row)
        }
        let packRows = (try? context.fetch(FetchDescriptor<OwnedPackRecord>())) ?? []
        for row in packRows where row.userId != userID {
            context.delete(row)
        }
        claimFreePacks()
    }

    private func resolved(_ path: String) -> URL? {
        guard let remote else { return nil }
        let root = remote.baseURL.absoluteString.hasSuffix("/") ? remote.baseURL.absoluteString : remote.baseURL.absoluteString + "/"
        return URL(string: root + path)
    }

    private func authorizedRequest(
        path: String,
        method: String = "GET",
        body: Data? = nil,
        headers: [String: String] = [:]
    ) throws -> URLRequest {
        guard let remote, let url = resolved(path) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 12
        request.assumesHTTP3Capable = false
        request.setValue(remote.anonKey, forHTTPHeaderField: "apikey")
        let bearer = accessToken.isEmpty ? remote.anonKey : accessToken
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (headerKey, headerVal) in headers {
            request.setValue(headerVal, forHTTPHeaderField: headerKey)
        }
        return request
    }

    func sendAuthorizedRequest(
        path: String,
        method: String = "GET",
        body: Data? = nil,
        headers: [String: String] = [:],
        idempotent: Bool = true
    ) async throws -> (Data, HTTPURLResponse) {
        try await ensureSession()
        let firstRequest = try authorizedRequest(path: path, method: method, body: body, headers: headers)
        let (firstData, firstResponse) = try await Self.performNetworkData(for: firstRequest, idempotent: idempotent)
        guard let firstHTTP = firstResponse as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        if firstHTTP.statusCode == 401 {
            try await forceRefreshAuthenticatedSession()
            let retryRequest = try authorizedRequest(path: path, method: method, body: body, headers: headers)
            let (retryData, retryResponse) = try await Self.performNetworkData(for: retryRequest, idempotent: idempotent)
            guard let retryHTTP = retryResponse as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            return (retryData, retryHTTP)
        }
        return (firstData, firstHTTP)
    }

    private func pullProfile() async throws {
        let (data, http) = try await sendAuthorizedRequest(
            path: "rest/v1/user_profiles?select=*&id=eq.\(profile.revenuecatAppUserId)",
            idempotent: true
        )
        try throwIfNeeded(data: data, response: http)
        let rows = try Self.remoteDecoder().decode([RemoteProfile].self, from: data)
        guard let row = rows.first else { return }
        profile.displayCode = row.displayCode
        profile.fishBalance = reconciledBalance(remoteBalance: row.fishBalance)

        let now = Date()
        let remoteProActive = DualPrice.isProActive(isPro: row.isPro, expiresAt: row.proExpiresAt, now: now)
        let remoteIsLifetime = row.isPro && (row.proSource == "lifetime" || row.proExpiresAt == nil)

        // Server profile is authoritative when remote backend is configured; do not allow local flags to override.
        profile.isProFlag = row.isPro
        profile.proSource = row.proSource ?? (row.isPro ? "subscription" : "none")
        profile.proExpiresAt = row.proExpiresAt
        if !remoteProActive {
            hasActiveStoreKitEntitlement = false
            storeKitIsLifetime = false
            storeKitExpiresAt = nil
        }

        if let rawArray = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
           let stateObj = rawArray.first?["penguin_state"],
           !(stateObj is NSNull),
           let stateData = try? JSONSerialization.data(withJSONObject: stateObj),
           let stateStr = String(data: stateData, encoding: .utf8),
           stateStr != "{}" {
            profile.penguinStateJSON = stateStr
        }
        profile.welcomeGranted = true
        try? context.save()
    }

    private func pullInventory() async throws {
        let (data, http) = try await sendAuthorizedRequest(
            path: "rest/v1/user_inventory?select=pack_id,acquired_via,paid_fish",
            idempotent: true
        )
        try throwIfNeeded(data: data, response: http)
        for item in try Self.remoteDecoder().decode([RemoteInventory].self, from: data) {
            rememberOwned(packID: item.packId.lowercased(), via: item.acquiredVia, paid: item.paidFish)
        }
        if let (itemsData, itemsHTTP) = try? await sendAuthorizedRequest(
            path: "rest/v1/user_items?select=item_id,quantity",
            idempotent: true
        ),
           (200..<300).contains(itemsHTTP.statusCode),
           let remoteItems = try? Self.remoteDecoder().decode([RemoteUserItem].self, from: itemsData) {
            for row in remoteItems {
                let canonicalID = GachaEngine.canonicalPrizeID(row.itemId)
                setOwnedItemQuantity(canonicalID, quantity: row.quantity)
                if row.quantity > 0,
                   let bundleDef = items.first(where: { $0.id == canonicalID && ($0.kind == .bundle || $0.id.hasPrefix("bundle_")) }) {
                    unpackBundleItemsIfNeeded(for: bundleDef)
                }
                if canonicalID.hasPrefix("gacha_") && canonicalID != GachaEngine.pullItemID && row.quantity > 0 {
                    GachaLocalStore.markOwned(canonicalID)
                    GachaLocalStore.grantRealInventory(for: canonicalID, commerce: self, includeConsumables: false)
                }
            }
        }
        try context.save()
    }

    private func pullLedger() async throws {
        let (data, http) = try await sendAuthorizedRequest(
            path: "rest/v1/fish_ledger?select=*&order=created_at.desc&limit=200",
            idempotent: true
        )
        try throwIfNeeded(data: data, response: http)
        let rows = try Self.remoteDecoder().decode([RemoteLedger].self, from: data)

        let expectedWelcomeKey = "welcome:\(currentUserId)"
        let hasRemoteWelcome = rows.contains { $0.idempotencyKey == expectedWelcomeKey || $0.reasonType == RewardCalculator.welcomeReason }
        if hasRemoteWelcome {
            let allLocal = (try? context.fetch(FetchDescriptor<FishLedgerRecord>())) ?? []
            for localRow in allLocal where
                (localRow.reasonType == RewardCalculator.welcomeReason || localRow.reasonType == "welcome_gift" || localRow.idempotencyKey == "welcome:local" || localRow.idempotencyKey == "onboarding:welcome_fish")
                && localRow.idempotencyKey != expectedWelcomeKey {
                context.delete(localRow)
            }
        }

        for row in rows {
            let grant = FishGrant(
                delta: row.delta,
                reasonType: row.reasonType,
                idempotencyKey: row.idempotencyKey,
                refID: row.refId ?? ""
            )
            let existing = ledgerRow(row.idempotencyKey)
            let record = existing ?? FishLedgerRecord(
                grant: grant,
                balanceAfter: row.balanceAfter,
                remoteSynced: true,
                userId: currentUserId
            )
            record.userId = currentUserId
            record.delta = row.delta
            record.balanceAfter = row.balanceAfter
            record.createdAt = row.createdAt
            record.remoteSynced = true
            if existing == nil { context.insert(record) }
        }
        try context.save()
    }

    private static func remoteDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: value) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: value) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid timestamp"))
        }
        return decoder
    }

    private func pullRules() async throws {
        let (data, http) = try await sendAuthorizedRequest(
            path: "rest/v1/app_remote_config?select=config_value&config_key=eq.economy_rules",
            idempotent: true
        )
        try throwIfNeeded(data: data, response: http)
        struct Row: Decodable {
            var configValue: EconomyRules
            enum CodingKeys: String, CodingKey { case configValue = "config_value" }
        }
        if let row = try JSONDecoder().decode([Row].self, from: data).first {
            rules = row.configValue
        }

        if let (rewardData, rewardHTTP) = try? await sendAuthorizedRequest(
            path: "rest/v1/app_remote_config?select=config_value&config_key=eq.reward_rules",
            idempotent: true
        ),
           (200..<300).contains(rewardHTTP.statusCode) {
            struct RewardRow: Decodable {
                var configValue: RewardRules
                enum CodingKeys: String, CodingKey { case configValue = "config_value" }
            }
            if let row = try? JSONDecoder().decode([RewardRow].self, from: rewardData).first {
                var merged = Self.fullDefaultRewardRules.rules
                for (k, v) in row.configValue.rules {
                    merged[k] = v
                }
                rewardRules = RewardRules(rules: merged)
            }
        }

        if let (questData, questHTTP) = try? await sendAuthorizedRequest(
            path: "rest/v1/app_remote_config?select=config_value&config_key=eq.quest_definitions",
            idempotent: true
        ),
           (200..<300).contains(questHTTP.statusCode) {
            struct QuestRow: Decodable {
                var configValue: [RemoteQuestDefinition]
                enum CodingKeys: String, CodingKey { case configValue = "config_value" }
            }
            if let row = try? JSONDecoder().decode([QuestRow].self, from: questData).first {
                Self.cacheQuests(row.configValue)
                remoteQuests = row.configValue.filter(\.isActive)
            }
        }

        if let (achData, achHTTP) = try? await sendAuthorizedRequest(
            path: "rest/v1/app_remote_config?select=config_value&config_key=eq.achievement_definitions",
            idempotent: true
        ),
           (200..<300).contains(achHTTP.statusCode) {
            struct AchRow: Decodable {
                var configValue: [RemoteAchievementDefinition]
                enum CodingKeys: String, CodingKey { case configValue = "config_value" }
            }
            if let row = try? JSONDecoder().decode([AchRow].self, from: achData).first {
                Self.cacheAchievements(row.configValue)
                remoteAchievements = row.configValue.filter(\.isActive)
            }
        }

        if let (pwData, pwHTTP) = try? await sendAuthorizedRequest(
            path: "rest/v1/app_remote_config?select=config_value&config_key=eq.paywall_config",
            idempotent: true
        ),
           (200..<300).contains(pwHTTP.statusCode) {
            struct PaywallRow: Decodable {
                var configValue: RemotePaywallConfig
                enum CodingKeys: String, CodingKey { case configValue = "config_value" }
            }
            if let row = try? JSONDecoder().decode([PaywallRow].self, from: pwData).first {
                paywallConfig = row.configValue
            }
        }

        if let (opsData, opsHTTP) = try? await sendAuthorizedRequest(
            path: "rest/v1/app_remote_config?select=config_value&config_key=eq.client_ops_config",
            idempotent: true
        ),
           (200..<300).contains(opsHTTP.statusCode) {
            struct OpsRow: Decodable {
                var configValue: RemoteClientOpsConfig
                enum CodingKeys: String, CodingKey { case configValue = "config_value" }
            }
            if let row = try? JSONDecoder().decode([OpsRow].self, from: opsData).first {
                clientOpsConfig = row.configValue
                TopOnAdManager.shared.applyRemoteOpsConfig(row.configValue)
            }
        }
    }

    func membershipStatus(now: Date = Date()) -> ProMembershipStatus {
        ProMembershipPolicy.evaluate(
            isProFlag: isPro,
            proSource: profile.proSource,
            proProductID: activeStoreProductID,
            expiresAt: profile.proExpiresAt ?? storeKitExpiresAt,
            lastExpiredAt: profile.proExpiresAt,
            isAutoRenewing: isProAutoRenewing,
            now: now
        )
    }

    private func pullShopItems() async throws {
        let (data, http) = try await sendAuthorizedRequest(path: "rest/v1/shop_items?select=*", idempotent: true)
        try throwIfNeeded(data: data, response: http)
        guard let remoteItems = CatalogLoader.decodeRemoteItems(data) else { return }
        if !remoteItems.isEmpty {
            CatalogLoader.cacheRemoteItems(data)
            items = Self.mergeItems(bundled: CatalogLoader.bundledItems(), remote: remoteItems)
        }
    }

    private func pullCatalog() async throws {
        let (data, http) = try await sendAuthorizedRequest(
            path: "rest/v1/sticker_packs?select=*,sticker_items(*)",
            idempotent: true
        )
        guard (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        guard let remotePacks = CatalogLoader.decodeRemote(data) else { throw URLError(.cannotParseResponse) }
        CatalogLoader.cacheRemote(data)
        catalog = CatalogLoader.mergePacks(bundled: CatalogLoader.bundled(), remote: remotePacks)
        claimFreePacks()
    }

    private func remoteClaim(
        dateKey: String,
        entryID: String,
        streakDays: Int,
        entryKind: JournalEntryKind = .fullJournal
    ) async throws -> Int {
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_date_key": dateKey,
            "p_entry_id": entryID,
            "p_streak_days": streakDays,
            "p_entry_kind": entryKind.rawValue
        ])
        let (data, http) = try await sendAuthorizedRequest(
            path: "rest/v1/rpc/claim_journal_reward",
            method: "POST",
            body: payload,
            idempotent: true
        )
        try throwIfNeeded(data: data, response: http)
        let decoded = try JSONDecoder().decode(RewardResponse.self, from: data)
        return decoded.fishBalance
    }

    private func remotePurchase(_ pack: StickerPack, idempotencyKey: String) async throws -> PurchaseResponse {
        try await remotePurchase(packID: pack.id, idempotencyKey: idempotencyKey)
    }

    private func remotePurchase(packID: String, idempotencyKey: String) async throws -> PurchaseResponse {
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_pack_id": packID,
            "p_idempotency_key": idempotencyKey
        ])
        let (data, http) = try await sendAuthorizedRequest(
            path: "rest/v1/rpc/purchase_sticker_pack",
            method: "POST",
            body: payload,
            idempotent: true
        )
        try throwIfNeeded(data: data, response: http)
        return try JSONDecoder().decode(PurchaseResponse.self, from: data)
    }

    private func remotePurchaseItem(itemID: String, quantity: Int, idempotencyKey: String) async throws -> ItemPurchaseResponse {
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_item_id": itemID,
            "p_quantity": quantity,
            "p_idempotency_key": idempotencyKey
        ])
        let (data, http) = try await sendAuthorizedRequest(
            path: "rest/v1/rpc/purchase_item",
            method: "POST",
            body: payload,
            idempotent: true
        )
        try throwIfNeeded(data: data, response: http)
        return try JSONDecoder().decode(ItemPurchaseResponse.self, from: data)
    }

    private func remotePullGacha(idempotencyKey: String, useVoucher: Bool = false) async throws -> GachaPullRPCResponse {
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_idempotency_key": idempotencyKey,
            "p_use_voucher": useVoucher
        ])
        let (data, http) = try await sendAuthorizedRequest(
            path: "rest/v1/rpc/pull_gacha",
            method: "POST",
            body: payload,
            idempotent: true
        )
        try throwIfNeeded(data: data, response: http)
        return try JSONDecoder().decode(GachaPullRPCResponse.self, from: data)
    }

    private func remoteClaimProMonthlyPerks(monthKey: String, idempotencyKey: String) async throws -> ProMonthlyPerksRPCResponse {
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_month_key": monthKey,
            "p_idempotency_key": idempotencyKey
        ])
        let (data, http) = try await sendAuthorizedRequest(
            path: "rest/v1/rpc/claim_pro_monthly_perks",
            method: "POST",
            body: payload,
            idempotent: true
        )
        try throwIfNeeded(data: data, response: http)
        return try JSONDecoder().decode(ProMonthlyPerksRPCResponse.self, from: data)
    }

    private func remoteConsumeItem(itemID: String, quantity: Int, idempotencyKey: String, refID: String) async throws -> Int {
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_item_id": itemID,
            "p_quantity": quantity,
            "p_idempotency_key": idempotencyKey,
            "p_ref_id": refID
        ])
        let (data, http) = try await sendAuthorizedRequest(
            path: "rest/v1/rpc/consume_item",
            method: "POST",
            body: payload,
            idempotent: true
        )
        try throwIfNeeded(data: data, response: http)
        let decoded = try JSONDecoder().decode(ConsumeResponse.self, from: data)
        return decoded.quantity
    }

    private func remoteApplyStreakFreeze(dayKey: String, idempotencyKey: String) async throws -> Int {
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_day_key": dayKey,
            "p_idempotency_key": idempotencyKey
        ])
        let (data, http) = try await sendAuthorizedRequest(
            path: "rest/v1/rpc/apply_streak_freeze",
            method: "POST",
            body: payload,
            idempotent: true
        )
        try throwIfNeeded(data: data, response: http)
        let decoded = try JSONDecoder().decode(StreakFreezeRPCResponse.self, from: data)
        return decoded.remaining
    }

    private func remoteClaimPenguinLevelGift(
        level: Int,
        doubled: Bool,
        idempotencyKey: String
    ) async throws -> LevelGiftClaimResponse {
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_level": level,
            "p_doubled": doubled,
            "p_idempotency_key": idempotencyKey
        ])
        let (data, http) = try await sendAuthorizedRequest(
            path: "rest/v1/rpc/claim_penguin_level_gift",
            method: "POST",
            body: payload,
            idempotent: true
        )
        try throwIfNeeded(data: data, response: http)
        return try JSONDecoder().decode(LevelGiftClaimResponse.self, from: data)
    }

    private func remoteClaimReward(reason: String, refID: String, idempotencyKey: String) async throws -> Int {
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_reason": reason,
            "p_ref_id": refID,
            "p_idempotency_key": idempotencyKey
        ])
        let (data, http) = try await sendAuthorizedRequest(
            path: "rest/v1/rpc/claim_reward",
            method: "POST",
            body: payload,
            idempotent: true
        )
        try throwIfNeeded(data: data, response: http)
        let decoded = try JSONDecoder().decode(RewardResponse.self, from: data)
        return decoded.fishBalance
    }

    nonisolated private static func isTransientRetryableError(_ error: Error) -> Bool {
        let ns = error as NSError
        guard ns.domain == NSURLErrorDomain else { return false }
        let retryableCodes: Set<Int> = [
            NSURLErrorTimedOut,
            NSURLErrorNetworkConnectionLost,
            NSURLErrorCannotConnectToHost,
            NSURLErrorDNSLookupFailed,
            NSURLErrorSecureConnectionFailed
        ]
        return retryableCodes.contains(ns.code)
    }

    private static func isNetworkUnreachableError(_ error: Error) -> Bool {
        let ns = error as NSError
        guard ns.domain == NSURLErrorDomain else { return false }
        let unreachableCodes: Set<Int> = [
            NSURLErrorNotConnectedToInternet,
            NSURLErrorNetworkConnectionLost,
            NSURLErrorTimedOut,
            NSURLErrorCannotFindHost,
            NSURLErrorCannotConnectToHost,
            NSURLErrorDNSLookupFailed,
            NSURLErrorDataNotAllowed,
            NSURLErrorInternationalRoamingOff
        ]
        return unreachableCodes.contains(ns.code)
    }

    private static func isTerminalClientError(_ error: Error) -> Bool {
        let ns = error as NSError
        guard ns.domain == "PeelPage" else { return false }
        let terminalCodes: Set<Int> = [400, 403, 404, 409, 422]
        guard terminalCodes.contains(ns.code) else { return false }
        let upper = ns.localizedDescription.uppercased()
        if upper.contains("UNAUTHORIZED") || upper.contains("AUTH_REQUIRED") || upper.contains("JWT") {
            return false
        }
        return true
    }

    private func throwIfNeeded(data: Data, response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "request failed"
            throw NSError(domain: "PeelPage", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: message])
        }
    }
}

private struct AuthSession: Decodable {
    var accessToken: String
    var refreshToken: String?
    var user: AuthUser
    struct AuthUser: Decodable { var id: String }
    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case user
    }
}

private struct RemoteProfile: Decodable {
    var displayCode: String
    var fishBalance: Int
    var isPro: Bool
    var proSource: String?
    var proExpiresAt: Date?
}

private struct RewardResponse: Decodable {
    var fishBalance: Int
    enum CodingKeys: String, CodingKey { case fishBalance = "fish_balance" }
}

private struct LevelGiftClaimResponse: Decodable {
    var status: String
    var delta: Int
    var fishBalance: Int
    enum CodingKeys: String, CodingKey {
        case status
        case delta
        case fishBalance = "fish_balance"
    }
}

private struct PurchaseResponse: Decodable {
    var status: String
    var paid: Int?
    var acquiredVia: String?
    var balance: Int
    enum CodingKeys: String, CodingKey {
        case status
        case paid = "paid_fish"
        case acquiredVia = "acquired_via"
        case balance = "fish_balance"
    }
}

private struct ItemPurchaseResponse: Decodable {
    var status: String
    var paid: Int?
    var acquiredVia: String?
    var balance: Int
    var quantity: Int?
    enum CodingKeys: String, CodingKey {
        case status
        case paid = "paid_fish"
        case acquiredVia = "acquired_via"
        case balance = "fish_balance"
        case quantity
    }
}

private struct GachaPullRPCResponse: Decodable {
    var status: String
    var itemID: String
    var rarity: String
    var isDuplicate: Bool
    var refundFish: Int
    var fishBalance: Int
    var pityTriggered: Bool
    var consecutiveDuplicates: Int?

    enum CodingKeys: String, CodingKey {
        case status
        case itemID = "item_id"
        case rarity
        case isDuplicate = "is_duplicate"
        case refundFish = "refund_fish"
        case fishBalance = "fish_balance"
        case pityTriggered = "pity_triggered"
        case consecutiveDuplicates = "consecutive_duplicates"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try c.decode(String.self, forKey: .status)
        itemID = try c.decodeIfPresent(String.self, forKey: .itemID) ?? ""
        rarity = try c.decodeIfPresent(String.self, forKey: .rarity) ?? "common"
        isDuplicate = try c.decodeIfPresent(Bool.self, forKey: .isDuplicate) ?? false
        refundFish = try c.decodeIfPresent(Int.self, forKey: .refundFish) ?? 0
        fishBalance = try c.decode(Int.self, forKey: .fishBalance)
        pityTriggered = try c.decodeIfPresent(Bool.self, forKey: .pityTriggered) ?? false
        consecutiveDuplicates = try c.decodeIfPresent(Int.self, forKey: .consecutiveDuplicates)
    }
}

private struct StreakFreezeRPCResponse: Decodable {
    var status: String
    var remaining: Int
}

private struct ProMonthlyPerksRPCResponse: Decodable {
    var status: String
    var grantedFreeze: Bool?

    enum CodingKeys: String, CodingKey {
        case status
        case grantedFreeze = "granted_freeze"
    }
}

private struct ConsumeResponse: Decodable {
    var quantity: Int
}

private struct RemoteUserItem: Decodable {
    let itemId: String
    let quantity: Int
}

private struct RemoteInventory: Decodable {
    let packId: String
    let acquiredVia: String
    let paidFish: Int
}

private struct RemoteLedger: Decodable {
    let idempotencyKey: String
    let delta: Int
    let balanceAfter: Int
    let reasonType: String
    let refId: String?
    let createdAt: Date
}
