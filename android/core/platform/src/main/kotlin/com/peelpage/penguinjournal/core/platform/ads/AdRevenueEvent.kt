package com.peelpage.penguinjournal.core.platform.ads

import com.secmtp.sdk.core.api.ATAdInfo

data class AdRevenueEvent(
    val adPlatform: String,
    val adSource: String,
    val adFormat: String,
    val adUnitName: String,
    val placementId: String,
    val currency: String,
    val revenue: Double
)

data class AdLifecycleEvent(
    val eventName: String,
    val adFormat: String,
    val placementId: String,
    val scenario: String = "",
    val networkName: String = "",
    val errorCode: String = ""
)

internal fun ATAdInfo.toAdRevenueEvent(): AdRevenueEvent {
    val computedRevenue = publisherRevenue ?: (ecpm / ECPM_DIVISOR)
    val resolvedCurrency = currency?.takeIf { it.isNotBlank() } ?: DEFAULT_CURRENCY
    val resolvedNetwork = networkName?.takeIf { it.isNotBlank() } ?: networkFirmId.toString()
    val resolvedFormat = topOnAdFormat?.takeIf { it.isNotBlank() } ?: format.orEmpty()
    val resolvedPlacement = topOnPlacementId?.takeIf { it.isNotBlank() } ?: placementId.orEmpty()
    val resolvedUnit = adsourceId?.takeIf { it.isNotBlank() }
        ?: networkPlacementId?.takeIf { it.isNotBlank() }
        ?: resolvedPlacement
    return AdRevenueEvent(
        adPlatform = TOPON_AD_PLATFORM,
        adSource = resolvedNetwork,
        adFormat = resolvedFormat,
        adUnitName = resolvedUnit,
        placementId = resolvedPlacement,
        currency = resolvedCurrency,
        revenue = computedRevenue
    )
}

private const val TOPON_AD_PLATFORM = "TopOn"
private const val DEFAULT_CURRENCY = "USD"
private const val ECPM_DIVISOR = 1000.0
