package com.peelpage.penguinjournal.core.data.backup

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import com.peelpage.penguinjournal.core.data.db.JournalDao
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.data.db.StickerJarRecordEntity
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

@Serializable
data class EncryptedJournalVaultPayload(
    val exportedAtEpochMillis: Long,
    val entries: List<VaultEntryDto>,
    val jarRecords: List<VaultJarDto>
)

@Serializable
data class VaultEntryDto(
    val id: String,
    val createdAtEpochMillis: Long,
    val updatedAtEpochMillis: Long,
    val entryDateKey: String,
    val title: String,
    val bodyText: String,
    val bodySpansJson: String,
    val plainTextPreview: String,
    val moodStickerId: String,
    val paperThemeId: String,
    val canvasLayoutJSON: String,
    val rewardClaimed: Boolean,
    val isDraft: Boolean,
    val fontID: String,
    val fontSize: Double,
    val lineSpacing: Double,
    val tagsJson: String,
    val activitiesJson: String,
    val folderId: String?
)

@Serializable
data class VaultJarDto(
    val id: String,
    val monthKey: String,
    val entryId: String?,
    val stickerId: String,
    val normalizedX: Double,
    val normalizedY: Double,
    val rotationRadians: Double,
    val createdAtEpochMillis: Long
)

interface VaultCipher {
    fun encrypt(plainBytes: ByteArray): ByteArray
    fun decrypt(combined: ByteArray): ByteArray
}

class AesGcmVaultCipher(
    private val secretKeyProvider: () -> SecretKey
) : VaultCipher {
    constructor(secretKey: SecretKey) : this({ secretKey })

    override fun encrypt(plainBytes: ByteArray): ByteArray {
        val key = secretKeyProvider()
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key)
        cipher.updateAAD(VAULT_AAD_V1)
        val iv = cipher.iv
        val encrypted = cipher.doFinal(plainBytes)

        val combined = ByteArray(1 + 1 + iv.size + encrypted.size)
        combined[0] = FORMAT_V1_MARKER
        combined[1] = iv.size.toByte()
        System.arraycopy(iv, 0, combined, 2, iv.size)
        System.arraycopy(encrypted, 0, combined, 2 + iv.size, encrypted.size)
        return combined
    }

    override fun decrypt(combined: ByteArray): ByteArray {
        require(combined.size >= MIN_COMBINED_BYTES) { "Encrypted vault payload too short" }
        val key = secretKeyProvider()
        if (combined[0] == FORMAT_V1_MARKER) {
            val ivLen = combined[1].toInt() and 0xFF
            require(ivLen in 12..16 && 2 + ivLen < combined.size) { "Invalid GCM IV length" }
            val iv = combined.copyOfRange(2, 2 + ivLen)
            val cipherBytes = combined.copyOfRange(2 + ivLen, combined.size)
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(GCM_TAG_BITS, iv))
            cipher.updateAAD(VAULT_AAD_V1)
            return cipher.doFinal(cipherBytes)
        }

        // Legacy format fallback (no version marker or AAD) so existing backups stay restorable.
        val ivLen = combined[0].toInt() and 0xFF
        require(ivLen in 12..16 && 1 + ivLen < combined.size) { "Invalid GCM IV length" }
        val iv = combined.copyOfRange(1, 1 + ivLen)
        val cipherBytes = combined.copyOfRange(1 + ivLen, combined.size)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(GCM_TAG_BITS, iv))
        return cipher.doFinal(cipherBytes)
    }

    companion object {
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val GCM_TAG_BITS = 128
        private const val MIN_COMBINED_BYTES = 16
        private const val FORMAT_V1_MARKER: Byte = 0x56 // 'V'
        private val VAULT_AAD_V1 = "peelpage.vault.v1".toByteArray(Charsets.UTF_8)
        private const val ANDROID_KEYSTORE_ALIAS = "peelpage_vault_aes_key"

        fun forAndroidKeyStore(): AesGcmVaultCipher = AesGcmVaultCipher {
            getOrCreateAndroidSecretKey()
        }

        fun forJvmTesting(): AesGcmVaultCipher {
            val keyGen = KeyGenerator.getInstance("AES").apply { init(256) }
            return AesGcmVaultCipher(keyGen.generateKey())
        }

        private fun getOrCreateAndroidSecretKey(): SecretKey {
            val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            (ks.getKey(ANDROID_KEYSTORE_ALIAS, null) as? SecretKey)?.let { return it }

            val keyGen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            keyGen.init(
                KeyGenParameterSpec.Builder(
                    ANDROID_KEYSTORE_ALIAS,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
                )
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build()
            )
            return keyGen.generateKey()
        }
    }
}

