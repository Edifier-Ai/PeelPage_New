package com.peelpage.penguinjournal.feature.calendar

import android.os.SystemClock
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Vibration
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.peelpage.penguinjournal.core.data.db.JournalEntryEntity
import com.peelpage.penguinjournal.core.data.db.StickerJarRecordEntity
import com.peelpage.penguinjournal.core.designsystem.component.StationerySparkleIcon
import com.peelpage.penguinjournal.core.designsystem.component.StationerySparkleStyle
import com.peelpage.penguinjournal.core.data.store.PeelAppState
import com.peelpage.penguinjournal.core.data.store.PeelAppStore
import com.peelpage.penguinjournal.core.data.store.PeelRootCallbacks
import com.peelpage.penguinjournal.core.data.store.ShareCardKind
import com.peelpage.penguinjournal.core.designsystem.component.AssetBitmapCache
import com.peelpage.penguinjournal.core.designsystem.component.DeckledPaperCard
import com.peelpage.penguinjournal.core.designsystem.component.PaperGrainOverlay
import com.peelpage.penguinjournal.core.designsystem.component.StickerArtwork
import com.peelpage.penguinjournal.core.designsystem.component.StickerImageView
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillButton
import com.peelpage.penguinjournal.core.designsystem.component.StitchedPillRole
import com.peelpage.penguinjournal.core.designsystem.component.UIStickerAsset
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStrip
import com.peelpage.penguinjournal.core.designsystem.component.WashiTapeStyle
import com.peelpage.penguinjournal.core.designsystem.feedback.EditorSFX
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import com.peelpage.penguinjournal.core.designsystem.l10n.L10n
import com.peelpage.penguinjournal.core.designsystem.motion.PeelMotion
import com.peelpage.penguinjournal.core.designsystem.theme.LocalQuietMode
import com.peelpage.penguinjournal.core.designsystem.theme.Palette
import com.peelpage.penguinjournal.core.designsystem.theme.PeelTypography
import com.peelpage.penguinjournal.core.domain.catalog.MoodCatalog
import com.peelpage.penguinjournal.core.domain.date.DateKeys
import kotlinx.coroutines.launch
import java.util.UUID
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

private const val JAR_REWARD_DAY_THRESHOLD = 15

