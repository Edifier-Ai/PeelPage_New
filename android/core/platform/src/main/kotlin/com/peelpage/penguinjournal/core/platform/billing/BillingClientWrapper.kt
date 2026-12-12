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
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import java.lang.ref.WeakReference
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

    private val productDetailsCache = ConcurrentHashMap<String, ProductDetails>()

    @Volatile
    private var activePurchaseActivityRef: WeakReference<Activity>? = null

    private val entitlementSink = object : BillingEntitlementSink {
        override suspend fun grantProEntitlement(
            proSource: String,
            expiresAtMillis: Long?,
            productId: String
        ) {
            appStore.applyProEntitlement(
                proSource = proSource,
                expiresAtMillis = expiresAtMillis,
                productId = productId
            )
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
                billingClient.queryProductDetailsAsync(params) { billingResult, detailsList ->
                    if (!cont.isActive) return@queryProductDetailsAsync
                    if (billingResult.responseCode != BillingClient.BillingResponseCode.OK) {
                        cont.resume(emptyList())
                        return@queryProductDetailsAsync
                    }
                    val mapped = detailsList.mapNotNull { details ->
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
            offerToken: String?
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
            val flowParams = BillingFlowParams.newBuilder()
                .setProductDetailsParamsList(listOf(productParamsBuilder.build()))
                .build()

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
        ): List<BillingPurchaseRecord> {
            if (!isConnected) return emptyList()
            val params = QueryPurchasesParams.newBuilder()
                .setProductType(productType.toPlayType())
                .build()
            return suspendCancellableCoroutine { cont ->
                billingClient.queryPurchasesAsync(params) { billingResult, purchases ->
                    if (!cont.isActive) return@queryPurchasesAsync
                    if (billingResult.responseCode != BillingClient.BillingResponseCode.OK) {
                        cont.resume(emptyList())
                        return@queryPurchasesAsync
                    }
                    cont.resume(purchases.map(::mapPurchase))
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
    val hasPendingPurchase: StateFlow<Boolean> = stateMachine.hasPendingPurchase

    private val purchasesListener = PurchasesUpdatedListener { billingResult, purchases ->
        val update = BillingPurchaseUpdate(
            status = mapResponseCode(billingResult.responseCode),
            purchases = purchases.orEmpty().map(::mapPurchase)
        )
        scope.launch {
            stateMachine.onPurchasesUpdated(update)
        }
    }

    private val billingClient: BillingClient = BillingClient.newBuilder(appContext)
        .setListener(purchasesListener)
        .enablePendingPurchases(
            PendingPurchasesParams.newBuilder().enableOneTimeProducts().build()
        )
        .build()

    init {
        connectIfNeeded()
    }

    fun connectIfNeeded() {
        if (billingClient.isReady) {
            _isPlayBillingConnected.value = true
            scope.launch {
                stateMachine.refreshProducts()
            }
            return
        }
        runCatching {
            billingClient.startConnection(object : BillingClientStateListener {
                override fun onBillingSetupFinished(result: BillingResult) {
                    val connected = result.responseCode == BillingClient.BillingResponseCode.OK
                    _isPlayBillingConnected.value = connected
                    if (connected) {
                        scope.launch {
                            stateMachine.refreshProducts()
                            stateMachine.restorePurchases()
                        }
                    } else {
                        stateMachine.onDisconnected()
                    }
                }

                override fun onBillingServiceDisconnected() {
                    _isPlayBillingConnected.value = false
                    productDetailsCache.clear()
                    stateMachine.onDisconnected()
                }
            })
        }
    }

    suspend fun refreshProducts(): Map<String, String> = stateMachine.refreshProducts()

    suspend fun purchaseOfferWithOutcome(
        activity: Activity?,
        offer: ProSkuOffer
    ): BillingPurchaseOutcome {
        if (activity == null) return BillingPurchaseOutcome.UNAVAILABLE
        activePurchaseActivityRef = WeakReference(activity)
        return try {
            stateMachine.startPurchase(offer = offer, hasActivity = true)
        } finally {
            activePurchaseActivityRef = null
        }
    }

    suspend fun purchaseOffer(activity: Activity?, offer: ProSkuOffer): Boolean {
        val outcome = purchaseOfferWithOutcome(activity, offer)
        return outcome == BillingPurchaseOutcome.PURCHASED ||
            outcome == BillingPurchaseOutcome.ALREADY_OWNED
    }

    suspend fun restorePurchases(): Boolean = stateMachine.restorePurchases()

    private fun BillingProductType.toPlayType(): String = when (this) {
        BillingProductType.SUBS -> BillingClient.ProductType.SUBS
        BillingProductType.INAPP -> BillingClient.ProductType.INAPP
    }

    private fun mapProductDetails(
        details: ProductDetails,
        productType: BillingProductType
    ): BillingProductOffer? = when (productType) {
        BillingProductType.SUBS -> {
            val offerDetails = details.subscriptionOfferDetails?.firstOrNull() ?: return null
            val phases = offerDetails.pricingPhases.pricingPhaseList
            val formattedPrice = phases.lastOrNull { it.priceAmountMicros > 0L }?.formattedPrice
                ?: phases.firstOrNull()?.formattedPrice
                ?: ""
            BillingProductOffer(
                productId = details.productId,
                productType = BillingProductType.SUBS,
                formattedPrice = formattedPrice,
                offerToken = offerDetails.offerToken
            )
        }
        BillingProductType.INAPP -> {
            val oneTime = details.oneTimePurchaseOfferDetails ?: return null
            BillingProductOffer(
                productId = details.productId,
                productType = BillingProductType.INAPP,
                formattedPrice = oneTime.formattedPrice,
                offerToken = null
            )
        }
    }

    private fun mapPurchase(purchase: Purchase): BillingPurchaseRecord {
        val state = when (purchase.purchaseState) {
            Purchase.PurchaseState.PURCHASED -> BillingPurchaseState.PURCHASED
            Purchase.PurchaseState.PENDING -> BillingPurchaseState.PENDING
            else -> BillingPurchaseState.UNSPECIFIED
        }
        return BillingPurchaseRecord(
            purchaseToken = purchase.purchaseToken,
            productIds = purchase.products.toList(),
            state = state,
            isAcknowledged = purchase.isAcknowledged,
            purchaseTimeMillis = purchase.purchaseTime
        )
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
                productId = "peelpage.pro.weekly",
                titleKey = "paywall.weekly",
                fallbackPrice = "$1.99",
                ctaKey = "paywallv2.ctaWeekly",
                renewNoticeKey = "paywallv2.autoRenewWeekly",
                isLifetime = false,
                hasFreeTrial = false,
                durationDays = 7
            ),
            ProSkuOffer(
                productId = "peelpage.pro.monthly",
                titleKey = "paywall.monthly",
                fallbackPrice = "$4.99",
                ctaKey = "paywallv2.ctaMonthly",
                renewNoticeKey = "paywallv2.autoRenewMonthly",
                isLifetime = false,
                hasFreeTrial = false,
                durationDays = 30
            ),
            ProSkuOffer(
                productId = "peelpage.pro.lifetime",
                titleKey = "paywall.lifetime",
                fallbackPrice = "$79.99",
                ctaKey = "paywallv2.ctaLifetime",
                renewNoticeKey = "platform.paywall.zeroAds",
                isLifetime = true,
                hasFreeTrial = false,
                durationDays = null
            )
        )
    }
}
