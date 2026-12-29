package com.peelpage.penguinjournal.core.data.supabase

import android.content.Context
import android.content.SharedPreferences
import com.google.crypto.tink.Aead
import com.google.crypto.tink.KeyTemplates
import com.google.crypto.tink.KeysetHandle
import com.google.crypto.tink.RegistryConfiguration
import com.google.crypto.tink.aead.AeadConfig
import com.google.crypto.tink.aead.PredefinedAeadParameters
import com.google.crypto.tink.integration.android.AndroidKeysetManager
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
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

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
    fun encrypt(plaintext: String, associatedData: String): String
    fun decrypt(ciphertext: String, associatedData: String): String?
}

interface TokenKeyValueStore {
    fun getString(key: String): String?
    fun putStrings(entries: Map<String, String>)
    fun removeKeys(vararg keys: String)
}

class InMemoryTokenKeyValueStore : TokenKeyValueStore {
    private val map = ConcurrentHashMap<String, String>()

    override fun getString(key: String): String? = map[key]

    override fun putStrings(entries: Map<String, String>) {
        map.putAll(entries)
    }

    override fun removeKeys(vararg keys: String) {
        for (key in keys) {
            map.remove(key)
        }
    }

    fun rawSnapshot(): Map<String, String> = HashMap(map)
}

class SharedPreferencesTokenKeyValueStore(
    private val prefs: SharedPreferences
) : TokenKeyValueStore {
    override fun getString(key: String): String? = prefs.getString(key, null)

    override fun putStrings(entries: Map<String, String>) {
        val editor = prefs.edit()
        for ((k, v) in entries) {
            editor.putString(k, v)
        }
        editor.apply()
    }

    override fun removeKeys(vararg keys: String) {
        val editor = prefs.edit()
        for (key in keys) {
            editor.remove(key)
        }
        editor.apply()
    }
}

