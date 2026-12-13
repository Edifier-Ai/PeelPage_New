package com.peelpage.penguinjournal.core.data.supabase

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.ktor.client.HttpClient
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.contentType
import io.ktor.http.isSuccess
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import java.security.KeyStore
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

data class SupabaseAuthSession(
    val accessToken: String,
    val refreshToken: String,
    val userId: String
)

interface SupabaseTokenStorage {
    fun load(): SupabaseAuthSession?
    fun save(session: SupabaseAuthSession)
    fun lastRemoteUserId(): String
    fun saveLastRemoteUserId(userId: String)
    fun clearTokens()
}

interface TokenCipher {
    fun encrypt(plaintext: String): String
    fun decrypt(ciphertext: String): String?
}

class AndroidKeyStoreTokenCipher(
    private val keyAlias: String = DEFAULT_KEY_ALIAS
) : TokenCipher {
    override fun encrypt(plaintext: String): String {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateSecretKey())
        val iv = cipher.iv
        val encrypted = cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8))
        val combined = ByteArray(iv.size + encrypted.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(encrypted, 0, combined, iv.size, encrypted.size)
        return ENCRYPTED_PREFIX + Base64.getEncoder().encodeToString(combined)
    }

    override fun decrypt(ciphertext: String): String? = runCatching {
        if (!ciphertext.startsWith(ENCRYPTED_PREFIX)) return@runCatching null
        val raw = Base64.getDecoder().decode(ciphertext.removePrefix(ENCRYPTED_PREFIX))
        if (raw.size <= GCM_IV_LENGTH_BYTES) return@runCatching null
        val iv = raw.copyOfRange(0, GCM_IV_LENGTH_BYTES)
        val payload = raw.copyOfRange(GCM_IV_LENGTH_BYTES, raw.size)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, getOrCreateSecretKey(), GCMParameterSpec(GCM_TAG_LENGTH_BITS, iv))
        String(cipher.doFinal(payload), Charsets.UTF_8)
    }.getOrNull()

    private fun getOrCreateSecretKey(): SecretKey {
        val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        (ks.getKey(keyAlias, null) as? SecretKey)?.let { return it }

        val keyGen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        keyGen.init(
            KeyGenParameterSpec.Builder(
                keyAlias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(AES_KEY_SIZE_BITS)
                .build()
        )
        return keyGen.generateKey()
    }

    companion object {
        const val ENCRYPTED_PREFIX = "enc:v1:"
        private const val DEFAULT_KEY_ALIAS = "peelpage_supabase_token_aes_key"
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val GCM_IV_LENGTH_BYTES = 12
        private const val GCM_TAG_LENGTH_BITS = 128
        private const val AES_KEY_SIZE_BITS = 256
    }
}

class InMemorySupabaseTokenStorage : SupabaseTokenStorage {
    private var current: SupabaseAuthSession? = null
    private var lastUser: String = ""

    override fun load(): SupabaseAuthSession? = current

    override fun save(session: SupabaseAuthSession) {
        current = session
        if (session.userId.isNotBlank()) {
            lastUser = session.userId
        }
    }

    override fun lastRemoteUserId(): String = lastUser

    override fun saveLastRemoteUserId(userId: String) {
        lastUser = userId
    }

    override fun clearTokens() {
        current = null
    }
}

interface KeyValuePreferences {
    fun getString(key: String): String?
    fun putStrings(entries: Map<String, String>)
    fun removeKeys(keys: List<String>)
}

private class AndroidKeyValuePreferences(context: Context, prefsName: String) : KeyValuePreferences {
    private val prefs = context.applicationContext.getSharedPreferences(prefsName, Context.MODE_PRIVATE)

    override fun getString(key: String): String? = prefs.getString(key, null)

    override fun putStrings(entries: Map<String, String>) {
        val editor = prefs.edit()
        for ((key, value) in entries) {
            editor.putString(key, value)
        }
        editor.apply()
    }

    override fun removeKeys(keys: List<String>) {
        val editor = prefs.edit()
        for (key in keys) {
            editor.remove(key)
        }
        editor.apply()
    }
}

