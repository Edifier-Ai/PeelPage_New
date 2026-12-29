package com.peelpage.penguinjournal.core.platform.notification

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDateTime

class ReminderSchedulerTest {
    @Test
    fun deepLinkUriAndNotificationIdResolveDailyAdventureAndFallbacks() {
        assertEquals("peelpage://compose", ReminderScheduler.deepLinkUriForKind("daily"))
        assertEquals("peelpage://compose", ReminderScheduler.deepLinkUriForKind("DAILY"))
        assertEquals("peelpage://compose", ReminderScheduler.deepLinkUriForKind(""))
        assertEquals("peelpage://compose", ReminderScheduler.deepLinkUriForKind("unknown_kind"))

        assertEquals("peelpage://penguin", ReminderScheduler.deepLinkUriForKind("adventure"))
        assertEquals("peelpage://penguin", ReminderScheduler.deepLinkUriForKind("ADVENTURE"))
        assertEquals("peelpage://penguin", ReminderScheduler.deepLinkUriForKind("  Adventure \n"))

        assertEquals(ReminderScheduler.NOTIF_ID_DAILY, ReminderScheduler.notificationIdForKind("daily"))
        assertEquals(ReminderScheduler.NOTIF_ID_DAILY, ReminderScheduler.notificationIdForKind("other"))
        assertEquals(ReminderScheduler.NOTIF_ID_ADVENTURE, ReminderScheduler.notificationIdForKind("adventure"))
        assertEquals(ReminderScheduler.NOTIF_ID_ADVENTURE, ReminderScheduler.notificationIdForKind("  ADVENTURE "))
    }

    @Test
    fun computeDailyInitialDelayMinutesHandlesFutureBoundaryRolloverAndClamping() {
        // Same-day future: 08:00 -> 21:30 = 13h 30m = 810 min
        val morning = LocalDateTime.of(2026, 12, 12, 8, 0, 0)
        assertEquals(810L, ReminderScheduler.computeDailyInitialDelayMinutes(morning, 21, 30))

        // Less than 1 minute in the future clamps to minimum 1 minute
        val almostTarget = LocalDateTime.of(2026, 12, 12, 21, 29, 40)
        assertEquals(1L, ReminderScheduler.computeDailyInitialDelayMinutes(almostTarget, 21, 30))

        // Exact boundary rolls over to next day (24h = 1440 min)
        val exactBoundary = LocalDateTime.of(2026, 12, 12, 21, 30, 0)
        assertEquals(1440L, ReminderScheduler.computeDailyInitialDelayMinutes(exactBoundary, 21, 30))

        // Past time rolls over to next day: 22:15 -> next day 21:30 = 23h 15m = 1395 min
        val evening = LocalDateTime.of(2026, 12, 12, 22, 15, 0)
        assertEquals(1395L, ReminderScheduler.computeDailyInitialDelayMinutes(evening, 21, 30))

        // Invalid hour/minute inputs are clamped to [0..23] and [0..59]
        val noon = LocalDateTime.of(2026, 12, 12, 12, 0, 0)
        // (-5, -10) -> 00:00 next day = 12h = 720 min
        assertEquals(720L, ReminderScheduler.computeDailyInitialDelayMinutes(noon, -5, -10))
        // (29, 99) -> 23:59 same day = 11h 59m = 719 min
        assertEquals(719L, ReminderScheduler.computeDailyInitialDelayMinutes(noon, 29, 99))
    }

    @Test
    fun computeAdventureDelayMillisHandlesFutureNearFutureAndElapsedTimestamps() {
        val now = 1_700_000_000_000L
        assertEquals(60_000L, ReminderScheduler.computeAdventureDelayMillis(now, now + 60_000L))
        assertEquals(1_000L, ReminderScheduler.computeAdventureDelayMillis(now, now + 250L))
        assertEquals(1_000L, ReminderScheduler.computeAdventureDelayMillis(now, now))
        assertEquals(1_000L, ReminderScheduler.computeAdventureDelayMillis(now, now - 30_000L))
    }

    @Test
    fun proExpiryReminderResolvesPaywallDeepLinkAndLeadDelayBounds() {
        assertEquals("peelpage://paywall", ReminderScheduler.deepLinkUriForKind(ReminderScheduler.KIND_PRO_EXPIRY_3D))
        assertEquals("peelpage://paywall", ReminderScheduler.deepLinkUriForKind(ReminderScheduler.KIND_PRO_EXPIRY_1D))
        assertEquals(
            ReminderScheduler.NOTIF_ID_PRO_EXPIRY,
            ReminderScheduler.notificationIdForKind(ReminderScheduler.KIND_PRO_EXPIRY_3D)
        )

        val now = 1_700_000_000_000L
        val dayMs = 86_400_000L
        assertEquals(
            2L * dayMs,
            ReminderScheduler.computeProExpiryReminderDelayMillis(now, now + 5L * dayMs, leadDays = 3)
        )
        assertEquals(
            null,
            ReminderScheduler.computeProExpiryReminderDelayMillis(now, now + 2L * dayMs, leadDays = 3)
        )
        assertEquals(
            null,
            ReminderScheduler.computeProExpiryReminderDelayMillis(now, now - dayMs, leadDays = 1)
        )
    }
}
