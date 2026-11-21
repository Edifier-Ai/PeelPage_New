import StoreKit

enum Billing {
    static let annualID = "peelpage.pro.annual"
    static let monthlyID = "peelpage.pro.monthly"
    static let weeklyID = "peelpage.pro.weekly"
    static let lifetimeID = "peelpage.pro.lifetime"
    static let productIDs = [annualID, monthlyID, weeklyID, lifetimeID]

    struct Offer: Identifiable {
        var id: String
        var fallbackPrice: String
        var titleKey: String
        var highlighted: Bool
    }

    static let offers: [Offer] = [
        Offer(id: annualID, fallbackPrice: "$29.99", titleKey: "paywall.annual", highlighted: true),
        Offer(id: monthlyID, fallbackPrice: "$4.99", titleKey: "paywall.monthly", highlighted: false),
        Offer(id: weeklyID, fallbackPrice: "$1.99", titleKey: "paywall.weekly", highlighted: false),
        Offer(id: lifetimeID, fallbackPrice: "$79.99", titleKey: "paywall.lifetime", highlighted: false)
    ]

    @MainActor
    static func refresh(app: AppModel) async {
        for await result in Transaction.currentEntitlements {
            guard let transaction = verified(result), productIDs.contains(transaction.productID) else { continue }
            apply(transaction, to: app)
            return
        }
    }

    @MainActor
    static func purchase(_ product: Product, app: AppModel) async {
        do {
            let result = try await product.purchase()
            guard case .success(let verification) = result, let transaction = verified(verification) else { return }
            await transaction.finish()
            apply(transaction, to: app)
        } catch {
            app.showToast(app.text("paywall.unavailable"))
        }
    }

    @MainActor
    static func restore(app: AppModel) async {
        do {
            try await AppStore.sync()
        } catch {
            app.showToast(app.text("paywall.unavailable"))
            return
        }
        await refresh(app: app)
    }

    private static func verified<T>(_ result: VerificationResult<T>) -> T? {
        guard case .verified(let value) = result else { return nil }
        return value
    }

    @MainActor
    private static func apply(_ transaction: Transaction, to app: AppModel) {
        let lifetime = transaction.productID == lifetimeID || transaction.productType == .nonConsumable
        let active = transaction.revocationDate == nil
        app.commerce.applyStoreKit(active: active, expires: transaction.expirationDate, lifetime: lifetime && active)
    }
}
