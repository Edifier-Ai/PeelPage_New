package com.peelpage.penguinjournal.core.platform.billing

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import java.util.concurrent.ConcurrentHashMap

class BillingStateMachine(
    private val offers: List<ProSkuOffer>,
    private val gateway: BillingGateway,
    private val entitlementSink: BillingEntitlementSink,
    private val clockMillis: () -> Long = { System.currentTimeMillis() },
    private val purchaseTimeoutMillis: Long = DEFAULT_PURCHASE_TIMEOUT_MS
) {
    private val offersById: Map<String, ProSkuOffer> = offers.associateBy { it.productId }
    private val loadedProducts = ConcurrentHashMap<String, BillingProductOffer>()
    private val purchaseMutex = Mutex()
    private val pendingLock = Any()

    @Volatile
    private var pendingPurchaseResult: CompletableDeferred<BillingPurchaseOutcome>? = null

    internal val hasPendingDeferred: Boolean
        get() = synchronized(pendingLock) { pendingPurchaseResult != null }

    private val _localizedPrices = MutableStateFlow<Map<String, String>>(emptyMap())
    val localizedPrices: StateFlow<Map<String, String>> = _localizedPrices.asStateFlow()

    private val _productOffers = MutableStateFlow<Map<String, BillingProductOffer>>(emptyMap())
    val productOffers: StateFlow<Map<String, BillingProductOffer>> = _productOffers.asStateFlow()

    private val _catalogState = MutableStateFlow(BillingCatalogState.LOADING)
    val catalogState: StateFlow<BillingCatalogState> = _catalogState.asStateFlow()

    private val _hasPendingPurchase = MutableStateFlow(false)
    val hasPendingPurchase: StateFlow<Boolean> = _hasPendingPurchase.asStateFlow()

    private val _activeSubscriptionToken = MutableStateFlow<String?>(null)
    val activeSubscriptionToken: StateFlow<String?> = _activeSubscriptionToken.asStateFlow()

    private val _activeProductId = MutableStateFlow<String?>(null)
    val activeProductId: StateFlow<String?> = _activeProductId.asStateFlow()

    private val _isActiveAutoRenewing = MutableStateFlow(false)
    val isActiveAutoRenewing: StateFlow<Boolean> = _isActiveAutoRenewing.asStateFlow()

    private val _lastOutcome = MutableStateFlow<BillingPurchaseOutcome?>(null)
    val lastOutcome: StateFlow<BillingPurchaseOutcome?> = _lastOutcome.asStateFlow()

    suspend fun refreshProducts(): Map<String, String> {
        if (!gateway.isConnected) {
            if (_productOffers.value.isEmpty()) {
                _catalogState.value = BillingCatalogState.UNAVAILABLE
            }
            return _localizedPrices.value
        }
        if (_productOffers.value.isEmpty()) {
            _catalogState.value = BillingCatalogState.LOADING
        }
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
        val offerMap = LinkedHashMap<String, BillingProductOffer>(_productOffers.value)
        for (product in queried) {
            if (offersById.containsKey(product.productId)) {
                loadedProducts[product.productId] = product
                offerMap[product.productId] = product
                if (product.formattedPrice.isNotBlank()) {
                    priceMap[product.productId] = product.formattedPrice
                }
            }
        }
        _localizedPrices.value = priceMap
        _productOffers.value = offerMap
        _catalogState.value = if (offerMap.isNotEmpty()) {
            BillingCatalogState.LOADED
        } else {
            BillingCatalogState.UNAVAILABLE
        }
        return priceMap
    }

    suspend fun startPurchase(
        offer: ProSkuOffer,
        hasActivity: Boolean,
        replacementMode: Int = DEFAULT_REPLACEMENT_MODE
    ): BillingPurchaseOutcome =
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

            val existingSubToken = _activeSubscriptionToken.value
            val existingProductId = _activeProductId.value
            val replacement = if (
                product.productType == BillingProductType.SUBS &&
                !existingSubToken.isNullOrBlank() &&
                existingProductId != null &&
                existingProductId != product.productId
            ) {
                BillingSubscriptionReplacement(
                    oldPurchaseToken = existingSubToken,
                    replacementMode = replacementMode
                )
            } else {
                null
            }

            val deferred = CompletableDeferred<BillingPurchaseOutcome>()
            synchronized(pendingLock) {
                pendingPurchaseResult?.complete(BillingPurchaseOutcome.USER_CANCELED)
                pendingPurchaseResult = deferred
            }

            try {
                val launchStatus = gateway.launchPurchaseFlow(
                    productId = product.productId,
                    productType = product.productType,
                    offerToken = product.offerToken,
                    replacement = replacement
                )

                when (launchStatus) {
                    BillingResponseStatus.OK -> {
                        val outcome = withTimeoutOrNull(purchaseTimeoutMillis) {
                            deferred.await()
                        } ?: BillingPurchaseOutcome.USER_CANCELED
                        recordOutcome(outcome)
                    }
                    BillingResponseStatus.USER_CANCELED -> {
                        recordOutcome(BillingPurchaseOutcome.USER_CANCELED)
                    }
                    BillingResponseStatus.ITEM_ALREADY_OWNED -> {
                        clearPendingDeferred(deferred)
                        val restoreStatus = restorePurchasesWithStatus()
                        val outcome = when (restoreStatus) {
                            BillingRestoreStatus.RESTORED -> BillingPurchaseOutcome.ALREADY_OWNED
                            BillingRestoreStatus.PENDING -> BillingPurchaseOutcome.PENDING
                            BillingRestoreStatus.ACCOUNT_CONFLICT -> BillingPurchaseOutcome.ACCOUNT_CONFLICT
                            BillingRestoreStatus.VERIFICATION_FAILED -> BillingPurchaseOutcome.VERIFICATION_FAILED
                            BillingRestoreStatus.NO_ACTIVE_PURCHASES,
                            BillingRestoreStatus.SERVICE_UNAVAILABLE -> BillingPurchaseOutcome.ERROR
                        }
                        recordOutcome(outcome)
                    }
                    BillingResponseStatus.SERVICE_UNAVAILABLE -> {
                        recordOutcome(BillingPurchaseOutcome.UNAVAILABLE)
                    }
                    BillingResponseStatus.DEVELOPER_ERROR,
                    BillingResponseStatus.ERROR -> {
                        recordOutcome(BillingPurchaseOutcome.ERROR)
                    }
                }
            } finally {
                clearPendingDeferred(deferred)
            }
        }

    suspend fun onPurchasesUpdated(update: BillingPurchaseUpdate): BillingPurchaseOutcome {
        val outcome = when (update.status) {
            BillingResponseStatus.OK -> processPurchases(update.purchases).outcome
            BillingResponseStatus.USER_CANCELED -> BillingPurchaseOutcome.USER_CANCELED
            BillingResponseStatus.ITEM_ALREADY_OWNED -> when (restorePurchasesWithStatus()) {
                BillingRestoreStatus.RESTORED -> BillingPurchaseOutcome.ALREADY_OWNED
                BillingRestoreStatus.PENDING -> BillingPurchaseOutcome.PENDING
                BillingRestoreStatus.ACCOUNT_CONFLICT -> BillingPurchaseOutcome.ACCOUNT_CONFLICT
                BillingRestoreStatus.VERIFICATION_FAILED -> BillingPurchaseOutcome.VERIFICATION_FAILED
                BillingRestoreStatus.NO_ACTIVE_PURCHASES,
                BillingRestoreStatus.SERVICE_UNAVAILABLE -> BillingPurchaseOutcome.ERROR
            }
            BillingResponseStatus.SERVICE_UNAVAILABLE -> BillingPurchaseOutcome.UNAVAILABLE
            BillingResponseStatus.DEVELOPER_ERROR,
            BillingResponseStatus.ERROR -> BillingPurchaseOutcome.ERROR
        }
        recordOutcome(outcome)
        completePendingDeferred(outcome)
        return outcome
    }

    suspend fun restorePurchases(): Boolean =
        restorePurchasesWithStatus() == BillingRestoreStatus.RESTORED

    suspend fun restorePurchasesWithStatus(): BillingRestoreStatus {
        if (!gateway.isConnected) return BillingRestoreStatus.SERVICE_UNAVAILABLE
        val subsResult = gateway.queryActivePurchases(BillingProductType.SUBS)
        val inAppResult = gateway.queryActivePurchases(BillingProductType.INAPP)
        val authoritativeFullSync = subsResult.ok && inAppResult.ok
        val combined = subsResult.purchases + inAppResult.purchases
        val processed = processPurchases(combined, isAuthoritativeFullSync = authoritativeFullSync)
        if (processed.outcome == BillingPurchaseOutcome.PURCHASED) {
            return BillingRestoreStatus.RESTORED
        }
        if (processed.outcome == BillingPurchaseOutcome.PENDING) {
            return BillingRestoreStatus.PENDING
        }
        if (processed.outcome == BillingPurchaseOutcome.ACCOUNT_CONFLICT) {
            return BillingRestoreStatus.ACCOUNT_CONFLICT
        }
        if (processed.outcome == BillingPurchaseOutcome.VERIFICATION_FAILED) {
            return BillingRestoreStatus.VERIFICATION_FAILED
        }
        val authoritativeEmpty = authoritativeFullSync && !processed.sawAckFailure
        if (authoritativeEmpty) {
            _hasPendingPurchase.value = false
            _activeSubscriptionToken.value = null
            _activeProductId.value = null
            _isActiveAutoRenewing.value = false
            entitlementSink.revokeStoreProEntitlement()
            return BillingRestoreStatus.NO_ACTIVE_PURCHASES
        }
        return if (!authoritativeFullSync) {
            BillingRestoreStatus.SERVICE_UNAVAILABLE
        } else {
            BillingRestoreStatus.VERIFICATION_FAILED
        }
    }

    fun onDisconnected() {
        loadedProducts.clear()
        if (_productOffers.value.isEmpty()) {
            _catalogState.value = BillingCatalogState.UNAVAILABLE
        }
        completePendingDeferred(BillingPurchaseOutcome.UNAVAILABLE)
    }

    private data class VerifiedPurchaseMatch(
        val offer: ProSkuOffer,
        val purchase: BillingPurchaseRecord,
        val verification: BillingEntitlementVerification
    )

    private data class ProcessPurchasesResult(
        val outcome: BillingPurchaseOutcome,
        val sawAckFailure: Boolean
    )

    private suspend fun processPurchases(
        purchases: List<BillingPurchaseRecord>,
        isAuthoritativeFullSync: Boolean = false
    ): ProcessPurchasesResult {
        val verifiedMatches = ArrayList<VerifiedPurchaseMatch>()
        var sawPending = false
        var sawAckFailure = false
        var sawAccountConflict = false
        var sawVerificationFailure = false

        for (purchase in purchases) {
            val matchedOffer = resolveMatchedOffer(purchase) ?: continue
            if (!entitlementSink.acceptsAccount(purchase.accountId)) {
                sawAccountConflict = true
                continue
            }
            when (purchase.state) {
                BillingPurchaseState.PURCHASED -> {
                    if (purchase.purchaseToken.isBlank()) {
                        sawAckFailure = true
                        continue
                    }
                    val verification = entitlementSink.verifyStorePurchase(
                        productId = matchedOffer.productId,
                        purchaseToken = purchase.purchaseToken
                    )
                    when (verification.status) {
                        BillingEntitlementVerifyStatus.ACCOUNT_CONFLICT -> {
                            sawAccountConflict = true
                        }
                        BillingEntitlementVerifyStatus.RETRYABLE_ERROR -> {
                            sawVerificationFailure = true
                        }
                        BillingEntitlementVerifyStatus.VERIFIED -> {
                            val acknowledged = if (purchase.isAcknowledged || verification.serverAcknowledged) {
                                true
                            } else {
                                gateway.acknowledgePurchase(purchase.purchaseToken)
                            }
                            if (!acknowledged) {
                                sawAckFailure = true
                            } else if (verification.isActive) {
                                verifiedMatches += VerifiedPurchaseMatch(matchedOffer, purchase, verification)
                            }
                        }
                    }
                }
                BillingPurchaseState.PENDING -> {
                    sawPending = true
                }
                BillingPurchaseState.UNSPECIFIED -> Unit
            }
        }

        if (verifiedMatches.isNotEmpty()) {
            val strongest = selectStrongestMatch(verifiedMatches)
            val proSource = if (strongest.offer.isLifetime) "lifetime" else "subscription"
            val expiresAtMillis = strongest.verification.verifiedExpiresAtMillis
                ?: computeExpiresAtMillis(strongest.offer, strongest.purchase)
            val activeSubMatch = verifiedMatches.firstOrNull { !it.offer.isLifetime }
            _activeSubscriptionToken.value = activeSubMatch?.purchase?.purchaseToken
            _activeProductId.value = strongest.offer.productId
            _isActiveAutoRenewing.value = !strongest.offer.isLifetime && strongest.purchase.isAutoRenewing
            entitlementSink.grantProEntitlement(
                proSource = proSource,
                expiresAtMillis = expiresAtMillis,
                productId = strongest.offer.productId,
                purchaseToken = strongest.purchase.purchaseToken,
                isAuthoritativeFullSync = isAuthoritativeFullSync,
                isAutoRenewing = !strongest.offer.isLifetime && strongest.purchase.isAutoRenewing,
                isRestore = isAuthoritativeFullSync
            )
            _hasPendingPurchase.value = false
            return ProcessPurchasesResult(BillingPurchaseOutcome.PURCHASED, sawAckFailure = false)
        }

        if (sawPending) {
            _hasPendingPurchase.value = true
            return ProcessPurchasesResult(BillingPurchaseOutcome.PENDING, sawAckFailure = sawAckFailure)
        }
        if (sawAccountConflict) {
            return ProcessPurchasesResult(BillingPurchaseOutcome.ACCOUNT_CONFLICT, sawAckFailure = sawAckFailure)
        }
        if (sawVerificationFailure) {
            return ProcessPurchasesResult(BillingPurchaseOutcome.VERIFICATION_FAILED, sawAckFailure = sawAckFailure)
        }

        return ProcessPurchasesResult(BillingPurchaseOutcome.ERROR, sawAckFailure = sawAckFailure)
    }

    private fun computeExpiresAtMillis(
        offer: ProSkuOffer,
        purchase: BillingPurchaseRecord
    ): Long? {
        val durationDays = offer.durationDays ?: return null
        val durationMillis = durationDays.toLong() * DAY_MILLIS
        val now = clockMillis()
        val offlineGraceExpiry = now + RENEWAL_OFFLINE_GRACE_DAYS * DAY_MILLIS
        if (purchase.purchaseTimeMillis <= 0L) {
            return offlineGraceExpiry
        }
        val firstPeriodEnd = purchase.purchaseTimeMillis + durationMillis
        return if (!purchase.isAutoRenewing) {
            if (firstPeriodEnd > now) {
                firstPeriodEnd
            } else {
                val elapsedCycles = ((now - purchase.purchaseTimeMillis) / durationMillis) + 1L
                val currentCycleEnd = purchase.purchaseTimeMillis + elapsedCycles * durationMillis
                minOf(currentCycleEnd, offlineGraceExpiry)
            }
        } else {
            maxOf(firstPeriodEnd, offlineGraceExpiry)
        }
    }

    private fun resolveMatchedOffer(purchase: BillingPurchaseRecord): ProSkuOffer? {
        for (pid in purchase.productIds) {
            offersById[pid]?.let { return it }
        }
        return null
    }

    private fun selectStrongestMatch(matched: List<VerifiedPurchaseMatch>): VerifiedPurchaseMatch =
        matched.firstOrNull { it.offer.isLifetime }
            ?: matched.maxByOrNull { it.offer.durationDays ?: Int.MAX_VALUE }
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
        const val RENEWAL_OFFLINE_GRACE_DAYS = 7L
        const val DEFAULT_PURCHASE_TIMEOUT_MS = 5L * 60L * 1000L
        const val DEFAULT_REPLACEMENT_MODE = 1
    }
}
