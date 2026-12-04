import Foundation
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

@MainActor
@Observable
final class CommerceService {
    let context: ModelContext
    private(set) var profile: CommerceProfile
    private(set) var catalog: [StickerPack] = []
    private(set) var items: [ShopItem] = []
    private(set) var rules: EconomyRules = .p0Default
    private(set) var rewardRules: RewardRules = .p0Default
    private(set) var shopError: String?
    private(set) var isLoadingShop = false
    var snapshot = 0
    let remote: RemoteEndpoint?
    @ObservationIgnored var onSnapshotChange: (() -> Void)?
    @ObservationIgnored private var sessionTask: Task<Void, Error>?
    @ObservationIgnored private var flushingRewards = false

    var accessToken: String {
        get { KeychainTokenStore.accessToken }
        set { KeychainTokenStore.accessToken = newValue }
    }

    var refreshToken: String {
        get { KeychainTokenStore.refreshToken }
        set { KeychainTokenStore.refreshToken = newValue }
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
        catalog = (remote == nil ? nil : CatalogLoader.cachedRemote()) ?? CatalogLoader.bundled()
        items = (remote == nil ? nil : CatalogLoader.cachedRemoteItems()) ?? CatalogLoader.bundledItems()
        grantWelcomeIfNeeded(remoteConfigured: remote != nil)
        claimFreePacks()
        try? context.save()
        note()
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
        return Set(rows.map(\.packID))
    }

    func ownedStickerIDs() -> Set<String> {
        let owned = ownedPackIDs()
        return Set(catalog.filter { owned.contains($0.id) }.flatMap { $0.items.map(\.itemKey) })
    }

    func ledger() -> [FishLedgerRecord] {
        var descriptor = FetchDescriptor<FishLedgerRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 200
        return (try? context.fetch(descriptor)) ?? []
    }

    func quote(for pack: StickerPack) -> PurchaseQuote {
        DualPrice.quote(pack: pack.price, isPro: isPro, balance: balance, alreadyOwned: ownedPackIDs().contains(pack.id))
    }