@Composable
fun StickerJarSheet(
    monthKey: String,
    appStore: PeelAppStore,
    appState: PeelAppState,
    callbacks: PeelRootCallbacks,
    onDismiss: () -> Unit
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

    val yearMonth = remember(monthKey) { CalendarDateFormatters.parseYearMonth(monthKey) }
    val resolvedMonthKey = remember(yearMonth) { CalendarDateFormatters.formatMonthKey(yearMonth) }
    val todayMonthKey = DateKeys.month(DateKeys.day(System.currentTimeMillis()))
    val isCurrentMonth = resolvedMonthKey == todayMonthKey

    val wideMonthName = remember(yearMonth, lang) {
        CalendarDateFormatters.formatWideMonthName(yearMonth, lang)
    }
    val jarTitle = remember(wideMonthName, lang) {
        if (wideMonthName.isBlank()) {
            L10n.text("cal.jar", lang)
        } else {
            L10n.format("cal.jarTag", lang, wideMonthName)
        }
    }

    var tappedRecordId by remember(resolvedMonthKey) { mutableStateOf<String?>(null) }
    var showMonthCard by remember { mutableStateOf(false) }
    var claiming by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    LaunchedEffect(appState.isLocked) {
        if (appState.isLocked) {
            showMonthCard = false
            onDismiss()
        }
    }

    val monthEntries = remember(appState.recordedEntries, resolvedMonthKey) {
        appState.recordedEntries.filter { it.entryDateKey.startsWith(resolvedMonthKey) }
    }
    val monthRecords = remember(appState.jarRecords, resolvedMonthKey) {
        appState.jarRecords.filter { it.monthKey == resolvedMonthKey }
    }

    LaunchedEffect(resolvedMonthKey, monthEntries, monthRecords) {
        val mutations = computeSanitizedJarMutations(resolvedMonthKey, monthEntries, monthRecords)
        if (mutations.isNotEmpty()) {
            appStore.saveJarSettledPositions(mutations)
        }
    }

    val activeMonthRecords = remember(monthRecords, monthEntries) {
        filterActiveMonthRecords(monthRecords, monthEntries)
    }
    val physicsRecords = remember(activeMonthRecords) {
        if (activeMonthRecords.size > JarPhysicsController.MAX_PHYSICS_STICKERS) {
            activeMonthRecords.takeLast(JarPhysicsController.MAX_PHYSICS_STICKERS)
        } else {
            activeMonthRecords
        }
    }
    val overflowStickerCount = max(0, activeMonthRecords.size - JarPhysicsController.MAX_PHYSICS_STICKERS)

    val recordedMonthDayCount = remember(monthEntries, activeMonthRecords, resolvedMonthKey) {
        val days = monthEntries.map { it.entryDateKey }.toMutableSet()
        for (rec in activeMonthRecords) {
            if (rec.entryId == null && rec.dayKey.startsWith(resolvedMonthKey)) {
                days += rec.dayKey
            }
        }
        days.size
    }

    val isMonthClaimed = remember(appState.claimedMoodJarMonths, appState.ledger, resolvedMonthKey) {
        appState.claimedMoodJarMonths.contains(resolvedMonthKey) ||
            appState.ledger.any {
                it.delta > 0 && it.reasonType == "mood_jar" && it.refID == resolvedMonthKey
            }
    }

    val jarPieces = remember(physicsRecords) {
        physicsRecords.mapIndexed { index, record ->
            val valid = JarPhysicsController.isValidNormalizedPosition(record.normalizedX, record.normalizedY)
            val fallback = JarPhysicsController.defaultInteriorPlacement(index)
            JarPiece(
                id = record.id,
                stickerId = record.stickerId,
                x = if (valid) record.normalizedX else fallback.first,
                y = if (valid) record.normalizedY else fallback.second,
                rotation = JarPhysicsController.uprightClampedRotation(record.rotationRadians, index)
            )
        }
    }

    val latestRecordsState by rememberUpdatedState(monthRecords)
    val persistSettled: (List<JarPiece>) -> Unit = { settledPieces ->
        val updatedRows = buildUpdatedJarEntities(resolvedMonthKey, settledPieces, latestRecordsState)
        if (updatedRows.isNotEmpty()) {
            scope.launch {
                appStore.saveJarSettledPositions(updatedRows)
            }
        }
    }

    val controller = remember(context, resolvedMonthKey) {
        JarPhysicsController(context)
    }
    controller.reduceMotion = reduceMotion
    controller.quietMode = quietMode
    controller.onAutoSettle = persistSettled
    controller.onTapRecord = { id ->
        if (activeMonthRecords.any { it.id == id }) {
            PeelHaptics.soft(context, 0.7f)
            SoundPlayer.play(EditorSFX.STICKER_DROP)
            tappedRecordId = id
        }
    }

    val lifecycleOwner = LocalLifecycleOwner.current
    var isLifecycleResumed by remember { mutableStateOf(true) }
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_RESUME -> isLifecycleResumed = true
                Lifecycle.Event.ON_PAUSE -> isLifecycleResumed = false
                else -> Unit
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
        }
    }

    val isSimulationActive = isLifecycleResumed &&
        !showMonthCard &&
        !appState.isLocked &&
        jarPieces.isNotEmpty()

    LaunchedEffect(jarPieces) {
        controller.syncItems(jarPieces)
    }
    LaunchedEffect(isSimulationActive) {
        controller.setSimulationActive(isSimulationActive)
    }
    DisposableEffect(controller) {
        onDispose {
            val settled = controller.settledPieces()
            val updatedRows = buildUpdatedJarEntities(resolvedMonthKey, settled, latestRecordsState)
            if (updatedRows.isNotEmpty()) {
                scope.launch {
                    appStore.saveJarSettledPositions(updatedRows)
                }
            }
            controller.dispose()
        }
    }

    val claimRewardAction: () -> Unit = {
        if (!claiming && !isMonthClaimed && recordedMonthDayCount >= JAR_REWARD_DAY_THRESHOLD) {
            claiming = true
            scope.launch {
                val earned = appStore.claimMonthlyJarReward(resolvedMonthKey)
                claiming = false
                if (earned > 0) {
                    PeelHaptics.celebrate(context)
                    SoundPlayer.play(EditorSFX.CHIME)
                    callbacks.onShowToast(
                        L10n.format("fish.gained", lang, earned),
                        UIStickerAsset.BADGE_FISH_COIN.key,
                        null,
                        null
                    )
                }
            }
        }
    }

    PeelLargeSheetDialog(onDismiss = onDismiss) {
        StickerJarSheetBody(
            jarTitle = jarTitle,
            lang = lang,
            isCurrentMonth = isCurrentMonth,
            jarPiecesEmpty = jarPieces.isEmpty(),
            controller = controller,
            isSimulationActive = isSimulationActive,
            overflowStickerCount = overflowStickerCount,
            tappedRecordId = tappedRecordId,
            activeMonthRecords = activeMonthRecords,
            monthEntries = monthEntries,
            recordedMonthDayCount = recordedMonthDayCount,
            isMonthClaimed = isMonthClaimed,
            claiming = claiming,
            onClose = onDismiss,
            onShake = {
                PeelHaptics.selection(context)
                controller.applySimulatedShakeBurst()
            },
            onShare = {
                PeelHaptics.selection(context)
                callbacks.onOpenShareCard(ShareCardKind.MOOD_JAR, null, resolvedMonthKey)
            },
            onDropMood = { callbacks.onOpenQuickCheckIn(true) },
            onShowMonthCard = { showMonthCard = true },
            onClosePeek = { tappedRecordId = null },
            onOpenEntry = { entryId ->
                onDismiss()
                callbacks.onOpenEditor(entryId, null, null)
            },
            onDeleteStandaloneDrop = { recordId ->
                PeelHaptics.soft(context, 0.6f)
                tappedRecordId = null
                scope.launch { appStore.deleteStandaloneJarDrop(recordId) }
            },
            onClaimReward = claimRewardAction
        )
    }

    if (showMonthCard) {
        MonthlyJarCardSheet(
            monthKey = resolvedMonthKey,
            activeRecords = activeMonthRecords,
            recordedMonthDayCount = recordedMonthDayCount,
            isMonthClaimed = isMonthClaimed,
            claiming = claiming,
            language = lang,
            onClaimReward = claimRewardAction,
            onShare = {
                showMonthCard = false
                callbacks.onOpenShareCard(ShareCardKind.MOOD_JAR, null, resolvedMonthKey)
            },
            onDismiss = { showMonthCard = false }
        )
    }
}

