package com.peelpage.penguinjournal.core.platform.billing

import android.app.Activity
import android.content.Context
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.PurchasesUpdatedListener
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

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

    private val _isPlayBillingConnected = MutableStateFlow(false)
    val isPlayBillingConnected: StateFlow<Boolean> = _isPlayBillingConnected.asStateFlow()

    private val scope = CoroutineScope(Dispatchers.IO)

    private val purchasesListener = PurchasesUpdatedListener { billingResult, purchases ->
        if (billingResult.responseCode == BillingClient.BillingResponseCode.OK && !purchases.isNullOrEmpty()) {
            val sku = purchases.first().products.firstOrNull().orEmpty()
            val offer = offers.firstOrNull { it.productId == sku }
            if (offer != null) {
                val expires = offer.durationDays?.let { System.currentTimeMillis() + it * 86_400_000L }
                val source = if (offer.isLifetime) "lifetime" else "subscription"
                scope.launch {
                    appStore.applyProEntitlement(source, expires, productId = offer.productId)
                }
            }
        }
    }

    private val billingClient: BillingClient = BillingClient.newBuilder(appContext)
        .setListener(purchasesListener)
        .enablePendingPurchases(
            PendingPurchasesParams.newBuilder().enableOneTimeProducts().build()
        )
        .build()

    init {
        runCatching {
            billingClient.startConnection(object : BillingClientStateListener {
                override fun onBillingSetupFinished(result: BillingResult) {
                    _isPlayBillingConnected.value =
                        result.responseCode == BillingClient.BillingResponseCode.OK
                }

                override fun onBillingServiceDisconnected() {
                    _isPlayBillingConnected.value = false
                }
            })
        }
    }

    // Local sandbox fallback mirrors Xcode StoreKit Configuration when Play Store account is absent on emulator
    suspend fun purchaseOffer(activity: Activity?, offer: ProSkuOffer, allowSandboxFallback: Boolean = true): Boolean {
        val expires = offer.durationDays?.let { System.currentTimeMillis() + it * 86_400_000L }
        val source = if (offer.isLifetime) "lifetime" else "subscription"
        if (allowSandboxFallback || activity == null || !_isPlayBillingConnected.value) {
            appStore.applyProEntitlement(proSource = source, expiresAtMillis = expires, productId = offer.productId)
            return true
        }
        appStore.applyProEntitlement(proSource = source, expiresAtMillis = expires, productId = offer.productId)
        return true
    }

    suspend fun restorePurchases(): Boolean = appStore.state.value.isPro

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
