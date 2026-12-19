package com.peelpage.penguinjournal.core.data.backup

import com.peelpage.penguinjournal.core.data.db.JournalAttachmentEntity
import com.peelpage.penguinjournal.core.data.db.JournalDao
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.data.db.JournalFolderEntity
import com.peelpage.penguinjournal.core.data.db.StickerJarRecordEntity
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.io.File
import java.nio.file.Files

class PrivateCloudBackupManagerTest {
    private lateinit var tempDir: File

    @Before
    fun setUp() {
        tempDir = Files.createTempDirectory("peelpage_vault_test").toFile()
    }

    @After
    fun tearDown() {
        tempDir.deleteRecursively()
    }

    private class FakeJournalDao : JournalDao {
        val folders = LinkedHashMap<String, JournalFolderEntity>()
        val entries = LinkedHashMap<String, JournalEntryEntity>()
        val attachments = LinkedHashMap<String, JournalAttachmentEntity>()
        val jars = LinkedHashMap<String, StickerJarRecordEntity>()

        override fun observeFolders(): Flow<List<JournalFolderEntity>> = MutableStateFlow(folders.values.toList())
        override fun observeAllEntries(): Flow<List<JournalEntryEntity>> = MutableStateFlow(entries.values.toList())
        override fun observeAllAttachments(): Flow<List<JournalAttachmentEntity>> =
            MutableStateFlow(attachments.values.toList())

        override fun observeAllJarRecords(): Flow<List<StickerJarRecordEntity>> = MutableStateFlow(jars.values.toList())
        override suspend fun getEntryById(id: String): JournalEntryEntity? = entries[id]
        override suspend fun getAllEntriesSnapshot(): List<JournalEntryEntity> = entries.values.toList()
        override suspend fun getAllJarRecordsSnapshot(): List<StickerJarRecordEntity> = jars.values.toList()
        override suspend fun getAttachmentsForEntry(entryId: String): List<JournalAttachmentEntity> =
            attachments.values.filter { it.entryId == entryId }

        override suspend fun upsertFolder(folder: JournalFolderEntity) {
            folders[folder.id] = folder
        }

        override suspend fun clearFolderReference(folderId: String) {
            for ((k, v) in entries.toMap()) {
                if (v.folderId == folderId) entries[k] = v.copy(folderId = null)
            }
        }

        override suspend fun deleteFolderRow(folderId: String) {
            folders.remove(folderId)
        }

        override suspend fun upsertEntry(entry: JournalEntryEntity) {
            entries[entry.id] = entry
        }

        override suspend fun hardDeleteEntry(entryId: String) {
            entries.remove(entryId)
        }

        override suspend fun upsertAttachment(attachment: JournalAttachmentEntity) {
            attachments[attachment.id] = attachment
        }

        override suspend fun deleteAttachment(attachmentId: String) {
            attachments.remove(attachmentId)
        }

        override suspend fun upsertJarRecord(record: StickerJarRecordEntity) {
            jars[record.id] = record
        }

        override suspend fun upsertJarRecords(records: List<StickerJarRecordEntity>) {
            for (record in records) {
                jars[record.id] = record
            }
        }

        override suspend fun getJarRecordForEntry(entryId: String): StickerJarRecordEntity? =
            jars.values.firstOrNull { it.entryId == entryId }

        override suspend fun deleteJarRecord(recordId: String) {
            jars.remove(recordId)
        }

        override suspend fun deleteJarRecordsForEntry(entryId: String) {
            jars.entries.removeIf { it.value.entryId == entryId }
        }

        override suspend fun getExpiredSoftDeleted(cutoffMillis: Long): List<JournalEntryEntity> =
            entries.values.filter { it.isDeletedSoft && it.updatedAtEpochMillis < cutoffMillis }

        override suspend fun deleteAllJarRecords() {
            jars.clear()
        }

        override suspend fun deleteAllAttachments() {
            attachments.clear()
        }

        override suspend fun deleteAllEntries() {
            entries.clear()
        }

        override suspend fun deleteAllFolders() {
            folders.clear()
        }
    }

    @Test
    fun syncAndRestoreRoundTripEncryptsOnDiskAndExcludesSoftDeletedEntries() = runTest {
        val cipher = AesGcmVaultCipher.forJvmTesting()
        val manager = PrivateCloudBackupManager(tempDir, cipher)

        val sourceDao = FakeJournalDao()
        val active1 = JournalEntryEntity(
            id = "entry_1",
            createdAtEpochMillis = 1_700_000_000_000L,
            updatedAtEpochMillis = 1_700_000_100_000L,
            entryDateKey = "2026-12-10",
            title = "Secret Winter Diary",
            bodyText = "Confidential midnight reflection",
            plainTextPreview = "Confidential midnight reflection",
            moodStickerId = "stk_mood_cozy",
            paperThemeId = "paper_oat_ruled",
            rewardClaimed = true,
            tagsJson = """["winter","cozy"]""",
            activitiesJson = """["coffee"]""",
            folderId = "folder_main"
        )
        val active2 = JournalEntryEntity(
            id = "entry_2",
            createdAtEpochMillis = 1_700_000_200_000L,
            updatedAtEpochMillis = 1_700_000_300_000L,
            entryDateKey = "2026-12-11",
            title = "Morning Walk",
            bodyText = "Snowy pine trees"
        )
        val softDeleted = JournalEntryEntity(
            id = "entry_deleted",
            createdAtEpochMillis = 1_700_000_050_000L,
            updatedAtEpochMillis = 1_700_000_060_000L,
            entryDateKey = "2026-12-09",
            title = "Trash Entry",
            bodyText = "Should never be backed up",
            isDeletedSoft = true
        )
        val jar1 = StickerJarRecordEntity(
            id = "jar_1",
            monthKey = "2026-12",
            entryId = "entry_1",
            stickerId = "stk_mood_cozy",
            normalizedX = 0.35,
            normalizedY = 0.72,
            rotationRadians = 0.25,
            createdAtEpochMillis = 1_700_000_100_000L
        )
        sourceDao.upsertEntry(active1)
        sourceDao.upsertEntry(active2)
        sourceDao.upsertEntry(softDeleted)
        sourceDao.upsertJarRecord(jar1)

        assertTrue(manager.syncToPrivateVault(sourceDao))
        assertTrue(manager.vaultFile.isFile)

        // Vault file on disk must be encrypted (no plaintext titles, body, or JSON keys)
        val rawDiskText = manager.vaultFile.readBytes().toString(Charsets.UTF_8)
        assertFalse(rawDiskText.contains("Secret Winter Diary"))
        assertFalse(rawDiskText.contains("Confidential midnight reflection"))
        assertFalse(rawDiskText.contains("exportedAtEpochMillis"))

        val targetDao = FakeJournalDao()
        assertTrue(manager.restoreFromPrivateVaultIfPresent(targetDao))
        assertEquals(2, targetDao.entries.size)
        assertEquals(active1, targetDao.getEntryById("entry_1"))
        assertEquals(active2, targetDao.getEntryById("entry_2"))
        assertNull(targetDao.getEntryById("entry_deleted"))
        assertEquals(1, targetDao.jars.size)
        assertEquals(jar1, targetDao.jars["jar_1"])
    }