@Composable
internal fun PeelLargeSheetDialog(
    onDismiss: () -> Unit,
    grainSeed: Long = 0x5045454CL,
    content: @Composable () -> Unit
) {
    val colors = Palette.current
    val sheetShape = RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp)

    BackHandler(onBack = onDismiss)

    Box(
        contentAlignment = Alignment.BottomCenter,
        modifier = Modifier
            .fillMaxSize()
            .background(colors.ink.copy(alpha = if (colors.isDark) 0.55f else 0.28f))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss
            )
            .statusBarsPadding()
    ) {
        Surface(
            shape = sheetShape,
            color = colors.canvas,
            contentColor = colors.ink,
            shadowElevation = 12.dp,
            modifier = Modifier
                .fillMaxWidth()
                .fillMaxHeight(0.94f)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = {}
                )
        ) {
            Box(modifier = Modifier.fillMaxSize()) {
                PaperGrainOverlay(
                    opacity = 0.055f,
                    seed = grainSeed,
                    modifier = Modifier.matchParentSize()
                )
                content()
            }
        }
    }
}

@Composable
private fun StickerJarSheetBody(
    jarTitle: String,
    lang: String,
    isCurrentMonth: Boolean,
    jarPiecesEmpty: Boolean,
    controller: JarPhysicsController,
    isSimulationActive: Boolean,
    overflowStickerCount: Int,
    tappedRecordId: String?,
    activeMonthRecords: List<StickerJarRecordEntity>,
    monthEntries: List<JournalEntryEntity>,
    recordedMonthDayCount: Int,
    isMonthClaimed: Boolean,
    claiming: Boolean,
    onClose: () -> Unit,
    onShake: () -> Unit,
    onShare: () -> Unit,
    onDropMood: () -> Unit,
    onShowMonthCard: () -> Unit,
    onClosePeek: () -> Unit,
    onOpenEntry: (String) -> Unit,
    onDeleteStandaloneDrop: (String) -> Unit,
    onClaimReward: () -> Unit
) {
    val colors = Palette.current
    val selectedRecord = remember(tappedRecordId, activeMonthRecords) {
        tappedRecordId?.let { id -> activeMonthRecords.firstOrNull { it.id == id } }
    }

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier
            .fillMaxSize()
            .navigationBarsPadding()
            .padding(bottom = 12.dp)
    ) {
        StickerJarHeaderBar(
            title = jarTitle,
            closeLabel = L10n.text("common.close", lang),
            shareLabel = L10n.text("calendar.jar.share", lang),
            canShake = !jarPiecesEmpty,
            onClose = onClose,
            onShake = onShake,
            onShare = onShare
        )

        if (jarPiecesEmpty) {
            EmptyStickerJarStage(
                jarTitle = jarTitle,
                language = lang,
                isCurrentMonth = isCurrentMonth,
                onDropMood = onDropMood,
                modifier = Modifier.weight(1f)
            )
        } else {
            Text(
                text = L10n.text("journal.jar.tapHint", lang),
                style = PeelTypography.handwrittenNote,
                color = colors.inkSecondary
            )

            MasonJarPhysicsStage(
                controller = controller,
                isSimulationActive = isSimulationActive,
                overflowStickerCount = overflowStickerCount,
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
            )

            StickerJarPeekSection(
                selectedRecord = selectedRecord,
                monthEntries = monthEntries,
                language = lang,
                onClosePeek = onClosePeek,
                onOpenEntry = onOpenEntry,
                onDeleteStandaloneDrop = onDeleteStandaloneDrop
            )

            JarRewardMilestoneBanner(
                recordedDays = recordedMonthDayCount,
                isClaimed = isMonthClaimed,
                claiming = claiming,
                language = lang,
                onClaim = onClaimReward,
                modifier = Modifier.padding(horizontal = 16.dp)
            )

            StickerJarBottomActions(
                isCurrentMonth = isCurrentMonth,
                language = lang,
                onDropMood = onDropMood,
                onShowMonthCard = onShowMonthCard,
                onShareJar = onShare,
                modifier = Modifier.padding(horizontal = 16.dp)
            )
        }
    }
}

@Composable
private fun StickerJarHeaderBar(
    title: String,
    closeLabel: String,
    shareLabel: String,
    canShake: Boolean,
    onClose: () -> Unit,
    onShake: () -> Unit,
    onShare: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current

    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = 10.dp)
    ) {
        Text(
            text = closeLabel,
            style = PeelTypography.body(sizeSp = 15f, weight = FontWeight.SemiBold),
            color = colors.inkSecondary,
            modifier = Modifier
                .defaultMinSize(minHeight = 44.dp)
                .clip(CircleShape)
                .clickable {
                    PeelHaptics.selection(context)
                    onClose()
                }
                .padding(horizontal = 10.dp, vertical = 10.dp)
        )

        Text(
            text = title,
            style = PeelTypography.sectionTitle,
            color = colors.ink,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f)
        )

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            if (canShake) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .size(44.dp)
                        .clip(CircleShape)
                        .clickable(onClick = onShake)
                        .semantics {
                            role = Role.Button
                            contentDescription = "Shake"
                        }
                ) {
                    Icon(
                        imageVector = Icons.Default.Vibration,
                        contentDescription = null,
                        tint = colors.inkSecondary,
                        modifier = Modifier.size(20.dp)
                    )
                }
            }

            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(44.dp)
                    .clip(CircleShape)
                    .clickable(onClick = onShare)
                    .semantics {
                        role = Role.Button
                        contentDescription = shareLabel
                    }
            ) {
                Icon(
                    imageVector = Icons.Default.Share,
                    contentDescription = null,
                    tint = colors.inkSecondary,
                    modifier = Modifier.size(20.dp)
                )
            }
        }
    }
}