class PrivateCloudBackupManager(
    vaultDir: File,
    private val vaultCipher: VaultCipher
) {
    constructor(context: Context) : this(
        vaultDir = File(context.filesDir, "private_cloud_vault"),
        vaultCipher = AesGcmVaultCipher.forAndroidKeyStore()
    )

    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    val vaultFile: File = File(vaultDir.apply { mkdirs() }, "journal_appdata.enc")

    suspend fun syncToPrivateVault(dao: JournalDao): Boolean = runCatching {
        val entries = dao.getAllEntriesSnapshot().filter { !it.isDeletedSoft }.map { e ->
            VaultEntryDto(
                id = e.id,
                createdAtEpochMillis = e.createdAtEpochMillis,
                updatedAtEpochMillis = e.updatedAtEpochMillis,
                entryDateKey = e.entryDateKey,
                title = e.title,
                bodyText = e.bodyText,
                bodySpansJson = e.bodySpansJson,
                plainTextPreview = e.plainTextPreview,
                moodStickerId = e.moodStickerId,
                paperThemeId = e.paperThemeId,
                canvasLayoutJSON = e.canvasLayoutJSON,
                rewardClaimed = e.rewardClaimed,
                isDraft = e.isDraft,
                fontID = e.fontID,
                fontSize = e.fontSize,
                lineSpacing = e.lineSpacing,
                tagsJson = e.tagsJson,
                activitiesJson = e.activitiesJson,
                folderId = e.folderId
            )
        }
        val jars = dao.getAllJarRecordsSnapshot().map { j ->
            VaultJarDto(
                id = j.id,
                monthKey = j.monthKey,
                entryId = j.entryId,
                stickerId = j.stickerId,
                normalizedX = j.normalizedX,
                normalizedY = j.normalizedY,
                rotationRadians = j.rotationRadians,
                createdAtEpochMillis = j.createdAtEpochMillis
            )
        }
        val plainBytes = json.encodeToString(
            EncryptedJournalVaultPayload(System.currentTimeMillis(), entries, jars)
        ).toByteArray(Charsets.UTF_8)

        val combined = vaultCipher.encrypt(plainBytes)
        vaultFile.parentFile?.mkdirs()
        val tmpFile = File(vaultFile.parentFile, "${vaultFile.name}.tmp")
        tmpFile.outputStream().use { out ->
            out.write(combined)
            out.fd.sync()
        }
        if (!tmpFile.renameTo(vaultFile)) {
            vaultFile.writeBytes(combined)
            tmpFile.delete()
        }
        true
    }.getOrDefault(false)

    suspend fun restoreFromPrivateVaultIfPresent(dao: JournalDao): Boolean = runCatching {
        if (!vaultFile.isFile) return@runCatching true
        if (vaultFile.length() > MAX_VAULT_FILE_BYTES) return@runCatching false
        val combined = vaultFile.readBytes()
        val plain = vaultCipher.decrypt(combined).toString(Charsets.UTF_8)
        val payload = json.decodeFromString<EncryptedJournalVaultPayload>(plain)

        for (e in payload.entries) {
            val existing = dao.getEntryById(e.id)
            if (existing == null || e.updatedAtEpochMillis > existing.updatedAtEpochMillis) {
                dao.upsertEntry(
                    JournalEntryEntity(
                        id = e.id,
                        createdAtEpochMillis = e.createdAtEpochMillis,
                        updatedAtEpochMillis = e.updatedAtEpochMillis,
                        entryDateKey = e.entryDateKey,
                        title = e.title,
                        bodyText = e.bodyText,
                        bodySpansJson = e.bodySpansJson,
                        plainTextPreview = e.plainTextPreview,
                        moodStickerId = e.moodStickerId,
                        paperThemeId = e.paperThemeId,
                        canvasLayoutJSON = e.canvasLayoutJSON,
                        rewardClaimed = e.rewardClaimed,
                        isDraft = e.isDraft,
                        isDeletedSoft = false,
                        fontID = e.fontID,
                        fontSize = e.fontSize,
                        lineSpacing = e.lineSpacing,
                        tagsJson = e.tagsJson,
                        activitiesJson = e.activitiesJson,
                        folderId = e.folderId
                    )
                )
            }
        }
        val jarEntities = payload.jarRecords.map { j ->
            StickerJarRecordEntity(
                id = j.id,
                monthKey = j.monthKey,
                entryId = j.entryId,
                stickerId = j.stickerId,
                normalizedX = j.normalizedX,
                normalizedY = j.normalizedY,
                rotationRadians = j.rotationRadians,
                createdAtEpochMillis = j.createdAtEpochMillis
            )
        }
        if (jarEntities.isNotEmpty()) {
            dao.upsertJarRecords(jarEntities)
        }
        true
    }.getOrDefault(false)

    companion object {
        private const val MAX_VAULT_FILE_BYTES = 32L * 1024L * 1024L
    }
}
