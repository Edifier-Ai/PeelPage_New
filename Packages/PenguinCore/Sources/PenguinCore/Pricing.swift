import Foundation

public struct PackPrice: Equatable, Sendable {
    public var regularPriceFish: Int
    public var proPriceFish: Int
    public var isProExclusive: Bool
    public var isAvailable: Bool

    public init(
        regularPriceFish: Int,
        proPriceFish: Int,
        isProExclusive: Bool,
        isAvailable: Bool = true
    ) {
        self.regularPriceFish = regularPriceFish
        self.proPriceFish = proPriceFish
        self.isProExclusive = isProExclusive
        self.isAvailable = isAvailable
    }
}

public enum PurchaseBlock: String, Equatable, Sendable {
    case unavailable
    case proRequired
    case insufficientFish
}

public struct PurchaseQuote: Equatable, Sendable {
    public var status: String
    public var finalPrice: Int
    public var acquiredVia: String
    public var block: PurchaseBlock?

    public var canPurchase: Bool { block == nil && status == "purchased" }

    public init(status: String, finalPrice: Int, acquiredVia: String, block: PurchaseBlock?) {
        self.status = status
        self.finalPrice = finalPrice
        self.acquiredVia = acquiredVia
        self.block = block
    }
}

public enum DualPrice {
    /// Mirrors `purchase_sticker_pack`. Callers still have to run the balance mutation atomically.
    public static func quote(pack: PackPrice, isPro: Bool, balance: Int, alreadyOwned: Bool) -> PurchaseQuote {
        if alreadyOwned {
            return PurchaseQuote(status: "already_owned", finalPrice: 0, acquiredVia: "already_owned", block: nil)
        }
        if !pack.isAvailable {
            return PurchaseQuote(status: "blocked", finalPrice: 0, acquiredVia: "none", block: .unavailable)
        }
        if pack.isProExclusive && !isPro {
            return PurchaseQuote(status: "blocked", finalPrice: pack.proPriceFish, acquiredVia: "none", block: .proRequired)
        }

        let price = isPro ? pack.proPriceFish : pack.regularPriceFish
        let via: String
        if isPro {
            via = price == 0 ? "pro_free" : "fish_pro_discount"
        } else {
            via = price == 0 ? "free_claim" : "fish_regular"
        }
        if price > balance {
            return PurchaseQuote(status: "blocked", finalPrice: price, acquiredVia: via, block: .insufficientFish)
        }
        return PurchaseQuote(status: "purchased", finalPrice: price, acquiredVia: via, block: nil)
    }

    public static func isProActive(isPro: Bool, expiresAt: Date?, now: Date) -> Bool {
        guard isPro else { return false }
        guard let expiresAt else { return true }
        return expiresAt > now
    }
}