@Composable
private fun EmptyStickerJarStage(
    jarTitle: String,
    language: String,
    isCurrentMonth: Boolean,
    onDropMood: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val jarBitmap = remember(context, colors.isDark) {
        MoodJarArtworkCache.imageBitmap(context, colors.isDark)
    }

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier.fillMaxWidth()
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier.padding(horizontal = 32.dp)
        ) {
            if (jarBitmap != null) {
                Image(
                    bitmap = jarBitmap,
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier
                        .size(width = 140.dp, height = 200.dp)
                        .graphicsLayer { alpha = if (colors.isDark) 0.92f else 0.82f }
                )
            }
            Text(
                text = jarTitle,
                style = PeelTypography.pageTitle,
                color = colors.ink,
                textAlign = TextAlign.Center
            )
            Text(
                text = L10n.text("cal.jarEmpty", language),
                style = PeelTypography.body(),
                color = colors.inkSecondary,
                textAlign = TextAlign.Center
            )
            if (isCurrentMonth) {
                StitchedPillButton(
                    text = L10n.text("journal.jar.dropMood", language),
                    onClick = onDropMood,
                    role = StitchedPillRole.PRIMARY,
                    modifier = Modifier.padding(top = 4.dp)
                )
            }
        }
    }
}

@Composable
private fun MasonJarPhysicsStage(
    controller: JarPhysicsController,
    isSimulationActive: Boolean,
    overflowStickerCount: Int,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val jarBitmap = remember(context, colors.isDark) {
        MoodJarArtworkCache.imageBitmap(context, colors.isDark)
    }

    LaunchedEffect(controller, isSimulationActive, controller.isIdleSleeping) {
        if (!isSimulationActive || controller.isIdleSleeping) return@LaunchedEffect
        var lastNanos = 0L
        while (true) {
            withFrameNanos { frameNanos ->
                val dtSec = if (lastNanos == 0L) {
                    1f / 60f
                } else {
                    ((frameNanos - lastNanos) / 1_000_000_000.0).toFloat()
                }
                lastNanos = frameNanos
                controller.stepFrame(dtSec)
            }
        }
    }

    BoxWithConstraints(
        contentAlignment = Alignment.Center,
        modifier = modifier
    ) {
        val availW = (maxWidth - 24.dp).coerceAtLeast(140.dp)
        val availH = (maxHeight - 8.dp).coerceAtLeast(150.dp)
        val candidateW = availH * JarCavityGeometry.JAR_ASPECT_RATIO
        val jarWidth = if (availW < candidateW) availW else candidateW
        val jarHeight = jarWidth / JarCavityGeometry.JAR_ASPECT_RATIO

        LaunchedEffect(jarWidth, jarHeight) {
            controller.updateViewportSize(jarWidth.value, jarHeight.value)
        }

        Box(
            modifier = Modifier.size(width = jarWidth, height = jarHeight)
        ) {
            val cavityBrush = if (colors.isDark) {
                Brush.linearGradient(
                    listOf(
                        Color.White.copy(alpha = 0.085f),
                        Color(0xFF8FA8C7).copy(alpha = 0.075f),
                        Color.White.copy(alpha = 0.115f)
                    )
                )
            } else {
                Brush.verticalGradient(
                    listOf(
                        colors.glacierSoft.copy(alpha = 0.22f),
                        colors.glacierSoft.copy(alpha = 0.22f)
                    )
                )
            }

            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .clip(JarCavityShape)
                    .background(cavityBrush)
                    .then(
                        if (colors.isDark) {
                            Modifier.border(1.35.dp, Color.White.copy(alpha = 0.24f), JarCavityShape)
                        } else {
                            Modifier
                        }
                    )
            )

            MasonJarPhysicsCanvas(
                controller = controller,
                modifier = Modifier
                    .fillMaxSize()
                    .clip(JarCavityShape)
            )

            if (jarBitmap != null) {
                Image(
                    bitmap = jarBitmap,
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier.fillMaxSize()
                )
            }

            if (overflowStickerCount > 0) {
                Surface(
                    shape = CircleShape,
                    color = colors.paperCream.copy(alpha = 0.95f),
                    border = BorderStroke(1.dp, colors.stitchLine.copy(alpha = 0.85f)),
                    shadowElevation = 4.dp,
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .offset(x = (-14).dp, y = (-16).dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp)
                    ) {
                        StationerySparkleIcon(
                            style = StationerySparkleStyle.LAVENDER,
                            size = 12.5.dp
                        )
                        Text(
                            text = "+$overflowStickerCount",
                            style = PeelTypography.fishDigits.copy(fontWeight = FontWeight.Bold),
                            color = colors.ink
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun MasonJarPhysicsCanvas(
    controller: JarPhysicsController,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val colors = Palette.current
    val density = LocalDensity.current
    val tick = controller.frameTick
    val nodes = remember(tick) { controller.renderNodes() }
    val shadowFilter = remember {
        ColorFilter.tint(Color(0xFF2E211A), BlendMode.SrcIn)
    }

    Canvas(
        modifier = modifier.pointerInput(controller, density) {
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false)
                val canvasH = size.height.toFloat()
                val dens = density.density
                val startSceneDp = Offset(down.position.x / dens, (canvasH - down.position.y) / dens)
                controller.onPointerDown(startSceneDp, SystemClock.elapsedRealtime())
                var lastSceneDp = startSceneDp
                try {
                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id }
                            ?: event.changes.firstOrNull()
                        if (change == null || !change.pressed) {
                            controller.onPointerUp(lastSceneDp)
                            break
                        }
                        val curSceneDp = Offset(
                            change.position.x / dens,
                            (canvasH - change.position.y) / dens
                        )
                        lastSceneDp = curSceneDp
                        change.consume()
                        controller.onPointerMove(curSceneDp, SystemClock.elapsedRealtime())
                    }
                } finally {
                    controller.onPointerCancel()
                }
            }
        }
    ) {
        val hPx = size.height
        val dens = density.density

        for (node in nodes) {
            val bmp = AssetBitmapCache.load(context, node.stickerId)
            val cxPx = node.centerSceneDp.x * dens
            val cyPx = hPx - node.centerSceneDp.y * dens
            val wPx = max(1, (node.widthDp * dens).roundToInt())
            val hNodePx = max(1, (node.heightDp * dens).roundToInt())
            val halfW = wPx / 2f
            val halfH = hNodePx / 2f
            val rotDeg = -Math.toDegrees(node.rotationRadians.toDouble()).toFloat()

            val shDxPx = node.shadowOffsetSceneDp.x * dens
            val shDyPx = -node.shadowOffsetSceneDp.y * dens

            if (bmp != null) {
                withTransform({
                    translate(left = cxPx + shDxPx, top = cyPx + shDyPx)
                    rotate(degrees = rotDeg, pivot = Offset.Zero)
                }) {
                    drawImage(
                        image = bmp,
                        dstOffset = IntOffset((-halfW).roundToInt(), (-halfH).roundToInt()),
                        dstSize = IntSize(wPx, hNodePx),
                        alpha = 0.15f,
                        colorFilter = shadowFilter
                    )
                }

                withTransform({
                    translate(left = cxPx, top = cyPx)
                    rotate(degrees = rotDeg, pivot = Offset.Zero)
                }) {
                    drawImage(
                        image = bmp,
                        dstOffset = IntOffset((-halfW).roundToInt(), (-halfH).roundToInt()),
                        dstSize = IntSize(wPx, hNodePx)
                    )
                }
            } else {
                val fill = colors.byTokenName(MoodCatalog.colorName(node.stickerId))
                withTransform({
                    translate(left = cxPx, top = cyPx)
                    rotate(degrees = rotDeg, pivot = Offset.Zero)
                }) {
                    val r = min(wPx, hNodePx) * 0.30f
                    drawRoundRect(
                        color = colors.stickerWhite,
                        topLeft = Offset(-halfW, -halfH),
                        size = Size(wPx.toFloat(), hNodePx.toFloat()),
                        cornerRadius = CornerRadius(r, r)
                    )
                    val pad = 3.dp.toPx()
                    drawRoundRect(
                        color = fill,
                        topLeft = Offset(-halfW + pad, -halfH + pad),
                        size = Size(max(1f, wPx - pad * 2f), max(1f, hNodePx - pad * 2f)),
                        cornerRadius = CornerRadius(r * 0.85f, r * 0.85f)
                    )
                }
            }
        }
    }
}

@Composable
private fun StickerJarPeekSection(
    selectedRecord: StickerJarRecordEntity?,
    monthEntries: List<JournalEntryEntity>,
    language: String,
    onClosePeek: () -> Unit,
    onOpenEntry: (String) -> Unit,
    onDeleteStandaloneDrop: (String) -> Unit
) {
    AnimatedVisibility(
        visible = selectedRecord != null,
        enter = slideInVertically(initialOffsetY = { it / 2 }) + fadeIn(),
        exit = slideOutVertically(targetOffsetY = { it / 2 }) + fadeOut(),
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp)
    ) {
        val record = selectedRecord ?: return@AnimatedVisibility
        val linkedEntry = record.entryId?.let { eid ->
            monthEntries.firstOrNull { it.id == eid }
        }
        if (linkedEntry != null) {
            SnippetEntryPreviewCard(
                entry = linkedEntry,
                language = language,
                onClose = onClosePeek,
                onOpenEntry = { onOpenEntry(linkedEntry.id) }
            )
        } else {
            StandaloneDropPreviewCard(
                record = record,
                language = language,
                onClose = onClosePeek,
                onDelete = { onDeleteStandaloneDrop(record.id) }
            )
        }
    }
}

