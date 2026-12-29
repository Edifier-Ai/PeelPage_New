package com.peelpage.penguinjournal.core.platform.ads

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UmpConsentStateTest {
    @Test
    fun eeaLimitedConsentDoesNotGrantPersonalization() {
        val state = UmpConsentManager.evaluateConsentState(
            enabled = true,
            canRequestAds = true,
            gdprApplies = 1,
            purposeConsents = "1000000000"
        )
        assertTrue(state.canRequestAds)
        assertTrue(state.isInEea)
        assertTrue(state.adStorageGranted)
        assertFalse(state.adUserDataGranted)
        assertFalse(state.adPersonalizationGranted)
    }

    @Test
    fun eeaFullConsentGrantsPersonalizationAndUserData() {
        val state = UmpConsentManager.evaluateConsentState(
            enabled = true,
            canRequestAds = true,
            gdprApplies = 1,
            purposeConsents = "1111001000"
        )
        assertTrue(state.canRequestAds)
        assertTrue(state.isInEea)
        assertTrue(state.adStorageGranted)
        assertTrue(state.adUserDataGranted)
        assertTrue(state.adPersonalizationGranted)
    }

    @Test
    fun deniedAdsDisablesAllAdSignals() {
        val state = UmpConsentManager.evaluateConsentState(
            enabled = true,
            canRequestAds = false,
            gdprApplies = 1,
            purposeConsents = "1111111111"
        )
        assertFalse(state.canRequestAds)
        assertTrue(state.isInEea)
        assertFalse(state.adStorageGranted)
        assertFalse(state.adUserDataGranted)
        assertFalse(state.adPersonalizationGranted)
    }

    @Test
    fun nonEeaAllowedGrantsUnrestricted() {
        val state = UmpConsentManager.evaluateConsentState(
            enabled = true,
            canRequestAds = true,
            gdprApplies = 0,
            purposeConsents = ""
        )
        assertEquals(UmpConsentState.unrestricted, state)
    }

    @Test
    fun disabledUmpReturnsUnrestricted() {
        val state = UmpConsentManager.evaluateConsentState(
            enabled = false,
            canRequestAds = false,
            gdprApplies = 1,
            purposeConsents = ""
        )
        assertEquals(UmpConsentState.unrestricted, state)
    }
}