class TinkAeadTokenCipher private constructor(
    private val aeadProvider: () -> Aead?
) : TokenCipher {
    constructor(aead: Aead) : this({ aead })

    override fun encrypt(plaintext: String, associatedData: String): String {
        val aead = aeadProvider() ?: error("Tink AEAD keyset unavailable")
        val cipherBytes = aead.encrypt(
            plaintext.toByteArray(Charsets.UTF_8),
            associatedData.toByteArray(Charsets.UTF_8)
        )
        return "$ENC_V1_PREFIX${Base64.getEncoder().encodeToString(cipherBytes)}"
    }

    override fun decrypt(ciphertext: String, associatedData: String): String? {
        if (!ciphertext.startsWith(ENC_V1_PREFIX)) return null
        val aead = aeadProvider() ?: return null
        return runCatching {
            val encoded = ciphertext.removePrefix(ENC_V1_PREFIX)
            val cipherBytes = Base64.getDecoder().decode(encoded)
            val plainBytes = aead.decrypt(
                cipherBytes,
                associatedData.toByteArray(Charsets.UTF_8)
            )
            String(plainBytes, Charsets.UTF_8)
        }.getOrNull()
    }

    companion object {
        const val ENC_V1_PREFIX = "enc:v1:"
        const val KEYSET_PREFS_NAME = "peel.supabase.auth.keyset"
        private const val KEYSET_NAME = "peel_supabase_auth_keyset"
        private const val MASTER_KEY_ALIAS = "peel_supabase_auth_master_key"
        private const val MASTER_KEY_URI = "android-keystore://$MASTER_KEY_ALIAS"

        private val tinkRegistered = AtomicBoolean(false)

        private fun ensureTinkRegistered() {
            if (tinkRegistered.get()) return
            synchronized(this) {
                if (!tinkRegistered.get()) {
                    AeadConfig.register()
                    tinkRegistered.set(true)
                }
            }
        }

        fun forJvmTesting(): TinkAeadTokenCipher {
            ensureTinkRegistered()
            val handle = KeysetHandle.generateNew(PredefinedAeadParameters.AES256_GCM)
            val aead = handle.getPrimitive(RegistryConfiguration.get(), Aead::class.java)
            return TinkAeadTokenCipher(aead)
        }

        fun forAndroid(context: Context): TinkAeadTokenCipher {
            val appCtx = context.applicationContext
            val lock = Any()
            val cachedAead = AtomicReference<Aead?>(null)
            return TinkAeadTokenCipher {
                cachedAead.get() ?: synchronized(lock) {
                    cachedAead.get() ?: createOrRecoverAndroidAead(appCtx).also { cachedAead.set(it) }
                }
            }
        }

        private fun createOrRecoverAndroidAead(appContext: Context): Aead? {
            ensureTinkRegistered()
            val firstAttempt = runCatching { buildAndroidKeysetAead(appContext) }.getOrNull()
            if (firstAttempt != null) return firstAttempt

            // Recover gracefully from Android Keystore invalidation or corrupted keyset prefs
            runCatching {
                appContext.getSharedPreferences(KEYSET_PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .clear()
                    .commit()
            }
            runCatching {
                val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                if (ks.containsAlias(MASTER_KEY_ALIAS)) {
                    ks.deleteEntry(MASTER_KEY_ALIAS)
                }
            }
            return runCatching { buildAndroidKeysetAead(appContext) }.getOrNull()
        }

        private fun buildAndroidKeysetAead(appContext: Context): Aead {
            val keysetHandle = AndroidKeysetManager.Builder()
                .withSharedPref(appContext, KEYSET_NAME, KEYSET_PREFS_NAME)
                .withKeyTemplate(KeyTemplates.get("AES256_GCM"))
                .withMasterKeyUri(MASTER_KEY_URI)
                .build()
                .keysetHandle
            return keysetHandle.getPrimitive(RegistryConfiguration.get(), Aead::class.java)
        }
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

open class EncryptedSupabaseTokenStorage(
    private val store: TokenKeyValueStore,
    private val cipher: TokenCipher
) : SupabaseTokenStorage {

    @Volatile
    private var memorySession: SupabaseAuthSession? = null

    override fun load(): SupabaseAuthSession? {
        val rawAccess = store.getString(KEY_ACCESS_TOKEN)
        val rawRefresh = store.getString(KEY_REFRESH_TOKEN)
        val rawUserId = store.getString(KEY_USER_ID)
        if (rawAccess.isNullOrBlank() || rawUserId.isNullOrBlank()) return memorySession

        val accessDecoded = decodeField(rawAccess, KEY_ACCESS_TOKEN) ?: run {
            clearTokens()
            return null
        }
        val userDecoded = decodeField(rawUserId, KEY_USER_ID) ?: run {
            clearTokens()
            return null
        }
        val refreshDecoded = if (rawRefresh.isNullOrEmpty()) {
            DecodedField(value = "", wasLegacyPlaintext = false)
        } else {
            decodeField(rawRefresh, KEY_REFRESH_TOKEN) ?: run {
                clearTokens()
                return null
            }
        }

        if (accessDecoded.value.isBlank() || userDecoded.value.isBlank()) {
            clearTokens()
            return null
        }

        val session = SupabaseAuthSession(
            accessToken = accessDecoded.value,
            refreshToken = refreshDecoded.value,
            userId = userDecoded.value
        )
        memorySession = session
        if (accessDecoded.wasLegacyPlaintext || userDecoded.wasLegacyPlaintext || refreshDecoded.wasLegacyPlaintext) {
            runCatching { save(session) }
        }
        return session
    }

    override fun save(session: SupabaseAuthSession) {
        // Keep in-memory session so temporary Keystore failures do not trigger repeated anonymous signups.
        memorySession = session
        val encrypted = runCatching {
            mapOf(
                KEY_ACCESS_TOKEN to cipher.encrypt(session.accessToken, KEY_ACCESS_TOKEN),
                KEY_REFRESH_TOKEN to cipher.encrypt(session.refreshToken, KEY_REFRESH_TOKEN),
                KEY_USER_ID to cipher.encrypt(session.userId, KEY_USER_ID)
            )
        }.getOrNull() ?: return
        store.putStrings(encrypted)
    }

    override fun lastRemoteUserId(): String =
        store.getString(KEY_LAST_REMOTE_UID).orEmpty()

    override fun saveLastRemoteUserId(userId: String) {
        store.putStrings(mapOf(KEY_LAST_REMOTE_UID to userId))
    }

    override fun clearTokens() {
        memorySession = null
        store.removeKeys(KEY_ACCESS_TOKEN, KEY_REFRESH_TOKEN, KEY_USER_ID)
    }

    private data class DecodedField(
        val value: String,
        val wasLegacyPlaintext: Boolean
    )

    private fun decodeField(raw: String, associatedData: String): DecodedField? {
        if (raw.startsWith(TinkAeadTokenCipher.ENC_V1_PREFIX)) {
            val decrypted = cipher.decrypt(raw, associatedData) ?: return null
            return DecodedField(value = decrypted, wasLegacyPlaintext = false)
        }
        return DecodedField(value = raw, wasLegacyPlaintext = true)
    }

    companion object {
        const val PREFS_NAME = "peel.supabase.auth"
        const val KEY_ACCESS_TOKEN = "access_token"
        const val KEY_REFRESH_TOKEN = "refresh_token"
        const val KEY_USER_ID = "user_id"
        const val KEY_LAST_REMOTE_UID = "last_remote_user_id"
    }
}

class PrefsSupabaseTokenStorage(
    context: Context,
    cipher: TokenCipher = TinkAeadTokenCipher.forAndroid(context)
) : EncryptedSupabaseTokenStorage(
    store = SharedPreferencesTokenKeyValueStore(
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    ),
    cipher = cipher
)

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

    fun clearSession() {
        storage.clearTokens()
        storage.saveLastRemoteUserId("")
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
