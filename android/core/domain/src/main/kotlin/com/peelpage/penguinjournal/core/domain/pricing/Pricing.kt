package com.peelpage.penguinjournal.core.domain.pricing

data class PackPrice(
    val regularPriceFish: Int,
    val proPriceFish: Int,
    val isProExclusive: Boolean,
    val isAvailable: Boolean = true
)

enum class PurchaseBlock(val rawValue: String) {
    UNAVAILABLE("unavailable"),
    PRO_REQUIRED("proRequired"),
    INSUFFICIENT_FISH("insufficientFish")
}

data class PurchaseQuote(
    val status: String,
    val finalPrice: Int,
    val acquiredVia: String,
    val block: PurchaseBlock?
) {
    val canPurchase: Boolean
        get() = block == null && status == "purchased"
}

object DualPrice {
    fun quote(
        pack: PackPrice,
        isPro: Boolean,
        balance: Int,
        alreadyOwned: Boolean
    ): PurchaseQuote {
        if (alreadyOwned) {
            return PurchaseQuote("already_owned", 0, "already_owned", null)
        }
        if (!pack.isAvailable) {
            return PurchaseQuote("blocked", 0, "none", PurchaseBlock.UNAVAILABLE)
        }
        if (pack.isProExclusive && !isPro) {
            return PurchaseQuote("blocked", pack.proPriceFish, "none", PurchaseBlock.PRO_REQUIRED)
        }
        val price = if (isPro) pack.proPriceFish else pack.regularPriceFish
        val via = if (isPro) {
            if (price == 0) "pro_free" else "fish_pro_discount"
        } else {
            if (price == 0) "free_claim" else "fish_regular"
        }
        return if (price > balance) {
            PurchaseQuote("blocked", price, via, PurchaseBlock.INSUFFICIENT_FISH)
        } else {
            PurchaseQuote("purchased", price, via, null)
        }
    }

    fun isProActive(isPro: Boolean, expiresAtEpochMillis: Long?, nowEpochMillis: Long): Boolean {
        if (!isPro) return false
        if (expiresAtEpochMillis == null) return true
        return expiresAtEpochMillis > nowEpochMillis
    }
}

object ProPerks {
    const val MONTHLY_GIFT_ITEM_ID = "pro_monthly_gift_item"

    fun canClaimMonthlyGift(isPro: Boolean, monthKey: String, claimedMonths: Set<String>): Boolean =
        isPro && monthKey.isNotEmpty() && !claimedMonths.contains(monthKey)

    fun canClaimMonthlyFreeze(
        isPro: Boolean,
        monthKey: String,
        claimedMonths: Set<String>,
        ownedFreezes: Int,
        maxFreezes: Int = 2
    ): Boolean = isPro && monthKey.isNotEmpty() && !claimedMonths.contains(monthKey) && ownedFreezes < maxFreezes
}

object SalePricing {
    fun isSaleActive(
        salePriceFish: Int?,
        saleUntilEpochMillis: Long?,
        regularOrProBase: Int,
        nowEpochMillis: Long
    ): Boolean {
        val sale = salePriceFish ?: return false
        if (sale < 0 || sale >= regularOrProBase) return false
        return saleUntilEpochMillis == null || saleUntilEpochMillis > nowEpochMillis
    }

    fun remainingText(untilEpochMillis: Long, nowEpochMillis: Long): String? {
        val seconds = ((untilEpochMillis - nowEpochMillis) / 1000L).toInt()
        if (seconds <= 0) return null
        val hours = seconds / 3600
        return when {
            hours >= 24 -> "${hours / 24}d"
            hours >= 1 -> "${hours}h"
            else -> "${maxOf(1, seconds / 60)}m"
        }
    }
}
