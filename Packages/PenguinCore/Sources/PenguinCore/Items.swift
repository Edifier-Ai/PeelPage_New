import Foundation

public enum ShopItemKind: String, Codable, CaseIterable, Sendable {
    case food
    case consumable
    case decor
    case outfit
    case gacha
    case bundle
}

public struct ShopItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: ShopItemKind
    public var titleI18n: [String: String]
    public var descriptionI18n: [String: String]
    public var assetKey: String
    public var regularPriceFish: Int
    public var proPriceFish: Int
    public var salePriceFish: Int?
    public var saleUntil: Date?
    public var isProExclusive: Bool
    public var isAvailable: Bool
    public var stackable: Bool
    public var maxOwned: Int?
    public var sortOrder: Int
    public var metadataJSON: String

    public init(
        id: String,
        kind: ShopItemKind,
        titleI18n: [String: String] = [:],
        descriptionI18n: [String: String] = [:],
        assetKey: String = "",
        regularPriceFish: Int,
        proPriceFish: Int,
        salePriceFish: Int? = nil,
        saleUntil: Date? = nil,
        isProExclusive: Bool = false,
        isAvailable: Bool = true,
        stackable: Bool = false,
        maxOwned: Int? = nil,
        sortOrder: Int = 100,
        metadataJSON: String = "{}"
    ) {
        self.id = id
        self.kind = kind
        self.titleI18n = titleI18n
        self.descriptionI18n = descriptionI18n
        self.assetKey = assetKey
        self.regularPriceFish = regularPriceFish
        self.proPriceFish = proPriceFish
        self.salePriceFish = salePriceFish
        self.saleUntil = saleUntil
        self.isProExclusive = isProExclusive
        self.isAvailable = isAvailable
        self.stackable = stackable
        self.maxOwned = maxOwned
        self.sortOrder = sortOrder
        self.metadataJSON = metadataJSON
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, stackable
        case titleI18n = "title_i18n"
        case descriptionI18n = "description_i18n"
        case assetKey = "asset_key"
        case regularPriceFish = "regular_price_fish"
        case proPriceFish = "pro_price_fish"
        case salePriceFish = "sale_price_fish"
        case saleUntil = "sale_until"
        case isProExclusive = "is_pro_exclusive"
        case isAvailable = "is_available"
        case maxOwned = "max_owned"
        case sortOrder = "sort_order"
        case metadataJSON = "metadata_json"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(ShopItemKind.self, forKey: .kind)
        titleI18n = try c.decodeIfPresent([String: String].self, forKey: .titleI18n) ?? [:]
        descriptionI18n = try c.decodeIfPresent([String: String].self, forKey: .descriptionI18n) ?? [:]
        assetKey = try c.decodeIfPresent(String.self, forKey: .assetKey) ?? ""
        regularPriceFish = try c.decode(Int.self, forKey: .regularPriceFish)
        proPriceFish = try c.decode(Int.self, forKey: .proPriceFish)
        salePriceFish = try c.decodeIfPresent(Int.self, forKey: .salePriceFish)
        saleUntil = try c.decodeIfPresent(Date.self, forKey: .saleUntil)
        isProExclusive = try c.decodeIfPresent(Bool.self, forKey: .isProExclusive) ?? false
        isAvailable = try c.decodeIfPresent(Bool.self, forKey: .isAvailable) ?? true
        stackable = try c.decodeIfPresent(Bool.self, forKey: .stackable) ?? false
        maxOwned = try c.decodeIfPresent(Int.self, forKey: .maxOwned)
        sortOrder = try c.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 100
        metadataJSON = try c.decodeIfPresent(String.self, forKey: .metadataJSON) ?? "{}"
    }

    public func title(language: String) -> String {
        Self.localizedValue(in: titleI18n, language: language) ?? id
    }

    public func detail(language: String) -> String {
        Self.localizedValue(in: descriptionI18n, language: language) ?? ""
    }

    private static func localizedValue(in map: [String: String], language: String) -> String? {
        let trimmed = language.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let prefix = String(lower.prefix(2))
        for candidate in [trimmed, lower, prefix, "en", "zh"] where !candidate.isEmpty {
            if let value = map[candidate]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
        }
        return nil
    }
}

