package com.peelpage.penguinjournal.core.domain

import com.peelpage.penguinjournal.core.domain.pricing.PaywallPricingPolicy
import com.peelpage.penguinjournal.core.domain.pricing.ProExpiryAlertKind
import com.peelpage.penguinjournal.core.domain.pricing.ProMembershipPolicy
import com.peelpage.penguinjournal.core.domain.pricing.ProPlanTier
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ProMembershipPolicyTest {
    private val now = 1_700_000_000_000L
    private val dayMs = 86_400_000L

    @Test
    fun evaluatesActivePlansAndExpiryAlertsAccurately() {
        val annualExpiring = ProMembershipPolicy.evaluate(
            isProFlag = true,
            proSource = "subscription",
            proProductId = "peelpage.pro.annual",
            expiresAtEpochMillis = now + 5L * dayMs,
            lastExpiredAtEpochMillis = null,
            isAutoRenewing = false,
            nowEpochMillis = now
        )
        assertTrue(annualExpiring.isPro)
        assertEquals(ProPlanTier.ANNUAL, annualExpiring.tier)
        assertEquals(5, annualExpiring.daysRemaining)
        assertEquals(ProExpiryAlertKind.EXPIRING_SOON, annualExpiring.alertKind)
        assertTrue(annualExpiring.canUpgradeOrChangePlan)

        val autoRenewFar = ProMembershipPolicy.evaluate(
            isProFlag = true,
            proSource = "subscription",
            proProductId = "peelpage.pro.monthly",
            expiresAtEpochMillis = now + 5L * dayMs,
            lastExpiredAtEpochMillis = null,
            isAutoRenewing = true,
            nowEpochMillis = now
        )
        assertEquals(ProPlanTier.MONTHLY, autoRenewFar.tier)
        assertEquals(ProExpiryAlertKind.NONE, autoRenewFar.alertKind)

        val autoRenewNear = ProMembershipPolicy.evaluate(
            isProFlag = true,
            proSource = "subscription",
            proProductId = "peelpage.pro.weekly",
            expiresAtEpochMillis = now + 2L * dayMs,
            lastExpiredAtEpochMillis = null,
            isAutoRenewing = true,
            nowEpochMillis = now
        )
        assertEquals(ProPlanTier.WEEKLY, autoRenewNear.tier)
        assertEquals(ProExpiryAlertKind.EXPIRING_SOON, autoRenewNear.alertKind)
    }

    @Test
    fun evaluatesLifetimeAdminGrantAndRecentlyExpiredWindow() {
        val lifetime = ProMembershipPolicy.evaluate(
            isProFlag = true,
            proSource = "lifetime",
            proProductId = "peelpage.pro.lifetime",
            expiresAtEpochMillis = null,
            lastExpiredAtEpochMillis = null,
            isAutoRenewing = false,
            nowEpochMillis = now
        )
        assertTrue(lifetime.isLifetime)
        assertFalse(lifetime.canUpgradeOrChangePlan)
        assertEquals(ProExpiryAlertKind.NONE, lifetime.alertKind)

        val recentlyExpired = ProMembershipPolicy.evaluate(
            isProFlag = false,
            proSource = "none",
            proProductId = null,
            expiresAtEpochMillis = null,
            lastExpiredAtEpochMillis = now - 3L * dayMs,
            isAutoRenewing = false,
            nowEpochMillis = now
        )
        assertFalse(recentlyExpired.isPro)
        assertEquals(ProPlanTier.NONE, recentlyExpired.tier)
        assertEquals(ProExpiryAlertKind.RECENTLY_EXPIRED, recentlyExpired.alertKind)

        val oldExpired = ProMembershipPolicy.evaluate(
            isProFlag = false,
            proSource = "none",
            proProductId = null,
            expiresAtEpochMillis = null,
            lastExpiredAtEpochMillis = now - 20L * dayMs,
            isAutoRenewing = false,
            nowEpochMillis = now
        )
        assertEquals(ProExpiryAlertKind.NONE, oldExpired.alertKind)
    }

    @Test
    fun evaluatesWinbackSkuTierAndPricingPolicyRules() {
        val winback = ProMembershipPolicy.evaluate(
            isProFlag = true,
            proSource = "subscription",
            proProductId = "peelpage.pro.annual.winback",
            expiresAtEpochMillis = now + 360L * dayMs,
            lastExpiredAtEpochMillis = null,
            isAutoRenewing = true,
            nowEpochMillis = now
        )
        assertTrue(winback.isPro)
        assertEquals(ProPlanTier.ANNUAL, winback.tier)

        assertEquals(33, PaywallPricingPolicy.discountPercent(29_990_000L, 19_990_000L))
        assertTrue(PaywallPricingPolicy.shouldShowWinback(isPro = false, lastShownAtMillis = null, nowEpochMillis = now))
        assertFalse(PaywallPricingPolicy.shouldShowWinback(isPro = true, lastShownAtMillis = null, nowEpochMillis = now))
        assertFalse(
            PaywallPricingPolicy.shouldShowWinback(
                isPro = false,
                lastShownAtMillis = now - 15L * dayMs,
                nowEpochMillis = now
            )
        )
        assertTrue(
            PaywallPricingPolicy.shouldShowWinback(
                isPro = false,
                lastShownAtMillis = now - 31L * dayMs,
                nowEpochMillis = now
            )
        )

        assertFalse(PaywallPricingPolicy.shouldShowCloudSyncNudge(isPro = false, recordedEntryCount = 4, dismissed = false))
        assertTrue(PaywallPricingPolicy.shouldShowCloudSyncNudge(isPro = false, recordedEntryCount = 5, dismissed = false))
        assertFalse(PaywallPricingPolicy.shouldShowCloudSyncNudge(isPro = true, recordedEntryCount = 6, dismissed = false))
        assertFalse(PaywallPricingPolicy.shouldShowCloudSyncNudge(isPro = false, recordedEntryCount = 6, dismissed = true))
    }
}
