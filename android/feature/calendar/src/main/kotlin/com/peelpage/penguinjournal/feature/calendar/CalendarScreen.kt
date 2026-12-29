package com.peelpage.penguinjournal.feature.calendar

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.peelpage.penguinjournal.core.data.db.JournalAttachmentEntity
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.data.db.StickerJarRecordEntity
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.FishChip
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentBar
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentBarStyle
import com.peelpage.penguinjournal.core.designsystem.component.WashiSegmentItem
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.flight.FlightAnchorID
import com.peelpage.penguinjournal.core.designsystem.flight.LocalFlightController
import com.peelpage.penguinjournal.core.designsystem.flight.flightAnchor
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.theme.LocalQuietMode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.catalog.MoodCatalog
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.YearMonth
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin

private enum class CalendarLens {
    MOODS,
    STICKERS,
    PHOTOS
}

private data class MiniPileSlot(
    val offsetXDp: Float,
    val offsetYDp: Float,
    val tiltDeg: Float,
    val sizeDp: Float
)

private val deskJarPileSlots = listOf(
    MiniPileSlot(-19f, 24f, -14f, 32f),
    MiniPileSlot(18f, 25f, 13f, 32f),
    MiniPileSlot(0f, 22f, -4f, 33f),
    MiniPileSlot(-21f, 1f, -18f, 30f),
    MiniPileSlot(19f, 3f, 16f, 30f),
    MiniPileSlot(-1f, -1f, 7f, 31f),
    MiniPileSlot(-12f, -20f, -11f, 28f),
    MiniPileSlot(13f, -18f, 12f, 28f)
)

@Composable
fun CalendarScreen(
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val quietMode = LocalQuietMode.current
    val reduceMotion = remember(context) { PeelMotion.isSystemReduceMotionEnabled(context) }
    val lang = appState.languageCode
    remember(context) {
        L10n.ensureLoaded(context)
        true
    }

    var displayedMonth by remember { mutableStateOf(YearMonth.now()) }
    var selectedLens by remember { mutableStateOf(CalendarLens.MOODS) }
    var selectedDayKey by remember { mutableStateOf<String?>(null) }
    var bouncingDayKey by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()

    val todayKey = DateKeys.day(System.currentTimeMillis())
    val currentMonthKey = CalendarDateFormatters.formatMonthKey(displayedMonth)

    LaunchedEffect(appState.isLocked) {
        if (appState.isLocked) {
            selectedDayKey = null
        }
    }

    LaunchedEffect(bouncingDayKey) {
        val activeKey = bouncingDayKey ?: return@LaunchedEffect
        delay(160L)
        if (bouncingDayKey == activeKey) {
            bouncingDayKey = null
        }
    }

    val recordedEntries = appState.recordedEntries
    val standaloneDrops = appState.standaloneJarDrops

    val entriesByDay = remember(recordedEntries, currentMonthKey) {
        recordedEntries
            .filter { it.entryDateKey.startsWith(currentMonthKey) }
            .groupBy { it.entryDateKey }
            .mapValues { (_, list) -> list.sortedByDescending { it.createdAtEpochMillis } }
    }
    val dropsByDay = remember(standaloneDrops, currentMonthKey) {
        standaloneDrops
            .filter { it.monthKey == currentMonthKey || it.dayKey.startsWith(currentMonthKey) }
            .groupBy { it.dayKey }
            .mapValues { (_, list) -> list.sortedByDescending { it.createdAtEpochMillis } }
    }

    val monthEntries = remember(recordedEntries, currentMonthKey) {
        recordedEntries.filter { it.entryDateKey.startsWith(currentMonthKey) }
    }
    val monthStandaloneDrops = remember(standaloneDrops, currentMonthKey) {
        standaloneDrops.filter { it.monthKey == currentMonthKey }
    }

    val lensItems = remember(lang) {
        listOf(
            WashiSegmentItem(CalendarLens.MOODS, L10n.text("cal.lens.moods", lang), WashiTapeStyle.LAVENDER),
            WashiSegmentItem(CalendarLens.STICKERS, L10n.text("cal.sticker", lang), WashiTapeStyle.BUTTER),
            WashiSegmentItem(CalendarLens.PHOTOS, L10n.text("cal.photo", lang), WashiTapeStyle.SAGE_GRID)
        )
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .background(colors.paperCream)
    ) {
        val viewportHeight = maxHeight
        val isTablet = maxWidth >= 600.dp

        PaperGrainOverlay(opacity = 0.055f, modifier = Modifier.matchParentSize())

        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .heightIn(min = viewportHeight)
        ) {
            Column(
                verticalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .statusBarsPadding()
                    .padding(top = if (isTablet) 24.dp else 6.dp)
            ) {
                CalendarMonthHeader(
                    monthTitle = CalendarDateFormatters.formatMonthYearTitle(displayedMonth, lang),
                    fishBalance = appState.fishBalance,
                    prevLabel = L10n.text("cal.prevMonth", lang),
                    nextLabel = L10n.text("cal.nextMonth", lang),
                    onPrev = { displayedMonth = displayedMonth.minusMonths(1) },
                    onNext = { displayedMonth = displayedMonth.plusMonths(1) },
                    onOpenLedger = callbacks.onOpenLedger,
                    modifier = Modifier.padding(horizontal = 12.dp)
                )

                WashiSegmentBar(
                    selection = selectedLens,
                    items = lensItems,
                    onSelect = { selectedLens = it },
                    style = WashiSegmentBarStyle.WASHI_TAPE,
                    modifier = Modifier.padding(horizontal = 16.dp)
                )

                CalendarWeekdayHeader(
                    language = lang,
                    modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 2.dp)
                )

                CalendarPlannerGrid(
                    displayedMonth = displayedMonth,
                    todayKey = todayKey,
                    language = lang,
                    lens = selectedLens,
                    entriesByDay = entriesByDay,
                    dropsByDay = dropsByDay,
                    attachmentsByEntry = appState.attachmentsByEntry,
                    bouncingDayKey = bouncingDayKey,
                    onTapDay = { tappedKey ->
                        PeelHaptics.selection(context)
                        if (!reduceMotion && !quietMode) {
                            bouncingDayKey = tappedKey
                        }
                        selectedDayKey = tappedKey
                    },
                    modifier = Modifier.padding(horizontal = 16.dp)
                )
            }

            Spacer(modifier = Modifier.weight(1f).heightIn(min = 6.dp))

            WoodenDeskShowcase(
                displayedMonth = displayedMonth,
                currentMonthKey = currentMonthKey,
                todayKey = todayKey,
                language = lang,
                monthEntries = monthEntries,
                monthStandaloneDrops = monthStandaloneDrops,
                onWriteToday = {
                    PeelHaptics.soft(context)
                    callbacks.onOpenTodayCompose(null, null)
                },
                onOpenMoodJar = {
                    PeelHaptics.soft(context, 0.7f)
                    SoundPlayer.play(EditorSFX.STICKER_DROP)
                    callbacks.onOpenMoodJar(currentMonthKey)
                },
                onOpenReport = {
                    PeelHaptics.soft(context, 0.7f)
                    callbacks.onOpenReport()
                }
            )
        }
    }

    val activeSheetDay = selectedDayKey
    if (activeSheetDay != null) {
        DayEntriesSheet(
            dayKey = activeSheetDay,
            todayKey = todayKey,
            language = lang,
            dayEntries = recordedEntries
                .filter { it.entryDateKey == activeSheetDay }
                .sortedByDescending { it.createdAtEpochMillis },
            dayDrops = standaloneDrops
                .filter { it.dayKey == activeSheetDay }
                .sortedByDescending { it.createdAtEpochMillis },
            onDismiss = { selectedDayKey = null },
            onOpenEntry = { entryId ->
                selectedDayKey = null
                callbacks.onOpenEditor(entryId, null, null)
            },
            onCreateBackfillEntry = { dateKey ->
                scope.launch {
                    val created = appStore.createEntryOnDate(dateKey)
                    selectedDayKey = null
                    callbacks.onOpenEditor(created.id, null, null)
                }
            }
        )
    }
}

