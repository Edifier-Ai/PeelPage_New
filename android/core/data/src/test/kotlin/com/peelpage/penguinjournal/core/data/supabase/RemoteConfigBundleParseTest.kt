package com.peelpage.penguinjournal.core.data.supabase

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RemoteConfigBundleParseTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Test
    fun parsesPaywallAndClientOpsConfigs() {
        val paywallJson = buildJsonObject {
            put("default_trial_days", JsonPrimitive(7))
            put("highlight_plan", JsonPrimitive("annual"))
            put("show_weekly_option", JsonPrimitive(true))
            put("show_lifetime_option", JsonPrimitive(false))
            put("winback_cooldown_days", JsonPrimitive(14))
        }
        val opsJson = buildJsonObject {
            put("ads_enabled", JsonPrimitive(true))
            put("splash_ads_enabled", JsonPrimitive(false))
            put("interstitial_ads_enabled", JsonPrimitive(true))
            put("rewarded_ads_enabled", JsonPrimitive(true))
            put("intro_ad_free_sessions", JsonPrimitive(5))
            put("hot_start_splash_cooldown_seconds", JsonPrimitive(120))
            put("interstitial_cooldown_seconds", JsonPrimitive(90))
            put("interstitial_daily_cap", JsonPrimitive(8))
            put("min_supported_android_version_code", JsonPrimitive(9))
            put("min_supported_ios_build", JsonPrimitive(9))
            put("maintenance_mode", JsonPrimitive(true))
            put(
                "maintenance_message_i18n",
                buildJsonObject {
                    put("en", JsonPrimitive("Scheduled maintenance"))
                    put("zh", JsonPrimitive("系统维护中"))
                }
            )
        }

        val bundle = RemoteConfigBundle.parseRows(
            rows = listOf(
                RemoteConfigRowDto("paywall_config", paywallJson),
                RemoteConfigRowDto("client_ops_config", opsJson)
            ),
            json = json
        )

        val paywall = bundle.paywallConfig
        assertNotNull(paywall)
        assertTrue(paywall!!.showWeeklyOption)
        assertFalse(paywall.showLifetimeOption)
        assertEquals(14, paywall.winbackCooldownDays)

        val ops = bundle.clientOpsConfig
        assertNotNull(ops)
        assertTrue(ops!!.adsEnabled)
        assertFalse(ops.splashAdsEnabled)
        assertEquals(5, ops.introAdFreeSessions)
        assertEquals(120L, ops.hotStartSplashCooldownSeconds)
        assertEquals(90L, ops.interstitialCooldownSeconds)
        assertEquals(8, ops.interstitialDailyCap)
        assertEquals(9, ops.minSupportedAndroidVersionCode)
        assertTrue(ops.maintenanceMode)
        assertEquals("系统维护中", ops.maintenanceMessage("zh"))
        assertEquals("Scheduled maintenance", ops.maintenanceMessage("en"))
    }
}
