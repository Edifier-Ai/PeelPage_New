package com.peelpage.penguinjournal.widget

import android.content.Context
import android.content.Intent
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.action.ActionParameters
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.ActionCallback
import androidx.glance.appwidget.action.actionRunCallback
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
import com.peelpage.penguinjournal.core.data.widget.WidgetSnapshot
import com.peelpage.penguinjournal.core.data.widget.WidgetSnapshotStore
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

class PenguinStatusGlanceWidget : GlanceAppWidget() {
    override val sizeMode: SizeMode = SizeMode.Responsive(
        setOf(SMALL_WIDGET_SIZE, MEDIUM_WIDGET_SIZE)
    )

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        L10n.ensureLoaded(context)
        provideContent {
            GlanceTheme {
                PenguinStatusWidgetRoot()
            }
        }
    }

    companion object {
        private val SMALL_WIDGET_SIZE = DpSize(140.dp, 120.dp)
        private val MEDIUM_WIDGET_SIZE = DpSize(250.dp, 120.dp)
    }
}

class PetPenguinActionCallback : ActionCallback {
    override suspend fun onAction(
        context: Context,
        glanceId: GlanceId,
        parameters: ActionParameters
    ) {
        WidgetSnapshotStore.recordWidgetPet(context)
        WidgetRefreshBus.bump()
        PenguinStatusGlanceWidget().updateAll(context)
        MemoryLineGlanceWidget().updateAll(context)
    }
}

class PenguinStatusWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = PenguinStatusGlanceWidget()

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
private fun PenguinStatusWidgetRoot() {
    val context = LocalContext.current
    val size = LocalSize.current
    val refreshTick by WidgetRefreshBus.tick.collectAsState()
    val snapshot = remember(refreshTick) {
        L10n.ensureLoaded(context)
        WidgetSnapshotStore.load(context)
    }
    val todayIntent = remember(context, snapshot.wroteToday) {
        WidgetDeepLinks.viewOrComposeTodayIntent(context, snapshot.wroteToday)
    }

    Box(
        modifier = GlanceModifier
            .fillMaxSize()
            .cornerRadius(22.dp)
            .background(WidgetStationeryPalette.paper)
            .clickable(actionStartActivity(todayIntent))
            .padding(12.dp)
    ) {
        if (size.width >= 220.dp) {
            PenguinStatusMediumLayout(snapshot = snapshot, todayIntent = todayIntent)
        } else {
            PenguinStatusSmallLayout(snapshot = snapshot, todayIntent = todayIntent)
        }
    }
}

@Composable
private fun PenguinStatusMediumLayout(
    snapshot: WidgetSnapshot,
    todayIntent: Intent
) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = GlanceModifier.fillMaxSize()
    ) {
        Column(
            verticalAlignment = Alignment.CenterVertically,
            modifier = GlanceModifier.defaultWeight()
        ) {
            PenguinIdentityHeader(snapshot = snapshot, avatarSize = 44)
            Spacer(modifier = GlanceModifier.height(8.dp))
            PenguinStreakAndFishRow(snapshot = snapshot)
        }

        Spacer(modifier = GlanceModifier.width(10.dp))

        Column(
            horizontalAlignment = Alignment.End,
            verticalAlignment = Alignment.CenterVertically
        ) {
            PetPenguinPillButton(
                label = WidgetCopy.petLabel(snapshot.petCountToday, snapshot.languageCode)
            )
            Spacer(modifier = GlanceModifier.height(8.dp))
            TodayEntryPillButton(
                wroteToday = snapshot.wroteToday,
                label = if (snapshot.wroteToday) {
                    WidgetCopy.openToday(snapshot.languageCode)
                } else {
                    WidgetCopy.writeToday(snapshot.languageCode)
                },
                intent = todayIntent
            )
        }
    }
}

@Composable
private fun PenguinStatusSmallLayout(
    snapshot: WidgetSnapshot,
    todayIntent: Intent
) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
        PenguinIdentityHeader(snapshot = snapshot, avatarSize = 36)

        Spacer(modifier = GlanceModifier.defaultWeight())

        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = GlanceModifier.fillMaxWidth()
        ) {
            PetPenguinPillButton(label = snapshot.petCountToday.toString())
            Spacer(modifier = GlanceModifier.defaultWeight())
            PenguinStreakAndFishRow(snapshot = snapshot)
        }

        Spacer(modifier = GlanceModifier.height(6.dp))

        Box(
            contentAlignment = Alignment.Center,
            modifier = GlanceModifier
                .fillMaxWidth()
                .cornerRadius(10.dp)
                .background(WidgetStationeryPalette.surface)
                .clickable(actionStartActivity(todayIntent))
                .padding(horizontal = 8.dp, vertical = 6.dp)
        ) {
            Text(
                text = if (snapshot.wroteToday) {
                    WidgetCopy.journaledToday(snapshot.languageCode)
                } else {
                    WidgetCopy.writeToday(snapshot.languageCode)
                },
                maxLines = 1,
                style = TextStyle(
                    color = WidgetStationeryPalette.ink,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                    textAlign = TextAlign.Center
                )
            )
        }
    }
}

