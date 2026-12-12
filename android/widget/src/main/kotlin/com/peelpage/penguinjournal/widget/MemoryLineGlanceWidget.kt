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
import androidx.glance.text.TextStyle
import com.peelpage.penguinjournal.core.data.widget.WidgetSnapshot
import com.peelpage.penguinjournal.core.data.widget.WidgetSnapshotStore
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

class MemoryLineGlanceWidget : GlanceAppWidget() {
    override val sizeMode: SizeMode = SizeMode.Exact

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        L10n.ensureLoaded(context)
        provideContent {
            GlanceTheme {
                MemoryLineWidgetRoot()
            }
        }
    }
}

class MemoryLineWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = MemoryLineGlanceWidget()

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
private fun MemoryLineWidgetRoot() {
    val context = LocalContext.current
    val refreshTick by WidgetRefreshBus.tick.collectAsState()
    val snapshot = remember(refreshTick) {
        L10n.ensureLoaded(context)
        WidgetSnapshotStore.load(context)
    }
    val targetIntent = remember(context, snapshot.wroteToday) {
        WidgetDeepLinks.memoryIntent(context, snapshot.wroteToday)
    }

    Box(
        modifier = GlanceModifier
            .fillMaxSize()
            .cornerRadius(22.dp)
            .background(WidgetStationeryPalette.paper)
            .clickable(actionStartActivity(targetIntent))
            .padding(12.dp)
    ) {
        MemoryLineWidgetBody(snapshot = snapshot)
    }
}

@Composable
private fun MemoryLineWidgetBody(snapshot: WidgetSnapshot) {
    val lineText = remember(snapshot) { WidgetCopy.resolvedMemoryLine(snapshot) }

    Column(modifier = GlanceModifier.fillMaxSize()) {
        MemoryLineHeaderRow(
            penguinName = snapshot.penguinName,
            penguinMood = snapshot.penguinMood
        )
        Spacer(modifier = GlanceModifier.height(8.dp))
        Text(
            text = lineText,
            maxLines = 4,
            style = TextStyle(
                color = WidgetStationeryPalette.ink,
                fontSize = 14.sp,
                fontWeight = FontWeight.Normal
            )
        )
    }
}

@Composable
private fun MemoryLineHeaderRow(
    penguinName: String,
    penguinMood: String
) {
    val badgeBmp = remember(penguinMood) { WidgetArtworkRenderer.penguinBadge(penguinMood, 88) }
    val quoteBmp = remember { WidgetArtworkRenderer.miniIcon(WidgetMiniIcon.QUOTE, 40) }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = GlanceModifier.fillMaxWidth()
    ) {
        Image(
            provider = ImageProvider(badgeBmp),
            contentDescription = penguinName,
            modifier = GlanceModifier.size(22.dp)
        )
        Spacer(modifier = GlanceModifier.width(6.dp))
        Text(
            text = penguinName,
            maxLines = 1,
            style = TextStyle(
                color = WidgetStationeryPalette.inkMuted,
                fontSize = 12.sp,
                fontWeight = FontWeight.Bold
            )
        )
        Spacer(modifier = GlanceModifier.defaultWeight())
        Image(
            provider = ImageProvider(quoteBmp),
            contentDescription = null,
            modifier = GlanceModifier.size(14.dp)
        )
    }
}
