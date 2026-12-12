package com.peelpage.penguinjournal.core.platform.billing

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.util.concurrent.ConcurrentHashMap

class BillingStateMachine(
    private val offers: List<ProSkuOffer>,
    private val gateway: BillingGateway,
    private val entitlementSink: BillingEntitlementSink,
    private val clockMillis: () -> Long = { System.currentTimeMillis() }
) {
    private val offersById: Map<String, ProSkuOffer> = offers.associateBy { it.productId }
    private val loadedProducts = ConcurrentHashMap<String, BillingProductOffer>()
    private val purchaseMutex = Mutex()
    private val pendingLock = Any()

    @Volatile
    private var pendingPurchaseResult: CompletableDeferred<BillingPurchaseOutcome>? = null

    private val _localizedPrices = MutableStateFlow<Map<String, String>>(emptyMap())
    val localizedPrices: StateFlow<Map<String, String>> = _localizedPrices.asStateFlow()

    private val _hasPendingPurchase = MutableStateFlow(false)
    val hasPendingPurchase: StateFlow<Boolean> = _hasPendingPurchase.asStateFlow()

    private val _lastOutcome = MutableStateFlow<BillingPurchaseOutcome?>(null)
    val lastOutcome: StateFlow<BillingPurchaseOutcome?> = _lastOutcome.asStateFlow()

    suspend fun refreshProducts(): Map<String, String> {
        if (!gateway.isConnected) return _localizedPrices.value
        val subIds = offers.filter { !it.isLifetime }.map { it.productId }
        val inAppIds = offers.filter { it.isLifetime }.map { it.productId }

        val queried = ArrayList<BillingProductOffer>(offers.size)
        if (subIds.isNotEmpty()) {
            queried += gateway.queryProducts(BillingProductType.SUBS, subIds)
        }
        if (inAppIds.isNotEmpty()) {
            queried += gateway.queryProducts(BillingProductType.INAPP, inAppIds)
        }

        val priceMap = LinkedHashMap<String, String>(_localizedPrices.value)
        for (product in queried) {
            if (offersById.containsKey(product.productId)) {
                loadedProducts[product.productId] = product
                if (product.formattedPrice.isNotBlank()) {
                    priceMap[product.productId] = product.formattedPrice
                }
            }
        }
        _localizedPrices.value = priceMap
        return priceMap
    }

    suspend fun startPurchase(offer: ProSkuOffer, hasActivity: Boolean): BillingPurchaseOutcome =
        purchaseMutex.withLock {
            if (!hasActivity || !gateway.isConnected) {
                return@withLock recordOutcome(BillingPurchaseOutcome.UNAVAILABLE)
            }
            if (!offersById.containsKey(offer.productId)) {
                return@withLock recordOutcome(BillingPurchaseOutcome.UNAVAILABLE)
            }

            var product = loadedProducts[offer.productId]
            if (product == null) {
                refreshProducts()
                product = loadedProducts[offer.productId]
            }
            if (product == null) {
                return@withLock recordOutcome(BillingPurchaseOutcome.UNAVAILABLE)
            }
            if (product.productType == BillingProductType.SUBS && product.offerToken.isNullOrBlank()) {
                return@withLock recordOutcome(BillingPurchaseOutcome.UNAVAILABLE)
            }

            val deferred = CompletableDeferred<BillingPurchaseOutcome>()
            synchronized(pendingLock) {
                pendingPurchaseResult?.complete(BillingPurchaseOutcome.USER_CANCELED)
                pendingPurchaseResult = deferred
            }

            val launchStatus = gateway.launchPurchaseFlow(
                productId = product.productId,
                productType = product.productType,
                offerToken = product.offerToken
            )

            when (launchStatus) {
                BillingResponseStatus.OK -> {
                    val outcome = deferred.await()
                    recordOutcome(outcome)
                }
                BillingResponseStatus.USER_CANCELED -> {
                    clearPendingDeferred(deferred)
                    recordOutcome(BillingPurchaseOutcome.USER_CANCELED)
                }
                BillingResponseStatus.ITEM_ALREADY_OWNED -> {
                    clearPendingDeferred(deferred)
                    val restored = restorePurchases()
                    val outcome = if (restored) {
                        BillingPurchaseOutcome.ALREADY_OWNED
                    } else {
                        BillingPurchaseOutcome.ERROR
                    }
                    recordOutcome(outcome)
                }
                BillingResponseStatus.SERVICE_UNAVAILABLE -> {
                    clearPendingDeferred(deferred)
                    recordOutcome(BillingPurchaseOutcome.UNAVAILABLE)
                }
                BillingResponseStatus.DEVELOPER_ERROR,
                BillingResponseStatus.ERROR -> {
                    clearPendingDeferred(deferred)
                    recordOutcome(BillingPurchaseOutcome.ERROR)
                }
            }
        }

    suspend fun onPurchasesUpdated(update: BillingPurchaseUpdate): BillingPurchaseOutcome {
        val outcome = when (update.status) {
            BillingResponseStatus.OK -> processPurchases(update.purchases)
            BillingResponseStatus.USER_CANCELED -> BillingPurchaseOutcome.USER_CANCELED
            BillingResponseStatus.ITEM_ALREADY_OWNED -> {
                if (restorePurchases()) BillingPurchaseOutcome.ALREADY_OWNED else BillingPurchaseOutcome.ERROR
            }
            BillingResponseStatus.SERVICE_UNAVAILABLE -> BillingPurchaseOutcome.UNAVAILABLE
            BillingResponseStatus.DEVELOPER_ERROR,
            BillingResponseStatus.ERROR -> BillingPurchaseOutcome.ERROR
        }
        recordOutcome(outcome)
        completePendingDeferred(outcome)
        return outcome
    }

    suspend fun restorePurchases(): Boolean {
        if (!gateway.isConnected) return false
        val subs = gateway.queryActivePurchases(BillingProductType.SUBS)
        val inApps = gateway.queryActivePurchases(BillingProductType.INAPP)
        val combined = subs + inApps
        return processPurchases(combined) == BillingPurchaseOutcome.PURCHASED
    }

    fun onDisconnected() {
        loadedProducts.clear()
        completePendingDeferred(BillingPurchaseOutcome.UNAVAILABLE)
    }

    private suspend fun processPurchases(purchases: List<BillingPurchaseRecord>): BillingPurchaseOutcome {
        val verifiedOffers = ArrayList<ProSkuOffer>()
        var sawPending = false

        for (purchase in purchases) {
            val matchedOffer = resolveMatchedOffer(purchase) ?: continue
            when (purchase.state) {
                BillingPurchaseState.PURCHASED -> {
                    val acknowledged = if (purchase.isAcknowledged) {
                        true
                    } else if (purchase.purchaseToken.isNotBlank()) {
                        gateway.acknowledgePurchase(purchase.purchaseToken)
                    } else {
                        false
                    }
                    if (acknowledged) {
                        verifiedOffers += matchedOffer
                    }
                }
                BillingPurchaseState.PENDING -> {
                    sawPending = true
                }
                BillingPurchaseState.UNSPECIFIED -> Unit
            }
        }

        if (verifiedOffers.isNotEmpty()) {
            val strongest = selectStrongestOffer(verifiedOffers)
            val proSource = if (strongest.isLifetime) "lifetime" else "subscription"
            val expiresAtMillis = strongest.durationDays?.let { clockMillis() + it * DAY_MILLIS }
            entitlementSink.grantProEntitlement(
                proSource = proSource,
                expiresAtMillis = expiresAtMillis,
                productId = strongest.productId
            )
            _hasPendingPurchase.value = false
            return BillingPurchaseOutcome.PURCHASED
        }

        if (sawPending) {
            _hasPendingPurchase.value = true
            return BillingPurchaseOutcome.PENDING
        }

        return BillingPurchaseOutcome.ERROR
    }

    private fun resolveMatchedOffer(purchase: BillingPurchaseRecord): ProSkuOffer? {
        for (pid in purchase.productIds) {
            offersById[pid]?.let { return it }
        }
        return null
    }

    private fun selectStrongestOffer(matched: List<ProSkuOffer>): ProSkuOffer =
        matched.firstOrNull { it.isLifetime }
            ?: matched.maxByOrNull { it.durationDays ?: Int.MAX_VALUE }
            ?: matched.first()

    private fun recordOutcome(outcome: BillingPurchaseOutcome): BillingPurchaseOutcome {
        _lastOutcome.value = outcome
        return outcome
    }

    private fun clearPendingDeferred(target: CompletableDeferred<BillingPurchaseOutcome>) {
        synchronized(pendingLock) {
            if (pendingPurchaseResult === target) {
                pendingPurchaseResult = null
            }
        }
    }

    private fun completePendingDeferred(outcome: BillingPurchaseOutcome) {
        val pending = synchronized(pendingLock) {
            val cur = pendingPurchaseResult
            pendingPurchaseResult = null
            cur
        }
        pending?.complete(outcome)
    }

    companion object {
        private const val DAY_MILLIS = 86_400_000L
    }
}
