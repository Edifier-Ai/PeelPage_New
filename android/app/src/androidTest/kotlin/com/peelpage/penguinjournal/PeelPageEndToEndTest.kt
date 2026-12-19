package com.peelpage.penguinjournal

import android.content.Context
import android.net.Uri
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import androidx.test.espresso.Espresso
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class PeelPageEndToEndTest {

    @get:Rule
    val composeRule = createEmptyComposeRule()

    private lateinit var app: PeelPageApplication

    @Before
    fun resetCleanDatabaseState() = runBlocking {
        app = ApplicationProvider.getApplicationContext()
        L10n.ensureLoaded(app)
        val store = app.appStore
        store.state.first { it.isInitialized }

        app.getSharedPreferences("peel.app.prefs", Context.MODE_PRIVATE).edit().clear().commit()
        store.disablePinLock()
        store.eraseAllLocalJournals()

        val commerceDao = store.commerceDatabase.commerceDao()
        val existingProfile = commerceDao.getProfile()
        withContext(Dispatchers.IO) {
            store.commerceDatabase.clearAllTables()
        }
        if (existingProfile != null) {
            commerceDao.upsertProfile(
                existingProfile.copy(
                    fishBalance = 50,
                    locale = "zh",
                    welcomeGranted = true,
                    isProFlag = false,
                    proSource = "none",
                    proExpiresAtEpochMillis = null,
                    penguinStateJSON = "{}"
                )
            )
        }
        store.setLanguage("zh")
        store.state.first { it.needsOnboarding && it.languageCode == "zh" }
        Unit
    }

    private fun pumpClock(totalMs: Long = 500L) {
        val steps = (totalMs / 50L).toInt().coerceAtLeast(1)
        repeat(steps) {
            composeRule.mainClock.advanceTimeBy(50L)
            Thread.sleep(20L)
        }
    }

    @Test
    fun fullUserJourneyFromOnboardingToCheckInEditorTabsAndDeepLinks() {
        composeRule.mainClock.autoAdvance = false

        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            pumpClock(600L)

            // 1. 3-Step Onboarding Flow: Adopt & Name -> Welcome Gift -> Skip to Journal Home
            composeRule.onNodeWithText(L10n.text("penguin.onboarding.adoptTitle", "zh")).assertIsDisplayed()
            composeRule.onNodeWithText("糯米").performClick()
            pumpClock(250L)
            composeRule.onNodeWithText(L10n.text("penguin.onboarding.next", "zh")).performClick()
            pumpClock(400L)

            composeRule.onNodeWithText(L10n.format("penguin.onboarding.giftTitle", "zh", "糯米")).assertIsDisplayed()
            composeRule.onNodeWithText("+50").assertIsDisplayed()
            composeRule.onNodeWithText(L10n.text("penguin.onboarding.next", "zh")).performClick()
            pumpClock(400L)

            composeRule.onNodeWithText(L10n.text("penguin.onboarding.writeTitle", "zh")).assertIsDisplayed()
            composeRule.onNodeWithText(L10n.text("penguin.onboarding.skipToJournal", "zh")).performClick()
            pumpClock(700L)

            val stateAfterAdopt = app.appStore.state.value
            assertFalse(stateAfterAdopt.needsOnboarding)
            assertEquals("糯米", stateAfterAdopt.penguinDisplayName)
            assertEquals("outfit_neck_sage", stateAfterAdopt.penguinState.outfit["neck"])
            assertEquals(50, stateAfterAdopt.fishBalance)

            // 2. Center `+` Fan Menu -> Standalone Multi-Mood Quick Check-In
            composeRule.onNode(hasContentDescription(L10n.text("home.newEntry", "zh"))).performClick()
            pumpClock(450L)
            composeRule.onNodeWithText(L10n.text("dock.compose.writeJournal", "zh")).assertIsDisplayed()
            composeRule.onNodeWithText(L10n.text("dock.compose.moodCheckIn", "zh")).performClick()
            pumpClock(600L)

            composeRule.onNodeWithText(L10n.text("journal.checkin.title", "zh")).assertIsDisplayed()
            composeRule.onAllNodesWithText(L10n.text("mood.happy", "zh")).onFirst().performClick()
            pumpClock(200L)
            composeRule.onAllNodesWithText(L10n.text("mood.sleepy", "zh")).onFirst().performClick()
            pumpClock(200L)

            val multiSaveLabel = L10n.format("journal.checkin.saveCount", "zh", 2)
            composeRule.onNodeWithText(multiSaveLabel).performClick()
            pumpClock(900L)

            val stateAfterCheckIn = app.appStore.state.value
            assertEquals(2, stateAfterCheckIn.standaloneJarDrops.size)
            assertEquals(0, stateAfterCheckIn.recordedEntries.size)
            assertEquals(70, stateAfterCheckIn.fishBalance)

            // 3. Center `+` Fan Menu -> Write Journal -> Save Stamp Ceremony -> Journal Home Card
            composeRule.onNode(hasContentDescription(L10n.text("home.newEntry", "zh"))).performClick()
            pumpClock(450L)
            composeRule.onNodeWithText(L10n.text("dock.compose.writeJournal", "zh")).performClick()
            pumpClock(700L)

            val editableFields = composeRule.onAllNodes(hasSetTextAction())
            editableFields[0].performTextInput("南极极光夜")
            pumpClock(250L)
            editableFields[1].performTextInput("木屋壁炉边喝热可可")
            pumpClock(350L)
            Espresso.closeSoftKeyboard()
            Thread.sleep(350L)
            pumpClock(500L)

            composeRule.onNodeWithText(L10n.text("editor.done", "zh")).performClick()
            pumpClock(1000L)

            composeRule.onNodeWithText(L10n.text("editor.ceremony.stamped", "zh")).assertIsDisplayed()
            composeRule.onNodeWithText(L10n.text("common.done", "zh")).performClick()
            Thread.sleep(300L)
            pumpClock(800L)

            val stateAfterJournal = app.appStore.state.value
            assertEquals(1, stateAfterJournal.recordedEntries.size)
            assertTrue(stateAfterJournal.fishBalance >= 85)
            composeRule.onAllNodesWithText("南极极光夜").onFirst().performScrollTo()
            pumpClock(500L)
            composeRule.onAllNodesWithText("南极极光夜").onFirst().assertIsDisplayed()

            // 4. Four-Tab Dock Navigation: Calendar -> Penguin Cottage -> Sticker Market
            composeRule.onNode(hasContentDescription(L10n.text("tab.calendar", "zh"))).performClick()
            pumpClock(600L)
            composeRule.onNodeWithText(L10n.text("cal.lens.moods", "zh")).assertIsDisplayed()

            composeRule.onNode(hasContentDescription(L10n.text("tab.penguin", "zh"))).performClick()
            pumpClock(600L)
            composeRule.onNodeWithText(L10n.format("cottage.title", "zh", "糯米")).assertIsDisplayed()
            composeRule.onNodeWithText(L10n.text("cottage.charm.feed", "zh")).assertIsDisplayed()

            composeRule.onNode(hasContentDescription(L10n.text("tab.shelf", "zh"))).performClick()
            pumpClock(600L)
            composeRule.onNodeWithText(L10n.text("shopv2.stallTitle", "zh")).assertIsDisplayed()
            composeRule.onNodeWithText(L10n.text("shopv2.tab.gacha", "zh")).performScrollTo()
            pumpClock(300L)
            composeRule.onNodeWithText(L10n.text("shopv2.tab.gacha", "zh")).performClick()
            pumpClock(500L)

            // 5. Deep-Link Routing (`peelpage://settings`)
            scenario.onActivity { activity ->
                activity.dispatchDeepLink(Uri.parse("peelpage://settings"))
            }
            pumpClock(700L)
            composeRule.onAllNodesWithText(L10n.text("settings.title", "zh")).onFirst().assertIsDisplayed()
            composeRule.onNodeWithText(L10n.text("common.close", "zh")).performClick()
            pumpClock(500L)
            composeRule.mainClock.autoAdvance = true
        }
    }
}
