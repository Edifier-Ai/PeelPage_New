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

class PrivateCloudBackupManager(private val context: Context) {
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    private val vaultFile = File(File(context.filesDir, "private_cloud_vault").apply { mkdirs() }, "journal_appdata.enc")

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

        val key = getOrCreateSecretKey()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key)
        val iv = cipher.iv
        val encrypted = cipher.doFinal(plainBytes)

        val combined = ByteArray(1 + iv.size + encrypted.size)
        combined[0] = iv.size.toByte()
        System.arraycopy(iv, 0, combined, 1, iv.size)
        System.arraycopy(encrypted, 0, combined, 1 + iv.size, encrypted.size)
        vaultFile.writeBytes(combined)
        true
    }.getOrDefault(false)

    suspend fun restoreFromPrivateVaultIfPresent(dao: JournalDao): Boolean = runCatching {
        if (!vaultFile.isFile) return@runCatching true
        val combined = vaultFile.readBytes()
        if (combined.size < 16) return@runCatching false
        val ivLen = combined[0].toInt() and 0xFF
        val iv = combined.copyOfRange(1, 1 + ivLen)
        val cipherBytes = combined.copyOfRange(1 + ivLen, combined.size)

        val key = getOrCreateSecretKey()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
        val plain = cipher.doFinal(cipherBytes).toString(Charsets.UTF_8)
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

    private fun getOrCreateSecretKey(): SecretKey {
        val alias = "peelpage_vault_aes_key"
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(alias, null) as? SecretKey)?.let { return it }

        val keyGen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        keyGen.init(
            KeyGenParameterSpec.Builder(
                alias,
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
