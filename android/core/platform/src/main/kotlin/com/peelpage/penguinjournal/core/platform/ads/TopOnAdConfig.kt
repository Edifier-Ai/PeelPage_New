package com.peelpage.penguinjournal.core.platform.ads

import android.content.Context
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable
data class TopOnAdConfig(
    val appId: String,
    val appKey: String,
    val splashPlacementId: String,
    val interstitialPlacementId: String = "",
    val defaultRewardedPlacementId: String,
    val rewardedPlacementIds: Map<String, String> = emptyMap(),
    val adjustAppToken: String = "",
    val adjustEventTokens: Map<String, String> = emptyMap(),
    val splashTimeoutMillis: Int = DEFAULT_SPLASH_TIMEOUT_MILLIS,
    val hotStartSplashCooldownSeconds: Long = DEFAULT_HOT_START_COOLDOWN_SECONDS,
    val interstitialCooldownSeconds: Long = DEFAULT_INTERSTITIAL_COOLDOWN_SECONDS,
    val enableUmpConsent: Boolean = true,
    val enableNetworkLogDebug: Boolean = false
) {
    val isSdkConfigured: Boolean
        get() = appId.isNotBlank() && appKey.isNotBlank() && !appId.startsWith("YOUR_")

    val isSplashConfigured: Boolean
        get() = isSdkConfigured && splashPlacementId.isNotBlank() && !splashPlacementId.startsWith("YOUR_")

    val isInterstitialConfigured: Boolean
        get() = isSdkConfigured && interstitialPlacementId.isNotBlank() && !interstitialPlacementId.startsWith("YOUR_")

    val isAdjustConfigured: Boolean
        get() = adjustAppToken.isNotBlank() && !adjustAppToken.startsWith("YOUR_")

    fun rewardedPlacementIdFor(placement: RewardedAdPlacement): String {
        val dedicated = rewardedPlacementIds[placement.rawKey]?.trim().orEmpty()
        if (dedicated.isNotEmpty() && !dedicated.startsWith("YOUR_")) {
            return dedicated
        }
        val fallback = defaultRewardedPlacementId.trim()
        return if (fallback.isNotEmpty() && !fallback.startsWith("YOUR_")) fallback else ""
    }

    fun adjustEventTokenFor(eventKey: String): String {
        val raw = adjustEventTokens[eventKey]?.trim().orEmpty()
        return if (raw.isNotEmpty() && !raw.startsWith("YOUR_")) raw else ""
    }

    companion object {
        const val DEFAULT_SPLASH_TIMEOUT_MILLIS = 8000
        const val DEFAULT_HOT_START_COOLDOWN_SECONDS = 300L
        const val DEFAULT_INTERSTITIAL_COOLDOWN_SECONDS = 180L

        const val PRIVACY_POLICY_URL = "https://bitraode.com/privacyPolicy.html"
        const val TERMS_OF_SERVICE_URL = "https://bitraode.com/termsOfService.html"
        const val ACCOUNT_DELETION_URL = "https://bitraode.com/accountDeletion.html"
        const val SUPPORT_URL = "https://bitraode.com"
        const val OFFICIAL_WEBSITE_URL = "https://bitraode.com"

        val empty = TopOnAdConfig(
            appId = "",
            appKey = "",
            splashPlacementId = "",
            interstitialPlacementId = "",
            defaultRewardedPlacementId = ""
        )
    }
}

object TopOnAdConfigLoader {
    private const val ASSET_FILE_NAME = "topon_ads.json"
    private val json = Json { ignoreUnknownKeys = true }

    fun load(context: Context): TopOnAdConfig =
        runCatching {
            context.applicationContext.assets.open(ASSET_FILE_NAME).bufferedReader().use { reader ->
                parse(reader.readText())
            }
        }.getOrDefault(TopOnAdConfig.empty)

    fun parse(rawJson: String): TopOnAdConfig =
        runCatching { json.decodeFromString<TopOnAdConfig>(rawJson) }
            .getOrDefault(TopOnAdConfig.empty)
}