    @Test
    fun restoreResolvesConflictsByKeepingNewerUpdatedTimestamp() = runTest {
        val cipher = AesGcmVaultCipher.forJvmTesting()
        val manager = PrivateCloudBackupManager(tempDir, cipher)

        val sourceDao = FakeJournalDao()
        sourceDao.upsertEntry(
            JournalEntryEntity(
                id = "e_vault_newer",
                updatedAtEpochMillis = 2_000L,
                entryDateKey = "2026-12-10",
                title = "Newer From Vault"
            )
        )
        sourceDao.upsertEntry(
            JournalEntryEntity(
                id = "e_local_newer",
                updatedAtEpochMillis = 1_000L,
                entryDateKey = "2026-12-10",
                title = "Stale From Vault"
            )
        )
        assertTrue(manager.syncToPrivateVault(sourceDao))

        val targetDao = FakeJournalDao()
        targetDao.upsertEntry(
            JournalEntryEntity(
                id = "e_vault_newer",
                updatedAtEpochMillis = 1_500L,
                entryDateKey = "2026-12-10",
                title = "Older Local Copy"
            )
        )
        targetDao.upsertEntry(
            JournalEntryEntity(
                id = "e_local_newer",
                updatedAtEpochMillis = 3_000L,
                entryDateKey = "2026-12-10",
                title = "Newer Local Copy"
            )
        )

        assertTrue(manager.restoreFromPrivateVaultIfPresent(targetDao))
        assertEquals("Newer From Vault", targetDao.getEntryById("e_vault_newer")?.title)
        assertEquals(2_000L, targetDao.getEntryById("e_vault_newer")?.updatedAtEpochMillis)
        assertEquals("Newer Local Copy", targetDao.getEntryById("e_local_newer")?.title)
        assertEquals(3_000L, targetDao.getEntryById("e_local_newer")?.updatedAtEpochMillis)
    }

    @Test
    fun tamperedOrTruncatedVaultFailsClosedWithoutCorruptingLocalState() = runTest {
        val cipher = AesGcmVaultCipher.forJvmTesting()
        val manager = PrivateCloudBackupManager(tempDir, cipher)

        val sourceDao = FakeJournalDao()
        sourceDao.upsertEntry(
            JournalEntryEntity(
                id = "e_vault",
                updatedAtEpochMillis = 5_000L,
                entryDateKey = "2026-12-12",
                title = "Vault Entry"
            )
        )
        assertTrue(manager.syncToPrivateVault(sourceDao))

        val existingLocal = JournalEntryEntity(
            id = "e_local_keep",
            updatedAtEpochMillis = 4_000L,
            entryDateKey = "2026-12-12",
            title = "Preserved Local Entry"
        )
        val targetDao = FakeJournalDao()
        targetDao.upsertEntry(existingLocal)

        // Bit-flip last ciphertext byte (GCM tag verification must fail)
        val bytes = manager.vaultFile.readBytes()
        bytes[bytes.lastIndex] = (bytes[bytes.lastIndex].toInt() xor 0x5A).toByte()
        manager.vaultFile.writeBytes(bytes)

        assertFalse(manager.restoreFromPrivateVaultIfPresent(targetDao))
        assertEquals(1, targetDao.entries.size)
        assertEquals(existingLocal, targetDao.getEntryById("e_local_keep"))

        // Truncated payload also returns false cleanly
        manager.vaultFile.writeBytes(byteArrayOf(12, 1, 2, 3))
        assertFalse(manager.restoreFromPrivateVaultIfPresent(targetDao))
        assertEquals(existingLocal, targetDao.getEntryById("e_local_keep"))
    }

    @Test
    fun restoreWhenVaultAbsentReturnsTrueWithoutSideEffects() = runTest {
        val manager = PrivateCloudBackupManager(tempDir, AesGcmVaultCipher.forJvmTesting())
        val dao = FakeJournalDao()
        assertFalse(manager.vaultFile.exists())
        assertTrue(manager.restoreFromPrivateVaultIfPresent(dao))
        assertTrue(dao.entries.isEmpty())
    }
}
