package com.peelpage.penguinjournal.core.data.supabase

import android.content.Context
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
import java.util.Base64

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

class PrefsSupabaseTokenStorage(context: Context) : SupabaseTokenStorage {
    private val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    override fun load(): SupabaseAuthSession? {
        val access = prefs.getString(KEY_ACCESS_TOKEN, null).orEmpty()
        val refresh = prefs.getString(KEY_REFRESH_TOKEN, null).orEmpty()
        val uid = prefs.getString(KEY_USER_ID, null).orEmpty()
        if (access.isBlank() || uid.isBlank()) return null
        return SupabaseAuthSession(
            accessToken = access,
            refreshToken = refresh,
            userId = uid
        )
    }

    override fun save(session: SupabaseAuthSession) {
        prefs.edit()
            .putString(KEY_ACCESS_TOKEN, session.accessToken)
            .putString(KEY_REFRESH_TOKEN, session.refreshToken)
            .putString(KEY_USER_ID, session.userId)
            .apply()
    }

    override fun lastRemoteUserId(): String =
        prefs.getString(KEY_LAST_REMOTE_UID, null).orEmpty()

    override fun saveLastRemoteUserId(userId: String) {
        prefs.edit().putString(KEY_LAST_REMOTE_UID, userId).apply()
    }

    override fun clearTokens() {
        prefs.edit()
            .remove(KEY_ACCESS_TOKEN)
            .remove(KEY_REFRESH_TOKEN)
            .remove(KEY_USER_ID)
            .apply()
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
