package com.peelpage.penguinjournal.widget

import android.content.Context
import android.content.Intent
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.appwidget.updateAll
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextAlign
import androidx.glance.text.TextStyle
import com.peelpage.penguinjournal.core.data.widget.WidgetDayMood
import com.peelpage.penguinjournal.core.data.widget.WidgetSnapshot
import com.peelpage.penguinjournal.core.data.widget.WidgetSnapshotStore
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

class WeekMoodGlanceWidget : GlanceAppWidget() {
    override val sizeMode: SizeMode = SizeMode.Exact

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        L10n.ensureLoaded(context)
        provideContent {
            GlanceTheme {
                WeekMoodWidgetRoot()
            }
        }
    }
}

class WeekMoodWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = WeekMoodGlanceWidget()

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == WidgetSnapshotStore.ACTION_WIDGET_REFRESH) {
            val pendingResult = goAsync()
            CoroutineScope(Dispatchers.IO).launch {
                WidgetRefreshBus.bump()
                runCatching { glanceAppWidget.updateAll(context) }
                pendingResult.finish()
            }
        }
    }
}

@Composable
private fun WeekMoodWidgetRoot() {
    val context = LocalContext.current
    val refreshTick by WidgetRefreshBus.tick.collectAsState()
    val snapshot = remember(refreshTick) {
        L10n.ensureLoaded(context)
        WidgetSnapshotStore.load(context)
    }
    val calendarIntent = remember(context) { WidgetDeepLinks.calendarIntent(context) }

    Box(
        modifier = GlanceModifier
            .fillMaxSize()
            .cornerRadius(22.dp)
            .background(WidgetStationeryPalette.paper)
            .clickable(actionStartActivity(calendarIntent))
            .padding(12.dp)
    ) {
        WeekMoodWidgetBody(snapshot = snapshot)
    }
}

@Composable
private fun WeekMoodWidgetBody(snapshot: WidgetSnapshot) {
    val days = remember(snapshot) { WidgetCopy.resolvedWeekMoods(snapshot) }

    Column(
        verticalAlignment = Alignment.CenterVertically,
        modifier = GlanceModifier.fillMaxSize()
    ) {
        WeekMoodHeaderBar(
            title = WidgetCopy.thisWeek(snapshot.languageCode),
            streakText = WidgetCopy.streakBadge(snapshot.streakDays, snapshot.languageCode)
        )

        Spacer(modifier = GlanceModifier.height(10.dp))

        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = GlanceModifier.fillMaxWidth()
        ) {
            days.forEach { day ->
                WeekMoodDayCell(
                    day = day,
                    modifier = GlanceModifier.defaultWeight()
                )
            }
        }
    }
}

@Composable
private fun WeekMoodHeaderBar(
    title: String,
    streakText: String
) {
    val flameBmp = remember { WidgetArtworkRenderer.miniIcon(WidgetMiniIcon.FLAME, 40) }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = GlanceModifier.fillMaxWidth()
    ) {
        Text(
            text = title,
            maxLines = 1,
            style = TextStyle(
                color = WidgetStationeryPalette.ink,
                fontSize = 15.sp,
                fontWeight = FontWeight.Bold
            )
        )
        Spacer(modifier = GlanceModifier.defaultWeight())
        Image(
            provider = ImageProvider(flameBmp),
            contentDescription = null,
            modifier = GlanceModifier.size(14.dp)
        )
        Spacer(modifier = GlanceModifier.width(3.dp))
        Text(
            text = streakText,
            maxLines = 1,
            style = TextStyle(
                color = WidgetStationeryPalette.fishGold,
                fontSize = 12.sp,
                fontWeight = FontWeight.Bold
            )
        )
    }
}

@Composable
private fun WeekMoodDayCell(
    day: WidgetDayMood,
    modifier: GlanceModifier = GlanceModifier
) {
    val stampBmp = remember(day.moodEmoji, day.hasEntry) {
        WidgetArtworkRenderer.moodStamp(day.moodEmoji, day.hasEntry, 96)
    }

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = modifier
    ) {
        Image(
            provider = ImageProvider(stampBmp),
            contentDescription = day.moodEmoji,
            modifier = GlanceModifier.size(34.dp)
        )
        Spacer(modifier = GlanceModifier.height(4.dp))
        Text(
            text = day.weekdayLabel,
            maxLines = 1,
            style = TextStyle(
                color = WidgetStationeryPalette.inkMuted,
                fontSize = 11.sp,
                fontWeight = FontWeight.Medium,
                textAlign = TextAlign.Center
            )
        )
    }
}
