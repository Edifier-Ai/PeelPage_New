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
    UNAVAILABLE,
    ERROR
}

data class BillingProductOffer(
    val productId: String,
    val productType: BillingProductType,
    val formattedPrice: String,
    val offerToken: String? = null
)

data class BillingPurchaseRecord(
    val purchaseToken: String,
    val productIds: List<String>,
    val state: BillingPurchaseState,
    val isAcknowledged: Boolean,
    val purchaseTimeMillis: Long = 0L,
    val isAutoRenewing: Boolean = false,
    val accountId: String? = null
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

    suspend fun grantProEntitlement(
        proSource: String,
        expiresAtMillis: Long?,
        productId: String,
        purchaseToken: String,
        isAuthoritativeFullSync: Boolean = false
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
        offerToken: String?
    ): BillingResponseStatus

    suspend fun acknowledgePurchase(purchaseToken: String): Boolean

    suspend fun queryActivePurchases(
        productType: BillingProductType
    ): BillingPurchasesQueryResult
}
