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

enum class ProPlanTier {
    NONE,
    WEEKLY,
    MONTHLY,
    ANNUAL,
    LIFETIME,
    ADMIN_GRANT
}

enum class ProExpiryAlertKind {
    NONE,
    EXPIRING_SOON,
    RECENTLY_EXPIRED
}

data class ProMembershipStatus(
    val isPro: Boolean,
    val tier: ProPlanTier,
    val productId: String?,
    val proSource: String,
    val expiresAtEpochMillis: Long?,
    val isAutoRenewing: Boolean,
    val daysRemaining: Int?,
    val alertKind: ProExpiryAlertKind
) {
    val isLifetime: Boolean
        get() = tier == ProPlanTier.LIFETIME || (isPro && expiresAtEpochMillis == null && proSource != "admin_grant")

    val canUpgradeOrChangePlan: Boolean
        get() = !isLifetime
}

object ProMembershipPolicy {
    private const val DAY_MILLIS = 86_400_000L
    const val NON_RENEWING_REMINDER_DAYS = 7
    const val AUTO_RENEWING_REMINDER_DAYS = 3
    const val RECENT_EXPIRY_WINDOW_DAYS = 14

    fun evaluate(
        isProFlag: Boolean,
        proSource: String,
        proProductId: String?,
        expiresAtEpochMillis: Long?,
        lastExpiredAtEpochMillis: Long?,
        isAutoRenewing: Boolean,
        nowEpochMillis: Long
    ): ProMembershipStatus {
        val active = DualPrice.isProActive(isProFlag, expiresAtEpochMillis, nowEpochMillis)
        val normalizedSource = proSource.trim().lowercase()
        val normalizedProduct = proProductId?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }

        val tier = when {
            !active -> ProPlanTier.NONE
            normalizedSource == "admin_grant" -> ProPlanTier.ADMIN_GRANT
            normalizedSource == "lifetime" || expiresAtEpochMillis == null -> ProPlanTier.LIFETIME
            normalizedProduct == "peelpage.pro.weekly" -> ProPlanTier.WEEKLY
            normalizedProduct == "peelpage.pro.monthly" -> ProPlanTier.MONTHLY
            normalizedProduct == "peelpage.pro.annual" ||
                normalizedProduct == "peelpage.pro.annual.winback" ||
                normalizedProduct == "peelpage.pro.yearly" -> ProPlanTier.ANNUAL
            else -> inferTierFromRemainingWindow(expiresAtEpochMillis, nowEpochMillis)
        }

        val daysRemaining = if (active && expiresAtEpochMillis != null) {
            val diff = expiresAtEpochMillis - nowEpochMillis
            if (diff <= 0L) 0 else ((diff + DAY_MILLIS - 1L) / DAY_MILLIS).toInt()
        } else {
            null
        }

        val effectiveExpiryForHistory = expiresAtEpochMillis ?: lastExpiredAtEpochMillis
        val alertKind = when {
            active && expiresAtEpochMillis != null && daysRemaining != null -> {
                val threshold = if (isAutoRenewing) AUTO_RENEWING_REMINDER_DAYS else NON_RENEWING_REMINDER_DAYS
                if (daysRemaining in 1..threshold) ProExpiryAlertKind.EXPIRING_SOON else ProExpiryAlertKind.NONE
            }
            !active && effectiveExpiryForHistory != null -> {
                val elapsed = nowEpochMillis - effectiveExpiryForHistory
                if (elapsed in 1L..(RECENT_EXPIRY_WINDOW_DAYS.toLong() * DAY_MILLIS)) {
                    ProExpiryAlertKind.RECENTLY_EXPIRED
                } else {
                    ProExpiryAlertKind.NONE
                }
            }
            else -> ProExpiryAlertKind.NONE
        }

        return ProMembershipStatus(
            isPro = active,
            tier = tier,
            productId = if (active) normalizedProduct else null,
            proSource = if (active) normalizedSource.ifEmpty { "subscription" } else "none",
            expiresAtEpochMillis = if (active) expiresAtEpochMillis else effectiveExpiryForHistory,
            isAutoRenewing = active && tier != ProPlanTier.LIFETIME && tier != ProPlanTier.ADMIN_GRANT && isAutoRenewing,
            daysRemaining = daysRemaining,
            alertKind = alertKind
        )
    }

    private fun inferTierFromRemainingWindow(expiresAtEpochMillis: Long, nowEpochMillis: Long): ProPlanTier {
        val days = ((expiresAtEpochMillis - nowEpochMillis) / DAY_MILLIS).toInt()
        return when {
            days > 45 -> ProPlanTier.ANNUAL
            days > 10 -> ProPlanTier.MONTHLY
            else -> ProPlanTier.WEEKLY
        }
    }
}

object PaywallPricingPolicy {
    const val WINBACK_COOLDOWN_DAYS = 30L
    const val CLOUD_SYNC_NUDGE_THRESHOLD = 5
    private const val DAY_MILLIS = 86_400_000L

    fun discountPercent(regularPriceMicros: Long, offerPriceMicros: Long): Int? {
        if (regularPriceMicros <= 0L || offerPriceMicros <= 0L || offerPriceMicros >= regularPriceMicros) {
            return null
        }
        val pct = kotlin.math.round(
            ((regularPriceMicros - offerPriceMicros).toDouble() / regularPriceMicros.toDouble()) * 100.0
        ).toInt()
        return pct.takeIf { it in 5..95 }
    }

    fun shouldShowWinback(
        isPro: Boolean,
        lastShownAtMillis: Long?,
        nowEpochMillis: Long,
        cooldownDays: Long = WINBACK_COOLDOWN_DAYS
    ): Boolean {
        if (isPro) return false
        if (lastShownAtMillis == null || lastShownAtMillis <= 0L) return true
        return nowEpochMillis - lastShownAtMillis >= cooldownDays * DAY_MILLIS
    }

    fun shouldShowCloudSyncNudge(
        isPro: Boolean,
        recordedEntryCount: Int,
        dismissed: Boolean
    ): Boolean = !isPro && !dismissed && recordedEntryCount >= CLOUD_SYNC_NUDGE_THRESHOLD
}
