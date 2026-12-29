package com.peelpage.penguinjournal.core.platform.billing

enum class BillingProductType {
    SUBS,
    INAPP
}

enum class BillingPurchaseState {
    UNSPECIFIED,
    PURCHASED,
    PENDING
}

enum class BillingResponseStatus {
    OK,
    USER_CANCELED,
    ITEM_ALREADY_OWNED,
    SERVICE_UNAVAILABLE,
    DEVELOPER_ERROR,
    ERROR
}

enum class BillingPurchaseOutcome {
    PURCHASED,
    PENDING,
    USER_CANCELED,
    ALREADY_OWNED,
    ACCOUNT_CONFLICT,
    VERIFICATION_FAILED,
    UNAVAILABLE,
    ERROR
}

enum class BillingRestoreStatus {
    RESTORED,
    NO_ACTIVE_PURCHASES,
    PENDING,
    ACCOUNT_CONFLICT,
    VERIFICATION_FAILED,
    SERVICE_UNAVAILABLE
}

enum class BillingCatalogState {
    LOADING,
    LOADED,
    UNAVAILABLE
}

enum class BillingEntitlementVerifyStatus {
    VERIFIED,
    ACCOUNT_CONFLICT,
    RETRYABLE_ERROR
}

data class BillingEntitlementVerification(
    val status: BillingEntitlementVerifyStatus = BillingEntitlementVerifyStatus.VERIFIED,
    val serverAcknowledged: Boolean = false,
    val verifiedExpiresAtMillis: Long? = null,
    val isActive: Boolean = true
) {
    val isVerified: Boolean
        get() = status == BillingEntitlementVerifyStatus.VERIFIED
}

data class BillingSubscriptionReplacement(
    val oldPurchaseToken: String,
    val replacementMode: Int
)

data class BillingProductOffer(
    val productId: String,
    val productType: BillingProductType,
    val formattedPrice: String,
    val offerToken: String? = null,
    val priceAmountMicros: Long = 0L,
    val priceCurrencyCode: String = "",
    val billingPeriodIso: String? = null,
    val hasFreeTrial: Boolean = false,
    val freeTrialPeriodIso: String? = null,
    val freeTrialDays: Int? = null,
    val introFormattedPrice: String? = null,
    val introPriceAmountMicros: Long? = null,
    val basePlanId: String? = null
)

data class BillingPurchaseRecord(
    val purchaseToken: String,
    val productIds: List<String>,
    val state: BillingPurchaseState,
    val isAcknowledged: Boolean,
    val purchaseTimeMillis: Long = 0L,
    val isAutoRenewing: Boolean = false,
    val accountId: String? = null,
    val orderId: String = "",
    val signature: String = ""
)

data class VerifiedPurchaseAnalyticsEvent(
    val productId: String,
    val isSubscription: Boolean,
    val priceAmountMicros: Long,
    val currencyCode: String,
    val orderId: String,
    val signature: String,
    val purchaseToken: String,
    val purchaseTimeMillis: Long
)

data class BillingPurchasesQueryResult(
    val ok: Boolean,
    val purchases: List<BillingPurchaseRecord> = emptyList()
)

data class BillingPurchaseUpdate(
    val status: BillingResponseStatus,
    val purchases: List<BillingPurchaseRecord>
)

interface BillingEntitlementSink {
    suspend fun acceptsAccount(accountId: String?): Boolean = accountId == null

    suspend fun verifyStorePurchase(
        productId: String,
        purchaseToken: String
    ): BillingEntitlementVerification = BillingEntitlementVerification()

    suspend fun grantProEntitlement(
        proSource: String,
        expiresAtMillis: Long?,
        productId: String,
        purchaseToken: String,
        isAuthoritativeFullSync: Boolean = false,
        isAutoRenewing: Boolean = false,
        isRestore: Boolean = false
    )

    suspend fun revokeStoreProEntitlement()
}

interface BillingGateway {
    val isConnected: Boolean

    suspend fun queryProducts(
        productType: BillingProductType,
        productIds: List<String>
    ): List<BillingProductOffer>

    suspend fun launchPurchaseFlow(
        productId: String,
        productType: BillingProductType,
        offerToken: String?,
        replacement: BillingSubscriptionReplacement? = null
    ): BillingResponseStatus

    suspend fun acknowledgePurchase(purchaseToken: String): Boolean

    suspend fun queryActivePurchases(
        productType: BillingProductType
    ): BillingPurchasesQueryResult
}