@Composable
private fun SnippetEntryPreviewCard(
    entry: JournalEntryEntity,
    language: String,
    onClose: () -> Unit,
    onOpenEntry: () -> Unit
) {
    val colors = Palette.current
    val preview = entry.displayPreviewText

    DeckledPaperCard(
        seed = 41,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(14.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                StickerArtwork(
                    assetKey = entry.moodStickerId,
                    size = 42.dp,
                    modifier = Modifier.graphicsLayer { rotationZ = -4f }
                )

                Column(
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Text(
                        text = entry.entryDateKey,
                        style = PeelTypography.caption().copy(fontFeatureSettings = "tnum"),
                        color = colors.inkSecondary
                    )
                    Text(
                        text = entry.title.ifBlank { L10n.text("editor.untitled", language) },
                        style = PeelTypography.cardTitle,
                        color = colors.ink,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .size(44.dp)
                        .clip(CircleShape)
                        .clickable(onClick = onClose)
                        .semantics {
                            role = Role.Button
                            contentDescription = L10n.text("common.close", language)
                        }
                ) {
                    Icon(
                        imageVector = Icons.Default.Close,
                        contentDescription = null,
                        tint = colors.inkTertiary,
                        modifier = Modifier.size(18.dp)
                    )
                }
            }

            if (preview.isNotBlank()) {
                Text(
                    text = preview,
                    style = PeelTypography.body(sizeSp = 14.5f),
                    color = colors.inkSecondary,
                    maxLines = 3,
                    overflow = TextOverflow.Ellipsis
                )
            }

            Text(
                text = L10n.text("journal.jar.openEntry", language),
                style = PeelTypography.body(sizeSp = 14f, weight = FontWeight.SemiBold),
                color = colors.lavender,
                modifier = Modifier
                    .defaultMinSize(minHeight = 40.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .clickable(onClick = onOpenEntry)
                    .padding(vertical = 8.dp, horizontal = 4.dp)
            )
        }
    }
}

@Composable
private fun StandaloneDropPreviewCard(
    record: StickerJarRecordEntity,
    language: String,
    onClose: () -> Unit,
    onDelete: () -> Unit
) {
    val colors = Palette.current
    val timeLabel = remember(record.createdAtEpochMillis, language) {
        CalendarDateFormatters.formatShortTime(record.createdAtEpochMillis, language)
    }

    DeckledPaperCard(
        seed = 47,
        containerColor = colors.paperCream,
        contentPadding = PaddingValues(start = 14.dp, end = 10.dp, top = 12.dp, bottom = 12.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            StickerArtwork(
                assetKey = record.stickerId,
                size = 42.dp,
                modifier = Modifier.graphicsLayer { rotationZ = -4f }
            )

            Column(
                verticalArrangement = Arrangement.spacedBy(2.dp),
                modifier = Modifier.weight(1f)
            ) {
                Text(
                    text = "${record.dayKey} · $timeLabel",
                    style = PeelTypography.caption().copy(fontFeatureSettings = "tnum"),
                    color = colors.inkSecondary
                )
                Text(
                    text = L10n.text(MoodCatalog.titleKey(record.stickerId), language),
                    style = PeelTypography.cardTitle,
                    color = colors.ink,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }

            Text(
                text = L10n.text("journal.jar.removeDrop", language),
                style = PeelTypography.body(sizeSp = 13f, weight = FontWeight.SemiBold),
                color = colors.coral,
                modifier = Modifier
                    .defaultMinSize(minHeight = 44.dp)
                    .clip(CircleShape)
                    .clickable(onClick = onDelete)
                    .padding(horizontal = 10.dp, vertical = 12.dp)
            )

            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(44.dp)
                    .clip(CircleShape)
                    .clickable(onClick = onClose)
                    .semantics {
                        role = Role.Button
                        contentDescription = L10n.text("common.close", language)
                    }
            ) {
                Icon(
                    imageVector = Icons.Default.Close,
                    contentDescription = null,
                    tint = colors.inkTertiary,
                    modifier = Modifier.size(18.dp)
                )
            }
        }
    }
}

@Composable
private fun JarRewardMilestoneBanner(
    recordedDays: Int,
    isClaimed: Boolean,
    claiming: Boolean,
    language: String,
    onClaim: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = Palette.current

    if (recordedDays >= JAR_REWARD_DAY_THRESHOLD || isClaimed) {
        StitchedPillButton(
            text = L10n.text(
                if (isClaimed) "journal.jar.claimed" else "journal.jar.claimReward",
                language
            ),
            onClick = onClaim,
            role = if (isClaimed) StitchedPillRole.SAGE else StitchedPillRole.PRIMARY,
            compact = true,
            fullWidth = true,
            enabled = !isClaimed && !claiming,
            trailingSticker = if (isClaimed) null else UIStickerAsset.BADGE_FISH_COIN.key,
            modifier = modifier
        )
        return
    }

    val ratio = (recordedDays.toFloat() / JAR_REWARD_DAY_THRESHOLD.toFloat()).coerceIn(0f, 1f)
    val cardShape = RoundedCornerShape(14.dp)

    Surface(
        shape = cardShape,
        color = colors.paperCream.copy(alpha = 0.92f),
        border = BorderStroke(0.9.dp, colors.stitchLine.copy(alpha = 0.55f)),
        modifier = modifier.fillMaxWidth()
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(6.dp),
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 9.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                StickerImageView(asset = UIStickerAsset.BADGE_FISH_COIN, size = 18.dp)
                Text(
                    text = L10n.format(
                        "calendar.jar.rewardProgress",
                        language,
                        recordedDays,
                        JAR_REWARD_DAY_THRESHOLD
                    ),
                    style = PeelTypography.body(sizeSp = 12.5f, weight = FontWeight.SemiBold),
                    color = colors.inkSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }

            BoxWithConstraints(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(9.dp)
            ) {
                val fillW = (maxWidth * ratio).coerceAtLeast(12.dp)
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .clip(CircleShape)
                        .background(colors.paperCream)
                        .border(0.8.dp, colors.stitchLine.copy(alpha = 0.55f), CircleShape)
                )
                Box(
                    modifier = Modifier
                        .width(fillW)
                        .height(9.dp)
                        .clip(CircleShape)
                        .background(colors.butterSoft)
                        .border(0.8.dp, colors.fish.copy(alpha = 0.65f), CircleShape)
                )
            }
        }
    }
}

