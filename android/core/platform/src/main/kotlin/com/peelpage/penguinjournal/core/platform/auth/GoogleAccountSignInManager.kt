package com.peelpage.penguinjournal.core.platform.auth

import android.app.Activity
import android.content.Context
import android.util.Base64
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.NoCredentialException
import com.google.android.libraries.identity.googleid.GetGoogleIdOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.security.MessageDigest
import java.security.SecureRandom

@Serializable
data class GoogleAuthConfig(
    val webClientId: String = ""
) {
    val isValid: Boolean
        get() = webClientId.isNotBlank() &&
            !webClientId.contains("YOUR_") &&
            webClientId.endsWith(".apps.googleusercontent.com")
}

sealed interface GoogleSignInOutcome {
    data class Success(
        val subjectId: String,
        val idToken: String,
        val rawNonce: String
    ) : GoogleSignInOutcome

    data object NotConfigured : GoogleSignInOutcome
    data object Canceled : GoogleSignInOutcome
    data object NoAccounts : GoogleSignInOutcome
    data object Failed : GoogleSignInOutcome
}

class GoogleAccountSignInManager(context: Context) {
    private val appContext = context.applicationContext
    private val webClientId: String? = resolveWebClientId(appContext)

    val isConfigured: Boolean
        get() = !webClientId.isNullOrBlank()

    suspend fun signIn(activity: Activity?): GoogleSignInOutcome {
        val host = activity ?: return GoogleSignInOutcome.Failed
        val clientId = webClientId?.takeIf { it.isNotBlank() } ?: return GoogleSignInOutcome.NotConfigured

        val rawNonce = generateNonce()
        val hashedNonce = sha256Hex(rawNonce)
        val googleIdOption = GetGoogleIdOption.Builder()
            .setFilterByAuthorizedAccounts(false)
            .setServerClientId(clientId)
            .setAutoSelectEnabled(false)
            .setNonce(hashedNonce)
            .build()
        val request = GetCredentialRequest.Builder()
            .addCredentialOption(googleIdOption)
            .build()

        return try {
            val credentialManager = CredentialManager.create(host)
            val result = credentialManager.getCredential(host, request)
            val credential = result.credential
            if (credential is CustomCredential &&
                credential.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL
            ) {
                val googleCred = GoogleIdTokenCredential.createFrom(credential.data)
                val idToken = googleCred.idToken.trim()
                if (idToken.isEmpty()) return GoogleSignInOutcome.Failed
                val subject = extractJwtSubject(idToken)?.takeIf { it.isNotBlank() }
                    ?: googleCred.id.trim()
                if (subject.isEmpty()) return GoogleSignInOutcome.Failed
                GoogleSignInOutcome.Success(
                    subjectId = subject,
                    idToken = idToken,
                    rawNonce = rawNonce
                )
            } else {
                GoogleSignInOutcome.Failed
            }
        } catch (_: GetCredentialCancellationException) {
            GoogleSignInOutcome.Canceled
        } catch (_: NoCredentialException) {
            GoogleSignInOutcome.NoAccounts
        } catch (_: Throwable) {
            GoogleSignInOutcome.Failed
        }
    }

    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        fun resolveWebClientId(context: Context): String? {
            val fromAsset = runCatching {
                context.assets.open("google_auth.json").bufferedReader(Charsets.UTF_8).use {
                    json.decodeFromString<GoogleAuthConfig>(it.readText())
                }
            }.getOrNull()?.takeIf { it.isValid }?.webClientId
            if (!fromAsset.isNullOrBlank()) return fromAsset

            val resId = context.resources.getIdentifier(
                "default_web_client_id",
                "string",
                context.packageName
            )
            if (resId != 0) {
                val fromRes = runCatching { context.getString(resId).trim() }.getOrNull()
                if (!fromRes.isNullOrBlank() && fromRes.endsWith(".apps.googleusercontent.com")) {
                    return fromRes
                }
            }
            return null
        }

        internal fun extractJwtSubject(jwt: String): String? {
            val parts = jwt.split('.')
            if (parts.size != 3) return null
            return runCatching {
                val decoded = String(
                    Base64.decode(parts[1], Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING),
                    Charsets.UTF_8
                )
                json.parseToJsonElement(decoded).jsonObject["sub"]?.jsonPrimitive?.content?.trim()
            }.getOrNull()
        }

        private fun generateNonce(): String {
            val bytes = ByteArray(24)
            SecureRandom().nextBytes(bytes)
            return bytes.joinToString("") { "%02x".format(it) }
        }

        private fun sha256Hex(raw: String): String {
            val digest = MessageDigest.getInstance("SHA-256").digest(raw.toByteArray(Charsets.UTF_8))
            return digest.joinToString("") { "%02x".format(it) }
        }
    }
}
