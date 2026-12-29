package com.peelpage.penguinjournal.core.platform.ads

import android.content.Context
import android.content.pm.ApplicationInfo
import android.util.Log
import com.adjust.sdk.Adjust
import com.adjust.sdk.AdjustAdRevenue
import com.adjust.sdk.AdjustConfig
import com.adjust.sdk.AdjustEvent
import com.adjust.sdk.AdjustPlayStoreSubscription
import com.adjust.sdk.AdjustThirdPartySharing
import com.adjust.sdk.LogLevel
import java.util.concurrent.atomic.AtomicBoolean

class AdjustAttributionManager(
    context: Context,
    private val appToken: String,
    private val eventTokens: Map<String, String> = emptyMap()
) {
    private val appContext = context.applicationContext
    private val initialized = AtomicBoolean(false)

    @Volatile
    private var pendingConsent: UmpConsentState? = null

    val isInitialized: Boolean
        get() = initialized.get()

    fun initialize(initialConsent: UmpConsentState? = null): Boolean {
        if (initialConsent != null) {
            pendingConsent = initialConsent
        }
        if (appToken.isBlank() || appToken.startsWith("YOUR_")) {
            Log.w(TAG, "Adjust appToken missing; skipping Adjust initialization.")
            return false
        }
        if (!TopOnAdManager.isMainProcess(appContext)) {
            return false
        }
        if (!initialized.compareAndSet(false, true)) {
            pendingConsent?.let(::applyThirdPartySharing)
            return true
        }

        val isDebuggable = (appContext.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        val environment = if (isDebuggable) {
            AdjustConfig.ENVIRONMENT_SANDBOX
        } else {
            AdjustConfig.ENVIRONMENT_PRODUCTION
        }
        val config = AdjustConfig(appContext, appToken, environment)
        config.setLogLevel(if (isDebuggable) LogLevel.VERBOSE else LogLevel.SUPPRESS)
        Adjust.initSdk(config)
        pendingConsent?.let(::applyThirdPartySharing)
        Log.i(TAG, "Adjust SDK initialized (env=$environment)")
        return true
    }

    fun updateConsent(consentState: UmpConsentState) {
        pendingConsent = consentState
        if (initialized.get()) {
            applyThirdPartySharing(consentState)
        }
    }

    fun trackTopOnAdRevenue(event: AdRevenueEvent) {
        if (!initialized.get()) return
        val adjustAdRevenue = AdjustAdRevenue(TOPON_REVENUE_SOURCE).apply {
            setRevenue(event.revenue, event.currency)
            setAdRevenueNetwork(event.adSource)
            if (event.adUnitName.isNotBlank()) {
                setAdRevenueUnit(event.adUnitName)
            }
            if (event.placementId.isNotBlank()) {
                setAdRevenuePlacement(event.placementId)
            }
        }
        Adjust.trackAdRevenue(adjustAdRevenue)
        Log.i(
            TAG,
            "Tracked TopOn ad revenue: revenue=${event.revenue} ${event.currency} " +
                "network=${event.adSource} placement=${event.placementId}"
        )
    }

    fun trackPlayStoreSubscription(
        priceAmountMicros: Long,
        currencyCode: String,
        sku: String,
        orderId: String,
        signature: String,
        purchaseToken: String,
        purchaseTimeMillis: Long
    ) {
        if (!initialized.get()) return
        if (sku.isBlank() || purchaseToken.isBlank() || currencyCode.isBlank()) return
        val subscription = AdjustPlayStoreSubscription(
            priceAmountMicros,
            currencyCode,
            sku,
            orderId,
            signature,
            purchaseToken
        )
        if (purchaseTimeMillis > 0L) {
            subscription.setPurchaseTime(purchaseTimeMillis)
        }
        Adjust.trackPlayStoreSubscription(subscription)
        Log.i(TAG, "Tracked Adjust Play subscription: sku=$sku currency=$currencyCode")
    }

    fun trackEvent(
        eventKey: String,
        revenueAmount: Double? = null,
        currencyCode: String? = null,
        orderId: String? = null
    ) {
        if (!initialized.get()) return
        val token = resolveEventToken(eventKey)
        if (token.isEmpty()) return
        val adjustEvent = AdjustEvent(token)
        if (revenueAmount != null && revenueAmount > 0.0 && !currencyCode.isNullOrBlank()) {
            adjustEvent.setRevenue(revenueAmount, currencyCode)
        }
        if (!orderId.isNullOrBlank()) {
            adjustEvent.setOrderId(orderId)
        }
        Adjust.trackEvent(adjustEvent)
        Log.i(TAG, "Tracked Adjust event: key=$eventKey revenue=$revenueAmount $currencyCode")
    }

    private fun resolveEventToken(eventKey: String): String {
        val raw = eventTokens[eventKey]?.trim().orEmpty()
        return if (raw.isNotEmpty() && !raw.startsWith("YOUR_")) raw else ""
    }

    private fun applyThirdPartySharing(consentState: UmpConsentState) {
        runCatching {
            val sharing = AdjustThirdPartySharing(consentState.adPersonalizationGranted)
            sharing.addGranularOption(
                PARTNER_GOOGLE_DMA,
                "eea",
                if (consentState.isInEea) "1" else "0"
            )
            sharing.addGranularOption(
                PARTNER_GOOGLE_DMA,
                "ad_personalization",
                if (consentState.adPersonalizationGranted) "1" else "0"
            )
            sharing.addGranularOption(
                PARTNER_GOOGLE_DMA,
                "ad_user_data",
                if (consentState.adUserDataGranted) "1" else "0"
            )
            Adjust.trackThirdPartySharing(sharing)
        }
    }

    companion object {
        private const val TAG = "AdjustAttribution"
        private const val TOPON_REVENUE_SOURCE = "topon_sdk"
        private const val PARTNER_GOOGLE_DMA = "google_dma"
        const val EVENT_SUBSCRIPTION_PURCHASE = "subscription_purchase"
        const val EVENT_LIFETIME_PURCHASE = "lifetime_purchase"
        const val EVENT_STARTER_PACK_PURCHASE = "starter_pack_purchase"
        const val EVENT_ONBOARDING_ADOPT = "onboarding_adopt"
        const val EVENT_FIRST_JOURNAL_SAVE = "first_journal_save"
    }
}