@Composable
private fun StickerJarBottomActions(
    isCurrentMonth: Boolean,
    language: String,
    onDropMood: () -> Unit,
    onShowMonthCard: () -> Unit,
    onShareJar: () -> Unit,
    modifier: Modifier = Modifier
) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        modifier = modifier.fillMaxWidth()
    ) {
        if (isCurrentMonth) {
            StitchedPillButton(
                text = L10n.text("journal.jar.dropMood", language),
                onClick = onDropMood,
                role = StitchedPillRole.PRIMARY,
                compact = true,
                modifier = Modifier.weight(1f)
            )
            StitchedPillButton(
                text = L10n.text("journal.jar.monthCard", language),
                onClick = onShowMonthCard,
                role = StitchedPillRole.CREAM,
                compact = true,
                modifier = Modifier.weight(1f)
            )
        } else {
            StitchedPillButton(
                text = L10n.text("journal.jar.monthCard", language),
                onClick = onShowMonthCard,
                role = StitchedPillRole.CREAM,
                compact = true,
                modifier = Modifier.weight(1f)
            )
            StitchedPillButton(
                text = L10n.text("calendar.jar.share", language),
                onClick = onShareJar,
                role = StitchedPillRole.SAGE,
                compact = true,
                modifier = Modifier.weight(1f)
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun MonthlyJarCardSheet(
    monthKey: String,
    activeRecords: List<StickerJarRecordEntity>,
    recordedMonthDayCount: Int,
    isMonthClaimed: Boolean,
    claiming: Boolean,
    language: String,
    onClaimReward: () -> Unit,
    onShare: () -> Unit,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val colors = Palette.current
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = false)

    val collectedIds = remember(activeRecords) { activeRecords.map { it.stickerId } }
    val topMood = remember(collectedIds) {
        collectedIds.groupingBy { it }.eachCount().maxByOrNull { it.value }?.key ?: "stk_mood_happy"
    }
    val uniqueMoods = remember(collectedIds) { collectedIds.distinct().take(6) }
    val canClaim = recordedMonthDayCount >= JAR_REWARD_DAY_THRESHOLD && !isMonthClaimed

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = colors.canvas,
        contentColor = colors.ink
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(18.dp),
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(horizontal = 20.dp, vertical = 8.dp)
                .padding(bottom = 20.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = L10n.text("common.close", language),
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
                    text = L10n.text("journal.jar.monthCard", language),
                    style = PeelTypography.sectionTitle,
                    color = colors.ink,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.weight(1f)
                )
            Spacer(modifier = Modifier.size(48.dp))
            }

            MonthlyJarSummaryCard(
                monthKey = monthKey,
                topMood = topMood,
                totalCollected = activeRecords.size,
                uniqueMoods = uniqueMoods,
                language = language
            )

            if (isMonthClaimed || canClaim) {
                StitchedPillButton(
                    text = L10n.text(
                        if (isMonthClaimed) "journal.jar.claimed" else "journal.jar.claimReward",
                        language
                    ),
                    onClick = onClaimReward,
                    role = if (isMonthClaimed) StitchedPillRole.SAGE else StitchedPillRole.PRIMARY,
                    fullWidth = true,
                    enabled = canClaim && !claiming,
                    trailingSticker = if (isMonthClaimed) null else UIStickerAsset.BADGE_FISH_COIN.key
                )
            } else {
                Text(
                    text = L10n.format(
                        "calendar.jar.rewardProgress",
                        language,
                        recordedMonthDayCount,
                        JAR_REWARD_DAY_THRESHOLD
                    ),
                    style = PeelTypography.body(sizeSp = 13.5f, weight = FontWeight.SemiBold),
                    color = colors.inkSecondary,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.padding(horizontal = 12.dp)
                )
            }

            StitchedPillButton(
                text = L10n.text("calendar.jar.share", language),
                onClick = onShare,
                role = StitchedPillRole.CREAM,
                compact = true,
                fullWidth = true
            )
        }
    }
}

