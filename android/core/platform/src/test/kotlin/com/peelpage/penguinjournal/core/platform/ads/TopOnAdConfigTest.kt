package com.peelpage.penguinjournal.core.platform.ads

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TopOnAdConfigTest {
    @Test
    fun parseResolvesDedicatedAndFallbackPlacements() {
        val raw = """
            {
              "appId": "h6b20f472930c7",
              "appKey": "acee779210cd93488559ba0897312ba42",
              "splashPlacementId": "n6b20ff5188ce5",
              "interstitialPlacementId": "n6b20f487737b7",
              "defaultRewardedPlacementId": "n6b20f487c3534",
              "rewardedPlacementIds": {
                "daily_free_treat": "b_custom_treat",
                "fish_shortfall_topup": "YOUR_PLACEHOLDER"
              },
              "adjustAppToken": "svzoqwrefbwg",
              "adjustEventTokens": {
                "subscription_purchase": "abc123",
                "starter_pack_purchase": "YOUR_PLACEHOLDER"
              },
              "splashTimeoutMillis": 4500,
              "hotStartSplashCooldownSeconds": 45,
              "interstitialCooldownSeconds": 90,
              "enableUmpConsent": true
            }
        """.trimIndent()

        val config = TopOnAdConfigLoader.parse(raw)
        assertTrue(config.isSdkConfigured)
        assertTrue(config.isSplashConfigured)
        assertTrue(config.isInterstitialConfigured)
        assertTrue(config.isAdjustConfigured)
        assertTrue(config.enableUmpConsent)
        assertEquals(4500, config.splashTimeoutMillis)
        assertEquals(45L, config.hotStartSplashCooldownSeconds)
        assertEquals(90L, config.interstitialCooldownSeconds)
        assertEquals("n6b20f487737b7", config.interstitialPlacementId)
        assertEquals("svzoqwrefbwg", config.adjustAppToken)
        assertEquals("abc123", config.adjustEventTokenFor("subscription_purchase"))
        assertEquals("", config.adjustEventTokenFor("starter_pack_purchase"))
        assertEquals("", config.adjustEventTokenFor("missing_key"))
        assertEquals("b_custom_treat", config.rewardedPlacementIdFor(RewardedAdPlacement.DAILY_FREE_TREAT))
        assertEquals("n6b20f487c3534", config.rewardedPlacementIdFor(RewardedAdPlacement.FISH_SHORTFALL_TOP_UP))
        assertEquals("n6b20f487c3534", config.rewardedPlacementIdFor(RewardedAdPlacement.LEVEL_UP_DOUBLE_GIFT))
        assertEquals("https://bitraode.com/privacyPolicy.html", TopOnAdConfig.PRIVACY_POLICY_URL)
        assertEquals("https://bitraode.com/termsOfService.html", TopOnAdConfig.TERMS_OF_SERVICE_URL)
        assertEquals("https://bitraode.com/accountDeletion.html", TopOnAdConfig.ACCOUNT_DELETION_URL)
        assertEquals("https://bitraode.com", TopOnAdConfig.SUPPORT_URL)
        assertEquals("https://bitraode.com", TopOnAdConfig.OFFICIAL_WEBSITE_URL)
    }

    @Test
    fun parseRejectsPlaceholderAndMalformedConfig() {
        val placeholder = """
            {
              "appId": "YOUR_TOPON_APP_ID",
              "appKey": "YOUR_TOPON_APP_KEY",
              "splashPlacementId": "YOUR_TOPON_SPLASH_PLACEMENT_ID",
              "interstitialPlacementId": "YOUR_TOPON_INTERSTITIAL_PLACEMENT_ID",
              "defaultRewardedPlacementId": "YOUR_TOPON_REWARDED_PLACEMENT_ID",
              "adjustAppToken": "YOUR_ADJUST_APP_TOKEN"
            }
        """.trimIndent()

        val parsedPlaceholder = TopOnAdConfigLoader.parse(placeholder)
        assertFalse(parsedPlaceholder.isSdkConfigured)
        assertFalse(parsedPlaceholder.isSplashConfigured)
        assertFalse(parsedPlaceholder.isInterstitialConfigured)
        assertFalse(parsedPlaceholder.isAdjustConfigured)
        assertEquals("", parsedPlaceholder.rewardedPlacementIdFor(RewardedAdPlacement.DAILY_FREE_TREAT))

        val malformed = TopOnAdConfigLoader.parse("{not-valid-json")
        assertFalse(malformed.isSdkConfigured)
        assertFalse(malformed.isSplashConfigured)
        assertFalse(malformed.isInterstitialConfigured)
        assertFalse(malformed.isAdjustConfigured)
        assertEquals(300L, TopOnAdConfig.DEFAULT_HOT_START_COOLDOWN_SECONDS)
        assertEquals(180L, TopOnAdConfig.DEFAULT_INTERSTITIAL_COOLDOWN_SECONDS)
        assertEquals(300L, TopOnAdConfig.empty.hotStartSplashCooldownSeconds)
        assertEquals(180L, TopOnAdConfig.empty.interstitialCooldownSeconds)
    }
}
