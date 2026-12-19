package com.peelpage.penguinjournal.core.platform.ads

import android.content.Context
import android.content.pm.ApplicationInfo
import android.util.Log
import com.adjust.sdk.Adjust
import com.adjust.sdk.AdjustAdRevenue
import com.adjust.sdk.AdjustConfig
import com.adjust.sdk.LogLevel
import java.util.concurrent.atomic.AtomicBoolean

class AdjustAttributionManager(
    context: Context,
    private val appToken: String
) {
    private val appContext = context.applicationContext
    private val initialized = AtomicBoolean(false)

    val isInitialized: Boolean
        get() = initialized.get()

    fun initialize(): Boolean {
        if (appToken.isBlank() || appToken.startsWith("YOUR_")) {
            Log.w(TAG, "Adjust appToken missing; skipping Adjust initialization.")
            return false
        }
        if (!TopOnAdManager.isMainProcess(appContext)) {
            return false
        }
        if (!initialized.compareAndSet(false, true)) {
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
        Log.i(TAG, "Adjust SDK initialized (env=$environment)")
        return true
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

    companion object {
        private const val TAG = "AdjustAttribution"
        private const val TOPON_REVENUE_SOURCE = "topon_sdk"
    }
}