@Composable
private fun MonthlyJarSummaryCard(
    monthKey: String,
    topMood: String,
    totalCollected: Int,
    uniqueMoods: List<String>,
    language: String
) {
    val colors = Palette.current

    Box(
        contentAlignment = Alignment.TopCenter,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 6.dp)
    ) {
        DeckledPaperCard(
            seed = 19,
            containerColor = colors.butterSoft,
            contentPadding = PaddingValues(horizontal = 20.dp, vertical = 24.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(
                    text = monthKey,
                    style = PeelTypography.caption(weight = FontWeight.Bold)
                        .copy(fontFeatureSettings = "tnum"),
                    color = colors.inkSecondary
                )

                StickerArtwork(assetKey = topMood, size = 78.dp)

                Text(
                    text = L10n.format("journal.jar.count", language, totalCollected),
                    style = PeelTypography.sectionTitle,
                    color = colors.ink,
                    textAlign = TextAlign.Center
                )

                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    for (moodId in uniqueMoods) {
                        StickerArtwork(assetKey = moodId, size = 36.dp)
                    }
                }
            }
        }

        WashiTapeStrip(
            style = WashiTapeStyle.SAGE_GRID,
            width = 92.dp,
            height = 22.dp,
            rotationDegrees = -2f,
            modifier = Modifier.offset(y = (-10).dp)
        )
    }
}

