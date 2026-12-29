package com.peelpage.penguinjournal.core.data.db

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.migration.Migration
import kotlinx.coroutines.flow.Flow

@Entity(tableName = "commerce_profile")
data class CommerceProfileEntity(
    @PrimaryKey val id: String = PRIMARY_ID,
    val revenuecatAppUserId: String,
    val authSub: String = "",
    val displayCode: String,
    val isProFlag: Boolean = false,
    val proSource: String = "none",
    val proExpiresAtEpochMillis: Long? = null,
    val fishBalance: Int = 0,
    val locale: String = "en",
    val welcomeGranted: Boolean = false,
    val penguinStateJSON: String = "{}"
) {
    companion object {
        const val PRIMARY_ID = "primary"
    }
}

@Entity(
    tableName = "owned_packs",
    primaryKeys = ["userId", "packID"]
)
data class OwnedPackEntity(
    val userId: String,
    val packID: String,
    val acquiredVia: String,
    val paidFish: Int,
    val acquiredAtEpochMillis: Long = System.currentTimeMillis()
)

@Entity(
    tableName = "owned_items",
    primaryKeys = ["userId", "itemID"]
)
data class OwnedItemEntity(
    val userId: String,
    val itemID: String,
    val quantity: Int,
    val updatedAtEpochMillis: Long = System.currentTimeMillis()
)

@Entity(tableName = "fish_ledger")
data class FishLedgerEntity(
    @PrimaryKey val idempotencyKey: String,
    val userId: String,
    val delta: Int,
    val balanceAfter: Int,
    val reasonType: String,
    val refID: String,
    val note: String = "",
    val createdAtEpochMillis: Long = System.currentTimeMillis(),
    val remoteSynced: Boolean = true
)

@Dao
interface CommerceDao {
    @Query("SELECT * FROM commerce_profile WHERE id = 'primary' LIMIT 1")
    fun observeProfile(): Flow<CommerceProfileEntity?>

    @Query("SELECT * FROM commerce_profile WHERE id = 'primary' LIMIT 1")
    suspend fun getProfile(): CommerceProfileEntity?

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertProfile(profile: CommerceProfileEntity)

    @Query("SELECT * FROM owned_packs ORDER BY acquiredAtEpochMillis DESC")
    fun observeOwnedPacks(): Flow<List<OwnedPackEntity>>

    @Query("SELECT * FROM owned_packs")
    suspend fun getOwnedPacksSnapshot(): List<OwnedPackEntity>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertOwnedPack(pack: OwnedPackEntity)

    @Query("SELECT * FROM owned_items")
    fun observeOwnedItems(): Flow<List<OwnedItemEntity>>

    @Query("SELECT * FROM owned_items")
    suspend fun getOwnedItemsSnapshot(): List<OwnedItemEntity>

    @Query("SELECT * FROM owned_items WHERE userId = :userId AND itemID = :itemId LIMIT 1")
    suspend fun getOwnedItem(userId: String, itemId: String): OwnedItemEntity?

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertOwnedItem(item: OwnedItemEntity)

    @Query("DELETE FROM owned_items WHERE userId = :userId AND itemID = :itemId")
    suspend fun deleteOwnedItem(userId: String, itemId: String)

    @Query("SELECT * FROM fish_ledger ORDER BY createdAtEpochMillis DESC LIMIT 200")
    fun observeLedger(): Flow<List<FishLedgerEntity>>

    @Query("SELECT * FROM fish_ledger ORDER BY createdAtEpochMillis DESC")
    suspend fun getAllLedgerSnapshot(): List<FishLedgerEntity>

    @Query("SELECT * FROM fish_ledger WHERE idempotencyKey = :key LIMIT 1")
    suspend fun getLedgerByKey(key: String): FishLedgerEntity?

    @Insert(onConflict = OnConflictStrategy.IGNORE)
    suspend fun insertLedgerIgnore(entry: FishLedgerEntity): Long

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertLedger(entry: FishLedgerEntity)

    @Query("SELECT * FROM fish_ledger WHERE remoteSynced = 0 ORDER BY createdAtEpochMillis ASC")
    suspend fun getUnsyncedLedger(): List<FishLedgerEntity>

    @Query("DELETE FROM fish_ledger WHERE idempotencyKey = :key")
    suspend fun deleteLedgerByKey(key: String)

    @Query("UPDATE fish_ledger SET userId = :newUserId WHERE userId = :oldUserId")
    suspend fun migrateLedgerUser(oldUserId: String, newUserId: String)

    @Query("DELETE FROM fish_ledger WHERE userId != :userId")
    suspend fun purgeLedgerNotMatchingUser(userId: String)

    @Query("DELETE FROM owned_packs WHERE userId != :userId")
    suspend fun purgeOwnedPacksNotMatchingUser(userId: String)

    @Query("DELETE FROM owned_items WHERE userId != :userId")
    suspend fun purgeOwnedItemsNotMatchingUser(userId: String)

    @Query("DELETE FROM commerce_profile")
    suspend fun deleteAllProfiles()

    @Query("DELETE FROM owned_packs")
    suspend fun deleteAllOwnedPacks()

    @Query("DELETE FROM owned_items")
    suspend fun deleteAllOwnedItems()

    @Query("DELETE FROM fish_ledger")
    suspend fun deleteAllLedger()
}

@Database(
    entities = [
        CommerceProfileEntity::class,
        OwnedPackEntity::class,
        OwnedItemEntity::class,
        FishLedgerEntity::class
    ],
    version = 1,
    exportSchema = true
)
abstract class CommerceDatabase : RoomDatabase() {
    abstract fun commerceDao(): CommerceDao

    companion object {
        val ALL_MIGRATIONS: List<Migration> = emptyList()

        fun build(context: Context, inMemory: Boolean = false): CommerceDatabase =
            if (inMemory) {
                Room.inMemoryDatabaseBuilder(context, CommerceDatabase::class.java)
                    .allowMainThreadQueries()
                    .build()
            } else {
                Room.databaseBuilder(context.applicationContext, CommerceDatabase::class.java, "PenguinCommerce.db")
                    .apply { ALL_MIGRATIONS.forEach { addMigrations(it) } }
                    .build()
            }
    }
}
