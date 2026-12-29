import Foundation
import PenguinCore
import StoreKit

enum Billing {
    static let annualID = "peelpage.pro.annual"
    static let annualWinbackID = "peelpage.pro.annual.winback"
    static let monthlyID = "peelpage.pro.monthly"
    static let weeklyID = "peelpage.pro.weekly"
    static let lifetimeID = "peelpage.pro.lifetime"
    static let starterPackID = "peelpage.pack.starter"

    static let proProductIDs = [annualID, annualWinbackID, monthlyID, weeklyID, lifetimeID]
    static let productIDs = proProductIDs
    static let allProductIDs = proProductIDs + [starterPackID]

    static let fallbackAnnualPrice: Decimal = Decimal(string: "29.99") ?? 29.99
    static let fallbackWinbackPrice: Decimal = Decimal(string: "19.99") ?? 19.99
    static let fallbackMonthlyPrice: Decimal = Decimal(string: "6.99") ?? 6.99
    static let fallbackWeeklyPrice: Decimal = Decimal(string: "3.99") ?? 3.99
    static let fallbackLifetimePrice: Decimal = Decimal(string: "99.99") ?? 99.99
    static let fallbackStarterPackPriceString = "$1.99"

    struct Offer: Identifiable {
        var id: String
        var fallbackPrice: String
        var titleKey: String
        var highlighted: Bool
    }

    static let offers: [Offer] = [
        Offer(id: annualID, fallbackPrice: "$29.99", titleKey: "paywall.annual", highlighted: true),
        Offer(id: monthlyID, fallbackPrice: "$6.99", titleKey: "paywall.monthly", highlighted: false),
        Offer(id: weeklyID, fallbackPrice: "$3.99", titleKey: "paywall.weekly", highlighted: false),
        Offer(id: lifetimeID, fallbackPrice: "$99.99", titleKey: "paywall.lifetime", highlighted: false)
    ]

    static let winbackOffer = Offer(
        id: annualWinbackID,
        fallbackPrice: "$19.99",
        titleKey: "paywallv2.winback.planTitle",
        highlighted: true
    )

    enum WinbackPolicy {
        private static let lastShownKey = "peel.paywall.winbackLastShownAt"

        static func shouldPresent(isPro: Bool, cooldownDays: Int = Int(PaywallPricingMath.winbackCooldownDays), now: Date = Date()) -> Bool {
            let timestamp = UserDefaults.standard.double(forKey: lastShownKey)
            let lastShown = timestamp > 0 ? Date(timeIntervalSince1970: timestamp) : nil
            return PaywallPricingMath.shouldShowWinback(
                isPro: isPro,
                lastShownAt: lastShown,
                now: now,
                cooldownDays: Double(max(1, cooldownDays))
            )
        }