private fun filterActiveMonthRecords(
    monthRecords: List<StickerJarRecordEntity>,
    monthEntries: List<JournalEntryEntity>
): List<StickerJarRecordEntity> {
    val validEntryIds = monthEntries.map { it.id }.toHashSet()
    val seenEntryIds = HashSet<String>()
    val result = ArrayList<StickerJarRecordEntity>(monthRecords.size)
    for (record in monthRecords) {
        val eid = record.entryId
        if (eid != null) {
            if (validEntryIds.contains(eid) && seenEntryIds.add(eid)) {
                result += record
            }
        } else {
            result += record
        }
    }
    return result
}

private fun computeSanitizedJarMutations(
    monthKey: String,
    monthEntries: List<JournalEntryEntity>,
    monthRecords: List<StickerJarRecordEntity>
): List<StickerJarRecordEntity> {
    val mutations = ArrayList<StickerJarRecordEntity>()

    monthRecords.forEachIndexed { idx, record ->
        val validPos = JarPhysicsController.isValidNormalizedPosition(record.normalizedX, record.normalizedY)
        val uprightRot = JarPhysicsController.uprightClampedRotation(record.rotationRadians, idx)
        if (!validPos) {
            val fallback = JarPhysicsController.defaultInteriorPlacement(idx)
            val clampedX = if (record.normalizedX.isFinite() && record.normalizedX in 0.01..0.99) {
                record.normalizedX.coerceIn(0.04, 0.96)
            } else {
                fallback.first
            }
            val clampedY = if (record.normalizedY.isFinite() && record.normalizedY in 0.03..0.97) {
                record.normalizedY.coerceIn(0.04, 0.96)
            } else {
                fallback.second
            }
            mutations += record.copy(
                normalizedX = clampedX,
                normalizedY = clampedY,
                rotationRadians = uprightRot
            )
        } else if (abs(uprightRot - record.rotationRadians) > 0.25) {
            mutations += record.copy(rotationRadians = uprightRot)
        }
    }

    val byEntryId = monthRecords.filter { it.entryId != null }.associateBy { it.entryId }
    monthEntries.forEachIndexed { idx, entry ->
        val existing = byEntryId[entry.id]
        if (existing != null) {
            if (existing.stickerId != entry.moodStickerId) {
                mutations += existing.copy(stickerId = entry.moodStickerId)
            }
        } else {
            val placement = JarPhysicsController.defaultInteriorPlacement(idx)
            mutations += StickerJarRecordEntity(
                id = UUID.randomUUID().toString(),
                monthKey = monthKey,
                entryId = entry.id,
                stickerId = entry.moodStickerId,
                normalizedX = placement.first,
                normalizedY = placement.second,
                rotationRadians = placement.third,
                createdAtEpochMillis = entry.createdAtEpochMillis
            )
        }
    }
    return mutations
}

private fun buildUpdatedJarEntities(
    monthKey: String,
    settledPieces: List<JarPiece>,
    currentRecords: List<StickerJarRecordEntity>
): List<StickerJarRecordEntity> {
    if (settledPieces.isEmpty() || currentRecords.isEmpty()) return emptyList()
    val byId = currentRecords.associateBy { it.id }
    val updated = ArrayList<StickerJarRecordEntity>()

    settledPieces.forEachIndexed { idx, piece ->
        val existing = byId[piece.id]
        if (existing != null && existing.monthKey == monthKey) {
            val fallback = JarPhysicsController.defaultInteriorPlacement(idx)
            val safeX = if (piece.x.isFinite()) piece.x.coerceIn(0.03, 0.97) else fallback.first
            val safeY = if (piece.y.isFinite()) piece.y.coerceIn(0.03, 0.97) else fallback.second
            val safeRot = if (piece.rotation.isFinite()) piece.rotation else 0.0
            val moved = abs(existing.normalizedX - safeX) > 0.008 ||
                abs(existing.normalizedY - safeY) > 0.008 ||
                abs(existing.rotationRadians - safeRot) > 0.03
            if (moved) {
                updated += existing.copy(
                    normalizedX = safeX,
                    normalizedY = safeY,
                    rotationRadians = safeRot
                )
            }
        }
    }
    return updated
}
