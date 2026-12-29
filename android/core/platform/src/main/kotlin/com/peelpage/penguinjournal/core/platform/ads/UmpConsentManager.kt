package com.peelpage.penguinjournal.core.platform.ads

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.google.android.ump.ConsentInformation
import com.google.android.ump.ConsentRequestParameters
import com.google.android.ump.UserMessagingPlatform
import com.secmtp.sdk.core.api.ATAdConst
import com.secmtp.sdk.core.api.ATSDK
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.atomic.AtomicBoolean

data class UmpConsentState(
    val canRequestAds: Boolean,
    val isInEea: Boolean,
    val adStorageGranted: Boolean,
    val adUserDataGranted: Boolean,
    val adPersonalizationGranted: Boolean
) {
    companion object {
        val restricted = UmpConsentState(
            canRequestAds = false,
            isInEea = false,
            adStorageGranted = false,
            adUserDataGranted = false,
            adPersonalizationGranted = false
        )

        val unrestricted = UmpConsentState(
            canRequestAds = true,
            isInEea = false,
            adStorageGranted = true,
            adUserDataGranted = true,
            adPersonalizationGranted = true
        )
    }
}

class UmpConsentManager(
    context: Context,
    private val enabled: Boolean
) {
    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val defaultPrefs = appContext.getSharedPreferences(
        "${appContext.packageName}_preferences",
        Context.MODE_PRIVATE
    )
    private val consentInformation: ConsentInformation =
        UserMessagingPlatform.getConsentInformation(appContext)

    private val _isPrivacyOptionsRequired = MutableStateFlow(false)
    val isPrivacyOptionsRequired: StateFlow<Boolean> = _isPrivacyOptionsRequired.asStateFlow()

    @Volatile
    var onConsentStateUpdated: ((UmpConsentState) -> Unit)? = null

    val canRequestAds: Boolean
        get() = currentConsentState().canRequestAds

    fun currentConsentState(): UmpConsentState {
        if (!enabled) return UmpConsentState.unrestricted
        val canRequest = runCatching { consentInformation.canRequestAds() }.getOrDefault(false)
        val gdprApplies = defaultPrefs.getInt(KEY_IABTCF_GDPR_APPLIES, -1)
        val purposeConsents = defaultPrefs.getString(KEY_IABTCF_PURPOSE_CONSENTS, "").orEmpty()
        return evaluateConsentState(
            enabled = enabled,
            canRequestAds = canRequest,
            gdprApplies = gdprApplies,
            purposeConsents = purposeConsents
        )
    }

    fun refreshPrivacyOptionsStatus() {
        val required = runCatching {
            consentInformation.privacyOptionsRequirementStatus ==
                ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED
        }.getOrDefault(false)
        _isPrivacyOptionsRequired.value = required
    }

    fun requestConsentAndShowIfRequired(
        activity: Activity,
        timeoutMillis: Long = DEFAULT_TIMEOUT_MILLIS,
        onComplete: (UmpConsentState) -> Unit
    ) {
        if (!enabled) {
            val state = UmpConsentState.unrestricted
            syncGdprStatusToTopOn(state)
            onConsentStateUpdated?.invoke(state)
            onComplete(state)
            return
        }

        val completed = AtomicBoolean(false)
        val timeoutToken = Any()
        fun finishOnce(source: String) {
            if (!completed.compareAndSet(false, true)) return
            mainHandler.removeCallbacksAndMessages(timeoutToken)
            refreshPrivacyOptionsStatus()
            val state = currentConsentState()
            syncGdprStatusToTopOn(state)
            onConsentStateUpdated?.invoke(state)
            Log.i(
                TAG,
                "UMP consent finished ($source): status=${consentInformation.consentStatus}, " +
                    "canRequestAds=${state.canRequestAds}, personalized=${state.adPersonalizationGranted}, " +
                    "eea=${state.isInEea}, privacyOptionsRequired=${_isPrivacyOptionsRequired.value}"
            )
            onComplete(state)
        }

        // Guard only the network info-update request; cancel once a consent form is presented to the user.
        mainHandler.postAtTime(
            { finishOnce("timeout") },
            timeoutToken,
            android.os.SystemClock.uptimeMillis() + timeoutMillis
        )

        val params = ConsentRequestParameters.Builder()
            .setTagForUnderAgeOfConsent(false)
            .build()

        runCatching {
            consentInformation.requestConsentInfoUpdate(
                activity,
                params,
                {
                    if (activity.isFinishing || activity.isDestroyed) {
                        finishOnce("activity_destroyed")
                        return@requestConsentInfoUpdate
                    }
                    if (consentInformation.consentStatus == ConsentInformation.ConsentStatus.REQUIRED &&
                        consentInformation.isConsentFormAvailable
                    ) {
                        mainHandler.removeCallbacksAndMessages(timeoutToken)
                    }
                    UserMessagingPlatform.loadAndShowConsentFormIfRequired(activity) { formError ->
                        if (formError != null) {
                            Log.w(TAG, "UMP form error (${formError.errorCode}): ${formError.message}")
                        }
                        finishOnce("form_flow")
                    }
                },
                { requestError ->
                    Log.w(TAG, "UMP info update failed (${requestError.errorCode}): ${requestError.message}")
                    finishOnce("update_error")
                }
            )
        }.onFailure { error ->
            Log.w(TAG, "UMP request failed", error)
            finishOnce("exception")
        }
    }

    fun showPrivacyOptionsForm(
        activity: Activity,
        onDismissed: (errorMessage: String?) -> Unit = {}
    ) {
        runCatching {
            UserMessagingPlatform.showPrivacyOptionsForm(activity) { formError ->
                refreshPrivacyOptionsStatus()
                val state = currentConsentState()
                syncGdprStatusToTopOn(state)
                onConsentStateUpdated?.invoke(state)
                onDismissed(formError?.message)
            }
        }.onFailure { error ->
            Log.w(TAG, "Failed to show UMP privacy options form", error)
            onDismissed(error.message)
        }
    }

    private fun syncGdprStatusToTopOn(state: UmpConsentState) {
        runCatching {
            val level = if (state.adPersonalizationGranted) ATSDK.PERSONALIZED else ATSDK.NONPERSONALIZED
            ATSDK.setGDPRUploadDataLevel(appContext, level)
            val personalizedStatus = if (state.adPersonalizationGranted) {
                ATAdConst.PRIVACY.PERSIONALIZED_ALLOW_STATUS
            } else {
                ATAdConst.PRIVACY.PERSIONALIZED_LIMIT_STATUS
            }
            ATSDK.setPersonalizedAdStatus(personalizedStatus)
        }
    }

    companion object {
        private const val TAG = "UmpConsentManager"
        private const val DEFAULT_TIMEOUT_MILLIS = 3500L
        private const val KEY_IABTCF_GDPR_APPLIES = "IABTCF_gdprApplies"
        private const val KEY_IABTCF_PURPOSE_CONSENTS = "IABTCF_PurposeConsents"

        fun evaluateConsentState(
            enabled: Boolean,
            canRequestAds: Boolean,
            gdprApplies: Int,
            purposeConsents: String
        ): UmpConsentState {
            if (!enabled) return UmpConsentState.unrestricted
            val inEea = gdprApplies == 1
            if (!canRequestAds) {
                return UmpConsentState(
                    canRequestAds = false,
                    isInEea = inEea,
                    adStorageGranted = false,
                    adUserDataGranted = false,
                    adPersonalizationGranted = false
                )
            }
            if (!inEea) {
                return UmpConsentState.unrestricted
            }
            // IAB TCF v2.2 1-based purposes: 1=store/access, 3=personalized profile, 4=personalized ads.
            val p1 = purposeConsents.getOrNull(0) == '1'
            val p3 = purposeConsents.getOrNull(2) == '1'
            val p4 = purposeConsents.getOrNull(3) == '1'
            val personalized = p1 && p3 && p4
            val adUserData = p1 && (p3 || p4)
            return UmpConsentState(
                canRequestAds = true,
                isInEea = true,
                adStorageGranted = p1,
                adUserDataGranted = adUserData,
                adPersonalizationGranted = personalized
            )
        }
    }
}