@Composable
private fun CalendarMonthHeader(
    monthTitle: String,
    fishBalance: Int,
    prevLabel: String,
    nextLabel: String,
    onPrev: () -> Unit,
    onNext: () -> Unit,
    onOpenLedger: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = modifier.fillMaxWidth()
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            modifier = Modifier.weight(1f)
        ) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(44.dp)
                    .clip(CircleShape)
                    .clickable {
                        PeelHaptics.selection(context)
                        onPrev()
                    }
                    .semantics {
                        role = Role.Button
                        contentDescription = prevLabel
                    }
            ) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                    contentDescription = null,
                    tint = colors.inkSecondary,
                    modifier = Modifier.size(22.dp)
                )
            }

            Text(
                text = monthTitle,
                style = PeelTypography.displayTitle,
                color = colors.ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false)
            )

            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(44.dp)
                    .clip(CircleShape)
                    .clickable {
                        PeelHaptics.selection(context)
                        onNext()
                    }
                    .semantics {
                        role = Role.Button
                        contentDescription = nextLabel
                    }
            ) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                    contentDescription = null,
                    tint = colors.inkSecondary,
                    modifier = Modifier.size(22.dp)
                )
            }
        }

        FishChip(amount = fishBalance, onClick = onOpenLedger)
    }
}

@Composable
private fun CalendarWeekdayHeader(
    language: String,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val symbols = remember(language) { CalendarDateFormatters.orderedWeekdaySymbols(language) }

    Row(modifier = modifier.fillMaxWidth()) {
        for (symbol in symbols) {
            Text(
                text = symbol,
                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                color = colors.inkSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier.weight(1f)
            )
        }
    }
}

