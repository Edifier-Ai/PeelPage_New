package com.peelpage.penguinjournal.core.platform.security

import android.content.Context
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity

enum class BiometricAvailability {
    AVAILABLE,
    NO_HARDWARE,
    HARDWARE_UNAVAILABLE,
    NOT_ENROLLED,
    SECURITY_UPDATE_REQUIRED,
    UNSUPPORTED
}

object AppLockManager {
    fun classifyBiometricStatus(statusCode: Int): BiometricAvailability = when (statusCode) {
        BiometricManager.BIOMETRIC_SUCCESS -> BiometricAvailability.AVAILABLE
        BiometricManager.BIOMETRIC_ERROR_NO_HARDWARE -> BiometricAvailability.NO_HARDWARE
        BiometricManager.BIOMETRIC_ERROR_HW_UNAVAILABLE -> BiometricAvailability.HARDWARE_UNAVAILABLE
        BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> BiometricAvailability.NOT_ENROLLED
        BiometricManager.BIOMETRIC_ERROR_SECURITY_UPDATE_REQUIRED -> BiometricAvailability.SECURITY_UPDATE_REQUIRED
        else -> BiometricAvailability.UNSUPPORTED
    }

    fun isBiometricStatusUsable(statusCode: Int): Boolean =
        classifyBiometricStatus(statusCode) == BiometricAvailability.AVAILABLE

    fun isValidPinFormat(rawPin: String): Boolean =
        rawPin.length in 4..6 && rawPin.all { it in '0'..'9' }

    fun shouldLockOnBackground(isLockEnabled: Boolean, hasPinConfigured: Boolean): Boolean =
        isLockEnabled && hasPinConfigured

    fun canOfferBiometricUnlock(
        isLockEnabled: Boolean,
        isBiometricEnabled: Boolean,
        availability: BiometricAvailability
    ): Boolean = isLockEnabled && isBiometricEnabled && availability == BiometricAvailability.AVAILABLE

    fun canAuthenticateBiometric(context: Context): Boolean {
        val manager = BiometricManager.from(context)
        val res = manager.canAuthenticate(
            BiometricManager.Authenticators.BIOMETRIC_STRONG or
                BiometricManager.Authenticators.BIOMETRIC_WEAK
        )
        return isBiometricStatusUsable(res)
    }

    fun authenticateBiometric(
        activity: FragmentActivity,
        title: String,
        subtitle: String,
        negativeButtonText: String,
        onSuccess: () -> Unit,
        onFailure: () -> Unit = {}
    ) {
        if (!canAuthenticateBiometric(activity)) {
            onFailure()
            return
        }
        val executor = ContextCompat.getMainExecutor(activity)
        val prompt = BiometricPrompt(
            activity,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    onSuccess()
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    onFailure()
                }
            }
        )
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setSubtitle(subtitle)
            .setNegativeButtonText(negativeButtonText)
            .setAllowedAuthenticators(
                BiometricManager.Authenticators.BIOMETRIC_STRONG or
                    BiometricManager.Authenticators.BIOMETRIC_WEAK
            )
            .build()
        prompt.authenticate(info)
    }
}
