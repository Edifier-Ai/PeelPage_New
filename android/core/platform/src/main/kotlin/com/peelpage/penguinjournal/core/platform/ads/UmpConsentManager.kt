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

class UmpConsentManager(
    context: Context,
    private val enabled: Boolean
) {
    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val consentInformation: ConsentInformation =
        UserMessagingPlatform.getConsentInformation(appContext)

    private val _isPrivacyOptionsRequired = MutableStateFlow(false)
    val isPrivacyOptionsRequired: StateFlow<Boolean> = _isPrivacyOptionsRequired.asStateFlow()

    val canRequestAds: Boolean
        get() = !enabled || runCatching { consentInformation.canRequestAds() }.getOrDefault(true)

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
        onComplete: (canRequestAds: Boolean) -> Unit
    ) {
        if (!enabled) {
            onComplete(true)
            return
        }

        val completed = AtomicBoolean(false)
        val timeoutToken = Any()
        fun finishOnce(source: String) {
            if (!completed.compareAndSet(false, true)) return
            mainHandler.removeCallbacksAndMessages(timeoutToken)
            refreshPrivacyOptionsStatus()
            val allowed = runCatching { consentInformation.canRequestAds() }.getOrDefault(true)
            syncGdprStatusToTopOn(allowed)
            Log.i(
                TAG,
                "UMP consent finished ($source): status=${consentInformation.consentStatus}, " +
                    "canRequestAds=$allowed, privacyOptionsRequired=${_isPrivacyOptionsRequired.value}"
            )
            onComplete(allowed)
        }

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
                val allowed = runCatching { consentInformation.canRequestAds() }.getOrDefault(true)
                syncGdprStatusToTopOn(allowed)
                onDismissed(formError?.message)
            }
        }.onFailure { error ->
            Log.w(TAG, "Failed to show UMP privacy options form", error)
            onDismissed(error.message)
        }
    }

    private fun syncGdprStatusToTopOn(canRequestAds: Boolean) {
        runCatching {
            val level = if (canRequestAds) ATSDK.PERSONALIZED else ATSDK.NONPERSONALIZED
            ATSDK.setGDPRUploadDataLevel(appContext, level)
            val personalizedStatus = if (canRequestAds) {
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
    }
}