    func quantity(of itemID: String) -> Int {
        let rows = (try? context.fetch(FetchDescriptor<OwnedItemRecord>(predicate: #Predicate {
            $0.itemID == itemID
        }))) ?? []
        return rows.first?.quantity ?? 0
    }

    func ownedItemQuantities() -> [String: Int] {
        let rows = (try? context.fetch(FetchDescriptor<OwnedItemRecord>())) ?? []
        var result: [String: Int] = [:]
        for row in rows where row.quantity > 0 {
            result[row.itemID] = row.quantity
        }
        return result
    }

    func quote(for item: ShopItem, quantity: Int = 1) -> ItemPurchaseQuote {
        ItemPricing.quote(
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
                profile.fishBalance = result.balance
                if result.status == "purchased" {
                    setOwnedItemQuantity(item.id, quantity: result.quantity ?? (self.quantity(of: item.id) + quantity))
                } else if result.status == "already_owned" {
                    setOwnedItemQuantity(item.id, quantity: max(1, self.quantity(of: item.id)))
                }
                try? context.save()
                try? await pullLedger()
                note()
                return ItemPurchaseQuote(
                    status: result.status,
                    unitPrice: quote.unitPrice,
                    totalPrice: result.paid ?? quote.totalPrice,
                    quantity: quantity,
                    acquiredVia: result.acquiredVia ?? quote.acquiredVia,
                    block: nil
                )
            } catch {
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
        let grant = FishGrant(
            delta: -quote.totalPrice,
            reasonType: "item_purchase",
            idempotencyKey: idempotencyKey,
            refID: item.id
        )
        if quote.totalPrice > 0 {
            applyLocal(grant, remoteSynced: true)
        }
        setOwnedItemQuantity(item.id, quantity: self.quantity(of: item.id) + quantity)
        try? context.save()
        note()
        return quote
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
                shopError = error.localizedDescription
            }
        }
        return true
    }

    @discardableResult
    func claimReward(reason: String, ref: String) async -> FishGrant? {
        let today = DateKeys.day(Date(), timeZone: .current)
        let rows = (try? context.fetch(FetchDescriptor<FishLedgerRecord>(predicate: #Predicate {
            $0.reasonType == reason
        }))) ?? []
        let earnedToday = rows
            .filter { DateKeys.day($0.createdAt, timeZone: .current) == today }
            .reduce(0) { $0 + max(0, $1.delta) }
        let key = "reward:\(reason):\(today):\(ref)"
        let alreadyClaimed = ledgerRow(key) != nil
        guard let grant = rewardRules.decide(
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

    func reward(entryID: String, dateKey: String, streakDays: Int, alreadyClaimed: Bool) -> JournalRewardDecision {
        let dayReference = "day:\(dateKey)"
        let journalReason = RewardCalculator.journalReason
        let rows = (try? context.fetch(FetchDescriptor<FishLedgerRecord>(predicate: #Predicate {
            $0.refID == dayReference && $0.reasonType == journalReason
        }))) ?? []
        let rewardKey = "journal:\(dateKey):\(entryID)"
        let streakKey = "streak7:\(dateKey):\(streakDays)"
        let earned = rows.reduce(0) { $0 + $1.delta }
        let decision = RewardCalculator.decide(
            rules: rules,
            input: JournalRewardInput(
                dateKey: dateKey,
                entryID: entryID,
                journalsRewardedToday: rows.count,
                fishEarnedFromJournalsToday: earned,
                alreadyClaimedForThisEntry: alreadyClaimed || ledgerRow(rewardKey) != nil,
                streakDays: streakDays,
                streakBonusAlreadyGranted: ledgerRow(streakKey) != nil,
                isPro: isPro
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
        if remote != nil {
            await flushRewards()
            do {
                let result = try await remotePurchase(pack)
                profile.fishBalance = result.balance
                if result.status == "purchased" || result.status == "already_owned" {
                    rememberOwned(packID: pack.id, via: result.acquiredVia ?? result.status, paid: result.paid ?? 0)
                }
                try? context.save()
                try? await pullLedger()
                note()
                return PurchaseQuote(status: result.status, finalPrice: result.paid ?? 0, acquiredVia: result.acquiredVia ?? result.status, block: nil)
            } catch {
                shopError = error.localizedDescription
                return PurchaseQuote(status: "blocked", finalPrice: quote.finalPrice, acquiredVia: quote.acquiredVia, block: .unavailable)
            }
        }
        let grant = FishGrant(
            delta: -quote.finalPrice,
            reasonType: "shop_purchase",
            idempotencyKey: "shop:\(pack.id):\(UUID().uuidString)",
            refID: pack.id
        )
        if quote.finalPrice > 0 {
            applyLocal(grant, remoteSynced: true)
        }
        rememberOwned(packID: pack.id, via: quote.acquiredVia, paid: quote.finalPrice)
        try? context.save()
        note()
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

    func linkApple(sub: String, identityToken: String?, nonce: String?) async {
        guard remote != nil, let identityToken else {
            shopError = "Sign in with Apple requires a configured service."
            return
        }
        do {
            try await ensureSession()
            do {
                var payload: [String: String] = ["provider": "apple", "id_token": identityToken]
                if let nonce { payload["nonce"] = nonce }
                let body = try JSONSerialization.data(withJSONObject: payload)
                let request = try authorizedRequest(path: "auth/v1/user", method: "PUT", body: body)
                let (data, response) = try await URLSession.shared.data(for: request)
                try throwIfNeeded(data: data, response: response)
            }
            let patch = try JSONSerialization.data(withJSONObject: ["apple_sub": sub])
            var update = try authorizedRequest(
                path: "rest/v1/user_profiles?id=eq.\(profile.revenuecatAppUserId)",
                method: "PATCH",
                body: patch
            )
            update.setValue("return=minimal", forHTTPHeaderField: "Prefer")
            let (data, response) = try await URLSession.shared.data(for: update)
            try throwIfNeeded(data: data, response: response)
            setAppleSub(sub)
        } catch {
            shopError = error.localizedDescription
        }
    }

    #if DEBUG
    func setPreviewPro(_ enabled: Bool) {
        profile.isProFlag = enabled
        profile.proSource = enabled ? "debug" : "none"
        profile.proExpiresAt = enabled ? nil : Date()
        try? context.save()
        note()
    }
    #endif

    func applyStoreKit(active: Bool, expires: Date?, lifetime: Bool) {
        profile.isProFlag = active
        profile.proSource = lifetime ? "lifetime" : (active ? "subscription" : "none")
        profile.proExpiresAt = lifetime ? nil : expires
        try? context.save()
        note()
    }

    func refreshRemote() async {
        guard remote != nil, !isLoadingShop else { return }
        isLoadingShop = true
        shopError = nil
        defer { isLoadingShop = false }
        do {
            try await ensureSession()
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

    func flushRewards() async {
        guard remote != nil, !flushingRewards else { return }
        flushingRewards = true
        defer { flushingRewards = false }
        let allPending = (try? context.fetch(FetchDescriptor<FishLedgerRecord>(
            predicate: #Predicate { !$0.remoteSynced },
            sortBy: [SortDescriptor(\.createdAt)]
        ))) ?? []
        let journalPending = allPending.filter {
            $0.reasonType == RewardCalculator.journalReason || $0.reasonType == RewardCalculator.streakReason
        }
        var seenEntries = Set<String>()
        for row in journalPending where row.reasonType == RewardCalculator.journalReason {
            let parts = row.idempotencyKey.split(separator: ":", maxSplits: 2).map(String.init)
            guard parts.count == 3 else { continue }
            let dateKey = parts[1]
            let entryID = parts[2]
            if seenEntries.contains(entryID) { continue }
            seenEntries.insert(entryID)
            let streakRow = journalPending.first { $0.reasonType == RewardCalculator.streakReason && $0.idempotencyKey.hasPrefix("streak7:\(dateKey):") }
            let streakDays = streakRow.flatMap { Int($0.idempotencyKey.split(separator: ":").last.map(String.init) ?? "") } ?? 0
            do {
                let balance = try await remoteClaim(dateKey: dateKey, entryID: entryID, streakDays: streakDays)
                row.remoteSynced = true
                streakRow?.remoteSynced = true
                profile.fishBalance = balance
            } catch {
                shopError = error.localizedDescription
            }
        }

        let genericPending = allPending.filter {
            $0.reasonType != RewardCalculator.journalReason
                && $0.reasonType != RewardCalculator.streakReason
                && $0.delta > 0
                && $0.idempotencyKey.hasPrefix("reward:")
        }
        for row in genericPending {
            do {
                let balance = try await remoteClaimReward(
                    reason: row.reasonType,
                    refID: row.refID,
                    idempotencyKey: row.idempotencyKey
                )
                row.remoteSynced = true
                profile.fishBalance = balance
            } catch {
                shopError = error.localizedDescription
            }
        }
        try? context.save()
        note()
    }

    private func grantWelcomeIfNeeded(remoteConfigured: Bool) {
        guard !profile.welcomeGranted else { return }
        if remoteConfigured {
            profile.welcomeGranted = true
            return
        }
        let grant = RewardCalculator.welcomeGrant(rules: rules, userID: profile.revenuecatAppUserId)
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
        context.insert(OwnedPackRecord(packID: packID, acquiredVia: via, paidFish: paid))
    }

    private func setOwnedItemQuantity(_ itemID: String, quantity: Int) {
        let clamped = max(0, quantity)
        let existing = (try? context.fetch(FetchDescriptor<OwnedItemRecord>(predicate: #Predicate {
            $0.itemID == itemID
        }))) ?? []
        if let row = existing.first {
            row.quantity = clamped
            row.updatedAt = Date()
        } else if clamped > 0 {
            context.insert(OwnedItemRecord(itemID: itemID, quantity: clamped))
        }
    }

    func savePenguinStateRemote(_ json: String) async {
        guard remote != nil else { return }
        do {
            try await ensureSession()
            guard let jsonData = json.data(using: .utf8),
                  let stateObj = try? JSONSerialization.jsonObject(with: jsonData) else { return }
            let payload = try JSONSerialization.data(withJSONObject: ["p_state": stateObj])
            let request = try authorizedRequest(path: "rest/v1/rpc/save_penguin_state", method: "POST", body: payload)
            let (data, response) = try await URLSession.shared.data(for: request)
            try throwIfNeeded(data: data, response: response)
        } catch {
            shopError = error.localizedDescription
        }
    }

    private func applyLocal(_ grant: FishGrant, remoteSynced: Bool) {
        guard ledgerRow(grant.idempotencyKey) == nil else { return }
        let next = profile.fishBalance + grant.delta
        guard next >= 0 else { return }
        profile.fishBalance = next
        context.insert(FishLedgerRecord(grant: grant, balanceAfter: next, remoteSynced: remoteSynced))
    }

    private func ledgerRow(_ key: String) -> FishLedgerRecord? {
        try? context.fetch(FetchDescriptor<FishLedgerRecord>(predicate: #Predicate { $0.idempotencyKey == key })).first
    }

    func ensureAuthenticatedSession() async throws {
        try await ensureSession()
    }

    func applyAnnouncementGiftResult(fishBalance: Int?, giftItemID: String?) {
        if let fishBalance {
            profile.fishBalance = fishBalance
        }
        if let giftItemID, !giftItemID.isEmpty {
            setOwnedItemQuantity(giftItemID, quantity: self.quantity(of: giftItemID) + 1)
        }
        try? context.save()
        note()
    }

    private func ensureSession() async throws {
        if let sessionTask { return try await sessionTask.value }
        let task = Task { try await openSession() }
        sessionTask = task
        defer { sessionTask = nil }
        try await task.value
    }

    private func openSession() async throws {
        guard let remote else { return }
        if !accessToken.isEmpty {
            if let expires = tokenExpiration(accessToken), expires > Date().addingTimeInterval(60) { return }
            guard !refreshToken.isEmpty else { throw URLError(.userAuthenticationRequired) }
            let body = try JSONSerialization.data(withJSONObject: ["refresh_token": refreshToken])
            let request = try authorizedRequest(path: "auth/v1/token?grant_type=refresh_token", method: "POST", body: body)
            let (data, response) = try await URLSession.shared.data(for: request)
            try throwIfNeeded(data: data, response: response)
            saveSession(try JSONDecoder().decode(AuthSession.self, from: data))
            return
        }
        guard let signupURL = URL(string: (remote.baseURL.absoluteString.hasSuffix("/") ? remote.baseURL.absoluteString : remote.baseURL.absoluteString + "/") + "auth/v1/signup") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: signupURL)
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(remote.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(remote.anonKey)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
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
        accessToken = session.accessToken
        refreshToken = session.refreshToken ?? ""
        profile.revenuecatAppUserId = session.user.id
        try? context.save()
    }

    private func resolved(_ path: String) -> URL? {
        guard let remote else { return nil }
        let root = remote.baseURL.absoluteString.hasSuffix("/") ? remote.baseURL.absoluteString : remote.baseURL.absoluteString + "/"
        return URL(string: root + path)
    }

    private func authorizedRequest(path: String, method: String = "GET", body: Data? = nil) throws -> URLRequest {
        guard let remote, let url = resolved(path) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(remote.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private func pullProfile() async throws {
        let request = try authorizedRequest(path: "rest/v1/user_profiles?select=*&id=eq.\(profile.revenuecatAppUserId)")
        let (data, response) = try await URLSession.shared.data(for: request)
        try throwIfNeeded(data: data, response: response)
        let rows = try Self.remoteDecoder().decode([RemoteProfile].self, from: data)
        guard let row = rows.first else { return }
        profile.displayCode = row.displayCode
        profile.fishBalance = row.fishBalance
        profile.isProFlag = row.isPro
        profile.proSource = row.proSource ?? profile.proSource
        profile.proExpiresAt = row.proExpiresAt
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
        let request = try authorizedRequest(path: "rest/v1/user_inventory?select=pack_id,acquired_via,paid_fish")
        let (data, response) = try await URLSession.shared.data(for: request)
        try throwIfNeeded(data: data, response: response)
        for item in try Self.remoteDecoder().decode([RemoteInventory].self, from: data) {
            rememberOwned(packID: item.packId.lowercased(), via: item.acquiredVia, paid: item.paidFish)
        }
        if let itemsReq = try? authorizedRequest(path: "rest/v1/user_items?select=item_id,quantity"),
           let (itemsData, itemsResp) = try? await URLSession.shared.data(for: itemsReq),
           let http = itemsResp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
           let remoteItems = try? Self.remoteDecoder().decode([RemoteUserItem].self, from: itemsData) {
            for row in remoteItems {
                setOwnedItemQuantity(row.itemId, quantity: row.quantity)
            }
        }
        try context.save()
    }

    private func pullLedger() async throws {
        let request = try authorizedRequest(path: "rest/v1/fish_ledger?select=*&order=created_at.desc&limit=200")
        let (data, response) = try await URLSession.shared.data(for: request)
        try throwIfNeeded(data: data, response: response)
        let rows = try Self.remoteDecoder().decode([RemoteLedger].self, from: data)
        for row in rows {
            let grant = FishGrant(delta: row.delta, reasonType: row.reasonType,
                                  idempotencyKey: row.idempotencyKey, refID: row.refId ?? "")
            let existing = ledgerRow(row.idempotencyKey)
            let record = existing ?? FishLedgerRecord(grant: grant, balanceAfter: row.balanceAfter, remoteSynced: true)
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
        let request = try authorizedRequest(path: "rest/v1/app_remote_config?select=config_value&config_key=eq.economy_rules")
        let (data, response) = try await URLSession.shared.data(for: request)
        try throwIfNeeded(data: data, response: response)
        struct Row: Decodable {
            var configValue: EconomyRules
            enum CodingKeys: String, CodingKey { case configValue = "config_value" }
        }
        if let row = try JSONDecoder().decode([Row].self, from: data).first {
            rules = row.configValue
        }

        if let rewardReq = try? authorizedRequest(path: "rest/v1/app_remote_config?select=config_value&config_key=eq.reward_rules"),
           let (rewardData, rewardResp) = try? await URLSession.shared.data(for: rewardReq),
           let http = rewardResp as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
            struct RewardRow: Decodable {
                var configValue: RewardRules
                enum CodingKeys: String, CodingKey { case configValue = "config_value" }
            }
            if let row = try? JSONDecoder().decode([RewardRow].self, from: rewardData).first {
                rewardRules = row.configValue
            }
        }
    }

    private func pullShopItems() async throws {
        let request = try authorizedRequest(path: "rest/v1/shop_items?select=*")
        let (data, response) = try await URLSession.shared.data(for: request)
        try throwIfNeeded(data: data, response: response)
        guard let remoteItems = CatalogLoader.decodeRemoteItems(data) else { return }
        if !remoteItems.isEmpty {
            CatalogLoader.cacheRemoteItems(data)
            items = remoteItems
        }
    }

    private func pullCatalog() async throws {
        let request = try authorizedRequest(path: "rest/v1/sticker_packs?select=*,sticker_items(*)")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        guard let remotePacks = CatalogLoader.decodeRemote(data) else { throw URLError(.cannotParseResponse) }
        CatalogLoader.cacheRemote(data)
        catalog = remotePacks
        claimFreePacks()
    }

    private func remoteClaim(dateKey: String, entryID: String, streakDays: Int) async throws -> Int {
        try await ensureSession()
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_date_key": dateKey,
            "p_entry_id": entryID,
            "p_streak_days": streakDays
        ])
        let request = try authorizedRequest(path: "rest/v1/rpc/claim_journal_reward", method: "POST", body: payload)
        let (data, response) = try await URLSession.shared.data(for: request)
        try throwIfNeeded(data: data, response: response)
        let decoded = try JSONDecoder().decode(RewardResponse.self, from: data)
        return decoded.fishBalance
    }

    private func remotePurchase(_ pack: StickerPack) async throws -> PurchaseResponse {
        try await ensureSession()
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_pack_id": pack.id,
            "p_idempotency_key": "shop:\(pack.id):\(UUID().uuidString)"
        ])
        let request = try authorizedRequest(path: "rest/v1/rpc/purchase_sticker_pack", method: "POST", body: payload)
        let (data, response) = try await URLSession.shared.data(for: request)
        try throwIfNeeded(data: data, response: response)
        return try JSONDecoder().decode(PurchaseResponse.self, from: data)
    }

    private func remotePurchaseItem(itemID: String, quantity: Int, idempotencyKey: String) async throws -> ItemPurchaseResponse {
        try await ensureSession()
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_item_id": itemID,
            "p_quantity": quantity,
            "p_idempotency_key": idempotencyKey
        ])
        let request = try authorizedRequest(path: "rest/v1/rpc/purchase_item", method: "POST", body: payload)
        let (data, response) = try await URLSession.shared.data(for: request)
        try throwIfNeeded(data: data, response: response)
        return try JSONDecoder().decode(ItemPurchaseResponse.self, from: data)
    }

    private func remoteConsumeItem(itemID: String, quantity: Int, idempotencyKey: String, refID: String) async throws -> Int {
        try await ensureSession()
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_item_id": itemID,
            "p_quantity": quantity,
            "p_idempotency_key": idempotencyKey,
            "p_ref_id": refID
        ])
        let request = try authorizedRequest(path: "rest/v1/rpc/consume_item", method: "POST", body: payload)
        let (data, response) = try await URLSession.shared.data(for: request)
        try throwIfNeeded(data: data, response: response)
        let decoded = try JSONDecoder().decode(ConsumeResponse.self, from: data)
        return decoded.quantity
    }

    private func remoteClaimReward(reason: String, refID: String, idempotencyKey: String) async throws -> Int {
        try await ensureSession()
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_reason": reason,
            "p_ref_id": refID,
            "p_idempotency_key": idempotencyKey
        ])
        let request = try authorizedRequest(path: "rest/v1/rpc/claim_reward", method: "POST", body: payload)
        let (data, response) = try await URLSession.shared.data(for: request)
        try throwIfNeeded(data: data, response: response)
        let decoded = try JSONDecoder().decode(RewardResponse.self, from: data)
        return decoded.fishBalance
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
