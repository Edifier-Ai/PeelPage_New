package com.peelpage.penguinjournal.core.platform.billing

import android.app.Activity
import android.content.Context
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.PurchasesUpdatedListener
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.supabase.ProReceiptVerificationStatus
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.lang.ref.WeakReference
import java.net.URLEncoder
import java.util.concurrent.ConcurrentHashMap
import kotlin.coroutines.resume

data class ProSkuOffer(
    val productId: String,
    val titleKey: String,
    val fallbackPrice: String,
    val ctaKey: String,
    val renewNoticeKey: String,
    val isLifetime: Boolean,
    val hasFreeTrial: Boolean,
    val durationDays: Int?
)

class BillingClientWrapper(
    context: Context,
    private val appStore: PeelAppStore
) {
    private val appContext = context.applicationContext
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private val _isPlayBillingConnected = MutableStateFlow(false)
    val isPlayBillingConnected: StateFlow<Boolean> = _isPlayBillingConnected.asStateFlow()

    private val _starterPackPrice = MutableStateFlow(STARTER_PACK_FALLBACK_PRICE)
    val starterPackPrice: StateFlow<String> = _starterPackPrice.asStateFlow()

    private val productDetailsCache = ConcurrentHashMap<String, ProductDetails>()
    private val purchaseRecordCache = ConcurrentHashMap<String, BillingPurchaseRecord>()
    private val trackedPurchasePrefs = appContext.getSharedPreferences(PREFS_TRACKED_PURCHASES, Context.MODE_PRIVATE)
    private val purchaseCallMutex = Mutex()
    private val connectionLock = Any()
    private var connectionDeferred: CompletableDeferred<Boolean>? = null
    private var starterPackPurchaseDeferred: CompletableDeferred<BillingPurchaseOutcome>? = null
    private var reconnectAttempt: Int = 0
    private var reconnectJob: Job? = null

    @Volatile
    var onVerifiedPurchaseCompleted: ((VerifiedPurchaseAnalyticsEvent) -> Unit)? = null

    @Volatile
    private var activePurchaseActivityRef: WeakReference<Activity>? = null

    private val entitlementSink = object : BillingEntitlementSink {
        override suspend fun acceptsAccount(accountId: String?): Boolean =
            appStore.acceptsBillingAccountId(accountId)

        override suspend fun verifyStorePurchase(
            productId: String,
            purchaseToken: String
        ): BillingEntitlementVerification {
            val remoteResult = appStore.verifyStoreProPurchase(
                productId = productId,
                purchaseToken = purchaseToken
            )
            if (remoteResult == null) {
                return if (!appStore.remoteClient.isConfigured) {
                    BillingEntitlementVerification(
                        status = BillingEntitlementVerifyStatus.VERIFIED,
                        serverAcknowledged = false,
                        verifiedExpiresAtMillis = null,
                        isActive = true
                    )
                } else {
                    BillingEntitlementVerification(
                        status = BillingEntitlementVerifyStatus.RETRYABLE_ERROR
                    )
                }
            }
            return when (remoteResult.status) {
                ProReceiptVerificationStatus.VERIFIED -> BillingEntitlementVerification(
                    status = BillingEntitlementVerifyStatus.VERIFIED,
                    serverAcknowledged = remoteResult.acknowledged,
                    verifiedExpiresAtMillis = remoteResult.expiresAtEpochMillis,
                    isActive = remoteResult.active ?: true
                )
                ProReceiptVerificationStatus.ACCOUNT_CONFLICT -> BillingEntitlementVerification(
                    status = BillingEntitlementVerifyStatus.ACCOUNT_CONFLICT
                )
                ProReceiptVerificationStatus.REJECTED,
                ProReceiptVerificationStatus.UNAVAILABLE -> BillingEntitlementVerification(
                    status = BillingEntitlementVerifyStatus.RETRYABLE_ERROR
                )
            }
        }

        override suspend fun grantProEntitlement(
            proSource: String,
            expiresAtMillis: Long?,
            productId: String,
            purchaseToken: String,
            isAuthoritativeFullSync: Boolean,
            isAutoRenewing: Boolean,
            isRestore: Boolean
        ) {
            appStore.applyProEntitlement(
                proSource = proSource,
                expiresAtMillis = expiresAtMillis,
                productId = productId,
                purchaseToken = purchaseToken,
                isAuthoritativeFullSync = isAuthoritativeFullSync,
                isAutoRenewing = isAutoRenewing,
                skipRemoteVerification = true
            )
            if (!isRestore) {
                emitVerifiedPurchaseAnalyticsOnce(
                    productId = productId,
                    isSubscription = proSource != "lifetime",
                    purchaseToken = purchaseToken
                )
            }
        }

        override suspend fun revokeStoreProEntitlement() {
            appStore.revokeLocalStoreProEntitlement()
        }
    }

    private val gateway = object : BillingGateway {
        override val isConnected: Boolean
            get() = _isPlayBillingConnected.value && billingClient.isReady

        override suspend fun queryProducts(
            productType: BillingProductType,
            productIds: List<String>
        ): List<BillingProductOffer> {
            if (!isConnected || productIds.isEmpty()) return emptyList()
            val playType = productType.toPlayType()
            val products = productIds.map { id ->
                QueryProductDetailsParams.Product.newBuilder()
                    .setProductId(id)
                    .setProductType(playType)
                    .build()
            }
            val params = QueryProductDetailsParams.newBuilder()
                .setProductList(products)
                .build()

            return suspendCancellableCoroutine { cont ->
                billingClient.queryProductDetailsAsync(params) { billingResult, queryResult ->
                    if (!cont.isActive) return@queryProductDetailsAsync
                    if (billingResult.responseCode != BillingClient.BillingResponseCode.OK) {
                        cont.resume(emptyList())
                        return@queryProductDetailsAsync
                    }
                    val mapped = queryResult.productDetailsList.mapNotNull { details ->
                        productDetailsCache[details.productId] = details
                        mapProductDetails(details, productType)
                    }
                    cont.resume(mapped)
                }
            }
        }

        override suspend fun launchPurchaseFlow(
            productId: String,
            productType: BillingProductType,
            offerToken: String?,
            replacement: BillingSubscriptionReplacement?
        ): BillingResponseStatus {
            val activity = activePurchaseActivityRef?.get()
                ?: return BillingResponseStatus.SERVICE_UNAVAILABLE
            if (!isConnected) return BillingResponseStatus.SERVICE_UNAVAILABLE
            val details = productDetailsCache[productId]
                ?: return BillingResponseStatus.SERVICE_UNAVAILABLE

            val productParamsBuilder = BillingFlowParams.ProductDetailsParams.newBuilder()
                .setProductDetails(details)
            if (productType == BillingProductType.SUBS) {
                if (offerToken.isNullOrBlank()) return BillingResponseStatus.DEVELOPER_ERROR
                productParamsBuilder.setOfferToken(offerToken)
            }
            val accountId = appStore.billingAccountId()
                ?: return BillingResponseStatus.SERVICE_UNAVAILABLE
            val flowBuilder = BillingFlowParams.newBuilder()
                .setObfuscatedAccountId(accountId)
                .setProductDetailsParamsList(listOf(productParamsBuilder.build()))

            if (productType == BillingProductType.SUBS && replacement != null && replacement.oldPurchaseToken.isNotBlank()) {
                val updateParams = BillingFlowParams.SubscriptionUpdateParams.newBuilder()
                    .setOldPurchaseToken(replacement.oldPurchaseToken)
                    .setSubscriptionReplacementMode(replacement.replacementMode)
                    .build()
                flowBuilder.setSubscriptionUpdateParams(updateParams)
            }

            val flowParams = flowBuilder.build()
            val result = withContext(Dispatchers.Main.immediate) {
                billingClient.launchBillingFlow(activity, flowParams)
            }
            return mapResponseCode(result.responseCode)
        }

        override suspend fun acknowledgePurchase(purchaseToken: String): Boolean {
            if (!isConnected || purchaseToken.isBlank()) return false
            val params = AcknowledgePurchaseParams.newBuilder()
                .setPurchaseToken(purchaseToken)
                .build()
            return suspendCancellableCoroutine { cont ->
                billingClient.acknowledgePurchase(params) { billingResult ->
                    if (!cont.isActive) return@acknowledgePurchase
                    cont.resume(billingResult.responseCode == BillingClient.BillingResponseCode.OK)
                }
            }
        }

        override suspend fun queryActivePurchases(
            productType: BillingProductType
        ): BillingPurchasesQueryResult {
            if (!isConnected) return BillingPurchasesQueryResult(ok = false)
            val params = QueryPurchasesParams.newBuilder()
                .setProductType(productType.toPlayType())
                .build()
            return suspendCancellableCoroutine { cont ->
                billingClient.queryPurchasesAsync(params) { billingResult, purchases ->
                    if (!cont.isActive) return@queryPurchasesAsync
                    if (billingResult.responseCode != BillingClient.BillingResponseCode.OK) {
                        cont.resume(BillingPurchasesQueryResult(ok = false))
                        return@queryPurchasesAsync
                    }
                    cont.resume(
                        BillingPurchasesQueryResult(
                            ok = true,
                            purchases = purchases.map(::mapPurchase)
                        )
                    )
                }
            }
        }
    }

    internal val stateMachine = BillingStateMachine(
        offers = offers,
        gateway = gateway,
        entitlementSink = entitlementSink
    )

    val localizedPrices: StateFlow<Map<String, String>> = stateMachine.localizedPrices
    val productOffers: StateFlow<Map<String, BillingProductOffer>> = stateMachine.productOffers
    val catalogState: StateFlow<BillingCatalogState> = stateMachine.catalogState
    val hasPendingPurchase: StateFlow<Boolean> = stateMachine.hasPendingPurchase
    val activeProductId: StateFlow<String?> = stateMachine.activeProductId
    val isActiveAutoRenewing: StateFlow<Boolean> = stateMachine.isActiveAutoRenewing

    private val purchasesListener = PurchasesUpdatedListener { billingResult, purchases ->
        val mapped = purchases.orEmpty().map(::mapPurchase)
        val status = mapResponseCode(billingResult.responseCode)
        val starterPurchases = mapped.filter { STARTER_PACK_PRODUCT_ID in it.productIds }
        val proPurchases = mapped.filterNot { STARTER_PACK_PRODUCT_ID in it.productIds }
        scope.launch {
            if (starterPurchases.isNotEmpty()) {
                handleStarterPackPurchases(status, starterPurchases)
            } else if (starterPackPurchaseDeferred != null && proPurchases.isEmpty()) {
                completeStarterPackDeferred(
                    when (status) {
                        BillingResponseStatus.USER_CANCELED -> BillingPurchaseOutcome.USER_CANCELED
                        BillingResponseStatus.ITEM_ALREADY_OWNED -> {
                            restoreStarterPackIfOwned()
                            BillingPurchaseOutcome.ALREADY_OWNED
                        }
                        BillingResponseStatus.SERVICE_UNAVAILABLE -> BillingPurchaseOutcome.UNAVAILABLE
                        else -> BillingPurchaseOutcome.ERROR
                    }
                )
            }
            if (proPurchases.isNotEmpty() || starterPurchases.isEmpty()) {
                stateMachine.onPurchasesUpdated(BillingPurchaseUpdate(status = status, purchases = proPurchases))
            }
        }
    }

    private val billingClient: BillingClient = BillingClient.newBuilder(appContext)
        .setListener(purchasesListener)
        .enablePendingPurchases(
            PendingPurchasesParams.newBuilder()
                .enableOneTimeProducts()
                .enablePrepaidPlans()
                .build()
        )
        .enableAutoServiceReconnection()
        .build()

    init {
        connectIfNeeded()
    }

    fun connectIfNeeded() {
        if (billingClient.isReady) {
            _isPlayBillingConnected.value = true
            completeConnectionWaiter(true)
            scope.launch {
                stateMachine.refreshProducts()
            }
            return
        }
        val state = billingClient.connectionState
        if (state == BillingClient.ConnectionState.CONNECTING) {
            synchronized(connectionLock) {
                if (connectionDeferred == null || connectionDeferred?.isCompleted == true) {
                    connectionDeferred = CompletableDeferred()
                }
            }
            return
        }
        synchronized(connectionLock) {
            if (connectionDeferred == null || connectionDeferred?.isCompleted == true) {
                connectionDeferred = CompletableDeferred()
            }
        }
        val started = runCatching {
            billingClient.startConnection(object : BillingClientStateListener {
                override fun onBillingSetupFinished(result: BillingResult) {
                    val connected = result.responseCode == BillingClient.BillingResponseCode.OK
                    _isPlayBillingConnected.value = connected
                    completeConnectionWaiter(connected)
                    if (connected) {
                        synchronized(connectionLock) {
                            reconnectAttempt = 0
                            reconnectJob?.cancel()
                            reconnectJob = null
                        }
                        scope.launch {
                            stateMachine.refreshProducts()
                            refreshStarterPackProduct()
                            stateMachine.restorePurchasesWithStatus()
                            restoreStarterPackIfOwned()
                        }
                    } else {
                        stateMachine.onDisconnected()
                    }
                }

                override fun onBillingServiceDisconnected() {
                    _isPlayBillingConnected.value = false
                    productDetailsCache.clear()
                    completeConnectionWaiter(false)
                    stateMachine.onDisconnected()
                    scheduleBoundedReconnect()
                }
            })
            true
        }.getOrDefault(false)
        if (!started) {
            completeConnectionWaiter(false)
        }
    }

    private fun completeConnectionWaiter(connected: Boolean) {
        val waiter = synchronized(connectionLock) {
            val cur = connectionDeferred
            connectionDeferred = null
            cur
        }
        waiter?.complete(connected)
    }

    private fun scheduleBoundedReconnect() {
        val attempt = synchronized(connectionLock) {
            if (reconnectAttempt >= MAX_RECONNECT_ATTEMPTS) return
            reconnectAttempt += 1
            reconnectAttempt
        }
        val delayMs = RECONNECT_BASE_DELAY_MS * (1L shl (attempt - 1))
        synchronized(connectionLock) {
            reconnectJob?.cancel()
            reconnectJob = scope.launch {
                delay(delayMs)
                connectIfNeeded()
            }
        }
    }

    private suspend fun ensureConnectedIfNeeded(timeoutMillis: Long = CONNECT_AWAIT_TIMEOUT_MS): Boolean {
        if (_isPlayBillingConnected.value && billingClient.isReady) return true
        synchronized(connectionLock) {
            reconnectAttempt = 0
            reconnectJob?.cancel()
            reconnectJob = null
        }
        connectIfNeeded()
        if (_isPlayBillingConnected.value && billingClient.isReady) return true
        val waiter = synchronized(connectionLock) { connectionDeferred } ?: return false
        return withTimeoutOrNull(timeoutMillis) { waiter.await() } ?: false
    }

    suspend fun refreshProducts(): Map<String, String> {
        ensureConnectedIfNeeded()
        refreshStarterPackProduct()
        return stateMachine.refreshProducts()
    }

    suspend fun refreshStarterPackProduct(): String {
        if (!gateway.isConnected) return _starterPackPrice.value
        val queried = gateway.queryProducts(BillingProductType.INAPP, listOf(STARTER_PACK_PRODUCT_ID))
        queried.firstOrNull()?.formattedPrice?.takeIf { it.isNotBlank() }?.let {
            _starterPackPrice.value = it
        }
        return _starterPackPrice.value
    }

    suspend fun purchaseStarterPack(activity: Activity?): BillingPurchaseOutcome {
        if (activity == null) return BillingPurchaseOutcome.UNAVAILABLE
        ensureConnectedIfNeeded()
        if (!gateway.isConnected) return BillingPurchaseOutcome.UNAVAILABLE
        return purchaseCallMutex.withLock {
            if (!productDetailsCache.containsKey(STARTER_PACK_PRODUCT_ID)) {
                refreshStarterPackProduct()
            }
            if (!productDetailsCache.containsKey(STARTER_PACK_PRODUCT_ID)) {
                return@withLock BillingPurchaseOutcome.UNAVAILABLE
            }
            val deferred = CompletableDeferred<BillingPurchaseOutcome>()
            synchronized(connectionLock) {
                starterPackPurchaseDeferred?.complete(BillingPurchaseOutcome.USER_CANCELED)
                starterPackPurchaseDeferred = deferred
            }
            val ref = WeakReference(activity)
            activePurchaseActivityRef = ref
            try {
                val launchStatus = gateway.launchPurchaseFlow(
                    productId = STARTER_PACK_PRODUCT_ID,
                    productType = BillingProductType.INAPP,
                    offerToken = null,
                    replacement = null
                )
                when (launchStatus) {
                    BillingResponseStatus.OK -> withTimeoutOrNull(BillingStateMachine.DEFAULT_PURCHASE_TIMEOUT_MS) {
                        deferred.await()
                    } ?: BillingPurchaseOutcome.USER_CANCELED
                    BillingResponseStatus.USER_CANCELED -> BillingPurchaseOutcome.USER_CANCELED
                    BillingResponseStatus.ITEM_ALREADY_OWNED -> {
                        restoreStarterPackIfOwned()
                        BillingPurchaseOutcome.ALREADY_OWNED
                    }
                    BillingResponseStatus.SERVICE_UNAVAILABLE -> BillingPurchaseOutcome.UNAVAILABLE
                    BillingResponseStatus.DEVELOPER_ERROR,
                    BillingResponseStatus.ERROR -> BillingPurchaseOutcome.ERROR
                }
            } finally {
                synchronized(connectionLock) {
                    if (starterPackPurchaseDeferred === deferred) {
                        starterPackPurchaseDeferred = null
                    }
                }
                if (activePurchaseActivityRef === ref) {
                    activePurchaseActivityRef = null
                }
            }
        }
    }

    private suspend fun restoreStarterPackIfOwned() {
        if (!gateway.isConnected) return
        val inApp = gateway.queryActivePurchases(BillingProductType.INAPP)
        if (!inApp.ok) return
        val match = inApp.purchases.firstOrNull {
            STARTER_PACK_PRODUCT_ID in it.productIds && it.state == BillingPurchaseState.PURCHASED
        } ?: return
        if (!entitlementSink.acceptsAccount(match.accountId)) return
        if (match.purchaseToken.isBlank()) return
        val verification = appStore.verifyAndGrantStarterPack(match.purchaseToken)
        if (verification != null && !verification.isVerified) return
        if (!match.isAcknowledged && verification?.acknowledged != true) {
            gateway.acknowledgePurchase(match.purchaseToken)
        }
    }

    private suspend fun handleStarterPackPurchases(
        status: BillingResponseStatus,
        purchases: List<BillingPurchaseRecord>
    ) {
        if (status != BillingResponseStatus.OK) {
            completeStarterPackDeferred(
                if (status == BillingResponseStatus.USER_CANCELED) {
                    BillingPurchaseOutcome.USER_CANCELED
                } else {
                    BillingPurchaseOutcome.ERROR
                }
            )
            return
        }
        val purchased = purchases.firstOrNull { it.state == BillingPurchaseState.PURCHASED }
        if (purchased != null) {
            if (!entitlementSink.acceptsAccount(purchased.accountId)) {
                completeStarterPackDeferred(BillingPurchaseOutcome.ACCOUNT_CONFLICT)
                return
            }
            if (purchased.purchaseToken.isBlank()) {
                completeStarterPackDeferred(BillingPurchaseOutcome.ERROR)
                return
            }
            val verification = appStore.verifyAndGrantStarterPack(purchased.purchaseToken)
            if (verification != null) {
                when (verification.status) {
                    ProReceiptVerificationStatus.ACCOUNT_CONFLICT -> {
                        completeStarterPackDeferred(BillingPurchaseOutcome.ACCOUNT_CONFLICT)
                        return
                    }
                    ProReceiptVerificationStatus.REJECTED,
                    ProReceiptVerificationStatus.UNAVAILABLE -> {
                        completeStarterPackDeferred(BillingPurchaseOutcome.VERIFICATION_FAILED)
                        return
                    }
                    ProReceiptVerificationStatus.VERIFIED -> Unit
                }
            }
            val acked = purchased.isAcknowledged ||
                verification?.acknowledged == true ||
                gateway.acknowledgePurchase(purchased.purchaseToken)
            if (acked) {
                emitVerifiedPurchaseAnalyticsOnce(
                    productId = STARTER_PACK_PRODUCT_ID,
                    isSubscription = false,
                    purchaseToken = purchased.purchaseToken
                )
                completeStarterPackDeferred(BillingPurchaseOutcome.PURCHASED)
            } else {
                completeStarterPackDeferred(BillingPurchaseOutcome.ERROR)
            }
            return
        }
        if (purchases.any { it.state == BillingPurchaseState.PENDING }) {
            completeStarterPackDeferred(BillingPurchaseOutcome.PENDING)
            return
        }
        completeStarterPackDeferred(BillingPurchaseOutcome.ERROR)
    }

    private fun emitVerifiedPurchaseAnalyticsOnce(
        productId: String,
        isSubscription: Boolean,
        purchaseToken: String
    ) {
        val observer = onVerifiedPurchaseCompleted ?: return
        if (purchaseToken.isBlank()) return
        val key = "tracked_${purchaseToken.hashCode()}_${productId}"
        if (trackedPurchasePrefs.getBoolean(key, false)) return
        trackedPurchasePrefs.edit().putBoolean(key, true).apply()

        val offer = stateMachine.productOffers.value[productId]
        val details = productDetailsCache[productId]
        val record = purchaseRecordCache[purchaseToken]
        val priceMicros = when {
            isSubscription && offer?.hasFreeTrial == true -> 0L
            offer != null && offer.priceAmountMicros > 0L -> offer.introPriceAmountMicros ?: offer.priceAmountMicros
            details?.oneTimePurchaseOfferDetails != null -> details.oneTimePurchaseOfferDetails!!.priceAmountMicros
            productId == STARTER_PACK_PRODUCT_ID -> FALLBACK_STARTER_PACK_MICROS
            productId == ANNUAL_WINBACK_PRODUCT_ID -> FALLBACK_WINBACK_MICROS
            productId == "peelpage.pro.monthly" -> FALLBACK_MONTHLY_MICROS
            productId == "peelpage.pro.annual" -> FALLBACK_ANNUAL_MICROS
            else -> 0L
        }
        val currency = offer?.priceCurrencyCode?.takeIf { it.isNotBlank() }
            ?: details?.oneTimePurchaseOfferDetails?.priceCurrencyCode?.takeIf { it.isNotBlank() }
            ?: "USD"
        observer(
            VerifiedPurchaseAnalyticsEvent(
                productId = productId,
                isSubscription = isSubscription,
                priceAmountMicros = priceMicros,
                currencyCode = currency,
                orderId = record?.orderId.orEmpty(),
                signature = record?.signature.orEmpty(),
                purchaseToken = purchaseToken,
                purchaseTimeMillis = record?.purchaseTimeMillis ?: System.currentTimeMillis()
            )
        )
    }

    private fun completeStarterPackDeferred(outcome: BillingPurchaseOutcome) {
        val waiter = synchronized(connectionLock) {
            val cur = starterPackPurchaseDeferred
            starterPackPurchaseDeferred = null
            cur
        }
        waiter?.complete(outcome)
    }

    suspend fun purchaseOfferWithOutcome(
        activity: Activity?,
        offer: ProSkuOffer
    ): BillingPurchaseOutcome {
        if (activity == null) return BillingPurchaseOutcome.UNAVAILABLE
        ensureConnectedIfNeeded()
        return purchaseCallMutex.withLock {
            val ref = WeakReference(activity)
            activePurchaseActivityRef = ref
            try {
                stateMachine.startPurchase(
                    offer = offer,
                    hasActivity = true,
                    replacementMode = BillingFlowParams.SubscriptionUpdateParams.ReplacementMode.WITH_TIME_PRORATION
                )
            } finally {
                if (activePurchaseActivityRef === ref) {
                    activePurchaseActivityRef = null
                }
            }
        }
    }

    suspend fun purchaseOffer(activity: Activity?, offer: ProSkuOffer): Boolean {
        val outcome = purchaseOfferWithOutcome(activity, offer)
        return outcome == BillingPurchaseOutcome.PURCHASED ||
            outcome == BillingPurchaseOutcome.ALREADY_OWNED
    }

    suspend fun restorePurchases(): Boolean =
        restorePurchasesWithStatus() == BillingRestoreStatus.RESTORED

    suspend fun restorePurchasesWithStatus(): BillingRestoreStatus {
        ensureConnectedIfNeeded()
        return stateMachine.restorePurchasesWithStatus()
    }

    private fun BillingProductType.toPlayType(): String = when (this) {
        BillingProductType.SUBS -> BillingClient.ProductType.SUBS
        BillingProductType.INAPP -> BillingClient.ProductType.INAPP
    }

    private fun mapProductDetails(
        details: ProductDetails,
        productType: BillingProductType
    ): BillingProductOffer? = when (productType) {
        BillingProductType.SUBS -> {
            val offerDetails = selectBestSubscriptionOffer(details.subscriptionOfferDetails.orEmpty())
                ?: return null
            val phases = offerDetails.pricingPhases.pricingPhaseList
            val recurringPhase = phases.lastOrNull { it.priceAmountMicros > 0L } ?: phases.firstOrNull()
            val formattedPrice = recurringPhase?.formattedPrice.orEmpty()
            val firstPhase = phases.firstOrNull()
            val isTrial = firstPhase != null && firstPhase.priceAmountMicros == 0L
            val trialIso = if (isTrial) firstPhase?.billingPeriod else null
            val trialDays = trialIso?.let(::parseIsoPeriodToDays)
            val introPrice = if (
                firstPhase != null &&
                recurringPhase != null &&
                firstPhase.priceAmountMicros > 0L &&
                firstPhase.priceAmountMicros < recurringPhase.priceAmountMicros
            ) {
                firstPhase.formattedPrice
            } else {
                null
            }
            val introPriceMicros = if (
                firstPhase != null &&
                recurringPhase != null &&
                firstPhase.priceAmountMicros > 0L &&
                firstPhase.priceAmountMicros < recurringPhase.priceAmountMicros
            ) {
                firstPhase.priceAmountMicros
            } else {
                null
            }
            BillingProductOffer(
                productId = details.productId,
                productType = BillingProductType.SUBS,
                formattedPrice = formattedPrice,
                offerToken = offerDetails.offerToken,
                priceAmountMicros = recurringPhase?.priceAmountMicros ?: 0L,
                priceCurrencyCode = recurringPhase?.priceCurrencyCode.orEmpty(),
                billingPeriodIso = recurringPhase?.billingPeriod,
                hasFreeTrial = isTrial,
                freeTrialPeriodIso = trialIso,
                freeTrialDays = trialDays,
                introFormattedPrice = introPrice,
                introPriceAmountMicros = introPriceMicros,
                basePlanId = offerDetails.basePlanId
            )
        }
        BillingProductType.INAPP -> {
            val oneTime = details.oneTimePurchaseOfferDetails ?: return null
            BillingProductOffer(
                productId = details.productId,
                productType = BillingProductType.INAPP,
                formattedPrice = oneTime.formattedPrice,
                offerToken = null,
                priceAmountMicros = oneTime.priceAmountMicros,
                priceCurrencyCode = oneTime.priceCurrencyCode
            )
        }
    }

    private fun selectBestSubscriptionOffer(
        offers: List<ProductDetails.SubscriptionOfferDetails>
    ): ProductDetails.SubscriptionOfferDetails? {
        val valid = offers.filter {
            it.offerToken.isNotBlank() && it.pricingPhases.pricingPhaseList.isNotEmpty()
        }
        if (valid.isEmpty()) return null
        return valid.minWithOrNull(
            compareBy<ProductDetails.SubscriptionOfferDetails>(
                { it.pricingPhases.pricingPhaseList.first().priceAmountMicros },
                { it.pricingPhases.pricingPhaseList.last().priceAmountMicros },
                { it.offerId == null },
                { it.basePlanId },
                { it.offerToken }
            )
        )
    }

    private fun mapPurchase(purchase: Purchase): BillingPurchaseRecord {
        val state = when (purchase.purchaseState) {
            Purchase.PurchaseState.PURCHASED -> BillingPurchaseState.PURCHASED
            Purchase.PurchaseState.PENDING -> BillingPurchaseState.PENDING
            else -> BillingPurchaseState.UNSPECIFIED
        }
        val record = BillingPurchaseRecord(
            purchaseToken = purchase.purchaseToken,
            productIds = purchase.products.toList(),
            state = state,
            isAcknowledged = purchase.isAcknowledged,
            purchaseTimeMillis = purchase.purchaseTime,
            isAutoRenewing = purchase.isAutoRenewing,
            accountId = purchase.accountIdentifiers?.obfuscatedAccountId,
            orderId = purchase.orderId.orEmpty(),
            signature = purchase.signature
        )
        if (record.purchaseToken.isNotBlank()) {
            purchaseRecordCache[record.purchaseToken] = record
        }
        return record
    }

    private fun mapResponseCode(code: Int): BillingResponseStatus = when (code) {
        BillingClient.BillingResponseCode.OK -> BillingResponseStatus.OK
        BillingClient.BillingResponseCode.USER_CANCELED -> BillingResponseStatus.USER_CANCELED
        BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED -> BillingResponseStatus.ITEM_ALREADY_OWNED
        BillingClient.BillingResponseCode.SERVICE_UNAVAILABLE,
        BillingClient.BillingResponseCode.SERVICE_DISCONNECTED,
        BillingClient.BillingResponseCode.BILLING_UNAVAILABLE,
        BillingClient.BillingResponseCode.ITEM_UNAVAILABLE,
        BillingClient.BillingResponseCode.NETWORK_ERROR -> BillingResponseStatus.SERVICE_UNAVAILABLE
        BillingClient.BillingResponseCode.DEVELOPER_ERROR -> BillingResponseStatus.DEVELOPER_ERROR
        else -> BillingResponseStatus.ERROR
    }

    companion object {
        private const val MAX_RECONNECT_ATTEMPTS = 3
        private const val RECONNECT_BASE_DELAY_MS = 1_000L
        private const val CONNECT_AWAIT_TIMEOUT_MS = 4_000L
        private const val PREFS_TRACKED_PURCHASES = "peel.billing.tracked"
        const val PLAY_PACKAGE_ID = "com.peelpage.penguinjournal"
        const val STARTER_PACK_PRODUCT_ID = "peelpage.pack.starter"
        const val STARTER_PACK_FALLBACK_PRICE = "$1.99"
        const val ANNUAL_WINBACK_PRODUCT_ID = "peelpage.pro.annual.winback"
        const val FALLBACK_STARTER_PACK_MICROS = 1_990_000L
        const val FALLBACK_ANNUAL_MICROS = 29_990_000L
        const val FALLBACK_WINBACK_MICROS = 19_990_000L
        const val FALLBACK_MONTHLY_MICROS = 6_990_000L

        fun manageSubscriptionsUrl(productId: String? = null, packageName: String = PLAY_PACKAGE_ID): String {
            val cleanPkg = URLEncoder.encode(packageName.ifBlank { PLAY_PACKAGE_ID }, Charsets.UTF_8.name())
            val cleanSku = productId?.trim()?.takeIf { it.isNotEmpty() && it != "peelpage.pro.lifetime" }
            return if (cleanSku != null) {
                val encodedSku = URLEncoder.encode(cleanSku, Charsets.UTF_8.name())
                "https://play.google.com/store/account/subscriptions?sku=$encodedSku&package=$cleanPkg"
            } else {
                "https://play.google.com/store/account/subscriptions?package=$cleanPkg"
            }
        }

        fun parseIsoPeriodToDays(isoPeriod: String?): Int? {
            val clean = isoPeriod?.trim()?.uppercase().orEmpty()
            val match = Regex("^P(\\d+)([DWMY])$").matchEntire(clean) ?: return null
            val amount = match.groupValues[1].toIntOrNull() ?: return null
            return when (match.groupValues[2]) {
                "D" -> amount
                "W" -> amount * 7
                "M" -> amount * 30
                "Y" -> amount * 365
                else -> null
            }
        }

        fun computeSavingsPercent(
            monthlyPriceMicros: Long,
            annualPriceMicros: Long
        ): Int? {
            if (monthlyPriceMicros <= 0L || annualPriceMicros <= 0L) return null
            val fullYearMicros = monthlyPriceMicros * 12L
            if (annualPriceMicros >= fullYearMicros) return null
            val pct = (((fullYearMicros - annualPriceMicros).toDouble() / fullYearMicros.toDouble()) * 100.0).toInt()
            return pct.takeIf { it in 5..95 }
        }

        val offers: List<ProSkuOffer> = listOf(
            ProSkuOffer(
                productId = "peelpage.pro.annual",
                titleKey = "paywall.annual",
                fallbackPrice = "$29.99",
                ctaKey = "paywallv2.ctaTrial",
                renewNoticeKey = "paywallv2.autoRenewTrial",
                isLifetime = false,
                hasFreeTrial = true,
                durationDays = 365
            ),
            ProSkuOffer(
                productId = ANNUAL_WINBACK_PRODUCT_ID,
                titleKey = "paywallv2.winback.planTitle",
                fallbackPrice = "$19.99",
                ctaKey = "paywallv2.winback.cta",
                renewNoticeKey = "paywallv2.winback.autoRenew",
                isLifetime = false,
                hasFreeTrial = false,
                durationDays = 365
            ),
            ProSkuOffer(
                productId = "peelpage.pro.weekly",
                titleKey = "paywall.weekly",
                fallbackPrice = "$3.99",
                ctaKey = "paywallv2.ctaWeekly",
                renewNoticeKey = "paywallv2.autoRenewWeekly",
                isLifetime = false,
                hasFreeTrial = false,
                durationDays = 7
            ),
            ProSkuOffer(
                productId = "peelpage.pro.monthly",
                titleKey = "paywall.monthly",
                fallbackPrice = "$6.99",
                ctaKey = "paywallv2.ctaMonthly",
                renewNoticeKey = "paywallv2.autoRenewMonthly",
                isLifetime = false,
                hasFreeTrial = false,
                durationDays = 30
            ),
            ProSkuOffer(
                productId = "peelpage.pro.lifetime",
                titleKey = "paywall.lifetime",
                fallbackPrice = "$99.99",
                ctaKey = "paywallv2.ctaLifetime",
                renewNoticeKey = "platform.paywall.zeroAds",
                isLifetime = true,
                hasFreeTrial = false,
                durationDays = null
            )
        )
    }
}