public enum ItemPurchaseBlock: String, Equatable, Sendable {
    case unavailable
    case proRequired
    case insufficientFish
    case maxOwnedReached
    case invalidQuantity
}

public struct ItemPurchaseQuote: Equatable, Sendable {
    public var status: String
    public var unitPrice: Int
    public var totalPrice: Int
    public var quantity: Int
    public var acquiredVia: String
    public var block: ItemPurchaseBlock?

    public var canPurchase: Bool { block == nil && status == "purchased" }

    public init(
        status: String,
        unitPrice: Int,
        totalPrice: Int,
        quantity: Int,
        acquiredVia: String,
        block: ItemPurchaseBlock?
    ) {
        self.status = status
        self.unitPrice = unitPrice
        self.totalPrice = totalPrice
        self.quantity = quantity
        self.acquiredVia = acquiredVia
        self.block = block
    }
}

public enum ItemPricing {
    /// Quotes a generic `ShopItem` purchase, reusing `DualPrice` semantics plus timed sales and quantity caps.
    public static func quote(
        item: ShopItem,
        quantity: Int = 1,
        isPro: Bool,
        balance: Int,
        currentOwned: Int,
        now: Date = Date()
    ) -> ItemPurchaseQuote {
        if quantity < 1 || (!item.stackable && quantity > 1) {
            return ItemPurchaseQuote(
                status: "blocked",
                unitPrice: 0,
                totalPrice: 0,
                quantity: quantity,
                acquiredVia: "none",
                block: .invalidQuantity
            )
        }
        if !item.stackable && currentOwned >= 1 {
            return ItemPurchaseQuote(
                status: "already_owned",
                unitPrice: 0,
                totalPrice: 0,
                quantity: quantity,
                acquiredVia: "already_owned",
                block: nil
            )
        }
        if !item.isAvailable {
            return ItemPurchaseQuote(
                status: "blocked",
                unitPrice: 0,
                totalPrice: 0,
                quantity: quantity,
                acquiredVia: "none",
                block: .unavailable
            )
        }
        if let maxOwned = item.maxOwned, currentOwned + quantity > maxOwned {
            return ItemPurchaseQuote(
                status: "blocked",
                unitPrice: 0,
                totalPrice: 0,
                quantity: quantity,
                acquiredVia: "none",
                block: .maxOwnedReached
            )
        }
        if item.isProExclusive && !isPro {
            return ItemPurchaseQuote(
                status: "blocked",
                unitPrice: item.proPriceFish,
                totalPrice: item.proPriceFish * quantity,
                quantity: quantity,
                acquiredVia: "none",
                block: .proRequired
            )
        }

        let baseUnit = max(0, isPro ? item.proPriceFish : item.regularPriceFish)
        let saleActive: Bool = {
            guard let salePrice = item.salePriceFish, salePrice >= 0 else { return false }
            if let saleUntil = item.saleUntil { return saleUntil > now }
            return true
        }()

        let unitPrice: Int
        let via: String
        if saleActive, let salePrice = item.salePriceFish, salePrice < baseUnit {
            unitPrice = salePrice
            via = salePrice == 0 ? (isPro ? "pro_free" : "free_claim") : "sale"
        } else {
            unitPrice = baseUnit
            if isPro {
                via = unitPrice == 0 ? "pro_free" : "fish_pro_discount"
            } else {
                via = unitPrice == 0 ? "free_claim" : "fish_regular"
            }
        }

        let totalPrice = unitPrice * quantity
        if totalPrice > balance {
            return ItemPurchaseQuote(
                status: "blocked",
                unitPrice: unitPrice,
                totalPrice: totalPrice,
                quantity: quantity,
                acquiredVia: via,
                block: .insufficientFish
            )
        }

        return ItemPurchaseQuote(
            status: "purchased",
            unitPrice: unitPrice,
            totalPrice: totalPrice,
            quantity: quantity,
            acquiredVia: via,
            block: nil
        )
    }

