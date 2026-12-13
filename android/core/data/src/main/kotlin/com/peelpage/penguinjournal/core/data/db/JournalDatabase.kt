package com.peelpage.penguinjournal.core.data.db

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.ForeignKey
import androidx.room.Index
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.Transaction
import androidx.room.migration.Migration
import com.peelpage.penguinjournal.core.domain.canvas.CanvasDocument
import com.peelpage.penguinjournal.core.domain.catalog.WordCounter
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlin.math.abs

@Entity(tableName = "journal_folders")
data class JournalFolderEntity(
    @PrimaryKey val id: String,
    val name: String = "",
    val stickerAssetKey: String = "stk_folder_default",
    val colorToken: String = "sage",
    val sortOrder: Int = 0,
    val createdAtEpochMillis: Long = System.currentTimeMillis()
)

@Serializable
data class RichTextSpanMark(
    val start: Int,
    val end: Int,
    val bold: Boolean = false,
    val italic: Boolean = false
)

@Entity(
    tableName = "journal_entries",
    indices = [Index("entryDateKey"), Index("folderId")]
)
data class JournalEntryEntity(
    @PrimaryKey val id: String,
    val createdAtEpochMillis: Long = System.currentTimeMillis(),
    val updatedAtEpochMillis: Long = System.currentTimeMillis(),
    val entryDateKey: String = "",
    val title: String = "",
    val bodyText: String = "",
    val bodySpansJson: String = "[]",
    val plainTextPreview: String = "",
    val moodStickerId: String = "stk_mood_calm",
    val paperThemeId: String = "paper_cream_default",
    val canvasLayoutJSON: String = """{"version":1,"canvasReferenceWidth":390.0,"items":[]}""",
    val rewardClaimed: Boolean = false,
    val isDraft: Boolean = false,
    val isDeletedSoft: Boolean = false,
    val fontID: String = "rounded",
    val fontSize: Double = 16.0,
    val lineSpacing: Double = 8.0,
    val tagsJson: String = "[]",
    val activitiesJson: String = "[]",
    val folderId: String? = null
) {
    val tags: List<String>
        get() = runCatching { json.decodeFromString<List<String>>(tagsJson) }.getOrDefault(emptyList())

    val activities: List<String>
        get() = runCatching { json.decodeFromString<List<String>>(activitiesJson) }.getOrDefault(emptyList())

    val bodySpans: List<RichTextSpanMark>
        get() = runCatching { json.decodeFromString<List<RichTextSpanMark>>(bodySpansJson) }.getOrDefault(emptyList())

    fun canvasDocument(): CanvasDocument = CanvasDocument.decodeLongStrip(canvasLayoutJSON)

    fun canvasTextSummary(): String {
        val textItems = canvasDocument().items
            .filter { (it.type == "text_box" || it.type == "sticky_note") && !it.caption.isNullOrBlank() }
            .sortedWith { a, b ->
                if (abs(a.y - b.y) > 0.04) a.y.compareTo(b.y) else a.x.compareTo(b.x)
            }
        return textItems.mapNotNull { it.caption?.trim()?.takeIf { s -> s.isNotEmpty() } }.joinToString(" · ")
    }

    val displayPreviewText: String
        get() {
            val trimmed = plainTextPreview.trim().ifEmpty { bodyText.trim() }
            return if (trimmed.isNotEmpty()) trimmed.take(180) else canvasTextSummary().take(180)
        }

    fun hasContent(attachmentCount: Int = 0): Boolean =
        title.isNotBlank() ||
            bodyText.isNotBlank() ||
            plainTextPreview.isNotBlank() ||
            moodStickerId != "stk_mood_calm" ||
            activities.isNotEmpty() ||
            tags.isNotEmpty() ||
            attachmentCount > 0 ||
            canvasDocument().items.isNotEmpty() ||
            rewardClaimed

    fun isRecorded(attachmentCount: Int = 0): Boolean =
        !isDeletedSoft && !isDraft && hasContent(attachmentCount)

    fun totalWordCount(): Int =
        WordCounter.countCJKAndWords("$title\n$bodyText\n${canvasTextSummary()}")

    fun fullSearchableText(): String =
        "$title\n$bodyText\n$plainTextPreview\n${canvasTextSummary()}\n${tags.joinToString(" ")}"

    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        fun encodeStringList(items: List<String>): String = json.encodeToString(items)
        fun encodeSpans(spans: List<RichTextSpanMark>): String = json.encodeToString(spans)
    }
}

@Entity(
    tableName = "journal_attachments",
    foreignKeys = [
        ForeignKey(
            entity = JournalEntryEntity::class,
            parentColumns = ["id"],
            childColumns = ["entryId"],
            onDelete = ForeignKey.CASCADE
        )
    ],
    indices = [Index("entryId")]
)
data class JournalAttachmentEntity(
    @PrimaryKey val id: String,
    val entryId: String,
    val mediaType: String = "photo",
    val filePath: String,
    val thumbnailPath: String,
    val aspectRatio: Double = 1.0,
    val createdAtEpochMillis: Long = System.currentTimeMillis()
)