class PrefsSupabaseTokenStorage internal constructor(
    private val kv: KeyValuePreferences,
    private val cipher: TokenCipher
) : SupabaseTokenStorage {
    constructor(
        context: Context,
        cipher: TokenCipher = AndroidKeyStoreTokenCipher()
    ) : this(AndroidKeyValuePreferences(context, PREFS_NAME), cipher)

    override fun load(): SupabaseAuthSession? {
        val storedAccess = kv.getString(KEY_ACCESS_TOKEN).orEmpty()
        val storedRefresh = kv.getString(KEY_REFRESH_TOKEN).orEmpty()
        val uid = kv.getString(KEY_USER_ID).orEmpty()
        if (storedAccess.isBlank() || uid.isBlank()) return null

        var needsReencrypt = false
        val access = decodeToken(storedAccess) { needsReencrypt = true } ?: run {
            clearTokens()
            return null
        }
        val refresh = if (storedRefresh.isBlank()) {
            ""
        } else {
            decodeToken(storedRefresh) { needsReencrypt = true } ?: run {
                clearTokens()
                return null
            }
        }
        if (access.isBlank()) return null

        val session = SupabaseAuthSession(
            accessToken = access,
            refreshToken = refresh,
            userId = uid
        )
        if (needsReencrypt) {
            save(session)
        }
        return session
    }

    override fun save(session: SupabaseAuthSession) {
        val encryptedAccess = cipher.encrypt(session.accessToken)
        val encryptedRefresh = if (session.refreshToken.isBlank()) {
            ""
        } else {
            cipher.encrypt(session.refreshToken)
        }
        kv.putStrings(
            mapOf(
                KEY_ACCESS_TOKEN to encryptedAccess,
                KEY_REFRESH_TOKEN to encryptedRefresh,
                KEY_USER_ID to session.userId
            )
        )
    }

    override fun lastRemoteUserId(): String =
        kv.getString(KEY_LAST_REMOTE_UID).orEmpty()

    override fun saveLastRemoteUserId(userId: String) {
        kv.putStrings(mapOf(KEY_LAST_REMOTE_UID to userId))
    }

    override fun clearTokens() {
        kv.removeKeys(listOf(KEY_ACCESS_TOKEN, KEY_REFRESH_TOKEN, KEY_USER_ID))
    }

    private fun decodeToken(stored: String, onLegacyPlaintext: () -> Unit): String? {
        if (stored.startsWith(AndroidKeyStoreTokenCipher.ENCRYPTED_PREFIX)) {
            return cipher.decrypt(stored)
        }
        // Seamless one-time migration for pre-v2.2.1 plaintext tokens.
        onLegacyPlaintext()
        return stored
    }

    companion object {
        private const val PREFS_NAME = "peel.supabase.auth"
        private const val KEY_ACCESS_TOKEN = "access_token"
        private const val KEY_REFRESH_TOKEN = "refresh_token"
        private const val KEY_USER_ID = "user_id"
        private const val KEY_LAST_REMOTE_UID = "last_remote_user_id"
    }
}

@Serializable
private data class SupabaseAuthUserDto(
    val id: String
)

@Serializable
private data class SupabaseAuthResponseDto(
    @SerialName("access_token") val accessToken: String,
    @SerialName("refresh_token") val refreshToken: String? = null,
    val user: SupabaseAuthUserDto
)

