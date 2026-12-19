package com.peelpage.penguinjournal.core.platform.security

import androidx.biometric.BiometricManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AppLockPolicyTest {
    @Test
    fun classifyBiometricStatusAndUsabilityCoverAllStatusCodes() {
        assertEquals(
            BiometricAvailability.AVAILABLE,
            AppLockManager.classifyBiometricStatus(BiometricManager.BIOMETRIC_SUCCESS)
        )
        assertEquals(
            BiometricAvailability.NO_HARDWARE,
            AppLockManager.classifyBiometricStatus(BiometricManager.BIOMETRIC_ERROR_NO_HARDWARE)
        )
        assertEquals(
            BiometricAvailability.HARDWARE_UNAVAILABLE,
            AppLockManager.classifyBiometricStatus(BiometricManager.BIOMETRIC_ERROR_HW_UNAVAILABLE)
        )
        assertEquals(
            BiometricAvailability.NOT_ENROLLED,
            AppLockManager.classifyBiometricStatus(BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED)
        )
        assertEquals(
            BiometricAvailability.SECURITY_UPDATE_REQUIRED,
            AppLockManager.classifyBiometricStatus(BiometricManager.BIOMETRIC_ERROR_SECURITY_UPDATE_REQUIRED)
        )
        assertEquals(
            BiometricAvailability.UNSUPPORTED,
            AppLockManager.classifyBiometricStatus(BiometricManager.BIOMETRIC_ERROR_UNSUPPORTED)
        )
        assertEquals(
            BiometricAvailability.UNSUPPORTED,
            AppLockManager.classifyBiometricStatus(BiometricManager.BIOMETRIC_STATUS_UNKNOWN)
        )
        assertEquals(
            BiometricAvailability.UNSUPPORTED,
            AppLockManager.classifyBiometricStatus(-999)
        )

        assertTrue(AppLockManager.isBiometricStatusUsable(BiometricManager.BIOMETRIC_SUCCESS))
        assertFalse(AppLockManager.isBiometricStatusUsable(BiometricManager.BIOMETRIC_ERROR_NO_HARDWARE))
        assertFalse(AppLockManager.isBiometricStatusUsable(BiometricManager.BIOMETRIC_ERROR_HW_UNAVAILABLE))
        assertFalse(AppLockManager.isBiometricStatusUsable(BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED))
        assertFalse(AppLockManager.isBiometricStatusUsable(BiometricManager.BIOMETRIC_ERROR_SECURITY_UPDATE_REQUIRED))
        assertFalse(AppLockManager.isBiometricStatusUsable(BiometricManager.BIOMETRIC_ERROR_UNSUPPORTED))
    }

    @Test
    fun isValidPinFormatValidatesLengthAndDigitsOnly() {
        assertTrue(AppLockManager.isValidPinFormat("0000"))
        assertTrue(AppLockManager.isValidPinFormat("12345"))
        assertTrue(AppLockManager.isValidPinFormat("987654"))

        assertFalse(AppLockManager.isValidPinFormat(""))
        assertFalse(AppLockManager.isValidPinFormat("123"))
        assertFalse(AppLockManager.isValidPinFormat("1234567"))
        assertFalse(AppLockManager.isValidPinFormat("12a4"))
        assertFalse(AppLockManager.isValidPinFormat("12 4"))
        assertFalse(AppLockManager.isValidPinFormat("-123"))
        assertFalse(AppLockManager.isValidPinFormat("1234\n"))
        // Non-ASCII Unicode digits must be rejected so localized IMEs cannot lock out ASCII keypad users
        assertFalse(AppLockManager.isValidPinFormat("٠١٢٣"))
        assertFalse(AppLockManager.isValidPinFormat("०१२३"))
        assertFalse(AppLockManager.isValidPinFormat("０１２３"))
        assertFalse(AppLockManager.isValidPinFormat("12٣4"))
    }

    @Test
    fun shouldLockOnBackgroundAndCanOfferBiometricUnlockTruthTables() {
        assertTrue(AppLockManager.shouldLockOnBackground(isLockEnabled = true, hasPinConfigured = true))
        assertFalse(AppLockManager.shouldLockOnBackground(isLockEnabled = true, hasPinConfigured = false))
        assertFalse(AppLockManager.shouldLockOnBackground(isLockEnabled = false, hasPinConfigured = true))
        assertFalse(AppLockManager.shouldLockOnBackground(isLockEnabled = false, hasPinConfigured = false))

        for (lockEnabled in listOf(false, true)) {
            for (bioEnabled in listOf(false, true)) {
                for (availability in BiometricAvailability.entries) {
                    val expected = lockEnabled && bioEnabled && availability == BiometricAvailability.AVAILABLE
                    assertEquals(
                        "Mismatch for lock=$lockEnabled bio=$bioEnabled avail=$availability",
                        expected,
                        AppLockManager.canOfferBiometricUnlock(lockEnabled, bioEnabled, availability)
                    )
                }
            }
        }
    }
}