@Composable
private fun CalendarPlannerGrid(
    displayedMonth: YearMonth,
    todayKey: String,
    language: String,
    lens: CalendarLens,
    entriesByDay: Map<String, List<JournalEntryEntity>>,
    dropsByDay: Map<String, List<StickerJarRecordEntity>>,
    attachmentsByEntry: Map<String, List<JournalAttachmentEntity>>,
    bouncingDayKey: String?,
    onTapDay: (String) -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val slots = remember(displayedMonth, todayKey, language) {
        CalendarDateFormatters.buildDaySlots(displayedMonth, todayKey, language)
    }
    val rowCount = max(1, slots.size / 7)
    val rowHeight = if (rowCount >= 6) 52.dp else 58.dp
    val stickerSide = if (rowCount >= 6) 31.dp else 34.dp

    Box(modifier = modifier.fillMaxWidth()) {
        DottedPlannerGridCanvas(
            rows = rowCount,
            columns = 7,
            lineColor = colors.stitchLine.copy(alpha = 0.65f),
            modifier = Modifier.matchParentSize()
        )

        Column(modifier = Modifier.fillMaxWidth()) {
            for (rowIdx in 0 until rowCount) {
                Row(modifier = Modifier.fillMaxWidth()) {
                    for (colIdx in 0 until 7) {
                        val slot = slots[rowIdx * 7 + colIdx]
                        CalendarDayCell(
                            slot = slot,
                            rowHeight = rowHeight,
                            stickerSide = stickerSide,
                            lens = lens,
                            dayEntries = entriesByDay[slot.dateKey].orEmpty(),
                            dayDrops = dropsByDay[slot.dateKey].orEmpty(),
                            attachmentsByEntry = attachmentsByEntry,
                            isBouncing = bouncingDayKey == slot.dateKey,
                            onTapDay = onTapDay,
                            modifier = Modifier.weight(1f)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun DottedPlannerGridCanvas(
    rows: Int,
    columns: Int,
    lineColor: Color,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier) {
        if (rows <= 0 || columns <= 0) return@Canvas
        val colW = size.width / columns.toFloat()
        val rowH = size.height / rows.toFloat()
        val strokeWidth = 0.9.dp.toPx()
        val dashEffect = PathEffect.dashPathEffect(floatArrayOf(2.dp.toPx(), 3.dp.toPx()), 0f)

        for (r in 0..rows) {
            val y = r * rowH
            drawLine(
                color = lineColor,
                start = Offset(0f, y),
                end = Offset(size.width, y),
                strokeWidth = strokeWidth,
                cap = StrokeCap.Round,
                pathEffect = dashEffect
            )
        }
        for (c in 0..columns) {
            val x = c * colW
            drawLine(
                color = lineColor,
                start = Offset(x, 0f),
                end = Offset(x, size.height),
                strokeWidth = strokeWidth,
                cap = StrokeCap.Round,
                pathEffect = dashEffect
            )
        }
    }
}

@Composable
private fun CalendarDayCell(
    slot: CalendarDaySlot,
    rowHeight: Dp,
    stickerSide: Dp,
    lens: CalendarLens,
    dayEntries: List<JournalEntryEntity>,
    dayDrops: List<StickerJarRecordEntity>,
    attachmentsByEntry: Map<String, List<JournalAttachmentEntity>>,
    isBouncing: Boolean,
    onTapDay: (String) -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val quietMode = LocalQuietMode.current

    if (!slot.isCurrentMonth) {
        val adjColor = if (colors.isDark) {
            colors.inkSecondary.copy(alpha = 0.45f)
        } else {
            colors.inkTertiary.copy(alpha = 0.55f)
        }
        Box(
            contentAlignment = Alignment.TopEnd,
            modifier = modifier
                .height(rowHeight)
                .padding(top = 4.dp, end = 5.dp)
        ) {
            Text(
                text = slot.dayNumber.toString(),
                style = PeelTypography.body(sizeSp = 11f).copy(fontFeatureSettings = "tnum"),
                color = adjColor
            )
        }
        return
    }

    val hasEntry = dayEntries.isNotEmpty() || dayDrops.isNotEmpty()
    val tilt = CalendarDateFormatters.deterministicTilt(slot.dayNumber)
    val bounceScale by animateFloatAsState(
        targetValue = if (isBouncing) 1.16f else 1f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.BOUNCY, quietMode = quietMode),
        label = "calDayBounce"
    )
    val dayNumberColor = resolveDayNumberColor(slot, hasEntry, colors.isDark, colors.ink, colors.inkSecondary)

    Box(
        modifier = modifier
            .height(rowHeight)
            .clipToBounds()
            .clickable { onTapDay(slot.dateKey) }
            .semantics {
                role = Role.Button
                contentDescription = slot.dateKey
            }
    ) {
        Box(
            contentAlignment = Alignment.BottomCenter,
            modifier = Modifier
                .fillMaxSize()
                .padding(bottom = 2.dp)
                .offset(x = 2.dp)
        ) {
            CalendarCellLensContent(
                lens = lens,
                dayEntries = dayEntries,
                dayDrops = dayDrops,
                attachmentsByEntry = attachmentsByEntry,
                tilt = tilt,
                stickerSide = stickerSide,
                bounceScale = bounceScale
            )

            if (slot.isToday) {
                HandDrawnCoralCircleView(
                    circleSize = stickerSide + 5.dp,
                    strokeColor = colors.coral.copy(alpha = 0.92f)
                )
            }
        }

        Text(
            text = slot.dayNumber.toString(),
            style = PeelTypography.body(
                sizeSp = 10.5f,
                weight = if (hasEntry || slot.isToday) FontWeight.Bold else FontWeight.Medium
            ).copy(fontFeatureSettings = "tnum"),
            color = dayNumberColor,
            modifier = Modifier
                .align(Alignment.TopStart)
                .padding(top = 2.5.dp, start = 3.5.dp)
                .background(
                    color = colors.paperCream.copy(alpha = if (slot.isToday) 0.92f else 0f),
                    shape = RoundedCornerShape(3.5.dp)
                )
                .padding(horizontal = 2.5.dp, vertical = 0.5.dp)
        )
    }
}

private fun resolveDayNumberColor(
    slot: CalendarDaySlot,
    hasEntry: Boolean,
    isDark: Boolean,
    ink: Color,
    inkSecondary: Color
): Color {
    if (slot.isToday || hasEntry) return ink
    if (slot.isFuture) {
        return if (isDark) Color(0xFFABA196) else Color(0xFF70665E)
    }
    return if (isDark) Color(0xFFC4BAB0) else inkSecondary
}

@Composable
private fun CalendarCellLensContent(
    lens: CalendarLens,
    dayEntries: List<JournalEntryEntity>,
    dayDrops: List<StickerJarRecordEntity>,
    attachmentsByEntry: Map<String, List<JournalAttachmentEntity>>,
    tilt: Float,
    stickerSide: Dp,
    bounceScale: Float
) {
    val leadEntry = dayEntries.firstOrNull()
    if (leadEntry != null) {
        CalendarEntryLensArtwork(
            leadEntry = leadEntry,
            dayEntries = dayEntries,
            attachmentsByEntry = attachmentsByEntry,
            lens = lens,
            tilt = tilt,
            stickerSide = stickerSide,
            bounceScale = bounceScale
        )
        return
    }
    val leadDrop = dayDrops.firstOrNull()
    if (leadDrop != null && lens != CalendarLens.PHOTOS) {
        StickerArtwork(
            assetKey = leadDrop.stickerId,
            size = stickerSide,
            modifier = Modifier.graphicsLayer {
                rotationZ = tilt
                scaleX = bounceScale
                scaleY = bounceScale
            }
        )
    }
}

@Composable
private fun CalendarEntryLensArtwork(
    leadEntry: JournalEntryEntity,
    dayEntries: List<JournalEntryEntity>,
    attachmentsByEntry: Map<String, List<JournalAttachmentEntity>>,
    lens: CalendarLens,
    tilt: Float,
    stickerSide: Dp,
    bounceScale: Float
) {
    when (lens) {
        CalendarLens.MOODS -> {
            StickerArtwork(
                assetKey = leadEntry.moodStickerId,
                size = stickerSide,
                modifier = Modifier.graphicsLayer {
                    rotationZ = tilt
                    scaleX = bounceScale
                    scaleY = bounceScale
                }
            )
        }

        CalendarLens.STICKERS -> {
            val firstCanvasSticker = remember(dayEntries) {
                dayEntries.firstNotNullOfOrNull { page ->
                    page.canvasDocument().items.firstOrNull { item ->
                        item.type == "sticker" && item.isPreviewLocked != true && !item.stickerId.isNullOrBlank()
                    }
                }
            }
            val resolvedKey = firstCanvasSticker?.stickerId ?: leadEntry.moodStickerId
            StickerArtwork(
                assetKey = resolvedKey,
                remoteUrl = firstCanvasSticker?.stickerImageURL,
                size = stickerSide,
                modifier = Modifier.graphicsLayer {
                    rotationZ = tilt
                    scaleX = bounceScale
                    scaleY = bounceScale
                }
            )
        }

        CalendarLens.PHOTOS -> {
            CalendarPhotoThumb(
                leadEntry = leadEntry,
                dayEntries = dayEntries,
                attachmentsByEntry = attachmentsByEntry,
                tilt = tilt,
                stickerSide = stickerSide,
                bounceScale = bounceScale
            )
        }
    }
}

@Composable
private fun CalendarPhotoThumb(
    leadEntry: JournalEntryEntity,
    dayEntries: List<JournalEntryEntity>,
    attachmentsByEntry: Map<String, List<JournalAttachmentEntity>>,
    tilt: Float,
    stickerSide: Dp,
    bounceScale: Float
) {
    val context = LocalContext.current
    val colors = Palette.current
    val photoSide = if (stickerSide - 6.dp > 24.dp) stickerSide - 6.dp else 24.dp
    val firstAttachment = dayEntries.firstNotNullOfOrNull { entry ->
        attachmentsByEntry[entry.id]?.firstOrNull()
    }
    val photoPath = firstAttachment?.thumbnailPath?.ifBlank { firstAttachment.filePath }
    val bitmap = remember(context, photoPath) {
        photoPath?.let { AssetBitmapCache.load(context, it) }
    }

    if (bitmap != null) {
        val frameShape = RoundedCornerShape(5.5.dp)
        Box(
            modifier = Modifier
                .graphicsLayer {
                    rotationZ = tilt
                    scaleX = bounceScale
                    scaleY = bounceScale
                }
                .shadow(2.5.dp, frameShape, ambientColor = colors.shadow, spotColor = colors.shadow)
                .clip(frameShape)
                .background(colors.stickerWhite)
                .border(0.7.dp, colors.stitchLine.copy(alpha = 0.45f), frameShape)
                .padding(2.5.dp)
        ) {
            Image(
                bitmap = bitmap,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .size(photoSide)
                    .clip(RoundedCornerShape(4.dp))
            )
        }
    } else {
        val boxSide = stickerSide - 2.dp
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(boxSide)
                .graphicsLayer {
                    rotationZ = tilt * 0.6f
                    scaleX = bounceScale
                    scaleY = bounceScale
                }
        ) {
            Canvas(modifier = Modifier.matchParentSize()) {
                val r = 7.dp.toPx()
                drawRoundRect(
                    color = colors.sageSoft.copy(alpha = 0.5f),
                    cornerRadius = CornerRadius(r, r)
                )
                drawRoundRect(
                    color = colors.stitchLine.copy(alpha = 0.5f),
                    cornerRadius = CornerRadius(r, r),
                    style = Stroke(
                        width = 0.9.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(2.5.dp.toPx(), 2.dp.toPx()))
                    )
                )
            }
            StickerArtwork(
                assetKey = leadEntry.moodStickerId,
                size = 20.dp,
                modifier = Modifier.graphicsLayer { alpha = 0.42f }
            )
        }
    }
}

@Composable
private fun HandDrawnCoralCircleView(
    circleSize: Dp,
    strokeColor: Color
) {
    Canvas(modifier = Modifier.size(circleSize)) {
        val cx = size.width * 0.5f
        val cy = size.height * 0.5f
        val rx = size.width * 0.44f
        val ry = size.height * 0.44f
        val steps = 42
        val path = Path()
        for (i in 0..steps) {
            val t = i.toDouble() / steps.toDouble()
            val theta = -0.35 + t * (PI * 2.10)
            val wobble = 1.0 + 0.028 * sin(theta * 3.0 + 0.6) + 0.018 * cos(theta * 5.0)
            val px = cx + (cos(theta) * rx * wobble).toFloat()
            val py = cy + (sin(theta) * ry * wobble).toFloat()
            if (i == 0) path.moveTo(px, py) else path.lineTo(px, py)
        }
        drawPath(
            path = path,
            color = strokeColor,
            style = Stroke(
                width = 1.95.dp.toPx(),
                cap = StrokeCap.Round,
                join = StrokeJoin.Round
            )
        )
    }
}

@Composable
private fun WoodenDeskShowcase(
    displayedMonth: YearMonth,
    currentMonthKey: String,
    todayKey: String,
    language: String,
    monthEntries: List<JournalEntryEntity>,
    monthStandaloneDrops: List<StickerJarRecordEntity>,
    onWriteToday: () -> Unit,
    onOpenMoodJar: () -> Unit,
    onOpenReport: () -> Unit
) {
    val colors = Palette.current
    val isFutureMonth = currentMonthKey > DateKeys.month(todayKey)
    val previewStickerIds = remember(monthEntries, monthStandaloneDrops) {
        (monthEntries.map { it.moodStickerId } + monthStandaloneDrops.map { it.stickerId }).takeLast(8)
    }
    val activeMonthDays = remember(monthEntries, monthStandaloneDrops, currentMonthKey) {
        val days = monthEntries.map { it.entryDateKey }.toMutableSet()
        for (drop in monthStandaloneDrops) {
            if (drop.dayKey.startsWith(currentMonthKey)) {
                days += drop.dayKey
            }
        }
        days.size
    }

    Column(
        verticalArrangement = Arrangement.spacedBy(4.dp),
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 2.dp)
    ) {
        if (monthEntries.isEmpty() && monthStandaloneDrops.isEmpty()) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp)
            ) {
                Text(
                    text = L10n.text(
                        if (isFutureMonth) "calendar.futureDayNotice" else "journal.cal.emptyTitle",
                        language
                    ),
                    style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.Medium),
                    color = colors.inkSecondary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )

                if (!isFutureMonth) {
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(colors.buttonSage)
                            .clickable(onClick = onWriteToday)
                            .padding(horizontal = 11.dp, vertical = 5.dp)
                    ) {
                        Text(
                            text = L10n.text("cal.write", language),
                            style = PeelTypography.body(sizeSp = 12f, weight = FontWeight.SemiBold),
                            color = colors.stickerWhite,
                            maxLines = 1
                        )
                    }
                }
            }
        }

        Box(
            contentAlignment = Alignment.BottomCenter,
            modifier = Modifier.fillMaxWidth()
        ) {
            WoodenDeskPlank()

            Row(
                verticalAlignment = Alignment.Bottom,
                horizontalArrangement = Arrangement.SpaceBetween,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 22.dp, vertical = 0.dp)
                    .padding(bottom = 10.dp)
            ) {
                MoodJarDeskButton(
                    displayedMonth = displayedMonth,
                    language = language,
                    previewStickerIds = previewStickerIds,
                    onClick = onOpenMoodJar
                )

                MoodReportDeskButton(
                    activeDayCount = activeMonthDays,
                    language = language,
                    onClick = onOpenReport
                )
            }
        }
    }
}