    public struct BundleQuote: Equatable, Sendable {
        public var quote: ItemPurchaseQuote
        public var originalUnitPrice: Int
        public var ownedChildCount: Int
        public var totalChildCount: Int
        public var unownedChildIDs: [String]

        public init(
            quote: ItemPurchaseQuote,
            originalUnitPrice: Int,
            ownedChildCount: Int,
            totalChildCount: Int,
            unownedChildIDs: [String]
        ) {
            self.quote = quote
            self.originalUnitPrice = originalUnitPrice
            self.ownedChildCount = ownedChildCount
            self.totalChildCount = totalChildCount
            self.unownedChildIDs = unownedChildIDs
        }
    }

    /// Quotes a bundle purchase with dynamic price deduction for already-owned non-stackable child items.
    public static func quoteBundle(
        bundle: ShopItem,
        catalog: [ShopItem],
        ownedItemIDs: Set<String>,
        isPro: Bool,
        balance: Int,
        currentOwned: Int,
        now: Date = Date()
    ) -> BundleQuote {
        let baseQuote = quote(
            item: bundle,
            quantity: 1,
            isPro: isPro,
            balance: balance,
            currentOwned: currentOwned,
            now: now
        )
        let meta = RoomBundleMetadata.decode(bundle.metadataJSON)
        let childIDs = meta?.itemIDs ?? []
        if bundle.stackable || childIDs.isEmpty {
            return BundleQuote(
                quote: baseQuote,
                originalUnitPrice: baseQuote.unitPrice,
                ownedChildCount: 0,
                totalChildCount: childIDs.count,
                unownedChildIDs: childIDs
            )
        }

        let byID = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
        let unownedIDs = childIDs.filter { !ownedItemIDs.contains($0) }
        let ownedCount = childIDs.count - unownedIDs.count
        if unownedIDs.isEmpty {
            return BundleQuote(
                quote: ItemPurchaseQuote(
                    status: "already_owned",
                    unitPrice: 0,
                    totalPrice: 0,
                    quantity: 1,
                    acquiredVia: "already_owned",
                    block: nil
                ),
                originalUnitPrice: max(0, isPro ? bundle.proPriceFish : bundle.regularPriceFish),
                ownedChildCount: ownedCount,
                totalChildCount: childIDs.count,
                unownedChildIDs: []
            )
        }
        if baseQuote.block == .unavailable || baseQuote.block == .proRequired || baseQuote.block == .maxOwnedReached {
            return BundleQuote(
                quote: baseQuote,
                originalUnitPrice: baseQuote.unitPrice,
                ownedChildCount: ownedCount,
                totalChildCount: childIDs.count,
                unownedChildIDs: unownedIDs
            )
        }

        let baseUnit = max(0, isPro ? bundle.proPriceFish : bundle.regularPriceFish)
        let totalChildSum = childIDs.reduce(0) { sum, id in
            guard let child = byID[id] else { return sum }
            return sum + max(0, isPro ? child.proPriceFish : child.regularPriceFish)
        }
        let unownedChildSum = unownedIDs.reduce(0) { sum, id in
            guard let child = byID[id] else { return sum }
            return sum + max(0, isPro ? child.proPriceFish : child.regularPriceFish)
        }

        let deductedBase: Int
        if ownedCount > 0, totalChildSum > 0, baseUnit > 0 {
            let scaled = Int((Double(baseUnit) * Double(unownedChildSum) / Double(totalChildSum)).rounded())
            deductedBase = min(unownedChildSum, max(1, scaled))
        } else {
            deductedBase = baseUnit
        }

        let saleActive: Bool = {
            guard let salePrice = bundle.salePriceFish, salePrice >= 0 else { return false }
            if let saleUntil = bundle.saleUntil { return saleUntil > now }
            return true
        }()
        let finalUnit: Int
        let via: String
        if saleActive, let salePrice = bundle.salePriceFish, salePrice < deductedBase {
            finalUnit = salePrice
            via = salePrice == 0 ? (isPro ? "pro_free" : "free_claim") : "sale"
        } else {
            finalUnit = deductedBase
            if isPro {
                via = finalUnit == 0 ? "pro_free" : "fish_pro_discount"
            } else {
                via = finalUnit == 0 ? "free_claim" : "fish_regular"
            }
        }

        let finalQuote = finalUnit > balance
            ? ItemPurchaseQuote(
                status: "blocked",
                unitPrice: finalUnit,
                totalPrice: finalUnit,
                quantity: 1,
                acquiredVia: via,
                block: .insufficientFish
            )
            : ItemPurchaseQuote(
                status: "purchased",
                unitPrice: finalUnit,
                totalPrice: finalUnit,
                quantity: 1,
                acquiredVia: via,
                block: nil
            )
        return BundleQuote(
            quote: finalQuote,
            originalUnitPrice: baseUnit,
            ownedChildCount: ownedCount,
            totalChildCount: childIDs.count,
            unownedChildIDs: unownedIDs
        )
    }
}