class SupabaseSessionStore(
    private val config: SupabaseEndpointConfig,
    private val http: HttpClient,
    private val storage: SupabaseTokenStorage,
    private val json: Json
) {
    private val mutex = Mutex()

    fun cachedSession(): SupabaseAuthSession? = storage.load()

    fun lastRemoteUserId(): String = storage.lastRemoteUserId()

    fun recordRemoteUserId(userId: String) {
        storage.saveLastRemoteUserId(userId)
    }

    suspend fun ensureSession(forceRefresh: Boolean, hasLinkedIdentity: Boolean): SupabaseAuthSession? =
        mutex.withLock {
            val existing = storage.load()
            if (existing != null) {
                if (!forceRefresh && !isTokenExpiringSoon(existing.accessToken, System.currentTimeMillis())) {
                    return@withLock existing
                }
                if (existing.refreshToken.isNotBlank()) {
                    val refreshOutcome = requestRefreshToken(existing.refreshToken)
                    if (refreshOutcome.session != null) {
                        storage.save(refreshOutcome.session)
                        return@withLock refreshOutcome.session
                    }
                    if (!refreshOutcome.authRejected || hasLinkedIdentity) {
                        if (refreshOutcome.authRejected) {
                            storage.clearTokens()
                        }
                        return@withLock null
                    }
                    storage.clearTokens()
                } else if (hasLinkedIdentity) {
                    storage.clearTokens()
                    return@withLock null
                } else {
                    storage.clearTokens()
                }
            }
            val created = requestAnonymousSignUp() ?: return@withLock null
            storage.save(created)
            created
        }

    suspend fun signInWithIdToken(
        provider: String,
        idToken: String,
        nonce: String?
    ): SupabaseAuthSession? = mutex.withLock {
        if (provider.isBlank() || idToken.isBlank()) return@withLock null
        val payload = buildJsonObject {
            put("provider", provider)
            put("id_token", idToken)
            if (!nonce.isNullOrBlank()) {
                put("nonce", nonce)
            }
        }.toString()
        val session = postAuthEndpoint("/auth/v1/token?grant_type=id_token", payload) ?: return@withLock null
        storage.save(session)
        session
    }

    private data class RefreshAttempt(
        val session: SupabaseAuthSession?,
        val authRejected: Boolean
    )

    private suspend fun requestRefreshToken(refreshToken: String): RefreshAttempt {
        val body = buildJsonObject {
            put("refresh_token", refreshToken)
        }.toString()
        return runCatching {
            val root = config.url.trimEnd('/')
            val res = http.post("$root/auth/v1/token?grant_type=refresh_token") {
                header("apikey", config.anonKey)
                header("Authorization", "Bearer ${config.anonKey}")
                contentType(ContentType.Application.Json)
                setBody(body)
            }
            if (res.status.isSuccess()) {
                val dto = json.decodeFromString<SupabaseAuthResponseDto>(res.bodyAsText())
                RefreshAttempt(
                    session = SupabaseAuthSession(
                        accessToken = dto.accessToken,
                        refreshToken = dto.refreshToken.orEmpty(),
                        userId = dto.user.id.lowercase()
                    ),
                    authRejected = false
                )
            } else {
                val code = res.status.value
                RefreshAttempt(
                    session = null,
                    authRejected = code == 400 || code == 401 || code == 403
                )
            }
        }.getOrElse {
            RefreshAttempt(session = null, authRejected = false)
        }
    }

    private suspend fun requestAnonymousSignUp(): SupabaseAuthSession? =
        postAuthEndpoint("/auth/v1/signup", "{}")

    private suspend fun postAuthEndpoint(path: String, payloadJson: String): SupabaseAuthSession? =
        runCatching {
            val root = config.url.trimEnd('/')
            val res = http.post("$root$path") {
                header("apikey", config.anonKey)
                header("Authorization", "Bearer ${config.anonKey}")
                contentType(ContentType.Application.Json)
                setBody(payloadJson)
            }
            if (!res.status.isSuccess()) return@runCatching null
            val dto = json.decodeFromString<SupabaseAuthResponseDto>(res.bodyAsText())
            SupabaseAuthSession(
                accessToken = dto.accessToken,
                refreshToken = dto.refreshToken.orEmpty(),
                userId = dto.user.id.lowercase()
            )
        }.getOrNull()

    companion object {
        fun isTokenExpiringSoon(jwt: String, nowEpochMillis: Long): Boolean {
            val expSeconds = extractExpirationEpochSeconds(jwt) ?: return false
            return expSeconds * 1000L <= nowEpochMillis + 60_000L
        }

        fun extractExpirationEpochSeconds(jwt: String): Long? {
            val parts = jwt.split('.')
            if (parts.size < 2) return null
            return runCatching {
                val payloadBytes = Base64.getUrlDecoder().decode(parts[1])
                val obj = Json.parseToJsonElement(String(payloadBytes, Charsets.UTF_8))
                val exp = (obj as? JsonObject)?.get("exp")?.jsonPrimitive?.doubleOrNull ?: return@runCatching null
                exp.toLong()
            }.getOrNull()
        }
    }
}
