package com.peelpage.penguinjournal.core.platform.notification

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.CoroutineWorker
import androidx.work.Data
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import java.time.Duration
import java.time.LocalDateTime
import java.util.concurrent.TimeUnit
import kotlin.math.max

class PeelNotificationWorker(
    appContext: Context,
    params: WorkerParameters
) : CoroutineWorker(appContext, params) {
    override suspend fun doWork(): Result {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(applicationContext, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return Result.success()
        }
        L10n.ensureLoaded(applicationContext)
        val lang = inputData.getString("lang") ?: L10n.systemLanguage()
        val kind = inputData.getString("kind") ?: ReminderScheduler.KIND_DAILY
        val quiet = inputData.getBoolean("quiet", false)
        val penguinName = inputData.getString("penguinName") ?: "Pip"

        val title = if (kind == ReminderScheduler.KIND_ADVENTURE) {
            L10n.format("platform.notif.adventureTitle", lang, penguinName)
        } else {
            L10n.format("platform.notif.dailyTitle", lang, penguinName)
        }
        val body = if (kind == ReminderScheduler.KIND_ADVENTURE) {
            L10n.text("platform.notif.adventureBody", lang)
        } else {
            L10n.text("platform.notif.dailyBody", lang)
        }

        ReminderScheduler.ensureChannel(applicationContext)
        val contentIntent = buildContentPendingIntent(applicationContext, kind)
        val builder = NotificationCompat.Builder(applicationContext, ReminderScheduler.CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_menu_edit)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setPriority(if (quiet) NotificationCompat.PRIORITY_LOW else NotificationCompat.PRIORITY_DEFAULT)
        if (contentIntent != null) {
            builder.setContentIntent(contentIntent)
        }
        if (quiet) {
            builder.setSilent(true)
        }
        NotificationManagerCompat.from(applicationContext)
            .notify(ReminderScheduler.notificationIdForKind(kind), builder.build())
        return Result.success()
    }

    private fun buildContentPendingIntent(context: Context, kind: String): PendingIntent? {
        val deepLinkIntent = Intent(
            Intent.ACTION_VIEW,
            Uri.parse(ReminderScheduler.deepLinkUriForKind(kind))
        ).apply {
            setPackage(context.packageName)
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            )
        }
        val resolvedIntent = if (deepLinkIntent.resolveActivity(context.packageManager) != null) {
            deepLinkIntent
        } else {
            context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                )
            }
        } ?: return null

        return PendingIntent.getActivity(
            context,
            ReminderScheduler.notificationIdForKind(kind),
            resolvedIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}

object ReminderScheduler {
    const val CHANNEL_ID = "peelpage_gentle_reminders"
    const val KIND_DAILY = "daily"
    const val KIND_ADVENTURE = "adventure"
    const val DEEP_LINK_COMPOSE = "peelpage://compose"
    const val DEEP_LINK_PENGUIN = "peelpage://penguin"
    const val NOTIF_ID_DAILY = 2001
    const val NOTIF_ID_ADVENTURE = 2002

    private const val DAILY_WORK_NAME = "peel.notif.daily"
    private const val ADVENTURE_WORK_NAME = "peel.notif.adventure.return"

    fun deepLinkUriForKind(kind: String): String =
        if (kind.trim().equals(KIND_ADVENTURE, ignoreCase = true)) {
            DEEP_LINK_PENGUIN
        } else {
            DEEP_LINK_COMPOSE
        }

    fun notificationIdForKind(kind: String): Int =
        if (kind.trim().equals(KIND_ADVENTURE, ignoreCase = true)) {
            NOTIF_ID_ADVENTURE
        } else {
            NOTIF_ID_DAILY
        }

    fun computeDailyInitialDelayMinutes(
        now: LocalDateTime,
        hour: Int,
        minute: Int
    ): Long {
        val safeHour = hour.coerceIn(0, 23)
        val safeMinute = minute.coerceIn(0, 59)
        var target = now.withHour(safeHour).withMinute(safeMinute).withSecond(0).withNano(0)
        if (!target.isAfter(now)) {
            target = target.plusDays(1)
        }
        return max(1L, Duration.between(now, target).toMinutes())
    }

    fun computeAdventureDelayMillis(nowEpochMillis: Long, returnsAtMillis: Long): Long =
        max(1000L, returnsAtMillis - nowEpochMillis)

    fun hasNotificationPermission(context: Context): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            NotificationManagerCompat.from(context).areNotificationsEnabled()
        }

    fun ensureChannel(context: Context) {
        val mgr = context.getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "PeelPage Gentle Reminders",
            NotificationManager.IMPORTANCE_DEFAULT
        )
        mgr.createNotificationChannel(channel)
    }

    fun syncDailyReminder(
        context: Context,
        enabled: Boolean,
        hour: Int,
        minute: Int,
        languageCode: String,
        penguinName: String,
        quietMode: Boolean
    ) {
        val wm = WorkManager.getInstance(context.applicationContext)
        if (!enabled) {
            wm.cancelUniqueWork(DAILY_WORK_NAME)
            return
        }
        val initialDelayMin = computeDailyInitialDelayMinutes(LocalDateTime.now(), hour, minute)
        val data = Data.Builder()
            .putString("kind", KIND_DAILY)
            .putString("lang", languageCode)
            .putString("penguinName", penguinName)
            .putBoolean("quiet", quietMode)
            .build()
        val req = PeriodicWorkRequestBuilder<PeelNotificationWorker>(24, TimeUnit.HOURS)
            .setInitialDelay(initialDelayMin, TimeUnit.MINUTES)
            .setInputData(data)
            .build()
        wm.enqueueUniquePeriodicWork(DAILY_WORK_NAME, ExistingPeriodicWorkPolicy.UPDATE, req)
    }

    fun scheduleAdventureReturn(
        context: Context,
        returnsAtMillis: Long,
        languageCode: String,
        penguinName: String,
        quietMode: Boolean
    ) {
        val delayMs = computeAdventureDelayMillis(System.currentTimeMillis(), returnsAtMillis)
        val data = Data.Builder()
            .putString("kind", KIND_ADVENTURE)
            .putString("lang", languageCode)
            .putString("penguinName", penguinName)
            .putBoolean("quiet", quietMode)
            .build()
        val req = OneTimeWorkRequestBuilder<PeelNotificationWorker>()
            .setInitialDelay(delayMs, TimeUnit.MILLISECONDS)
            .setInputData(data)
            .build()
        WorkManager.getInstance(context.applicationContext)
            .enqueueUniqueWork(ADVENTURE_WORK_NAME, ExistingWorkPolicy.REPLACE, req)
    }

    fun cancelAdventureReturn(context: Context) {
        WorkManager.getInstance(context.applicationContext).cancelUniqueWork(ADVENTURE_WORK_NAME)
    }
}