public struct RewardRule: Codable, Equatable, Sendable {
    public var amount: Int
    public var dailyCap: Int

    public init(amount: Int, dailyCap: Int) {
        self.amount = amount
        self.dailyCap = dailyCap
    }

    enum CodingKeys: String, CodingKey {
        case amount
        case dailyCap = "daily_cap"
    }
}

public struct RewardRules: Codable, Equatable, Sendable {
    public var rules: [String: RewardRule]

    public init(rules: [String: RewardRule] = [:]) {
        self.rules = rules
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.rules = try container.decode([String: RewardRule].self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rules)
    }

    public subscript(reason: String) -> RewardRule? {
        rules[reason]
    }

    public func decide(
        reason: String,
        refID: String,
        earnedTodayForReason: Int,
        alreadyClaimed: Bool,
        idempotencyKey: String? = nil
    ) -> FishGrant? {
        guard !alreadyClaimed, let rule = rules[reason], rule.amount > 0 else { return nil }
        let room = max(0, rule.dailyCap - max(0, earnedTodayForReason))
        let fish = min(rule.amount, room)
        guard fish > 0 else { return nil }
        let key = idempotencyKey ?? "reward:\(reason):\(refID)"
        return FishGrant(
            delta: fish,
            reasonType: reason,
            idempotencyKey: key,
            refID: refID
        )
    }

    public static let p0Default = RewardRules(rules: [
        "quest": RewardRule(amount: 15, dailyCap: 35),
        "achievement": RewardRule(amount: 50, dailyCap: 500),
        "friend_greeting": RewardRule(amount: 5, dailyCap: 15),
        "adventure_return": RewardRule(amount: 30, dailyCap: 90),
        "adventure_reward": RewardRule(amount: 30, dailyCap: 90),
        "seasonal_event": RewardRule(amount: 80, dailyCap: 200),
        "gacha_refund": RewardRule(amount: 20, dailyCap: 120),
        "mood_jar": RewardRule(amount: 50, dailyCap: 50),
        "return_gift": RewardRule(amount: 30, dailyCap: 30),
        "penguin_energized_bonus": RewardRule(amount: 10, dailyCap: 10),
        "ad_fish_topup": RewardRule(amount: 15, dailyCap: 15),
        "penguin_level_gift": RewardRule(amount: 15, dailyCap: 300),
        "penguin_level_gift_double": RewardRule(amount: 30, dailyCap: 300)
    ])
}
