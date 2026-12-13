package com.peelpage.penguinjournal.core.data.supabase

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.SecureRandom
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class SupabaseTokenStorageTest {
    private class MapPreferences : KeyValuePreferences {
        val data = linkedMapOf<String, String>()
        override fun getString(key: String): String? = data[key]
        override fun putStrings(entries: Map<String, String>) {
            data.putAll(entries)
        }
        override fun removeKeys(keys: List<String>) {
            keys.forEach { data.remove(it) }
        }
    }

    private class JvmAesGcmTokenCipher : TokenCipher {
        private val key: SecretKey = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
        private val random = SecureRandom()

        override fun encrypt(plaintext: String): String {
            val iv = ByteArray(12).also { random.nextBytes(it) }
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, key, GCMParameterSpec(128, iv))
            val encrypted = cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8))
            val combined = iv + encrypted
            return AndroidKeyStoreTokenCipher.ENCRYPTED_PREFIX + Base64.getEncoder().encodeToString(combined)
        }

        override fun decrypt(ciphertext: String): String? = runCatching {
            if (!ciphertext.startsWith(AndroidKeyStoreTokenCipher.ENCRYPTED_PREFIX)) return@runCatching null
            val raw = Base64.getDecoder().decode(ciphertext.removePrefix(AndroidKeyStoreTokenCipher.ENCRYPTED_PREFIX))
            if (raw.size <= 12) return@runCatching null
            val iv = raw.copyOfRange(0, 12)
            val payload = raw.copyOfRange(12, raw.size)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
            String(cipher.doFinal(payload), Charsets.UTF_8)
        }.getOrNull()
    }

    @Test
    fun saveStoresAesGcmEncryptedTokensAndLoadDecryptsThem() {
        val prefs = MapPreferences()
        val storage = PrefsSupabaseTokenStorage(prefs, JvmAesGcmTokenCipher())
        val original = SupabaseAuthSession(
            accessToken = "eyJhbGciOiJIUzI1NiJ9.payload.sig",
            refreshToken = "refresh-secret-token-12345",
            userId = "user-uuid-001"
        )

        storage.save(original)

        val rawAccess = prefs.data["access_token"].orEmpty()
        val rawRefresh = prefs.data["refresh_token"].orEmpty()
        assertTrue(rawAccess.startsWith(AndroidKeyStoreTokenCipher.ENCRYPTED_PREFIX))
        assertTrue(rawRefresh.startsWith(AndroidKeyStoreTokenCipher.ENCRYPTED_PREFIX))
        assertFalse(rawAccess.contains("eyJhbGci"))
        assertFalse(rawRefresh.contains("refresh-secret"))

        val loaded = storage.load()
        assertEquals(original, loaded)
    }

    @Test
    fun loadTransparentlyMigratesLegacyPlaintextTokensToEncryptedStorage() {
        val prefs = MapPreferences()
        prefs.data["access_token"] = "legacy-plain-access-jwt"
        prefs.data["refresh_token"] = "legacy-plain-refresh-tok"
        prefs.data["user_id"] = "user-uuid-legacy"

        val storage = PrefsSupabaseTokenStorage(prefs, JvmAesGcmTokenCipher())
        val loaded = storage.load()

        assertNotNull(loaded)
        assertEquals("legacy-plain-access-jwt", loaded?.accessToken)
        assertEquals("legacy-plain-refresh-tok", loaded?.refreshToken)
        assertTrue(prefs.data["access_token"].orEmpty().startsWith(AndroidKeyStoreTokenCipher.ENCRYPTED_PREFIX))
        assertTrue(prefs.data["refresh_token"].orEmpty().startsWith(AndroidKeyStoreTokenCipher.ENCRYPTED_PREFIX))
    }

    @Test
    fun loadClearsSessionSafelyWhenCiphertextIsTampered() {
        val prefs = MapPreferences()
        val storage = PrefsSupabaseTokenStorage(prefs, JvmAesGcmTokenCipher())
        storage.save(SupabaseAuthSession("tok-a", "tok-r", "user-1"))

        prefs.data["access_token"] = AndroidKeyStoreTokenCipher.ENCRYPTED_PREFIX + "AAAA_tampered_ciphertext_BBBB"
        assertNull(storage.load())
        assertNull(prefs.data["access_token"])
        assertNull(prefs.data["refresh_token"])
        assertNull(prefs.data["user_id"])
    }
}