@Entity(
    tableName = "sticker_jar_records",
    indices = [Index("monthKey"), Index("entryId")]
)
data class StickerJarRecordEntity(
    @PrimaryKey val id: String,
    val monthKey: String,
    val entryId: String? = null,
    val stickerId: String,
    val normalizedX: Double = 0.5,
    val normalizedY: Double = 0.8,
    val rotationRadians: Double = 0.0,
    val createdAtEpochMillis: Long = System.currentTimeMillis()
) {
    val dayKey: String
        get() = DateKeys.day(createdAtEpochMillis)
}

@Dao
interface JournalDao {
    @Query("SELECT * FROM journal_folders ORDER BY sortOrder ASC, createdAtEpochMillis ASC")
    fun observeFolders(): Flow<List<JournalFolderEntity>>

    @Query("SELECT * FROM journal_entries ORDER BY entryDateKey DESC, createdAtEpochMillis DESC")
    fun observeAllEntries(): Flow<List<JournalEntryEntity>>

    @Query("SELECT * FROM journal_attachments ORDER BY createdAtEpochMillis ASC")
    fun observeAllAttachments(): Flow<List<JournalAttachmentEntity>>

    @Query("SELECT * FROM sticker_jar_records ORDER BY createdAtEpochMillis ASC")
    fun observeAllJarRecords(): Flow<List<StickerJarRecordEntity>>

    @Query("SELECT * FROM journal_entries WHERE id = :id LIMIT 1")
    suspend fun getEntryById(id: String): JournalEntryEntity?

    @Query("SELECT * FROM journal_entries")
    suspend fun getAllEntriesSnapshot(): List<JournalEntryEntity>

    @Query("SELECT * FROM sticker_jar_records")
    suspend fun getAllJarRecordsSnapshot(): List<StickerJarRecordEntity>

    @Query("SELECT * FROM journal_attachments WHERE entryId = :entryId ORDER BY createdAtEpochMillis ASC")
    suspend fun getAttachmentsForEntry(entryId: String): List<JournalAttachmentEntity>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertFolder(folder: JournalFolderEntity)

    @Query("UPDATE journal_entries SET folderId = NULL WHERE folderId = :folderId")
    suspend fun clearFolderReference(folderId: String)

    @Query("DELETE FROM journal_folders WHERE id = :folderId")
    suspend fun deleteFolderRow(folderId: String)

    @Transaction
    suspend fun deleteFolderNullifyingEntries(folderId: String) {
        clearFolderReference(folderId)
        deleteFolderRow(folderId)
    }

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertEntry(entry: JournalEntryEntity)

    @Query("DELETE FROM journal_entries WHERE id = :entryId")
    suspend fun hardDeleteEntry(entryId: String)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertAttachment(attachment: JournalAttachmentEntity)

    @Query("DELETE FROM journal_attachments WHERE id = :attachmentId")
    suspend fun deleteAttachment(attachmentId: String)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertJarRecord(record: StickerJarRecordEntity)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertJarRecords(records: List<StickerJarRecordEntity>)

    @Query("SELECT * FROM sticker_jar_records WHERE entryId = :entryId LIMIT 1")
    suspend fun getJarRecordForEntry(entryId: String): StickerJarRecordEntity?

    @Query("DELETE FROM sticker_jar_records WHERE id = :recordId")
    suspend fun deleteJarRecord(recordId: String)

    @Query("DELETE FROM sticker_jar_records WHERE entryId = :entryId")
    suspend fun deleteJarRecordsForEntry(entryId: String)

    @Query("SELECT * FROM journal_entries WHERE isDeletedSoft = 1 AND updatedAtEpochMillis < :cutoffMillis")
    suspend fun getExpiredSoftDeleted(cutoffMillis: Long): List<JournalEntryEntity>

    @Query("DELETE FROM sticker_jar_records")
    suspend fun deleteAllJarRecords()

    @Query("DELETE FROM journal_attachments")
    suspend fun deleteAllAttachments()

    @Query("DELETE FROM journal_entries")
    suspend fun deleteAllEntries()

    @Query("DELETE FROM journal_folders")
    suspend fun deleteAllFolders()

    @Transaction
    suspend fun eraseAllLocalJournalData() {
        deleteAllJarRecords()
        deleteAllAttachments()
        deleteAllEntries()
        deleteAllFolders()
    }
}

@Database(
    entities = [
        JournalFolderEntity::class,
        JournalEntryEntity::class,
        JournalAttachmentEntity::class,
        StickerJarRecordEntity::class
    ],
    version = 1,
    exportSchema = true
)
abstract class JournalDatabase : RoomDatabase() {
    abstract fun journalDao(): JournalDao

    companion object {
        val ALL_MIGRATIONS: List<Migration> = emptyList()

        fun build(context: Context, inMemory: Boolean = false): JournalDatabase =
            if (inMemory) {
                Room.inMemoryDatabaseBuilder(context, JournalDatabase::class.java)
                    .allowMainThreadQueries()
                    .build()
            } else {
                Room.databaseBuilder(context.applicationContext, JournalDatabase::class.java, "PenguinJournal.db")
                    .apply { ALL_MIGRATIONS.forEach { addMigrations(it) } }
                    .build()
            }
    }
}