@Composable
private fun WoodenDeskPlank() {
    val context = LocalContext.current
    val colors = Palette.current
    val oakBitmap = remember(context) { AssetBitmapCache.load(context, "scene_floor_oak") }
    val darkWoodFilter = remember(colors.isDark) {
        if (!colors.isDark) {
            null
        } else {
            ColorFilter.colorMatrix(
                ColorMatrix(
                    floatArrayOf(
                        0.56f, 0f, 0f, 0f, 0f,
                        0f, 0.49f, 0f, 0f, 0f,
                        0f, 0f, 0.42f, 0f, 0f,
                        0f, 0f, 0f, 1f, 0f
                    )
                )
            )
        }
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(64.dp)
            .clipToBounds()
    ) {
        if (oakBitmap != null) {
            Image(
                bitmap = oakBitmap,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                colorFilter = darkWoodFilter,
                modifier = Modifier.fillMaxSize()
            )
        } else {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            listOf(colors.woodWarm, colors.woodWarm.copy(alpha = 0.86f))
                        )
                    )
            )
        }

        Box(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth()
                .height(1.5.dp)
                .background(colors.woodDark.copy(alpha = 0.55f))
        )
    }
}

@Composable
private fun MoodJarDeskButton(
    displayedMonth: YearMonth,
    language: String,
    previewStickerIds: List<String>,
    onClick: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val quietMode = LocalQuietMode.current
    val flightController = LocalFlightController.current
    var pressed by remember { mutableStateOf(false) }

    val scale by animateFloatAsState(
        targetValue = if (pressed) 0.94f else 1f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, quietMode = quietMode),
        label = "deskJarScale"
    )
    val jarBitmap = remember(context, colors.isDark) {
        MoodJarArtworkCache.imageBitmap(context, colors.isDark)
    }
    val tagLabel = remember(displayedMonth, language) {
        CalendarDateFormatters.formatJarTagLabel(displayedMonth, language)
    }
    val a11yDesc = remember(tagLabel, language) {
        "$tagLabel. ${L10n.text("cal.jar.openHint", language)}"
    }

    Box(
        modifier = Modifier
            .flightAnchor(FlightAnchorID.MOOD_JAR, flightController)
            .padding(end = 20.dp)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .semantics {
                role = Role.Button
                contentDescription = a11yDesc
            }
            .pointerInput(onClick) {
                detectTapGestures(
                    onPress = {
                        pressed = true
                        tryAwaitRelease()
                        pressed = false
                    },
                    onTap = { onClick() }
                )
            }
    ) {
        Box(contentAlignment = Alignment.BottomCenter) {
            Canvas(
                modifier = Modifier
                    .size(width = 82.dp, height = 14.dp)
                    .offset(y = 4.dp)
            ) {
                drawOval(color = colors.woodDark.copy(alpha = 0.32f))
            }

            if (colors.isDark) {
                Box(
                    modifier = Modifier
                        .size(width = 98.dp, height = 136.dp)
                        .clip(JarCavityShape)
                        .background(Color.White.copy(alpha = 0.065f))
                        .border(1.dp, Color.White.copy(alpha = 0.18f), JarCavityShape)
                )
            }

            JarMiniStickerPile(
                stickerIds = previewStickerIds,
                modifier = Modifier.offset(y = (-11).dp)
            )

            if (jarBitmap != null) {
                Image(
                    bitmap = jarBitmap,
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier.size(width = 98.dp, height = 136.dp)
                )
            } else {
                Box(
                    modifier = Modifier
                        .size(width = 98.dp, height = 136.dp)
                        .clip(RoundedCornerShape(20.dp))
                        .background(colors.glacierSoft.copy(alpha = 0.25f))
                        .border(2.dp, colors.stitchLine, RoundedCornerShape(20.dp))
                )
            }
        }

        JarHangingKraftTag(
            label = tagLabel,
            modifier = Modifier
                .align(Alignment.TopEnd)
                .offset(x = 22.dp, y = 22.dp)
        )
    }
}

