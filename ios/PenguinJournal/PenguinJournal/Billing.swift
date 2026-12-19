import Foundation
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
    private static var updatesTask: Task<Void, Never>?

    @MainActor
    static func startTransactionObserver(app: AppModel) {
        guard updatesTask == nil else { return }
        updatesTask = Task { @MainActor [weak app] in
            for await result in Transaction.updates {
                guard let app else { break }
                guard let transaction = verified(result),
                      productIDs.contains(transaction.productID) else {
                    continue
                }
                await transaction.finish()
                await refresh(app: app)
            }
        }
    }

    @MainActor
    static func refresh(app: AppModel) async {
        let now = Date()
        var bestTransaction: Transaction?
        var bestIsLifetime = false

        for await result in Transaction.currentEntitlements {
            guard let transaction = verified(result),
                  productIDs.contains(transaction.productID),
                  transaction.revocationDate == nil else {
                continue
            }
            let isLifetime = transaction.productID == lifetimeID || transaction.productType == .nonConsumable
            if !isLifetime, let exp = transaction.expirationDate, exp <= now {
                continue
            }
            if isLifetime {
                bestTransaction = transaction
                bestIsLifetime = true
                break
            }
            if bestTransaction == nil {
                bestTransaction = transaction
            } else if let currentExp = bestTransaction?.expirationDate,
                      let candidateExp = transaction.expirationDate,
                      candidateExp > currentExp {
                bestTransaction = transaction
            }
        }

        if let bestTransaction {
            apply(bestTransaction, to: app, isAuthoritativeFullSync: true)
        } else if !bestIsLifetime {
            app.commerce.handleNoActiveStoreKitEntitlement()
        }
    }

    @MainActor
    static func purchase(_ product: Product, app: AppModel) async {
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                guard let transaction = verified(verification) else {
                    app.showToast(app.text("paywall.unavailable"))
                    return
                }
                await transaction.finish()
                apply(transaction, to: app, isAuthoritativeFullSync: false)
                let isLifetime = transaction.productID == lifetimeID || transaction.productType == .nonConsumable
                AnalyticsService.shared.track(
                    AnalyticsEventName.paywallPurchaseSuccess,
                    properties: [
                        AnalyticsParamKey.offerID: transaction.productID,
                        AnalyticsParamKey.isLifetime: isLifetime ? "true" : "false"
                    ]
                )
            case .pending:
                app.showToast(app.text("paywallv2.loadingToast"))
            case .userCancelled:
                return
            @unknown default:
                return
            }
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
    private static func apply(
        _ transaction: Transaction,
        to app: AppModel,
        isAuthoritativeFullSync: Bool
    ) {
        let lifetime = transaction.productID == lifetimeID || transaction.productType == .nonConsumable
        let notExpired = lifetime || (transaction.expirationDate.map { $0 > Date() } ?? true)
        let active = transaction.revocationDate == nil && notExpired
        app.commerce.applyStoreKit(
            active: active,
            expires: transaction.expirationDate,
            lifetime: lifetime && active,
            productID: transaction.productID,
            isAuthoritativeFullSync: isAuthoritativeFullSync
        )
    }
}