        static func markPresented(now: Date = Date()) {
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: lastShownKey)
        }
    }

    @MainActor
    private static var updatesTask: Task<Void, Never>?

    @MainActor
    static func startTransactionObserver(app: AppModel) {
        guard updatesTask == nil else { return }
        updatesTask = Task { @MainActor [weak app] in
            for await result in Transaction.updates {
                guard let app else { break }
                guard case .verified(let transaction) = result,
                      allProductIDs.contains(transaction.productID) else {
                    continue
                }
                if let token = transaction.appAccountToken, !app.commerce.ownsStoreAccountToken(token) {
                    continue
                }
                if transaction.productID == starterPackID {
                    if transaction.revocationDate == nil {
                        let verified = await app.commerce.verifyAndGrantStarterPack(
                            signedTransactionJWS: result.jwsRepresentation
                        )
                        if verified {
                            await transaction.finish()
                        }
                    } else {
                        await transaction.finish()
                    }
                } else {
                    let ok = await applyAndVerify(
                        transaction,
                        signedJWS: result.jwsRepresentation,
                        to: app,
                        isAuthoritativeFullSync: false
                    )
                    if ok || transaction.revocationDate != nil {
                        await transaction.finish()
                    }
                }
            }
        }
    }

    @MainActor
    static func refresh(app: AppModel) async {
        let now = Date()
        var bestResult: (transaction: Transaction, jws: String)?
        var bestIsLifetime = false

        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  allProductIDs.contains(transaction.productID),
                  transaction.revocationDate == nil,
                  let token = transaction.appAccountToken,
                  app.commerce.ownsStoreAccountToken(token) else {
                continue
            }
            if transaction.productID == starterPackID {
                _ = await app.commerce.verifyAndGrantStarterPack(signedTransactionJWS: result.jwsRepresentation)
                continue
            }
            let isLifetime = transaction.productID == lifetimeID || transaction.productType == .nonConsumable
            if !isLifetime, let exp = transaction.expirationDate, exp <= now {
                continue
            }
            if isLifetime {
                bestResult = (transaction, result.jwsRepresentation)
                bestIsLifetime = true
                break
            }
            if bestResult == nil {
                bestResult = (transaction, result.jwsRepresentation)
            } else if let currentExp = bestResult?.transaction.expirationDate,
                      let candidateExp = transaction.expirationDate,
                      candidateExp > currentExp {
                bestResult = (transaction, result.jwsRepresentation)
            }
        }

        if let bestResult {
            if bestResult.transaction.productType == .autoRenewable,
               let subProduct = (try? await Product.products(for: [bestResult.transaction.productID]))?.first,
               let statuses = try? await subProduct.subscription?.status {
                let willAutoRenew = statuses.contains { status in
                    guard case .verified(let renewal) = status.renewalInfo else { return false }
                    return renewal.willAutoRenew
                }
                app.commerce.isProAutoRenewing = willAutoRenew
            } else {
                app.commerce.isProAutoRenewing = false
            }
            _ = await applyAndVerify(
                bestResult.transaction,
                signedJWS: bestResult.jws,
                to: app,
                isAuthoritativeFullSync: true
            )
        } else if !bestIsLifetime {
            app.commerce.isProAutoRenewing = false
            app.commerce.handleNoActiveStoreKitEntitlement()
        }
        TopOnAdManager.shared.updateCachedProStatus(app.commerce.isPro)
        await NotificationScheduler.shared.syncProExpiryReminders(
            status: app.commerce.membershipStatus(),
            languageCode: app.languageCode,
            quietMode: app.penguin.state.quietMode
        )
    }

    @MainActor
    @discardableResult
    static func purchase(_ product: Product, app: AppModel) async -> Bool {
        do {
            let account = try await app.commerce.billingAccountToken()
            let result = try await product.purchase(options: [.appAccountToken(account)])
            switch result {
            case .success(let verification):
                guard case .verified(let transaction) = verification,
                      transaction.appAccountToken == account,
                      account == UUID(uuidString: app.commerce.currentUserId) else {
                    app.showToast(app.text("paywall.unavailable"))
                    return false
                }
                if transaction.productID == starterPackID {
                    let verified = await app.commerce.verifyAndGrantStarterPack(
                        signedTransactionJWS: verification.jwsRepresentation
                    )
                    guard verified else {
                        app.showToast(app.text("paywall.unavailable"))
                        return false
                    }
                    await transaction.finish()
                    let txID = String(transaction.id)
                    let actualPrice = transaction.price ?? product.price
                    let priceDouble = NSDecimalNumber(decimal: actualPrice).doubleValue
                    let currency = transaction.currency?.identifier ?? product.priceFormatStyle.currencyCode
                    AnalyticsService.shared.track(
                        AnalyticsEventName.starterPackPurchaseSuccess,
                        properties: [AnalyticsParamKey.offerID: transaction.productID]
                    )
                    AnalyticsService.shared.trackPurchase(
                        productID: transaction.productID,
                        price: priceDouble,
                        currencyCode: currency,
                        transactionID: txID
                    )
                    AdjustAttributionManager.shared.trackEvent(
                        key: AdjustAttributionManager.eventStarterPackPurchase,
                        revenueAmount: priceDouble,
                        currencyCode: currency,
                        transactionId: txID
                    )
                    return true
                }
                let verified = await applyAndVerify(
                    transaction,
                    signedJWS: verification.jwsRepresentation,
                    to: app,
                    isAuthoritativeFullSync: false
                )
                guard verified else {
                    app.showToast(app.text("paywall.unavailable"))
                    return false
                }
                await transaction.finish()
                let isLifetime = transaction.productID == lifetimeID || transaction.productType == .nonConsumable
                app.commerce.isProAutoRenewing = !isLifetime
                TopOnAdManager.shared.updateCachedProStatus(app.commerce.isPro)
                let txID = String(transaction.id)
                let actualPrice = transaction.price ?? product.price
                let priceDouble = NSDecimalNumber(decimal: actualPrice).doubleValue
                let currency = transaction.currency?.identifier ?? product.priceFormatStyle.currencyCode
                AnalyticsService.shared.track(
                    AnalyticsEventName.paywallPurchaseSuccess,
                    properties: [
                        AnalyticsParamKey.offerID: transaction.productID,
                        AnalyticsParamKey.isLifetime: isLifetime ? "true" : "false"
                    ]
                )
                AnalyticsService.shared.trackPurchase(
                    productID: transaction.productID,
                    price: priceDouble,
                    currencyCode: currency,
                    transactionID: txID
                )
                if isLifetime {
                    AdjustAttributionManager.shared.trackEvent(
                        key: AdjustAttributionManager.eventLifetimePurchase,
                        revenueAmount: priceDouble,
                        currencyCode: currency,
                        transactionId: txID
                    )
                } else {
                    if actualPrice > 0 {
                        AdjustAttributionManager.shared.trackAppStoreSubscription(
                            price: actualPrice,
                            currencyCode: currency,
                            transactionId: txID,
                            transactionDate: transaction.purchaseDate,
                            salesRegion: Locale.current.region?.identifier
                        )
                    }
                    // Avoid double-reporting subscription revenue on Adjust (trackAppStoreSubscription carries verified revenue).
                    AdjustAttributionManager.shared.trackEvent(
                        key: AdjustAttributionManager.eventSubscriptionPurchase,
                        revenueAmount: nil,
                        currencyCode: nil,
                        transactionId: txID
                    )
                }
                await NotificationScheduler.shared.syncProExpiryReminders(
                    status: app.commerce.membershipStatus(),
                    languageCode: app.languageCode,
                    quietMode: app.penguin.state.quietMode
                )
                return true
            case .pending:
                app.showToast(app.text("paywallv2.loadingToast"))
                return false
            case .userCancelled:
                return false
            @unknown default:
                return false
            }
        } catch {
            app.showToast(app.text("paywall.unavailable"))
            return false
        }
    }

    @MainActor
    static func loadStarterPackDisplayPrice() async -> String {
        let fetched = (try? await Product.products(for: [starterPackID])) ?? []
        return fetched.first?.displayPrice ?? fallbackStarterPackPriceString
    }

    @MainActor
    @discardableResult
    static func purchaseStarterPack(app: AppModel) async -> Bool {
        let fetched = (try? await Product.products(for: [starterPackID])) ?? []
        guard let product = fetched.first else {
            app.showToast(app.text("paywallv2.loadingToast"))
            return false
        }
        return await purchase(product, app: app)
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

    @MainActor
    private static func applyAndVerify(
        _ transaction: Transaction,
        signedJWS: String?,
        to app: AppModel,
        isAuthoritativeFullSync: Bool
    ) async -> Bool {
        let lifetime = transaction.productID == lifetimeID || transaction.productType == .nonConsumable
        let notExpired = lifetime || (transaction.expirationDate.map { $0 > Date() } ?? false)
        let active = transaction.revocationDate == nil && notExpired
        return await app.commerce.verifyAndApplyStoreKit(
            active: active,
            expires: transaction.expirationDate,
            lifetime: lifetime && active,
            productID: transaction.productID,
            isAuthoritativeFullSync: isAuthoritativeFullSync,
            signedTransactionJWS: signedJWS
        )
    }
}