@Composable
private fun PenguinIdentityHeader(
    snapshot: WidgetSnapshot,
    avatarSize: Int
) {
    val badgeBmp = remember(snapshot.penguinMood) {
        WidgetArtworkRenderer.penguinBadge(snapshot.penguinMood, 128)
    }
    val subLine = remember(snapshot.penguinLevel, snapshot.penguinMood, snapshot.languageCode) {
        WidgetCopy.levelAndMood(snapshot.penguinLevel, snapshot.penguinMood, snapshot.languageCode)
    }

    Row(verticalAlignment = Alignment.CenterVertically) {
        Image(
            provider = ImageProvider(badgeBmp),
            contentDescription = snapshot.penguinName,
            modifier = GlanceModifier.size(avatarSize.dp)
        )
        Spacer(modifier = GlanceModifier.width(8.dp))
        Column {
            Text(
                text = snapshot.penguinName,
                maxLines = 1,
                style = TextStyle(
                    color = WidgetStationeryPalette.ink,
                    fontSize = if (avatarSize >= 44) 16.sp else 14.sp,
                    fontWeight = FontWeight.Bold
                )
            )
            Text(
                text = subLine,
                maxLines = 1,
                style = TextStyle(
                    color = WidgetStationeryPalette.inkMuted,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Normal
                )
            )
        }
    }
}

@Composable
private fun PenguinStreakAndFishRow(snapshot: WidgetSnapshot) {
    val flameBmp = remember { WidgetArtworkRenderer.miniIcon(WidgetMiniIcon.FLAME, 40) }
    val fishBmp = remember { WidgetArtworkRenderer.miniIcon(WidgetMiniIcon.FISH, 40) }

    Row(verticalAlignment = Alignment.CenterVertically) {
        Image(
            provider = ImageProvider(flameBmp),
            contentDescription = null,
            modifier = GlanceModifier.size(14.dp)
        )
        Spacer(modifier = GlanceModifier.width(3.dp))
        Text(
            text = WidgetCopy.streakShort(snapshot.streakDays, snapshot.languageCode),
            maxLines = 1,
            style = TextStyle(
                color = WidgetStationeryPalette.fishGold,
                fontSize = 12.sp,
                fontWeight = FontWeight.Bold
            )
        )
        Spacer(modifier = GlanceModifier.width(8.dp))
        Image(
            provider = ImageProvider(fishBmp),
            contentDescription = null,
            modifier = GlanceModifier.size(14.dp)
        )
        Spacer(modifier = GlanceModifier.width(3.dp))
        Text(
            text = snapshot.fishBalance.toString(),
            maxLines = 1,
            style = TextStyle(
                color = WidgetStationeryPalette.lavender,
                fontSize = 12.sp,
                fontWeight = FontWeight.Bold
            )
        )
    }
}

@Composable
private fun PetPenguinPillButton(label: String) {
    val heartBmp = remember { WidgetArtworkRenderer.miniIcon(WidgetMiniIcon.HEART, 40) }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = GlanceModifier
            .cornerRadius(999.dp)
            .background(WidgetStationeryPalette.lavenderPill)
            .clickable(actionRunCallback<PetPenguinActionCallback>())
            .padding(horizontal = 11.dp, vertical = 6.dp)
    ) {
        Image(
            provider = ImageProvider(heartBmp),
            contentDescription = null,
            modifier = GlanceModifier.size(13.dp)
        )
        Spacer(modifier = GlanceModifier.width(4.dp))
        Text(
            text = label,
            maxLines = 1,
            style = TextStyle(
                color = WidgetStationeryPalette.ink,
                fontSize = 12.sp,
                fontWeight = FontWeight.Bold
            )
        )
    }
}

@Composable
private fun TodayEntryPillButton(
    wroteToday: Boolean,
    label: String,
    intent: Intent
) {
    val iconKind = if (wroteToday) WidgetMiniIcon.CHECK else WidgetMiniIcon.PENCIL
    val iconBmp = remember(iconKind) { WidgetArtworkRenderer.miniIcon(iconKind, 40) }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = GlanceModifier
            .cornerRadius(999.dp)
            .background(WidgetStationeryPalette.surface)
            .clickable(actionStartActivity(intent))
            .padding(horizontal = 11.dp, vertical = 6.dp)
    ) {
        Image(
            provider = ImageProvider(iconBmp),
            contentDescription = null,
            modifier = GlanceModifier.size(13.dp)
        )
        Spacer(modifier = GlanceModifier.width(4.dp))
        Text(
            text = label,
            maxLines = 1,
            style = TextStyle(
                color = WidgetStationeryPalette.ink,
                fontSize = 12.sp,
                fontWeight = FontWeight.Bold
            )
        )
    }
}
