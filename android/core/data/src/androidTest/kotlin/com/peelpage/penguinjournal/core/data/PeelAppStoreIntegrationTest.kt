package com.peelpage.penguinjournal.core.data

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.peelpage.penguinjournal.core.data.db.CommerceDatabase
import com.peelpage.penguinjournal.core.data.db.JournalDatabase
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.supabase.SupabaseRemoteClient
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class PeelAppStoreIntegrationTest {
    private lateinit var context: Context
    private lateinit var journalDb: JournalDatabase
    private lateinit var commerceDb: CommerceDatabase
    private lateinit var store: PeelAppStore

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        context.getSharedPreferences("peel.app.prefs", Context.MODE_PRIVATE).edit().clear().commit()
        journalDb = JournalDatabase.build(context, inMemory = true)
        commerceDb = CommerceDatabase.build(context, inMemory = true)
        store = PeelAppStore(
            context = context,
            journalDatabase = journalDb,
            commerceDatabase = commerceDb,
            remoteClient = SupabaseRemoteClient(null)
        )
    }

    @After
    fun tearDown() {
        journalDb.close()
        commerceDb.close()
    }

    @Test
    fun welcomeFishAndAdoptAndStandaloneMoodAndEraseIsolation() = runBlocking {
        val initState = store.state.first { it.isInitialized }
        assertEquals(50, initState.fishBalance)
        assertTrue(initState.needsOnboarding)

        store.adoptPenguin("Mochi")
        delay(120L)
        val afterAdopt = store.state.value
        assertFalse(afterAdopt.needsOnboarding)
        assertEquals("Mochi", afterAdopt.penguinDisplayName)
        assertEquals("outfit_neck_sage", afterAdopt.penguinState.outfit["neck"])
        assertTrue(afterAdopt.effectiveHunger >= 95)

        // Standalone multi-select mood check-in does NOT create blank journal entry, grants 30 + 5 energized fish
        val checkIn = store.recordQuickMoodCheckIn(
            moodIds = listOf("stk_mood_happy", "stk_mood_star"),
            activities = emptyList(),
            quickNote = "",
            pureJarDropOnly = false
        )
        delay(150L)
        assertEquals(35, checkIn.fishEarned)
        assertEquals(0, store.state.value.recordedEntries.size)
        assertEquals(2, store.state.value.standaloneJarDrops.size)
        assertEquals(85, store.state.value.fishBalance)

        // Write and finalize a real journal entry (+10 extra journal fish)
        val draft = store.createOrReuseTodayDraft()
        val res = store.finalizeAndRewardEntry(
            draft.copy(title = "Antarctic Sunset", bodyText = "Warm cocoa by the window")
        )
        delay(150L)
        assertEquals(10, res.totalFishEarned)
        assertEquals(95, store.state.value.fishBalance)
        assertEquals(1, store.state.value.recordedEntries.size)

        // Erase local journals preserves fish balance, ledger, penguin state, and owned items
        val packToBuy = store.state.value.catalogPacks.firstOrNull { it.regularPriceFish in 1..95 }
        if (packToBuy != null) {
            assertTrue(store.purchaseStickerPack(packToBuy))
        }
        val balanceBeforeErase = store.state.value.fishBalance
        val ownedItemsBefore = store.state.value.ownedItemQuantities

        store.eraseAllLocalJournals()
        delay(150L)
        val afterErase = store.state.value
        assertEquals(0, afterErase.entries.size)
        assertEquals(0, afterErase.jarRecords.size)
        assertEquals(balanceBeforeErase, afterErase.fishBalance)
        assertEquals(ownedItemsBefore, afterErase.ownedItemQuantities)
        assertNotNull(afterErase.penguinState.adoptedAt)
    }

    @Test
    fun liveSupabaseSessionRemoteConfigAndLedgerReconciliation() = runBlocking {
        context.getSharedPreferences("peel.supabase.auth", Context.MODE_PRIVATE).edit().clear().commit()
        val liveClient = SupabaseRemoteClient.fromAssets(context)
        assertTrue("Expected assets/supabase.json to be configured", liveClient.isConfigured)

        val liveJournalDb = JournalDatabase.build(context, inMemory = true)
        val liveCommerceDb = CommerceDatabase.build(context, inMemory = true)
        try {
            val liveStore = PeelAppStore(
                context = context,
                journalDatabase = liveJournalDb,
                commerceDatabase = liveCommerceDb,
                remoteClient = liveClient
            )
            liveStore.state.first { it.isInitialized }
            liveStore.refreshRemote()
            delay(200L)

            val syncedState = liveStore.state.value
            val session = liveClient.cachedSession()
            assertNotNull("Expected live anonymous Supabase session", session)
            assertEquals(session?.userId, syncedState.profile.revenuecatAppUserId)
            assertTrue(syncedState.profile.displayCode.startsWith("PG-"))
            assertTrue(syncedState.catalogPacks.size >= 6)
            assertTrue(syncedState.shopItems.isNotEmpty())
            assertTrue(syncedState.dailyQuests.any { it.id.startsWith("q_") || it.titleI18n.isNotEmpty() })

            val remoteProfileBefore = liveClient.fetchUserProfile(session!!.userId)
            assertNotNull(remoteProfileBefore)
            assertEquals(remoteProfileBefore!!.fishBalance, syncedState.fishBalance)

            liveStore.adoptPenguin("PipLive")
            val checkIn = liveStore.recordQuickMoodCheckIn(
                moodIds = listOf("stk_mood_happy"),
                activities = emptyList(),
                quickNote = "",
                pureJarDropOnly = false
            )
            assertTrue(checkIn.fishEarned > 0)
            delay(800L)
            liveStore.refreshRemote()
            delay(200L)

            val remoteProfileAfter = liveClient.fetchUserProfile(session.userId)
            assertNotNull(remoteProfileAfter)
            assertEquals(remoteProfileAfter!!.fishBalance, liveStore.state.value.fishBalance)
            assertEquals("PipLive", remoteProfileAfter.penguinStateJson?.get("name")?.toString()?.trim('"'))
        } finally {
            liveJournalDb.close()
            liveCommerceDb.close()
        }
    }
}