@Composable
private fun JarMiniStickerPile(
    stickerIds: List<String>,
    modifier: Modifier = Modifier
) {
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .size(width = 78.dp, height = 90.dp)
            .clip(RoundedCornerShape(16.dp))
    ) {
        stickerIds.forEachIndexed { index, stickerId ->
            val slot = deskJarPileSlots[index % deskJarPileSlots.size]
            StickerArtwork(
                assetKey = stickerId,
                size = slot.sizeDp.dp,
                modifier = Modifier
                    .offset(x = slot.offsetXDp.dp, y = slot.offsetYDp.dp)
                    .graphicsLayer { rotationZ = slot.tiltDeg }
            )
        }
    }
}

@Composable
private fun JarHangingKraftTag(
    label: String,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current
    val tagShape = RoundedCornerShape(6.dp)

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp),
        modifier = modifier
            .graphicsLayer { rotationZ = 18f }
            .shadow(3.dp, tagShape, ambientColor = colors.shadow, spotColor = colors.shadow)
            .clip(tagShape)
            .background(colors.kraft)
            .border(1.dp, colors.woodDark.copy(alpha = 0.65f), tagShape)
            .widthIn(min = 56.dp, max = 78.dp)
            .padding(horizontal = 8.dp, vertical = 5.dp)
    ) {
        Box(
            modifier = Modifier
                .size(6.dp)
                .clip(CircleShape)
                .background(colors.paperCream)
                .border(1.2.dp, colors.woodDark.copy(alpha = 0.75f), CircleShape)
        )
        Text(
            text = label,
            style = PeelTypography.handwritten(sizeSp = 12f, fallbackWeight = FontWeight.SemiBold),
            color = colors.ink,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun MoodReportDeskButton(
    activeDayCount: Int,
    language: String,
    onClick: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val quietMode = LocalQuietMode.current
    var pressed by remember { mutableStateOf(false) }

    val scale by animateFloatAsState(
        targetValue = if (pressed) 0.94f else 1f,
        animationSpec = PeelMotion.spec(PeelMotion.Preset.SNAPPY, quietMode = quietMode),
        label = "deskReportScale"
    )
    val reportBitmap = remember(context) { AssetBitmapCache.load(context, "stk_ui_paperclip_report") }
    val darkCardFilter = remember(colors.isDark) {
        if (!colors.isDark) {
            null
        } else {
            ColorFilter.colorMatrix(
                ColorMatrix(
                    floatArrayOf(
                        0.79f, 0f, 0f, 0f, 0f,
                        0f, 0.74f, 0f, 0f, 0f,
                        0f, 0f, 0.67f, 0f, 0f,
                        0f, 0f, 0f, 1f, 0f
                    )
                )
            )
        }
    }

    val caption = when {
        activeDayCount <= 0 -> L10n.text("journal.report.title", language)
        activeDayCount == 1 -> L10n.text("cal.reportSummaryOne", language)
        else -> L10n.format("cal.reportSummary", language, activeDayCount)
    }
    val a11yDesc = "$caption. ${L10n.text("cal.report.openHint", language)}"

    Box(
        contentAlignment = Alignment.BottomCenter,
        modifier = Modifier
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .semantics {
                role = Role.Button
                contentDescription = a11yDesc
            }
            .pointerInput(onClick) {
                detectTapGestures(
                    onPress = {
                        pressed = true
                        tryAwaitRelease()
                        pressed = false
                    },
                    onTap = { onClick() }
                )
            }
    ) {
        Canvas(
            modifier = Modifier
                .size(width = 118.dp, height = 14.dp)
                .offset(y = 4.dp)
        ) {
            drawOval(color = colors.woodDark.copy(alpha = 0.30f))
        }

        if (reportBitmap != null) {
            Image(
                bitmap = reportBitmap,
                contentDescription = null,
                contentScale = ContentScale.Fit,
                colorFilter = darkCardFilter,
                modifier = Modifier.size(width = 132.dp, height = 130.dp)
            )
        } else {
            Box(
                modifier = Modifier
                    .size(width = 132.dp, height = 130.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(colors.paperCream)
                    .border(1.2.dp, colors.stitchLine, RoundedCornerShape(10.dp))
            )
        }

        Text(
            text = caption,
            style = PeelTypography.body(sizeSp = 10.5f, weight = FontWeight.Bold),
            color = colors.ink,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .offset(x = (-3).dp, y = (-14).dp)
                .graphicsLayer { rotationZ = 2.2f }
                .clip(CircleShape)
                .background(colors.paperCream.copy(alpha = 0.94f))
                .border(0.7.dp, colors.stitchLine.copy(alpha = 0.55f), CircleShape)
                .padding(horizontal = 8.dp, vertical = 3.dp)
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
private fun DayEntriesSheet(
    dayKey: String,
    todayKey: String,
    language: String,
    dayEntries: List<JournalEntryEntity>,
    dayDrops: List<StickerJarRecordEntity>,
    onDismiss: () -> Unit,
    onOpenEntry: (String) -> Unit,
    onCreateBackfillEntry: (String) -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val isFutureDay = dayKey > todayKey
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = false)

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.canvas,
        contentColor = colors.ink
    ) {
        DayEntriesSheetBody(
            dayKey = dayKey,
            isFutureDay = isFutureDay,
            language = language,
            dayEntries = dayEntries,
            dayDrops = dayDrops,
            onDismiss = onDismiss,
            onOpenEntry = onOpenEntry,
            onCreateBackfillEntry = onCreateBackfillEntry
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun DayEntriesSheetBody(
    dayKey: String,
    isFutureDay: Boolean,
    language: String,
    dayEntries: List<JournalEntryEntity>,
    dayDrops: List<StickerJarRecordEntity>,
    onDismiss: () -> Unit,
    onOpenEntry: (String) -> Unit,
    onCreateBackfillEntry: (String) -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current

    Column(
        verticalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 8.dp)
            .padding(bottom = 16.dp)
    ) {
        DaySheetTitleBar(
            title = CalendarDateFormatters.formatDaySheetTitle(dayKey, language),
            closeLabel = L10n.text("common.close", language),
            onDismiss = onDismiss
        )

        if (dayDrops.isNotEmpty()) {
            Text(
                text = L10n.text("cal.daySheet.moodDrops", language),
                style = PeelTypography.cardTitle,
                color = colors.inkSecondary
            )

            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                for (drop in dayDrops) {
                    DayMoodDropChip(stickerId = drop.stickerId, language = language)
                }
            }
        }

        if (dayEntries.isNotEmpty()) {
            Text(
                text = L10n.text("cal.daySheet.entries", language),
                style = PeelTypography.cardTitle,
                color = colors.inkSecondary
            )

            for (entry in dayEntries) {
                DayEntryCard(
                    entry = entry,
                    language = language,
                    onClick = {
                        PeelHaptics.selection(context)
                        onOpenEntry(entry.id)
                    }
                )
            }
        } else if (dayDrops.isEmpty() && !isFutureDay) {
            Text(
                text = L10n.text("cal.daySheet.empty", language),
                style = PeelTypography.body(),
                color = colors.inkSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 18.dp)
            )
        }

        if (isFutureDay) {
            FutureDayNoticeCard(language = language)
        } else {
            StitchedPillButton(
                text = L10n.text("cal.writeDay", language),
                onClick = { onCreateBackfillEntry(dayKey) },
                role = StitchedPillRole.PRIMARY,
                fullWidth = true,
                modifier = Modifier.padding(top = 6.dp)
            )
        }
    }
}

@Composable
private fun DaySheetTitleBar(
    title: String,
    closeLabel: String,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current

    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.fillMaxWidth()
    ) {
        Text(
            text = closeLabel,
            style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.SemiBold),
            color = colors.inkSecondary,
            modifier = Modifier
                .clip(CircleShape)
                .clickable {
                    PeelHaptics.selection(context)
                    onDismiss()
                }
                .padding(horizontal = 8.dp, vertical = 8.dp)
        )

        Text(
            text = title,
            style = PeelTypography.sectionTitle,
            color = colors.ink,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )

        Spacer(modifier = Modifier.size(48.dp))
    }
}

@Composable
private fun FutureDayNoticeCard(language: String) {
    val colors = Palette.current
    DeckledPaperCard(
        seed = 37,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(16.dp),
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 4.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            StickerArtwork(
                assetKey = "stk_mood_calm",
                size = 44.dp,
                modifier = Modifier.graphicsLayer { rotationZ = -4f }
            )
            Text(
                text = L10n.text("calendar.futureDayNotice", language),
                style = PeelTypography.body(sizeSp = 14.5f, weight = FontWeight.Medium),
                color = colors.inkSecondary
            )
        }
    }
}

@Composable
private fun DayMoodDropChip(
    stickerId: String,
    language: String
) {
    val colors = Palette.current
    Surface(
        shape = CircleShape,
        color = colors.paperCream,
        border = BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.6f))
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            modifier = Modifier.padding(start = 9.dp, end = 12.dp, top = 6.dp, bottom = 6.dp)
        ) {
            StickerArtwork(assetKey = stickerId, size = 28.dp)
            Text(
                text = L10n.text(MoodCatalog.titleKey(stickerId), language),
                style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                color = colors.ink,
                maxLines = 1
            )
        }
    }
}

@Composable
private fun DayEntryCard(
    entry: JournalEntryEntity,
    language: String,
    onClick: () -> Unit
) {
    val colors = Palette.current
    val preview = entry.displayPreviewText
    val shape = RoundedCornerShape(16.dp)

    Surface(
        shape = shape,
        color = colors.paperCream,
        border = BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.6f)),
        modifier = Modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 60.dp)
            .clip(shape)
            .clickable(onClick = onClick)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.padding(14.dp)
        ) {
            StickerArtwork(
                assetKey = entry.moodStickerId,
                size = 44.dp,
                modifier = Modifier.graphicsLayer { rotationZ = -3f }
            )

            Column(
                verticalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier.weight(1f)
            ) {
                Text(
                    text = entry.title.ifBlank { L10n.text("editor.untitled", language) },
                    style = PeelTypography.cardTitle,
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                if (preview.isNotBlank()) {
                    Text(
                        text = preview,
                        style = PeelTypography.body(sizeSp = 14f),
                        color = colors.inkSecondary,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }

            Icon(
                imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                contentDescription = null,
                tint = colors.inkTertiary,
                modifier = Modifier.size(18.dp)
            )
        }
    }
}
